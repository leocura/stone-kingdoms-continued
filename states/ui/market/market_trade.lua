local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local scale = actionBar.element.scalex
local groupTypeMarket = require("states.ui.market.market_trade_main")
local ActionBarButton = require("states.ui.ActionBarButton")
local backButtonImage = love.graphics.newImage("assets/ui/goods/back_ab_market.png")
local backButtonHover = love.graphics.newImage("assets/ui/goods/back_ab_market_hover.png")
local backButtonA = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_MARKET, 12)
local backButton = loveframes.Create("image")
local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")
local Events = require "objects.Enums.Events"
local goodsPrice = require("objects.Enums.goodsPrices")
local SID = require("objects.Controllers.LanguageController").lines
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")

local good = nil
local goodPrice
local quantity = 5
local price = 5
local dynamicBuyTooltip = ""
local dynamicSellTooltip = ""
local setButtonVisibility

backButton.OnClick = function(self)
    actionBar:switchMode("market")
    good = nil
    setButtonVisibility(false)
end

--QUICK TAB ICONS
local materialButtonImage = love.graphics.newImage("assets/ui/goods/hammer_button_normal.png")
local materialButtonHoverImage = love.graphics.newImage("assets/ui/goods/hammer_button_hover.png")
local materialButtonClickedImage = love.graphics.newImage("assets/ui/goods/hammer_button_clicked.png")
local foodButtonImage = love.graphics.newImage("assets/ui/goods/apple_button_normal.png")
local foodButtonHoverImage = love.graphics.newImage("assets/ui/goods/apple_button_hover.png")
local foodButtonClickedImage = love.graphics.newImage("assets/ui/goods/apple_button_clicked.png")
local weaponButtonImage = love.graphics.newImage("assets/ui/goods/shield_button_normal.png")
local weaponButtonHoverImage = love.graphics.newImage("assets/ui/goods/shield_button_hover.png")
local weaponButtonClickedImage = love.graphics.newImage("assets/ui/goods/shield_button_clicked.png")
local marketBuyButtonImage = love.graphics.newImage("assets/ui/market_Buy_Button.png")
local marketBuyButtonHoverImage = love.graphics.newImage("assets/ui/market_Buy_Button_Hover.png")
local marketSellButtonImage = love.graphics.newImage("assets/ui/market_Sell_Button.png")
local marketSellButtonHoverImage = love.graphics.newImage("assets/ui/market_Sell_Button_Hover.png")

local IncButtonImage = love.graphics.newImage("assets/ui/goods/tradeIncButton.png")
local DecButtonImage = love.graphics.newImage("assets/ui/goods/tradeDecButton.png")
local IncButtonImageHover = love.graphics.newImage("assets/ui/goods/tradeIncButtonHover.png")
local DecButtonImageHover = love.graphics.newImage("assets/ui/goods/tradeDecButtonHover.png")

local ScalesIcon = love.graphics.newImage("assets/ui/goods/scalesIcon.png")
local GoldIcon = love.graphics.newImage("assets/ui/goods/goldIcon.png")

-- GOODS ICONS
local woodIcon = love.graphics.newImage("assets/ui/goods/woodIcon.png")
local hopIcon = love.graphics.newImage("assets/ui/goods/hopIcon.png")
local stoneIcon = love.graphics.newImage("assets/ui/goods/stoneIcon.png")
local ironIcon = love.graphics.newImage("assets/ui/goods/ironIcon.png")
local tarIcon = love.graphics.newImage("assets/ui/goods/tarIcon.png")
local aleIcon = love.graphics.newImage("assets/ui/goods/aleIcon.png")
local wheatIcon = love.graphics.newImage("assets/ui/goods/wheatIcon.png")
local flourIcon = love.graphics.newImage("assets/ui/goods/flourIcon.png")
-- FOOD ICONS
local meatIcon = love.graphics.newImage("assets/ui/goods/meatIcon.png")
local cheeseIcon = love.graphics.newImage("assets/ui/goods/cheeseIcon.png")
local appleIcon = love.graphics.newImage("assets/ui/goods/appleIcon.png")
local breadIcon = love.graphics.newImage("assets/ui/goods/breadIcon.png")
-- BIG ICONS
local woodIconBig = love.graphics.newImage("assets/ui/goods/woodIconBig.png")
local stoneIconBig = love.graphics.newImage("assets/ui/goods/stoneIconBig.png")
local wheatIconBig = love.graphics.newImage("assets/ui/goods/wheatIconBig.png")
local tarIconBig = love.graphics.newImage("assets/ui/goods/tarIconBig.png")
local aleIconBig = love.graphics.newImage("assets/ui/goods/aleIconBig.png")
local ironIconBig = love.graphics.newImage("assets/ui/goods/ironIconBig.png")
local hopIconBig = love.graphics.newImage("assets/ui/goods/hopIconBig.png")
local flourIconBig = love.graphics.newImage("assets/ui/goods/flourIconBig.png")
-- FOOD ICONS
local meatIconBig = love.graphics.newImage("assets/ui/goods/meatIconBig.png")
local cheeseIconBig = love.graphics.newImage("assets/ui/goods/cheeseIconBig.png")
local appleIconBig = love.graphics.newImage("assets/ui/goods/appleIconBig.png")
local breadIconBig = love.graphics.newImage("assets/ui/goods/breadIconBig.png")
-- WEAPON ICONS
local bowIcon = love.graphics.newImage("assets/ui/goods/bowIcon.png")
local bowIconBig = love.graphics.newImage("assets/ui/goods/bowIconBig.png")
local spearIcon = love.graphics.newImage("assets/ui/goods/spearIcon.png")
local spearIconBig = love.graphics.newImage("assets/ui/goods/spearIconBig.png")
local crossbowIcon = love.graphics.newImage("assets/ui/goods/crossbowIcon.png")
local crossbowIconBig = love.graphics.newImage("assets/ui/goods/crossbowIconBig.png")
local pikeIcon = love.graphics.newImage("assets/ui/goods/pikeIcon.png")
local pikeIconBig = love.graphics.newImage("assets/ui/goods/pikeIconBig.png")
local swordIcon = love.graphics.newImage("assets/ui/goods/swordIcon.png")
local swordIconBig = love.graphics.newImage("assets/ui/goods/swordIconBig.png")
local maceIcon = love.graphics.newImage("assets/ui/goods/maceIcon.png")
local maceIconBig = love.graphics.newImage("assets/ui/goods/maceIconBig.png")
local leatherIcon = love.graphics.newImage("assets/ui/goods/leatherIcon.png")
local leatherIconBig = love.graphics.newImage("assets/ui/goods/leatherIconBig.png")
local armorIcon = love.graphics.newImage("assets/ui/goods/armorIcon.png")
local armorIconBig = love.graphics.newImage("assets/ui/goods/armorIconBig.png")

