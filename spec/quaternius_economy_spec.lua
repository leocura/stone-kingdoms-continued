local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")
local Blacksmith = require("objects.Structures.Blacksmith")
local Armorer = require("objects.Structures.Armorer")
local Armoury = require("objects.Structures.Armoury")
local Fletcher = require("objects.Structures.Fletcher")
local Poleturner = require("objects.Structures.Poleturner")
local TannerWorkshop = require("objects.Structures.TannerWorkshop")
local Bakery = require("objects.Structures.Bakery")
local Brewery = require("objects.Structures.Brewery")
local WoodcutterHut = require("objects.Structures.WoodcutterHut")
local HunterHut = require("objects.Structures.HunterHut")
local Quarry = require("objects.Structures.Quarry")
local Mine = require("objects.Structures.Mine")
local OxTether = require("objects.Structures.OxTether")
local PitchRig = require("objects.Structures.PitchRig")
local Windmill = require("objects.Structures.Windmill")
local WheatFarm = require("objects.Structures.WheatFarm")
local HopsFarm = require("objects.Structures.HopsFarm")
local DairyFarm = require("objects.Structures.DairyFarm")
local Orchard = require("objects.Structures.Orchard")
local Barracks = require("objects.Structures.Barracks")
local StoneBarracks = require("objects.Structures.StoneBarracks")
local Stable = require("objects.Structures.Stable")
local EngineersGuild = require("objects.Structures.EngineersGuild")
local TunnelersGuild = require("objects.Structures.TunnelersGuild")
local ArcheryTarget = require("objects.Structures.ArcheryTarget")
local MeleeTarget = require("objects.Structures.MeleeTarget")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local buildings = require("objects.buildings")
local quaterniusRegistry = require("objects.quaternius_quads")
local envQuads = require("objects.Environment.env_quads")

local function assertCenterStripAligned(obj, aliasClass, nTiles)
    local tiles = nTiles - 1
    assert.are.equal("quaternius", obj.vertAtlas, "expected quaternius vertAtlas on " .. obj.class.name)
    assert.are.equal("quaternius", _G.getQuadAtlasTag(obj.tile))
    local refTopY = (obj.gx + obj.gy) * 8 + obj.offsetY
    for tile = 1, tiles do
        local left = _G.objectFromClassAtGlobal(obj.gx, obj.gy + (tiles - tile + 1), aliasClass)
        assert.is_truthy(left, "missing left strip " .. tile .. " for " .. obj.class.name)
        assert.are.equal("quaternius", left.vertAtlas)
        assert.are.equal(refTopY, (left.gx + left.gy) * 8 + left.offsetY,
            "left strip topY mismatch on " .. obj.class.name .. " #" .. tile)

        local right = _G.objectFromClassAtGlobal(obj.gx + tile, obj.gy, aliasClass)
        assert.is_truthy(right, "missing right strip " .. tile .. " for " .. obj.class.name)
        assert.are.equal("quaternius", right.vertAtlas)
        assert.are.equal(16, right.offsetX,
            "right strip offsetX must be 16 on " .. obj.class.name .. " #" .. tile)
        assert.are.equal(refTopY, (right.gx + right.gy) * 8 + right.offsetY,
            "right strip topY mismatch on " .. obj.class.name .. " #" .. tile)
    end
end

