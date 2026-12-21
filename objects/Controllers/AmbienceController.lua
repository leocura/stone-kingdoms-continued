local Events = require("objects.Enums.Events")

local WEATHER_MODES = {
    clear = true,
    rain = true,
    snow = true,
    fog = true,
    autumn = true,
}

local BIOME_PRESETS = {
    temperate = "clear",
    coastal = "fog",
    highland = "rain",
    winter = "snow",
    autumn = "autumn",
}

local PARTICLE_CAPS = {
    clear = 0,
    fog = 0,
    rain = 80,
    snow = 60,
    autumn = 35,
}

local VICTORY_BANNER_PATH = "assets/ui/banners/victory_banner.png"
local DEFEAT_BANNER_PATH = "assets/ui/banners/defeat_banner.png"

local cachedImages = {}
local function loadImageSafe(path)
    if cachedImages[path] ~= nil then
        return cachedImages[path] or nil
    end
    if love and love.graphics and love.graphics.newImage then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            cachedImages[path] = img
            return img
        end
    end
    cachedImages[path] = false
    return nil
end

local AmbienceController = _G.class("AmbienceController")
AmbienceController.static.WEATHER_MODES = WEATHER_MODES
AmbienceController.static.BIOME_PRESETS = BIOME_PRESETS
AmbienceController.static.VICTORY_BANNER_PATH = VICTORY_BANNER_PATH
AmbienceController.static.DEFEAT_BANNER_PATH = DEFEAT_BANNER_PATH

function AmbienceController:initialize()
    self.weather = "clear"
    self.biome = "temperate"
    self.weatherEnabled = true
    self.birdsEnabled = true
    self.particles = {}
    self.birds = {}
    self.birdsSpawned = false
    self.endBanner = nil
    self.subscribed = false
    self.eventHandles = {}
    self:subscribe()
end

function AmbienceController:subscribe()
    if self.subscribed or not _G.bus or not _G.bus.on then
        return
    end
    local selfRef = self
    local onWin = _G.bus.on(Events.OnMissionCompleted, function(missionName)
        local subtitle = missionName
            and ("Completed: " .. tostring(missionName))
            or "Your realm stands triumphant."
        selfRef:showEndBanner("victory", "VICTORY!", subtitle)
    end)
    local onFail = _G.bus.on(Events.OnMissionFailed, function(reason)
        local subtitle = reason == "lord_died" and "Your Lord has fallen." or "Your keep has been lost."
        selfRef:showEndBanner("defeat", "DEFEAT", subtitle)
    end)
    self.eventHandles = {
        { Events.OnMissionCompleted, onWin },
        { Events.OnMissionFailed, onFail },
    }
    self.subscribed = true
end

function AmbienceController:unsubscribe()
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

function AmbienceController:clear()
    self:unsubscribe()
    self.particles = {}
    self.birds = {}
    self.birdsSpawned = false
    self.endBanner = nil
    self.weather = "clear"
    self.biome = "temperate"
end

function AmbienceController:setWeather(mode)
    if not WEATHER_MODES[mode] then
        return false
    end
    self.weather = mode
    self.particles = {}
    self:populateParticles()
    return true
end

function AmbienceController:getWeather()
    return self.weather
end

function AmbienceController:setBiome(preset)
    local mode = BIOME_PRESETS[preset]
    if not mode then
        return false
    end
    self.biome = preset
    return self:setWeather(mode)
end

function AmbienceController:setWeatherEnabled(enabled)
    self.weatherEnabled = enabled == true
    if not self.weatherEnabled then
        self.particles = {}
    else
        self:populateParticles()
    end
end

function AmbienceController:isWeatherEnabled()
    return self.weatherEnabled
end

function AmbienceController:setBirdsEnabled(enabled)
    self.birdsEnabled = enabled == true
end

function AmbienceController:isBirdsEnabled()
    return self.birdsEnabled
end

