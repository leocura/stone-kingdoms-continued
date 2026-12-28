local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local ActionBarButton = require("states.ui.ActionBarButton")
local GatehouseBehavior = require("objects.Combat.GatehouseBehavior")

local scale = actionBar.element.scalex
local GatehouseUI = {}

GatehouseUI.scale = scale
GatehouseUI.currentStructure = nil

local cardImage = love.graphics.newImage("assets/ui/back_ab.png")

local function getGatehouseLocaleTable()
    local lc = package.loaded["objects.Controllers.LanguageController"]
    local fort = lc and lc.lines and lc.lines.fortifications
    if type(fort) == "table" and type(fort.gatehouse) == "table" then
        return fort.gatehouse
    end
    return nil
end

local function gateText(key, fallback)
    local tbl = getGatehouseLocaleTable()
    local val = tbl and tbl[key]
    if type(val) == "string" and val ~= "" then
        return val
    end
    return fallback
end

local function gateFormat(key, fallback, ...)
    local tpl = gateText(key, fallback)
    local ok, formatted = pcall(string.format, tpl, ...)
    if ok then
        return formatted
    end
    local okFb, fbFormatted = pcall(string.format, fallback, ...)
    return okFb and fbFormatted or tostring(tpl)
end

local DISPLAY_NAME_KEYS = {
    StoneGate = { "stoneGatehouse", "Stone Gatehouse" },
    StoneGateEast = { "stoneGatehouse", "Stone Gatehouse" },
    StoneGateSouth = { "stoneGatehouse", "Stone Gatehouse" },
    StoneGateBig = { "largeStoneGatehouse", "Large Stone Gatehouse" },
    StoneGateBigEast = { "largeStoneGatehouse", "Large Stone Gatehouse" },
    StoneGateBigSouth = { "largeStoneGatehouse", "Large Stone Gatehouse" },
    StoneGateEastBig = { "largeStoneGatehouse", "Large Stone Gatehouse" },
    StoneGateSouthBig = { "largeStoneGatehouse", "Large Stone Gatehouse" },
    WoodenGate = { "woodenGatehouse", "Wooden Gatehouse" },
    WoodenGateEast = { "woodenGatehouse", "Wooden Gatehouse" },
    WoodenGateSouth = { "woodenGatehouse", "Wooden Gatehouse" },
    WoodenGateBig = { "largeWoodenGatehouse", "Large Wooden Gatehouse" },
    WoodenGateBigEast = { "largeWoodenGatehouse", "Large Wooden Gatehouse" },
    WoodenGateBigSouth = { "largeWoodenGatehouse", "Large Wooden Gatehouse" },
    WoodenGateEastBig = { "largeWoodenGatehouse", "Large Wooden Gatehouse" },
    WoodenGateSouthBig = { "largeWoodenGatehouse", "Large Wooden Gatehouse" },
    Drawbridge = { "drawbridge", "Drawbridge" },
    DrawbridgeEast = { "drawbridge", "Drawbridge" },
    DrawbridgeSouth = { "drawbridge", "Drawbridge" },
}

local BADGE_KEYS = {
    ["Open (Auto)"] = "statusOpenAuto",
    ["Closed (Auto)"] = "statusClosedAuto",
    ["Locked Open"] = "statusLockedOpen",
    ["Locked Closed"] = "statusLockedClosed",
    ["Contested!"] = "statusContested",
    ["Captured!"] = "statusCaptured",
}

local function localizeBadge(rawBadge)
    local key = BADGE_KEYS[rawBadge]
    if key then
        return gateText(key, rawBadge)
    end
    return rawBadge
end

local MODE_OPTIONS = {
    {
        id = "auto",
        labelKey = "auto",
        label = "Auto",
        tooltipKey = "autoTooltip",
        tooltip = "Auto: Friendly troops pass freely; slams shut when hostiles approach within 3.5 tiles.",
    },
    {
        id = "locked_open",
        labelKey = "lockOpen",
        label = "Lock Open",
        tooltipKey = "lockOpenTooltip",
        tooltip = "Lock Open: Keeps passage open to all units.",
    },
    {
        id = "locked_closed",
        labelKey = "lockClosed",
        label = "Lock Closed",
        tooltipKey = "lockClosedTooltip",
        tooltip = "Lock Closed: Keeps passage sealed against all ground traffic.",
    },
}

local function createTooltipFor(widget, title, body)
    local tooltip = loveframes.Create("tooltip")
    if tooltip and tooltip.SetObject then
        tooltip:SetObject(widget)
        if tooltip.SetState then
            tooltip:SetState(states.STATE_GATEHOUSE)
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
    card:SetState(states.STATE_GATEHOUSE)
    card:SetImage(cardImage)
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

