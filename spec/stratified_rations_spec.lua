local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local RationController = require("objects.Controllers.RationController")
local PopularityController = require("objects.Controllers.PopularityController")
local LedgerController = require("objects.Controllers.LedgerController")
local AleController = require("objects.Controllers.AleController")

describe("P1-2: Stratified Food Access & Politics (+ Stage 2 review fixes)", function()
    before_each(function()
        RationController:initialize()
        PopularityController:initialize()
        LedgerController:initialize()
        AleController:initialize()
        _G.LedgerController = LedgerController
        _G.AleController = AleController
        _G.PopularityController = PopularityController
    end)

    after_each(function()
        RationController:initialize()
        PopularityController:initialize()
        LedgerController:initialize()
        AleController:initialize()
    end)

    describe("Stratified ration tiers (commoners / garrison / elite)", function()
        it("defaults all tiers to NormalRations and validates tier/level inputs", function()
            local tiers = RationController:getAllTiers()
            assert.are.equal("NormalRations", tiers.commoners)
            assert.are.equal("NormalRations", tiers.garrison)
            assert.are.equal("NormalRations", tiers.elite)

            local okTier, errTier = RationController:setTierRationLevel("nobles", "LargeRations")
            assert.is_false(okTier)
            assert.are.equal("invalid_tier", errTier)

            local okLevel, errLevel = RationController:setTierRationLevel("garrison", "RoyalFeast")
            assert.is_false(okLevel)
            assert.are.equal("invalid_level", errLevel)
        end)

        it("keeps commoners tier synchronized with legacy setRationLevel()", function()
            RationController:setRationLevel("ExtraRations")
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("commoners"))

            assert.is_true(RationController:setTierRationLevel("commoners", "SmallRations"))
            assert.are.equal(
                RationController.class.RATION_LEVELS.SmallRations,
                RationController:getRationLevel()
            )
        end)

        it("propagates garrison morale to combat strength and elite politics to mood", function()
            local baseCombat = PopularityController:getCombatStrengthMultiplier()
            local baseMood = RationController:getMoodLevel()
            local baseProd = PopularityController:getProductivityMultiplier()

            assert.is_true(RationController:setTierRationLevel("garrison", "LargeRations"))
            assert.is_true(RationController:getGarrisonMoraleMultiplier() > 1.0)
            assert.is_true(PopularityController:getCombatStrengthMultiplier() > baseCombat)

            assert.is_true(RationController:setTierRationLevel("garrison", "NoRations"))
            assert.is_true(RationController:getGarrisonMoraleMultiplier() < 1.0)
            assert.is_true(PopularityController:getCombatStrengthMultiplier() < baseCombat)

            assert.is_true(RationController:setTierRationLevel("elite", "LargeRations"))
            assert.are.equal(2, RationController:getElitePoliticalBonus())
            assert.are.equal(baseMood + 2, RationController:getMoodLevel())
            assert.is_true(PopularityController:getProductivityMultiplier() > baseProd)

            assert.is_true(RationController:setTierRationLevel("elite", "NoRations"))
            assert.are.equal(-2, RationController:getElitePoliticalBonus())
            assert.are.equal(baseMood - 2, RationController:getMoodLevel())
        end)

        it("round-trips tiers cleanly and defaults safely on legacy saves", function()
            assert.is_true(RationController:setTierRationLevel("commoners", "ExtraRations"))
            assert.is_true(RationController:setTierRationLevel("garrison", "LargeRations"))
            assert.is_true(RationController:setTierRationLevel("elite", "SmallRations"))

            local saved = RationController:serialize()
            RationController:initialize()
            assert.are.equal("NormalRations", RationController:getTierRationLevel("garrison"))

            RationController:deserialize(saved)
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("commoners"))
            assert.are.equal("LargeRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("SmallRations", RationController:getTierRationLevel("elite"))

            -- Legacy flat save without tiers or valid recentVariantEntries
            RationController:deserialize({
                rationLevel = RationController.class.RATION_LEVELS.SmallRations,
                recentVariantEntries = { "bad_entry", { morale = 1.0, productivity = 0.05 } },
            })
            assert.are.equal("SmallRations", RationController:getTierRationLevel("commoners"))
            assert.are.equal("NormalRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("NormalRations", RationController:getTierRationLevel("elite"))
            assert.are.equal(1, #RationController.recentVariantEntries)
        end)
    end)

    describe("Stage 2 review hardening regressions", function()
        it("rejects overflow in depositBatch and convert atomically", function()
            assert.is_true(LedgerController:deposit("rye", 1e308))
            local okDep, errDep = LedgerController:depositBatch({ rye = 1e308 })
            assert.is_false(okDep)
            assert.are.equal("amount_overflow", errDep)

            assert.is_true(LedgerController:deposit("fine_flour", 1))
            assert.is_true(LedgerController:deposit("white_bread", 1e308))
            local okConv, errConv = LedgerController:convert(
                { fine_flour = 1 },
                { white_bread = 1e308 }
            )
            assert.is_false(okConv)
            assert.are.equal("amount_overflow", errConv)
            assert.are.equal(1, LedgerController:getBalance("fine_flour"))
        end)

        it("safely ignores registered inns missing partyObj in AleController", function()
            AleController:registerInn({ partyObj = nil })
            AleController:registerInn({ partyObj = { animated = true } })
            assert.are.equal(1, AleController:getActiveInnCount())
        end)
    end)
end)
