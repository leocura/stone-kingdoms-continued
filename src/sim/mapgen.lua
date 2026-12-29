-- Deterministic seeded procedural world generator populating SK_TerrainChunk, Flora, and Deposit ECS entities.
-- Supports "fernhaven" (river valley + highland plateaus + ramps) and "grasslands" (open plain).
-- Zero _G access, zero love.math global RNG mutation, zero GPU/render objects in ECS components.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Config = require("src.terrain.TerrainConfig")
local TerrainBrush = require("src.terrain.TerrainBrush")
local Quads = require("src.assets.quads")
local Prefabs = require("src.data.prefabs")
local VisualFlags = require("src.core.visual_flags")

local band, bor, bxor, lshift, rshift = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift
local floor, sqrt, sin, max, min, abs = math.floor, math.sqrt, math.sin, math.max, math.min, math.abs

local FX_ONE = FfiDefs.FX_ONE
local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX
local BIOME_WATER = Config.BIOME_ID.water
local BIOME_MUD = Config.BIOME_ID.mud
local BIOME_SAND = Config.BIOME_ID.sand
local BIOME_DIRT = Config.BIOME_ID.dirt
local BIOME_GRASS = Config.BIOME_ID.grass

local MapGen = {}

MapGen.PRESETS = {
    fernhaven = {
        defaultSeed = 1337,
        defaultBiome = "river_valley",
        riverEnabled = true,
        riverWidth = 5.0,
        plateauCount = 4,
        plateauElev = 1.0,
        highRidgeElev = 2.0,
        forestThreshold = 0.56,
        shrubChance = 0.045,
        stoneClusters = 6,
        ironClusters = 5,
        pitchClusters = 4,
        rockClusters = 8,
        flatRatioTarget = 0.65,
    },
    grasslands = {
        defaultSeed = 4242,
        defaultBiome = "grasslands",
        riverEnabled = false,
        pondEnabled = true,
        plateauCount = 2,
        plateauElev = 1.0,
        highRidgeElev = 1.0,
        forestThreshold = 0.66,
        shrubChance = 0.030,
        stoneClusters = 6,
        ironClusters = 4,
        pitchClusters = 3,
        rockClusters = 5,
        flatRatioTarget = 0.80,
    },
}

-- Overflow-safe 32-bit unsigned multiply using 16-bit halves (identical across LuaJIT targets).
local function mul32(a, b)
    local al = band(a, 0xFFFF)
    local ah = band(rshift(a, 16), 0xFFFF)
    local bl = band(b, 0xFFFF)
    local bh = band(rshift(b, 16), 0xFFFF)
    local lo = al * bl
    local mid = band(al * bh + ah * bl, 0xFFFF)
    return band(lo + lshift(mid, 16), 0xFFFFFFFF)
end

local function u32(x)
    local v = band(x, 0xFFFFFFFF)
    if v < 0 then
        return v + 4294967296
    end
    return v
end

local function createRng(seed)
    local state = u32(math.floor(tonumber(seed) or 1337))
    if state == 0 then
        state = 0x9E3779B9
    end
    local rng = {}
    function rng.nextU32()
        state = u32(state + 0x6D2B79F5)
        local t = bxor(state, rshift(state, 15))
        t = mul32(t, bor(state, 1))
        t = bxor(t, u32(t + mul32(bxor(t, rshift(t, 7)), bor(t, 61))))
        return u32(bxor(t, rshift(t, 14)))
    end
    function rng.nextFloat()
        return rng.nextU32() / 4294967296.0
    end
    function rng.range(lo, hi)
        return lo + rng.nextFloat() * (hi - lo)
    end
    function rng.int(lo, hi)
        if hi <= lo then
            return lo
        end
        return lo + (rng.nextU32() % (hi - lo + 1))
    end
    return rng
end

local function hash2D(ix, iy, seed)
    local h = bxor(mul32(ix, 374761393), mul32(iy, 668265263))
    h = bxor(h, u32(seed))
    h = mul32(bxor(h, rshift(h, 13)), 1274126177)
    return u32(bxor(h, rshift(h, 16))) / 4294967296.0
