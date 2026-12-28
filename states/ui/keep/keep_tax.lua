local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local SID = require("objects.Controllers.LanguageController").lines
local EconomyText = require("objects.Economy.EconomyText")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local scale = actionBar.element.scalex

local group = {}

local ActionBarButton = require("states.ui.ActionBarButton")
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_KEEP_TAX, 12)
backButton:setOnClick(function(self)
    actionBar:switchMode()
end)
actionBar:registerGroup("keep_tax", { backButton })

local emptyImage = love.graphics.newImage("assets/ui/keep/empty_tax_button.png")
local pointerImage = love.graphics.newImage("assets/ui/keep/pointer_keep.png")
local leftButtonImage = love.graphics.newImage("assets/ui/keep/left_keep_button.png")
local leftButtonImageHover = love.graphics.newImage("assets/ui/keep/left_keep_button_hover.png")
local rightButtonImage = love.graphics.newImage("assets/ui/keep/right_keep_button.png")
local rightButtonImageHover = love.graphics.newImage("assets/ui/keep/right_keep_button_hover.png")

local keepTickOn = love.graphics.newImage("assets/ui/keep/keepTickOn.png")
local keepTickOff = love.graphics.newImage("assets/ui/keep/keepTickOff.png")

local moodNeutralImage = love.graphics.newImage("assets/ui/keep/mood_neutral.png")
local moodNegativeImage = love.graphics.newImage("assets/ui/keep/mood_negative.png")
local moodPositiveImage = love.graphics.newImage("assets/ui/keep/mood_positive.png")
local TaxController = require("objects.Controllers.TaxController")
TaxController.taxText = SID.taxes.no
local currentOption = 4
local TickIsClicked = false

local PointerPositions = {}
-- TEXT                    MOOD   GOLD
-- "Generous Bribe"        +7     -1.0
-- "Large Bribe"           +5     -0.8
-- "Small Bribe"           +3     -0.6
-- "No Taxes"               0      0
-- "Low Taxes"             -2      0.6
-- "Average Taxes"         -4      0.8
-- "High Taxes"            -6      1.0
-- "Mean Taxes"            -8      1.2
-- "Extortionate Taxes"    -12     1.4
-- "Downright Cruel Taxes" -16     1.6

