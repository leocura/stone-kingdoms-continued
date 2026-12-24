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

local function isSpotWalkable(self, xx, yy)
    if not (_G.state and _G.state.map) then
        return true
    end
    return _G.state.map:isWalkable(self.gx + xx, self.gy + yy)
end

function RallySpotMixin:initRallySpots()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = _G.newAutotable(2)
    self[field] = spots
    for xx = cfg.minX, cfg.maxX do
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) then
                spots[xx][yy] = isSpotWalkable(self, xx, yy)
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
                spots[xx][yy] = isSpotWalkable(self, xx, yy)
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

local function isOccupantStale(occupant, spotGx, spotGy)
    if occupant == nil or type(occupant) == "boolean" then
        return false
    end
    if type(occupant) ~= "table" then
        return true
    end
    -- Unresolved serialization stub from a corrupt/legacy save is always stale.
    if occupant._ref ~= nil then
        return true
    end
    if occupant.toBeDeleted or occupant.dead or occupant.state == "Dead" then
        return true
    end
    if type(occupant.health) == "number" and occupant.health <= 0 then
        return true
    end
    -- If occupant moved away from its rally spot (and is not currently en route to it), reclaim spot
    if type(occupant.gx) == "number" and type(occupant.gy) == "number" then
        local atSpot = math.abs(occupant.gx - spotGx) <= 1.5 and math.abs(occupant.gy - spotGy) <= 1.5
        local headingToSpot = (occupant.endx == spotGx and occupant.endy == spotGy)
        if not atSpot and not headingToSpot and occupant.state ~= "Go to rally point" then
            return true
        end
    end
    return false
end

function RallySpotMixin:reclaimStaleSpots()
    local cfg = getConfig(self)
    local field = cfg.field or "freeSpots"
    local spots = self[field]
    if not spots then
        return 0
    end
    local reclaimed = 0
    for xx = cfg.minX, cfg.maxX do
        local row = spots[xx]
        if row then
            for yy = cfg.minY, cfg.maxY do
                if isSpotIncluded(cfg, xx, yy) then
                    local val = row[yy]
                    if val == false then
                        if _G.state and _G.state.map and _G.state.map:isWalkable(self.gx + xx, self.gy + yy) then
                            row[yy] = true
                            reclaimed = reclaimed + 1
                        end
                    elseif val ~= true and val ~= nil and isOccupantStale(val, self.gx + xx, self.gy + yy) then
                        local walkable = isSpotWalkable(self, xx, yy)
                        row[yy] = walkable
                        if walkable then
                            reclaimed = reclaimed + 1
                        end
                    end
                end
            end
        end
    end
    return reclaimed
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
    -- Reclaim only dead, deleted, or departed occupants; never wipe live assignments.
    if self:reclaimStaleSpots() > 0 then
        return claimFirstFreeSpot(self, cfg, spots, soldier)
    end
    return nil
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
            if type(val) ~= "boolean" and val ~= nil then
                if isOccupantStale(val, self.gx + xx, self.gy + yy) then
                    serialized[xx][yy] = isSpotWalkable(self, xx, yy)
                else
                    serialized[xx][yy] = _G.state:serializeObject(val)
                end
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
    if type(rawSpots) ~= "table" then
        self:initRallySpots()
        return
    end
    local spots = _G.newAutotable(2)
    self[field] = spots
    for xx = cfg.minX, cfg.maxX do
        local row = rawSpots[xx]
        for yy = cfg.minY, cfg.maxY do
            if isSpotIncluded(cfg, xx, yy) then
                local val = type(row) == "table" and row[yy] or nil
                if type(val) == "table" and (val._ref ~= nil or val.id ~= nil) then
                    local deref = nil
                    if _G.state and _G.state.dereferenceObject then
                        local ok, res = pcall(_G.state.dereferenceObject, _G.state, val)
                        if ok and type(res) == "table" then
                            deref = res
                        end
                    end
                    if deref and not isOccupantStale(deref, self.gx + xx, self.gy + yy) then
                        spots[xx][yy] = deref
                    else
                        spots[xx][yy] = isSpotWalkable(self, xx, yy)
                    end
                elseif type(val) == "boolean" then
                    spots[xx][yy] = val
                else
                    spots[xx][yy] = isSpotWalkable(self, xx, yy)
                end
            end
        end
    end
end

return RallySpotMixin
