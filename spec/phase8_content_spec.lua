local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Events = require("objects.Enums.Events")
local BuildingManager = require("objects.Controllers.BuildingManager")
local PopularityController = require("objects.Controllers.PopularityController")
local AmbienceController = require("objects.Controllers.AmbienceController")

local FEAR_CLASSES = {
    "Dungeon", "Rack", "Stake", "Stocks", "DuckingStool",
    "ChoppingBlock", "StretchingRack", "HeadOnStick", "Graveyard",
}

local GOOD_CLASSES = {
    "StatueNordic", "Statue", "Shrine", "Well",
}

describe("Phase 8 content: extra buildings, wildlife, civilians, and ambience", function()
    before_each(function()
        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.campfire = { peasants = 0, maxPeasants = 0 }
        _G.BuildingManager = BuildingManager
        BuildingManager:initialize()
        AmbienceController:initialize()
    end)

    after_each(function()
        AmbienceController:clear()
        _G.state:destroy()
    end)

    it("registers all 9 fear and 4 good buildings in objects.buildings", function()
        local buildings = require("objects.buildings")
        for _, name in ipairs(FEAR_CLASSES) do
            assert.is_table(buildings[name], "missing building def: " .. name)
            assert.is_function(buildings[name].build)
        end
        for _, name in ipairs(GOOD_CLASSES) do
            assert.is_table(buildings[name], "missing building def: " .. name)
            assert.is_function(buildings[name].build)
        end
    end)

    it("counts new fear and good buildings toward PopularityController fearFactor", function()
        local Dungeon = require("objects.Structures.Dungeon")
        local Stake = require("objects.Structures.Stake")
        local Statue = require("objects.Structures.Statue")
        local Well = require("objects.Structures.Well")

        local d = Dungeon:new(10, 10)
        local st = Stake:new(14, 10)
        BuildingManager:add(d)
        BuildingManager:add(st)
        assert.are.equal(2, BuildingManager:getCountOfNegativeBuildings())
        assert.are.equal(0, BuildingManager:getCountOfPositiveBuildings())
        assert.are.equal(-2, PopularityController:calculateFearFactor())

        local stat = Statue:new(18, 10)
        local w = Well:new(22, 10)
        BuildingManager:add(stat)
        BuildingManager:add(w)
        assert.are.equal(2, BuildingManager:getCountOfPositiveBuildings())
        assert.are.equal(0, PopularityController:calculateFearFactor())
    end)

    it("instantiates and round-trips Wolf, Dog, Seagull, Crow, and ambient civilians", function()
        local Wolf = require("objects.Units.Wolf")
        local Dog = require("objects.Units.Dog")
        local Seagull = require("objects.Units.Seagull")
        local Crow = require("objects.Units.Crow")
        local TownBoy = require("objects.Units.TownBoy")
        local TownLady = require("objects.Units.TownLady")
        local TownMan = require("objects.Units.TownMan")

        local wolf = Wolf:new(12, 12)
        local dog = Dog:new(14, 12)
        local boy = TownBoy:new(16, 12)
        local lady = TownLady:new(18, 12)
        local man = TownMan:new(20, 12)

        assert.is_not_nil(wolf.animation)
        assert.is_not_nil(dog.animation)
        assert.is_not_nil(boy.animation)
        assert.is_not_nil(lady.animation)
        man:setBurning(true)
        assert.is_true(man.burning)

        _G.state.population = 10
        boy:die()
        wolf:die("arrow")
        dog:die("sword")
        assert.are.equal(10, _G.state.population)

        local gull = Seagull:new(100, 100, 120, 0.5, 80)
        local crow = Crow:new(200, 200, 100, 0.5, 60)
        local a0 = gull.angle
        gull:update(0.25)
        crow:update(0.25)
        assert.is_true(gull.angle ~= a0)
        crow:setPerched(true)
        assert.is_true(crow.perched)

        local gData = gull:serialize()
        local g2 = Seagull:deserialize(gData)
        assert.are.equal(gull.radius, g2.radius)

        local cData = crow:serialize()
        local c2 = Crow:deserialize(cData)
        assert.is_true(c2.perched)
    end)

    it("manages weather modes, biome presets, birds, and victory/defeat banners", function()
        assert.is_true(AmbienceController:setWeather("rain"))
        assert.are.equal("rain", AmbienceController:getWeather())
        assert.is_true(#AmbienceController.particles > 0)
        assert.is_false(AmbienceController:setWeather("meteor_shower"))

        assert.is_true(AmbienceController:setBiome("winter"))
        assert.are.equal("snow", AmbienceController:getWeather())

        AmbienceController:setWeatherEnabled(false)
        assert.are.equal(0, #AmbienceController.particles)
        AmbienceController:setWeatherEnabled(true)
        assert.is_true(#AmbienceController.particles > 0)

        local data = AmbienceController:serialize()
        AmbienceController:clear()
        AmbienceController:deserialize(data)
        assert.are.equal("snow", AmbienceController:getWeather())

        AmbienceController:clear()
        AmbienceController:deserialize(nil)
        assert.are.equal("clear", AmbienceController:getWeather())
        assert.is_true(AmbienceController:isWeatherEnabled())

        AmbienceController:subscribe()
        _G.bus.emit(Events.OnMissionCompleted, "mission1")
        local winBanner = AmbienceController:getEndBanner()
        assert.is_not_nil(winBanner)
        assert.are.equal("victory", winBanner.kind)
        AmbienceController:dismissEndBanner()
        assert.is_nil(AmbienceController:getEndBanner())

        _G.bus.emit(Events.OnMissionFailed, "lord_died")
        local loseBanner = AmbienceController:getEndBanner()
        assert.is_not_nil(loseBanner)
        assert.are.equal("defeat", loseBanner.kind)
        assert.matches("Lord", loseBanner.subtitle)

        AmbienceController:spawnAmbientBirds(0, 0)
        assert.are.equal(5, #AmbienceController.birds)
    end)

    it("has generated UI icons, banners, and campaign map files on disk", function()
        local files = {
            "assets/ui/decor/dungeon_ab.png",
            "assets/ui/decor/rack_ab.png",
            "assets/ui/decor/stake_ab.png",
            "assets/ui/decor/stocks_ab.png",
            "assets/ui/decor/ducking_stool_ab.png",
            "assets/ui/decor/chopping_block_ab.png",
            "assets/ui/decor/stretching_rack_ab.png",
            "assets/ui/decor/head_on_stick_ab.png",
            "assets/ui/decor/graveyard_ab.png",
            "assets/ui/decor/statue_nordic_ab.png",
            "assets/ui/decor/statue_ab.png",
            "assets/ui/decor/shrine_ab.png",
            "assets/ui/decor/well_ab.png",
            "assets/ui/decor/fear_buildings_ab.png",
            "assets/ui/decor/good_buildings_ab.png",
            "assets/ui/banners/victory_banner.png",
            "assets/ui/banners/defeat_banner.png",
            "assets/ui/campaign_map.png",
        }
        for _, path in ipairs(files) do
            assert.is_not_nil(love.filesystem.getInfo(path), "missing file: " .. path)
        end
    end)
end)
