-- Pure ECS-backed Dual-Grid SDF terrain view over SK_TerrainChunk (32x32) FFI components.
-- Zero duplicate authoritative terrain arrays: elev, biome, slope, moisture, and flags live
-- strictly inside World's TerrainChunk FFI pool; footprint_grid is a pure derived cache.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Config = require("src.terrain.TerrainConfig")

local band, bor, bnot = bit.band, bit.bor, bit.bnot
local lshift, rshift = bit.lshift, bit.rshift
local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min

local CHUNK_SIZE = FfiDefs.CHUNK_SIZE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local CHUNK_MASK = FfiDefs.CHUNK_MASK
local CHUNK_TILES = FfiDefs.CHUNK_TILES

local BIT_FLAT_GROUND = Config.BIT_FLAT_GROUND
local BIT_WALKABLE_SLOPE = Config.BIT_WALKABLE_SLOPE
local BIT_CLIFF_WALL = Config.BIT_CLIFF_WALL
local BIT_WATER = Config.BIT_WATER
local BIT_OCCUPIED = Config.BIT_OCCUPIED
local BIT_ROAD = Config.BIT_ROAD
local TILE_FLAG_ARCHITECTURAL = Config.TILE_FLAG_ARCHITECTURAL
local MASK_TL = Config.MASK_TL
local MASK_TR = Config.MASK_TR
local MASK_BL = Config.MASK_BL
local MASK_BR = Config.MASK_BR
local SDF_GRAD_EPS = Config.SDF_GRAD_EPS
local ELEV_INV_SCALE = 1.0 / Config.ELEVATION_FP_SCALE
local W_CLIFF = Config.W_CLIFF
local W_RAMP = Config.W_RAMP
local W_SPAN = W_RAMP - W_CLIFF
local INV_255 = 1.0 / 255.0

-- Preallocated scratch buffers to keep sampleHeightAndGrad allocation-free
local scratchTiers = { 0.0, 0.0, 0.0, 0.0 }
local scratchArchs = { false, false, false, false }

