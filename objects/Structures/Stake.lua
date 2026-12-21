local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local ANIM_IDLE = "Idle"

local an = {
    [ANIM_IDLE] = _G.indexQuads("anim_stake", 20),
}

local Stake = _G.class("Stake", Structure)
Stake.static.WIDTH = 1
Stake.static.LENGTH = 1
Stake.static.HEIGHT = 18
Stake.static.DESTRUCTIBLE = true

function Stake:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Stake")
    self.health = 40
    self.maxHealth = 40
    self.tile = tileQuads["empty"]
    self.offsetX = -12
    self.offsetY = -56
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_IDLE], 0.12, nil, ANIM_IDLE)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
end

function Stake:destroy()
    self.animated = false
    self.animation = nil
    Structure.destroy(self)
end

function Stake:serialize()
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

function Stake.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["empty"]
    obj.offsetX = data.offsetX or -12
    obj.offsetY = data.offsetY or -56
    obj.animated = data.animated ~= false
    if data.animation then
        local animId = data.animation.animationIdentifier or ANIM_IDLE
        obj.animation = anim.newAnimation(an[animId], 0.12, nil, animId)
        obj.animation:deserialize(data.animation)
    else
        obj.animation = anim.newAnimation(an[ANIM_IDLE], 0.12, nil, ANIM_IDLE)
    end
    _G.state.map:setWalkable(obj.gx, obj.gy, 1)
    obj:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(obj)
    end
    return obj
end

return Stake
