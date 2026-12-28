local EconomyText = {}

local FALLBACKS = {
    fiefs = {
        vale_do_trigo = "Wheatvale",
        abadia_dourada = "Golden Abbey",
        porto_cinza = "Greyport",
    },
    variants = {
        rye = "Rye",
        barley = "Barley",
        fine_wheat = "Fine Wheat",
        dried_grain = "Dried Grain",
        rye_flour = "Rye Flour",
        fine_flour = "Fine Flour",
        rye_bread = "Rye Bread",
        white_bread = "White Bread",
        hardtack = "Hardtack",
        venison = "Venison",
        orchard_apples = "Orchard Apples",
        farm_cheese = "Farm Cheese",
        small_ale = "Small Ale",
        strong_ale = "Strong Ale",
        spiced_ale = "Spiced Ale",
        pine_timber = "Pine Timber",
        oak_timber = "Oak Timber",
        fieldstone = "Fieldstone",
        ashlar_stone = "Ashlar Stone",
        flax_fiber = "Flax Fiber",
        linen_cloth = "Linen Cloth",
        turnips = "Turnips",
        carrots = "Carrots",
        raw_wool = "Raw Wool",
        wool_cloth = "Wool Cloth",
        honeycomb = "Honeycomb",
        honey = "Honey",
        beeswax = "Beeswax",
    },
    categories = {
        grain = "Grain",
        flour = "Flour",
        bread = "Bread",
        meat = "Meat",
        apples = "Apples",
        cheese = "Cheese",
        ale = "Ale",
        timber = "Timber",
        stone = "Stone",
        flax = "Flax",
        cloth = "Cloth",
        roots = "Roots",
        sheep = "Sheep",
        bees = "Bees",
        wax = "Wax",
    },
    biomes = {
        grasslands = "Temperate Grasslands",
        river_valley = "River Valley",
        highlands = "Rocky Highlands",
        marshland = "Lowland Marsh",
    },
    seasons = {
        Spring = "Spring",
        Summer = "Summer",
        Autumn = "Autumn",
        Winter = "Winter",
    },
    levies = {
        scheduledLabel = "Royal Levy (Year %d)",
        defaultLabel = "Royal Levy #%d",
        keepShortcut = "Royal Levies",
        keepShortcutActive = "Royal Levies (%d)",
        noneActive = "No active royal levies.",
        overdue = "OVERDUE",
        monthsLeft = "%dm left",
        fulfill = "Fulfill",
        fulfilled = "Levy fulfilled",
        overduePenalty = "Overdue Penalty: -%d popularity / %s",
        cadenceMonth = "month",
        graceWarning = "Grace Warning: Levy due next month",
        alertOverdue = "Levy Overdue (%d)!",
        alertDueSoon = "Levy Due Next Month!",
        alertDue = "Royal Levy Due (%d)",
    },
    errors = {
        market_required = "Build a Market to trade",
        insufficient_gold = "Insufficient gold",
        insufficient_balance = "Insufficient goods",
        insufficient_fief_stock = "Fief out of stock",
        capacity_exceeded = "Ledger capacity full",
        storage_full = "Stockpile or Granary is full",
        missing_context = "Missing game state",
        unknown_fief = "Unknown fief",
        unknown_variant = "Unknown variant",
        unknown_levy = "Levy not found",
        already_fulfilled = "Levy already fulfilled",
        game_paused = "Game is paused",
    },
}

local function getEconomyTable()
    local lc = package.loaded["objects.Controllers.LanguageController"]
    if not lc then
        local ok, loaded = pcall(require, "objects.Controllers.LanguageController")
        if ok then
            lc = loaded
        end
    end
    local lines = lc and lc.lines
    if type(lines) == "table" and type(lines.economy) == "table" then
        return lines.economy
    end
    return nil
end

local function lookupPath(root, keyPath)
    if type(root) ~= "table" or type(keyPath) ~= "string" or keyPath == "" then
        return nil
    end
    local current = root
    for segment in string.gmatch(keyPath, "[^%.]+") do
        if type(current) ~= "table" then
            return nil
        end
        current = current[segment]
    end
    if type(current) == "string" and current ~= "" then
        return current
    end
    return nil
end

---Reads a localized string from `LanguageController.lines.economy.<keyPath>` dynamically.
---@param keyPath string dot-separated path under `economy` (or prefixed with `economy.`)
---@param fallback? string fallback if neither active locale nor fallback table has an entry
---@return string
function EconomyText.get(keyPath, fallback)
    if type(keyPath) ~= "string" or keyPath == "" then
        return fallback or ""
    end
    local cleanPath = keyPath
    if cleanPath:sub(1, 8) == "economy." then
        cleanPath = cleanPath:sub(9)
    end
    local localized = lookupPath(getEconomyTable(), cleanPath)
    if localized ~= nil then
        return localized
    end
    if fallback ~= nil then
        return fallback
    end
    local fb = lookupPath(FALLBACKS, cleanPath)
    if fb ~= nil then
        return fb
    end
    return cleanPath
end

---Formats a localized string template safely via `string.format`.
---@param keyPath string
---@param fallback string|nil
---@param ... any
---@return string
function EconomyText.format(keyPath, fallback, ...)
    local template = EconomyText.get(keyPath, fallback)
    local ok, formatted = pcall(string.format, template, ...)
    if ok then
        return formatted
    end
    if type(fallback) == "string" then
        local okFb, fbFormatted = pcall(string.format, fallback, ...)
        if okFb then
            return fbFormatted
        end
    end
    return tostring(template)
end

---@param fiefId string
---@return string
function EconomyText.fiefName(fiefId)
    if type(fiefId) ~= "string" then
        return ""
    end
    local fb = FALLBACKS.fiefs[fiefId] or fiefId
    return EconomyText.get("fiefs." .. fiefId, fb)
end

---@param variantId string
---@return string
function EconomyText.variantName(variantId)
    if type(variantId) ~= "string" then
        return ""
    end
    local localized = lookupPath(getEconomyTable(), "variants." .. variantId)
    if localized ~= nil then
        return localized
    end
    local fb = FALLBACKS.variants[variantId]
    if fb ~= nil then
        return fb
    end
    local okVr, VariantRegistry = pcall(require, "objects.Economy.VariantRegistry")
    if okVr and VariantRegistry and VariantRegistry.getVariant then
        local def = VariantRegistry.getVariant(variantId)
        if def and type(def.name) == "string" and def.name ~= "" then
            return def.name
        end
    end
    return variantId
end

---@param category string
---@return string
function EconomyText.categoryName(category)
    if type(category) ~= "string" then
        return ""
    end
    local fb = FALLBACKS.categories[category] or category
    return EconomyText.get("categories." .. category, fb)
end

---@param biomeId string
---@return string
function EconomyText.biomeName(biomeId)
    if type(biomeId) ~= "string" then
        return ""
    end
    local fb = FALLBACKS.biomes[biomeId] or biomeId
    return EconomyText.get("biomes." .. biomeId, fb)
end

---@param seasonId string
---@return string
function EconomyText.seasonName(seasonId)
    if type(seasonId) ~= "string" then
        return ""
    end
    local fb = FALLBACKS.seasons[seasonId] or seasonId
    return EconomyText.get("seasons." .. seasonId, fb)
end

---@param errCode string
---@return string
function EconomyText.errorMessage(errCode)
    local key = tostring(errCode or "")
    local fb = FALLBACKS.errors[key] or key
    return EconomyText.get("errors." .. key, fb)
end

return EconomyText
