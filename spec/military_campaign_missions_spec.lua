local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Events = require("objects.Enums.Events")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local State = require("objects.State")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local LanguageController = require("objects.Controllers.LanguageController")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local BuildingManager = require("objects.Controllers.BuildingManager")
local TimeController = require("objects.Controllers.TimeController")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Armoury = require("objects.Structures.Armoury")
local EngineersGuild = require("objects.Structures.EngineersGuild")

-- Audited Cross-Phase Invariant #2 buttonList keys from states/ui/construction/level_2_*.lua
local AUDITED_BUTTON_LIST_KEYS = {
    -- level_2_castle.lua
    castle = true,
    woodenBuildings = true,
    stoneBuildings = true,
    defenses = true,
    woodenbarracks = true,
    stoneBarracks = true,
    engineersGuild = true,
    tunnelersGuild = true,
    stable = true,
    -- level_2_resource.lua
    stockpile = true,
    woodcutter = true,
    quarry = true,
    ox = true,
    ironMine = true,
    pitchRig = true,
    market = true,
    -- level_2_shield.lua
    armoury = true,
    fletcherWorkshop = true,
    poleturnerWorkshop = true,
    blacksmithWorkshop = true,
    armorerWorkshop = true,
    tannerWorkshop = true,
    -- level_2_farms.lua
    hunter = true,
    appleFarm = true,
    dairyFarm = true,
    wheatFarm = true,
    hopsFarm = true,
    granary = true,
    -- level_2_house.lua
    houses = true,
    positiveBuildings = true,
    fearBuildings = true,
    goodBuildings = true,
    chapel = true,
    church = true,
    cathedral = true,
    -- level_2_sickle.lua
    windmill = true,
    bakery = true,
    inn = true,
    brewery = true,
}

