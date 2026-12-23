local busted = require("busted")
local describe, it, assert = busted.describe, busted.it, busted.assert

local TerrainConfig = require("terrain.TerrainConfig")
local TerrainTestFixtures = require("terrain.TerrainTestFixtures")
local sdfManifest = require("assets.tiles.sdf_atlas_manifest")
local arrayManifest = require("assets.tiles.terrain_array_manifest")

local function makeSdfReader()
    local raw = love.filesystem.read(sdfManifest.rawPath)
    assert.are.equal(512 * 512 * 4, #raw)
    return function(mask, u, v)
        local col = mask % 4
        local row = math.floor(mask / 4)
        local ix = math.min(123, math.max(0, math.floor(u * 124)))
        local iy = math.min(123, math.max(0, math.floor(v * 124)))
        local ax = col * 128 + 2 + ix
        local ay = row * 128 + 2 + iy
        local off = (ay * 512 + ax) * 4 + 1
        local b1, b2, b3, b4 = raw:byte(off, off + 3)
        return (b1 + b2 * 256) / 65535.0, (b3 + b4 * 256) / 65535.0
    end
end

describe("Dual-Grid Phase 3: Height-Proxy ArrayImage, Multi-Biome Blending & Junction QA", function()
    describe("Terrain ArrayImage manifest & baked 256x256 layers", function()
        it("emits 8 uniform 256x256 mipmapped layers matching TerrainConfig.BIOMES", function()
            assert.are.equal(256, arrayManifest.layerSize)
            assert.are.equal(8, arrayManifest.layerCount)
            assert.is_true(arrayManifest.mipmaps)
            assert.are.equal(8, #arrayManifest.layers)

            for i, layer in ipairs(arrayManifest.layers) do
                local expectedId = i - 1
                assert.are.equal(expectedId, layer.id)
                local cfg = TerrainConfig.BIOME_BY_ID[expectedId]
                assert.is_not_nil(cfg)
                assert.are.equal(cfg.name, layer.name)
                assert.are.equal(cfg.priority, layer.priority)
                assert.are.equal(cfg.allowRotation, layer.allowRotation)
                assert.are.equal(cfg.isArchitectural, layer.isArchitectural)
                local info = love.filesystem.getInfo(layer.path)
                assert.is_not_nil(info, "missing baked layer: " .. tostring(layer.path))
                assert.is_true(info.size > 1000, "baked layer suspiciously small: " .. tostring(layer.path))
                assert.is_true(layer.heightMax > layer.heightMin, "degenerate height proxy for " .. layer.name)
                assert.is_true(layer.edgeDelta < 0.08, "non-seamless border wrap for " .. layer.name)
            end
        end)

        it("inverts dark-crevice cobblestone height proxy so raised stones win transitions", function()
            local cobbleLayer = arrayManifest.layers[TerrainConfig.BIOME_ID.cobble + 1]
            assert.are.equal("cobble", cobbleLayer.name)
            assert.is_true(cobbleLayer.heightInverted)
            assert.is_true(cobbleLayer.heightMax - cobbleLayer.heightMin > 0.50)
            assert.is_true(cobbleLayer.heightMean > 0.45 and cobbleLayer.heightMean < 0.75)

            local courtyardLayer = arrayManifest.layers[TerrainConfig.BIOME_ID.courtyard + 1]
            assert.are.equal("courtyard", courtyardLayer.name)
            assert.is_false(courtyardLayer.heightInverted)
            assert.is_true(courtyardLayer.heightMax - courtyardLayer.heightMin > 0.50)
        end)
    end)

    describe("Height-based biome blending math", function()
        it("modulates edge transition so high-proxy material crowns protrude over lower ground", function()
            local readSdf = makeSdfReader()
            local pat = {
                tl = TerrainConfig.BIOME_ID.grass,
                tr = TerrainConfig.BIOME_ID.grass,
                bl = TerrainConfig.BIOME_ID.cobble,
                br = TerrainConfig.BIOME_ID.cobble,
            }
            local idGrass = TerrainConfig.BIOME_ID.grass
            local idCobble = TerrainConfig.BIOME_ID.cobble

            -- Slightly outside the zero-contour (d ~ 0.44):
            -- raised cobble stone (0.90) vs grass trough (0.20) wins significant weight
            local _, wStone = TerrainTestFixtures.evaluateBlend(pat, 0.5, 0.56, readSdf, {
                heightsById = { [idGrass] = 0.20, [idCobble] = 0.90 },
                warp = 0.0,
                aa = 0.01,
            })
            -- Recessed mortar seam (0.15) vs grass crown (0.80) yields cleanly to grass
            local _, wMortar = TerrainTestFixtures.evaluateBlend(pat, 0.5, 0.56, readSdf, {
                heightsById = { [idGrass] = 0.80, [idCobble] = 0.15 },
                warp = 0.0,
                aa = 0.01,
            })
            assert.is_true(wStone[idCobble] > 0.8, "raised stone should protrude into grass edge")
            assert.is_true(wMortar[idCobble] < 0.2, "recessed mortar should yield to grass")
        end)
    end)

    describe("3-way, 4-way, and saddle junction test fixtures", function()
        it("builds deterministic fixture map containing every 3-way, 4-way, and saddle junction", function()
            local grid, placements = TerrainTestFixtures.buildJunctionTestMap(64, 64)
            assert.are.equal(#TerrainTestFixtures.JUNCTION_PATTERNS, #placements)
            for _, p in ipairs(placements) do
                assert.are.equal(p.tl, grid:getBiomeId(p.cx, p.cy))
                assert.are.equal(p.tr, grid:getBiomeId(p.cx + 1, p.cy))
                assert.are.equal(p.bl, grid:getBiomeId(p.cx, p.cy + 1))
                assert.are.equal(p.br, grid:getBiomeId(p.cx + 1, p.cy + 1))
            end
        end)

        it("produces zero translucent ghosting at corners across zoom levels", function()
            local readSdf = makeSdfReader()
            local cornerCoords = {
                { 0.04, 0.04, "tl" },
                { 0.96, 0.04, "tr" },
                { 0.04, 0.96, "bl" },
                { 0.96, 0.96, "br" },
            }
            local zoomAAs = { 0.005, 0.025, 0.06, 0.12 }

            for _, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
                for _, aa in ipairs(zoomAAs) do
                    for _, c in ipairs(cornerCoords) do
                        local expectedId = pat[c[3]]
                        local domId, weights = TerrainTestFixtures.evaluateBlend(pat, c[1], c[2], readSdf, {
                            warp = 0.8,
                            aa = aa,
                        })
                        assert.are.equal(
                            expectedId, domId,
                            string.format("%s corner %s aa=%.3f expected %d got %d",
                                pat.name, c[3], aa, expectedId, domId)
                        )
                        assert.is_true(
                            weights[expectedId] > 0.99,
                            string.format("%s corner %s aa=%.3f ghosting w=%.4f",
                                pat.name, c[3], aa, weights[expectedId] or 0)
                        )
                    end
                end
            end
        end)

        it("separates all 2-way saddles and 4-way mixed saddles cleanly with zero X-pinching", function()
            local readSdf = makeSdfReader()
            for _, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
                if pat.kind == "saddle_6" or pat.kind == "saddle_9" or pat.kind == "4way_saddle" then
                    local minId = math.min(pat.tl, pat.tr, pat.bl, pat.br)
                    local domCenter, weightsCenter = TerrainTestFixtures.evaluateBlend(pat, 0.5, 0.5, readSdf, {
                        warp = 0.0,
                        aa = 0.01,
                    })
                    -- On 2-way saddles, lowest-priority background owns the center cleanly.
                    -- On 4-way mixed saddles, the two lower-priority biomes separate the two higher lobes.
                    local allowedMax = (pat.kind == "4way_saddle") and math.max(pat.tl, pat.br) or minId
                    assert.is_true(
                        domCenter <= allowedMax,
                        string.format("%s X-pinch at center: dom=%d > allowedMax=%d",
                            pat.name, domCenter, allowedMax)
                    )
                    assert.is_true(
                        weightsCenter[domCenter] > 0.90,
                        string.format("%s ambiguous center blend w=%.3f",
                            pat.name, weightsCenter[domCenter] or 0)
                    )
                end
            end
        end)

        it("conserves blend weight sum == 1.0 across every sample point", function()
            local readSdf = makeSdfReader()
            for _, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
                for iy = 0, 4 do
                    for ix = 0, 4 do
                        local fx = 0.1 + ix * 0.2
                        local fy = 0.1 + iy * 0.2
                        local _, weights = TerrainTestFixtures.evaluateBlend(pat, fx, fy, readSdf, { warp = 0.35 })
                        local sum = 0.0
                        for _, w in pairs(weights) do
                            assert.is_true(w >= -1e-6 and w <= 1.0 + 1e-6)
                            sum = sum + w
                        end
                        assert.is_true(math.abs(sum - 1.0) < 1e-5, "weight sum drift on " .. pat.name)
                    end
                end
            end
        end)
    end)

    describe("Shader contract smoke check", function()
        it("declares Phase 3 uniforms and GLSL3 ArrayImage height-blend pipeline", function()
            local src = love.filesystem.read("shaders/dual_grid_terrain.glsl")
            assert.is_not_nil(src)
            assert.is_truthy(src:find("#pragma language glsl3", 1, true))
            assert.is_truthy(src:find("uniform ArrayImage u_terrainArray", 1, true))
            assert.is_truthy(src:find("textureGrad(", 1, true))
            assert.is_truthy(src:find("fbm2(", 1, true))
            assert.is_truthy(src:find("u_warpAmpOrganic", 1, true))
            assert.is_truthy(src:find("u_warpAmpArch", 1, true))
            assert.is_truthy(src:find("u_heightContrast", 1, true))
            assert.is_truthy(src:find("fwidth(p)", 1, true))
        end)
    end)
end)
