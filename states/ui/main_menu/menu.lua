local SaveManager = require("objects.Controllers.SaveManager")
local loveframes = require("libraries.loveframes")
local base = require("states.ui.base")
local states = require("states.ui.states")
local SID = require("objects.Controllers.LanguageController").lines

local w, h = base.w, base.h
local MENU_SCALE = 50
local backgroundImage = love.graphics.newImage("assets/ui/menu_flag.png")

local scale = (h.percent[MENU_SCALE]) / backgroundImage:getHeight()
local SPACING = 20 * scale

local offsetX, offsetY = 76, 130
local paddingRight, paddingBottom = 70, 150
local frMenu = {
    x = offsetX * scale + w.percent[50] - (backgroundImage:getWidth() / 2) * scale,
    y = offsetY * scale + 720 * scale,
    width = backgroundImage:getWidth() * scale - offsetX * scale - paddingRight * scale,
    height = backgroundImage:getHeight() * scale - offsetY * scale - paddingBottom * scale
}

local baseHeight = math.min(53 * scale, 53)

local buttonLabels = {
    FreeBuild = SID.ui.mainMenu.freebuild,
    Campaign = SID.ui.mainMenu.campaign,
    Load = SID.ui.mainMenu.load,
    Options = SID.ui.mainMenu.options,
    Exit = SID.ui.mainMenu.exit
}

local buttonLabelWidth = 0
local font = baseHeight < 50 and loveframes.font_times_new_normal_large or loveframes.font_times_new_normal_large_48

for _, value in pairs(buttonLabels) do
    buttonLabelWidth = math.max(buttonLabelWidth, font:getWidth(value))
end

local baseWidth = math.max(210 * scale, buttonLabelWidth + 30)
local buttonX = frMenu.x - ((baseWidth - (210 * scale)) / 2)

local freebuildButton = loveframes.Create("button")
freebuildButton:SetState(states.STATE_MAIN_MENU)
freebuildButton:SetPos(buttonX, frMenu.y - baseHeight - SPACING)
freebuildButton:SetSize(baseWidth, baseHeight)
freebuildButton:SetText(buttonLabels.FreeBuild)
freebuildButton:SetSkin("StoneKingdoms")
freebuildButton.OnClick = function(self)
    loveframes.SetState(states.STATE_FREE_BUILD_WINDOW)
end

local campaignButton = loveframes.Create("button")
campaignButton:SetState(states.STATE_MAIN_MENU)
campaignButton:SetPos(buttonX, frMenu.y)
campaignButton:SetSize(baseWidth, baseHeight)
campaignButton:SetText(buttonLabels.Campaign)
campaignButton:SetSkin("StoneKingdoms")
campaignButton.OnClick = function(self)
    loveframes.SetState(states.STATE_ECONOMIC_MISSION_PICKER)
end

local loadButton = loveframes.Create("button")
loadButton:SetState(states.STATE_MAIN_MENU)
loadButton:SetPos(buttonX, frMenu.y + baseHeight + SPACING)
loadButton:SetSize(baseWidth, baseHeight)
loadButton:SetText(buttonLabels.Load)
loadButton:SetSkin("StoneKingdoms")
loadButton.OnClick = function(self)
    loveframes.SetState(states.STATE_MAIN_MENU_LOAD_SAVE)
    SaveManager:updateInterface()
end

local optionsButton = loveframes.Create("button")
optionsButton:SetState(states.STATE_MAIN_MENU)
optionsButton:SetPos(buttonX, frMenu.y + (baseHeight * 2) + SPACING * 2)
optionsButton:SetSize(baseWidth, baseHeight)
optionsButton:SetText(buttonLabels.Options)
optionsButton:SetSkin("StoneKingdoms")
optionsButton.OnClick = function(self)
    loveframes.SetState(states.STATE_SETTINGS)
end

local exitButton = loveframes.Create("button")
exitButton:SetState(states.STATE_MAIN_MENU)
exitButton:SetPos(buttonX, frMenu.y + (baseHeight * 3) + SPACING * 5)
exitButton:SetSize(baseWidth, baseHeight)
exitButton:SetText(buttonLabels.Exit)
exitButton:SetSkin("StoneKingdoms")
exitButton.OnClick = function(self)
    love.event.quit("quit", 0)
end

function frMenu.relayout()
    local newScale = (h.percent[MENU_SCALE]) / backgroundImage:getHeight()
    local newSpacing = 20 * newScale
    frMenu.x = offsetX * newScale + w.percent[50] - (backgroundImage:getWidth() / 2) * newScale
    frMenu.y = offsetY * newScale + 720 * newScale
    frMenu.width = backgroundImage:getWidth() * newScale - offsetX * newScale - paddingRight * newScale
    frMenu.height = backgroundImage:getHeight() * newScale - offsetY * newScale - paddingBottom * newScale

    local newBaseHeight = math.min(53 * newScale, 53)
    local newFont = newBaseHeight < 50 and loveframes.font_times_new_normal_large
        or loveframes.font_times_new_normal_large_48
    local newLabelWidth = 0
    for _, value in pairs(buttonLabels) do
        newLabelWidth = math.max(newLabelWidth, newFont:getWidth(value))
    end
    local newBaseWidth = math.max(210 * newScale, newLabelWidth + 30)
    local newButtonX = frMenu.x - ((newBaseWidth - (210 * newScale)) / 2)

    freebuildButton:SetPos(newButtonX, frMenu.y - newBaseHeight - newSpacing)
    freebuildButton:SetSize(newBaseWidth, newBaseHeight)
    campaignButton:SetPos(newButtonX, frMenu.y)
    campaignButton:SetSize(newBaseWidth, newBaseHeight)
    loadButton:SetPos(newButtonX, frMenu.y + newBaseHeight + newSpacing)
    loadButton:SetSize(newBaseWidth, newBaseHeight)
    optionsButton:SetPos(newButtonX, frMenu.y + (newBaseHeight * 2) + newSpacing * 2)
    optionsButton:SetSize(newBaseWidth, newBaseHeight)
    exitButton:SetPos(newButtonX, frMenu.y + (newBaseHeight * 3) + newSpacing * 5)
    exitButton:SetSize(newBaseWidth, newBaseHeight)
end

if base and base.registerRelayout then
    base.registerRelayout(frMenu.relayout)
end

return frMenu