local function formatButtonDraw(btn)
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
        if love.graphics.printf then
            love.graphics.printf(label, x + 4, ty, math.max(1, w - 8), "center")
        end
        love.graphics.pop()
    end
end

local function makeTextWidget(x, y, maxW, color)
    local txt = loveframes.Create("text")
    txt:SetState(states.STATE_GATEHOUSE)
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

local function isDrawbridgeStruct(struct)
    return struct ~= nil and struct.isLowered ~= nil
end

---Builds a headless-inspectable view model for a Gatehouse or Drawbridge panel.
---@param structure table|nil
---@return table
function GatehouseUI.buildViewModel(structure)
    local target = structure or GatehouseUI.currentStructure or actionBar.chosenGatehouse
    local isBridge = isDrawbridgeStruct(target)
    local className = target and target.class and target.class.name or ""
    local nameDef = DISPLAY_NAME_KEYS[className]
    local title
    if nameDef then
        title = gateText(nameDef[1], nameDef[2])
    elseif isBridge then
        title = gateText("drawbridge", "Drawbridge")
    else
        title = gateText("stoneGatehouse", "Gatehouse")
    end
    local health = target and math.max(0, math.floor(target.health or 0)) or 0
    local maxHealth = target and math.max(1, math.floor(target.maxHealth or health or 1)) or 1
    local mode = "auto"
    if target then
        if isBridge then
            mode = (target.getBridgeMode and target:getBridgeMode()) or target.bridgeMode or "auto"
        else
            mode = (target.getGateMode and target:getGateMode()) or target.gateMode or "auto"
        end
    end
    local rawBadge = target and (target.getStatusBadge and target:getStatusBadge() or GatehouseBehavior.getStatusBadge(target))
        or "Open (Auto)"
    local badge = localizeBadge(rawBadge)

    local noneText = gateText("linkedNone", "None")
    local linkedLabel = gateFormat("linkedDrawbridge", "Linked Drawbridge: %s", noneText)
    local hasLinkedDrawbridge = false
    local linkedDrawbridgeStatus = nil
    local linkedGatehouseStatus = nil
    if target then
        if isBridge then
            local gate = target.getLinkedGatehouse and target:getLinkedGatehouse() or nil
            if gate then
                linkedGatehouseStatus = localizeBadge(GatehouseBehavior.getStatusBadge(gate))
                linkedLabel = gateFormat("linkedGatehouse", "Linked Gatehouse: %s", linkedGatehouseStatus)
            else
                linkedLabel = gateFormat("linkedGatehouse", "Linked Gatehouse: %s", noneText)
            end
        else
            local bridge = target.getLinkedDrawbridge and target:getLinkedDrawbridge() or nil
            if bridge then
                hasLinkedDrawbridge = true
                linkedDrawbridgeStatus = bridge.isLowered
                    and gateText("stateLowered", "Lowered")
                    or gateText("stateRaised", "Raised")
                linkedLabel = gateFormat("linkedDrawbridge", "Linked Drawbridge: %s", linkedDrawbridgeStatus)
            end
        end
    end

    local options = {}
    for _, opt in ipairs(MODE_OPTIONS) do
        options[#options + 1] = {
            id = opt.id,
            label = gateText(opt.labelKey, opt.label),
            tooltip = gateText(opt.tooltipKey, opt.tooltip),
            selected = (mode == opt.id),
        }
    end

    return {
        hasStructure = target ~= nil,
        isDrawbridge = isBridge,
        className = className,
        title = title,
        health = health,
        maxHealth = maxHealth,
        hpLabel = gateFormat("hpLabel", "HP: %d / %d", health, maxHealth),
        mode = mode,
        rawBadge = rawBadge,
        badge = badge,
        statusLabel = gateFormat("statusLabel", "Status: %s", badge),
        captured = target ~= nil and not isBridge and target.capturedByFaction ~= nil and target.capturedByFaction ~= 0,
        contested = target ~= nil and not isBridge and target.contested == true,
        captureProgress = target and not isBridge and (target.captureProgress or 0) or 0,
        hasLinkedDrawbridge = hasLinkedDrawbridge,
        linkedDrawbridgeStatus = linkedDrawbridgeStatus,
        linkedGatehouseStatus = linkedGatehouseStatus,
        linkedLabel = linkedLabel,
        options = options,
    }
end

-- Slot 12 standard Back button
local backButton = ActionBarButton:new(
    love.graphics.newImage("assets/ui/back_ab.png"),
    states.STATE_GATEHOUSE,
    12
)
backButton:setOnClick(function()
    GatehouseUI.setStructure(nil)
    actionBar:switchMode()
end)
if type(actionBar.registerGroup) == "function" then
    actionBar:registerGroup("gatehouse", { backButton })
