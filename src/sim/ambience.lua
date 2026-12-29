-- AmbienceSystem: seasonal, biome & weather-shock DualGridRenderer atmosphere uniforms,
-- fixed pre-allocated rain/snow/leaf weather particles (zero per-tick heap allocations),
-- and bounded ambient birds (Crow/Seagull) orbiting deterministically above the estate.
-- Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Kinematics = require("src.sim.kinematics")
local Units = require("src.data.units")

local band, bxor, lshift, rshift = bit.band, bit.bxor, bit.lshift, bit.rshift
local floor, min, max, cos, sin = math.floor, math.min, math.max, math.cos, math.sin

local FX_ONE = FfiDefs.FX_ONE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local CROW_TYPE_ID = Units.REGISTRY:requireId("Crow")
local SEAGULL_TYPE_ID = Units.REGISTRY:requireId("Seagull")

local Ambience = {}
Ambience.__index = Ambience

Ambience.MAX_PARTICLES = 96
Ambience.MAX_BIRDS = 6

Ambience.BIOME_PRESETS = {
    grasslands   = { tint = { 1.00, 1.00, 1.00 }, saturation = 1.02 },
    river_valley = { tint = { 0.96, 1.02, 0.96 }, saturation = 1.05 },
    highlands    = { tint = { 0.95, 0.95, 1.00 }, saturation = 0.88 },
    marshland    = { tint = { 0.90, 0.98, 0.92 }, saturation = 0.84 },
}

Ambience.SEASON_PRESETS = {
    Spring = { tint = { 1.02, 1.04, 0.96 }, snow = 0.00, drought = 0.00, shadow = { 0.56, 0.65, 0.80 }, weather = "rain" },
    Summer = { tint = { 1.05, 1.02, 0.92 }, snow = 0.00, drought = 0.08, shadow = { 0.55, 0.62, 0.78 }, weather = "none" },
    Autumn = { tint = { 1.08, 0.94, 0.80 }, snow = 0.00, drought = 0.12, shadow = { 0.60, 0.60, 0.74 }, weather = "leaves" },
    Winter = { tint = { 0.88, 0.93, 1.04 }, snow = 0.78, drought = 0.00, shadow = { 0.50, 0.62, 0.86 }, weather = "snow" },
}

Ambience.SHOCK_OVERRIDES = {
    late_frost     = { snowDelta = 0.25, droughtDelta = 0.0,  weather = "snow" },
    summer_drought = { snowDelta = 0.0,  droughtDelta = 0.55, weather = "none" },
    bumper_harvest = { snowDelta = 0.0,  droughtDelta = -0.05, weather = "leaves" },
    harsh_winter   = { snowDelta = 0.22, droughtDelta = 0.0,  weather = "snow" },
}

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local function u32(v)
    local b = band(v, 0xFFFFFFFF)
    if b < 0 then return b + 4294967296 end
    return b
end

local function nextRng(self)
    local s = self.rngState
    if s == 0 then s = 0xA5A5A5A5 end
    s = bxor(s, lshift(s, 13))
    s = bxor(s, rshift(s, 17))
    s = bxor(s, lshift(s, 5))
    s = u32(s)
    self.rngState = s
    return s
end

---@param opts? table { world, dualGrid, civic, spatial, quads, faction, seed, blendRate }
---@return table
function Ambience.new(opts)
    local options = opts or {}
    local self = setmetatable({
        world = options.world,
        dualGrid = options.dualGrid,
        civic = options.civic,
        spatial = options.spatial,
        quads = options.quads,
        faction = options.faction or 1,
        rngState = u32(options.seed or 9001),
        blendRate = options.blendRate or 1.5,
        weatherKind = "none",
        season = "Spring",
        biome = "river_valley",
        weatherShock = "none",
        time = 0.0,
        curBiomeTint = { 1.0, 1.0, 1.0 },
        curSaturation = 1.0,
        curSeasonTint = { 1.0, 1.0, 1.0 },
        curSnow = 0.0,
        curDrought = 0.0,
        curShadow = { 0.58, 0.66, 0.80 },
        particles = {},
        birdEids = {},
        birdCenterGx = 16,
        birdCenterGy = 16,
        birdRadii = {},
        birdAngles = {},
        birdSpeeds = {},
        _screenW = 1280,
        _screenH = 720,
    }, Ambience)

    -- Pre-allocate fixed particle pool once (zero per-tick heap allocations).
    for i = 1, Ambience.MAX_PARTICLES do
        self.particles[i] = {
            x = (nextRng(self) % 1280),
            y = (nextRng(self) % 720),
            vx = 0,
            vy = 0,
            size = 2 + (nextRng(self) % 3),
            phase = (nextRng(self) % 628) / 100.0,
        }
    end
    return self
