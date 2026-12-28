local VariantRegistry = require("objects.Economy.VariantRegistry")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")

local ExtendedChains = {}

local EXTENDED_VARIANTS = {
    -- Flax chain
    flax_fiber = {
        name = "Flax Fiber",
        category = "flax",
        physicalResource = RESOURCES.wheat,
        baseValue = 5,
        nutrition = 0.0,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.005,
        tint = { 0.72, 0.76, 0.52, 1 },
    },
    linen_cloth = {
        name = "Linen Cloth",
        category = "cloth",
        physicalResource = RESOURCES.wood,
        baseValue = 13,
        nutrition = 0.0,
        morale = 0.4,
        productivity = 0.04,
        spoilageRate = 0.0,
        tint = { 0.90, 0.88, 0.78, 1 },
    },

    -- Roots chain
    turnips = {
        name = "Turnips",
        category = "roots",
        physicalResource = FOOD.apples,
        baseValue = 3,
        nutrition = 0.8,
        morale = -0.1,
        productivity = 0.0,
        spoilageRate = 0.012,
        tint = { 0.82, 0.72, 0.78, 1 },
    },
    carrots = {
        name = "Carrots",
        category = "roots",
        physicalResource = FOOD.apples,
        baseValue = 4,
        nutrition = 0.95,
        morale = 0.2,
        productivity = 0.02,
        spoilageRate = 0.015,
        tint = { 0.92, 0.56, 0.22, 1 },
    },

    -- Sheep chain
    raw_wool = {
        name = "Raw Wool",
        category = "sheep",
        physicalResource = RESOURCES.wood,
        baseValue = 6,
        nutrition = 0.0,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.0,
        tint = { 0.88, 0.86, 0.80, 1 },
    },
    wool_cloth = {
        name = "Wool Cloth",
        category = "cloth",
        physicalResource = RESOURCES.wood,
        baseValue = 16,
        nutrition = 0.0,
        morale = 0.6,
        productivity = 0.05,
        spoilageRate = 0.0,
        tint = { 0.78, 0.74, 0.68, 1 },
    },

    -- Bees chain
    honeycomb = {
        name = "Honeycomb",
        category = "bees",
        physicalResource = FOOD.cheese,
        baseValue = 8,
        nutrition = 0.5,
        morale = 0.4,
        productivity = 0.02,
        spoilageRate = 0.004,
        tint = { 0.94, 0.78, 0.24, 1 },
    },
    honey = {
        name = "Honey",
        category = "bees",
        physicalResource = FOOD.cheese,
        baseValue = 15,
        nutrition = 0.6,
        morale = 1.2,
        productivity = 0.04,
        spoilageRate = 0.001,
        tint = { 0.96, 0.68, 0.14, 1 },
    },
    beeswax = {
        name = "Beeswax",
        category = "wax",
        physicalResource = RESOURCES.tar,
        baseValue = 11,
        nutrition = 0.0,
        morale = 0.2,
        productivity = 0.03,
        spoilageRate = 0.0,
        tint = { 0.88, 0.78, 0.40, 1 },
    },
}

local function getLedger(ledger)
    return ledger or _G.LedgerController
end

local function isValidBatch(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

---Idempotently registers all flax, roots, sheep, and bees variants (opt-in for tests).
function ExtendedChains.registerVariants()
    for id, def in pairs(EXTENDED_VARIANTS) do
        if not VariantRegistry.hasVariant(id) then
            VariantRegistry.registerVariant(id, def)
        end
    end
end

---Registers extended chain variants only when enabled by EconomyConfig; otherwise unregisters them.
function ExtendedChains.registerEnabledVariants()
    if EconomyConfig.isExtendedChainsEnabled() then
        ExtendedChains.registerVariants()
    else
        for id in pairs(EXTENDED_VARIANTS) do
            VariantRegistry.unregisterVariant(id)
        end
    end
end

local function ensureVariantsRegistered(requiredIds)
    for _, id in ipairs(requiredIds) do
        if not VariantRegistry.hasVariant(id) then
            if not EconomyConfig.isExtendedChainsEnabled() then
                return false
            end
            ExtendedChains.registerEnabledVariants()
            return true
        end
    end
    return true
end

---Weaves `flax_fiber` into `linen_cloth` (1:1 atomic conversion).
function ExtendedChains.weaveLinen(amount, ledger)
    if not ensureVariantsRegistered({ "flax_fiber", "linen_cloth" }) then
        return false, "feature_disabled"
    end
    local target = getLedger(ledger)
    if not target then return false, "no_ledger" end
    local qty = amount or 1
    if not isValidBatch(qty) then return false, "invalid_amount" end
    return target:convert({ flax_fiber = qty }, { linen_cloth = qty })
end

---Weaves `raw_wool` into `wool_cloth` (1:1 atomic conversion).
function ExtendedChains.weaveWool(amount, ledger)
    if not ensureVariantsRegistered({ "raw_wool", "wool_cloth" }) then
        return false, "feature_disabled"
    end
    local target = getLedger(ledger)
    if not target then return false, "no_ledger" end
    local qty = amount or 1
    if not isValidBatch(qty) then return false, "invalid_amount" end
    return target:convert({ raw_wool = qty }, { wool_cloth = qty })
end

---Refines `honeycomb` into `honey` and `beeswax` (1:1:1 atomic conversion).
function ExtendedChains.extractHoneyAndWax(amount, ledger)
    if not ensureVariantsRegistered({ "honeycomb", "honey", "beeswax" }) then
        return false, "feature_disabled"
    end
    local target = getLedger(ledger)
    if not target then return false, "no_ledger" end
    local qty = amount or 1
    if not isValidBatch(qty) then return false, "invalid_amount" end
    return target:convert({ honeycomb = qty }, { honey = qty, beeswax = qty })
end

VariantRegistry.registerResetHook(ExtendedChains.registerEnabledVariants)
EconomyConfig.registerChangeHook(ExtendedChains.registerEnabledVariants)
ExtendedChains.registerEnabledVariants()

return ExtendedChains
