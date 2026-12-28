local VariantRegistry = require("objects.Economy.VariantRegistry")
local PreservationChains = require("objects.Economy.PreservationChains")
local ExtendedChains = require("objects.Economy.ExtendedChains")

local ProductionChains = {}
ProductionChains.Preservation = PreservationChains
ProductionChains.Extended = ExtendedChains

ProductionChains.BREAD_LOAVES_PER_FLOUR = 4

-- Grain -> Flour mapping
local MILLING_RECIPES = {
    fine_wheat = { output = "fine_flour", inputQty = 1, outputQty = 1 },
    rye = { output = "rye_flour", inputQty = 1, outputQty = 1 },
    barley = { output = "rye_flour", inputQty = 1, outputQty = 1 },
}

local MILLING_PRIORITY = { "fine_wheat", "rye", "barley" }

-- Flour -> Bread mapping (4 loaves per flour, matching Baker.lua)
local BAKING_RECIPES = {
    fine_flour = { output = "white_bread", inputQty = 1, outputQty = ProductionChains.BREAD_LOAVES_PER_FLOUR },
    rye_flour = { output = "rye_bread", inputQty = 1, outputQty = ProductionChains.BREAD_LOAVES_PER_FLOUR },
}

local BAKING_PRIORITY = { "fine_flour", "rye_flour" }

local function getLedger(ledger)
    return ledger or _G.LedgerController
end

---Records harvested grain in the virtualized ledger.
---@param variantId string|nil defaults to VariantRegistry.getDefaultVariant("grain")
---@param amount number|nil defaults to 1
---@param ledger? table optional LedgerController override
---@return boolean, string?
function ProductionChains.recordHarvest(variantId, amount, ledger)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local resolved = variantId or VariantRegistry.getDefaultVariant("grain")
    if VariantRegistry.getCategory(resolved) ~= "grain" then
        return false, "invalid_grain_variant"
    end
    local qty = amount or 1
    return target:deposit(resolved, qty)
end

---Records gathered base resources (meat, apples, cheese, timber, stone) in the virtualized ledger.
---@param variantId string
---@param amount number|nil defaults to 1
---@param ledger? table optional LedgerController override
---@return boolean, string?
function ProductionChains.recordGather(variantId, amount, ledger)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    if type(variantId) ~= "string" or not VariantRegistry.hasVariant(variantId) then
        return false, "unknown_variant"
    end
    local qty = amount or 1
    if type(qty) ~= "number" or qty <= 0 or qty ~= qty or qty == math.huge then
        return false, "invalid_amount"
    end
    return target:deposit(variantId, qty)
end

---Atomically mills grain into flour in the virtualized ledger.
---@param preferredGrain string|nil optional specific grain variant
---@param batches number|nil defaults to 1
---@param ledger? table optional LedgerController override
---@return boolean, string?, string? ok, sourceGrainOrErr, outputFlour
function ProductionChains.millGrain(preferredGrain, batches, ledger)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local count = batches or 1
    if type(count) ~= "number" or count <= 0 or count ~= count or count == math.huge then
        return false, "invalid_amount"
    end

    local chosenGrain = nil
    if preferredGrain then
        local recipe = MILLING_RECIPES[preferredGrain]
        if not recipe then
            return false, "unknown_milling_recipe"
        end
        if target:getBalance(preferredGrain) >= (recipe.inputQty * count) then
            chosenGrain = preferredGrain
        else
            return false, "insufficient_balance"
        end
    else
        for _, candidate in ipairs(MILLING_PRIORITY) do
            local recipe = MILLING_RECIPES[candidate]
            if target:getBalance(candidate) >= (recipe.inputQty * count) then
                chosenGrain = candidate
                break
            end
        end
    end

    if not chosenGrain then
        return false, "insufficient_balance"
    end

    local recipe = MILLING_RECIPES[chosenGrain]
    local ok, err = target:convert(
        { [chosenGrain] = recipe.inputQty * count },
        { [recipe.output] = recipe.outputQty * count }
    )
    if not ok then
        return false, err
    end
    return true, chosenGrain, recipe.output
