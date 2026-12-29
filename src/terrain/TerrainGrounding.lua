-- Sprite grounding, unified hardware depth sorting & foot-position shadow tinting.
-- Single source of truth connecting continuous SDF elevation H(wx, wy) to world sprites.

local Config = require("src.terrain.TerrainConfig")

local TerrainGrounding = {}

local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX
local BILLBOARD_DEPTH_BIAS = Config.BILLBOARD_DEPTH_BIAS
local exp, sin, cos, max, min = math.exp, math.sin, math.cos, math.max, math.min

function TerrainGrounding.sampleElevation(terrainView, wx, wy)
    if not terrainView then
        return 0.0
    end
    return terrainView:sampleHeight(wx, wy)
end

function TerrainGrounding.sampleElevationOffsetPx(terrainView, wx, wy)
    return TerrainGrounding.sampleElevation(terrainView, wx, wy) * CLIFF_HEIGHT_PX
end

function TerrainGrounding.anchorScreenY(baseScreenY, terrainView, wx, wy, scale)
    local sc = scale or 1.0
    return baseScreenY - TerrainGrounding.sampleElevationOffsetPx(terrainView, wx, wy) * sc
end

function TerrainGrounding.computeIsoDepthKey(terrainView, gx, gy, elevH, isBillboard)
    local mapW = terrainView and terrainView.mapW or 0
    local mapH = terrainView and terrainView.mapH or 0
    local h = elevH
    if h == nil then
        h = TerrainGrounding.sampleElevation(terrainView, gx, gy)
    end
    local bias = (isBillboard ~= false) and (-BILLBOARD_DEPTH_BIAS) or 0.0
    return Config.computeIsoDepthKey(gx, gy, h, mapW, mapH, bias)
end

-- Converts un-biased ground z_iso into the ascending convention expected by InstancePosition.z.
-- shaders/main.glsl:             gl_Position.z = 1.0 - InstancePosition.z - u_billboardDepthBias
-- shaders/sprite_grounding.glsl: gl_Position.z = 1.0 - InstancePosition.z + u_shadowDepthBias
function TerrainGrounding.computeInstanceZ(terrainView, gx, gy, elevH)
    return 1.0 - TerrainGrounding.computeIsoDepthKey(terrainView, gx, gy, elevH, false)
end

function TerrainGrounding.sampleFootLight(terrainView, wx, wy, shadowLightmap)
    if not terrainView or not shadowLightmap then
        return 1.0
    end
    return shadowLightmap:computeCpuShadow(terrainView, wx, wy)
end

-- Exact CPU parity mirror of shaders/dual_grid_terrain.glsl shadeDepthWater()
function TerrainGrounding.computeWaterColorAndFoam(waterX, waterY, depth, timeSec)
    local d = max(0.0, depth or 0.0)
    local t = timeSec or 0.0
    local absFactor = 1.0 - exp(-d * max(0.1, Config.WATER_ABSORPTION))
    local sc = Config.WATER_SHALLOW_COLOR
    local dc = Config.WATER_DEEP_COLOR
    local fc = Config.WATER_FOAM_COLOR
    local wr = sc[1] + (dc[1] - sc[1]) * absFactor
    local wg = sc[2] + (dc[2] - sc[2]) * absFactor
    local wb = sc[3] + (dc[3] - sc[3]) * absFactor

    local foamW = max(0.02, Config.WATER_FOAM_WIDTH)
    local shoreT = min(1.0, d / (foamW * 1.6))
    local shoreSmooth = shoreT * shoreT * (3.0 - 2.0 * shoreT)
    local shoreMask = 1.0 - shoreSmooth

    local w3 = cos(waterX * 1.15 + t * 0.14) * sin(waterY * 1.15 - t * 0.10) * 0.35
    local wavePhase = d * (18.0 / foamW) - t * 2.6 + w3 * 1.4
    local sWave = sin(wavePhase)
    local ringT = (sWave - 0.55) / (0.92 - 0.55)
    if ringT < 0.0 then ringT = 0.0 elseif ringT > 1.0 then ringT = 1.0 end
    local ring = ringT * ringT * (3.0 - 2.0 * ringT)

    local ct = min(1.0, d / (foamW * 0.28))
    local contactFoam = 1.0 - ct * ct * (3.0 - 2.0 * ct)
    local foam = max(contactFoam * 0.85, ring * shoreMask * 0.65)
    if foam > 1.0 then foam = 1.0 end

    return wr + (fc[1] - wr) * foam, wg + (fc[2] - wg) * foam, wb + (fc[3] - wb) * foam, foam
end

return TerrainGrounding
