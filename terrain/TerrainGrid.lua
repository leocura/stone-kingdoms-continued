-- Decoupled SoA Simulation Grids, CPU SDF Elevation Evaluator & Flat-Ground Guarantee.
-- Phase 1 of the Dual-Grid + SDF terrain revamp.

local bit = _G.bit or require("bit")
local okFfi, ffi = pcall(require, "ffi")
if not okFfi then
    ffi = nil
end

local Config = require("terrain.TerrainConfig")

local band, bor, bnot = bit.band, bit.bor, bit.bnot
local floor, ceil, sqrt, abs, max, min = math.floor, math.ceil, math.sqrt, math.abs, math.max, math.min

local CHUNK_SIZE = Config.CHUNK_SIZE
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

-- Preallocated scratch buffers to keep sample_height_and_grad allocation-free
local _scratchTiers = { 0.0, 0.0, 0.0, 0.0 }
local _scratchArchs = { false, false, false, false }

-- Exact CPU mirror of scripts/bake_sdf_atlas.py eval_mask_sdf (returns value in [0, 1], 0.5 = zero-contour).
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
    elseif mask == 3 then -- TL | TR
        sd = 0.5 - v
    elseif mask == 12 then -- BL | BR
        sd = v - 0.5
    elseif mask == 5 then -- TL | BL
        sd = 0.5 - u
    elseif mask == 10 then -- TR | BR
        sd = u - 0.5
    elseif mask == 6 then -- TR | BL (saddle)
        if organic then
            local a = sdCornerOrganic(u, v, 1.0, 0.0)
            local b = sdCornerOrganic(u, v, 0.0, 1.0)
            sd = a > b and a or b
        else
            local a = sdCornerBevel(u, v, 1.0, 0.0)
            local b = sdCornerBevel(u, v, 0.0, 1.0)
            sd = a > b and a or b
        end
    elseif mask == 9 then -- TL | BR (saddle)
        if organic then
            local a = sdCornerOrganic(u, v, 0.0, 0.0)
            local b = sdCornerOrganic(u, v, 1.0, 1.0)
            sd = a > b and a or b
        else
            local a = sdCornerBevel(u, v, 0.0, 0.0)
            local b = sdCornerBevel(u, v, 1.0, 1.0)
            sd = a > b and a or b
        end
    elseif mask == 14 then -- missing TL
        sd = -(organic and sdCornerOrganic(u, v, 0.0, 0.0) or sdCornerBevel(u, v, 0.0, 0.0))
    elseif mask == 13 then -- missing TR
        sd = -(organic and sdCornerOrganic(u, v, 1.0, 0.0) or sdCornerBevel(u, v, 1.0, 0.0))
    elseif mask == 11 then -- missing BL
        sd = -(organic and sdCornerOrganic(u, v, 0.0, 1.0) or sdCornerBevel(u, v, 0.0, 1.0))
    elseif mask == 7 then -- missing BR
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
        if abs(_scratchTiers[i] - target) < 1e-6 then
            if archFlag then
                _scratchArchs[i] = true
            end
            return count
        end
        if target < _scratchTiers[i] then
            for j = count + 1, i + 1, -1 do
                _scratchTiers[j] = _scratchTiers[j - 1]
                _scratchArchs[j] = _scratchArchs[j - 1]
            end
            _scratchTiers[i] = target
            _scratchArchs[i] = archFlag
            return count + 1
        end
    end
    local n = count + 1
    _scratchTiers[n] = target
    _scratchArchs[n] = archFlag
    return n
end

local TerrainGrid = _G.class("TerrainGrid")

local function allocArray(ctype, count)
    if ffi then
        return ffi.new(ctype .. "[?]", count)
    end
    local t = {}
    for i = 0, count - 1 do
        t[i] = 0
    end
    return t
end

