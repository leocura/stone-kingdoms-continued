local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local AILordProfiles = require("objects.Controllers.AILordProfiles")

local BREACH_CLASS_NAMES = {
    StoneWall = true,
    WoodenWall = true,
    WalkableWoodenWall = true,
    StoneGate = true,
    StoneGateEast = true,
    StoneGateSouth = true,
    StoneGateBig = true,
    StoneGateEastBig = true,
    StoneGateSouthBig = true,
    WoodenGate = true,
    WoodenGateEast = true,
    WoodenGateSouth = true,
    WoodenGateBig = true,
    WoodenGateEastBig = true,
    WoodenGateSouthBig = true,
    WoodenTower = true,
    WoodenPerimeterTower = true,
    WoodenDefenseTower = true,
    PerimeterTower = true,
    DefenseTower = true,
    RoundTower = true,
    SquareTower = true,
}

local DEFAULT_DISPLAY_DURATION = 6.0
local BREACH_COOLDOWN = 8.0

local function getFortificationAlertText(key, fallback)
    local lc = package.loaded["objects.Controllers.LanguageController"]
    local alerts = lc and lc.lines and lc.lines.fortifications and lc.lines.fortifications.alerts
    local val = alerts and alerts[key]
    if type(val) == "string" and val ~= "" then
        return val
    end
    return fallback
end

local cachedPortraits = {}
local function getPortraitImage(path)
    if not path then
        return nil
    end
    if cachedPortraits[path] ~= nil then
        return cachedPortraits[path] or nil
    end
    if love and love.graphics and love.graphics.newImage then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            cachedPortraits[path] = img
            return img
        end
    end
    cachedPortraits[path] = false
    return nil
end

local DiplomacyController = _G.class("DiplomacyController")
DiplomacyController.static.DEFAULT_DISPLAY_DURATION = DEFAULT_DISPLAY_DURATION
DiplomacyController.static.BREACH_CLASS_NAMES = BREACH_CLASS_NAMES

function DiplomacyController:initialize()
    self.activeLordId = AILordProfiles.getDefaultProfile().id
    self.currentNotification = nil
    self.notificationQueue = {}
    self.maxQueue = 6
    self.history = {}
    self.maxHistory = 12
    self.lastBreachTime = -math.huge
    self.lineCounters = {}
    self.subscribed = false
    self.eventHandles = {}
    self:subscribe()
end

function DiplomacyController:setActiveLord(profileId)
    local profile = AILordProfiles.getProfile(profileId)
    if not profile then
        return false
    end
    self.activeLordId = profile.id
    return true
end

function DiplomacyController:getActiveLord()
    return AILordProfiles.getProfile(self.activeLordId) or AILordProfiles.getDefaultProfile()
end

function DiplomacyController:nextLine(profileId, eventKind)
    local key = tostring(profileId) .. ":" .. tostring(eventKind)
    local idx = (self.lineCounters[key] or 0) + 1
    self.lineCounters[key] = idx
    return AILordProfiles.getLine(profileId, eventKind, idx)
end

