---@class Map
---@field new fun():Map
---@overload fun():Map
local ffi = require("ffi")
local Map = _G.class("Map")
local TerrainConfig = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")

function Map:initialize()
    self.name = "Fernhaven"
    self.heightmap = newAutotable(4)
    self.shadowmap = newAutotable(4)
    self.buildingheightmap = newAutotable(4)
    self.terrainTile = newAutotable(4)
    self.terrain = newAutotable(2)
    self.water = newAutotable(2)
    self.animatedTerrain = newAutotable(2)
    self.mapWidthInTiles = self:getMapWidthInTiles()
    self.mapHeightInTiles = self:getMapHeightInTiles()
    self.collisionMap = ffi.new(
        "unsigned char[" .. self.mapWidthInTiles .. "][" .. self.mapHeightInTiles .. "]", {}
    )
    self.walkingHeightmap = ffi.new(
        "unsigned short[" .. self.mapWidthInTiles .. "][" .. self.mapHeightInTiles .. "]", {}
    )
    self.overpassHeightmap = {}
    self.tileAccessMap = {}
    self.terrainGrid = TerrainGrid:new(self.mapWidthInTiles, self.mapHeightInTiles)
    self.terrainGridSynced = false
end

function Map:resize(widthInTiles, heightInTiles)
    local newW = widthInTiles or self:getMapWidthInTiles()
    local newH = heightInTiles or self:getMapHeightInTiles()
    if newW == self.mapWidthInTiles and newH == self.mapHeightInTiles then
        return false
    end
    local newCollision = ffi.new("unsigned char[" .. newW .. "][" .. newH .. "]", {})
    local newWalkingHeight = ffi.new("unsigned short[" .. newW .. "][" .. newH .. "]", {})
    local copyW = math.min(self.mapWidthInTiles or 0, newW)
    local copyH = math.min(self.mapHeightInTiles or 0, newH)
    for x = 0, copyW - 1 do
        for y = 0, copyH - 1 do
            newCollision[x][y] = self.collisionMap[x][y]
            newWalkingHeight[x][y] = self.walkingHeightmap[x][y]
        end
    end
    local newOverpass = {}
    if self.overpassHeightmap then
        for x, col in pairs(self.overpassHeightmap) do
            if x >= 0 and x < newW then
                for y, h in pairs(col) do
                    if y >= 0 and y < newH and h and h ~= 0 then
                        if not newOverpass[x] then newOverpass[x] = {} end
                        newOverpass[x][y] = h
                    end
                end
            end
        end
    end
    local newAccess = {}
    if self.tileAccessMap then
        for x, col in pairs(self.tileAccessMap) do
            if x >= 0 and x < newW then
                for y, flags in pairs(col) do
                    if y >= 0 and y < newH and flags and flags ~= 0 then
                        if not newAccess[x] then newAccess[x] = {} end
                        newAccess[x][y] = flags
                    end
                end
            end
        end
    end
    self.mapWidthInTiles = newW
    self.mapHeightInTiles = newH
    self.collisionMap = newCollision
    self.walkingHeightmap = newWalkingHeight
    self.overpassHeightmap = newOverpass
    self.tileAccessMap = newAccess
    if self.terrainGrid then
        self.terrainGrid:allocate(newW, newH)
        self.terrainGridSynced = false
    end
    return true
end

--- Syncs decoupled SoA TerrainGrid from legacy map tables and optionally enforces flat-ground guarantee.
function Map:syncTerrainGrid(options)
    if not self.terrainGrid then
        self.terrainGrid = TerrainGrid:new(self.mapWidthInTiles, self.mapHeightInTiles)
    end
    local ok = self.terrainGrid:syncFromLegacyMap(self, options)
    self.terrainGridSynced = ok == true
    return ok
end

--- Queries footprint_grid exclusively for buildable flat ground.
function Map:canBuildFootprint(gx, gy, w, h, allowOccupied)
    if not self.terrainGrid or not self.terrainGridSynced then
        return true, nil
    end
    return self.terrainGrid:canPlaceFootprint(gx, gy, w, h, allowOccupied)
