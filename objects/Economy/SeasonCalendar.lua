local SeasonCalendar = {}

SeasonCalendar.SEASONS = {
    "Spring",
    "Summer",
    "Autumn",
    "Winter",
}

local SEASON_CONFIG = {
    Spring = {
        id = "Spring",
        months = { 3, 4, 5 },
        yieldMultiplier = 1.0,
        spoilageMultiplier = 0.9,
        description = "Planting season with mild weather.",
    },
    Summer = {
        id = "Summer",
        months = { 6, 7, 8 },
        yieldMultiplier = 1.15,
        spoilageMultiplier = 1.5,
        description = "Peak growth, but heat accelerates food spoilage.",
    },
    Autumn = {
        id = "Autumn",
        months = { 9, 10, 11 },
        yieldMultiplier = 1.25,
        spoilageMultiplier = 1.0,
        description = "Harvest season with abundant yields.",
    },
    Winter = {
        id = "Winter",
        months = { 12, 1, 2 },
        yieldMultiplier = 0.45,
        spoilageMultiplier = 0.35,
        description = "Cold slows growth dramatically, but preserves stored food.",
    },
}

local MONTH_TO_SEASON = {
    [1] = "Winter",
    [2] = "Winter",
    [3] = "Spring",
    [4] = "Spring",
    [5] = "Spring",
    [6] = "Summer",
    [7] = "Summer",
    [8] = "Summer",
    [9] = "Autumn",
    [10] = "Autumn",
    [11] = "Autumn",
    [12] = "Winter",
}

local SHOCK_DEFINITIONS = {
    none = {
        id = "none",
        label = "Normal Season",
        yieldDelta = 0.0,
        spoilageDelta = 0.0,
    },
    late_frost = {
        id = "late_frost",
        label = "Late Frost",
        yieldDelta = -0.35,
        spoilageDelta = -0.2,
        seasons = { Spring = true },
    },
    summer_drought = {
        id = "summer_drought",
        label = "Summer Drought",
        yieldDelta = -0.30,
        spoilageDelta = 0.35,
        seasons = { Summer = true },
    },
    bumper_harvest = {
        id = "bumper_harvest",
        label = "Bumper Harvest",
        yieldDelta = 0.35,
        spoilageDelta = 0.0,
        seasons = { Autumn = true },
    },
    harsh_winter = {
        id = "harsh_winter",
        label = "Harsh Winter",
        yieldDelta = -0.25,
        spoilageDelta = -0.2,
        seasons = { Winter = true },
    },
}

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

---@param month number 1..12
---@return string "Spring" | "Summer" | "Autumn" | "Winter"
function SeasonCalendar.getSeasonForMonth(month)
    local m = tonumber(month) or 1
    m = ((math.floor(m) - 1) % 12) + 1
    return MONTH_TO_SEASON[m] or "Winter"
end

---@param seasonId string
---@return boolean
function SeasonCalendar.isGrowingSeason(seasonId)
    return seasonId ~= "Winter"
end

---@param seasonId string
---@return table?
function SeasonCalendar.getSeasonConfig(seasonId)
    local cfg = SEASON_CONFIG[seasonId]
    if not cfg then
        return nil
    end
    return {
        id = cfg.id,
        yieldMultiplier = cfg.yieldMultiplier,
        spoilageMultiplier = cfg.spoilageMultiplier,
        description = cfg.description,
    }
end

---@param shockId string
---@return table?
function SeasonCalendar.getShockDefinition(shockId)
    local def = SHOCK_DEFINITIONS[shockId]
    if not def then
        return nil
    end
    return {
        id = def.id,
        label = def.label,
        yieldDelta = def.yieldDelta,
        spoilageDelta = def.spoilageDelta,
    }
end

---@param month number
---@param shockId string|nil
---@return number
function SeasonCalendar.getYieldMultiplier(month, shockId)
    local seasonId = SeasonCalendar.getSeasonForMonth(month)
    local cfg = SEASON_CONFIG[seasonId]
    local base = cfg and cfg.yieldMultiplier or 1.0
    local shock = shockId and SHOCK_DEFINITIONS[shockId] or nil
    if shock and (not shock.seasons or shock.seasons[seasonId]) then
        return clamp(base + shock.yieldDelta, 0.1, 2.0)
    end
    return base
end

---@param month number
---@param shockId string|nil
---@return number
function SeasonCalendar.getSpoilageMultiplier(month, shockId)
    local seasonId = SeasonCalendar.getSeasonForMonth(month)
    local cfg = SEASON_CONFIG[seasonId]
    local base = cfg and cfg.spoilageMultiplier or 1.0
    local shock = shockId and SHOCK_DEFINITIONS[shockId] or nil
    if shock and (not shock.seasons or shock.seasons[seasonId]) then
        return clamp(base + shock.spoilageDelta, 0.1, 3.0)
    end
    return base
end

---@param shockId string
---@param seasonId string
---@return boolean
function SeasonCalendar.isShockValidForSeason(shockId, seasonId)
    local def = SHOCK_DEFINITIONS[shockId]
    if not def then
        return false
    end
    if not def.seasons then
        return true
    end
    return def.seasons[seasonId] == true
end

return SeasonCalendar
