local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local tiles, quadArray = _G.indexBuildingQuads("large_stone_castle (1)")
local tileStrongholdDoor1 = tileQuads["doors_bits (11)"]
local tileStrongholdDoor2 = tileQuads["doors_bits (15)"]

local StrongholdDoor = _G.class("StrongholdDoor", Structure)
function StrongholdDoor:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = (offsetY or 0) + -67 + 16 - 11 - 9
    self:render()
end

local StrongholdAlias = _G.class("StrongholdAlias", Structure)
StrongholdAlias.static.IS_ALIAS = true
StrongholdAlias.static.unserializable = true
function StrongholdAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = -(offsetY or 0)
    self:render()
end

local Stronghold = _G.class("Stronghold", Structure)
Stronghold.static.WIDTH = 9
Stronghold.static.LENGTH = 9
Stronghold.static.HEIGHT = 32
Stronghold.static.DESTRUCTIBLE = false
function Stronghold:initialize(gx, gy, type)
    type = type or "Stronghold (default)"
    Structure.initialize(self, gx, gy, type)
    self.health = 1000
    self.tile = tileQuads["empty"]
    self.offsetX = 0
    self.offsetY = -93 - 15
    _G.state.StrongholdX, _G.state.StrongholdY = gx, gy

    for tile = 1, tiles do
        StrongholdAlias:new(quadArray[tile], self.gx + tile, self.gy + tiles, self, -self.offsetY + 8 * tile + 93 - 17 - 15 - 16 + 109, -16)
    end

    local _, _, _, centerTileOffsetY = quadArray[tiles + 1]:getViewport()
    StrongholdAlias:new(quadArray[tiles + 1], self.gx + tiles, self.gy + tiles, self, centerTileOffsetY - 16)

    for tile = 1, tiles do
        StrongholdAlias:new(
            quadArray[tiles + 1 + tile], self.gx + tiles, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1) + 93 - 17 - 15 - 16 + 109, 32)
    end

    StrongholdDoor:new(tileStrongholdDoor1, self.gx + 3, self.gy + 9, self, -8)
    StrongholdDoor:new(tileStrongholdDoor2, self.gx + 5, self.gy + 9, self, -8 - 8, -2)
    _G.spawnPointX, _G.spawnPointY = self.gx + 4, self.gy + 10

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                StrongholdAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self)
            end
        end
    end
    StrongholdAlias:new(tileQuads["empty"], self.gx + 6, self.gy, self)
    StrongholdAlias:new(tileQuads["empty"], self.gx, self.gy + 6, self)

    self:applyBuildingHeightMap()
    for xx = -2, 8 do
        for yy = -2, 8 do
            if yy == 7 or xx == 7 or xx == -1 or yy == -1 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.scarceGrass)
            elseif math.random(1, 3) == 1 then
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.scarceGrass)
            end
        end
    end
end

function Stronghold:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("Stronghold_tax")
end

function Stronghold.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type)
    Object.deserialize(obj, data)
    return obj
end

return Stronghold
