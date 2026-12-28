local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local PineTree = require("objects.Environment.PineTree")
local OakTree = require("objects.Environment.OakTree")
local ChestnutTree = require("objects.Environment.ChestnutTree")
local BirchTree = require("objects.Environment.BirchTree")
local Shrub = require("objects.Environment.Shrub")
local Stone = require("objects.Environment.Stone")
local Iron = require("objects.Environment.Iron")
local Rock_1x1 = require("objects.Environment.Rock_1x1")
local Rock_2x2 = require("objects.Environment.Rock_2x2")
local Rock_3x3 = require("objects.Environment.Rock_3x3")
local Rock_4x4 = require("objects.Environment.Rock_4x4")
local SmallGarden = require("objects.Structures.SmallGarden")
local MediumGarden = require("objects.Structures.MediumGarden")
local LargeGarden = require("objects.Structures.LargeGarden")
local buildings = require("objects.buildings")
local quaterniusRegistry = require("objects.quaternius_quads")
local envQuads = require("objects.Environment.env_quads")

local function collectAliases(clsName, parent)
    local out = {}
    for _, obj in pairs(_G.state.chunkObjects[0][0] or {}) do
        if obj.parent == parent and (obj.class.name == clsName) then
            out[#out + 1] = obj
        end
    end
    for gx = 0, _G.chunkWidth - 1 do
        for gy = 0, _G.chunkHeight - 1 do
            local cell = _G.state.object[0][0][gx][gy]
            if cell then
                for _, obj in ipairs(cell) do
                    if obj.parent == parent and obj.class.name == clsName and obj.tile and obj.tile ~= _G.emptyQuad then
                        local seen = false
                        for _, ex in ipairs(out) do
                            if ex == obj then seen = true break end
                        end
                        if not seen then out[#out + 1] = obj end
                    end
                end
            end
        end
    end
    return out
end

describe("Phase 4: Stylized Nature environment, harvest, rocks, gardens, and roads", function()
    local origState, origQuatAtlas, origDualGrid, origNewTerrain

    before_each(function()
        origState = _G.state
        origQuatAtlas = _G.quaterniusAtlas
        origDualGrid = _G.USE_DUAL_GRID_TERRAIN
        origNewTerrain = _G.USE_NEW_TERRAIN_RENDERER
        _G.quaterniusAtlas = { tag = "quaternius_env_test" }
        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
    end)

    after_each(function()
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = origState
        _G.quaterniusAtlas = origQuatAtlas
        _G.USE_DUAL_GRID_TERRAIN = origDualGrid
        _G.USE_NEW_TERRAIN_RENDERER = origNewTerrain
    end)

    it("registers all Phase 4 environment, harvest, garden, and road quads inside atlas bounds", function()
        local expected = {
            -- Standing trees + seasonal variants
            "env_pine_1", "env_pine_2", "env_pine_3", "env_pine_4", "env_pine_5",
            "env_pine_1_winter", "env_pine_4_olive",
            "env_oak_1", "env_oak_2", "env_oak_3", "env_oak_4", "env_oak_5",
            "env_oak_1_autumn", "env_oak_2_autumn", "env_oak_3_spring",
            "env_chestnut_1", "env_chestnut_2", "env_chestnut_3", "env_chestnut_4", "env_chestnut_5",
            "env_chestnut_1_autumn",
            "env_birch_1", "env_birch_2", "env_birch_3", "env_birch_4", "env_birch_1_autumn",
            "env_dead_1", "env_dead_2", "env_dead_3", "env_dead_4", "env_dead_5", "env_birch_dead_1",
            -- Rocks, stone outcrops, iron veins, desert biome rock
            "env_rock_1x1_1", "env_rock_1x1_2", "env_rock_1x1_3",
            "env_rock_2x2_1", "env_rock_2x2_2",
            "env_rock_3x3_1", "env_rock_3x3_2",
            "env_rock_4x4_1",
            "env_stone_1", "env_stone_2", "env_stone_3", "env_stone_4",
            "env_iron_1", "env_iron_2", "env_iron_3", "env_iron_4",
            "env_rock_desert_1",
            -- Shrubs & undergrowth
            "env_shrub_tall_1", "env_shrub_tall_2", "env_shrub_tall_3",
            "env_shrub_short_1", "env_shrub_short_2", "env_shrub_short_3",
            -- Gardens
            "env_small_garden_1", "env_small_garden_2", "env_small_garden_3",
            "env_small_garden_4", "env_small_garden_5", "env_small_garden_6",
            "env_medium_garden_1", "env_medium_garden_2", "env_medium_garden_3",
            "env_large_garden_1", "env_large_garden_2", "env_large_garden_3",
            -- Modular cobblestone paths
            "road_rockpath_square_wide", "road_rockpath_square_thin",
            "road_rockpath_square_small_1", "road_rockpath_square_small_2", "road_rockpath_square_small_3",
            "road_rockpath_round_wide", "road_rockpath_round_thin",
            "road_rockpath_round_small_1", "road_rockpath_round_small_2", "road_rockpath_round_small_3",
        }
        for _, species in ipairs({ "pine", "oak", "chestnut", "birch" }) do
            expected[#expected + 1] = "tree_" .. species .. "_stump"
            for i = 1, 7 do
                expected[#expected + 1] = "tree_" .. species .. "_fall_" .. i
            end
            for i = 1, 3 do
                expected[#expected + 1] = "tree_" .. species .. "_chop_" .. i
            end
        end

        for _, key in ipairs(expected) do
            local q = quaterniusRegistry.quads[key]
            assert.is_not_nil(q, "Missing Phase 4 quad: " .. key)
            local x, y, w, h = q:getViewport()
            assert.is_true(x >= 0 and y >= 0 and w > 0 and h > 0, "Invalid rect for " .. key)
            assert.is_true(x + w <= quaterniusRegistry.width and y + h <= quaterniusRegistry.height,
                "Out of atlas bounds: " .. key)
            assert.are.equal("quaternius", _G.getQuadAtlasTag(q))
        end

        for _, key in ipairs({
            "road_rockpath_square_wide", "road_rockpath_square_thin",
            "road_rockpath_round_wide", "road_rockpath_round_thin",
        }) do
            local q = quaterniusRegistry.quads[key]
            local _, _, w, h = q:getViewport()
            assert.are.equal(30, w)
            assert.are.equal(18, h)
            assert.are.same({ 1, -2 }, _G.quadOffset[q])
        end
    end)

    it("routes all 4 tree species through quaterniusMesh with pallete=0 and full chop/fall/stump lifecycle", function()
        local recorded = {}
        local qMesh = _G.state.quaterniusMesh[0][0]
        local origSetVertex = qMesh.setVertex
        qMesh.setVertex = function(_, idx, ...)
            recorded[idx] = { ... }
        end

        local specs = {
            { cls = PineTree, full = "Pine tree", med = "Medium pine tree", dead = "Dead pine tree", species = "pine", gx = 8 },
            { cls = OakTree, full = "Oak tree", med = "Medium oak tree", dead = "Dead oak tree", species = "oak", gx = 12 },
            { cls = ChestnutTree, full = "Chestnut tree", med = "Medium chestnut tree", dead = "Dead chestnut tree", species = "chestnut", gx = 16 },
            { cls = BirchTree, full = "Birch tree", med = "Medium birch tree", dead = "Dead birch tree", species = "birch", gx = 20 },
        }
        for _, sp in ipairs(specs) do
            local tree = sp.cls:new(sp.gx, 8, sp.full)
            tree:animate(0.016, true)
            assert.are.equal("quaternius", tree.vertAtlas)
            assert.are.equal(qMesh, tree.instancemesh)
            assert.are.equal(0, tree.pallete)
            assert.are.equal(7, tree.fallingAnimation:getTotalFrames())
            assert.are.equal(3, tree.chopAnimation:getTotalFrames())
            assert.are.equal(quaterniusRegistry.quads["tree_" .. sp.species .. "_stump"], tree.trunkTile)

            local v = recorded[tree.vertId]
            assert.is_not_nil(v)
            assert.are.equal(1, v[9]) -- sx
            assert.are.equal(1, v[10]) -- sy
            assert.are.equal(0, v[11]) -- pallete disabled for RGBA Quaternius sprite

            -- Chop until falling, finish falling, step chop frames, end at Stump
            tree.health = 0
            tree:cut()
            assert.is_true(tree.falling)
            tree:cutDown()()
            assert.is_true(tree.chop)
            assert.are.equal(2, (function()
                local res
                for _ = 1, 5 do
                    res = tree:cut()
                    if res == 2 then return res end
                end
                return res
            end)())
            assert.is_true(tree.stump)
            assert.are.equal("Stump", tree.type)
            assert.are.equal(1, tree.spriteScale)
            assert.are.equal(quaterniusRegistry.quads["tree_" .. sp.species .. "_stump"], tree.tile)
            assert.are.equal("quaternius", tree.vertAtlas)

            -- Verify medium scale anchor pinning & dead variant
            local med = sp.cls:new(sp.gx, 14, sp.med)
            med:animate(0.016, true)
            assert.are.equal(0.86, med.spriteScale)
            local mv = recorded[med.vertId]
            assert.is_not_nil(mv)
            assert.are.equal(0.86, mv[9])
            assert.are.equal(0.86, mv[10])
            assert.are.equal(0, mv[11])

            local dead = sp.cls:new(sp.gx, 18, sp.dead)
            dead:animate(0.016, true)
            assert.is_true(dead.dead)
            assert.are.equal("quaternius", dead.vertAtlas)
        end

        -- Verify PineTree serialize/deserialize round-trip keeps variant & spriteScale
        local p = PineTree:new(24, 24, "Small pine tree")
        p.variant = 4
        local payload = bitser.dumps(p:serialize())
        local loaded = PineTree:deserialize(bitser.loads(payload))
        assert.are.equal(4, loaded.variant)
        assert.are.equal(0.70, loaded.spriteScale)
        assert.are.equal(0, loaded.pallete)

        qMesh.setVertex = origSetVertex
    end)

    it("routes Shrub tall/short variants through quaterniusMesh with safe cut() and serialization", function()
        local tall = Shrub:new(6, 20, "Tall shrub")
        tall:animate()
        assert.are.equal("quaternius", tall.vertAtlas)
        assert.are.equal(_G.state.quaterniusMesh[0][0], tall.instancemesh)
        assert.are.equal(0, tall.pallete)

        local short = Shrub:new(8, 20, "Short shrub")
        short:animate()
        assert.are.equal("quaternius", short.vertAtlas)
        assert.are.equal(0, short.pallete)

        local saved = bitser.dumps(tall:serialize())
        local restored = Shrub:deserialize(bitser.loads(saved))
        assert.are.equal(tall.variant, restored.variant)
        assert.are.equal(0, restored.pallete)

        short:cut()
        assert.are.equal(0, short.health)
        short:cut()
        assert.is_true(short.toBeDeleted)
    end)

    it("aligns Rock_1x1..4x4 and Garden alias strips on exact topY inside quaterniusMesh", function()
        local r1 = Rock_1x1:new(2, 26)
        assert.are.equal("quaternius", r1.vertAtlas)

        local rockClasses = {
            { cls = Rock_2x2, alias = "Rock_2x2Alias", n = 2, gx = 6, gy = 26, key = "env_rock_2x2_1", neg = true },
            { cls = Rock_3x3, alias = "Rock_3x3Alias", n = 3, gx = 10, gy = 26, key = "env_rock_3x3_1", neg = true },
            { cls = Rock_4x4, alias = "Rock_4x4Alias", n = 4, gx = 16, gy = 26, key = "env_rock_4x4_1", neg = true },
        }
        for _, rc in ipairs(rockClasses) do
            local r = rc.cls:new(rc.gx, rc.gy, nil, 1)
            local structOffY = _G.quadMeta[quaterniusRegistry.quads[rc.key]].structureOffset[2]
            local expectedTopY = r.y + structOffY
            local aliases = collectAliases(rc.alias, r)
            assert.are.equal(2 * rc.n - 1, #aliases)
            for _, al in ipairs(aliases) do
                assert.are.equal("quaternius", al.vertAtlas)
                local actualTopY = al.y + (al.offsetY or 0)
                assert.are.equal(expectedTopY, actualTopY,
                    rc.alias .. " strip misaligned at (" .. al.gx .. "," .. al.gy .. ")")
            end
        end

        assert.is_true(_G.getClassByName("Rock_2x2Alias").unserializable)
        assert.is_true(_G.getClassByName("Rock_3x3Alias").unserializable)
        assert.is_true(_G.getClassByName("Rock_4x4Alias").unserializable)

        local gardenClasses = {
            { cls = SmallGarden, alias = "SmallGardenAlias", n = 2, count = 6, gx = 2, gy = 34, prefix = "env_small_garden_" },
            { cls = MediumGarden, alias = "MediumGardenAlias", n = 3, count = 3, gx = 2, gy = 40, prefix = "env_medium_garden_" },
            { cls = LargeGarden, alias = "LargeGardenAlias", n = 4, count = 3, gx = 2, gy = 48, prefix = "env_large_garden_" },
        }
        for _, gc in ipairs(gardenClasses) do
            local bSpec = buildings[gc.cls.name]
            assert.are.equal(gc.count, #bSpec.sprites)
            for idx = 1, gc.count do
                local gKey = gc.prefix .. idx
                assert.are.equal(quaterniusRegistry.quads[gKey], bSpec.sprites[idx].quad)
                local _, px, py = envQuads.getBuildingOffsets(gKey, gc.n)
                assert.are.equal(px, bSpec.sprites[idx].offsetX)
                assert.are.equal(py, bSpec.sprites[idx].offsetY)

                local gx = gc.gx + (idx - 1) * (gc.n + 1)
                local g = gc.cls:new(gx, gc.gy, idx)
                local structOffY = _G.quadMeta[quaterniusRegistry.quads[gKey]].structureOffset[2]
                local expectedTopY = g.y + structOffY
                local stripCount = 0
                for _, obj in ipairs(collectAliases(gc.alias, g)) do
                    if obj.tile and _G.getQuadAtlasTag(obj.tile) == "quaternius" then
                        stripCount = stripCount + 1
                        assert.are.equal("quaternius", obj.vertAtlas)
                        assert.are.equal(expectedTopY, obj.y + (obj.offsetY or 0),
                            gKey .. " strip misaligned at (" .. obj.gx .. "," .. obj.gy .. ")")
                    end
                end
                assert.are.equal(2 * gc.n - 1, stripCount)
            end
        end
    end)

    it("routes Stone and Iron outcrops onto quaterniusMesh under legacy fallback and serializes cleanly", function()
        _G.USE_DUAL_GRID_TERRAIN = false
        _G.USE_NEW_TERRAIN_RENDERER = false

        local s = Stone:new(30, 10, "Stone")
        local i = Iron:new(34, 10, "Iron")
        assert.are.equal("quaternius", s.vertAtlas)
        assert.are.equal("quaternius", i.vertAtlas)
        assert.are.equal(_G.state.quaterniusMesh[0][0], s.instancemesh)
        assert.are.equal(_G.state.quaterniusMesh[0][0], i.instancemesh)

        local sLoaded = Stone:deserialize(bitser.loads(bitser.dumps(s:serialize())))
        local iLoaded = Iron:deserialize(bitser.loads(bitser.dumps(i:serialize())))
        assert.are.equal(s.tileKey, sLoaded.tileKey)
        assert.are.equal(i.tileKey, iLoaded.tileKey)
        assert.are.equal("quaternius", sLoaded.vertAtlas)
        assert.are.equal("quaternius", iLoaded.vertAtlas)

        -- Verify Object serialization compatibility on restored rock
        local r = Rock_1x1:new(38, 10)
        local rData = r:serialize()
        local rLoaded = Rock_1x1:deserialize(bitser.loads(bitser.dumps(rData)))
        assert.are.equal(r.tileKey, rLoaded.tileKey)
        assert.are.equal("quaternius", rLoaded.vertAtlas)
        assert.is_true(Object.isInstanceOf(rLoaded, Rock_1x1))
    end)
end)