function DiplomacyController:showMessage(profileId, eventKind, customText, duration, replace)
    local profile = AILordProfiles.getProfile(profileId) or self:getActiveLord()
    if not profile then
        return nil
    end
    local text = customText or self:nextLine(profile.id, eventKind)
    if not text then
        return nil
    end
    local notification = {
        lordId = profile.id,
        name = profile.name,
        title = profile.title,
        color = { profile.color[1], profile.color[2], profile.color[3], profile.color[4] or 1 },
        accentColor = profile.accentColor,
        crest = profile.crest,
        portrait = profile.portrait,
        eventKind = eventKind,
        text = text,
        remaining = duration or DEFAULT_DISPLAY_DURATION,
        duration = duration or DEFAULT_DISPLAY_DURATION,
    }
    if self.currentNotification and not replace then
        if #self.notificationQueue < (self.maxQueue or 6) then
            self.notificationQueue[#self.notificationQueue + 1] = notification
        end
    else
        self.currentNotification = notification
    end
    self.history[#self.history + 1] = notification
    if #self.history > self.maxHistory then
        table.remove(self.history, 1)
    end
    if _G.bus and _G.bus.emit then
        _G.bus.emit(Events.OnDiplomacyMessage, notification)
    end
    return notification
end

function DiplomacyController:dismiss()
    self.currentNotification = nil
    if self.notificationQueue and #self.notificationQueue > 0 then
        self.currentNotification = table.remove(self.notificationQueue, 1)
    end
end

function DiplomacyController:getCurrentNotification()
    return self.currentNotification
end

function DiplomacyController:subscribe()
    if self.subscribed or not _G.bus or not _G.bus.on then
        return
    end
    local selfRef = self
    local onWave = _G.bus.on(Events.OnWaveSpawned, function(wave, _spawned, message)
        if wave and wave.lordId and AILordProfiles.getProfile(wave.lordId) then
            selfRef:setActiveLord(wave.lordId)
        end
        local profile = selfRef:getActiveLord()
        local line = selfRef:nextLine(profile.id, "raid") or message
        selfRef:showMessage(profile.id, "raid", line)
    end)
    local onWaveApproaching = _G.bus.on(Events.OnWaveApproaching, function(_wave, info)
        local profile = info and info.lordId and AILordProfiles.getProfile(info.lordId)
        if profile then
            selfRef:setActiveLord(profile.id)
            selfRef:showMessage(profile.id, "taunt", nil, 5.5, false)
        end
    end)
    local onBreach = _G.bus.on(Events.OnWallBreached, function(structure)
        local now = (_G.state and _G.state.gameTime) or 0
        if now - (selfRef.lastBreachTime or -math.huge) < BREACH_COOLDOWN then
            return
        end
        selfRef.lastBreachTime = now
        local profile = selfRef:getActiveLord()
        local className = structure and structure.class and structure.class.name
        local line = selfRef:nextLine(profile.id, "breach")
        if className and not line then
            line = "Your " .. className .. " has fallen!"
        end
        selfRef:showMessage(profile.id, "breach", line)
    end)
    local onVictory = _G.bus.on(Events.OnMissionCompleted, function()
        local profile = selfRef:getActiveLord()
        selfRef:showMessage(profile.id, "defeat", nil, 8.0, true)
    end)
    local onDefeat = _G.bus.on(Events.OnMissionFailed, function()
        local profile = selfRef:getActiveLord()
        selfRef:showMessage(profile.id, "victory", nil, 8.0, true)
    end)
    local onLordDied = _G.bus.on(Events.OnLordDied, function(lord)
        if lord and lord.faction == Factions.ENEMY then
            local lid = lord.lordProfileId or selfRef.activeLordId
            selfRef:showMessage(lid, "defeat", nil, 8.0, true)
        end
    end)
    local onGateCaptured = _G.bus.on(Events.OnGateCaptured, function()
        local profile = selfRef:getActiveLord()
        local text = getFortificationAlertText("gateCaptured", "A gatehouse has fallen to the enemy!")
        selfRef:showMessage(profile.id, "gate_captured", text, 6.5, true)
    end)
    local onGateReclaimed = _G.bus.on(Events.OnGateReclaimed, function()
        local profile = selfRef:getActiveLord()
        local text = getFortificationAlertText("gateReclaimed", "Your garrison has reclaimed the gatehouse!")
        selfRef:showMessage(profile.id, "gate_reclaimed", text, 5.5, true)
    end)
    self.eventHandles = {
        { Events.OnWaveSpawned, onWave },
        { Events.OnWaveApproaching, onWaveApproaching },
        { Events.OnWallBreached, onBreach },
        { Events.OnMissionCompleted, onVictory },
        { Events.OnMissionFailed, onDefeat },
        { Events.OnLordDied, onLordDied },
        { Events.OnGateCaptured, onGateCaptured },
        { Events.OnGateReclaimed, onGateReclaimed },
    }
    self.subscribed = true
end

function DiplomacyController:unsubscribe()
    if not self.subscribed then
        return
    end
    if _G.bus and _G.bus.off then
        for _, entry in ipairs(self.eventHandles) do
            if entry[2] then
                _G.bus.off(entry[1], entry[2])
            end
        end
    end
    self.eventHandles = {}
    self.subscribed = false
end

function DiplomacyController:clear()
    self:unsubscribe()
    self.currentNotification = nil
    self.notificationQueue = {}
    self.history = {}
    self.lastBreachTime = -math.huge
    self.lineCounters = {}
end

function DiplomacyController:update(dt)
    local delta = dt or 0
    if self.currentNotification and delta > 0 then
        self.currentNotification.remaining = (self.currentNotification.remaining or 0) - delta
        if self.currentNotification.remaining <= 0 then
            self:dismiss()
        end
    end
end

function DiplomacyController:draw()
    if _G.testMode or not self.currentNotification or not love or not love.graphics then
        return
    end
    local note = self.currentNotification
    local screenW = love.graphics.getWidth()
    local panelW = 360
    local panelH = 84
    local pad = 16
    local x = screenW - panelW - pad
    local y = pad
    local fade = 1.0
    if note.remaining and note.remaining < 1.0 then
        fade = math.max(0, note.remaining)
    end

    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevLineWidth = love.graphics.getLineWidth and love.graphics.getLineWidth() or 1
    -- Panel background
    love.graphics.setColor(0.08, 0.07, 0.06, 0.88 * fade)
    love.graphics.rectangle("fill", x, y, panelW, panelH, 6, 6)
    -- Heraldic faction border
    local c = note.color or { 0.8, 0.2, 0.2, 1 }
    love.graphics.setColor(c[1], c[2], c[3], 0.95 * fade)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", x, y, panelW, panelH, 6, 6)

    -- Portrait / crest
    local portraitSize = 64
    local px = x + 10
    local py = y + 10
    local img = getPortraitImage(note.portrait)
    if img then
        love.graphics.setColor(1, 1, 1, fade)
        love.graphics.draw(img, px, py, 0, portraitSize / img:getWidth(), portraitSize / img:getHeight())
    else
        love.graphics.setColor(c[1], c[2], c[3], 0.9 * fade)
        love.graphics.rectangle("fill", px, py, portraitSize, portraitSize, 4, 4)
    end

    -- Text
    local tx = px + portraitSize + 12
    local tw = panelW - portraitSize - 32
    love.graphics.setColor(1, 0.92, 0.72, fade)
    love.graphics.print(note.name .. " — " .. (note.title or ""), tx, y + 12)
    love.graphics.setColor(0.94, 0.92, 0.88, fade)
    love.graphics.printf(note.text or "", tx, y + 34, tw, "left")

    if love.graphics.setLineWidth then
        love.graphics.setLineWidth(prevLineWidth)
    end
    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

function DiplomacyController:serialize()
    return {
        activeLordId = self.activeLordId,
        lastBreachTime = self.lastBreachTime,
        lineCounters = self.lineCounters,
    }
end

function DiplomacyController:deserialize(data)
    if not data then
        self.activeLordId = AILordProfiles.getDefaultProfile().id
        self:subscribe()
        return
    end
    if data.activeLordId and AILordProfiles.getProfile(data.activeLordId) then
        self.activeLordId = data.activeLordId
    else
        self.activeLordId = AILordProfiles.getDefaultProfile().id
    end
    self.lastBreachTime = data.lastBreachTime or -math.huge
    self.lineCounters = data.lineCounters or {}
    self.currentNotification = nil
    self.notificationQueue = {}
    self:subscribe()
end

return DiplomacyController:new()
