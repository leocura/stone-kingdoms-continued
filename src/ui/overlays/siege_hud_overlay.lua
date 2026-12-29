-- SiegeHudOverlay: non-blocking diegetic HUD overlay displaying active mission goals,
-- wave telegraph banners, rival AI Lord portrait & diplomacy/tribute badge, breach alerts,
-- and a clickable "Snap to Raid (H)" camera jump button. Zero _G mutations.

local Layout = require("src.ui.layout")
local Lords = require("src.data.lords")

local floor, max = math.floor, math.max

local SiegeHudOverlay = {}
SiegeHudOverlay.__index = SiegeHudOverlay

local function formatMMSS(sec)
    local s = max(0, floor(sec or 0))
    return string.format("%d:%02d", floor(s / 60), s % 60)
end

---@param opts? table { siegeAI, missions, onSnapToRaid, onOfferTribute, onOpenSummary, onNotify }
---@return table
function SiegeHudOverlay.new(opts)
    local options = opts or {}
    return setmetatable({
        id = "siege_hud",
        siegeAI = options.siegeAI,
        missions = options.missions,
        onSnapToRaid = options.onSnapToRaid,
        onOfferTribute = options.onOfferTribute,
        onOpenSummary = options.onOpenSummary,
        onNotify = options.onNotify or function() end,
        rects = {},
        pulseTimer = 0.0,
    }, SiegeHudOverlay)
end

function SiegeHudOverlay:update(dt)
    self.pulseTimer = self.pulseTimer + (dt or 0)
end

function SiegeHudOverlay:isVisible()
    local aiSnap = self.siegeAI and self.siegeAI:getSnapshot() or nil
    local mActive = self.missions and self.missions.activeSlug ~= nil and self.missions.status ~= "none"
    if mActive then return true end
    if aiSnap and (aiSnap.enabled or aiSnap.bannerActive or aiSnap.breachActive) then
        return true
    end
    return false
end

function SiegeHudOverlay:isPointInside(x, y)
    for i = 1, #self.rects do
        if Layout.contains(self.rects[i], x, y) then
            return true
        end
    end
    return false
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
        local col = (lord and lord.color) or { 0.45, 0.22, 0.22, 1 }
        love.graphics.setColor(col[1], col[2], col[3], 0.92)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
    end
    love.graphics.setColor((lord and lord.accentColor) or widgets.theme.colors.borderGold)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
    love.graphics.pop()
end

