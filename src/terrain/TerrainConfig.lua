-- Shared frozen contracts for the Dual-Grid + SDF terrain architecture.
-- Consumed by TerrainChunkView (CPU ECS view), DualGridMesh/DualGridRenderer, and shaders.

local TerrainConfig = {}

-- Chunk & tile geometry
TerrainConfig.CHUNK_SIZE = 32
TerrainConfig.TILE_WIDTH = 32
TerrainConfig.TILE_HEIGHT = 16
TerrainConfig.HALF_TILE_WIDTH = 16
TerrainConfig.HALF_TILE_HEIGHT = 8

-- Dual-Grid 4-bit corner mask bit order (frozen contract)
TerrainConfig.MASK_TL = 1
TerrainConfig.MASK_TR = 2
TerrainConfig.MASK_BL = 4
TerrainConfig.MASK_BR = 8

-- Derived footprint (uint16_t) bitflags
TerrainConfig.BIT_FLAT_GROUND = 0x0001
TerrainConfig.BIT_WALKABLE_SLOPE = 0x0002
TerrainConfig.BIT_CLIFF_WALL = 0x0004
TerrainConfig.BIT_WATER = 0x0008
TerrainConfig.BIT_OCCUPIED = 0x0010
TerrainConfig.BIT_ROAD = 0x0020

-- Control Map (RGBA16) tile flag bits stored in Alpha channel / SK_TerrainChunk.flags
TerrainConfig.TILE_FLAG_NONE = 0
TerrainConfig.TILE_FLAG_ARCHITECTURAL = 1 -- Selects Channel G (crisp beveled SDF) instead of Channel R (organic SDF)

-- Fixed-point 8.8 elevation encoding (int16_t: range -128.0 .. +127.996)
TerrainConfig.ELEVATION_FP_SHIFT = 8
TerrainConfig.ELEVATION_FP_SCALE = 256
TerrainConfig.ELEVATION_NORM_MIN = -32.0
TerrainConfig.ELEVATION_NORM_MAX = 96.0

TerrainConfig.CLIFF_HEIGHT_PX = 16.0
TerrainConfig.WATER_HEIGHT = -0.25

-- Shared CPU/GPU slope & cliff classification thresholds (single source of truth)
TerrainConfig.R_PAD = 0.35
TerrainConfig.TAU_FLAT = 0.12
TerrainConfig.TAU_WALK = 0.65
TerrainConfig.W_CLIFF = 0.06
TerrainConfig.W_RAMP = 0.50
TerrainConfig.SDF_INNER_SIZE = 124.0
TerrainConfig.SDF_GRAD_EPS = 1.0 / TerrainConfig.SDF_INNER_SIZE

-- Shared 2.5D cliff shading & directional sun vector (single source of truth for CPU/GPU)
TerrainConfig.CLIFF_LIP_HEIGHT = 0.22
TerrainConfig.CLIFF_AO_HEIGHT = 0.38
TerrainConfig.SUN_DIR_RAW = { -0.55, -0.45, 0.70 }
do
    local sx, sy, sz = TerrainConfig.SUN_DIR_RAW[1], TerrainConfig.SUN_DIR_RAW[2], TerrainConfig.SUN_DIR_RAW[3]
    local invLen = 1.0 / math.sqrt(sx * sx + sy * sy + sz * sz)
    TerrainConfig.SUN_DIR = { sx * invLen, sy * invLen, sz * invLen }
end

-- Unified hardware depth buffering (lequal: 0.0 = near/front, 1.0 = far/back)
TerrainConfig.DEPTH_MODE = "lequal"
TerrainConfig.ISO_DEPTH_ELEV_WEIGHT = 0.25
TerrainConfig.ISO_DEPTH_MIN_SPAN = 1024.0
TerrainConfig.BILLBOARD_DEPTH_BIAS = 0.00025
TerrainConfig.SHADOW_DEPTH_BIAS = 0.00010

-- SDF depth-based water constants (shared CPU/GPU)
TerrainConfig.WATER_SHALLOW_COLOR = { 0.19, 0.62, 0.66 }
TerrainConfig.WATER_DEEP_COLOR = { 0.05, 0.19, 0.34 }
TerrainConfig.WATER_FOAM_COLOR = { 0.88, 0.94, 0.96 }
TerrainConfig.WATER_FOAM_WIDTH = 0.22
TerrainConfig.WATER_ABSORPTION = 2.4

-- 1-pass heightmap shadow raymarch constants (16-24 steps)
TerrainConfig.SHADOW_RAYMARCH_STEPS = 20
TerrainConfig.SHADOW_MAX_DIST = 14.0
TerrainConfig.SHADOW_SOFTNESS = 0.28
TerrainConfig.SHADOW_MIN_LIGHT = 0.42
TerrainConfig.SPRITE_SHADOW_SKEW = { 0.48, 0.14 }

-- Flat-ground plateau guarantee constants
TerrainConfig.FLAT_GROUND_MIN_RATIO = 0.60
TerrainConfig.FLAT_PAD_MIN_SIZE = 6