function AmbienceController:spawnAmbientBirds(centerX, centerY)
    if self.birdsSpawned or not self.birdsEnabled then
        return
    end
    local cx = centerX or 0
    local cy = centerY or 0
    local okSeagull, Seagull = pcall(require, "objects.Units.Seagull")
    local okCrow, Crow = pcall(require, "objects.Units.Crow")
    if okSeagull and Seagull then
        for i = 1, 3 do
            self.birds[#self.birds + 1] = Seagull:new(
                cx + (i - 2) * 140,
                cy + (i - 2) * 60,
                150 + i * 35,
                0.30 + i * 0.04,
                90 + i * 10
            )
        end
    end
    if okCrow and Crow then
        for i = 1, 2 do
            self.birds[#self.birds + 1] = Crow:new(
                cx + (i - 1.5) * 180,
                cy - 80,
                120 + i * 30,
                0.40 + i * 0.05,
                70 + i * 10
            )
        end
    end
    self.birdsSpawned = true
end

function AmbienceController:populateParticles()
    local cap = PARTICLE_CAPS[self.weather] or 0
    if not self.weatherEnabled or cap <= 0 then
        self.particles = {}
        return
    end
    local w = (love and love.graphics and love.graphics.getWidth and love.graphics.getWidth()) or 1280
    local h = (love and love.graphics and love.graphics.getHeight and love.graphics.getHeight()) or 720
    while #self.particles < cap do
        self.particles[#self.particles + 1] = {
            x = math.random() * w,
            y = math.random() * h,
            speed = self.weather == "rain" and (380 + math.random() * 140)
                or (self.weather == "snow" and (35 + math.random() * 35)
                or (55 + math.random() * 40)),
            drift = self.weather == "rain" and -60 or (math.random(-25, 25)),
            size = self.weather == "rain" and 12 or (2 + math.random() * 3),
            phase = math.random() * math.pi * 2,
        }
    end
end

function AmbienceController:showEndBanner(kind, title, subtitle)
    local bannerKind = (kind == "defeat") and "defeat" or "victory"
    self.endBanner = {
        kind = bannerKind,
        title = title or (bannerKind == "victory" and "VICTORY!" or "DEFEAT"),
        subtitle = subtitle or "",
        imagePath = bannerKind == "victory" and VICTORY_BANNER_PATH or DEFEAT_BANNER_PATH,
        elapsed = 0,
    }
    return self.endBanner
end

function AmbienceController:getEndBanner()
    return self.endBanner
end

function AmbienceController:dismissEndBanner()
    self.endBanner = nil
end

function AmbienceController:update(dt)
    local delta = dt or 0
    if self.birdsEnabled and self.birds then
        for _, bird in ipairs(self.birds) do
            if bird.update then
                bird:update(delta)
            end
        end
    end
    if self.endBanner then
        self.endBanner.elapsed = (self.endBanner.elapsed or 0) + delta
    end
    if not self.weatherEnabled or self.weather == "clear" or self.weather == "fog" then
        return
    end
    if #self.particles == 0 then
        self:populateParticles()
    end
    local w = (love and love.graphics and love.graphics.getWidth and love.graphics.getWidth()) or 1280
    local h = (love and love.graphics and love.graphics.getHeight and love.graphics.getHeight()) or 720
    for _, p in ipairs(self.particles) do
        p.phase = p.phase + delta * 1.8
        p.y = p.y + p.speed * delta
        p.x = p.x + (p.drift + (self.weather ~= "rain" and math.sin(p.phase) * 18 or 0)) * delta
        if p.y > h + 20 then
            p.y = -16
            p.x = math.random() * w
        end
        if p.x < -20 then
            p.x = w + 16
        elseif p.x > w + 20 then
            p.x = -16
        end
    end
end

function AmbienceController:drawWorld()
    if _G.testMode or not self.birdsEnabled or not love or not love.graphics then
        return
    end
    for _, bird in ipairs(self.birds) do
        if bird.draw then
            bird:draw()
        end
    end
