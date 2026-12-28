local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")
local EconomyConfig = require("objects.Economy.EconomyConfig")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local LedgerController = require("objects.Controllers.LedgerController")
local LanguageController = require("objects.Controllers.LanguageController")
local TimeController = require("objects.Controllers.TimeController")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")

local MARKET_MOCKED_MODULES = {
    "libraries.loveframes",
    "states.ui.action_bar_frames",
    "states.ui.ActionBar",
    "states.ui.market.market_trade_main",
    "states.ui.ActionBarButton",
    "states.ui.stockpile.stockpile_goods",
    "states.ui.armoury.armoury_ui",
    "states.ui.market.market_trade",
}

local function makeWidget(kind, createdImages)
    local w = {
        kind = kind,
        visible = true,
        color = { 1, 1, 1, 1 },
        scaleX = 1,
        scaleY = 1,
        x = 0,
        y = 0,
        image = nil,
        text = nil,
        tooltip = nil,
    }
    function w:SetState(s) self.state = s end
    function w:SetImage(img) self.image = img end
    function w:GetImageWidth() return self.image and self.image:getWidth() or 40 end
    function w:SetScaleX(sx) self.scaleX = sx end
    function w:GetScaleX() return self.scaleX end
    function w:SetScaleY(sy) self.scaleY = sy end
    function w:SetPos(x, y) self.x, self.y = x, y end
    function w:SetVisible(v) self.visible = v end
    function w:SetColor(r, g, b_, a) self.color = { r, g, b_, a } end
    function w:SetFont(f) self.font = f end
    function w:SetText(t) self.text = t end
    function w:SetShadow(s) self.shadow = s end
    function w:setTooltip(t) self.tooltip = t end
    if kind == "image" then
        createdImages[#createdImages + 1] = w
    end
    return w
end

local function makeMockStore(stateBucketKey, capacity)
    return {
        capacity = capacity or 100,
        stored = 0,
        list = { true },
        store = function(self, item)
            if self.stored >= self.capacity then
                return false
            end
            self.stored = self.stored + 1
            _G.state[stateBucketKey][item] = (_G.state[stateBucketKey][item] or 0) + 1
            return true
        end,
        take = function(self, item, amount)
            local qty = amount or 1
            local have = _G.state[stateBucketKey][item] or 0
            if have < qty then
                return false
            end
            _G.state[stateBucketKey][item] = have - qty
            self.stored = math.max(0, self.stored - qty)
            return true
        end,
    }
end

describe("Phase 2: EconomySync Physical <-> Ledger Sync & Full Economy Localization", function()
    local savedState
    local savedLedger
    local savedStockpile
    local savedFoodpile
    local savedWeaponpile
    local savedCampfire
    local savedBuildStart
    local savedFreeBuildings
    local savedBuildingManager
    local savedBus
    local savedFx
    local savedPlaySpeech
    local savedPlayInterfaceSfx
    local savedMissionController
    local savedNewImage
    local savedCurrentLangGlobal
    local savedLangCur
    local savedLangAll
    local savedLangLines
    local savedMarketModules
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
        savedState = _G.state
        savedLedger = _G.LedgerController
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedWeaponpile = _G.weaponpile
        savedCampfire = _G.campfire
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedFreeBuildings = _G.BuildController and _G.BuildController.freeBuildings
        savedBuildingManager = _G.BuildingManager
        savedBus = _G.bus
        savedFx = _G.fx
        savedPlaySpeech = _G.playSpeech
        savedPlayInterfaceSfx = _G.playInterfaceSfx
        savedMissionController = _G.MissionController
        savedNewImage = love.graphics.newImage
        savedCurrentLangGlobal = _G.currentLang
        savedLangCur = LanguageController.currentLanguage
        savedLangAll = LanguageController.allTranslations
        savedLangLines = LanguageController.lines
        savedMarketModules = nil
        createdStates = {}

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        TimeController:initialize()
        _G.currentLang = "ENG"
        LanguageController:initialize()
        LanguageController:loadLanguage()
    end)

    after_each(function()
        if savedMarketModules then
            for _, name in ipairs(MARKET_MOCKED_MODULES) do
                package.loaded[name] = savedMarketModules[name]
            end
        end
        for i = #createdStates, 1, -1 do
            local s = createdStates[i]
            if s and s.destroy then
                pcall(s.destroy, s)
            end
        end
        createdStates = {}

        love.graphics.newImage = savedNewImage
        _G.state = savedState
        _G.LedgerController = savedLedger
        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.weaponpile = savedWeaponpile
        _G.campfire = savedCampfire
        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
            _G.BuildController.freeBuildings = savedFreeBuildings
        end
        _G.BuildingManager = savedBuildingManager
        _G.bus = savedBus
        _G.fx = savedFx
        _G.playSpeech = savedPlaySpeech
        _G.playInterfaceSfx = savedPlayInterfaceSfx
        _G.MissionController = savedMissionController
        _G.currentLang = savedCurrentLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.allTranslations = savedLangAll
        LanguageController.lines = savedLangLines

        EconomyConfig.reset()
        VariantRegistry.reset(false)
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        TimeController:initialize()
    end)

    describe("Market buy/sell sync", function()
        it("maps Classic Market buys/sells into LedgerController and treats non-ledger goods as no-ops", function()
            assert.is_true(EconomySync.syncMarketBuy("wood", 5, LedgerController))
            assert.are.equal(5, LedgerController:getBalance("pine_timber"))

            assert.is_true(EconomySync.syncMarketBuy("bread", 4, LedgerController))
            assert.are.equal(4, LedgerController:getBalance("rye_bread"))

            -- Non-ledger goods are safe no-ops
            assert.is_true(EconomySync.syncMarketBuy("iron", 10, LedgerController))
            assert.is_true(EconomySync.syncMarketSell("tar", 10, LedgerController))
            assert.is_true(EconomySync.syncMarketBuy("bow", 5, LedgerController))

            -- Lowest-value priority when selling bread across multiple variants
            assert.is_true(LedgerController:deposit("white_bread", 6))
            assert.is_true(EconomySync.syncMarketSell("bread", 7, LedgerController))
            assert.are.equal(0, LedgerController:getBalance("rye_bread"))
            assert.are.equal(3, LedgerController:getBalance("white_bread"))

            -- Legacy save with empty ledger never errors on sell
            assert.is_true(EconomySync.syncMarketSell("stone", 10, LedgerController))
            assert.are.equal(0, LedgerController:getCategoryTotal("stone"))
        end)

        it("syncs LedgerController on live Market UI buy and sell clicks", function()
            savedMarketModules = {}
            for _, name in ipairs(MARKET_MOCKED_MODULES) do
                savedMarketModules[name] = package.loaded[name]
                package.loaded[name] = nil
            end

            local createdImages = {}
            love.graphics.newImage = function(path)
                return {
                    path = path,
                    getWidth = function() return 40 end,
                    getHeight = function() return 40 end,
                }
            end
            _G.bus = { on = function() end, emit = function() end }
            _G.fx = { drawbridge_control = "drawbridge_control" }
            _G.playSpeech = function() end
            _G.playInterfaceSfx = function() end
            _G.MissionController = {
                getLockedTradeFood = function() return {} end,
                getLockedTradeResources = function() return {} end,
                getLockedTradeWeapons = function() return {} end,
            }
            _G.state = {
                gold = 1000,
                food = { meat = 0, cheese = 0, apples = 0, bread = 0 },
                resources = { wood = 0, stone = 0, wheat = 0, tar = 0, ale = 0, iron = 0, hop = 0, flour = 0 },
                weapons = { bow = 0, crossbow = 0, spear = 0, mace = 0, sword = 0, pike = 0, leatherArmor = 0, shield = 0 },
            }
            _G.foodpile = makeMockStore("food", 100)
            _G.stockpile = makeMockStore("resources", 100)
            _G.weaponpile = makeMockStore("weapons", 100)

            local ActionBarButton = {}
            function ActionBarButton:new()
                return {
                    background = makeWidget("image", createdImages),
                    foreground = makeWidget("image", createdImages),
                    setOnClick = function() end,
                    show = function() end,
                    hide = function() end,
                }
            end
            package.loaded["libraries.loveframes"] = {
                Create = function(kind) return makeWidget(kind, createdImages) end,
                font_times_new_normal_large = "font",
            }
            package.loaded["states.ui.action_bar_frames"] = {
                frFull = { x = 0, y = 0, width = 1000, height = 200 },
            }
            package.loaded["states.ui.ActionBar"] = {
                element = { scalex = 1 },
                registerGroup = function() end,
                switchMode = function() end,
                updateStockpileResourcesCount = function() end,
                updateGoldCount = function() end,
            }
            package.loaded["states.ui.market.market_trade_main"] = { name = 2 }
            package.loaded["states.ui.ActionBarButton"] = ActionBarButton
            package.loaded["states.ui.stockpile.stockpile_goods"] = { good = nil }
            package.loaded["states.ui.armoury.armoury_ui"] = { good = nil }

            local mod = require("states.ui.market.market_trade")
            local switchTradeGroup = mod[1]
            local function findBtn(path)
                for _, w in ipairs(createdImages) do
                    if w.image and w.image.path == path then
                        return w
                    end
                end
                error("Missing widget: " .. path)
            end

            local buyBtn = findBtn("assets/ui/market_Buy_Button.png")
            local sellBtn = findBtn("assets/ui/market_Sell_Button.png")

            -- Buy 5 wheat -> physical resources.wheat == 5 AND ledger rye == 5
            switchTradeGroup(2)
            findBtn("assets/ui/goods/wheatIcon.png"):OnClick()
            buyBtn:OnClick()
            assert.are.equal(5, _G.state.resources.wheat)
            assert.are.equal(5, LedgerController:getBalance("rye"))

            -- Deposit 3 fine_wheat and sell 5 wheat -> consumes 5 rye (lowest value) leaving 3 fine_wheat
            assert.is_true(LedgerController:deposit("fine_wheat", 3))
            sellBtn:OnClick()
            assert.are.equal(0, _G.state.resources.wheat)
            assert.are.equal(0, LedgerController:getBalance("rye"))
            assert.are.equal(3, LedgerController:getBalance("fine_wheat"))

            -- Buy 5 bread -> physical food.bread == 5 AND ledger rye_bread == 5
            switchTradeGroup(1)
            findBtn("assets/ui/goods/breadIcon.png"):OnClick()
            buyBtn:OnClick()
            assert.are.equal(5, _G.state.food.bread)
            assert.are.equal(5, LedgerController:getBalance("rye_bread"))
        end)
    end)

    describe("Fief trade & Royal Levy physical <-> ledger sync", function()
        it("syncs real Stockpile and Granary on fief buy/sell and rolls back cleanly when storage is full", function()
            local s = newTestState()
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = true

            local sp = Stockpile:new(10, 10)
            local gr = Granary:new(20, 10)
            assert.is_not_nil(sp)
            assert.is_not_nil(gr)
            s.gold = 500

            -- Buy 5 fine_wheat from Wheatvale -> physical wheat == 5, ledger fine_wheat == 5
            local okBuy, buyReceipt = FiefTradeNetwork.executeOrder("vale_do_trigo", "fine_wheat", "buy", 5, s, LedgerController)
            assert.is_true(okBuy)
            assert.are.equal(5, s.resources.wheat)
            assert.are.equal(5, LedgerController:getBalance("fine_wheat"))
            assert.are.equal(500 - buyReceipt.totalPrice, s.gold)

            -- Buy 4 white_bread from Golden Abbey -> physical bread == 4, ledger white_bread == 4
            local okBread, breadReceipt = FiefTradeNetwork.executeOrder("abadia_dourada", "white_bread", "buy", 4, s, LedgerController)
            assert.is_true(okBread)
            assert.are.equal(4, s.food.bread)
            assert.are.equal(4, LedgerController:getBalance("white_bread"))
            assert.are.equal(500 - buyReceipt.totalPrice - breadReceipt.totalPrice, s.gold)

            -- Sell 3 fine_wheat to Golden Abbey -> physical wheat == 2, ledger fine_wheat == 2
            local okSell = FiefTradeNetwork.executeOrder("abadia_dourada", "fine_wheat", "sell", 3, s, LedgerController)
            assert.is_true(okSell)
            assert.are.equal(2, s.resources.wheat)
            assert.are.equal(2, LedgerController:getBalance("fine_wheat"))

            -- Fill remaining 3 stockpile slots with wood, stone, hop; stone pile holds 48 max so 47 room left.
            assert.is_true(_G.stockpile:store("wood", 1))
            assert.is_true(_G.stockpile:store("stone", 1))
            assert.is_true(_G.stockpile:store("hop", 1))

            s.gold = 2000
            local goldBeforeFull = s.gold
            local fiefRyeBefore = FiefTradeNetwork.getFief("vale_do_trigo").stock.rye
            FiefTradeNetwork.deserialize({
                fiefs = {
                    porto_cinza = {
                        stock = { ashlar_stone = 60 },
                        priceModifier = 1.0,
                    },
                },
            })
            local okFull, errFull = FiefTradeNetwork.executeOrder("porto_cinza", "ashlar_stone", "buy", 50, s, LedgerController)
            assert.is_false(okFull)
            assert.are.equal("storage_full", errFull)
            assert.are.equal(1, s.resources.stone)
            assert.are.equal(0, LedgerController:getBalance("ashlar_stone"))
            assert.are.equal(goldBeforeFull, s.gold)
            assert.are.equal(60, FiefTradeNetwork.getFief("porto_cinza").stock.ashlar_stone)
            assert.are.equal(fiefRyeBefore, FiefTradeNetwork.getFief("vale_do_trigo").stock.rye)

            destroyTestState(s)
        end)

        it("deducts both physical and ledger goods on FeudalLevyController.fulfillLevy and handles partial physical saves", function()
            local s = newTestState()
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = true

            Stockpile:new(10, 10)
            Granary:new(20, 10)
            s.gold = 300

            assert.is_true(_G.stockpile:store("wheat", 8))
            assert.is_true(LedgerController:deposit("rye", 8))
            assert.is_true(_G.foodpile:store("bread", 2))
            assert.is_true(LedgerController:deposit("rye_bread", 5))

            local grainLevy = FeudalLevyController.scheduleLevy({
                gold = 40,
                variantId = "rye",
                amount = 6,
                monthsDue = 3,
                penalty = 2,
            })
            assert.is_true(FeudalLevyController.fulfillLevy(grainLevy.id, s, LedgerController))
            assert.are.equal(260, s.gold)
            assert.are.equal(2, LedgerController:getBalance("rye"))
            assert.are.equal(2, s.resources.wheat)

            -- Legacy/desynced case: ledger has 5 rye_bread, physical granary only has 2 bread -> drains 2 physical and fulfills cleanly
            local breadLevy = FeudalLevyController.scheduleLevy({
                gold = 10,
                variantId = "rye_bread",
                amount = 5,
                monthsDue = 3,
                penalty = 2,
            })
            assert.is_true(FeudalLevyController.fulfillLevy(breadLevy.id, s, LedgerController))
            assert.are.equal(250, s.gold)
            assert.are.equal(0, LedgerController:getBalance("rye_bread"))
            assert.are.equal(0, s.food.bread)

            destroyTestState(s)
        end)

        it("keeps headless synthetic state tests isolated when no physical storage is active", function()
            local simState = { gold = 100 }
            local okTrade = FiefTradeNetwork.executeOrder("vale_do_trigo", "rye", "buy", 5, simState, LedgerController)
            assert.is_true(okTrade)
            assert.are.equal(5, LedgerController:getBalance("rye"))

            local levy = FeudalLevyController.scheduleLevy({ gold = 20, variantId = "rye", amount = 5, monthsDue = 2 })
            assert.is_true(FeudalLevyController.fulfillLevy(levy.id, simState, LedgerController))
            assert.are.equal(0, LedgerController:getBalance("rye"))
        end)
    end)

    describe("Construction spend sync", function()
        it("syncs LedgerController on BuildController:purchaseBuilding, Keep upgrades, and purchaseHouseUpgrade", function()
            local s = newTestState()
            _G.campfire = { peasants = 0, maxPeasants = 0 }
            _G.BuildController.start = false
            _G.BuildController.freeBuildings = false
            Stockpile:new(10, 10)

            assert.is_true(_G.stockpile:store("wood", 60))
            assert.is_true(_G.stockpile:store("stone", 60))
            assert.is_true(LedgerController:depositBatch({
                pine_timber = 40,
                oak_timber = 20,
                fieldstone = 40,
                ashlar_stone = 20,
            }))

            -- Free starter WoodcutterHut spends 0 physical and 0 ledger
            local savedCount = _G.BuildingManager.count
            local woodcutterCount = 0
            _G.BuildingManager.count = function(_, name)
                if name == "WoodcutterHut" then
                    return woodcutterCount
                end
                return savedCount(_G.BuildingManager, name)
            end
            assert.is_true(_G.BuildController:purchaseBuilding("WoodcutterHut"))
            assert.are.equal(60, s.resources.wood)
            assert.are.equal(60, LedgerController:getCategoryTotal("timber"))

            -- Second WoodcutterHut costs 3 wood -> deducts 3 physical wood and 3 pine_timber (lowest value)
            woodcutterCount = 1
            assert.is_true(_G.BuildController:purchaseBuilding("WoodcutterHut"))
            assert.are.equal(57, s.resources.wood)
            assert.are.equal(37, LedgerController:getBalance("pine_timber"))
            assert.are.equal(20, LedgerController:getBalance("oak_timber"))

            -- WoodenKeep upgrade costs 50 wood -> consumes remaining 37 pine_timber + 13 oak_timber
            assert.is_true(_G.BuildController:purchaseBuilding("WoodenKeep"))
            assert.are.equal(7, s.resources.wood)
            assert.are.equal(0, LedgerController:getBalance("pine_timber"))
            assert.are.equal(7, LedgerController:getBalance("oak_timber"))

            -- House upgrade costs 5 wood -> consumes 5 oak_timber
            _G.BuildController:purchaseHouseUpgrade()
            assert.are.equal(2, s.resources.wood)
            assert.are.equal(2, LedgerController:getBalance("oak_timber"))

            -- Stockpile costs 5 stone -> consumes 5 fieldstone
            assert.is_true(_G.BuildController:purchaseBuilding("Stockpile"))
            assert.are.equal(55, s.resources.stone)
            assert.are.equal(35, LedgerController:getBalance("fieldstone"))
            assert.are.equal(20, LedgerController:getBalance("ashlar_stone"))

            _G.BuildingManager.count = savedCount
            destroyTestState(s)
        end)
    end)

    describe("Full Economy Localization (ENG vs POR)", function()
        it("switches fief names, variants, categories, biomes, and levy labels cleanly without changing save IDs", function()
            _G.currentLang = "ENG"
            LanguageController:initialize()
            LanguageController:loadLanguage()

            assert.are.equal("Wheatvale", FiefTradeNetwork.getFief("vale_do_trigo").name)
            assert.are.equal("Golden Abbey", FiefTradeNetwork.getFief("abadia_dourada").name)
            assert.are.equal("Greyport", FiefTradeNetwork.getFief("porto_cinza").name)
            assert.are.equal("Fine Wheat", EconomyText.variantName("fine_wheat"))
            assert.are.equal("Hardtack", EconomyText.variantName("hardtack"))
            assert.are.equal("Spiced Ale", EconomyText.variantName("spiced_ale"))
            assert.are.equal("Timber", EconomyText.categoryName("timber"))
            assert.are.equal("River Valley", EconomyText.biomeName("river_valley"))
            assert.are.equal("Stockpile or Granary is full", EconomyText.errorMessage("storage_full"))

            TimeController:setCurrentDate(6, 1002)
            local engLevy = TimeController:maybeScheduleLevy()
            assert.is_not_nil(engLevy)
            assert.are.equal("Royal Levy (Year 1002)", engLevy.label)

            -- Perform a trade in ENG and serialize
            local simState = { gold = 500 }
            assert.is_true(FiefTradeNetwork.executeOrder("vale_do_trigo", "rye", "buy", 5, simState, LedgerController))
            local savedFiefs = FiefTradeNetwork.serialize()

            -- Switch to Portuguese
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())

            assert.are.equal("Vale do Trigo", FiefTradeNetwork.getFief("vale_do_trigo").name)
            assert.are.equal("Abadia Dourada", FiefTradeNetwork.getFief("abadia_dourada").name)
            assert.are.equal("Porto Cinza", FiefTradeNetwork.getFief("porto_cinza").name)
            assert.are.equal("Trigo Fino", EconomyText.variantName("fine_wheat"))
            assert.are.equal("Biscoito Duro", EconomyText.variantName("hardtack"))
            assert.are.equal("Cerveja Temperada", EconomyText.variantName("spiced_ale"))
            assert.are.equal("Madeira", EconomyText.categoryName("timber"))
            assert.are.equal("Vale Fluvial", EconomyText.biomeName("river_valley"))
            assert.are.equal("Depósito ou Celeiro cheio", EconomyText.errorMessage("storage_full"))
            assert.are.equal("Clique para escolher pão ou biscoito", LanguageController.lines.objects.hoverText.bakery)
            assert.are.equal("Clique para escolher cerveja comum ou temperada", LanguageController.lines.objects.hoverText.brewery)
            assert.are.equal("Clique para gerenciar colheitas e pousio", LanguageController.lines.objects.hoverText.wheatFarm)

            -- Verify all 18 active variants, 9 categories, 4 biomes, and 3 fiefs have non-empty strings in both locales
            for _, cat in ipairs(VariantRegistry.getCategories()) do
                local catText = EconomyText.categoryName(cat)
                assert.is_string(catText)
                assert.is_true(catText ~= "" and catText ~= cat)
                for _, v in ipairs(VariantRegistry.getVariantsByCategory(cat)) do
                    local varText = EconomyText.variantName(v.id)
                    assert.is_string(varText)
                    assert.is_true(varText ~= "" and varText ~= v.id)
                end
            end
            for _, biomeId in ipairs({ "grasslands", "river_valley", "highlands", "marshland" }) do
                local bText = EconomyText.biomeName(biomeId)
                assert.is_string(bText)
                assert.is_true(bText ~= "" and bText ~= biomeId)
            end

            -- Save compatibility: deserializing ENG save under POR preserves IDs and stock while rendering POR names
            FiefTradeNetwork.deserialize(savedFiefs)
            local restored = FiefTradeNetwork.getFief("vale_do_trigo")
            assert.are.equal("vale_do_trigo", restored.id)
            assert.are.equal("Vale do Trigo", restored.name)
            assert.are.equal(55, restored.stock.rye)

            -- Scheduled levy in POR formats Portuguese label
            FeudalLevyController.reset()
            TimeController:setCurrentDate(12, 1003)
            local porLevy = TimeController:maybeScheduleLevy()
            assert.is_not_nil(porLevy)
            assert.are.equal("Tributo Real (Ano 1003)", porLevy.label)
        end)
    end)
end)
