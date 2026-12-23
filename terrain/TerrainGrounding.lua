-- Phase 6: Sprite Grounding, Unified Hardware Depth Sorting & Foot-Position Shadow Tinting.
-- Single source of truth connecting continuous SDF elevation H(wx, wy) to 2D buildings, walls, and units.

local Config = require("terrain.TerrainConfig")

local TerrainGrounding = {}

local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX
local LEGACY_HEIGHT_TO_SDF = Config.LEGACY_HEIGHT_TO_SDF
local BILLBOARD_DEPTH_BIAS = Config.BILLBOARD_DEPTH_BIAS
local floor, exp, sin, cos, max, min = math.floor, math.exp, math.sin, math.cos, math.max, math.min

function TerrainGrounding.isDualGridActive(map)
    return map ~= nil and map.terrainGrid ~= nil and map.terrainGridSynced == true
end

-- Samples continuous SDF elevation H(wx, wy) when Dual-Grid is active;
-- falls back cleanly to legacy heightmap scaled to SDF tier units.
function TerrainGrounding.sampleElevation(map, wx, wy)
    if not map then
        return 0.0
    end
    local tg = map.terrainGrid
    if tg and map.terrainGridSynced then
        if tg.sample_height then
            return tg:sample_height(wx, wy)
        end
        return tg:sample_height_and_grad(wx, wy)
    end
    local hm = map.heightmap
    if hm then
        local cw = _G.chunkWidth or 64
        local gx = floor(wx)
        local gy = floor(wy)
        local cx = floor(gx / cw)
        local cy = floor(gy / cw)
        local i = gx % cw
        local o = gy % cw
        local c = hm[cx] and hm[cx][cy]
        local r = c and c[i]
        local legacyH = (r and r[o]) or 0
        return legacyH * LEGACY_HEIGHT_TO_SDF
    end
    return 0.0
end

-- Returns positive screen-Y pixel offset subtracted from sprite screen_y:
--   anchored_screen_y = base_screen_y - H(wx, wy) * CLIFF_HEIGHT_PX
-- Exact parity with legacy heightmap * 2 because (legacy_h / 8) * 16 == legacy_h * 2.
function TerrainGrounding.sampleElevationOffsetPx(map, wx, wy)
    return TerrainGrounding.sampleElevation(map, wx, wy) * CLIFF_HEIGHT_PX
end

-- Anchors a base isometric screen position vertically by continuous SDF elevation.
function TerrainGrounding.anchorScreenY(baseScreenY, map, wx, wy, scale)
    local sc = scale or 1.0
    return baseScreenY - TerrainGrounding.sampleElevationOffsetPx(map, wx, wy) * sc
end

-- Unified normalized isometric depth key z_iso for love.graphics.setDepthMode("lequal", true).
-- 0.0 = closest to camera (front), 1.0 = farthest (back).
-- Vertical billboards receive a small negative bias to prevent z-fighting with ground at their feet.
function TerrainGrounding.computeIsoDepthKey(map, gx, gy, elevH, isBillboard)
    local mapW = map and (map.mapWidthInTiles or (map.terrainGrid and map.terrainGrid.mapW)) or 0
    local mapH = map and (map.mapHeightInTiles or (map.terrainGrid and map.terrainGrid.mapH)) or 0
    local h = elevH
    if h == nil then
        h = TerrainGrounding.sampleElevation(map, gx, gy)
    end
    local bias = (isBillboard ~= false) and (-BILLBOARD_DEPTH_BIAS) or 0.0
    return Config.computeIsoDepthKey(gx, gy, h, mapW, mapH, bias)
end

-- Converts un-biased ground z_iso into the ascending depth convention expected by InstancePosition.z.
-- Shaders apply per-pass bias exactly once:
--   shaders/main.glsl:             gl_Position.z = 1.0 - InstancePosition.z - u_billboardDepthBias
--   shaders/sprite_grounding.glsl: gl_Position.z = 1.0 - InstancePosition.z + u_shadowDepthBias
function TerrainGrounding.computeInstanceZ(map, gx, gy, elevH)
    return 1.0 - TerrainGrounding.computeIsoDepthKey(map, gx, gy, elevH, false)
end

-- Samples dynamic foot-position light multiplier [SHADOW_MIN_LIGHT, 1.0].
-- Uses the shared ShadowLightmap CPU parity evaluator when Dual-Grid is active.
function TerrainGrounding.sampleFootLight(map, wx, wy, shadowLightmap)
    if not map then
        return 1.0
    end
    local tg = map.terrainGrid
    if tg and map.terrainGridSynced and shadowLightmap and shadowLightmap.computeCpuShadow then
        return shadowLightmap:computeCpuShadow(tg, wx, wy)
    end
    if map.shadowmap then
        local cw = _G.chunkWidth or 64
        local gx = floor(wx)
        local gy = floor(wy)
        local cx = floor(gx / cw)
        local cy = floor(gy / cw)
        local i = gx % cw
        local o = gy % cw
        local sc = map.shadowmap[cx] and map.shadowmap[cx][cy]
        local sr = sc and sc[i]
        local sh = (sr and sr[o]) or 0
        local hc = map.heightmap and map.heightmap[cx] and map.heightmap[cx][cy]
        local hr = hc and hc[i]
        local elev = (hr and hr[o]) or 0
        if sh > elev then
            local diff = sh - elev
            local pen = diff / 40.0
            if pen > 0.6 then pen = 0.6 end
            return max(Config.SHADOW_MIN_LIGHT, 1.0 - pen)
        end
    end
    return 1.0
end

-- Exact CPU parity mirror of shaders/dual_grid_terrain.glsl shadeDepthWater()
-- for automated Phase 6 shoreline / trough / foam verification.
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
