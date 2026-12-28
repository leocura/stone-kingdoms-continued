local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local EconomyText = require("objects.Economy.EconomyText")
local scale = actionBar.element.scalex

local group = {}

local ActionBarButton = require("states.ui.ActionBarButton")
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_MARKET_MAIN, 12)
backButton:setOnClick(function(self)
    actionBar:switchMode()
end)
actionBar:registerGroup("market", { backButton })

local foodIconImage = love.graphics.newImage("assets/ui/goods/FoodIcon.png")
local foodIconHoverImage = love.graphics.newImage("assets/ui/goods/FoodIconHover.png")

local materialIconImage = love.graphics.newImage("assets/ui/goods/MaterialIcon.png")
local materialIconHoverImage = love.graphics.newImage("assets/ui/goods/MaterialIconHover.png")

local weaponsIconImage = love.graphics.newImage("assets/ui/goods/WeaponsIcon.png")
local weaponsIconHoverImage = love.graphics.newImage("assets/ui/goods/WeaponsIconHover.png")

local fiefsIconImage = love.graphics.newImage("assets/ui/goods/scalesIcon.png")

local frFoodIcon = {
    x = framesActionBar["frFull"].x + 220 * scale,
    y = framesActionBar["frFull"].y + 130 * scale,
    width = foodIconImage:getWidth() * scale,
    height = foodIconImage:getHeight() * scale
}
local frMaterialIcon = {
    x = framesActionBar["frFull"].x + 400 * scale,
    y = framesActionBar["frFull"].y + 130 * scale,
    width = materialIconImage:getWidth() * scale,
    height = materialIconImage:getHeight() * scale
}
local frWeaponsIcon = {
    x = framesActionBar["frFull"].x + 580 * scale,
    y = framesActionBar["frFull"].y + 130 * scale,
    width = weaponsIconImage:getWidth() * scale,
    height = weaponsIconImage:getHeight() * scale
}
local frFiefsIcon = {
    x = framesActionBar["frFull"].x + 760 * scale,
    y = framesActionBar["frFull"].y + 126 * scale,
    width = fiefsIconImage:getWidth() * scale,
    height = fiefsIconImage:getHeight() * scale
}

local foodIconButton = loveframes.Create("image")
foodIconButton:SetState(states.STATE_MARKET_MAIN)
foodIconButton:SetImage(foodIconImage)
foodIconButton:SetScaleX(frFoodIcon.width / foodIconButton:GetImageWidth())
foodIconButton:SetScaleY(foodIconButton:GetScaleX())
foodIconButton:SetPos(frFoodIcon.x, frFoodIcon.y)
foodIconButton.OnMouseEnter = function(self)
    self:SetImage(foodIconHoverImage)
end
foodIconButton.OnMouseDown = function(self)
    self:SetImage(foodIconHoverImage)
end
foodIconButton.OnClick = function(self)
    actionBar:switchMode("market_trade")
    local switchTradeGroup = unpack(require("states.ui.market.market_trade"))
    switchTradeGroup(1)
    group.name = 1
end
foodIconButton.OnMouseExit = function(self)
    self:SetImage(foodIconImage)
end

local materialIconButton = loveframes.Create("image")
materialIconButton:SetState(states.STATE_MARKET_MAIN)
materialIconButton:SetImage(materialIconImage)
materialIconButton:SetScaleX(frMaterialIcon.width / materialIconButton:GetImageWidth())
materialIconButton:SetScaleY(materialIconButton:GetScaleX())
materialIconButton:SetPos(frMaterialIcon.x, frMaterialIcon.y)
materialIconButton.OnMouseEnter = function(self)
    self:SetImage(materialIconHoverImage)
end
materialIconButton.OnMouseDown = function(self)
    self:SetImage(materialIconHoverImage)
end
materialIconButton.OnClick = function(self)
    actionBar:switchMode("market_trade")
    local switchTradeGroup = unpack(require("states.ui.market.market_trade"))
    switchTradeGroup(2)
    group.name = 2
end
materialIconButton.OnMouseExit = function(self)
    self:SetImage(materialIconImage)
end

local weaponsIconButton = loveframes.Create("image")
weaponsIconButton:SetState(states.STATE_MARKET_MAIN)
weaponsIconButton:SetImage(weaponsIconImage)
weaponsIconButton:SetScaleX(frWeaponsIcon.width / weaponsIconButton:GetImageWidth())
weaponsIconButton:SetScaleY(weaponsIconButton:GetScaleX())
weaponsIconButton:SetPos(frWeaponsIcon.x, frWeaponsIcon.y)
weaponsIconButton.OnMouseEnter = function(self)
    self:SetImage(weaponsIconHoverImage)
end
weaponsIconButton.OnMouseDown = function(self)
    self:SetImage(weaponsIconHoverImage)
end
weaponsIconButton.OnClick = function(self)
    actionBar:switchMode("market_trade")
    local switchTradeGroup = unpack(require("states.ui.market.market_trade"))
    switchTradeGroup(3)
    group.name = 3
end
weaponsIconButton.OnMouseExit = function(self)
    self:SetImage(weaponsIconImage)
end

local fiefsIconButton = loveframes.Create("image")
fiefsIconButton:SetState(states.STATE_MARKET_MAIN)
fiefsIconButton:SetImage(fiefsIconImage)
fiefsIconButton:SetScaleX(frFiefsIcon.width / fiefsIconButton:GetImageWidth())
fiefsIconButton:SetScaleY(fiefsIconButton:GetScaleX())
fiefsIconButton:SetPos(frFiefsIcon.x, frFiefsIcon.y)
fiefsIconButton:setTooltip(
    EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs"),
    EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs")
)
fiefsIconButton.OnMouseEnter = function(self)
    self:setTooltip(
        EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs"),
        EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs")
    )
    self:SetColor(1, 0.88, 0.56, 1)
end
fiefsIconButton.OnMouseDown = function(self)
    self:SetColor(0.85, 0.72, 0.45, 1)
end
fiefsIconButton.OnClick = function(self)
    self:SetColor(1, 1, 1, 1)
    group.name = 4
    actionBar:switchMode("market_fiefs")
end
fiefsIconButton.OnMouseExit = function(self)
    self:SetColor(1, 1, 1, 1)
end

group.foodIconButton = foodIconButton
group.materialIconButton = materialIconButton
group.weaponsIconButton = weaponsIconButton
group.fiefsIconButton = fiefsIconButton

return group
