local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local ANIM_IDLE = "Idle"

local an = {
    [ANIM_IDLE] = _G.indexQuads("anim_stocks", 7),
}

local Stocks = _G.class("Stocks", Structure)
Stocks.static.WIDTH = 1
Stocks.static.LENGTH = 1
Stocks.static.HEIGHT = 6
Stocks.static.DESTRUCTIBLE = true

function Stocks:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Stocks")
    self.health = 35
    self.maxHealth = 35
    self.tile = tileQuads["empty"]
    self.offsetX = -6
    self.offsetY = -6
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_IDLE], 0.18, nil, ANIM_IDLE)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
end

function Stocks:destroy()
    self.animated = false
    self.animation = nil
    Structure.destroy(self)
end

function Stocks:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.animated = self.animated
    if self.animation then
        data.animation = self.animation:serialize()
    end
    return data
end

function Stocks.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["empty"]
    obj.offsetX = data.offsetX or -6
    obj.offsetY = data.offsetY or -6
    obj.animated = data.animated ~= false
    if data.animation then
        local animId = data.animation.animationIdentifier or ANIM_IDLE
        obj.animation = anim.newAnimation(an[animId], 0.18, nil, animId)
        obj.animation:deserialize(data.animation)
    else
        obj.animation = anim.newAnimation(an[ANIM_IDLE], 0.18, nil, ANIM_IDLE)
    end
    _G.state.map:setWalkable(obj.gx, obj.gy, 1)
    obj:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(obj)
    end
    return obj
end

return Stocks
