-- Settings Modal: Graphics, Sound, Hotkeys (KeybindManager), and Interface tabs.
-- Persists through config_file.lua and supports live resize and audio volume rescaling.
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local KeybindManager = require("src.core.keybinds")
local Locale = require("src.assets.locale")

local SettingsModal = {}
SettingsModal.__index = SettingsModal

SettingsModal.TABS = {
    { id = "graphics", label = "Graphics" },
    { id = "sound", label = "Sound" },
    { id = "hotkeys", label = "Hotkeys" },
    { id = "interface", label = "Interface" },
}

SettingsModal.RESOLUTIONS = {
    { label = "Auto / Desktop", w = 0, h = 0 },
    { label = "1280 × 720", w = 1280, h = 720 },
    { label = "1600 × 900", w = 1600, h = 900 },
    { label = "1920 × 1080", w = 1920, h = 1080 },
    { label = "2560 × 1440", w = 2560, h = 1440 },
}

local function cycleIndex(idx, delta, count)
    return ((idx - 1 + delta) % count) + 1
end

local function findResIndex(w, h)
    for i = 1, #SettingsModal.RESOLUTIONS do
        local r = SettingsModal.RESOLUTIONS[i]
        if r.w == (w or 0) and r.h == (h or 0) then
            return i
        end
    end
    return 1
end

local function findLocaleIndex(code)
    local upper = string.upper(code or "ENG")
    for i = 1, #Locale.SUPPORTED_UI_LOCALES do
        if Locale.SUPPORTED_UI_LOCALES[i] == upper then
            return i
        end
    end
    return 2 -- ENG
end

---@param opts table { config, keybinds, onApplyVideo, onApplyAudio, onApplyInterface, onClose }
---@return table
function SettingsModal.new(opts)
    local options = opts or {}
    return setmetatable({
        id = "settings_modal",
        config = options.config or {
            video = { resolutionWidth = 1280, resolutionHeight = 720, fullscreen = false, borderless = false, vsync = true, resizable = true, display = 1 },
            sound = { master = 100, effects = 100, speech = 100, music = 100 },
            camera = { holdRightButtonToPan = true, moveMouseToEdgesToPan = true, panCameraWithWASD = true, panCameraWithArrowKeys = true },
            interface = { language = "ENG", uiScale = 1.0, showTooltips = true },
        },
        keybinds = options.keybinds or KeybindManager.new(options.config),
        activeTab = "graphics",
        capturingActionId = nil,
        statusMessage = nil,
        onApplyVideo = options.onApplyVideo,
        onApplyAudio = options.onApplyAudio,
        onApplyInterface = options.onApplyInterface,
        onClose = options.onClose,
    }, SettingsModal)
end

function SettingsModal:applyAudio()
    local snd = self.config.sound
    local master = math.max(0, math.min(100, snd.master or 100)) / 100
    if love and love.audio and love.audio.setVolume then
        pcall(love.audio.setVolume, master)
    end
    if self.onApplyAudio then
        self.onApplyAudio(snd)
    end
end

function SettingsModal:applyVideo()
    local v = self.config.video
    if self.onApplyVideo then
        self.onApplyVideo(v)
    elseif love and love.window and love.window.setMode then
        local w = (v.resolutionWidth and v.resolutionWidth > 0) and v.resolutionWidth or 1280
        local h = (v.resolutionHeight and v.resolutionHeight > 0) and v.resolutionHeight or 720
        pcall(love.window.setMode, w, h, {
            fullscreen = v.fullscreen == true,
            fullscreentype = v.fullscreenType or "desktop",
            borderless = v.borderless == true,
            vsync = v.vsync == true and 1 or 0,
            resizable = v.resizable ~= false,
            display = v.display or 1,
        })
    end
end

function SettingsModal:applyInterface()
    if self.onApplyInterface then
        self.onApplyInterface(self.config.interface, self.config.camera)
    end
end

function SettingsModal:saveConfig()
    self.keybinds:syncToConfig(self.config)
    if self.config.save then
        local ok, err = pcall(self.config.save, self.config)
        self.statusMessage = ok and "Settings saved." or ("Save error: " .. tostring(err))
    else
        self.statusMessage = "Settings applied."
    end
end

