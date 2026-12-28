-- Generic 100% LuaJIT FFI dense component pool with paged sparse indirection.
-- Provides O(1) add/get/has/remove (swap-remove), cache-contiguous iteration, and raw byte serialization.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")

local band = bit.band
local rshift = bit.rshift

local PAGE_SHIFT = 10 -- 1024 slots per page
local PAGE_SIZE = 1024
local PAGE_MASK = 1023
local NUM_PAGES = 128 -- 128 * 1024 = 131,072 MAX_ENTITIES

local Pool = {}
Pool.__index = Pool

---@param name string Logical component pool name.
---@param ctype string C-struct typedef registered via FfiDefs.
---@param capacity integer Maximum simultaneous components in this pool.
---@return table
function Pool.new(name, ctype, capacity)
    if type(name) ~= "string" or name == "" then
        error("Pool.new requires a non-empty pool name", 2)
    end
    if type(ctype) ~= "string" or ctype == "" then
        error("Pool.new requires a valid C type name", 2)
    end
    if type(capacity) ~= "number" or capacity <= 0 or capacity ~= math.floor(capacity) then
        error(string.format("Pool.new('%s'): invalid capacity '%s'", name, tostring(capacity)), 2)
    end

    local elemSize = ffi.sizeof(ctype)
    if not elemSize or elemSize <= 0 then
        error(string.format("Pool.new('%s'): unknown or zero-size ctype '%s'", name, ctype), 2)
    end

    local self = {
        name = name,
        ctype = ctype,
        capacity = capacity,
        elemSize = elemSize,
        count = 0,
        denseToEid = ffi.new("uint32_t[?]", capacity),
        data = ffi.new(ctype .. "[?]", capacity),
        sparsePages = {}, -- allocated on first touch: uint32_t[1024] storing (denseIndex + 1)
    }
    return setmetatable(self, Pool)
end

local function ensurePage(self, pageIdx)
    local page = self.sparsePages[pageIdx]
    if page == nil then
        page = ffi.new("uint32_t[1024]")
        self.sparsePages[pageIdx] = page
    end
    return page
end

---Returns the dense index (0-based) for an entity ID, or nil if absent.
---@param eid integer
---@return integer|nil
function Pool:denseIndexOf(eid)
    if eid == 0 then
        return nil
    end
    local slot = band(eid, FfiDefs.SLOT_MASK)
    local page = self.sparsePages[rshift(slot, PAGE_SHIFT)]
    if page == nil then
        return nil
    end
    local idxPlus1 = page[band(slot, PAGE_MASK)]
    if idxPlus1 == 0 then
        return nil
    end
    local idx = idxPlus1 - 1
    if self.denseToEid[idx] ~= eid then
        return nil
    end
    return idx
end

---@param eid integer
---@return boolean
function Pool:has(eid)
    return self:denseIndexOf(eid) ~= nil
end

---Returns the FFI cdata struct reference for eid, or nil if absent.
---@param eid integer
---@return ffi.cdata*|nil
function Pool:get(eid)
    local idx = self:denseIndexOf(eid)
    if idx == nil then
        return nil
    end
    return self.data[idx]
end

---Adds a zero-initialized component for eid (or returns the existing one).
---@param eid integer
---@return ffi.cdata* component, boolean created
function Pool:add(eid)
    if eid == 0 then
        error(string.format("Pool '%s': cannot add component to NULL_EID", self.name), 2)
    end
    local slot = band(eid, FfiDefs.SLOT_MASK)
    local pageIdx = rshift(slot, PAGE_SHIFT)
    local pageOffset = band(slot, PAGE_MASK)
    local page = ensurePage(self, pageIdx)
    local existing = page[pageOffset]
    if existing ~= 0 then
        local existingIdx = existing - 1
        if self.denseToEid[existingIdx] == eid then
            return self.data[existingIdx], false
        end
    end

    local idx = self.count
    if idx >= self.capacity then
        error(string.format("Pool '%s': capacity exhausted (%d)", self.name, self.capacity), 2)
    end

    self.count = idx + 1
    self.denseToEid[idx] = eid
    page[pageOffset] = idx + 1
    ffi.fill(self.data + idx, self.elemSize, 0)
    return self.data[idx], true
end

