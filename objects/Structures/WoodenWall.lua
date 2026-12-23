local StructureStats = require("objects.Combat.StructureStats")
local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local tiles = {tileQuads["tile_buildings_wood_wall (1)"], tileQuads["tile_buildings_wood_wall (2)"],
    tileQuads["tile_buildings_wood_wall (3)"], tileQuads["tile_buildings_wood_wall (4)"]}

local WoodenWall = _G.class('WoodenWall', Structure)
WoodenWall.static.WIDTH = 1
WoodenWall.static.LENGTH = 1
WoodenWall.static.HEIGHT = 17
WoodenWall.static.DESTRUCTIBLE = true
function WoodenWall:initialize(gx, gy, type)
    local mytype = "Wall"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = StructureStats.getHealth("WoodenWall", 100)
    self.maxHealth = self.health
    self.tile = tiles[love.math.random(1, 4)]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -(sh - 16)
    _G.terrainSetTileAt(self.gx, self.gy, _G.terrainBiome.dirt, _G.terrainBiome.abundant_grass)
    self:applyBuildingHeightMap(true)
end

function WoodenWall:serialize()
    local data = {}
    local objectData = Structure.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    return data
end

function WoodenWall.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type)
    Object.deserialize(obj, data)
    obj.health = data.health
    return obj
end

return WoodenWall
