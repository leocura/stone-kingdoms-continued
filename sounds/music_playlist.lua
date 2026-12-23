local music = require("sounds.music")

local FADE_DURATION = 0.75

local shuffledMoods = {}
local fadingTrack = nil
local fadingTimer = 0
local fadingStartVolume = 0

local function shuffle(x)
    for i = #x, 2, -1 do
        local j = math.random(i)
        x[i], x[j] = x[j], x[i]
    end
end

local function updateFade(dt)
    if not fadingTrack then
        return
    end
    local delta = dt or _G.dt or 0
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
            end
        end
        fadingTrack = _G.CURRENT_MUSIC
        fadingTimer = 0
        fadingStartVolume = targetVolume
        _G.CURRENT_MUSIC = nil
        _G.CURRENT_PLAYLIST_INDEX = 0
        shuffledMoods[mood] = nil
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
        _G.CURRENT_PLAYLIST_INDEX = (_G.CURRENT_PLAYLIST_INDEX or 0) + 1
        if _G.CURRENT_PLAYLIST_INDEX > #playlist then
            shuffle(playlist)
            _G.CURRENT_PLAYLIST_INDEX = 1
        end
        local track = music.resolveSource(playlist[_G.CURRENT_PLAYLIST_INDEX])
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
