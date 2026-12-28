local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local EconomyText = require("objects.Economy.EconomyText")
local scale = actionBar.element.scalex
local SID = require("objects.Controllers.LanguageController").lines

local speechSamples = {
    NoRations = "None",
    SmallRations = "Half",
    NormalRations = "Normal",
    ExtraRations = "Extra",
    LargeRations = "Double"
}

local TIER_LEVELS = {
    "NoRations",
    "SmallRations",
    "NormalRations",
    "ExtraRations",
    "LargeRations",
}

local TIER_INDEX = {
    NoRations = 1,
    SmallRations = 2,
    NormalRations = 3,
    ExtraRations = 4,
    LargeRations = 5,
}

local pointerImages = {
    NoRations = love.graphics.newImage("assets/ui/hand_1.png"),
    SmallRations = love.graphics.newImage("assets/ui/hand_2.png"),
    NormalRations = love.graphics.newImage("assets/ui/hand_3.png"),
    ExtraRations = love.graphics.newImage("assets/ui/hand_4.png"),
    LargeRations = love.graphics.newImage("assets/ui/hand_5.png")
}

local ActionBarButton = require("states.ui.ActionBarButton")
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_GRANARY, 12)
backButton:setOnClick(function()
    actionBar:switchMode()
end)
actionBar:registerGroup("granary", { backButton })

local function resolveRationController(rc)
    if rc ~= nil then
        return rc
    end
    local loaded = package.loaded["objects.Controllers.RationController"]
    if loaded ~= nil then
        return loaded
    end
    return require("objects.Controllers.RationController")
end

local function getLanguageController()
    local lc = package.loaded["objects.Controllers.LanguageController"]
    if lc ~= nil then
        return lc
    end
    local ok, loaded = pcall(require, "objects.Controllers.LanguageController")
    if ok then
        return loaded
    end
    return nil
end

local frPointerHand = {
    x = framesActionBar["frFull"].x + 593 * scale,
    y = framesActionBar["frFull"].y + 148 * scale,
    width = pointerImages["NoRations"]:getWidth() * scale,
    height = pointerImages["NoRations"]:getHeight() * scale
}
local pointerHand = loveframes.Create("image")
pointerHand:SetState(states.STATE_GRANARY)
pointerHand:SetImage(pointerImages["NormalRations"])
pointerHand:SetScaleX(frPointerHand.width / pointerHand:GetImageWidth())
pointerHand:SetScaleY(pointerHand:GetScaleX())
pointerHand:SetPos(frPointerHand.x, frPointerHand.y)
pointerHand.disablehover = true

local syncTierUI

local function setRations(level)
    pointerHand:SetImage(pointerImages[level])
    local RationController = resolveRationController()
    RationController:setRationLevel(level)
    if syncTierUI then
        syncTierUI(RationController)
    end
    if _G.playSpeech then
        _G.playSpeech("Food_" .. speechSamples[level])
    end
end

local frText = {
    x = framesActionBar.frFull.x + 280 * scale,
    y = framesActionBar.frFull.y + 145 * scale,
    width = 50 * scale,
    height = 20 * scale
}
local moodFoodGui = loveframes.Create("text")
moodFoodGui:SetState(states.STATE_GRANARY)
moodFoodGui:SetFont(loveframes.font_immortal_large)
moodFoodGui:SetPos(frText.x, frText.y)
moodFoodGui:SetText({ {
    color = { 1, 1, 1, 1 }
}, "0" })
moodFoodGui:SetShadowColor(0, 0, 0, 1)
moodFoodGui:SetShadow(true)

local moodNeutralImage = love.graphics.newImage("assets/ui/keep/mood_neutral.png")
local moodNegativeImage = love.graphics.newImage("assets/ui/keep/mood_negative.png")
local moodPositiveImage = love.graphics.newImage("assets/ui/keep/mood_positive.png")
local frMood = {
    x = frText.x - moodNeutralImage:getWidth() * 1.1 * scale,
    y = frText.y,
    width = moodNeutralImage:getWidth() * scale,
    height = moodNeutralImage:getHeight() * scale
}
local MoodImage = loveframes.Create("image")
MoodImage:SetState(states.STATE_GRANARY)
MoodImage:SetImage(moodNeutralImage)
MoodImage:SetScaleX(frMood.width / MoodImage:GetImageWidth())
MoodImage:SetScaleY(MoodImage:GetScaleX())
MoodImage:SetPos(frMood.x, frMood.y)
function MoodImage:SetPositiveMood()
    self:SetImage(moodPositiveImage)
