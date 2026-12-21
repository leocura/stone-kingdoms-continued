local BiomeRegistry = {}

local BIOMES = {
    grasslands = {
        id = "grasslands",
        name = "Temperate Grasslands",
        baseFertility = 1.0,
        workerResilience = 1.0,
        droughtResistance = 0.85,
        favoredCategories = { "grain", "flax", "sheep" },
    },
    river_valley = {
        id = "river_valley",
        name = "River Valley",
        baseFertility = 1.25,
        workerResilience = 0.95,
        droughtResistance = 1.15,
        favoredCategories = { "grain", "roots", "bees" },
    },
    highlands = {
        id = "highlands",
        name = "Rocky Highlands",
        baseFertility = 0.78,
        workerResilience = 1.15,
        droughtResistance = 0.95,
        favoredCategories = { "stone", "sheep", "timber" },
    },
    marshland = {
        id = "marshland",
        name = "Lowland Marsh",
        baseFertility = 0.92,
        workerResilience = 0.80,
        droughtResistance = 1.25,
        favoredCategories = { "flax", "roots", "bees" },
    },
}

local ORDER = { "grasslands", "river_valley", "highlands", "marshland" }

---@param biomeId string
---@return table?
function BiomeRegistry.getBiome(biomeId)
    local b = BIOMES[biomeId]
    if not b then
        return nil
    end
    local favored = {}
    for i, cat in ipairs(b.favoredCategories) do
        favored[i] = cat
    end
    return {
        id = b.id,
        name = b.name,
        baseFertility = b.baseFertility,
        workerResilience = b.workerResilience,
        droughtResistance = b.droughtResistance,
        favoredCategories = favored,
    }
end

---@return table[]
function BiomeRegistry.getAllBiomes()
    local result = {}
    for _, id in ipairs(ORDER) do
        result[#result + 1] = BiomeRegistry.getBiome(id)
    end
    return result
end

---@param biomeId string
---@return string
function BiomeRegistry.resolveBiomeId(biomeId)
    if type(biomeId) == "string" and BIOMES[biomeId] then
        return biomeId
    end
    return "grasslands"
end

---@param biomeId string
---@param category string
---@return boolean
function BiomeRegistry.isCategoryFavored(biomeId, category)
    local b = BIOMES[BiomeRegistry.resolveBiomeId(biomeId)]
    if not b then
        return false
    end
    for _, cat in ipairs(b.favoredCategories) do
        if cat == category then
            return true
        end
    end
    return false
end

return BiomeRegistry
