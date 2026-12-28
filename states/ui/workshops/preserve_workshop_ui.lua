local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local ActionBarButton = require("states.ui.ActionBarButton")
local EconomyText = require("objects.Economy.EconomyText")

local scale = actionBar.element.scalex
local PreserveWorkshopUI = {}

PreserveWorkshopUI.scale = scale
PreserveWorkshopUI.currentWorkshop = nil

local BREAD_ICON_PATH = "assets/ui/goods/breadIcon.png"
local ALE_ICON_PATH = "assets/ui/goods/aleIcon.png"
local breadIconImage = love.graphics.newImage(BREAD_ICON_PATH)
local aleIconImage = love.graphics.newImage(ALE_ICON_PATH)

local function getWorkshopKind(workshop)
    if not workshop then
        return "bakery"
    end
    local className = workshop.class and workshop.class.name
    if className == "Brewery" or workshop.type == "Brewery" then
        return "brewery"
    end
    if className == "Bakery" or workshop.type == "Bakery" then
        return "bakery"
    end
    local valid = workshop.class and workshop.class.VALID_PRESERVE_MODES
    if type(valid) == "table" and (valid.spiced_ale or valid.ale) then
        return "brewery"
    end
    if workshop.preserveMode == "ale" or workshop.preserveMode == "spiced_ale" then
        return "brewery"
    end
    return "bakery"
end

local function createTooltipFor(widget, title, body)
    local tooltip = loveframes.Create("tooltip")
    if tooltip and tooltip.SetObject then
        tooltip:SetObject(widget)
        if tooltip.SetState then
            tooltip:SetState(states.STATE_PRESERVE_WORKSHOP)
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

local function makeParchmentCard(x, y, w, h)
    local card = loveframes.Create("image")
    card:SetState(states.STATE_PRESERVE_WORKSHOP)
    card:SetImage(breadIconImage)
    card:SetPos(x, y)
    card:SetSize(w, h)
    card.disablehover = true
    card.clickable = false
    card.Draw = function(self)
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
        love.graphics.pop()
    end
    return card
end

local function formatButtonDraw(btn, opts)
    local textLeftPad = (opts and opts.textLeftPad) or 0
    btn.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local x, y = self:GetX(), self:GetY()
        local w, h = self:GetWidth(), self:GetHeight()
        local hover = self:GetHover()
        local down = self:GetDown()
        local enabled = self:GetEnabled() and self:GetClickable()
        local selected = self._selected == true

        local bgR, bgG, bgB, bgA = 0.25, 0.19, 0.13, 0.92
        local brR, brG, brB, brA = 0.62, 0.48, 0.28, 0.95
        local txR, txG, txB, txA = 0.96, 0.91, 0.79, 1

        if not enabled then
            bgR, bgG, bgB, bgA = 0.22, 0.19, 0.16, 0.55
            brR, brG, brB, brA = 0.45, 0.39, 0.30, 0.50
            txR, txG, txB, txA = 0.62, 0.58, 0.50, 0.70
        elseif selected then
            bgR, bgG, bgB, bgA = 0.45, 0.32, 0.15, 0.98
            brR, brG, brB, brA = 0.95, 0.78, 0.34, 1
            txR, txG, txB, txA = 1, 0.97, 0.86, 1
        elseif down then
            bgR, bgG, bgB, bgA = 0.18, 0.14, 0.10, 0.96
            brR, brG, brB, brA = 0.84, 0.66, 0.34, 1
        elseif hover then
            bgR, bgG, bgB, bgA = 0.36, 0.27, 0.17, 0.95
            brR, brG, brB, brA = 0.86, 0.70, 0.38, 1
        end

        love.graphics.push("all")
        love.graphics.setColor(bgR, bgG, bgB, bgA)
        love.graphics.rectangle("fill", x, y, w, h, 4, 4)
        love.graphics.setColor(brR, brG, brB, brA)
        love.graphics.setLineWidth(selected and 2 or 1)
        love.graphics.rectangle("line", x, y, w, h, 4, 4)
        local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        love.graphics.setColor(txR, txG, txB, txA)
        local label = tostring(self:GetText() or "")
        local fh = (font and font.getHeight) and font:getHeight() or 12
        local ty = math.floor(y + (h - fh) * 0.5)
        local drawX = x + 4 + textLeftPad
        local drawW = math.max(1, w - 8 - textLeftPad)
        if love.graphics.printf then
            love.graphics.printf(label, drawX, ty, drawW, "center")
        end
        love.graphics.pop()
    end
