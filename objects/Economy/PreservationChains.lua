local VariantRegistry = require("objects.Economy.VariantRegistry")
local EconomyConfig = require("objects.Economy.EconomyConfig")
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

---Registers all preservation variants in VariantRegistry (idempotent, opt-in for tests).
function PreservationChains.registerVariants()
    for variantId, def in pairs(PRESERVED_VARIANTS) do
        if not VariantRegistry.hasVariant(variantId) then
            VariantRegistry.registerVariant(variantId, def)
        end
    end
end

---Registers live-enabled preservation variants (`hardtack`, `spiced_ale`, and `dried_grain` only if enabled).
function PreservationChains.registerEnabledVariants()
    for _, variantId in ipairs({ "hardtack", "spiced_ale" }) do
        if not VariantRegistry.hasVariant(variantId) then
            VariantRegistry.registerVariant(variantId, PRESERVED_VARIANTS[variantId])
        end
    end
    if EconomyConfig.isDriedGrainEnabled() then
        if not VariantRegistry.hasVariant("dried_grain") then
            VariantRegistry.registerVariant("dried_grain", PRESERVED_VARIANTS.dried_grain)
        end
    else
        VariantRegistry.unregisterVariant("dried_grain")
    end
end

local function convertPreserved(category, defaultSource, targetVariant, sourceVariant, amount, ledger)
    if not VariantRegistry.hasVariant(targetVariant) then
        if targetVariant == "dried_grain" and not EconomyConfig.isDriedGrainEnabled() then
            return false, "feature_disabled"
        end
        VariantRegistry.registerVariant(targetVariant, PRESERVED_VARIANTS[targetVariant])
    end
    local target = getLedger(ledger)
    if not target then
        return false, "no_ledger"
    end
    local src = sourceVariant or defaultSource
    if src == targetVariant or VariantRegistry.getCategory(src) ~= category then
        return false, "invalid_source_variant"
    end
    local qty = amount or 1
    if not isValidBatch(qty) then
        return false, "invalid_amount"
    end
    return target:convert({ [src] = qty }, { [targetVariant] = qty })
end

---Atomically dries grain (`rye`, `barley`, or `fine_wheat`) into low-spoilage `dried_grain`.
---@param sourceVariant string|nil defaults to "rye"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.dryGrain(sourceVariant, amount, ledger)
    return convertPreserved("grain", "rye", "dried_grain", sourceVariant, amount, ledger)
end

---Atomically bakes/preserves bread (`rye_bread` or `white_bread`) into low-spoilage `hardtack`.
---@param sourceVariant string|nil defaults to "rye_bread"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.bakeHardtack(sourceVariant, amount, ledger)
    return convertPreserved("bread", "rye_bread", "hardtack", sourceVariant, amount, ledger)
end

---Atomically ages/spices ale (`small_ale` or `strong_ale`) into low-spoilage `spiced_ale`.
---@param sourceVariant string|nil defaults to "strong_ale"
---@param amount number|nil defaults to 1
---@param ledger? table
---@return boolean, string?
function PreservationChains.spiceAle(sourceVariant, amount, ledger)
    return convertPreserved("ale", "strong_ale", "spiced_ale", sourceVariant, amount, ledger)
end

VariantRegistry.registerResetHook(PreservationChains.registerEnabledVariants)
EconomyConfig.registerChangeHook(PreservationChains.registerEnabledVariants)
PreservationChains.registerEnabledVariants()

return PreservationChains
