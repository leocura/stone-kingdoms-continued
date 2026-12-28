local actionBar = require("states.ui.ActionBar")
local scribeImage = require("states.ui.scribe.scribe_face")
local Events = require("objects.Enums.Events")

local ScribeController = _G.class("ScribeController")
local actionBarFrames = require("states.ui.action_bar_frames")

local anim8 = require 'libraries/anim8'

local scribeSheet = love.graphics.newImage('assets/ui/scribe/scribe_sheet.png')
local g = anim8.newGrid(83, 99, scribeSheet:getWidth(), scribeSheet:getHeight())
local animationHappy = anim8.newAnimation(g('1-11', 3, '11-1', 3), 0.12, function(an)
    an:pause()
    local Scribe = require("objects.Controllers.ScribeController")
    Scribe:onAnimationEnd()
end)
local animationDisgusted = anim8.newAnimation(g('1-11', 4, '11-1', 4), 0.12, function(an)
    an:pause()
    local Scribe = require("objects.Controllers.ScribeController")
    Scribe:onAnimationEnd()
end)

local FOOD_WARNINGS = {
    "Food_Warning1",
    "Food_Warning2",
    "Food_Warning3",
    "Food_Warning4",
    "Food_Warning5",
}

local RESOURCE_SPEECH_KEYS = {
    wood = {
        "Resource_Need_Wood_1", "Resource_Need_Wood_2", "Resource_Need_Wood_3",
        "Resource_Need_Wood_4", "Resource_Need_Wood_5",
    },
    stone = {
        "Resource_Need_Stone_1", "Resource_Need_Stone_2", "Resource_Need_Stone_3",
        "Resource_Need_Stone_4", "Resource_Need_Stone_5",
    },
    gold = {
        "Resource_Need_Gold_1", "Resource_Need_Gold_2", "Resource_Need_Gold_3",
        "Resource_Need_Gold_4", "Resource_Need_Gold_5",
    },
    iron = {
        "Resource_Need_Iron_1", "Resource_Need_Iron_2", "Resource_Need_Iron_3",
        "Resource_Need_Iron_4", "Resource_Need_Iron_5",
    },
    tar = {
        "Resource_Need_Pitch_1", "Resource_Need_Pitch_2", "Resource_Need_Pitch_3",
        "Resource_Need_Pitch_4", "Resource_Need_Pitch_5",
    },
    wood_and_stone = { "Resource_Need_Wood_And_Stone" },
}

local FOOD_WARNING_COOLDOWN = 45
local POP_SPEECH_COOLDOWN = 30
local WORKER_SPEECH_COOLDOWN = 30
local RESOURCE_SPEECH_COOLDOWN = 12
local WAVE_SFX_COOLDOWN = 10

function ScribeController:initialize()
    self.animation = nil
    self.elapsed = 0
    self.lastPlayed = {}
    self.lastPopState = nil
    self.subscribed = false
    self.eventHandles = {}
    self:subscribe()
end

function ScribeController:clear()
    self:unsubscribe()
    self.animation = nil
    self.elapsed = 0
    self.lastPlayed = {}
    self.lastPopState = nil
end

function ScribeController:canPlay(cooldownKey, cooldownSeconds)
    if not cooldownKey then
        return true
    end
    local now = self.elapsed or 0
    local last = self.lastPlayed[cooldownKey]
    if last and (now - last) < (cooldownSeconds or 15) then
        return false
    end
    self.lastPlayed[cooldownKey] = now
    return true
end

function ScribeController:playAdvisorSpeech(speechKey, cooldownKey, cooldownSeconds)
    if not speechKey or not _G.playSpeech then
        return false
    end
    if not self:canPlay(cooldownKey or speechKey, cooldownSeconds or 15) then
        return false
    end
    _G.playSpeech(speechKey)
    return true
end

function ScribeController:playAdvisorSfx(fxKey, cooldownKey, cooldownSeconds)
    if not fxKey or not _G.playInterfaceSfx or not _G.fx or not _G.fx[fxKey] then
        return false
    end
    if not self:canPlay(cooldownKey or ("sfx:" .. fxKey), cooldownSeconds or 10) then
        return false
    end
    _G.playInterfaceSfx(_G.fx[fxKey], 1, true)
    return true
end

