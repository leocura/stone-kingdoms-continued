local music = require("sounds.music")

local FADE_DURATION = 0.75

local shuffledMoods = {}
local moodIndices = {}
local fadingTrack = nil
local fadingTimer = 0
local fadingStartVolume = 0

local function shuffle(x)
    for i = #x, 2, -1 do
        local j = math.random(i)
        x[i], x[j] = x[j], x[i]
    end
end

local function readTrackVolume(track, fallback)
    if track and track.getVolume then
        local ok, vol = pcall(track.getVolume, track)
        if ok and type(vol) == "number" and vol == vol then
            return math.max(0, vol)
        end
    end
    return fallback
end

local function updateFade(dt)
    if not fadingTrack then
        return
    end
    local delta = dt
    if delta == nil then
        delta = _G.dt or 0
    end
    if delta <= 0 then
        return
    end
    fadingTimer = fadingTimer + delta
    local progress = math.min(1, fadingTimer / FADE_DURATION)
    local vol = fadingStartVolume * (1 - progress)
    if fadingTrack.setVolume then
        pcall(fadingTrack.setVolume, fadingTrack, math.max(0, vol))
    end
    if progress >= 1 then
        if love and love.audio and love.audio.stop then
            pcall(love.audio.stop, fadingTrack)
        elseif fadingTrack.stop then
            pcall(fadingTrack.stop, fadingTrack)
        end
        fadingTrack = nil
        fadingTimer = 0
        fadingStartVolume = 0
    end
end

local function rescaleFadingTrack(newTargetVolume)
    if not fadingTrack or type(newTargetVolume) ~= "number" then
        return
    end
    local clamped = math.max(0, newTargetVolume)
    fadingStartVolume = math.min(fadingStartVolume, clamped)
    local progress = math.min(1, fadingTimer / FADE_DURATION)
    local vol = fadingStartVolume * (1 - progress)
    if fadingTrack.setVolume then
        pcall(fadingTrack.setVolume, fadingTrack, math.max(0, vol))
    end
end
_G.rescaleMusicPlaylist = rescaleFadingTrack

local function playMusic(mood, dt)
    if mood == nil then
        mood = "peaceful"
    end

    updateFade(dt)

    local targetVolume = (_G.OPTIONS and _G.OPTIONS.MUSIC_VOLUME or 1)
        * (_G.OPTIONS and _G.OPTIONS.MASTER_VOLUME or 1)

    if _G.CURRENT_MUSIC and _G.CURRENT_MUSIC:isPlaying() and _G.CURRENT_MUSIC_MOOD ~= mood then
        -- Smooth fade out of previous mood track instead of hard-cut
        if fadingTrack and fadingTrack ~= _G.CURRENT_MUSIC then
            if love and love.audio and love.audio.stop then
                pcall(love.audio.stop, fadingTrack)
            elseif fadingTrack.stop then
                pcall(fadingTrack.stop, fadingTrack)
            end
        end
        if _G.CURRENT_MUSIC_MOOD ~= nil then
            moodIndices[_G.CURRENT_MUSIC_MOOD] = _G.CURRENT_PLAYLIST_INDEX or 0
        end
        fadingTrack = _G.CURRENT_MUSIC
        fadingTimer = 0
        fadingStartVolume = readTrackVolume(_G.CURRENT_MUSIC, targetVolume)
        _G.CURRENT_MUSIC = nil
        _G.CURRENT_PLAYLIST_INDEX = moodIndices[mood] or 0
    end

    local playlist = music[mood]

    -- handle empty or unknown playlist
    if not playlist or (#playlist == 0) then
        return
    end

    if not shuffledMoods[mood] then
        shuffle(playlist)
        shuffledMoods[mood] = true
    end

    if not _G.CURRENT_MUSIC or not _G.CURRENT_MUSIC:isPlaying() then
        local idx
        if _G.CURRENT_MUSIC_MOOD == mood then
            idx = _G.CURRENT_PLAYLIST_INDEX or 0
        elseif _G.CURRENT_MUSIC_MOOD == nil and _G.CURRENT_PLAYLIST_INDEX == 0 then
            idx = 0
        else
            idx = moodIndices[mood] or _G.CURRENT_PLAYLIST_INDEX or 0
        end
        idx = idx + 1
        if idx > #playlist then
            shuffle(playlist)
            idx = 1
        end
        _G.CURRENT_PLAYLIST_INDEX = idx
        moodIndices[mood] = idx
        local track = music.resolveSource(playlist[idx])
        if not track then
            return
        end
        track:setVolume(targetVolume)
        track:play()
        _G.CURRENT_MUSIC = track
        _G.CURRENT_MUSIC_MOOD = mood
    end
end

return playMusic
