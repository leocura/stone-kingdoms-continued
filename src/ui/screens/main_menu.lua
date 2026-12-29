-- Main Menu screen: title emblem + Freebuild, Campaign, Load Game, Settings, Quit.
-- Zero _G mutations.

local Layout = require("src.ui.layout")

local MainMenu = {}
MainMenu.__index = MainMenu

MainMenu.BG_PATH = "assets/other/stronghold_2k_background.png"
MainMenu.LOGO_PATH = "assets/other/sk_logo_large.png"

---@param callbacks? table { onFreebuild, onCampaign, onLoadGame, onSettings, onQuit }
---@return table
function MainMenu.new(callbacks)
    return setmetatable({
        id = "main_menu",
        callbacks = callbacks or {},
    }, MainMenu)
end

function MainMenu:draw(widgets, screenW, screenH)
    local c = widgets.theme.colors
    if not widgets.headless and love and love.graphics then
        local bg = widgets.theme:getImage(MainMenu.BG_PATH)
        love.graphics.push("all")
        if bg then
            local iw, ih = bg:getDimensions()
            local scale = math.max(screenW / math.max(1, iw), screenH / math.max(1, ih))
            local dx = (screenW - iw * scale) * 0.5
            local dy = (screenH - ih * scale) * 0.5
            love.graphics.setColor(0.82, 0.78, 0.72, 1)
            love.graphics.draw(bg, dx, dy, 0, scale, scale)
        else
            love.graphics.setColor(0.10, 0.09, 0.08, 1)
            love.graphics.rectangle("fill", 0, 0, screenW, screenH)
        end
        love.graphics.pop()
    end

    widgets:drawBackdrop(screenW, screenH, 0.45)

    local panelW = 360
    local panelH = 420
    local panelR = Layout.center(screenW, screenH, panelW, panelH)
    widgets:drawPanel(panelR, {
        id = "main_menu_panel",
        goldTrim = true,
        bg = { 0.12, 0.10, 0.08, 0.90 },
    })

    if not widgets.headless and love and love.graphics then
        local logo = widgets.theme:getImage(MainMenu.LOGO_PATH)
        if logo then
            local iw, ih = logo:getDimensions()
            local maxW = panelW - 48
            local s = math.min(maxW / math.max(1, iw), 96 / math.max(1, ih))
            love.graphics.push("all")
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(logo, panelR.x + (panelW - iw * s) * 0.5, panelR.y + 20, 0, s, s)
            love.graphics.pop()
        else
            widgets:drawText("STONE KINGDOMS", panelR.x, panelR.y + 42, {
                fontKind = "title",
                fontSize = 28,
                color = c.textGold,
                wrapWidth = panelW,
                align = "center",
            })
        end
    end

    local btnArea = Layout.rect(panelR.x + 42, panelR.y + 132, panelW - 84, 240)
    local rows = Layout.vstack(btnArea, 5, 42, 10)
    local cb = self.callbacks

    widgets:drawButton("menu:freebuild", rows[1], "Freebuild", {
        onClick = function() if cb.onFreebuild then cb.onFreebuild() end end,
        tooltip = "Configure a custom map, seed, biome, and raids",
    })
    widgets:drawButton("menu:campaign", rows[2], "Campaign", {
        onClick = function() if cb.onCampaign then cb.onCampaign() end end,
        tooltip = "Play economic, military, and siege missions",
    })
    widgets:drawButton("menu:load", rows[3], "Load Game", {
        onClick = function() if cb.onLoadGame then cb.onLoadGame() end end,
        tooltip = "Resume a saved SKV2 kingdom",
    })
    widgets:drawButton("menu:settings", rows[4], "Settings", {
        onClick = function() if cb.onSettings then cb.onSettings() end end,
        tooltip = "Graphics, audio, hotkeys, and interface",
    })
    widgets:drawButton("menu:quit", rows[5], "Quit", {
        onClick = function() if cb.onQuit then cb.onQuit() end end,
    })

    widgets:drawText("Pure FFI ECS Engine", panelR.x, panelR.y + panelH - 26, {
        fontSize = 11,
        color = c.textMuted,
        wrapWidth = panelW,
        align = "center",
    })
end

function MainMenu:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "screen",
        modal = true,
        cancelPop = false,
        onMousePressed = function(x, y, button)
            return widgets:handleMousePressed(x, y, button)
        end,
        onMouseMoved = function(x, y)
            return widgets:handleMouseMoved(x, y)
        end,
        onMouseReleased = function(x, y, button)
            return widgets:handleMouseReleased(x, y, button)
        end,
        onWheelMoved = function(dx, dy)
            return widgets:handleWheelMoved(dx, dy)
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

return MainMenu
