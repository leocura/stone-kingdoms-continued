local StructureStats = require("objects.Combat.StructureStats")
local tiles, quadArray = _G.indexBuildingQuads("medium_tower (1)", false)
local Object = require("objects.Object")

local Structure = require("objects.Structure")

local DefenseTowerAlias = _G.class("DefenseTowerAlias", Structure)
DefenseTowerAlias.static.IS_ALIAS = true
function DefenseTowerAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY
    self:render()
end

function DefenseTowerAlias:serialize()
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

function DefenseTowerAlias.static:deserialize(data)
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

local DefenseTower = _G.class("DefenseTower", Structure)
DefenseTower.static.WIDTH = 5
DefenseTower.static.LENGTH = 5
DefenseTower.static.HEIGHT = 17
DefenseTower.static.DESTRUCTIBLE = true
DefenseTower.static.WALKABLE_HEIGHT = 48
DefenseTower.static.ENTRY_HEIGHT = 24
function DefenseTower:initialize(gx, gy, type)
    local mytype = "Defense Tower"
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = StructureStats.getHealth("DefenseTower", 100)
    self.maxHealth = self.health
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -sh + 16 + 16 + 16 + 16 + 16

    for tile = 1, tiles do
        local wt = DefenseTowerAlias:new(
            quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self, self.offsetY - 8 * (tiles - tile + 1))
        wt.tileKey = tile
    end
    for tile = 1, tiles do
        local wt = DefenseTowerAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, self.offsetY - 8 * tile, 16)
        wt.tileKey = tiles + 1 + tile
    end
    local tileQuads = require("objects.object_quads")
    for xx = 0, DefenseTower.static.WIDTH - 1 do
        for yy = 0, DefenseTower.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                DefenseTowerAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self:applyBuildingHeightMap()
    self:applyWalkableDeck()
end

function DefenseTower:applyWalkableDeck()
    for xx = 0, DefenseTower.static.WIDTH - 1 do
        for yy = 0, DefenseTower.static.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 0)
            _G.state.map:setWalkingHeight(self.gx + xx, self.gy + yy, DefenseTower.static.WALKABLE_HEIGHT)
        end
    end
    local entryX = self.gx + math.floor(DefenseTower.static.WIDTH / 2)
    local entryY = self.gy + DefenseTower.static.LENGTH - 1
    _G.state.map:setWalkable(entryX, entryY, 0)
    _G.state.map:setWalkingHeight(entryX, entryY, DefenseTower.static.ENTRY_HEIGHT)
end

function DefenseTower:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.tile = quadArray[tiles + 1]
    self:applyWalkableDeck()
    self:render()
end

function DefenseTower:serialize()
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

function DefenseTower.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return DefenseTower
