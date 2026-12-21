local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local VARIANT_COUNT = 7

local HeadOnStick = _G.class("HeadOnStick", Structure)
HeadOnStick.static.WIDTH = 1
HeadOnStick.static.LENGTH = 1
HeadOnStick.static.HEIGHT = 10
HeadOnStick.static.DESTRUCTIBLE = true

function HeadOnStick:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "HeadOnStick")
    self.health = 20
    self.maxHealth = 20
    self.variant = math.max(1, math.min(VARIANT_COUNT, variant or math.random(1, VARIANT_COUNT)))
    self.tile = tileQuads["head_on_stick (" .. self.variant .. ")"]
    self.offsetX = 8
    self.offsetY = -20
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self:applyBuildingHeightMap(true)
    self:render()
end

function HeadOnStick:destroy()
    Structure.destroy(self)
end

function HeadOnStick:serialize()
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

function HeadOnStick.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.variant = math.max(1, math.min(VARIANT_COUNT, data.variant or 1))
    obj.tile = tileQuads["head_on_stick (" .. obj.variant .. ")"]
    obj.offsetX = data.offsetX or 8
    obj.offsetY = data.offsetY or -20
    _G.state.map:setWalkable(obj.gx, obj.gy, 1)
    obj:applyBuildingHeightMap(true)
    obj:render()
    return obj
end

return HeadOnStick
