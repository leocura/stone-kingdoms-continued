local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local manifest = require("assets.tiles.terrain_v2_manifest")
local TerrainRenderer = require("terrain.TerrainRenderer")
local TerrainBake = require("terrain.TerrainBake")

describe("Pass C9 Terrain Revamp", function()
    describe("Phase 0: debug harness and verification bookmarks", function()
        it("cycles u_debugMode across 0..5 and wraps cleanly", function()
            local tr = TerrainRenderer; tr:setDebugMode(0)
            assert.are.equal(0, tr:getDebugMode())
            for expected = 1, 5 do
                assert.are.equal(expected, tr:cycleDebugMode())
            end
            assert.are.equal(0, tr:cycleDebugMode())
            assert.are.equal(3, tr:setDebugMode(3))
            assert.are.equal(3, tr:getDebugMode())
        end)

        it("defines 4 deterministic verification bookmarks for map_fernhaven.bin", function()
            assert.are.equal(4, #TerrainRenderer.VERIFICATION_BOOKMARKS)
            for idx, bm in ipairs(TerrainRenderer.VERIFICATION_BOOKMARKS) do
                assert.are.equal(idx, bm.id)
                assert.is_string(bm.name)
                assert.is_number(bm.x)
                assert.is_number(bm.y)
                assert.is_number(bm.scale)
            end
        end)
    end)

    describe("Phase 1: packed material atlas, detail atlas, grounding and LUT assets", function()
        it("declares all 7 Pass C9 materials with 256x256 albedo and detail rects", function()
            assert.is_table(manifest.materials)
            local required = {
                "snow_wind_ripples",
                "slate_cliff_rock",
                "talus_scree_rubble",
                "basin_ice_floor",
                "temperate_turf_soil",
                "ore_iron_cluster",
                "stone_boulder_cluster",
            }
            for _, name in ipairs(required) do
                local m = manifest.materials[name]
                assert.is_table(m, "missing material " .. name)
                assert.are.equal(256, m.albedo.w)
                assert.are.equal(256, m.albedo.h)
                assert.are.equal(256, m.detail.w)
                assert.are.equal(256, m.detail.h)
            end
        end)

        it("verifies detail atlas, contact AO, macro cloud, and 4 seasonal LUT files exist", function()
            assert.is_not_nil(love.filesystem.getInfo(manifest.detailAtlasPath))
            assert.is_not_nil(love.filesystem.getInfo(manifest.contactAoPath))
            assert.is_not_nil(love.filesystem.getInfo(manifest.macroCloudPath))
            for _, season in ipairs({ "Winter", "Spring", "Summer", "Autumn" }) do
                assert.is_string(manifest.luts[season])
                assert.is_not_nil(love.filesystem.getInfo(manifest.luts[season]))
            end
        end)
    end)

    describe("Phase 2: TerrainBake spatial map channels and dirty-rect rebake", function()
        it("produces valid [0..1] channel bounds on a flat synthetic map", function()
            local bake = TerrainBake:new()
            local flatMap = {
                getHeightAt = function() return 10 end,
                isWaterAt = function() return false end,
            }
            assert.is_true(bake:bakeFull(flatMap, 32, 32))
            local r, g, b, a = bake:getPixel(16, 16)
            assert.are.equal(1.0, r)
            assert.is_true(math.abs(g - 0.5) < 0.001)
            assert.are.equal(1.0, b)
            assert.are.equal(0.0, a)
        end)

        it("casts horizon shadows, detects cliff-toe cavity AO, and computes shore SDF", function()
            local bake = TerrainBake:new()
            local steppedMap = {
                getHeightAt = function(_, x, y)
                    -- Tall plateau in the sunward upper-right quadrant (x >= 20, y <= 14)
                    if x >= 20 and y <= 14 then
                        return 40
                    end
                    return 4
                end,
                isWaterAt = function(_, x, y)
                    return x <= 6 and y >= 22
                end,
            }
            assert.is_true(bake:bakeFull(steppedMap, 32, 32))

            -- Channel bounds check across entire grid
            for y = 0, 31 do
                for x = 0, 31 do
                    local r, g, b, a = bake:getPixel(x, y)
                    assert.is_true(r >= 0 and r <= 1)
                    assert.is_true(g >= 0 and g <= 1)
                    assert.is_true(b >= 0 and b <= 1)
                    assert.is_true(a >= 0 and a <= 1)
                end
            end

            -- Tile just southwest of the tall plateau should receive horizon shadow (R < 0.9)
            local rShadow = bake:getPixel(20, 17)
            local rSunlit = bake:getPixel(24, 8)
            assert.is_true(rShadow < 0.9, "expected leeward tile to be shadowed, got " .. tostring(rShadow))
            assert.are.equal(1.0, rSunlit)

            -- Cliff crest has convex curvature (G > 0.5); cliff toe has concave cavity AO (G < 0.5)
            local _, gCrest = bake:getPixel(20, 14)
            local _, gToe = bake:getPixel(19, 15)
            assert.is_true(gCrest > 0.5, "expected convex crest G > 0.5, got " .. tostring(gCrest))
            assert.is_true(gToe < 0.5, "expected concave toe G < 0.5, got " .. tostring(gToe))

            -- Deep basin has B < 0.5, inland has B > 0.5
            local _, _, bWater = bake:getPixel(2, 28)
            local _, _, bShore = bake:getPixel(6, 22)
            local _, _, bInland = bake:getPixel(24, 8)
            assert.is_true(bWater < bShore)
            assert.is_true(bShore <= 0.5)
            assert.is_true(bInland > 0.5)

            -- Dirty-rect rebake API updates shadows when plateau is flattened
            local flattened = {
                getHeightAt = function() return 4 end,
                isWaterAt = steppedMap.isWaterAt,
            }
            assert.is_true(bake:updateRegion(flattened, 18, 10, 26, 18))
            local rAfter = bake:getPixel(20, 17)
            assert.is_true(rAfter > rShadow)
        end)
    end)

    describe("Phase 3: gameplay invariance and contour-smoothed cliff normals", function()
        it("preserves CLIFF_DROP_THRESHOLD = 8 and VISUAL_CLIFF_THRESHOLD = 24", function()
            assert.are.equal(8, TerrainRenderer.CLIFF_DROP_THRESHOLD)
            assert.are.equal(24, TerrainRenderer.VISUAL_CLIFF_THRESHOLD)
            assert.is_true(TerrainRenderer.isCliffDrop(8))
            assert.is_false(TerrainRenderer.isCliffDrop(7))
            assert.is_true(TerrainRenderer.isSheerCliff(24))
            assert.is_false(TerrainRenderer.isSheerCliff(23))
        end)

        it("computes unit-length contour-smoothed normals from 8-neighbor gradients", function()
            local origInside = _G.isGlobalCoordInsideMap
            local origLocal = _G.getLocalCoordinatesFromGlobal
            _G.isGlobalCoordInsideMap = function(gx, gy)
                return gx >= 0 and gy >= 0 and gx < 16 and gy < 16
            end
            _G.getLocalCoordinatesFromGlobal = function(gx, gy)
                return 0, 0, gx, gy
            end

            local hm = { [0] = { [0] = {} } }
            for x = 0, 15 do
                hm[0][0][x] = {}
                for y = 0, 15 do
                    hm[0][0][x][y] = (x >= 8) and 32 or 0
                end
            end
            local map = { heightmap = hm }
            local nx, ny = TerrainRenderer.computeSmoothedNormalXY(map, 8, 8)
            local len = math.sqrt(nx * nx + ny * ny)
            assert.is_true(math.abs(len - 1.0) < 0.001)

            _G.isGlobalCoordInsideMap = origInside
            _G.getLocalCoordinatesFromGlobal = origLocal
        end)
    end)

    describe("Phases 4-6: shader contract presence", function()
        it("verifies terrain, sprite_grounding, main, and post_grade shaders define Pass C9 contracts", function()
            local terrainSrc = love.filesystem.read("shaders/terrain.glsl")
            assert.is_truthy(terrainSrc:find("float heightLerp", 1, true))
            assert.is_truthy(terrainSrc:find("u_debugMode", 1, true))
            assert.is_truthy(terrainSrc:find("u_bakeTex", 1, true))
            assert.is_truthy(terrainSrc:find("u_detailAtlas", 1, true))
            assert.is_truthy(terrainSrc:find("u_cloudTex", 1, true))

            local postSrc = love.filesystem.read("shaders/post_grade.glsl")
            assert.is_truthy(postSrc:find("acesFilmic", 1, true))
            assert.is_truthy(postSrc:find("sampleStripLUT", 1, true))

            local groundSrc = love.filesystem.read("shaders/sprite_grounding.glsl")
            assert.is_truthy(groundSrc:find("u_sunSkew", 1, true))

            local mainSrc = love.filesystem.read("shaders/main.glsl")
            assert.is_truthy(mainSrc:find("u_groundFootTint", 1, true))
            assert.is_truthy(mainSrc:find("u_cloudTex", 1, true))
            assert.is_truthy(mainSrc:find("u_chunkOrigin", 1, true))
            assert.is_truthy(groundSrc:find("v_skipShadow", 1, true))
            assert.is_truthy(terrainSrc:find("sampleCutoutDetailCell", 1, true))
            assert.is_table(TerrainBake.SUN_SCREEN_DIR)
            assert.is_table(TerrainBake.SPRITE_SHADOW_SKEW)
        end)
    end)

    describe("Pass C9.2: unrendered object safety", function()
        it("does not call setVertex when vertId is nil during shadeFromTerrain", function()
            local Object = require("objects.Object")
            local origState = _G.state
            local setVertexCalled = false
            local fakeMesh = {
                setVertex = function(_, vertId)
                    setVertexCalled = true
                    if type(vertId) ~= "number" then
                        error("bad argument #1 to 'setVertex' (number expected, got nil)")
                    end
                end
            }
            _G.state = {
                objectMesh = { [0] = { [0] = fakeMesh } },
                map = {
                    heightmap = { [0] = { [0] = { [0] = { [0] = 0 } } } },
                    shadowmap = { [0] = { [0] = { [0] = { [0] = 0 } } } },
                },
            }
            local obj = Object:allocate()
            obj.cx, obj.cy, obj.i, obj.o = 0, 0, 0, 0
            obj.x, obj.y = 0, 0
            obj.tile = { getViewport = function() return 0, 0, 16, 16 end }
            obj.vertId = nil

            local ok, err = pcall(function()
                obj:shadeFromTerrain()
            end)
            _G.state = origState
            assert.is_true(ok, tostring(err))
            assert.is_false(setVertexCalled)
        end)
    end)
end)