end

function Map:getMapWidthInTiles()
    return _G.chunksWide * _G.chunkWidth
end

function Map:getMapHeightInTiles()
    local chunksH = _G.chunksHigh or _G.chunksWide
    local chunkH = _G.chunkHeight or _G.chunkWidth
    return chunksH * chunkH
end

---@param gx number
---@param gy number
---@param walkable number 0 for walkable, 1 for unwalkable
---@return nil
function Map:setWalkable(gx, gy, walkable)
    walkable = walkable or 0
    if walkable == self:getWalkable(gx, gy) then return end
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        _G.channel.mapUpdate:push({ gx, gy, walkable })
        _G.channel2.mapUpdate:push({ gx, gy, walkable })
        self.collisionMap[gx][gy] = walkable
        if self.terrainGrid then
            if walkable == 1 then
                self.terrainGrid:setFootprintBit(gx, gy, TerrainConfig.BIT_OCCUPIED)
            else
                self.terrainGrid:clearFootprintBit(gx, gy, TerrainConfig.BIT_OCCUPIED)
            end
        end
        if _G.finder and _G.finder.invalidateCache then
            _G.finder:invalidateCache()
        end
    end
end

-- returns whether the tile is walkable
---@param gx number
---@param gy number
---@return number
function Map:getWalkable(gx, gy)
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        return self.collisionMap[gx][gy]
    end
    return 1
end

function Map:isWalkable(gx, gy)
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        if self.terrainGrid and self.terrainGridSynced then
            return self.terrainGrid:isWalkableCell(gx, gy)
        end
        return self.collisionMap[gx][gy] == 0
    end
    return false
end

---@param gx number
---@param gy number
---@param height number
---@return nil
function Map:setWalkingHeight(gx, gy, height)
    height = height or 0
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        if height == self.walkingHeightmap[gx][gy] then return end
        _G.channel.mapUpdate:push({ "height", gx, gy, height })
        _G.channel2.mapUpdate:push({ "height", gx, gy, height })
        self.walkingHeightmap[gx][gy] = height
        if _G.finder and _G.finder.invalidateCache then
            _G.finder:invalidateCache()
        end
    end
end

---@param gx number
---@param gy number
---@return number
function Map:getWalkingHeight(gx, gy)
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        return self.walkingHeightmap[gx][gy]
    end
    return 0
end

function Map:setHeight(gx, gy, height)
    self:setWalkingHeight(gx, gy, height)
end

---@param gx number
---@param gy number
---@param height number
---@return nil
function Map:setOverpassHeight(gx, gy, height)
    height = height or 0
    if gx < 0 or gx >= self:getMapWidthInTiles() or gy < 0 or gy >= self:getMapHeightInTiles() then
        return
    end
    if height == self:getOverpassHeight(gx, gy) then return end
    self.overpassHeightmap = self.overpassHeightmap or {}
    if height == 0 then
        local col = self.overpassHeightmap[gx]
        if col then
            col[gy] = nil
            if next(col) == nil then
                self.overpassHeightmap[gx] = nil
            end
        end
    else
        if not self.overpassHeightmap[gx] then
            self.overpassHeightmap[gx] = {}
        end
        self.overpassHeightmap[gx][gy] = height
    end
    _G.channel.mapUpdate:push({ "overpass", gx, gy, height })
    _G.channel2.mapUpdate:push({ "overpass", gx, gy, height })
    if _G.finder and _G.finder.invalidateCache then
        _G.finder:invalidateCache()
    end
end

---@param gx number
---@param gy number
---@return number
function Map:getOverpassHeight(gx, gy)
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        local col = self.overpassHeightmap and self.overpassHeightmap[gx]
        return (col and col[gy]) or 0
    end
    return 0
end

