local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local LedgerController = require("objects.Controllers.LedgerController")
local TimeController = require("objects.Controllers.TimeController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
local WheatFarm = require("objects.Structures.WheatFarm")
local WheatFarmer = require("objects.Units.WheatFarmer")
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")

local function makeMockFarm(gx, gy, cropVariant, isFallow)
    local farm = WheatFarm:allocate()
    farm.gx = gx
    farm.gy = gy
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

describe("Phase 1: AgronomySystem Wiring (WheatFarm, WheatFarmer, TimeController, LedgerOverlay)", function()
    local savedBuildingManager
    local savedStockpile
    local savedTimeController
    local savedDt
    local savedUiState

    before_each(function()
        savedBuildingManager = _G.BuildingManager
        savedStockpile = _G.stockpile
        savedTimeController = _G.TimeController
        savedDt = _G.dt
        savedUiState = loveframes.GetState()

        VariantRegistry.reset()
        AgronomySystem.reset("grasslands")
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        TimeController:initialize()
        _G.TimeController = TimeController
        _G.dt = 1
    end)

    after_each(function()
        _G.BuildingManager = savedBuildingManager
        _G.stockpile = savedStockpile
        _G.TimeController = savedTimeController
        _G.dt = savedDt

        local actionBar = package.loaded["states.ui.ActionBar"]
        if type(actionBar) == "table" and type(actionBar.switchMode) == "function" then
            actionBar:switchMode()
        end
        loveframes.SetState(savedUiState)

        VariantRegistry.reset()
        AgronomySystem.reset("grasslands")
        LedgerController:initialize()
        TimeController:initialize()
    end)

    it("provides stable plot IDs, crop/fallow cycling via cycleCropVariant, panel opening on onClick, and fallow work guard", function()
        local ActionBar = require("states.ui.ActionBar")
        local farm = makeMockFarm(12, 34)
        assert.are.equal("wheat_12_34", farm:getPlotId())
        assert.is_false(farm:isFallowPlot())
        assert.are.equal("rye", farm:getCropVariant())

        assert.are.equal("barley", farm:cycleCropVariant())
        assert.are.equal("barley", farm:getCropVariant())
        assert.is_false(farm:isFallowPlot())

        assert.are.equal("fine_wheat", farm:cycleCropVariant())
        assert.are.equal("fine_wheat", farm:getCropVariant())
        assert.is_false(farm:isFallowPlot())

        assert.are.equal("fallow", farm:cycleCropVariant())
        assert.is_true(farm:isFallowPlot())

        -- Guard prevents sowing while fallow while keeping worker assignment intact
        local worker = { state = "Working" }
        farm.wheatWorker = worker
        farm.state = 1
        farm:work(worker)
        assert.are.equal("Go to rest", worker.state)
        assert.are.equal(0, farm.processedTiles)
        assert.are.equal(worker, farm.wheatWorker)

        -- Cycling again exits fallow back to rye
        assert.are.equal("rye", farm:cycleCropVariant())
        assert.is_false(farm:isFallowPlot())
        assert.are.equal("rye", farm:getCropVariant())

        -- Clicking the WheatFarm opens its dedicated ActionBar panel
        farm:onClick()
        assert.are.equal(states.STATE_WHEAT_FARM, loveframes.GetState())
        assert.are.equal(farm, ActionBar.chosenWheatFarm)
    end)

    it("round-trips cropVariant and isFallow through serialize and load", function()
        local savedState = _G.state
        local savedRender = require("objects.Structure").render
        local savedStructLoad = require("objects.Structure").load
        local savedObjDeser = require("objects.Object").deserialize

        local farm = makeMockFarm(20, 40, "fine_wheat", true)
        farm.id = 999
        farm.cx = 0
        farm.cy = 0
        farm.i = 0
        farm.o = 0

        local serialized = farm:serialize()
        assert.are.equal("fine_wheat", serialized.cropVariant)
        assert.is_true(serialized.isFallow)

        local Structure = require("objects.Structure")
        local Object = require("objects.Object")
        Structure.render = function() end
        Structure.load = function() end
        Object.deserialize = function(obj, data)
            obj.gx = data.gx
            obj.gy = data.gy
        end

        local restored = WheatFarm:allocate()
        restored:load(serialized)
        assert.are.equal("fine_wheat", restored:getCropVariant())
        assert.is_true(restored:isFallowPlot())

        Structure.render = savedRender
        Structure.load = savedStructLoad
        Object.deserialize = savedObjDeser
        _G.state = savedState
    end)

    it("applies agronomy monoculture degradation and seasonal multiplier on WheatFarmer drop-off", function()
        local farm = makeMockFarm(5, 7, "rye", false)
        local physicalStored = 0
        _G.stockpile = {
            store = function(_, res)
                if res == "wheat" then
                    physicalStored = physicalStored + 1
                    return true
                end
                return false
            end,
        }

        local farmer = WheatFarmer:allocate()
        farmer.workplace = farm
        farmer.wheat = 3
        farmer.state = "Going to stockpile"
        farmer.count = 0
        farmer.reachedWaypoint = function() return true end
        farmer.reachedPathEnd = function() return true end
        farmer.clearPath = function() end
        farmer.moveDir = "north"
        farmer.pathState = "Working"
        farmer.move = function() end
        farmer.fx = 0
        farmer.fy = 0
        farmer.endx = 0
        farmer.endy = 0
        farmer.path = 1
        farmer.endPath = 1

        -- Simulate 4 consecutive monoculture harvests in summer (seasonMult = 1.15)
        TimeController:setMonth(7)
        TimeController:setCurrentMonth(7)
        local deposits = {}
        for _ = 1, 4 do
            local prevBal = LedgerController:getBalance("rye")
            farmer.wheat = 3
            farmer.state = "Going to stockpile"
            farmer:update()
            deposits[#deposits + 1] = LedgerController:getBalance("rye") - prevBal
        end

        -- Physical stockpile always receives 3 per drop-off (12 total)
        assert.are.equal(12, physicalStored)
        -- First harvest benefits from grasslands + summer; repeated monoculture degrades fertility & yield
        local plotState = AgronomySystem.getPlotState(farm:getPlotId())
        assert.is_true(plotState.fertility < 1.0)
        assert.are.equal(4, plotState.consecutiveSameFamily)
        assert.is_true(deposits[4] < deposits[1])
    end)

    it("rests fallow and unmanned WheatFarms on TimeController monthly tick", function()
        local fallowFarm = makeMockFarm(10, 10, "rye", true)
        fallowFarm.wheatWorker = { state = "Resting" }
        local unmannedFarm = makeMockFarm(14, 14, "barley", false)
        unmannedFarm.wheatWorker = nil
        local activeFarm = makeMockFarm(18, 18, "fine_wheat", false)
        activeFarm.wheatWorker = { state = "Working" }

        -- Deplete all three plots via monoculture
        for _, f in ipairs({ fallowFarm, unmannedFarm, activeFarm }) do
            AgronomySystem.recordHarvest(f:getPlotId(), "rye")
            AgronomySystem.recordHarvest(f:getPlotId(), "rye")
            AgronomySystem.recordHarvest(f:getPlotId(), "rye")
        end
        local beforeFallow = AgronomySystem.getPlotState(fallowFarm:getPlotId()).fertility
        local beforeUnmanned = AgronomySystem.getPlotState(unmannedFarm:getPlotId()).fertility
        local beforeActive = AgronomySystem.getPlotState(activeFarm:getPlotId()).fertility

        _G.BuildingManager = {
            getPlayerBuildings = function(_, cls)
                if cls == "WheatFarm" then
                    return { fallowFarm, unmannedFarm, activeFarm }
                end
                return {}
            end,
        }

        _G.dt = TimeController.class.TIME_INTERVAL
        TimeController:update()

        assert.is_true(AgronomySystem.getPlotState(fallowFarm:getPlotId()).fertility > beforeFallow)
        assert.is_true(AgronomySystem.getPlotState(unmannedFarm:getPlotId()).fertility > beforeUnmanned)
        assert.are.equal(beforeActive, AgronomySystem.getPlotState(activeFarm:getPlotId()).fertility)
    end)

    it("builds accurate LedgerOverlay agronomy summary for footer", function()
        AgronomySystem.reset("river_valley")
        _G.BuildingManager = {
            getPlayerBuildings = function() return {} end,
        }
        local baseline = LedgerOverlay.buildAgronomySummary()
        assert.are.equal("river_valley", baseline.biome)
        assert.are.equal(0, baseline.plotCount)
        assert.is_true(math.abs(baseline.avgFertility - 1.25) < 1e-6)

        local f1 = makeMockFarm(1, 2)
        local f2 = makeMockFarm(3, 4)
        AgronomySystem.recordHarvest(f1:getPlotId(), "rye")
        AgronomySystem.recordHarvest(f1:getPlotId(), "rye") -- drops fertility by 0.08 -> 1.17
        _G.BuildingManager = {
            getPlayerBuildings = function(_, cls)
                if cls == "WheatFarm" then
                    return { f1, f2 }
                end
                return {}
            end,
        }
        local summary = LedgerOverlay.buildAgronomySummary()
        assert.are.equal("river_valley", summary.biome)
        assert.are.equal(2, summary.plotCount)
        local expectedAvg = (AgronomySystem.getPlotState(f1:getPlotId()).fertility
            + AgronomySystem.getPlotState(f2:getPlotId()).fertility) / 2
        assert.is_true(math.abs(summary.avgFertility - expectedAvg) < 1e-6)
    end)
end)