end

local function makeTextWidget(x, y, maxW, color)
    local txt = loveframes.Create("text")
    txt:SetState(states.STATE_PRESERVE_WORKSHOP)
    local font = loveframes.basicfontsmall or loveframes.font_times_new_normal
    if font then
        txt:SetFont(font)
    end
    txt:SetPos(x, y)
    txt:SetMaxWidth(maxW)
    txt:SetShadow(false)
    txt:SetText({ { color = color or { 0.14, 0.10, 0.06, 1 } }, "" })
    txt.disablehover = true
    return txt
end

---Builds a headless-inspectable view model for Bakery or Brewery preservation UI.
---@param workshop table|nil
---@param ledger? table
---@return table
function PreserveWorkshopUI.buildViewModel(workshop, ledger)
    local targetWorkshop = workshop or PreserveWorkshopUI.currentWorkshop or actionBar.chosenPreserveWorkshop
    local targetLedger = ledger or _G.LedgerController
    local kind = getWorkshopKind(targetWorkshop)
    local rawMode = targetWorkshop and (
        (targetWorkshop.getPreserveMode and targetWorkshop:getPreserveMode()) or targetWorkshop.preserveMode
    )

    if kind == "brewery" then
        local mode = (rawMode == "spiced_ale") and "spiced_ale" or "ale"
        local standardLabel = EconomyText.get("workshop.standardAle", "Standard Ale")
        local spicedLabel = EconomyText.get("workshop.spicedAle", "Spiced Ale")
        local modeDisplayName = (mode == "spiced_ale") and spicedLabel or standardLabel

        local barley = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("barley")) or 0
        local smallAle = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("small_ale")) or 0
        local strongAle = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("strong_ale")) or 0
        local spicedAle = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("spiced_ale")) or 0

        return {
            hasWorkshop = targetWorkshop ~= nil,
            kind = "brewery",
            title = EconomyText.get("workshop.breweryTitle", "Brewery"),
            preserveMode = mode,
            modeDisplayName = modeDisplayName,
            modeLabel = EconomyText.format("workshop.currentMode", "Mode: %s", modeDisplayName),
            stock = {
                barley = barley,
                small_ale = smallAle,
                strong_ale = strongAle,
                spiced_ale = spicedAle,
            },
            stockLines = {
                string.format(
                    "%s: %d  |  %s: %d",
                    EconomyText.variantName("barley"),
                    barley,
                    EconomyText.variantName("small_ale"),
                    smallAle
                ),
                string.format(
                    "%s: %d  |  %s: %d",
                    EconomyText.variantName("strong_ale"),
                    strongAle,
                    EconomyText.variantName("spiced_ale"),
                    spicedAle
                ),
            },
            options = {
                {
                    id = "ale",
                    label = standardLabel,
                    tooltip = EconomyText.get(
                        "workshop.standardAleTooltip",
                        "Brews Small Ale or Strong Ale from Barley"
                    ),
                    iconPath = ALE_ICON_PATH,
                    tint = { 0.85, 0.72, 0.38, 1 },
                    selected = (mode == "ale"),
                },
                {
                    id = "spiced_ale",
                    label = spicedLabel,
                    tooltip = EconomyText.get(
                        "workshop.spicedAleTooltip",
                        "Brews aged Spiced Ale (+1.6 morale, minimal spoilage)"
                    ),
                    iconPath = ALE_ICON_PATH,
                    tint = { 0.66, 0.38, 0.16, 1 },
                    selected = (mode == "spiced_ale"),
                },
            },
        }
    end

    local mode = (rawMode == "hardtack") and "hardtack" or "bread"
    local freshLabel = EconomyText.get("workshop.freshBread", "Fresh Bread")
    local hardtackLabel = EconomyText.get("workshop.hardtack", "Hardtack")
    local modeDisplayName = (mode == "hardtack") and hardtackLabel or freshLabel

    local flour = (targetLedger and targetLedger.getCategoryTotal and targetLedger:getCategoryTotal("flour")) or 0
    local ryeBread = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("rye_bread")) or 0
    local whiteBread = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("white_bread")) or 0
    local hardtack = (targetLedger and targetLedger.getBalance and targetLedger:getBalance("hardtack")) or 0

    return {
        hasWorkshop = targetWorkshop ~= nil,
        kind = "bakery",
        title = EconomyText.get("workshop.bakeryTitle", "Bakery"),
        preserveMode = mode,
        modeDisplayName = modeDisplayName,
        modeLabel = EconomyText.format("workshop.currentMode", "Mode: %s", modeDisplayName),
        stock = {
            flour = flour,
            rye_bread = ryeBread,
            white_bread = whiteBread,
            hardtack = hardtack,
        },
        stockLines = {
            string.format(
                "%s: %d  |  %s: %d",
                EconomyText.categoryName("flour"),
                flour,
                EconomyText.variantName("hardtack"),
                hardtack
            ),
            string.format(
                "%s: %d  |  %s: %d",
                EconomyText.variantName("rye_bread"),
                ryeBread,
                EconomyText.variantName("white_bread"),
                whiteBread
            ),
        },
        options = {
            {
                id = "bread",
                label = freshLabel,
                tooltip = EconomyText.get(
                    "workshop.freshBreadTooltip",
                    "Bakes Rye Bread or White Bread (higher morale, spoils faster)"
                ),
                iconPath = BREAD_ICON_PATH,
                tint = { 0.96, 0.86, 0.62, 1 },
                selected = (mode == "bread"),
            },
            {
                id = "hardtack",
                label = hardtackLabel,
                tooltip = EconomyText.get(
                    "workshop.hardtackTooltip",
                    "Bakes long-lasting Hardtack (-0.25 morale, negligible spoilage)"
                ),
                iconPath = BREAD_ICON_PATH,
                tint = { 0.68, 0.58, 0.42, 1 },
                selected = (mode == "hardtack"),
            },
        },
    }
