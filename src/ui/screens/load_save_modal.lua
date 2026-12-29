-- Load/Save Modal: SKV2 save browser backed by src/core/save.lua.
-- Supports both "load" and "save" modes with slot naming, metadata preview, and delete confirmation.

local Layout = require("src.ui.layout")
local Save = require("src.core.save")

local LoadSaveModal = {}
LoadSaveModal.__index = LoadSaveModal

---@param opts? table { mode = "load"|"save", onLoad, onSave, onClose }
---@return table
function LoadSaveModal.new(opts)
    local options = opts or {}
    local self = setmetatable({
        id = "load_save_modal",
        mode = options.mode == "save" and "save" or "load",
        entries = {},
        selectedSlot = nil,
        slotNameText = options.defaultSlot or "kingdom_1",
        statusMessage = nil,
        statusIsError = false,
        confirmDeleteSlot = nil,
        onLoad = options.onLoad,
        onSave = options.onSave,
        onClose = options.onClose,
    }, LoadSaveModal)
    self:refresh()
    return self
end

function LoadSaveModal:refresh()
    self.entries = Save.listSaves()
    self.confirmDeleteSlot = nil
    if self.selectedSlot then
        local found = false
        for i = 1, #self.entries do
            if self.entries[i].slot == self.selectedSlot then
                found = true
                break
            end
        end
        if not found then
            self.selectedSlot = nil
        end
    end
    if not self.selectedSlot and self.entries[1] then
        self.selectedSlot = self.entries[1].slot
        if self.mode == "save" and (self.slotNameText == "" or self.slotNameText == nil) then
            self.slotNameText = self.selectedSlot
        end
    end
end

function LoadSaveModal:setStatus(msg, isError)
    self.statusMessage = msg
    self.statusIsError = isError == true
end

function LoadSaveModal:findSelectedEntry()
    if not self.selectedSlot then return nil end
    for i = 1, #self.entries do
        if self.entries[i].slot == self.selectedSlot then
            return self.entries[i]
        end
    end
    return nil
end

