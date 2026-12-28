-- Pure 100% FFI ECS World: generational entity directory, dense C-struct component pools,
-- dirty-tile / dirty-chunk FFI bitsets, and deterministic ordered system runner.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Pool = require("src.ecs.pool")

local band = bit.band
local bor = bit.bor
local bnot = bit.bnot
local lshift = bit.lshift
local rshift = bit.rshift

local MAX_ENTITIES = FfiDefs.MAX_ENTITIES
local SLOT_MASK = FfiDefs.SLOT_MASK
local GEN_SHIFT = FfiDefs.GEN_SHIFT
local GEN_MASK = FfiDefs.GEN_MASK
local ALIVE_FLAG = FfiDefs.ALIVE_FLAG
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local MAX_WORLD_SIDE = FfiDefs.MAX_WORLD_SIDE
local MAX_CHUNKS = FfiDefs.MAX_CHUNKS

local World = {}
World.__index = World

local function initFreeList(self)
    local maxE = self.maxEntities
    ffi.fill(self.genFlags, maxE * 4, 0)
    -- Push slots in descending order so the first created slot is 0 with gen 1 (eid = 1 << 17, never 0).
    for i = 0, maxE - 1 do
        self.freeList[i] = maxE - 1 - i
    end
    self.freeTop = maxE
    self.aliveCount = 0
end

local function normalizeDimension(val, fallback)
    local n = math.floor(val or fallback)
    local chunks = math.max(1, math.min(FfiDefs.MAX_CHUNKS_SIDE, math.ceil(n / FfiDefs.CHUNK_SIZE)))
    return chunks, chunks * FfiDefs.CHUNK_SIZE
end

---@param opts? table Optional { maxEntities, worldW, worldH, chunksW, chunksH, capacities, skipDefaultPools }
---@return table
function World.new(opts)
    local options = opts or {}
    local maxEntities = options.maxEntities or MAX_ENTITIES
    if type(maxEntities) ~= "number" or maxEntities <= 0 or maxEntities > MAX_ENTITIES or maxEntities ~= math.floor(maxEntities) then
        error(string.format("World.new: maxEntities must be in [1, %d]", MAX_ENTITIES), 2)
    end

    local chunksW, worldW
    local chunksH, worldH
    if options.chunksW then
        chunksW = math.max(1, math.min(FfiDefs.MAX_CHUNKS_SIDE, math.floor(options.chunksW)))
        worldW = chunksW * FfiDefs.CHUNK_SIZE
    else
        chunksW, worldW = normalizeDimension(options.worldW, 256)
    end
    if options.chunksH then
        chunksH = math.max(1, math.min(FfiDefs.MAX_CHUNKS_SIDE, math.floor(options.chunksH)))
        worldH = chunksH * FfiDefs.CHUNK_SIZE
    else
        chunksH, worldH = normalizeDimension(options.worldH, 256)
    end

    local totalTiles = worldW * worldH
    local tileWords = math.ceil(totalTiles / 32)
    local chunkWords = math.ceil(MAX_CHUNKS / 32)

    local self = setmetatable({
        maxEntities = maxEntities,
        genFlags = ffi.new("uint32_t[?]", maxEntities),
        freeList = ffi.new("uint32_t[?]", maxEntities),
        freeTop = 0,
        aliveCount = 0,
        chunksW = chunksW,
        chunksH = chunksH,
        worldW = worldW,
        worldH = worldH,
        totalTiles = totalTiles,
        tileWords = tileWords,
        chunkWords = chunkWords,
        dirtyTiles = ffi.new("uint32_t[?]", tileWords),
        dirtyChunks = ffi.new("uint32_t[?]", chunkWords),
        dirtyTileCount = 0,
        dirtyChunkCount = 0,
        pools = {},
        poolList = {},
        systems = {},
        _systemsDirty = false,
        _nextSystemSeq = 0,
    }, World)

    initFreeList(self)

    if not options.skipDefaultPools then
        local capOverrides = options.capacities or {}
        for i = 1, #FfiDefs.POOL_SCHEMAS do
            local schema = FfiDefs.POOL_SCHEMAS[i]
            local cap = capOverrides[schema.name] or math.min(schema.capacity, maxEntities)
            self:registerPool(schema.name, schema.ctype, cap)
        end
    end

    return self