end

function MoodImage:SetNegativeMood()
    self:SetImage(moodNegativeImage)
end

function MoodImage:SetNeutralMood()
    self:SetImage(moodNeutralImage)
end

local noRationButtonImage = love.graphics.newImage("assets/ui/no_ration.png")
local noRationButtonImageHover = love.graphics.newImage("assets/ui/no_ration_hover.png")
local noRationButtonImageDown = love.graphics.newImage("assets/ui/no_ration_down.png")
local frNoRation = {
    x = framesActionBar["frFull"].x + 481 * scale,
    y = framesActionBar["frFull"].y + 139 * scale,
    width = noRationButtonImage:getWidth() * scale,
    height = noRationButtonImage:getHeight() * scale
}
local noRationButton = loveframes.Create("image")
noRationButton:SetState(states.STATE_GRANARY)
noRationButton:setTooltip(SID.rations.no.name, SID.rations.no.description)
noRationButton:SetImage(noRationButtonImage)
noRationButton:SetScaleX(frNoRation.width / noRationButton:GetImageWidth())
noRationButton:SetScaleY(noRationButton:GetScaleX())
noRationButton:SetPos(frNoRation.x, frNoRation.y)
noRationButton.OnMouseEnter = function(self)
    self:SetImage(noRationButtonImageHover)
end
noRationButton.OnMouseDown = function(self)
    self:SetImage(noRationButtonImageDown)
end
noRationButton.OnClick = function()
    setRations("NoRations")
end
noRationButton.OnMouseExit = function(self)
    self:SetImage(noRationButtonImage)
end

local halfRationButtonImage = love.graphics.newImage("assets/ui/half_ration.png")
local halfRationButtonImageHover = love.graphics.newImage("assets/ui/half_ration_hover.png")
local halfRationButtonImageDown = love.graphics.newImage("assets/ui/half_ration_down.png")
local frHalfRation = {
    x = framesActionBar["frFull"].x + 536 * scale,
    y = framesActionBar["frFull"].y + 123 * scale,
    width = halfRationButtonImage:getWidth() * scale,
    height = halfRationButtonImage:getHeight() * scale
}
local halfRationButton = loveframes.Create("image")
halfRationButton:SetState(states.STATE_GRANARY)
halfRationButton:setTooltip(SID.rations.half.name, SID.rations.half.description)
halfRationButton:SetImage(halfRationButtonImage)
halfRationButton:SetScaleX(frHalfRation.width / halfRationButton:GetImageWidth())
halfRationButton:SetScaleY(halfRationButton:GetScaleX())
halfRationButton:SetPos(frHalfRation.x, frHalfRation.y)
halfRationButton.OnMouseEnter = function(self)
    self:SetImage(halfRationButtonImageHover)
end
halfRationButton.OnMouseDown = function(self)
    self:SetImage(halfRationButtonImageDown)
end
halfRationButton.OnClick = function()
    setRations("SmallRations")
end
halfRationButton.OnMouseExit = function(self)
    self:SetImage(halfRationButtonImage)
end

local fullRationButtonImage = love.graphics.newImage("assets/ui/full_ration.png")
local fullRationButtonImageHover = love.graphics.newImage("assets/ui/full_ration_hover.png")
local fullRationButtonImageDown = love.graphics.newImage("assets/ui/full_ration_down.png")
local frFullRation = {
    x = framesActionBar["frFull"].x + 590 * scale,
    y = framesActionBar["frFull"].y + 116 * scale,
    width = fullRationButtonImage:getWidth() * scale,
    height = fullRationButtonImage:getHeight() * scale
}
local fullRationButton = loveframes.Create("image")
fullRationButton:SetState(states.STATE_GRANARY)
fullRationButton:setTooltip(SID.rations.full.name, SID.rations.full.description)
fullRationButton:SetImage(fullRationButtonImage)
fullRationButton:SetScaleX(frFullRation.width / fullRationButton:GetImageWidth())
fullRationButton:SetScaleY(fullRationButton:GetScaleX())
fullRationButton:SetPos(frFullRation.x, frFullRation.y)
fullRationButton.OnMouseEnter = function(self)
    self:SetImage(fullRationButtonImageHover)
