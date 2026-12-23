local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local Config = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")
local TerrainBrush = require("terrain.TerrainBrush")
local DualGridMesh = require("terrain.DualGridMesh")
local DualGridRenderer = require("terrain.DualGridRenderer")
local sdfManifest = require("assets.tiles.sdf_atlas_manifest")

local function readAtlasBinary()
    local f = assert(io.open(sdfManifest.rawPath, "rb"), "missing RG16 SDF atlas binary")
    local data = f:read("*a")
    f:close()
    return data
end

local function sampleRawAtlasRG(rawBytes, mask, u, v)
    local col = mask % sdfManifest.gridCount
    local row = math.floor(mask / sdfManifest.gridCount)
    local inner = sdfManifest.innerSize
    local px = math.max(0, math.min(inner - 1, math.floor(u * inner)))
    local py = math.max(0, math.min(inner - 1, math.floor(v * inner)))
    local ax = col * sdfManifest.slotSize + sdfManifest.gutter + px
    local ay = row * sdfManifest.slotSize + sdfManifest.gutter + py
    local off = (ay * sdfManifest.atlasSize + ax) * 4 + 1
    local b0, b1, b2, b3 = string.byte(rawBytes, off, off + 3)
    local r16 = b0 + b1 * 256
    local g16 = b2 + b3 * 256
    return r16 / 65535.0, g16 / 65535.0
end

local function smoothstep(edge0, edge1, x)
    local denom = edge1 - edge0
    if denom <= 1e-6 then return x >= edge1 and 1.0 or 0.0 end
    local t = (x - edge0) / denom
    if t <= 0.0 then return 0.0 end
    if t >= 1.0 then return 1.0 end
    return t * t * (3.0 - 2.0 * t)
end

