local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert
local bit = _G.bit or require("bit")

local TerrainConfig = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")
local DualGridMesh = require("terrain.DualGridMesh")
local TerrainDebugOverlay = require("terrain.TerrainDebugOverlay")

describe("Dual-Grid Phase 1: Simulation Grids, SDF Elevation & Flat-Ground Guarantee", function()
    describe("Shared TerrainConfig contract", function()
        it("freezes chunk size, Dual-Grid mask bits, and footprint bitflags", function()
            assert.are.equal(32, TerrainConfig.CHUNK_SIZE)
            assert.are.equal(1, TerrainConfig.MASK_TL)
            assert.are.equal(2, TerrainConfig.MASK_TR)
            assert.are.equal(4, TerrainConfig.MASK_BL)
            assert.are.equal(8, TerrainConfig.MASK_BR)
            assert.are.equal(0x0001, TerrainConfig.BIT_FLAT_GROUND)
            assert.are.equal(0x0002, TerrainConfig.BIT_WALKABLE_SLOPE)
            assert.are.equal(0x0004, TerrainConfig.BIT_CLIFF_WALL)
            assert.are.equal(0x0008, TerrainConfig.BIT_WATER)
            assert.are.equal(0x0010, TerrainConfig.BIT_OCCUPIED)
            assert.are.equal(0x0020, TerrainConfig.BIT_ROAD)
        end)

        it("round-trips 8.8 fixed-point elevations and matches legacy screen-Y scale", function()
            for _, h in ipairs({ -4.5, 0.0, 1.0, 5.25, 10.0 }) do
                local fp = TerrainConfig.floatToFixed(h)
                assert.is_true(math.abs(TerrainConfig.fixedToFloat(fp) - h) < 0.005)
            end
            -- Legacy height 8 == 1.0 SDF tier unit; 1.0 * 16 px == 8 * 2 px
            local legacyH = 8
            local sdfH = legacyH * TerrainConfig.LEGACY_HEIGHT_TO_SDF
            assert.are.equal(legacyH * 2, sdfH * TerrainConfig.CLIFF_HEIGHT_PX)
        end)

        it("orders biome priorities water < mud < sand < dirt < grass < cobble < courtyard", function()
            local id = TerrainConfig.BIOME_ID
            local byId = TerrainConfig.BIOME_BY_ID
            assert.is_true(byId[id.water].priority < byId[id.mud].priority)
            assert.is_true(byId[id.mud].priority < byId[id.sand].priority)
            assert.is_true(byId[id.sand].priority < byId[id.dirt].priority)
            assert.is_true(byId[id.dirt].priority < byId[id.grass].priority)
            assert.is_true(byId[id.grass].priority < byId[id.cobble].priority)
            assert.is_true(byId[id.cobble].priority < byId[id.courtyard].priority)
            assert.is_false(byId[id.grass].isArchitectural)
            assert.is_true(byId[id.cobble].isArchitectural)
            assert.is_true(byId[id.courtyard].isArchitectural)
        end)
    end)

    describe("TerrainGrid SoA arrays, CPU SDF evaluator & dirty-chunk isolation", function()
        it("classifies flat ground, smooth walkable SDF slopes, sheer cliffs, and water", function()
            local grid = TerrainGrid:new(64, 64)
            grid:clearAllDirty()

            -- Water tile
            grid:setBiomeId(4, 4, TerrainConfig.BIOME_ID.water)
            grid:recomputeCell(4, 4)
            assert.is_true(grid:hasFootprintBit(4, 4, TerrainConfig.BIT_WATER))
            assert.is_false(grid:isWalkableCell(4, 4))

            -- Sheer cliff wall: sharp jump of 2.0 tiers with slope_radius = 0
            for y = 10, 20 do
                for x = 15, 25 do
                    grid:setElevation(x, y, 2.0)
                    grid:setSlopeRadius(x, y, 0)
                end
            end
            grid:recomputeRegion(13, 8, 27, 22)
            assert.is_true(grid:hasFootprintBit(14, 15, TerrainConfig.BIT_CLIFF_WALL))
            assert.is_true(grid:hasFootprintBit(15, 15, TerrainConfig.BIT_CLIFF_WALL))
            assert.is_true(grid:hasFootprintBit(20, 15, TerrainConfig.BIT_FLAT_GROUND))
            assert.is_false(grid:isWalkableCell(15, 15))
            assert.is_true(grid:isWalkableCell(20, 15))

            -- Smooth walkable SDF ramp: gentle gradient with high slope_radius
            for y = 30, 40 do
                for x = 10, 18 do
                    local t = (x - 10) / 8.0
                    grid:setElevation(x, y, t * 2.0)
                    grid:setSlopeRadius(x, y, 255)
                end
            end
            grid:recomputeRegion(9, 29, 19, 41)
            -- Sample at cell edge (15.0, 35.5) where smoothstep ramp gradient peaks
            local hMid, _, _, gMid = grid:sample_height_and_grad(15.0, 35.5)
            assert.is_true(hMid > 0.5 and hMid < 1.5)
            assert.is_true(gMid > TerrainConfig.TAU_FLAT and gMid <= TerrainConfig.TAU_WALK)
            assert.is_true(grid:hasFootprintBit(14, 35, TerrainConfig.BIT_WALKABLE_SLOPE))
            assert.is_true(grid:isWalkableCell(14, 35))
        end)

        it("blocks building placement on slopes, cliffs, water, and occupied tiles", function()
            local grid = TerrainGrid:new(32, 32)
            -- Plateau on right, ramp in middle, water at (2, 2)
            for y = 0, 31 do
                for x = 10, 18 do
                    grid:setElevation(x, y, ((x - 10) / 8.0) * 2.0)
                    grid:setSlopeRadius(x, y, 255)
                end
                for x = 19, 31 do
                    grid:setElevation(x, y, 2.0)
                    grid:setSlopeRadius(x, y, 0)
                end
            end
            grid:setBiomeId(2, 2, TerrainConfig.BIOME_ID.water)
            grid:setElevation(25, 25, 5.0) -- sheer cliff spire
            grid:recomputeAll()

            -- Flat buildable area on left
            local okFlat = grid:canPlaceFootprint(4, 10, 4, 4)
            assert.is_true(okFlat)

            -- Water blocked
            local okWater, reasonWater = grid:canPlaceFootprint(1, 1, 3, 3)
            assert.is_false(okWater)
            assert.are.equal("water", reasonWater)

            -- Slope blocked
            local okSlope, reasonSlope = grid:canPlaceFootprint(13, 10, 3, 3)
            assert.is_false(okSlope)
            assert.are.equal("slope", reasonSlope)

            -- Cliff blocked
            local okCliff, reasonCliff = grid:canPlaceFootprint(24, 24, 3, 3)
            assert.is_false(okCliff)
            assert.are.equal("cliff", reasonCliff)

            -- Occupied blocked unless explicitly allowed
            grid:setFootprintBit(5, 11, TerrainConfig.BIT_OCCUPIED)
            local okOcc, reasonOcc = grid:canPlaceFootprint(4, 10, 3, 3)
            assert.is_false(okOcc)
            assert.are.equal("occupied", reasonOcc)
            assert.is_true(grid:canPlaceFootprint(4, 10, 3, 3, true))
        end)

        it("isolates dirty chunks when modifying interior vs boundary tiles", function()
            local grid = TerrainGrid:new(64, 64)
            grid:clearAllDirty()
            assert.are.equal(0, #grid:getDirtyChunks())

            -- Interior edit in chunk (0, 0) must dirty ONLY (0, 0)
            grid:setElevation(10, 10, 1.5)
            local dirty = grid:getDirtyChunks()
            assert.are.equal(1, #dirty)
            assert.are.equal(0, dirty[1].cx)
            assert.are.equal(0, dirty[1].cy)

            -- Boundary edit at (31, 10) dirties (0, 0) and Dual-Grid neighbor (1, 0) only
            grid:clearAllDirty()
            grid:setElevation(31, 10, 1.0)
            assert.is_true(grid:isChunkDirty(0, 0))
            assert.is_true(grid:isChunkDirty(1, 0))
            assert.is_false(grid:isChunkDirty(0, 1))
            assert.is_false(grid:isChunkDirty(1, 1))
        end)

        it("enforces >= 60% flat ground and contiguous 6x6 buildable pads on noisy terrain", function()
            local grid = TerrainGrid:new(48, 48)
            for y = 0, 47 do
                for x = 0, 47 do
                    -- Checkerboard spikes: 0% flat ground initially
                    local h = ((x + y) % 2 == 0) and 3.0 or 0.0
                    grid:setElevation(x, y, h)
                    grid:setSlopeRadius(x, y, 0)
                end
            end
            grid:recomputeAll()
            local before = grid:getFlatGroundStats(TerrainConfig.FLAT_PAD_MIN_SIZE)
            assert.is_false(before.meetsRatio)
            assert.is_false(before.meetsPad)

            local after = grid:ensureFlatGroundGuarantee(
                TerrainConfig.FLAT_GROUND_MIN_RATIO, TerrainConfig.FLAT_PAD_MIN_SIZE
            )
            assert.is_true(after.flatRatio >= TerrainConfig.FLAT_GROUND_MIN_RATIO)
            assert.is_true(after.meetsRatio)
            assert.is_true(after.meetsPad)
            assert.is_true(after.maxFlatSquare >= 6)
            assert.is_not_nil(after.firstPad)
            assert.is_true(grid:canPlaceFootprint(after.firstPad.x, after.firstPad.y, 6, 6))
        end)

        it("preserves BIT_ROAD and sets architectural flag for cobble/courtyard", function()
            local grid = TerrainGrid:new(32, 32)
            grid:setBiomeId(8, 8, TerrainConfig.BIOME_ID.courtyard)
            grid:recomputeCell(8, 8)
            assert.is_true(bit.band(grid:getTileFlags(8, 8), TerrainConfig.TILE_FLAG_ARCHITECTURAL) ~= 0)
            assert.is_true(grid:hasFootprintBit(8, 8, TerrainConfig.BIT_ROAD))
            assert.is_true(grid:hasFootprintBit(8, 8, TerrainConfig.BIT_FLAT_GROUND))
        end)
    end)

    describe("DualGridMesh scaffold & 2:1 isometric projection", function()
        it("round-trips gridToScreen and screenToGrid accurately", function()
            local coords = { { 0, 0 }, { 10, 0 }, { 0, 10 }, { 32, 16 }, { -5.5, 12.25 } }
            for _, c in ipairs(coords) do
                local sx, sy = DualGridMesh.gridToScreen(c[1], c[2], 32, 16)
                local gx, gy = DualGridMesh.screenToGrid(sx, sy, 32, 16)
                assert.is_true(math.abs(gx - c[1]) < 1e-6)
                assert.is_true(math.abs(gy - c[2]) < 1e-6)
            end
        end)

        it("partitions map into 32x32 chunks and rebuilds only dirty chunks", function()
            local grid = TerrainGrid:new(64, 64)
            local mesh = DualGridMesh:new(64, 64)
            assert.are.equal(4, mesh:getChunkCount())
            assert.are.equal(2, mesh.chunksX)
            assert.are.equal(2, mesh.chunksY)

            grid:clearAllDirty()
            grid:setElevation(5, 5, 1.0)
            local rebuilt = mesh:rebuildDirtyFromGrid(grid, 0, 0)
            assert.are.equal(1, rebuilt)
            assert.are.equal(6, #mesh.chunkVerts[0][0])
            assert.is_nil(mesh.chunkVerts[1][1])

            -- Verify screen bounds culling
            assert.is_true(mesh:isChunkVisible(0, 0, -512, 0, 512, 512, 0, 0))
            assert.is_false(mesh:isChunkVisible(0, 0, 2000, 2000, 3000, 3000, 0, 0))
            mesh:clear()
        end)
    end)

    describe("TerrainDebugOverlay", function()
        it("toggles cleanly and maps every footprint bitflag to a distinct color", function()
            TerrainDebugOverlay:setActive(false)
            assert.is_false(TerrainDebugOverlay:isActive())
            assert.is_true(TerrainDebugOverlay:toggle())
            assert.is_true(TerrainDebugOverlay:isActive())
            TerrainDebugOverlay:setActive(false)

            local _, lblWater = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_WATER)
            local _, lblCliff = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_CLIFF_WALL)
            local _, lblOcc = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_OCCUPIED)
            local _, lblSlope = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_WALKABLE_SLOPE)
            local _, lblRoad = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_ROAD)
            local _, lblFlat = TerrainDebugOverlay.getColorForFlags(TerrainConfig.BIT_FLAT_GROUND)
            assert.are.equal("water", lblWater)
            assert.are.equal("cliff", lblCliff)
            assert.are.equal("occupied", lblOcc)
            assert.are.equal("slope", lblSlope)
            assert.are.equal("road", lblRoad)
            assert.are.equal("flat", lblFlat)
        end)
    end)
end)
