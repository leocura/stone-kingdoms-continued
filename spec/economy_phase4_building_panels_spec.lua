local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local loveframes = require("libraries.loveframes")
local State = require("objects.State")
local states = require("states.ui.states")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local LedgerController = require("objects.Controllers.LedgerController")
local TimeController = require("objects.Controllers.TimeController")
local LanguageController = require("objects.Controllers.LanguageController")
local WheatFarm = require("objects.Structures.WheatFarm")
local Bakery = require("objects.Structures.Bakery")
local Brewery = require("objects.Structures.Brewery")

local ActionBar, framesActionBar, WheatFarmUI, PreserveWorkshopUI

local function rectsOverlap(a, bRect)
    return a.x < (bRect.x + bRect.width)
        and (a.x + a.width) > bRect.x
        and a.y < (bRect.y + bRect.height)
        and (a.y + a.height) > bRect.y
end

local function widgetRect(w)
    return {
        x = w:GetX(),
        y = w:GetY(),
        width = w.GetWidth and w:GetWidth() or (w:GetImageWidth() * w:GetScaleX()),
        height = w.GetHeight and w:GetHeight() or (w:GetImageHeight() * w:GetScaleY()),
    }
end

local function makeMockFarm(gx, gy, cropVariant, isFallow)
    local farm = WheatFarm:allocate()
    farm.gx = gx or 10
    farm.gy = gy or 20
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

local function makeMockBakery(mode)
    local bakery = Bakery:allocate()
    bakery.gx = 15
    bakery.gy = 15
    bakery.preserveMode = mode or "bread"
    bakery.health = 400
    return bakery
end

local function makeMockBrewery(mode)
    local brewery = Brewery:allocate()
    brewery.gx = 25
    brewery.gy = 25
    brewery.preserveMode = mode or "ale"
    brewery.health = 400
    return brewery
end