local function clampInt(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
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

function TerrainGrid:initialize(mapW, mapH)
    self.mapW = 0
    self.mapH = 0
    self.chunksX = 0
    self.chunksY = 0
    self.biome_grid = nil
    self.elevation_grid = nil
    self.slope_radius_grid = nil
    self.tile_flags_grid = nil
    self.footprint_grid = nil
    self.chunk_dirty_flags = nil
    self._elevRangeDirty = true
    self._elevationVersion = 0
    self._minElevation = 0.0
    self._maxElevation = 0.0
    if mapW and mapH and mapW > 0 and mapH > 0 then
        self:allocate(mapW, mapH)
    end
end

TerrainGrid.evalMaskSdf = evalMaskSdf
TerrainGrid.sampleSdfAndGrad = sampleSdfAndGrad

function TerrainGrid:allocate(mapW, mapH)
    local w = max(1, floor(mapW))
    local h = max(1, floor(mapH))
    local total = w * h
    self.mapW = w
    self.mapH = h
    self.chunksX = ceil(w / CHUNK_SIZE)
    self.chunksY = ceil(h / CHUNK_SIZE)

    -- SoA 1D arrays indexed by y * mapW + x
    self.biome_grid = allocArray("uint8_t", total)
    self.elevation_grid = allocArray("int16_t", total)
    self.slope_radius_grid = allocArray("uint8_t", total)
    self.tile_flags_grid = allocArray("uint8_t", total)
    self.footprint_grid = allocArray("uint16_t", total)
    self.chunk_dirty_flags = allocArray("uint8_t", self.chunksX * self.chunksY)

    local defaultBiome = Config.BIOME_ID.grass
    for i = 0, total - 1 do
        self.biome_grid[i] = defaultBiome
        self.footprint_grid[i] = BIT_FLAT_GROUND
    end
    for c = 0, self.chunksX * self.chunksY - 1 do
        self.chunk_dirty_flags[c] = 1
    end
    self._elevRangeDirty = true
    self._elevationVersion = (self._elevationVersion or 0) + 1
    self._minElevation = 0.0
    self._maxElevation = 0.0
    return self
end

function TerrainGrid:getElevationVersion()
    return self._elevationVersion or 0
end

function TerrainGrid:inBounds(gx, gy)
    return gx >= 0 and gy >= 0 and gx < self.mapW and gy < self.mapH
end

function TerrainGrid:index(gx, gy)
    return gy * self.mapW + gx
end

function TerrainGrid:chunkIndex(cx, cy)
    return cy * self.chunksX + cx
end

-- Dirty-chunk tracking (strictly isolated to touched 32x32 chunks + Dual-Grid seam neighbor)
function TerrainGrid:markChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        self.chunk_dirty_flags[cy * self.chunksX + cx] = 1
    end
end

function TerrainGrid:isChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        return self.chunk_dirty_flags[cy * self.chunksX + cx] ~= 0
    end
    return false
end

function TerrainGrid:clearDirtyChunk(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksX and cy < self.chunksY then
        self.chunk_dirty_flags[cy * self.chunksX + cx] = 0
    end
end

function TerrainGrid:clearAllDirty()
    local total = self.chunksX * self.chunksY
    for i = 0, total - 1 do
        self.chunk_dirty_flags[i] = 0
    end
end

function TerrainGrid:getDirtyChunks()
    local list = {}
    for cy = 0, self.chunksY - 1 do
        local row = cy * self.chunksX
        for cx = 0, self.chunksX - 1 do
            if self.chunk_dirty_flags[row + cx] ~= 0 then
                list[#list + 1] = { cx = cx, cy = cy }
            end
        end
    end
    return list
end

function TerrainGrid:markTileDirty(gx, gy)
    if not self:inBounds(gx, gy) then
        return
    end
    local cx = floor(gx / CHUNK_SIZE)
    local cy = floor(gy / CHUNK_SIZE)
    self:markChunkDirty(cx, cy)
    -- Only spill across chunk border if directly on the 1-tile Dual-Grid seam
    local lx = gx - cx * CHUNK_SIZE
    local ly = gy - cy * CHUNK_SIZE
    if lx == 0 and cx > 0 then self:markChunkDirty(cx - 1, cy) end
    if lx == CHUNK_SIZE - 1 and cx + 1 < self.chunksX then self:markChunkDirty(cx + 1, cy) end
    if ly == 0 and cy > 0 then self:markChunkDirty(cx, cy - 1) end
    if ly == CHUNK_SIZE - 1 and cy + 1 < self.chunksY then self:markChunkDirty(cx, cy + 1) end
    if lx == 0 and ly == 0 and cx > 0 and cy > 0 then self:markChunkDirty(cx - 1, cy - 1) end
    if lx == CHUNK_SIZE - 1 and ly == 0 and cx + 1 < self.chunksX and cy > 0 then
        self:markChunkDirty(cx + 1, cy - 1)
    end
    if lx == 0 and ly == CHUNK_SIZE - 1 and cx > 0 and cy + 1 < self.chunksY then
        self:markChunkDirty(cx - 1, cy + 1)
    end
    if lx == CHUNK_SIZE - 1 and ly == CHUNK_SIZE - 1 and cx + 1 < self.chunksX and cy + 1 < self.chunksY then
        self:markChunkDirty(cx + 1, cy + 1)
    end
end

-- Raw grid accessors
function TerrainGrid:getBiomeId(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    return self.biome_grid[gy * self.mapW + gx]
end

function TerrainGrid:setBiomeId(gx, gy, biomeId)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local b = clampInt(floor(biomeId or 0), 0, 255)
    if self.biome_grid[idx] ~= b then
        self.biome_grid[idx] = b
        if Config.isArchitecturalBiomeId(b) then
            self.tile_flags_grid[idx] = bor(self.tile_flags_grid[idx], TILE_FLAG_ARCHITECTURAL)
        else
            self.tile_flags_grid[idx] = band(self.tile_flags_grid[idx], bnot(TILE_FLAG_ARCHITECTURAL))
        end
        if b == Config.BIOME_ID.cobble or b == Config.BIOME_ID.courtyard then
            self.footprint_grid[idx] = bor(self.footprint_grid[idx], BIT_ROAD)
        end
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainGrid:getElevationFixed(gx, gy)
    local x = clampInt(gx, 0, self.mapW - 1)
    local y = clampInt(gy, 0, self.mapH - 1)
    return self.elevation_grid[y * self.mapW + x]
end

function TerrainGrid:getElevation(gx, gy)
    return Config.fixedToFloat(self:getElevationFixed(gx, gy))
end

function TerrainGrid:setElevationFixed(gx, gy, fpVal)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local v = clampInt(floor(fpVal or 0), -32768, 32767)
    if self.elevation_grid[idx] ~= v then
        self.elevation_grid[idx] = v
        self._elevRangeDirty = true
        self._elevationVersion = (self._elevationVersion or 0) + 1
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainGrid:getElevationRange()
    if self._elevRangeDirty then
        local total = self.mapW * self.mapH
        if total <= 0 or not self.elevation_grid then
            self._minElevation = 0.0
            self._maxElevation = 0.0
        else
            local lo = self.elevation_grid[0]
            local hi = lo
            for i = 1, total - 1 do
                local v = self.elevation_grid[i]
                if v < lo then lo = v end
                if v > hi then hi = v end
            end
            self._minElevation = lo * ELEV_INV_SCALE
            self._maxElevation = hi * ELEV_INV_SCALE
        end
        self._elevRangeDirty = false
    end
    return self._minElevation, self._maxElevation
end

function TerrainGrid:setElevation(gx, gy, worldHeight)
    return self:setElevationFixed(gx, gy, Config.floatToFixed(worldHeight or 0))
end

function TerrainGrid:getSlopeRadius(gx, gy)
    local x = clampInt(gx, 0, self.mapW - 1)
    local y = clampInt(gy, 0, self.mapH - 1)
    return self.slope_radius_grid[y * self.mapW + x]
end

function TerrainGrid:setSlopeRadius(gx, gy, radiusByte)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local v = clampInt(floor(radiusByte or 0), 0, 255)
    if self.slope_radius_grid[idx] ~= v then
        self.slope_radius_grid[idx] = v
        self._elevationVersion = (self._elevationVersion or 0) + 1
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainGrid:getTileFlags(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    return self.tile_flags_grid[gy * self.mapW + gx]
end

function TerrainGrid:setTileFlags(gx, gy, flags)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local f = clampInt(floor(flags or 0), 0, 255)
    if self.tile_flags_grid[idx] ~= f then
        self.tile_flags_grid[idx] = f
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainGrid:getFootprint(gx, gy)
    if not self:inBounds(gx, gy) then
        return BIT_CLIFF_WALL
    end
    return self.footprint_grid[gy * self.mapW + gx]
end

function TerrainGrid:hasFootprintBit(gx, gy, mask)
    return band(self:getFootprint(gx, gy), mask) ~= 0
end

function TerrainGrid:setFootprintBit(gx, gy, mask)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local prev = self.footprint_grid[idx]
    local nextVal = bor(prev, mask)
    if nextVal ~= prev then
        self.footprint_grid[idx] = nextVal
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

function TerrainGrid:clearFootprintBit(gx, gy, mask)
    if not self:inBounds(gx, gy) then return false end
    local idx = gy * self.mapW + gx
    local prev = self.footprint_grid[idx]
    local nextVal = band(prev, bnot(mask))
    if nextVal ~= prev then
        self.footprint_grid[idx] = nextVal
        self:markTileDirty(gx, gy)
        return true
    end
    return false
end

-- Fast allocation-free height-only evaluator for sprite Y-anchoring and shadow queries.
function TerrainGrid:sample_height(wx, wy)
    local w = self.mapW
    local h = self.mapH
    if w <= 0 or h <= 0 then
        return 0.0
    end
    local sx = wx - 0.5
    local sy = wy - 0.5
    local x0 = floor(sx)
    local y0 = floor(sy)
    local fx = sx - x0
    local fy = sy - y0

    local wm1 = w - 1
    local hm1 = h - 1
    local cx0 = x0 < 0 and 0 or (x0 > wm1 and wm1 or x0)
    local cx1 = x0 + 1
    cx1 = cx1 < 0 and 0 or (cx1 > wm1 and wm1 or cx1)
    local cy0 = y0 < 0 and 0 or (y0 > hm1 and hm1 or y0)
    local cy1 = y0 + 1
    cy1 = cy1 < 0 and 0 or (cy1 > hm1 and hm1 or cy1)

    local row0 = cy0 * w
    local row1 = cy1 * w
    local i00 = row0 + cx0
    local i10 = row0 + cx1
    local i01 = row1 + cx0
    local i11 = row1 + cx1

    local elevArr = self.elevation_grid
    local fpTL = elevArr[i00]
    local fpTR = elevArr[i10]
    local fpBL = elevArr[i01]
    local fpBR = elevArr[i11]

    -- Ultra-fast flat-cell exit (integer compare, zero float math)
    if fpTL == fpTR and fpTL == fpBL and fpTL == fpBR then
        return fpTL * ELEV_INV_SCALE
    end

    local hTL = fpTL * ELEV_INV_SCALE
    local hTR = fpTR * ELEV_INV_SCALE
    local hBL = fpBL * ELEV_INV_SCALE
    local hBR = fpBR * ELEV_INV_SCALE

    local slopeArr = self.slope_radius_grid
    local rNorm = (slopeArr[i00] + slopeArr[i10] + slopeArr[i01] + slopeArr[i11]) * (0.25 * INV_255)
    local bandW = W_CLIFF + W_SPAN * rNorm
    local e0 = 0.5 - bandW
    local e1 = 0.5 + bandW
    local invDenom = (e1 - e0) > 1e-6 and (1.0 / (e1 - e0)) or 0.0
    local lin = (rNorm - 0.5) * 2.0
    if lin < 0.0 then lin = 0.0 elseif lin > 1.0 then lin = 1.0 end

    local flagsArr = self.tile_flags_grid
    local aTL = band(flagsArr[i00], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aTR = band(flagsArr[i10], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBL = band(flagsArr[i01], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBR = band(flagsArr[i11], TILE_FLAG_ARCHITECTURAL) ~= 0

    -- Fast 2-tier scalar path (zero table traffic; covers plateau rims & ramps)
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

    -- General 3-4 tier path using preallocated scratch buffers
    local nTiers = 0
    nTiers = insertSortedTier(hTL, aTL, nTiers)
    nTiers = insertSortedTier(hTR, aTR, nTiers)
    nTiers = insertSortedTier(hBL, aBL, nTiers)
    nTiers = insertSortedTier(hBR, aBR, nTiers)

    local heightVal = _scratchTiers[1]
    for k = 2, nTiers do
        local tierH = _scratchTiers[k]
        local dH = tierH - _scratchTiers[k - 1]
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

-- Pure CPU SDF height & gradient evaluator synchronized pixel-for-pixel with GPU shader:
--   H(x,y) = H_base + sum_k smoothstep(0.5 - w, 0.5 + w, d_k) * dH_tier
--   w = mix(W_CLIFF, W_RAMP, rAvg)
--   d_k sampled from the exact 16-mask SDF formula mirrored in assets/tiles/sdf_atlas_rg16.bin.
-- Optimized for high-frequency unit queries: zero allocations, integer flat-cell exit,
-- localized upvalues, and a scalar 2-tier fast path bypassing scratch buffers.
-- Returns: height, dHdx, dHdy, gradMag, bandWidth
function TerrainGrid:sample_height_and_grad(wx, wy)
    local w = self.mapW
    local h = self.mapH
    if w <= 0 or h <= 0 then
        return 0.0, 0.0, 0.0, 0.0, W_CLIFF
    end
    local sx = wx - 0.5
    local sy = wy - 0.5
    local x0 = floor(sx)
    local y0 = floor(sy)
    local fx = sx - x0
    local fy = sy - y0

    local wm1 = w - 1
    local hm1 = h - 1
    local cx0 = x0 < 0 and 0 or (x0 > wm1 and wm1 or x0)
    local cx1 = x0 + 1
    cx1 = cx1 < 0 and 0 or (cx1 > wm1 and wm1 or cx1)
    local cy0 = y0 < 0 and 0 or (y0 > hm1 and hm1 or y0)
    local cy1 = y0 + 1
    cy1 = cy1 < 0 and 0 or (cy1 > hm1 and hm1 or cy1)

    local row0 = cy0 * w
    local row1 = cy1 * w
    local i00 = row0 + cx0
    local i10 = row0 + cx1
    local i01 = row1 + cx0
    local i11 = row1 + cx1

    local elevArr = self.elevation_grid
    local slopeArr = self.slope_radius_grid
    local fpTL = elevArr[i00]
    local fpTR = elevArr[i10]
    local fpBL = elevArr[i01]
    local fpBR = elevArr[i11]

    -- Ultra-fast flat-cell exit: 4 equal fixed-point corners => zero gradient
    if fpTL == fpTR and fpTL == fpBL and fpTL == fpBR then
        local rMax = slopeArr[i00]
        local r1 = slopeArr[i10]
        local r2 = slopeArr[i01]
        local r3 = slopeArr[i11]
        if r1 > rMax then rMax = r1 end
        if r2 > rMax then rMax = r2 end
        if r3 > rMax then rMax = r3 end
        return fpTL * ELEV_INV_SCALE, 0.0, 0.0, 0.0, W_CLIFF + W_SPAN * (rMax * INV_255)
    end

    local hTL = fpTL * ELEV_INV_SCALE
    local hTR = fpTR * ELEV_INV_SCALE
    local hBL = fpBL * ELEV_INV_SCALE
    local hBR = fpBR * ELEV_INV_SCALE

    -- Synchronized smoothstep band width from local slope_radius_grid: mix(W_CLIFF, W_RAMP, rAvg)
    local rNorm = (slopeArr[i00] + slopeArr[i10] + slopeArr[i01] + slopeArr[i11]) * (0.25 * INV_255)
    local bandW = W_CLIFF + W_SPAN * rNorm
    local e0 = 0.5 - bandW
    local e1 = 0.5 + bandW
    local denom = e1 - e0
    local invDenom = denom > 1e-6 and (1.0 / denom) or 0.0
    -- Linearize high slope-radius ramps so |grad H| stays constant with zero terrace striping
    local lin = (rNorm - 0.5) * 2.0
    if lin < 0.0 then lin = 0.0 elseif lin > 1.0 then lin = 1.0 end

    local flagsArr = self.tile_flags_grid
    local aTL = band(flagsArr[i00], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aTR = band(flagsArr[i10], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBL = band(flagsArr[i01], TILE_FLAG_ARCHITECTURAL) ~= 0
    local aBR = band(flagsArr[i11], TILE_FLAG_ARCHITECTURAL) ~= 0

    -- Fast 2-tier scalar path (bypasses scratch arrays & sorting for plateau edges & ramps)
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

    local heightVal = _scratchTiers[1]
    local dHdx = 0.0
    local dHdy = 0.0

    for k = 2, nTiers do
        local tierH = _scratchTiers[k]
        local dH = tierH - _scratchTiers[k - 1]
        local mask = 0
        local useArch = false
        if hTL >= tierH - 1e-6 then
            mask = mask + MASK_TL
            if aTL then useArch = true end
        end
        if hTR >= tierH - 1e-6 then
            mask = mask + MASK_TR
            if aTR then useArch = true end
        end
        if hBL >= tierH - 1e-6 then
            mask = mask + MASK_BL
            if aBL then useArch = true end
        end
        if hBR >= tierH - 1e-6 then
            mask = mask + MASK_BR
            if aBR then useArch = true end
        end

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

    local gradMag = sqrt(dHdx * dHdx + dHdy * dHdy)
    return heightVal, dHdx, dHdy, gradMag, bandW
end

-- Returns unit surface normal matching GPU normalize(vec3(-dHdx, -dHdy, 1.0))
function TerrainGrid:sample_normal(wx, wy)
    local _, dHdx, dHdy = self:sample_height_and_grad(wx, wy)
    return Config.gradientToNormal(dHdx, dHdy)
end

-- Aliases with camelCase for Lua style consistency
TerrainGrid.sampleHeight = TerrainGrid.sample_height
TerrainGrid.sampleHeightAndGrad = TerrainGrid.sample_height_and_grad
TerrainGrid.sampleNormal = TerrainGrid.sample_normal

-- Shared probe offsets guaranteeing exact CPU/GPU passability parity across cell centers,
-- R_pad cliff overhang margins, shared edge midpoints, and Dual-Grid cell corners.
local CLASSIFY_EDGE_OFFSETS = {
    { 0.0, 0.0 },
    { -0.5, 0.0 }, { 0.5, 0.0 }, { 0.0, -0.5 }, { 0.0, 0.5 },
    { -0.5, -0.5 }, { 0.5, -0.5 }, { -0.5, 0.5 }, { 0.5, 0.5 },
}

-- Classifies logic cell (gx, gy) strictly from sample_height_and_grad using synchronized
-- smoothstep band widths mix(W_CLIFF, W_RAMP, r), R_PAD overhang probes, and TAU_FLAT/TAU_WALK.
-- Preserves persistent manual flags BIT_OCCUPIED and BIT_ROAD.
function TerrainGrid:classifyCell(gx, gy)
    if not self:inBounds(gx, gy) then
        return BIT_CLIFF_WALL
    end
    local idx = gy * self.mapW + gx
    local prev = self.footprint_grid[idx]
    local preserved = band(prev, bor(BIT_OCCUPIED, BIT_ROAD))

    local biomeId = self.biome_grid[idx]
    if Config.isWaterBiomeId(biomeId) then
        return bor(preserved, BIT_WATER)
    end

    local cx = gx + 0.5
    local cy = gy + 0.5
    local rPad = Config.R_PAD
    local maxGrad = 0.0

    for p = 1, #CLASSIFY_EDGE_OFFSETS do
        local off = CLASSIFY_EDGE_OFFSETS[p]
        local _, _, _, g = self:sample_height_and_grad(cx + off[1], cy + off[2])
        if g > maxGrad then
            maxGrad = g
        end
    end

    -- Cliff overhang safety margin probes at distance R_PAD inside the cell footprint
    if rPad > 0.0 and rPad < 0.5 then
        local _, _, _, gL = self:sample_height_and_grad(cx - rPad, cy)
        local _, _, _, gR = self:sample_height_and_grad(cx + rPad, cy)
        local _, _, _, gT = self:sample_height_and_grad(cx, cy - rPad)
        local _, _, _, gB = self:sample_height_and_grad(cx, cy + rPad)
        if gL > maxGrad then maxGrad = gL end
        if gR > maxGrad then maxGrad = gR end
        if gT > maxGrad then maxGrad = gT end
        if gB > maxGrad then maxGrad = gB end
    end

    local terrainBit = Config.classifyGradient(maxGrad)
    return bor(preserved, terrainBit)
end

function TerrainGrid:recomputeCell(gx, gy)
    if not self:inBounds(gx, gy) then return 0 end
    local idx = gy * self.mapW + gx
    local nextFlags = self:classifyCell(gx, gy)
    if nextFlags ~= self.footprint_grid[idx] then
        self.footprint_grid[idx] = nextFlags
        self:markTileDirty(gx, gy)
    end
    return nextFlags
end

function TerrainGrid:recomputeRegion(minX, minY, maxX, maxY)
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

function TerrainGrid:recomputeAll()
    self:recomputeRegion(0, 0, self.mapW - 1, self.mapH - 1)
end

-- Queries footprint_grid exclusively for walkability.
function TerrainGrid:isWalkableCell(gx, gy)
    if not self:inBounds(gx, gy) then
        return false
    end
    local f = self.footprint_grid[gy * self.mapW + gx]
    return band(f, bor(BIT_CLIFF_WALL, BIT_WATER, BIT_OCCUPIED)) == 0
end

-- Queries footprint_grid exclusively for building placement (flat ground, no cliffs/slopes/water).
function TerrainGrid:canPlaceFootprint(gx, gy, w, h, allowOccupied)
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
            local f = self.footprint_grid[y * self.mapW + x]
            if band(f, BIT_WATER) ~= 0 then
                return false, "water"
            end
            if band(f, BIT_CLIFF_WALL) ~= 0 then
                return false, "cliff"
            end
            if band(f, BIT_WALKABLE_SLOPE) ~= 0 then
                return false, "slope"
            end
            if not allowOccupied and band(f, BIT_OCCUPIED) ~= 0 then
                return false, "occupied"
            end
            if band(f, blockMask) ~= 0 or band(f, BIT_FLAT_GROUND) == 0 then
                return false, "not_flat"
            end
        end
    end
    return true, nil
end

-- Computes flat-ground coverage ratio (over playable non-water tiles)
-- and counts contiguous padSize x padSize flat pads.
function TerrainGrid:getFlatGroundStats(minPadSize)
    local padSize = minPadSize or Config.FLAT_PAD_MIN_SIZE
    local w = self.mapW
    local h = self.mapH
    local playable = 0
    local flat = 0
    local slope = 0
    local cliff = 0
    local water = 0

    for i = 0, w * h - 1 do
        local f = self.footprint_grid[i]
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

    -- Maximal square DP to detect contiguous flat pads >= padSize x padSize in O(W*H)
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
            local f = self.footprint_grid[rowOff + x]
            local isFlat = band(f, BIT_FLAT_GROUND) ~= 0
                and band(f, bor(BIT_WATER, BIT_CLIFF_WALL, BIT_WALKABLE_SLOPE)) == 0
            if isFlat then
                local val
                if x == 0 or y == 0 then
                    val = 1
                else
                    local a = prevRow[x]
                    local b = curRow[x - 1]
                    local c = prevRow[x - 1]
                    local m = a
                    if b < m then m = b end
                    if c < m then m = c end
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

-- Map-gen / legacy-migration pass guaranteeing >= minRatio (default 60%)
-- contiguous BIT_FLAT_GROUND and at least one minPadSize x minPadSize buildable plateau.
function TerrainGrid:ensureFlatGroundGuarantee(minRatio, minPadSize)
    local targetRatio = minRatio or Config.FLAT_GROUND_MIN_RATIO
    local padSize = minPadSize or Config.FLAT_PAD_MIN_SIZE
    local w = self.mapW
    local h = self.mapH
    if w <= 0 or h <= 0 then
        return self:getFlatGroundStats(padSize)
    end

    self:recomputeAll()
    local stats = self:getFlatGroundStats(padSize)
    if stats.flatRatio >= targetRatio and stats.meetsPad then
        return stats
    end

    -- Determine dominant elevation bucket (rounded to nearest 0.5 tier) among non-water tiles
    local counts = {}
    local bestFp = 0
    local bestCount = -1
    for i = 0, w * h - 1 do
        if not Config.isWaterBiomeId(self.biome_grid[i]) then
            local fp = self.elevation_grid[i]
            local bucket = floor((fp + 64) / 128) * 128
            local c = (counts[bucket] or 0) + 1
            counts[bucket] = c
            if c > bestCount then
                bestCount = c
                bestFp = bucket
            end
        end
    end

    -- Guarantee at least one padSize x padSize contiguous flat pad around map center
    local padMargin = 1
    local halfW = floor((padSize + padMargin * 2) * 0.5)
    local cx = floor(w * 0.5)
    local cy = floor(h * 0.5)
    local px0 = clampInt(cx - halfW, 0, w - 1)
    local py0 = clampInt(cy - halfW, 0, h - 1)
    local px1 = clampInt(px0 + padSize + padMargin * 2 - 1, 0, w - 1)
    local py1 = clampInt(py0 + padSize + padMargin * 2 - 1, 0, h - 1)
    if not stats.meetsPad then
        for y = py0, py1 do
            for x = px0, px1 do
                local idx = y * w + x
                if Config.isWaterBiomeId(self.biome_grid[idx]) then
                    self:setBiomeId(x, y, Config.BIOME_ID.grass)
                end
                self:setElevationFixed(x, y, bestFp)
                self:setSlopeRadius(x, y, 0)
            end
        end
        self:recomputeRegion(max(0, px0 - 2), max(0, py0 - 2), min(w - 1, px1 + 2), min(h - 1, py1 + 2))
        stats = self:getFlatGroundStats(padSize)
    end

    -- If flat ratio is still below target, expand contiguous plateau outward from center
    -- by flattening non-water tiles within a growing Chebyshev radius.
    if stats.flatRatio < targetRatio then
        local maxRadius = max(w, h)
        local radius = halfW + 1
        while radius <= maxRadius and stats.flatRatio < targetRatio do
            local x0 = clampInt(cx - radius, 0, w - 1)
            local y0 = clampInt(cy - radius, 0, h - 1)
            local x1 = clampInt(cx + radius, 0, w - 1)
            local y1 = clampInt(cy + radius, 0, h - 1)
            for y = y0, y1 do
                for x = x0, x1 do
                    local idx = y * w + x
                    if not Config.isWaterBiomeId(self.biome_grid[idx]) then
                        if self.elevation_grid[idx] ~= bestFp then
                            self:setElevationFixed(x, y, bestFp)
                            self:setSlopeRadius(x, y, 0)
                        end
                    end
                end
            end
            self:recomputeRegion(max(0, x0 - 1), max(0, y0 - 1), min(w - 1, x1 + 1), min(h - 1, y1 + 1))
            stats = self:getFlatGroundStats(padSize)
            -- Jump in steps sized to stay fast on large maps (e.g. 512x512)
            radius = radius + max(2, floor(min(w, h) * 0.05))
        end
    end

    return stats
end

-- Migrates legacy chunked map tables into decoupled SoA arrays.
function TerrainGrid:syncFromLegacyMap(map, options)
    if not map then return false end
    local opts = options or {}
    local chunkW = _G.chunkWidth or 64
    local chunkH = _G.chunkHeight or chunkW
    local mapW = map.mapWidthInTiles or ((_G.chunksWide or 0) * chunkW)
    local mapH = map.mapHeightInTiles or ((_G.chunksHigh or _G.chunksWide or 0) * chunkH)
    if mapW <= 0 or mapH <= 0 then
        return false
    end
    if self.mapW ~= mapW or self.mapH ~= mapH or not self.biome_grid then
        self:allocate(mapW, mapH)
    end

    local terrain = map.terrain
    local heightmap = map.heightmap
    local water = map.water
    local hScale = Config.LEGACY_HEIGHT_TO_SDF

    for gy = 0, mapH - 1 do
        local cy = floor(gy / chunkH)
        local lo = gy % chunkH
        local rowOff = gy * mapW
        for gx = 0, mapW - 1 do
            local cx = floor(gx / chunkW)
            local li = gx % chunkW
            local idx = rowOff + gx

            local tChunk = terrain and rawget(terrain, cx)
            tChunk = tChunk and rawget(tChunk, cy)
            local tRow = tChunk and rawget(tChunk, li)
            local legacyBiome = tRow and rawget(tRow, lo)

            local wRow = water and rawget(water, gx)
            local isWaterFlag = (wRow and rawget(wRow, gy)) == true
            local biomeId = isWaterFlag and Config.BIOME_ID.water or Config.biomeIdFromLegacy(legacyBiome)
            self.biome_grid[idx] = biomeId
            if Config.isArchitecturalBiomeId(biomeId) then
                self.tile_flags_grid[idx] = TILE_FLAG_ARCHITECTURAL
            else
                self.tile_flags_grid[idx] = 0
            end

            local hChunk = heightmap and rawget(heightmap, cx)
            hChunk = hChunk and rawget(hChunk, cy)
            local hRow = hChunk and rawget(hChunk, li)
            local legacyH = (hRow and rawget(hRow, lo)) or 0
            if Config.isWaterBiomeId(biomeId) then
                self.elevation_grid[idx] = Config.floatToFixed(Config.WATER_HEIGHT)
            else
                self.elevation_grid[idx] = Config.floatToFixed(legacyH * hScale)
            end
            self.slope_radius_grid[idx] = 0
        end
    end

    if opts.enforceFlatGround ~= false then
        self:ensureFlatGroundGuarantee(opts.minFlatRatio, opts.minPadSize)
    else
        self:recomputeAll()
    end

    if opts.clearDirty then
        self:clearAllDirty()
    end
    self._elevRangeDirty = true
    self._elevationVersion = (self._elevationVersion or 0) + 1
    return true
end

-- Pushes decoupled SoA elevation & walkability back to legacy map tables (interim adapter).
function TerrainGrid:syncToLegacyMap(map)
    if not map then return false end
    local chunkW = _G.chunkWidth or 64
    local chunkH = _G.chunkHeight or chunkW
    local invScale = Config.SDF_TO_LEGACY_HEIGHT
    local w = self.mapW
    local h = self.mapH

    for gy = 0, h - 1 do
        local cy = floor(gy / chunkH)
        local lo = gy % chunkH
        local rowOff = gy * w
        for gx = 0, w - 1 do
            local idx = rowOff + gx
            local cx = floor(gx / chunkW)
            local li = gx % chunkW
            local f = self.footprint_grid[idx]

            if map.heightmap and map.heightmap[cx] and map.heightmap[cx][cy] and map.heightmap[cx][cy][li] then
                if band(f, BIT_WATER) == 0 then
                    map.heightmap[cx][cy][li][lo] = Config.fixedToFloat(self.elevation_grid[idx]) * invScale
                end
            end
            if map.collisionMap and gx < (map.mapWidthInTiles or w) and gy < (map.mapHeightInTiles or h) then
                local walkable = (band(f, bor(BIT_CLIFF_WALL, BIT_WATER, BIT_OCCUPIED)) == 0) and 0 or 1
                map.collisionMap[gx][gy] = walkable
            end
        end
    end
    return true
end

return TerrainGrid
