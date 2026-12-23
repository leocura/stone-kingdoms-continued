local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local TerrainConfig = require("terrain.TerrainConfig")
local DualGridRenderer = require("terrain.DualGridRenderer")
local DualGridMesh = require("terrain.DualGridMesh")
local TerrainGrid = require("terrain.TerrainGrid")
local ControlMap = require("terrain.ControlMap")
local arrayManifest = require("assets.tiles.terrain_array_manifest")

local function fract(x)
    return x - math.floor(x)
end

-- CPU mirror of hash22(ivec2) in shaders/dual_grid_terrain.glsl
local function hash22(vx, vy)
    local p3x = fract(vx * 0.1031)
    local p3y = fract(vy * 0.1030)
    local p3z = fract(vx * 0.0973)
    local d = p3x * (p3y + 33.33) + p3y * (p3z + 33.33) + p3z * (p3x + 33.33)
    p3x = p3x + d
    p3y = p3y + d
    p3z = p3z + d
    return fract((p3x + p3x) * p3z), fract((p3x + p3y) * p3y)
end

-- CPU mirror of computeHexTriangle in shaders/dual_grid_terrain.glsl
local function computeHexTriangle(u, v, hexScale)
    local su = u * hexScale
    local sv = v * hexScale
    -- GLSL column-major mat2(1.0, 0.0, -0.577350269, 1.154700538) * vec2(su, sv)
    local skx = su - 0.577350269 * sv
    local sky = 1.154700538 * sv
    local bx = math.floor(skx)
    local by = math.floor(sky)
    local tx = skx - bx
    local ty = sky - by
    if tx + ty < 1.0 then
        return { bx, by }, { bx + 1, by }, { bx, by + 1 }, { 1.0 - tx - ty, tx, ty }
    end
    return { bx + 1, by + 1 }, { bx + 1, by }, { bx, by + 1 }, { tx + ty - 1.0, 1.0 - ty, 1.0 - tx }
end

-- CPU mirror of height-weighted barycentric blend in sample_hex_material
local function heightBaryWeights(wb, heights)
    local hMax = math.max(heights[1], heights[2], heights[3])
    local depth = 0.28
    local out = {}
    local sum = 0.0
    for i = 1, 3 do
        local boost = math.max(0.0, heights[i] + wb[i] * 1.25 - (hMax - depth))
        local w4 = math.max(0.0, wb[i]) ^ 4
        local val = w4 * (boost + 0.02)
        out[i] = val
        sum = sum + val
    end
    sum = math.max(sum, 1e-5)
    return { out[1] / sum, out[2] / sum, out[3] / sum }
end