end

local function smoothstep01(t)
    return t * t * (3.0 - 2.0 * t)
end

local function valueNoise2D(x, y, seed)
    local ix = floor(x)
    local iy = floor(y)
    local fx = smoothstep01(x - ix)
    local fy = smoothstep01(y - iy)
    local v00 = hash2D(ix, iy, seed)
    local v10 = hash2D(ix + 1, iy, seed)
    local v01 = hash2D(ix, iy + 1, seed)
    local v11 = hash2D(ix + 1, iy + 1, seed)
    local top = v00 + (v10 - v00) * fx
    local bot = v01 + (v11 - v01) * fx
    return top + (bot - top) * fy
end

local function fbm2D(x, y, seed, octaves)
    local sum = 0.0
    local amp = 0.5
    local freq = 1.0
    local norm = 0.0
    local nOct = octaves or 3
    for o = 1, nOct do
        sum = sum + valueNoise2D(x * freq, y * freq, seed + o * 1013) * amp
        norm = norm + amp
        amp = amp * 0.5
        freq = freq * 2.0
    end
    return norm > 0 and (sum / norm) or 0.0
end

local TREE_SPECIES_QUADS = {
    {
        slug = "OakTree",
        variants = {
            "env_oak_1", "env_oak_2", "env_oak_3", "env_oak_4", "env_oak_5",
            "env_oak_1_autumn", "env_oak_2_autumn", "env_oak_3_spring",
        },
        dead = "env_dead_3",
        baseAmount = 10,
    },
    {
        slug = "PineTree",
        variants = {
            "env_pine_1", "env_pine_2", "env_pine_3", "env_pine_4", "env_pine_5", "env_pine_4_olive",
        },
        dead = "env_dead_2",
        baseAmount = 14,
    },
    {
        slug = "BirchTree",
        variants = {
            "env_birch_1", "env_birch_2", "env_birch_3", "env_birch_4", "env_birch_1_autumn",
        },
        dead = "env_birch_dead_1",
        baseAmount = 14,
    },
    {
        slug = "ChestnutTree",
        variants = {
            "env_chestnut_1", "env_chestnut_2", "env_chestnut_3",
            "env_chestnut_4", "env_chestnut_5", "env_chestnut_1_autumn",
        },
        dead = "env_dead_4",
        baseAmount = 14,
    },
}

local SHRUB_QUADS = {
    "env_shrub_tall_1", "env_shrub_tall_2", "env_shrub_tall_3",
    "env_shrub_short_1", "env_shrub_short_2", "env_shrub_short_3",
}

local DEPOSIT_QUADS = {
    stone = { atlas = "quaternius", keys = { "env_stone_1", "env_stone_2", "env_stone_3", "env_stone_4" } },
    iron = { atlas = "quaternius", keys = { "env_iron_1", "env_iron_2", "env_iron_3", "env_iron_4" } },
    pitch = { atlas = "legacy", keys = { "pitch_animation (1)" } },
    rock_1x1 = { atlas = "quaternius", keys = { "env_rock_1x1_1", "env_rock_1x1_2", "env_rock_1x1_3" } },
    rock_2x2 = { atlas = "quaternius", keys = { "env_rock_2x2_1", "env_rock_2x2_2" } },
    rock_3x3 = { atlas = "quaternius", keys = { "env_rock_3x3_1", "env_rock_3x3_2" } },
}

