local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local tiles = {
    tileQuads["tile_land3_wood_stairs (1)"],
    tileQuads["tile_land3_wood_stairs (2)"]
}

local WoodenStairs = _G.class("WoodenStairs", Structure)
WoodenStairs.static.WIDTH = 1
WoodenStairs.static.LENGTH = 1
WoodenStairs.static.HEIGHT = 10
WoodenStairs.static.DESTRUCTIBLE = true
WoodenStairs.static.WALKABLE_HEIGHT = 18

function WoodenStairs:initialize(gx, gy, type, tileVariant)
    local mytype = type or "Wooden Stairs"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 0)
    _G.state.map:setWalkingHeight(self.gx, self.gy, WoodenStairs.static.WALKABLE_HEIGHT)
    self.health = 100
    self.tileVariant = tileVariant or love.math.random(1, #tiles)
    self.offsetX = 0
    self:applyTile()
    self:applyBuildingHeightMap(true, true)
end

function WoodenStairs:applyTile()
    local idx = ((self.tileVariant - 1) % #tiles) + 1
    self.tile = tiles[idx]
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -(sh - 16)
end

function WoodenStairs:serialize()
    local data = {}
    local objectData = Structure.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.tileVariant = self.tileVariant
    return data
end

function WoodenStairs.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type, data.tileVariant)
    Object.deserialize(obj, data)
    obj.health = data.health
    obj.tileVariant = data.tileVariant or obj.tileVariant or 1
    obj:applyTile()
    obj:render()
    return obj
end

return WoodenStairs
