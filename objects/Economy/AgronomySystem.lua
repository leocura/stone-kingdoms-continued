local BiomeRegistry = require("objects.Economy.BiomeRegistry")

local AgronomySystem = {}

local plots = {}
local activeBiome = "grasslands"

local CROP_FAMILIES = {
    rye = "grain",
    barley = "grain",
    fine_wheat = "grain",
    flax_fiber = "flax",
    turnips = "roots",
    carrots = "roots",
}

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

function AgronomySystem.reset(biomeId)
    plots = {}
    activeBiome = BiomeRegistry.resolveBiomeId(biomeId)
end

---@param biomeId string
---@return boolean
function AgronomySystem.setActiveBiome(biomeId)
    if not BiomeRegistry.getBiome(biomeId) then
        return false
    end
    activeBiome = biomeId
    return true
end

---@return string
function AgronomySystem.getActiveBiome()
    return activeBiome
end

local function ensurePlot(plotId)
    local id = tostring(plotId or "default")
    local existing = plots[id]
    if existing then
        return existing
    end
    local biome = BiomeRegistry.getBiome(activeBiome)
    existing = {
        fertility = biome and biome.baseFertility or 1.0,
        lastCrop = nil,
        lastFamily = nil,
        consecutiveSameFamily = 0,
    }
    plots[id] = existing
    return existing
end

---@param plotId string|number
---@return table
function AgronomySystem.getPlotState(plotId)
    local p = ensurePlot(plotId)
    return {
        fertility = p.fertility,
        lastCrop = p.lastCrop,
        lastFamily = p.lastFamily,
        consecutiveSameFamily = p.consecutiveSameFamily,
    }
end

---Computes the expected yield multiplier for planting `cropVariant` on `plotId`
---combining biome base fertility, current soil fertility, favored crop bonus, and rotation bonus/penalty.
---@param plotId string|number
---@param cropVariant string
---@return number
function AgronomySystem.getYieldMultiplier(plotId, cropVariant)
    local p = ensurePlot(plotId)
    local family = CROP_FAMILIES[cropVariant] or "grain"
    local rotationMult = 1.0
    if p.lastFamily ~= nil then
        if p.lastFamily == family then
            rotationMult = math.max(0.65, 1.0 - (0.12 * math.max(1, p.consecutiveSameFamily)))
        else
            rotationMult = 1.15
        end
    end
    local favoredMult = BiomeRegistry.isCategoryFavored(activeBiome, family) and 1.10 or 1.0
    return clamp(p.fertility * rotationMult * favoredMult, 0.35, 2.0)
end

---Records a completed harvest on `plotId`, updating crop rotation state and soil fertility.
---@param plotId string|number
---@param cropVariant string
---@return number effectiveYieldMultiplier used for this harvest
function AgronomySystem.recordHarvest(plotId, cropVariant)
    local mult = AgronomySystem.getYieldMultiplier(plotId, cropVariant)
    local p = ensurePlot(plotId)
    local family = CROP_FAMILIES[cropVariant] or "grain"

    if p.lastFamily == family then
        p.consecutiveSameFamily = p.consecutiveSameFamily + 1
        p.fertility = clamp(p.fertility - 0.08, 0.35, 1.5)
    else
        p.consecutiveSameFamily = 1
        if p.lastFamily ~= nil then
            p.fertility = clamp(p.fertility + 0.05, 0.35, 1.5)
        end
    end
    p.lastCrop = cropVariant
    p.lastFamily = family
    return mult
end

---Rests a plot fallow for one cycle, recovering fertility toward biome baseline.
---@param plotId string|number
---@param recoveryAmount number|nil defaults to 0.12
---@return number newFertility
function AgronomySystem.restPlot(plotId, recoveryAmount)
    local p = ensurePlot(plotId)
    local biome = BiomeRegistry.getBiome(activeBiome)
    local cap = (biome and biome.baseFertility or 1.0) + 0.15
    local add = (type(recoveryAmount) == "number" and recoveryAmount > 0) and recoveryAmount or 0.12
    p.fertility = clamp(p.fertility + add, 0.35, math.min(1.5, cap))
    p.lastFamily = nil
    p.consecutiveSameFamily = 0
    return p.fertility
end

---Computes effective worker output factoring biome resilience and seasonal hazard severity (0..1).
---@param hazardSeverity number|nil 0 = calm, 1 = severe storm/heatwave
---@return number
function AgronomySystem.getWorkerResilienceMultiplier(hazardSeverity)
    local biome = BiomeRegistry.getBiome(activeBiome)
    local resilience = biome and biome.workerResilience or 1.0
    local sev = clamp(tonumber(hazardSeverity) or 0, 0, 1)
    local penalty = (1.0 - resilience * 0.5) * sev * 0.5
    return clamp(resilience - penalty, 0.45, 1.25)
end

---@return table
function AgronomySystem.serialize()
    local plotsCopy = {}
    for id, p in pairs(plots) do
        plotsCopy[id] = {
            fertility = p.fertility,
            lastCrop = p.lastCrop,
            lastFamily = p.lastFamily,
            consecutiveSameFamily = p.consecutiveSameFamily,
        }
    end
    return {
        version = 1,
        activeBiome = activeBiome,
        plots = plotsCopy,
    }
end

---@param data table|nil
function AgronomySystem.deserialize(data)
    AgronomySystem.reset("grasslands")
    if type(data) ~= "table" then
        return
    end
    activeBiome = BiomeRegistry.resolveBiomeId(data.activeBiome)
    if type(data.plots) == "table" then
        for id, p in pairs(data.plots) do
            if type(p) == "table" and type(p.fertility) == "number" and p.fertility == p.fertility then
                plots[tostring(id)] = {
                    fertility = clamp(p.fertility, 0.35, 1.5),
                    lastCrop = type(p.lastCrop) == "string" and p.lastCrop or nil,
                    lastFamily = type(p.lastFamily) == "string" and p.lastFamily or nil,
                    consecutiveSameFamily = type(p.consecutiveSameFamily) == "number"
                        and math.max(0, math.floor(p.consecutiveSameFamily)) or 0,
                }
            end
        end
    end
end

AgronomySystem.reset("grasslands")

return AgronomySystem
