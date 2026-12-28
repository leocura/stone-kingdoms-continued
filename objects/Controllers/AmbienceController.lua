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
    grasslands = "clear",
    river_valley = "clear",
    highlands = "rain",
    marshland = "fog",
}

local BIOME_PALETTES = {
    grasslands = { tint = { 1.00, 1.00, 0.98 }, saturation = 1.00 },
    river_valley = { tint = { 0.95, 1.05, 0.96 }, saturation = 1.08 },
    highlands = { tint = { 0.94, 0.96, 1.04 }, saturation = 0.88 },
    marshland = { tint = { 0.90, 0.98, 0.96 }, saturation = 0.84 },
    temperate = { tint = { 1.00, 1.00, 0.98 }, saturation = 1.00 },
    coastal = { tint = { 0.95, 1.02, 1.02 }, saturation = 0.94 },
    highland = { tint = { 0.94, 0.96, 1.04 }, saturation = 0.88 },
    winter = { tint = { 0.92, 0.96, 1.04 }, saturation = 0.86 },
    autumn = { tint = { 1.04, 0.98, 0.90 }, saturation = 0.96 },
}

local SEASON_PALETTES = {
    Spring = { tint = { 1.02, 1.04, 0.98 }, snow = 0.0, drought = 0.0, weather = "clear" },
    Summer = { tint = { 1.06, 1.02, 0.92 }, snow = 0.0, drought = 0.0, weather = "clear" },
    Autumn = { tint = { 1.08, 0.96, 0.84 }, snow = 0.0, drought = 0.0, weather = "autumn" },
    Winter = { tint = { 0.90, 0.95, 1.06 }, snow = 0.85, drought = 0.0, weather = "snow" },
}

local SHOCK_OVERRIDES = {
    late_frost = { tint = { 0.94, 0.99, 1.06 }, snow = 0.25, drought = 0.0, weather = "snow" },
    summer_drought = { tint = { 1.10, 1.00, 0.86 }, snow = 0.0, drought = 0.75, weather = "clear" },
    harsh_winter = { tint = { 0.86, 0.92, 1.08 }, snow = 1.00, drought = 0.0, weather = "snow" },
}

local function copyVec3(v)
    return { v[1], v[2], v[3] }
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function lerpVec3(cur, target, t)
    cur[1] = lerp(cur[1], target[1], t)
    cur[2] = lerp(cur[2], target[2], t)
    cur[3] = lerp(cur[3], target[3], t)
end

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
AmbienceController.static.BIOME_PALETTES = BIOME_PALETTES
AmbienceController.static.SEASON_PALETTES = SEASON_PALETTES
AmbienceController.static.VICTORY_BANNER_PATH = VICTORY_BANNER_PATH
AmbienceController.static.DEFEAT_BANNER_PATH = DEFEAT_BANNER_PATH