end

-- Slot 12 standard Back button
local backButton = ActionBarButton:new(
    love.graphics.newImage("assets/ui/back_ab.png"),
    states.STATE_PRESERVE_WORKSHOP,
    12
)
backButton:setOnClick(function()
    PreserveWorkshopUI.setWorkshop(nil)
    actionBar:switchMode()
end)
if type(actionBar.registerGroup) == "function" then
    actionBar:registerGroup("preserve_workshop", { backButton })
end

-- Parchment cards inside ActionBar tray (x = 244..914, y = 112..188)
local baseX = framesActionBar.frFull.x
local baseY = framesActionBar.frFull.y
local leftCard = makeParchmentCard(baseX + 244 * scale, baseY + 112 * scale, 320 * scale, 76 * scale)
local rightCard = makeParchmentCard(baseX + 572 * scale, baseY + 112 * scale, 342 * scale, 76 * scale)

local titleText = makeTextWidget(baseX + 252 * scale, baseY + 116 * scale, 304 * scale, { 0.14, 0.10, 0.06, 1 })
local modeText = makeTextWidget(baseX + 252 * scale, baseY + 133 * scale, 304 * scale, { 0.28, 0.16, 0.06, 1 })
local stockLine1Text = makeTextWidget(baseX + 252 * scale, baseY + 150 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })
local stockLine2Text = makeTextWidget(baseX + 252 * scale, baseY + 167 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })

local modeButtons = {}
local modeIcons = {}
local modeTooltips = {}

