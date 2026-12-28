-- Pure declarative biome, season calendar, weather shock, and agronomy catalog.
-- Zero _G access or side effects.

local Registry = require("src.core.registry")

local Biomes = {}

Biomes.ORDER = {
    "grasslands",
    "river_valley",
    "highlands",
    "marshland",
}

Biomes.REGISTRY = Registry.new("biome", Biomes.ORDER, { startId = 1 })

Biomes.DEFS = {
    grasslands = {
        id = Biomes.REGISTRY:requireId("grasslands"),
        slug = "grasslands",
        name = "Temperate Grasslands",
        baseFertility = 1.0,
        workerResilience = 1.0,
        droughtResistance = 0.85,
        favoredCategories = { "grain", "flax", "sheep" },
    },
    river_valley = {
        id = Biomes.REGISTRY:requireId("river_valley"),
        slug = "river_valley",
        name = "River Valley",
        baseFertility = 1.25,
        workerResilience = 0.95,
        droughtResistance = 1.15,
        favoredCategories = { "grain", "roots", "bees" },
    },
    highlands = {
        id = Biomes.REGISTRY:requireId("highlands"),
        slug = "highlands",
        name = "Rocky Highlands",
        baseFertility = 0.78,
        workerResilience = 1.15,
        droughtResistance = 0.95,
        favoredCategories = { "stone", "sheep", "timber" },
    },
    marshland = {
        id = Biomes.REGISTRY:requireId("marshland"),
        slug = "marshland",
        name = "Lowland Marsh",
        baseFertility = 0.92,
        workerResilience = 0.80,
        droughtResistance = 1.25,
        favoredCategories = { "flax", "roots", "bees" },
    },
}

Biomes.SEASONS = { "Spring", "Summer", "Autumn", "Winter" }
Biomes.SEASON_REGISTRY = Registry.new("season", Biomes.SEASONS, { startId = 1 })

Biomes.SEASON_DEFS = {
    Spring = {
        id = Biomes.SEASON_REGISTRY:requireId("Spring"),
        slug = "Spring",
        months = { 3, 4, 5 },
        yieldMultiplier = 1.0,
        spoilageMultiplier = 0.9,
        growing = true,
        description = "Planting season with mild weather.",
    },
    Summer = {
        id = Biomes.SEASON_REGISTRY:requireId("Summer"),
        slug = "Summer",
        months = { 6, 7, 8 },
        yieldMultiplier = 1.15,
        spoilageMultiplier = 1.5,
        growing = true,
        description = "Peak growth, but heat accelerates food spoilage.",
    },
    Autumn = {
        id = Biomes.SEASON_REGISTRY:requireId("Autumn"),
        slug = "Autumn",
        months = { 9, 10, 11 },
        yieldMultiplier = 1.25,
        spoilageMultiplier = 1.0,
        growing = true,
        description = "Harvest season with abundant yields.",
    },
    Winter = {
        id = Biomes.SEASON_REGISTRY:requireId("Winter"),
        slug = "Winter",
        months = { 12, 1, 2 },
        yieldMultiplier = 0.45,
        spoilageMultiplier = 0.35,
        growing = false,
        description = "Cold slows growth dramatically, but preserves stored food.",
    },
}

Biomes.MONTH_TO_SEASON = {
    [1] = "Winter", [2] = "Winter", [3] = "Spring", [4] = "Spring",
    [5] = "Spring", [6] = "Summer", [7] = "Summer", [8] = "Summer",
    [9] = "Autumn", [10] = "Autumn", [11] = "Autumn", [12] = "Winter",
}

Biomes.SHOCK_ORDER = {
    "none",
    "late_frost",
    "summer_drought",
    "bumper_harvest",
    "harsh_winter",
}
Biomes.SHOCK_REGISTRY = Registry.new("weather_shock", Biomes.SHOCK_ORDER, { startId = 0 })

Biomes.SHOCK_DEFS = {
    none = {
        id = Biomes.SHOCK_REGISTRY:requireId("none"),
        slug = "none",
        label = "Normal Season",
        yieldDelta = 0.0,
        spoilageDelta = 0.0,
    },
    late_frost = {
        id = Biomes.SHOCK_REGISTRY:requireId("late_frost"),
        slug = "late_frost",
        label = "Late Frost",
        yieldDelta = -0.35,
        spoilageDelta = -0.2,
        seasons = { Spring = true },
    },
    summer_drought = {
        id = Biomes.SHOCK_REGISTRY:requireId("summer_drought"),
        slug = "summer_drought",
        label = "Summer Drought",
        yieldDelta = -0.30,
        spoilageDelta = 0.35,
        seasons = { Summer = true },
    },
    bumper_harvest = {
        id = Biomes.SHOCK_REGISTRY:requireId("bumper_harvest"),
        slug = "bumper_harvest",
        label = "Bumper Harvest",
        yieldDelta = 0.35,
        spoilageDelta = 0.0,
        seasons = { Autumn = true },
    },
    harsh_winter = {
        id = Biomes.SHOCK_REGISTRY:requireId("harsh_winter"),
        slug = "harsh_winter",
        label = "Harsh Winter",
        yieldDelta = -0.25,
        spoilageDelta = -0.2,
        seasons = { Winter = true },
    },
}

Biomes.AGRONOMY = {
    minFertility = 0.35,
    maxFertility = 1.5,
    minYieldMult = 0.35,
    maxYieldMult = 2.0,
    sameFamilyPenaltyPerRepeat = 0.12,
    sameFamilyPenaltyFloor = 0.65,
    rotationBonus = 1.15,
    favoredCategoryMult = 1.10,
    repeatFertilityDrain = 0.08,
    rotationFertilityGain = 0.05,
    fallowRecoveryDefault = 0.12,
    fallowCapOffset = 0.15,
    cropFamilies = {
        rye = "grain",
        barley = "grain",
        fine_wheat = "grain",
        flax_fiber = "flax",
        turnips = "roots",
        carrots = "roots",
    },
}

function Biomes.getById(id)
    local slug = Biomes.REGISTRY:slug(id)
    return slug and Biomes.DEFS[slug] or nil
end

function Biomes.getBySlug(slug)
    return Biomes.DEFS[slug]
end

function Biomes.getSeasonForMonth(month)
    local m = ((math.floor(tonumber(month) or 1) - 1) % 12) + 1
    return Biomes.MONTH_TO_SEASON[m] or "Winter"
end

function Biomes.isCategoryFavored(biomeSlug, category)
    local def = Biomes.DEFS[biomeSlug]
    if not def then
        return false
    end
    local favored = def.favoredCategories
    for i = 1, #favored do
        if favored[i] == category then
            return true
        end
    end
    return false
end

return Biomes