local emptyIconBig = love.graphics.newImage("assets/ui/goods/emptyIconBig.png")

local frBigButton = {
    x = framesActionBar.frFull.x + 568 * scale,
    y = framesActionBar.frFull.y + 110 * scale,
    width = woodIconBig:getWidth() * scale,
    height = woodIconBig:getHeight() * scale
}
-- FR RESOURCE BUTTONS
local frWoodButton = {
    x = framesActionBar.frFull.x + 140 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = woodIcon:getWidth() * scale,
    height = woodIcon:getHeight() * scale
}
local frStoneButton = {
    x = framesActionBar.frFull.x + 190 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = stoneIcon:getWidth() * scale,
    height = stoneIcon:getHeight() * scale
}
local frWheatButton = {
    x = framesActionBar.frFull.x + 250 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = wheatIcon:getWidth() * scale,
    height = wheatIcon:getHeight() * scale
}
local frTarButton = {
    x = framesActionBar.frFull.x + 290 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = tarIcon:getWidth() * scale,
    height = tarIcon:getHeight() * scale
}
local frAleButton = {
    x = framesActionBar.frFull.x + 340 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = aleIcon:getWidth() * scale,
    height = aleIcon:getHeight() * scale
}
local frIronButton = {
    x = framesActionBar.frFull.x + 390 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = ironIcon:getWidth() * scale,
    height = ironIcon:getHeight() * scale
}
local frHopButton = {
    x = framesActionBar.frFull.x + 450 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = hopIcon:getWidth() * scale,
    height = hopIcon:getHeight() * scale
}
local frFlourButton = {
    x = framesActionBar.frFull.x + 510 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = flourIcon:getWidth() * scale,
    height = flourIcon:getHeight() * scale
}
-- FOOD ICONS
local frMeatButton = {
    x = framesActionBar.frFull.x + 140 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = meatIcon:getWidth() * scale,
    height = meatIcon:getHeight() * scale
}
local frCheeseButton = {
    x = framesActionBar.frFull.x + 190 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = cheeseIcon:getWidth() * scale,
    height = cheeseIcon:getHeight() * scale
}
local frAppleButton = {
    x = framesActionBar.frFull.x + 250 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = appleIcon:getWidth() * scale,
    height = appleIcon:getHeight() * scale
}
local frBreadButton = {
    x = framesActionBar.frFull.x + 290 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = breadIcon:getWidth() * scale,
    height = breadIcon:getHeight() * scale
}
-- WEAPON ICONS
local frBowButton = {
    x = framesActionBar.frFull.x + 140 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = bowIcon:getWidth() * scale,
    height = bowIcon:getHeight() * scale
}
local frSpearButton = {
    x = framesActionBar.frFull.x + 190 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = spearIcon:getWidth() * scale,
    height = spearIcon:getHeight() * scale
}
local frMaceButton = {
    x = framesActionBar.frFull.x + 250 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = maceIcon:getWidth() * scale,
    height = maceIcon:getHeight() * scale
}
local frCrossbowButton = {
    x = framesActionBar.frFull.x + 290 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = crossbowIcon:getWidth() * scale,
    height = crossbowIcon:getHeight() * scale
}
local frPikeButton = {
    x = framesActionBar.frFull.x + 340 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = pikeIcon:getWidth() * scale,
    height = pikeIcon:getHeight() * scale
}
local frSwordButton = {
    x = framesActionBar.frFull.x + 390 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = swordIcon:getWidth() * scale,
    height = swordIcon:getHeight() * scale
}
local frLetherButton = {
    x = framesActionBar.frFull.x + 450 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = leatherIcon:getWidth() * scale,
    height = leatherIcon:getHeight() * scale
}
local frArmourButton = {
    x = framesActionBar.frFull.x + 510 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = armorIcon:getWidth() * scale,
    height = armorIcon:getHeight() * scale
}