---@param gx number
---@param gy number
---@param flags number
---@return nil
function Map:setTileAccess(gx, gy, flags)
    flags = flags or 0
    if gx < 0 or gx >= self:getMapWidthInTiles() or gy < 0 or gy >= self:getMapHeightInTiles() then
        return
    end
    if flags == self:getTileAccess(gx, gy) then return end
    self.tileAccessMap = self.tileAccessMap or {}
    if flags == 0 then
        local col = self.tileAccessMap[gx]
        if col then
            col[gy] = nil
            if next(col) == nil then
                self.tileAccessMap[gx] = nil
            end
        end
    else
        if not self.tileAccessMap[gx] then
            self.tileAccessMap[gx] = {}
        end
        self.tileAccessMap[gx][gy] = flags
    end
    _G.channel.mapUpdate:push({ "access", gx, gy, flags })
    _G.channel2.mapUpdate:push({ "access", gx, gy, flags })
    if _G.finder and _G.finder.invalidateCache then
        _G.finder:invalidateCache()
    end
end

---@param gx number
---@param gy number
---@return number
function Map:getTileAccess(gx, gy)
    if gx >= 0 and gx < self:getMapWidthInTiles() and gy >= 0 and gy < self:getMapHeightInTiles() then
        local col = self.tileAccessMap and self.tileAccessMap[gx]
        return (col and col[gy]) or 0
    end
    return 0
end

---@param gx number
---@param gy number
---@param layer number|nil
---@return boolean
function Map:isLayerWalkable(gx, gy, layer)
    if gx < 0 or gx >= self:getMapWidthInTiles() or gy < 0 or gy >= self:getMapHeightInTiles() then
        return false
    end
    if layer == 1 then
        return self:getOverpassHeight(gx, gy) > 0
    end
    return self:getWalkable(gx, gy) == 0
end

---@param gx number
---@param gy number
---@param layer number|nil
---@return number
function Map:getEffectiveWalkingHeight(gx, gy, layer)
    if layer == 1 then
        return self:getOverpassHeight(gx, gy)
    end
    return self:getWalkingHeight(gx, gy)
end

function Map:setWater(gx, gy)
    local pgx, pgy = gx, gy
    for i = -1, 1 do
        for o = -1, 1 do
            if i == 1 or i == -1 or o == 1 or o == -1 then
                _G.state.Terrain:terrainSetTileAt(pgx + i, pgy + o, _G.terrainBiome.seaBeach, _G.terrainBiome.abundantGrass)
            else
                _G.state.map:setWalkable(pgx + i, pgy + o, 1)
                self.water[gx][gy] = true
                _G.state.Terrain:terrainSetTileAt(pgx + i, pgy + o, _G.terrainBiome.sea)
            end
        end
    end
end

function Map:getTerrainHeightAt(gx, gy)
    local chunkW = _G.chunkWidth or 64
    local chunkH = _G.chunkHeight or chunkW
    local cx = math.floor(gx / chunkW)
    local cy = math.floor(gy / chunkH)
    local i = gx % chunkW
    local o = gy % chunkH
    local col = rawget(self.heightmap, cx)
    local chunk = col and rawget(col, cy)
    local row = chunk and rawget(chunk, i)
    return (row and rawget(row, o)) or 0
end

local CLIFF_HEIGHT_CUTOFF = 8

function Map:isCliffAt(gx, gy)
    if gx < 0 or gx >= self:getMapWidthInTiles() or gy < 0 or gy >= self:getMapHeightInTiles() then
        return true
    end
    if self.terrainGrid and self.terrainGridSynced then
        return self.terrainGrid:hasFootprintBit(gx, gy, TerrainConfig.BIT_CLIFF_WALL)
    end
    local myHeight = self:getTerrainHeightAt(gx, gy)
    local neighbors = {
        { gx + 1, gy },
        { gx, gy + 1 },
        { gx - 1, gy },
        { gx, gy - 1 },
        { gx - 1, gy - 1 },
    }
    for _, n in ipairs(neighbors) do
        local nx, ny = n[1], n[2]
        if nx >= 0 and nx < self:getMapWidthInTiles() and ny >= 0 and ny < self:getMapHeightInTiles() then
            if (myHeight - self:getTerrainHeightAt(nx, ny)) > CLIFF_HEIGHT_CUTOFF then
                return true
            end
        end
    end
    return false
