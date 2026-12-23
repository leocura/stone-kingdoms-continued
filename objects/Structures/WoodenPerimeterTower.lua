local StructureStats = require("objects.Combat.StructureStats")
local tiles, quadArray = _G.indexBuildingQuads("medium_wooden_tower", false)
local Object = require("objects.Object")

local Structure = require("objects.Structure")

local WoodenPerimeterTowerAlias = _G.class("WoodenPerimeterTowerAlias", Structure)
WoodenPerimeterTowerAlias.static.IS_ALIAS = true
function WoodenPerimeterTowerAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY
    self:render()
end

function WoodenPerimeterTowerAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function WoodenPerimeterTowerAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    if data.tileKey then
        obj.tile = quadArray[data.tileKey]
        obj.tileKey = data.tileKey
        obj:render()
    end
    return obj
end

local WoodenPerimeterTower = _G.class("WoodenPerimeterTower", Structure)
WoodenPerimeterTower.static.WIDTH = 4
WoodenPerimeterTower.static.LENGTH = 4
WoodenPerimeterTower.static.HEIGHT = 17
WoodenPerimeterTower.static.DESTRUCTIBLE = true
WoodenPerimeterTower.static.WALKABLE_HEIGHT = 36
WoodenPerimeterTower.static.ENTRY_HEIGHT = 18
WoodenPerimeterTower.static.NAMEINDEX = "woodenPermimeterTower"

function WoodenPerimeterTower:initialize(gx, gy, type)
    local mytype = "Wooden Perimeter Tower"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = StructureStats.getHealth("WoodenPerimeterTower", 250)
    self.maxHealth = self.health
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -sh + 16 + 16 + 16 + 16

    for tile = 1, tiles do
        local wt = WoodenPerimeterTowerAlias:new(
            quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self, self.offsetY - 8 * (tiles - tile + 1))
        wt.tileKey = tile
    end
    for tile = 1, tiles do
        local wt = WoodenPerimeterTowerAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, self.offsetY - 8 * tile, 16)
        wt.tileKey = tiles + 1 + tile
    end
    local tileQuads = require("objects.object_quads")
    for xx = 0, WoodenPerimeterTower.static.WIDTH - 1 do
        for yy = 0, WoodenPerimeterTower.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                WoodenPerimeterTowerAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self:applyBuildingHeightMap()
    self:applyWalkableDeck()
end

function WoodenPerimeterTower:applyWalkableDeck()
    for xx = 0, WoodenPerimeterTower.static.WIDTH - 1 do
        for yy = 0, WoodenPerimeterTower.static.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 0)
            _G.state.map:setWalkingHeight(self.gx + xx, self.gy + yy, WoodenPerimeterTower.static.WALKABLE_HEIGHT)
        end
    end
    local entryX = self.gx + math.floor(WoodenPerimeterTower.static.WIDTH / 2)
    local entryY = self.gy + WoodenPerimeterTower.static.LENGTH - 1
    _G.state.map:setWalkable(entryX, entryY, 0)
    _G.state.map:setWalkingHeight(entryX, entryY, WoodenPerimeterTower.static.ENTRY_HEIGHT)
end

function WoodenPerimeterTower:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.tile = quadArray[tiles + 1]
    self:applyWalkableDeck()
    self:render()
end

function WoodenPerimeterTower:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function WoodenPerimeterTower.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return WoodenPerimeterTower