local function compileQuadIds(quads)
    local treeIds = {}
    for i = 1, #TREE_SPECIES_QUADS do
        local spec = TREE_SPECIES_QUADS[i]
        local ids = {}
        for j = 1, #spec.variants do
            ids[j] = quads:getQuaterniusQuadId(spec.variants[j]) or 0
        end
        treeIds[i] = {
            speciesId = Prefabs.FLORA_REGISTRY:requireId(spec.slug),
            slug = spec.slug,
            variants = ids,
            deadId = quads:getQuaterniusQuadId(spec.dead) or 0,
            baseAmount = spec.baseAmount,
        }
    end
    local shrubIds = {}
    for i = 1, #SHRUB_QUADS do
        shrubIds[i] = quads:getQuaterniusQuadId(SHRUB_QUADS[i]) or 0
    end
    local depositIds = {}
    for kind, spec in pairs(DEPOSIT_QUADS) do
        local ids = {}
        for j = 1, #spec.keys do
            if spec.atlas == "quaternius" then
                ids[j] = quads:getQuaterniusQuadId(spec.keys[j]) or 0
            else
                ids[j] = quads:getLegacyQuadId(spec.keys[j]) or 0
            end
        end
        depositIds[kind] = {
            kindId = Prefabs.DEPOSIT_REGISTRY:requireId(kind),
            isQuat = spec.atlas == "quaternius",
            ids = ids,
            defaultAmount = (Prefabs.DEPOSIT_DEFS[kind] and Prefabs.DEPOSIT_DEFS[kind].defaultAmount) or 1000,
            w = (Prefabs.DEPOSIT_DEFS[kind] and Prefabs.DEPOSIT_DEFS[kind].w) or 1,
            h = (Prefabs.DEPOSIT_DEFS[kind] and Prefabs.DEPOSIT_DEFS[kind].h) or 1,
        }
    end
    return treeIds, shrubIds, Prefabs.FLORA_REGISTRY:requireId("Shrub"), depositIds
end

local function spawnFlora(world, view, occupied, gx, gy, speciesId, quadId, amount, stage, isSway)
    if world.pools.Flora.count >= world.pools.Flora.capacity then
        return 0
    end
    if world.freeTop <= 16 then
        return 0
    end
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx = gx
    pos.gy = gy
    pos.fx = gx * FX_ONE + 512
    pos.fy = gy * FX_ONE + 512
    pos.elev_px = floor(view:getElevation(gx, gy) * CLIFF_HEIGHT_PX + 0.5)
    pos.layer = 0
    pos.dir = 0
    pos.next_in_tile = 0

    local vis = world:add("Visual", eid)
    vis.quad_id = quadId
    vis.anim_id = 0
    vis.frame = 0
    vis.timer_ticks = 0
    vis.palette = 0
    vis.flags = VisualFlags.QUATERNIUS
    if isSway then
        vis.flags = bor(vis.flags, VisualFlags.SWAY)
    end

    local fl = world:add("Flora", eid)
    fl.amount = amount
    fl.species = speciesId
    fl.stage = stage
    fl.reserved_by = 0

    occupied[gy * view.mapW + gx] = true
    return eid
end

local function spawnDeposit(world, view, occupied, gx, gy, spec, quadId, amount)
    if world.pools.Deposit.count >= world.pools.Deposit.capacity then
        return 0
    end
    if world.freeTop <= 16 then
        return 0
    end
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx = gx
    pos.gy = gy
    pos.fx = gx * FX_ONE + 512
    pos.fy = gy * FX_ONE + 512
    pos.elev_px = floor(view:getElevation(gx, gy) * CLIFF_HEIGHT_PX + 0.5)
    pos.layer = 0
    pos.dir = 0
    pos.next_in_tile = 0

    local vis = world:add("Visual", eid)
    vis.quad_id = quadId
    vis.anim_id = 0
    vis.frame = 0
    vis.timer_ticks = 0
    vis.palette = 0
    local flags = spec.isQuat and VisualFlags.QUATERNIUS or 0
    if spec.w == 1 and spec.h == 1 and amount > 0 then
        flags = bor(flags, VisualFlags.DECAL)
    end
    vis.flags = flags

    local dep = world:add("Deposit", eid)
    dep.amount = amount
    dep.kind = spec.kindId
    dep.stage = 0
    dep.reserved_by = 0

    if spec.w > 1 or spec.h > 1 then
        local fp = world:add("Footprint", eid)
        fp.w = spec.w
        fp.h = spec.h
        fp.kind = 1
        fp.material = Prefabs.MATERIAL_REGISTRY:requireId("stone")
    end

    for dy = 0, spec.h - 1 do
        for dx = 0, spec.w - 1 do
            local tx, ty = gx + dx, gy + dy
            if view:inBounds(tx, ty) then
                occupied[ty * view.mapW + tx] = true
            end
        end
    end
    return eid
