local b = require("busted")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local assert = require("luassert")

local SchemaDeserialize = require("objects.SchemaDeserialize")
local TimeController = require("objects.Controllers.TimeController")
local TaxController = require("objects.Controllers.TaxController")
local PopularityController = require("objects.Controllers.PopularityController")
local RationController = require("objects.Controllers.RationController")
local BuildControllerInstance = require("objects.Controllers.BuildController")

describe("ARC-04 SchemaDeserialize and legacy controller deserialization", function()
    describe("SchemaDeserialize.apply", function()
        it("applies validated fields, clamps/wraps numbers, and ignores unknown keys", function()
            local sentinelMethod = function() return "safe" end
            local target = {
                existing = "keep",
                update = sentinelMethod,
            }
            local schema = {
                count = { type = "integer", min = 0, max = 10, default = 1 },
                ratio = { type = "number", min = -1, max = 1, default = 0 },
                month = { type = "integer", coerceNumber = true, wrapMin = 1, wrapMax = 12, default = 1 },
                flag = { type = "boolean", default = false },
                mode = { type = "string", enum = { a = true, b = true }, default = "a" },
                existing = { type = "string", preserveOnMissing = true, default = "fallback" },
            }

            local ok, count = SchemaDeserialize.apply(target, {
                count = 99.7,
                ratio = 0 / 0,
                month = "15",
                flag = true,
                mode = "evil",
                update = "overwritten",
                injectedKey = 12345,
            }, schema)

            assert.is_true(ok)
            assert.are.equal(6, count)
            assert.are.equal(10, target.count)
            assert.are.equal(0, target.ratio)
            assert.are.equal(3, target.month)
            assert.is_true(target.flag)
            assert.are.equal("a", target.mode)
            assert.are.equal("keep", target.existing)
            assert.are.equal(sentinelMethod, target.update)
            assert.is_nil(target.injectedKey)
        end)

        it("rejects non-table payloads and non-finite numbers", function()
            local target = { x = 5 }
            local ok, reason = SchemaDeserialize.apply(target, "bad", { x = { type = "number", default = 0 } })
            assert.is_false(ok)
            assert.are.equal("invalid_data", reason)

            SchemaDeserialize.apply(target, { x = math.huge }, { x = { type = "number", default = 2 } })
            assert.are.equal(2, target.x)

            SchemaDeserialize.apply(target, { x = -math.huge }, { x = { type = "number", default = 3 } })
            assert.are.equal(3, target.x)
        end)
    end)

    describe("Legacy controllers reject unknown keys and sanitize corrupt payloads", function()
        local savedTimeData
        local savedTaxData
        local savedPopData
        local savedRationData

        before_each(function()
            savedTimeData = TimeController:serialize()
            savedTaxData = TaxController:serialize()
            savedPopData = PopularityController:serialize()
            savedRationData = RationController:serialize()
        end)

        after_each(function()
            TimeController:deserialize(savedTimeData)
            TaxController:deserialize(savedTaxData)
            PopularityController:deserialize(savedPopData)
            RationController:deserialize(savedRationData)
        end)

        it("TimeController ignores injected keys and sanitizes invalid values", function()
            local origUpdate = TimeController.update
            TimeController:deserialize({
                timer = -50,
                month = 0 / 0,
                year = math.huge,
                currentMonth = "HACKED_MONTH",
                activeShock = "nonexistent_shock",
                update = "clobbered",
                __injected = true,
            })
            assert.are.equal(origUpdate, TimeController.update)
            assert.is_nil(TimeController.__injected)
            assert.are.equal(0, TimeController.timer)
            assert.are.equal(1, TimeController.month)
            assert.are.equal(1000, TimeController.year)
            assert.are.equal(TimeController.class.TIME_MONTHS[1], TimeController.currentMonth)
            assert.are.equal("none", TimeController.activeShock)
        end)

        it("TaxController ignores injected keys, clamps taxOption, and handles non-table data", function()
            local origUpdate = TaxController.update
            TaxController:deserialize({
                taxLevel = 999,
                timer = 0 / 0,
                taxText = 123,
                goldFactor = -99,
                moodFactor = 500,
                taxOption = 99,
                autoTax = "yes",
                update = "clobbered",
                __injected = true,
            })
            assert.are.equal(origUpdate, TaxController.update)
            assert.is_nil(TaxController.__injected)
            assert.are.equal(10, TaxController.taxOption)
            assert.are.equal(0, TaxController.timer)
            assert.is_false(TaxController.autoTax)
            assert.is_string(TaxController.taxText)

            TaxController:deserialize(nil)
            assert.are.equal(4, TaxController.taxOption)
        end)

        it("PopularityController ignores injected keys and clamps fearFactor", function()
            local origUpdate = PopularityController.update
            PopularityController:deserialize({
                moodFoodFactor = 0 / 0,
                moodTaxFactor = -100,
                fearFactor = 42,
                update = "clobbered",
                __injected = true,
            })
            assert.are.equal(origUpdate, PopularityController.update)
            assert.is_nil(PopularityController.__injected)
            assert.are.equal(0, PopularityController.moodFoodFactor)
            assert.are.equal(-24, PopularityController.moodTaxFactor)
            assert.are.equal(5, PopularityController.fearFactor)
            assert.are.equal(5, PopularityController.effects.fearFactor)
        end)

        it("RationController ignores injected keys and filters corrupt arrays", function()
            local origUpdate = RationController.update
            RationController:deserialize({
                rationLevel = 1.5,
                timer = -10,
                moodFoodFactor = 4,
                previousConsumedFoods = -3,
                consumedFoodsMood = 0 / 0,
                recentConsumedFoods = { "apples", 42, {}, "bread" },
                recentVariantMorale = math.huge,
                recentVariantProductivity = -5,
                recentVariantEntries = { { morale = 1, productivity = 0 / 0 }, "bad" },
                tiers = { commoners = "ExtraRations", garrison = "InvalidTier", elite = "LargeRations" },
                update = "clobbered",
                __injected = true,
            })
            assert.are.equal(origUpdate, RationController.update)
            assert.is_nil(RationController.__injected)
            assert.are.equal(0, RationController.timer)
            assert.are.equal(0, RationController.previousConsumedFoods)
            assert.are.equal(0, RationController.consumedFoodsMood)
            assert.are.same({ "apples", "bread" }, RationController.recentConsumedFoods)
            assert.are.equal(0, RationController.recentVariantMorale)
            assert.are.equal(-1, RationController.recentVariantProductivity)
            assert.are.equal(1, #RationController.recentVariantEntries)
            assert.are.equal(1, RationController.recentVariantEntries[1].morale)
            assert.are.equal(0, RationController.recentVariantEntries[1].productivity)
            assert.are.equal("ExtraRations", RationController.tiers.commoners)
            assert.are.equal("NormalRations", RationController.tiers.garrison)
            assert.are.equal("LargeRations", RationController.tiers.elite)
        end)

        it("BuildController ignores injected keys and validates types", function()
            local bc = BuildControllerInstance.class:new()
            local origSet = bc.set
            bc:deserialize({
                width = -5,
                height = 3.9,
                active = "true",
                canAfford = false,
                start = false,
                gx = 0 / 0,
                gy = 24,
                building = "Stockpile",
                set = "clobbered",
                __injected = true,
            })
            assert.are.equal(origSet, bc.set)
            assert.is_nil(bc.__injected)
            assert.are.equal(0, bc.width)
            assert.are.equal(3, bc.height)
            assert.is_false(bc.active)
            assert.is_false(bc.canAfford)
            assert.are.equal(0, bc.gx)
            assert.are.equal(24, bc.gy)
            assert.are.equal("Stockpile", bc.building)
        end)
    end)
end)
