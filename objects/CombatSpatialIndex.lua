local CombatSpatialIndex = _G.class("CombatSpatialIndex")

local DEFAULT_CELL_SIZE = 16
local KEY_OFFSET = 32768
local KEY_STRIDE = 65536

local function cellCoords(gx, gy, cellSize)
    local cx = math.floor((gx or 0) / cellSize)
    local cy = math.floor((gy or 0) / cellSize)
    return cx, cy
end

local function packCellKey(cx, cy)
    return (cx + KEY_OFFSET) * KEY_STRIDE + (cy + KEY_OFFSET)
end

function CombatSpatialIndex:initialize(cellSize)
    self.cellSize = (type(cellSize) == "number" and cellSize >= 1) and math.floor(cellSize) or DEFAULT_CELL_SIZE
    self.buckets = {}
    self.unitCell = {}
    self.unitIndex = {}
    self.count = 0
end

function CombatSpatialIndex:contains(unit)
    return unit ~= nil and self.unitCell[unit] ~= nil
end

function CombatSpatialIndex:insert(unit)
    if not unit then
        return false
    end
    if self.unitCell[unit] ~= nil then
        return self:update(unit)
    end
    local cx, cy = cellCoords(unit.gx, unit.gy, self.cellSize)
    local key = packCellKey(cx, cy)
    local bucket = self.buckets[key]
    if not bucket then
        bucket = {}
        self.buckets[key] = bucket
    end
    local idx = #bucket + 1
    bucket[idx] = unit
    self.unitCell[unit] = key
    self.unitIndex[unit] = idx
    self.count = self.count + 1
    return true
end

function CombatSpatialIndex:remove(unit)
    if not unit then
        return false
    end
    local key = self.unitCell[unit]
    if key == nil then
        return false
    end
    local bucket = self.buckets[key]
    local idx = self.unitIndex[unit]
    if bucket and idx then
        local lastIdx = #bucket
        local lastUnit = bucket[lastIdx]
        if idx ~= lastIdx then
            bucket[idx] = lastUnit
            self.unitIndex[lastUnit] = idx
        end
        bucket[lastIdx] = nil
        if lastIdx == 1 then
            self.buckets[key] = nil
        end
    end
    self.unitCell[unit] = nil
    self.unitIndex[unit] = nil
    self.count = math.max(0, self.count - 1)
    return true
end

function CombatSpatialIndex:update(unit)
    if not unit then
        return false
    end
    local oldKey = self.unitCell[unit]
    if oldKey == nil then
        return self:insert(unit)
    end
    local cx, cy = cellCoords(unit.gx, unit.gy, self.cellSize)
    local newKey = packCellKey(cx, cy)
    if newKey == oldKey then
        return false
    end
    local oldBucket = self.buckets[oldKey]
    local oldIdx = self.unitIndex[unit]
    if oldBucket and oldIdx then
        local lastIdx = #oldBucket
        local lastUnit = oldBucket[lastIdx]
        if oldIdx ~= lastIdx then
            oldBucket[oldIdx] = lastUnit
            self.unitIndex[lastUnit] = oldIdx
        end
        oldBucket[lastIdx] = nil
        if lastIdx == 1 then
            self.buckets[oldKey] = nil
        end
    end
    local newBucket = self.buckets[newKey]
    if not newBucket then
        newBucket = {}
        self.buckets[newKey] = newBucket
    end
    local newIdx = #newBucket + 1
    newBucket[newIdx] = unit
    self.unitCell[unit] = newKey
    self.unitIndex[unit] = newIdx
    return true
end

function CombatSpatialIndex:clear()
    self.buckets = {}
    self.unitCell = {}
    self.unitIndex = {}
    self.count = 0
end

function CombatSpatialIndex:rebuild(combatants)
    self:clear()
    if type(combatants) ~= "table" then
        return
    end
    for i = 1, #combatants do
        local unit = combatants[i]
        if unit and not unit.toBeDeleted then
            self:insert(unit)
        end
    end
end

---Visits every unit in spatial cells overlapping the square
---[gx - radius, gx + radius] x [gy - radius, gy + radius].
---@param gx number Center tile X
---@param gy number Center tile Y
---@param radius number Search radius in tiles
---@param visitor fun(unit: table) Callback invoked for each candidate unit
function CombatSpatialIndex:queryRadius(gx, gy, radius, visitor)
    local r = (type(radius) == "number" and radius >= 0) and radius or 0
    local cs = self.cellSize
    local minCX = math.floor(((gx or 0) - r) / cs)
    local maxCX = math.floor(((gx or 0) + r) / cs)
    local minCY = math.floor(((gy or 0) - r) / cs)
    local maxCY = math.floor(((gy or 0) + r) / cs)
    local buckets = self.buckets
    local snapshot = {}
    local count = 0
    for cx = minCX, maxCX do
        local rowBase = (cx + KEY_OFFSET) * KEY_STRIDE
        for cy = minCY, maxCY do
            local bucket = buckets[rowBase + (cy + KEY_OFFSET)]
            if bucket then
                for i = 1, #bucket do
                    local unit = bucket[i]
                    if unit ~= nil then
                        count = count + 1
                        snapshot[count] = unit
                    end
                end
            end
        end
    end
    for i = 1, count do
        visitor(snapshot[i])
    end
end

return CombatSpatialIndex
