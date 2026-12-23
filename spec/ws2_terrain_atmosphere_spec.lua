local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local AmbienceController = require("objects.Controllers.AmbienceController")
local DualGridRenderer = require("terrain.DualGridRenderer")
local TerrainConfig = require("terrain.TerrainConfig")
local TerrainGrounding = require("terrain.TerrainGrounding")
local TerrainPipeline = require("terrain.TerrainPipeline")

describe("WS-2: Single DualGrid terrain pipeline, atmosphere uniforms & depth grounding", function()
    it("pushes seasonal and biome atmosphere uniforms to DualGridRenderer with dirty-gating (V-01, V-11)", function()
        local amb = AmbienceController.class:new()
        local dgr = DualGridRenderer.class:new()
        local prevDgr = _G.DualGridRenderer
        _G.DualGridRenderer = dgr

        amb:setBiome("highlands", true)
        amb:setSeason("Winter", "none", true)
        local u = dgr:getUniforms()
        assert.is_true(u.u_snowAmount > 0.5)
        assert.is_table(u.u_biomeTint)
        assert.is_table(u.u_seasonTint)
        assert.is_table(u.u_shadowTint)

        local countAfterPush = amb._atmospherePushCount or 0
        -- Calling push again with unchanged values must dirty-gate (no redundant push)
        local pushedAgain = amb:pushToTerrainRenderer(false)
        assert.is_false(pushedAgain)
        assert.are.equal(countAfterPush, amb._atmospherePushCount or 0)

        -- Drought shock updates u_droughtAmount
        amb:setSeason("Summer", "summer_drought", true)
        local u2 = dgr:getUniforms()
        assert.is_true(u2.u_droughtAmount > 0.5)
        assert.are.equal(0.0, u2.u_snowAmount)
        assert.is_true((amb._atmospherePushCount or 0) > countAfterPush)

        _G.DualGridRenderer = prevDgr
    end)

    it("persists season and activeShock across AmbienceController serialize/deserialize (V-10)", function()
        local amb = AmbienceController.class:new()
        amb:setBiome("marshland", true)
        amb:setSeason("Winter", "harsh_winter", true)
        local saved = amb:serialize()
        assert.are.equal("Winter", saved.season)
        assert.are.equal("harsh_winter", saved.activeShock)
        assert.are.equal("marshland", saved.biome)

        local restored = AmbienceController.class:new()
        restored:deserialize(saved)
        assert.are.equal("Winter", restored.season)
        assert.are.equal("harsh_winter", restored.activeShock)
        assert.are.equal("marshland", restored.biome)
        assert.is_true(restored:getSnowAmount() > 0.5)
    end)

    it("keeps computeInstanceZ un-biased so main.glsl and sprite_grounding.glsl apply single depth bias (V-04)", function()
        local fakeMap = { mapWidthInTiles = 64, mapHeightInTiles = 64 }
        local zGround = TerrainGrounding.computeIsoDepthKey(fakeMap, 20.0, 20.0, 1.0, false)
        local instZ = TerrainGrounding.computeInstanceZ(fakeMap, 20.0, 20.0, 1.0)
        -- 1.0 - instZ must equal exact un-biased ground depth
        assert.is_true(math.abs((1.0 - instZ) - zGround) < 1e-6)
        -- Simulated shader depths:
        local billboardZ = (1.0 - instZ) - TerrainConfig.BILLBOARD_DEPTH_BIAS
        local shadowZ = (1.0 - instZ) + TerrainConfig.SHADOW_DEPTH_BIAS
        assert.is_true(billboardZ < zGround, "Billboard must sit slightly closer than ground")
        assert.is_true(shadowZ > zGround, "Shadow must sit slightly behind ground (no negative net bias)")
        assert.is_true(billboardZ < shadowZ)
    end)

    it("has zero deprecated _G.TerrainRenderer references in states/game.lua and AmbienceController.lua", function()
        local gameSrc = assert(io.open("states/game.lua", "r")):read("*a")
        local ambSrc = assert(io.open("objects/Controllers/AmbienceController.lua", "r")):read("*a")
        assert.is_nil(gameSrc:find("_G%.TerrainRenderer"))
        assert.is_nil(ambSrc:find("_G%.TerrainRenderer"))
    end)

    it("declares atmosphere uniforms in dual_grid_terrain.glsl and uses abs(imgscale) + 8/255 discard in sprite shaders (V-01, V-06, V-11)", function()
        local dgSrc = assert(io.open("shaders/dual_grid_terrain.glsl", "r")):read("*a")
        assert.is_truthy(dgSrc:find("uniform vec3 u_biomeTint;"))
        assert.is_truthy(dgSrc:find("uniform float u_saturation;"))
        assert.is_truthy(dgSrc:find("uniform vec3 u_seasonTint;"))
        assert.is_truthy(dgSrc:find("uniform float u_snowAmount;"))
        assert.is_truthy(dgSrc:find("uniform float u_droughtAmount;"))
        assert.is_truthy(dgSrc:find("uniform vec3 u_shadowTint;"))

        local mainSrc = assert(io.open("shaders/main.glsl", "r")):read("*a")
        assert.is_truthy(mainSrc:find("abs%(imgscale%.x%)"))
        assert.is_truthy(mainSrc:find("abs%(imgscale%.y%)"))

        local sgSrc = assert(io.open("shaders/sprite_grounding.glsl", "r")):read("*a")
        assert.is_truthy(sgSrc:find("abs%(imgscale%)"))
        assert.is_truthy(sgSrc:find("8%.0 / 255%.0"))
    end)

    it("reads atmosphere uniforms in TerrainPipeline directly from AmbienceController", function()
        local amb = AmbienceController.class:new()
        amb:setSeason("Winter", "none", true)
        local prevAmb = _G.AmbienceController
        _G.AmbienceController = amb

        local atmo = TerrainPipeline:getAtmosphereUniforms()
        assert.is_true(atmo.snowAmount > 0.5)
        assert.is_table(atmo.shadowTint)

        _G.AmbienceController = prevAmb
    end)
end)
