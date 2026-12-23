local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

local ANIMATION_MODULES = {
    "objects.Animations.Archer",
    "objects.Animations.Ballista",
    "objects.Animations.BatteringRam",
    "objects.Animations.Catapult",
    "objects.Animations.Crossbowman",
    "objects.Animations.Digger",
    "objects.Animations.Engineer",
    "objects.Animations.Knight",
    "objects.Animations.Ladderman",
    "objects.Animations.Lord",
    "objects.Animations.Maceman",
    "objects.Animations.Mangonel",
    "objects.Animations.Monk",
    "objects.Animations.Peasant",
    "objects.Animations.Pikeman",
    "objects.Animations.PortableShield",
    "objects.Animations.SiegeTower",
    "objects.Animations.Spearman",
    "objects.Animations.Swordsman",
    "objects.Animations.Trebuchet",
}

local SOLDIER_CLASSES = {
    "objects.Units.Archer",
    "objects.Units.Ballista",
    "objects.Units.BatteringRam",
    "objects.Units.Catapult",
    "objects.Units.Crossbowman",
    "objects.Units.Digger",
    "objects.Units.Engineer",
    "objects.Units.Knight",
    "objects.Units.Ladderman",
    "objects.Units.Maceman",
    "objects.Units.Mangonel",
    "objects.Units.Monk",
    "objects.Units.Pikeman",
    "objects.Units.PortableShield",
    "objects.Units.SiegeTower",
    "objects.Units.Spearman",
    "objects.Units.Swordsman",
    "objects.Units.Trebuchet",
}

local COMPASS_8 = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }

describe("animation and quad integrity", function()
    it("loads every unit animation table with zero nil quad frames", function()
        for _, modName in ipairs(ANIMATION_MODULES) do
            local animTable = require(modName)
            assert.is_table(animTable, modName .. " must return a table")
            local keyCount = 0
            for animKey, frames in pairs(animTable) do
                keyCount = keyCount + 1
                assert.is_table(frames, modName .. "." .. animKey .. " must be a frame array")
                assert.is_true(#frames > 0, modName .. "." .. animKey .. " must have at least 1 frame")
                for i, quad in ipairs(frames) do
                    assert.is_not_nil(quad, modName .. "." .. animKey .. "[" .. i .. "] must not be nil")
                end
            end
            assert.is_true(keyCount > 0, modName .. " must define at least one animation")
        end
    end)

    it("provides valid animation keys for every soldier unit static descriptor", function()
        for _, unitMod in ipairs(SOLDIER_CLASSES) do
            local cls = require(unitMod)
            local anims = cls.static.ANIMATIONS
            assert.is_table(anims, unitMod .. " missing ANIMATIONS")
            if cls.static.WALK_ANIM then
                for _, d in ipairs(COMPASS_8) do
                    assert.is_table(anims[cls.static.WALK_ANIM .. "_" .. d], unitMod .. " missing WALK_ANIM " .. d)
                end
            end
            if cls.static.IDLE_ANIM then
                for _, d in ipairs(COMPASS_8) do
                    assert.is_table(anims[cls.static.IDLE_ANIM .. "_" .. d], unitMod .. " missing IDLE_ANIM " .. d)
                end
            end
            if cls.static.ATTACK_ANIMS then
                for _, atk in ipairs(cls.static.ATTACK_ANIMS) do
                    for _, d in ipairs(COMPASS_8) do
                        assert.is_table(anims[atk .. "_" .. d], unitMod .. " missing ATTACK_ANIM " .. atk .. "_" .. d)
                    end
                end
            end
            if cls.static.DIE_ANIM then
                assert.is_table(anims[cls.static.DIE_ANIM], unitMod .. " missing DIE_ANIM")
            end
        end
    end)

    it("loads BirchTree, DairyFarmer, Pitcher, Blacksmith, Tanner, and TannerWorkshop without broken refs", function()
        assert.is_not_nil(require("objects.Environment.BirchTree"))
        assert.is_not_nil(require("objects.Units.DairyFarmer"))
        assert.is_not_nil(require("objects.Units.Pitcher"))
        assert.is_not_nil(require("objects.Structures.Blacksmith"))
        assert.is_not_nil(require("objects.Units.Tanner"))
        assert.is_not_nil(require("objects.Structures.TannerWorkshop"))
        assert.is_not_nil(_G.fx["bs_pour3"])
        assert.is_not_nil(_G.fx["tan_cut4"])
        assert.is_not_nil(_G.fx["tan_dnbrush1"])
    end)

    it("loads Phase 8 wildlife and ambient civilian animations with zero nil frames", function()
        local classes = {
            "objects.Units.Wolf",
            "objects.Units.Dog",
            "objects.Units.TownBoy",
            "objects.Units.TownGirl",
            "objects.Units.TownLady",
            "objects.Units.TownMother",
            "objects.Units.TownTrader",
            "objects.Units.TownMan",
        }
        for _, modName in ipairs(classes) do
            local cls = require(modName)
            assert.is_table(cls.static.ANIMATIONS, modName .. " missing ANIMATIONS")
            local count = 0
            for key, frames in pairs(cls.static.ANIMATIONS) do
                count = count + 1
                assert.is_table(frames, modName .. "." .. key .. " must be array")
                assert.is_true(#frames > 0, modName .. "." .. key .. " must have frames")
                for i, quad in ipairs(frames) do
                    assert.is_not_nil(quad, modName .. "." .. key .. "[" .. i .. "] must not be nil")
                end
            end
            assert.is_true(count > 0, modName .. " must have animations")
        end
        local Seagull = require("objects.Units.Seagull")
        local Crow = require("objects.Units.Crow")
        for i = 1, 16 do
            assert.is_true(#Seagull.static.FLY_ANIMS[i] == 8)
            assert.is_not_nil(Seagull.static.SHADOW_QUADS[i])
            assert.is_true(#Crow.static.FLY_ANIMS[i] == 12)
        end
        assert.is_true(#Crow.static.IDLE_ANIM == 16)
    end)

    it("V-05: indexQuads reverse=true builds palindrome 1..6, 5..1 with zero nil entries", function()
        local tileQuads = require("objects.object_quads")
        local frames = _G.indexQuads("body_peasant_bow_n", 6, nil, true)
        assert.are.equal(11, #frames)
        local expected = { 1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1 }
        for i, frameNum in ipairs(expected) do
            assert.is_not_nil(frames[i], "Frame " .. tostring(i) .. " must not be nil")
            assert.are.equal(tileQuads["body_peasant_bow_n (" .. tostring(frameNum) .. ")"], frames[i])
        end
    end)
end)
