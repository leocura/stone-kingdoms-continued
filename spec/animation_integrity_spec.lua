local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

local ANIMATION_MODULES = {
    "objects.Animations.Archer",
    "objects.Animations.Crossbowman",
    "objects.Animations.Digger",
    "objects.Animations.Engineer",
    "objects.Animations.Knight",
    "objects.Animations.Ladderman",
    "objects.Animations.Lord",
    "objects.Animations.Maceman",
    "objects.Animations.Monk",
    "objects.Animations.Peasant",
    "objects.Animations.Pikeman",
    "objects.Animations.Spearman",
    "objects.Animations.Swordsman",
}

local SOLDIER_CLASSES = {
    "objects.Units.Archer",
    "objects.Units.Crossbowman",
    "objects.Units.Digger",
    "objects.Units.Engineer",
    "objects.Units.Knight",
    "objects.Units.Ladderman",
    "objects.Units.Maceman",
    "objects.Units.Monk",
    "objects.Units.Pikeman",
    "objects.Units.Spearman",
    "objects.Units.Swordsman",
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

    it("loads BirchTree, DairyFarmer, Pitcher, and Blacksmith without broken refs", function()
        assert.is_not_nil(require("objects.Environment.BirchTree"))
        assert.is_not_nil(require("objects.Units.DairyFarmer"))
        assert.is_not_nil(require("objects.Units.Pitcher"))
        assert.is_not_nil(require("objects.Structures.Blacksmith"))
        assert.is_not_nil(_G.fx["bs_pour3"])
    end)
end)
