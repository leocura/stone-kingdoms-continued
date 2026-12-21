local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local LedgerController = require("objects.Controllers.LedgerController")
local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")

describe("P0-4: VariantRegistry & Virtualized LedgerController", function()
    before_each(function()
        VariantRegistry.reset()
        LedgerController:initialize()
    end)

    after_each(function()
        VariantRegistry.reset()
        LedgerController:initialize()
    end)

    describe("VariantRegistry", function()
        it("registers built-in categories and variants with physical mappings", function()
            local categories = VariantRegistry.getCategories()
            assert.is_true(#categories >= 6)

            local rye = VariantRegistry.getVariant("rye")
            assert.is_not_nil(rye)
            assert.are.equal("grain", rye.category)
            assert.are.equal(RESOURCES.wheat, rye.physicalResource)
            assert.is_true(rye.baseValue > 0)
            assert.is_true(rye.spoilageRate > 0)

            local whiteBread = VariantRegistry.getVariant("white_bread")
            assert.is_not_nil(whiteBread)
            assert.are.equal("bread", whiteBread.category)
            assert.are.equal(FOOD.bread, whiteBread.physicalResource)
            assert.is_true(whiteBread.morale > 0)

            local strongAle = VariantRegistry.getVariant("strong_ale")
            assert.is_not_nil(strongAle)
            assert.are.equal("ale", strongAle.category)
            assert.are.equal(RESOURCES.ale, strongAle.physicalResource)

            assert.is_nil(VariantRegistry.getVariant("nonexistent_variant"))
            assert.is_false(VariantRegistry.hasVariant("nonexistent_variant"))
            assert.are.equal("rye", VariantRegistry.getDefaultVariant("grain"))
        end)

        it("returns defensive copies so callers cannot mutate registry metadata", function()
            local barley = VariantRegistry.getVariant("barley")
            barley.baseValue = 9999
            barley.tint[1] = 0

            local fresh = VariantRegistry.getVariant("barley")
            assert.are.equal(4, fresh.baseValue)
            assert.is_true(fresh.tint[1] > 0)
        end)

        it("lists variants by category in deterministic order", function()
            local grains = VariantRegistry.getVariantsByCategory("grain")
            assert.are.equal(3, #grains)
            assert.are.equal("rye", grains[1].id)
            assert.are.equal("barley", grains[2].id)
            assert.are.equal("fine_wheat", grains[3].id)
            assert.are.equal(0, #VariantRegistry.getVariantsByCategory("unknown_category"))
        end)

        it("validates custom variant registration and supports unregister/reset", function()
            local okBadId, errBadId = VariantRegistry.registerVariant("", { category = "grain" })
            assert.is_false(okBadId)
            assert.are.equal("invalid_variant_id", errBadId)

            local okBadVal, errBadVal = VariantRegistry.registerVariant("spelt", {
                category = "grain",
                baseValue = -5,
            })
            assert.is_false(okBadVal)
            assert.are.equal("invalid_base_value", errBadVal)

            local ok, err = VariantRegistry.registerVariant("spelt", {
                name = "Spelt",
                category = "grain",
                physicalResource = RESOURCES.wheat,
                baseValue = 5,
                nutrition = 1.05,
                morale = 0.2,
                productivity = 0.03,
                spoilageRate = 0.012,
            })
            assert.is_true(ok)
            assert.is_nil(err)
            assert.is_true(VariantRegistry.hasVariant("spelt"))
            assert.are.equal("grain", VariantRegistry.getCategory("spelt"))

            assert.is_true(VariantRegistry.unregisterVariant("spelt"))
            assert.is_false(VariantRegistry.hasVariant("spelt"))
        end)

        it("aggregates weighted modifiers accurately and handles empty input", function()
            local empty = VariantRegistry.aggregateModifiers({})
            assert.are.equal(0, empty.totalQuantity)
            assert.are.equal(0, empty.totalBaseValue)
            assert.are.equal(0, empty.weightedNutrition)
            assert.are.equal(0, empty.weightedMorale)
            assert.are.equal(0, empty.weightedProductivity)
            assert.are.equal(0, empty.weightedSpoilageRate)
            assert.are.equal(0, empty.distinctCount)

            -- 3 rye_bread (val=7, nut=1.0, mor=0.0, prod=0.02, spoil=0.04)
            -- 1 white_bread (val=12, nut=1.3, mor=1.0, prod=0.08, spoil=0.07)
            local agg = VariantRegistry.aggregateModifiers({
                rye_bread = 3,
                white_bread = 1,
                unknown_item = 50,
                barley = 0,
            })
            assert.are.equal(4, agg.totalQuantity)
            assert.are.equal(33, agg.totalBaseValue)
            assert.are.equal(2, agg.distinctCount)
            assert.is_true(math.abs(agg.weightedNutrition - 1.075) < 1e-6)
            assert.is_true(math.abs(agg.weightedMorale - 0.25) < 1e-6)
            assert.is_true(math.abs(agg.weightedProductivity - 0.035) < 1e-6)
            assert.is_true(math.abs(agg.weightedSpoilageRate - 0.0475) < 1e-6)
        end)
    end)

    describe("LedgerController atomic transactions", function()
        it("deposits and withdraws variants while enforcing validation and capacities", function()
            assert.is_true(LedgerController:deposit("rye", 20))
            assert.is_true(LedgerController:deposit("barley", 15))
            assert.are.equal(20, LedgerController:getBalance("rye"))
            assert.are.equal(35, LedgerController:getCategoryTotal("grain"))

            -- Reject invalid variant or non-positive amounts without mutating
            local okUnknown, errUnknown = LedgerController:deposit("mystery", 5)
            assert.is_false(okUnknown)
            assert.are.equal("unknown_variant", errUnknown)

            local okZero, errZero = LedgerController:deposit("rye", 0)
            assert.is_false(okZero)
            assert.are.equal("invalid_amount", errZero)

            local okNeg, errNeg = LedgerController:withdraw("rye", -3)
            assert.is_false(okNeg)
            assert.are.equal("invalid_amount", errNeg)

            -- Enforce category capacity
            assert.is_true(LedgerController:setCategoryCapacity("grain", 40))
            assert.are.equal(5, LedgerController:getRemainingCapacity("grain"))

            local okOver, errOver = LedgerController:deposit("fine_wheat", 6)
            assert.is_false(okOver)
            assert.are.equal("capacity_exceeded", errOver)
            assert.are.equal(0, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(35, LedgerController:getCategoryTotal("grain"))

            -- Insufficient balance rejection leaves balance unchanged
            local okShort, errShort = LedgerController:withdraw("rye", 25)
            assert.is_false(okShort)
            assert.are.equal("insufficient_balance", errShort)
            assert.are.equal(20, LedgerController:getBalance("rye"))

            assert.is_true(LedgerController:withdraw("rye", 20))
            assert.are.equal(0, LedgerController:getBalance("rye"))
        end)

        it("keeps depositBatch and withdrawBatch strictly atomic", function()
            assert.is_true(LedgerController:setCategoryCapacity("grain", 10))
            -- Combined delta = 6 + 5 = 11 > 10: must reject entire batch
            local okDep, errDep = LedgerController:depositBatch({
                { variant = "rye", amount = 6 },
                { variant = "barley", amount = 5 },
            })
            assert.is_false(okDep)
            assert.are.equal("capacity_exceeded", errDep)
            assert.are.equal(0, LedgerController:getBalance("rye"))
            assert.are.equal(0, LedgerController:getBalance("barley"))

            assert.is_true(LedgerController:depositBatch({ rye = 6, barley = 4 }))
            assert.are.equal(10, LedgerController:getCategoryTotal("grain"))

            -- Duplicate entries in array form must sum before balance check (4 + 4 = 8 > 6)
            local okWith, errWith = LedgerController:withdrawBatch({
                { variant = "rye", amount = 4 },
                { variant = "rye", amount = 4 },
            })
            assert.is_false(okWith)
            assert.are.equal("insufficient_balance", errWith)
            assert.are.equal(6, LedgerController:getBalance("rye"))
            assert.are.equal(4, LedgerController:getBalance("barley"))

            assert.is_true(LedgerController:withdrawBatch({ rye = 4, barley = 2 }))
            assert.are.equal(2, LedgerController:getBalance("rye"))
            assert.are.equal(2, LedgerController:getBalance("barley"))
        end)

        it("executes atomic convert() for multi-stage production chains", function()
            assert.is_true(LedgerController:deposit("fine_wheat", 5))
            assert.is_true(LedgerController:setCategoryCapacity("flour", 4))

            -- Output exceeds flour capacity -> must not deduct fine_wheat
            local okCap, errCap = LedgerController:convert(
                { fine_wheat = 3 },
                { fine_flour = 5 }
            )
            assert.is_false(okCap)
            assert.are.equal("capacity_exceeded", errCap)
            assert.are.equal(5, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(0, LedgerController:getBalance("fine_flour"))

            -- Valid conversion: 2 fine_wheat -> 4 fine_flour
            assert.is_true(LedgerController:convert(
                { fine_wheat = 2 },
                { fine_flour = 4 }
            ))
            assert.are.equal(3, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(4, LedgerController:getBalance("fine_flour"))

            -- Insufficient input -> must not add bread
            local okIns, errIns = LedgerController:convert(
                { fine_flour = 6 },
                { white_bread = 6 }
            )
            assert.is_false(okIns)
            assert.are.equal("insufficient_balance", errIns)
            assert.are.equal(4, LedgerController:getBalance("fine_flour"))
            assert.are.equal(0, LedgerController:getBalance("white_bread"))
        end)

        it("consumes categories by strategy and returns aggregated modifiers", function()
            assert.is_true(LedgerController:depositBatch({
                rye_bread = 5,
                white_bread = 3,
            }))

            -- highest_spoilage consumes white_bread (0.07) before rye_bread (0.04)
            local ok, consumed, mods = LedgerController:consumeCategory("bread", 4, "highest_spoilage")
            assert.is_true(ok)
            assert.are.equal(3, consumed.white_bread)
            assert.are.equal(1, consumed.rye_bread)
            assert.are.equal(4, mods.totalQuantity)
            assert.is_true(mods.weightedMorale > 0.7)
            assert.are.equal(4, LedgerController:getBalance("rye_bread"))
            assert.are.equal(0, LedgerController:getBalance("white_bread"))

            -- Requesting more than available fails atomically
            local okShort, errShort = LedgerController:consumeCategory("bread", 10, "lowest_value")
            assert.is_false(okShort)
            assert.are.equal("insufficient_balance", errShort)
            assert.are.equal(4, LedgerController:getBalance("rye_bread"))
        end)

        it("computes live category modifiers from current ledger balances", function()
            assert.is_true(LedgerController:depositBatch({
                small_ale = 2,
                strong_ale = 2,
            }))
            local mods = LedgerController:getCategoryModifiers("ale")
            assert.are.equal(4, mods.totalQuantity)
            assert.are.equal(2, mods.distinctCount)
            assert.is_true(math.abs(mods.weightedMorale - 1.0) < 1e-6)
        end)
    end)

    describe("Save/Load backward compatibility", function()
        it("round-trips balances, capacities, and lifetime counters cleanly", function()
            assert.is_true(LedgerController:setCategoryCapacity("grain", 100))
            assert.is_true(LedgerController:depositBatch({ rye = 25, barley = 10 }))
            assert.is_true(LedgerController:withdraw("rye", 5))

            local saved = LedgerController:serialize()
            LedgerController:clear()
            assert.are.equal(0, LedgerController:getCategoryTotal("grain"))
            assert.is_nil(LedgerController:getCategoryCapacity("grain"))

            LedgerController:deserialize(saved)
            assert.are.equal(20, LedgerController:getBalance("rye"))
            assert.are.equal(10, LedgerController:getBalance("barley"))
            assert.are.equal(100, LedgerController:getCategoryCapacity("grain"))
            assert.are.equal(25, LedgerController.totalDeposited.rye)
            assert.are.equal(5, LedgerController.totalWithdrawn.rye)
        end)

        it("defaults cleanly on legacy saves (nil data) and ignores corrupted entries", function()
            assert.is_true(LedgerController:deposit("oak_timber", 12))
            LedgerController:deserialize(nil)
            assert.are.equal(0, LedgerController:getBalance("oak_timber"))
            assert.are.equal(0, LedgerController:getAllModifiers().totalQuantity)

            LedgerController:deserialize({
                balances = {
                    rye = 8,
                    removed_variant = 99,
                    barley = -4,
                },
                capacities = {
                    grain = 50,
                    bad_cap = -1,
                },
            })
            assert.are.equal(8, LedgerController:getBalance("rye"))
            assert.are.equal(0, LedgerController:getBalance("removed_variant"))
            assert.are.equal(0, LedgerController:getBalance("barley"))
            assert.are.equal(50, LedgerController:getCategoryCapacity("grain"))
            assert.is_nil(LedgerController:getCategoryCapacity("bad_cap"))
        end)
    end)
end)
