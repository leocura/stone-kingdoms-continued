local Object = require("objects.Object")
local envQuads = require("objects.Environment.env_quads")
local tilesStone = _G.indexQuads("tile_destroyed_stone", 32)
local qStone = envQuads.getQuadList({ "env_stone_1", "env_stone_2", "env_stone_3", "env_stone_4" })
local useQuaternius = qStone ~= nil

local Stone = _G.class("Stone", Object)
function Stone:initialize(gx, gy, type)
    Object.initialize(self, gx, gy, type)
    if useQuaternius then
        self.tileKey = love.math.random(1, #qStone)
        self.tile = qStone[self.tileKey]
        self.offsetX = 0
        self.offsetY = 0
    else
        self.tileKey = love.math.random(1, 32)
        self.tile = tilesStone[self.tileKey]
        local _, _, _, lh = self.tile:getViewport()
        self.offsetY = 16 - lh + 3
    end
    _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    local TerrainPipeline = require("terrain.TerrainPipeline")
    if not TerrainPipeline:ownsResourceDeposits(_G.state) then
        self:render()
    end
    for xx = -4, 4 do
        for yy = -4, 4 do
            if love.math.random(1, 8) == 1 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.dirt, _G.terrainBiome.abundantGrass)
            end
        end
    end
    for xx = -2, 2 do
        for yy = -2, 2 do
            if love.math.random(1, 8) == 2 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.abundantGrassStonesWhite)
            end
        end
    end
    for xx = -3, 3 do
        for yy = -3, 3 do
            if love.math.random(1, 20) == 4 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.abundantGrassStonesWhite)
            end
        end
    end
end

function Stone:serialize()
    local data = {}
    local objectData = Object.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.offsetY = self.offsetY
    return data
end

function Stone.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    obj.tileKey = data.tileKey
    if useQuaternius then
        obj.tile = qStone[data.tileKey] or qStone[1]
        obj.offsetX = 0
        obj.offsetY = 0
    else
        obj.tile = tilesStone[data.tileKey]
    end
    local TerrainPipeline = require("terrain.TerrainPipeline")
    if not TerrainPipeline:ownsResourceDeposits(_G.state) then
        obj:render()
    end
    _G.addObjectAt(obj.cx, obj.cy, obj.i, obj.o, obj)
    return obj
end

return Stone
