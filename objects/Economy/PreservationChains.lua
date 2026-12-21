local VariantRegistry = require("objects.Economy.VariantRegistry")
local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")

local PreservationChains = {}

local PRESERVED_VARIANTS = {
    dried_grain = {
        name = "Dried Grain",
        category = "grain",
        physicalResource = RESOURCES.wheat,
        baseValue = 6,
        nutrition = 0.9,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.002,
        tint = { 0.80, 0.72, 0.50, 1 },
    },
    hardtack = {
        name = "Hardtack",
        category = "bread",
        physicalResource = FOOD.bread,
        baseValue = 9,
        nutrition = 0.95,
        morale = -0.25,
        productivity = 0.01,
        spoilageRate = 0.004,
        tint = { 0.68, 0.58, 0.42, 1 },
    },
    spiced_ale = {
        name = "Spiced Ale",
        category = "ale",
        physicalResource = RESOURCES.ale,
        baseValue = 18,
        nutrition = 0.35,
        morale = 1.6,
        productivity = 0.05,
        spoilageRate = 0.003,
        tint = { 0.66, 0.38, 0.16, 1 },
    },
}

local function getLedger(ledger)
    return ledger or _G.LedgerController
end

local function isValidBatch(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

---Registers preservation variants in VariantRegistry (idempotent).
function PreservationChains.registerVariants()
    for variantId, def in pairs(PRESERVED_VARIANTS) do
        if not VariantRegistry.hasVariant(variantId) then
            VariantRegistry.registerVariant(variantId, def)
        end
    end
end

---Atomically dries grain (`rye`, `barley`, or `fine_wheat`) into low-spoilage `dried_grain`.
---@param sourceVariant string|nil defaults to "rye"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.dryGrain(sourceVariant, amount, ledger)
    PreservationChains.registerVariants()
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local src = sourceVariant or "rye"
    if src == "dried_grain" or VariantRegistry.getCategory(src) ~= "grain" then
        return false, "invalid_source_variant"
    end
    local qty = amount or 1
    if not isValidBatch(qty) then
        return false, "invalid_amount"
    end
    return target:convert({ [src] = qty }, { dried_grain = qty })
end

---Atomically bakes/preserves bread (`rye_bread` or `white_bread`) into low-spoilage `hardtack`.
---@param sourceVariant string|nil defaults to "rye_bread"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.bakeHardtack(sourceVariant, amount, ledger)
    PreservationChains.registerVariants()
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local src = sourceVariant or "rye_bread"
    if src == "hardtack" or VariantRegistry.getCategory(src) ~= "bread" then
        return false, "invalid_source_variant"
    end
    local qty = amount or 1
    if not isValidBatch(qty) then
        return false, "invalid_amount"
    end
    return target:convert({ [src] = qty }, { hardtack = qty })
end

---Atomically ages/spices ale (`small_ale` or `strong_ale`) into low-spoilage `spiced_ale`.
---@param sourceVariant string|nil defaults to "strong_ale"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.spiceAle(sourceVariant, amount, ledger)
    PreservationChains.registerVariants()
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local src = sourceVariant or "strong_ale"
    if src == "spiced_ale" or VariantRegistry.getCategory(src) ~= "ale" then
        return false, "invalid_source_variant"
    end
    local qty = amount or 1
    if not isValidBatch(qty) then
        return false, "invalid_amount"
    end
    return target:convert({ [src] = qty }, { spiced_ale = qty })
end

PreservationChains.registerVariants()

return PreservationChains