for i = 1, 2 do
    local btnX = baseX + (578 + (i - 1) * 168) * scale
    local btnY = baseY + 120 * scale
    local btnW = 160 * scale
    local btnH = 60 * scale

    local btn = loveframes.Create("button")
    btn:SetState(states.STATE_PRESERVE_WORKSHOP)
    btn:SetPos(btnX, btnY)
    btn:SetSize(btnW, btnH)
    btn:SetText("")
    btn._selected = false
    formatButtonDraw(btn, { textLeftPad = 32 * scale })
    btn.OnClick = function(self)
        if self._modeId then
            PreserveWorkshopUI.selectMode(self._modeId)
        end
    end

    local icon = loveframes.Create("image")
    icon:SetState(states.STATE_PRESERVE_WORKSHOP)
    icon:SetImage(breadIconImage)
    icon._boxX = btnX + 6 * scale
    icon._boxY = btnY + 16 * scale
    icon._boxW = 28 * scale
    icon._boxH = 28 * scale
    icon.disablehover = true
    icon.clickable = false

    modeButtons[i] = btn
    modeIcons[i] = icon
    modeTooltips[i] = createTooltipFor(btn, "", "")
end

PreserveWorkshopUI.widgets = {
    backButton = backButton,
    leftCard = leftCard,
    rightCard = rightCard,
    titleText = titleText,
    modeText = modeText,
    stockLine1Text = stockLine1Text,
    stockLine2Text = stockLine2Text,
    modeButtons = modeButtons,
    modeIcons = modeIcons,
    modeTooltips = modeTooltips,
}

---Refreshes the Bakery/Brewery preservation panel widgets.
---@param workshop? table
---@param ledger? table
---@return table viewModel
function PreserveWorkshopUI.refreshUI(workshop, ledger)
    if workshop ~= nil then
        PreserveWorkshopUI.currentWorkshop = workshop
    end
    local vm = PreserveWorkshopUI.buildViewModel(workshop, ledger)

    titleText:SetText({
        { color = { 0.14, 0.10, 0.06, 1 } },
        vm.title,
    })
    modeText:SetText({
        { color = { 0.36, 0.18, 0.06, 1 } },
        vm.modeLabel,
    })
    stockLine1Text:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        vm.stockLines[1] or "",
    })
    stockLine2Text:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        vm.stockLines[2] or "",
    })

    local iconImg = (vm.kind == "brewery") and aleIconImage or breadIconImage
    for i = 1, 2 do
        local btn = modeButtons[i]
        local icon = modeIcons[i]
        local tip = modeTooltips[i]
        local opt = vm.options[i]
        if opt then
            btn:SetVisible(true)
            btn._modeId = opt.id
            btn._selected = opt.selected
            btn:SetText(opt.label)

            icon:SetVisible(true)
            icon:SetImage(iconImg)
            local imgW = math.max(1, icon:GetImageWidth())
            local imgH = math.max(1, icon:GetImageHeight())
            local fitScale = math.min(icon._boxW / imgW, icon._boxH / imgH)
            local drawW = imgW * fitScale
            local drawH = imgH * fitScale
            icon:SetScaleX(fitScale)
            icon:SetScaleY(fitScale)
            icon:SetSize(drawW, drawH)
            icon:SetPos(
                icon._boxX + (icon._boxW - drawW) * 0.5,
                icon._boxY + (icon._boxH - drawH) * 0.5
            )
            local tint = opt.tint or { 1, 1, 1, 1 }
            icon:SetColor(tint[1], tint[2], tint[3], tint[4] or 1)

            if tip and tip.SetText then
                tip:SetText(opt.tooltip or "", opt.label or "")
            end
        end
    end

    return vm
end

---Binds a Bakery or Brewery instance to the panel and refreshes the display.
---@param workshop table|nil
---@return table|nil
function PreserveWorkshopUI.setWorkshop(workshop)
    PreserveWorkshopUI.currentWorkshop = workshop
    actionBar.chosenPreserveWorkshop = workshop
    PreserveWorkshopUI.refreshUI(workshop)
    return workshop
end

---Selects a preservation mode on the active Bakery or Brewery.
---@param mode string
---@return boolean, string?
function PreserveWorkshopUI.selectMode(mode)
    local ws = PreserveWorkshopUI.currentWorkshop or actionBar.chosenPreserveWorkshop
    if not ws then
        return false, "no_workshop"
    end
    local ok, err = ws:setPreserveMode(mode)
    if not ok then
        return false, err
    end
    PreserveWorkshopUI.refreshUI(ws)
    return true, mode
end

return PreserveWorkshopUI
