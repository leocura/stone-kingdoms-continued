-- Phase 2 Dual-Grid SDF terrain bound directly to SK_TerrainChunk (32x32) FFI ECS entities.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local World = require("src.ecs.world")
local Config = require("src.terrain.TerrainConfig")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local ControlMap = require("src.terrain.ControlMap")
local DualGridMesh = require("src.terrain.DualGridMesh")
local DualGridRenderer = require("src.terrain.DualGridRenderer")
local ShadowLightmap = require("src.terrain.ShadowLightmap")
local TerrainGrounding = require("src.terrain.TerrainGrounding")
local TerrainBrush = require("src.terrain.TerrainBrush")
local TerrainDebugOverlay = require("src.terrain.TerrainDebugOverlay")

describe("Phase 2: TerrainChunkView ECS Binding", function()
    it("stores authoritative terrain strictly in SK_TerrainChunk ECS entities with zero duplicate grids", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        assert.are.equal(4, world:getPool("TerrainChunk"):size())
        assert.is_nil(view.elevation_grid)
        assert.is_nil(view.biome_grid)
        assert.is_nil(view.slope_radius_grid)
        assert.is_nil(view.tile_flags_grid)

        -- Writing through view updates the exact underlying FFI SK_TerrainChunk struct
        assert.is_true(view:setElevation(35, 34, 2.5))
        assert.is_true(view:setBiomeId(35, 34, Config.BIOME_ID.cobble))
        assert.is_true(view:setSlopeRadius(35, 34, 128))
        assert.is_true(view:setMoisture(35, 34, 200))

        local chunk = view:getChunkComponent(1, 1)
        assert.is_not_nil(chunk)
        local lidx = 2 * 32 + 3 -- ly = 2, lx = 3
        assert.are.equal(Config.floatToFixed(2.5), chunk.elev[lidx])
        assert.are.equal(Config.BIOME_ID.cobble, chunk.biome[lidx])
        assert.are.equal(128, chunk.slope[lidx])
        assert.are.equal(200, chunk.moisture[lidx])
        assert.are.equal(Config.TILE_FLAG_ARCHITECTURAL, chunk.flags[lidx])
    end)

    it("supports full 1024x1024 (32x32 chunk) canonical world sizing", function()
        local world = World.new({ chunksW = 32, chunksH = 32 })
        local view = TerrainChunkView.new(world)
        assert.are.equal(1024, view.mapW)
        assert.are.equal(1024, view.mapH)
        assert.are.equal(1024, world:getPool("TerrainChunk"):size())
        view:setElevation(1023, 1023, 3.0)
        assert.is_near(3.0, view:getElevation(1023, 1023), 1e-3)
        assert.is_true(world:memoryBytes() < 32 * 1024 * 1024)
    end)

    it("classifies flat, ramp, sheer cliff, and water cells deterministically via SDF gradients", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        TerrainBrush.paintPlateau(view, 20, 20, 5, 1.0, 0)
        assert.is_true(view:hasFootprintBit(20, 20, Config.BIT_FLAT_GROUND))
        -- Sheer rim produces cliff wall
        local foundCliff = false
        for gx = 14, 26 do
            if view:hasFootprintBit(gx, 20, Config.BIT_CLIFF_WALL) then
                foundCliff = true
                break
            end
        end
        assert.is_true(foundCliff)

        -- Ramp line softens rim
        TerrainBrush.paintRampLine(view, 20, 20, 28, 20, 2.0, 1.0, 0.0, 255)
        assert.is_true(view:hasFootprintBit(24, 20, Config.BIT_WALKABLE_SLOPE) or view:hasFootprintBit(24, 20, Config.BIT_FLAT_GROUND))

        -- Water biome overrides to BIT_WATER
        view:setBiomeId(5, 5, Config.BIOME_ID.water)
        view:recomputeCell(5, 5)
        assert.is_true(view:hasFootprintBit(5, 5, Config.BIT_WATER))
        assert.is_false(view:isWalkableCell(5, 5))
    end)

    it("syncs ControlMap, DualGridMesh, ShadowLightmap, TerrainGrounding, and DebugOverlay cleanly", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        TerrainBrush.paintPlateau(view, 32, 32, 4, 2.0, 0)

        local cm = ControlMap.new(view.mapW, view.mapH, { headless = true })
        local uploaded = cm:uploadFull(view, false)
        assert.are.equal(4, uploaded)
        local r, g, bVal, _ = cm:getTexelNormalized(32, 32)
        assert.is_near(Config.BIOME_ID.grass / 255.0, r, 1e-3)
        assert.is_near(Config.normalizeElevation(2.0), g, 1e-3)
        assert.is_near(0.0, bVal, 1e-3)

        local mesh = DualGridMesh.new(view.mapW, view.mapH, { headless = true })
        assert.are.equal(4, mesh:getChunkCount())
        mesh:rebuildDirtyFromView(view, 0, 0)
        local loH, hiH = mesh:getChunkElevationBounds(1, 1)
        assert.is_near(0.0, loH, 1e-3)
        assert.is_near(2.0, hiH, 1e-3)

        local dgr = DualGridRenderer.new({ headless = true })
        assert.are.equal("lequal", dgr:getDepthMode())
        assert.are.equal(1.0, dgr:getDepthClearValue())
        assert.is_true(dgr:ensureResources(view, 0, 0))
        dgr:setDebugView(3)
        assert.are.equal(3, dgr.debugView)
        dgr:clear()

        local lm = ShadowLightmap.new(view.mapW, view.mapH, { headless = true })
        -- Sun comes from (-0.55, -0.45, +0.70); tile immediately SE (+x, +y) of the 2.0-high plateau rim is shadowed
        local sunlit = lm:computeCpuShadow(view, 32, 32)
        local shadowed = lm:computeCpuShadow(view, 36.2, 35.4)
        assert.is_near(1.0, sunlit, 1e-3)
        assert.is_true(shadowed < sunlit)

        -- Grounding & depth key contract
        local elevPx = TerrainGrounding.sampleElevationOffsetPx(view, 32.5, 32.5)
        assert.is_near(2.0 * Config.CLIFF_HEIGHT_PX, elevPx, 1e-2)
        local zFront = TerrainGrounding.computeIsoDepthKey(view, 50, 50, 0, false)
        local zBack = TerrainGrounding.computeIsoDepthKey(view, 10, 10, 0, false)
        assert.is_true(zFront < zBack)

        -- Water color & foam parity
        local _, _, _, foamShallow = TerrainGrounding.computeWaterColorAndFoam(1, 1, 0.02, 0.0)
        local _, _, _, foamDeep = TerrainGrounding.computeWaterColorAndFoam(1, 1, 3.0, 0.0)
        assert.is_true(foamShallow > foamDeep)

        -- Debug overlay color lookup
        local _, name = TerrainDebugOverlay.getColorForFlags(Config.BIT_WATER)
        assert.are.equal("water", name)
        local overlay = TerrainDebugOverlay.new({ headless = true })
        assert.is_true(overlay:toggle())
        assert.is_true(overlay:isActive())
    end)

    it("isolates dirty-chunk spillover strictly to 1-tile chunk seams", function()
        local world = World.new({ chunksW = 3, chunksH = 3 })
        local view = TerrainChunkView.new(world)
        view:clearAllDirty()

        -- Interior tile of center chunk (1, 1) dirties only (1, 1)
        view:setElevation(48, 48, 1.0)
        local d1 = view:getDirtyChunks()
        assert.are.equal(1, #d1)
        assert.are.equal(1, d1[1].cx)
        assert.are.equal(1, d1[1].cy)

        -- Seam corner tile (32, 32) spills to neighbors (0,0), (1,0), (0,1), (1,1)
        view:clearAllDirty()
        view:setElevation(32, 32, 1.0)
        assert.is_true(view:isChunkDirty(0, 0))
        assert.is_true(view:isChunkDirty(1, 0))
        assert.is_true(view:isChunkDirty(0, 1))
        assert.is_true(view:isChunkDirty(1, 1))
        assert.is_false(view:isChunkDirty(2, 2))
    end)
end)
