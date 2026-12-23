local StructureStats = require("objects.Combat.StructureStats")
local tiles, quadArray = _G.indexBuildingQuads("small_tower (1)", false)
local Object = require("objects.Object")

local Structure = require("objects.Structure")

local PerimeterTowerAlias = _G.class("PerimeterTowerAlias", Structure)
PerimeterTowerAlias.static.IS_ALIAS = true
function PerimeterTowerAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY
    self:render()
end

function PerimeterTowerAlias:serialize()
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

function PerimeterTowerAlias.static:deserialize(data)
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

local PerimeterTower = _G.class("PerimeterTower", Structure)
PerimeterTower.static.WIDTH = 4
PerimeterTower.static.LENGTH = 4
PerimeterTower.static.HEIGHT = 17
PerimeterTower.static.DESTRUCTIBLE = true
PerimeterTower.static.WALKABLE_HEIGHT = 48
PerimeterTower.static.ENTRY_HEIGHT = 24
function PerimeterTower:initialize(gx, gy, type)
    local mytype = "Perimeter Tower"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = StructureStats.getHealth("PerimeterTower", 500)
    self.maxHealth = self.health
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -sh + 16 + 16 + 16 + 16

    for tile = 1, tiles do
        local wt = PerimeterTowerAlias:new(
            quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self, self.offsetY - 8 * (tiles - tile + 1))
        wt.tileKey = tile
    end
    for tile = 1, tiles do
        local wt = PerimeterTowerAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, self.offsetY - 8 * tile, 16)
        wt.tileKey = tiles + 1 + tile
    end
    local tileQuads = require("objects.object_quads")
    for xx = 0, PerimeterTower.static.WIDTH - 1 do
        for yy = 0, PerimeterTower.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                PerimeterTowerAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self:applyBuildingHeightMap()
    self:applyWalkableDeck()
end

function PerimeterTower:applyWalkableDeck()
    for xx = 0, PerimeterTower.static.WIDTH - 1 do
        for yy = 0, PerimeterTower.static.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 0)
            _G.state.map:setWalkingHeight(self.gx + xx, self.gy + yy, PerimeterTower.static.WALKABLE_HEIGHT)
        end
    end
    local entryX = self.gx + math.floor(PerimeterTower.static.WIDTH / 2)
    local entryY = self.gy + PerimeterTower.static.LENGTH - 1
    _G.state.map:setWalkable(entryX, entryY, 0)
    _G.state.map:setWalkingHeight(entryX, entryY, PerimeterTower.static.ENTRY_HEIGHT)
end

function PerimeterTower:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.tile = quadArray[tiles + 1]
    self:applyWalkableDeck()
    self:render()
end

function PerimeterTower:serialize()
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

function PerimeterTower.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return PerimeterTower
