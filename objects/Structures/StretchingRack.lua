local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local StretchingRackAlias = _G.class("StretchingRackAlias", Structure)
StretchingRackAlias.static.IS_ALIAS = true
function StretchingRackAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "StretchingRackAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function StretchingRackAlias:serialize()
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

function StretchingRackAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local StretchingRack = _G.class("StretchingRack", Structure)
StretchingRack.static.WIDTH = 2
StretchingRack.static.LENGTH = 2
StretchingRack.static.HEIGHT = 12
StretchingRack.static.ALIAS_NAME = "StretchingRackAlias"
StretchingRack.static.DESTRUCTIBLE = true

function StretchingRack:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "StretchingRack")
    self.health = 50
    self.maxHealth = 50
    self.tile = tileQuads["stretching_rack"]
    self.offsetX = -16
    self.offsetY = -36

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    StretchingRackAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    self:render()
end

function StretchingRack:destroy()
    Structure.destroy(self)
end

function StretchingRack:serialize()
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

function StretchingRack.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["stretching_rack"]
    obj.offsetX = data.offsetX or -16
    obj.offsetY = data.offsetY or -36
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return StretchingRack
