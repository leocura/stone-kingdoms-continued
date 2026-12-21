local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local ProductionChains = require("objects.Economy.ProductionChains")
local LedgerController = require("objects.Controllers.LedgerController")
local RationController = require("objects.Controllers.RationController")
local AleController = require("objects.Controllers.AleController")
local PopularityController = require("objects.Controllers.PopularityController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
local FOOD = require("objects.Enums.Food")

describe("P0-5: First Vertical Slice (grain-to-bread & barley-to-ale)", function()
    before_each(function()
        VariantRegistry.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        RationController:initialize()
        AleController:initialize()
        _G.AleController = AleController
        PopularityController:initialize()
        _G.PopularityController = PopularityController
        LedgerOverlay.setVisible(false)
    end)

    after_each(function()
        VariantRegistry.reset()
        LedgerController:initialize()
        RationController:initialize()
        AleController:initialize()
        PopularityController:initialize()
        LedgerOverlay.setVisible(false)
    end)

    describe("LedgerController review hardening", function()
        it("rejects mixed array/map tables, unknown strategies, and overflow amounts", function()
            local okMixed, errMixed = LedgerController:depositBatch({
                { variant = "rye", amount = 2 },
                barley = 3,
            })
            assert.is_false(okMixed)
            assert.are.equal("mixed_entries", errMixed)
            assert.are.equal(0, LedgerController:getCategoryTotal("grain"))

            assert.is_true(LedgerController:deposit("rye_bread", 2))
            local okStrat, errStrat = LedgerController:consumeCategory("bread", 1, "not_a_strategy")
            assert.is_false(okStrat)
            assert.are.equal("invalid_strategy", errStrat)
            assert.are.equal(2, LedgerController:getBalance("rye_bread"))

            assert.is_true(LedgerController:deposit("rye", 1e308))
            local okOverflow, errOverflow = LedgerController:deposit("rye", 1e308)
            assert.is_false(okOverflow)
            assert.are.equal("amount_overflow", errOverflow)
        end)
    end)

    describe("grain-to-bread end-to-end vertical slice", function()
        it("harvests fine_wheat, mills fine_flour, bakes white_bread, and applies modifiers", function()
            -- 1. Harvest fine_wheat
            assert.is_true(ProductionChains.recordHarvest("fine_wheat", 3))
            assert.are.equal(3, LedgerController:getBalance("fine_wheat"))

            -- 2. Mill 1 fine_wheat -> 1 fine_flour
            local millOk, srcGrain, outFlour = ProductionChains.millGrain(nil, 1)
            assert.is_true(millOk)
            assert.are.equal("fine_wheat", srcGrain)
            assert.are.equal("fine_flour", outFlour)
            assert.are.equal(2, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(1, LedgerController:getBalance("fine_flour"))

            -- 3. Bake 1 fine_flour -> 4 white_bread
            local bakeOk, srcFlour, outBread, loaves = ProductionChains.bakeBread(nil, 1, false)
            assert.is_true(bakeOk)
            assert.are.equal("fine_flour", srcFlour)
            assert.are.equal("white_bread", outBread)
            assert.are.equal(4, loaves)
            assert.are.equal(0, LedgerController:getBalance("fine_flour"))
            assert.are.equal(4, LedgerController:getBalance("white_bread"))

            -- 4. Consume bread via RationController & verify mood + productivity modifiers
            local baseMood = RationController:getMoodLevel()
            local baseProd = PopularityController:getProductivityMultiplier()

            local consumed, mods = RationController:recordConsumedFoodVariant(FOOD.bread, 1)
            assert.is_not_nil(consumed)
            assert.are.equal(1, consumed.white_bread)
            assert.is_true(mods.weightedMorale > 0.9)
            assert.are.equal(3, LedgerController:getBalance("white_bread"))

            assert.are.equal(1, RationController:getVariantMoodBonus())
            assert.are.equal(baseMood + 1, RationController:getMoodLevel())
            assert.is_true(math.abs(RationController:getVariantProductivityBonus() - 0.08) < 1e-6)
            assert.is_true(PopularityController:getProductivityMultiplier() > baseProd)
            assert.is_true(math.abs(PopularityController:getProductivityMultiplier() - (baseProd + 0.08)) < 1e-6)

            -- 5. NoRations clears variant bonuses
            RationController:setRationLevel("NoRations")
            assert.are.equal(0, RationController:getVariantMoodBonus())
            assert.are.equal(0, RationController:getVariantProductivityBonus())
        end)
    end)

    describe("barley-to-ale end-to-end vertical slice", function()
        it("harvests barley -> brews strong_ale -> serves at active inn -> boosts ale mood & productivity", function()
            -- 1. Harvest barley
            assert.is_true(ProductionChains.recordHarvest("barley", 2))
            assert.are.equal(2, LedgerController:getBalance("barley"))

            -- 2. Brew 1 barley -> 1 strong_ale
            local brewOk, outAle, usedBarley = ProductionChains.brewAle(1, true)
            assert.is_true(brewOk)
            assert.are.equal("strong_ale", outAle)
            assert.is_true(usedBarley)
            assert.are.equal(1, LedgerController:getBalance("barley"))
            assert.are.equal(1, LedgerController:getBalance("strong_ale"))

            -- 3. Serve ale at an active Inn
            local fakeInn = { partyObj = { animated = true } }
            AleController:registerInn(fakeInn)
            local origPop = _G.state.population
            _G.state.population = 20

            local _, baseAleBonus = AleController:getAleCoverageStats()
            local baseProd = PopularityController:getProductivityMultiplier()

            local serveOk, consumed, mods = ProductionChains.serveAle(1)
            assert.is_true(serveOk)
            assert.are.equal(1, consumed.strong_ale)
            AleController:recordServedAleModifiers(mods)

            -- strong_ale has morale=1.5 (rounds to +2) and productivity=0.06
            assert.are.equal(2, AleController:getVariantMoodBonus())
            local _, boostedAleBonus = AleController:getAleCoverageStats()
            assert.are.equal(baseAleBonus + 2, boostedAleBonus)
            assert.is_true(math.abs(PopularityController:getProductivityMultiplier() - (baseProd + 0.06)) < 1e-6)

            -- Inactive inn yields zero variant bonuses
            fakeInn.partyObj.animated = false
            assert.are.equal(0, AleController:getVariantMoodBonus())
            assert.are.equal(0, AleController:getVariantProductivityBonus())

            _G.state.population = origPop
        end)

        it("falls back to small_ale on hops-only brew unless requireBarley is set", function()
            local okStrict, errStrict = ProductionChains.brewAle(1, true)
            assert.is_false(okStrict)
            assert.are.equal("insufficient_balance", errStrict)

            local okFallback, outAle, usedBarley = ProductionChains.brewAle(1, false)
            assert.is_true(okFallback)
            assert.are.equal("small_ale", outAle)
            assert.is_false(usedBarley)
            assert.are.equal(1, LedgerController:getBalance("small_ale"))
        end)
    end)

    describe("LedgerOverlay UI snapshot & save/load round-trips", function()
        it("builds a complete tinted UI snapshot and toggles visibility", function()
            assert.is_true(ProductionChains.recordHarvest("rye", 5))
            assert.is_true(ProductionChains.recordHarvest("barley", 3))
            assert.is_false(LedgerOverlay.isVisible())
            assert.is_true(LedgerOverlay.toggle())
            assert.is_true(LedgerOverlay.isVisible())

            local rows = LedgerOverlay.buildSnapshot(LedgerController)
            assert.is_true(#rows >= 9)
            local foundRye, foundBarley = nil, nil
            for _, row in ipairs(rows) do
                assert.is_string(row.iconPath)
                assert.is_table(row.tint)
                if row.id == "rye" then foundRye = row end
                if row.id == "barley" then foundBarley = row end
            end
            assert.is_not_nil(foundRye)
            assert.are.equal(5, foundRye.quantity)
            assert.is_not_nil(foundBarley)
            assert.are.equal(3, foundBarley.quantity)
        end)

        it("round-trips RationController and AleController variant state and handles nil legacy saves", function()
            assert.is_true(LedgerController:deposit("white_bread", 2))
            RationController:recordConsumedFoodVariant(FOOD.bread, 1)
            local savedRation = RationController:serialize()
            RationController:initialize()
            assert.are.equal(0, RationController:getVariantMoodBonus())
            RationController:deserialize(savedRation)
            assert.are.equal(1, RationController:getVariantMoodBonus())

            -- Legacy RationController save without variant fields
            RationController:deserialize({ rationLevel = 1, previousConsumedFoods = 1, consumedFoodsMood = 0 })
            assert.are.equal(0, RationController:getVariantMoodBonus())
            assert.are.equal(0, RationController:getVariantProductivityBonus())

            -- AleController save/load & legacy nil
            local fakeInn = { partyObj = { animated = true } }
            AleController:registerInn(fakeInn)
            AleController:recordServedAleModifiers({ weightedMorale = 1.5, weightedProductivity = 0.06 })
            local savedAle = AleController:serialize()
            AleController:deserialize(nil)
            assert.are.equal(0, AleController:getVariantMoodBonus())
            AleController:deserialize(savedAle)
            assert.are.equal(2, AleController:getVariantMoodBonus())
        end)
    end)
end)