end

-- Parchment cards inside ActionBar tray (x = 244..914, y = 112..188)
local baseX = framesActionBar.frFull.x
local baseY = framesActionBar.frFull.y
local leftCard = makeParchmentCard(baseX + 244 * scale, baseY + 112 * scale, 320 * scale, 76 * scale)
local rightCard = makeParchmentCard(baseX + 572 * scale, baseY + 112 * scale, 342 * scale, 76 * scale)

local titleText = makeTextWidget(baseX + 252 * scale, baseY + 116 * scale, 304 * scale, { 0.14, 0.10, 0.06, 1 })
local hpText = makeTextWidget(baseX + 252 * scale, baseY + 133 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })
local statusText = makeTextWidget(baseX + 252 * scale, baseY + 150 * scale, 304 * scale, { 0.16, 0.34, 0.10, 1 })
local linkedText = makeTextWidget(baseX + 252 * scale, baseY + 167 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })

local modeButtons = {}
local modeTooltips = {}
for i, opt in ipairs(MODE_OPTIONS) do
    local btnX = baseX + (578 + (i - 1) * 111) * scale
    local btnY = baseY + 124 * scale
    local btnW = 106 * scale
    local btnH = 52 * scale

    local btn = loveframes.Create("button")
    btn:SetState(states.STATE_GATEHOUSE)
    btn:SetPos(btnX, btnY)
    btn:SetSize(btnW, btnH)
    btn:SetText(opt.label)
    btn._modeId = opt.id
    btn._selected = false
    formatButtonDraw(btn)
    btn.OnClick = function(self)
        if self._modeId then
            GatehouseUI.selectMode(self._modeId)
        end
    end

    modeButtons[i] = btn
    modeTooltips[i] = createTooltipFor(btn, opt.label, opt.tooltip)
end

GatehouseUI.widgets = {
    backButton = backButton,
    leftCard = leftCard,
    rightCard = rightCard,
    titleText = titleText,
    hpText = hpText,
    statusText = statusText,
    linkedText = linkedText,
    modeButtons = modeButtons,
    modeTooltips = modeTooltips,
}

---Refreshes the Gatehouse / Drawbridge ActionBar UI widgets.
---@param structure? table
---@return table viewModel
function GatehouseUI.refreshUI(structure)
    if structure ~= nil then
        GatehouseUI.currentStructure = structure
    end
    local vm = GatehouseUI.buildViewModel(structure)

    titleText:SetText({
        { color = { 0.14, 0.10, 0.06, 1 } },
        vm.title,
    })
    hpText:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        vm.hpLabel,
    })

    local badgeColor = { 0.16, 0.34, 0.10, 1 }
    if vm.rawBadge == "Captured!" then
        badgeColor = { 0.65, 0.12, 0.10, 1 }
    elseif vm.rawBadge == "Contested!" then
        badgeColor = { 0.62, 0.32, 0.06, 1 }
    elseif vm.rawBadge == "Closed (Auto)" or vm.rawBadge == "Locked Closed" then
        badgeColor = { 0.36, 0.18, 0.06, 1 }
    end
    statusText:SetText({
        { color = badgeColor },
        vm.statusLabel,
    })
    linkedText:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        vm.linkedLabel,
    })

    for i, opt in ipairs(vm.options) do
        local btn = modeButtons[i]
        if btn then
            btn._modeId = opt.id
            btn._selected = opt.selected
            btn:SetText(opt.label)
        end
        local tip = modeTooltips[i]
        if tip and tip.SetText then
            tip:SetText(opt.tooltip or "", opt.label or "")
        end
    end

    return vm
end

---Binds a Gatehouse or Drawbridge instance to the panel and refreshes the display.
---@param structure table|nil
---@return table|nil
function GatehouseUI.setStructure(structure)
    GatehouseUI.currentStructure = structure
    actionBar.chosenGatehouse = structure
    GatehouseUI.refreshUI(structure)
    return structure
end

---Selects a mode ("auto", "locked_open", "locked_closed") on the active Gatehouse or Drawbridge.
---@param mode string
---@return boolean, string?
function GatehouseUI.selectMode(mode)
    local target = GatehouseUI.currentStructure or actionBar.chosenGatehouse
    if not target then
        return false, "no_structure"
    end
    local ok, res
    if isDrawbridgeStruct(target) then
        ok, res = target:setBridgeMode(mode)
    elseif target.setGateMode then
        ok, res = target:setGateMode(mode)
    else
        return false, "unsupported_structure"
    end
    if not ok then
        return false, res
    end
    GatehouseUI.refreshUI(target)
    return true, res
end

return GatehouseUI