describe("Phase 6: Workshops, Extraction, Agriculture, Guilds & Stockpile Fill States", function()
    local origState, origQuatAtlas, origBuildStart

    before_each(function()
        origState = _G.state
        origQuatAtlas = _G.quaterniusAtlas
        origBuildStart = _G.BuildController and _G.BuildController.start
        _G.quaterniusAtlas = { tag = "quaternius_economy_test" }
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
        if _G.BuildController then
            _G.BuildController.start = origBuildStart
        end
    end)

    it("registers all 42 Phase 6 building sprites, 456 fill sprites, and 25 UI icons", function()
        local buildingKeys = {
            "blacksmith", "blacksmith_interior", "armorer", "armorer_interior",
            "armoury", "armoury_interior", "fletcher", "fletcher_interior",
            "poleturner", "poleturner_interior", "tanner", "tanner_interior",
            "bakery", "bakery_interior", "brewery", "brewery_interior",
            "woodcutter_hut", "hunter_hut", "quarry", "mine", "ox_tether", "pitch_rig",
            "windmill_1", "windmill_2", "windmill_3", "windmill_4",
            "windmill_5", "windmill_6", "windmill_7", "windmill_8",
            "wheat_farm", "hops_farm", "dairy_farm", "orchard",
            "barracks", "stone_barracks", "stable", "engineers_guild", "tunnelers_guild",
            "archery_target", "melee_target", "stockpile",
        }
        local fillCounts = {
            wood_stockpile = 48, stone_stockpile = 48, iron_stockpile = 48,
            wheat_stockpile = 32, flour_stockpile = 32, hops_stockpile = 16,
            kegs_stockpile = 16, pitch_stockpile = 16,
            apple_goods = 8, bread_goods = 32, cheese_goods = 16, meat_goods = 16,
            bow_goods = 16, crossbow_goods = 16, spear_goods = 16, pike_goods = 16,
            mace_goods = 16, sword_goods = 16, leather_goods = 16, shield_goods = 16,
        }
        assert.is_true(quaterniusRegistry.width <= 4096 and quaterniusRegistry.height <= 4096)

        local function checkKey(key)
            local q = quaterniusRegistry.quads[key]
            assert.is_truthy(q, "missing quad: " .. key)
            local meta = quaterniusRegistry.meta[q]
            assert.are.equal("quaternius", meta.atlas)
            assert.is_true(meta.x >= 0 and meta.y >= 0)
            assert.is_true(meta.x + meta.width <= quaterniusRegistry.width, "x overflow: " .. key)
            assert.is_true(meta.y + meta.height <= quaterniusRegistry.height, "y overflow: " .. key)
        end

        for _, key in ipairs(buildingKeys) do
            checkKey(key)
        end
        local totalFills = 0
        for prefix, maxN in pairs(fillCounts) do
            for i = 1, maxN do
                checkKey(prefix .. "_" .. tostring(i))
                totalFills = totalFills + 1
            end
        end
        assert.are.equal(456, totalFills)

        local icons = {
            "blacksmith_ab.png", "armorer_ab.png", "armoury_ab.png", "fletcher_ab.png",
            "poleturner_ab.png", "tanner_ab.png", "bakery_ab.png", "brewery_ab.png",
            "woodcutter_hut_ab.png", "hunter_ab.png", "quarry_ab.png", "iron_mine_ab.png",
            "ox_ab.png", "pitch_rig_ab.png", "windmill_ab.png",
            "wheat_farm_ab.png", "hops_ab.png", "cheese_farm_ab.png", "apple_farm_ab.png",
            "barracks_ab.png", "stoneBarracks_ab.png", "stable_ab.png",
            "engineersGuild_ab.png", "tunnelersGuild_ab.png", "stockpile_ab.png",
        }
        for _, name in ipairs(icons) do
            assert.is_not_nil(love.filesystem.getInfo("assets/ui/" .. name), "missing icon: " .. name)
        end
    end)

    it("wires all 8 artisan workshops with seamless strips and exterior/interior hover cutaways", function()
        local cases = {
            { cls = Blacksmith, alias = "BlacksmithAlias", key = "blacksmith", gx = 4, gy = 4 },
            { cls = Armorer, alias = "ArmorerAlias", key = "armorer", gx = 10, gy = 4 },
            { cls = Armoury, alias = "ArmouryAlias", key = "armoury", gx = 16, gy = 4 },
            { cls = Fletcher, alias = "FletcherAlias", key = "fletcher", gx = 22, gy = 4 },
            { cls = Poleturner, alias = "PoleturnerAlias", key = "poleturner", gx = 28, gy = 4 },
            { cls = TannerWorkshop, alias = "TannerWorkshopAlias", key = "tanner", gx = 4, gy = 12 },
            { cls = Bakery, alias = "BakeryAlias", key = "bakery", gx = 10, gy = 12 },
            { cls = Brewery, alias = "BreweryAlias", key = "brewery", gx = 16, gy = 12 },
        }
        for _, c in ipairs(cases) do
            local obj = c.cls:new(c.gx, c.gy)
            assertCenterStripAligned(obj, c.alias, 4)

            if c.cls == Armoury then
                _G.BuildingManager:add(obj)
            end
            obj:enterHover(false)
            assert.are.equal(c.key .. "_interior", _G.quadMeta[obj.tile].parentKey)
            assertCenterStripAligned(obj, c.alias, 4)

            obj:exitHover(false)
            assert.are.equal(c.key, _G.quadMeta[obj.tile].parentKey)
            assertCenterStripAligned(obj, c.alias, 4)
            if c.cls == Armoury then
                _G.BuildingManager:remove(obj)
            end

            local bEntry = buildings[c.cls.name]
            assert.is_truthy(bEntry, "missing buildings entry: " .. c.cls.name)
            assert.are.equal(quaterniusRegistry.quads[c.key], bEntry.quad)
            local _, px, py = envQuads.getBuildingOffsets(c.key, 4)
            assert.are.equal(px, bEntry.offsetX)
            assert.are.equal(py, bEntry.offsetY)
        end
    end)

    it("wires extraction, agricultural, military, guild, target, and windmill 8-frame rotation", function()
        local cases = {
            { cls = WoodcutterHut, alias = "WoodcutterHutAlias", n = 3, key = "woodcutter_hut", gx = 4, gy = 22 },
            { cls = HunterHut, alias = "HunterHutAlias", n = 3, key = "hunter_hut", gx = 10, gy = 22 },
            { cls = Quarry, alias = "QuarryAlias", n = 6, key = "quarry", gx = 16, gy = 22 },
            { cls = Mine, alias = "MineAlias", n = 4, key = "mine", gx = 26, gy = 22 },
            { cls = OxTether, alias = "OxTetherAlias", n = 2, key = "ox_tether", gx = 34, gy = 22 },
            { cls = PitchRig, alias = "PitchRigAlias", n = 4, key = "pitch_rig", gx = 4, gy = 30 },
            { cls = Windmill, alias = "WindmillAlias", n = 3, key = "windmill_1", gx = 12, gy = 30 },
            { cls = WheatFarm, alias = "WheatFarmAlias", n = 3, key = "wheat_farm", gx = 18, gy = 30 },
            { cls = HopsFarm, alias = "HopsFarmAlias", n = 3, key = "hops_farm", gx = 32, gy = 30 },
            { cls = DairyFarm, alias = "DairyFarmAlias", n = 3, key = "dairy_farm", gx = 4, gy = 46 },
            { cls = Orchard, alias = "OrchardAlias", n = 3, key = "orchard", gx = 18, gy = 46 },
            { cls = Barracks, alias = "BarracksAlias", n = 5, key = "barracks", gx = 34, gy = 46 },
            { cls = StoneBarracks, alias = "StoneBarracksAlias", n = 5, key = "stone_barracks", gx = 4, gy = 60 },
            { cls = Stable, alias = "StableAlias", n = 6, key = "stable", gx = 12, gy = 60 },
            { cls = EngineersGuild, alias = "EngineersGuildAlias", n = 5, key = "engineers_guild", gx = 22, gy = 60 },
            { cls = TunnelersGuild, alias = "TunnelersGuildAlias", n = 5, key = "tunnelers_guild", gx = 30, gy = 60 },
            { cls = Stockpile, alias = "StockpileAlias", n = 5, key = "stockpile", gx = 40, gy = 4 },
        }
        local wm
        for _, c in ipairs(cases) do
            local obj = c.cls:new(c.gx, c.gy)
            assertCenterStripAligned(obj, c.alias, c.n)
            if c.cls == Windmill then
                wm = obj
            end
            local bEntry = buildings[c.cls.name]
            assert.is_truthy(bEntry, "missing buildings entry: " .. c.cls.name)
            assert.are.equal(quaterniusRegistry.quads[c.key], bEntry.quad)
        end

        -- Windmill sail frame rotation swaps strips seamlessly without vertical drift
        local baseTopY = (wm.gx + wm.gy) * 8 + wm.offsetY
        for f = 1, 8 do
            wm:setSailFrame(f)
            assert.are.equal("windmill_" .. f, _G.quadMeta[wm.tile].parentKey)
            assert.are.equal(baseTopY, (wm.gx + wm.gy) * 8 + wm.offsetY)
            assertCenterStripAligned(wm, "WindmillAlias", 3)
        end

        local arch = ArcheryTarget:new(48, 48)
        local melee = MeleeTarget:new(50, 48)
        assert.are.equal("quaternius", arch.vertAtlas)
        assert.are.equal("quaternius", melee.vertAtlas)
        assert.are.equal(quaterniusRegistry.quads["archery_target"], arch.tile)
        assert.are.equal(quaterniusRegistry.quads["melee_target"], melee.tile)
    end)

    it("transitions multi-level Stockpile, Granary, and Armoury fill visuals across 1..N levels", function()
        local sp = Stockpile:new(10, 10)
        assert.is_true(sp:store("wood"))
        local p1 = sp.stockpile[1]
        assert.are.equal(1, p1.quantity)
        assert.are.equal(quaterniusRegistry.quads["wood_stockpile_1"], p1.id.tile)
        assert.are.equal("quaternius", p1.id.vertAtlas)
        assert.are.equal(0, p1.id.offsetX)
        assert.are.equal(-10, p1.id.offsetY)
        for _ = 2, 48 do
            assert.is_true(sp:store("wood"))
        end
        assert.are.equal(48, p1.quantity)
        assert.are.equal(quaterniusRegistry.quads["wood_stockpile_48"], p1.id.tile)
        assert.is_true(sp:store("stone"))
        assert.are.equal(quaterniusRegistry.quads["stone_stockpile_1"], sp.stockpile[2].id.tile)
        assert.is_true(sp:store("ale"))
        assert.are.equal(quaterniusRegistry.quads["kegs_stockpile_1"], sp.stockpile[3].id.tile)
        assert.is_true(sp:store("tar"))
        assert.are.equal(quaterniusRegistry.quads["pitch_stockpile_1"], sp.stockpile[4].id.tile)
        assert.is_true(sp:take("tar"))
        assert.are.equal("legacy", sp.stockpile[4].id.vertAtlas)

        local gr = Granary:new(20, 10)
        assert.is_true(gr:store(FOOD.apples))
        assert.are.equal(quaterniusRegistry.quads["apple_goods_1"], gr.foodpile[1].id.tile)
        assert.are.equal("quaternius", gr.foodpile[1].id.vertAtlas)
        assert.is_true(gr:store(FOOD.bread))
        assert.are.equal(quaterniusRegistry.quads["bread_goods_1"], gr.foodpile[2].id.tile)

        local am = Armoury:new(30, 10)
        assert.is_true(am:store(WEAPON.sword))
        assert.are.equal(quaterniusRegistry.quads["sword_goods_1"], am.weaponpile[1].id.tile)
        assert.are.equal("quaternius", am.weaponpile[1].id.vertAtlas)
        for _ = 2, 16 do
            assert.is_true(am:store(WEAPON.sword))
        end
        assert.are.equal(quaterniusRegistry.quads["sword_goods_16"], am.weaponpile[1].id.tile)
    end)

    it("preserves quaternius atlas routing and filled stockpile state across bitser save/load", function()
        _G.BuildController.start = true
        local sp = Stockpile:new(12, 12)
        sp:store("wood")
        sp:store("wood")
        sp:store("iron")
        Blacksmith:new(20, 12)
        Windmill:new(28, 12)
        Granary:new(36, 12):store(FOOD.cheese)

        local payload = bitser.dumps(_G.state:serialize())
        _G.state:destroy()

        _G.state = State:new()
        _G.state.newGame = true
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.state:deserialize(bitser.loads(payload))

        local rsp = _G.objectFromClassAtGlobal(12, 12, Stockpile)
        assert.is_truthy(rsp)
        assert.are.equal("quaternius", rsp.vertAtlas)
        assert.are.equal(2, rsp.stockpile[1].quantity)
        assert.are.equal(quaterniusRegistry.quads["wood_stockpile_2"], rsp.stockpile[1].id.tile)
        assert.are.equal(quaterniusRegistry.quads["iron_stockpile_1"], rsp.stockpile[2].id.tile)

        local rbs = _G.objectFromClassAtGlobal(20, 12, Blacksmith)
        assert.is_truthy(rbs)
        assert.are.equal("quaternius", rbs.vertAtlas)

        local rwm = _G.objectFromClassAtGlobal(28, 12, Windmill)
        assert.is_truthy(rwm)
        assert.are.equal("quaternius", rwm.vertAtlas)

        local rgr = _G.objectFromClassAtGlobal(36, 12, Granary)
        assert.is_truthy(rgr)
        assert.are.equal("quaternius", rgr.vertAtlas)
        assert.are.equal(quaterniusRegistry.quads["cheese_goods_1"], rgr.foodpile[1].id.tile)
    end)
end)