local EXPECTED_MISSIONS = {
    {
        id = "military1",
        name = "Wolf at the Palisade",
        lordId = "baron_rickard",
        rivalCount = 1,
        waveCount = 3,
        timeLimit = 0,
        startDate = { month = 3, year = 1020 },
        startGold = 800,
        startPopularity = 60,
        goalCount = 0,
        lockedBuildings = {
            "stoneBuildings", "quarry", "ox", "ironMine",
            "pitchRig", "engineersGuild", "tunnelersGuild", "stable",
        },
        startResources = {
            [RESOURCES.wood] = 120,
            [RESOURCES.stone] = 15,
            [RESOURCES.wheat] = 0,
            [RESOURCES.flour] = 0,
            [RESOURCES.hop] = 0,
            [RESOURCES.iron] = 0,
            [RESOURCES.tar] = 0,
            [RESOURCES.ale] = 0,
        },
        startFood = {
            [FOOD.bread] = 40,
            [FOOD.apples] = 20,
            [FOOD.cheese] = 0,
            [FOOD.meat] = 0,
        },
        startWeapon = {
            [WEAPON.bow] = 6,
            [WEAPON.spear] = 6,
        },
    },
    {
        id = "military2",
        name = "Arrows in the Mist",
        lordId = "lady_seraphina",
        rivalCount = 1,
        waveCount = 4,
        timeLimit = 0,
        startDate = { month = 4, year = 1022 },
        startGold = 1000,
        startPopularity = 55,
        goalCount = 0,
        lockedBuildings = {
            "stoneBuildings", "engineersGuild", "tunnelersGuild", "stable",
        },
        startResources = {
            [RESOURCES.wood] = 100,
            [RESOURCES.stone] = 30,
            [RESOURCES.iron] = 0,
            [RESOURCES.tar] = 0,
            [RESOURCES.wheat] = 10,
            [RESOURCES.flour] = 0,
            [RESOURCES.hop] = 0,
            [RESOURCES.ale] = 0,
        },
        startFood = {
            [FOOD.bread] = 35,
            [FOOD.cheese] = 15,
            [FOOD.apples] = 15,
            [FOOD.meat] = 0,
        },
        startWeapon = {
            [WEAPON.bow] = 8,
            [WEAPON.crossbow] = 4,
            [WEAPON.mace] = 4,
            [WEAPON.leatherArmor] = 8,
        },
    },
    {
        id = "military3",
        name = "Anvil of the Boar",
        lordId = "duke_aldric",
        rivalCount = 1,
        waveCount = 4,
        timeLimit = 8,
        startDate = { month = 2, year = 1025 },
        startGold = 1200,
        startPopularity = 55,
        goalCount = 2,
        lockedBuildings = { "tunnelersGuild" },
        startResources = {
            [RESOURCES.wood] = 130,
            [RESOURCES.stone] = 45,
            [RESOURCES.iron] = 10,
            [RESOURCES.wheat] = 20,
            [RESOURCES.flour] = 10,
            [RESOURCES.hop] = 0,
            [RESOURCES.tar] = 0,
            [RESOURCES.ale] = 0,
        },
        startFood = {
            [FOOD.bread] = 25,
            [FOOD.meat] = 15,
            [FOOD.apples] = 0,
            [FOOD.cheese] = 0,
        },
        startWeapon = {
            [WEAPON.bow] = 6,
            [WEAPON.crossbow] = 4,
            [WEAPON.spear] = 6,
            [WEAPON.mace] = 4,
            [WEAPON.leatherArmor] = 4,
        },
    },
    {
        id = "military4",
        name = "Shadow of the Crow",
        lordId = "lord_malcor",
        rivalCount = 1,
        waveCount = 5,
        timeLimit = 10,
        startDate = { month = 8, year = 1028 },
        startGold = 400,
        startPopularity = 50,
        goalCount = 2,
        lockedBuildings = {},
        startResources = {
            [RESOURCES.wood] = 140,
            [RESOURCES.stone] = 110,
            [RESOURCES.iron] = 20,
            [RESOURCES.tar] = 16,
            [RESOURCES.wheat] = 15,
            [RESOURCES.flour] = 10,
            [RESOURCES.hop] = 10,
            [RESOURCES.ale] = 10,
        },
        startFood = {
            [FOOD.bread] = 35,
            [FOOD.cheese] = 20,
            [FOOD.meat] = 0,
            [FOOD.apples] = 0,
        },
        startWeapon = {
            [WEAPON.bow] = 8,
            [WEAPON.crossbow] = 6,
            [WEAPON.pike] = 6,
            [WEAPON.shield] = 6,
            [WEAPON.leatherArmor] = 6,
        },
    },
    {
        id = "military5",
        name = "War of the Four Banners",
        lordId = "lord_malcor",
        rivalCount = 4,
        waveCount = 6,
        timeLimit = 12,
        startDate = { month = 1, year = 1032 },
        startGold = 1800,
        startPopularity = 60,
        goalCount = 1,
        lockedBuildings = {},
        startResources = {
            [RESOURCES.wood] = 160,
            [RESOURCES.stone] = 130,
            [RESOURCES.iron] = 30,
            [RESOURCES.tar] = 20,
            [RESOURCES.wheat] = 25,
            [RESOURCES.flour] = 15,
            [RESOURCES.hop] = 15,
            [RESOURCES.ale] = 15,
        },
        startFood = {
            [FOOD.bread] = 50,
            [FOOD.cheese] = 25,
            [FOOD.meat] = 25,
            [FOOD.apples] = 25,
        },
        startWeapon = {
            [WEAPON.bow] = 10,
            [WEAPON.crossbow] = 8,
            [WEAPON.spear] = 8,
            [WEAPON.pike] = 6,
            [WEAPON.sword] = 6,
            [WEAPON.shield] = 12,
            [WEAPON.leatherArmor] = 8,
        },
    },
}

local VALID_SPAWN_EDGES = {
    north = true,
    east = true,
    south = true,
    west = true,
}

local function removeCampaignFiles()
    if love and love.filesystem and love.filesystem.remove then
        love.filesystem.remove("CampaignData.bin")
        love.filesystem.remove("MilitaryCampaignData.bin")
    end
end