-- Taxes_Rate + speechSamples[index]
local speechSamples = { 1, 1, 2, 3, 4, 4, 5, 6, 7, 8 }
local frLeftButton = {
    x = framesActionBar.frFull.x + 410 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = leftButtonImage:getWidth() * scale,
    height = leftButtonImage:getHeight() * scale
}
local frDynamicPosition = {
    {
        x = framesActionBar.frFull.x + 436 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 463 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 491 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 517 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 545 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 572 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 599 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 626 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 653 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    },
    {
        x = framesActionBar.frFull.x + 679 * scale,
        y = framesActionBar.frFull.y + 115 * scale,
        width = emptyImage:getWidth() * scale,
        height = emptyImage:getHeight() * scale
    }
}
local frPointer = {
    x = framesActionBar.frFull.x + 517 * scale,
    y = framesActionBar.frFull.y + 109 * scale,
    width = pointerImage:getWidth() * scale,
    height = pointerImage:getHeight() * scale
}
local frRightButton = {
    x = framesActionBar.frFull.x + 705 * scale,
    y = framesActionBar.frFull.y + 115 * scale,
    width = rightButtonImage:getWidth() * scale,
    height = rightButtonImage:getHeight() * scale
}
local frText = {
    x = framesActionBar.frFull.x + 360 * scale,
    y = framesActionBar.frFull.y + 118 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frTextRight = {
    x = framesActionBar.frFull.x + 740 * scale,
    y = frText.y,
    width = 160 * scale,
    height = 20 * scale
}
local frTextTick = {
    x = framesActionBar.frFull.x + 740 * scale,
    y = framesActionBar.frFull.y + 162 * scale,
    width = 160 * scale,
    height = 17 * scale
}
local frMood = {
    x = frText.x - moodNeutralImage:getWidth() * 1.1 * scale,
    y = frText.y,
    width = moodNeutralImage:getWidth() * scale,
    height = moodNeutralImage:getHeight() * scale
}
local frPopulation = {
    x = framesActionBar.frFull.x + 495 * scale,
    y = framesActionBar.frFull.y + 155 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frGold = {
    x = framesActionBar.frFull.x + 625 * scale,
    y = framesActionBar.frFull.y + 155 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local frTick = {
    x = framesActionBar.frFull.x + 705 * scale,
    y = framesActionBar.frFull.y + 140 * scale,
    width = keepTickOff:getWidth() * scale,
    height = keepTickOff:getHeight() * scale
}
local frLeviesButton = {
    x = framesActionBar.frFull.x + 272 * scale,
    y = framesActionBar.frFull.y + 154 * scale,
    width = 148 * scale,
    height = 25 * scale
}
local taxTextGui = loveframes.Create("text")
taxTextGui:SetState(states.STATE_KEEP_TAX)
taxTextGui:SetFont(loveframes.font_immortal_large)
taxTextGui:SetPos(frText.x, frText.y)
taxTextGui:SetText({ {
    color = { 0, 0, 0, 1 }
}, "0" })
taxTextGui:SetShadowColor(0, 0, 0, 1)
taxTextGui:SetShadow(true)

local taxTextGuiRight = loveframes.Create("text")
taxTextGuiRight:SetState(states.STATE_KEEP_TAX)
taxTextGuiRight:SetFont(loveframes.font_immortal_large)
taxTextGuiRight:SetPos(frTextRight.x, frTextRight.y)
taxTextGuiRight:SetText({ {
    color = { 0, 0, 0, 1 }
}, TaxController.taxText })
taxTextGuiRight:SetMaxWidth(frTextRight.width)
taxTextGuiRight:SetShadowColor(0.8, 0.8, 0.8, 1)
taxTextGuiRight:SetShadow(true)
group["tax"] = taxTextGuiRight

local populationText = loveframes.Create("text")
populationText:SetState(states.STATE_KEEP_TAX)
populationText:SetFont(loveframes.font_immortal_large)
populationText:SetPos(frPopulation.x, frPopulation.y)
populationText:SetText("0")
populationText:SetShadowColor(0.8, 0.8, 0.8, 1)
populationText:SetShadow(true)
group["population"] = populationText

local goldText = loveframes.Create("text")
goldText:SetState(states.STATE_KEEP_TAX)
goldText:SetFont(loveframes.font_immortal_large)
goldText:SetPos(frGold.x, frGold.y)
goldText:SetText({ {
    color = { 0, 0, 0, 1 }
}, "0" })
goldText:SetShadowColor(0.8, 0.8, 0.8, 1)
goldText:SetShadow(true)
group["gold"] = goldText

local tickText = loveframes.Create("text")
tickText:SetState(states.STATE_KEEP_TAX)
tickText:SetFont(loveframes.font_immortal_large)
tickText:SetPos(frTextTick.x, frTextTick.y)
tickText:SetText({ {
    color = { 0, 0, 0, 1 }
}, SID.taxes.auto })
tickText:SetShadowColor(0.8, 0.8, 0.8, 1)
tickText:SetMaxWidth(frTextTick.width)
tickText:SetShadow(true)

local MoodImage = loveframes.Create("image")
MoodImage:SetState(states.STATE_KEEP_TAX)
MoodImage:SetImage(moodNeutralImage)
MoodImage:SetScaleX(frMood.width / MoodImage:GetImageWidth())
MoodImage:SetScaleY(MoodImage:GetScaleX())
MoodImage:SetPos(frMood.x, frMood.y)

local Pointer = loveframes.Create("image")
Pointer:SetState(states.STATE_KEEP_TAX)
Pointer:SetImage(pointerImage)
Pointer:SetScaleX(frPointer.width / Pointer:GetImageWidth())
Pointer:SetScaleY(Pointer:GetScaleX())
Pointer:SetPos(frDynamicPosition[4].x + 8 * scale, frPointer.y)

local taxMapping = {
    "GenerousBribe",
    "LargeBribe",
    "SmallBribe",
    "NoTaxes",
    "LowTaxes",
    "AverageTaxes",
    "HighTaxes",
    "MeanTaxes",
    "ExtortionateTaxes",
    "DownrightCruelTaxes"
}

local moodMapping = {
    7,
    5,
    3,
    0,
    -2,
    -4,
    -6,
    -8,
    -12,
    -16,
}
local goldFactorMapping = {
    -1.0,
    -0.8,
    -0.6,
    0,
    0.6,
    0.8,
    1.0,
    1.2,
    1.4,
    1.6,
}
local moodImageMapping = {
    moodPositiveImage,
    moodPositiveImage,
    moodPositiveImage,
    moodNeutralImage,
    moodNegativeImage,
    moodNegativeImage,
    moodNegativeImage,
    moodNegativeImage,
    moodNegativeImage,
    moodNegativeImage,
}
local function SetTax(optionIndex)
    local color = { 0, 0, 0, 1 }

    local moodText = moodMapping[optionIndex]
    if moodText < 0 then
        color = { 200 / 255, 90 / 255, 90 / 255, 1 }
    elseif moodText > 0 then
        color = { 130 / 255, 220 / 255, 123 / 255, 1 }
    end
    local moodImage = moodImageMapping[optionIndex]
    _G.TaxController:setTaxLevel(taxMapping[optionIndex])
    _G.TaxController.goldFactor = goldFactorMapping[optionIndex]
    _G.TaxController.moodFactor = moodMapping[optionIndex]
    _G.TaxController.taxOption = optionIndex
    _G.TaxController.autoTax = TickIsClicked
    Pointer:SetPos(frDynamicPosition[optionIndex].x + 8 * scale, frPointer.y)
    MoodImage:SetImage(moodImage)
    taxTextGui:SetText({ {
        color = color
    }, moodText })
    taxTextGuiRight:SetText({ {
        color = { 0, 0, 0, 1 }
    }, TaxController.taxText })
    populationText:SetText({ {
        color = { 0, 0, 0, 1 }
    }, TaxController:getWorkers() })
    goldText:SetText({ {
        color = { 0, 0, 0, 1 }
    }, math.round((_G.state.population - _G.campfire.peasants) * TaxController.goldFactor, 0) })
    currentOption = optionIndex
    if optionIndex < 4 and _G.state.gold < (math.round(_G.state.population * TaxController.goldFactor, 0) * -1) then
        SetTax(4)
        currentOption = 4
    end
end

group["SetTax"] = SetTax

local LeftButton = loveframes.Create("image")
LeftButton:SetState(states.STATE_KEEP_TAX)
LeftButton:SetImage(leftButtonImage)
LeftButton:SetScaleX(frLeftButton.width / LeftButton:GetImageWidth())
LeftButton:SetScaleY(LeftButton:GetScaleX())
LeftButton:SetPos(frLeftButton.x, frLeftButton.y)

LeftButton.OnClick = function(self)
    if (currentOption ~= 1) then
        PointerPositions[currentOption - 1]:OnClick()
    end
end
LeftButton.OnMouseEnter = function(self)
    self:SetImage(leftButtonImageHover)
end
LeftButton.OnMouseExit = function(self)
    self:SetImage(leftButtonImage)
end

local RightButton = loveframes.Create("image")
RightButton:SetState(states.STATE_KEEP_TAX)
RightButton:SetImage(rightButtonImage)
RightButton:SetScaleX(frRightButton.width / RightButton:GetImageWidth())
RightButton:SetScaleY(RightButton:GetScaleX())
RightButton:SetPos(frRightButton.x, frRightButton.y)

RightButton.OnClick = function(self)
    if (currentOption ~= 10) then
        PointerPositions[currentOption + 1]:OnClick()
    end
end
RightButton.OnMouseEnter = function(self)
    self:SetImage(rightButtonImageHover)
end
RightButton.OnMouseExit = function(self)
    self:SetImage(rightButtonImage)
    -- Pointer:SetPos(frPositive3.x-15, frPointer.y)
end

for i, v in ipairs(frDynamicPosition) do
    local PointerInstance = loveframes.Create("image")
    PointerInstance:SetState(states.STATE_KEEP_TAX)
    PointerInstance:SetImage(emptyImage)
    PointerInstance:SetScaleX(v.width / PointerInstance:GetImageWidth())
    PointerInstance:SetScaleY(PointerInstance:GetScaleX())
    PointerInstance:SetPos(v.x, v.y)
    PointerInstance.OnClick = function(self)
        Pointer:SetPos(v.x + 8 * scale, frPointer.y)
        SetTax(i)
        _G.playSpeech("Taxes_Rate" .. speechSamples[i])
    end
    PointerPositions[i] = PointerInstance
end

local TickButton = loveframes.Create("image")
TickButton:SetState(states.STATE_KEEP_TAX)
TickButton:SetImage(keepTickOff)
TickButton:SetScaleX(frTick.width / TickButton:GetImageWidth())
TickButton:SetScaleY(TickButton:GetScaleX())
TickButton:SetPos(frTick.x, frTick.y)

TickButton.OnClick = function(self)
    if TickIsClicked then
        TickButton:SetImage(keepTickOff)
        TickIsClicked = false
    else
        TickButton:SetImage(keepTickOn)
        TickIsClicked = true
    end
    _G.TaxController.autoTax = TickIsClicked
end

local leviesButton = loveframes.Create("button")
leviesButton:SetState(states.STATE_KEEP_TAX)
leviesButton:SetPos(frLeviesButton.x, frLeviesButton.y)
leviesButton:SetSize(frLeviesButton.width, frLeviesButton.height)
local function refreshLeviesButton()
    local active = FeudalLevyController.getActiveLevies()
    local label
    if #active > 0 then
        label = EconomyText.format("levies.keepShortcutActive", "Royal Levies (%d)", #active)
    else
        label = EconomyText.get("levies.keepShortcut", "Royal Levies")
    end
    leviesButton:SetText(label)
    leviesButton._hasActiveLevies = (#active > 0)
    return label
end
leviesButton.Draw = function(self)
    if not love or not love.graphics or not love.graphics.rectangle then
        return
    end
    local x, y = self:GetX(), self:GetY()
    local w, h = self:GetWidth(), self:GetHeight()
    local hover = self:GetHover()
    local down = self:GetDown()
    local hasLevies = self._hasActiveLevies == true

    local bgR, bgG, bgB, bgA = 0.25, 0.19, 0.13, 0.92
    local brR, brG, brB, brA = 0.65, 0.50, 0.28, 0.95
    if hasLevies then
        bgR, bgG, bgB, bgA = 0.42, 0.21, 0.13, 0.95
        brR, brG, brB, brA = 0.92, 0.72, 0.34, 1
    end
    if down then
        bgR, bgG, bgB = bgR * 0.8, bgG * 0.8, bgB * 0.8
    elseif hover then
        bgR, bgG, bgB = math.min(1, bgR + 0.10), math.min(1, bgG + 0.08), math.min(1, bgB + 0.06)
        brR, brG, brB = 0.96, 0.80, 0.42
    end

    love.graphics.push("all")
    love.graphics.setColor(bgR, bgG, bgB, bgA)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)
    love.graphics.setColor(brR, brG, brB, brA)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", x, y, w, h, 4, 4)
    local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
    if font and love.graphics.setFont then
        love.graphics.setFont(font)
    end
    love.graphics.setColor(0.98, 0.93, 0.80, 1)
    local fh = (font and font.getHeight) and font:getHeight() or 12
    local ty = math.floor(y + (h - fh) * 0.5)
    if love.graphics.printf then
        love.graphics.printf(tostring(self:GetText() or ""), x + 4, ty, math.max(1, w - 8), "center")
    end
    love.graphics.pop()
end
leviesButton.OnMouseEnter = function()
    refreshLeviesButton()
end
leviesButton.OnClick = function()
    local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
    LedgerOverlay.handleAction({ type = "open_levies" })
    refreshLeviesButton()
end
refreshLeviesButton()

group["leviesButton"] = leviesButton
group["refreshLeviesButton"] = refreshLeviesButton

return group
