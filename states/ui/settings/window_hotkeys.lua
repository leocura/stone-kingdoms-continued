local widgets = require("states.ui.settings.widgets")
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local KeybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")

local ROWS_PER_PAGE = 5
local LABEL_COLOR = { 1, 1, 1 }
local KEY_COLOR = { 0.95, 0.88, 0.68 }

local HOTKEY_ORDER = {
    { event = EVENT.CamUp, label = "Camera Up" },
    { event = EVENT.CamDown, label = "Camera Down" },
    { event = EVENT.CamLeft, label = "Camera Left" },
    { event = EVENT.CamRight, label = "Camera Right" },
    { event = EVENT.CenterViewToKeep, label = "Center on Keep" },
    { event = EVENT.CenterViewToGranary, label = "Center on Granary" },
    { event = EVENT.ToggleLedger, label = "Toggle Ledger" },
    { event = EVENT.LedgerTabCycle, label = "Cycle Ledger Tab" },
    { event = EVENT.ToggleBrush, label = "Toggle Brush" },
    { event = EVENT.ToggleDestruction, label = "Destruction Mode" },
    { event = EVENT.IncreaseGameSpeed, label = "Increase Speed" },
    { event = EVENT.DecreaseGameSpeed, label = "Decrease Speed" },
    { event = EVENT.NormalizeGameSpeed, label = "Normal Speed" },
    { event = EVENT.ToggleDebugView, label = "Debug View" },
    { event = EVENT.Screenshot, label = "Screenshot" },
    { event = EVENT.Escape, label = "Back / Pause" },
    { event = EVENT.ActionBar1, label = "Action Bar 1" },
    { event = EVENT.ActionBar2, label = "Action Bar 2" },
    { event = EVENT.ActionBar3, label = "Action Bar 3" },
    { event = EVENT.ActionBar4, label = "Action Bar 4" },
    { event = EVENT.ActionBar5, label = "Action Bar 5" },
    { event = EVENT.ActionBar6, label = "Action Bar 6" },
    { event = EVENT.ActionBar7, label = "Action Bar 7" },
    { event = EVENT.ActionBar8, label = "Action Bar 8" },
    { event = EVENT.ActionBar9, label = "Action Bar 9" },
    { event = EVENT.ActionBar10, label = "Action Bar 10" },
    { event = EVENT.ActionBar11, label = "Action Bar 11" },
    { event = EVENT.ActionBar12, label = "Action Bar 12" },
}

local function formatBinding(eventName)
    local keys = KeybindManager.keybinds and KeybindManager.keybinds[eventName]
    if type(keys) ~= "table" or #keys == 0 then
        return "Unbound"
    end
    local formatted = {}
    for i = 1, #keys do
        formatted[i] = string.upper(tostring(keys[i]))
    end
    return table.concat(formatted, " / ")
end

