local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")

local VariantRegistry = {}

local BUILTIN_CATEGORIES = {
    "grain",
    "flour",
    "bread",
    "meat",
    "apples",
    "cheese",
    "ale",
    "timber",
    "stone",
}

local BUILTIN_DEFAULT_VARIANTS = {
    grain = "rye",
    flour = "rye_flour",
    bread = "rye_bread",
    meat = "venison",
    apples = "orchard_apples",
    cheese = "farm_cheese",
    ale = "small_ale",
    timber = "pine_timber",
    stone = "fieldstone",
}

local BUILTIN_VARIANTS = {
    -- Grain variants (virtualized over physical RESOURCES.wheat)
    rye = {
        id = "rye",
        name = "Rye",
        category = "grain",
        physicalResource = RESOURCES.wheat,
        baseValue = 3,
        nutrition = 0.85,
        morale = -0.2,
        productivity = 0.0,
        spoilageRate = 0.015,
        plantable = true,
        tint = { 0.76, 0.65, 0.45, 1 },
    },
    barley = {
        id = "barley",
        name = "Barley",
        category = "grain",
        physicalResource = RESOURCES.wheat,
        baseValue = 4,
        nutrition = 0.9,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.018,
        plantable = true,
        tint = { 0.88, 0.78, 0.48, 1 },
    },
    fine_wheat = {
        id = "fine_wheat",
        name = "Fine Wheat",
        category = "grain",
        physicalResource = RESOURCES.wheat,
        baseValue = 6,
        nutrition = 1.15,
        morale = 0.4,
        productivity = 0.05,
        spoilageRate = 0.025,
        plantable = true,
        tint = { 0.98, 0.88, 0.56, 1 },
    },

    -- Flour variants (virtualized over physical RESOURCES.flour)
    rye_flour = {
        id = "rye_flour",
        name = "Rye Flour",
        category = "flour",
        physicalResource = RESOURCES.flour,
        baseValue = 5,
        nutrition = 0.9,
        morale = -0.1,
        productivity = 0.0,
        spoilageRate = 0.02,
        tint = { 0.78, 0.70, 0.56, 1 },
    },
    fine_flour = {
        id = "fine_flour",
        name = "Fine Flour",
        category = "flour",
        physicalResource = RESOURCES.flour,
        baseValue = 9,
        nutrition = 1.2,
        morale = 0.5,
        productivity = 0.05,
        spoilageRate = 0.03,
        tint = { 0.98, 0.96, 0.88, 1 },
    },

    -- Bread variants (virtualized over physical FOOD.bread)
    rye_bread = {
        id = "rye_bread",
        name = "Rye Bread",
        category = "bread",
        physicalResource = FOOD.bread,
        baseValue = 7,
        nutrition = 1.0,
        morale = 0.0,
        productivity = 0.02,
        spoilageRate = 0.04,
        tint = { 0.72, 0.55, 0.36, 1 },
    },
    white_bread = {
        id = "white_bread",
        name = "White Bread",
        category = "bread",
        physicalResource = FOOD.bread,
        baseValue = 12,
        nutrition = 1.3,
        morale = 1.0,
        productivity = 0.08,
        spoilageRate = 0.07,
        tint = { 0.98, 0.89, 0.68, 1 },
    },
    venison = {
        id = "venison",
        name = "Venison",
        category = "meat",
        physicalResource = FOOD.meat,
        baseValue = 10,
        nutrition = 1.2,
        morale = 0.6,
        productivity = 0.02,
        spoilageRate = 0.07,
        tint = { 0.78, 0.36, 0.30, 1 },
    },
    orchard_apples = {
        id = "orchard_apples",
        name = "Orchard Apples",
        category = "apples",
        physicalResource = FOOD.apples,
        baseValue = 6,
        nutrition = 0.9,
        morale = 0.3,
        productivity = 0.01,
        spoilageRate = 0.05,
        tint = { 0.86, 0.28, 0.24, 1 },
    },
    farm_cheese = {
        id = "farm_cheese",
        name = "Farm Cheese",
        category = "cheese",
        physicalResource = FOOD.cheese,
        baseValue = 9,
        nutrition = 1.1,
        morale = 0.5,
        productivity = 0.02,
        spoilageRate = 0.03,
        tint = { 0.95, 0.84, 0.38, 1 },
    },

    -- Ale variants (virtualized over physical RESOURCES.ale)
    small_ale = {
        id = "small_ale",
        name = "Small Ale",
        category = "ale",
        physicalResource = RESOURCES.ale,
        baseValue = 8,
        nutrition = 0.3,
        morale = 0.5,
        productivity = 0.03,
        spoilageRate = 0.03,
        tint = { 0.85, 0.72, 0.38, 1 },
    },
    strong_ale = {
        id = "strong_ale",
        name = "Strong Ale",
        category = "ale",
        physicalResource = RESOURCES.ale,
        baseValue = 15,
        nutrition = 0.4,
        morale = 1.5,
        productivity = 0.06,
        spoilageRate = 0.02,
        tint = { 0.74, 0.46, 0.18, 1 },
    },

    -- Timber variants (virtualized over physical RESOURCES.wood)
    pine_timber = {
        id = "pine_timber",
        name = "Pine Timber",
        category = "timber",
        physicalResource = RESOURCES.wood,
        baseValue = 4,
        nutrition = 0.0,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.0,
        tint = { 0.82, 0.68, 0.46, 1 },
    },
    oak_timber = {
        id = "oak_timber",
        name = "Oak Timber",
        category = "timber",
        physicalResource = RESOURCES.wood,
        baseValue = 9,
        nutrition = 0.0,
        morale = 0.1,
        productivity = 0.05,
        spoilageRate = 0.0,
        tint = { 0.62, 0.45, 0.28, 1 },
    },

    -- Stone variants (virtualized over physical RESOURCES.stone)
    fieldstone = {
        id = "fieldstone",
        name = "Fieldstone",
        category = "stone",
        physicalResource = RESOURCES.stone,
        baseValue = 6,
        nutrition = 0.0,
        morale = 0.0,
        productivity = 0.0,
        spoilageRate = 0.0,
        tint = { 0.72, 0.72, 0.70, 1 },
    },
    ashlar_stone = {
        id = "ashlar_stone",
        name = "Ashlar Stone",
        category = "stone",
        physicalResource = RESOURCES.stone,
        baseValue = 14,
        nutrition = 0.0,
        morale = 0.2,
        productivity = 0.08,
        spoilageRate = 0.0,
        tint = { 0.86, 0.85, 0.80, 1 },
    },
}