local frBuyButton = {
    x = framesActionBar.frFull.x + 683 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = marketBuyButtonImage:getWidth() * scale,
    height = marketBuyButtonImage:getHeight() * scale
}
local frSellButton = {
    x = framesActionBar.frFull.x + 683 * scale,
    y = framesActionBar.frFull.y + 152 * scale,
    width = marketSellButtonImage:getWidth() * scale,
    height = marketSellButtonImage:getHeight() * scale
}
local frIncButton = {
    -- x = framesActionBar.frFull.x + 890 * scale,
    x = framesActionBar.frFull.x + 816 * scale,
    y = framesActionBar.frFull.y + 112 * scale,
    width = IncButtonImage:getWidth() * scale,
    height = IncButtonImage:getHeight() * scale
}
local frDecButton = {
    -- x = framesActionBar.frFull.x + 890 * scale,
    x = framesActionBar.frFull.x + 816 * scale,
    y = framesActionBar.frFull.y + 152 * scale,
    width = DecButtonImage:getWidth() * scale,
    height = DecButtonImage:getHeight() * scale
}
local frGoldIcon = {
    -- x = framesActionBar.frFull.x + 826 * scale,
    x = framesActionBar.frFull.x + 870 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = GoldIcon:getWidth() * scale,
    height = GoldIcon:getHeight() * scale
}
local frScalesIcon = {
    -- x = framesActionBar.frFull.x + 818 * scale,
    x = framesActionBar.frFull.x + 862 * scale,
    y = framesActionBar.frFull.y + 140 * scale,
    width = ScalesIcon:getWidth() * scale,
    height = ScalesIcon:getHeight() * scale
}
local frGold = {
    x = framesActionBar.frFull.x + 930 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frQuantity = {
    x = framesActionBar.frFull.x + 930 * scale,
    y = framesActionBar.frFull.y + 160 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frStock = {
    x = framesActionBar.frFull.x + 650 * scale,
    y = framesActionBar.frFull.y + 120 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frBackButton = {
    x = framesActionBar.frFull.x + 140 * scale,
    y = framesActionBar.frFull.y + 155 * scale,
    width = IncButtonImage:getWidth() * scale,
    height = IncButtonImage:getHeight() * scale
}
local frBackButtonA = {
    --HACK
    x = framesActionBar.frFull.x + 1920 * scale,
    y = framesActionBar.frFull.y + 1080 * scale,
    width = 0,
    height = 0
}
local frFood = {
    x = framesActionBar.frFull.x + 124 * scale,
    y = framesActionBar.frFull.y + 60 * scale,
    width = materialButtonImage:getWidth() * scale,
    height = materialButtonImage:getWidth() * scale
}
local frMaterial = {
    x = framesActionBar.frFull.x + 160 * scale,
    y = framesActionBar.frFull.y + 60 * scale,
    width = materialButtonImage:getWidth() * scale,
    height = materialButtonImage:getWidth() * scale
}
local frWeapon = {
    x = framesActionBar.frFull.x + 198 * scale,
    y = framesActionBar.frFull.y + 60 * scale,
    width = foodButtonImage:getWidth() * scale,
    height = foodButtonImage:getWidth() * scale
}
local frFiefsTab = {
    x = framesActionBar.frFull.x + 236 * scale,
    y = framesActionBar.frFull.y + 60 * scale,
    width = foodButtonImage:getWidth() * scale,
    height = foodButtonImage:getWidth() * scale
}

backButtonA.background:SetPos(frBackButtonA.x, frBackButtonA.y)
backButtonA.foreground:SetPos(frBackButtonA.x, frBackButtonA.y)
backButtonA:setOnClick(function(self)
    actionBar:switchMode("market")
end)

backButton:SetState(states.STATE_MARKET)
backButton:SetImage(backButtonImage)
backButton:SetScaleX(frBackButton.width / backButton:GetImageWidth())
backButton:SetScaleY(backButton:GetScaleX())
backButton:SetPos(frBackButton.x, frBackButton.y)

local function applyButtonDownTint(button)
    button:SetColor(0.85, 0.85, 0.85, 1)
end

local function resetButtonTint(button)
    button:SetColor(1, 1, 1, 1)
end

backButton.OnMouseEnter = function(self)
    self:SetImage(backButtonHover)
    resetButtonTint(self)
end
backButton.OnMouseDown = function(self)
    self:SetImage(backButtonHover)
    applyButtonDownTint(self)
end
backButton.OnMouseExit = function(self)
    self:SetImage(backButtonImage)
    resetButtonTint(self)
end

local priceText = loveframes.Create("text")
priceText:SetState(states.STATE_MARKET)
priceText:SetFont(loveframes.font_times_new_normal_large)
priceText:SetPos(frGold.x, frGold.y)
priceText:SetText({ {
    color = { 0, 0, 0, 1 }
}, "5" })
priceText:SetShadow(false)
priceText.visible = false

local quantityText = loveframes.Create("text")
quantityText:SetState(states.STATE_MARKET)
quantityText:SetFont(loveframes.font_times_new_normal_large)
quantityText:SetPos(frQuantity.x, frQuantity.y)
quantityText:SetText({ {
    color = { 0, 0, 0, 1 }
}, "5" })
quantityText:SetShadow(false)
quantityText.visible = false

local currentStock = loveframes.Create("text")
currentStock:SetState(states.STATE_MARKET)
currentStock:SetFont(loveframes.font_times_new_normal_large)
currentStock:SetPos(frStock.x, frStock.y)
currentStock:SetText({ {
    color = { 0, 0, 0, 1 }
}, "" })
currentStock:SetShadow(false)
currentStock.visible = false

local TRADE_CATEGORIES = {
    [1] = {
        storeKey = "foodpile",
        stateKey = "food",
        fullSpeech = "granary_full",
        getLocked = function() return _G.MissionController:getLockedTradeFood() end,
    },
    [2] = {
        storeKey = "stockpile",
        stateKey = "resources",
        fullSpeech = "stockpile_full",
        getLocked = function() return _G.MissionController:getLockedTradeResources() end,
    },
    [3] = {
        storeKey = "weaponpile",
        stateKey = "weapons",
        fullSpeech = "armory_full",
        getLocked = function() return _G.MissionController:getLockedTradeWeapons() end,
    },
}

function DisplayCurrentStock(itemGroup)
    local category = TRADE_CATEGORIES[itemGroup]
    if category then
        currentStock:SetText({ {
            color = { 0, 0, 0, 1 }
        }, _G.state[category.stateKey][good] })
    end
end

local function reloadPrice()
    price = ((goodPrice * 5) * quantity) / 5
    priceText:SetText({ {
        color = { 0, 0, 0, 1 }
    }, (goodPrice * 5) * quantity / 5 })
    setButtonVisibility(true)
end

_G.bus.on(Events.OnMarketResourceClicked, function(goodPriceStockpile)
    goodPrice = goodsPrice[goodPriceStockpile].gold
    reloadPrice()
end)

local bigIconTemplate = loveframes.Create("image")
bigIconTemplate:SetState(states.STATE_MARKET)
bigIconTemplate:SetImage(emptyIconBig)
bigIconTemplate:SetScaleX(frBigButton.width / bigIconTemplate:GetImageWidth())
bigIconTemplate:SetScaleY(bigIconTemplate:GetScaleX())
bigIconTemplate:SetPos(frBigButton.x, frBigButton.y)

local GOOD_DEFINITIONS = {
    -- Resources
    {
        id = RESOURCES.wood, lockKey = "wood", group = 2,
        icon = woodIcon, bigIcon = woodIconBig, frame = frWoodButton, priceKey = "wood"
    },
    {
        id = RESOURCES.stone, lockKey = "stone", group = 2,
        icon = stoneIcon, bigIcon = stoneIconBig, frame = frStoneButton, priceKey = "stone"
    },
    {
        id = RESOURCES.wheat, lockKey = "wheat", group = 2,
        icon = wheatIcon, bigIcon = wheatIconBig, frame = frWheatButton, priceKey = "wheat"
    },
    {
        id = RESOURCES.tar, lockKey = "tar", group = 2,
        icon = tarIcon, bigIcon = tarIconBig, frame = frTarButton, priceKey = "tar"
    },
    {
        id = RESOURCES.ale, lockKey = "ale", group = 2,
        icon = aleIcon, bigIcon = aleIconBig, frame = frAleButton, priceKey = "ale"
    },
    {
        id = RESOURCES.iron, lockKey = "iron", group = 2,
        icon = ironIcon, bigIcon = ironIconBig, frame = frIronButton, priceKey = "iron"
    },
    {
        id = RESOURCES.hop, lockKey = "hop", group = 2,
        icon = hopIcon, bigIcon = hopIconBig, frame = frHopButton, priceKey = "hop"
    },
    {
        id = RESOURCES.flour, lockKey = "flour", group = 2,
        icon = flourIcon, bigIcon = flourIconBig, frame = frFlourButton, priceKey = "flour"
    },
    -- Food
    {
        id = FOOD.meat, lockKey = "meat", group = 1,
        icon = meatIcon, bigIcon = meatIconBig, frame = frMeatButton, priceKey = "meat"
    },
    {
        id = FOOD.cheese, lockKey = "cheese", group = 1,
        icon = cheeseIcon, bigIcon = cheeseIconBig, frame = frCheeseButton, priceKey = "cheese"
    },
    {
        id = FOOD.apples, lockKey = "apple", group = 1,
        icon = appleIcon, bigIcon = appleIconBig, frame = frAppleButton, priceKey = "apples"
    },
    {
        id = FOOD.bread, lockKey = "bread", group = 1,
        icon = breadIcon, bigIcon = breadIconBig, frame = frBreadButton, priceKey = "bread"
    },
    -- Weapons
    {
        id = WEAPON.bow, lockKey = "bow", group = 3,
        icon = bowIcon, bigIcon = bowIconBig, frame = frBowButton, priceKey = "bow"
    },
    {
        id = WEAPON.crossbow, lockKey = "crossbow", group = 3,
        icon = crossbowIcon, bigIcon = crossbowIconBig, frame = frCrossbowButton, priceKey = "crossbow"
    },
    {
        id = WEAPON.spear, lockKey = "spear", group = 3,
        icon = spearIcon, bigIcon = spearIconBig, frame = frSpearButton, priceKey = "spear"
    },
    {
        id = WEAPON.mace, lockKey = "mace", group = 3,
        icon = maceIcon, bigIcon = maceIconBig, frame = frMaceButton, priceKey = "mace"
    },
    {
        id = WEAPON.sword, lockKey = "sword", group = 3,
        icon = swordIcon, bigIcon = swordIconBig, frame = frSwordButton, priceKey = "sword"
    },
    {
        id = WEAPON.pike, lockKey = "pike", group = 3,
        icon = pikeIcon, bigIcon = pikeIconBig, frame = frPikeButton, priceKey = "pike"
    },
    {
        id = WEAPON.leatherArmor, lockKey = "leather", group = 3,
        icon = leatherIcon, bigIcon = leatherIconBig, frame = frLetherButton, priceKey = "leatherArmor"
    },
    {
        id = WEAPON.shield, lockKey = "shield", group = 3,
        icon = armorIcon, bigIcon = armorIconBig, frame = frArmourButton, priceKey = "shield"
    },
}

local buttonsByGroup = { [1] = {}, [2] = {}, [3] = {} }
local bigIconsByGood = {}

local function createGoodButton(def)
    local button = loveframes.Create("image")
    button:SetState(states.STATE_MARKET)
    button:SetImage(def.icon)
    button:SetScaleX(def.frame.width / button:GetImageWidth())
    button:SetScaleY(button:GetScaleX())
    button:SetPos(def.frame.x, def.frame.y)
    button.OnMouseEnter = function(self)
        self:SetImage(def.icon)
    end
    button.OnMouseDown = function(self)
        self:SetImage(def.icon)
    end
    button.OnMouseExit = function(self)
        self:SetImage(def.icon)
    end
    button.OnClick = function(self)
        bigIconTemplate:SetImage(def.bigIcon)
        bigIconTemplate:SetPos(frBigButton.x, frBigButton.y)
        good = def.id
        goodPrice = goodsPrice[def.priceKey].gold
        DisplayCurrentStock(def.group)
        backButtonA:hide()
        _G.bus.emit(Events.OnMarketResourceClicked, good)
    end
    buttonsByGroup[def.group][def.lockKey] = button
    bigIconsByGood[def.id] = def.bigIcon
    return button
end

for _, def in ipairs(GOOD_DEFINITIONS) do
    createGoodButton(def)
end

-- QUICK TAB ICONS
local foodButton = loveframes.Create("image")
local materialButton = loveframes.Create("image")
local weaponButton = loveframes.Create("image")

local function displayCategoryIcons(groupId, option)
    local category = TRADE_CATEGORIES[groupId]
    local lockedList = category.getLocked()
    local buttons = buttonsByGroup[groupId]
    option = (option ~= false)
    for _, button in pairs(buttons) do
        button:SetVisible(option)
        button.disablehover = false
        button:SetColor(1, 1, 1, 1)
    end

    if lockedList ~= nil then
        for _, value in ipairs(lockedList) do
            local button = buttons[value]
            if button then
                button.disablehover = true
                button:SetColor(1, 1, 1, 0.5)
            end
        end
    end
end

local function SetBigIcon(g)
    local image = bigIconsByGood[g]
    if image then
        bigIconTemplate:SetImage(image)
    end
end

local function switchTradeGroup(groupType)
    local groupTypeStockpile = require("states.ui.stockpile.stockpile_goods")
    local groupTypeAromury = require("states.ui.armoury.armoury_ui")
    backButtonA:show()
    currentStock:SetText("")
    displayCategoryIcons(1, groupType == 1)
    displayCategoryIcons(2, groupType == 2)
    displayCategoryIcons(3, groupType == 3)
    if groupType == 1 then
        foodButton:SetImage(foodButtonClickedImage)
        materialButton:SetImage(materialButtonImage)
        weaponButton:SetImage(weaponButtonImage)
        groupTypeMarket.name = 1
        bigIconTemplate:SetImage(emptyIconBig)
        setButtonVisibility(false)
    elseif groupType == 2 then
        foodButton:SetImage(foodButtonImage)
        materialButton:SetImage(materialButtonClickedImage)
        weaponButton:SetImage(weaponButtonImage)
        groupTypeMarket.name = 2
        if groupTypeStockpile.good ~= nil then
            good = groupTypeStockpile.good
            SetBigIcon(good)
            DisplayCurrentStock(2)
            setButtonVisibility(true)
        else
            bigIconTemplate:SetImage(emptyIconBig)
            setButtonVisibility(false)
        end
    elseif groupType == 3 then
        foodButton:SetImage(foodButtonImage)
        materialButton:SetImage(materialButtonImage)
        weaponButton:SetImage(weaponButtonClickedImage)
        groupTypeMarket.name = 3
        if groupTypeAromury.good ~= nil then
            good = groupTypeAromury.good
            SetBigIcon(good)
            DisplayCurrentStock(3)
            setButtonVisibility(true)
        else
            bigIconTemplate:SetImage(emptyIconBig)
            setButtonVisibility(false)
        end
    end
end

materialButton:SetState(states.STATE_MARKET)
materialButton:SetImage(materialButtonImage)
materialButton:SetScaleX(frMaterial.width / materialButton:GetImageWidth())
materialButton:SetScaleY(materialButton:GetScaleX())
materialButton:SetPos(frMaterial.x, frMaterial.y)
materialButton.OnMouseEnter = function(self)
    self:SetImage(materialButtonHoverImage)
end
materialButton.OnClick = function(self)
    self:SetImage(materialButtonClickedImage)
    foodButton:SetImage(foodButtonImage)
    weaponButton:SetImage(weaponButtonImage)
    switchTradeGroup(2)
    groupTypeMarket.name = 2
end
materialButton.OnMouseExit = function(self)
    if groupTypeMarket.name == 2 then
        self:SetImage(materialButtonClickedImage)
        foodButton:SetImage(foodButtonImage)
        weaponButton:SetImage(weaponButtonImage)
    else
        self:SetImage(materialButtonImage)
    end
end
foodButton:SetState(states.STATE_MARKET)
foodButton:SetImage(foodButtonImage)
foodButton:SetScaleX(frFood.width / foodButton:GetImageWidth())
foodButton:SetScaleY(foodButton:GetScaleX())
foodButton:SetPos(frFood.x, frFood.y)
foodButton.OnMouseEnter = function(self)
    self:SetImage(foodButtonHoverImage)
end
foodButton.OnClick = function(self)
    self:SetImage(foodButtonClickedImage)
    materialButton:SetImage(materialButtonImage)
    weaponButton:SetImage(weaponButtonImage)
    switchTradeGroup(1)
    groupTypeMarket.name = 1
end
foodButton.OnMouseExit = function(self)
    if groupTypeMarket.name == 1 then
        self:SetImage(foodButtonClickedImage)
        materialButton:SetImage(materialButtonImage)
        weaponButton:SetImage(weaponButtonImage)
    else
        self:SetImage(foodButtonImage)
    end
end
weaponButton:SetState(states.STATE_MARKET)
weaponButton:SetImage(weaponButtonImage)
weaponButton:SetScaleX(frWeapon.width / weaponButton:GetImageWidth())
weaponButton:SetScaleY(foodButton:GetScaleX())
weaponButton:SetPos(frWeapon.x, frWeapon.y)
weaponButton.OnMouseEnter = function(self)
    self:SetImage(weaponButtonHoverImage)
end
weaponButton.OnClick = function(self)
    self:SetImage(weaponButtonClickedImage)
    foodButton:SetImage(foodButtonImage)
    materialButton:SetImage(materialButtonImage)
    switchTradeGroup(3)
    groupTypeMarket.name = 3
end
weaponButton.OnMouseExit = function(self)
    if groupTypeMarket.name == 3 then
        self:SetImage(weaponButtonClickedImage)
        foodButton:SetImage(foodButtonImage)
        materialButton:SetImage(materialButtonImage)
    else
        self:SetImage(weaponButtonImage)
    end
end

actionBar:registerGroup("market_trade", { backButtonA })

local GoldIconButton = loveframes.Create("image")
GoldIconButton:SetState(states.STATE_MARKET)
GoldIconButton:SetImage(GoldIcon)
GoldIconButton:SetScaleX(frGoldIcon.width / GoldIconButton:GetImageWidth())
GoldIconButton:SetScaleY(GoldIconButton:GetScaleX())
GoldIconButton:SetPos(frGoldIcon.x, frGoldIcon.y)
GoldIconButton.visible = false

local ScalesIconButton = loveframes.Create("image")
ScalesIconButton:SetState(states.STATE_MARKET)
ScalesIconButton:SetImage(ScalesIcon)
ScalesIconButton:SetScaleX(frScalesIcon.width / ScalesIconButton:GetImageWidth())
ScalesIconButton:SetScaleY(ScalesIconButton:GetScaleX())
ScalesIconButton:SetPos(frScalesIcon.x, frScalesIcon.y)
ScalesIconButton.visible = false

local IncButton = loveframes.Create("image")
IncButton:SetState(states.STATE_MARKET)
IncButton:setTooltip(SID.tips.increaseTradeQuantity)
IncButton:SetImage(IncButtonImage)
IncButton:SetScaleX(frIncButton.width / IncButton:GetImageWidth())
IncButton:SetScaleY(IncButton:GetScaleX())
IncButton:SetPos(frIncButton.x, frIncButton.y)
IncButton.OnMouseEnter = function(self)
    self:SetImage(IncButtonImageHover)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["shieldrollover"] then
        _G.playInterfaceSfx(_G.fx["shieldrollover"], 1, true)
    end
end
IncButton.OnMouseDown = function(self)
    self:SetImage(IncButtonImageHover)
    applyButtonDownTint(self)
end
IncButton.OnClick = function(self)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["menusl_1"] then
        _G.playInterfaceSfx(_G.fx["menusl_1"], 1, true)
    end

    quantity = quantity + 5
    price = ((goodPrice * 5) * quantity) / 5

    priceText:SetText({ {
        color = { 0, 0, 0, 1 }
    }, price })

    quantityText:SetText({ {
        color = { 0, 0, 0, 1 }
    }, quantity })
end
IncButton.visible = false
IncButton.OnMouseExit = function(self)
    self:SetImage(IncButtonImage)
    resetButtonTint(self)
end

local DecButton = loveframes.Create("image")
DecButton:SetState(states.STATE_MARKET)
DecButton:setTooltip(SID.tips.decreaseTradeQuantity)
DecButton:SetImage(DecButtonImage)
DecButton:SetScaleX(frDecButton.width / DecButton:GetImageWidth())
DecButton:SetScaleY(DecButton:GetScaleX())
DecButton:SetPos(frDecButton.x, frDecButton.y)
DecButton.OnMouseEnter = function(self)
    self:SetImage(DecButtonImageHover)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["shieldrollover"] then
        _G.playInterfaceSfx(_G.fx["shieldrollover"], 1, true)
    end
end
DecButton.OnMouseDown = function(self)
    self:SetImage(DecButtonImageHover)
    applyButtonDownTint(self)
end
DecButton.OnClick = function(self)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["menusl_2"] then
        _G.playInterfaceSfx(_G.fx["menusl_2"], 1, true)
    end

    if quantity > 5 then
        quantity = quantity - 5
        price = ((goodPrice * 5) * quantity) / 5

        priceText:SetText({ {
            color = { 0, 0, 0, 1 }
        }, price })

        quantityText:SetText({ {
            color = { 0, 0, 0, 1 }
        }, quantity })
    end
end
DecButton.visible = false
DecButton.OnMouseExit = function(self)
    self:SetImage(DecButtonImage)
    resetButtonTint(self)
end

local marketBuyButton = loveframes.Create("image")
local marketSellButton = loveframes.Create("image")

local function UpdateTooltip()
    dynamicBuyTooltip = ("Buy '%d' pieces of %s for '%d' gold"):format(quantity, good, price)
    dynamicSellTooltip = ("Sell '%d' pieces of %s for '%d' gold"):format(quantity, good, price / 2)

    marketBuyButton:setTooltip(dynamicBuyTooltip)
    marketSellButton:setTooltip(dynamicSellTooltip)
end

marketBuyButton:SetState(states.STATE_MARKET)
marketBuyButton:setTooltip(dynamicBuyTooltip)
marketBuyButton:SetImage(marketBuyButtonImage)
marketBuyButton:SetScaleX(frBuyButton.width / marketBuyButton:GetImageWidth())
marketBuyButton:SetScaleY(marketBuyButton:GetScaleX())
marketBuyButton:SetPos(frBuyButton.x, frBuyButton.y)
marketBuyButton.OnMouseEnter = function(self)
    self:SetImage(marketBuyButtonHoverImage)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["menusl_3"] then
        _G.playInterfaceSfx(_G.fx["menusl_3"], 1, true)
    end
    UpdateTooltip()
end
marketBuyButton.visible = false
marketBuyButton.OnMouseDown = function(self)
    self:SetImage(marketBuyButtonHoverImage)
    applyButtonDownTint(self)
end
marketBuyButton.OnClick = function(self)
    resetButtonTint(self)
    if not good or good == "" then
        return
    end
    if _G.state.gold < price then
        if _G.ScribeController and _G.ScribeController.onResourceNeeded then
            _G.ScribeController:onResourceNeeded("gold")
        end
        return
    end
    local category = TRADE_CATEGORIES[groupTypeMarket.name]
    if not category then
        return
    end
    local store = _G[category.storeKey]
    local goldBeforeTrade = _G.state.gold
    local unitPrice = price / quantity
    local bought = 0
    for _ = 1, quantity do
        if store:store(good) then
            _G.state.gold = _G.state.gold - unitPrice
            bought = bought + 1
        else
            break
        end
    end
    if bought == 0 then
        _G.playSpeech(category.fullSpeech)
        return
    end
    local okSync, errSync = EconomySync.syncMarketBuy(good, bought, _G.LedgerController)
    if not okSync and errSync == "capacity_exceeded"
        and _G.LedgerController and _G.LedgerController.getRemainingCapacity then
        local cat = EconomySync.PHYSICAL_TO_CATEGORY[good]
        local rem = cat and _G.LedgerController:getRemainingCapacity(cat) or 0
        if rem > 0 then
            EconomySync.syncMarketBuy(good, math.min(bought, math.floor(rem)), _G.LedgerController)
        end
    end
    _G.playInterfaceSfx(_G.fx["drawbridge_control"], nil, true)
    _G.bus.emit(Events.OnMarketBuy, bought, good)
    _G.bus.emit(Events.OnGoldChanged, goldBeforeTrade, _G.state.gold)
    DisplayCurrentStock(groupTypeMarket.name)
    actionBar:updateStockpileResourcesCount()
    actionBar:updateGoldCount()
end
marketBuyButton.OnMouseExit = function(self)
    self:SetImage(marketBuyButtonImage)
    resetButtonTint(self)
end

marketSellButton:SetState(states.STATE_MARKET)
marketSellButton:setTooltip(dynamicSellTooltip)
marketSellButton:SetImage(marketSellButtonImage)
marketSellButton:SetScaleX(frSellButton.width / marketSellButton:GetImageWidth())
marketSellButton:SetScaleY(marketSellButton:GetScaleX())
marketSellButton:SetPos(frSellButton.x, frSellButton.y)
marketSellButton.OnMouseEnter = function(self)
    self:SetImage(marketSellButtonHoverImage)
    resetButtonTint(self)
    if _G.playInterfaceSfx and _G.fx and _G.fx["menusl_3"] then
        _G.playInterfaceSfx(_G.fx["menusl_3"], 1, true)
    end
    UpdateTooltip()
end
marketSellButton.visible = false
marketSellButton.OnMouseDown = function(self)
    self:SetImage(marketSellButtonHoverImage)
    applyButtonDownTint(self)
end
marketSellButton.OnClick = function(self)
    resetButtonTint(self)
    if not good or good == "" then
        return
    end
    local category = TRADE_CATEGORIES[groupTypeMarket.name]
    if not category then
        return
    end
    local available = _G.state[category.stateKey][good] or 0
    if available <= 0 then
        _G.playSpeech("not_enough_goods")
        return
    end
    local toSell = math.min(available, quantity)
    local store = _G[category.storeKey]
    local goldBeforeTrade = _G.state.gold
    if not store:take(good, toSell) then
        _G.playSpeech("not_enough_goods")
        return
    end
    local unitPrice = price / quantity
    -- FUTURE: Move to a Gold, Silver, Copper system
    _G.state.gold = _G.state.gold + toSell * (unitPrice / 2)
    EconomySync.syncMarketSell(good, toSell, _G.LedgerController)
    local goldAfterTrade = _G.state.gold
    _G.playInterfaceSfx(_G.fx["drawbridge_control"], nil, true)
    _G.bus.emit(Events.OnMarketSell, toSell, good, goldBeforeTrade, goldAfterTrade)
    _G.bus.emit(Events.OnGoldChanged, goldBeforeTrade, goldAfterTrade)
    DisplayCurrentStock(groupTypeMarket.name)
    actionBar:updateStockpileResourcesCount()
    actionBar:updateGoldCount()
end
marketSellButton.OnMouseExit = function(self)
    self:SetImage(marketSellButtonImage)
end

function setButtonVisibility(visible)
    if good == nil then visible = false end
    marketBuyButton.visible = visible
    marketSellButton.visible = visible
    IncButton.visible = visible
    DecButton.visible = visible
    quantityText.visible = visible
    priceText.visible = visible
    GoldIconButton.visible = visible
    ScalesIconButton.visible = visible
    currentStock.visible = visible
end

local fiefsTabButton = loveframes.Create("image")
fiefsTabButton:SetState(states.STATE_MARKET)
fiefsTabButton:SetImage(ScalesIcon)
fiefsTabButton:SetScaleX(frFiefsTab.width / fiefsTabButton:GetImageWidth())
fiefsTabButton:SetScaleY(fiefsTabButton:GetScaleX())
fiefsTabButton:SetPos(frFiefsTab.x, frFiefsTab.y)
if fiefsTabButton.SetSize and fiefsTabButton.GetImageHeight then
    fiefsTabButton:SetSize(frFiefsTab.width, fiefsTabButton:GetImageHeight() * fiefsTabButton:GetScaleX())
end
fiefsTabButton:setTooltip(
    EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs"),
    EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs")
)
fiefsTabButton.OnMouseEnter = function(self)
    self:setTooltip(
        EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs"),
        EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs")
    )
    self:SetColor(1, 0.88, 0.56, 1)
end
fiefsTabButton.OnMouseDown = function(self)
    self:SetColor(0.85, 0.72, 0.45, 1)
end
fiefsTabButton.OnClick = function(self)
    self:SetColor(1, 1, 1, 1)
    groupTypeMarket.name = 4
    actionBar:switchMode("market_fiefs")
end
fiefsTabButton.OnMouseExit = function(self)
    self:SetColor(1, 1, 1, 1)
end

return { switchTradeGroup, DisplayCurrentStock, fiefsTabButton }
