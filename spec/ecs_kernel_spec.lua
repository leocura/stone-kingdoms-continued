-- Phase 2 pure ECS kernel, Clock, Registry, assets (from src/assets/raw/), and data catalog specs.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local ffi = require("ffi")

local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local Registry = require("src.core.registry")
local Clock = require("src.core.clock")
local FfiDefs = require("src.ecs.ffi_defs")
local Pool = require("src.ecs.pool")
local World = require("src.ecs.world")
local VisualFlags = require("src.core.visual_flags")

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

local globalsLeaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsLeaked[#globalsLeaked + 1] = k
    end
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

describe("ECS Kernel: Purity, Registry & Clock", function()
    it("causes zero _G mutations when requiring all Phase 1/2 core, asset & data modules", function()
        assert.are.same({}, globalsLeaked)
        assert.is_number(VisualFlags.QUATERNIUS)
    end)

    it("builds immutable bidirectional integer registries", function()
        local reg = Registry.new("test_enum", { "alpha", "beta", "gamma" })
        assert.are.equal(3, reg:count())
        assert.are.equal(1, reg:id("alpha"))
        assert.are.equal("beta", reg:slug(2))
        assert.are.equal(2, reg.ID.beta)
        assert.has_error(function() reg.ID.delta = 4 end)
        assert.has_error(function() reg.extra = 123 end)
        assert.has_error(function() Registry.new("dup", { "x", "x" }) end)
    end)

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
end)

describe("ECS Kernel: 100% FFI Pools & World", function()
    it("packs generational entity IDs and matches canonical C-struct sizes", function()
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

        pool:add(e1).fx = 100
        pool:add(e2).fx = 300
        pool:add(e3).fx = 500
        assert.are.equal(3, pool:size())

        assert.is_true(pool:remove(e2))
        assert.are.equal(2, pool:size())
        assert.is_false(pool:has(e2))
        assert.are.equal(100, pool:get(e1).fx)
        assert.are.equal(500, pool:get(e3).fx)

        local count, elemSize, eidsBytes, dataBytes = pool:exportBytes()
        assert.are.equal(2, count)
        assert.are.equal(20, elemSize)

        local pool2 = Pool.new("Position", "SK_Position", 64)
        pool2:importBytes(count, eidsBytes, dataBytes)
        assert.are.equal(100, pool2:get(e1).fx)
        assert.are.equal(500, pool2:get(e3).fx)
        assert.is_nil(pool2:get(e2))
    end)

    it("recycles entity slots with incremented generations and cascades component removal", function()
        local world = World.new({ worldW = 64, worldH = 64, maxEntities = 1024, capacities = { Position = 64, Health = 64 } })
        local a = world:create()
        local pos = world:add("Position", a)
        pos.gx, pos.gy = 10, 20
        world:add("Health", a).hp = 75

        assert.is_true(world:destroy(a))
        assert.is_false(world:alive(a))
        assert.are.equal(0, world:getPool("Position"):size())
        assert.are.equal(0, world:getPool("Health"):size())

        local a2 = world:create()
        assert.are.equal(FfiDefs.eidSlot(a), FfiDefs.eidSlot(a2))
        assert.are.equal(FfiDefs.eidGen(a) + 1, FfiDefs.eidGen(a2))
        assert.is_false(world:alive(a))
        assert.is_true(world:alive(a2))
    end)
end)

describe("Assets & Data Catalogs (Standalone Post-Demolition)", function()
    it("loads raw quad registries strictly from src/assets/raw/ with zero _G leaks", function()
        local before = {}
        for k in pairs(_G) do before[k] = true end
        local q = Quads.load()
        for k in pairs(_G) do
            assert.is_true(before[k], "Quads.load leaked global: " .. tostring(k))
        end

        assert.is_true(q:getLegacyCount() >= 38000)
        assert.is_true(q:getQuaterniusCount() >= 600)
        assert.is_not_nil(q:getLegacyRect("pitch_animation (1)"))
        assert.is_not_nil(q:getLegacyRect("tile_buildings_stone_wall_full (1)"))
        assert.is_not_nil(q:getQuaterniusRect("env_oak_1"))
        assert.is_not_nil(q:getQuaterniusRect("env_stone_1"))
        assert.is_not_nil(q:getQuaterniusRect("env_iron_1"))
        assert.is_not_nil(q:getQuaterniusMeta("apothecary"))
    end)

    it("covers all 49 colortables, 20 animation sets, audio cues, and YAML locales", function()
        local dirs = listSubdirs("colortables")
        assert.are.equal(49, #dirs)
        assert.are.equal(49, ColorTables.REGISTRY:count())
        assert.are.equal(20, ColorTables.getCount("Shrub"))
        assert.are.equal(20, Animations.SET_REGISTRY:count())
        assert.is_true(Audio.FX_REGISTRY:count() >= 760)
        assert.is_true(Audio.SPEECH_REGISTRY:count() >= 84)
        local loc = Locale.new({ lang = "ENG" })
        assert.is_string(loc:get("mission1.name"))
        assert.is_true(loc:loadLanguage("POR"))
        assert.is_false(loc:loadLanguage("../../etc/passwd"))
    end)

    it("keeps all extracted gameplay catalogs internally consistent", function()
        assert.are.equal(4, Biomes.REGISTRY:count())
        assert.are.equal(99, Prefabs.REGISTRY:count())
        assert.are.equal(63, Units.REGISTRY:count())
        assert.are.equal(4, Lords.REGISTRY:count())
        assert.are.equal(11, Missions.REGISTRY:count())
        assert.is_true(Variants.REGISTRY:count() >= 30)
        assert.is_true(Recipes.REGISTRY:count() > 0)
        assert.is_not_nil(Variants.resolveId("iron_ore"))
        assert.is_not_nil(Variants.resolveId("pitch"))
        assert.is_not_nil(Variants.resolveId("hops"))
        assert.is_not_nil(Variants.resolveId("bow"))
        assert.is_not_nil(Variants.resolveId("sword"))
        assert.is_not_nil(Prefabs.getBySlug("Keep"))
        assert.is_not_nil(Prefabs.getBySlug("Stockpile"))
        assert.is_not_nil(Prefabs.getBySlug("Granary"))
        assert.is_not_nil(Prefabs.getBySlug("Armoury"))
    end)
end)
