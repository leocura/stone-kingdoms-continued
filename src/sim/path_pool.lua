-- Pure-FFI Waypoint Slab Arena (PathPool) and Generation-Stamped LRU PathCache.
-- Zero Lua heap churn during simulation ticks and O(1) alloc/free/lookup/eviction.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")

local band = bit.band
local bor = bit.bor
local bxor = bit.bxor
local lshift = bit.lshift
local rshift = bit.rshift
local floor = math.floor

local NULL_HANDLE = 0
local CLASS_SHIFT = 0
local CLASS_MASK = 0x3
local BLOCK_SHIFT = 2
local BLOCK_MASK = 0x3FFF -- up to 16,383 blocks per slab class
local GEN_SHIFT = 16
local GEN_MASK = 0x7FFF   -- 1 .. 32,767 (keeps handles strictly positive int32)

local TIER_SIZES = { 16, 64, 256, 1024 }

local alreadyDefined = pcall(ffi.typeof, "SK_PathCacheEntry")
if not alreadyDefined then
    ffi.cdef[[
        typedef struct {
            uint32_t nav_version;
            uint16_t start_gx;
            uint16_t start_gy;
            uint16_t goal_gx;
            uint16_t goal_gy;
            uint8_t start_layer;
            uint8_t goal_layer;
            uint8_t profile;
            uint8_t valid;
            uint16_t path_len;
            uint16_t pad;
            int32_t hash_prev;
            int32_t hash_next;
            int32_t lru_prev;
            int32_t lru_next;
        } SK_PathCacheEntry;
    ]]
end

local function packHandle(classId, blockIdx, gen)
    return bor(
        lshift(band(classId, CLASS_MASK), CLASS_SHIFT),
        lshift(band(blockIdx, BLOCK_MASK), BLOCK_SHIFT),
        lshift(band(gen, GEN_MASK), GEN_SHIFT)
    )
end

local function unpackHandle(handle)
    return band(rshift(handle, CLASS_SHIFT), CLASS_MASK),
        band(rshift(handle, BLOCK_SHIFT), BLOCK_MASK),
        band(rshift(handle, GEN_SHIFT), GEN_MASK)
end

local function nextPow2(n)
    local p = 1
    while p < n do
        p = p * 2
    end
    return p
end

local function mul32(a, b)
    local al = band(a, 0xFFFF)
    local ah = band(rshift(a, 16), 0xFFFF)
    local bl = band(b, 0xFFFF)
    local bh = band(rshift(b, 16), 0xFFFF)
    local lo = al * bl
    local mid = band(al * bh + ah * bl, 0xFFFF)
    return band(lo + lshift(mid, 16), 0xFFFFFFFF)
end

local function hashKey(sgx, sgy, sl, ggx, ggy, gl, profile, navVersion)
    local h = bor(lshift(sgx, 16), sgy)
    h = bxor(mul32(h, 0x9E3779B1), bor(lshift(ggx, 16), ggy))
    local meta = bor(sl, lshift(gl, 8), lshift(profile, 16))
    h = bxor(mul32(h, 0x85EBCA77), meta)
    h = bxor(mul32(h, 0xC2B2AE3D), navVersion)
    return bxor(h, rshift(h, 16))
end

-- ============================================================================
-- PathPool: segregated-size slab arena over one contiguous SK_Waypoint FFI array
-- ============================================================================