local function satisfyHybridGoals(missionId)
    if missionId == "military3" then
        _G.state.tier = 3
        _G.state.food[FOOD.bread] = 40
    elseif missionId == "military4" then
        local guild = EngineersGuild:new(4, 4)
        _G.BuildingManager:add(guild)
        _G.state.gold = 1500
    elseif missionId == "military5" then
        _G.state.tier = 4
    end
end

describe("Phase 4: Authored 5-Mission Military Campaign (military1..military5)", function()
    local savedState
    local savedMissionController
    local savedWaveController
    local savedBuildingManager
    local savedTimeController
    local savedBuildStart
    local savedPlaySfx
    local savedPlayInterfaceSfx
    local savedStockpile
    local savedFoodpile
    local savedWeaponpile

    before_each(function()
        savedState = _G.state
        savedMissionController = _G.MissionController
        savedWaveController = _G.WaveController
        savedBuildingManager = _G.BuildingManager
        savedTimeController = _G.TimeController
        savedBuildStart = _G.BuildController and _G.BuildController.start
        savedPlaySfx = _G.playSfx
        savedPlayInterfaceSfx = _G.playInterfaceSfx
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedWeaponpile = _G.weaponpile

        removeCampaignFiles()

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.playSfx = function() end
        _G.playInterfaceSfx = function() end
        if _G.BuildController then
            _G.BuildController.start = false
        end

        _G.MissionController = MissionController
        _G.WaveController = WaveController
        _G.BuildingManager = BuildingManager
        _G.TimeController = TimeController

        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.BuildingManager:initialize()
        _G.MissionController:initialize()
        _G.MissionController:subscribe()
    end)

    after_each(function()
        removeCampaignFiles()

        if _G.BuildController then
            _G.BuildController.start = savedBuildStart
        end
        _G.playSfx = savedPlaySfx
        _G.playInterfaceSfx = savedPlayInterfaceSfx
        _G.MissionController = savedMissionController
        _G.WaveController = savedWaveController
        _G.BuildingManager = savedBuildingManager
        _G.TimeController = savedTimeController
        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.weaponpile = savedWeaponpile
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
    end)

    it("provides localized titles and briefings for military1..military5 in strings.yaml", function()
        LanguageController:initialize()
        for _, spec in ipairs(EXPECTED_MISSIONS) do
            local entry = LanguageController.lines[spec.id]
            assert.is_table(entry, "Missing localization entry for " .. spec.id)
            assert.are.equal(spec.name, entry.name)
            assert.is_string(entry.desc)
            assert.is_true(#entry.desc > 40, spec.id .. " briefing must be non-empty prose")
        end
    end)

    it("loads military1..military5 via MissionController and satisfies all schema, wave, lock, and balance invariants", function()
        for _, spec in ipairs(EXPECTED_MISSIONS) do
            local mission = require("saves.Missions." .. spec.id)
            assert.is_table(mission)
            assert.is_false(mission.locked)
            assert.are.equal(spec.name, mission.name)
            assert.are.equal("map_Fernhaven", mission.map)
            assert.are.equal(8, mission.chunksWide)
            assert.are.equal(8, mission.chunksHigh)
            assert.are.equal(spec.lordId, mission.lordId)
            assert.is_not_nil(AILordProfiles.getProfile(mission.lordId))

            assert.is_table(mission.rivalLords)
            assert.are.equal(spec.rivalCount, #mission.rivalLords)
            for _, rivalId in ipairs(mission.rivalLords) do
                assert.is_not_nil(AILordProfiles.getProfile(rivalId), "Invalid rivalLord: " .. tostring(rivalId))
            end

            assert.are.equal(spec.startGold, mission.startGold)
            assert.are.equal(spec.startPopularity, mission.startPopularity)
            assert.are.equal(spec.timeLimit, mission.timeLimit)
            assert.are.same(spec.startDate, mission.startDate)
            assert.is_true(mission.winOnAllWavesCleared)
            assert.are.same(spec.lockedBuildings, mission.lockedBuildings)

            for _, lockKey in ipairs(mission.lockedBuildings) do
                assert.is_true(
                    AUDITED_BUTTON_LIST_KEYS[lockKey] == true,
                    spec.id .. " uses invalid lockedBuildings key: " .. tostring(lockKey)
                )
            end

            for resKey, qty in pairs(spec.startResources) do
                assert.are.equal(qty, mission.startResources[resKey], spec.id .. " resource mismatch: " .. resKey)
            end
            for foodKey, qty in pairs(spec.startFood) do
                assert.are.equal(qty, mission.startFood[foodKey], spec.id .. " food mismatch: " .. foodKey)
            end
            for weapKey, qty in pairs(spec.startWeapon) do
                assert.are.equal(qty, mission.startWeapon[weapKey], spec.id .. " weapon mismatch: " .. weapKey)
            end

            assert.is_table(mission.waves)
            assert.are.equal(spec.waveCount, #mission.waves)

            local prevTrigger = 0
            for wIdx, wave in ipairs(mission.waves) do
                assert.is_number(wave.triggerTime)
                if wIdx == 1 then
                    assert.is_true(wave.triggerTime >= 120, spec.id .. " Wave 1 triggerTime must be >= 120s")
                else
                    assert.is_true(
                        wave.triggerTime > prevTrigger,
                        spec.id .. " wave triggerTime must strictly increase at wave " .. wIdx
                    )
                end
                prevTrigger = wave.triggerTime

                assert.is_true(VALID_SPAWN_EDGES[wave.spawnEdge] == true, "Invalid spawnEdge in " .. spec.id)
                assert.is_not_nil(AILordProfiles.getProfile(wave.lordId), "Invalid wave lordId in " .. spec.id)
                assert.is_table(wave.units)
                assert.is_true(#wave.units > 0)

                local totalUnits = 0
                for _, unitSpec in ipairs(wave.units) do
                    assert.is_true(
                        WaveController.isValidUnitType(unitSpec.type),
                        spec.id .. " invalid unit type: " .. tostring(unitSpec.type)
                    )
                    assert.is_number(unitSpec.count)
                    assert.is_true(unitSpec.count > 0)
                    totalUnits = totalUnits + unitSpec.count
                end
                assert.is_true(
                    totalUnits <= 28,
                    spec.id .. " wave " .. wIdx .. " exceeds 28 unit cap (" .. totalUnits .. ")"
                )
            end

            _G.state.missionNr = spec.id
            MissionController:setMissionState(spec.id)
            assert.are.equal(spec.id, MissionController.missionName)
            assert.are.equal(spec.startGold, _G.state.gold)
            assert.are.equal(spec.startPopularity, _G.state.popularity)
            assert.are.equal(spec.timeLimit == 0, MissionController.NoTimeLimit)
            assert.are.equal(spec.waveCount, WaveController.totalWaves)
            assert.are.equal(spec.goalCount, #MissionController:getStructuredGoals())
        end
    end)

    it("spawns every wave of military1..military5 headlessly, respects post-placement clock, and deposits starter goods/weapons", function()
        -- Verify pre-placement clock isolation on military1
        _G.BuildController.start = true
        _G.state.missionNr = "military1"
        MissionController:setMissionState("military1")

        local approachingCount = 0
        local handle = _G.bus.on(Events.OnWaveApproaching, function()
            approachingCount = approachingCount + 1
        end)

        _G.state.gameTime = 200
        WaveController:update(60)
        assert.are.equal(0, WaveController.spawnedWavesCount)
        assert.are.equal(0, approachingCount)

        _G.BuildController.start = false
        WaveController:update(1)
        assert.are.equal(0, WaveController.spawnedWavesCount)
        assert.are.equal(0, approachingCount)

        -- Wave 1 triggerTime = 135, scout lead = 25 -> scouting triggers at elapsed = 110
        WaveController:update(110)
        assert.are.equal(1, approachingCount)
        assert.are.equal(0, WaveController.spawnedWavesCount)

        WaveController:update(25)
        assert.are.equal(1, WaveController.spawnedWavesCount)
        assert.are.equal(6, #WaveController.activeRaiders)

        _G.bus.off(Events.OnWaveApproaching, handle)

        -- Verify starter goods, food, and armoury weapon deposition on military1
        local sp = Stockpile:new(6, 6)
        local gr = Granary:new(12, 6)
        local ar = Armoury:new(18, 6)
        _G.BuildingManager:add(sp)
        _G.BuildingManager:add(gr)
        _G.BuildingManager:add(ar)
        MissionController:setGoods()
        MissionController:setFood()
        assert.is_true(MissionController:setWeapons())
        assert.are.equal(120, _G.state.resources[RESOURCES.wood])
        assert.are.equal(15, _G.state.resources[RESOURCES.stone])
        assert.are.equal(40, _G.state.food[FOOD.bread])
        assert.are.equal(20, _G.state.food[FOOD.apples])
        assert.are.equal(6, _G.state.weapons[WEAPON.bow])
        assert.are.equal(6, _G.state.weapons[WEAPON.spear])

        -- Spawn every wave across all 5 missions to ensure every unit class/siege unit instantiates cleanly
        for _, spec in ipairs(EXPECTED_MISSIONS) do
            _G.state.missionNr = spec.id
            MissionController:setMissionState(spec.id)
            local lastTrigger = 0
            for _, wave in ipairs(MissionController.waves) do
                lastTrigger = wave.triggerTime
            end
            WaveController:update(lastTrigger + 1)
            assert.are.equal(spec.waveCount, WaveController.spawnedWavesCount)
        end
    end)

    it("wins each mission only when all waves and hybrid goals complete and unlocks next military track slot in MilitaryCampaignData.bin", function()
        for idx, spec in ipairs(EXPECTED_MISSIONS) do
            if idx > 1 then
                if _G.state and _G.state.destroy then
                    _G.state:destroy()
                end
                _G.state = State:new()
                _G.state.Terrain:genTerrain(0, 0)
                _G.channel.mapUpdate:push("final")
                _G.channel2.mapUpdate:push("final")
                _G.BuildingManager:initialize()
                _G.TimeController:initialize()
                _G.WaveController:initialize()
                _G.MissionController:initialize()
                _G.MissionController:subscribe()
            end

            _G.state.missionNr = spec.id
            MissionController:setMissionState(spec.id)

            -- Advance through all waves and eliminate raiders before hybrid goals on military3..5
            local maxTrigger = 0
            for _, wave in ipairs(MissionController.waves) do
                if wave.triggerTime > maxTrigger then
                    maxTrigger = wave.triggerTime
                end
            end
            WaveController:update(maxTrigger + 1)
            assert.are.equal(spec.waveCount, WaveController.spawnedWavesCount)

            -- Must not win while raiders are alive
            MissionController:Display()
            assert.is_false(MissionController.youWin)

            local raiders = {}
            for _, raider in ipairs(WaveController.activeRaiders) do
                raiders[#raiders + 1] = raider
            end
            for _, raider in ipairs(raiders) do
                raider:die()
            end
            assert.is_true(WaveController:allWavesCleared())

            if idx >= 3 then
                -- Hybrid goals incomplete -> still not won even after all waves cleared
                MissionController:Display()
                assert.is_false(MissionController.youWin)
                satisfyHybridGoals(spec.id)
            end

            MissionController:Display()
            assert.is_true(MissionController.youWin, spec.id .. " should win when waves and goals complete")
            assert.is_true(MissionController.saved)

            assert.is_not_nil(love.filesystem.getInfo("MilitaryCampaignData.bin"))
            assert.is_nil(love.filesystem.getInfo("CampaignData.bin"))

            local militaryUnlocked = MissionController:getUnlockedMissions("military")
            local economicUnlocked = MissionController:getUnlockedMissions("economic")
            assert.are.same({ true, false, false, false, false }, economicUnlocked)
            assert.is_true(militaryUnlocked[1])
            if idx < 5 then
                assert.is_true(militaryUnlocked[idx + 1], "Expected slot " .. (idx + 1) .. " unlocked")
            else
                local rawMil = MissionController:loadCampaignData("MilitaryCampaignData.bin")
                assert.is_nil(rawMil[6])
                assert.are.same({ true, true, true, true, true }, militaryUnlocked)
            end
        end
    end)
end)
