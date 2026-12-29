-- Derived FFI spatial index: maps tile (gx, gy) -> intrusive singly-linked entity list
-- via SpatialTileHeads[gy * worldW + gx] and SK_Position.next_in_tile.
-- Pure derived cache: never serialized and always rebuildable from authoritative Position pool.

local ffi = require("ffi")
local FfiDefs = require("src.ecs.ffi_defs")

local CHUNK_SIZE = FfiDefs.CHUNK_SIZE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local SLOT_MASK = FfiDefs.SLOT_MASK
local bit = require("bit")
local band, rshift = bit.band, bit.rshift
local floor = math.floor

local Spatial = {}
Spatial.__index = Spatial

---@param world table FFI ECS World instance.
---@return table
function Spatial.new(world)
    if not world then
        error("Spatial.new requires an ECS World instance", 2)
    end
    local posPool = world:getPool("Position")
    if not posPool then
        error("Spatial.new: world has no 'Position' pool", 2)
    end

    local totalTiles = world.worldW * world.worldH
    local headEid = ffi.new("uint32_t[?]", totalTiles)
    local linkedTile = ffi.new("int32_t[?]", world.maxEntities)
    ffi.fill(linkedTile, world.maxEntities * 4, 0xFF) -- -1 in two's complement

    local self = setmetatable({
        world = world,
        posPool = posPool,
        worldW = world.worldW,
        worldH = world.worldH,
        totalTiles = totalTiles,
        headEid = headEid,
        linkedTile = linkedTile,
        _dirty = true,
        _lastPosCount = -1,
        _lastAliveCount = -1,
        rebuildCount = 0,
    }, Spatial)

    return self
end

function Spatial:markDirty()
    self._dirty = true
end

function Spatial:clear()
    ffi.fill(self.headEid, self.totalTiles * 4, 0)
    ffi.fill(self.linkedTile, self.world.maxEntities * 4, 0xFF)
    self._dirty = true
    self._lastPosCount = -1
    self._lastAliveCount = -1
end

---Rebuilds all tile linked-list chains deterministically from the dense Position pool.
function Spatial:rebuildAll()
    local world = self.world
    local posPool = self.posPool
    local headEid = self.headEid
    local linkedTile = self.linkedTile
    local ww = self.worldW
    local wh = self.worldH

    ffi.fill(headEid, self.totalTiles * 4, 0)
    ffi.fill(linkedTile, world.maxEntities * 4, 0xFF)

    local count = posPool.count
    local eids = posPool.denseToEid
    local data = posPool.data
    -- Iterate in reverse so head order matches ascending dense index order.
    for i = count - 1, 0, -1 do
        local eid = eids[i]
        local pos = data[i]
        local gx = pos.gx
        local gy = pos.gy
        if gx < ww and gy < wh then
            local tidx = gy * ww + gx
            pos.next_in_tile = headEid[tidx]
            headEid[tidx] = eid
            linkedTile[band(eid, SLOT_MASK)] = tidx
        else
            pos.next_in_tile = 0
        end
    end

    self._dirty = false
    self._lastPosCount = count
    self._lastAliveCount = world.aliveCount
    self.rebuildCount = self.rebuildCount + 1
end

local function unlinkFromTile(self, eid, tidx)
    if tidx < 0 or tidx >= self.totalTiles then
        return false
    end
    local posPool = self.posPool
    local posData = posPool.data
    local headEid = self.headEid
    local prevIdx = nil
    local cur = headEid[tidx]
    local guard = 0
    while cur ~= 0 and guard < 65536 do
        guard = guard + 1
        local curIdx = posPool:denseIndexOf(cur)
        if cur == eid then
            local nxt = curIdx ~= nil and posData[curIdx].next_in_tile or 0
            if prevIdx == nil then
                headEid[tidx] = nxt
            else
                posData[prevIdx].next_in_tile = nxt
            end
            if curIdx ~= nil then
                posData[curIdx].next_in_tile = 0
            end
            return true
        end
        if curIdx == nil then
            break
        end
        prevIdx = curIdx
        cur = posData[curIdx].next_in_tile
    end
    return false
end

---O(1) incremental link of an entity at its current Position (gx, gy).
function Spatial:linkEntity(eid)
    local posPool = self.posPool
    local pIdx = posPool:denseIndexOf(eid)
    if pIdx == nil then
        return false
    end
    local posData = posPool.data
    local slot = band(eid, SLOT_MASK)
    local prevTidx = self.linkedTile[slot]
    local gx = posData[pIdx].gx
    local gy = posData[pIdx].gy
    if gx >= self.worldW or gy >= self.worldH then
        if prevTidx >= 0 then
            unlinkFromTile(self, eid, prevTidx)
            self.linkedTile[slot] = -1
            local oldGx = prevTidx % self.worldW
            local oldGy = floor(prevTidx / self.worldW)
            self.world:markChunkDirty(rshift(oldGx, CHUNK_SHIFT), rshift(oldGy, CHUNK_SHIFT))
        end
        return false
    end
    local newTidx = gy * self.worldW + gx
    if prevTidx == newTidx then
        return true
    end
    if prevTidx >= 0 then
        unlinkFromTile(self, eid, prevTidx)
        local oldGx = prevTidx % self.worldW
        local oldGy = floor(prevTidx / self.worldW)
        self.world:markChunkDirty(rshift(oldGx, CHUNK_SHIFT), rshift(oldGy, CHUNK_SHIFT))
    end
    posData[pIdx].next_in_tile = self.headEid[newTidx]
    self.headEid[newTidx] = eid
    self.linkedTile[slot] = newTidx
    self.world:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
    return true
