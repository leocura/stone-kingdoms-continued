local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local ANIM_IDLE = "Idle"

local an = {
    [ANIM_IDLE] = _G.indexQuads("anim_dungeon", 13),
}

local DungeonAlias = _G.class("DungeonAlias", Structure)
DungeonAlias.static.IS_ALIAS = true
function DungeonAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "DungeonAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function DungeonAlias:serialize()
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

function DungeonAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.tile = tileQuads["empty"]
    obj:render()
    return obj
end

local Dungeon = _G.class("Dungeon", Structure)
Dungeon.static.WIDTH = 2
Dungeon.static.LENGTH = 2
Dungeon.static.HEIGHT = 18
Dungeon.static.ALIAS_NAME = "DungeonAlias"
Dungeon.static.DESTRUCTIBLE = true

function Dungeon:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Dungeon")
    self.health = 100
    self.maxHealth = 100
    self.tile = tileQuads["empty"]
    self.offsetX = -8
    self.offsetY = -44
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_IDLE], 0.14, nil, ANIM_IDLE)

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            _G.state.map:setWalkable(self.gx + xx, self.gy + yy, 1)
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                    DungeonAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    self:applyBuildingHeightMap(true)
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
end

function Dungeon:destroy()
    self.animated = false
    self.animation = nil
    Structure.destroy(self)
end

function Dungeon:serialize()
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

function Dungeon.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.tile = tileQuads["empty"]
    obj.offsetX = data.offsetX or -8
    obj.offsetY = data.offsetY or -44
    obj.animated = data.animated ~= false
    if data.animation then
        local animId = data.animation.animationIdentifier or ANIM_IDLE
        obj.animation = anim.newAnimation(an[animId], 0.14, nil, animId)
        obj.animation:deserialize(data.animation)
    else
        obj.animation = anim.newAnimation(an[ANIM_IDLE], 0.14, nil, ANIM_IDLE)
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

return Dungeon