describe("Dual-Grid Phase 4: Stochastic Hex-Tiling, Rotation LUT & Pruning", function()
    describe("Isotropic allowRotation metadata & LUT", function()
        it("flags natural biomes isotropic and masonry biomes directional", function()
            local id = TerrainConfig.BIOME_ID
            assert.is_true(TerrainConfig.allowsRotationBiomeId(id.mud))
            assert.is_true(TerrainConfig.allowsRotationBiomeId(id.sand))
            assert.is_true(TerrainConfig.allowsRotationBiomeId(id.dirt))
            assert.is_true(TerrainConfig.allowsRotationBiomeId(id.grass))
            assert.is_true(TerrainConfig.allowsRotationBiomeId(id.water))
            assert.is_false(TerrainConfig.allowsRotationBiomeId(id.cobble))
            assert.is_false(TerrainConfig.allowsRotationBiomeId(id.courtyard))
        end)

        it("exports a dense 8-element float LUT aligned with terrain_array_manifest", function()
            local lut = TerrainConfig.getAllowRotationLUT()
            assert.are.equal(8, #lut)
            for i = 1, 8 do
                local expected = arrayManifest.layers[i].allowRotation and 1.0 or 0.0
                assert.are.equal(expected, lut[i], "LUT mismatch at biome " .. tostring(i - 1))
            end
            assert.same(lut, DualGridRenderer:getAllowRotationLUT())
        end)

        it("configures macro overlay defaults within +/-6% over 15-20 tiles", function()
            assert.is_true(DualGridRenderer.enableHexTiling)
            assert.are.equal(0.06, DualGridRenderer.macroStrength)
            assert.is_true(DualGridRenderer.macroPeriodTiles >= 15.0 and DualGridRenderer.macroPeriodTiles <= 20.0)
            assert.is_false(DualGridRenderer:setHexTilingEnabled(false))
            assert.is_true(DualGridRenderer:setHexTilingEnabled(true))
        end)
    end)

    describe("Hex-tiling lattice & height-weighted barycentric blend", function()
        it("produces normalized non-negative barycentric weights everywhere", function()
            for iy = -6, 6 do
                for ix = -6, 6 do
                    local u = ix * 0.31
                    local v = iy * 0.27
                    local _, _, _, wb = computeHexTriangle(u, v, 1.15)
                    local sum = wb[1] + wb[2] + wb[3]
                    assert.is_true(wb[1] >= -1e-6 and wb[2] >= -1e-6 and wb[3] >= -1e-6)
                    assert.is_true(math.abs(sum - 1.0) < 1e-6)
                end
            end
        end)

        it("hashes adjacent hex vertices to distinct offsets preventing repetition", function()
            local rx0, ry0 = hash22(0, 0)
            local rx1, ry1 = hash22(1, 0)
            local rx2, ry2 = hash22(0, 1)
            local rx3, ry3 = hash22(1, 1)
            assert.is_true(math.abs(rx0 - rx1) > 1e-3 or math.abs(ry0 - ry1) > 1e-3)
            assert.is_true(math.abs(rx0 - rx2) > 1e-3 or math.abs(ry0 - ry2) > 1e-3)
            assert.is_true(math.abs(rx1 - rx3) > 1e-3 or math.abs(ry1 - ry3) > 1e-3)
        end)

        it("collapses cleanly to exact tap at vertices and favors higher micro-height at center", function()
            -- Exact vertex => zero seam drift
            local wVert = heightBaryWeights({ 1.0, 0.0, 0.0 }, { 0.1, 0.9, 0.9 })
            assert.is_true(math.abs(wVert[1] - 1.0) < 1e-5)
            assert.is_true(wVert[2] < 1e-5 and wVert[3] < 1e-5)

            -- Triangle center => tap with highest height proxy wins over lower taps
            local wCenter = heightBaryWeights({ 1 / 3, 1 / 3, 1 / 3 }, { 0.2, 0.9, 0.2 })
            assert.is_true(wCenter[2] > 0.65, "high micro-height tap should dominate center blend")
            assert.is_true(math.abs(wCenter[1] + wCenter[2] + wCenter[3] - 1.0) < 1e-5)
        end)
    end)

    describe("Shader contract & performance budget guardrails", function()
        it("declares textureGrad derivative rotation, top-2 pruning, and macro overlay", function()
            local src = love.filesystem.read("shaders/dual_grid_terrain.glsl")
            assert.is_not_nil(src)
            assert.is_truthy(src:find("uniform float u_allowRotation[8]", 1, true))
            assert.is_truthy(src:find("uniform int u_enableHexTiling", 1, true))
            assert.is_truthy(src:find("uniform float u_hexScale", 1, true))
            assert.is_truthy(src:find("uniform float u_macroStrength", 1, true))
            assert.is_truthy(src:find("uniform float u_macroPeriodTiles", 1, true))
            assert.is_truthy(src:find("vec4 sample_hex_material(", 1, true))
            assert.is_truthy(src:find("vec2 tapDx = rot * uvDx;", 1, true))
            assert.is_truthy(src:find("vec2 tapDy = rot * uvDy;", 1, true))
            assert.is_truthy(src:find("if (effW[k] < 0.01) continue;", 1, true))
            assert.is_truthy(src:find("if (bestA >= 0.0)", 1, true))
            assert.is_truthy(src:find("applyMacroOverlay(", 1, true))
            -- Verify textureGrad is used with rotated derivatives (no unrotated Texel fallback inside hex tap)
            assert.is_truthy(src:find("textureGrad(u_terrainArray, vec3(tapUv, float(layer)), tapDx, tapDy)", 1, true))
        end)

        it("keeps 1080p zoomed-out chunk culling and ControlMap dirty sync fast on CPU", function()
            local grid = TerrainGrid:new(256, 256)
            local mesh = DualGridMesh:new(256, 256)
            local cm = ControlMap:new(256, 256)
            cm:uploadFull(grid, true)

            -- Simulate 1080p zoomed-out view culling over 64 chunks (8x8 grid of 32x32 chunks)
            local t0 = os.clock()
            local visible = 0
            for cy = 0, mesh.chunksY - 1 do
                for cx = 0, mesh.chunksX - 1 do
                    if mesh:isChunkVisible(cx, cy, -1920, 0, 1920, 2160, 0, 0) then
                        visible = visible + 1
                    end
                end
            end
            local cullMs = (os.clock() - t0) * 1000.0
            assert.is_true(visible > 0 and visible <= mesh:getChunkCount())
            assert.is_true(cullMs < 2.5, "CPU chunk culling exceeded 2.5ms: " .. tostring(cullMs))

            -- Single-chunk dirty pack & rebuild stays well below budget
            grid:setBiomeId(100, 100, TerrainConfig.BIOME_ID.cobble)
            local rebuilt = mesh:rebuildDirtyFromGrid(grid, 0, 0)
            local uploaded, packMs = cm:uploadDirtyChunks(grid, true)
            assert.are.equal(1, rebuilt)
            assert.are.equal(1, uploaded)
            assert.is_true(packMs < 2.5, "Dirty chunk pack exceeded 2.5ms: " .. tostring(packMs))

            mesh:clear()
            cm:clear()
        end)
    end)
end)
