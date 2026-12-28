local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local PreservationChains = require("objects.Economy.PreservationChains")
local ExtendedChains = require("objects.Economy.ExtendedChains")
local ProductionChains = require("objects.Economy.ProductionChains")
local LedgerController = require("objects.Controllers.LedgerController")
local WheatFarm = require("objects.Structures.WheatFarm")
local Brewery = require("objects.Structures.Brewery")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Brewer = require("objects.Units.Brewer")
local Hunter = require("objects.Units.Hunter")
local OrchardFarmer = require("objects.Units.OrchardFarmer")
local DairyFarmer = require("objects.Units.DairyFarmer")
local Woodcutter = require("objects.Units.Woodcutter")
local Ox = require("objects.Units.Ox")
local FOOD = require("objects.Enums.Food")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local EXTENDED_IDS = {
    "flax_fiber", "linen_cloth", "turnips", "carrots",
    "raw_wool", "wool_cloth", "honeycomb", "honey", "beeswax",
}

local function countAllVariants()
    local total = 0
    for _, cat in ipairs(VariantRegistry.getCategories()) do
        total = total + #VariantRegistry.getVariantsByCategory(cat)
    end
    return total
end

local function makeMockFarm(gx, gy, cropVariant, isFallow)
    local farm = WheatFarm:allocate()
    farm.gx = gx or 12
    farm.gy = gy or 12
    farm.state = 0
    farm.cropVariant = cropVariant or "rye"
    farm.isFallow = isFallow == true
    farm.availablePlantTiles = 1
    farm.maxLandTiles = 1
    farm.processedTiles = 0
    farm.tilesSowed = 0
    farm.tilesFullyGrown = 0
    farm.freeSpots = 1
    farm.health = 400
    farm.offsetX = 0
    farm.offsetY = 0
    farm.landTiles = {}
    return farm
end

