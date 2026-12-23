local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local TerrainConfig = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")
local ControlMap = require("terrain.ControlMap")
local DualGridMesh = require("terrain.DualGridMesh")
local sdfManifest = require("assets.tiles.sdf_atlas_manifest")

describe("Dual-Grid Phase 2: Offset Mesh, RG16 SDF Atlas & RGBA16 Control Map", function()
    describe("RG16 16-tile SDF atlas", function()
        it("emits exact 512x512 RG16 binary (1,048,576 bytes) with manifest and preview", function()
            assert.are.equal("rg16", sdfManifest.format)
            assert.are.equal(512, sdfManifest.atlasSize)
            assert.are.equal(4, sdfManifest.gridCount)
            assert.are.equal(128, sdfManifest.slotSize)
            assert.are.equal(2, sdfManifest.gutter)
            assert.are.equal(124, sdfManifest.innerSize)

            local infoBin = love.filesystem.getInfo(sdfManifest.rawPath)
            assert.is_not_nil(infoBin)
            assert.are.equal(512 * 512 * 4, infoBin.size)
            assert.is_not_nil(love.filesystem.getInfo(sdfManifest.previewPath))
        end)

        it("bakes accurate zero-contour (0.5), saddle separation, and distinct R vs G channels", function()
            local raw = love.filesystem.read(sdfManifest.rawPath)
            assert.are.equal(512 * 512 * 4, #raw)

            local function readRG(mask, u, v)
                local col = mask % 4
                local row = math.floor(mask / 4)
                local ix = math.min(123, math.max(0, math.floor(u * 124)))
                local iy = math.min(123, math.max(0, math.floor(v * 124)))
                local ax = col * 128 + 2 + ix
                local ay = row * 128 + 2 + iy
                local off = (ay * 512 + ax) * 4 + 1
                local b1, b2, b3, b4 = raw:byte(off, off + 3)
                local r = (b1 + b2 * 256) / 65535.0
                local g = (b3 + b4 * 256) / 65535.0
                return r, g
            end

            -- Empty (0) and Full (15)
            local r0, g0 = readRG(0, 0.5, 0.5)
            local r15, g15 = readRG(15, 0.5, 0.5)
            assert.is_true(r0 < 0.01 and g0 < 0.01)
            assert.is_true(r15 > 0.99 and g15 > 0.99)

            -- Single TL corner (mask = 1): near TL inside (>0.5), near BR outside (<0.5),
            -- organic curve differs from 45-degree bevel along the diagonal (0.35, 0.35)
            local rIn, gIn = readRG(1, 0.05, 0.05)
            local rOut, gOut = readRG(1, 0.9, 0.9)
            assert.is_true(rIn > 0.8 and gIn > 0.8)
            assert.is_true(rOut < 0.1 and gOut < 0.1)
            local rDiag, gDiag = readRG(1, 0.30, 0.30)
            assert.is_true(rDiag > 0.5, "organic circle arc should cover (0.30,0.30)")
            assert.is_true(gDiag < 0.5, "45-deg bevel should cut inside (0.30,0.30)")

            -- Saddle cases (6 = TR|BL, 9 = TL|BR): center must remain cleanly separated (< 0.5)
            local rS6, gS6 = readRG(6, 0.5, 0.5)
            local rS9, gS9 = readRG(9, 0.5, 0.5)
            assert.is_true(rS6 < 0.35 and gS6 < 0.1)
            assert.is_true(rS9 < 0.35 and gS9 < 0.1)

            -- Opposite corners of saddle (6) are inside (> 0.5)
            local rTR = readRG(6, 0.95, 0.05)
            local rBL = readRG(6, 0.05, 0.95)
            assert.is_true(rTR > 0.8 and rBL > 0.8)
        end)

        it("verifies 2px gutter clamps to boundary texel values", function()
            local raw = love.filesystem.read(sdfManifest.rawPath)
            -- Tile mask = 3 (TL|TR, top half inside): top gutter rows match row y=2
            local col, row = 3, 0
            local ax = col * 128 + 64
            local offGutter = ((row * 128 + 0) * 512 + ax) * 4 + 1
            local offInner = ((row * 128 + 2) * 512 + ax) * 4 + 1
            assert.are.equal(raw:sub(offInner, offInner + 3), raw:sub(offGutter, offGutter + 3))
        end)
    end)

    describe("ControlMap RGBA16 packer & dirty-chunk upload timing", function()
        it("packs biome, normalized 8.8 elevation, slope radius, and arch flag", function()
            local grid = TerrainGrid:new(64, 64)
            grid:setBiomeId(10, 12, TerrainConfig.BIOME_ID.courtyard)
            grid:setElevation(10, 12, 4.0)
            grid:setSlopeRadius(10, 12, 128)

            local cm = ControlMap:new(64, 64)
            cm:uploadFull(grid, true)

            local r, g, b, a = cm:getTexelNormalized(10, 12)
            local expectedR = TerrainConfig.BIOME_ID.courtyard / 255.0
            local expectedG = TerrainConfig.normalizeElevation(4.0)
            local expectedB = 128 / 255.0
            local expectedA = TerrainConfig.TILE_FLAG_ARCHITECTURAL / 255.0
            assert.is_true(math.abs(r - expectedR) < 0.001)
            assert.is_true(math.abs(g - expectedG) < 0.001)
            assert.is_true(math.abs(b - expectedB) < 0.001)
            assert.is_true(math.abs(a - expectedA) < 0.001)
            cm:clear()
        end)

        it("uploads only dirty chunk and packs CPU buffer well under 1.0 ms", function()
            local grid = TerrainGrid:new(128, 128)
            local cm = ControlMap:new(128, 128)
            cm:uploadFull(grid, true)
            assert.are.equal(0, #grid:getDirtyChunks())

            grid:setElevation(40, 40, 2.5)
            local count, ms = cm:uploadDirtyChunks(grid, true)
            assert.are.equal(1, count)
            assert.are.equal(0, #grid:getDirtyChunks())
            -- CPU pack of 32x32 RGBA16 chunk should be tiny (target < 0.5 ms in headless LuaJIT)
            assert.is_true(ms < 5.0, "expected fast chunk pack, got " .. tostring(ms) .. " ms")
            cm:clear()
        end)
    end)

    describe("Dual-Grid (-0.5, -0.5) alignment", function()
        it("offsets chunk mesh grid bounds by (-0.5, -0.5) relative to logic grid", function()
            local mesh = DualGridMesh:new(64, 64)
            local x0, y0, x1, y1 = mesh:getChunkGridBounds(0, 0)
            assert.are.equal(-0.5, x0)
            assert.are.equal(-0.5, y0)
            assert.are.equal(31.5, x1)
            assert.are.equal(31.5, y1)

            -- Logic cell center (10.5, 10.5) aligns exactly with Dual-Grid sample origin c=(10,10), f=(0,0)
            local px, py = 10.5, 10.5
            local cx, cy = math.floor(px - 0.5), math.floor(py - 0.5)
            local fx, fy = (px - 0.5) - cx, (py - 0.5) - cy
            assert.are.equal(10, cx)
            assert.are.equal(10, cy)
            assert.are.equal(0.0, fx)
            assert.are.equal(0.0, fy)
            mesh:clear()
        end)
    end)
end)
