local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local LedgerController = require("objects.Controllers.LedgerController")
local LanguageController = require("objects.Controllers.LanguageController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
local MarketFiefTrade

describe("Phase 3: FiefTradeNetwork UI Wiring in MarketFiefTrade & 2-Tab LedgerOverlay", function()
    local savedBuildingManager
    local savedState
    local savedLedger
    local savedLangCur
    local savedLangAll
    local savedLangLines
    local savedCurrentLangGlobal

    before_each(function()
        MarketFiefTrade = require("states.ui.market.market_fief_trade")
        savedBuildingManager = _G.BuildingManager
        savedState = _G.state
        savedLedger = _G.LedgerController
        savedCurrentLangGlobal = _G.currentLang
        savedLangCur = LanguageController.currentLanguage
        savedLangAll = LanguageController.allTranslations
        savedLangLines = LanguageController.lines

        _G.currentLang = "ENG"
        LanguageController:initialize()
        LanguageController:loadLanguage()

        VariantRegistry.reset(false)
        FiefTradeNetwork.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.statusMessage = nil
        MarketFiefTrade.reset()
    end)

    after_each(function()
        _G.BuildingManager = savedBuildingManager
        _G.state = savedState
        _G.LedgerController = savedLedger
        _G.currentLang = savedCurrentLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.allTranslations = savedLangAll
        LanguageController.lines = savedLangLines

        VariantRegistry.reset(false)
        FiefTradeNetwork.reset()
        LedgerController:initialize()
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.statusMessage = nil
        MarketFiefTrade.reset()
    end)

    it("builds accurate trade snapshots across all 3 fiefs including player-held variants", function()
        _G.BuildingManager = {
            count = function(_, cls) return cls == "Market" and 1 or 0 end,
        }
        local simState = { gold = 500 }
        assert.is_true(LedgerController:deposit("white_bread", 10))

        local expectedNames = {
            vale_do_trigo = "Wheatvale",
            abadia_dourada = "Golden Abbey",
            porto_cinza = "Greyport",
        }
        local fiefIds = { "vale_do_trigo", "abadia_dourada", "porto_cinza" }
        for _, fiefId in ipairs(fiefIds) do
            local snap = MarketFiefTrade.buildTradeSnapshot(fiefId, simState, LedgerController)
            assert.are.equal(3, #snap.fiefs)
            assert.are.equal(fiefId, snap.selectedFief.id)
            assert.are.equal(expectedNames[fiefId], snap.selectedFief.name)
            assert.is_true(snap.marketBuilt)
            assert.are.equal(500, snap.gold)
            assert.is_true(#snap.rows > 0)
            assert.is_true(#snap.visibleRows <= MarketFiefTrade.ROWS_PER_PAGE)

            local foundWhiteBread = false
            for _, row in ipairs(snap.rows) do
                local expectedBuy = FiefTradeNetwork.getUnitPrice(fiefId, row.variantId, "buy")
                local expectedSell = FiefTradeNetwork.getUnitPrice(fiefId, row.variantId, "sell")
                assert.are.equal(expectedBuy, row.buyPrice)
                assert.are.equal(expectedSell, row.sellPrice)
                if row.variantId == "white_bread" then
                    foundWhiteBread = true
                    assert.are.equal(10, row.playerBalance)
                    assert.is_true(row.canSell5)
                end
            end
            assert.is_true(foundWhiteBread)
        end
    end)

    it("gates trade behind a built Market and executes buy/sell 5 orders atomically via MarketFiefTrade", function()
        local marketCount = 0
        _G.BuildingManager = {
            count = function(_, cls) return cls == "Market" and marketCount or 0 end,
        }
        local simState = { gold = 200 }

        -- Blocked when no Market exists
        local snapNoMarket = MarketFiefTrade.buildTradeSnapshot("vale_do_trigo", simState, LedgerController)
        assert.is_false(snapNoMarket.marketBuilt)
        for _, row in ipairs(snapNoMarket.rows) do
            assert.is_false(row.canBuy5)
            assert.is_false(row.canSell5)
        end

        local okBlocked, errBlocked = MarketFiefTrade.handleAction({
            type = "trade",
            fiefId = "vale_do_trigo",
            variantId = "rye",
            side = "buy",
            quantity = 5,
        }, simState, LedgerController)
        assert.is_false(okBlocked)
        assert.are.equal("market_required", errBlocked)
        assert.are.equal("Build a Market to trade", MarketFiefTrade.statusMessage)
        assert.are.equal(200, simState.gold)
        assert.are.equal(0, LedgerController:getBalance("rye"))

        -- Build a Market -> buying 5 rye succeeds
        marketCount = 1
        local buyPrice = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "rye", "buy")
        local initialStock = FiefTradeNetwork.getFief("vale_do_trigo").stock.rye

        local okBuy, buyReceipt = MarketFiefTrade.handleAction({
            type = "trade",
            fiefId = "vale_do_trigo",
            variantId = "rye",
            side = "buy",
            quantity = 5,
        }, simState, LedgerController)
        assert.is_true(okBuy)
        assert.are.equal(5 * buyPrice, buyReceipt.totalPrice)
        assert.are.equal(200 - (5 * buyPrice), simState.gold)
        assert.are.equal(5, LedgerController:getBalance("rye"))
        assert.are.equal(initialStock - 5, FiefTradeNetwork.getFief("vale_do_trigo").stock.rye)

        -- Switch to Abadia Dourada via handleAction and sell 5 rye
        assert.is_true(MarketFiefTrade.handleAction({ type = "select_fief", fiefId = "abadia_dourada" }))
        assert.are.equal("abadia_dourada", MarketFiefTrade.selectedFiefId)

        local goldBeforeSell = simState.gold
        local abadiaInitialRye = FiefTradeNetwork.getFief("abadia_dourada").stock.rye
        local sellPrice = FiefTradeNetwork.getUnitPrice("abadia_dourada", "rye", "sell")

        local okSell, sellReceipt = MarketFiefTrade.handleAction({
            type = "trade",
            fiefId = "abadia_dourada",
            variantId = "rye",
            side = "sell",
            quantity = 5,
        }, simState, LedgerController)
        assert.is_true(okSell)
        assert.are.equal(5 * sellPrice, sellReceipt.totalPrice)
        assert.are.equal(goldBeforeSell + (5 * sellPrice), simState.gold)
        assert.are.equal(0, LedgerController:getBalance("rye"))
        assert.are.equal(abadiaInitialRye + 5, FiefTradeNetwork.getFief("abadia_dourada").stock.rye)
    end)

    it("cycles cleanly across the 2 LedgerOverlay tabs (ledger -> levies -> ledger) and rejects removed trade tab", function()
        assert.are.same({ "ledger", "levies" }, LedgerOverlay.getTabs())
        assert.is_false(LedgerOverlay.setTab("trade"))
        assert.are.equal("ledger", LedgerOverlay.getTab())
        assert.are.equal("levies", LedgerOverlay.cycleTab())
        assert.are.equal("ledger", LedgerOverlay.cycleTab())
    end)
end)