function ScribeController:onResourceNeeded(resource)
    local keys = RESOURCE_SPEECH_KEYS[resource]
    if not keys or #keys == 0 then
        return false
    end
    local key = keys[math.random(1, #keys)]
    return self:playAdvisorSpeech(key, "res:" .. tostring(resource), RESOURCE_SPEECH_COOLDOWN)
end

function ScribeController:onFoodLow()
    local key = FOOD_WARNINGS[math.random(1, #FOOD_WARNINGS)]
    local played = self:playAdvisorSpeech(key, "food_low", FOOD_WARNING_COOLDOWN)
    if played then
        self:triggerUnhappyEvent()
    end
    return played
end

function ScribeController:onStorageFull(storageKind)
    local key = nil
    if storageKind == "granary" then
        key = "granary_full"
    elseif storageKind == "stockpile" then
        key = "stockpile_full"
    elseif storageKind == "armory" then
        key = "armory_full"
    end
    if not key then
        return false
    end
    return self:playAdvisorSpeech(key, "full:" .. storageKind, 20)
end

function ScribeController:subscribe()
    if self.subscribed or not _G.bus or not _G.bus.on then
        return
    end
    local selfRef = self
    local onPopChange = _G.bus.on(Events.OnPopulationChange, function(oldVal, newVal)
        if type(oldVal) ~= "number" or type(newVal) ~= "number" then
            return
        end
        if newVal < 50 and oldVal >= 50 then
            selfRef:triggerUnhappyEvent()
            selfRef:playAdvisorSpeech("Pop_Emigrate", "pop_emigrate", POP_SPEECH_COOLDOWN)
        elseif newVal >= 60 and oldVal < 60 then
            selfRef:triggerHappyEvent()
            selfRef:playAdvisorSpeech("Pop_Immigrate", "pop_immigrate", POP_SPEECH_COOLDOWN)
        end
    end)
    local onWave = _G.bus.on(Events.OnWaveSpawned, function()
        selfRef:triggerUnhappyEvent()
        selfRef:playAdvisorSfx("drumhorn", "wave_horn", WAVE_SFX_COOLDOWN)
    end)
    local onWaveApproaching = _G.bus.on(Events.OnWaveApproaching, function()
        selfRef:triggerUnhappyEvent()
        selfRef:playAdvisorSfx("drumhorn", "wave_scout_horn", 15)
    end)
    local onBreach = _G.bus.on(Events.OnWallBreached, function()
        selfRef:triggerUnhappyEvent()
    end)
    local onVictory = _G.bus.on(Events.OnMissionCompleted, function()
        selfRef:triggerHappyEvent()
        selfRef:playAdvisorSfx("cheer2", "mission_victory", 30)
    end)
    local onDefeat = _G.bus.on(Events.OnMissionFailed, function()
        selfRef:triggerUnhappyEvent()
    end)
    local onStorageUnreachable = _G.bus.on(Events.OnStorageUnreachable, function()
        selfRef:triggerUnhappyEvent()
        selfRef:playAdvisorSpeech("not_enough_workers", "storage_unreachable", WORKER_SPEECH_COOLDOWN)
    end)
    self.eventHandles = {
        { Events.OnPopulationChange, onPopChange },
        { Events.OnWaveSpawned, onWave },
        { Events.OnWaveApproaching, onWaveApproaching },
        { Events.OnWallBreached, onBreach },
        { Events.OnMissionCompleted, onVictory },
        { Events.OnMissionFailed, onDefeat },
        { Events.OnStorageUnreachable, onStorageUnreachable },
    }
    self.subscribed = true
end

function ScribeController:unsubscribe()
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

function ScribeController:onAnimationEnd()
    self.animation = nil
end

function ScribeController:getTotalFood()
    local food = _G.state and _G.state.food
    if not food then
        return 0
    end
    local total = 0
    for _, count in pairs(food) do
        if type(count) == "number" then
            total = total + count
        end
    end
    return total
end

function ScribeController:update(dt)
    local delta = dt or _G.dt or 0
    self.elapsed = (self.elapsed or 0) + delta
    if _G.state and (_G.state.population or 0) > 0 and self:getTotalFood() <= 0 then
        self:onFoodLow()
    end
    if not _G.state or _G.state.popularity == nil or scribeImage == nil then
        return
    end
    scribeImage:SetState(actionBar.popularityText:GetState())
    scribeImage:SetImageBasedOnHappiness(_G.state.popularity)
    if self.animation then
        self.animation:update(delta)
    end
end

function ScribeController:triggerHappyEvent()
    self.animation = animationHappy
    self.animation:gotoFrame(1)
    self.animation:resume()
end

function ScribeController:triggerUnhappyEvent()
    self.animation = animationDisgusted
    self.animation:gotoFrame(1)
    self.animation:resume()
end

function ScribeController:draw()
    local scale = actionBar.element.scalex
    if self.animation then
        self.animation:draw(scribeSheet, actionBarFrames.frFull.x + 1024 * scale, actionBarFrames.frFull.y + 5 * scale, 0,
            scale,
            scale)
    end
end

return ScribeController:new()
