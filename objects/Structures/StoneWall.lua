local StructureStats = require("objects.Combat.StructureStats")
local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local fullTiles = {
    tileQuads["tile_buildings_stone_wall_full (1)"],
    tileQuads["tile_buildings_stone_wall_full (2)"],
    tileQuads["tile_buildings_stone_wall_full (3)"]
}

local crenelatedTiles = {
    tileQuads["tile_buildings_stone_wall_crenelated_empty (1)"],
    tileQuads["tile_buildings_stone_wall_crenelated_empty (2)"],
    tileQuads["tile_buildings_stone_wall_crenelated_empty (3)"],
    tileQuads["tile_buildings_stone_wall_crenelated_empty (4)"]
}

local StoneWall = _G.class("StoneWall", Structure)
StoneWall.static.WIDTH = 1
StoneWall.static.LENGTH = 1
StoneWall.static.HEIGHT = 20
StoneWall.static.DESTRUCTIBLE = true
StoneWall.static.WALKABLE_HEIGHT = 48

function StoneWall:initialize(gx, gy, type)
    local mytype = type or "Wall"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 0)
    _G.state.map:setWalkingHeight(self.gx, self.gy, StoneWall.static.WALKABLE_HEIGHT)
    self.health = StructureStats.getHealth("StoneWall", 400)
    self.maxHealth = self.health
    self.crenelated = false
    self.tileVariant = love.math.random(1, #fullTiles)
    self.offsetX = 0
    self:applyTile()
    self:applyBuildingHeightMap(true, true)
end

function StoneWall:applyTile()
    if self.crenelated then
        local idx = ((self.tileVariant - 1) % #crenelatedTiles) + 1
        self.tile = crenelatedTiles[idx]
    else
        local idx = ((self.tileVariant - 1) % #fullTiles) + 1
        self.tile = fullTiles[idx]
    end
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -(sh - 16)
end

function StoneWall:setCrenelated(enabled)
    self.crenelated = not not enabled
    if self.crenelated then
        self.tileVariant = love.math.random(1, #crenelatedTiles)
    else
        self.tileVariant = love.math.random(1, #fullTiles)
    end
    self:applyTile()
    self:render()
end

function StoneWall:toggleCrenellation()
    self:setCrenelated(not self.crenelated)
    return self.crenelated
end

function StoneWall:serialize()
    local data = {}
    local objectData = Structure.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.crenelated = self.crenelated
    data.tileVariant = self.tileVariant
    return data
end

function StoneWall.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type)
    Object.deserialize(obj, data)
    obj.health = data.health
    obj.crenelated = not not data.crenelated
    if data.tileVariant then
        obj.tileVariant = data.tileVariant
    end
    obj:applyTile()
    obj:render()
    return obj
end

return StoneWall
