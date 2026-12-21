local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local ANIM_IDLE = "Idle"

local an = {
    [ANIM_IDLE] = _G.indexQuads("chopping_block_anim", 21),
}

local ChoppingBlock = _G.class("ChoppingBlock", Structure)
ChoppingBlock.static.WIDTH = 1
ChoppingBlock.static.LENGTH = 1
ChoppingBlock.static.HEIGHT = 14
ChoppingBlock.static.DESTRUCTIBLE = true

function ChoppingBlock:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "ChoppingBlock")
    self.health = 40
    self.maxHealth = 40
    self.tile = tileQuads["empty"]
    self.offsetX = -14
    self.offsetY = -44
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_IDLE], 0.14, nil, ANIM_IDLE)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
end

function ChoppingBlock:destroy()
    self.animated = false
    self.animation = nil
    Structure.destroy(self)
end

function ChoppingBlock:serialize()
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

function ChoppingBlock.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["empty"]
    obj.offsetX = data.offsetX or -14
    obj.offsetY = data.offsetY or -44
    obj.animated = data.animated ~= false
    if data.animation then
        local animId = data.animation.animationIdentifier or ANIM_IDLE
        obj.animation = anim.newAnimation(an[animId], 0.14, nil, animId)
        obj.animation:deserialize(data.animation)
    else
        obj.animation = anim.newAnimation(an[ANIM_IDLE], 0.14, nil, ANIM_IDLE)
    end
    _G.state.map:setWalkable(obj.gx, obj.gy, 1)
    obj:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(obj)
    end
    return obj
end

return ChoppingBlock