end
fullRationButton.OnMouseDown = function(self)
    self:SetImage(fullRationButtonImageDown)
end
fullRationButton.OnClick = function()
    setRations("NormalRations")
end
fullRationButton.OnMouseExit = function(self)
    self:SetImage(fullRationButtonImage)
end

local extraRationButtonImage = love.graphics.newImage("assets/ui/extra_ration.png")
local extraRationButtonImageHover = love.graphics.newImage("assets/ui/extra_ration_hover.png")
local extraRationButtonImageDown = love.graphics.newImage("assets/ui/extra_ration_down.png")
local frExtraRation = {
    x = framesActionBar["frFull"].x + 650 * scale,
    y = framesActionBar["frFull"].y + 122 * scale,
    width = extraRationButtonImage:getWidth() * scale,
    height = extraRationButtonImage:getHeight() * scale
}
local extraRationButton = loveframes.Create("image")
extraRationButton:SetState(states.STATE_GRANARY)
extraRationButton:setTooltip(SID.rations.extra.name, SID.rations.extra.description)
extraRationButton:SetImage(extraRationButtonImage)
extraRationButton:SetScaleX(frExtraRation.width / extraRationButton:GetImageWidth())
extraRationButton:SetScaleY(extraRationButton:GetScaleX())
extraRationButton:SetPos(frExtraRation.x, frExtraRation.y)
extraRationButton.OnMouseEnter = function(self)
    self:SetImage(extraRationButtonImageHover)
end
extraRationButton.OnMouseDown = function(self)
    self:SetImage(extraRationButtonImageDown)
end
extraRationButton.OnClick = function()
    setRations("ExtraRations")
end
extraRationButton.OnMouseExit = function(self)
    self:SetImage(extraRationButtonImage)
end

local doubleRationButtonImage = love.graphics.newImage("assets/ui/double_ration.png")
local doubleRationButtonImageHover = love.graphics.newImage("assets/ui/double_ration_hover.png")
local doubleRationButtonImageDown = love.graphics.newImage("assets/ui/double_ration_down.png")
local frDoubleRation = {
    x = framesActionBar["frFull"].x + 698 * scale,
    y = framesActionBar["frFull"].y + 139 * scale,
    width = doubleRationButtonImage:getWidth() * scale,
    height = doubleRationButtonImage:getHeight() * scale
}
local doubleRationButton = loveframes.Create("image")
doubleRationButton:SetState(states.STATE_GRANARY)
doubleRationButton:setTooltip(SID.rations.double.name, SID.rations.double.description)
doubleRationButton:SetImage(doubleRationButtonImage)
doubleRationButton:SetScaleX(frDoubleRation.width / doubleRationButton:GetImageWidth())
doubleRationButton:SetScaleY(doubleRationButton:GetScaleX())
doubleRationButton:SetPos(frDoubleRation.x, frDoubleRation.y)
doubleRationButton.OnMouseEnter = function(self)
    self:SetImage(doubleRationButtonImageHover)
end
doubleRationButton.OnMouseDown = function(self)
    self:SetImage(doubleRationButtonImageDown)
end
doubleRationButton.OnClick = function()
    setRations("LargeRations")
end
doubleRationButton.OnMouseExit = function(self)
    self:SetImage(doubleRationButtonImage)
end

-- Social-tier ration controls (Garrison & Elite) placed in open right-hand tray area
-- Bounds: x = 758..918 * scale (clear of doubleRationButton <= 754 and backButton slot 12 >= 922)
local BADGE_COLOR_DIM = { 0.48, 0.43, 0.36, 0.72 }
local BADGE_COLOR_NEUTRAL = { 0.22, 0.16, 0.10, 1 }
local BADGE_COLOR_POS = { 0.14, 0.36, 0.12, 1 }
local BADGE_COLOR_NEG = { 0.56, 0.14, 0.12, 1 }
local NOTICE_COLOR_SUSPENDED = { 0.58, 0.20, 0.10, 1 }