local variants = {}
local categoryIndex = {}
local categoryOrder = {}
local defaultVariants = {}
local resetHooks = {}

local function cloneTint(tint)
    if type(tint) ~= "table" then
        return { 1, 1, 1, 1 }
    end
    return {
        tint[1] or 1,
        tint[2] or 1,
        tint[3] or 1,
        tint[4] or 1,
    }
end

local function cloneVariant(def)
    local copy = {
        id = def.id,
        name = def.name,
        category = def.category,
        physicalResource = def.physicalResource,
        baseValue = def.baseValue,
        nutrition = def.nutrition,
        morale = def.morale,
        productivity = def.productivity,
        spoilageRate = def.spoilageRate,
        tint = cloneTint(def.tint),
    }
    if def.plantable == true then
        copy.plantable = true
    end
    return copy
end

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function ensureCategory(category)
    if not categoryIndex[category] then
        categoryIndex[category] = {}
        categoryOrder[#categoryOrder + 1] = category
    end
end

local function insertVariant(variantId, def)
    ensureCategory(def.category)
    local existed = variants[variantId] ~= nil
    if existed and variants[variantId].category ~= def.category then
        local oldList = categoryIndex[variants[variantId].category]
        if oldList then
            for i = #oldList, 1, -1 do
                if oldList[i] == variantId then
                    table.remove(oldList, i)
                end
            end
        end
        existed = false
    end

    local entry = cloneVariant(def)
    entry.id = variantId
    variants[variantId] = entry

    if not existed then
        local list = categoryIndex[def.category]
        list[#list + 1] = variantId
    end

    if not defaultVariants[def.category] then
        defaultVariants[def.category] = variantId
    end
end

---Registers a hook invoked after `VariantRegistry.reset(...)` restores built-ins.
---@param fn function
function VariantRegistry.registerResetHook(fn)
    if type(fn) ~= "function" then
        return
    end
    for _, existing in ipairs(resetHooks) do
        if existing == fn then
            return
        end
    end
    resetHooks[#resetHooks + 1] = fn
end

---Returns true if `variantId` is one of the canonical built-in variants.
---@param variantId string
---@return boolean
function VariantRegistry.isBuiltin(variantId)
    return BUILTIN_VARIANTS[variantId] ~= nil
end

---Resets the registry back to canonical built-in resource variants.
---Pass `preserveCustom = true` (used by `State:destroy()`) to restore built-in
---definitions while keeping non-builtin custom/extension variants intact.
---@param preserveCustom? boolean|table
function VariantRegistry.reset(preserveCustom)
    local keepCustom = preserveCustom == true
        or (type(preserveCustom) == "table" and preserveCustom.preserveCustom == true)
    local preservedCustom = {}
    local preservedDefaults = {}
    if keepCustom then
        for _, cat in ipairs(categoryOrder) do
            local list = categoryIndex[cat]
            if list then
                for _, id in ipairs(list) do
                    if not BUILTIN_VARIANTS[id] and variants[id] then
                        preservedCustom[#preservedCustom + 1] = cloneVariant(variants[id])
                    end
                end
            end
            if not BUILTIN_DEFAULT_VARIANTS[cat] and defaultVariants[cat] then
                preservedDefaults[cat] = defaultVariants[cat]
            end
        end
    end

    variants = {}
    categoryIndex = {}
    categoryOrder = {}
    defaultVariants = {}

    for _, cat in ipairs(BUILTIN_CATEGORIES) do
        ensureCategory(cat)
    end
    for cat, defaultId in pairs(BUILTIN_DEFAULT_VARIANTS) do
        defaultVariants[cat] = defaultId
    end

    -- Insert in deterministic order per category
    local orderedIds = {
        "rye", "barley", "fine_wheat",
        "rye_flour", "fine_flour",
        "rye_bread", "white_bread",
        "venison", "orchard_apples", "farm_cheese",
        "small_ale", "strong_ale",
        "pine_timber", "oak_timber",
        "fieldstone", "ashlar_stone",
    }
    for _, id in ipairs(orderedIds) do
        insertVariant(id, BUILTIN_VARIANTS[id])
    end

    if keepCustom then
        for _, def in ipairs(preservedCustom) do
            insertVariant(def.id, def)
        end
        for cat, defaultId in pairs(preservedDefaults) do
            if variants[defaultId] then
                defaultVariants[cat] = defaultId
            end
        end
    end

    for _, hook in ipairs(resetHooks) do
        hook(keepCustom)
    end
end

---Registers or updates a variant definition.
---@param variantId string
---@param def table
---@return boolean, string?
function VariantRegistry.registerVariant(variantId, def)
    if type(variantId) ~= "string" or variantId == "" then
        return false, "invalid_variant_id"
    end
    if type(def) ~= "table" then
        return false, "invalid_definition"
    end
    if type(def.category) ~= "string" or def.category == "" then
        return false, "invalid_category"
    end
    local baseValue = def.baseValue ~= nil and def.baseValue or 0
    if not isFiniteNumber(baseValue) or baseValue < 0 then
        return false, "invalid_base_value"
    end
    local nutrition = def.nutrition ~= nil and def.nutrition or 0
    local morale = def.morale ~= nil and def.morale or 0
    local productivity = def.productivity ~= nil and def.productivity or 0
    local spoilageRate = def.spoilageRate ~= nil and def.spoilageRate or 0
    if not isFiniteNumber(nutrition) or not isFiniteNumber(morale)
        or not isFiniteNumber(productivity) or not isFiniteNumber(spoilageRate) or spoilageRate < 0 then
        return false, "invalid_modifiers"
    end

    insertVariant(variantId, {
        id = variantId,
        name = type(def.name) == "string" and def.name ~= "" and def.name or variantId,
        category = def.category,
        physicalResource = def.physicalResource,
        baseValue = baseValue,
        nutrition = nutrition,
        morale = morale,
        productivity = productivity,
        spoilageRate = spoilageRate,
        plantable = def.plantable == true,
        tint = def.tint,
    })

    if def.isDefault then
        defaultVariants[def.category] = variantId
    end
    return true
end

---Unregisters a variant by ID.
---@param variantId string
---@return boolean
function VariantRegistry.unregisterVariant(variantId)
    local existing = variants[variantId]
    if not existing then
        return false
    end
    local cat = existing.category
    variants[variantId] = nil
    local list = categoryIndex[cat]
    if list then
        for i = #list, 1, -1 do
            if list[i] == variantId then
                table.remove(list, i)
            end
        end
    end
    if defaultVariants[cat] == variantId then
        defaultVariants[cat] = list and list[1] or nil
    end
    return true
end

---Returns a copy of the variant metadata, or nil if unknown.
---@param variantId string
---@return table?
function VariantRegistry.getVariant(variantId)
    local def = variants[variantId]
    if not def then
        return nil
    end
    return cloneVariant(def)
end

---@param variantId string
---@return boolean
function VariantRegistry.hasVariant(variantId)
    return variants[variantId] ~= nil
end

---@param variantId string
---@return string?
function VariantRegistry.getCategory(variantId)
    local def = variants[variantId]
    return def and def.category or nil
end

---@param variantId string
---@return string?
function VariantRegistry.getPhysicalResource(variantId)
    local def = variants[variantId]
    return def and def.physicalResource or nil
end

---@param category string
---@return string?
function VariantRegistry.getDefaultVariant(category)
    return defaultVariants[category]
end

---Returns an ordered array of variant definitions belonging to a category.
---@param category string
---@return table[]
function VariantRegistry.getVariantsByCategory(category)
    local result = {}
    local list = categoryIndex[category]
    if not list then
        return result
    end
    for _, id in ipairs(list) do
        local def = variants[id]
        if def then
            result[#result + 1] = cloneVariant(def)
        end
    end
    return result
end

---Returns an ordered array of plantable grain variant definitions.
---@return table[]
function VariantRegistry.getPlantableGrainVariants()
    local result = {}
    local list = categoryIndex["grain"]
    if not list then
        return result
    end
    for _, id in ipairs(list) do
        local def = variants[id]
        if def and def.plantable == true then
            result[#result + 1] = cloneVariant(def)
        end
    end
    return result
end

---Returns an ordered array of registered category names.
---@return string[]
function VariantRegistry.getCategories()
    local result = {}
    for _, cat in ipairs(categoryOrder) do
        if categoryIndex[cat] and #categoryIndex[cat] > 0 then
            result[#result + 1] = cat
        end
    end
    return result
end

---Aggregates quantity-weighted gameplay modifiers across a map of { [variantId] = qty }.
---@param variantCounts table<string, number>
---@return table
function VariantRegistry.aggregateModifiers(variantCounts)
    local totalQty = 0
    local totalValue = 0
    local nutritionSum = 0
    local moraleSum = 0
    local productivitySum = 0
    local spoilageSum = 0
    local distinctCount = 0

    if type(variantCounts) == "table" then
        for variantId, qty in pairs(variantCounts) do
            local def = variants[variantId]
            if def and isFiniteNumber(qty) and qty > 0 then
                totalQty = totalQty + qty
                totalValue = totalValue + (def.baseValue * qty)
                nutritionSum = nutritionSum + (def.nutrition * qty)
                moraleSum = moraleSum + (def.morale * qty)
                productivitySum = productivitySum + (def.productivity * qty)
                spoilageSum = spoilageSum + (def.spoilageRate * qty)
                distinctCount = distinctCount + 1
            end
        end
    end

    if totalQty <= 0 then
        return {
            totalQuantity = 0,
            totalBaseValue = 0,
            weightedNutrition = 0,
            weightedMorale = 0,
            weightedProductivity = 0,
            weightedSpoilageRate = 0,
            distinctCount = 0,
        }
    end

    return {
        totalQuantity = totalQty,
        totalBaseValue = totalValue,
        weightedNutrition = nutritionSum / totalQty,
        weightedMorale = moraleSum / totalQty,
        weightedProductivity = productivitySum / totalQty,
        weightedSpoilageRate = spoilageSum / totalQty,
        distinctCount = distinctCount,
    }
end

VariantRegistry.reset()

return VariantRegistry
