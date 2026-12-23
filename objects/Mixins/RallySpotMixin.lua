local RallySpotMixin = {}

local function getConfig(self)
    return self.class.static.RALLY_SPOT_CONFIG
end

local function isSpotIncluded(cfg, xx, yy)
    if cfg.isExcluded and cfg.isExcluded(xx, yy) then
        return false
    end
    return true
end

function RallySpotMixin:initRallySpots()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = _G.newAutotable(2)
    self[field] = spots
    for xx = cfg.minX, cfg.maxX do
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) then
                spots[xx][yy] = _G.state.map:isWalkable(self.gx + xx, self.gy + yy)
                if cfg.terrainOnInit then
                    _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome[cfg.terrainOnInit])
                end
            end
        end
    end
end

function RallySpotMixin:freeAllSpots()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = self[field]
    if not spots then
        spots = _G.newAutotable(2)
        self[field] = spots
    end
    for xx = cfg.minX, cfg.maxX do
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) then
                spots[xx][yy] = _G.state.map:isWalkable(self.gx + xx, self.gy + yy)
            end
        end
    end
end

function RallySpotMixin:hasFreeRallySpot()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = self[field]
    if not spots then
        return false
    end
    for xx = cfg.minX, cfg.maxX do
        local row = spots[xx]
        if row then
            for yy = cfg.minY, cfg.maxY do
                if isSpotIncluded(cfg, xx, yy) and row[yy] == true then
                    return true
                end
            end
        end
    end
    return false
end

local function claimFirstFreeSpot(self, cfg, spots, soldier)
    for xx = cfg.minX, cfg.maxX do
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) and spots[xx][yy] == true then
                spots[xx][yy] = soldier
                _G.soldiers = (_G.soldiers or 0) + 1
                return self.gx + xx, self.gy + yy, cfg.orientation or "south"
            end
        end
    end
    return nil
end

function RallySpotMixin:getNextFreeSpot(soldier)
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    if not self[field] then
        self:initRallySpots()
    end
    local spots = self[field]
    local gx, gy, dir = claimFirstFreeSpot(self, cfg, spots, soldier)
    if gx then
        return gx, gy, dir
    end
    -- Re-scan walkability once; never recurse unboundedly when all spots are blocked.
    self:freeAllSpots()
    return claimFirstFreeSpot(self, cfg, self[field], soldier)
end

function RallySpotMixin:serializeRallySpots()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = self[field]
    local serialized = {}
    for xx = cfg.minX, cfg.maxX do
        serialized[xx] = {}
        local row = spots and spots[xx]
        for yy = cfg.minY, cfg.maxY do
            local val = row and row[yy]
            if type(val) ~= "boolean" and val then
                serialized[xx][yy] = _G.state:serializeObject(val)
            else
                serialized[xx][yy] = val
            end
        end
    end
    return serialized
end

function RallySpotMixin:loadRallySpots(rawSpots)
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    if not rawSpots then
        self:initRallySpots()
        return
    end
    local spots = _G.newAutotable(2)
    self[field] = spots
    for xx = cfg.minX, cfg.maxX do
        local row = rawSpots[xx]
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) then
                local val = row and row[yy]
                if type(val) == "table" and val.id then
                    spots[xx][yy] = _G.state:dereferenceObject(val)
                elseif val ~= nil then
                    spots[xx][yy] = val
                else
                    spots[xx][yy] = _G.state.map:isWalkable(self.gx + xx, self.gy + yy)
                end
            end
        end
    end
end

return RallySpotMixin