local PathPool = {}
PathPool.__index = PathPool
PathPool.NULL_HANDLE = NULL_HANDLE
PathPool.MAX_PATH_LEN = TIER_SIZES[#TIER_SIZES]

---@param capacity? integer Total SK_Waypoint slots across all slabs (default 262,144).
---@return table
function PathPool.new(capacity)
    local totalCap = floor(capacity or FfiDefs.CAPACITIES.PathPoolWaypoints)
    if totalCap < 16 then
        error("PathPool.new: capacity must be >= 16", 2)
    end

    -- Partition totalCap deterministically across size classes (16, 64, 256, 1024).
    local tierShares = { 0.50, 0.25, 0.125, 0.125 }
    local tiers = {}
    local cursor = 0
    local numTiers = #TIER_SIZES

    for c = 0, numTiers - 1 do
        local blockLen = TIER_SIZES[c + 1]
        local targetWps = floor(totalCap * tierShares[c + 1])
        local blocks = floor(targetWps / blockLen)
        if c == 0 and blocks == 0 then
            blocks = floor(totalCap / blockLen)
        end
        if blocks > BLOCK_MASK + 1 then
            blocks = BLOCK_MASK + 1
        end
        if cursor + blocks * blockLen > totalCap then
            blocks = floor((totalCap - cursor) / blockLen)
        end
        local freeStack = blocks > 0 and ffi.new("uint32_t[?]", blocks) or nil
        local gens = blocks > 0 and ffi.new("uint16_t[?]", blocks) or nil
        local alive = blocks > 0 and ffi.new("uint8_t[?]", blocks) or nil
        if blocks > 0 then
            for i = 0, blocks - 1 do
                freeStack[i] = blocks - 1 - i
                gens[i] = 1
            end
        end
        tiers[c] = {
            classId = c,
            blockLen = blockLen,
            baseOffset = cursor,
            blockCount = blocks,
            freeStack = freeStack,
            freeTop = blocks,
            gens = gens,
            alive = alive,
            used = 0,
        }
        cursor = cursor + blocks * blockLen
    end

    -- Give any leftover space to class 0 if it still fits within BLOCK_MASK.
    local t0 = tiers[0]
    local remBlocks = floor((totalCap - cursor) / t0.blockLen)
    if remBlocks > 0 and t0.blockCount + remBlocks <= BLOCK_MASK + 1 then
        local newCount = t0.blockCount + remBlocks
        local freeStack = ffi.new("uint32_t[?]", newCount)
        local gens = ffi.new("uint16_t[?]", newCount)
        local alive = ffi.new("uint8_t[?]", newCount)
        for i = 0, newCount - 1 do
            freeStack[i] = newCount - 1 - i
            gens[i] = 1
        end
        t0.blockCount = newCount
        t0.freeStack = freeStack
        t0.freeTop = newCount
        t0.gens = gens
        t0.alive = alive
        cursor = cursor + remBlocks * t0.blockLen
    end

    return setmetatable({
        capacity = totalCap,
        allocatedWaypoints = cursor,
        data = ffi.new("SK_Waypoint[?]", totalCap),
        tiers = tiers,
        activeHandles = 0,
    }, PathPool)
end

local function pickTier(self, len)
    for c = 0, #TIER_SIZES - 1 do
        local tier = self.tiers[c]
        if tier.blockCount > 0 and len <= tier.blockLen and tier.freeTop > 0 then
            return tier
        end
    end
    return nil
end

---Allocates a slab handle large enough for `len` waypoints. Returns NULL_HANDLE if exhausted.
---@param len integer
---@return integer handle
function PathPool:alloc(len)
    if len <= 0 then
        return NULL_HANDLE
    end
    local tier = pickTier(self, len)
    if not tier then
        return NULL_HANDLE
    end
    local top = tier.freeTop - 1
    tier.freeTop = top
    local blockIdx = tier.freeStack[top]
    tier.alive[blockIdx] = 1
    tier.used = tier.used + 1
    self.activeHandles = self.activeHandles + 1
    local gen = tier.gens[blockIdx]
    if gen == 0 then
        gen = 1
        tier.gens[blockIdx] = 1
    end
    return packHandle(tier.classId, blockIdx, gen)
end

---Copies `len` SK_Waypoint structs from an FFI pointer/array into a freshly allocated slab.
---@param srcWaypoints ffi.cdata* SK_Waypoint* or SK_Waypoint[?]
---@param len integer
---@return integer handle
function PathPool:allocCopy(srcWaypoints, len)
    local handle = self:alloc(len)
    if handle == NULL_HANDLE then
        return NULL_HANDLE
    end
    local offset = self:getOffset(handle)
    ffi.copy(self.data + offset, srcWaypoints, len * ffi.sizeof("SK_Waypoint"))
    return handle
end

function PathPool:isValid(handle)
    if handle == NULL_HANDLE or handle == nil then
        return false
    end
    local classId, blockIdx, gen = unpackHandle(handle)
    local tier = self.tiers[classId]
    if not tier or blockIdx >= tier.blockCount or gen == 0 then
        return false
    end
    return tier.alive[blockIdx] ~= 0 and tier.gens[blockIdx] == gen
end

function PathPool:getOffset(handle)
    if handle == NULL_HANDLE or handle == nil then
        return nil
    end
    local classId, blockIdx, gen = unpackHandle(handle)
    local tier = self.tiers[classId]
    if not tier or blockIdx >= tier.blockCount or tier.alive[blockIdx] == 0 or tier.gens[blockIdx] ~= gen then
        return nil
    end
    return tier.baseOffset + blockIdx * tier.blockLen
end

function PathPool:getBlockCapacity(handle)
    if handle == NULL_HANDLE or handle == nil then
        return 0
    end
    local classId, blockIdx, gen = unpackHandle(handle)
    local tier = self.tiers[classId]
    if not tier or blockIdx >= tier.blockCount or tier.alive[blockIdx] == 0 or tier.gens[blockIdx] ~= gen then
        return 0
    end
    return tier.blockLen
end

function PathPool:getWaypoint(handle, idx)
    local offset = self:getOffset(handle)
    if not offset then
        return nil
    end
    return self.data[offset + idx]
end

function PathPool:free(handle)
    if handle == NULL_HANDLE or handle == nil then
        return false
    end
    local classId, blockIdx, gen = unpackHandle(handle)
    local tier = self.tiers[classId]
    if not tier or blockIdx >= tier.blockCount or tier.alive[blockIdx] == 0 or tier.gens[blockIdx] ~= gen then
        return false
    end
    tier.alive[blockIdx] = 0
    local nextGen = gen + 1
    if nextGen > GEN_MASK then
        nextGen = 1
    end
    tier.gens[blockIdx] = nextGen
    local top = tier.freeTop
    tier.freeStack[top] = blockIdx
    tier.freeTop = top + 1
    tier.used = tier.used - 1
    self.activeHandles = self.activeHandles - 1
    return true
end

function PathPool:clear()
    for c = 0, #TIER_SIZES - 1 do
        local tier = self.tiers[c]
        local blocks = tier.blockCount
        if blocks > 0 then
            for i = 0, blocks - 1 do
                tier.freeStack[i] = blocks - 1 - i
                tier.alive[i] = 0
                local nextGen = tier.gens[i] + 1
                if nextGen > GEN_MASK then
                    nextGen = 1
                end
                tier.gens[i] = nextGen
            end
            tier.freeTop = blocks
            tier.used = 0
        end
    end
    self.activeHandles = 0
end

function PathPool:getActiveCount()
    return self.activeHandles
end

function PathPool:memoryBytes()
    return self.capacity * ffi.sizeof("SK_Waypoint")
end

-- ============================================================================
-- PathCache: fixed FFI generation-stamped LRU cache with chained hash buckets
-- ============================================================================

local PathCache = {}
PathCache.__index = PathCache

---@param opts? table { maxEntries = 512, maxPathLen = 64 }
---@return table
function PathCache.new(opts)
    local options = opts or {}
    local maxEntries = floor(options.maxEntries or 512)
    local maxPathLen = floor(options.maxPathLen or 64)
    local bucketCount = nextPow2(maxEntries * 2)
    local bucketHead = ffi.new("int32_t[?]", bucketCount)
    ffi.fill(bucketHead, bucketCount * 4, 0xFF) -- -1 = empty

    local entries = ffi.new("SK_PathCacheEntry[?]", maxEntries)
    local freeStack = ffi.new("int32_t[?]", maxEntries)
    for i = 0, maxEntries - 1 do
        entries[i].valid = 0
        entries[i].hash_prev = -1
        entries[i].hash_next = -1
        entries[i].lru_prev = -1
        entries[i].lru_next = -1
        freeStack[i] = maxEntries - 1 - i
    end

    return setmetatable({
        maxEntries = maxEntries,
        maxPathLen = maxPathLen,
        bucketCount = bucketCount,
        bucketMask = bucketCount - 1,
        bucketHead = bucketHead,
        entries = entries,
        waypoints = ffi.new("SK_Waypoint[?]", maxEntries * maxPathLen),
        freeStack = freeStack,
        freeTop = maxEntries,
        lruHead = -1,
        lruTail = -1,
        count = 0,
        hits = 0,
        misses = 0,
        evictions = 0,
    }, PathCache)
end

local function lruRemove(self, idx)
    local e = self.entries[idx]
    local prev = e.lru_prev
    local nxt = e.lru_next
    if prev >= 0 then
        self.entries[prev].lru_next = nxt
    else
        self.lruHead = nxt
    end
    if nxt >= 0 then
        self.entries[nxt].lru_prev = prev
    else
        self.lruTail = prev
    end
    e.lru_prev = -1
    e.lru_next = -1
end

local function lruPushFront(self, idx)
    local e = self.entries[idx]
    e.lru_prev = -1
    e.lru_next = self.lruHead
    if self.lruHead >= 0 then
        self.entries[self.lruHead].lru_prev = idx
    else
        self.lruTail = idx
    end
    self.lruHead = idx
end

local function hashRemove(self, idx)
    local e = self.entries[idx]
    local b = band(hashKey(e.start_gx, e.start_gy, e.start_layer, e.goal_gx, e.goal_gy, e.goal_layer, e.profile, e.nav_version), self.bucketMask)
    local prev = e.hash_prev
    local nxt = e.hash_next
    if prev >= 0 then
        self.entries[prev].hash_next = nxt
    else
        self.bucketHead[b] = nxt
    end
    if nxt >= 0 then
        self.entries[nxt].hash_prev = prev
    end
    e.hash_prev = -1
    e.hash_next = -1
end

local function hashInsert(self, idx)
    local e = self.entries[idx]
    local b = band(hashKey(e.start_gx, e.start_gy, e.start_layer, e.goal_gx, e.goal_gy, e.goal_layer, e.profile, e.nav_version), self.bucketMask)
    local head = self.bucketHead[b]
    e.hash_prev = -1
    e.hash_next = head
    if head >= 0 then
        self.entries[head].hash_prev = idx
    end
    self.bucketHead[b] = idx
end

---Looks up a cached path matching exact endpoints, profile, and navVersion.
---@return integer|nil entryIdx, integer pathLen
function PathCache:lookup(sgx, sgy, sl, ggx, ggy, gl, profile, navVersion)
    local b = band(hashKey(sgx, sgy, sl, ggx, ggy, gl, profile, navVersion), self.bucketMask)
    local idx = self.bucketHead[b]
    local entries = self.entries
    while idx >= 0 do
        local e = entries[idx]
        if e.valid ~= 0
            and e.nav_version == navVersion
            and e.start_gx == sgx and e.start_gy == sgy and e.start_layer == sl
            and e.goal_gx == ggx and e.goal_gy == ggy and e.goal_layer == gl
            and e.profile == profile then
            if idx ~= self.lruHead then
                lruRemove(self, idx)
                lruPushFront(self, idx)
            end
            self.hits = self.hits + 1
            return idx, e.path_len
        end
        idx = e.hash_next
    end
    self.misses = self.misses + 1
    return nil, 0
end

---Copies cached entry waypoints directly into a newly allocated PathPool slab.
---@return integer handle, integer pathLen
function PathCache:copyToPool(entryIdx, pathPool)
    local e = self.entries[entryIdx]
    local len = e.path_len
    if len <= 0 then
        return NULL_HANDLE, 0
    end
    local src = self.waypoints + entryIdx * self.maxPathLen
    local handle = pathPool:allocCopy(src, len)
    return handle, len
end

---Stores a path in the LRU cache (no-op if len == 0 or len > maxPathLen).
---@return boolean stored
function PathCache:insert(sgx, sgy, sl, ggx, ggy, gl, profile, navVersion, srcWaypoints, len)
    if len <= 0 or len > self.maxPathLen then
        return false
    end

    -- Refresh existing matching slot in-place if present.
    local b = band(hashKey(sgx, sgy, sl, ggx, ggy, gl, profile, navVersion), self.bucketMask)
    local cur = self.bucketHead[b]
    while cur >= 0 do
        local ce = self.entries[cur]
        if ce.valid ~= 0
            and ce.nav_version == navVersion
            and ce.start_gx == sgx and ce.start_gy == sgy and ce.start_layer == sl
            and ce.goal_gx == ggx and ce.goal_gy == ggy and ce.goal_layer == gl
            and ce.profile == profile then
            ce.path_len = len
            ffi.copy(self.waypoints + cur * self.maxPathLen, srcWaypoints, len * ffi.sizeof("SK_Waypoint"))
            if cur ~= self.lruHead then
                lruRemove(self, cur)
                lruPushFront(self, cur)
            end
            return true
        end
        cur = ce.hash_next
    end

    local idx
    if self.freeTop > 0 then
        self.freeTop = self.freeTop - 1
        idx = self.freeStack[self.freeTop]
        self.count = self.count + 1
    else
        idx = self.lruTail
        if idx < 0 then
            return false
        end
        hashRemove(self, idx)
        lruRemove(self, idx)
        self.evictions = self.evictions + 1
    end

    local e = self.entries[idx]
    e.nav_version = navVersion
    e.start_gx = sgx
    e.start_gy = sgy
    e.goal_gx = ggx
    e.goal_gy = ggy
    e.start_layer = sl
    e.goal_layer = gl
    e.profile = profile
    e.valid = 1
    e.path_len = len
    ffi.copy(self.waypoints + idx * self.maxPathLen, srcWaypoints, len * ffi.sizeof("SK_Waypoint"))
    hashInsert(self, idx)
    lruPushFront(self, idx)
    return true
end

function PathCache:clear()
    ffi.fill(self.bucketHead, self.bucketCount * 4, 0xFF)
    for i = 0, self.maxEntries - 1 do
        local e = self.entries[i]
        e.valid = 0
        e.hash_prev = -1
        e.hash_next = -1
        e.lru_prev = -1
        e.lru_next = -1
        self.freeStack[i] = self.maxEntries - 1 - i
    end
    self.freeTop = self.maxEntries
    self.lruHead = -1
    self.lruTail = -1
    self.count = 0
end

function PathCache:memoryBytes()
    return self.bucketCount * 4
        + self.maxEntries * ffi.sizeof("SK_PathCacheEntry")
        + self.maxEntries * self.maxPathLen * ffi.sizeof("SK_Waypoint")
end

PathPool.PathCache = PathCache

return PathPool