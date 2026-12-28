local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local ffi = require("ffi")

-- Capture _G keys BEFORE requiring any Phase 1 module to prove zero _G pollution.
local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local Registry = require("src.core.registry")
local Clock = require("src.core.clock")
local FfiDefs = require("src.ecs.ffi_defs")
local Pool = require("src.ecs.pool")
local World = require("src.ecs.world")

local Quads = require("src.assets.quads")
local Animations = require("src.assets.animations")
local ColorTables = require("src.assets.colortables")
local Audio = require("src.assets.audio")
local Locale = require("src.assets.locale")

local Biomes = require("src.data.biomes")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")
local Recipes = require("src.data.recipes")
local Units = require("src.data.units")
local Lords = require("src.data.lords")
local Missions = require("src.data.missions")

local globalsAfterNew = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsAfterNew[#globalsAfterNew + 1] = k
    end
end

local function loadLegacyMission(missionId)
    local FOOD = require("objects.Enums.Food")
    local RESOURCES = require("objects.Enums.Resources")
    local WEAPON = require("objects.Enums.Weapon")
    local SID = require("objects.Controllers.LanguageController").lines
    local path = "saves/Missions/" .. missionId .. ".lua"
    local src = love.filesystem.read("string", path)
    assert.is_string(src)
    local chunk = assert(loadstring(src, "@" .. path))
    local fakeG = {
        class = function()
            local c = {}
            c.__index = c
            function c:new()
                local o = setmetatable({}, c)
                if o.initialize then
                    o:initialize()
                end
                return o
            end
            return c
        end,
    }
    setfenv(chunk, {
        _G = fakeG,
        require = function(modName)
            if modName == "objects.Enums.Food" then return FOOD end
            if modName == "objects.Enums.Resources" then return RESOURCES end
            if modName == "objects.Enums.Weapon" then return WEAPON end
            if modName == "objects.Controllers.LanguageController" then return { lines = SID } end
            error("Unexpected require in mission: " .. tostring(modName))
        end,
        pairs = pairs,
        ipairs = ipairs,
        type = type,
        table = table,
        math = math,
    })
    return chunk()
end

local function listLuaBasenames(dirPath)
    local items = love.filesystem.getDirectoryItems(dirPath)
    local names = {}
    for i = 1, #items do
        local name = items[i]
        if name:sub(-4) == ".lua" then
            names[#names + 1] = name:sub(1, -5)
        end
    end
    table.sort(names)
    return names
end

local function listSubdirs(dirPath)
    local items = love.filesystem.getDirectoryItems(dirPath)
    local names = {}
    for i = 1, #items do
        local info = love.filesystem.getInfo(dirPath .. "/" .. items[i])
        if info and info.type == "directory" then
            names[#names + 1] = items[i]
        end
    end
    table.sort(names)
    return names
end

describe("Phase 1: Pure module purity & Registry", function()
    it("causes zero _G mutations when requiring all src/ modules", function()
        assert.are.same({}, globalsAfterNew)
    end)

    it("builds immutable bidirectional integer registries", function()
        local reg = Registry.new("test_enum", { "alpha", "beta", "gamma" })
        assert.are.equal(3, reg:count())
        assert.are.equal(1, reg:id("alpha"))
        assert.are.equal(3, reg:id("gamma"))
        assert.are.equal("beta", reg:slug(2))
        assert.are.equal(2, reg.ID.beta)
        assert.are.equal("alpha", reg.NAME[1])
        assert.is_true(reg:has("alpha"))
        assert.is_false(reg:has("missing"))
        assert.has_error(function()
            reg.ID.delta = 4
        end)
        assert.has_error(function()
            reg.extra = 123
        end)
        assert.has_error(function()
            Registry.new("dup", { "x", "x" })
        end)
        assert.has_error(function()
            Registry.new("dup_id", { { slug = "a", id = 5 }, { slug = "b", id = 5 } })
        end)

        local zeroReg = Registry.new("zero_based", { "none", "one" }, { startId = 0 })
        assert.are.equal(0, zeroReg:id("none"))
        assert.are.equal(1, zeroReg:id("one"))
    end)
end)

describe("Phase 1: Fixed-tick deterministic SimulationClock", function()
    it("produces bit-for-bit identical outcomes at 1x vs 10x speed", function()
        local function runSim(speed, frames, frameDt)
            local clock = Clock.new({ speed = speed, hz = 30 })
            local x = ffi.new("int32_t[1]", 0)
            local ticksSeen = 0
            local checksum = 0
            for _ = 1, frames do
                clock:advance(frameDt, function(dt, tick)
                    assert.are.equal(1 / 30, dt)
                    ticksSeen = ticksSeen + 1
                    x[0] = x[0] + ((tick * 17 + 3) % 13)
                    checksum = (checksum * 31 + x[0] + tick) % 2147483647
                end)
            end
            return clock:getTick(), ticksSeen, tonumber(x[0]), checksum
        end

        local t1, n1, x1, c1 = runSim(1, 300, 1 / 30)
        local t10, n10, x10, c10 = runSim(10, 30, 1 / 30)
        assert.are.equal(300, t1)
        assert.are.equal(t1, t10)
        assert.are.equal(n1, n10)
        assert.are.equal(x1, x10)
        assert.are.equal(c1, c10)
    end)

    it("respects pause and frame dt clamping", function()
        local clock = Clock.new({ speed = 1, hz = 30, maxFrameDt = 0.1 })
        clock:setPaused(true)
        local steps = clock:advance(1.0, function() end)
        assert.are.equal(0, steps)
        assert.are.equal(0, clock:getTick())

        clock:setPaused(false)
        steps = clock:advance(5.0, function() end)
        -- Clamped to 0.1s at 30 Hz = 3 ticks
        assert.are.equal(3, steps)
        assert.are.equal(3, clock:getTick())
    end)
end)

describe("Phase 1: 100% FFI ECS Kernel", function()
    it("packs generational entity IDs and rejects NULL_EID", function()
        assert.are.equal(0, FfiDefs.NULL_EID)
        assert.are.equal(131072, FfiDefs.MAX_ENTITIES)
        local eid = FfiDefs.packEid(42, 7)
        assert.are.equal(42, FfiDefs.eidSlot(eid))
        assert.are.equal(7, FfiDefs.eidGen(eid))
        assert.are.equal(20, FfiDefs.sizeof("SK_Position"))
        assert.are.equal(4, FfiDefs.sizeof("SK_Footprint"))
        assert.are.equal(10, FfiDefs.sizeof("SK_Visual"))
        assert.are.equal(12, FfiDefs.sizeof("SK_Health"))
        assert.are.equal(8, FfiDefs.sizeof("SK_Flora"))
        assert.are.equal(8, FfiDefs.sizeof("SK_Deposit"))
        assert.are.equal(24, FfiDefs.sizeof("SK_Motion"))
        assert.are.equal(6, FfiDefs.sizeof("SK_Waypoint"))
        assert.are.equal(6, FfiDefs.sizeof("SK_NavCell"))
    end)

    it("supports O(1) swap-remove and raw byte round-trip on FFI pools", function()
        local pool = Pool.new("Position", "SK_Position", 64)
        local e1 = FfiDefs.packEid(0, 1)
        local e2 = FfiDefs.packEid(1, 1)
        local e3 = FfiDefs.packEid(2, 1)

        local p1, c1 = pool:add(e1)
        assert.is_true(c1)
        assert.are.equal("cdata", type(p1))
        p1.fx, p1.fy, p1.gx, p1.gy = 100, 200, 1, 2

        local p2 = pool:add(e2)
        p2.fx, p2.fy, p2.gx, p2.gy = 300, 400, 3, 4

        local p3 = pool:add(e3)
        p3.fx, p3.fy, p3.gx, p3.gy = 500, 600, 5, 6

        assert.are.equal(3, pool:size())
        -- Swap-remove middle element (e2 -> replaced by e3)
        assert.is_true(pool:remove(e2))
        assert.is_false(pool:remove(e2))
        assert.are.equal(2, pool:size())
        assert.is_false(pool:has(e2))
        assert.are.equal(100, pool:get(e1).fx)
        assert.are.equal(500, pool:get(e3).fx)
        assert.are.equal(6, pool:get(e3).gy)

        -- Raw byte export/import round-trip
        local count, elemSize, eidsBytes, dataBytes = pool:exportBytes()
        assert.are.equal(2, count)
        assert.are.equal(20, elemSize)

        local pool2 = Pool.new("Position", "SK_Position", 64)
        pool2:importBytes(count, eidsBytes, dataBytes)
        assert.are.equal(2, pool2:size())
        assert.are.equal(100, pool2:get(e1).fx)
        assert.are.equal(500, pool2:get(e3).fx)
        assert.is_nil(pool2:get(e2))

        -- Remove remaining elements including last element
        assert.is_true(pool:remove(e3))
        assert.is_true(pool:remove(e1))
        assert.are.equal(0, pool:size())
    end)

    it("recycles entity slots with incremented generations and cascades component removal", function()
        local world = World.new({ worldW = 64, worldH = 64, maxEntities = 1024, capacities = { Position = 64, Health = 64 } })
        local a = world:create()
        assert.is_true(a ~= 0)
        assert.is_true(world:alive(a))
        assert.are.equal(0, FfiDefs.eidSlot(a))
        assert.are.equal(1, FfiDefs.eidGen(a))

        local pos = world:add("Position", a)
        pos.gx, pos.gy = 10, 20
        local hp = world:add("Health", a)
        hp.hp, hp.max_hp = 75, 100

        assert.is_true(world:destroy(a))
        assert.is_false(world:alive(a))
        assert.is_nil(world:get("Position", a))
        assert.is_nil(world:get("Health", a))
        assert.are.equal(0, world:getPool("Position"):size())
        assert.are.equal(0, world:getPool("Health"):size())

        -- Recreated entity reuses slot 0 with generation 2; old eid stays invalid
        local a2 = world:create()
        assert.are.equal(0, FfiDefs.eidSlot(a2))
        assert.are.equal(2, FfiDefs.eidGen(a2))
        assert.is_false(world:alive(a))
        assert.is_true(world:alive(a2))
        assert.is_nil(world:get("Position", a))

        -- Dirty-tile & dirty-chunk bitsets
        assert.is_true(world:markTileDirty(5, 7))
        assert.is_true(world:markTileDirty(33, 35))
        assert.is_true(world:isTileDirty(5, 7))
        assert.is_true(world:isChunkDirty(0, 0))
        assert.is_true(world:isChunkDirty(1, 1))
        assert.is_false(world:isChunkDirty(1, 0))
        local seenTiles = {}
        world:forEachDirtyTile(function(gx, gy)
            seenTiles[#seenTiles + 1] = gx .. "," .. gy
        end)
        assert.are.same({ "5,7", "33,35" }, seenTiles)
        world:clearDirtyTiles()
        world:clearDirtyChunks()
        assert.are.equal(0, world.dirtyTileCount)
        assert.are.equal(0, world.dirtyChunkCount)

        -- Ordered deterministic system runner
        local log = {}
        world:addSystem("late", function() log[#log + 1] = "late" end, 10)
        world:addSystem("early1", function() log[#log + 1] = "early1" end, 1)
        world:addSystem("early2", function() log[#log + 1] = "early2" end, 1)
        world:step(1 / 30, 1)
        assert.are.same({ "early1", "early2", "late" }, log)

        -- Directory export/import round-trip
        local dir = world:exportDirectory()
        local w2 = World.new({ worldW = 64, worldH = 64, maxEntities = 1024, capacities = { Position = 64, Health = 64 } })
        w2:importDirectory(dir)
        assert.is_true(w2:alive(a2))
        assert.is_false(w2:alive(a))
        assert.are.equal(1, w2:getAliveCount())
    end)

    it("supports default canonical 131,072 entity capacity", function()
        local world = World.new({ worldW = 1024, worldH = 1024 })
        assert.are.equal(131072, world.maxEntities)
        assert.are.equal(32, world.chunksW)
        assert.are.equal(32, world.chunksH)
        local eid = world:create()
        assert.is_true(world:alive(eid))
        assert.is_true(world:memoryBytes() < 32 * 1024 * 1024)
    end)
end)

describe("Phase 1: Lossless Asset Extraction Parity", function()
    it("loads legacy and Quaternius quads & offsets cleanly without touching _G", function()
        local before = {}
        for k in pairs(_G) do before[k] = true end
        local q = Quads.load()
        for k in pairs(_G) do
            assert.is_true(before[k], "Quads.load leaked global: " .. tostring(k))
        end

        assert.is_true(q:getLegacyCount() >= 38000)
        assert.is_true(q:getQuaterniusCount() >= 600)
        assert.is_not_nil(q:getLegacyRect("tile_buildings_stone_wall_full (1)"))
        assert.is_not_nil(q:getLegacyOffset("spearman_falling_e (1)"))
        local apoMeta = q:getQuaterniusMeta("apothecary")
        assert.is_not_nil(apoMeta)
        assert.are.equal("apothecary", apoMeta.prefabId)
        assert.are.same({ 6, 6 }, apoMeta.footprintTiles)
        assert.are.equal(q:getLegacyCount(), q.legacyRegistry:count())
        assert.are.equal(q:getQuaterniusCount(), q.quaterniusRegistry:count())
    end)

    it("covers all 20 legacy unit animation modules", function()
        local legacyAnims = listLuaBasenames("objects/Animations")
        assert.are.equal(20, #legacyAnims)
        assert.are.equal(#legacyAnims, Animations.SET_REGISTRY:count())
        for i = 1, #legacyAnims do
            local name = legacyAnims[i]
            assert.is_true(Animations.SET_REGISTRY:has(name), "Missing animation set: " .. name)
            assert.is_true(#Animations.listClipNames(name) > 0, "Empty animation set: " .. name)
        end
        assert.are.equal(24, #Animations.getClipKeys("Archer", "body_archer_attack_1_n"))
        assert.are.equal(24, #Animations.getClipKeys("Peasant", "fr_idling_east_1"))
    end)

    it("covers all 49 colortable directories including Shrub's 20 palettes", function()
        local dirs = listSubdirs("colortables")
        assert.are.equal(49, #dirs)
        assert.are.equal(49, ColorTables.REGISTRY:count())
        for i = 1, #dirs do
            local d = dirs[i]
            assert.is_true(ColorTables.REGISTRY:has(d), "Missing colortable dir: " .. d)
            assert.is_true(ColorTables.getCount(d) >= 10)
            assert.is_not_nil(love.filesystem.getInfo(ColorTables.getPalettePath(d, 1)))
        end
        assert.are.equal(20, ColorTables.getCount("Shrub"))
    end)

    it("matches legacy sounds/fx, fx_volume, speech, and music tables 1:1", function()
        local legacyVol = require("sounds.fx_volume")
        local legacyMusic = require("sounds.music")
        local volCount = 0
        for k, lim in pairs(legacyVol) do
            volCount = volCount + 1
            assert.are.same(lim, Audio.FX_VOLUME_LIMITS[k], "Volume limit mismatch for: " .. k)
        end
        assert.is_true(volCount >= 750)
        assert.is_true(Audio.FX_REGISTRY:count() >= 760)
        assert.is_true(Audio.SPEECH_REGISTRY:count() >= 84)
        assert.are.equal(#legacyMusic.menu, #Audio.MUSIC_PLAYLISTS.menu)
        assert.are.equal(#legacyMusic.peaceful, #Audio.MUSIC_PLAYLISTS.peaceful)
        assert.are.equal(#legacyMusic.combat, #Audio.MUSIC_PLAYLISTS.combat)
        assert.is_string(Audio.resolveFxPath("shieldclick", "eng"))
        assert.is_string(Audio.resolveSpeechPath("adjacent_stockpile", "eng"))
    end)

    it("loads base YAML strings and switches locale without touching _G", function()
        local loc = Locale.new({ lang = "ENG" })
        assert.are.equal("ENG", loc.currentLanguage)
        assert.is_string(loc:get("mission1.name"))
        assert.is_true(loc:loadLanguage("POR"))
        assert.are.equal("POR", loc.currentLanguage)
        assert.is_false(loc:loadLanguage("../../etc/passwd"))
        assert.are.equal("ENG", loc.currentLanguage)
    end)
end)

describe("Phase 1: Exhaustive Gameplay Data Parity Against Legacy", function()
    it("matches every key, footprint, and cost in objects/buildings.lua and all 98 Structures", function()
        local legacyBuildings = require("objects.buildings")
        local legacyStats = require("objects.Combat.StructureStats")
        local structFiles = listLuaBasenames("objects/Structures")
        assert.are.equal(98, #structFiles)

        for i = 1, #structFiles do
            local name = structFiles[i]
            assert.is_not_nil(Prefabs.getBySlug(name), "Missing structure prefab: " .. name)
        end

        for key, def in pairs(legacyBuildings) do
            local p = Prefabs.getBySlug(key)
            assert.is_not_nil(p, "Missing buildings.lua entry: " .. tostring(key))
            if def.cost then
                for res, qty in pairs(def.cost) do
                    assert.are.equal(qty, p.cost[res], string.format("Cost mismatch for %s.%s", key, res))
                end
            end
            if def.w then
                assert.are.equal(def.w, p.placementW, "placementW mismatch for " .. key)
            end
            if def.h then
                assert.are.equal(def.h, p.placementH, "placementH mismatch for " .. key)
            end
        end

        for key, st in pairs(legacyStats) do
            if type(st) == "table" and st.health then
                local p = Prefabs.getBySlug(key)
                assert.is_not_nil(p, "Missing StructureStats entry: " .. key)
                assert.are.equal(st.health, p.hp, "HP mismatch for " .. key)
                assert.are.equal(st.armor, p.armor, "Armor mismatch for " .. key)
            end
        end

        assert.are.equal(99, Prefabs.REGISTRY:count())
        assert.are.equal(4, Prefabs.getBySlug("House").housingCap)
        assert.are.equal(8, Prefabs.getBySlug("Flat").housingCap)
        assert.are.equal(12, Prefabs.getBySlug("Residence").housingCap)
        assert.are.equal(16, Prefabs.getBySlug("BigResidence").housingCap)
        assert.are.equal(48, Prefabs.getBySlug("StoneWall").walkHeight)
        assert.are.equal(36, Prefabs.getBySlug("WalkableWoodenWall").walkHeight)
        assert.are.equal(48, Prefabs.getBySlug("StoneGateEast").overpassHeight)
        assert.are.equal(36, Prefabs.getBySlug("WoodenGateEast").overpassHeight)
        assert.is_true(Prefabs.getBySlug("BoilingOilPot").isWallAttachment)
        assert.is_true(Prefabs.getBySlug("SiegeLadder").groundMounted)
    end)

    it("matches every built-in variant, resource, food, weapon, price, biome, and season", function()
        local LegacyVariants = require("objects.Economy.VariantRegistry")
        local LegacyBiomes = require("objects.Economy.BiomeRegistry")
        local LegacySeasons = require("objects.Economy.SeasonCalendar")
        local LegacyPrices = require("objects.Enums.goodsPrices")
        local LegacyResources = require("objects.Enums.Resources")
        local LegacyFoods = require("objects.Enums.Food")
        local LegacyWeapons = require("objects.Enums.Weapon")

        -- All 8 resources, 4 foods, 8 weapons resolvable to integer variant IDs
        for _, tbl in ipairs({ LegacyResources, LegacyFoods, LegacyWeapons }) do
            for _, slug in pairs(tbl) do
                local vid = Variants.resolveId(slug)
                assert.is_number(vid, "Unresolvable good slug: " .. slug)
                assert.is_not_nil(Variants.getById(vid))
            end
        end
        -- Explicit check for iron, pitch, hops & all 8 weapons
        assert.is_not_nil(Variants.getBySlug("iron_ore"))
        assert.is_not_nil(Variants.getBySlug("pitch"))
        assert.is_not_nil(Variants.getBySlug("hops"))
        for _, w in pairs(LegacyWeapons) do
            assert.is_not_nil(Variants.getBySlug(w), "Missing weapon variant: " .. w)
        end

        for good, price in pairs(LegacyPrices) do
            assert.are.same(price, Variants.GOOD_PRICES[good], "Price mismatch for " .. good)
        end

        for _, cat in ipairs(LegacyVariants.getCategories()) do
            local list = LegacyVariants.getVariantsByCategory(cat)
            for _, lv in ipairs(list) do
                local nv = Variants.getBySlug(lv.id)
                assert.is_not_nil(nv, "Missing VariantRegistry variant: " .. lv.id)
                assert.are.equal(lv.category, nv.category)
                assert.are.equal(lv.baseValue, nv.baseValue)
                assert.are.equal(lv.nutrition, nv.nutrition)
                assert.are.equal(lv.morale, nv.morale)
                assert.are.equal(lv.productivity, nv.productivity)
                assert.are.equal(lv.spoilageRate, nv.spoilageRate)
            end
        end

        for _, lb in ipairs(LegacyBiomes.getAllBiomes()) do
            local nb = Biomes.getBySlug(lb.id)
            assert.is_not_nil(nb, "Missing biome: " .. lb.id)
            assert.are.equal(lb.baseFertility, nb.baseFertility)
            assert.are.equal(lb.workerResilience, nb.workerResilience)
            assert.are.equal(lb.droughtResistance, nb.droughtResistance)
            assert.are.same(lb.favoredCategories, nb.favoredCategories)
        end

        for _, season in ipairs(LegacySeasons.SEASONS) do
            local ls = LegacySeasons.getSeasonConfig(season)
            local ns = Biomes.SEASON_DEFS[season]
            assert.is_not_nil(ns)
            assert.are.equal(ls.yieldMultiplier, ns.yieldMultiplier)
            assert.are.equal(ls.spoilageMultiplier, ns.spoilageMultiplier)
        end
    end)

    it("covers all 63 unit files and matches UnitStats 1:1", function()
        local LegacyUnitStats = require("objects.Combat.UnitStats")
        local unitFiles = listLuaBasenames("objects/Units")
        assert.are.equal(63, #unitFiles)
        assert.are.equal(63, Units.REGISTRY:count())

        for i = 1, #unitFiles do
            local name = unitFiles[i]
            assert.is_not_nil(Units.getBySlug(name), "Missing unit definition: " .. name)
        end

        for name, st in pairs(LegacyUnitStats) do
            if type(st) == "table" and st.maxHealth then
                local u = Units.getBySlug(name)
                assert.is_not_nil(u, "Missing UnitStats unit: " .. name)
                assert.are.equal(st.maxHealth, u.maxHealth, "maxHealth mismatch: " .. name)
                assert.are.equal(st.meleeDamage, u.meleeDamage, "meleeDamage mismatch: " .. name)
                assert.are.equal(st.rangedDamage, u.rangedDamage, "rangedDamage mismatch: " .. name)
                assert.are.equal(st.armor, u.armor, "armor mismatch: " .. name)
                assert.are.equal(st.attackRange, u.attackRange, "attackRange mismatch: " .. name)
                assert.are.equal(st.aggroRange, u.aggroRange, "aggroRange mismatch: " .. name)
                assert.are.equal(st.attackCooldown, u.attackCooldown, "attackCooldown mismatch: " .. name)
                assert.are.equal(st.moveSpeed, u.moveSpeed, "moveSpeed mismatch: " .. name)
                assert.are.equal(st.isRanged, u.isRanged, "isRanged mismatch: " .. name)
                if st.goldCost then
                    assert.are.equal(st.goldCost, u.goldCost, "goldCost mismatch: " .. name)
                end
                if st.woodCost then
                    assert.are.equal(st.woodCost, u.woodCost, "woodCost mismatch: " .. name)
                end
            end
        end
    end)

    it("has valid integer recipe references and covers all workshops & gatherers", function()
        local expectedWorkplaces = {
            "Windmill", "Bakery", "Brewery", "TannerWorkshop", "Fletcher",
            "Poleturner", "Blacksmith", "Armorer", "WoodcutterHut", "Quarry",
            "Mine", "PitchRig", "HunterHut", "WheatFarm", "HopsFarm",
            "Orchard", "DairyFarm", "Inn", "Apothecary",
        }
        assert.is_true(Recipes.REGISTRY:count() >= 35)
        for _, wp in ipairs(expectedWorkplaces) do
            assert.is_true(#Recipes.getForWorkplace(wp) > 0, "Missing recipes for workplace: " .. wp)
        end
        for i = 1, Recipes.REGISTRY:count() do
            local r = Recipes.getById(i)
            assert.is_not_nil(r)
            assert.is_not_nil(Prefabs.getById(r.workplacePrefabId))
            assert.is_true(r.craftTicks > 0)
        end
    end)

    it("matches all 4 rival AI lords and all 11 legacy missions 1:1", function()
        local LegacyLords = require("objects.Controllers.AILordProfiles")
        local allLegacyLords = LegacyLords.getAllProfiles()
        assert.are.equal(4, #allLegacyLords)
        assert.are.equal(4, Lords.REGISTRY:count())
        for _, ll in ipairs(allLegacyLords) do
            local nl = Lords.getProfile(ll.id)
            assert.is_not_nil(nl, "Missing AI lord: " .. ll.id)
            assert.are.equal(ll.name, nl.name)
            assert.are.equal(ll.title, nl.title)
            assert.are.equal(ll.faction, nl.faction)
            assert.are.equal(ll.palette, nl.palette)
            assert.are.equal(ll.personality, nl.personality)
            assert.are.same(ll.waveTemplate, nl.waveTemplate)
            assert.are.same(ll.lines, nl.lines)
        end

        local missionFiles = listLuaBasenames("saves/Missions")
        assert.are.equal(11, #missionFiles)
        assert.are.equal(11, Missions.REGISTRY:count())
        for _, mid in ipairs(missionFiles) do
            local lm = loadLegacyMission(mid)
            local nm = Missions.getBySlug(mid)
            assert.is_not_nil(nm, "Missing mission: " .. mid)
            assert.are.equal(lm.timeLimit, nm.timeLimit, "timeLimit mismatch: " .. mid)
            assert.are.equal(lm.startGold, nm.startGold, "startGold mismatch: " .. mid)
            assert.are.equal(lm.startPopularity, nm.startPopularity, "startPopularity mismatch: " .. mid)
            assert.are.equal(lm.startPopulation, nm.startPopulation, "startPopulation mismatch: " .. mid)
            assert.are.same(lm.startDate, nm.startDate, "startDate mismatch: " .. mid)
            assert.are.same(lm.startResources, nm.startResources, "startResources mismatch: " .. mid)
            assert.are.same(lm.startFood, nm.startFood, "startFood mismatch: " .. mid)
            assert.are.same(lm.startWeapon, nm.startWeapon, "startWeapon mismatch: " .. mid)
            assert.are.same(lm.goals or {}, nm.goals or {}, "goals mismatch: " .. mid)
            if lm.waves then
                assert.are.equal(#lm.waves, #nm.waves, "waves count mismatch: " .. mid)
                for wIdx = 1, #lm.waves do
                    assert.are.equal(lm.waves[wIdx].triggerTime, nm.waves[wIdx].triggerTime)
                    assert.are.equal(lm.waves[wIdx].spawnEdge, nm.waves[wIdx].spawnEdge)
                    assert.are.equal(#lm.waves[wIdx].units, #nm.waves[wIdx].units)
                end
            end
        end
    end)
end)
