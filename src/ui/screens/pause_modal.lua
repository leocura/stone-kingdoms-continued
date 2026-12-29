-- Pause Modal: Resume, Save, Load, Settings, Restart Map, Main Menu, Quit.
-- Zero _G mutations.

local Layout = require("src.ui.layout")

local PauseModal = {}
PauseModal.__index = PauseModal

---@param callbacks? table { onResume, onSave, onLoad, onSettings, onRestart, onMainMenu, onQuit }
---@return table
function PauseModal.new(callbacks)
    return setmetatable({
        id = "pause_modal",
        callbacks = callbacks or {},
    }, PauseModal)
end

function PauseModal:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH, 0.72)
    local panelR = Layout.center(screenW, screenH, 320, 412)
    local cb = self.callbacks
    widgets:drawPanel(panelR, {
        id = "pause_panel",
        title = "Paused",
        goldTrim = true,
        onClose = cb.onResume,
    })

    local inner = Layout.inset(panelR, 28, 56, 28, 22)
    local rows = Layout.vstack(inner, 7, 38, 10)

    widgets:drawButton("pause:resume", rows[1], "Resume", {
        selected = true,
        onClick = function() if cb.onResume then cb.onResume() end end,
    })
    widgets:drawButton("pause:save", rows[2], "Save Game", {
        onClick = function() if cb.onSave then cb.onSave() end end,
    })
    widgets:drawButton("pause:load", rows[3], "Load Game", {
        onClick = function() if cb.onLoad then cb.onLoad() end end,
    })
    widgets:drawButton("pause:settings", rows[4], "Settings", {
        onClick = function() if cb.onSettings then cb.onSettings() end end,
    })
    widgets:drawButton("pause:restart", rows[5], "Restart Map", {
        onClick = function() if cb.onRestart then cb.onRestart() end end,
    })
    widgets:drawButton("pause:menu", rows[6], "Main Menu", {
        onClick = function() if cb.onMainMenu then cb.onMainMenu() end end,
    })
    widgets:drawButton("pause:quit", rows[7], "Quit", {
        onClick = function() if cb.onQuit then cb.onQuit() end end,
    })
end

function PauseModal:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "modal",
        modal = true,
        cancelPop = true,
        onCancel = function()
            if self.callbacks.onResume then
                self.callbacks.onResume()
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
    }
end

return PauseModal