end

function AmbienceController:drawOverlay()
    if _G.testMode or not love or not love.graphics then
        return
    end
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevLineWidth = love.graphics.getLineWidth and love.graphics.getLineWidth() or 1
    local w = love.graphics.getWidth()
    local h = love.graphics.getHeight()

    if self.weatherEnabled then
        if self.weather == "fog" then
            love.graphics.setColor(0.82, 0.86, 0.88, 0.16)
            love.graphics.rectangle("fill", 0, 0, w, h)
        elseif self.weather == "rain" then
            love.graphics.setColor(0.68, 0.78, 0.92, 0.42)
            love.graphics.setLineWidth(1)
            for _, p in ipairs(self.particles) do
                love.graphics.line(p.x, p.y, p.x - 3, p.y + p.size)
            end
        elseif self.weather == "snow" then
            love.graphics.setColor(0.95, 0.97, 1.0, 0.72)
            for _, p in ipairs(self.particles) do
                love.graphics.circle("fill", p.x, p.y, p.size * 0.6)
            end
        elseif self.weather == "autumn" then
            for idx, p in ipairs(self.particles) do
                if idx % 2 == 0 then
                    love.graphics.setColor(0.84, 0.44, 0.16, 0.75)
                else
                    love.graphics.setColor(0.76, 0.58, 0.18, 0.70)
                end
                love.graphics.ellipse("fill", p.x, p.y, p.size * 1.1, p.size * 0.55)
            end
        end
    end

    if self.endBanner then
        local b = self.endBanner
        local alpha = math.min(1, (b.elapsed or 0) * 2.0)
        local img = loadImageSafe(b.imagePath)
        local rawW = img and img:getWidth() or 512
        local rawH = img and img:getHeight() or 160
        local imgScale = 1.0
        if img then
            imgScale = math.min(1.0, (w * 0.80) / rawW, (h * 0.45) / rawH)
        end
        local bw = rawW * imgScale
        local bh = rawH * imgScale
        local bx = (w - bw) / 2
        local by = math.max(32, h * 0.14)
        if img then
            love.graphics.setColor(1, 1, 1, alpha)
            love.graphics.draw(img, bx, by, 0, imgScale, imgScale)
        else
            local c = b.kind == "victory" and { 0.12, 0.28, 0.56 } or { 0.45, 0.10, 0.12 }
            love.graphics.setColor(c[1], c[2], c[3], 0.92 * alpha)
            love.graphics.rectangle("fill", bx, by, bw, bh, 8, 8)
        end
        love.graphics.setColor(0.98, 0.90, 0.64, alpha)
        love.graphics.printf(b.title, bx, by + bh * 0.30, bw, "center")
        love.graphics.setColor(0.95, 0.93, 0.88, alpha)
        love.graphics.printf(b.subtitle, bx, by + bh * 0.56, bw, "center")
    end

    if love.graphics.setLineWidth then
        love.graphics.setLineWidth(prevLineWidth)
    end
    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

function AmbienceController:serialize()
    return {
        weather = self.weather,
        biome = self.biome,
        weatherEnabled = self.weatherEnabled,
        birdsEnabled = self.birdsEnabled,
    }
end

function AmbienceController:deserialize(data)
    if not data then
        self.weather = "clear"
        self.biome = "temperate"
        self.weatherEnabled = true
        self.birdsEnabled = true
        return
    end
    self.weather = (data.weather and WEATHER_MODES[data.weather]) and data.weather or "clear"
    self.biome = (data.biome and BIOME_PRESETS[data.biome]) and data.biome or "temperate"
    self.weatherEnabled = data.weatherEnabled ~= false
    self.birdsEnabled = data.birdsEnabled ~= false
    self.particles = {}
    self:populateParticles()
end

return AmbienceController:new()
