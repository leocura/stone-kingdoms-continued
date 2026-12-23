local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local Config = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")
local TerrainBrush = require("terrain.TerrainBrush")
local TerrainGrounding = require("terrain.TerrainGrounding")
local ShadowLightmap = require("terrain.ShadowLightmap")
local DualGridMesh = require("terrain.DualGridMesh")
local DualGridRenderer = require("terrain.DualGridRenderer")

describe("Dual-Grid Phase 6: Sprite Grounding, Depth Sorting & Unified SDF Lighting", function()
    describe("Optimized sample_height_and_grad & sample_height throughput and parity", function()
        it("matches sample_height and sample_height_and_grad across all cell topologies", function()
            local grid = TerrainGrid:new(24, 24)
            TerrainBrush.paintPlateau(grid, 10, 10, 4, 2.0, 0)
            TerrainBrush.paintRampLine(grid, 13, 10, 19, 10, 1.5, 2.0, 0.0, 255)
            -- Architectural corner
            grid:setBiomeId(3, 3, Config.BIOME_ID.courtyard)
            grid:setElevation(3, 3, 1.5)
            -- 3-tier cell
            grid:setElevation(18, 18, 1.0)
            grid:setElevation(19, 18, 2.0)
            grid:setElevation(18, 19, 3.0)
            grid:setElevation(19, 19, 0.0)
            -- Saddle cell
            grid:setElevation(4, 18, 1.0)
            grid:setElevation(5, 19, 1.0)

            local probes = {
                { 1.5, 1.5 },   -- flat
                { 10.5, 10.5 }, -- flat plateau top
                { 6.25, 10.5 }, -- sheer cliff 2-tier
                { 15.5, 10.5 }, -- smooth ramp 2-tier
                { 3.75, 3.75 }, -- architectural 2-tier
                { 18.75, 18.75 }, -- 3-tier
                { 4.9, 18.9 },  -- saddle
                { 0.0, 0.0 },   -- boundary clamp
                { 24.0, 24.0 }, -- boundary clamp
            }
            for _, p in ipairs(probes) do
                local hFast = grid:sample_height(p[1], p[2])
                local hFull, dx, dy, gm = grid:sample_height_and_grad(p[1], p[2])
                assert.is_true(
                    math.abs(hFast - hFull) < 1e-6,
                    string.format("Height mismatch at (%.2f,%.2f): fast=%.6f full=%.6f", p[1], p[2], hFast, hFull)
                )
                assert.is_true(math.abs(gm - math.sqrt(dx * dx + dy * dy)) < 1e-6)
            end
        end)

        it("runs 10,000 unit height-and-grad queries quickly with minimal GC allocation", function()
            local grid = TerrainGrid:new(64, 64)
            TerrainBrush.paintPlateau(grid, 24, 24, 8, 2.0, 0)
            TerrainBrush.paintRampLine(grid, 31, 24, 40, 24, 2.0, 2.0, 0.0, 255)

            collectgarbage("collect")
            local memBefore = collectgarbage("count")
            local t0 = os.clock()
            local acc = 0.0
            for i = 0, 9999 do
                local wx = 10.0 + (i % 40) * 0.85
                local wy = 10.0 + ((i * 7) % 40) * 0.85
                local h, _, _, g = grid:sample_height_and_grad(wx, wy)
                acc = acc + h + g
            end
            local elapsedMs = (os.clock() - t0) * 1000.0
            local memDeltaKb = collectgarbage("count") - memBefore

            assert.is_true(acc >= 0.0)
            assert.is_true(
                elapsedMs < 250.0,
                string.format("10k sample_height_and_grad took %.2f ms (too slow)", elapsedMs)
            )
            assert.is_true(
                memDeltaKb < 64.0,
                string.format("Expected zero-allocation hot path, got %.2f KB delta", memDeltaKb)
            )
        end)
    end)

    describe("SDF depth-based water math & animated foam contours", function()
        it("transitions monotonically from turquoise shoreline to deep trough with animated foam", function()
            local r0, g0, b0, f0 = TerrainGrounding.computeWaterColorAndFoam(8.0, 8.0, 0.01, 0.0)
            local rMid, gMid, bMid, fMid = TerrainGrounding.computeWaterColorAndFoam(8.0, 8.0, 0.45, 0.0)
            local rDeep, gDeep, bDeep, fDeep = TerrainGrounding.computeWaterColorAndFoam(8.0, 8.0, 4.0, 0.0)

            -- Contact foam dominates shoreline, disappears in deep trough
            assert.is_true(f0 > 0.6)
            assert.is_true(fDeep < 0.001)
            assert.is_true(f0 > fMid)

            -- Shallow turquoise is noticeably brighter/greener than deep trough
            local lumaShallow = r0 * 0.299 + g0 * 0.587 + b0 * 0.114
            local lumaMid = rMid * 0.299 + gMid * 0.587 + bMid * 0.114
            local lumaDeep = rDeep * 0.299 + gDeep * 0.587 + bDeep * 0.114
            assert.is_true(lumaShallow > lumaMid and lumaMid > lumaDeep)
            assert.is_true(gMid > gDeep and bMid > bDeep)

            -- Foam contours animate with u_time near shoreline
            local fMin, fMax = math.huge, -math.huge
            for step = 0, 8 do
                local _, _, _, fSample = TerrainGrounding.computeWaterColorAndFoam(8.0, 8.0, 0.14, step * 0.35)
                if fSample < fMin then fMin = fSample end
                if fSample > fMax then fMax = fSample end
            end
            assert.is_true((fMax - fMin) > 0.10, string.format("Expected animated foam range, got %.3f", fMax - fMin))
        end)
    end)

    describe("Sprite screen-Y anchoring & smooth SDF ramp traversal", function()
        it("anchors entities smoothly along SDF ramps with exact legacy pixel parity", function()
            local grid = TerrainGrid:new(32, 32)
            TerrainBrush.paintPlateau(grid, 10, 14, 4, 2.0, 0)
            TerrainBrush.paintRampLine(grid, 13, 14, 21, 14, 2.0, 2.0, 0.0, 255)
            local fakeMap = {
                mapWidthInTiles = 32,
                mapHeightInTiles = 32,
                terrainGrid = grid,
                terrainGridSynced = true,
            }

            -- Exact formula: screen_y_anchored = base_screen_y - H(wx, wy) * CLIFF_HEIGHT_PX
            local hTop = grid:sample_height(10.5, 14.5)
            local _, baseY = DualGridMesh.gridToScreen(10.5, 14.5)
            local anchoredY = TerrainGrounding.anchorScreenY(baseY, fakeMap, 10.5, 14.5, 1.0)
            assert.is_true(math.abs(anchoredY - (baseY - hTop * Config.CLIFF_HEIGHT_PX)) < 1e-6)
            assert.is_true(math.abs(hTop - 2.0) < 1e-4)

            -- Continuous monotonic ramp traversal (zero abrupt snapping)
            local prevH = nil
            local maxStep = 0.0
            for i = 0, 16 do
                local wx = 13.5 + i * 0.5
                local h = TerrainGrounding.sampleElevation(fakeMap, wx, 14.5)
                if prevH ~= nil then
                    assert.is_true(h <= prevH + 1e-4)
                    local step = math.abs(prevH - h)
                    if step > maxStep then maxStep = step end
                end
                prevH = h
            end
            assert.is_true(maxStep < 0.45, string.format("Unexpected ramp snap step=%.4f", maxStep))

            -- Legacy fallback parity: legacy_h * 2 == (legacy_h / 8) * 16
            local legacyMap = {
                heightmap = { [0] = { [0] = { [4] = { [5] = 16 } } } },
                terrainGridSynced = false,
            }
            assert.are.equal(32.0, TerrainGrounding.sampleElevationOffsetPx(legacyMap, 4.5, 5.5))
        end)
    end)

    describe("Hardware depth buffering (lequal) & unified z_iso ordering", function()
        it("orders closer isometric tiles smaller than farther ones and biases vertical billboards forward", function()
            assert.are.equal("lequal", Config.DEPTH_MODE)
            local fakeMap = { mapWidthInTiles = 64, mapHeightInTiles = 64 }

            local zBack = Config.computeIsoDepthKey(8, 8, 0.0, 64, 64, 0.0)
            local zFront = Config.computeIsoDepthKey(20, 20, 0.0, 64, 64, 0.0)
            assert.is_true(zFront < zBack, "Front tile must have smaller z_iso under lequal")

            -- Elevated plateau at same (x, y) renders slightly closer than lower ground
            local zLow = Config.computeIsoDepthKey(12, 12, 0.0, 64, 64, 0.0)
            local zHigh = Config.computeIsoDepthKey(12, 12, 2.0, 64, 64, 0.0)
            assert.is_true(zHigh < zLow)

            -- Vertical billboard receives negative bias so it never z-fights with terrain at its feet
            local zGround = TerrainGrounding.computeIsoDepthKey(fakeMap, 16.5, 16.5, 1.0, false)
            local zSprite = TerrainGrounding.computeIsoDepthKey(fakeMap, 16.5, 16.5, 1.0, true)
            assert.is_true(zSprite < zGround)
            assert.is_true(math.abs((zGround - zSprite) - Config.BILLBOARD_DEPTH_BIAS) < 1e-6)

            -- Taller/closer cliff cleanly occludes unit standing behind it
            local zCliffFront = TerrainGrounding.computeIsoDepthKey(fakeMap, 18.0, 18.0, 2.0, false)
            assert.is_true(zCliffFront < zSprite)

            -- InstancePosition.z round-trips through shaders/main.glsl (1.0 - InstancePosition.z)
            local instZ = TerrainGrounding.computeInstanceZ(fakeMap, 16.5, 16.5, 1.0, false)
            assert.is_true(math.abs((1.0 - instZ) - zGround) < 1e-6)
        end)
    end)

    describe("1-pass heightmap shadow raymarch & sprite grounding lightmap", function()
        it("casts plateau shadows away from SUN_DIR and bounds steps to 16..24", function()
            local grid = TerrainGrid:new(48, 48)
            TerrainBrush.paintPlateau(grid, 16, 16, 6, 4.0, 0)
            local lm = ShadowLightmap:new(48, 48)

            -- Step clamp invariant (16..24)
            assert.are.equal(16, lm:setSteps(4))
            assert.are.equal(24, lm:setSteps(64))
            assert.are.equal(20, lm:setSteps(20))

            -- Sun comes from (-0.55, -0.45, +0.70), so plateau casts shadow toward (+X, +Y)
            local sunX, sunY = Config.getSunDirection()
            assert.is_true(sunX < 0 and sunY < 0)
            local lightOnTop = lm:computeCpuShadow(grid, 16.5, 16.5)
            local lightSunward = lm:computeCpuShadow(grid, 7.5, 7.5)
            local lightInShadow = lm:computeCpuShadow(grid, 22.0, 20.8)
            local lightFar = lm:computeCpuShadow(grid, 42.0, 42.0)

            assert.are.equal(1.0, lightOnTop)
            assert.are.equal(1.0, lightSunward)
            assert.are.equal(1.0, lightFar)
            assert.is_true(
                lightInShadow < 0.85 and lightInShadow >= Config.SHADOW_MIN_LIGHT,
                string.format(
                    "Expected plateau shadow in [%.2f, 0.85), got %.3f",
                    Config.SHADOW_MIN_LIGHT, lightInShadow
                )
            )

            -- Elevation version bumps strictly on elevation/slope edits so lightmap avoids redundant rebakes
            local v0 = grid:getElevationVersion()
            grid:setElevation(2, 2, 0.5)
            local v1 = grid:getElevationVersion()
            assert.is_true(v1 > v0)
            grid:setElevation(2, 2, 0.5) -- no-op write
            assert.are.equal(v1, grid:getElevationVersion())

            -- TerrainGrounding foot-light sampling delegates cleanly to ShadowLightmap
            local fakeMap = {
                mapWidthInTiles = 48,
                mapHeightInTiles = 48,
                terrainGrid = grid,
                terrainGridSynced = true,
            }
            assert.are.equal(lightInShadow, TerrainGrounding.sampleFootLight(fakeMap, 22.0, 20.8, lm))
        end)

        it("declares Phase 6 water, depth, and shadow lightmap contracts across all shaders", function()
            local terrainSrc = love.filesystem.read("shaders/dual_grid_terrain.glsl")
            assert.is_truthy(terrainSrc:find("uniform int u_enableWater", 1, true))
            assert.is_truthy(terrainSrc:find("uniform float u_waterHeight", 1, true))
            assert.is_truthy(terrainSrc:find("uniform float u_time", 1, true))
            assert.is_truthy(terrainSrc:find("vec3 shadeDepthWater(", 1, true))
            assert.is_truthy(terrainSrc:find("float computeIsoDepth(", 1, true))
            assert.is_truthy(terrainSrc:find("gl_FragDepth = computeIsoDepth", 1, true))
            assert.is_truthy(terrainSrc:find("uniform Image u_shadowLightmap", 1, true))

            local shadowSrc = love.filesystem.read("shaders/shadow_raymarch.glsl")
            assert.is_not_nil(shadowSrc)
            assert.is_truthy(shadowSrc:find("uniform int u_shadowSteps", 1, true))
            assert.is_truthy(shadowSrc:find("sampleHeightBilinear(", 1, true))

            local groundSrc = love.filesystem.read("shaders/sprite_grounding.glsl")
            assert.is_truthy(groundSrc:find("uniform Image u_shadowLightmap", 1, true))
            assert.is_truthy(groundSrc:find("u_shadowDepthBias", 1, true))
            assert.is_truthy(groundSrc:find("v_footWorldGrid", 1, true))

            local mainSrc = love.filesystem.read("shaders/main.glsl")
            assert.is_truthy(mainSrc:find("uniform Image u_shadowLightmap", 1, true))
            assert.is_truthy(mainSrc:find("u_billboardDepthBias", 1, true))
            assert.is_truthy(mainSrc:find("v_footWorldGrid", 1, true))

            -- DualGridRenderer Phase 6 toggles
            assert.is_true(DualGridRenderer.enableWater)
            assert.is_false(DualGridRenderer:setWaterEnabled(false))
            assert.is_true(DualGridRenderer:setWaterEnabled(true))
            assert.is_false(DualGridRenderer:setDepthWriteEnabled(false))
            assert.is_true(DualGridRenderer:setDepthWriteEnabled(true))
            assert.is_false(DualGridRenderer:setShadowLightmapEnabled(false))
            assert.is_true(DualGridRenderer:setShadowLightmapEnabled(true))
        end)
    end)
end)