-- Ground biome registry in priority order (water < mud < sand < dirt < grass < cobble < courtyard)
-- id: uint8 stored in SK_TerrainChunk.biome and Control Map R (id / 255.0)
TerrainConfig.BIOMES = {
    { id = 0, name = "void",      priority = 0, isWater = false, isArchitectural = false, allowRotation = true },
    { id = 1, name = "water",     priority = 1, isWater = true,  isArchitectural = false, allowRotation = true },
    { id = 2, name = "mud",       priority = 2, isWater = false, isArchitectural = false, allowRotation = true },
    { id = 3, name = "sand",      priority = 3, isWater = false, isArchitectural = false, allowRotation = true },
    { id = 4, name = "dirt",      priority = 4, isWater = false, isArchitectural = false, allowRotation = true },
    { id = 5, name = "grass",     priority = 5, isWater = false, isArchitectural = false, allowRotation = true },
    { id = 6, name = "cobble",    priority = 6, isWater = false, isArchitectural = true,  allowRotation = false },
    { id = 7, name = "courtyard", priority = 7, isWater = false, isArchitectural = true,  allowRotation = false },
}

TerrainConfig.BIOME_BY_ID = {}
TerrainConfig.BIOME_ID = {}
for i = 1, #TerrainConfig.BIOMES do
    local b = TerrainConfig.BIOMES[i]
    TerrainConfig.BIOME_BY_ID[b.id] = b
    TerrainConfig.BIOME_ID[b.name] = b.id
end

function TerrainConfig.computeIsoDepthKey(gx, gy, elevH, mapW, mapH, bias)
    local span = (mapW or 0) + (mapH or 0)
    if span <= 0 then
        span = TerrainConfig.ISO_DEPTH_MIN_SPAN
    end
    local h = elevH or 0.0
    local raw = (gx + gy + h * TerrainConfig.ISO_DEPTH_ELEV_WEIGHT) / span
    if raw < 0.0 then raw = 0.0 elseif raw > 1.0 then raw = 1.0 end
    local z = (1.0 - raw) + (bias or 0.0)
    if z < 0.0 then return 0.0 end
    if z > 1.0 then return 1.0 end
    return z
end

function TerrainConfig.isWaterBiomeId(biomeId)
    local entry = TerrainConfig.BIOME_BY_ID[biomeId]
    return entry ~= nil and entry.isWater == true
end

function TerrainConfig.isArchitecturalBiomeId(biomeId)
    local entry = TerrainConfig.BIOME_BY_ID[biomeId]
    return entry ~= nil and entry.isArchitectural == true
end

function TerrainConfig.allowsRotationBiomeId(biomeId)
    local entry = TerrainConfig.BIOME_BY_ID[biomeId]
    return entry ~= nil and entry.allowRotation == true
end

function TerrainConfig.getAllowRotationLUT()
    local lut = {}
    for id = 0, 7 do
        local entry = TerrainConfig.BIOME_BY_ID[id]
        lut[id + 1] = (entry and entry.allowRotation) and 1.0 or 0.0
    end
    return lut
end

function TerrainConfig.floatToFixed(val)
    local scaled = math.floor(val * TerrainConfig.ELEVATION_FP_SCALE + 0.5)
    if scaled > 32767 then return 32767 end
    if scaled < -32768 then return -32768 end
    return scaled
end

function TerrainConfig.fixedToFloat(fp)
    return fp / TerrainConfig.ELEVATION_FP_SCALE
end

function TerrainConfig.normalizeElevation(val)
    local minE = TerrainConfig.ELEVATION_NORM_MIN
    local maxE = TerrainConfig.ELEVATION_NORM_MAX
    local t = (val - minE) / (maxE - minE)
    if t < 0.0 then return 0.0 end
    if t > 1.0 then return 1.0 end
    return t
end

function TerrainConfig.denormalizeElevation(norm)
    local minE = TerrainConfig.ELEVATION_NORM_MIN
    local maxE = TerrainConfig.ELEVATION_NORM_MAX
    local t = norm
    if t < 0.0 then t = 0.0 elseif t > 1.0 then t = 1.0 end
    return minE + t * (maxE - minE)
end

function TerrainConfig.computeSlopeBandWidth(slopeRadiusByte)
    local r = (slopeRadiusByte or 0) / 255.0
    if r < 0.0 then r = 0.0 elseif r > 1.0 then r = 1.0 end
    return TerrainConfig.W_CLIFF + (TerrainConfig.W_RAMP - TerrainConfig.W_CLIFF) * r
end

function TerrainConfig.gradientToNormal(dHdx, dHdy)
    local nx = -dHdx
    local ny = -dHdy
    local nz = 1.0
    local invLen = 1.0 / math.sqrt(nx * nx + ny * ny + nz * nz)
    return nx * invLen, ny * invLen, nz * invLen
end

function TerrainConfig.classifyGradient(gradMag)
    if gradMag > TerrainConfig.TAU_WALK then
        return TerrainConfig.BIT_CLIFF_WALL
    elseif gradMag > TerrainConfig.TAU_FLAT then
        return TerrainConfig.BIT_WALKABLE_SLOPE
    end
    return TerrainConfig.BIT_FLAT_GROUND
end

function TerrainConfig.getSunDirection()
    return TerrainConfig.SUN_DIR[1], TerrainConfig.SUN_DIR[2], TerrainConfig.SUN_DIR[3]
end

return TerrainConfig
