local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local VARIANT_COUNT = 3

local StatueAlias = _G.class("StatueAlias", Structure)
StatueAlias.static.IS_ALIAS = true
function StatueAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "StatueAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function StatueAlias:serialize()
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

function StatueAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Statue = _G.class("Statue", Structure)
Statue.static.WIDTH = 2
Statue.static.LENGTH = 2
Statue.static.HEIGHT = 16
Statue.static.ALIAS_NAME = "StatueAlias"
Statue.static.DESTRUCTIBLE = true

function Statue:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "Statue")
    self.health = 80
    self.maxHealth = 80
    self.variant = math.max(1, math.min(VARIANT_COUNT, variant or math.random(1, VARIANT_COUNT)))
    self.tile = tileQuads["statues (" .. self.variant .. ")"]
    self.offsetX = 0
    self.offsetY = -44

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    StatueAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function Statue:destroy()
    Structure.destroy(self)
end

function Statue:serialize()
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

function Statue.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.variant = math.max(1, math.min(VARIANT_COUNT, data.variant or 1))
    obj.tile = tileQuads["statues (" .. obj.variant .. ")"]
    obj.offsetX = data.offsetX or 0
    obj.offsetY = data.offsetY or -44
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return Statue
