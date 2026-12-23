local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local VARIANT_COUNT = 4

local StatueNordicAlias = _G.class("StatueNordicAlias", Structure)
StatueNordicAlias.static.IS_ALIAS = true
function StatueNordicAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "StatueNordicAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function StatueNordicAlias:serialize()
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

function StatueNordicAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local StatueNordic = _G.class("StatueNordic", Structure)
StatueNordic.static.WIDTH = 2
StatueNordic.static.LENGTH = 2
StatueNordic.static.HEIGHT = 16
StatueNordic.static.ALIAS_NAME = "StatueNordicAlias"
StatueNordic.static.DESTRUCTIBLE = true

function StatueNordic:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "StatueNordic")
    self.health = 80
    self.maxHealth = 80
    self.variant = math.max(1, math.min(VARIANT_COUNT, variant or math.random(1, VARIANT_COUNT)))
    self.tile = tileQuads["statue_nordic (" .. self.variant .. ")"]
    self.offsetX = 0
    self.offsetY = -44

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    StatueNordicAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function StatueNordic:destroy()
    Structure.destroy(self)
end

function StatueNordic:serialize()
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

function StatueNordic.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.variant = math.max(1, math.min(VARIANT_COUNT, data.variant or 1))
    obj.tile = tileQuads["statue_nordic (" .. obj.variant .. ")"]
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

return StatueNordic
