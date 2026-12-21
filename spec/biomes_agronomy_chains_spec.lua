local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local BiomeRegistry = require("objects.Economy.BiomeRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local ExtendedChains = require("objects.Economy.ExtendedChains")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local LedgerController = require("objects.Controllers.LedgerController")
local RationController = require("objects.Controllers.RationController")

describe("P1-4: Biomes, Soil Fertility, Crop Rotation & Extended Chains", function()
    before_each(function()
        VariantRegistry.reset()
        ExtendedChains.registerVariants()
        LedgerController:initialize()
        AgronomySystem.reset("grasslands")
        RationController:initialize()
    end)

    after_each(function()
        VariantRegistry.reset()
        ExtendedChains.registerVariants()
        LedgerController:initialize()
        AgronomySystem.reset("grasslands")
        RationController:initialize()
    end)

    describe("BiomeRegistry & AgronomySystem", function()
        it("defines four biomes with fertility, resilience, and favored categories", function()
            local all = BiomeRegistry.getAllBiomes()
            assert.are.equal(4, #all)
            assert.is_true(
                BiomeRegistry.getBiome("river_valley").baseFertility
                    > BiomeRegistry.getBiome("highlands").baseFertility
            )
            assert.is_true(BiomeRegistry.isCategoryFavored("river_valley", "roots"))
            assert.is_false(BiomeRegistry.isCategoryFavored("highlands", "roots"))
            assert.are.equal("grasslands", BiomeRegistry.resolveBiomeId("unknown_biome"))
        end)

        it("penalizes monoculture, rewards crop rotation, and recovers fertility when fallow", function()
            assert.is_true(AgronomySystem.setActiveBiome("river_valley"))
            local firstYield = AgronomySystem.recordHarvest("field_1", "rye")
            local secondMonoYield = AgronomySystem.recordHarvest("field_1", "rye")
            assert.is_true(secondMonoYield < firstYield)

            -- Switching to roots grants rotation bonus
            local rotatedYield = AgronomySystem.getYieldMultiplier("field_1", "turnips")
            assert.is_true(rotatedYield > secondMonoYield)

            local depleted = AgronomySystem.getPlotState("field_1").fertility
            local recovered = AgronomySystem.restPlot("field_1", 0.15)
            assert.is_true(recovered > depleted)
        end)

        it("computes worker resilience multipliers across biomes under hazards", function()
            AgronomySystem.setActiveBiome("highlands")
            local highlandMult = AgronomySystem.getWorkerResilienceMultiplier(0.8)
            AgronomySystem.setActiveBiome("marshland")
            local marshMult = AgronomySystem.getWorkerResilienceMultiplier(0.8)
            assert.is_true(highlandMult > marshMult)
        end)

        it("round-trips AgronomySystem state and handles nil legacy saves", function()
            AgronomySystem.setActiveBiome("marshland")
            AgronomySystem.recordHarvest("bog_plot", "flax_fiber")
            local saved = AgronomySystem.serialize()

            AgronomySystem.deserialize(nil)
            assert.are.equal("grasslands", AgronomySystem.getActiveBiome())

            AgronomySystem.deserialize(saved)
            assert.are.equal("marshland", AgronomySystem.getActiveBiome())
            assert.are.equal("flax_fiber", AgronomySystem.getPlotState("bog_plot").lastCrop)
        end)
    end)

    describe("ExtendedChains (flax, roots, sheep, bees)", function()
        it("registers and atomically converts flax, wool, and bees chains", function()
            assert.is_true(VariantRegistry.hasVariant("turnips"))
            assert.is_true(VariantRegistry.hasVariant("carrots"))

            assert.is_true(LedgerController:depositBatch({
                flax_fiber = 4,
                raw_wool = 3,
                honeycomb = 2,
            }))

            assert.is_true(ExtendedChains.weaveLinen(4))
            assert.are.equal(0, LedgerController:getBalance("flax_fiber"))
            assert.are.equal(4, LedgerController:getBalance("linen_cloth"))

            assert.is_true(ExtendedChains.weaveWool(3))
            assert.are.equal(0, LedgerController:getBalance("raw_wool"))
            assert.are.equal(3, LedgerController:getBalance("wool_cloth"))

            assert.is_true(ExtendedChains.extractHoneyAndWax(2))
            assert.are.equal(0, LedgerController:getBalance("honeycomb"))
            assert.are.equal(2, LedgerController:getBalance("honey"))
            assert.are.equal(2, LedgerController:getBalance("beeswax"))
        end)
    end)

    describe("Stage 4 review hardening", function()
        it("resyncs legacy rationLevel when data.tiers.commoners diverges in deserialize", function()
            RationController:deserialize({
                rationLevel = RationController.class.RATION_LEVELS.NormalRations,
                tiers = {
                    commoners = "LargeRations",
                    garrison = "NormalRations",
                    elite = "NormalRations",
                },
            })
            assert.are.equal(
                RationController.class.RATION_LEVELS.LargeRations,
                RationController:getRationLevel()
            )
            assert.are.equal("LargeRations", RationController:getTierRationLevel("commoners"))
        end)
    end)
end)
