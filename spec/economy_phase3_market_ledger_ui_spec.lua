local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local loveframes = require("libraries.loveframes")
local State = require("objects.State")
local states = require("states.ui.states")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local LedgerController = require("objects.Controllers.LedgerController")
local LanguageController = require("objects.Controllers.LanguageController")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Market = require("objects.Structures.Market")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

local ActionBar, framesActionBar, marketMain, marketTradeMod, MarketFiefTrade, keepTax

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

describe("Phase 3: Unified Market Fief Trade, 2-Tab LedgerOverlay & HUD Discoverability", function()
    local savedState
    local savedGfx
    local savedLedger
    local savedLedgerOverlay
    local savedStockpile
    local savedFoodpile
    local savedCampfire
    local savedBuildStart
    local savedBuildingManager
    local savedPaused
    local savedTestMode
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
            marketMain = require("states.ui.market.market_trade_main")
            marketTradeMod = require("states.ui.market.market_trade")
            MarketFiefTrade = require("states.ui.market.market_fief_trade")
            keepTax = require("states.ui.keep.keep_tax")
        end
        savedState = _G.state
        savedGfx = love.graphics
        savedLedger = _G.LedgerController
        savedLedgerOverlay = _G.LedgerOverlay
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedCampfire = _G.campfire
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedBuildingManager = _G.BuildingManager
        savedPaused = _G.paused
        savedTestMode = _G.testMode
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
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        _G.LedgerOverlay = LedgerOverlay

        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.statusMessage = nil
        LedgerOverlay.scrollOffset = 0
        MarketFiefTrade.reset()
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
        _G.LedgerOverlay = savedLedgerOverlay
        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.campfire = savedCampfire
        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
        end
        _G.BuildingManager = savedBuildingManager
        _G.paused = savedPaused
        _G.testMode = savedTestMode
        _G.loaded = savedLoaded
        _G.currentLang = savedLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.allTranslations = savedLangAll
        LanguageController.lines = savedLangLines

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.statusMessage = nil
        LedgerOverlay.scrollOffset = 0
        MarketFiefTrade.reset()
        ActionBar:switchMode()
        loveframes.SetState(savedUiState)
    end)

    describe("Unified Market Entry & Neighboring Fiefs UI", function()
        it("exposes 4 balanced Market choices and quick-tab switching into STATE_MARKET_FIEFS", function()
            assert.are.equal(21, states.STATE_MARKET_FIEFS)
            local scale = ActionBar.element.scalex
            local baseX = framesActionBar.frFull.x

            -- Main Market screen has 4 evenly spaced choices at +220, +400, +580, +760
            assert.is_true(math.abs((baseX + 220 * scale) - marketMain.foodIconButton:GetX()) < 1e-4)
            assert.is_true(math.abs((baseX + 400 * scale) - marketMain.materialIconButton:GetX()) < 1e-4)
            assert.is_true(math.abs((baseX + 580 * scale) - marketMain.weaponsIconButton:GetX()) < 1e-4)
            assert.is_true(math.abs((baseX + 760 * scale) - marketMain.fiefsIconButton:GetX()) < 1e-4)

            ActionBar:switchMode("market")
            assert.are.equal(states.STATE_MARKET_MAIN, loveframes.GetState())

            -- Clicking 4th choice enters STATE_MARKET_FIEFS
            marketMain.fiefsIconButton:OnClick()
            assert.are.equal(states.STATE_MARKET_FIEFS, loveframes.GetState())

            -- Clicking quick-tab Food returns to STATE_MARKET, and 4th quick-tab returns to STATE_MARKET_FIEFS
            MarketFiefTrade.widgets.foodTabButton:OnClick()
            assert.are.equal(states.STATE_MARKET, loveframes.GetState())

            local fiefsQuickTab = marketTradeMod[3]
            assert.is_not_nil(fiefsQuickTab)
            assert.is_true(math.abs((baseX + 236 * scale) - fiefsQuickTab:GetX()) < 1e-4)
            fiefsQuickTab:OnClick()
            assert.are.equal(states.STATE_MARKET_FIEFS, loveframes.GetState())

            -- Back button returns to STATE_MARKET_MAIN
            MarketFiefTrade.widgets.backButton:OnClick()
            assert.are.equal(states.STATE_MARKET_MAIN, loveframes.GetState())
        end)

        it("dismisses STATE_MARKET_FIEFS cleanly when Escape is pressed in states/game.lua", function()
            local game = require("states.game")
            local s = newTestState()
            _G.BuildController.start = false
            _G.loaded = true
            s.gold = 100

            ActionBar:switchMode("market_fiefs")
            assert.are.equal(states.STATE_MARKET_FIEFS, loveframes.GetState())

            game:keypressed("escape", "escape", false)
            assert.are.equal(states.STATE_INGAME_CONSTRUCTION, loveframes.GetState())
            assert.is_false(_G.paused == true)
        end)

        it("pages variants (<=4 per page), cycles quantities, syncs Stockpile/Granary, and lays out cleanly without overlap", function()
            local s = newTestState()
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = true
            Stockpile:new(10, 10)
            Granary:new(20, 10)
            local mkt = Market:new(30, 10)
            _G.BuildingManager:add(mkt)
            s.gold = 600
            ActionBar:updateGoldCount()

            -- Deposit extra player variants so vale_do_trigo has > 4 rows (triggers 2+ pages)
            assert.is_true(LedgerController:depositBatch({
                pine_timber = 10,
                fieldstone = 10,
                white_bread = 10,
            }))

            ActionBar:switchMode("market_fiefs")
            local snapP1 = MarketFiefTrade.refreshUI(s, LedgerController)
            assert.is_true(#snapP1.rows >= 6)
            assert.are.equal(4, #snapP1.visibleRows)
            assert.is_true(snapP1.totalPages >= 2)
            assert.are.equal(1, snapP1.page)

            -- Page forward and back
            MarketFiefTrade.widgets.nextPageButton:OnClick()
            assert.are.equal(2, MarketFiefTrade.page)
            MarketFiefTrade.widgets.prevPageButton:OnClick()
            assert.are.equal(1, MarketFiefTrade.page)

            -- Cycle quantity stepper: 5 -> 10 -> 1 -> 5
            MarketFiefTrade.widgets.qtyButton:OnClick()
            assert.are.equal(10, MarketFiefTrade.tradeQuantity)
            assert.are.equal("Qty: 10", MarketFiefTrade.widgets.qtyButton:GetText())
            MarketFiefTrade.widgets.qtyButton:OnClick()
            assert.are.equal(1, MarketFiefTrade.tradeQuantity)
            MarketFiefTrade.widgets.qtyButton:OnClick()
            assert.are.equal(5, MarketFiefTrade.tradeQuantity)

            -- Buy 5 rye via MarketFiefTrade -> updates Gold, Ledger, Stockpile, and ActionBar goldText
            local buyPrice = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "rye", "buy")
            local okBuy = MarketFiefTrade.handleAction({
                type = "trade",
                fiefId = "vale_do_trigo",
                variantId = "rye",
                side = "buy",
                quantity = 5,
            }, s, LedgerController)
            assert.is_true(okBuy)
            assert.are.equal(600 - 5 * buyPrice, s.gold)
            assert.are.equal(5, LedgerController:getBalance("rye"))
            assert.are.equal(5, s.resources.wheat)
            assert.are.equal("Bought 5 Rye (" .. tostring(5 * buyPrice) .. "g)", MarketFiefTrade.statusMessage)

            -- Verify localized Portuguese labels & status message
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())
            MarketFiefTrade.setSelectedFief("porto_cinza")
            assert.are.equal("Porto Cinza", MarketFiefTrade.widgets.fiefButtons[3]:GetText())
            assert.are.equal("Comprar", MarketFiefTrade.widgets.rowWidgets[1].buyBtn:GetText())
            assert.are.equal("Vender", MarketFiefTrade.widgets.rowWidgets[1].sellBtn:GetText())

            -- Verify all interactive widgets fit within ActionBar parchment bounds and do not overlap
            local scale = MarketFiefTrade.scale
            local parchLeft = framesActionBar.frFull.x + 124 * scale
            local parchRight = framesActionBar.frFull.x + 985 * scale
            local parchTop = framesActionBar.frFull.y + 96 * scale
            local parchBottom = framesActionBar.frFull.y + 190 * scale

            local rects = {}
            for _, fb in ipairs(MarketFiefTrade.widgets.fiefButtons) do
                rects[#rects + 1] = widgetRect(fb)
            end
            rects[#rects + 1] = widgetRect(MarketFiefTrade.widgets.backButton)
            rects[#rects + 1] = widgetRect(MarketFiefTrade.widgets.qtyButton)
            rects[#rects + 1] = widgetRect(MarketFiefTrade.widgets.prevPageButton)
            rects[#rects + 1] = widgetRect(MarketFiefTrade.widgets.nextPageButton)
            for _, rw in ipairs(MarketFiefTrade.widgets.rowWidgets) do
                if rw.buyBtn.visible then
                    rects[#rects + 1] = widgetRect(rw.buyBtn)
                    rects[#rects + 1] = widgetRect(rw.sellBtn)
                end
            end
            for i = 1, #rects do
                local r = rects[i]
                assert.is_true(
                    r.x >= parchLeft and (r.x + r.width) <= parchRight,
                    string.format("rect %d x out of bounds: x=%.2f..%.2f vs %.2f..%.2f", i, r.x, r.x + r.width, parchLeft, parchRight)
                )
                assert.is_true(
                    r.y >= parchTop and (r.y + r.height) <= parchBottom,
                    string.format("rect %d y out of bounds: y=%.2f..%.2f vs %.2f..%.2f", i, r.y, r.y + r.height, parchTop, parchBottom)
                )
                for j = i + 1, #rects do
                    assert.is_false(rectsOverlap(r, rects[j]), string.format("rects %d and %d overlap", i, j))
                end
            end
        end)
    end)

    describe("2-Tab Localized LedgerOverlay & All 9 Categories", function()
        it("displays all 9 active categories with valid icons and localizes every Ledger/Levies string", function()
            local rows = LedgerOverlay.buildSnapshot(LedgerController)
            assert.are.equal(18, #rows)

            local seenCats = {}
            for _, row in ipairs(rows) do
                seenCats[row.category] = true
                assert.is_string(row.iconPath)
                assert.is_not_nil(love.filesystem.getInfo(row.iconPath))
            end
            for _, cat in ipairs({ "grain", "flour", "bread", "meat", "apples", "cheese", "ale", "timber", "stone" }) do
                assert.is_true(seenCats[cat], "Missing category in LedgerOverlay snapshot: " .. cat)
            end

            -- Verify game.lua keyboard routing: 1 -> ledger, 2 -> levies, Tab -> cycle, 3 -> ignored
            local game = require("states.game")
            _G.loaded = true
            LedgerOverlay.setVisible(true)
            LedgerOverlay.setTab("ledger")
            game:keypressed("2", "2", false)
            assert.are.equal("levies", LedgerOverlay.getTab())
            game:keypressed("3", "3", false)
            assert.are.equal("levies", LedgerOverlay.getTab())
            game:keypressed("1", "1", false)
            assert.are.equal("ledger", LedgerOverlay.getTab())
            game:keypressed("tab", "tab", false)
            assert.are.equal("levies", LedgerOverlay.getTab())

            -- Verify draw() outputs localized Portuguese text in Ledger, Levies, and alert pill
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())
            FeudalLevyController.scheduleLevy({
                label = "Tributo Real (Ano 1001)",
                gold = 20,
                variantId = "rye",
                amount = 5,
                monthsDue = 1,
                penalty = 2,
            })

            local printed = {}
            local origGfx = love.graphics
            love.graphics = {
                getHeight = function() return 900 end,
                getScissor = function() return nil end,
                setScissor = function() end,
                translate = function() end,
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                rectangle = function() end,
                getFont = function() return { getWidth = function(_, s) return #tostring(s) * 7 end } end,
                print = function(txt) printed[#printed + 1] = tostring(txt) end,
                printf = function(txt) printed[#printed + 1] = tostring(txt) end,
                draw = function() end,
            }

            _G.testMode = false
            -- Alert pill when closed
            LedgerOverlay.setVisible(false)
            LedgerOverlay.draw()
            -- Ledger tab when open
            LedgerOverlay.setVisible(true)
            LedgerOverlay.setTab("ledger")
            LedgerOverlay.draw()
            -- Levies tab when open
            LedgerOverlay.setTab("levies")
            LedgerOverlay.draw()
            love.graphics = origGfx

            local blob = table.concat(printed, "\n")
            assert.is_truthy(blob:find("Tributo Vence no Próximo Mês!", 1, true))
            assert.is_truthy(blob:find("Livro-Razão Econômico (L)", 1, true))
            assert.is_truthy(blob:find("1: Razão", 1, true))
            assert.is_truthy(blob:find("2: Tributos", 1, true))
            assert.is_truthy(blob:find("Trigo Fino", 1, true))
            assert.is_truthy(blob:find("Carne de Caça", 1, true))
            assert.is_truthy(blob:find("Maçãs do Pomar", 1, true))
            assert.is_truthy(blob:find("Queijo da Fazenda", 1, true))
            assert.is_truthy(blob:find("Pedra Bruta", 1, true))
            assert.is_truthy(blob:find("Produtividade:", 1, true))
            assert.is_truthy(blob:find("Cumprir", 1, true))
        end)
    end)

    describe("HUD Discoverability: Slot-9 ActionBar Button, Badge & Keep Levies Shortcut", function()
        it("toggles LedgerOverlay from main slot-9 button and draws live active-levy badge", function()
            local mainGroup = ActionBar.groups["main"]
            assert.is_not_nil(mainGroup)
            local slot9 = mainGroup[9]
            assert.is_not_nil(slot9)
            assert.are.equal(ActionBar.ledgerButton, slot9)

            assert.is_false(LedgerOverlay.isVisible())
            ActionBar:activateButton(9)
            assert.is_true(LedgerOverlay.isVisible())
            ActionBar:activateButton(9)
            assert.is_false(LedgerOverlay.isVisible())

            -- Verify slot-9 badge draws when active levies > 0
            FeudalLevyController.scheduleLevy({ gold = 25, monthsDue = 3, penalty = 2 })
            slot9.background.OnMouseEnter(slot9.background)

            local circles = 0
            local printed = {}
            local origGfx = love.graphics
            love.graphics = {
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                setFont = function() end,
                draw = function() end,
                circle = function() circles = circles + 1 end,
                print = function(txt) printed[#printed + 1] = tostring(txt) end,
                printf = function(txt) printed[#printed + 1] = tostring(txt) end,
            }
            loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
            ActionBar:showGroup("main", nil, true)
            ActionBar:draw()
            love.graphics = origGfx

            assert.are.equal(2, circles) -- fill + outline
            assert.are.equal("1", printed[1])
        end)

        it("opens LedgerOverlay directly to Levies from Keep shortcut without overlapping Keep readouts", function()
            ActionBar:switchMode("keep_tax")
            assert.are.equal(states.STATE_KEEP_TAX, loveframes.GetState())
            assert.is_not_nil(keepTax.leviesButton)
            assert.are.equal("Royal Levies", keepTax.leviesButton:GetText())

            FeudalLevyController.scheduleLevy({ gold = 30, monthsDue = 2, penalty = 2 })
            ActionBar:switchMode("keep_tax")
            assert.are.equal("Royal Levies (1)", keepTax.leviesButton:GetText())

            -- Non-overlapping check against Keep population/gold/slider texts
            local btnRect = widgetRect(keepTax.leviesButton)
            local popRect = { x = keepTax.population:GetX(), y = keepTax.population:GetY(), width = 40, height = 16 }
            local goldRect = { x = keepTax.gold:GetX(), y = keepTax.gold:GetY(), width = 40, height = 16 }
            local rightTextRect = { x = keepTax.tax:GetX(), y = keepTax.tax:GetY(), width = 120, height = 20 }
            assert.is_false(rectsOverlap(btnRect, popRect))
            assert.is_false(rectsOverlap(btnRect, goldRect))
            assert.is_false(rectsOverlap(btnRect, rightTextRect))

            -- Portuguese label check
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())
            keepTax.refreshLeviesButton()
            assert.are.equal("Tributos Reais (1)", keepTax.leviesButton:GetText())

            -- Clicking Keep Royal Levies shortcut opens LedgerOverlay directly to "levies"
            LedgerOverlay.setVisible(false)
            LedgerOverlay.setTab("ledger")
            keepTax.leviesButton:OnClick()
            assert.is_true(LedgerOverlay.isVisible())
            assert.are.equal("levies", LedgerOverlay.getTab())
        end)
    end)
end)