end

function Map:setWalkableWater(gx, gy)
    if not self:isWaterAt(gx, gy) then
        return false
    end
    _G.state.map:setWalkable(gx, gy, 0)
    if _G.state.Terrain and _G.terrainBiome then
        _G.state.Terrain:terrainSetTileAt(gx, gy, _G.terrainBiome.seaWalkable, _G.terrainBiome.sea)
    end
    return true
end

function Map:removeWater(gx, gy)
    for i = -1, 1 do
        for o = -1, 1 do
            local tx, ty = gx + i, gy + o
            if _G.state.Terrain and _G.terrainBiome then
                _G.state.Terrain:terrainSetTileAt(tx, ty, _G.terrainBiome.abundantGrass, _G.terrainBiome.seaBeach)
                _G.state.Terrain:terrainSetTileAt(tx, ty, _G.terrainBiome.abundantGrass, _G.terrainBiome.sea)
            end
            local waterRow = rawget(self.water, tx)
            if waterRow and rawget(waterRow, ty) then
                waterRow[ty] = false
            end
            if not self:isCliffAt(tx, ty) then
                _G.state.map:setWalkable(tx, ty, 0)
            end
        end
    end
end

function Map:isWaterAt(gx, gy)
    return self.water[gx][gy]
end

function Map:serializeTerrain()
    local data = {}
    for cx = 0, _G.chunksWide - 1 do
        data[cx] = {}
        if self.terrain[cx] then
            for cy = 0, _G.chunksHigh - 1 do
                if self.terrain[cx][cy] then
                    data[cx][cy] = {}
                    for i = 0, _G.chunkWidth - 1, 1 do
                        data[cx][cy][i] = {}
                        for o = 0, _G.chunkWidth - 1, 1 do
                            data[cx][cy][i][o] = self.terrain[cx][cy][i][o]
                        end
                    end
                end
            end
        end
    end
    return data
end

function Map:serializeHeightmap()
    local data = {}
    for cx = 0, _G.chunksWide - 1 do
        data[cx] = {}
        if self.heightmap[cx] then
            for cy = 0, _G.chunksHigh - 1 do
                if self.heightmap[cx][cy] then
                    data[cx][cy] = {}
                    for i = 0, _G.chunkWidth - 1, 1 do
                        data[cx][cy][i] = {}
                        for o = 0, _G.chunkWidth - 1, 1 do
                            data[cx][cy][i][o] = self.heightmap[cx][cy][i][o]
                        end
                    end
                end
            end
        end
    end
    return data
end

function Map:serializeBuildingHeightmap()
    local data = {}
    for cx = 0, _G.chunksWide - 1 do
        data[cx] = {}
        if self.buildingheightmap[cx] then
            for cy = 0, _G.chunksHigh - 1 do
                if self.buildingheightmap[cx][cy] then
                    data[cx][cy] = {}
                    for i = 0, _G.chunkWidth - 1, 1 do
                        data[cx][cy][i] = {}
                        for o = 0, _G.chunkWidth - 1, 1 do
                            data[cx][cy][i][o] = self.buildingheightmap[cx][cy][i][o]
                        end
                    end
                end
            end
        end
    end
    return data
end

function Map:serializeShadowmap()
    local data = {}
    for cx = 0, _G.chunksWide - 1 do
        data[cx] = {}
        if self.shadowmap[cx] then
            for cy = 0, _G.chunksHigh - 1 do
                if self.shadowmap[cx][cy] then
                    data[cx][cy] = {}
                    for i = 0, _G.chunkWidth - 1, 1 do
                        data[cx][cy][i] = {}
                        for o = 0, _G.chunkWidth - 1, 1 do
                            data[cx][cy][i][o] = self.shadowmap[cx][cy][i][o]
                        end
                    end
                end
            end
        end
    end
    return data