end

---Atomically bakes flour into bread in the virtualized ledger.
---If `allowLegacyFallback` is true and no flour exists in the ledger, deposits default rye_bread
---so physical Baker units on legacy saves keep the ledger synchronized.
---@param preferredFlour string|nil optional specific flour variant
---@param batches number|nil defaults to 1
---@param allowLegacyFallback boolean|nil
---@param ledger? table optional LedgerController override
---@return boolean, string?, string?, number? ok, sourceFlourOrErr, outputBread, loavesProduced
function ProductionChains.bakeBread(preferredFlour, batches, allowLegacyFallback, ledger, maxLoaves)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local count = batches or 1
    if type(count) ~= "number" or count <= 0 or count ~= count or count == math.huge then
        return false, "invalid_amount"
    end

    local chosenFlour = nil
    if preferredFlour then
        local recipe = BAKING_RECIPES[preferredFlour]
        if not recipe then
            return false, "unknown_baking_recipe"
        end
        if target:getBalance(preferredFlour) >= (recipe.inputQty * count) then
            chosenFlour = preferredFlour
        else
            return false, "insufficient_balance"
        end
    else
        for _, candidate in ipairs(BAKING_PRIORITY) do
            local recipe = BAKING_RECIPES[candidate]
            if target:getBalance(candidate) >= (recipe.inputQty * count) then
                chosenFlour = candidate
                break
            end
        end
    end

    if not chosenFlour then
        if allowLegacyFallback then
            local fallbackQty = ProductionChains.BREAD_LOAVES_PER_FLOUR * count
            if type(maxLoaves) == "number" and maxLoaves >= 0 then
                fallbackQty = math.min(fallbackQty, maxLoaves)
            end
            if fallbackQty <= 0 then
                return false, "capacity_exceeded"
            end
            local ok, err = target:deposit("rye_bread", fallbackQty)
            if not ok then
                return false, err
            end
            return true, nil, "rye_bread", fallbackQty
        end
        return false, "insufficient_balance"
    end

    local recipe = BAKING_RECIPES[chosenFlour]
    local loaves = recipe.outputQty * count
    if type(maxLoaves) == "number" and maxLoaves >= 0 then
        loaves = math.min(loaves, maxLoaves)
    end
    if loaves <= 0 then
        return false, "capacity_exceeded"
    end
    local ok, err = target:convert(
        { [chosenFlour] = recipe.inputQty * count },
        { [recipe.output] = loaves }
    )
    if not ok then
        return false, err
    end
    return true, chosenFlour, recipe.output, loaves
end

---Brews ale in the virtualized ledger:
---When sufficient `barley` is available, atomically converts barley -> `strong_ale`.
---Otherwise (if `requireBarley` is not true), deposits `small_ale` (hops-only legacy brew).
---@param batches number|nil defaults to 1
---@param requireBarley boolean|nil if true, fails with "insufficient_balance" when barley is absent
---@param ledger? table optional LedgerController override
---@return boolean, string?, boolean? ok, outputAleOrErr, usedBarley
function ProductionChains.brewAle(batches, requireBarley, ledger)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local count = batches or 1
    if type(count) ~= "number" or count <= 0 or count ~= count or count == math.huge then
        return false, "invalid_amount"
    end

    if target:getBalance("barley") >= count then
        local ok, err = target:convert({ barley = count }, { strong_ale = count })
        if not ok then
            return false, err
        end
        return true, "strong_ale", true
    end

    if requireBarley then
        return false, "insufficient_balance"
    end

    local ok, err = target:deposit("small_ale", count)
    if not ok then
        return false, err
    end
    return true, "small_ale", false
end

---Consumes ale from the virtualized ledger for an Inn, preferring highest-morale variants.
---@param amount number|nil defaults to 1
---@param ledger? table optional LedgerController override
---@return boolean, table|string, table? ok, consumedOrErr, modifiers
function ProductionChains.serveAle(amount, ledger)
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local qty = amount or 1
    return target:consumeCategory("ale", qty, "highest_morale")
end

return ProductionChains