describe("Phase 4: Tactile Building ActionBar Panels (WheatFarm, Bakery, Brewery)", function()
    local savedState
    local savedGfx
    local savedLedger
    local savedTimeController
    local savedBuildStart
    local savedPaused
    local savedLoaded
    local savedUiState
    local savedLangGlobal
    local savedLangCur
    local savedLangAll
    local savedLangLines
    local createdStates

    local function newTestState()
        local s = State:new()
        createdStates[#createdStates + 1] = s
        _G.state = s
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        return s
    end

    before_each(function()
        if not ActionBar then
            ActionBar = require("states.ui.ActionBar")
            framesActionBar = require("states.ui.action_bar_frames")
            require("states.ui.init")
            WheatFarmUI = require("states.ui.farms.wheat_farm_ui")
            PreserveWorkshopUI = require("states.ui.workshops.preserve_workshop_ui")
        end

        savedState = _G.state
        savedGfx = love.graphics
        savedLedger = _G.LedgerController
        savedTimeController = _G.TimeController
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedPaused = _G.paused
        savedLoaded = _G.loaded
        savedUiState = loveframes.GetState()
        savedLangGlobal = _G.currentLang
        savedLangCur = LanguageController.currentLanguage
        savedLangAll = LanguageController.allTranslations
        savedLangLines = LanguageController.lines
        createdStates = {}

        _G.paused = false
        _G.currentLang = "ENG"
        LanguageController:initialize()
        LanguageController:loadLanguage()

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        AgronomySystem.reset("grasslands")
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        TimeController:initialize()
        _G.TimeController = TimeController

        WheatFarmUI.setFarm(nil)
        PreserveWorkshopUI.setWorkshop(nil)
        ActionBar:switchMode()
    end)

    after_each(function()
        for i = #createdStates, 1, -1 do
            local s = createdStates[i]
            if s and s.destroy then
                pcall(s.destroy, s)
            end
        end
        createdStates = {}

        _G.state = savedState
        love.graphics = savedGfx
        _G.LedgerController = savedLedger
        _G.TimeController = savedTimeController
        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
        end
        _G.paused = savedPaused
        _G.loaded = savedLoaded
        _G.currentLang = savedLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.allTranslations = savedLangAll
        LanguageController.lines = savedLangLines

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        AgronomySystem.reset("grasslands")
        LedgerController:initialize()
        TimeController:initialize()
        WheatFarmUI.setFarm(nil)
        PreserveWorkshopUI.setWorkshop(nil)
        ActionBar:switchMode()
        loveframes.SetState(savedUiState)
    end)

    describe("States, HOVERTEXT & ActionBar Wiring", function()
        it("registers STATE_WHEAT_FARM = 22, STATE_PRESERVE_WORKSHOP = 23, localized HOVERTEXT, and ActionBar groups", function()
            assert.are.equal(22, states.STATE_WHEAT_FARM)
            assert.are.equal(23, states.STATE_PRESERVE_WORKSHOP)
            assert.are.equal("Click to manage crops & fallow", WheatFarm.static.HOVERTEXT)
            assert.are.equal("Click to choose bread or hardtack", Bakery.static.HOVERTEXT)
            assert.are.equal("Click to choose standard or spiced ale", Brewery.static.HOVERTEXT)
            assert.is_not_nil(ActionBar.groups["wheat_farm"])
            assert.is_not_nil(ActionBar.groups["wheat_farm"][12])
            assert.is_not_nil(ActionBar.groups["preserve_workshop"])
            assert.is_not_nil(ActionBar.groups["preserve_workshop"][12])
        end)
    end)

    describe("WheatFarm Agronomy ActionBar Panel", function()
        it("opens on WheatFarm:onClick, exposes live agronomy readout, selects plantable crops, and toggles fallow", function()
            local farm = makeMockFarm(12, 18, "rye", false)
            AgronomySystem.reset("river_valley")
            AgronomySystem.recordHarvest(farm:getPlotId(), "rye")
            AgronomySystem.recordHarvest(farm:getPlotId(), "rye")
            TimeController:setMonth(4)
            TimeController:setCurrentMonth(4)

            farm:onClick()
            assert.are.equal(states.STATE_WHEAT_FARM, loveframes.GetState())
            assert.are.equal(farm, ActionBar.chosenWheatFarm)
            assert.are.equal(farm, WheatFarmUI.currentFarm)
            assert.are.equal(ActionBar.class.actionBarStockpileImage, ActionBar.element:GetImage())

            local vm = WheatFarmUI.buildViewModel(farm)
            assert.are.equal("Grain Farm", vm.title)
            assert.are.equal("river_valley", vm.biomeId)
            assert.are.equal("River Valley", vm.biomeName)
            assert.are.equal("Spring", vm.seasonId)
            assert.is_true(vm.isGrowing)
            assert.are.equal(117, vm.fertilityPct)
            assert.are.equal("Soil Fertility: 117%", vm.fertilityLabel)
            assert.are.equal("Biome: River Valley", vm.biomeLabel)
            assert.are.equal("Season: Spring (Growing)", vm.seasonLabel)
            assert.are.equal(3, #vm.crops)
            assert.are.equal("rye", vm.crops[1].id)
            assert.are.equal("barley", vm.crops[2].id)
            assert.are.equal("fine_wheat", vm.crops[3].id)
            assert.is_true(vm.crops[1].selected)
            assert.is_false(vm.isFallow)

            -- Even with dried_grain feature flag enabled, only 3 plantable crops appear and dried_grain is rejected
            EconomyConfig.setDriedGrainEnabled(true)
            local vmWithDried = WheatFarmUI.buildViewModel(farm)
            assert.are.equal(3, #vmWithDried.crops)
            local okDried, errDried = WheatFarmUI.selectCrop("dried_grain")
            assert.is_false(okDried)
            assert.are.equal("invalid_crop_variant", errDried)

            -- Clicking Barley button selects barley
            WheatFarmUI.widgets.cropButtons[2]:OnClick()
            assert.are.equal("barley", farm:getCropVariant())
            assert.is_false(farm:isFallowPlot())
            assert.is_true(WheatFarmUI.widgets.cropButtons[2]._selected)
            assert.is_false(WheatFarmUI.widgets.fallowButton._selected)

            -- Clicking Fallow toggles fallow resting active without erasing selected crop
            WheatFarmUI.widgets.fallowButton:OnClick()
            assert.is_true(farm:isFallowPlot())
            assert.are.equal("barley", farm:getCropVariant())
            assert.is_true(WheatFarmUI.widgets.fallowButton._selected)
            assert.is_false(WheatFarmUI.widgets.cropButtons[2]._selected)
            assert.are.equal("Fallow Active", WheatFarmUI.buildViewModel(farm).statusLabel)

            -- Clicking Fine Wheat clears fallow and activates fine_wheat
            WheatFarmUI.widgets.cropButtons[3]:OnClick()
            assert.is_false(farm:isFallowPlot())
            assert.are.equal("fine_wheat", farm:getCropVariant())
            assert.is_true(WheatFarmUI.widgets.cropButtons[3]._selected)
            assert.is_false(WheatFarmUI.widgets.fallowButton._selected)

            -- Winter updates season dormant readout
            TimeController:setMonth(1)
            TimeController:setCurrentMonth(1)
            local winterVm = WheatFarmUI.refreshUI(farm)
            assert.is_false(winterVm.isGrowing)
            assert.are.equal("Season: Winter (Dormant)", winterVm.seasonLabel)

            -- Slot 12 Back button clears selection and returns to construction
            ActionBar:activateButton(12)
            assert.are.equal(states.STATE_INGAME_CONSTRUCTION, loveframes.GetState())
            assert.is_nil(ActionBar.chosenWheatFarm)
            assert.is_nil(WheatFarmUI.currentFarm)
        end)

        it("dismisses STATE_WHEAT_FARM on Escape in states/game.lua", function()
            local game = require("states.game")
            newTestState()
            _G.BuildController.start = false
            _G.loaded = true

            local farm = makeMockFarm(8, 9, "rye", false)
            farm:onClick()
            assert.are.equal(states.STATE_WHEAT_FARM, loveframes.GetState())

            game:keypressed("escape", "escape", false)
            assert.are.equal(states.STATE_INGAME_CONSTRUCTION, loveframes.GetState())
            assert.is_nil(ActionBar.chosenWheatFarm)
            assert.is_nil(WheatFarmUI.currentFarm)
            assert.is_false(_G.paused == true)
        end)
    end)

    describe("Bakery & Brewery Preservation ActionBar Panel", function()
        it("opens for Bakery, summarizes flour/bread/hardtack stock, and toggles Fresh Bread vs Hardtack", function()
            assert.is_true(LedgerController:depositBatch({
                fine_flour = 4,
                rye_bread = 3,
                white_bread = 5,
                hardtack = 7,
            }))
            local bakery = makeMockBakery("bread")

            bakery:onClick()
            assert.are.equal(states.STATE_PRESERVE_WORKSHOP, loveframes.GetState())
            assert.are.equal(bakery, ActionBar.chosenPreserveWorkshop)
            assert.are.equal(bakery, PreserveWorkshopUI.currentWorkshop)
            assert.are.equal(ActionBar.class.actionBarStockpileImage, ActionBar.element:GetImage())

            local vm = PreserveWorkshopUI.buildViewModel(bakery, LedgerController)
            assert.are.equal("bakery", vm.kind)
            assert.are.equal("Bakery", vm.title)
            assert.are.equal("bread", vm.preserveMode)
            assert.are.equal("Mode: Fresh Bread", vm.modeLabel)
            assert.are.equal(4, vm.stock.flour)
            assert.are.equal(3, vm.stock.rye_bread)
            assert.are.equal(5, vm.stock.white_bread)
            assert.are.equal(7, vm.stock.hardtack)
            assert.are.equal("Fresh Bread", PreserveWorkshopUI.widgets.modeButtons[1]:GetText())
            assert.are.equal("Hardtack", PreserveWorkshopUI.widgets.modeButtons[2]:GetText())
            assert.is_true(PreserveWorkshopUI.widgets.modeButtons[1]._selected)
            assert.is_false(PreserveWorkshopUI.widgets.modeButtons[2]._selected)

            -- Click Hardtack button -> updates Bakery.preserveMode
            PreserveWorkshopUI.widgets.modeButtons[2]:OnClick()
            assert.are.equal("hardtack", bakery:getPreserveMode())
            assert.is_false(PreserveWorkshopUI.widgets.modeButtons[1]._selected)
            assert.is_true(PreserveWorkshopUI.widgets.modeButtons[2]._selected)
            assert.are.equal("Mode: Hardtack", PreserveWorkshopUI.buildViewModel(bakery).modeLabel)

            -- Invalid mode rejected cleanly
            local okBad, errBad = PreserveWorkshopUI.selectMode("spiced_ale")
            assert.is_false(okBad)
            assert.are.equal("invalid_preserve_mode", errBad)
            assert.are.equal("hardtack", bakery:getPreserveMode())

            -- Toggle back via API
            assert.is_true(PreserveWorkshopUI.selectMode("bread"))
            assert.are.equal("bread", bakery:getPreserveMode())

            -- Slot 12 Back button clears workshop & exits
            ActionBar:activateButton(12)
            assert.are.equal(states.STATE_INGAME_CONSTRUCTION, loveframes.GetState())
            assert.is_nil(ActionBar.chosenPreserveWorkshop)
            assert.is_nil(PreserveWorkshopUI.currentWorkshop)
        end)

        it("opens for Brewery, summarizes barley/ale stock, and toggles Standard Ale vs Spiced Ale", function()
            assert.is_true(LedgerController:depositBatch({
                barley = 6,
                small_ale = 2,
                strong_ale = 4,
                spiced_ale = 9,
            }))
            local brewery = makeMockBrewery("ale")

            brewery:onClick()
            assert.are.equal(states.STATE_PRESERVE_WORKSHOP, loveframes.GetState())
            assert.are.equal(brewery, ActionBar.chosenPreserveWorkshop)

            local vm = PreserveWorkshopUI.buildViewModel(brewery, LedgerController)
            assert.are.equal("brewery", vm.kind)
            assert.are.equal("Brewery", vm.title)
            assert.are.equal("ale", vm.preserveMode)
            assert.are.equal("Mode: Standard Ale", vm.modeLabel)
            assert.are.equal(6, vm.stock.barley)
            assert.are.equal(2, vm.stock.small_ale)
            assert.are.equal(4, vm.stock.strong_ale)
            assert.are.equal(9, vm.stock.spiced_ale)
            assert.are.equal("Standard Ale", PreserveWorkshopUI.widgets.modeButtons[1]:GetText())
            assert.are.equal("Spiced Ale", PreserveWorkshopUI.widgets.modeButtons[2]:GetText())
            assert.is_true(PreserveWorkshopUI.widgets.modeButtons[1]._selected)
            assert.is_false(PreserveWorkshopUI.widgets.modeButtons[2]._selected)

            -- Click Spiced Ale button -> updates Brewery.preserveMode
            PreserveWorkshopUI.widgets.modeButtons[2]:OnClick()
            assert.are.equal("spiced_ale", brewery:getPreserveMode())
            assert.is_false(PreserveWorkshopUI.widgets.modeButtons[1]._selected)
            assert.is_true(PreserveWorkshopUI.widgets.modeButtons[2]._selected)
            assert.are.equal("Mode: Spiced Ale", PreserveWorkshopUI.buildViewModel(brewery).modeLabel)

            -- Escape exits cleanly
            local game = require("states.game")
            newTestState()
            _G.BuildController.start = false
            _G.loaded = true
            brewery:onClick()
            assert.are.equal(states.STATE_PRESERVE_WORKSHOP, loveframes.GetState())
            game:keypressed("escape", "escape", false)
            assert.are.equal(states.STATE_INGAME_CONSTRUCTION, loveframes.GetState())
            assert.is_nil(ActionBar.chosenPreserveWorkshop)
            assert.is_nil(PreserveWorkshopUI.currentWorkshop)
            assert.is_false(_G.paused == true)
        end)
    end)

    describe("Localization, Non-Overlapping Layout & Custom Draw Safety", function()
        it("localizes both panels dynamically in Portuguese and fits all widgets without overlap", function()
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())

            local farm = makeMockFarm(5, 6, "fine_wheat", false)
            farm:onClick()
            local farmVm = WheatFarmUI.refreshUI(farm)
            assert.are.equal("Fazenda de Grãos", farmVm.title)
            assert.are.equal("Centeio", WheatFarmUI.widgets.cropButtons[1]:GetText())
            assert.are.equal("Cevada", WheatFarmUI.widgets.cropButtons[2]:GetText())
            assert.are.equal("Trigo Fino", WheatFarmUI.widgets.cropButtons[3]:GetText())
            assert.are.equal("Pousio (Descansar Solo)", WheatFarmUI.widgets.fallowButton:GetText())
            assert.are.equal("Bioma: Pradarias Temperadas", farmVm.biomeLabel)

            local bakery = makeMockBakery("hardtack")
            bakery:onClick()
            local bakeryVm = PreserveWorkshopUI.refreshUI(bakery)
            assert.are.equal("Padaria", bakeryVm.title)
            assert.are.equal("Pão Fresco", PreserveWorkshopUI.widgets.modeButtons[1]:GetText())
            assert.are.equal("Biscoito Duro", PreserveWorkshopUI.widgets.modeButtons[2]:GetText())
            assert.are.equal("Modo: Biscoito Duro", bakeryVm.modeLabel)

            local brewery = makeMockBrewery("spiced_ale")
            brewery:onClick()
            local breweryVm = PreserveWorkshopUI.refreshUI(brewery)
            assert.are.equal("Cervejaria", breweryVm.title)
            assert.are.equal("Cerveja Comum", PreserveWorkshopUI.widgets.modeButtons[1]:GetText())
            assert.are.equal("Cerveja Temperada", PreserveWorkshopUI.widgets.modeButtons[2]:GetText())
            assert.are.equal("Modo: Cerveja Temperada", breweryVm.modeLabel)

            -- Layout bounds & non-overlap check for both panels
            local backSlot = framesActionBar.frAction_12

            local function assertContainedAndDisjoint(widgetsList, panelScale)
                local trayLeft = framesActionBar.frFull.x + 240 * panelScale
                local trayRight = framesActionBar.frFull.x + 985 * panelScale
                local trayTop = framesActionBar.frFull.y + 108 * panelScale
                local trayBottom = framesActionBar.frFull.y + 194 * panelScale
                for i = 1, #widgetsList do
                    local r = widgetsList[i]
                    assert.is_true(
                        r.x >= trayLeft and (r.x + r.width) <= trayRight,
                        string.format("widget %d x=%.2f..%.2f out of %.2f..%.2f", i, r.x, r.x + r.width, trayLeft, trayRight)
                    )
                    assert.is_true(
                        r.y >= trayTop and (r.y + r.height) <= trayBottom,
                        string.format("widget %d y=%.2f..%.2f out of %.2f..%.2f", i, r.y, r.y + r.height, trayTop, trayBottom)
                    )
                    assert.is_false(rectsOverlap(r, backSlot), string.format("widget %d overlaps back slot 12", i))
                    for j = i + 1, #widgetsList do
                        assert.is_false(rectsOverlap(r, widgetsList[j]), string.format("widgets %d and %d overlap", i, j))
                    end
                end
            end

            local farmRects = {
                widgetRect(WheatFarmUI.widgets.leftCard),
                widgetRect(WheatFarmUI.widgets.cropButtons[1]),
                widgetRect(WheatFarmUI.widgets.cropButtons[2]),
                widgetRect(WheatFarmUI.widgets.cropButtons[3]),
                widgetRect(WheatFarmUI.widgets.fallowButton),
            }
            assertContainedAndDisjoint(farmRects, WheatFarmUI.scale)

            local wsRects = {
                widgetRect(PreserveWorkshopUI.widgets.leftCard),
                widgetRect(PreserveWorkshopUI.widgets.modeButtons[1]),
                widgetRect(PreserveWorkshopUI.widgets.modeButtons[2]),
            }
            assertContainedAndDisjoint(wsRects, PreserveWorkshopUI.scale)

            -- Verify custom Draw callbacks run cleanly under mock love.graphics
            local origGfx = love.graphics
            local rectCalls = 0
            local printfCalls = 0
            love.graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                setFont = function() end,
                getFont = function() return { getHeight = function() return 12 end } end,
                rectangle = function() rectCalls = rectCalls + 1 end,
                printf = function() printfCalls = printfCalls + 1 end,
            }
            WheatFarmUI.widgets.leftCard:Draw()
            WheatFarmUI.widgets.rightCard:Draw()
            WheatFarmUI.widgets.cropButtons[1]:Draw()
            WheatFarmUI.widgets.fallowButton:Draw()
            PreserveWorkshopUI.widgets.leftCard:Draw()
            PreserveWorkshopUI.widgets.rightCard:Draw()
            PreserveWorkshopUI.widgets.modeButtons[1]:Draw()
            love.graphics = origGfx

            assert.are.equal(14, rectCalls)
            assert.are.equal(3, printfCalls)
        end)
    end)
end)
