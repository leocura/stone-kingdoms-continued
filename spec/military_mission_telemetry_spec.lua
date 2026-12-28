local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local State = require("objects.State")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local BuildingManager = require("objects.Controllers.BuildingManager")
local BuildController = _G.BuildController
local DestructionController = _G.DestructionController
local TimeController = require("objects.Controllers.TimeController")
local SaxonHall = require("objects.Structures.SaxonHall")
local Stockpile = require("objects.Structures.Stockpile")
local WoodcutterHut = require("objects.Structures.WoodcutterHut")
local StoneWall = require("objects.Structures.StoneWall")
local Spearman = require("objects.Units.Spearman")
local ActionBar = require("states.ui.ActionBar")

local function removeCampaignFiles()
    if love and love.filesystem and love.filesystem.remove then
        love.filesystem.remove("CampaignData.bin")
        love.filesystem.remove("MilitaryCampaignData.bin")
    end
end

describe("Phase 2: campaign track isolation, tier goals, keep upgrade fix & battle telemetry", function()
    local savedState
    local savedMissionController
    local savedWaveController
    local savedBuildingManager
    local savedBuildController
    local savedDestructionController
    local savedTimeController
    local savedPlaySfx
    local savedPlayInterfaceSfx
    local savedStockpile
    local savedFoodpile
    local savedWeaponpile
    local savedKeepX
    local savedKeepY
    local savedSpawnX
    local savedSpawnY
    local savedMilitary1Module

    before_each(function()
        savedState = _G.state
        savedMissionController = _G.MissionController
        savedWaveController = _G.WaveController
        savedBuildingManager = _G.BuildingManager
        savedBuildController = _G.BuildController
        savedDestructionController = _G.DestructionController
        savedTimeController = _G.TimeController
        savedPlaySfx = _G.playSfx
        savedPlayInterfaceSfx = _G.playInterfaceSfx
        savedStockpile = _G.stockpile
        savedFoodpile = _G.foodpile
        savedWeaponpile = _G.weaponpile
        savedKeepX = _G.state and _G.state.keepX
        savedKeepY = _G.state and _G.state.keepY
        savedSpawnX = _G.spawnPointX
        savedSpawnY = _G.spawnPointY
        savedMilitary1Module = package.loaded["saves.Missions.military1"]

        removeCampaignFiles()

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.playSfx = function() end
        _G.playInterfaceSfx = function() end

        _G.MissionController = MissionController
        _G.WaveController = WaveController
        _G.BuildingManager = BuildingManager
        _G.BuildController = BuildController
        _G.DestructionController = DestructionController
        _G.TimeController = TimeController

        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.BuildingManager:initialize()
        _G.MissionController:initialize()
        _G.MissionController:subscribe()
    end)

    after_each(function()
        package.loaded["saves.Missions.military1"] = savedMilitary1Module
        removeCampaignFiles()

        _G.playSfx = savedPlaySfx
        _G.playInterfaceSfx = savedPlayInterfaceSfx
        _G.MissionController = savedMissionController
        _G.WaveController = savedWaveController
        _G.BuildingManager = savedBuildingManager
        _G.BuildController = savedBuildController
        _G.DestructionController = savedDestructionController
        _G.TimeController = savedTimeController
        _G.stockpile = savedStockpile
        _G.foodpile = savedFoodpile
        _G.weaponpile = savedWeaponpile
        _G.spawnPointX = savedSpawnX
        _G.spawnPointY = savedSpawnY
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
        if _G.state then
            _G.state.keepX = savedKeepX
            _G.state.keepY = savedKeepY
        end
    end)

    describe("campaign track isolation", function()
        it("parses economic, military, and custom mission IDs deterministically", function()
            local t1, i1, p1, m1 = MissionController.parseMissionId("mission1")
            assert.are.equal("economic", t1)
            assert.are.equal(1, i1)
            assert.are.equal("CampaignData.bin", p1)
            assert.are.equal(5, m1)

            local t2, i2, p2, m2 = MissionController.parseMissionId("military4")
            assert.are.equal("military", t2)
            assert.are.equal(4, i2)
            assert.are.equal("MilitaryCampaignData.bin", p2)
            assert.are.equal(5, m2)

            local t3, i3, p3, m3 = MissionController.parseMissionId("mission_raid_test")
            assert.are.equal("custom", t3)
            assert.is_nil(i3)
            assert.is_nil(p3)
            assert.are.equal(0, m3)

            local t4, i4, p4, m4 = MissionController.parseMissionId("military6")
            assert.are.equal("custom", t4)
            assert.is_nil(i4)
            assert.is_nil(p4)
            assert.are.equal(0, m4)

            local t5, i5, p5, m5 = MissionController.parseMissionId(nil)
            assert.are.equal("custom", t5)
            assert.is_nil(i5)
            assert.is_nil(p5)
            assert.are.equal(0, m5)

            for idx = 1, 5 do
                assert.is_true(MissionController.isValidMissionName("military" .. idx))
            end
        end)

        it("writes MilitaryCampaignData.bin without touching CampaignData.bin or economic/window.lua", function()
            -- Ensure window.lua loads cleanly with no CampaignData.bin present
            local frames = require("states.ui.economic.window")
            local loveframes = require("libraries.loveframes")
            local states = require("states.ui.states")

            local buttonStart, list2Bg
            for _, obj in ipairs(loveframes.base.children) do
                if obj.state == states.STATE_ECONOMIC_MISSION_PICKER then
                    if obj.type == "button" then
                        buttonStart = obj
                    elseif obj.type == "image"
                        and math.abs((obj.x or -1) - frames.frListItem_2.x) < 1
                        and math.abs((obj.y or -1) - frames.frListItem_2.y) < 1 then
                        list2Bg = obj
                    end
                end
            end
            assert.is_not_nil(buttonStart)
            assert.is_not_nil(list2Bg)

            package.loaded["saves.Missions.military1"] = {
                name = "Wolf at the Palisade",
                description = "Test military mission 1",
                startDate = { month = 3, year = 1020 },
                timeLimit = 0,
                winOnAllWavesCleared = true,
                startGold = 800,
                goals = {},
                waves = {
                    {
                        triggerTime = 1,
                        spawnEdge = "north",
                        units = { { type = "Spearman", count = 1 } },
                    },
                },
            }

            _G.state.missionNr = "military1"
            MissionController:setMissionState("military1")
            _G.WaveController:update(2)
            assert.are.equal(1, #_G.WaveController.activeRaiders)
            _G.WaveController.activeRaiders[1]:die()
            MissionController:Display()

            assert.is_true(MissionController.youWin)
            assert.is_true(MissionController.saved)
            assert.is_not_nil(love.filesystem.getInfo("MilitaryCampaignData.bin"))
            assert.is_nil(love.filesystem.getInfo("CampaignData.bin"))
            assert.are.same({ true, true, false, false, false }, MissionController:getUnlockedMissions("military"))
            assert.are.same({ true, false, false, false, false }, MissionController:getUnlockedMissions("economic"))

            -- Completing military1, nil, mission_raid_test, or mission5 must NOT unlock economic mission2
            _G.bus.emit(Events.OnMissionCompleted, nil)
            _G.bus.emit(Events.OnMissionCompleted, "mission_raid_test")
            _G.bus.emit(Events.OnMissionCompleted, "mission5")
            list2Bg:OnClick()
            assert.are.not_equal("mission2", buttonStart.missionNumber)

            -- Completing economic mission1 writes CampaignData.bin and unlocks economic mission2
            MissionController:setMissionState("mission1")
            _G.state.missionNr = "mission1"
            _G.state.resources.wood = 100
            _G.state.resources.stone = 50
            for idx = 1, 5 do
                _G.BuildingManager:add({
                    id = 9000 + idx,
                    gx = idx,
                    gy = 1,
                    class = { name = "WoodcutterHut" },
                })
            end
            MissionController:Display()
            assert.is_true(MissionController.youWin)
            assert.is_not_nil(love.filesystem.getInfo("CampaignData.bin"))
            assert.are.same({ true, true, false, false, false }, MissionController:getUnlockedMissions("economic"))

            list2Bg:OnClick()
            assert.are.equal("mission2", buttonStart.missionNumber)

            -- Completing mission5 / military5 must not create out-of-range slot 6
            MissionController:initialize()
            MissionController.missionName = "military5"
            MissionController.NoTimeLimit = true
            MissionController.winOnAllWavesCleared = true
            _G.WaveController:setWaves({
                {
                    triggerTime = 1,
                    spawnEdge = "north",
                    units = { { type = "Spearman", count = 1 } },
                },
            })
            _G.WaveController:update(2)
            _G.WaveController.activeRaiders[1]:die()
            MissionController:Display()
            local milCompleted = MissionController:loadCampaignData("MilitaryCampaignData.bin")
            assert.is_nil(milCompleted[6])
        end)
    end)

    describe("keep upgrades, tier goals, structured goals & EngineersGuild tier 3", function()
        it("registers upgraded Keeps in BuildingManager and evaluates tier & building goals", function()
            _G.BuildingManager:add(Stockpile:new(6, 6))
            _G.BuildingManager:add(Stockpile:new(12, 6))
            _G.BuildingManager:add(Stockpile:new(6, 12))
            assert.is_true(_G.stockpile:store("wood", 150))
            assert.is_true(_G.stockpile:store("stone", 300))

            local saxon = SaxonHall:new(30, 30)
            _G.BuildingManager:add(saxon)
            assert.are.equal(1, _G.BuildingManager:count("SaxonHall"))

            assert.is_true(_G.BuildController:upgradeKeep(2))
            assert.are.equal(0, _G.BuildingManager:count("SaxonHall"))
            assert.are.equal(1, _G.BuildingManager:count("WoodenKeep"))

            MissionController:initialize()
            MissionController.missionName = "tier_goal_test"
            MissionController.NoTimeLimit = true
            MissionController.goals = {
                Quest10 = {
                    taskText = "Build: ",
                    taskValue = 1,
                    taskResource = "Keep",
                    taskDone = false,
                    resourceType = "buildings",
                },
                Quest2 = {
                    taskText = "Upgrade to Stone Keep (Tier): ",
                    taskValue = 3,
                    taskResource = "tier",
                    taskDone = false,
                    resourceType = "tier",
                },
                Quest1 = {
                    taskText = "Stockpile Wood: ",
                    taskValue = 50,
                    taskResource = "wood",
                    taskDone = false,
                    resourceType = "resources",
                },
            }

            _G.state.tier = 2
            MissionController:Display()
            assert.is_false(MissionController.youWin)
            assert.is_false(MissionController.goals.Quest2.taskDone)
            assert.is_false(MissionController.goals.Quest10.taskDone)
            assert.is_truthy(MissionController.goalsList:find("Upgrade to Stone Keep %(Tier%): 2 / 3"))

            local structuredBefore = MissionController:getStructuredGoals()
            assert.are.equal(3, #structuredBefore)
            assert.are.equal("Quest1", structuredBefore[1].key)
            assert.are.equal("Quest2", structuredBefore[2].key)
            assert.are.equal("Quest10", structuredBefore[3].key)
            assert.is_true(structuredBefore[1].done)
            assert.are.equal(2, structuredBefore[2].current)
            assert.are.equal(3, structuredBefore[2].target)
            assert.is_false(structuredBefore[2].done)
            assert.are.equal(0, structuredBefore[3].current)
            assert.is_false(structuredBefore[3].done)

            assert.is_true(_G.BuildController:upgradeKeep(3))
            assert.are.equal(0, _G.BuildingManager:count("WoodenKeep"))
            assert.are.equal(1, _G.BuildingManager:count("Keep"))
            _G.state.tier = 3

            local savedDump = bitser.dumpLoveFile
            bitser.dumpLoveFile = function() end
            local ok, err = pcall(function()
                MissionController:Display()
            end)
            bitser.dumpLoveFile = savedDump
            assert.is_true(ok, err)

            assert.is_true(MissionController.goals.Quest2.taskDone)
            assert.is_true(MissionController.goals.Quest10.taskDone)
            assert.is_true(MissionController.youWin)
            assert.are.equal(0, MissionController.battleStats.structuresLost)

            local structuredAfter = MissionController:getStructuredGoals()
            assert.is_true(structuredAfter[2].done)
            assert.are.equal(3, structuredAfter[2].current)
            assert.is_true(structuredAfter[3].done)
            assert.are.equal(1, structuredAfter[3].current)

            assert.is_true(_G.BuildController:upgradeKeep(4))
            assert.are.equal(0, _G.BuildingManager:count("Keep"))
            assert.are.equal(1, _G.BuildingManager:count("Fortress"))
            assert.are.equal(0, MissionController.battleStats.structuresLost)
        end)

        it("unlocks EngineersGuild at tier 3 in level_2_castle.lua", function()
            local savedUpdateKeep = _G.updateKeepUpgradeButton
            local savedCastleGroup = ActionBar.groups and ActionBar.groups["castle"]
            local savedL3Wood = package.loaded["states.ui.construction.level_3_castleWood"]
            local savedL3Stone = package.loaded["states.ui.construction.level_3_castleStone"]
            local savedL3Def = package.loaded["states.ui.construction.level_3_defenses"]

            local stubEl = { buttons = { castleButton = { setOnClick = function() end } } }
            local loader = love.filesystem.load("states/ui/construction/level_2_castle.lua")
            local _, castleBuildings = loader(stubEl, function() end, function() end)

            _G.updateKeepUpgradeButton = savedUpdateKeep
            if ActionBar.groups then
                ActionBar.groups["castle"] = savedCastleGroup
            end
            package.loaded["states.ui.construction.level_3_castleWood"] = savedL3Wood
            package.loaded["states.ui.construction.level_3_castleStone"] = savedL3Stone
            package.loaded["states.ui.construction.level_3_defenses"] = savedL3Def

            local tiersById = {}
            for _, entry in ipairs(castleBuildings) do
                tiersById[entry.id] = entry.tier
            end
            assert.are.equal(3, tiersById["EngineersGuild"])
            assert.are.equal(4, tiersById["TunnelersGuild"])
            assert.are.equal(3, tiersById["StoneBarracks"])
        end)
    end)

    describe("battleStats event telemetry and bitser persistence", function()
        it("records combat destruction, breaches, unit kills, waves, and elapsed time without counting upgrades or refunds", function()
            _G.state.missionNr = "telemetry_test"
            MissionController.missionName = "telemetry_test"
            MissionController.NoTimeLimit = true

            local stockpile = Stockpile:new(12, 12)
            _G.BuildingManager:add(stockpile)
            for _ = 1, 60 do
                _G.stockpile:store("wood")
            end

            -- Manual player demolish (with refund) must NOT increment structuresLost
            local manualHut = WoodcutterHut:new(20, 20)
            _G.BuildingManager:add(manualHut)
            _G.DestructionController:destroyAtLocation(20, 20)
            assert.are.equal(0, MissionController.battleStats.structuresLost)

            -- Forced Keep upgrade must NOT increment structuresLost
            local saxon = SaxonHall:new(30, 30)
            _G.BuildingManager:add(saxon)
            assert.is_true(_G.BuildController:upgradeKeep(2))
            assert.are.equal(0, MissionController.battleStats.structuresLost)

            -- Enemy combat destruction (noRefund = true, not force) increments structuresLost
            local combatHut = WoodcutterHut:new(24, 20)
            _G.BuildingManager:add(combatHut)
            combatHut:takeDamage(9999)
            assert.are.equal(1, MissionController.battleStats.structuresLost)
            assert.are.equal(0, MissionController.battleStats.wallsBreached)

            -- Enemy wall breach increments both structuresLost and wallsBreached
            local wall = StoneWall:new(18, 18)
            _G.BuildingManager:add(wall)
            wall:takeDamage(9999)
            assert.are.equal(2, MissionController.battleStats.structuresLost)
            assert.are.equal(1, MissionController.battleStats.wallsBreached)

            -- Unit kills track enemy vs player factions
            local enemy = Spearman:new(14, 14, Factions.ENEMY)
            local ally = Spearman:new(15, 14, Factions.PLAYER)
            enemy:die(ally)
            ally:die(enemy)
            assert.are.equal(1, MissionController.battleStats.raidersSlain)
            assert.are.equal(1, MissionController.battleStats.troopsLost)

            -- Duplicate subscribe() call must remain idempotent
            MissionController:subscribe()
            _G.bus.emit(Events.OnWaveSpawned, {}, {}, "Wave!")
            assert.are.equal(1, MissionController.battleStats.wavesSpawned)

            -- Elapsed seconds synced from WaveController.missionElapsed while active
            _G.WaveController.missionElapsed = 73.25
            MissionController:Display()
            assert.are.near(73.25, MissionController.battleStats.elapsedSeconds, 1e-6)

            -- setMissionState resets battleStats cleanly
            MissionController:setMissionState("mission_raid_test")
            assert.are.same({
                raidersSlain = 0,
                troopsLost = 0,
                structuresLost = 0,
                wallsBreached = 0,
                wavesSpawned = 0,
                elapsedSeconds = 0,
                continuedSandbox = false,
            }, MissionController.battleStats)
        end)

        it("round-trips battleStats through bitser and handles legacy saves safely", function()
            local mc = MissionController.class:new()
            mc.missionName = "military3"
            mc.missionNumber = 3
            mc.battleStats = {
                raidersSlain = 18,
                troopsLost = 4,
                structuresLost = 3,
                wallsBreached = 2,
                wavesSpawned = 4,
                elapsedSeconds = 412.5,
                continuedSandbox = true,
            }

            local raw = mc:serialize()
            local decoded = bitser.loads(bitser.dumps(raw))
            local mc2 = MissionController.class:new()
            mc2:deserialize(decoded)

            assert.are.same(mc.battleStats, mc2.battleStats)

            -- Legacy won save without battleStats defaults continuedSandbox = true
            local mcLegacyWin = MissionController.class:new()
            mcLegacyWin:deserialize({
                missionName = "mission1",
                youWin = true,
            })
            assert.is_true(mcLegacyWin.battleStats.continuedSandbox)
            assert.are.equal(0, mcLegacyWin.battleStats.raidersSlain)

            -- Legacy active save without battleStats defaults continuedSandbox = false
            local mcLegacyActive = MissionController.class:new()
            mcLegacyActive:deserialize({
                missionName = "mission1",
                youWin = false,
            })
            assert.is_false(mcLegacyActive.battleStats.continuedSandbox)
        end)
    end)
end)
