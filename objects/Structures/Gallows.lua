local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local ANIM_IDLE = "Idle"

local an = {
    [ANIM_IDLE] = _G.indexQuads("anim_gallows", 20),
}

local GallowsAlias = _G.class("GallowsAlias", Structure)
GallowsAlias.static.IS_ALIAS = true
function GallowsAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "GallowsAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function GallowsAlias:serialize()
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

function GallowsAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Gallows = _G.class("Gallows", Structure)
Gallows.static.WIDTH = 2
Gallows.static.LENGTH = 2
Gallows.static.HEIGHT = 17
Gallows.static.ALIAS_NAME = "GallowsAlias"
Gallows.static.DESTRUCTIBLE = true

function Gallows:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Gallows")
    self.health = 50
    self.maxHealth = 50
    self.tile = tileQuads["empty"]
    self.offsetX = 0
    self.offsetY = -44
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_IDLE], 0.12, nil, ANIM_IDLE)

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    GallowsAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
end

function Gallows:destroy()
    self.animated = false
    self.animation = nil
    Structure.destroy(self)
end

function Gallows:serialize()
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

function Gallows.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["empty"]
    obj.offsetX = data.offsetX or 0
    obj.offsetY = data.offsetY or -44
    obj.animated = data.animated ~= false
    if data.animation then
        local animId = data.animation.animationIdentifier or ANIM_IDLE
        obj.animation = anim.newAnimation(an[animId], 0.12, nil, animId)
        obj.animation:deserialize(data.animation)
    else
        obj.animation = anim.newAnimation(an[ANIM_IDLE], 0.12, nil, ANIM_IDLE)
    end
    for xx = 0, self.WIDTH - 1 do
        for yy = 0, self.LENGTH - 1 do
            _G.state.map:setWalkable(obj.gx + xx, obj.gy + yy, 1)
        end
    end
    obj:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(obj)
    end
    return obj
end

return Gallows
