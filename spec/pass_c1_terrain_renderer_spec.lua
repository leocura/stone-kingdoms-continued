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

describe("Pass C1: Strangler-Fig TerrainRenderer, Cliffs & Procedural 32x16 Atlas", function()
    describe("atlas and manifest integrity", function()
        it("exposes 1024x1024 atlas with 1px gutter and all 9 land biomes x 8 variants", function()
            assert.are.equal(1024, manifest.atlasWidth)
            assert.are.equal(1024, manifest.atlasHeight)
            assert.are.equal(1, manifest.gutter)
            assert.is_not_nil(love.filesystem.getInfo(manifest.atlasPath))

            local landBiomes = {
                "abundant_grass", "scarce_grass", "yellow_grass", "orange_grass",
                "pitch_grass", "mountain_grass_b", "dirt", "beach", "land_stones_1_white_rock",
            }
            for _, biome in ipairs(landBiomes) do
                local variants = manifest.ground[biome]
                assert.is_table(variants, "Missing ground biome " .. biome)
                assert.are.equal(8, #variants)
                for _, rect in ipairs(variants) do
                    assert.are.equal(32, rect.w)
                    assert.are.equal(16, rect.h)
                    assert.is_true(rect.x >= 1 and rect.y >= 1)
                end
            end
        end)

        it("includes cliff kit (4 strata + iron vein, lips, bases, corners) and slope skirts", function()
            assert.are.equal(4, #manifest.cliffs.left)
            assert.are.equal(4, #manifest.cliffs.right)
            assert.are.equal(16, manifest.cliffs.left[1].w)
            assert.are.equal(32, manifest.cliffs.left[1].h)
            assert.are.equal(16, manifest.cliffs.leftIron.w)
            assert.are.equal(32, manifest.cliffs.leftIron.h)
            assert.are.equal(16, manifest.cliffs.rightIron.w)
            assert.are.equal(32, manifest.cliffs.rightIron.h)
            assert.are.equal(4, #manifest.cliffs.lipLeft)
            assert.are.equal(4, #manifest.cliffs.baseLeft)
            assert.are.equal(4, #manifest.cliffs.corner)
            assert.are.equal(6, manifest.cliffs.corner[1].w)
            assert.are.equal(4, #manifest.slopes.grassLeft)
            assert.are.equal(4, #manifest.slopes.dirtRight)
        end)
    end)

    describe("pure cliff predicate, unified inferZ, and global tile hash", function()
        it("classifies delta >= 4 as cliff drop and 1..3 as gentle slope", function()
            assert.is_false(TerrainRenderer.isCliffDrop(0))
            assert.is_false(TerrainRenderer.isCliffDrop(1))
            assert.is_false(TerrainRenderer.isCliffDrop(3))
            assert.is_true(TerrainRenderer.isCliffDrop(4))
            assert.is_true(TerrainRenderer.isCliffDrop(12))
        end)

        it("matches unified inferZ(gx, gy, elevation) formula", function()
            local expected = (100 * 0.5 + 200 + (18 / 90)) / 3081
            assert.is_true(math.abs(TerrainRenderer.inferZ(100, 200, 18) - expected) < 1e-12)
        end)

        it("produces deterministic non-negative global hashes without chunk periodicity", function()
            local h1 = TerrainRenderer.tileHash(5, 7)
            local h2 = TerrainRenderer.tileHash(5, 7)
            local h3 = TerrainRenderer.tileHash(5 + 64, 7)
            assert.are.equal(h1, h2)
            assert.is_true(h1 >= 0)
            assert.are_not.equal(h1, h3)
        end)
    end)

    describe("strangler-fig seam & draw pipeline", function()
        it("skips objectMesh writes in Terrain:refreshTerrain and marks chunk dirty when flag is enabled", function()
            local prevState = _G.state
            local prevFlag = _G.USE_NEW_TERRAIN_RENDERER
            _G.USE_NEW_TERRAIN_RENDERER = true
            _G.state = State:new()
            local ok, err = pcall(function()
                TerrainRenderer:clear()
                setTile(_G.state.map, 0, 0, 2, 2, _G.terrainBiome.abundantGrass, 0)
                _G.state.Terrain.tertiaryTilesToUpdateInChunk[0][0][2][2] = true
                _G.state.Terrain:refreshTerrain(0, 0)
                assert.is_true(TerrainRenderer:isChunkDirty(0, 0))
                assert.are.equal(0, #_G.state.vertexKeeper[0][0].data)
            end)
            _G.state:destroy()
            _G.state = prevState
            _G.USE_NEW_TERRAIN_RENDERER = prevFlag
            assert.is_true(ok, tostring(err))
        end)

        it("emits left/right cliff faces, lip caps, base talus, and outer corner ridge for elevated tiles", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local map = _G.state.map
                setTile(map, 0, 0, 4, 4, _G.terrainBiome.abundantGrass, 8)
                local instances = TerrainRenderer:buildChunkInstances(0, 0, _G.state)
                -- 1 ground + (strata + lip + base) left + (strata + lip + base) right + 1 corner = 8
                assert.are.equal(8, #instances)
                -- Ground diamond at exact 32x16
                assert.are.equal(32, instances[1][8])
                assert.are.equal(16, instances[1][9])
                -- Left cliff strata height = deltaL * 2 = 16 px, cool shadow < right warm lighting
                local leftCliff = instances[2]
                local rightCliff = instances[5]
                assert.are.equal(16, leftCliff[8])
                assert.are.equal(16, leftCliff[9])
                assert.is_true(leftCliff[10] < rightCliff[10])
                -- Cliff Z strictly behind top diamond Z
                assert.is_true(leftCliff[3] < instances[1][3])
                -- Outer corner strip is 6 px wide
                local corner = instances[8]
                assert.are.equal(6, corner[8])
                assert.are.equal(16, corner[9])
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)

        it("emits gentle slope skirts for 1..3 height drops and suppresses grass risers on elevated water", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local map = _G.state.map
                -- Gentle hill (delta = 2)
                setTile(map, 0, 0, 6, 6, _G.terrainBiome.abundantGrass, 2)
                local hillInstances = TerrainRenderer:buildChunkInstances(0, 0, _G.state)
                -- 1 ground + 1 left slope + 1 right slope = 3
                assert.are.equal(3, #hillInstances)
                assert.are.equal(TerrainRenderer.TILE_TYPE_SLOPE, hillInstances[2][13])
                assert.are.equal(TerrainRenderer.TILE_TYPE_SLOPE, hillInstances[3][13])

                -- Elevated water surrounded by dry lower land: submerged rock bank only, no slopes
                setTile(map, 0, 0, 6, 6, _G.terrainBiome.none, 0)
                setTile(map, 0, 0, 8, 8, _G.terrainBiome.sea, 6)
                setTile(map, 0, 0, 8, 9, _G.terrainBiome.abundantGrass, 0)
                setTile(map, 0, 0, 9, 8, _G.terrainBiome.abundantGrass, 0)
                local waterInstances = TerrainRenderer:buildChunkInstances(0, 0, _G.state)
                -- (8,8) water + 2 submerged banks + (8,9) ground + (9,8) ground = 5
                assert.are.equal(5, #waterInstances)
                for _, inst in ipairs(waterInstances) do
                    assert.are_not.equal(TerrainRenderer.TILE_TYPE_SLOPE, inst[13])
                end
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)

        it("draws TerrainRenderer before DefenseController:drawGround and objects.draw in states/game.lua", function()
            local src = readFile("states/game.lua")
            local trPos = src:find("_G%.TerrainRenderer:draw%(%)", 1)
            local defPos = src:find("_G%.DefenseController:drawGround%(%)", 1)
            local objPos = src:find("objects%.draw%(%)", 1)
            assert.is_not_nil(trPos)
            assert.is_not_nil(defPos)
            assert.is_not_nil(objPos)
            assert.is_true(trPos < defPos)
            assert.is_true(defPos < objPos)
        end)
    end)
end)