end

function Map:serializeCollisionMap()
    local data = {}
    for x = 0, self:getMapWidthInTiles() do
        data[x] = {}
        for y = 0, self:getMapHeightInTiles() do
            data[x][y] = self:getWalkable(x, y)
        end
    end
    return data
end

function Map:deserializeCollisionMap(data)
    for x = 0, self:getMapWidthInTiles() - 1 do
        for y = 0, self:getMapHeightInTiles() - 1 do
            self:setWalkable(x, y, data[x][y])
        end
    end
    return data
end

function Map:serializeWalkingHeightmap()
    local data = {}
    local width = self:getMapWidthInTiles()
    local height = self:getMapHeightInTiles()
    for x = 0, width - 1 do
        for y = 0, height - 1 do
            local h = self.walkingHeightmap[x][y]
            if h and h ~= 0 then
                data[#data + 1] = { x, y, h }
            end
        end
    end
    return data
end

function Map:deserializeWalkingHeightmap(data)
    if not data then return end
    local target = {}
    for _, entry in ipairs(data) do
        local x, y, h = entry[1], entry[2], entry[3]
        if x and y and h then
            if not target[x] then target[x] = {} end
            target[x][y] = h
            self:setWalkingHeight(x, y, h)
        end
    end
    local width = self:getMapWidthInTiles()
    local height = self:getMapHeightInTiles()
    for x = 0, width - 1 do
        for y = 0, height - 1 do
            if self.walkingHeightmap[x][y] ~= 0 and not (target[x] and target[x][y]) then
                self:setWalkingHeight(x, y, 0)
            end
        end
    end
    return data
end

function Map:forceRefresh()
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            for i = 0, _G.chunkWidth - 1, 4 do
                for o = 0, _G.chunkWidth - 1, 4 do
                    _G.state.Terrain:scheduleTerrainUpdate(cx, cy, i, o)
                end
            end
        end
    end
end

function Map:deserializeTerrain(data)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            self.terrain[cx][cy] = newAutotable(2)
            for i = 0, _G.chunkWidth - 1, 1 do
                for o = 0, _G.chunkWidth - 1, 1 do
                    if data[cx] and data[cx][cy] and data[cx][cy][i] and data[cx][cy][i][o] then
                        self.terrain[cx][cy][i][o] = data[cx][cy][i][o]
                    end
                end
            end
        end
    end
end

function Map:deserializeHeightmap(data)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            for i = 0, _G.chunkWidth - 1, 1 do
                for o = 0, _G.chunkWidth - 1, 1 do
                    if data[cx] and data[cx][cy] and data[cx][cy][i] and data[cx][cy][i][o] then
                        self.heightmap[cx][cy][i][o] = data[cx][cy][i][o]
                    end
                end
            end
        end
    end
end

function Map:deserializeBuildingHeightmap(data)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            for i = 0, _G.chunkWidth - 1, 1 do
                for o = 0, _G.chunkWidth - 1, 1 do
                    if data[cx] and data[cx][cy] and data[cx][cy][i] and data[cx][cy][i][o] then
                        self.buildingheightmap[cx][cy][i][o] = data[cx][cy][i][o]
                    end
                end
            end
        end
    end
end

function Map:deserializeShadowmap(data)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            for i = 0, _G.chunkWidth - 1, 1 do
                for o = 0, _G.chunkWidth - 1, 1 do
                    if data[cx] and data[cx][cy] and data[cx][cy][i] and data[cx][cy][i][o] then
                        self.shadowmap[cx][cy][i][o] = data[cx][cy][i][o]
                    end
                end
            end
        end
    end
end

function Map:serializeWater()
    local data = {}
    for x = 0, self:getMapWidthInTiles() do
        data[x] = {}
        for y = 0, self:getMapHeightInTiles() do
            data[x][y] = self:isWaterAt(x, y)
        end
    end
    return data
end

function Map:deserializeWater(data)
    if not data then return end
    for x = 0, self:getMapWidthInTiles() - 1 do
        if data[x] then
            for y = 0, self:getMapHeightInTiles() - 1 do
                if data[x][y] then
                    self.water[x][y] = data[x][y]
                end
            end
        end
    end
    return data
end

function Map:serializeOverpassHeightmap()
    local data = {}
    if self.overpassHeightmap then
        for x, col in pairs(self.overpassHeightmap) do
            for y, h in pairs(col) do
                if h and h ~= 0 then
                    data[#data + 1] = { x, y, h }
                end
            end
        end
    end
    return data
end

function Map:deserializeOverpassHeightmap(data)
    local target = {}
    if data then
        for _, entry in ipairs(data) do
            local x, y, h = entry[1], entry[2], entry[3]
            if x and y and h then
                if not target[x] then target[x] = {} end
                target[x][y] = h
                self:setOverpassHeight(x, y, h)
            end
        end
    end
    if self.overpassHeightmap then
        local toClear = {}
        for x, col in pairs(self.overpassHeightmap) do
            for y, h in pairs(col) do
                if h ~= 0 and not (target[x] and target[x][y]) then
                    toClear[#toClear + 1] = { x, y }
                end
            end
        end
        for _, coords in ipairs(toClear) do
            self:setOverpassHeight(coords[1], coords[2], 0)
        end
    end
    return data
end

function Map:serializeTileAccessMap()
    local data = {}
    if self.tileAccessMap then
        for x, col in pairs(self.tileAccessMap) do
            for y, flags in pairs(col) do
                if flags and flags ~= 0 then
                    data[#data + 1] = { x, y, flags }
                end
            end
        end
    end
    return data
end

function Map:deserializeTileAccessMap(data)
    local target = {}
    if data then
        for _, entry in ipairs(data) do
            local x, y, flags = entry[1], entry[2], entry[3]
            if x and y and flags then
                if not target[x] then target[x] = {} end
                target[x][y] = flags
                self:setTileAccess(x, y, flags)
            end
        end
    end
    if self.tileAccessMap then
        local toClear = {}
        for x, col in pairs(self.tileAccessMap) do
            for y, flags in pairs(col) do
                if flags ~= 0 and not (target[x] and target[x][y]) then
                    toClear[#toClear + 1] = { x, y }
                end
            end
        end
        for _, coords in ipairs(toClear) do
            self:setTileAccess(coords[1], coords[2], 0)
        end
    end
    return data
end

function Map:serialize()
    local data = {}
    data.terrain = self:serializeTerrain()
    data.heightmap = self:serializeHeightmap()
    data.collision = self:serializeCollisionMap()
    data.walkingHeightmap = self:serializeWalkingHeightmap()
    data.overpassHeightmap = self:serializeOverpassHeightmap()
    data.tileAccessMap = self:serializeTileAccessMap()
    data.buildingheightmap = self:serializeBuildingHeightmap()
    data.water = self:serializeWater()
    data.shadowmap = self:serializeShadowmap()
    return data
end

function Map:deserialize(data)
    self:deserializeTerrain(data.terrain)
    self:deserializeHeightmap(data.heightmap)
    self:deserializeCollisionMap(data.collision)
    if data.walkingHeightmap then
        self:deserializeWalkingHeightmap(data.walkingHeightmap)
    end
    self:deserializeOverpassHeightmap(data.overpassHeightmap)
    self:deserializeTileAccessMap(data.tileAccessMap)
    self:deserializeBuildingHeightmap(data.buildingheightmap)
    self:deserializeWater(data.water)
    if data.shadowmap then
        self:deserializeShadowmap(data.shadowmap)
    end
    self:syncTerrainGrid({ enforceFlatGround = true, clearDirty = true })
    return data
end

return Map