local function clampInt(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function sdCornerOrganic(u, v, cx, cy)
    local dx = u - cx
    local dy = v - cy
    return 0.5 - sqrt(dx * dx + dy * dy)
end

local function sdCornerBevel(u, v, cx, cy)
    return 0.5 - (abs(u - cx) + abs(v - cy))
end

local function evalMaskSdf(mask, u, v, organic)
    local sd
    if mask == 0 then
        return 0.0
    elseif mask == 15 then
        return 1.0
    elseif mask == MASK_TL then
        sd = organic and sdCornerOrganic(u, v, 0.0, 0.0) or sdCornerBevel(u, v, 0.0, 0.0)
    elseif mask == MASK_TR then
        sd = organic and sdCornerOrganic(u, v, 1.0, 0.0) or sdCornerBevel(u, v, 1.0, 0.0)
    elseif mask == MASK_BL then
        sd = organic and sdCornerOrganic(u, v, 0.0, 1.0) or sdCornerBevel(u, v, 0.0, 1.0)
    elseif mask == MASK_BR then
        sd = organic and sdCornerOrganic(u, v, 1.0, 1.0) or sdCornerBevel(u, v, 1.0, 1.0)
    elseif mask == 3 then
        sd = 0.5 - v
    elseif mask == 12 then
        sd = v - 0.5
    elseif mask == 5 then
        sd = 0.5 - u
    elseif mask == 10 then
        sd = u - 0.5
    elseif mask == 6 then
        local a = organic and sdCornerOrganic(u, v, 1.0, 0.0) or sdCornerBevel(u, v, 1.0, 0.0)
        local b = organic and sdCornerOrganic(u, v, 0.0, 1.0) or sdCornerBevel(u, v, 0.0, 1.0)
        sd = a > b and a or b
    elseif mask == 9 then
        local a = organic and sdCornerOrganic(u, v, 0.0, 0.0) or sdCornerBevel(u, v, 0.0, 0.0)
        local b = organic and sdCornerOrganic(u, v, 1.0, 1.0) or sdCornerBevel(u, v, 1.0, 1.0)
        sd = a > b and a or b
    elseif mask == 14 then
        sd = -(organic and sdCornerOrganic(u, v, 0.0, 0.0) or sdCornerBevel(u, v, 0.0, 0.0))
    elseif mask == 13 then
        sd = -(organic and sdCornerOrganic(u, v, 1.0, 0.0) or sdCornerBevel(u, v, 1.0, 0.0))
    elseif mask == 11 then
        sd = -(organic and sdCornerOrganic(u, v, 0.0, 1.0) or sdCornerBevel(u, v, 0.0, 1.0))
    elseif mask == 7 then
        sd = -(organic and sdCornerOrganic(u, v, 1.0, 1.0) or sdCornerBevel(u, v, 1.0, 1.0))
    else
        sd = 0.0
    end
    local val = 0.5 + sd
    if val < 0.0 then return 0.0 end
    if val > 1.0 then return 1.0 end
    return val
end

local function sampleSdfAndGrad(mask, fx, fy, useArch)
    local organic = not useArch
    local d = evalMaskSdf(mask, fx, fy, organic)
    local xLo = max(0.0, fx - SDF_GRAD_EPS)
    local xHi = min(1.0, fx + SDF_GRAD_EPS)
    local yLo = max(0.0, fy - SDF_GRAD_EPS)
    local yHi = min(1.0, fy + SDF_GRAD_EPS)
    local dxSpan = xHi - xLo
    local dySpan = yHi - yLo
    local ddx = 0.0
    if dxSpan > 1e-6 then
        ddx = (evalMaskSdf(mask, xHi, fy, organic) - evalMaskSdf(mask, xLo, fy, organic)) / dxSpan
    end
    local ddy = 0.0
    if dySpan > 1e-6 then
        ddy = (evalMaskSdf(mask, fx, yHi, organic) - evalMaskSdf(mask, fx, yLo, organic)) / dySpan
    end
    return d, ddx, ddy
end

local function insertSortedTier(target, archFlag, count)
    for i = 1, count do
        if abs(scratchTiers[i] - target) < 1e-6 then
            if archFlag then
                scratchArchs[i] = true
            end
            return count
        end
        if target < scratchTiers[i] then
            for j = count + 1, i + 1, -1 do
                scratchTiers[j] = scratchTiers[j - 1]
                scratchArchs[j] = scratchArchs[j - 1]
            end
            scratchTiers[i] = target
            scratchArchs[i] = archFlag
            return count + 1
        end
    end
    local n = count + 1
    scratchTiers[n] = target
    scratchArchs[n] = archFlag
    return n
end

local function smoothstep(edge0, edge1, x)
    local denom = edge1 - edge0
    if denom <= 1e-6 then
        return x >= edge1 and 1.0 or 0.0
    end
    local t = (x - edge0) / denom
    if t <= 0.0 then return 0.0 end
    if t >= 1.0 then return 1.0 end
    return t * t * (3.0 - 2.0 * t)
end

local function smoothstepDeriv(edge0, edge1, x)
    local denom = edge1 - edge0
    if denom <= 1e-6 then
        return 0.0
    end
    local t = (x - edge0) / denom
    if t <= 0.0 or t >= 1.0 then
        return 0.0
    end
    return (6.0 * t * (1.0 - t)) / denom
end

local CLASSIFY_EDGE_OFFSETS = {
    { 0.0, 0.0 },
    { -0.5, 0.0 }, { 0.5, 0.0 }, { 0.0, -0.5 }, { 0.0, 0.5 },
    { -0.5, -0.5 }, { 0.5, -0.5 }, { -0.5, 0.5 }, { 0.5, 0.5 },
}

local TerrainChunkView = {}
TerrainChunkView.__index = TerrainChunkView

TerrainChunkView.evalMaskSdf = evalMaskSdf
TerrainChunkView.sampleSdfAndGrad = sampleSdfAndGrad

---@param world table FFI ECS World instance.
---@param opts? table Optional { defaultBiome = uint8_t, skipAutoSpawn = boolean }
---@return table
function TerrainChunkView.new(world, opts)
    if not world then
        error("TerrainChunkView.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    local chunkPool = world:getPool("TerrainChunk")
    if not chunkPool then
        error("TerrainChunkView.new: world has no 'TerrainChunk' pool", 2)
    end

    local chunksX = world.chunksW
    local chunksY = world.chunksH
    local totalChunks = chunksX * chunksY
    local mapW = world.worldW
    local mapH = world.worldH
    local totalTiles = mapW * mapH

    local self = setmetatable({
        world = world,
        chunkPool = chunkPool,
        chunksX = chunksX,
        chunksY = chunksY,
        totalChunks = totalChunks,
        mapW = mapW,
        mapH = mapH,
        totalTiles = totalTiles,
        chunkEids = ffi.new("uint32_t[?]", totalChunks),
        chunkPtrs = {},
        footprint = ffi.new("uint16_t[?]", totalTiles),
        gpuDirtyChunks = ffi.new("uint8_t[?]", totalChunks),
        _elevRangeDirty = true,
        _elevationVersion = 1,
        _minElevation = 0.0,
        _maxElevation = 0.0,
        _syncedPoolCount = -1,
    }, TerrainChunkView)

    local defaultBiome = options.defaultBiome
    if defaultBiome == nil then
        defaultBiome = Config.BIOME_ID.grass
    end

    if not options.skipAutoSpawn then
        self:ensureAllChunks(defaultBiome)
    else
        self:syncChunkIndex()
    end

    -- Initialize derived footprint cache
    self:recomputeAll()
    return self
end

---Rebuilds the (cx, cy) -> (eid, SK_TerrainChunk*) lookup index from the ECS pool.
---Must be called after world:reset() or SKV2 binary import.
function TerrainChunkView:syncChunkIndex()
    ffi.fill(self.chunkEids, self.totalChunks * 4, 0)
    local ptrs = {}
    local pool = self.chunkPool
    local cw = self.chunksX
    local ch = self.chunksY
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        local chunk = pool.data[i]
        local cx = chunk.cx
        local cy = chunk.cy
        if cx < cw and cy < ch then
            local cidx = cy * cw + cx
            self.chunkEids[cidx] = eid
            ptrs[cidx] = chunk
        end
    end
    self.chunkPtrs = ptrs
    self._syncedPoolCount = pool.count
    self._elevRangeDirty = true
    self._elevationVersion = self._elevationVersion + 1
end

---Ensures every (cx, cy) chunk entity exists in World's TerrainChunk pool.
---@param defaultBiome? integer
function TerrainChunkView:ensureAllChunks(defaultBiome)
    self:syncChunkIndex()
    local fillBiome = defaultBiome ~= nil and defaultBiome or Config.BIOME_ID.grass
    local isArch = Config.isArchitecturalBiomeId(fillBiome)
    local defaultFlag = isArch and TILE_FLAG_ARCHITECTURAL or 0
    local world = self.world
    local pool = self.chunkPool
    local cw = self.chunksX
    local ch = self.chunksY
    local createdAny = false

    for cy = 0, ch - 1 do
        for cx = 0, cw - 1 do
            local cidx = cy * cw + cx
            if self.chunkEids[cidx] == 0 then
                local eid = world:create()
                local chunk = pool:add(eid)
                chunk.cx = cx
                chunk.cy = cy
                chunk.dirty_flags = 1
                chunk.pad = 0
                ffi.fill(chunk.biome, CHUNK_TILES, fillBiome)
                if defaultFlag ~= 0 then
                    ffi.fill(chunk.flags, CHUNK_TILES, defaultFlag)
                end
                self.chunkEids[cidx] = eid
                self.gpuDirtyChunks[cidx] = 1
                world:markChunkDirty(cx, cy)
                createdAny = true
            end
        end
    end

    if createdAny or self._syncedPoolCount ~= pool.count then
        self:syncChunkIndex()
    end
end

local function ensureSynced(self)
    if self.chunkPool.count ~= self._syncedPoolCount then
        self:syncChunkIndex()
    end
end

function TerrainChunkView:inBounds(gx, gy)
    return gx >= 0 and gy >= 0 and gx < self.mapW and gy < self.mapH
end

function TerrainChunkView:index(gx, gy)
    return gy * self.mapW + gx
end

function TerrainChunkView:chunkIndex(cx, cy)
    return cy * self.chunksX + cx
end

function TerrainChunkView:getChunkEntity(cx, cy)
    if cx < 0 or cy < 0 or cx >= self.chunksX or cy >= self.chunksY then
        return 0
    end
    return self.chunkEids[cy * self.chunksX + cx]
end

function TerrainChunkView:getChunkComponent(cx, cy)
    if cx < 0 or cy < 0 or cx >= self.chunksX or cy >= self.chunksY then
        return nil
    end
    ensureSynced(self)
    return self.chunkPtrs[cy * self.chunksX + cx]
end

function TerrainChunkView:getElevationVersion()
    return self._elevationVersion
end

function TerrainChunkView:invalidateElevation()
    self._elevRangeDirty = true
    self._elevationVersion = self._elevationVersion + 1
end

function TerrainChunkView:markChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        local cidx = cy * self.chunksX + cx
        self.gpuDirtyChunks[cidx] = 1
        local chunk = self.chunkPtrs[cidx]
        if chunk ~= nil then
            chunk.dirty_flags = bor(chunk.dirty_flags, 1)
        end
    end
end

function TerrainChunkView:isChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        return self.gpuDirtyChunks[cy * self.chunksX + cx] ~= 0
    end
    return false
end

function TerrainChunkView:clearDirtyChunk(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        local cidx = cy * self.chunksX + cx
        self.gpuDirtyChunks[cidx] = 0
        local chunk = self.chunkPtrs[cidx]
        if chunk ~= nil then
            chunk.dirty_flags = 0
        end
    end
end

function TerrainChunkView:clearAllDirty()
    ffi.fill(self.gpuDirtyChunks, self.totalChunks, 0)
    local ptrs = self.chunkPtrs
    for cidx = 0, self.totalChunks - 1 do
        local chunk = ptrs[cidx]
        if chunk ~= nil then
            chunk.dirty_flags = 0
        end
    end
end

function TerrainChunkView:markAllChunksDirty()
    ffi.fill(self.gpuDirtyChunks, self.totalChunks, 1)
    local ptrs = self.chunkPtrs
    for cidx = 0, self.totalChunks - 1 do
        local chunk = ptrs[cidx]
        if chunk ~= nil then
            chunk.dirty_flags = bor(chunk.dirty_flags, 1)
        end
    end
end

function TerrainChunkView:forEachDirtyChunk(fn)
    local cw = self.chunksX
    local ch = self.chunksY
    local flags = self.gpuDirtyChunks
    for cy = 0, ch - 1 do
        local row = cy * cw
        for cx = 0, cw - 1 do
            if flags[row + cx] ~= 0 then
                fn(cx, cy)
            end
        end
    end
end

function TerrainChunkView:getDirtyChunks()
    local list = {}
    self:forEachDirtyChunk(function(cx, cy)
        list[#list + 1] = { cx = cx, cy = cy }
    end)
    return list
end

---Marks tile dirty on the ECS World and spills Dual-Grid seam dirty flags to neighbor chunks.
function TerrainChunkView:markTileDirty(gx, gy)
    if not self:inBounds(gx, gy) then
        return
    end
    self.world:markTileDirty(gx, gy)
    local cx = rshift(gx, CHUNK_SHIFT)
    local cy = rshift(gy, CHUNK_SHIFT)
    self:markChunkDirty(cx, cy)
    local lx = band(gx, CHUNK_MASK)
    local ly = band(gy, CHUNK_MASK)
    local cw = self.chunksX
    local ch = self.chunksY
    if lx == 0 and cx > 0 then self:markChunkDirty(cx - 1, cy) end
    if lx == CHUNK_SIZE - 1 and cx + 1 < cw then self:markChunkDirty(cx + 1, cy) end
    if ly == 0 and cy > 0 then self:markChunkDirty(cx, cy - 1) end
    if ly == CHUNK_SIZE - 1 and cy + 1 < ch then self:markChunkDirty(cx, cy + 1) end
    if lx == 0 and ly == 0 and cx > 0 and cy > 0 then self:markChunkDirty(cx - 1, cy - 1) end
    if lx == CHUNK_SIZE - 1 and ly == 0 and cx + 1 < cw and cy > 0 then self:markChunkDirty(cx + 1, cy - 1) end
    if lx == 0 and ly == CHUNK_SIZE - 1 and cx > 0 and cy + 1 < ch then self:markChunkDirty(cx - 1, cy + 1) end
    if lx == CHUNK_SIZE - 1 and ly == CHUNK_SIZE - 1 and cx + 1 < cw and cy + 1 < ch then self:markChunkDirty(cx + 1, cy + 1) end
end

local function chunkAndLocal(self, gx, gy)
    local cx = rshift(gx, CHUNK_SHIFT)
    local cy = rshift(gy, CHUNK_SHIFT)
    local chunk = self.chunkPtrs[cy * self.chunksX + cx]
    local localIdx = bor(lshift(band(gy, CHUNK_MASK), CHUNK_SHIFT), band(gx, CHUNK_MASK))
    return chunk, localIdx
end

function TerrainChunkView:getBiomeId(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return 0 end
    return chunk.biome[lidx]
end

function TerrainChunkView:setBiomeId(gx, gy, biomeId)
    if not self:inBounds(gx, gy) then return false end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return false end
    local b = clampInt(floor(biomeId or 0), 0, 255)
    if chunk.biome[lidx] ~= b then
        chunk.biome[lidx] = b
        if Config.isArchitecturalBiomeId(b) then
            chunk.flags[lidx] = bor(chunk.flags[lidx], TILE_FLAG_ARCHITECTURAL)
        else
            chunk.flags[lidx] = band(chunk.flags[lidx], bnot(TILE_FLAG_ARCHITECTURAL))
        end
        local tidx = gy * self.mapW + gx
        if b == Config.BIOME_ID.cobble or b == Config.BIOME_ID.courtyard then
            self.footprint[tidx] = bor(self.footprint[tidx], BIT_ROAD)
        else
            self.footprint[tidx] = band(self.footprint[tidx], bnot(BIT_ROAD))
        end
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainChunkView:getElevationFixed(gx, gy)
    ensureSynced(self)
    local x = clampInt(gx, 0, self.mapW - 1)
    local y = clampInt(gy, 0, self.mapH - 1)
    local chunk, lidx = chunkAndLocal(self, x, y)
    if chunk == nil then return 0 end
    return chunk.elev[lidx]
end

function TerrainChunkView:getElevation(gx, gy)
    return Config.fixedToFloat(self:getElevationFixed(gx, gy))
end

function TerrainChunkView:setElevationFixed(gx, gy, fpVal)
    if not self:inBounds(gx, gy) then return false end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return false end
    local v = clampInt(floor(fpVal or 0), -32768, 32767)
    if chunk.elev[lidx] ~= v then
        chunk.elev[lidx] = v
        self._elevRangeDirty = true
        self._elevationVersion = self._elevationVersion + 1
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainChunkView:setElevation(gx, gy, worldHeight)
    return self:setElevationFixed(gx, gy, Config.floatToFixed(worldHeight or 0))
end

function TerrainChunkView:getElevationRange()
    ensureSynced(self)
    if self._elevRangeDirty then
        local ptrs = self.chunkPtrs
        local lo = nil
        local hi = nil
        for cidx = 0, self.totalChunks - 1 do
            local chunk = ptrs[cidx]
            if chunk ~= nil then
                local elev = chunk.elev
                for i = 0, CHUNK_TILES - 1 do
                    local v = elev[i]
                    if lo == nil then
                        lo = v
                        hi = v
                    else
                        if v < lo then lo = v end
                        if v > hi then hi = v end
                    end
                end
            end
        end
        if lo == nil then
            self._minElevation = 0.0
            self._maxElevation = 0.0
        else
            self._minElevation = lo * ELEV_INV_SCALE
            self._maxElevation = hi * ELEV_INV_SCALE
        end
        self._elevRangeDirty = false
    end
    return self._minElevation, self._maxElevation
end

function TerrainChunkView:getSlopeRadius(gx, gy)
    ensureSynced(self)
    local x = clampInt(gx, 0, self.mapW - 1)
    local y = clampInt(gy, 0, self.mapH - 1)
    local chunk, lidx = chunkAndLocal(self, x, y)
    if chunk == nil then return 0 end
    return chunk.slope[lidx]
end

function TerrainChunkView:setSlopeRadius(gx, gy, radiusByte)
    if not self:inBounds(gx, gy) then return false end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return false end
    local v = clampInt(floor(radiusByte or 0), 0, 255)
    if chunk.slope[lidx] ~= v then
        chunk.slope[lidx] = v
        self._elevationVersion = self._elevationVersion + 1
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainChunkView:getMoisture(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return 0 end
    return chunk.moisture[lidx]
end

function TerrainChunkView:setMoisture(gx, gy, moistureByte)
    if not self:inBounds(gx, gy) then return false end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return false end
    local v = clampInt(floor(moistureByte or 0), 0, 255)
    if chunk.moisture[lidx] ~= v then
        chunk.moisture[lidx] = v
        return true
    end
    return false
end

function TerrainChunkView:getTileFlags(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return 0 end
    return chunk.flags[lidx]
end

function TerrainChunkView:setTileFlags(gx, gy, flags)
    if not self:inBounds(gx, gy) then return false end
    ensureSynced(self)
    local chunk, lidx = chunkAndLocal(self, gx, gy)
    if chunk == nil then return false end
    local f = clampInt(floor(flags or 0), 0, 255)
    if chunk.flags[lidx] ~= f then
        chunk.flags[lidx] = f
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainChunkView:getFootprint(gx, gy)
    if not self:inBounds(gx, gy) then
        return BIT_CLIFF_WALL
    end
    return self.footprint[gy * self.mapW + gx]
end

function TerrainChunkView:hasFootprintBit(gx, gy, mask)
    return band(self:getFootprint(gx, gy), mask) ~= 0
end

function TerrainChunkView:setFootprintBit(gx, gy, mask)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local prev = self.footprint[idx]
    local nextVal = bor(prev, mask)
    if nextVal ~= prev then
        self.footprint[idx] = nextVal
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainChunkView:clearFootprintBit(gx, gy, mask)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local prev = self.footprint[idx]
    local nextVal = band(prev, bnot(mask))
    if nextVal ~= prev then
        self.footprint[idx] = nextVal
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

-- Allocation-free height-only evaluator reading directly from SK_TerrainChunk FFI components.
function TerrainChunkView:sampleHeight(wx, wy)
    local w = self.mapW
    local h = self.mapH
    if w <= 0 or h <= 0 then
        return 0.0
    end
    ensureSynced(self)
    local sx = wx - 0.5
    local sy = wy - 0.5
    local x0 = floor(sx)
    local y0 = floor(sy)
    local fx = sx - x0
    local fy = sy - y0

    local wm1 = w - 1
    local hm1 = h - 1
    local cx0 = x0 < 0 and 0 or (x0 > wm1 and wm1 or x0)
    local cx1 = x0 + 1; if cx1 < 0 then cx1 = 0 elseif cx1 > wm1 then cx1 = wm1 end
    local cy0 = y0 < 0 and 0 or (y0 > hm1 and hm1 or y0)
    local cy1 = y0 + 1; if cy1 < 0 then cy1 = 0 elseif cy1 > hm1 then cy1 = hm1 end

    local ptrs = self.chunkPtrs
    local cw = self.chunksX
    local cX0 = rshift(cx0, CHUNK_SHIFT)
    local cX1 = rshift(cx1, CHUNK_SHIFT)
    local cY0 = rshift(cy0, CHUNK_SHIFT)
    local cY1 = rshift(cy1, CHUNK_SHIFT)
    local lx0 = band(cx0, CHUNK_MASK)
    local lx1 = band(cx1, CHUNK_MASK)
    local ly0 = lshift(band(cy0, CHUNK_MASK), CHUNK_SHIFT)
    local ly1 = lshift(band(cy1, CHUNK_MASK), CHUNK_SHIFT)

    local ch00 = ptrs[cY0 * cw + cX0]
    local ch10 = ptrs[cY0 * cw + cX1]
    local ch01 = ptrs[cY1 * cw + cX0]
    local ch11 = ptrs[cY1 * cw + cX1]
    local li00 = ly0 + lx0
    local li10 = ly0 + lx1
    local li01 = ly1 + lx0
    local li11 = ly1 + lx1

    local fpTL = ch00 and ch00.elev[li00] or 0
    local fpTR = ch10 and ch10.elev[li10] or 0
    local fpBL = ch01 and ch01.elev[li01] or 0
    local fpBR = ch11 and ch11.elev[li11] or 0

    if fpTL == fpTR and fpTL == fpBL and fpTL == fpBR then
        return fpTL * ELEV_INV_SCALE
    end

    local hTL = fpTL * ELEV_INV_SCALE
    local hTR = fpTR * ELEV_INV_SCALE
    local hBL = fpBL * ELEV_INV_SCALE
    local hBR = fpBR * ELEV_INV_SCALE

    local sTL = ch00 and ch00.slope[li00] or 0
    local sTR = ch10 and ch10.slope[li10] or 0
    local sBL = ch01 and ch01.slope[li01] or 0
    local sBR = ch11 and ch11.slope[li11] or 0
    local rNorm = (sTL + sTR + sBL + sBR) * (0.25 * INV_255)
    local bandW = W_CLIFF + W_SPAN * rNorm
    local e0 = 0.5 - bandW
    local e1 = 0.5 + bandW
    local invDenom = (e1 - e0) > 1e-6 and (1.0 / (e1 - e0)) or 0.0
    local lin = (rNorm - 0.5) * 2.0
    if lin < 0.0 then lin = 0.0 elseif lin > 1.0 then lin = 1.0 end

    local aTL = ch00 ~= nil and band(ch00.flags[li00], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aTR = ch10 ~= nil and band(ch10.flags[li10], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBL = ch01 ~= nil and band(ch01.flags[li01], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBR = ch11 ~= nil and band(ch11.flags[li11], TILE_FLAG_ARCHITECTURAL) ~= 0

    local hLo = hTL
    if hTR < hLo then hLo = hTR end
    if hBL < hLo then hLo = hBL end
    if hBR < hLo then hLo = hBR end
    local hHi = hTL
    if hTR > hHi then hHi = hTR end
    if hBL > hHi then hHi = hBL end
    if hBR > hHi then hHi = hBR end

    if (hTL == hLo or hTL == hHi)
        and (hTR == hLo or hTR == hHi)
        and (hBL == hLo or hBL == hHi)
        and (hBR == hLo or hBR == hHi) then
        local mask = 0
        local useArch = false
        if hTL == hHi then mask = mask + MASK_TL; if aTL then useArch = true end end
        if hTR == hHi then mask = mask + MASK_TR; if aTR then useArch = true end end
        if hBL == hHi then mask = mask + MASK_BL; if aBL then useArch = true end end
        if hBR == hHi then mask = mask + MASK_BR; if aBR then useArch = true end end
        local dVal = evalMaskSdf(mask, fx, fy, not useArch)
        local s
        if lin >= 1.0 then
            s = dVal
        else
            local t = (dVal - e0) * invDenom
            if t <= 0.0 then
                s = 0.0
            elseif t >= 1.0 then
                s = 1.0
            else
                s = t * t * (3.0 - 2.0 * t)
            end
            if lin > 0.0 then
                s = s + (dVal - s) * lin
            end
        end
        return hLo + s * (hHi - hLo)
    end

    local nTiers = 0
    nTiers = insertSortedTier(hTL, aTL, nTiers)
    nTiers = insertSortedTier(hTR, aTR, nTiers)
    nTiers = insertSortedTier(hBL, aBL, nTiers)
    nTiers = insertSortedTier(hBR, aBR, nTiers)

    local heightVal = scratchTiers[1]
    for k = 2, nTiers do
        local tierH = scratchTiers[k]
        local dH = tierH - scratchTiers[k - 1]
        local mask = 0
        local useArch = false
        if hTL >= tierH - 1e-6 then mask = mask + MASK_TL; if aTL then useArch = true end end
        if hTR >= tierH - 1e-6 then mask = mask + MASK_TR; if aTR then useArch = true end end
        if hBL >= tierH - 1e-6 then mask = mask + MASK_BL; if aBL then useArch = true end end
        if hBR >= tierH - 1e-6 then mask = mask + MASK_BR; if aBR then useArch = true end end
        local dVal = evalMaskSdf(mask, fx, fy, not useArch)
        local s
        if lin >= 1.0 then
            s = dVal
        else
            local t = (dVal - e0) * invDenom
            if t <= 0.0 then
                s = 0.0
            elseif t >= 1.0 then
                s = 1.0
            else
                s = t * t * (3.0 - 2.0 * t)
            end
            if lin > 0.0 then
                s = s + (dVal - s) * lin
            end
        end
        heightVal = heightVal + s * dH
    end
    return heightVal
end

-- Exact CPU mirror of shaders/dual_grid_terrain.glsl height & gradient evaluator.
function TerrainChunkView:sampleHeightAndGrad(wx, wy)
    local w = self.mapW
    local h = self.mapH
    if w <= 0 or h <= 0 then
        return 0.0, 0.0, 0.0, 0.0, W_CLIFF
    end
    ensureSynced(self)
    local sx = wx - 0.5
    local sy = wy - 0.5
    local x0 = floor(sx)
    local y0 = floor(sy)
    local fx = sx - x0
    local fy = sy - y0

    local wm1 = w - 1
    local hm1 = h - 1
    local cx0 = x0 < 0 and 0 or (x0 > wm1 and wm1 or x0)
    local cx1 = x0 + 1; if cx1 < 0 then cx1 = 0 elseif cx1 > wm1 then cx1 = wm1 end
    local cy0 = y0 < 0 and 0 or (y0 > hm1 and hm1 or y0)
    local cy1 = y0 + 1; if cy1 < 0 then cy1 = 0 elseif cy1 > hm1 then cy1 = hm1 end

    local ptrs = self.chunkPtrs
    local cw = self.chunksX
    local cX0 = rshift(cx0, CHUNK_SHIFT)
    local cX1 = rshift(cx1, CHUNK_SHIFT)
    local cY0 = rshift(cy0, CHUNK_SHIFT)
    local cY1 = rshift(cy1, CHUNK_SHIFT)
    local lx0 = band(cx0, CHUNK_MASK)
    local lx1 = band(cx1, CHUNK_MASK)
    local ly0 = lshift(band(cy0, CHUNK_MASK), CHUNK_SHIFT)
    local ly1 = lshift(band(cy1, CHUNK_MASK), CHUNK_SHIFT)

    local ch00 = ptrs[cY0 * cw + cX0]
    local ch10 = ptrs[cY0 * cw + cX1]
    local ch01 = ptrs[cY1 * cw + cX0]
    local ch11 = ptrs[cY1 * cw + cX1]
    local li00 = ly0 + lx0
    local li10 = ly0 + lx1
    local li01 = ly1 + lx0
    local li11 = ly1 + lx1

    local fpTL = ch00 and ch00.elev[li00] or 0
    local fpTR = ch10 and ch10.elev[li10] or 0
    local fpBL = ch01 and ch01.elev[li01] or 0
    local fpBR = ch11 and ch11.elev[li11] or 0

    local sTL = ch00 and ch00.slope[li00] or 0
    local sTR = ch10 and ch10.slope[li10] or 0
    local sBL = ch01 and ch01.slope[li01] or 0
    local sBR = ch11 and ch11.slope[li11] or 0

    if fpTL == fpTR and fpTL == fpBL and fpTL == fpBR then
        local rMax = sTL
        if sTR > rMax then rMax = sTR end
        if sBL > rMax then rMax = sBL end
        if sBR > rMax then rMax = sBR end
        return fpTL * ELEV_INV_SCALE, 0.0, 0.0, 0.0, W_CLIFF + W_SPAN * (rMax * INV_255)
    end

    local hTL = fpTL * ELEV_INV_SCALE
    local hTR = fpTR * ELEV_INV_SCALE
    local hBL = fpBL * ELEV_INV_SCALE
    local hBR = fpBR * ELEV_INV_SCALE

    local rNorm = (sTL + sTR + sBL + sBR) * (0.25 * INV_255)
    local bandW = W_CLIFF + W_SPAN * rNorm
    local e0 = 0.5 - bandW
    local e1 = 0.5 + bandW
    local denom = e1 - e0
    local invDenom = denom > 1e-6 and (1.0 / denom) or 0.0
    local lin = (rNorm - 0.5) * 2.0
    if lin < 0.0 then lin = 0.0 elseif lin > 1.0 then lin = 1.0 end

    local aTL = ch00 ~= nil and band(ch00.flags[li00], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aTR = ch10 ~= nil and band(ch10.flags[li10], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBL = ch01 ~= nil and band(ch01.flags[li01], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBR = ch11 ~= nil and band(ch11.flags[li11], TILE_FLAG_ARCHITECTURAL) ~= 0

    local hLo = hTL
    if hTR < hLo then hLo = hTR end
    if hBL < hLo then hLo = hBL end
    if hBR < hLo then hLo = hBR end
    local hHi = hTL
    if hTR > hHi then hHi = hTR end
    if hBL > hHi then hHi = hBL end
    if hBR > hHi then hHi = hBR end

    if (hTL == hLo or hTL == hHi)
        and (hTR == hLo or hTR == hHi)
        and (hBL == hLo or hBL == hHi)
        and (hBR == hLo or hBR == hHi) then
        local mask = 0
        local useArch = false
        if hTL == hHi then mask = mask + MASK_TL; if aTL then useArch = true end end
        if hTR == hHi then mask = mask + MASK_TR; if aTR then useArch = true end end
        if hBL == hHi then mask = mask + MASK_BL; if aBL then useArch = true end end
        if hBR == hHi then mask = mask + MASK_BR; if aBR then useArch = true end end

        local organic = not useArch
        local dVal = evalMaskSdf(mask, fx, fy, organic)
        local xLo = fx - SDF_GRAD_EPS; if xLo < 0.0 then xLo = 0.0 end
        local xHi = fx + SDF_GRAD_EPS; if xHi > 1.0 then xHi = 1.0 end
        local yLo = fy - SDF_GRAD_EPS; if yLo < 0.0 then yLo = 0.0 end
        local yHi = fy + SDF_GRAD_EPS; if yHi > 1.0 then yHi = 1.0 end
        local dxSpan = xHi - xLo
        local dySpan = yHi - yLo
        local dddx = 0.0
        if dxSpan > 1e-6 then
            dddx = (evalMaskSdf(mask, xHi, fy, organic) - evalMaskSdf(mask, xLo, fy, organic)) / dxSpan
        end
        local dddy = 0.0
        if dySpan > 1e-6 then
            dddy = (evalMaskSdf(mask, fx, yHi, organic) - evalMaskSdf(mask, fx, yLo, organic)) / dySpan
        end

        local s, ds
        if lin >= 1.0 then
            s = dVal
            ds = 1.0
        else
            local t = (dVal - e0) * invDenom
            if t <= 0.0 then
                s = 0.0
                ds = 0.0
            elseif t >= 1.0 then
                s = 1.0
                ds = 0.0
            else
                s = t * t * (3.0 - 2.0 * t)
                ds = (6.0 * t * (1.0 - t)) * invDenom
            end
            if lin > 0.0 then
                s = s + (dVal - s) * lin
                ds = ds + (1.0 - ds) * lin
            end
        end

        local dH = hHi - hLo
        local scale = ds * dH
        local dHdx = scale * dddx
        local dHdy = scale * dddy
        return hLo + s * dH, dHdx, dHdy, sqrt(dHdx * dHdx + dHdy * dHdy), bandW
    end

    local nTiers = 0
    nTiers = insertSortedTier(hTL, aTL, nTiers)
    nTiers = insertSortedTier(hTR, aTR, nTiers)
    nTiers = insertSortedTier(hBL, aBL, nTiers)
    nTiers = insertSortedTier(hBR, aBR, nTiers)

    local heightVal = scratchTiers[1]
    local dHdx = 0.0
    local dHdy = 0.0

    for k = 2, nTiers do
        local tierH = scratchTiers[k]
        local dH = tierH - scratchTiers[k - 1]
        local mask = 0
        local useArch = false
        if hTL >= tierH - 1e-6 then mask = mask + MASK_TL; if aTL then useArch = true end end
        if hTR >= tierH - 1e-6 then mask = mask + MASK_TR; if aTR then useArch = true end end
        if hBL >= tierH - 1e-6 then mask = mask + MASK_BL; if aBL then useArch = true end end
        if hBR >= tierH - 1e-6 then mask = mask + MASK_BR; if aBR then useArch = true end end

        local dVal, dddx, dddy = sampleSdfAndGrad(mask, fx, fy, useArch)
        local sSmooth = smoothstep(e0, e1, dVal)
        local dsSmooth = smoothstepDeriv(e0, e1, dVal)
        local s = sSmooth + (dVal - sSmooth) * lin
        local ds = dsSmooth + (1.0 - dsSmooth) * lin
        heightVal = heightVal + s * dH
        local scale = ds * dH
        dHdx = dHdx + scale * dddx
        dHdy = dHdy + scale * dddy
    end

    return heightVal, dHdx, dHdy, sqrt(dHdx * dHdx + dHdy * dHdy), bandW
end

function TerrainChunkView:sampleNormal(wx, wy)
    local _, dHdx, dHdy = self:sampleHeightAndGrad(wx, wy)
    return Config.gradientToNormal(dHdx, dHdy)
end

-- Snake_case convenience aliases for parity with shader/doc notation
TerrainChunkView.sample_height = TerrainChunkView.sampleHeight
TerrainChunkView.sample_height_and_grad = TerrainChunkView.sampleHeightAndGrad
TerrainChunkView.sample_normal = TerrainChunkView.sampleNormal

function TerrainChunkView:classifyCell(gx, gy)
    if not self:inBounds(gx, gy) then
        return BIT_CLIFF_WALL
    end
    ensureSynced(self)
    local tidx = gy * self.mapW + gx
    local prev = self.footprint[tidx]
    local preserved = band(prev, bor(BIT_OCCUPIED, BIT_ROAD))

    local chunk, lidx = chunkAndLocal(self, gx, gy)
    local biomeId = chunk and chunk.biome[lidx] or 0
    if Config.isWaterBiomeId(biomeId) then
        return bor(preserved, BIT_WATER)
    end

    local cx = gx + 0.5
    local cy = gy + 0.5
    local rPad = Config.R_PAD
    local maxGrad = 0.0

    for p = 1, #CLASSIFY_EDGE_OFFSETS do
        local off = CLASSIFY_EDGE_OFFSETS[p]
        local _, _, _, g = self:sampleHeightAndGrad(cx + off[1], cy + off[2])
        if g > maxGrad then maxGrad = g end
    end

    if rPad > 0.0 and rPad < 0.5 then
        local _, _, _, gL = self:sampleHeightAndGrad(cx - rPad, cy)
        local _, _, _, gR = self:sampleHeightAndGrad(cx + rPad, cy)
        local _, _, _, gT = self:sampleHeightAndGrad(cx, cy - rPad)
        local _, _, _, gB = self:sampleHeightAndGrad(cx, cy + rPad)
        if gL > maxGrad then maxGrad = gL end
        if gR > maxGrad then maxGrad = gR end
        if gT > maxGrad then maxGrad = gT end
        if gB > maxGrad then maxGrad = gB end
    end

    return bor(preserved, Config.classifyGradient(maxGrad))
end

function TerrainChunkView:recomputeCell(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    local idx = gy * self.mapW + gx
    local nextFlags = self:classifyCell(gx, gy)
    if nextFlags ~= self.footprint[idx] then
        self.footprint[idx] = nextFlags
        self:markTileDirty(gx, gy)
    end
    return nextFlags
end

function TerrainChunkView:recomputeRegion(minX, minY, maxX, maxY)
    local x0 = clampInt(floor(minX), 0, self.mapW - 1)
    local y0 = clampInt(floor(minY), 0, self.mapH - 1)
    local x1 = clampInt(floor(maxX), 0, self.mapW - 1)
    local y1 = clampInt(floor(maxY), 0, self.mapH - 1)
    for y = y0, y1 do
        for x = x0, x1 do
            self:recomputeCell(x, y)
        end
    end
end

function TerrainChunkView:recomputeAll()
    ensureSynced(self)
    self:recomputeRegion(0, 0, self.mapW - 1, self.mapH - 1)
end

function TerrainChunkView:isWalkableCell(gx, gy)
    if not self:inBounds(gx, gy) then
        return false
    end
    local f = self.footprint[gy * self.mapW + gx]
    return band(f, bor(BIT_CLIFF_WALL, BIT_WATER, BIT_OCCUPIED)) == 0
end

function TerrainChunkView:canPlaceFootprint(gx, gy, w, h, allowOccupied)
    local fw = w or 1
    local fh = h or 1
    local blockMask = bor(BIT_CLIFF_WALL, BIT_WALKABLE_SLOPE, BIT_WATER)
    if not allowOccupied then
        blockMask = bor(blockMask, BIT_OCCUPIED)
    end
    for y = gy, gy + fh - 1 do
        for x = gx, gx + fw - 1 do
            if not self:inBounds(x, y) then
                return false, "out_of_bounds"
            end
            local f = self.footprint[y * self.mapW + x]
            if band(f, BIT_WATER) ~= 0 then return false, "water" end
            if band(f, BIT_CLIFF_WALL) ~= 0 then return false, "cliff" end
            if band(f, BIT_WALKABLE_SLOPE) ~= 0 then return false, "slope" end
            if not allowOccupied and band(f, BIT_OCCUPIED) ~= 0 then return false, "occupied" end
            if band(f, blockMask) ~= 0 or band(f, BIT_FLAT_GROUND) == 0 then return false, "not_flat" end
        end
    end
    return true, nil
end

function TerrainChunkView:getFlatGroundStats(minPadSize)
    local padSize = minPadSize or Config.FLAT_PAD_MIN_SIZE
    local w = self.mapW
    local h = self.mapH
    local playable, flat, slope, cliff, water = 0, 0, 0, 0, 0
    local fp = self.footprint
    local blockedMask = bor(BIT_WATER, BIT_CLIFF_WALL, BIT_WALKABLE_SLOPE)

    for i = 0, w * h - 1 do
        local f = fp[i]
        if band(f, BIT_WATER) ~= 0 then
            water = water + 1
        else
            playable = playable + 1
            if band(f, BIT_FLAT_GROUND) ~= 0 then
                flat = flat + 1
            elseif band(f, BIT_WALKABLE_SLOPE) ~= 0 then
                slope = slope + 1
            elseif band(f, BIT_CLIFF_WALL) ~= 0 then
                cliff = cliff + 1
            end
        end
    end

    local maxSquare = 0
    local padCount = 0
    local firstPad = nil
    local prevRow = {}
    local curRow = {}
    for x = 0, w - 1 do
        prevRow[x] = 0
    end
    for y = 0, h - 1 do
        local rowOff = y * w
        for x = 0, w - 1 do
            local f = fp[rowOff + x]
            if band(f, BIT_FLAT_GROUND) ~= 0 and band(f, blockedMask) == 0 then
                local val
                if x == 0 or y == 0 then
                    val = 1
                else
                    local m = prevRow[x]
                    if curRow[x - 1] < m then m = curRow[x - 1] end
                    if prevRow[x - 1] < m then m = prevRow[x - 1] end
                    val = m + 1
                end
                curRow[x] = val
                if val > maxSquare then maxSquare = val end
                if val >= padSize then
                    padCount = padCount + 1
                    if not firstPad then
                        firstPad = { x = x - padSize + 1, y = y - padSize + 1, size = padSize }
                    end
                end
            else
                curRow[x] = 0
            end
        end
        prevRow, curRow = curRow, prevRow
    end

    local ratio = playable > 0 and (flat / playable) or 1.0
    return {
        total = w * h,
        playable = playable,
        water = water,
        flat = flat,
        slope = slope,
        cliff = cliff,
        flatRatio = ratio,
        maxFlatSquare = maxSquare,
        padCount = padCount,
        firstPad = firstPad,
        meetsRatio = ratio >= Config.FLAT_GROUND_MIN_RATIO,
        meetsPad = (playable < padSize * padSize) or (maxSquare >= padSize),
    }
end

return TerrainChunkView