end

function Ambience:reset(seed)
    self.rngState = u32(seed or self.rngState or 9001)
    self.time = 0.0
    self:clearBirds()
end

function Ambience:clearBirds()
    if self.world then
        for i = 1, #self.birdEids do
            local eid = self.birdEids[i]
            if eid ~= 0 and self.world:alive(eid) then
                if self.spatial and self.spatial.unlinkEntity then
                    self.spatial:unlinkEntity(eid)
                end
                self.world:destroy(eid)
            end
        end
    end
    self.birdEids = {}
    self.birdRadii = {}
    self.birdAngles = {}
    self.birdSpeeds = {}
end

---Spawns bounded ambient birds orbiting (centerGx, centerGy).
function Ambience:seedBirds(centerGx, centerGy, count)
    if not self.world then return 0 end
    self:clearBirds()
    local n = min(Ambience.MAX_BIRDS, max(0, floor(count or 4)))
    self.birdCenterGx = centerGx or floor(self.world.worldW * 0.5)
    self.birdCenterGy = centerGy or floor(self.world.worldH * 0.5)
    local ww, wh = self.world.worldW, self.world.worldH

    for i = 1, n do
        local isSeagull = (self.biome == "river_valley" or self.biome == "marshland") and (i % 2 == 0)
        local angle = (i - 1) * (math.pi * 2 / max(1, n))
        local radius = 8 + (nextRng(self) % 10)
        local gx = max(1, min(ww - 2, floor(self.birdCenterGx + cos(angle) * radius)))
        local gy = max(1, min(wh - 2, floor(self.birdCenterGy + sin(angle) * radius)))
        local eid = self.world:create()

        local pos = self.world:add("Position", eid)
        pos.gx = gx
        pos.gy = gy
        pos.fx = gx * FX_ONE + 512
        pos.fy = gy * FX_ONE + 512
        pos.elev_px = 68 + (i % 3) * 10
        pos.layer = 1
        pos.dir = 2
        pos.next_in_tile = 0

        local u = self.world:add("Unit", eid)
        u.unit_type_id = isSeagull and SEAGULL_TYPE_ID or CROW_TYPE_ID
        u.faction = 0 -- neutral ambient
        u.palette = 0

        local vis = self.world:add("Visual", eid)
        if self.quads then
            local key = isSeagull and "body_seagull_1 (1)" or "crow_fly_1 (1)"
            vis.quad_id = self.quads:getLegacyQuadId(key) or 0
        end
        vis.flags = 0
        vis.palette = 0
        vis.anim_id = Kinematics.ANIM_FLIGHT

        if self.spatial and self.spatial.linkEntity then
            self.spatial:linkEntity(eid)
        end
        self.world:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
        self.birdEids[i] = eid
        self.birdRadii[i] = radius
        self.birdAngles[i] = angle
        self.birdSpeeds[i] = 0.22 + (i % 3) * 0.06
    end
    return n
end

function Ambience:_computeTargets()
    if self.civic then
        local cal = self.civic:getCalendar(self.faction)
        if cal then
            self.season = cal.season or self.season
            self.biome = cal.biome or self.biome
            self.weatherShock = cal.weatherShock or "none"
        end
    end
    local bp = Ambience.BIOME_PRESETS[self.biome] or Ambience.BIOME_PRESETS.grasslands
    local sp = Ambience.SEASON_PRESETS[self.season] or Ambience.SEASON_PRESETS.Spring
    local sh = Ambience.SHOCK_OVERRIDES[self.weatherShock]

    local snow = sp.snow + (sh and sh.snowDelta or 0)
    local drought = sp.drought + (sh and sh.droughtDelta or 0)
    local weather = (sh and sh.weather) or sp.weather
    return bp, sp, clamp(snow, 0.0, 1.0), clamp(drought, 0.0, 1.0), weather
end

