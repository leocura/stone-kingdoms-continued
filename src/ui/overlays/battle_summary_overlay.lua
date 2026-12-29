-- BattleSummaryOverlay: Victory / Defeat modal summarizing battle telemetry,
-- rival AI Lord portrait & quote, and Continue in Sandbox / Restart / Main Menu actions.
-- Zero _G mutations.

local Layout = require("src.ui.layout")

local floor, max = math.floor, math.max

local BattleSummaryOverlay = {}
BattleSummaryOverlay.__index = BattleSummaryOverlay

local DEFEAT_LABELS = {
    keep_destroyed = "Your Keep has fallen!",
    lord_killed = "Your Lord has been slain!",
    time_expired = "The Crown's deadline has expired!",
}

local function formatMMSS(sec)
    local s = max(0, floor(sec or 0))
    return string.format("%d:%02d", floor(s / 60), s % 60)
end

---@param opts table { telemetry, onContinueSandbox?, onRestart?, onMainMenu?, onClose? }
---@return table
function BattleSummaryOverlay.new(opts)
    local options = opts or {}
    return setmetatable({
        id = "battle_summary_overlay",
        telemetry = options.telemetry or {},
        onContinueSandbox = options.onContinueSandbox,
        onRestart = options.onRestart,
        onMainMenu = options.onMainMenu,
        onClose = options.onClose,
    }, BattleSummaryOverlay)
end

function BattleSummaryOverlay:setTelemetry(tel)
    self.telemetry = tel or {}
end

local function drawLordPortrait(widgets, r, lord)
    if widgets.headless or not love or not love.graphics then
        return
    end
    local img = (lord and lord.portrait) and widgets.theme:getImage(lord.portrait) or nil
    love.graphics.push("all")
    if img then
        local iw, ih = img:getDimensions()
        local s = math.min(r.w / max(1, iw), r.h / max(1, ih))
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(img, r.x + (r.w - iw * s) * 0.5, r.y + (r.h - ih * s) * 0.5, 0, s, s)
    else
        local col = (lord and lord.color) or { 0.35, 0.25, 0.20, 1 }
        love.graphics.setColor(col[1], col[2], col[3], 0.95)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)
    end
    love.graphics.setColor((lord and lord.accentColor) or widgets.theme.colors.borderGold)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)
    love.graphics.pop()
end

function BattleSummaryOverlay:draw(widgets, screenW, screenH)
    local tel = self.telemetry
    local isVictory = tel.status == "victory"
    local isDefeat = tel.status == "defeat"
    local title = isVictory and "Victory!" or (isDefeat and "Defeat" or "Battle Summary")
    local c = widgets.theme.colors

    widgets:drawBackdrop(screenW, screenH, 0.78)
    local panelR = Layout.center(screenW, screenH, 560, 440)
    widgets:drawPanel(panelR, {
        id = "bsum:panel",
        title = title,
        goldTrim = true,
        onClose = self.onClose,
    })

    local inner = Layout.inset(panelR, 22, 52, 22, 20)
    local y = inner.y

    -- Rival Lord portrait & quote banner
    local lord = tel.lord
    drawLordPortrait(widgets, Layout.rect(inner.x, y, 64, 64), lord)
    local headingColor = isVictory and c.good or (isDefeat and c.bad or c.textGold)
    local reasonLine = isVictory and "Your stronghold endures — the realm celebrates!"
        or (isDefeat and (DEFEAT_LABELS[tel.defeatReason] or "Your stronghold has fallen.")
            or ("Mission: " .. tostring(tel.missionSlug or "freebuild")))
    widgets:drawText(reasonLine, inner.x + 78, y + 6, { fontKind = "bold", fontSize = 14, color = headingColor, wrapWidth = inner.w - 78 })
    if lord and tel.lordQuote and tel.lordQuote ~= "" then
        widgets:drawText(string.format("%s: \"%s\"", lord.name, tel.lordQuote), inner.x + 78, y + 30, {
            fontSize = 12,
            color = c.textMuted,
            wrapWidth = inner.w - 78,
        })
    end
    y = y + 80

    -- Telemetry grid (2 columns)
    local stats = {
        { "Mission", tostring(tel.missionSlug or "freebuild") },
        { "Time Elapsed", formatMMSS(tel.elapsedSeconds) },
        { "Objectives", string.format("%d / %d", tel.goalsDone or 0, tel.goalsTotal or 0) },
        { "Waves Cleared", (tel.wavesTotal and tel.wavesTotal > 0) and string.format("%d / %d", tel.wavesCleared or 0, tel.wavesTotal) or tostring(tel.wavesCleared or 0) },
        { "Enemies Defeated", tostring(tel.enemiesDefeated or 0) },
        { "Units Lost", tostring(tel.playerUnitsLost or 0) },
        { "Structures Lost", tostring(tel.structuresLost or 0) },
        { "Breaches", tostring(tel.breaches or 0) },
        { "Peak Population", tostring(tel.peakPopulation or 0) },
        { "Treasury Gold", tostring(tel.gold or 0) .. "g" },
        { "Tax Gold Earned", tostring(tel.taxGold or 0) .. "g" },
        { "Trade Gold Earned", tostring(tel.tradeGold or 0) .. "g" },
    }
    local colW = floor((inner.w - 16) * 0.5)
    for i = 1, #stats do
        local col = (i - 1) % 2
        local row = floor((i - 1) / 2)
        local sx = inner.x + col * (colW + 16)
        local sy = y + row * 28
        widgets:drawPanel(Layout.rect(sx, sy, colW, 24), {
            id = "bsum:stat:" .. tostring(i),
            bg = c.panelBgAlt,
            blockClicks = false,
        })
        widgets:drawText(stats[i][1], sx + 8, sy + 5, { fontSize = 11, color = c.textMuted })
        widgets:drawText(stats[i][2], sx + colW - 125, sy + 5, { fontKind = "bold", fontSize = 11, color = c.text, wrapWidth = 117, align = "right" })
    end

    -- Footer action buttons
    local footerY = panelR.y + panelR.h - 54
    local btns = {}
    if isVictory and self.onContinueSandbox then
        btns[#btns + 1] = { id = "bsum:sandbox", label = "Continue Sandbox", selected = true, fn = self.onContinueSandbox }
    end
    if self.onRestart then
        btns[#btns + 1] = { id = "bsum:restart", label = "Restart", selected = not isVictory, fn = self.onRestart }
    end
    if self.onMainMenu then
        btns[#btns + 1] = { id = "bsum:menu", label = "Main Menu", fn = self.onMainMenu }
    end
    if self.onClose and not isVictory and not isDefeat then
        btns[#btns + 1] = { id = "bsum:close", label = "Close", fn = self.onClose }
    end
    if #btns > 0 then
        local cols = Layout.columns(Layout.rect(inner.x, footerY, inner.w, 38), #btns, 12)
        for i = 1, #btns do
            local b = btns[i]
            widgets:drawButton(b.id, cols[i], b.label, {
                selected = b.selected == true,
                onClick = function() b.fn() end,
            })
        end
    end
end

function BattleSummaryOverlay:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "overlay",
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
    }
end

return BattleSummaryOverlay
