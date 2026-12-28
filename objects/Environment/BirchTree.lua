local Tree = require("objects.Environment.Tree")
local tileQuads = require("objects.object_quads")
local anim = require("libraries.anim8")
local Object = require("objects.Object")
local envQuads = require("objects.Environment.env_quads")

local qBirch = envQuads.getTreeSpecies("birch", {
    "env_birch_1", "env_birch_2", "env_birch_3", "env_birch_4", "env_birch_1_autumn"
}, "env_birch_dead_1")
local useQuaternius = qBirch ~= nil

local STATIC_TRUNK = "Static Trunk"
local ANIM_DEAD_STATIC = "Dead_Static"
local ANIM_STATIC = "Static"
local ANIM_FALLING = "Falling"
local ANIM_CHOP = "Chop"
local ANIM_MEDIUM_STATIC = "Medium_Static"
local ANIM_MEDIUM_FALLING = "Medium_Falling"
local ANIM_MEDIUM_CHOP = "Medium_Chop"
local ANIM_SMALL_STATIC = "Small_Static"
local ANIM_SMALL_FALLING = "Small_Falling"
local ANIM_SMALL_CHOP = "Small_Chop"
local ANIM_VERY_SMALL_STATIC = "Very_Small_Static"
local ANIM_VERY_SMALL_FALLING = "Very_Small_Falling"
local ANIM_VERY_SMALL_CHOP = "Very_Small_Chop"

local an = {
    [STATIC_TRUNK] = useQuaternius and { qBirch.stump } or { tileQuads["tree_birch_trunk (1)"] },
    [ANIM_DEAD_STATIC] = useQuaternius and { qBirch.dead } or { tileQuads["tree_birch_dead (1)"] },
    [ANIM_STATIC] = useQuaternius and { qBirch.variants[1] } or _G.indexQuads("tree_birch_large", 25, nil, true),
    [ANIM_FALLING] = useQuaternius and qBirch.falling or _G.indexQuads("tree_birch_large_falling", 7),
    [ANIM_CHOP] = useQuaternius and qBirch.chop or _G.indexQuads("tree_birch_large_falling", 10, 7),
    [ANIM_MEDIUM_STATIC] = useQuaternius and { qBirch.variants[2] } or _G.indexQuads("tree_birch_large", 25, nil, true),
    [ANIM_MEDIUM_FALLING] = useQuaternius and qBirch.falling or _G.indexQuads("tree_birch_large_falling", 7),
    [ANIM_MEDIUM_CHOP] = useQuaternius and qBirch.chop or _G.indexQuads("tree_birch_large_falling", 10, 7),
    [ANIM_SMALL_STATIC] = useQuaternius and { qBirch.variants[3] } or _G.indexQuads("tree_birch_small", 25, nil, true),
    [ANIM_SMALL_FALLING] = useQuaternius and qBirch.falling or _G.indexQuads("tree_birch_small_falling", 8),
    [ANIM_SMALL_CHOP] = useQuaternius and qBirch.chop or _G.indexQuads("tree_birch_small_falling", 10, 8),
    [ANIM_VERY_SMALL_STATIC] = useQuaternius and { qBirch.variants[3] } or _G.indexQuads("tree_birch_small", 25, nil, true),
    [ANIM_VERY_SMALL_FALLING] = useQuaternius and qBirch.falling or _G.indexQuads("tree_birch_small_falling", 8),
    [ANIM_VERY_SMALL_CHOP] = useQuaternius and qBirch.chop or _G.indexQuads("tree_birch_small_falling", 10, 8)
}