end

---Registers a typed FFI dense component pool on the world.
---@param name string
---@param ctype string
---@param capacity integer
---@return table pool
function World:registerPool(name, ctype, capacity)
    if self.pools[name] ~= nil then
        error(string.format("World: pool '%s' already registered", name), 2)
    end
    local pool = Pool.new(name, ctype, capacity)
    self.pools[name] = pool
    self.poolList[#self.poolList + 1] = pool
    return pool
end

---@param name string
---@return table|nil
function World:getPool(name)
    return self.pools[name]
end

---Allocates a new generational uint32_t entity ID.
---@return integer eid
function World:create()
    if self.freeTop <= 0 then
        error(string.format("World: MAX_ENTITIES (%d) exhausted", self.maxEntities), 2)
    end
    local top = self.freeTop - 1
    self.freeTop = top
    local slot = self.freeList[top]
    local gen = band(self.genFlags[slot], GEN_MASK)
    if gen == 0 then
        gen = 1
    end
    self.genFlags[slot] = bor(gen, ALIVE_FLAG)
    self.aliveCount = self.aliveCount + 1
    return bor(slot, lshift(gen, GEN_SHIFT))
end

---Returns true iff eid refers to a currently living entity with matching generation.
---@param eid integer|nil
---@return boolean
function World:alive(eid)
    if not eid or eid == 0 then
        return false
    end
    local slot = band(eid, SLOT_MASK)
    if slot >= self.maxEntities then
        return false
    end
    local entry = self.genFlags[slot]
    if band(entry, ALIVE_FLAG) == 0 then
        return false
    end
    local gen = band(rshift(eid, GEN_SHIFT), GEN_MASK)
    return gen ~= 0 and band(entry, GEN_MASK) == gen
end

---Destroys an entity, swap-removing all attached components and bumping its slot generation.
---@param eid integer
---@return boolean destroyed
function World:destroy(eid)
    if not self:alive(eid) then
        return false
    end
    local poolList = self.poolList
    for i = 1, #poolList do
        poolList[i]:remove(eid)
    end
    local slot = band(eid, SLOT_MASK)
    local nextGen = band(self.genFlags[slot], GEN_MASK) + 1
    if nextGen > GEN_MASK then
        nextGen = 1
    end
    self.genFlags[slot] = nextGen
    local top = self.freeTop
    self.freeList[top] = slot
    self.freeTop = top + 1
    self.aliveCount = self.aliveCount - 1
    return true
end

function World:add(poolName, eid)
    if not self:alive(eid) then
        error(string.format("World:add('%s'): entity %s is not alive", tostring(poolName), tostring(eid)), 2)
    end
    local pool = self.pools[poolName]
    if not pool then
        error(string.format("World:add: unknown pool '%s'", tostring(poolName)), 2)
    end
    return pool:add(eid)
end

function World:get(poolName, eid)
    if not self:alive(eid) then
        return nil
    end
    local pool = self.pools[poolName]
    if not pool then
        return nil
    end
    return pool:get(eid)
end

function World:has(poolName, eid)
    if not self:alive(eid) then
        return false
    end
    local pool = self.pools[poolName]
    if not pool then
        return false
    end
    return pool:has(eid)
end

function World:remove(poolName, eid)
    local pool = self.pools[poolName]
    if not pool then
        return false
    end
    return pool:remove(eid)
end

---Sets optional user archetype flag bits (bits 16..31) on an alive entity.
---@param eid integer
---@param flagMask integer
function World:setFlags(eid, flagMask)
    if not self:alive(eid) then
        return false
    end
    local slot = band(eid, SLOT_MASK)
    local upper = lshift(band(flagMask, 0xFFFF), 16)
    self.genFlags[slot] = bor(band(self.genFlags[slot], 0xFFFF), upper)
    return true
end

---@param eid integer
---@return integer
function World:getFlags(eid)
    if not self:alive(eid) then
        return 0
    end
    return rshift(self.genFlags[band(eid, SLOT_MASK)], 16)
end

function World:getAliveCount()
    return self.aliveCount
end

---Marks a chunk dirty for derived-cache rebuilds (ControlMap, ShadowLightmap, sprite instance meshes).
---@param cx integer
---@param cy integer
---@return boolean
function World:markChunkDirty(cx, cy)
    if cx < 0 or cy < 0 or cx >= self.chunksW or cy >= self.chunksH then
        return false
    end
    local cidx = cy * self.chunksW + cx
    local wordIdx = rshift(cidx, 5)
    local mask = lshift(1, band(cidx, 31))
    local cur = self.dirtyChunks[wordIdx]
    if band(cur, mask) == 0 then
        self.dirtyChunks[wordIdx] = bor(cur, mask)
        self.dirtyChunkCount = self.dirtyChunkCount + 1
    end
    return true
end

---@param cx integer
---@param cy integer
---@return boolean
function World:isChunkDirty(cx, cy)
    if cx < 0 or cy < 0 or cx >= self.chunksW or cy >= self.chunksH then
        return false
    end
    local cidx = cy * self.chunksW + cx
    return band(self.dirtyChunks[rshift(cidx, 5)], lshift(1, band(cidx, 31))) ~= 0
end

---Marks a single tile and its owning 32x32 chunk dirty for derived Spatial/Nav/GPU rebuilds.
---@param gx integer
---@param gy integer
---@return boolean
function World:markTileDirty(gx, gy)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return false
    end
    local tidx = gy * self.worldW + gx
    local wordIdx = rshift(tidx, 5)
    local mask = lshift(1, band(tidx, 31))
    local cur = self.dirtyTiles[wordIdx]
    if band(cur, mask) == 0 then
        self.dirtyTiles[wordIdx] = bor(cur, mask)
        self.dirtyTileCount = self.dirtyTileCount + 1
    end
    self:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
    return true
end

---Marks an axis-aligned tile rectangle dirty (clamped to world bounds).
---@param gx integer
---@param gy integer
---@param w integer
---@param h integer
function World:markRectDirty(gx, gy, w, h)
    local x0 = math.max(0, math.floor(gx))
    local y0 = math.max(0, math.floor(gy))
    local x1 = math.min(self.worldW - 1, math.floor(gx + w - 1))
    local y1 = math.min(self.worldH - 1, math.floor(gy + h - 1))
    for ty = y0, y1 do
        for tx = x0, x1 do
            self:markTileDirty(tx, ty)
        end
    end
end

---@param gx integer
---@param gy integer
---@return boolean
function World:isTileDirty(gx, gy)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return false
    end
    local tidx = gy * self.worldW + gx
    return band(self.dirtyTiles[rshift(tidx, 5)], lshift(1, band(tidx, 31))) ~= 0
end

function World:clearDirtyTiles()
    if self.dirtyTileCount == 0 then
        return
    end
    ffi.fill(self.dirtyTiles, self.tileWords * 4, 0)
    self.dirtyTileCount = 0
end

function World:clearDirtyChunks()
    if self.dirtyChunkCount == 0 then
        return
    end
    ffi.fill(self.dirtyChunks, self.chunkWords * 4, 0)
    self.dirtyChunkCount = 0
end

function World:markAllDirty()
    for cy = 0, self.chunksH - 1 do
        for cx = 0, self.chunksW - 1 do
            self:markChunkDirty(cx, cy)
        end
    end
    local totalChunks = self.chunksW * self.chunksH
    local words = math.ceil(self.totalTiles / 32)
    for w = 0, words - 1 do
        self.dirtyTiles[w] = 0xFFFFFFFF
    end
    local rem = band(self.totalTiles, 31)
    if rem ~= 0 then
        self.dirtyTiles[words - 1] = bnot(lshift(0xFFFFFFFF, rem))
    end
    self.dirtyTileCount = self.totalTiles
    self.dirtyChunkCount = totalChunks
end

---Iterates every dirty chunk in deterministic row-major order.
---@param fn fun(cx: integer, cy: integer)
function World:forEachDirtyChunk(fn)
    if self.dirtyChunkCount == 0 then
        return
    end
    local cw = self.chunksW
    local totalChunks = cw * self.chunksH
    local maxWord = math.ceil(totalChunks / 32) - 1
    for w = 0, maxWord do
        local word = self.dirtyChunks[w]
        if word ~= 0 then
            local base = lshift(w, 5)
            for b = 0, 31 do
                if band(word, lshift(1, b)) ~= 0 then
                    local cidx = base + b
                    if cidx < totalChunks then
                        local cy = math.floor(cidx / cw)
                        local cx = cidx - cy * cw
                        fn(cx, cy)
                    end
                end
            end
        end
    end
end

---Iterates every dirty tile in deterministic row-major order.
---@param fn fun(gx: integer, gy: integer)
function World:forEachDirtyTile(fn)
    if self.dirtyTileCount == 0 then
        return
    end
    local ww = self.worldW
    local total = self.totalTiles
    for w = 0, self.tileWords - 1 do
        local word = self.dirtyTiles[w]
        if word ~= 0 then
            local base = lshift(w, 5)
            for b = 0, 31 do
                if band(word, lshift(1, b)) ~= 0 then
                    local tidx = base + b
                    if tidx < total then
                        local gy = math.floor(tidx / ww)
                        local gx = tidx - gy * ww
                        fn(gx, gy)
                    end
                end
            end
        end
    end
end

---Registers a deterministic simulation system ordered by (order asc, registration sequence asc).
---@param name string
---@param fn fun(world: table, dt: number, tick: integer)
---@param order? integer Default 0.
function World:addSystem(name, fn, order)
    if type(name) ~= "string" or name == "" then
        error("World:addSystem requires a non-empty name", 2)
    end
    if type(fn) ~= "function" then
        error("World:addSystem requires a callable function", 2)
    end
    self._nextSystemSeq = self._nextSystemSeq + 1
    self.systems[#self.systems + 1] = {
        name = name,
        fn = fn,
        order = order or 0,
        seq = self._nextSystemSeq,
    }
    self._systemsDirty = true
end

function World:removeSystem(name)
    for i = #self.systems, 1, -1 do
        if self.systems[i].name == name then
            table.remove(self.systems, i)
            return true
        end
    end
    return false
end

---Executes all registered systems in deterministic order for one fixed simulation tick.
---@param dt number
---@param tick integer
function World:step(dt, tick)
    if self._systemsDirty then
        table.sort(self.systems, function(a, b)
            if a.order ~= b.order then
                return a.order < b.order
            end
            return a.seq < b.seq
        end)
        self._systemsDirty = false
    end
    local systems = self.systems
    for i = 1, #systems do
        systems[i].fn(self, dt, tick)
    end
end

---Resets entity directory, all pools, and dirty bitsets without reallocating backing FFI buffers.
function World:reset()
    initFreeList(self)
    for i = 1, #self.poolList do
        self.poolList[i]:clear()
    end
    self:clearDirtyTiles()
    self:clearDirtyChunks()
end

---Exports raw entity directory arrays for SKV2 binary serialization.
---@return table
function World:exportDirectory()
    local byteLen = self.maxEntities * 4
    return {
        maxEntities = self.maxEntities,
        aliveCount = self.aliveCount,
        freeTop = self.freeTop,
        genFlags = ffi.string(self.genFlags, byteLen),
        freeList = ffi.string(self.freeList, byteLen),
    }
end

---Imports raw entity directory arrays and validates sizes strictly.
---@param dir table
function World:importDirectory(dir)
    if type(dir) ~= "table" then
        error("World:importDirectory requires a table", 2)
    end
    if dir.maxEntities ~= self.maxEntities then
        error(string.format("World:importDirectory maxEntities mismatch (got %s, expected %d)", tostring(dir.maxEntities), self.maxEntities), 2)
    end
    local expectedBytes = self.maxEntities * 4
    if type(dir.genFlags) ~= "string" or #dir.genFlags ~= expectedBytes then
        error("World:importDirectory invalid genFlags byte buffer", 2)
    end
    if type(dir.freeList) ~= "string" or #dir.freeList ~= expectedBytes then
        error("World:importDirectory invalid freeList byte buffer", 2)
    end
    ffi.copy(self.genFlags, dir.genFlags, expectedBytes)
    ffi.copy(self.freeList, dir.freeList, expectedBytes)
    self.aliveCount = dir.aliveCount
    self.freeTop = dir.freeTop
end

function World:memoryBytes()
    local total = self.maxEntities * 8 + (self.tileWords + self.chunkWords) * 4
    for i = 1, #self.poolList do
        total = total + self.poolList[i]:memoryBytes()
    end
    return total
end

World.MAX_WORLD_SIDE = MAX_WORLD_SIDE

return World
