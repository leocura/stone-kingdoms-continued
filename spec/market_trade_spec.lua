local b = require 'busted'
local assert = require 'luassert'

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local Events = require("objects.Enums.Events")
local goodsPrice = require("objects.Enums.goodsPrices")

local MOCKED_MODULES = {
    "libraries.loveframes",
    "states.ui.action_bar_frames",
    "states.ui.ActionBar",
    "states.ui.market.market_trade_main",
    "states.ui.ActionBarButton",
    "objects.Controllers.LanguageController",
    "states.ui.stockpile.stockpile_goods",
    "states.ui.armoury.armoury_ui",
    "states.ui.market.market_trade",
}

local ALL_GOOD_ICON_PATHS = {
    "assets/ui/goods/woodIcon.png", "assets/ui/goods/stoneIcon.png",
    "assets/ui/goods/wheatIcon.png", "assets/ui/goods/tarIcon.png",
    "assets/ui/goods/aleIcon.png", "assets/ui/goods/ironIcon.png",
    "assets/ui/goods/hopIcon.png", "assets/ui/goods/flourIcon.png",
    "assets/ui/goods/meatIcon.png", "assets/ui/goods/cheeseIcon.png",
    "assets/ui/goods/appleIcon.png", "assets/ui/goods/breadIcon.png",
    "assets/ui/goods/bowIcon.png", "assets/ui/goods/crossbowIcon.png",
    "assets/ui/goods/spearIcon.png", "assets/ui/goods/maceIcon.png",
    "assets/ui/goods/swordIcon.png", "assets/ui/goods/pikeIcon.png",
    "assets/ui/goods/leatherIcon.png", "assets/ui/goods/armorIcon.png",
}

