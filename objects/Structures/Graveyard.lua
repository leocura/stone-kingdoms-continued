local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local VARIANT_COUNT = 7

local GraveyardAlias = _G.class("GraveyardAlias", Structure)
GraveyardAlias.static.IS_ALIAS = true
function GraveyardAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "GraveyardAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function GraveyardAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function GraveyardAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Graveyard = _G.class("Graveyard", Structure)
Graveyard.static.WIDTH = 2
Graveyard.static.LENGTH = 2
Graveyard.static.HEIGHT = 12
Graveyard.static.ALIAS_NAME = "GraveyardAlias"
Graveyard.static.DESTRUCTIBLE = true

function Graveyard:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "Graveyard")
    self.health = 70
    self.maxHealth = 70
    self.variant = math.max(1, math.min(VARIANT_COUNT, variant or math.random(1, VARIANT_COUNT)))
    self.tile = tileQuads["graveyard (" .. self.variant .. ")"]
    self.offsetX = 0
    self.offsetY = -32

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    GraveyardAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function Graveyard:destroy()
    Structure.destroy(self)
end

function Graveyard:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.variant = self.variant
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function Graveyard.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.variant = math.max(1, math.min(VARIANT_COUNT, data.variant or 1))
    obj.tile = tileQuads["graveyard (" .. obj.variant .. ")"]
    obj.offsetX = data.offsetX or 0
    obj.offsetY = data.offsetY or -32
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return Graveyard