end

---O(1) incremental unlink (safe to call before or after destroying eid).
function Spatial:unlinkEntity(eid)
    if eid == 0 then
        return false
    end
    local slot = band(eid, SLOT_MASK)
    local prevTidx = self.linkedTile[slot]
    if prevTidx < 0 then
        return false
    end
    unlinkFromTile(self, eid, prevTidx)
    self.linkedTile[slot] = -1
    local oldGx = prevTidx % self.worldW
    local oldGy = floor(prevTidx / self.worldW)
    self.world:markChunkDirty(rshift(oldGx, CHUNK_SHIFT), rshift(oldGy, CHUNK_SHIFT))
    return true
end

---Moves an entity to (newGx, newGy) in Position and updates SpatialTileHeads incrementally.
function Spatial:relocate(eid, newGx, newGy)
    local pos = self.posPool:get(eid)
    if not pos then
        return false
    end
    local oldGx, oldGy = pos.gx, pos.gy
    if oldGx == newGx and oldGy == newGy then
        return true
    end
    self:unlinkEntity(eid)
    pos.gx = newGx
    pos.gy = newGy
    self.world:markTileDirty(oldGx, oldGy)
    self.world:markTileDirty(newGx, newGy)
    return self:linkEntity(eid)
end

---Synchronizes the derived cache with World state (full rebuild only if dirty or counts drifted).
function Spatial:sync()
    if self._dirty
        or self.posPool.count ~= self._lastPosCount
        or self.world.aliveCount ~= self._lastAliveCount then
        self:rebuildAll()
        return true
    end
    return false
end

function Spatial:getHead(gx, gy)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return 0
    end
    return self.headEid[gy * self.worldW + gx]
end

---Iterates all living entities whose Position matches (gx, gy), safely skipping stale links.
---@param gx integer
---@param gy integer
---@param fn fun(eid: integer, pos: ffi.cdata*)
function Spatial:forEachAt(gx, gy, fn)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return
    end
    local world = self.world
    local posPool = self.posPool
    local cur = self.headEid[gy * self.worldW + gx]
    local guard = 0
    while cur ~= 0 and guard < 65536 do
        guard = guard + 1
        local pos = posPool:get(cur)
        if not pos then
            break
        end
        local nxt = pos.next_in_tile
        if world:alive(cur) and pos.gx == gx and pos.gy == gy then
            fn(cur, pos)
        end
        cur = nxt
    end
end

---Iterates all living entities anchored inside 32x32 chunk (cx, cy).
---@param cx integer
---@param cy integer
---@param fn fun(eid: integer, pos: ffi.cdata*)
function Spatial:forEachInChunk(cx, cy, fn)
    local x0 = cx * CHUNK_SIZE
    local y0 = cy * CHUNK_SIZE
    if x0 < 0 or y0 < 0 or x0 >= self.worldW or y0 >= self.worldH then
        return
    end
    local x1 = math.min(x0 + CHUNK_SIZE - 1, self.worldW - 1)
    local y1 = math.min(y0 + CHUNK_SIZE - 1, self.worldH - 1)
    local ww = self.worldW
    local headEid = self.headEid
    local world = self.world
    local posPool = self.posPool

    for gy = y0, y1 do
        local rowOff = gy * ww
        for gx = x0, x1 do
            local cur = headEid[rowOff + gx]
            if cur ~= 0 then
                local guard = 0
                while cur ~= 0 and guard < 65536 do
                    guard = guard + 1
                    local pos = posPool:get(cur)
                    if not pos then
                        break
                    end
                    local nxt = pos.next_in_tile
                    if world:alive(cur) and pos.gx == gx and pos.gy == gy then
                        fn(cur, pos)
                    end
                    cur = nxt
                end
            end
        end
    end
end

function Spatial:countAt(gx, gy)
    local n = 0
    self:forEachAt(gx, gy, function()
        n = n + 1
    end)
    return n
end

function Spatial:getEntitiesAt(gx, gy)
    local out = {}
    self:forEachAt(gx, gy, function(eid)
        out[#out + 1] = eid
    end)
    return out
end

function Spatial:memoryBytes()
    return (self.totalTiles + self.world.maxEntities) * 4
end

return Spatial