---O(1) swap-remove of eid's component.
---@param eid integer
---@return boolean removed
function Pool:remove(eid)
    local idx = self:denseIndexOf(eid)
    if idx == nil then
        return false
    end

    local lastIdx = self.count - 1
    if idx ~= lastIdx then
        local movedEid = self.denseToEid[lastIdx]
        self.denseToEid[idx] = movedEid
        ffi.copy(self.data + idx, self.data + lastIdx, self.elemSize)
        local movedSlot = band(movedEid, FfiDefs.SLOT_MASK)
        local movedPage = self.sparsePages[rshift(movedSlot, PAGE_SHIFT)]
        movedPage[band(movedSlot, PAGE_MASK)] = idx + 1
    end

    local removedSlot = band(eid, FfiDefs.SLOT_MASK)
    local removedPage = self.sparsePages[rshift(removedSlot, PAGE_SHIFT)]
    removedPage[band(removedSlot, PAGE_MASK)] = 0
    self.denseToEid[lastIdx] = 0
    self.count = lastIdx
    return true
end

---Clears all active components without freeing backing FFI arrays.
function Pool:clear()
    for pageIdx = 0, NUM_PAGES - 1 do
        local page = self.sparsePages[pageIdx]
        if page ~= nil then
            ffi.fill(page, PAGE_SIZE * 4, 0)
        end
    end
    self.count = 0
end

---@return integer
function Pool:size()
    return self.count
end

---@param denseIdx integer 0-based dense index in [0, count - 1]
---@return integer eid
function Pool:eidAt(denseIdx)
    return self.denseToEid[denseIdx]
end

---@param denseIdx integer 0-based dense index in [0, count - 1]
---@return ffi.cdata* component
function Pool:at(denseIdx)
    return self.data[denseIdx]
end

---Returns approximate FFI memory usage in bytes (dense arrays + allocated sparse pages).
---@return integer
function Pool:memoryBytes()
    local sparseBytes = 0
    for pageIdx = 0, NUM_PAGES - 1 do
        if self.sparsePages[pageIdx] ~= nil then
            sparseBytes = sparseBytes + PAGE_SIZE * 4
        end
    end
    return self.capacity * (self.elemSize + 4) + sparseBytes
end

---Exports dense entity IDs and raw C-struct bytes for SKV2 binary serialization.
---@return integer count, integer elemSize, string eidsBytes, string dataBytes
function Pool:exportBytes()
    if self.count == 0 then
        return 0, self.elemSize, "", ""
    end
    return self.count,
        self.elemSize,
        ffi.string(self.denseToEid, self.count * 4),
        ffi.string(self.data, self.count * self.elemSize)
end

---Imports dense entity IDs and raw C-struct bytes, validating exact byte sizes and rebuilding sparse lookup.
---@param count integer
---@param eidsBytes string
---@param dataBytes string
function Pool:importBytes(count, eidsBytes, dataBytes)
    if type(count) ~= "number" or count < 0 or count > self.capacity or count ~= math.floor(count) then
        error(string.format("Pool '%s': invalid import count %s (capacity %d)", self.name, tostring(count), self.capacity), 2)
    end
    local expectedEidBytes = count * 4
    local expectedDataBytes = count * self.elemSize
    if type(eidsBytes) ~= "string" or #eidsBytes ~= expectedEidBytes then
        error(string.format("Pool '%s': eids byte mismatch (got %d, expected %d)", self.name, type(eidsBytes) == "string" and #eidsBytes or -1, expectedEidBytes), 2)
    end
    if type(dataBytes) ~= "string" or #dataBytes ~= expectedDataBytes then
        error(string.format("Pool '%s': data byte mismatch (got %d, expected %d)", self.name, type(dataBytes) == "string" and #dataBytes or -1, expectedDataBytes), 2)
    end

    self:clear()
    if count == 0 then
        return
    end

    ffi.copy(self.denseToEid, eidsBytes, expectedEidBytes)
    ffi.copy(self.data, dataBytes, expectedDataBytes)
    self.count = count

    for i = 0, count - 1 do
        local eid = self.denseToEid[i]
        local slot = band(eid, FfiDefs.SLOT_MASK)
        local page = ensurePage(self, rshift(slot, PAGE_SHIFT))
        page[band(slot, PAGE_MASK)] = i + 1
    end
end

return Pool
