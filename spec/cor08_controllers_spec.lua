local b = require("busted")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local assert = require("luassert")

local State = require("objects.State")
local MissionController = require("objects.Controllers.MissionController")
local TimeController = require("objects.Controllers.TimeController")
local DestructionController = require("objects.Controllers.DestructionController")
local ArrowController = require("objects.Controllers.ArrowController")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local Spearman = require("objects.Units.Spearman")

describe("COR-08 core controller fixes", function()
    local savedState
    local savedMission
    local savedTime
    local savedDestruction
    local savedArrow
    local savedDt

    before_each(function()
        savedState = _G.state
        savedMission = _G.MissionController
        savedTime = _G.TimeController
        savedDestruction = _G.DestructionController
        savedArrow = _G.ArrowController
        savedDt = _G.dt

        _G.state = State:new()
        _G.state.initialized = true
        _G.MissionController = MissionController
        _G.TimeController = TimeController
        _G.DestructionController = DestructionController:new()
        _G.ArrowController = ArrowController
        ArrowController:clearImpactHooks()
        ArrowController.landingEffects = {}
    end)

    after_each(function()
        ArrowController:clearImpactHooks()
        ArrowController.landingEffects = {}
        if _G.state and _G.state ~= savedState and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
        _G.MissionController = savedMission
        _G.TimeController = savedTime
        _G.DestructionController = savedDestruction
        _G.ArrowController = savedArrow
        _G.dt = savedDt
    end)

    describe("MissionController", function()
        it("resets module-level goldFromTax and goldFromTrade on initialize()", function()
            MissionController:initialize()
            _G.bus.emit(Events.OnTaxCollected, 0, 1, 75)
            _G.bus.emit(Events.OnMarketSell, 5, "wood", 100, 140)

            MissionController.missionName = "test_mission"
            MissionController.NoTimeLimit = true
            MissionController.goals = {
                taxGoal = {
                    resourceType = "goldTax",
                    taskValue = 50,
                    taskText = "Tax: ",
                    taskDone = false,
                },
                tradeGoal = {
                    resourceType = "goldTrade",
                    taskValue = 30,
                    taskText = "Trade: ",
                    taskDone = false,
                },
            }
            MissionController:Display()
            assert.are.equal(75, MissionController.goldFromTax)
            assert.are.equal(40, MissionController.goldFromTrade)

            -- Re-initializing for a new mission must clear accumulated module counters
            MissionController:initialize()
            MissionController.missionName = "test_mission_2"
            MissionController.NoTimeLimit = true
            MissionController.goals = {
                taxGoal = {
                    resourceType = "goldTax",
                    taskValue = 50,
                    taskText = "Tax: ",
                    taskDone = false,
                },
                tradeGoal = {
                    resourceType = "goldTrade",
                    taskValue = 30,
                    taskText = "Trade: ",
                    taskDone = false,
                },
            }
            MissionController:Display()
            assert.are.equal(0, MissionController.goldFromTax)
            assert.are.equal(0, MissionController.goldFromTrade)
            assert.is_false(MissionController.goals.taxGoal.taskDone)
            assert.is_false(MissionController.goals.tradeGoal.taskDone)
            assert.is_false(MissionController.youWin)
        end)

        it("marks resource, gold, goldTax, and goldTrade goals done at exact target value", function()
            MissionController:initialize()
            MissionController.missionName = "exact_target_test"
            MissionController.NoTimeLimit = true
            _G.state.resources.wood = 99
            _G.state.gold = 499
            _G.bus.emit(Events.OnTaxCollected, 0, 1, 19)
            _G.bus.emit(Events.OnMarketSell, 1, "wood", 100, 129)

            MissionController.goals = {
                woodGoal = {
                    resourceType = "resources",
                    taskResource = "wood",
                    taskValue = 100,
                    taskText = "Wood: ",
                    taskDone = false,
                },
                goldGoal = {
                    resourceType = "gold",
                    taskValue = 500,
                    taskText = "Gold: ",
                    taskDone = false,
                },
                taxGoal = {
                    resourceType = "goldTax",
                    taskValue = 20,
                    taskText = "Tax: ",
                    taskDone = false,
                },
                tradeGoal = {
                    resourceType = "goldTrade",
                    taskValue = 30,
                    taskText = "Trade: ",
                    taskDone = false,
                },
            }

            -- Just below target: none done
            MissionController:Display()
            assert.is_false(MissionController.goals.woodGoal.taskDone)
            assert.is_false(MissionController.goals.goldGoal.taskDone)
            assert.is_false(MissionController.goals.taxGoal.taskDone)
            assert.is_false(MissionController.goals.tradeGoal.taskDone)
            assert.is_false(MissionController.youWin)

            -- Exactly at target: all done without needing target + 1
            _G.state.resources.wood = 100
            _G.state.gold = 500
            _G.bus.emit(Events.OnTaxCollected, 0, 1, 1)
            _G.bus.emit(Events.OnMarketSell, 1, "wood", 100, 101)
            -- Prevent writing CampaignData.bin during unit test
            local savedDump = require("libraries.bitser").dumpLoveFile
            require("libraries.bitser").dumpLoveFile = function() end
            local ok, err = pcall(function()
                MissionController:Display()
            end)
            require("libraries.bitser").dumpLoveFile = savedDump
            assert.is_true(ok, err)

            assert.is_true(MissionController.goals.woodGoal.taskDone)
            assert.is_true(MissionController.goals.goldGoal.taskDone)
            assert.is_true(MissionController.goals.taxGoal.taskDone)
            assert.is_true(MissionController.goals.tradeGoal.taskDone)
            assert.is_true(MissionController.youWin)
        end)
    end)

    describe("TimeController", function()
        it("updates numeric month alongside currentMonth and year in setCurrentDate()", function()
            TimeController:initialize()
            assert.are.equal(1, TimeController.month)

            local retYear = TimeController:setCurrentDate(7, 1042)
            assert.are.equal(1042, retYear)
            assert.are.equal(7, TimeController.month)
            assert.are.equal(TimeController.class.TIME_MONTHS[7], TimeController:getCurrentMonth())
            assert.are.equal(1042, TimeController:getCurrentYear())

            -- Out-of-range month wraps cleanly to 1..12
            TimeController:setCurrentDate(14, 1050)
            assert.are.equal(2, TimeController.month)
            assert.are.equal(TimeController.class.TIME_MONTHS[2], TimeController:getCurrentMonth())
        end)

        it("preserves timer overshoot across monthly tick in update()", function()
            local SaveManager = require("objects.Controllers.SaveManager")
            local savedAutosave = SaveManager.autosave
            SaveManager.autosave = function() end
            local ok, err = pcall(function()
                TimeController:initialize()
                _G.dt = TimeController.class.TIME_INTERVAL + 4.5
                TimeController:update()
            end)
            SaveManager.autosave = savedAutosave
            assert.is_true(ok, err)
            assert.are.equal(2, TimeController.month)
            assert.are.near(4.5, TimeController.timer, 0.0001)
        end)
    end)

    describe("DestructionController", function()
        it("triggers drag-demolition on both horizontal and vertical mouse drags", function()
            local dc = _G.DestructionController
            dc.active = true
            local calls = {}
            dc.destroyAtLocation = function(_, gx, gy)
                calls[#calls + 1] = { gx = gx, gy = gy }
            end

            local savedIsDown = love.mouse.isDown
            local savedGetPos = love.mouse.getPosition
            local savedGetTile = _G.getTerrainTileOnMouse
            local curGX, curGY = 10, 10

            love.mouse.isDown = function() return true end
            love.mouse.getPosition = function() return 0, 0 end
            _G.getTerrainTileOnMouse = function() return curGX, curGY end

            local ok, err = pcall(function()
                dc:update() -- (10, 10)
                curGX, curGY = 11, 10 -- horizontal drag (prevGY == gy)
                dc:update()
                curGX, curGY = 11, 11 -- vertical drag (prevGX == gx)
                dc:update()
                -- Same tile again should not re-trigger
                dc:update()
            end)

            love.mouse.isDown = savedIsDown
            love.mouse.getPosition = savedGetPos
            _G.getTerrainTileOnMouse = savedGetTile
            assert.is_true(ok, err)

            assert.are.equal(3, #calls)
            assert.are.same({ gx = 10, gy = 10 }, calls[1])
            assert.are.same({ gx = 11, gy = 10 }, calls[2])
            assert.are.same({ gx = 11, gy = 11 }, calls[3])
        end)

        it("deduplicates multi-tile demolition refunds, destroy calls, and BuildingManager removals", function()
            local dc = _G.DestructionController
            local Structure = require("objects.Structure")
            local buildings = require("objects.buildings")
            local savedFakeDef = buildings["Cor08FakeMultiTile"]
            buildings["Cor08FakeMultiTile"] = {
                cost = { gold = 15, wood = 7 },
            }

            local FakeClass = _G.class("Cor08FakeMultiTile", Structure)
            FakeClass.static.WIDTH = 2
            FakeClass.static.LENGTH = 2
            FakeClass.static.DESTRUCTIBLE = true

            local destroyCounts = { parent = 0, alias = 0 }
            local parent = setmetatable({
                class = FakeClass,
                gx = 20,
                gy = 20,
                health = 100,
                destroy = function()
                    destroyCounts.parent = destroyCounts.parent + 1
                end,
            }, { __index = FakeClass })

            local alias = setmetatable({
                class = FakeClass,
                parent = parent,
                gx = 21,
                gy = 20,
                destroy = function()
                    destroyCounts.alias = destroyCounts.alias + 1
                end,
            }, { __index = FakeClass })

            local savedObjFromSub = _G.objectFromSubclassAtGlobal
            local savedAllFromSub = _G.allObjectsFromSubclassAtGlobal
            local savedBM = _G.BuildingManager
            local savedStockpile = _G.stockpile
            local savedTerrain = _G.state.Terrain
            local savedRevert = dc.revertWalkability
            local savedVfx = dc.spawnDestructionVfx

            local bmRemovals = 0
            local storedResources = {}
            _G.state.gold = 100
            _G.objectFromSubclassAtGlobal = function() return alias end
            _G.allObjectsFromSubclassAtGlobal = function()
                -- Return both parent and alias on every tile to verify deduplication
                return { parent, alias }
            end
            _G.BuildingManager = {
                remove = function()
                    bmRemovals = bmRemovals + 1
                end,
            }
            _G.stockpile = {
                store = function(_, res, amt)
                    storedResources[res] = (storedResources[res] or 0) + (amt or 1)
                end,
            }
            _G.state.Terrain = {
                terrainSetTileAt = function() end,
                tileShouldBeCliff = function() return false end,
            }
            dc.revertWalkability = function() end
            dc.spawnDestructionVfx = function() end

            local ok, err = pcall(function()
                dc:destroyAtLocation(21, 20)
            end)

            buildings["Cor08FakeMultiTile"] = savedFakeDef
            _G.objectFromSubclassAtGlobal = savedObjFromSub
            _G.allObjectsFromSubclassAtGlobal = savedAllFromSub
            _G.BuildingManager = savedBM
            _G.stockpile = savedStockpile
            _G.state.Terrain = savedTerrain
            dc.revertWalkability = savedRevert
            dc.spawnDestructionVfx = savedVfx
            assert.is_true(ok, err)

            assert.are.equal(1, destroyCounts.parent)
            assert.are.equal(1, destroyCounts.alias)
            assert.are.equal(1, bmRemovals)
            -- Integer floor(15 / 2) = 7 gold, floor(7 / 2) = 3 wood, refunded exactly once
            assert.are.equal(107, _G.state.gold)
            assert.are.equal(3, storedResources.wood)
        end)
    end)

    describe("ArrowController", function()
        it("clamps getVerticalSpriteIndex() to 1..9 for extreme and NaN angles", function()
            local origin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = Factions.PLAYER }
            local proj = ArrowController:shootArrow(origin, 20, 10)
            assert.is_not_nil(proj)

            local extremeAngles = { -math.pi, -2.5, -math.pi / 2, 0, math.pi / 2, 2.5, math.pi, 0 / 0 }
            for _, angle in ipairs(extremeAngles) do
                proj.arrowAngle = angle
                local vIdx = proj:getVerticalSpriteIndex(false)
                local svIdx = proj:getVerticalSpriteIndex(true)
                assert.is_true(vIdx >= 1 and vIdx <= 9, "vIdx out of range: " .. tostring(vIdx))
                assert.is_true(svIdx >= 1 and svIdx <= 9, "svIdx out of range: " .. tostring(svIdx))
            end
        end)

        it("updates arrowAngle using self.hsp and zeroes self.hsp on impact without post-impact drift", function()
            local origin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = Factions.PLAYER }
            local proj = ArrowController:shootArrow(origin, 18, 10)
            assert.is_not_nil(proj)

            proj.hsp = 0
            proj.arrowAngle = 0.25
            proj:update(0.05)
            assert.are.equal(0.25, proj.arrowAngle)

            -- Force impact on next update
            proj.hsp = 10
            proj._y = 490
            proj.altitude = 0
            local fxBefore, fyBefore = proj.fx, proj.fy
            proj:update(0.05)
            assert.is_false(proj.flying)
            assert.are.equal(0, proj.hsp)
            assert.are.equal(fxBefore, proj.fx)
            assert.are.equal(fyBefore, proj.fy)
        end)

        it("does not treat nil factions as hostile in splash damage unless friendlyFire is true", function()
            local nilOrigin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = nil }
            local playerUnit = Spearman:new(20, 20, Factions.PLAYER)
            local hpBefore = playerUnit.health

            local boulder = ArrowController:shootProjectile("boulder", nilOrigin, 20, 20)
            assert.is_not_nil(boulder)
            boulder:applyImpactEffects(20, 20)
            assert.are.equal(hpBefore, playerUnit.health)

            local ffBoulder = ArrowController:shootProjectile("boulder", nilOrigin, 20, 20, { friendlyFire = true })
            assert.is_not_nil(ffBoulder)
            ffBoulder:applyImpactEffects(20, 20)
            assert.is_true(playerUnit.health < hpBefore)
        end)

        it("bounds knockback within upper map limits and updates spatial index", function()
            local mapW = _G.state.map:getMapWidthInTiles()
            local edgeEnemy = Spearman:new(mapW - 1, 10, Factions.ENEMY)
            local origin = { gx = mapW - 10, gy = 10, fx = (mapW - 10) * 1000, fy = 10000, faction = Factions.PLAYER }

            local bolt = ArrowController:shootProjectile("ballista_bolt", origin, mapW - 2, 10)
            assert.is_not_nil(bolt)
            bolt:applyImpactEffects(mapW - 2, 10)
            assert.is_true(edgeEnemy.gx < mapW)
            assert.is_true(edgeEnemy.gx >= 0)

            -- Knockback in open space moves unit and updates spatial index
            local openEnemy = Spearman:new(31, 30, Factions.ENEMY)
            local knockBolt = ArrowController:shootProjectile("boulder", {
                gx = 20, gy = 30, fx = 20000, fy = 30000, faction = Factions.PLAYER
            }, 30, 30)
            assert.is_not_nil(knockBolt)
            knockBolt:applyImpactEffects(30, 30)
            assert.is_true(openEnemy.gx > 31)
            local foundInNewCell = false
            _G.state.combatSpatialIndex:queryRadius(openEnemy.gx, openEnemy.gy, 1, function(u)
                if u == openEnemy then
                    foundInNewCell = true
                end
            end)
            assert.is_true(foundInNewCell)
        end)
    end)
end)