local function createTooltipFor(widget, title, body)
    local tooltip = loveframes.Create("tooltip")
    if tooltip and tooltip.SetObject then
        tooltip:SetObject(widget)
        if tooltip.SetState then
            tooltip:SetState(states.STATE_GRANARY)
        end
        if tooltip.SetPadding then
            tooltip:SetPadding(8)
        end
        tooltip.visible = false
        if tooltip.SetText then
            tooltip:SetText(body or "", title or "")
        end
    end
    return tooltip
end

local function drawFittedPair(font, leftStr, leftColor, rightStr, rightColor, x, y, w)
    if not love or not love.graphics then
        return
    end
    if love.graphics.print then
        local lw = (font and font.getWidth) and font:getWidth(leftStr) or (#leftStr * 6)
        local rw = (font and font.getWidth) and font:getWidth(rightStr) or (#rightStr * 6)
        local gap = 4
        local total = lw + rw + gap
        local sx = 1
        if w > 0 and total > w then
            sx = math.max(0.45, w / total)
        end
        love.graphics.setColor(leftColor[1], leftColor[2], leftColor[3], leftColor[4] or 1)
        love.graphics.print(leftStr, x, y, 0, sx, sx)
        love.graphics.setColor(rightColor[1], rightColor[2], rightColor[3], rightColor[4] or 1)
        local rx = math.max(x + (lw + gap) * sx, x + w - rw * sx)
        love.graphics.print(rightStr, rx, y, 0, sx, sx)
    elseif love.graphics.printf then
        love.graphics.setColor(leftColor[1], leftColor[2], leftColor[3], leftColor[4] or 1)
        love.graphics.printf(leftStr, x, y, math.max(1, w * 0.5), "left")
        love.graphics.setColor(rightColor[1], rightColor[2], rightColor[3], rightColor[4] or 1)
        love.graphics.printf(rightStr, x, y, math.max(1, w), "right")
    end
end

local function drawFittedCentered(font, str, color, x, y, w)
    if not love or not love.graphics then
        return
    end
    love.graphics.setColor(color[1], color[2], color[3], color[4] or 1)
    if love.graphics.print then
        local tw = (font and font.getWidth) and font:getWidth(str) or (#str * 6)
        local sx = 1
        if w > 0 and tw > w then
            sx = math.max(0.45, w / tw)
        end
        local drawX = x + math.max(0, (w - tw * sx) * 0.5)
        love.graphics.print(str, drawX, y, 0, sx, sx)
    elseif love.graphics.printf then
        love.graphics.printf(str, x, y, math.max(1, w), "center")
    end
end

local function formatStepperButtonDraw(btn, isValuePill)
    btn.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local x, y = self:GetX(), self:GetY()
        local w, h = self:GetWidth(), self:GetHeight()
        local hover = self:GetHover()
        local down = self:GetDown()
        local enabled = self:GetEnabled() and self:GetClickable()
        local dimmed = self._dimmed == true

        local bgR, bgG, bgB, bgA
        local brR, brG, brB, brA
        local txR, txG, txB, txA

        if isValuePill then
            bgR, bgG, bgB, bgA = 0.82, 0.75, 0.58, 0.96
            brR, brG, brB, brA = 0.48, 0.35, 0.18, 0.95
            txR, txG, txB, txA = 0.14, 0.10, 0.06, 1
            if dimmed then
                bgR, bgG, bgB, bgA = 0.76, 0.71, 0.60, 0.80
                brR, brG, brB, brA = 0.50, 0.44, 0.36, 0.75
                txR, txG, txB, txA = 0.44, 0.39, 0.32, 0.82
            elseif hover then
                bgR, bgG, bgB, bgA = 0.87, 0.80, 0.63, 0.98
                brR, brG, brB, brA = 0.68, 0.50, 0.24, 1
            end
        else
            bgR, bgG, bgB, bgA = 0.25, 0.19, 0.13, 0.92
            brR, brG, brB, brA = 0.62, 0.48, 0.28, 0.95
            txR, txG, txB, txA = 0.96, 0.91, 0.79, 1
            if not enabled then
                bgR, bgG, bgB, bgA = 0.22, 0.19, 0.16, 0.48
                brR, brG, brB, brA = 0.45, 0.39, 0.30, 0.45
                txR, txG, txB, txA = 0.62, 0.58, 0.50, 0.60
            elseif down then
                bgR, bgG, bgB, bgA = 0.18, 0.14, 0.10, 0.96
                brR, brG, brB, brA = 0.84, 0.66, 0.34, 1
            elseif hover then
                bgR, bgG, bgB, bgA = 0.36, 0.27, 0.17, 0.95
                brR, brG, brB, brA = 0.86, 0.70, 0.38, 1
            end
        end

        love.graphics.push("all")
        love.graphics.setColor(bgR, bgG, bgB, bgA)
        love.graphics.rectangle("fill", x, y, w, h, 3, 3)
        love.graphics.setColor(brR, brG, brB, brA)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", x, y, w, h, 3, 3)

        local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        local label = tostring(self:GetText() or "")
        local fh = (font and font.getHeight) and font:getHeight() or 12
        local drawW = math.max(1, w - 4)
        local ty = math.floor(y + (h - fh) * 0.5)
        if font and font.getWidth and love.graphics.print then
            local tw = font:getWidth(label)
            local sx = 1
            if tw > drawW then
                sx = math.max(0.5, drawW / tw)
                ty = math.floor(y + (h - fh * sx) * 0.5)
            end
            local drawX = x + 2 + math.max(0, (drawW - tw * sx) * 0.5)
            love.graphics.setColor(txR, txG, txB, txA)
            love.graphics.print(label, drawX, ty, 0, sx, sx)
        elseif love.graphics.printf then
            love.graphics.setColor(txR, txG, txB, txA)
            love.graphics.printf(label, x + 2, ty, drawW, "center")
        end
        love.graphics.pop()
    end
end

local function makeSilentTextWidget(x, y)
    local txt = loveframes.Create("text")
    txt:SetState(states.STATE_GRANARY)
    local font = loveframes.basicfontsmall or loveframes.font_times_new_normal
    if font then
        txt:SetFont(font)
    end
    txt:SetPos(x, y)
    txt:SetShadow(false)
    txt:SetText({ { color = BADGE_COLOR_NEUTRAL }, "" })
    txt.disablehover = true
    -- Drawn crisply with adaptive horizontal fit inside tierCard.Draw
    txt.Draw = function() end
    return txt
end

local baseX = framesActionBar.frFull.x
local baseY = framesActionBar.frFull.y
local cardX = baseX + 758 * scale
local cardY = baseY + 109 * scale
local cardW = 160 * scale
local cardH = 81 * scale

local lastRenderedLang = nil

local tierCard = loveframes.Create("image")
tierCard:SetState(states.STATE_GRANARY)
tierCard:SetImage(noRationButtonImage)
tierCard:SetPos(cardX, cardY)
tierCard:SetSize(cardW, cardH)
tierCard.disablehover = true
tierCard.clickable = false
tierCard.Draw = function(self)
    if not love or not love.graphics or not love.graphics.rectangle then
        return
    end
    local cx, cy = self:GetX(), self:GetY()
    local cw, ch = self:GetWidth(), self:GetHeight()
    love.graphics.push("all")
    love.graphics.setColor(0.89, 0.83, 0.68, 0.94)
    love.graphics.rectangle("fill", cx, cy, cw, ch, 4, 4)
    love.graphics.setColor(0.44, 0.31, 0.16, 0.95)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", cx, cy, cw, ch, 4, 4)

    local vm = self._vm
    if vm then
        local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        local textX = cx + 4 * scale
        local textW = math.max(1, cw - 8 * scale)
        local labelColor = vm.isSuspended and BADGE_COLOR_DIM or { 0.14, 0.10, 0.06, 1 }

        drawFittedPair(
            font,
            vm.garrisonLabel,
            labelColor,
            vm.combatBadge,
            vm.garrisonBadgeColor,
            textX,
            cy + 2 * scale,
            textW
        )
        drawFittedPair(
            font,
            vm.eliteLabel,
            labelColor,
            vm.courtBadge,
            vm.eliteBadgeColor,
            textX,
            cy + 36 * scale,
            textW
        )
        if vm.isSuspended then
            drawFittedCentered(
                font,
                vm.suspendedNotice,
                NOTICE_COLOR_SUSPENDED,
                textX,
                cy + 69 * scale,
                textW
            )
        end
    end
    love.graphics.pop()
end
tierCard.Update = function()
    local lc = getLanguageController()
    local curLang = lc and lc.currentLanguage
    if curLang ~= lastRenderedLang and syncTierUI then
        syncTierUI()
    end
end

local garrisonLabelText = makeSilentTextWidget(cardX + 4 * scale, cardY + 2 * scale)
local garrisonBadgeText = makeSilentTextWidget(cardX + 76 * scale, cardY + 2 * scale)
local eliteLabelText = makeSilentTextWidget(cardX + 4 * scale, cardY + 36 * scale)
local eliteBadgeText = makeSilentTextWidget(cardX + 76 * scale, cardY + 36 * scale)
local suspendedText = makeSilentTextWidget(cardX + 4 * scale, cardY + 69 * scale)
suspendedText:SetVisible(false)

local stepTier
local cycleTierForward

local function makeStepperButton(x, y, w, h, label, isValuePill, onClick)
    local btn = loveframes.Create("button")
    btn:SetState(states.STATE_GRANARY)
    btn:SetPos(x, y)
    btn:SetSize(w, h)
    btn:SetText(label)
    btn._dimmed = false
    formatStepperButtonDraw(btn, isValuePill)
    btn.OnClick = onClick
    return btn
end

local garrisonPrevButton = makeStepperButton(
    baseX + 762 * scale,
    baseY + 124 * scale,
    20 * scale,
    18 * scale,
    "<",
    false,
    function()
        stepTier("garrison", -1)
    end
)
local garrisonValueButton = makeStepperButton(
    baseX + 784 * scale,
    baseY + 124 * scale,
    108 * scale,
    18 * scale,
    "Normal",
    true,
    function()
        cycleTierForward("garrison")
    end
)
local garrisonNextButton = makeStepperButton(
    baseX + 894 * scale,
    baseY + 124 * scale,
    20 * scale,
    18 * scale,
    ">",
    false,
    function()
        stepTier("garrison", 1)
    end
)

local elitePrevButton = makeStepperButton(
    baseX + 762 * scale,
    baseY + 158 * scale,
    20 * scale,
    18 * scale,
    "<",
    false,
    function()
        stepTier("elite", -1)
    end
)
local eliteValueButton = makeStepperButton(
    baseX + 784 * scale,
    baseY + 158 * scale,
    108 * scale,
    18 * scale,
    "Normal",
    true,
    function()
        cycleTierForward("elite")
    end
)
local eliteNextButton = makeStepperButton(
    baseX + 894 * scale,
    baseY + 158 * scale,
    20 * scale,
    18 * scale,
    ">",
    false,
    function()
        stepTier("elite", 1)
    end
)

local garrisonTooltip = createTooltipFor(garrisonValueButton, "", "")
local eliteTooltip = createTooltipFor(eliteValueButton, "", "")

---Builds a headless-inspectable view model for Granary social-tier rations.
---@param rc? table
---@return table
local function buildTierViewModel(rc)
    local targetRc = resolveRationController(rc)
    local commoners = targetRc:getTierRationLevel("commoners") or "NormalRations"
    local garrison = targetRc:getTierRationLevel("garrison") or "NormalRations"
    local elite = targetRc:getTierRationLevel("elite") or "NormalRations"
    local isSuspended = (commoners == "NoRations")

    local combatMultiplier = targetRc:getGarrisonMoraleMultiplier() or 1.0
    local combatPct = math.floor(combatMultiplier * 100 + 0.5)
    local eliteBonus = targetRc:getElitePoliticalBonus() or 0

    local garrisonLabel = EconomyText.get("granary.garrisonLabel", "Garrison")
    local eliteLabel = EconomyText.get("granary.eliteLabel", "Elite")
    local garrisonLevelLabel = EconomyText.get("rationShort." .. garrison, speechSamples[garrison] or garrison)
    local eliteLevelLabel = EconomyText.get("rationShort." .. elite, speechSamples[elite] or elite)
    local combatBadge = EconomyText.format("granary.combatBadge", "Combat: %d%%", combatPct)
    local courtBadge = EconomyText.format("granary.courtBadge", "Court: %+d", eliteBonus)
    local suspendedNotice = EconomyText.get("granary.suspendedNotice", "Suspended (Commoners starving)")
    local suspendedTooltip = EconomyText.get(
        "granary.suspendedTooltip",
        "Garrison & Elite bonuses are suspended while Commoners receive No Rations."
    )

    local garrisonBadgeColor = BADGE_COLOR_NEUTRAL
    if isSuspended then
        garrisonBadgeColor = BADGE_COLOR_DIM
    elseif combatPct > 100 then
        garrisonBadgeColor = BADGE_COLOR_POS
    elseif combatPct < 100 then
        garrisonBadgeColor = BADGE_COLOR_NEG
    end

    local eliteBadgeColor = BADGE_COLOR_NEUTRAL
    if isSuspended then
        eliteBadgeColor = BADGE_COLOR_DIM
    elseif eliteBonus > 0 then
        eliteBadgeColor = BADGE_COLOR_POS
    elseif eliteBonus < 0 then
        eliteBadgeColor = BADGE_COLOR_NEG
    end

    return {
        commoners = commoners,
        garrison = garrison,
        elite = elite,
        garrisonIndex = TIER_INDEX[garrison] or 3,
        eliteIndex = TIER_INDEX[elite] or 3,
        isSuspended = isSuspended,
        combatMultiplier = combatMultiplier,
        combatPct = combatPct,
        eliteBonus = eliteBonus,
        garrisonLabel = garrisonLabel,
        eliteLabel = eliteLabel,
        garrisonLevelLabel = garrisonLevelLabel,
        eliteLevelLabel = eliteLevelLabel,
        combatBadge = combatBadge,
        courtBadge = courtBadge,
        suspendedNotice = suspendedNotice,
        suspendedTooltip = suspendedTooltip,
        garrisonBadgeColor = garrisonBadgeColor,
        eliteBadgeColor = eliteBadgeColor,
    }
end

local function refreshCommonerTooltips()
    local lc = getLanguageController()
    local rations = lc and lc.lines and lc.lines.rations
    if type(rations) ~= "table" then
        return
    end
    if rations.no then
        noRationButton:setTooltip(rations.no.name, rations.no.description)
    end
    if rations.half then
        halfRationButton:setTooltip(rations.half.name, rations.half.description)
    end
    if rations.full then
        fullRationButton:setTooltip(rations.full.name, rations.full.description)
    end
    if rations.extra then
        extraRationButton:setTooltip(rations.extra.name, rations.extra.description)
    end
    if rations.double then
        doubleRationButton:setTooltip(rations.double.name, rations.double.description)
    end
end

---Synchronizes the Commoners pointer hand and Garrison/Elite tier widgets with RationController.
---@param rc? table
---@return table viewModel
syncTierUI = function(rc)
    local vm = buildTierViewModel(rc)
    local lc = getLanguageController()
    local curLang = lc and lc.currentLanguage
    if curLang ~= lastRenderedLang then
        lastRenderedLang = curLang
        refreshCommonerTooltips()
    end

    pointerHand:SetImage(pointerImages[vm.commoners] or pointerImages["NormalRations"])
    tierCard._vm = vm

    local labelColor = vm.isSuspended and BADGE_COLOR_DIM or { 0.14, 0.10, 0.06, 1 }
    garrisonLabelText:SetText({ { color = labelColor }, vm.garrisonLabel })
    garrisonBadgeText:SetText({ { color = vm.garrisonBadgeColor }, vm.combatBadge })
    eliteLabelText:SetText({ { color = labelColor }, vm.eliteLabel })
    eliteBadgeText:SetText({ { color = vm.eliteBadgeColor }, vm.courtBadge })
    suspendedText:SetText({ { color = NOTICE_COLOR_SUSPENDED }, vm.suspendedNotice })
    suspendedText:SetVisible(vm.isSuspended)

    garrisonValueButton:SetText(vm.garrisonLevelLabel)
    garrisonValueButton._dimmed = vm.isSuspended
    eliteValueButton:SetText(vm.eliteLevelLabel)
    eliteValueButton._dimmed = vm.isSuspended

    local gCanPrev = vm.garrisonIndex > 1
    local gCanNext = vm.garrisonIndex < #TIER_LEVELS
    garrisonPrevButton:SetEnabled(gCanPrev)
    garrisonPrevButton:SetClickable(gCanPrev)
    garrisonNextButton:SetEnabled(gCanNext)
    garrisonNextButton:SetClickable(gCanNext)

    local eCanPrev = vm.eliteIndex > 1
    local eCanNext = vm.eliteIndex < #TIER_LEVELS
    elitePrevButton:SetEnabled(eCanPrev)
    elitePrevButton:SetClickable(eCanPrev)
    eliteNextButton:SetEnabled(eCanNext)
    eliteNextButton:SetClickable(eCanNext)

    local garrisonBody = vm.isSuspended
        and string.format("%s (%s) — %s", vm.garrisonLevelLabel, vm.combatBadge, vm.suspendedTooltip)
        or string.format("%s — %s", vm.garrisonLevelLabel, vm.combatBadge)
    local eliteBody = vm.isSuspended
        and string.format("%s (%s) — %s", vm.eliteLevelLabel, vm.courtBadge, vm.suspendedTooltip)
        or string.format("%s — %s", vm.eliteLevelLabel, vm.courtBadge)

    if garrisonTooltip and garrisonTooltip.SetText then
        garrisonTooltip:SetText(garrisonBody, vm.garrisonLabel)
    end
    if eliteTooltip and eliteTooltip.SetText then
        eliteTooltip:SetText(eliteBody, vm.eliteLabel)
    end

    return vm
end

---Steps a social tier up or down (clamped between NoRations and LargeRations).
---@param tier string "commoners"|"garrison"|"elite"
---@param delta number -1 or +1
---@param rc? table
---@return boolean ok, string? newLevel, string? err
stepTier = function(tier, delta, rc)
    local targetRc = resolveRationController(rc)
    local current = targetRc:getTierRationLevel(tier)
    if not current then
        return false, nil, "invalid_tier"
    end
    local idx = TIER_INDEX[current] or 3
    local step = delta or 1
    local nextIdx = math.max(1, math.min(#TIER_LEVELS, idx + step))
    local nextLevel = TIER_LEVELS[nextIdx]
    local ok, err = targetRc:setTierRationLevel(tier, nextLevel)
    if ok then
        syncTierUI(targetRc)
        return true, nextLevel, nil
    end
    return false, nil, err
end

---Cycles a social tier forward wrapping from LargeRations back to NoRations.
---@param tier string
---@param rc? table
---@return boolean ok, string? newLevel, string? err
cycleTierForward = function(tier, rc)
    local targetRc = resolveRationController(rc)
    local current = targetRc:getTierRationLevel(tier)
    if not current then
        return false, nil, "invalid_tier"
    end
    local idx = TIER_INDEX[current] or 3
    local nextIdx = (idx % #TIER_LEVELS) + 1
    local nextLevel = TIER_LEVELS[nextIdx]
    local ok, err = targetRc:setTierRationLevel(tier, nextLevel)
    if ok then
        syncTierUI(targetRc)
        return true, nextLevel, nil
    end
    return false, nil, err
end

---Sets a social tier directly and syncs the Granary UI.
---@param tier string
---@param level string
---@param rc? table
---@return boolean ok, string? err
local function setTierLevel(tier, level, rc)
    local targetRc = resolveRationController(rc)
    local ok, err = targetRc:setTierRationLevel(tier, level)
    if ok then
        syncTierUI(targetRc)
    end
    return ok, err
end

local widgets = {
    backButton = backButton,
    pointerHand = pointerHand,
    moodImage = MoodImage,
    moodText = moodFoodGui,
    commonerButtons = {
        NoRations = noRationButton,
        SmallRations = halfRationButton,
        NormalRations = fullRationButton,
        ExtraRations = extraRationButton,
        LargeRations = doubleRationButton,
    },
    tierCard = tierCard,
    garrisonLabelText = garrisonLabelText,
    garrisonBadgeText = garrisonBadgeText,
    garrisonPrevButton = garrisonPrevButton,
    garrisonValueButton = garrisonValueButton,
    garrisonNextButton = garrisonNextButton,
    garrisonTooltip = garrisonTooltip,
    eliteLabelText = eliteLabelText,
    eliteBadgeText = eliteBadgeText,
    elitePrevButton = elitePrevButton,
    eliteValueButton = eliteValueButton,
    eliteNextButton = eliteNextButton,
    eliteTooltip = eliteTooltip,
    suspendedText = suspendedText,
}

return {
    MoodImage,
    moodFoodGui,
    syncTierUI = syncTierUI,
    stepTier = stepTier,
    cycleTierForward = cycleTierForward,
    setTierLevel = setTierLevel,
    setRations = setRations,
    buildTierViewModel = buildTierViewModel,
    TIER_LEVELS = TIER_LEVELS,
    widgets = widgets,
    scale = scale,
}
