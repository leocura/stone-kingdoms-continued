local widgets = require("states.ui.settings.widgets")
local config = require("config_file")
local SID = require("objects.Controllers.LanguageController").lines

local elements = {}
local soundConfigDirty = false
local lastSaveTime = 0

local function flushSoundConfig(force)
    if not soundConfigDirty then
        return false
    end
    local now = (love and love.timer and love.timer.getTime and love.timer.getTime()) or 0
    if not force and (now - lastSaveTime) < 0.35 then
        return false
    end
    soundConfigDirty = false
    lastSaveTime = now
    config:save()
    return true
end

local function rescaleAudioCategory(category)
    if _G.rescaleActiveAudio then
        _G.rescaleActiveAudio(category)
    elseif (category == "master" or category == "music")
        and _G.CURRENT_MUSIC and _G.CURRENT_MUSIC:isPlaying() then
        _G.CURRENT_MUSIC:setVolume(_G.OPTIONS.MUSIC_VOLUME * _G.OPTIONS.MASTER_VOLUME)
    end
end

local function attachReleaseSave(slider)
    if slider and type(slider) == "table" then
        local prevRelease = slider.OnRelease
        slider.OnRelease = function(obj, ...)
            if prevRelease then
                prevRelease(obj, ...)
            end
            flushSoundConfig(true)
        end
    end
end

-- MASTER VOLUME

local masterRow = widgets.addRow(elements, 1, true, SID.settings.categories.sound.items.masterVolume)
local masterSlider = widgets.addSlider(elements, masterRow, config.sound.master, function(volume)
    config.sound.master = volume * 100
    _G.OPTIONS.MASTER_VOLUME = volume
    soundConfigDirty = true
    rescaleAudioCategory("master")
    flushSoundConfig(false)
end)
attachReleaseSave(masterSlider)

-- MUSIC VOLUME

local musicRow = widgets.addRow(elements, 2, true, SID.settings.categories.sound.items.musicVolume)
local musicSlider = widgets.addSlider(elements, musicRow, config.sound.music, function(volume)
    config.sound.music = volume * 100
    _G.OPTIONS.MUSIC_VOLUME = volume
    soundConfigDirty = true
    rescaleAudioCategory("music")
    flushSoundConfig(false)
end)
attachReleaseSave(musicSlider)

-- SOUND EFFECTS VOLUME

local soundRow = widgets.addRow(elements, 3, true, SID.settings.categories.sound.items.soundVolume)
local soundSlider = widgets.addSlider(elements, soundRow, config.sound.effects, function(volume)
    config.sound.effects = volume * 100
    _G.OPTIONS.SFX_VOLUME = volume
    soundConfigDirty = true
    rescaleAudioCategory("sfx")
    flushSoundConfig(false)
end)
attachReleaseSave(soundSlider)

-- SPEECH VOLUME

local speechRow = widgets.addRow(elements, 4, true, SID.settings.categories.sound.items.speechVolume)
local speechSlider = widgets.addSlider(elements, speechRow, config.sound.speech, function(volume)
    config.sound.speech = volume * 100
    _G.OPTIONS.SPEECH_VOLUME = volume
    soundConfigDirty = true
    rescaleAudioCategory("speech")
    flushSoundConfig(false)
end)
attachReleaseSave(speechSlider)

-- Expose flushSoundConfig via metatable so pairs(elements) stays widget-only
setmetatable(elements, {
    __index = {
        flushSoundConfig = flushSoundConfig,
        isSoundConfigDirty = function()
            return soundConfigDirty
        end,
    },
})
_G.flushSoundConfig = flushSoundConfig

return elements
