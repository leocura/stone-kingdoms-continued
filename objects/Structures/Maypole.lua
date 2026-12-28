local anim = require("libraries.anim8")
local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local Maypole = _G.class("Maypole", Structure)

local qMaypoleQuad = envQuads.getQuad("maypole")
local useQuaternius = qMaypoleQuad ~= nil

local ANIM_EMPTY = "Empty"
local ANIM_FULL = "Full"

local an = {
    [ANIM_EMPTY] = _G.indexQuads("anim_maypole_empty", 20),
    [ANIM_FULL] = _G.indexQuads("anim_maypole_full", 32),
}

local MaypoleAlias = _G.class("MaypoleAlias", Structure)
MaypoleAlias.static.IS_ALIAS = true
function MaypoleAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    Structure.initialize(self, gx, gy, "MaypoleAlias")
    self.tile = tile
    self.parent = parent
    self.offsetX = offsetX
    self.offsetY = offsetY
    self:render()
end

local MaypolePillar = _G.class("MaypolePillar", Structure)
function MaypolePillar:initialize(gx, gy, parent)
    Structure.initialize(self, gx, gy, "MaypolePillar")
    self.parent = parent
    if useQuaternius then
        self.tile = qMaypoleQuad
        self.offsetX = 64
        self.offsetY = -16
        self.animated = false
        self:render()
    else
        self.tile = tileQuads["empty"]
        self.offsetX = 32
        self.offsetY = -74
        self.animated = true
        self.animation = anim.newAnimation(an[ANIM_FULL], 0.11, self:animCallback(), ANIM_FULL)
        self:render()
        _G.registerAnimatedEntity(self)
    end
end

function MaypolePillar:animCallback()
end

Maypole.static.WIDTH = 3
Maypole.static.LENGTH = 3
Maypole.static.HEIGHT = 0
Maypole.static.ALIAS_NAME = "MaypoleAlias"
Maypole.static.DESTRUCTIBLE = true
function Maypole:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Maypole")
    local tileKey = "anim_maypole_full (1)"
    self.tile = tileQuads["empty"]
    self.offsetY = -96 + 16
    self.animated = not useQuaternius

    for xx = -2, 4 do
        for yy = -2, 4 do
            _G.terrainSetTileAt(gx + xx, gy + yy, _G.terrainBiome.scarceGrass)
        end
    end

    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, "Structure") then
                MaypoleAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self.pillar = MaypolePillar:new(self.gx, self.gy + self.class.LENGTH + 1, self)

    self:applyBuildingHeightMap(true)
end

function MaypolePillar:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    if self.animation then
        data.animation = self.animation:serialize()
    end
    data.animated = self.animated
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function MaypolePillar.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    if useQuaternius and not data.animation then
        obj.tile = qMaypoleQuad
        obj.offsetX = 64
        obj.offsetY = -16
        obj.animated = false
        obj:render()
        return obj
    end
    local callback
    local anData = data.animation
    if anData.animationIdentifier == ANIM_FULL then
        callback = obj:animCallback()
    end
    obj.animation = _G.anim.newAnimation(an[anData.animationIdentifier], 1, callback, anData.animationIdentifier)
    obj.animation:deserialize(anData)

    return obj
end

function Maypole:destroy()
    Structure.destroy(self)
end

function Maypole:serialize()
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
    return data
end

function Maypole.static:deserialize(data)
    local obj = self:new(data.gx, data.gy)
    Object.deserialize(obj, data)
    return obj
end

return Maypole
