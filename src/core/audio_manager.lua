-- AudioManager: headless-safe runtime audio controller wrapping src/assets/audio.lua.
-- Manages music playlists (menu / peaceful / combat), SFX with volume limits,
-- unit/Scribe speech lines with cooldown, and live volume settings. Zero _G mutations.

local Audio = require("src.assets.audio")

local max, min = math.max, math.min

local AudioManager = {}
AudioManager.__index = AudioManager

local function clampVol(v)
    if type(v) ~= "number" then
        return 1.0
    end
    if v > 1.0 then
        v = v / 100.0
    end
    return max(0.0, min(1.0, v))
end

---@param opts? table { headless, config, lang }
---@return table
function AudioManager.new(opts)
    local options = opts or {}
    local soundCfg = (options.config and options.config.sound) or {}
    return setmetatable({
        headless = options.headless == true,
        lang = (options.lang or (options.config and options.config.interface and options.config.interface.language) or "ENG"):lower(),
        cache = Audio.newCache(),
        master = clampVol(soundCfg.master or 100),
        effects = clampVol(soundCfg.effects or 100),
        speech = clampVol(soundCfg.speech or 100),
        music = clampVol(soundCfg.music or 100),
        playlistName = nil,
        trackIndex = 0,
        currentMusic = nil,
        currentSpeech = nil,
        speechCooldown = 0,
        fxCount = 0,
        speechCount = 0,
        musicStarts = 0,
        lastFx = nil,
        lastSpeech = nil,
    }, AudioManager)
end

function AudioManager:applyConfig(config)
    if type(config) ~= "table" then
        return
    end
    if type(config.sound) == "table" then
        self.master = clampVol(config.sound.master or 100)
        self.effects = clampVol(config.sound.effects or 100)
        self.speech = clampVol(config.sound.speech or 100)
        self.music = clampVol(config.sound.music or 100)
    end
    if type(config.interface) == "table" and type(config.interface.language) == "string" then
        self.lang = config.interface.language:lower()
    end
    if self.currentMusic and self.currentMusic.setVolume then
        pcall(self.currentMusic.setVolume, self.currentMusic, self.master * self.music)
    end
end

function AudioManager:playFx(key, volumeScale)
    if type(key) ~= "string" then
        return false
    end
    if not Audio.FX_PATHS[key] then
        return false
    end
    self.fxCount = self.fxCount + 1
    self.lastFx = key
    if self.headless or not (love and love.audio) then
        return true
    end
    local vol = self.master * self.effects * (volumeScale or 1.0)
    local limit = Audio.FX_VOLUME_LIMITS[key]
    if limit and vol > limit then
        vol = limit
    end
    if vol <= 0.001 then
        return true
    end
    local base = self.cache.resolveFx(key)
    if not base then
        return false
    end
    local src = base.clone and select(2, pcall(base.clone, base)) or base
    if src and src.setVolume and src.play then
        pcall(src.setVolume, src, vol)
        pcall(src.play, src)
        return true
    end
    return false
end

function AudioManager:playSpeech(key, force)
    if type(key) ~= "string" then
        return false
    end
    if not Audio.SPEECH_FILES[key] and not Audio.FX_SPEECH_FILES[key] then
        return false
    end
    if not force and self.speechCooldown > 0 then
        return false
    end
    self.speechCount = self.speechCount + 1
    self.lastSpeech = key
    self.speechCooldown = 0.65
    if self.headless or not (love and love.audio) then
        return true
    end
    local vol = self.master * self.speech
    if vol <= 0.001 then
        return true
    end
    if self.currentSpeech and self.currentSpeech.stop then
        pcall(self.currentSpeech.stop, self.currentSpeech)
    end
    local src = self.cache.resolveSpeech(key, self.lang)
    if not src then
        return false
    end
    if src.setVolume and src.play then
        pcall(src.setVolume, src, vol)
        pcall(src.play, src)
        self.currentSpeech = src
        return true
    end
    return false
end

function AudioManager:setPlaylist(name)
    local list = Audio.MUSIC_PLAYLISTS[name]
    if not list or #list == 0 then
        return false
    end
    if self.playlistName == name then
        return true
    end
    self.playlistName = name
    self.trackIndex = 0
    if self.currentMusic and self.currentMusic.stop then
        pcall(self.currentMusic.stop, self.currentMusic)
    end
    self.currentMusic = nil
    return self:playNextTrack()
end

function AudioManager:playNextTrack()
    local list = self.playlistName and Audio.MUSIC_PLAYLISTS[self.playlistName] or nil
    if not list or #list == 0 then
        return false
    end
    self.trackIndex = (self.trackIndex % #list) + 1
    self.musicStarts = self.musicStarts + 1
    if self.headless or not (love and love.audio) then
        return true
    end
    local path = list[self.trackIndex]
    local src = self.cache.resolveMusic(path)
    if not src then
        return false
    end
    if src.setVolume and src.play then
        pcall(src.setVolume, src, self.master * self.music)
        pcall(src.play, src)
        self.currentMusic = src
        return true
    end
    return false
end

function AudioManager:update(dt)
    if self.speechCooldown > 0 then
        self.speechCooldown = max(0, self.speechCooldown - (dt or 0))
    end
    if not self.headless and self.playlistName then
        if self.currentMusic and self.currentMusic.isPlaying then
            local ok, playing = pcall(self.currentMusic.isPlaying, self.currentMusic)
            if ok and not playing then
                self:playNextTrack()
            end
        elseif self.currentMusic == nil then
            self:playNextTrack()
        end
    end
end

function AudioManager:release()
    if self.currentMusic and self.currentMusic.stop then
        pcall(self.currentMusic.stop, self.currentMusic)
    end
    if self.currentSpeech and self.currentSpeech.stop then
        pcall(self.currentSpeech.stop, self.currentSpeech)
    end
    self.currentMusic = nil
    self.currentSpeech = nil
    if self.cache and self.cache.clear then
        self.cache.clear()
    end
end

return AudioManager