end

---Generates a deterministic procedural world directly onto World + TerrainChunkView.
---@param world table FFI ECS World
---@param view table TerrainChunkView
---@param opts? table { preset = "fernhaven"|"grasslands", seed = int, quads = Quads, biome = string, clearWorld = bool }
---@return table metadata
function MapGen.generate(world, view, opts)
    local options = opts or {}
    local presetName = options.preset or "fernhaven"
    local preset = MapGen.PRESETS[presetName]
    if not preset then
        error("MapGen.generate: unknown preset '" .. tostring(presetName) .. "'", 2)
    end

    local seed = floor(tonumber(options.seed) or preset.defaultSeed)
    local biomeSlug = options.biome or preset.defaultBiome
    local rng = createRng(seed)
    local quads = options.quads or Quads.getDefault()
    local treeIds, shrubIds, shrubSpeciesId, depositIds = compileQuadIds(quads)

    if options.clearWorld ~= false then
        world:reset()
        view:ensureAllChunks(BIOME_GRASS)
    else
        view:ensureAllChunks(BIOME_GRASS)
    end

    local w = view.mapW
    local h = view.mapH
    local minDim = min(w, h)
    local spawnGx = floor(w * 0.5)
    local spawnGy = floor(h * 0.5)

    -- 1. Reset base terrain chunks to flat grass with fBM moisture field
    for gy = 0, h - 1 do
        for gx = 0, w - 1 do
            local m = fbm2D(gx * 0.045, gy * 0.045, seed + 77, 3)
            view:setBiomeId(gx, gy, BIOME_GRASS)
            view:setElevation(gx, gy, 0.0)
            view:setSlopeRadius(gx, gy, 0)
            view:setTileFlags(gx, gy, 0)
            view:setMoisture(gx, gy, floor(m * 255.0 + 0.5))
        end
    end

    -- 2. Carve elevated plateaus with sheer cliff rims and smooth SDF access ramps
    local plateauCenters = {}
    local numPlateaus = preset.plateauCount
    local keepSafeRadius = max(14, minDim * 0.24)
    for _ = 1, numPlateaus * 4 do
        if #plateauCenters >= numPlateaus then
            break
        end
        local angle = rng.range(0, math.pi * 2)
        local dist = rng.range(minDim * 0.28, minDim * 0.44)
        local pcx = floor(spawnGx + math.cos(angle) * dist)
        local pcy = floor(spawnGy + math.sin(angle) * dist)
        local pr = max(6, floor(rng.range(minDim * 0.08, minDim * 0.14)))
        if pcx >= pr and pcy >= pr and pcx + pr < w and pcy + pr < h then
            local dx0, dy0 = pcx - spawnGx, pcy - spawnGy
            if sqrt(dx0 * dx0 + dy0 * dy0) > keepSafeRadius + pr * 0.4 then
                local elev = preset.plateauElev
                if preset.highRidgeElev > elev and #plateauCenters == 0 and minDim >= 96 then
                    elev = preset.highRidgeElev
                end
                TerrainBrush.paintPlateau(view, pcx, pcy, pr, elev, 0, { skipWater = false })
                -- Carve smooth SDF ramp pointing toward the central keep meadow
                local dirX = spawnGx - pcx
                local dirY = spawnGy - pcy
                local dLen = max(1.0, sqrt(dirX * dirX + dirY * dirY))
                local rStartX = pcx + (dirX / dLen) * max(2.0, pr - 2.0)
                local rStartY = pcy + (dirY / dLen) * max(2.0, pr - 2.0)
                local rEndX = pcx + (dirX / dLen) * (pr + 3.0)
                local rEndY = pcy + (dirY / dLen) * (pr + 3.0)
                TerrainBrush.paintRampLine(view, rStartX, rStartY, rEndX, rEndY, 2.2, elev, 0.0, 255)
                plateauCenters[#plateauCenters + 1] = { x = pcx, y = pcy, r = pr, elev = elev }
            end
        end
    end

    -- 3. Carve winding river ("fernhaven") or gentle pond ("grasslands")
    if preset.riverEnabled then
        local riverWidth = max(3.0, min(7.0, minDim * 0.025))
        local sideSign = (rng.int(0, 1) == 0) and 1 or -1
        local baseOffset = sideSign * minDim * 0.24
        for gx = 0, w - 1 do
            local normX = gx / max(1, w - 1)
            local bend = sin(normX * math.pi * 2.0 + seed * 0.01) * (minDim * 0.08)
            local wiggle = (fbm2D(gx * 0.04, 1.7, seed + 501, 2) - 0.5) * (minDim * 0.07)
            local riverY = spawnGy + baseOffset + bend + wiggle
            for gy = max(0, floor(riverY - riverWidth - 4)), min(h - 1, floor(riverY + riverWidth + 4)) do
                local d = abs(gy - riverY)
                if d <= riverWidth * 0.55 then
                    view:setBiomeId(gx, gy, BIOME_WATER)
                    view:setElevation(gx, gy, -1.2)
                    view:setSlopeRadius(gx, gy, 180)
                elseif d <= riverWidth * 0.85 then
                    view:setBiomeId(gx, gy, BIOME_WATER)
                    view:setElevation(gx, gy, -0.55)
                    view:setSlopeRadius(gx, gy, 180)
                elseif d <= riverWidth * 1.25 then
                    if view:getElevation(gx, gy) <= 0.1 then
                        view:setBiomeId(gx, gy, BIOME_SAND)
                        view:setElevation(gx, gy, 0.0)
                        view:setSlopeRadius(gx, gy, 180)
                    end
                elseif d <= riverWidth * 1.65 then
                    if view:getElevation(gx, gy) <= 0.1 and rng.nextFloat() < 0.45 then
                        view:setBiomeId(gx, gy, BIOME_MUD)
                    end
                end
            end
        end
    elseif preset.pondEnabled then
        local pcx = floor(spawnGx + rng.range(-minDim * 0.28, -minDim * 0.18))
        local pcy = floor(spawnGy + rng.range(minDim * 0.16, minDim * 0.28))
        local pr = max(4.0, minDim * 0.045)
        for gy = max(0, floor(pcy - pr - 3)), min(h - 1, floor(pcy + pr + 3)) do
            for gx = max(0, floor(pcx - pr - 3)), min(w - 1, floor(pcx + pr + 3)) do
                local d = sqrt((gx - pcx) * (gx - pcx) + (gy - pcy) * (gy - pcy))
                local jitter = (valueNoise2D(gx * 0.25, gy * 0.25, seed + 888) - 0.5) * 1.8
                if d + jitter <= pr then
                    view:setBiomeId(gx, gy, BIOME_WATER)
                    view:setElevation(gx, gy, -0.9)
                    view:setSlopeRadius(gx, gy, 200)
                elseif d + jitter <= pr + 1.4 then
                    view:setBiomeId(gx, gy, BIOME_SAND)
                    view:setElevation(gx, gy, 0.0)
                end
            end
        end
    end

    -- 4. Subtle dirt patches for organic visual breakup
    for gy = 0, h - 1 do
        for gx = 0, w - 1 do
            if view:getBiomeId(gx, gy) == BIOME_GRASS then
                local patch = fbm2D(gx * 0.06, gy * 0.06, seed + 311, 2)
                if patch > 0.72 then
                    view:setBiomeId(gx, gy, BIOME_DIRT)
                end
            end
        end
    end

    -- 5. Guarantee central spawn clearing is dry, flat grass (keep pad >= 12x12)
    local clearHalf = max(8, floor(minDim * 0.08))
    for gy = max(0, spawnGy - clearHalf), min(h - 1, spawnGy + clearHalf) do
        for gx = max(0, spawnGx - clearHalf), min(w - 1, spawnGx + clearHalf) do
            view:setBiomeId(gx, gy, BIOME_GRASS)
            view:setElevation(gx, gy, 0.0)
            view:setSlopeRadius(gx, gy, 0)
        end
    end

    view:invalidateElevation()
    view:recomputeAll()

    -- 6. Spawn Deposit ECS entities (Stone, Iron, Pitch, decorative Rocks)
    local occupied = {}
    local depositCount = 0

    local function placeCluster(kind, clusterCount, minDistFrac, maxDistFrac, clusterMin, clusterMax)
        local spec = depositIds[kind]
        if not spec or #spec.ids == 0 then
            return
        end
        local placed = 0
        for _ = 1, clusterCount * 10 do
            if placed >= clusterCount then
                break
            end
            local angle = rng.range(0, math.pi * 2)
            local dist = rng.range(minDim * minDistFrac, minDim * maxDistFrac)
            local cx = floor(spawnGx + math.cos(angle) * dist)
            local cy = floor(spawnGy + math.sin(angle) * dist)
            if view:canPlaceFootprint(cx, cy, spec.w, spec.h, false) and not occupied[cy * w + cx] then
                local qty = rng.int(clusterMin, clusterMax)
                local clusterPlaced = 0
                for _ = 1, qty * 3 do
                    if clusterPlaced >= qty then
                        break
                    end
                    local tx = cx + rng.int(-2, 2)
                    local ty = cy + rng.int(-2, 2)
                    if view:canPlaceFootprint(tx, ty, spec.w, spec.h, false) then
                        local blocked = false
                        for dy = 0, spec.h - 1 do
                            for dx = 0, spec.w - 1 do
                                if occupied[(ty + dy) * w + (tx + dx)] then
                                    blocked = true
                                end
                            end
                        end
                        if not blocked then
                            local qid = spec.ids[rng.int(1, #spec.ids)]
                            if qid ~= 0 and spawnDeposit(world, view, occupied, tx, ty, spec, qid, spec.defaultAmount) ~= 0 then
                                depositCount = depositCount + 1
                                clusterPlaced = clusterPlaced + 1
                            end
                        end
                    end
                end
                if clusterPlaced > 0 then
                    placed = placed + 1
                end
            end
        end
    end

    local function placeDenseDepositPatch(kind, clusterCount, minDistFrac, maxDistFrac, patchW, patchH)
        local spec = depositIds[kind]
        if not spec or #spec.ids == 0 then
            return
        end
        local placed = 0
        for _ = 1, clusterCount * 16 do
            if placed >= clusterCount then
                break
            end
            local angle = rng.range(0, math.pi * 2)
            local dist = rng.range(minDim * minDistFrac, minDim * maxDistFrac)
            local cx = floor(spawnGx + math.cos(angle) * dist) - floor(patchW * 0.5)
            local cy = floor(spawnGy + math.sin(angle) * dist) - floor(patchH * 0.5)
            if view:canPlaceFootprint(cx, cy, patchW, patchH, false) then
                local blocked = false
                for dy = 0, patchH - 1 do
                    for dx = 0, patchW - 1 do
                        if occupied[(cy + dy) * w + (cx + dx)] then
                            blocked = true
                            break
                        end
                    end
                    if blocked then break end
                end
                if not blocked then
                    local spawned = 0
                    for dy = 0, patchH - 1 do
                        for dx = 0, patchW - 1 do
                            local qid = spec.ids[rng.int(1, #spec.ids)]
                            if qid ~= 0 and spawnDeposit(world, view, occupied, cx + dx, cy + dy, spec, qid, spec.defaultAmount) ~= 0 then
                                depositCount = depositCount + 1
                                spawned = spawned + 1
                            end
                        end
                    end
                    if spawned > 0 then
                        placed = placed + 1
                    end
                end
            end
        end
    end

    -- Spawn dense contiguous deposit patches sized for Quarry (6x6), Mine (4x4), and PitchRig (3x3)
    placeDenseDepositPatch("stone", preset.stoneClusters, 0.14, 0.34, 6, 6)
    placeDenseDepositPatch("iron", preset.ironClusters, 0.24, 0.44, 4, 4)
    placeDenseDepositPatch("pitch", preset.pitchClusters, 0.20, 0.42, 3, 3)
    placeCluster("rock_2x2", max(2, floor(preset.rockClusters * 0.5)), 0.22, 0.45, 1, 2)
    placeCluster("rock_1x1", preset.rockClusters, 0.20, 0.46, 1, 3)

    -- 7. Spawn clustered Flora ECS entities (Oak, Pine, Birch, Chestnut, Shrubs)
    local floraCount = 0
    local maxFlora = min(floor(world.pools.Flora.capacity * 0.65), 14000)
    local keepClearSq = (clearHalf + 2) * (clearHalf + 2)

    for gy = 2, h - 3 do
        if floraCount >= maxFlora then
            break
        end
        for gx = 2, w - 3 do
            if floraCount >= maxFlora then
                break
            end
            local tidx = gy * w + gx
            if not occupied[tidx] and view:isWalkableCell(gx, gy) then
                local bId = view:getBiomeId(gx, gy)
                if bId == BIOME_GRASS or bId == BIOME_DIRT then
                    local dx = gx - spawnGx
                    local dy = gy - spawnGy
                    if dx * dx + dy * dy >= keepClearSq then
                        local forestVal = fbm2D(gx * 0.055, gy * 0.055, seed + 997, 3)
                        local moisture = view:getMoisture(gx, gy) / 255.0
                        local density = forestVal * 0.72 + moisture * 0.28
                        if density >= preset.forestThreshold and rng.nextFloat() < 0.34 then
                            -- Pick biome-appropriate species per grove patch
                            local speciesNoise = fbm2D(gx * 0.025, gy * 0.025, seed + 1901, 2)
                            local sIdx
                            if view:getElevation(gx, gy) >= 0.8 then
                                sIdx = (rng.nextFloat() < 0.72) and 2 or 3 -- Pine/Birch on highlands
                            elseif speciesNoise < 0.30 then
                                sIdx = 1 -- Oak
                            elseif speciesNoise < 0.54 then
                                sIdx = 2 -- Pine
                            elseif speciesNoise < 0.76 then
                                sIdx = 3 -- Birch
                            else
                                sIdx = 4 -- Chestnut
                            end
                            local sp = treeIds[sIdx]
                            local roll = rng.nextFloat()
                            local stage, qid, amount
                            if roll < 0.03 then
                                stage = 5 -- dead tree
                                qid = sp.deadId
                                amount = max(2, floor(sp.baseAmount * 0.4))
                            elseif roll < 0.16 then
                                stage = 1
                                qid = sp.variants[rng.int(1, #sp.variants)]
                                amount = 2
                            elseif roll < 0.36 then
                                stage = 2
                                qid = sp.variants[rng.int(1, #sp.variants)]
                                amount = 4
                            elseif roll < 0.62 then
                                stage = 3
                                qid = sp.variants[rng.int(1, #sp.variants)]
                                amount = floor(sp.baseAmount * 0.75)
                            else
                                stage = 4
                                qid = sp.variants[rng.int(1, #sp.variants)]
                                amount = sp.baseAmount
                            end
                            if qid ~= 0 and spawnFlora(world, view, occupied, gx, gy, sp.speciesId, qid, amount, stage, true) ~= 0 then
                                floraCount = floraCount + 1
                            end
                        elseif bId == BIOME_GRASS and rng.nextFloat() < preset.shrubChance then
                            local qid = shrubIds[rng.int(1, #shrubIds)]
                            if qid ~= 0 and spawnFlora(world, view, occupied, gx, gy, shrubSpeciesId, qid, 1, 1, false) ~= 0 then
                                floraCount = floraCount + 1
                            end
                        end
                    end
                end
            end
        end
    end

    view:markAllChunksDirty()
    world:markAllDirty()

    local flatStats = view:getFlatGroundStats(Config.FLAT_PAD_MIN_SIZE)
    return {
        preset = presetName,
        seed = seed,
        biome = biomeSlug,
        worldW = w,
        worldH = h,
        chunksW = view.chunksX,
        chunksH = view.chunksY,
        spawnGx = spawnGx,
        spawnGy = spawnGy,
        floraCount = floraCount,
        depositCount = depositCount,
        plateauCount = #plateauCenters,
        flatStats = flatStats,
    }
end

return MapGen