local function drawGraphicsTab(self, widgets, area)
    local v = self.config.video
    local rows = Layout.vstack(area, 6, 34, 10)
    local resIdx = findResIndex(v.resolutionWidth, v.resolutionHeight)
    local resDef = SettingsModal.RESOLUTIONS[resIdx]
    widgets:drawStepper("set:res", rows[1], "Resolution", resDef.label, function()
        local nxt = SettingsModal.RESOLUTIONS[cycleIndex(resIdx, -1, #SettingsModal.RESOLUTIONS)]
        v.resolutionWidth, v.resolutionHeight = nxt.w, nxt.h
    end, function()
        local nxt = SettingsModal.RESOLUTIONS[cycleIndex(resIdx, 1, #SettingsModal.RESOLUTIONS)]
        v.resolutionWidth, v.resolutionHeight = nxt.w, nxt.h
    end)

    widgets:drawCheckbox("set:fs", rows[2], "Fullscreen", v.fullscreen == true, function(val) v.fullscreen = val end)
    widgets:drawCheckbox("set:bl", rows[3], "Borderless Window", v.borderless == true, function(val) v.borderless = val end)
    widgets:drawCheckbox("set:vs", rows[4], "VSync", v.vsync == true, function(val) v.vsync = val end)
    widgets:drawCheckbox("set:rz", rows[5], "Resizable Window", v.resizable ~= false, function(val) v.resizable = val end)

    widgets:drawButton("set:apply_gfx", Layout.rect(rows[6].x, rows[6].y, 180, 32), "Apply Display Mode", {
        fontSize = 12,
        onClick = function()
            self:applyVideo()
            self.statusMessage = "Display settings applied."
        end,
    })
end

local function drawSoundTab(self, widgets, area)
    local snd = self.config.sound
    local channels = {
        { key = "master", label = "Master Volume" },
        { key = "effects", label = "Effects Volume" },
        { key = "speech", label = "Speech Volume" },
        { key = "music", label = "Music Volume" },
    }
    local rows = Layout.vstack(area, 4, 38, 14)
    for i = 1, #channels do
        local ch = channels[i]
        local val = math.floor((snd[ch.key] or 100) + 0.5)
        widgets:drawText(string.format("%s: %d%%", ch.label, val), rows[i].x, rows[i].y + 10, {
            fontSize = 13,
            color = widgets.theme.colors.textMuted,
        })
        local slR = Layout.rect(rows[i].x + 190, rows[i].y + 6, rows[i].w - 200, 24)
        widgets:drawSlider("set:snd:" .. ch.key, slR, val, 0, 100, {
            step = 1,
            onChange = function(nextVal)
                snd[ch.key] = math.floor(nextVal + 0.5)
                self:applyAudio()
            end,
        })
    end
end

local function drawHotkeysTab(self, widgets, area)
    local items = {}
    for i = 1, #KeybindManager.ACTIONS do
        local a = KeybindManager.ACTIONS[i]
        local isCap = self.capturingActionId == a.id
        items[#items + 1] = {
            key = a.id,
            label = a.label,
            rightText = isCap and "[ Press a key... ]" or KeybindManager.formatKey(self.keybinds:getKey(a.id)),
        }
    end
    local listR = Layout.rect(area.x, area.y, area.w, area.h - 42)
    widgets:drawScrollList("set:hk:list", listR, items, {
        rowH = 30,
        selectedKey = self.capturingActionId,
        onSelect = function(item)
            self.capturingActionId = item.key
            self.statusMessage = "Press new key for " .. item.label .. " (Esc cancels)."
        end,
    })
    widgets:drawButton("set:hk:reset", Layout.rect(area.x, listR.y + listR.h + 8, 170, 30), "Reset Hotkeys", {
        fontSize = 12,
        onClick = function()
            self.keybinds:resetDefaults()
            self.capturingActionId = nil
            self.statusMessage = "Hotkeys reset to defaults."
        end,
    })
end

local function drawInterfaceTab(self, widgets, area)
    local iface = self.config.interface
    local cam = self.config.camera
    local rows = Layout.vstack(area, 6, 34, 9)

    local locIdx = findLocaleIndex(iface.language)
    local code = Locale.SUPPORTED_UI_LOCALES[locIdx]
    widgets:drawStepper("set:lang", rows[1], "Language", Locale.DISPLAY_NAMES[code] or code, function()
        local nxt = Locale.SUPPORTED_UI_LOCALES[cycleIndex(locIdx, -1, #Locale.SUPPORTED_UI_LOCALES)]
        iface.language = nxt
        self:applyInterface()
    end, function()
        local nxt = Locale.SUPPORTED_UI_LOCALES[cycleIndex(locIdx, 1, #Locale.SUPPORTED_UI_LOCALES)]
        iface.language = nxt
        self:applyInterface()
    end)

    local uiScale = iface.uiScale or 1.0
    widgets:drawText(string.format("UI Scale: %.2fx", uiScale), rows[2].x, rows[2].y + 8, {
        fontSize = 13,
        color = widgets.theme.colors.textMuted,
    })
    widgets:drawSlider("set:ui_scale", Layout.rect(rows[2].x + 190, rows[2].y + 5, rows[2].w - 200, 24), uiScale, 0.75, 1.5, {
        step = 0.05,
        onChange = function(val)
            iface.uiScale = val
            self:applyInterface()
        end,
    })

    widgets:drawCheckbox("set:tips", rows[3], "Show Tooltips", iface.showTooltips ~= false, function(val)
        iface.showTooltips = val
        self:applyInterface()
    end)
    widgets:drawCheckbox("set:edge_pan", rows[4], "Edge-of-Screen Camera Pan", cam.moveMouseToEdgesToPan ~= false, function(val)
        cam.moveMouseToEdgesToPan = val
        self:applyInterface()
    end)
    widgets:drawCheckbox("set:wasd_pan", rows[5], "WASD Camera Pan", cam.panCameraWithWASD ~= false, function(val)
        cam.panCameraWithWASD = val
        self:applyInterface()
    end)
    widgets:drawCheckbox("set:drag_pan", rows[6], "Right-Click Drag Pan", cam.holdRightButtonToPan ~= false, function(val)
        cam.holdRightButtonToPan = val
        self:applyInterface()
    end)
end

function SettingsModal:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH)
    local panelR = Layout.center(screenW, screenH, 620, 460)
    widgets:drawPanel(panelR, {
        id = "settings_panel",
        title = "Settings",
        goldTrim = true,
        onClose = self.onClose,
    })

    local inner = Layout.inset(panelR, 20, 50, 20, 18)
    local tabR = Layout.rect(inner.x, inner.y, inner.w, 34)
    widgets:drawTabBar("set:tab", tabR, SettingsModal.TABS, self.activeTab, function(tabId)
        self.activeTab = tabId
        self.capturingActionId = nil
    end)

    local area = Layout.rect(inner.x, tabR.y + tabR.h + 14, inner.w, inner.h - 34 - 14 - 64)
    if self.activeTab == "graphics" then
        drawGraphicsTab(self, widgets, area)
    elseif self.activeTab == "sound" then
        drawSoundTab(self, widgets, area)
    elseif self.activeTab == "hotkeys" then
        drawHotkeysTab(self, widgets, area)
    else
        drawInterfaceTab(self, widgets, area)
    end

    if self.statusMessage then
        widgets:drawText(self.statusMessage, inner.x, panelR.y + panelR.h - 76, {
            fontSize = 12,
            color = widgets.theme.colors.textGold,
        })
    end

    local footerCols = Layout.columns(Layout.rect(inner.x, panelR.y + panelR.h - 52, inner.w, 36), 2, 16)
    widgets:drawButton("set:close", footerCols[1], "Close", {
        onClick = function()
            self.capturingActionId = nil
            if self.onClose then self.onClose() end
        end,
    })
    widgets:drawButton("set:save", footerCols[2], "Save Settings", {
        selected = true,
        onClick = function()
            self:applyAudio()
            self:applyVideo()
            self:applyInterface()
            self:saveConfig()
        end,
    })
end

function SettingsModal:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "modal",
        modal = true,
        cancelPop = true,
        onCancel = function()
            if self.capturingActionId then
                self.capturingActionId = nil
                self.statusMessage = "Hotkey capture cancelled."
                return false
            end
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
            if self.capturingActionId then
                if key == "escape" then
                    self.capturingActionId = nil
                    self.statusMessage = "Hotkey capture cancelled."
                    return true
                end
                local ok, info = self.keybinds:rebind(self.capturingActionId, key)
                if ok then
                    if info then
                        self.statusMessage = string.format("Bound '%s' (swapped with '%s').", key, info)
                    else
                        self.statusMessage = string.format("Bound '%s'.", key)
                    end
                else
                    self.statusMessage = "Cannot bind key: " .. tostring(info)
                end
                self.capturingActionId = nil
                return true
            end
            return false
        end,
    }
end

return SettingsModal
