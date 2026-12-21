local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local SeasonCalendar = require("objects.Economy.SeasonCalendar")
local PreservationChains = require("objects.Economy.PreservationChains")
local LedgerController = require("objects.Controllers.LedgerController")
local TimeController = require("objects.Controllers.TimeController")

describe("P1-1: Four-Season Calendar, Spoilage & Preservation", function()
    before_each(function()
        VariantRegistry.reset()
        PreservationChains.registerVariants()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        TimeController:initialize()
    end)

    after_each(function()
        VariantRegistry.reset()
        PreservationChains.registerVariants()
        LedgerController:initialize()
        TimeController:initialize()
    end)

    describe("SeasonCalendar", function()
        it("maps all 12 months accurately to the four seasons", function()
            assert.are.equal("Winter", SeasonCalendar.getSeasonForMonth(12))
            assert.are.equal("Winter", SeasonCalendar.getSeasonForMonth(1))
            assert.are.equal("Winter", SeasonCalendar.getSeasonForMonth(2))
            assert.are.equal("Spring", SeasonCalendar.getSeasonForMonth(3))
            assert.are.equal("Spring", SeasonCalendar.getSeasonForMonth(4))
            assert.are.equal("Spring", SeasonCalendar.getSeasonForMonth(5))
            assert.are.equal("Summer", SeasonCalendar.getSeasonForMonth(6))
            assert.are.equal("Summer", SeasonCalendar.getSeasonForMonth(7))
            assert.are.equal("Summer", SeasonCalendar.getSeasonForMonth(8))
            assert.are.equal("Autumn", SeasonCalendar.getSeasonForMonth(9))
            assert.are.equal("Autumn", SeasonCalendar.getSeasonForMonth(10))
            assert.are.equal("Autumn", SeasonCalendar.getSeasonForMonth(11))
        end)

        it("computes seasonal yield and spoilage multipliers with seasonal shocks", function()
            assert.is_true(SeasonCalendar.getYieldMultiplier(10) > SeasonCalendar.getYieldMultiplier(1))
            assert.is_true(SeasonCalendar.getSpoilageMultiplier(7) > SeasonCalendar.getSpoilageMultiplier(1))

            local normalSummerYield = SeasonCalendar.getYieldMultiplier(7, "none")
            local droughtYield = SeasonCalendar.getYieldMultiplier(7, "summer_drought")
            assert.is_true(droughtYield < normalSummerYield)

            local normalSummerSpoil = SeasonCalendar.getSpoilageMultiplier(7, "none")
            local droughtSpoil = SeasonCalendar.getSpoilageMultiplier(7, "summer_drought")
            assert.is_true(droughtSpoil > normalSummerSpoil)

            -- Mismatched shock has no effect on other seasons
            assert.are.equal(
                SeasonCalendar.getYieldMultiplier(4, "none"),
                SeasonCalendar.getYieldMultiplier(4, "summer_drought")
            )
        end)
    end)

    describe("Ledger spoilage & TimeController monthly integration", function()
        it("spoils perishable food faster in summer than in winter and leaves non-perishables untouched", function()
            assert.is_true(LedgerController:depositBatch({
                white_bread = 100,
                ashlar_stone = 50,
            }))

            local winterLosses, winterTotal = LedgerController:applySpoilage(
                1.0,
                SeasonCalendar.getSpoilageMultiplier(1)
            )
            assert.is_true(winterTotal > 0)
            assert.is_nil(winterLosses.ashlar_stone)
            assert.are.equal(50, LedgerController:getBalance("ashlar_stone"))

            LedgerController:initialize()
            assert.is_true(LedgerController:deposit("white_bread", 100))
            local _, summerTotal = LedgerController:applySpoilage(
                1.0,
                SeasonCalendar.getSpoilageMultiplier(7)
            )
            assert.is_true(summerTotal > winterTotal)
            assert.is_true(math.abs(LedgerController.totalSpoiled.white_bread - summerTotal) < 1e-6)
        end)

        it("triggers spoilage and clears mismatched shocks when TimeController advances a month", function()
            TimeController:setMonth(7)
            TimeController:setCurrentMonth(7)
            assert.are.equal("Summer", TimeController:getSeason())

            local okShock, errShock = TimeController:setSeasonalShock("summer_drought")
            assert.is_true(okShock)
            assert.is_nil(errShock)

            local okBad, errBad = TimeController:setSeasonalShock("harsh_winter")
            assert.is_false(okBad)
            assert.are.equal("shock_season_mismatch", errBad)

            assert.is_true(LedgerController:deposit("white_bread", 100))
            local origDt = _G.dt
            _G.dt = TimeController.class.TIME_INTERVAL + 1
            TimeController:update()
            _G.dt = origDt

            assert.are.equal(8, TimeController.month)
            assert.is_true(LedgerController:getBalance("white_bread") < 100)
            assert.are.equal("summer_drought", TimeController.activeShock)

            -- Advance into Autumn (month 9) -> summer_drought clears automatically
            _G.dt = TimeController.class.TIME_INTERVAL + 1
            TimeController:update()
            _G.dt = origDt
            assert.are.equal("Autumn", TimeController:getSeason())
            assert.are.equal("none", TimeController.activeShock)
        end)

        it("round-trips TimeController activeShock and LedgerController totalSpoiled safely", function()
            TimeController:setMonth(10)
            TimeController:setSeasonalShock("bumper_harvest")
            local savedTime = TimeController:serialize()
            TimeController:deserialize(nil)
            assert.are.equal("none", TimeController.activeShock)
            TimeController:deserialize(savedTime)
            assert.are.equal("bumper_harvest", TimeController.activeShock)

            -- Legacy TimeController save without activeShock
            TimeController:deserialize({ month = 4, year = 1002, timer = 5 })
            assert.are.equal(4, TimeController.month)
            assert.are.equal("none", TimeController.activeShock)

            assert.is_true(LedgerController:deposit("white_bread", 50))
            LedgerController:applySpoilage(1.0, 1.0)
            local savedLedger = LedgerController:serialize()
            LedgerController:clear()
            LedgerController:deserialize(savedLedger)
            assert.is_true((LedgerController.totalSpoiled.white_bread or 0) > 0)
        end)
    end)

    describe("PreservationChains", function()
        it("converts grain -> dried_grain, bread -> hardtack, ale -> spiced_ale with lower spoilage", function()
            assert.is_true(LedgerController:depositBatch({
                fine_wheat = 10,
                white_bread = 10,
                strong_ale = 10,
            }))

            assert.is_true(PreservationChains.dryGrain("fine_wheat", 5))
            assert.are.equal(5, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(5, LedgerController:getBalance("dried_grain"))

            assert.is_true(PreservationChains.bakeHardtack("white_bread", 5))
            assert.are.equal(5, LedgerController:getBalance("white_bread"))
            assert.are.equal(5, LedgerController:getBalance("hardtack"))

            assert.is_true(PreservationChains.spiceAle("strong_ale", 5))
            assert.are.equal(5, LedgerController:getBalance("strong_ale"))
            assert.are.equal(5, LedgerController:getBalance("spiced_ale"))

            -- Verify preserved goods spoil significantly slower than fresh goods
            local freshRate = VariantRegistry.getVariant("white_bread").spoilageRate
            local preservedRate = VariantRegistry.getVariant("hardtack").spoilageRate
            assert.is_true(preservedRate < freshRate)

            local losses = LedgerController:applySpoilage(1.0, 1.0)
            assert.is_true(losses.white_bread > losses.hardtack)
            assert.is_true(losses.fine_wheat > losses.dried_grain)
            assert.is_true(losses.strong_ale > losses.spiced_ale)

            -- Reject re-preserving already preserved items
            local okDup, errDup = PreservationChains.bakeHardtack("hardtack", 1)
            assert.is_false(okDup)
            assert.are.equal("invalid_source_variant", errDup)
        end)
    end)
end)
