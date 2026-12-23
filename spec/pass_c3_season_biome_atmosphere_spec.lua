local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local AmbienceController = require("objects.Controllers.AmbienceController")
local TimeController = require("objects.Controllers.TimeController")
local DualGridRenderer = require("terrain.DualGridRenderer")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local Events = require("objects.Enums.Events")

local function readFile(path)
    local f = assert(io.open(path, "r"), "Could not open " .. path)
    local content = f:read("*a")
    f:close()
    return content
end

local function approx(a, bVal, eps)
    return math.abs(a - bVal) <= (eps or 1e-4)
end

describe("Pass C3: Season & Biome Atmosphere Integration", function()
    describe("BiomeRegistry palettes via AmbienceController:setBiome", function()
        it("applies exact biome tints and saturation for all 4 BiomeRegistry biomes", function()
            _G.DualGridRenderer = DualGridRenderer
            local cases = {
                { id = "grasslands", tint = { 1.00, 1.00, 0.98 }, sat = 1.00 },
                { id = "river_valley", tint = { 0.95, 1.05, 0.96 }, sat = 1.08 },
                { id = "highlands", tint = { 0.94, 0.96, 1.04 }, sat = 0.88 },
                { id = "marshland", tint = { 0.90, 0.98, 0.96 }, sat = 0.84 },
            }
            for _, c in ipairs(cases) do
                assert.is_true(AmbienceController:setBiome(c.id, true))
                local u = DualGridRenderer:getUniforms()
                assert.is_true(approx(u.u_biomeTint[1], c.tint[1]))
                assert.is_true(approx(u.u_biomeTint[2], c.tint[2]))
                assert.is_true(approx(u.u_biomeTint[3], c.tint[3]))
                assert.is_true(approx(u.u_saturation, c.sat))
            end
        end)

        it("supports AmbienceController:setBiome(AgronomySystem.getActiveBiome())", function()
            AgronomySystem.reset("marshland")
            assert.is_true(AmbienceController:setBiome(AgronomySystem.getActiveBiome(), true))
            assert.are.equal("fog", AmbienceController:getWeather())
            AgronomySystem.reset("grasslands")
        end)
    end)

    describe("TimeController event bus -> AmbienceController -> TerrainRenderer", function()
        it("emits season_changed when month crosses season boundary and smoothly updates uniforms", function()
            _G.DualGridRenderer = DualGridRenderer
            AmbienceController:clear()
            AmbienceController:subscribe()
            AmbienceController:setBiome("grasslands", true)
            AmbienceController:setSeason("Autumn", "none", true)

            local receivedSeason = nil
            local handle = _G.bus.on(Events.OnSeasonChanged, function(seasonId)
                receivedSeason = seasonId
            end)

            -- Month 11 (Autumn) -> Month 12 (Winter)
            TimeController:initialize()
            TimeController:setMonth(11)
            TimeController:setCurrentMonth(11)
            TimeController.timer = TimeController.class.TIME_INTERVAL
            _G.dt = 0.1
            TimeController:update()

            _G.bus.off(Events.OnSeasonChanged, handle)
            assert.are.equal("Winter", receivedSeason)
            assert.are.equal("snow", AmbienceController:getWeather())

            -- Smoothly interpolate toward Winter snow-cap target
            for _ = 1, 10 do
                AmbienceController:update(0.5)
            end
            local u = DualGridRenderer:getUniforms()
            assert.is_true(u.u_snowAmount > 0.75)
            assert.is_true(u.u_seasonTint[3] > 1.02)
        end)

        it("emits weather_shock on summer_drought and updates u_droughtAmount", function()
            _G.DualGridRenderer = DualGridRenderer
            AmbienceController:clear()
            AmbienceController:subscribe()
            AmbienceController:setBiome("grasslands", true)
            AmbienceController:setSeason("Summer", "none", true)

            local receivedShock = nil
            local handle = _G.bus.on(Events.OnWeatherShock, function(shockId)
                receivedShock = shockId
            end)

            TimeController:initialize()
            TimeController:setMonth(7) -- Summer
            local ok = TimeController:setSeasonalShock("summer_drought")
            _G.bus.off(Events.OnWeatherShock, handle)

            assert.is_true(ok)
            assert.are.equal("summer_drought", receivedShock)

            for _ = 1, 10 do
                AmbienceController:update(0.5)
            end
            local u = DualGridRenderer:getUniforms()
            assert.is_true(u.u_droughtAmount > 0.65)
            TimeController:clearSeasonalShock()
        end)
    end)

    describe("shaders/terrain.glsl atmosphere uniforms", function()
        it("declares biome, season, snow-cap (flat-top only), drought, and shadow uniforms", function()
            local src = readFile("shaders/terrain.glsl")
            assert.is_truthy(src:find("uniform vec3 u_biomeTint;", 1))
            assert.is_truthy(src:find("uniform float u_saturation;", 1))
            assert.is_truthy(src:find("uniform vec3 u_seasonTint;", 1))
            assert.is_truthy(src:find("uniform float u_snowAmount;", 1))
            assert.is_truthy(src:find("uniform float u_droughtAmount;", 1))
            assert.is_truthy(src:find("uniform vec3 u_shadowTint;", 1))
            assert.is_truthy(src:find("fbmNoise", 1))
            assert.is_truthy(src:find("steepness", 1))
        end)
    end)
end)
