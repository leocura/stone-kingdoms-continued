local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

describe("WS-1: Single-source LedgerController economy & workshop chains", function()
    describe("G-04 / G-19: Multi-food ledger tracking, capacity calculation, and Baker/Preservation wiring", function()
        it("tracks all four food categories (bread, meat, apples, cheese) in VariantRegistry and RationController", function()
            local VariantRegistry = require("objects.Economy.VariantRegistry")
            local LedgerController = require("objects.Controllers.LedgerController")
            local RationController = require("objects.Controllers.RationController")
            local FOOD = require("objects.Enums.Food")

            assert.is_true(VariantRegistry.hasVariant("venison"))
            assert.is_true(VariantRegistry.hasVariant("orchard_apples"))
            assert.is_true(VariantRegistry.hasVariant("farm_cheese"))

            local savedLedger = _G.LedgerController
            local ledger = LedgerController.class:new()
            _G.LedgerController = ledger
            assert.is_true(ledger:deposit("venison", 5))
            assert.is_true(ledger:deposit("orchard_apples", 5))
            assert.is_true(ledger:deposit("farm_cheese", 5))

            local ok, err = pcall(function()
                local cMeat = RationController:recordConsumedFoodVariant(FOOD.meat, 1)
                local cApples = RationController:recordConsumedFoodVariant(FOOD.apples, 1)
                local cCheese = RationController:recordConsumedFoodVariant(FOOD.cheese, 1)
                assert.is_not_nil(cMeat)
                assert.is_not_nil(cApples)
                assert.is_not_nil(cCheese)
                assert.are.equal(4, ledger:getBalance("venison"))
                assert.are.equal(4, ledger:getBalance("orchard_apples"))
                assert.are.equal(4, ledger:getBalance("farm_cheese"))
            end)

            _G.LedgerController = savedLedger
            assert.is_true(ok, tostring(err))
        end)

        it("recalculates LedgerController category capacities from physical stockpiles and granaries", function()
            local LedgerController = require("objects.Controllers.LedgerController")
            local ledger = LedgerController.class:new()
            ledger:recalculateCapacities({ true, true }, { true })
            assert.are.equal(2 * 4 * 36, ledger:getCategoryCapacity("grain"))
            assert.are.equal(1 * 4 * 64, ledger:getCategoryCapacity("bread"))
            assert.are.equal(1 * 4 * 64, ledger:getCategoryCapacity("meat"))
        end)

        it("caps Baker bakeBread output to storedLoaves without deleting pre-existing rye_bread", function()
            local LedgerController = require("objects.Controllers.LedgerController")
            local ProductionChains = require("objects.Economy.ProductionChains")
            local ledger = LedgerController.class:new()
            assert.is_true(ledger:deposit("rye_bread", 10))
            assert.is_true(ledger:deposit("fine_flour", 1))

            local ok, _, outBread, produced = ProductionChains.bakeBread(nil, 1, false, ledger, 1)
            assert.is_true(ok)
            assert.are.equal("white_bread", outBread)
            assert.are.equal(1, produced)
            assert.are.equal(10, ledger:getBalance("rye_bread"))
            assert.are.equal(1, ledger:getBalance("white_bread"))
        end)

        it("exposes active PreservationChains and ExtendedChains through ProductionChains", function()
            local LedgerController = require("objects.Controllers.LedgerController")
            local ProductionChains = require("objects.Economy.ProductionChains")
            local ledger = LedgerController.class:new()

            assert.is_not_nil(ProductionChains.Preservation)
            assert.is_not_nil(ProductionChains.Extended)
            assert.is_true(ledger:deposit("rye_bread", 2))
            local okP = ProductionChains.Preservation.bakeHardtack("rye_bread", 2, ledger)
            assert.is_true(okP)
            assert.are.equal(2, ledger:getBalance("hardtack"))

            ProductionChains.Extended.registerVariants()
            assert.is_true(ledger:deposit("flax_fiber", 2))
            local okE = ProductionChains.Extended.weaveLinen(2, ledger)
            assert.is_true(okE)
            assert.are.equal(2, ledger:getBalance("linen_cloth"))
        end)
    end)

    describe("G-17 / AP-02: Stratified rations & TaxController alignment", function()
        it("blocks garrison morale and elite political bonuses when commoners are on NoRations", function()
            local RationController = require("objects.Controllers.RationController")
            local savedTiers = RationController:getAllTiers()
            local savedLevel = RationController.rationLevel

            RationController:setTierRationLevel("commoners", "NoRations")
            RationController:setTierRationLevel("garrison", "LargeRations")
            RationController:setTierRationLevel("elite", "LargeRations")

            assert.are.equal(1.0, RationController:getGarrisonMoraleMultiplier())
            assert.are.equal(0, RationController:getElitePoliticalBonus())

            -- Restore
            for tier, lvl in pairs(savedTiers) do
                RationController:setTierRationLevel(tier, lvl)
            end
            RationController.rationLevel = savedLevel
        end)

        it("syncs TaxController goldFactor/moodFactor in setTaxLevel and clamps getWorkers >= 0", function()
            local TaxController = require("objects.Controllers.TaxController")
            local TAXES = require("objects.Enums.Taxes")
            local savedState = _G.state
            local savedCampfire = _G.campfire

            _G.state = { population = 5 }
            _G.campfire = { peasants = 12 }
            assert.are.equal(0, TaxController:getWorkers())

            _G.state = { population = 20 }
            _G.campfire = { peasants = 5 }
            TaxController:setTaxLevel(TAXES.HighTaxes)
            assert.are.equal(1.0, TaxController.goldFactor)
            assert.are.equal(-6, TaxController.moodFactor)
            assert.are.equal(15, TaxController:getNextTaxSize())

            TaxController:setTaxLevel(TAXES.NoTaxes)
            _G.state = savedState
            _G.campfire = savedCampfire
        end)
    end)

    describe("AP-03: SeasonCalendar growing season and WheatFarm status feedback", function()
        it("gates growing season via SeasonCalendar and reports WheatFarm status summary", function()
            local SeasonCalendar = require("objects.Economy.SeasonCalendar")
            assert.is_true(SeasonCalendar.isGrowingSeason("Spring"))
            assert.is_true(SeasonCalendar.isGrowingSeason("Summer"))
            assert.is_true(SeasonCalendar.isGrowingSeason("Autumn"))
            assert.is_false(SeasonCalendar.isGrowingSeason("Winter"))

            local WheatFarm = require("objects.Structures.WheatFarm")
            local farm = WheatFarm:allocate()
            farm.gx = 12
            farm.gy = 14
            farm.cropVariant = "rye"
            farm.isFallow = true
            local summary = farm:getStatusSummary()
            assert.is_truthy(summary:match("Fallow"))
        end)
    end)
end)
