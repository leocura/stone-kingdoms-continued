---@class Map
---@field new fun():Map
---@overload fun():Map
local Map = _G.class("Map")
function Map:initialize()
    self.name = "Fernhaven"
    self.heightmap = newAutotable(4)
    self.shadowmap = newAutotable(4)
    self.buildingheightmap = newAutotable(4)
    self.terrainTile = newAutotable(4)
    self.terrain = newAutotable(2)
    self.water = newAutotable(2)
    self.animatedTerrain = newAutotable(2)
    self.collisionMap = _G.ffi.new("unsigned char[" .. self:getMapWidthInTiles() .. "][" .. self:getMapHeightInTiles() .. "]", {})
    -- TODO: Make it dynamic
    self.walkingHeightmap = _G.ffi.new("unsigned short[" .. self:getMapWidthInTiles() .. "][" .. self:getMapHeightInTiles() .. "]", {})
end

function Map:getMapWidthInTiles()
    return _G.chunksWide * _G.chunkWidth
end

function Map:getMapHeightInTiles()
    return _G.chunksWide * _G.chunkWidth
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
    else
        -- print("Trying to set out of bounds as walkable..", gx, gy)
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

function Map:setWalkableWater(gx, gy)
    -- TODO: check if it's water first
    _G.state.map:setWalkable(gx, gy, 0)
    _G.state.Terrain:terrainSetTileAt(gx, gy, _G.terrainBiome.seaWalkable, _G.terrainBiome.sea)
end

function Map:removeWater(gx, gy)
    for i = -1, 1 do
        for o = -1, 1 do
            _G.state.Terrain:terrainSetTileAt(gx + i, gy + o, _G.terrainBiome.abundantGrass, _G.terrainBiome.seaBeach)
            _G.state.Terrain:terrainSetTileAt(gx + i, gy + o, _G.terrainBiome.abundantGrass, _G.terrainBiome.sea)
            self.water[gx][gy] = false
            -- TODO: Set tile as walkable only if it's not on a cliff
            _G.state.map:setWalkable(gx + i, gy + o, 0)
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

function Map:serialize()
    local data = {}
    data.terrain = self:serializeTerrain()
    data.heightmap = self:serializeHeightmap()
    data.collision = self:serializeCollisionMap()
    data.walkingHeightmap = self:serializeWalkingHeightmap()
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
    self:deserializeBuildingHeightmap(data.buildingheightmap)
    self:deserializeWater(data.water)
    if data.shadowmap then
        self:deserializeShadowmap(data.shadowmap)
    end
    return data
end

return Map