---Applies current targets immediately (useful on map load / tests) and updates DualGridRenderer.
function Ambience:snapToCurrent()
    local bp, sp, snow, drought, weather = self:_computeTargets()
    self.curBiomeTint[1], self.curBiomeTint[2], self.curBiomeTint[3] = bp.tint[1], bp.tint[2], bp.tint[3]
    self.curSaturation = bp.saturation
    self.curSeasonTint[1], self.curSeasonTint[2], self.curSeasonTint[3] = sp.tint[1], sp.tint[2], sp.tint[3]
    self.curSnow = snow
    self.curDrought = drought
    self.curShadow[1], self.curShadow[2], self.curShadow[3] = sp.shadow[1], sp.shadow[2], sp.shadow[3]
    self.weatherKind = weather
    self:_pushUniforms()
end

function Ambience:_pushUniforms()
    if not self.dualGrid or not self.dualGrid.setAtmosphereUniforms then
        return
    end
    self.dualGrid:setAtmosphereUniforms({
        u_biomeTint = { self.curBiomeTint[1], self.curBiomeTint[2], self.curBiomeTint[3] },
        u_saturation = self.curSaturation,
        u_seasonTint = { self.curSeasonTint[1], self.curSeasonTint[2], self.curSeasonTint[3] },
        u_snowAmount = self.curSnow,
        u_droughtAmount = self.curDrought,
        u_shadowTint = { self.curShadow[1], self.curShadow[2], self.curShadow[3] },
    })
end

function Ambience:adoptBirds()
    self.birdEids = {}
    self.birdRadii = {}
    self.birdAngles = {}
    self.birdSpeeds = {}
    if not self.world then return 0 end
    local uPool = self.world.pools.Unit
    local posPool = self.world.pools.Position
    local cx = floor(self.world.worldW * 0.5)
    local cy = floor(self.world.worldH * 0.5)
    local n = 0
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        local u = uPool.data[i]
        if self.world:alive(eid) and u.faction == 0 and (u.unit_type_id == CROW_TYPE_ID or u.unit_type_id == SEAGULL_TYPE_ID) then
            local p = posPool:get(eid)
            if p ~= nil and n < Ambience.MAX_BIRDS then
                n = n + 1
                local dx, dy = p.gx - cx, p.gy - cy
                self.birdEids[n] = eid
                self.birdRadii[n] = max(6, math.sqrt(dx * dx + dy * dy))
                self.birdAngles[n] = math.atan2(dy, dx)
                self.birdSpeeds[n] = 0.22 + ((n - 1) % 3) * 0.06
            else
                if self.spatial and self.spatial.unlinkEntity then
                    self.spatial:unlinkEntity(eid)
                end
                self.world:destroy(eid)
            end
        end
    end
    self.birdCenterGx = cx
    self.birdCenterGy = cy
    return n
end

function Ambience:updateBirds(dt)
    if not self.world or #self.birdEids == 0 then
        return
    end
    local delta = clamp(dt or 0, 0, 0.1)
    local ww, wh = self.world.worldW, self.world.worldH
    local posPool = self.world.pools.Position
    for i = 1, #self.birdEids do
        local eid = self.birdEids[i]
        if eid ~= 0 and self.world:alive(eid) then
            local pos = posPool:get(eid)
            if pos ~= nil then
                local oldGx, oldGy = pos.gx, pos.gy
                local ang = self.birdAngles[i] + self.birdSpeeds[i] * delta
                self.birdAngles[i] = ang
                local r = self.birdRadii[i]
                local fx = (self.birdCenterGx + cos(ang) * r) * FX_ONE
                local fy = (self.birdCenterGy + sin(ang) * r) * FX_ONE
                local gx = max(0, min(ww - 1, floor(fx / FX_ONE)))
                local gy = max(0, min(wh - 1, floor(fy / FX_ONE)))
                local movedTile = (gx ~= oldGx or gy ~= oldGy)
                pos.fx = max(0, min(ww * FX_ONE - 1, floor(fx)))
                pos.fy = max(0, min(wh * FX_ONE - 1, floor(fy)))
                pos.gx = gx
                pos.gy = gy
                if movedTile then
                    if self.spatial and self.spatial.linkEntity then
                        self.spatial:linkEntity(eid)
                    end
                    self.world:markChunkDirty(rshift(oldGx, CHUNK_SHIFT), rshift(oldGy, CHUNK_SHIFT))
                    self.world:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
                end
            end
        end
    end
end