function AmbienceController:initialize()
    self.weather = "clear"
    self.biome = "temperate"
    self.season = "Spring"
    self.activeShock = "none"
    self.transitionSpeed = 0.65
    self.currentAtmosphere = {
        u_biomeTint = { 1.00, 1.00, 0.98 },
        u_saturation = 1.00,
        u_seasonTint = { 1.02, 1.04, 0.98 },
        u_snowAmount = 0.0,
        u_droughtAmount = 0.0,
        u_shadowTint = { 0.76, 0.80, 0.92 },
    }
    self.targetAtmosphere = {
        u_biomeTint = { 1.00, 1.00, 0.98 },
        u_saturation = 1.00,
        u_seasonTint = { 1.02, 1.04, 0.98 },
        u_snowAmount = 0.0,
        u_droughtAmount = 0.0,
        u_shadowTint = { 0.76, 0.80, 0.92 },
    }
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
    local onSeason = _G.bus.on(Events.OnSeasonChanged, function(seasonId)
        selfRef:setSeason(seasonId, selfRef.activeShock, false)
    end)
    local onShock = _G.bus.on(Events.OnWeatherShock, function(shockId, seasonId)
        selfRef:setSeason(seasonId or selfRef.season, shockId or "none", false)
    end)
    self.eventHandles = {
        { Events.OnMissionCompleted, onWin },
        { Events.OnMissionFailed, onFail },
        { Events.OnSeasonChanged, onSeason },
        { Events.OnWeatherShock, onShock },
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
    self.season = "Spring"
    self.activeShock = "none"
    self:recomputeAtmosphereTargets(true)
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

local ATMOSPHERE_EPSILON = 1e-4

local function vec3Differs(a, b)
    if not a or not b then
        return true
    end
    return math.abs((a[1] or 0) - (b[1] or 0)) > ATMOSPHERE_EPSILON
        or math.abs((a[2] or 0) - (b[2] or 0)) > ATMOSPHERE_EPSILON
        or math.abs((a[3] or 0) - (b[3] or 0)) > ATMOSPHERE_EPSILON
end

function AmbienceController:getSnowAmount()
    return (self.currentAtmosphere and self.currentAtmosphere.u_snowAmount) or 0.0
end

function AmbienceController:pushToTerrainRenderer(force)
    local cur = self.currentAtmosphere
    if not cur then
        return false
    end
    local last = self._lastPushedAtmosphere
    local changed = force == true or not last
        or vec3Differs(cur.u_biomeTint, last.u_biomeTint)
        or vec3Differs(cur.u_seasonTint, last.u_seasonTint)
        or vec3Differs(cur.u_shadowTint, last.u_shadowTint)
        or math.abs((cur.u_saturation or 1.0) - (last.u_saturation or 1.0)) > ATMOSPHERE_EPSILON
        or math.abs((cur.u_snowAmount or 0.0) - (last.u_snowAmount or 0.0)) > ATMOSPHERE_EPSILON
        or math.abs((cur.u_droughtAmount or 0.0) - (last.u_droughtAmount or 0.0)) > ATMOSPHERE_EPSILON
    if not changed then
        return false
    end
    if not last then
        last = {
            u_biomeTint = { 0, 0, 0 },
            u_seasonTint = { 0, 0, 0 },
            u_shadowTint = { 0, 0, 0 },
            u_saturation = 0,
            u_snowAmount = 0,
            u_droughtAmount = 0,
        }
        self._lastPushedAtmosphere = last
    end
    last.u_biomeTint[1], last.u_biomeTint[2], last.u_biomeTint[3] =
        cur.u_biomeTint[1], cur.u_biomeTint[2], cur.u_biomeTint[3]
    last.u_seasonTint[1], last.u_seasonTint[2], last.u_seasonTint[3] =
        cur.u_seasonTint[1], cur.u_seasonTint[2], cur.u_seasonTint[3]
    last.u_shadowTint[1], last.u_shadowTint[2], last.u_shadowTint[3] =
        cur.u_shadowTint[1], cur.u_shadowTint[2], cur.u_shadowTint[3]
    last.u_saturation = cur.u_saturation
    last.u_snowAmount = cur.u_snowAmount
    last.u_droughtAmount = cur.u_droughtAmount

    local dgr = _G.DualGridRenderer
    if not dgr then
        local ok, mod = pcall(require, "terrain.DualGridRenderer")
        if ok and mod then
            dgr = mod
        end
    end
    if dgr and dgr.setAtmosphereUniforms then
        dgr:setAtmosphereUniforms(last)
        self._atmospherePushCount = (self._atmospherePushCount or 0) + 1
        return true
    end
    return false
end

function AmbienceController:recomputeAtmosphereTargets(immediate)
    local biomePal = BIOME_PALETTES[self.biome] or BIOME_PALETTES.grasslands
    local seasonPal = SEASON_PALETTES[self.season] or SEASON_PALETTES.Spring
    local shockOv = self.activeShock and SHOCK_OVERRIDES[self.activeShock] or nil

    self.targetAtmosphere.u_biomeTint = copyVec3(biomePal.tint)
    self.targetAtmosphere.u_saturation = biomePal.saturation
    self.targetAtmosphere.u_seasonTint = copyVec3(shockOv and shockOv.tint or seasonPal.tint)
    self.targetAtmosphere.u_snowAmount = shockOv and shockOv.snow or seasonPal.snow
    self.targetAtmosphere.u_droughtAmount = shockOv and shockOv.drought or seasonPal.drought

    if immediate then
        self.currentAtmosphere.u_biomeTint = copyVec3(self.targetAtmosphere.u_biomeTint)
        self.currentAtmosphere.u_saturation = self.targetAtmosphere.u_saturation
        self.currentAtmosphere.u_seasonTint = copyVec3(self.targetAtmosphere.u_seasonTint)
        self.currentAtmosphere.u_snowAmount = self.targetAtmosphere.u_snowAmount
        self.currentAtmosphere.u_droughtAmount = self.targetAtmosphere.u_droughtAmount
        self:pushToTerrainRenderer()
    end
end

function AmbienceController:setBiome(preset, immediate)
    local mode = BIOME_PRESETS[preset]
    if not mode then
        return false
    end
    self.biome = preset
    self:recomputeAtmosphereTargets(immediate ~= false)
    return self:setWeather(mode)
end

function AmbienceController:setSeason(seasonId, shockId, immediate)
    local seasonPal = SEASON_PALETTES[seasonId]
    if not seasonPal then
        return false
    end
    self.season = seasonId
    self.activeShock = shockId or "none"
    local shockOv = SHOCK_OVERRIDES[self.activeShock]
    local targetWeather = (shockOv and shockOv.weather) or seasonPal.weather
    if targetWeather == "clear" and BIOME_PRESETS[self.biome] and BIOME_PRESETS[self.biome] ~= "clear" then
        targetWeather = BIOME_PRESETS[self.biome]
    end
    self:setWeather(targetWeather)
    self:recomputeAtmosphereTargets(immediate == true)
    return true
end

function AmbienceController:syncFromWorld(immediate)
    local okAg, AgronomySystem = pcall(require, "objects.Economy.AgronomySystem")
    if okAg and AgronomySystem and AgronomySystem.getActiveBiome then
        local activeBiome = AgronomySystem.getActiveBiome()
        if BIOME_PRESETS[activeBiome] then
            self.biome = activeBiome
        end
    end
    if _G.TimeController and _G.TimeController.getSeason then
        local s = _G.TimeController:getSeason()
        local shock = _G.TimeController.activeShock or "none"
        self:setSeason(s, shock, immediate ~= false)
    else
        self:recomputeAtmosphereTargets(immediate ~= false)
    end
end

function AmbienceController:getAtmosphereUniforms()
    return self.currentAtmosphere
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
    if delta > 0 and self.currentAtmosphere and self.targetAtmosphere then
        local step = math.min(1.0, delta * (self.transitionSpeed or 0.65))
        lerpVec3(self.currentAtmosphere.u_biomeTint, self.targetAtmosphere.u_biomeTint, step)
        lerpVec3(self.currentAtmosphere.u_seasonTint, self.targetAtmosphere.u_seasonTint, step)
        self.currentAtmosphere.u_saturation = lerp(
            self.currentAtmosphere.u_saturation, self.targetAtmosphere.u_saturation, step)
        self.currentAtmosphere.u_snowAmount = lerp(
            self.currentAtmosphere.u_snowAmount, self.targetAtmosphere.u_snowAmount, step)
        self.currentAtmosphere.u_droughtAmount = lerp(
            self.currentAtmosphere.u_droughtAmount, self.targetAtmosphere.u_droughtAmount, step)
        self:pushToTerrainRenderer()
    end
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

    local hideBannerForModal = _G.BattleSummaryOverlay
        and _G.BattleSummaryOverlay.isVisible
        and _G.BattleSummaryOverlay.isVisible()
    if self.endBanner and not hideBannerForModal then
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
        season = self.season,
        activeShock = self.activeShock,
        weatherEnabled = self.weatherEnabled,
        birdsEnabled = self.birdsEnabled,
    }
end

function AmbienceController:deserialize(data)
    if not data then
        self.weather = "clear"
        self.biome = "temperate"
        self.season = "Spring"
        self.activeShock = "none"
        self.weatherEnabled = true
        self.birdsEnabled = true
        self:recomputeAtmosphereTargets(true)
        return
    end
    self.weather = (data.weather and WEATHER_MODES[data.weather]) and data.weather or "clear"
    self.biome = (data.biome and BIOME_PRESETS[data.biome]) and data.biome or "temperate"
    self.season = (data.season and SEASON_PALETTES[data.season]) and data.season or "Spring"
    self.activeShock = (data.activeShock and (data.activeShock == "none" or SHOCK_OVERRIDES[data.activeShock]))
        and data.activeShock or "none"
    self.weatherEnabled = data.weatherEnabled ~= false
    self.birdsEnabled = data.birdsEnabled ~= false
    self.particles = {}
    self:populateParticles()
    self:recomputeAtmosphereTargets(true)
end

return AmbienceController:new()