local function makeWidget(kind, createdImages, createdTexts)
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
    elseif kind == "text" then
        createdTexts[#createdTexts + 1] = w
    end
    return w
end

local function makeStore(stateTableKey)
    return {
        capacity = 100,
        stored = 0,
        failTake = false,
        store = function(self, item)
            if self.stored >= self.capacity then return false end
            self.stored = self.stored + 1
            _G.state[stateTableKey][item] = (_G.state[stateTableKey][item] or 0) + 1
            return true
        end,
        take = function(self, item, amount)
            if self.failTake then return false end
            amount = amount or 1
            local have = _G.state[stateTableKey][item] or 0
            if have < amount then return false end
            _G.state[stateTableKey][item] = have - amount
            return true
        end,
    }
end

local function findEvent(emitted, eventType)
    for _, e in ipairs(emitted) do
        if e.event == eventType then
            return e
        end
    end
    return nil
end

local function countEvents(emitted, eventType)
    local count = 0
    for _, e in ipairs(emitted) do
        if e.event == eventType then
            count = count + 1
        end
    end
    return count
end

-- =======================================================================--
describe("market_trade", function()
    local savedModules
    local savedGlobals
    local createdImages, createdTexts
    local emitted, speeches, sfxs
    local groupTypeMarket
    local switchTradeGroup, DisplayCurrentStock
    local incBtn, buyBtn, sellBtn

    local function findImageByPath(path)
        for _, w in ipairs(createdImages) do
            if w.image and w.image.path == path then
                return w
            end
        end
        error("Image widget not found: " .. path)
    end

    before_each(function()
        savedModules = {}
        for _, name in ipairs(MOCKED_MODULES) do
            savedModules[name] = package.loaded[name]
            package.loaded[name] = nil
        end

        savedGlobals = {
            newImage = love.graphics.newImage,
            bus = _G.bus,
            fx = _G.fx,
            playSpeech = _G.playSpeech,
            playInterfaceSfx = _G.playInterfaceSfx,
            MissionController = _G.MissionController,
            state = _G.state,
            foodpile = _G.foodpile,
            stockpile = _G.stockpile,
            weaponpile = _G.weaponpile,
        }

        createdImages, createdTexts = {}, {}
        emitted, speeches, sfxs = {}, {}, {}

        love.graphics.newImage = function(path)
            local width = 40
            if path == "assets/ui/goods/ironIcon.png" then
                width = 43
            elseif path == "assets/ui/goods/hopIcon.png" then
                width = 35
            end
            return {
                path = path,
                getWidth = function() return width end,
                getHeight = function() return 40 end,
            }
        end

        local listeners = {}
        _G.bus = {
            on = function(ev, fn)
                listeners[ev] = listeners[ev] or {}
                listeners[ev][#listeners[ev] + 1] = fn
            end,
            emit = function(ev, ...)
                emitted[#emitted + 1] = { event = ev, args = { ... } }
                for _, fn in ipairs(listeners[ev] or {}) do
                    fn(...)
                end
            end,
        }

        _G.fx = { drawbridge_control = "drawbridge_control" }
        _G.playSpeech = function(s) speeches[#speeches + 1] = s end
        _G.playInterfaceSfx = function(s) sfxs[#sfxs + 1] = s end

        _G.MissionController = {
            lockedFood = { "apple" },
            lockedRes = { "tar" },
            lockedWeapons = { "leather" },
            getLockedTradeFood = function(self) return self.lockedFood end,
            getLockedTradeResources = function(self) return self.lockedRes end,
            getLockedTradeWeapons = function(self) return self.lockedWeapons end,
        }

        _G.state = {
            gold = 1000,
            food = { meat = 0, cheese = 0, apples = 0, bread = 0, wood = 0 },
            resources = {
                wood = 0, stone = 0, wheat = 0, tar = 0,
                ale = 0, iron = 0, hop = 0, flour = 0,
            },
            weapons = {
                bow = 0, crossbow = 0, spear = 0, mace = 0,
                sword = 0, pike = 0, leatherArmor = 0, shield = 0,
            },
        }
        _G.foodpile = makeStore("food")
        _G.stockpile = makeStore("resources")
        _G.weaponpile = makeStore("weapons")

        groupTypeMarket = { name = 2 }
        local actionBar = {
            element = { scalex = 1 },
            registerGroup = function() end,
            switchMode = function() end,
            updateStockpileResourcesCount = function() end,
            updateGoldCount = function() end,
        }
        local ActionBarButton = {}
        function ActionBarButton:new()
            return {
                background = makeWidget("image", createdImages, createdTexts),
                foreground = makeWidget("image", createdImages, createdTexts),
                setOnClick = function() end,
                show = function() end,
                hide = function() end,
            }
        end

        package.loaded["libraries.loveframes"] = {
            Create = function(kind) return makeWidget(kind, createdImages, createdTexts) end,
            font_times_new_normal_large = "font",
        }
        package.loaded["states.ui.action_bar_frames"] = {
            frFull = { x = 0, y = 0, width = 1000, height = 200 },
        }
        package.loaded["states.ui.ActionBar"] = actionBar
        package.loaded["states.ui.market.market_trade_main"] = groupTypeMarket
        package.loaded["states.ui.ActionBarButton"] = ActionBarButton
        package.loaded["objects.Controllers.LanguageController"] = {
            lines = {
                tips = {
                    increaseTradeQuantity = "inc",
                    decreaseTradeQuantity = "dec",
                },
            },
        }
        package.loaded["states.ui.stockpile.stockpile_goods"] = { good = nil }
        package.loaded["states.ui.armoury.armoury_ui"] = { good = nil }

        local mod = require("states.ui.market.market_trade")
        switchTradeGroup, DisplayCurrentStock = mod[1], mod[2]
        incBtn = findImageByPath("assets/ui/goods/tradeIncButton.png")
        buyBtn = findImageByPath("assets/ui/market_Buy_Button.png")
        sellBtn = findImageByPath("assets/ui/market_Sell_Button.png")
    end)

    after_each(function()
        love.graphics.newImage = savedGlobals.newImage
        _G.bus = savedGlobals.bus
        _G.fx = savedGlobals.fx
        _G.playSpeech = savedGlobals.playSpeech
        _G.playInterfaceSfx = savedGlobals.playInterfaceSfx
        _G.MissionController = savedGlobals.MissionController
        _G.state = savedGlobals.state
        _G.foodpile = savedGlobals.foodpile
        _G.stockpile = savedGlobals.stockpile
        _G.weaponpile = savedGlobals.weaponpile

        for _, name in ipairs(MOCKED_MODULES) do
            package.loaded[name] = savedModules[name]
        end
    end)

    it("wires uniform handlers on all 20 good buttons including stoneIconButton", function()
        for _, path in ipairs(ALL_GOOD_ICON_PATHS) do
            local btn = findImageByPath(path)
            assert.is_function(btn.OnMouseEnter)
            assert.is_function(btn.OnMouseDown)
            assert.is_function(btn.OnMouseExit)
            assert.is_function(btn.OnClick)
            btn:OnMouseEnter()
            btn:OnMouseDown()
            btn:OnMouseExit()
            assert.are.equal(path, btn.image.path)
        end

        -- hopIcon should scale against its own frame width, not ironIcon's width
        local hopBtn = findImageByPath("assets/ui/goods/hopIcon.png")
        assert.are.equal(1, hopBtn.scaleX)
    end)

    it("switches category visibility and dims mission-locked goods", function()
        switchTradeGroup(1)
        assert.is_true(findImageByPath("assets/ui/goods/appleIcon.png").visible)
        assert.is_true(findImageByPath("assets/ui/goods/appleIcon.png").disablehover)
        assert.is_false(findImageByPath("assets/ui/goods/woodIcon.png").visible)
        assert.is_false(findImageByPath("assets/ui/goods/bowIcon.png").visible)

        switchTradeGroup(2)
        assert.is_true(findImageByPath("assets/ui/goods/tarIcon.png").visible)
        assert.is_true(findImageByPath("assets/ui/goods/tarIcon.png").disablehover)
        assert.is_false(findImageByPath("assets/ui/goods/appleIcon.png").visible)

        switchTradeGroup(3)
        assert.is_true(findImageByPath("assets/ui/goods/leatherIcon.png").visible)
        assert.is_true(findImageByPath("assets/ui/goods/leatherIcon.png").disablehover)
        assert.is_false(findImageByPath("assets/ui/goods/woodIcon.png").visible)
    end)

    it("resets disablehover and color when a previously locked good is unlocked", function()
        switchTradeGroup(1)
        local appleBtn = findImageByPath("assets/ui/goods/appleIcon.png")
        assert.is_true(appleBtn.disablehover)
        assert.are.same({ 1, 1, 1, 0.5 }, appleBtn.color)

        _G.MissionController.lockedFood = {}
        switchTradeGroup(1)
        assert.is_false(appleBtn.disablehover)
        assert.are.same({ 1, 1, 1, 1 }, appleBtn.color)
    end)

    it("sells partial resource stock in [5, quantity - 1] regardless of other category tables", function()
        switchTradeGroup(2)
        _G.state.gold = 100
        _G.state.resources.wood = 7
        _G.state.food.wood = 0

        findImageByPath("assets/ui/goods/woodIcon.png"):OnClick()
        incBtn:OnClick() -- quantity = 10
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        local expectedGold = 100 + 7 * (goodsPrice.wood.gold / 2)
        assert.are.equal(0, _G.state.resources.wood)
        assert.are.equal(expectedGold, _G.state.gold)
        assert.are.equal(1, #sfxs)
        assert.are.equal(0, #speeches)

        local sellEv = findEvent(emitted, Events.OnMarketSell)
        assert.is_not_nil(sellEv)
        assert.are.equal(7, sellEv.args[1])
        assert.are.equal("wood", sellEv.args[2])
        assert.are.equal(100, sellEv.args[3])
        assert.are.equal(expectedGold, sellEv.args[4])

        local goldEv = findEvent(emitted, Events.OnGoldChanged)
        assert.is_not_nil(goldEv)
        assert.are.equal(100, goldEv.args[1])
        assert.are.equal(expectedGold, goldEv.args[2])
    end)

    it("sells partial food stock in [5, quantity - 1]", function()
        switchTradeGroup(1)
        _G.state.gold = 50
        _G.state.food.meat = 6
        findImageByPath("assets/ui/goods/meatIcon.png"):OnClick()
        incBtn:OnClick() -- quantity = 10
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        assert.are.equal(0, _G.state.food.meat)
        assert.are.equal(50 + 6 * (goodsPrice.meat.gold / 2), _G.state.gold)
        assert.are.equal(1, #sfxs)
        assert.are.equal(6, findEvent(emitted, Events.OnMarketSell).args[1])
    end)

    it("sells partial weapon stock in [5, quantity - 1]", function()
        switchTradeGroup(3)
        _G.state.gold = 200
        _G.state.weapons.bow = 8
        findImageByPath("assets/ui/goods/bowIcon.png"):OnClick()
        incBtn:OnClick() -- quantity = 10
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        assert.are.equal(0, _G.state.weapons.bow)
        assert.are.equal(200 + 8 * (goodsPrice.bow.gold / 2), _G.state.gold)
        assert.are.equal(1, #sfxs)
        assert.are.equal(8, findEvent(emitted, Events.OnMarketSell).args[1])
    end)

    it("sells full requested quantity when stock >= quantity", function()
        switchTradeGroup(2)
        _G.state.gold = 100
        _G.state.resources.stone = 15
        findImageByPath("assets/ui/goods/stoneIcon.png"):OnClick()
        incBtn:OnClick() -- quantity = 10
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        assert.are.equal(5, _G.state.resources.stone)
        assert.are.equal(100 + 10 * (goodsPrice.stone.gold / 2), _G.state.gold)
        assert.are.equal(10, findEvent(emitted, Events.OnMarketSell).args[1])
    end)

    it("plays not_enough_goods and emits no trade events when stock is 0 or take fails", function()
        switchTradeGroup(2)
        _G.state.gold = 100
        _G.state.resources.wood = 0
        findImageByPath("assets/ui/goods/woodIcon.png"):OnClick()
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        assert.are.same({ "not_enough_goods" }, speeches)
        assert.are.equal(0, #sfxs)
        assert.are.equal(0, countEvents(emitted, Events.OnMarketSell))
        assert.are.equal(0, countEvents(emitted, Events.OnGoldChanged))

        -- Simulate desynced pile where state counter > 0 but take returns false
        _G.state.resources.wood = 7
        _G.stockpile.failTake = true
        emitted, speeches, sfxs = {}, {}, {}

        sellBtn:OnClick()

        assert.are.same({ "not_enough_goods" }, speeches)
        assert.are.equal(100, _G.state.gold)
        assert.are.equal(0, countEvents(emitted, Events.OnMarketSell))
        assert.are.equal(0, countEvents(emitted, Events.OnGoldChanged))
    end)

    it("buys full and partial quantities and emits no events when storage is full", function()
        switchTradeGroup(1)
        findImageByPath("assets/ui/goods/meatIcon.png"):OnClick()
        incBtn:OnClick() -- quantity = 10

        -- Full storage: speech only, no gold deducted, no events
        _G.foodpile.capacity = 0
        _G.foodpile.stored = 0
        _G.state.gold = 1000
        emitted, speeches, sfxs = {}, {}, {}

        buyBtn:OnClick()

        assert.are.same({ "granary_full" }, speeches)
        assert.are.equal(1000, _G.state.gold)
        assert.are.equal(0, #sfxs)
        assert.are.equal(0, countEvents(emitted, Events.OnMarketBuy))
        assert.are.equal(0, countEvents(emitted, Events.OnGoldChanged))

        -- Room for 3 out of 10: charges only 3 units and emits bought = 3
        _G.foodpile.capacity = 3
        _G.foodpile.stored = 0
        _G.state.gold = 1000
        emitted, speeches, sfxs = {}, {}, {}

        buyBtn:OnClick()

        local expectedGold = 1000 - 3 * goodsPrice.meat.gold
        assert.are.equal(3, _G.state.food.meat)
        assert.are.equal(expectedGold, _G.state.gold)
        assert.are.equal(1, #sfxs)
        local buyEv = findEvent(emitted, Events.OnMarketBuy)
        assert.is_not_nil(buyEv)
        assert.are.equal(3, buyEv.args[1])
        assert.are.equal("meat", buyEv.args[2])

        -- Insufficient gold: no-op
        _G.foodpile.capacity = 100
        _G.state.gold = 1
        emitted, speeches, sfxs = {}, {}, {}

        buyBtn:OnClick()

        assert.are.equal(1, _G.state.gold)
        assert.are.equal(0, countEvents(emitted, Events.OnMarketBuy))
        assert.are.equal(0, countEvents(emitted, Events.OnGoldChanged))
    end)

    it("updates stock text via DisplayCurrentStock for the active category", function()
        _G.state.resources.wood = 42
        switchTradeGroup(2)
        findImageByPath("assets/ui/goods/woodIcon.png"):OnClick()
        DisplayCurrentStock(2)
        -- currentStock is the 3rd text widget created (priceText, quantityText, currentStock)
        assert.are.equal(42, createdTexts[3].text[2])
    end)
end)
-- =======================================================================--