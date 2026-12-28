local Tree = require("objects.Environment.Tree")
local tileQuads = require("objects.object_quads")
local anim = require("libraries.anim8")
local envQuads = require("objects.Environment.env_quads")
local indexQuads = _G.indexQuads

local qOak = envQuads.getTreeSpecies("oak", {
    "env_oak_1", "env_oak_2", "env_oak_3", "env_oak_4", "env_oak_5",
    "env_oak_1_autumn", "env_oak_2_autumn", "env_oak_3_spring"
}, "env_dead_3")
local useQuaternius = qOak ~= nil

local frDeadStatic = useQuaternius and { qOak.dead } or { tileQuads["tree_oak_dead (1)"] }

local frStatic = useQuaternius and { qOak.variants[1] } or indexQuads("tree_oak_large", 25, nil, true)
local frFalling = useQuaternius and qOak.falling or indexQuads("tree_oak_large_falling", 7)
local frChop = useQuaternius and qOak.chop or indexQuads("tree_oak_large_falling", 17, 7)

local frMediumStatic = useQuaternius and { qOak.variants[2] } or indexQuads("tree_oak_medium", 25, nil, true)
local frMediumFalling = useQuaternius and qOak.falling or indexQuads("tree_oak_medium_falling", 8)
local frMediumChop = useQuaternius and qOak.chop or indexQuads("tree_oak_medium_falling", 12, 8)

local frSmallStatic = useQuaternius and { qOak.variants[3] } or indexQuads("tree_oak_small", 25, nil, true)
local frSmallFalling = useQuaternius and qOak.falling or indexQuads("tree_oak_small_falling", 8)
local frSmallChop = useQuaternius and qOak.chop or indexQuads("tree_oak_small_falling", 10, 8)

local frVerySmallStatic = useQuaternius and { qOak.variants[3] } or indexQuads("tree_oak_very_small", 25, nil, true)
local frVerySmallFalling = useQuaternius and qOak.falling or indexQuads("tree_oak_very_small_falling", 5)
local frVerySmallChop = useQuaternius and qOak.chop or indexQuads("tree_oak_very_small_falling", 7, 6)

local OakTree = _G.class('OakTree', Tree)
function OakTree:initialize(gx, gy, type)
    type = type or "Oak tree"
    Tree.initialize(self, gx, gy, type)
    if useQuaternius then
        self.offsetY = 0
        self.baseOffsetX = 0
        self.offsetX = 0
        self.trunkTile = qOak.stump
        self.trunkOffsetY = 0
        self.trunkOffsetX = 0
        self.pallete = 0
        self.variant = math.random(1, #qOak.variants)
    else
        self.offsetY = -144
        self.baseOffsetX = -73
        self.offsetX = self.baseOffsetX
        self.trunkTile = tileQuads["tree_oak_trunk (1)"]
        self.trunkOffsetY = -166 + 10
        self.trunkOffsetX = -41 - 20
        self:usePallete(math.random(1, 10))
    end
    self.spriteScale = 1

    if type == "Oak tree" then
        self.health = 10
        self.animation = anim.newAnimation(useQuaternius and { qOak.variants[self.variant] } or frStatic, 0.1)
        self.chopAnimation = anim.newAnimation(frChop, 0.1)
        self.fallingAnimation = anim.newAnimation(frFalling, 0.13, self:cutDown())
        for xx = -1, 1 do
            for yy = -1, 1 do
                _G.terrainSetTileAt(gx + xx, gy + yy, _G.terrainBiome.dirt)
            end
        end
    elseif type == "Dead oak tree" then
        self.health = 4
        self.animation = anim.newAnimation(frDeadStatic, 0.1)
        self.dead = true
    elseif type == "Medium oak tree" then
        self.health = 6
        self.spriteScale = useQuaternius and 0.86 or 1
        self.animation = anim.newAnimation(useQuaternius and { qOak.variants[self.variant] } or frMediumStatic, 0.1)
        self.chopAnimation = anim.newAnimation(frMediumChop, 0.1)
        self.fallingAnimation = anim.newAnimation(frMediumFalling, 0.13, self:cutDown())
        for xx = -1, 1 do
            for yy = -1, 1 do
                _G.terrainSetTileAt(gx + xx, gy + yy, _G.terrainBiome.dirt)
            end
        end
    elseif type == "Small oak tree" then
        self.health = 3
        self.spriteScale = useQuaternius and 0.70 or 1
        self.animation = anim.newAnimation(useQuaternius and { qOak.variants[self.variant] } or frSmallStatic, 0.1)
        self.chopAnimation = anim.newAnimation(frSmallChop, 0.1)
        self.fallingAnimation = anim.newAnimation(frSmallFalling, 0.13, self:cutDown())
    elseif type == "Very small oak tree" then
        self.health = 2
        self.cuttable = true
        self.spriteScale = useQuaternius and 0.54 or 1
        self.animation = anim.newAnimation(useQuaternius and { qOak.variants[self.variant] } or frVerySmallStatic, 0.1)
        self.chopAnimation = anim.newAnimation(frVerySmallChop, 0.1)
        self.fallingAnimation = anim.newAnimation(frVerySmallFalling, 0.13, self:cutDown())
    end
end

return OakTree