function SiegeHudOverlay:draw(widgets, screenW, _screenH)
    self.rects = {}
    if not self:isVisible() then
        return
    end

    local c = widgets.theme.colors
    local aiSnap = self.siegeAI and self.siegeAI:getSnapshot() or nil
    local mTel = self.missions and self.missions:getTelemetry() or nil
    local rightMargin = 10

    -- 1. Top-right compact Mission / Raid tracker card
    local cardW = 304
    local cardX = screenW - cardW - rightMargin
    local cardY = 10
    local goals = (mTel and mTel.goals) or {}
    local lineCount = 0
    if mTel and mTel.status ~= "none" and mTel.missionSlug ~= "freebuild" and mTel.missionSlug ~= "freebuild_endless" then
        lineCount = lineCount + 1
        lineCount = lineCount + math.min(4, #goals)
    end
    if aiSnap and aiSnap.enabled then
        lineCount = lineCount + 2
    end
    if lineCount > 0 then
        local cardH = 38 + lineCount * 17 + 34
        local cardR = Layout.rect(cardX, cardY, cardW, cardH)
        self.rects[#self.rects + 1] = cardR
        widgets:drawPanel(cardR, {
            id = "shud:card",
            bg = { 0.08, 0.07, 0.06, 0.80 },
            goldTrim = true,
            blockClicks = true,
        })

        local y = cardR.y + 8
        if mTel and mTel.status ~= "none" and mTel.missionSlug ~= "freebuild" and mTel.missionSlug ~= "freebuild_endless" then
            local header = string.format("Mission: %s", mTel.missionSlug)
            if mTel.secondsRemaining and mTel.secondsRemaining > 0 then
                header = header .. "  [" .. formatMMSS(mTel.secondsRemaining) .. "]"
            end
            widgets:drawText(header, cardR.x + 10, y, { fontKind = "bold", fontSize = 12, color = c.textGold })
            y = y + 18
            for i = 1, math.min(4, #goals) do
                local g = goals[i]
                local mark = g.done and "[OK]" or "[  ]"
                local col = g.done and c.good or c.text
                local label = string.format("%s %s%d/%d", mark, g.taskText or (g.taskResource .. ": "), floor(g.current or 0), floor(g.taskValue or 0))
                widgets:drawText(label, cardR.x + 12, y, { fontSize = 11, color = col })
                y = y + 17
            end
        end

        if aiSnap and aiSnap.enabled then
            local dip = aiSnap.diplomacy
            local lord = Lords.getProfile(aiSnap.primaryLordSlug)
            local dipStatus = dip and dip.status or "war"
            widgets:drawText(string.format(
                "%s  |  %s  |  Enemies: %d",
                lord and lord.name or aiSnap.primaryLordSlug,
                dipStatus:upper(),
                aiSnap.activeEnemies
            ), cardR.x + 10, y, { fontSize = 11, color = dipStatus == "truce" and c.good or c.warn })
            y = y + 17

            local waveStr
            if aiSnap.upcoming then
                if aiSnap.upcoming.total > 0 then
                    waveStr = string.format("Wave %d/%d (%s) in %s", aiSnap.upcoming.index, aiSnap.upcoming.total, aiSnap.upcoming.spawnEdge, formatMMSS(aiSnap.upcoming.secondsLeft))
                else
                    waveStr = string.format("Raid #%d (%s) in %s", aiSnap.upcoming.index, aiSnap.upcoming.spawnEdge, formatMMSS(aiSnap.upcoming.secondsLeft))
                end
            else
                waveStr = string.format("Waves cleared: %d/%d", aiSnap.wavesCleared, aiSnap.totalScriptedWaves)
            end
            widgets:drawText(waveStr, cardR.x + 10, y, { fontSize = 11, color = c.text })
        end

        -- Action buttons: Snap to Raid (H) & Tribute
        local btnY = cardR.y + cardR.h - 32
        widgets:drawButton("shud:snap", Layout.rect(cardR.x + 10, btnY, 134, 24), "Snap Raid (H)", {
            fontSize = 11,
            useNineSlice = false,
            onClick = function()
                if self.onSnapToRaid then self.onSnapToRaid() end
            end,
        })
        local ended = mTel ~= nil and (mTel.status == "victory" or mTel.status == "defeat")
        if ended and self.onOpenSummary then
            widgets:drawButton("shud:summary", Layout.rect(cardR.x + 152, btnY, 142, 24), "Summary", {
                fontSize = 11,
                useNineSlice = false,
                onClick = function() self.onOpenSummary() end,
            })
        elseif aiSnap and aiSnap.enabled then
            local dip = aiSnap.diplomacy
            local canTribute = dip ~= nil and dip.status ~= "truce"
            local cost = 250 * ((dip and dip.tributesPaid or 0) + 1)
            widgets:drawButton("shud:tribute", Layout.rect(cardR.x + 152, btnY, 142, 24),
                canTribute and string.format("Truce (%dg)", cost) or "Truce Active", {
                    fontSize = 11,
                    useNineSlice = false,
                    disabled = not canTribute,
                    onClick = function()
                        if self.onOfferTribute then
                            local ok, res = self.onOfferTribute(aiSnap.primaryLordSlug, cost)
                            self.onNotify(ok and ("Truce bought for " .. tostring(res) .. "g") or tostring(res))
                        end
                    end,
                })
        elseif self.onOpenSummary then
            widgets:drawButton("shud:summary", Layout.rect(cardR.x + 152, btnY, 142, 24), "Summary", {
                fontSize = 11,
                useNineSlice = false,
                onClick = function() self.onOpenSummary() end,
            })
        end
    end

    -- 2. Center-top wave telegraph / Lord taunt banner
    if aiSnap and aiSnap.bannerActive then
        local bW = 470
        local bH = 66
        local bX = floor((screenW - bW) * 0.5)
        local bY = 12
        local bR = Layout.rect(bX, bY, bW, bH)
        self.rects[#self.rects + 1] = bR
        local lord = aiSnap.bannerLord
        widgets:drawPanel(bR, {
            id = "shud:banner",
            bg = { 0.14, 0.08, 0.08, 0.90 },
            goldTrim = true,
            blockClicks = true,
        })
        drawLordPortrait(widgets, Layout.rect(bR.x + 8, bR.y + 8, 50, 50), lord)
        local titleStr = lord and string.format("%s — %s", lord.name, lord.title) or "Incoming Raid!"
        if aiSnap.upcoming and aiSnap.upcoming.telegraphed then
            titleStr = string.format("%s  (%s in %ds)", titleStr, aiSnap.upcoming.spawnEdge:upper(), max(0, floor(aiSnap.upcoming.secondsLeft + 0.5)))
        elseif aiSnap.lastWaveEdge then
            titleStr = string.format("%s  (%s)", titleStr, aiSnap.lastWaveEdge:upper())
        end
        widgets:drawText(titleStr, bR.x + 68, bR.y + 8, { fontKind = "bold", fontSize = 12, color = c.warn })
        widgets:drawText(aiSnap.bannerMessage or "", bR.x + 68, bR.y + 28, {
            fontSize = 11,
            color = c.text,
            wrapWidth = bR.w - 78,
        })
    end

    -- 3. Pulsing breach alert bar below telegraph banner
    if aiSnap and aiSnap.breachActive then
        local aW = 360
        local aH = 30
        local aX = floor((screenW - aW) * 0.5)
        local aY = (aiSnap.bannerActive and 84 or 16)
        local aR = Layout.rect(aX, aY, aW, aH)
        self.rects[#self.rects + 1] = aR
        local pulse = 0.72 + 0.25 * math.sin(self.pulseTimer * 8.0)
        widgets:drawPanel(aR, {
            id = "shud:breach",
            bg = { 0.48 * pulse, 0.07, 0.07, 0.92 },
            goldTrim = false,
            blockClicks = true,
        })
        widgets:drawText("BREACH! " .. (aiSnap.breachMessage or "Defenses broken!"), aR.x + 12, aR.y + 7, {
            fontKind = "bold",
            fontSize = 11,
            color = { 1, 0.94, 0.85, 1 },
            wrapWidth = aR.w - 24,
        })
    end
end

function SiegeHudOverlay:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "hud",
        modal = false,
        cancelPop = false,
        onMousePressed = function(x, y, button)
            if self:isPointInside(x, y) then
                widgets:handleMousePressed(x, y, button)
                return true
            end
            return false
        end,
        onMouseMoved = function(x, y)
            if self:isPointInside(x, y) then
                widgets:handleMouseMoved(x, y)
                return true
            end
            return false
        end,
        onMouseReleased = function(x, y, button)
            local over = self:isPointInside(x, y)
            local ownsPress = type(widgets.pressedId) == "string" and widgets.pressedId:sub(1, 5) == "shud:"
            if over or ownsPress then
                return widgets:handleMouseReleased(x, y, button) or over
            end
            return false
        end,
    }
end

return SiegeHudOverlay