describe("Phase 1: EconomyConfig Gating, Brewery Spiced Ale & Gatherer Ledger Coverage", function()
    local savedLedger
    local savedStockpile
    local savedFoodpile
    local savedState
    local savedDt
    local savedCampfire
    local savedBuildStart
    local savedSpawnX
    local savedSpawnY
    local createdStates

    local function newTestState()
        local s = State:new()
        createdStates[#createdStates + 1] = s
        _G.state = s
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        return s
    end

    local function destroyTestState(s)
        if s and s.destroy then
            s:destroy()
        end
        for i = #createdStates, 1, -1 do
            if createdStates[i] == s then
                table.remove(createdStates, i)
            end
        end
    end

    before_each(function()
        savedLedger = _G.LedgerController
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedState = _G.state
        savedDt = _G.dt
        savedCampfire = _G.campfire
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedSpawnX = _G.spawnPointX
        savedSpawnY = _G.spawnPointY
        createdStates = {}

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        _G.dt = 0.5
    end)

    after_each(function()
        for i = #createdStates, 1, -1 do
            local s = createdStates[i]
            if s and s.destroy then
                pcall(s.destroy, s)
            end
        end
        createdStates = {}

        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.state = savedState
        _G.dt = savedDt
        _G.campfire = savedCampfire
        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
        end
        _G.spawnPointX = savedSpawnX
        _G.spawnPointY = savedSpawnY

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        LedgerController:initialize()
        _G.LedgerController = savedLedger
    end)

    describe("EconomyConfig feature-gating and VariantRegistry cleanup", function()
        it("defaults to 18 active variants across 9 categories with ExtendedChains and dried_grain gated off", function()
            assert.is_false(EconomyConfig.isExtendedChainsEnabled())
            assert.is_false(EconomyConfig.isDriedGrainEnabled())

            assert.are.equal(9, #VariantRegistry.getCategories())
            assert.are.equal(18, countAllVariants())
            assert.is_true(VariantRegistry.hasVariant("hardtack"))
            assert.is_true(VariantRegistry.hasVariant("spiced_ale"))
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))
            for _, id in ipairs(EXTENDED_IDS) do
                assert.is_false(VariantRegistry.hasVariant(id), "expected gated variant absent: " .. id)
            end
        end)

        it("blocks dryGrain and ExtendedChains conversions when disabled, while allowing hardtack and spiced_ale", function()
            assert.is_true(LedgerController:depositBatch({
                fine_wheat = 4,
                rye_bread = 2,
                strong_ale = 2,
            }))

            local okDry, errDry = PreservationChains.dryGrain("fine_wheat", 1)
            assert.is_false(okDry)
            assert.are.equal("feature_disabled", errDry)
            assert.are.equal(4, LedgerController:getBalance("fine_wheat"))

            assert.is_true(PreservationChains.bakeHardtack("rye_bread", 2))
            assert.are.equal(2, LedgerController:getBalance("hardtack"))
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))

            assert.is_true(PreservationChains.spiceAle("strong_ale", 2))
            assert.are.equal(2, LedgerController:getBalance("spiced_ale"))
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))

            local okLinen, errLinen = ExtendedChains.weaveLinen(1)
            assert.is_false(okLinen)
            assert.are.equal("feature_disabled", errLinen)

            local okWool, errWool = ExtendedChains.weaveWool(1)
            assert.is_false(okWool)
            assert.are.equal("feature_disabled", errWool)

            local okHoney, errHoney = ExtendedChains.extractHoneyAndWax(1)
            assert.is_false(okHoney)
            assert.are.equal("feature_disabled", errHoney)
        end)

        it("toggles flags dynamically and restores the enabled variant set on State:destroy()", function()
            EconomyConfig.setDriedGrainEnabled(true)
            assert.is_true(VariantRegistry.hasVariant("dried_grain"))
            assert.are.equal(19, countAllVariants())

            assert.is_true(LedgerController:deposit("fine_wheat", 3))
            assert.is_true(PreservationChains.dryGrain("fine_wheat", 2))
            assert.are.equal(2, LedgerController:getBalance("dried_grain"))

            EconomyConfig.setExtendedChainsEnabled(true)
            for _, id in ipairs(EXTENDED_IDS) do
                assert.is_true(VariantRegistry.hasVariant(id))
            end
            assert.are.equal(28, countAllVariants())

            EconomyConfig.reset()
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))
            for _, id in ipairs(EXTENDED_IDS) do
                assert.is_false(VariantRegistry.hasVariant(id))
            end
            assert.are.equal(18, countAllVariants())

            -- Even if an opt-in test called registerVariants(), State:destroy() cleans disabled variants
            ExtendedChains.registerVariants()
            PreservationChains.registerVariants()
            assert.are.equal(28, countAllVariants())

            local s = newTestState()
            destroyTestState(s)
            _G.state = savedState

            assert.are.equal(18, countAllVariants())
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))
            for _, id in ipairs(EXTENDED_IDS) do
                assert.is_false(VariantRegistry.hasVariant(id))
            end
        end)
    end)

    describe("WheatFarm plantable grain guard", function()
        it("rejects dried_grain in setCropVariant, load, and cycleCropVariant even when enabled", function()
            EconomyConfig.setDriedGrainEnabled(true)
            assert.is_true(VariantRegistry.hasVariant("dried_grain"))

            local plantable = VariantRegistry.getPlantableGrainVariants()
            assert.are.equal(3, #plantable)
            assert.are.equal("rye", plantable[1].id)
            assert.are.equal("barley", plantable[2].id)
            assert.are.equal("fine_wheat", plantable[3].id)

            local farm = makeMockFarm(8, 12, "barley", false)
            assert.is_false(farm:setCropVariant("dried_grain"))
            assert.are.equal("barley", farm:getCropVariant())

            local savedRender = Structure.render
            local savedStructLoad = Structure.load
            local savedObjDeser = Object.deserialize
            Structure.render = function() end
            Structure.load = function() end
            Object.deserialize = function(obj, data)
                obj.gx = data.gx
                obj.gy = data.gy
            end

            local restored = WheatFarm:allocate()
            restored:load({
                gx = 4,
                gy = 6,
                cropVariant = "dried_grain",
                landTilesRaw = {},
            })
            Structure.render = savedRender
            Structure.load = savedStructLoad
            Object.deserialize = savedObjDeser

            assert.are.equal("rye", restored:getCropVariant())

            -- Cycling strictly walks rye -> barley -> fine_wheat -> fallow -> rye
            assert.are.equal("barley", restored:cycleCropVariant())
            assert.are.equal("fine_wheat", restored:cycleCropVariant())
            assert.are.equal("fallow", restored:cycleCropVariant())
            assert.are.equal("rye", restored:cycleCropVariant())
        end)
    end)

    describe("Brewery & Brewer Spiced Ale preservation", function()
        it("validates, toggles, and round-trips Brewery.preserveMode with safe legacy default", function()
            local fakeBrewery = {
                class = Brewery,
                preserveMode = "ale",
                health = 400,
                working = false,
                unloading = false,
                offsetX = 0,
                offsetY = 0,
                freeSpots = 1,
            }
            assert.are.equal("ale", Brewery.getPreserveMode(fakeBrewery))
            assert.are.equal("spiced_ale", Brewery.togglePreserveMode(fakeBrewery))
            assert.are.equal("spiced_ale", Brewery.getPreserveMode(fakeBrewery))

            local okBad, errBad = Brewery.setPreserveMode(fakeBrewery, "dried_ale")
            assert.is_false(okBad)
            assert.are.equal("invalid_preserve_mode", errBad)
            assert.are.equal("spiced_ale", Brewery.getPreserveMode(fakeBrewery))

            local origSer = Structure.serialize
            Structure.serialize = function() return {} end
            local data = Brewery.serialize(fakeBrewery)
            Structure.serialize = origSer
            assert.are.equal("spiced_ale", data.preserveMode)

            local origObjDeser = Object.deserialize
            local origStrLoad = Structure.load
            local origStrRender = Structure.render
            Object.deserialize = function() end
            Structure.load = function() end
            Structure.render = function() end

            local restored = { class = Brewery }
            Brewery.load(restored, data)
            assert.are.equal("spiced_ale", restored.preserveMode)

            local legacyRestored = { class = Brewery }
            Brewery.load(legacyRestored, {})
            assert.are.equal("ale", legacyRestored.preserveMode)

            Object.deserialize = origObjDeser
            Structure.load = origStrLoad
            Structure.render = origStrRender
        end)

        it("converts Brewer output to spiced_ale when Brewery.preserveMode is spiced_ale", function()
            local storedAle = 0
            local allowStore = true
            _G.stockpile = {
                store = function(_, res)
                    if res == "ale" and allowStore then
                        storedAle = storedAle + 1
                        return true
                    end
                    return false
                end,
                take = function()
                    return false
                end,
            }

            local function makeBrewer(mode)
                local brewer = Brewer:allocate()
                brewer.gx = 10
                brewer.gy = 10
                brewer.fx = 1000
                brewer.fy = 1000
                brewer.waypointX = 1
                brewer.waypointY = 1
                brewer.moveDir = "north"
                brewer.pathState = "Idle"
                brewer.state = "Going to stockpile"
                brewer.waitTimer = 0
                brewer.count = 1
                brewer.workplace = { preserveMode = mode }
                brewer.move = function() end
                brewer.reachedPathEnd = function() return true end
                brewer.clearPath = function() end
                return brewer
            end

            -- Standard ale mode (hops-only -> small_ale)
            local standardBrewer = makeBrewer("ale")
            standardBrewer:update()
            assert.are.equal(1, storedAle)
            assert.are.equal(1, LedgerController:getBalance("small_ale"))
            assert.are.equal(0, LedgerController:getBalance("spiced_ale"))

            -- Spiced ale mode with hops-only (small_ale -> spiced_ale)
            local spicedHopsBrewer = makeBrewer("spiced_ale")
            spicedHopsBrewer:update()
            assert.are.equal(2, storedAle)
            assert.are.equal(1, LedgerController:getBalance("small_ale"))
            assert.are.equal(1, LedgerController:getBalance("spiced_ale"))

            -- Spiced ale mode with barley present (barley -> strong_ale -> spiced_ale)
            assert.is_true(LedgerController:deposit("barley", 1))
            local spicedBarleyBrewer = makeBrewer("spiced_ale")
            spicedBarleyBrewer:update()
            assert.are.equal(3, storedAle)
            assert.are.equal(0, LedgerController:getBalance("barley"))
            assert.are.equal(0, LedgerController:getBalance("strong_ale"))
            assert.are.equal(2, LedgerController:getBalance("spiced_ale"))

            -- Full stockpile refuses store and records nothing in ledger
            allowStore = false
            local blockedBrewer = makeBrewer("spiced_ale")
            blockedBrewer:update()
            assert.are.equal(3, storedAle)
            assert.are.equal(2, LedgerController:getBalance("spiced_ale"))
        end)
    end)

    describe("Base gatherer ledger coverage and storage capacity sync", function()
        it("validates inputs in ProductionChains.recordGather", function()
            local okBadVar, errBadVar = ProductionChains.recordGather("unknown_good", 1)
            assert.is_false(okBadVar)
            assert.are.equal("unknown_variant", errBadVar)

            local okBadAmt, errBadAmt = ProductionChains.recordGather("venison", 0)
            assert.is_false(okBadAmt)
            assert.are.equal("invalid_amount", errBadAmt)

            assert.is_true(ProductionChains.recordGather("venison", 3))
            assert.are.equal(3, LedgerController:getBalance("venison"))
        end)

        it("records venison, orchard_apples, farm_cheese, pine_timber, and fieldstone on worker drop-offs", function()
            local meatCap = 4
            local appleCap = 2
            local cheeseCap = 1
            local woodCap = 4
            local stoneCap = 3

            _G.foodpile = {
                store = function(_, item)
                    if item == FOOD.meat and meatCap > 0 then
                        meatCap = meatCap - 1
                        return true
                    elseif item == FOOD.apples and appleCap > 0 then
                        appleCap = appleCap - 1
                        return true
                    elseif item == FOOD.cheese and cheeseCap > 0 then
                        cheeseCap = cheeseCap - 1
                        return true
                    end
                    return false
                end,
            }
            _G.stockpile = {
                store = function(_, item)
                    if item == "wood" and woodCap > 0 then
                        woodCap = woodCap - 1
                        return true
                    elseif item == "stone" and stoneCap > 0 then
                        stoneCap = stoneCap - 1
                        return true
                    end
                    return false
                end,
            }

            -- 1. Hunter (4 stores across 4 states -> 4 venison; extra attempt when full adds 0)
            local hunter = Hunter:allocate()
            hunter.animation = { pause = function() end, resume = function() end }
            hunter.move = function() end
            hunter.clearPath = function() end
            hunter.reachedWaypoint = function() return true end
            hunter.reachedPathEnd = function() return true end
            hunter.pathState = "Idle"
            hunter.moveDir = "north"
            hunter.count = 1
            hunter.storeTimer = 1
            hunter.state = "Going to foodpile"
            hunter:update()
            hunter.storeTimer = 1
            hunter:update()
            hunter.storeTimer = 1
            hunter:update()
            hunter.storeTimer = 1
            hunter:update()
            assert.are.equal(4, LedgerController:getBalance("venison"))

            hunter.storeTimer = 1
            hunter.state = "Storing fourth deer"
            hunter:update()
            assert.are.equal(4, LedgerController:getBalance("venison"))

            -- 2. OrchardFarmer (granary caps at 2 out of 4 attempts -> 2 orchard_apples)
            local orchardFarmer = OrchardFarmer:allocate()
            orchardFarmer.move = function() end
            orchardFarmer.clearPath = function() end
            orchardFarmer.reachedWaypoint = function() return true end
            orchardFarmer.reachedPathEnd = function() return true end
            orchardFarmer.pathState = "Idle"
            orchardFarmer.moveDir = "north"
            orchardFarmer.count = 1
            orchardFarmer.state = "Going to granary"
            orchardFarmer:update()
            assert.are.equal(2, LedgerController:getBalance("orchard_apples"))

            -- 3. DairyFarmer (1 cheese stored -> 1 farm_cheese; 0 when full)
            local dairyFarmer = DairyFarmer:allocate()
            dairyFarmer.move = function() end
            dairyFarmer.clearPath = function() end
            dairyFarmer.reachedWaypoint = function() return true end
            dairyFarmer.reachedPathEnd = function() return true end
            dairyFarmer.pathState = "Idle"
            dairyFarmer.moveDir = "north"
            dairyFarmer.count = 1
            dairyFarmer.waitTimer = 0
            dairyFarmer.state = "Going to granary"
            dairyFarmer:update()
            assert.are.equal(1, LedgerController:getBalance("farm_cheese"))

            dairyFarmer.state = "Going to granary"
            dairyFarmer:update()
            assert.are.equal(1, LedgerController:getBalance("farm_cheese"))

            -- 4. Woodcutter (4 stores across 4 states -> 4 pine_timber; extra attempt when full adds 0)
            local woodcutter = Woodcutter:allocate()
            woodcutter.animation = { pause = function() end, resume = function() end }
            woodcutter.move = function() end
            woodcutter.clearPath = function() end
            woodcutter.reachedWaypoint = function() return true end
            woodcutter.reachedPathEnd = function() return true end
            woodcutter.pathState = "Idle"
            woodcutter.moveDir = "north"
            woodcutter.count = 1
            woodcutter.storeTimer = 1
            woodcutter.state = "Going to stockpile"
            woodcutter:update()
            woodcutter.storeTimer = 1
            woodcutter:update()
            woodcutter.storeTimer = 1
            woodcutter:update()
            woodcutter.storeTimer = 1
            woodcutter:update()
            assert.are.equal(4, LedgerController:getBalance("pine_timber"))

            woodcutter.storeTimer = 1
            woodcutter.state = "Storing fourth plank"
            woodcutter:update()
            assert.are.equal(4, LedgerController:getBalance("pine_timber"))

            -- 5. Ox (3 stored first trip + 5 stored on retry -> 8 fieldstone)
            local ox = Ox:allocate()
            ox.carriedStone = 8
            ox.state = "Going to stockpile"
            ox.moveDir = "north"
            ox.dirSubUpdate = function() end
            assert.is_false(ox:tryDeliverStone())
            assert.are.equal(3, LedgerController:getBalance("fieldstone"))
            assert.are.equal(5, ox.carriedStone)

            stoneCap = 5
            assert.is_true(ox:tryDeliverStone())
            assert.are.equal(8, LedgerController:getBalance("fieldstone"))
            assert.are.equal(0, ox.carriedStone)
        end)

        it("syncs LedgerController capacities on Stockpile/Granary init, destroy, and State:deserialize", function()
            local s = newTestState()
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = true

            local sp = Stockpile:new(10, 10)
            local gr = Granary:new(20, 10)
            assert.are.equal(144, LedgerController:getCategoryCapacity("timber"))
            assert.are.equal(144, LedgerController:getCategoryCapacity("stone"))
            assert.are.equal(256, LedgerController:getCategoryCapacity("meat"))
            assert.are.equal(256, LedgerController:getCategoryCapacity("apples"))
            assert.are.equal(256, LedgerController:getCategoryCapacity("cheese"))

            assert.is_true(LedgerController:deposit("pine_timber", 5))
            assert.is_true(LedgerController:deposit("venison", 3))

            local payload = bitser.dumps(s:serialize())
            destroyTestState(s)

            local s2 = newTestState()
            s2.newGame = false
            s2:deserialize(bitser.loads(payload))

            assert.are.equal(144, LedgerController:getCategoryCapacity("timber"))
            assert.are.equal(256, LedgerController:getCategoryCapacity("meat"))
            assert.are.equal(5, LedgerController:getBalance("pine_timber"))
            assert.are.equal(3, LedgerController:getBalance("venison"))

            local restoredSp = _G.stockpile.list[1]
            local restoredGr = _G.foodpile.list[1]
            assert.is_not_nil(restoredSp)
            assert.is_not_nil(restoredGr)
            restoredSp:destroy()
            restoredGr:destroy()

            assert.are.equal(0, LedgerController:getCategoryCapacity("timber"))
            assert.are.equal(0, LedgerController:getCategoryCapacity("meat"))

            destroyTestState(s2)
            _G.state = savedState
            assert.is_not_nil(sp)
            assert.is_not_nil(gr)
        end)
    end)
end)