function Ambience:update(dt, screenW, screenH, advanceBirds)
    local delta = clamp(dt or 0, 0, 0.1)
    self.time = self.time + delta
    if screenW and screenW > 0 then self._screenW = screenW end
    if screenH and screenH > 0 then self._screenH = screenH end

    local bp, sp, targetSnow, targetDrought, weather = self:_computeTargets()
    self.weatherKind = weather
    local t = clamp(delta * self.blendRate, 0.0, 1.0)
    self.curBiomeTint[1] = lerp(self.curBiomeTint[1], bp.tint[1], t)
    self.curBiomeTint[2] = lerp(self.curBiomeTint[2], bp.tint[2], t)
    self.curBiomeTint[3] = lerp(self.curBiomeTint[3], bp.tint[3], t)
    self.curSaturation = lerp(self.curSaturation, bp.saturation, t)
    self.curSeasonTint[1] = lerp(self.curSeasonTint[1], sp.tint[1], t)
    self.curSeasonTint[2] = lerp(self.curSeasonTint[2], sp.tint[2], t)
    self.curSeasonTint[3] = lerp(self.curSeasonTint[3], sp.tint[3], t)
    self.curSnow = lerp(self.curSnow, targetSnow, t)
    self.curDrought = lerp(self.curDrought, targetDrought, t)
    self.curShadow[1] = lerp(self.curShadow[1], sp.shadow[1], t)
    self.curShadow[2] = lerp(self.curShadow[2], sp.shadow[2], t)
    self.curShadow[3] = lerp(self.curShadow[3], sp.shadow[3], t)
    self:_pushUniforms()

    -- Advance fixed-pool weather particles in-place.
    if weather ~= "none" then
        local sw, sh = self._screenW, self._screenH
        for i = 1, Ambience.MAX_PARTICLES do
            local p = self.particles[i]
            if weather == "rain" then
                p.x = p.x - 140 * delta
                p.y = p.y + 420 * delta
            elseif weather == "snow" then
                p.x = p.x + sin(self.time * 1.4 + p.phase) * 28 * delta
                p.y = p.y + (55 + p.size * 10) * delta
            elseif weather == "leaves" then
                p.x = p.x + (38 + sin(self.time * 1.9 + p.phase) * 32) * delta
                p.y = p.y + (48 + p.size * 8) * delta
            end
            if p.y > sh + 12 then
                p.y = -10
                p.x = nextRng(self) % max(1, sw)
            end
            if p.x < -12 then
                p.x = sw + 8
            elseif p.x > sw + 12 then
                p.x = -8
            end
        end
    end

    if advanceBirds ~= false then
        self:updateBirds(delta)
    end
end

function Ambience:drawScreen(screenW, screenH)
    if self.weatherKind == "none" or not love or not love.graphics then
        return 0
    end
    local count = 0
    love.graphics.push("all")
    if self.weatherKind == "rain" then
        love.graphics.setColor(0.72, 0.82, 0.96, 0.30)
        for i = 1, Ambience.MAX_PARTICLES do
            local p = self.particles[i]
            if p.x >= -12 and p.x <= screenW + 12 and p.y >= -12 and p.y <= screenH + 12 then
                love.graphics.line(p.x, p.y, p.x - 6, p.y + 14)
                count = count + 1
            end
        end
    elseif self.weatherKind == "snow" then
        love.graphics.setColor(0.95, 0.97, 1.00, 0.72)
        for i = 1, Ambience.MAX_PARTICLES do
            local p = self.particles[i]
            if p.x >= -8 and p.x <= screenW + 8 and p.y >= -8 and p.y <= screenH + 8 then
                love.graphics.circle("fill", p.x, p.y, p.size * 0.65)
                count = count + 1
            end
        end
    elseif self.weatherKind == "leaves" then
        for i = 1, Ambience.MAX_PARTICLES do
            local p = self.particles[i]
            if p.x >= -8 and p.x <= screenW + 8 and p.y >= -8 and p.y <= screenH + 8 then
                if i % 2 == 0 then
                    love.graphics.setColor(0.84, 0.44, 0.14, 0.68)
                else
                    love.graphics.setColor(0.92, 0.68, 0.22, 0.65)
                end
                love.graphics.rectangle("fill", p.x, p.y, p.size + 2, p.size * 0.8)
                count = count + 1
            end
        end
    end
    love.graphics.pop()
    return count
end

function Ambience:getSnapshot()
    return {
        biome = self.biome,
        season = self.season,
        weatherShock = self.weatherShock,
        weatherKind = self.weatherKind,
        snowAmount = self.curSnow,
        droughtAmount = self.curDrought,
        birdCount = #self.birdEids,
        particlePoolSize = Ambience.MAX_PARTICLES,
    }
end

return Ambience
