local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local qWellQuad = envQuads.getQuad("well")
local useQuaternius = qWellQuad ~= nil

local WellAlias = _G.class("WellAlias", Structure)
WellAlias.static.IS_ALIAS = true
function WellAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "WellAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function WellAlias:serialize()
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

function WellAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Well = _G.class("Well", Structure)
Well.static.WIDTH = 2
Well.static.LENGTH = 2
Well.static.HEIGHT = 12
Well.static.ALIAS_NAME = "WellAlias"
Well.static.DESTRUCTIBLE = true

function Well:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Well")
    self.health = 75
    self.maxHealth = 75
    self.tile = useQuaternius and qWellQuad or tileQuads["well"]
    self.offsetX = useQuaternius and 0 or -16
    self.offsetY = useQuaternius and 8 or -44

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    WellAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function Well:destroy()
    Structure.destroy(self)
end

function Well:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function Well.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = useQuaternius and qWellQuad or tileQuads["well"]
    obj.offsetX = useQuaternius and 0 or (data.offsetX or -16)
    obj.offsetY = useQuaternius and 8 or (data.offsetY or -44)
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return Well
