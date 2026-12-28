local Object = require("objects.Object")
local envQuads = require("objects.Environment.env_quads")
local tilesIron = _G.indexQuads("tile_land3_iron", 16)
local qIron = envQuads.getQuadList({ "env_iron_1", "env_iron_2", "env_iron_3", "env_iron_4" })
local useQuaternius = qIron ~= nil

local Iron = _G.class("Iron", Object)
function Iron:initialize(gx, gy, type)
    Object.initialize(self, gx, gy, type)
    if useQuaternius then
        self.tileKey = love.math.random(1, #qIron)
        self.tile = qIron[self.tileKey]
        self.offsetX = 0
        self.offsetY = 0
    else
        self.tileKey = love.math.random(1, 16)
        self.tile = tilesIron[self.tileKey]
        local _, _, _, lh = self.tile:getViewport()
        self.offsetY = 16 - lh + 3
    end
    _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    local TerrainPipeline = require("terrain.TerrainPipeline")
    if not TerrainPipeline:ownsResourceDeposits(_G.state) then
        self:render()
    end
    for xx = -2, 2 do
        for yy = -2, 2 do
            if love.math.random(1, 8) == 2 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.mountainGrass)
            end
        end
    end
    for xx = -3, 3 do
        for yy = -3, 3 do
            if love.math.random(1, 20) == 4 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.mountainGrass)
            end
        end
    end
end

function Iron:serialize()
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

function Iron.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    obj.tileKey = data.tileKey
    if useQuaternius then
        obj.tile = qIron[data.tileKey] or qIron[1]
        obj.offsetX = 0
        obj.offsetY = 0
    else
        obj.tile = tilesIron[data.tileKey] or tilesIron[1]
    end
    local TerrainPipeline = require("terrain.TerrainPipeline")
    if not TerrainPipeline:ownsResourceDeposits(_G.state) then
        obj:render()
    end
    _G.addObjectAt(obj.cx, obj.cy, obj.i, obj.o, obj)
    return obj
end

return Iron