local BirchTree = _G.class("BirchTree", Tree)
function BirchTree:initialize(gx, gy, type)
    type = type or "Birch tree"
    Tree.initialize(self, gx, gy, type)
    if useQuaternius then
        self.offsetY = 0
        self.baseOffsetX = 0
        self.offsetX = 0
        self.trunkOffsetX = 0
        self.trunkOffsetY = 0
        self.trunkTile = qBirch.stump
        self.pallete = 0
        self.variant = math.random(1, #qBirch.variants)
    else
        self:usePallete(math.random(1, 10))
        self.offsetY = -136
        self.baseOffsetX = -17 - 38
        self.trunkTile = tileQuads["tree_birch_trunk (1)"]
    end
    self.spriteScale = 1
    self.dead = false

    for xx = -1, 1 do
        for yy = -1, 1 do
            _G.terrainSetTileAt(gx + xx, gy + yy, _G.terrainBiome.dirt, _G.terrainBiome.abundantGrass)
        end
    end
    if type == "Birch tree" then
        self.health = 14
        local staticFrames = useQuaternius and { qBirch.variants[self.variant] } or an[ANIM_STATIC]
        self.animation = anim.newAnimation(staticFrames, 0.09, nil, ANIM_STATIC)
        self.chopAnimation = anim.newAnimation(an[ANIM_CHOP], 0.1, nil, ANIM_CHOP)
        self.fallingAnimation = anim.newAnimation(an[ANIM_FALLING], 0.13, self:cutDown(), ANIM_FALLING)
        for xx = -1, 1 do
            for yy = -1, 1 do
                _G.terrainSetTileAt(gx + xx, gy + yy, _G.terrainBiome.scarceGrass)
            end
        end
    elseif type == "Dead birch tree" then
        self.health = 5
        self.animation = anim.newAnimation(an[ANIM_DEAD_STATIC], 0.09, nil, ANIM_DEAD_STATIC)
        self.dead = true
    elseif type == "Medium birch tree" then
        self.health = 12
        self.spriteScale = useQuaternius and 0.86 or 1
        local staticFrames = useQuaternius and { qBirch.variants[self.variant] } or an[ANIM_MEDIUM_STATIC]
        self.animation = anim.newAnimation(staticFrames, 0.09, nil, ANIM_MEDIUM_STATIC)
        self.chopAnimation = anim.newAnimation(an[ANIM_MEDIUM_CHOP], 0.1, nil, ANIM_MEDIUM_CHOP)
        self.fallingAnimation = anim.newAnimation(an[ANIM_MEDIUM_FALLING], 0.13, self:cutDown(), ANIM_MEDIUM_FALLING)
    elseif type == "Small birch tree" then
        self.health = 5
        self.spriteScale = useQuaternius and 0.70 or 1
        local staticFrames = useQuaternius and { qBirch.variants[self.variant] } or an[ANIM_SMALL_STATIC]
        self.animation = anim.newAnimation(staticFrames, 0.09, nil, ANIM_SMALL_STATIC)
        self.chopAnimation = anim.newAnimation(an[ANIM_SMALL_CHOP], 0.1, nil, ANIM_SMALL_CHOP)
        self.fallingAnimation = anim.newAnimation(an[ANIM_SMALL_FALLING], 0.13, self:cutDown(), ANIM_SMALL_FALLING)
    elseif type == "Very small birch tree" then
        self.health = 3
        self.cuttable = false
        self.spriteScale = useQuaternius and 0.54 or 1
        local staticFrames = useQuaternius and { qBirch.variants[self.variant] } or an[ANIM_VERY_SMALL_STATIC]
        self.animation = anim.newAnimation(staticFrames, 0.09, nil, ANIM_VERY_SMALL_STATIC)
        self.chopAnimation = anim.newAnimation(an[ANIM_VERY_SMALL_CHOP], 0.1, nil, ANIM_VERY_SMALL_CHOP)
        self.fallingAnimation = anim.newAnimation(
            an[ANIM_VERY_SMALL_FALLING], 0.13, self:cutDown(), ANIM_VERY_SMALL_FALLING)
    elseif type == "Stump" then
        self.animation = anim.newAnimation(an[STATIC_TRUNK], 0.1, nil, STATIC_TRUNK)
        self.animation:pause()
        self.stump = true
        self.animated = false -- mark for removal from list
        -- _G.state.chunkObjects[self.cx][self.cy][self] = nil
        self.type = "Stump"
        self.tile = self.trunkTile
        self:render()
    else
        error("invalid tree type: " .. tostring(type))
    end
end

function BirchTree:load(data)
    Object.deserialize(self, data)
    Tree.load(self, data)
    if useQuaternius then
        self.offsetY = 0
        self.baseOffsetX = 0
        self.offsetX = 0
        self.trunkOffsetX = 0
        self.trunkOffsetY = 0
        self.pallete = 0
        self.variant = (data.variant and qBirch.variants[data.variant]) and data.variant or 1
        self.spriteScale = data.spriteScale or 1
    end
    local anData = data.animation
    if anData then
        local callback
        if anData.animationIdentifier == ANIM_VERY_SMALL_FALLING or anData.animationIdentifier == ANIM_SMALL_FALLING or
            anData.animationIdentifier == ANIM_MEDIUM_FALLING or anData.animationIdentifier == ANIM_FALLING then
            callback = self:cutDown()
        end
        local frames = an[anData.animationIdentifier]
        if useQuaternius and (anData.animationIdentifier == ANIM_STATIC
            or anData.animationIdentifier == ANIM_MEDIUM_STATIC
            or anData.animationIdentifier == ANIM_SMALL_STATIC
            or anData.animationIdentifier == ANIM_VERY_SMALL_STATIC) then
            frames = { qBirch.variants[self.variant] }
        end
        self.animation = anim.newAnimation(frames, 1, callback, anData.animationIdentifier)
        self.animation:deserialize(anData)
    end
    anData = data.chopAnimation
    if anData then
        self.chopAnimation = anim.newAnimation(an[anData.animationIdentifier], 1, nil, anData.animationIdentifier)
        self.chopAnimation:deserialize(anData)
    end
    anData = data.fallingAnimation
    if anData then
        local callback
        if anData.animationIdentifier == ANIM_VERY_SMALL_FALLING or anData.animationIdentifier == ANIM_SMALL_FALLING or
            anData.animationIdentifier == ANIM_MEDIUM_FALLING or anData.animationIdentifier == ANIM_FALLING then
            callback = self:cutDown()
        end
        self.fallingAnimation = anim.newAnimation(
            an[anData.animationIdentifier], 1, callback, anData.animationIdentifier)
        self.fallingAnimation:deserialize(anData)
    end
    self.trunkTile = useQuaternius and qBirch.stump or tileQuads["tree_birch_trunk (1)"]
    if self.type == "Stump" then
        self.spriteScale = 1
        self.tile = self.trunkTile
        self:render()
    end
end

function BirchTree:serialize()
    local data = {}
    local treeData = Tree.serialize(self)
    for k, v in pairs(treeData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.offsetY = self.offsetY
    data.baseOffsetX = self.baseOffsetX
    data.dead = self.dead
    data.cuttable = self.cuttable
    data.health = self.health
    data.type = self.type
    data.animated = self.animated
    if self.animation then
        data.animation = self.animation:serialize()
    end
    if self.chopAnimation then
        data.chopAnimation = self.chopAnimation:serialize()
    end
    if self.fallingAnimation then
        data.fallingAnimation = self.fallingAnimation:serialize()
    end
    return data
end

function BirchTree.static:deserialize(data)
    local obj = self:allocate()
    data.needNewVertAsap = true
    Object.deserialize(obj, data)
    obj:load(data)
    return obj
end

return BirchTree
