local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local VARIANT_COUNT = 2
local qShrineQuads = envQuads.getQuadList({ "shrine_1", "shrine_2" })
local useQuaternius = qShrineQuads ~= nil

local ShrineAlias = _G.class("ShrineAlias", Structure)
ShrineAlias.static.IS_ALIAS = true
function ShrineAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "ShrineAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function ShrineAlias:serialize()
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

function ShrineAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Shrine = _G.class("Shrine", Structure)
Shrine.static.WIDTH = 2
Shrine.static.LENGTH = 2
Shrine.static.HEIGHT = 12
Shrine.static.ALIAS_NAME = "ShrineAlias"
Shrine.static.DESTRUCTIBLE = true

function Shrine:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "Shrine")
    self.health = 70
    self.maxHealth = 70
    self.variant = math.max(1, math.min(VARIANT_COUNT, variant or math.random(1, VARIANT_COUNT)))
    self.tile = useQuaternius and qShrineQuads[self.variant] or tileQuads["shrines (" .. self.variant .. ")"]
    self.offsetX = 0
    self.offsetY = useQuaternius and 8 or -28

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    ShrineAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function Shrine:destroy()
    Structure.destroy(self)
end

function Shrine:serialize()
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

function Shrine.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.variant = math.max(1, math.min(VARIANT_COUNT, data.variant or 1))
    obj.tile = useQuaternius and qShrineQuads[obj.variant] or tileQuads["shrines (" .. obj.variant .. ")"]
    obj.offsetX = useQuaternius and 0 or (data.offsetX or 0)
    obj.offsetY = useQuaternius and 8 or (data.offsetY or -28)
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return Shrine