local elements = {}
local rows = {}
local totalPages = math.max(1, math.ceil(#HOTKEY_ORDER / ROWS_PER_PAGE))
local currentPage = 1

local function registerElement(el)
    elements[#elements + 1] = el
end

for i = 1, ROWS_PER_PAGE do
    local row = widgets.addRow(elements, i, true)
    local textHeight = loveframes.font_vera_bold:getHeight()
    local textY = row.y + (row.height - textHeight) / 2

    local actionLabel = loveframes.Create("text")
    actionLabel:SetState(states.STATE_SETTINGS)
    actionLabel:SetFont(loveframes.font_vera_bold)
    actionLabel:SetPos(row.x + row.xpadding, textY)
    actionLabel.disablehover = true
    registerElement(actionLabel)

    local keyLabel = loveframes.Create("text")
    keyLabel:SetState(states.STATE_SETTINGS)
    keyLabel:SetFont(loveframes.font_vera_bold)
    keyLabel:SetPos(row.x + row.width - row.xpadding, textY)
    keyLabel.disablehover = true
    registerElement(keyLabel)

    rows[i] = {
        row = row,
        textY = textY,
        actionLabel = actionLabel,
        keyLabel = keyLabel,
    }
end

local navRow = widgets.addRow(elements, 6, false)
local buttonWidth = widgets.images.button:getWidth()
local buttonHeight = widgets.images.button:getHeight()

local function addNavButton(x, scaleX, scaleY, text, cb)
    local bw = buttonWidth * scaleX
    local bh = buttonHeight * scaleY
    local y = navRow.y + (navRow.height - bh) / 2
    local textWidth = loveframes.font_vera_bold:getWidth(text)
    local textHeight = loveframes.font_vera_bold:getHeight()

    local btn = loveframes.Create("image")
    btn:SetState(states.STATE_SETTINGS)
    btn:SetImage(widgets.images.button)
    btn:SetScaleX(scaleX)
    btn:SetScaleY(scaleY)
    btn:SetPos(x, y)
    btn.OnMouseEnter = function(self) self:SetImage(widgets.images.buttonHover) end
    btn.OnMouseDown = function(self) self:SetImage(widgets.images.buttonDown) end
    btn.OnMouseExit = function(self) self:SetImage(widgets.images.button) end
    btn.OnClick = function(self)
        cb(self)
    end
    registerElement(btn)

    local lbl = loveframes.Create("text", btn)
    lbl:SetState(states.STATE_SETTINGS)
    lbl.disablehover = true
    lbl:SetFont(loveframes.font_vera_bold)
    lbl:SetPos(x + (bw - textWidth) / 2, y + (bh - textHeight) / 2)
    lbl:SetText({ { color = LABEL_COLOR }, text })
    registerElement(lbl)

    return btn
end

local pageLabel = loveframes.Create("text")
pageLabel:SetState(states.STATE_SETTINGS)
pageLabel:SetFont(loveframes.font_vera_bold)
pageLabel.disablehover = true
registerElement(pageLabel)

local navScaleX = 0.3
local navScaleY = 0.7
local navBtnW = buttonWidth * navScaleX
local prevX = navRow.x + navRow.xpadding
local pageLabelBoxW = buttonWidth * 0.7
local nextX = prevX + navBtnW + pageLabelBoxW

local function refreshPage()
    local startIdx = (currentPage - 1) * ROWS_PER_PAGE + 1
    for i = 1, ROWS_PER_PAGE do
        local entry = HOTKEY_ORDER[startIdx + i - 1]
        local slot = rows[i]
        if entry then
            local keyText = formatBinding(entry.event)
            local keyWidth = loveframes.font_vera_bold:getWidth(keyText)
            slot.actionLabel:SetText({ { color = LABEL_COLOR }, entry.label })
            slot.keyLabel:SetText({ { color = KEY_COLOR }, keyText })
            slot.keyLabel:SetPos(slot.row.x + slot.row.width - slot.row.xpadding - keyWidth, slot.textY)
        else
            slot.actionLabel:SetText({ { color = LABEL_COLOR }, "" })
            slot.keyLabel:SetText({ { color = KEY_COLOR }, "" })
        end
    end

    local pageText = string.format("%d / %d", currentPage, totalPages)
    local pageW = loveframes.font_vera_bold:getWidth(pageText)
    local pageH = loveframes.font_vera_bold:getHeight()
    pageLabel:SetText({ { color = LABEL_COLOR }, pageText })
    pageLabel:SetPos(prevX + navBtnW + (pageLabelBoxW - pageW) / 2, navRow.y + (navRow.height - pageH) / 2)
end

addNavButton(prevX, navScaleX, navScaleY, "<", function()
    currentPage = currentPage > 1 and (currentPage - 1) or totalPages
    refreshPage()
end)

addNavButton(nextX, navScaleX, navScaleY, ">", function()
    currentPage = currentPage < totalPages and (currentPage + 1) or 1
    refreshPage()
end)

widgets.addButton(elements, navRow, "Reset", widgets.alignment.RIGHT, function()
    KeybindManager:initialize()
    if KeybindManager.saveKeybinds then
        pcall(KeybindManager.saveKeybinds, KeybindManager)
    end
    refreshPage()
end)

refreshPage()

return elements
