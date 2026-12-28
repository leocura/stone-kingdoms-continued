local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local loveframes = require("libraries.loveframes")
local State = require("objects.State")
local states = require("states.ui.states")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local LedgerController = require("objects.Controllers.LedgerController")
local RationController = require("objects.Controllers.RationController")
local PopularityController = require("objects.Controllers.PopularityController")
local TimeController = require("objects.Controllers.TimeController")
local LanguageController = require("objects.Controllers.LanguageController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Market = require("objects.Structures.Market")
local WheatFarm = require("objects.Structures.WheatFarm")
local Bakery = require("objects.Structures.Bakery")
local Brewery = require("objects.Structures.Brewery")

local Hunter = require("objects.Units.Hunter")
local OrchardFarmer = require("objects.Units.OrchardFarmer")
local DairyFarmer = require("objects.Units.DairyFarmer")
local Woodcutter = require("objects.Units.Woodcutter")
local Ox = require("objects.Units.Ox")
local WheatFarmer = require("objects.Units.WheatFarmer")
local Miller = require("objects.Units.Miller")
local Baker = require("objects.Units.Baker")
local Brewer = require("objects.Units.Brewer")

local ActionBar, framesActionBar, foodRations
local MarketFiefTrade, WheatFarmUI, PreserveWorkshopUI

local EXTENDED_IDS = {
    "flax_fiber", "linen_cloth", "turnips", "carrots",
    "raw_wool", "wool_cloth", "honeycomb", "honey", "beeswax",
}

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

local function makeMockHunter()
    local h = Hunter:allocate()
    h.animation = { pause = function() end, resume = function() end }
    h.move = function() end
    h.clearPath = function() end
    h.reachedWaypoint = function() return true end
    h.reachedPathEnd = function() return true end
    h.pathState = "Idle"
    h.moveDir = "north"
    h.count = 1
    h.storeTimer = 1
    h.state = "Going to foodpile"
    return h
end

local function makeMockOrchardFarmer()
    local of = OrchardFarmer:allocate()
    of.move = function() end
    of.clearPath = function() end
    of.reachedWaypoint = function() return true end
    of.reachedPathEnd = function() return true end
    of.pathState = "Idle"
    of.moveDir = "north"
    of.count = 1
    of.state = "Going to granary"
    return of
end

local function makeMockDairyFarmer()
    local df = DairyFarmer:allocate()
    df.move = function() end
    df.clearPath = function() end
    df.reachedWaypoint = function() return true end
    df.reachedPathEnd = function() return true end
    df.pathState = "Idle"
    df.moveDir = "north"
    df.count = 1
    df.waitTimer = 0
    df.state = "Going to granary"
    return df
end

local function makeMockWoodcutter()
    local wc = Woodcutter:allocate()
    wc.animation = { pause = function() end, resume = function() end }
    wc.move = function() end
    wc.clearPath = function() end
    wc.reachedWaypoint = function() return true end
    wc.reachedPathEnd = function() return true end
    wc.pathState = "Idle"
    wc.moveDir = "north"
    wc.count = 1
    wc.storeTimer = 1
    wc.state = "Going to stockpile"
    return wc
end

local function makeMockOx(carriedStone)
    local ox = Ox:allocate()
    ox.carriedStone = carriedStone or 2
    ox.state = "Going to stockpile"
    ox.moveDir = "north"
    ox.dirSubUpdate = function() end
    return ox
end

local function makeMockMiller()
    local m = Miller:allocate()
    m.gx = 10
    m.gy = 10
    m.fx = 1000
    m.fy = 1000
    m.waypointX = 1
    m.waypointY = 1
    m.moveDir = "north"
    m.pathState = "Idle"
    m.state = "Going to stockpile"
    m.waitTimer = 0
    m.count = 1
    m.move = function() end
    m.reachedWaypoint = function() return true end
    m.reachedPathEnd = function() return true end
    m.clearPath = function() end
    m.dirSubUpdate = function() end
    m.animate = function() end
    return m
end

local function makeMockBaker(workplace)
    local bk = Baker:allocate()
    bk.gx = 10
    bk.gy = 10
    bk.fx = 1000
    bk.fy = 1000
    bk.waypointX = 1
    bk.waypointY = 1
    bk.moveDir = "north"
    bk.pathState = "Idle"
    bk.state = "Going to granary"
    bk.waitTimer = 0
    bk.count = 1
    bk.workplace = workplace
    bk.move = function() end
    bk.reachedWaypoint = function() return true end
    bk.reachedPathEnd = function() return true end
    bk.clearPath = function() end
    return bk
end

local function makeMockBrewer(workplace)
    local br = Brewer:allocate()
    br.gx = 10
    br.gy = 10
    br.fx = 1000
    br.fy = 1000
    br.waypointX = 1
    br.waypointY = 1
    br.moveDir = "north"
    br.pathState = "Idle"
    br.state = "Going to stockpile"
    br.waitTimer = 0
    br.count = 1
    br.workplace = workplace
    br.move = function() end
    br.reachedPathEnd = function() return true end
    br.clearPath = function() end
    return br
end

describe("Phase 5: Granary Social-Tier Controls & End-to-End Economy Cohesion", function()
    local savedState
    local savedGfx
    local savedDt
    local savedLedger
    local savedLedgerOverlay
    local savedStockpile
    local savedFoodpile
    local savedWeaponpile
    local savedCampfire
    local savedBuildStart
    local savedFreeBuildings
    local savedBuildingManager
    local savedPopularity
    local savedTimeController
    local savedPlaySpeech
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
            foodRations = require("states.ui.granary.food_rations")
            MarketFiefTrade = require("states.ui.market.market_fief_trade")
            WheatFarmUI = require("states.ui.farms.wheat_farm_ui")
            PreserveWorkshopUI = require("states.ui.workshops.preserve_workshop_ui")
        end

        savedState = _G.state
        savedGfx = love.graphics
        savedDt = _G.dt
        savedLedger = _G.LedgerController
        savedLedgerOverlay = _G.LedgerOverlay
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedWeaponpile = _G.weaponpile
        savedCampfire = _G.campfire
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedFreeBuildings = _G.BuildController and _G.BuildController.freeBuildings
        savedBuildingManager = _G.BuildingManager
        savedPopularity = _G.PopularityController
        savedTimeController = _G.TimeController
        savedPlaySpeech = _G.playSpeech
        savedPaused = _G.paused
        savedLoaded = _G.loaded
        savedUiState = loveframes.GetState()
        savedLangGlobal = _G.currentLang
        savedLangCur = LanguageController.currentLanguage
        savedLangAll = LanguageController.allTranslations
        savedLangLines = LanguageController.lines
        createdStates = {}

        _G.paused = false
        _G.dt = 0.5
        _G.playSpeech = function() end
        _G.currentLang = "ENG"
        LanguageController:initialize()
        LanguageController:loadLanguage()

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        AgronomySystem.reset("grasslands")
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        _G.LedgerOverlay = LedgerOverlay
        RationController:initialize()
        PopularityController:initialize()
        _G.PopularityController = PopularityController
        TimeController:initialize()
        _G.TimeController = TimeController

        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        MarketFiefTrade.reset()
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
        _G.dt = savedDt
        _G.LedgerController = savedLedger
        _G.LedgerOverlay = savedLedgerOverlay
        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.weaponpile = savedWeaponpile
        _G.campfire = savedCampfire
        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
            _G.BuildController.freeBuildings = savedFreeBuildings
        end
        _G.BuildingManager = savedBuildingManager
        _G.PopularityController = savedPopularity
        _G.TimeController = savedTimeController
        _G.playSpeech = savedPlaySpeech
        _G.paused = savedPaused
        _G.loaded = savedLoaded
        _G.currentLang = savedLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.allTranslations = savedLangAll
        LanguageController.lines = savedLangLines

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        AgronomySystem.reset("grasslands")
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        RationController:initialize()
        PopularityController:initialize()
        TimeController:initialize()
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        MarketFiefTrade.reset()
        WheatFarmUI.setFarm(nil)
        PreserveWorkshopUI.setWorkshop(nil)
        ActionBar:switchMode()
        loveframes.SetState(savedUiState)
    end)

    describe("Granary Social-Tier Ration UI & RationController Sync", function()
        it("preserves unpack(food_rations) backward compatibility and steps Garrison/Elite across all 5 levels", function()
            local moodImg, moodTxt = unpack(foodRations)
            assert.are.equal(foodRations.widgets.moodImage, moodImg)
            assert.are.equal(foodRations.widgets.moodText, moodTxt)
            assert.is_function(foodRations.syncTierUI)

            ActionBar:switchMode("granary")
            assert.are.equal(states.STATE_GRANARY, loveframes.GetState())

            local w = foodRations.widgets
            assert.are.equal("Normal", w.garrisonValueButton:GetText())
            assert.are.equal("Combat: 100%", w.garrisonBadgeText:GetText())
            assert.are.equal("Normal", w.eliteValueButton:GetText())
            assert.are.equal("Court: +0", w.eliteBadgeText:GetText())
            assert.is_false(w.suspendedText.visible)

            -- Step Garrison up to Extra -> Large, verifying clamping and disabled next button
            w.garrisonNextButton:OnClick()
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("Extra", w.garrisonValueButton:GetText())
            assert.are.equal("Combat: 108%", w.garrisonBadgeText:GetText())
            assert.is_true(w.garrisonNextButton:GetEnabled())

            w.garrisonNextButton:OnClick()
            assert.are.equal("LargeRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("Double", w.garrisonValueButton:GetText())
            assert.are.equal("Combat: 115%", w.garrisonBadgeText:GetText())
            assert.is_false(w.garrisonNextButton:GetEnabled())

            -- Direct boundary click clamps at LargeRations
            w.garrisonNextButton:OnClick()
            assert.are.equal("LargeRations", RationController:getTierRationLevel("garrison"))

            -- Step Garrison down to Half -> None
            w.garrisonPrevButton:OnClick()
            w.garrisonPrevButton:OnClick()
            w.garrisonPrevButton:OnClick()
            assert.are.equal("SmallRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("Half", w.garrisonValueButton:GetText())
            assert.are.equal("Combat: 90%", w.garrisonBadgeText:GetText())

            w.garrisonPrevButton:OnClick()
            assert.are.equal("NoRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("None", w.garrisonValueButton:GetText())
            assert.are.equal("Combat: 75%", w.garrisonBadgeText:GetText())
            assert.is_false(w.garrisonPrevButton:GetEnabled())
            w.garrisonPrevButton:OnClick()
            assert.are.equal("NoRations", RationController:getTierRationLevel("garrison"))

            -- Step Elite across all 5 levels
            w.eliteNextButton:OnClick()
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("elite"))
            assert.are.equal("Extra", w.eliteValueButton:GetText())
            assert.are.equal("Court: +1", w.eliteBadgeText:GetText())

            w.eliteNextButton:OnClick()
            assert.are.equal("LargeRations", RationController:getTierRationLevel("elite"))
            assert.are.equal("Double", w.eliteValueButton:GetText())
            assert.are.equal("Court: +2", w.eliteBadgeText:GetText())
            assert.is_false(w.eliteNextButton:GetEnabled())

            w.elitePrevButton:OnClick()
            w.elitePrevButton:OnClick()
            w.elitePrevButton:OnClick()
            assert.are.equal("SmallRations", RationController:getTierRationLevel("elite"))
            assert.are.equal("Half", w.eliteValueButton:GetText())
            assert.are.equal("Court: -1", w.eliteBadgeText:GetText())

            w.elitePrevButton:OnClick()
            assert.are.equal("NoRations", RationController:getTierRationLevel("elite"))
            assert.are.equal("None", w.eliteValueButton:GetText())
            assert.are.equal("Court: -2", w.eliteBadgeText:GetText())
            assert.is_false(w.elitePrevButton:GetEnabled())
        end)

        it("enforces Commoners NoRations suspension indicator, dims badges, and restores on recovery", function()
            local w = foodRations.widgets
            RationController:setTierRationLevel("garrison", "LargeRations")
            RationController:setTierRationLevel("elite", "LargeRations")
            assert.are.equal("Combat: 115%", w.garrisonBadgeText:GetText())
            assert.are.equal("Court: +2", w.eliteBadgeText:GetText())
            assert.is_false(w.garrisonValueButton._dimmed)
            assert.is_false(w.eliteValueButton._dimmed)
            assert.is_false(w.suspendedText.visible)

            -- Switch Commoners to NoRations via Granary button
            w.commonerButtons.NoRations:OnClick()
            assert.are.equal("NoRations", RationController:getTierRationLevel("commoners"))
            assert.are.equal("Combat: 100%", w.garrisonBadgeText:GetText())
            assert.are.equal("Court: +0", w.eliteBadgeText:GetText())
            assert.is_true(w.garrisonValueButton._dimmed)
            assert.is_true(w.eliteValueButton._dimmed)
            assert.is_true(w.suspendedText.visible)
            assert.are.equal("Suspended (Commoners starving)", w.suspendedText:GetText())

            -- Changing Garrison/Elite while Commoners are starving preserves selection & keeps suspension active
            w.garrisonPrevButton:OnClick()
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("Combat: 100%", w.garrisonBadgeText:GetText())
            assert.is_true(w.suspendedText.visible)

            -- Restore Commoners -> Garrison (Extra -> 108%) & Elite (Large -> +2) immediately recover
            w.commonerButtons.NormalRations:OnClick()
            assert.are.equal("Combat: 108%", w.garrisonBadgeText:GetText())
            assert.are.equal("Court: +2", w.eliteBadgeText:GetText())
            assert.is_false(w.garrisonValueButton._dimmed)
            assert.is_false(w.eliteValueButton._dimmed)
            assert.is_false(w.suspendedText.visible)
        end)

        it("syncs pointerHand and tier UI automatically across RationController initialize and deserialize", function()
            local w = foodRations.widgets
            RationController:setTierRationLevel("commoners", "ExtraRations")
            RationController:setTierRationLevel("garrison", "LargeRations")
            RationController:setTierRationLevel("elite", "SmallRations")
            local extraHandImg = w.pointerHand:GetImage()

            local saved = RationController:serialize()
            RationController:initialize()
            assert.are.equal("Normal", w.garrisonValueButton:GetText())
            assert.are.equal("Normal", w.eliteValueButton:GetText())
            assert.are.equal("Combat: 100%", w.garrisonBadgeText:GetText())
            assert.are.equal("Court: +0", w.eliteBadgeText:GetText())

            RationController:deserialize(saved)
            assert.are.equal("Double", w.garrisonValueButton:GetText())
            assert.are.equal("Half", w.eliteValueButton:GetText())
            assert.are.equal("Combat: 115%", w.garrisonBadgeText:GetText())
            assert.are.equal("Court: -1", w.eliteBadgeText:GetText())
            assert.are.equal(extraHandImg, w.pointerHand:GetImage())
        end)

        it("localizes Granary tier labels in Portuguese and lays out all widgets cleanly without overlap", function()
            local w = foodRations.widgets
            RationController:setTierRationLevel("commoners", "NoRations")
            RationController:setTierRationLevel("garrison", "LargeRations")
            RationController:setTierRationLevel("elite", "SmallRations")

            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())
            w.tierCard:Update()

            assert.are.equal("Guarnição", w.garrisonLabelText:GetText())
            assert.are.equal("Combate: 100%", w.garrisonBadgeText:GetText())
            assert.are.equal("Dupla", w.garrisonValueButton:GetText())
            assert.are.equal("Corte: +0", w.eliteBadgeText:GetText())
            assert.are.equal("Meia", w.eliteValueButton:GetText())
            assert.are.equal("Suspenso (Povo sem rações)", w.suspendedText:GetText())

            RationController:setTierRationLevel("commoners", "NormalRations")
            assert.are.equal("Combate: 115%", w.garrisonBadgeText:GetText())
            assert.are.equal("Corte: -1", w.eliteBadgeText:GetText())

            -- Layout containment & non-overlap check using foodRations.scale
            local panelScale = foodRations.scale
            local trayLeft = framesActionBar.frFull.x + 240 * panelScale
            local trayRight = framesActionBar.frFull.x + 985 * panelScale
            local trayTop = framesActionBar.frFull.y + 108 * panelScale
            local trayBottom = framesActionBar.frFull.y + 194 * panelScale
            local backSlot = framesActionBar.frAction_12
            local doubleRationRealRect = {
                x = framesActionBar.frFull.x + 698 * panelScale,
                y = framesActionBar.frFull.y + 139 * panelScale,
                width = 56 * panelScale,
                height = 37 * panelScale,
            }

            local cardRect = widgetRect(w.tierCard)
            assert.is_true(cardRect.x >= trayLeft and (cardRect.x + cardRect.width) <= trayRight)
            assert.is_true(cardRect.y >= trayTop and (cardRect.y + cardRect.height) <= trayBottom)
            assert.is_false(rectsOverlap(cardRect, backSlot))
            assert.is_false(rectsOverlap(cardRect, doubleRationRealRect))

            local stepperRects = {
                widgetRect(w.garrisonPrevButton),
                widgetRect(w.garrisonValueButton),
                widgetRect(w.garrisonNextButton),
                widgetRect(w.elitePrevButton),
                widgetRect(w.eliteValueButton),
                widgetRect(w.eliteNextButton),
            }
            for i = 1, #stepperRects do
                local r = stepperRects[i]
                assert.is_true(r.x >= cardRect.x and (r.x + r.width) <= (cardRect.x + cardRect.width))
                assert.is_true(r.y >= cardRect.y and (r.y + r.height) <= (cardRect.y + cardRect.height))
                assert.is_false(rectsOverlap(r, backSlot))
                assert.is_false(rectsOverlap(r, doubleRationRealRect))
                for j = i + 1, #stepperRects do
                    assert.is_false(rectsOverlap(r, stepperRects[j]))
                end
            end

            -- Verify custom Draw callbacks run cleanly under both print-capable and printf-only love.graphics mocks
            local origGfx = love.graphics
            local rectCalls, printCalls = 0, 0
            love.graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                setFont = function() end,
                getFont = function() return { getHeight = function() return 12 end, getWidth = function(_, s) return #tostring(s) * 6 end } end,
                rectangle = function() rectCalls = rectCalls + 1 end,
                print = function() printCalls = printCalls + 1 end,
            }
            RationController:setTierRationLevel("commoners", "NoRations")
            w.tierCard:Draw()
            w.garrisonPrevButton:Draw()
            w.garrisonValueButton:Draw()
            w.garrisonNextButton:Draw()
            w.elitePrevButton:Draw()
            w.eliteValueButton:Draw()
            w.eliteNextButton:Draw()
            assert.are.equal(14, rectCalls)
            assert.are.equal(11, printCalls)

            local printfCalls = 0
            love.graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                setFont = function() end,
                getFont = function() return { getHeight = function() return 12 end } end,
                rectangle = function() end,
                printf = function() printfCalls = printfCalls + 1 end,
            }
            w.tierCard:Draw()
            w.garrisonValueButton:Draw()
            assert.are.equal(6, printfCalls)
            love.graphics = origGfx
        end)
    end)

    describe("End-to-End Unified Economy Cohesion Loop", function()
        it("runs boot gating -> gatherers & preserved processing -> Market & Fief trade -> Granary tiers -> Levy fulfillment -> full State round-trip", function()
            -- 1. Fresh game boot: 18 active variants, 0 ExtendedChains, 0 dried_grain across all surfaces
            local s = newTestState()
            TimeController:setCurrentDate(4, 1001) -- Spring growing season (1.0x yield)
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = true
            _G.BuildController.freeBuildings = false

            assert.is_false(EconomyConfig.isExtendedChainsEnabled())
            assert.is_false(EconomyConfig.isDriedGrainEnabled())
            assert.is_false(VariantRegistry.hasVariant("dried_grain"))
            for _, extId in ipairs(EXTENDED_IDS) do
                assert.is_false(VariantRegistry.hasVariant(extId))
            end

            local ledgerRows = LedgerOverlay.buildSnapshot(LedgerController)
            assert.are.equal(18, #ledgerRows)
            local fiefs = FiefTradeNetwork.getAllFiefs()
            for _, fief in ipairs(fiefs) do
                assert.is_nil(fief.stock.dried_grain)
                for _, extId in ipairs(EXTENDED_IDS) do
                    assert.is_nil(fief.stock[extId])
                end
            end

            -- Place physical buildings and register Market
            local sp = Stockpile:new(10, 10)
            local gr = Granary:new(20, 10)
            local mkt = Market:new(30, 10)
            _G.BuildingManager:add(mkt)
            local farm = WheatFarm:new(10, 24)
            local bakery = Bakery:new(30, 24)
            local brewery = Brewery:new(45, 24)
            _G.BuildingManager:add(farm)
            _G.BuildingManager:add(bakery)
            _G.BuildingManager:add(brewery)
            assert.is_not_nil(sp)
            assert.is_not_nil(gr)
            s.gold = 800
            s.population = 10

            -- 2. Configure WheatFarm, Bakery, and Brewery via diegetic ActionBar panels
            farm:onClick()
            assert.are.equal(states.STATE_WHEAT_FARM, loveframes.GetState())
            local farmVm = WheatFarmUI.buildViewModel(farm)
            assert.are.equal(3, #farmVm.crops)
            assert.is_true(WheatFarmUI.selectCrop("fine_wheat"))
            assert.are.equal("fine_wheat", farm:getCropVariant())

            bakery:onClick()
            assert.are.equal(states.STATE_PRESERVE_WORKSHOP, loveframes.GetState())
            assert.is_true(PreserveWorkshopUI.selectMode("hardtack"))
            assert.are.equal("hardtack", bakery:getPreserveMode())

            brewery:onClick()
            assert.are.equal(states.STATE_PRESERVE_WORKSHOP, loveframes.GetState())
            assert.is_true(PreserveWorkshopUI.selectMode("spiced_ale"))
            assert.are.equal("spiced_ale", brewery:getPreserveMode())
            ActionBar:switchMode()

            -- 3. Base gatherers populate physical storage & LedgerController 1:1
            local hunter = makeMockHunter()
            hunter:update()
            local orchardFarmer = makeMockOrchardFarmer()
            orchardFarmer:update()
            local dairyFarmer = makeMockDairyFarmer()
            dairyFarmer:update()
            local woodcutter = makeMockWoodcutter()
            woodcutter:update()
            local ox = makeMockOx(2)
            assert.is_true(ox:tryDeliverStone())

            assert.are.equal(1, s.food.meat)
            assert.are.equal(1, LedgerController:getBalance("venison"))
            assert.are.equal(4, s.food.apples)
            assert.are.equal(4, LedgerController:getBalance("orchard_apples"))
            assert.are.equal(1, s.food.cheese)
            assert.are.equal(1, LedgerController:getBalance("farm_cheese"))
            assert.are.equal(1, s.resources.wood)
            assert.are.equal(1, LedgerController:getBalance("pine_timber"))
            assert.are.equal(2, s.resources.stone)
            assert.are.equal(2, LedgerController:getBalance("fieldstone"))

            -- 4. WheatFarmer -> Miller -> Baker (Hardtack) + Brewer (Spiced Ale)
            local farmer = WheatFarmer:allocate()
            farmer.wheat = 2
            farmer.workplace = farm
            WheatFarmer.static.CROP_FARMER_CONFIG.onDropOff(farmer)
            assert.are.equal(2, s.resources.wheat)
            assert.are.equal(2, LedgerController:getBalance("fine_wheat"))

            local miller = makeMockMiller()
            miller:update()
            assert.are.equal(1, s.resources.wheat)
            assert.are.equal(1, s.resources.flour)
            assert.are.equal(1, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(1, LedgerController:getBalance("fine_flour"))

            local baker = makeMockBaker(bakery)
            baker.state = "Going to stockpile for flour"
            baker:update()
            assert.are.equal(0, s.resources.flour)
            baker.state = "Going to granary"
            baker:update()
            assert.are.equal(4, s.food.bread)
            assert.are.equal(0, LedgerController:getBalance("fine_flour"))
            assert.are.equal(4, LedgerController:getBalance("hardtack"))

            -- Re-open WheatFarm panel to rotate to barley, harvest 1 barley, and brew Spiced Ale
            farm:onClick()
            assert.is_true(WheatFarmUI.selectCrop("barley"))
            ActionBar:switchMode()
            farmer.wheat = 1
            WheatFarmer.static.CROP_FARMER_CONFIG.onDropOff(farmer)
            local brewer = makeMockBrewer(brewery)
            brewer:update()
            assert.are.equal(1, s.resources.ale)
            assert.are.equal(0, LedgerController:getBalance("barley"))
            assert.are.equal(1, LedgerController:getBalance("spiced_ale"))

            -- 5. Classic Market & Market Neighboring Fiefs trade + construction spend + rollback on full stockpile
            assert.is_true(_G.stockpile:store("wood"))
            assert.is_true(EconomySync.syncMarketBuy("wood", 1, LedgerController))
            assert.are.equal(2, s.resources.wood)
            assert.are.equal(2, LedgerController:getBalance("pine_timber"))

            local okFiefBuy = MarketFiefTrade.handleAction({
                type = "trade",
                fiefId = "vale_do_trigo",
                variantId = "rye",
                side = "buy",
                quantity = 5,
            }, s, LedgerController)
            assert.is_true(okFiefBuy)
            assert.are.equal(7, s.resources.wheat)
            assert.are.equal(5, LedgerController:getBalance("rye"))

            -- Construction spend deducts physical wood and ledger timber together
            _G.BuildController.start = false
            assert.is_true(_G.stockpile:store("wood"))
            assert.is_true(_G.stockpile:store("wood"))
            assert.is_true(LedgerController:deposit("pine_timber", 2))
            assert.are.equal(4, s.resources.wood)
            assert.are.equal(4, LedgerController:getBalance("pine_timber"))

            local savedCount = _G.BuildingManager.count
            _G.BuildingManager.count = function(_, name)
                if name == "WoodcutterHut" then
                    return 1
                end
                return savedCount(_G.BuildingManager, name)
            end
            assert.is_true(_G.BuildController:purchaseBuilding("WoodcutterHut"))
            _G.BuildingManager.count = savedCount
            _G.BuildController.start = true
            assert.are.equal(1, s.resources.wood)
            assert.are.equal(1, LedgerController:getBalance("pine_timber"))

            -- All 4 stockpile quadrants are occupied (wood, stone, wheat, ale). Filling stone to 48 triggers storage_full.
            for _ = 1, 46 do
                assert.is_true(_G.stockpile:store("stone"))
            end
            local goldBeforeFull = s.gold
            local okFull = MarketFiefTrade.handleAction({
                type = "trade",
                fiefId = "porto_cinza",
                variantId = "ashlar_stone",
                side = "buy",
                quantity = 5,
            }, s, LedgerController)
            assert.is_false(okFull)
            assert.are.equal(goldBeforeFull, s.gold)
            assert.are.equal(0, LedgerController:getBalance("ashlar_stone"))
            assert.are.equal(48, s.resources.stone)

            -- 6. Granary tiers affect combat, productivity, and mood; Commoners NoRations suspends tier bonuses
            local baseCombat = PopularityController:getCombatStrengthMultiplier()
            local baseProd = PopularityController:getProductivityMultiplier()
            local baseMood = RationController:getMoodLevel()

            ActionBar:switchMode("granary")
            foodRations.widgets.commonerButtons.ExtraRations:OnClick()
            foodRations.widgets.garrisonNextButton:OnClick()
            foodRations.widgets.garrisonNextButton:OnClick()
            foodRations.widgets.eliteNextButton:OnClick()
            foodRations.widgets.eliteNextButton:OnClick()

            assert.is_true(PopularityController:getCombatStrengthMultiplier() > baseCombat)
            assert.is_true(PopularityController:getProductivityMultiplier() > baseProd)
            assert.are.equal(baseMood + 6, RationController:getMoodLevel()) -- +4 commoners Extra +2 elite Large

            -- Suspension under Commoners NoRations
            foodRations.widgets.commonerButtons.NoRations:OnClick()
            assert.are.equal(baseCombat, PopularityController:getCombatStrengthMultiplier())
            assert.is_true(foodRations.widgets.suspendedText.visible)

            foodRations.widgets.commonerButtons.ExtraRations:OnClick()
            assert.is_true(PopularityController:getCombatStrengthMultiplier() > baseCombat)
            -- Run a food handout tick so Commoners recover from NoRations starvation state cleanly
            local applesBefore = s.food.apples
            RationController.timer = 100
            RationController:update()
            assert.are.equal(applesBefore - 1, s.food.apples)
            assert.are.equal(applesBefore - 1, LedgerController:getBalance("orchard_apples"))
            assert.is_true(RationController:getMoodLevel() > baseMood)

            -- 7. Royal Levy fulfillment via LedgerOverlay deducts gold, physical goods, and ledger atomically
            local levy = FeudalLevyController.scheduleLevy({
                gold = 50,
                variantId = "hardtack",
                amount = 2,
                monthsDue = 3,
                penalty = 2,
            })
            local goldBeforeLevy = s.gold
            local okLevy = LedgerOverlay.handleAction({
                type = "fulfill_levy",
                levyId = levy.id,
            }, s, LedgerController)
            assert.is_true(okLevy)
            assert.are.equal(goldBeforeLevy - 50, s.gold)
            assert.are.equal(2, s.food.bread)
            assert.are.equal(2, LedgerController:getBalance("hardtack"))

            -- 8. Full State save/load round-trip preserves everything cleanly in both ENG and POR locales
            local payload = bitser.dumps(s:serialize())
            s:destroy()
            for i = #createdStates, 1, -1 do
                if createdStates[i] == s then
                    table.remove(createdStates, i)
                end
            end

            local s2 = newTestState()
            s2.newGame = false
            s2:deserialize(bitser.loads(payload))

            assert.are.equal(goldBeforeLevy - 50, s2.gold)
            assert.are.equal(2, s2.food.bread)
            assert.are.equal(2, LedgerController:getBalance("hardtack"))
            assert.are.equal(1, LedgerController:getBalance("spiced_ale"))
            assert.are.equal(5, LedgerController:getBalance("rye"))
            assert.are.equal("ExtraRations", RationController:getTierRationLevel("commoners"))
            assert.are.equal("LargeRations", RationController:getTierRationLevel("garrison"))
            assert.are.equal("LargeRations", RationController:getTierRationLevel("elite"))
            assert.are.equal("Double", foodRations.widgets.garrisonValueButton:GetText())
            assert.are.equal("Combat: 115%", foodRations.widgets.garrisonBadgeText:GetText())
            assert.are.equal("Court: +2", foodRations.widgets.eliteBadgeText:GetText())

            local restoredFarm = _G.BuildingManager:getPlayerBuildings(WheatFarm)[1]
            local restoredBakery = _G.BuildingManager:getPlayerBuildings(Bakery)[1]
            local restoredBrewery = _G.BuildingManager:getPlayerBuildings(Brewery)[1]
            assert.are.equal("barley", restoredFarm:getCropVariant())
            assert.are.equal("hardtack", restoredBakery:getPreserveMode())
            assert.are.equal("spiced_ale", restoredBrewery:getPreserveMode())

            -- Verify dynamic Portuguese localization on restored state
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())
            foodRations.syncTierUI(RationController)
            assert.are.equal("Vale do Trigo", FiefTradeNetwork.getFief("vale_do_trigo").name)
            assert.are.equal("Biscoito Duro", EconomyText.variantName("hardtack"))
            assert.are.equal("Cerveja Temperada", EconomyText.variantName("spiced_ale"))
            assert.are.equal("Guarnição", foodRations.widgets.garrisonLabelText:GetText())
            assert.are.equal("Combate: 115%", foodRations.widgets.garrisonBadgeText:GetText())
            assert.are.equal("Corte: +2", foodRations.widgets.eliteBadgeText:GetText())
        end)
    end)
end)