function LoadSaveModal:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH)
    local panelR = Layout.center(screenW, screenH, 620, 460)
    local title = self.mode == "save" and "Save Kingdom (SKV2)" or "Load Kingdom (SKV2)"
    widgets:drawPanel(panelR, {
        id = "load_save_panel",
        title = title,
        goldTrim = true,
        onClose = self.onClose,
    })

    local inner = Layout.inset(panelR, 20, 52, 20, 18)
    local listItems = {}
    for i = 1, #self.entries do
        local e = self.entries[i]
        local hdr = e.header or {}
        local preset = (e.meta and e.meta.preset) or "world"
        local sizeKb = math.max(1, math.floor((e.size or 0) / 1024 + 0.5))
        listItems[#listItems + 1] = {
            key = e.slot,
            label = e.slot,
            sublabel = string.format("%s | Seed %d | Tick %d | %d ents", preset, hdr.seed or 0, hdr.tick or 0, hdr.aliveCount or 0),
            rightText = sizeKb .. " KB",
        }
    end

    local inputRowH = self.mode == "save" and 44 or 0
    local listH = inner.h - 58 - inputRowH - 22
    local listR = Layout.rect(inner.x, inner.y, 330, listH)
    widgets:drawScrollList("ls:list", listR, listItems, {
        rowH = 42,
        selectedKey = self.selectedSlot,
        onSelect = function(item)
            self.selectedSlot = item.key
            self.confirmDeleteSlot = nil
            if self.mode == "save" then
                self.slotNameText = item.key
            end
        end,
    })
    if #listItems == 0 then
        widgets:drawText("No SKV2 saves found.", listR.x + 14, listR.y + 18, {
            color = widgets.theme.colors.textMuted,
            fontSize = 12,
        })
    end

    local detailR = Layout.rect(listR.x + listR.w + 14, inner.y, inner.w - listR.w - 14, listH)
    widgets:drawPanel(detailR, {
        id = "ls:detail",
        bg = widgets.theme.colors.panelBgAlt,
        blockClicks = false,
    })
    local sel = self:findSelectedEntry()
    local c = widgets.theme.colors
    if sel then
        local hdr = sel.header or {}
        widgets:drawText(sel.slot, detailR.x + 12, detailR.y + 12, {
            fontKind = "heading",
            fontSize = 16,
            color = c.textGold,
        })
        widgets:drawText(string.format("Format: %s v%d", hdr.magic or "SKV2", hdr.schemaVersion or 2), detailR.x + 12, detailR.y + 42, { fontSize = 12 })
        widgets:drawText(string.format("Preset: %s", (sel.meta and sel.meta.preset) or "-"), detailR.x + 12, detailR.y + 62, { fontSize = 12 })
        widgets:drawText(string.format("Seed: %d", hdr.seed or 0), detailR.x + 12, detailR.y + 82, { fontSize = 12 })
        widgets:drawText(string.format("World: %d × %d", (hdr.chunksW or 0) * 32, (hdr.chunksH or 0) * 32), detailR.x + 12, detailR.y + 102, { fontSize = 12 })
        widgets:drawText(string.format("Entities: %d", hdr.aliveCount or 0), detailR.x + 12, detailR.y + 122, { fontSize = 12 })
        widgets:drawText(string.format("Tick: %d", hdr.tick or 0), detailR.x + 12, detailR.y + 142, { fontSize = 12 })

        local delR = Layout.rect(detailR.x + 12, detailR.y + detailR.h - 42, detailR.w - 24, 30)
        local confirming = self.confirmDeleteSlot == sel.slot
        widgets:drawButton("ls:delete", delR, confirming and "Confirm Delete?" or "Delete Save", {
            fontSize = 12,
            textColor = confirming and c.bad or c.text,
            onClick = function()
                if self.confirmDeleteSlot ~= sel.slot then
                    self.confirmDeleteSlot = sel.slot
                else
                    local ok, err = Save.delete(sel.slot)
                    if ok then
                        self:setStatus("Deleted save '" .. sel.slot .. "'.", false)
                    else
                        self:setStatus("Delete failed: " .. tostring(err), true)
                    end
                    self:refresh()
                end
            end,
        })
    else
        widgets:drawText("Select a save slot to inspect.", detailR.x + 12, detailR.y + 16, {
            color = c.textMuted,
            fontSize = 12,
            wrapWidth = detailR.w - 24,
        })
    end

    local nextY = listR.y + listR.h + 10
    if self.mode == "save" then
        widgets:drawText("Slot Name:", inner.x, nextY + 8, {
            fontSize = 13,
            color = c.textMuted,
        })
        widgets:drawTextInput("ls:slot_name", Layout.rect(inner.x + 92, nextY + 2, inner.w - 92, 32), self.slotNameText, {
            maxLen = 40,
            filter = "^[%w_%-%s%.]+$",
            placeholder = "kingdom_1",
            onChange = function(v) self.slotNameText = v end,
            onSubmit = function(v)
                if self.onSave then self.onSave(v) end
            end,
        })
        nextY = nextY + inputRowH
    end

    if self.statusMessage then
        widgets:drawText(self.statusMessage, inner.x, nextY - 2, {
            fontSize = 12,
            color = self.statusIsError and c.bad or c.good,
        })
    end

    local footerCols = Layout.columns(Layout.rect(inner.x, panelR.y + panelR.h - 54, inner.w, 38), 3, 12)
    widgets:drawButton("ls:cancel", footerCols[1], "Cancel", {
        onClick = function() if self.onClose then self.onClose() end end,
    })
    widgets:drawButton("ls:refresh", footerCols[2], "Refresh", {
        onClick = function() self:refresh() end,
    })
    if self.mode == "save" then
        widgets:drawButton("ls:confirm", footerCols[3], "Save Game", {
            selected = true,
            disabled = self.slotNameText == "",
            onClick = function()
                if self.onSave then self.onSave(self.slotNameText) end
            end,
        })
    else
        widgets:drawButton("ls:confirm", footerCols[3], "Load Game", {
            selected = true,
            disabled = sel == nil,
            onClick = function()
                if sel and self.onLoad then self.onLoad(sel.slot) end
            end,
        })
    end
end

function LoadSaveModal:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "modal",
        modal = true,
        cancelPop = true,
        onCancel = function()
            if self.onClose then
                self.onClose()
                return false
            end
            return true
        end,
        onMousePressed = function(x, y, button)
            widgets:handleMousePressed(x, y, button)
            return true
        end,
        onMouseMoved = function(x, y)
            widgets:handleMouseMoved(x, y)
            return true
        end,
        onMouseReleased = function(x, y, button)
            widgets:handleMouseReleased(x, y, button)
            return true
        end,
        onWheelMoved = function(dx, dy)
            widgets:handleWheelMoved(dx, dy)
            return true
        end,
        onKeyPressed = function(key)
            if widgets.focusedInputId then
                return widgets:handleKeyPressed(key)
            end
            return false
        end,
        onTextInput = function(text)
            return widgets:handleTextInput(text)
        end,
    }
end

return LoadSaveModal