describe("Dual-Grid Phase 5: 2.5D SDF Contour Terracing, Ramps & Parity", function()
    describe("Synchronized band widths, elevation codecs & normal helpers", function()
        it("matches GPU mix(W_CLIFF, W_RAMP, r) band widths exactly", function()
            for _, rb in ipairs({ 0, 32, 64, 128, 192, 255 }) do
                local r = rb / 255.0
                local expected = Config.W_CLIFF + (Config.W_RAMP - Config.W_CLIFF) * r
                assert.is_true(math.abs(Config.computeSlopeBandWidth(rb) - expected) < 1e-7)
            end
        end)

        it("round-trips elevation normalize/denormalize across playable range", function()
            for _, h in ipairs({ -32.0, -4.0, 0.0, 1.5, 8.25, 32.0, 96.0 }) do
                local norm = Config.normalizeElevation(h)
                local back = Config.denormalizeElevation(norm)
                assert.is_true(math.abs(back - h) < 1e-5)
            end
        end)

        it("matches CPU evalMaskSdf against baked RG16 atlas across all 16 masks", function()
            local raw = readAtlasBinary()
            local inner = sdfManifest.innerSize
            local samples = { 0.15, 0.35, 0.50, 0.65, 0.85 }
            for mask = 0, 15 do
                for _, fv in ipairs(samples) do
                    for _, fu in ipairs(samples) do
                        local px = (math.floor(fu * inner) + 0.5) / inner
                        local py = (math.floor(fv * inner) + 0.5) / inner
                        local rawR, rawG = sampleRawAtlasRG(raw, mask, fu, fv)
                        local cpuR = TerrainGrid.evalMaskSdf(mask, px, py, true)
                        local cpuG = TerrainGrid.evalMaskSdf(mask, px, py, false)
                        assert.is_true(
                            math.abs(rawR - cpuR) < 0.002,
                            string.format(
                                "Mask %d R mismatch at (%.2f,%.2f): raw=%.4f cpu=%.4f", mask, fu, fv, rawR, cpuR
                            )
                        )
                        assert.is_true(
                            math.abs(rawG - cpuG) < 0.002,
                            string.format(
                                "Mask %d G mismatch at (%.2f,%.2f): raw=%.4f cpu=%.4f", mask, fu, fv, rawG, cpuG
                            )
                        )
                    end
                end
            end
        end)
    end)

    describe("SDF contour elevation field & surface normal parity", function()
        it("evaluates flat, curved corner, beveled corner, saddle & multi-tier cells accurately", function()
            local grid = TerrainGrid:new(16, 16)

            -- Flat cell => zero gradient & upright normal (0, 0, 1)
            local h0, gx0, gy0, gm0 = grid:sample_height_and_grad(4.5, 4.5)
            local nx0, ny0, nz0 = grid:sample_normal(4.5, 4.5)
            assert.are.equal(0.0, h0)
            assert.are.equal(0.0, gx0)
            assert.are.equal(0.0, gy0)
            assert.are.equal(0.0, gm0)
            assert.are.equal(0.0, nx0)
            assert.are.equal(0.0, ny0)
            assert.are.equal(1.0, nz0)

            -- Single elevated organic corner (mask = 1 at cell (6, 6))
            grid:setElevation(6, 6, 2.0)
            grid:setSlopeRadius(6, 6, 255)
            grid:setSlopeRadius(7, 6, 255)
            grid:setSlopeRadius(6, 7, 255)
            grid:setSlopeRadius(7, 7, 255)
            local hC, dxC, dyC, gmC, bwC = grid:sample_height_and_grad(6.75, 6.75)
            local dRef = TerrainGrid.evalMaskSdf(1, 0.25, 0.25, true)
            -- slope_radius = 255 linearizes SDF contour (lin = 1.0) so ramp slopes stay stripe-free
            assert.are.equal(Config.W_RAMP, bwC)
            local expectedH = dRef * 2.0
            assert.is_true(math.abs(hC - expectedH) < 1e-4)
            assert.is_true(gmC > 0.0)
            -- Elevation increases toward TL (6, 6), so dH/dx < 0 and dH/dy < 0
            assert.is_true(dxC < 0.0 and dyC < 0.0)
            local nxC, nyC, nzC = grid:sample_normal(6.75, 6.75)
            local nLen = math.sqrt(nxC * nxC + nyC * nyC + nzC * nzC)
            assert.is_true(math.abs(nLen - 1.0) < 1e-6)
            assert.is_true(nxC > 0.0 and nyC > 0.0 and nzC > 0.0)

            -- Beveled architectural corner uses Channel G (Manhattan distance)
            grid:setBiomeId(10, 6, Config.BIOME_ID.courtyard)
            grid:setElevation(10, 6, 1.0)
            local hArch = grid:sample_height_and_grad(10.8, 10.8)
            local hArch2 = grid:sample_height_and_grad(10.8, 6.8)
            assert.are.equal(0.0, hArch)
            local dG = TerrainGrid.evalMaskSdf(1, 0.3, 0.3, false)
            local expectedG = smoothstep(0.5 - Config.W_CLIFF, 0.5 + Config.W_CLIFF, dG) * 1.0
            assert.is_true(math.abs(hArch2 - expectedG) < 1e-4)

            -- 3-tier corner cell: sum of smoothstep tiers reaches exact max corner height
            grid:setElevation(2, 2, 1.0)
            grid:setElevation(3, 2, 2.0)
            grid:setElevation(2, 3, 3.0)
            grid:setElevation(3, 3, 0.0)
            local hNearLow = grid:sample_height_and_grad(3.45, 3.45)
            local hNearHigh = grid:sample_height_and_grad(2.55, 3.45)
            assert.is_true(hNearLow < 0.5)
            assert.is_true(hNearHigh > 2.5)

            -- Tracks exact min/max elevation range
            local loE, hiE = grid:getElevationRange()
            assert.are.equal(0.0, loE)
            assert.are.equal(3.0, hiE)
        end)

        it("keeps exact screen-Y displacement parity with DualGrid isometric column ray", function()
            local h = 2.0
            local gx, gy = 14.5, 18.25
            local sxObj, syBase = DualGridMesh.gridToScreen(gx, gy)
            local syAnchored = syBase - h * Config.CLIFF_HEIGHT_PX

            -- Shader marches p(h) = p0 + vec2(h, h); invert to find p0 projecting to (sxObj, syAnchored)
            local p0x = gx - h
            local p0y = gy - h
            local sxRay, syRay = DualGridMesh.gridToScreen(p0x, p0y)
            assert.is_true(math.abs(sxRay - sxObj) < 1e-6)
            assert.is_true(math.abs(syRay - syAnchored) < 1e-6)
        end)
    end)

    describe("TerrainBrush helpers & isolated dirty-chunk updates", function()
        it("paints plateaus, slope radii, and directional ramp lines cleanly", function()
            local grid = TerrainGrid:new(64, 64)
            grid:clearAllDirty()

            -- Plateau fully inside chunk (0, 0) dirties only chunk (0, 0)
            local pRes = TerrainBrush.paintPlateau(grid, 14, 14, 5, 2.0, 0)
            assert.is_true(pRes.modified > 0)
            local dirty = grid:getDirtyChunks()
            assert.are.equal(1, #dirty)
            assert.are.equal(0, dirty[1].cx)
            assert.are.equal(0, dirty[1].cy)
            assert.are.equal(2.0, grid:getElevation(14, 14))
            assert.is_true(grid:hasFootprintBit(14, 14, Config.BIT_FLAT_GROUND))
            assert.is_true(grid:hasFootprintBit(9, 14, Config.BIT_CLIFF_WALL))
            assert.is_false(grid:isWalkableCell(9, 14))

            -- Paint smooth ramp connecting plateau east side down to ground
            grid:clearAllDirty()
            local rRes = TerrainBrush.paintRampLine(grid, 18, 14, 26, 14, 1.5, 2.0, 0.0, 255)
            assert.is_true(rRes.modified > 0)
            assert.is_true(grid:isChunkDirty(0, 0))
            assert.is_false(grid:isChunkDirty(1, 1))
            assert.are.equal(255, grid:getSlopeRadius(22, 14))
            assert.is_true(grid:hasFootprintBit(22, 14, Config.BIT_WALKABLE_SLOPE))
            assert.is_true(grid:isWalkableCell(22, 14))

            -- paintElevation raise/lower/flatten modes + skipWater guard
            grid:setBiomeId(40, 40, Config.BIOME_ID.water)
            grid:setElevation(40, 40, Config.WATER_HEIGHT)
            grid:clearAllDirty()
            TerrainBrush.paintElevation(grid, 40, 40, 2, 1.0, { mode = "raise", shape = "square" })
            assert.are.equal(Config.WATER_HEIGHT, grid:getElevation(40, 40))
            assert.are.equal(1.0, grid:getElevation(41, 40))
            assert.is_true(grid:isChunkDirty(1, 1))
            assert.is_false(grid:isChunkDirty(0, 0))

            TerrainBrush.paintElevation(grid, 41, 40, 1, 0.5, { mode = "lower" })
            assert.are.equal(0.5, grid:getElevation(41, 40))

            TerrainBrush.paintElevation(grid, 41, 40, 2, nil, { mode = "flatten" })
            assert.are.equal(0.5, grid:getElevation(42, 40))

            -- paintSlopeRadius updates only slope_radius_grid within touched box
            grid:clearAllDirty()
            local sRes = TerrainBrush.paintSlopeRadius(grid, 14, 14, 2, 180)
            assert.is_true(sRes.modified > 0)
            assert.are.equal(180, grid:getSlopeRadius(14, 14))
            assert.are.equal(0, grid:getSlopeRadius(2, 2))
        end)
    end)

    describe("CPU/GPU passability parity & zero floating building corners", function()
        it("guarantees every buildable footprint has flat coplanar corners and exact cliff/ramp masks", function()
            local grid = TerrainGrid:new(48, 48)
            TerrainBrush.paintPlateau(grid, 24, 24, 10, 2.0, 0)
            TerrainBrush.paintRampLine(grid, 33, 24, 41, 24, 2.0, 2.0, 0.0, 255)

            local checkedBuildable = 0
            local foundCliff = 0
            local foundSlope = 0

            for y = 1, 46 do
                for x = 1, 46 do
                    local f = grid:getFootprint(x, y)
                    if grid:hasFootprintBit(x, y, Config.BIT_CLIFF_WALL) then
                        foundCliff = foundCliff + 1
                    elseif grid:hasFootprintBit(x, y, Config.BIT_WALKABLE_SLOPE) then
                        foundSlope = foundSlope + 1
                    end

                    -- Verify zero floating building corners for 3x3 buildable footprints
                    if f == Config.BIT_FLAT_GROUND and grid:canPlaceFootprint(x, y, 3, 3) then
                        local hMin, hMax = math.huge, -math.huge
                        for dy = 0, 3 do
                            for dx = 0, 3 do
                                local hc, _, _, gm = grid:sample_height_and_grad(x + dx, y + dy)
                                if hc < hMin then hMin = hc end
                                if hc > hMax then hMax = hc end
                                assert.is_true(
                                    gm <= Config.TAU_FLAT + 1e-4,
                                    string.format("Non-flat corner gradient %.4f inside buildable (%d,%d)", gm, x, y)
                                )
                            end
                        end
                        assert.is_true(
                            (hMax - hMin) < 1e-3,
                            string.format("Floating corner delta %.4f at (%d,%d)", hMax - hMin, x, y)
                        )
                        checkedBuildable = checkedBuildable + 1
                    end
                end
            end

            assert.is_true(checkedBuildable > 50, "Expected plenty of flat buildable footprints")
            assert.is_true(foundCliff > 20, "Expected sheer cliff rim around plateau")
            assert.is_true(foundSlope > 10, "Expected walkable SDF ramp tiles")
        end)
    end)

    describe("Shader contract & DualGridRenderer Phase 5 uniforms", function()
        it("declares Phase 5 terracing, stratified cliffs, overhang lip, base AO, and debug views 7-8", function()
            local src = love.filesystem.read("shaders/dual_grid_terrain.glsl")
            assert.is_not_nil(src)
            assert.is_truthy(src:find("uniform int u_enableTerracing", 1, true))
            assert.is_truthy(src:find("uniform float u_wCliff", 1, true))
            assert.is_truthy(src:find("uniform float u_wRamp", 1, true))
            assert.is_truthy(src:find("uniform float u_tauFlat", 1, true))
            assert.is_truthy(src:find("uniform float u_tauWalk", 1, true))
            assert.is_truthy(src:find("uniform float u_cliffLipHeight", 1, true))
            assert.is_truthy(src:find("uniform float u_cliffAoHeight", 1, true))
            assert.is_truthy(src:find("uniform vec3 u_sunDir", 1, true))
            assert.is_truthy(src:find("void evalHeightAndGrad(", 1, true))
            assert.is_truthy(src:find("void raymarchTerrace(", 1, true))
            assert.is_truthy(src:find("vec3 shadeStratifiedCliff(", 1, true))
            assert.is_truthy(src:find("if (u_debugView == 7)", 1, true))
            assert.is_truthy(src:find("else if (u_debugView == 8)", 1, true))
        end)

        it("supports terracing toggle and debug views 0..8 on DualGridRenderer", function()
            assert.is_true(DualGridRenderer.enableTerracing)
            assert.is_false(DualGridRenderer:setTerracingEnabled(false))
            assert.is_true(DualGridRenderer:setTerracingEnabled(true))
            assert.are.equal(7, DualGridRenderer:setDebugView(7))
            assert.are.equal(8, DualGridRenderer:setDebugView(8))
            assert.are.equal(0, DualGridRenderer:setDebugView(9))
        end)
    end)
end)
