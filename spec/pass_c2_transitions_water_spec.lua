local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local State = require("objects.State")
local TerrainRenderer = require("terrain.TerrainRenderer")
local manifest = require("assets.tiles.terrain_v2_manifest")

local function readFile(path)
    local f = assert(io.open(path, "r"), "Could not open " .. path)
    local content = f:read("*a")
    f:close()
    return content
end

local function setTile(map, cx, cy, i, o, biome, height)
    map.terrain[cx] = map.terrain[cx] or {}
    map.terrain[cx][cy] = map.terrain[cx][cy] or {}
    map.terrain[cx][cy][i] = map.terrain[cx][cy][i] or {}
    map.terrain[cx][cy][i][o] = biome
    if height ~= nil then
        map.heightmap[cx][cy][i][o] = height
    end
end

describe("Pass C2: Biome Transition Masks & Animated Water", function()
    describe("priority-ordered 4-bit autotiled biome transitions", function()
        it("enforces strict land biome priority ordering", function()
            local order = {
                "dirt", "beach", "scarce_grass", "yellow_grass",
                "orange_grass", "abundant_grass", "mountain_grass_b",
            }
            for i = 1, #order - 1 do
                local pA = TerrainRenderer.getBiomePriority(order[i])
                local pB = TerrainRenderer.getBiomePriority(order[i + 1])
                assert.is_true(pA > 0 and pA < pB, order[i] .. " should have lower priority than " .. order[i + 1])
            end
        end)

        it("computes cardinal bitmasks and inner corners only for strictly higher-priority neighbors", function()
            local overlays = TerrainRenderer.computeTransitionOverlays(
                "dirt",
                { N = "abundant_grass", E = "beach", S = "abundant_grass", W = "dirt" },
                { NE = "abundant_grass", SE = "yellow_grass", SW = "beach", NW = "mountain_grass_b" }
            )
            -- Sorted ascending by priority: beach (E=2, SW corner), yellow_grass (SE corner),
            -- abundant_grass (N=1 + S=4 = 5; NE suppressed because N is abundant_grass),
            -- mountain_grass_b (NW corner)
            assert.are.equal(4, #overlays)
            assert.are.equal("beach", overlays[1].biome)
            assert.are.equal(2, overlays[1].cardinalMask)
            assert.are.equal(1, #overlays[1].corners)
            assert.are.equal("SW", overlays[1].corners[1])

            assert.are.equal("yellow_grass", overlays[2].biome)
            assert.are.equal(0, overlays[2].cardinalMask)
            assert.are.equal("SE", overlays[2].corners[1])

            assert.are.equal("abundant_grass", overlays[3].biome)
            assert.are.equal(5, overlays[3].cardinalMask)
            assert.are.equal(0, #overlays[3].corners)

            assert.are.equal("mountain_grass_b", overlays[4].biome)
            assert.are.equal("NW", overlays[4].corners[1])
        end)

        it("emits transition overlay instances with atlas mask UVs in buildChunkInstances", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local map = _G.state.map
                setTile(map, 0, 0, 5, 5, _G.terrainBiome.dirt, 0)
                setTile(map, 0, 0, 5, 4, _G.terrainBiome.abundantGrass, 0) -- N neighbor
                local instances = TerrainRenderer:buildChunkInstances(0, 0, _G.state)
                local foundTransition = false
                for _, inst in ipairs(instances) do
                    if inst[13] == TerrainRenderer.TILE_TYPE_TRANSITION then
                        foundTransition = true
                        local expectedMask = manifest.transitions.cardinal[1]
                        assert.are.equal(expectedMask.x, inst[11])
                        assert.are.equal(expectedMask.y, inst[12])
                    end
                end
                assert.is_true(foundTransition)
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("animated water and shoreline foam pass", function()
        it("computes 4-bit shoreline mask and emits foam overlays on water bordering dry land", function()
            assert.are.equal(0, TerrainRenderer.computeShorelineMask({ N = false, E = false, S = false, W = false }))
            assert.are.equal(11, TerrainRenderer.computeShorelineMask({ N = true, E = true, S = false, W = true }))

            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local map = _G.state.map
                setTile(map, 0, 0, 10, 10, _G.terrainBiome.sea, 0)
                setTile(map, 0, 0, 10, 9, _G.terrainBiome.beach, 0) -- N dry land -> mask 1
                setTile(map, 0, 0, 11, 10, _G.terrainBiome.beach, 0) -- E dry land -> mask 2 -> total 3
                local instances = TerrainRenderer:buildChunkInstances(0, 0, _G.state)
                local foundFoam = false
                for _, inst in ipairs(instances) do
                    if inst[13] == TerrainRenderer.TILE_TYPE_FOAM then
                        foundFoam = true
                        local expectedFoam = manifest.water.foam[3]
                        assert.are.equal(expectedFoam.x, inst[4])
                        assert.are.equal(expectedFoam.y, inst[5])
                    end
                end
                assert.is_true(foundFoam)
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)

        it("advances u_time and drives water shimmer + foam in shaders/terrain.glsl", function()
            TerrainRenderer:clear()
            TerrainRenderer:update(0.5)
            assert.is_true(math.abs(TerrainRenderer:getUniforms().u_time - 0.5) < 1e-6)
            local src = readFile("shaders/terrain.glsl")
            assert.is_truthy(src:find("uniform float u_time;", 1))
            assert.is_truthy(src:find("shimmer", 1))
            assert.is_truthy(src:find("glint", 1))
            assert.is_truthy(src:find("pulse", 1))
        end)
    end)
end)
