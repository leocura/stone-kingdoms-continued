local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")
local bitser = require("libraries.bitser")

local bit = _G.bit or require("bit")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local nodeFfi = require("libraries.jumper.core.node_ffi")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local Commander = require("objects.Controllers.Commander")
local StoneWall = require("objects.Structures.StoneWall")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local WoodenWall = require("objects.Structures.WoodenWall")
local SquareTower = require("objects.Structures.SquareTower")
local StoneStairs = require("objects.Structures.StoneStairs")
local Moat = require("objects.Structures.Moat")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local SiegeLadder = require("objects.Structures.SiegeLadder")
local Ladderman = require("objects.Units.Ladderman")
local SiegeTower = require("objects.Units.SiegeTower")
local Swordsman = require("objects.Units.Swordsman")
local Archer = require("objects.Units.Archer")
local Knight = require("objects.Units.Knight")
local Peasant = require("objects.Units.Peasant")

local function placeUnitAt(unit, gx, gy, center)
    local offset = center and 500 or 0
    unit.fx = gx * 1000 + offset
    unit.fy = gy * 1000 + offset
    unit.elevationLayer = 0
    unit:updatePosition()
    if unit.calculatePosition then
        unit:calculatePosition()
    end
end

describe("fortifications phase 4: SiegeLadder, Ladderman & non-bashing SiegeTower boarding", function()
    local savedPlaySfx
    local savedDt
    local savedDefenseController
    local savedDestructionController
    local savedGetTerrainTileOnMouse

    before_each(function()
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedDefenseController = _G.DefenseController
        savedDestructionController = _G.DestructionController
        savedGetTerrainTileOnMouse = _G.getTerrainTileOnMouse

        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.DefenseController = DefenseController
        DefenseController:clear()
        _G.DestructionController = DestructionController
        DestructionController.active = false
        Commander.selectedUnits = {}
        Commander.selectedUnitsByType = {}
        Commander.commandMode = nil

        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
    end)

    after_each(function()
        Commander.selectedUnits = {}
        Commander.selectedUnitsByType = {}
        Commander.commandMode = nil
        DefenseController:clear()
        _G.DefenseController = savedDefenseController
        _G.DestructionController = savedDestructionController
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        _G.getTerrainTileOnMouse = savedGetTerrainTileOnMouse
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("SiegeLadder placement rules & bridge stamping", function()
        it("validates wall types, adjacency, moat, stairs, and duplicate bridges", function()
            local stoneWall = StoneWall:new(15, 15)
            stoneWall.faction = Factions.PLAYER
            local woodWall = WalkableWoodenWall:new(20, 15)
            woodWall.faction = Factions.PLAYER
            local nonWalkableWall = WoodenWall:new(25, 15)
            local tower = SquareTower:new(30, 15)

            local ok, reason = SiegeLadder.static.canPlaceAt(14, 15, stoneWall)
            assert.is_true(ok)
            assert.is_nil(reason)

            ok, reason = SiegeLadder.static.canPlaceAt(14, 14, stoneWall)
            assert.is_false(ok)
            assert.equal("not_adjacent", reason)

            ok, reason = SiegeLadder.static.canPlaceAt(24, 15, nonWalkableWall)
            assert.is_false(ok)
            assert.equal("invalid_wall", reason)

            ok, reason = SiegeLadder.static.canPlaceAt(29, 15, tower)
            assert.is_false(ok)
            assert.equal("invalid_wall", reason)

            Moat:new(16, 15)
            ok, reason = SiegeLadder.static.canPlaceAt(16, 15, stoneWall)
            assert.is_false(ok)
            assert.equal("blocked_by_moat", reason)

            StoneStairs:new(15, 16)
            ok, reason = SiegeLadder.static.canPlaceAt(15, 16, stoneWall)
            assert.is_false(ok)
            assert.is_not_nil(reason)

            local stoneLadder, err = SiegeLadder.static.place(14, 15, stoneWall, Factions.ENEMY)
            assert.is_not_nil(stoneLadder)
            assert.is_nil(err)
            assert.is_true(SiegeLadder.static.IS_WALL_ATTACHMENT)
            assert.is_true(SiegeLadder.static.GROUND_MOUNTED)
            assert.equal(24, stoneLadder.bridgeHeight)
            assert.equal("east", stoneLadder.orientation)
            assert.equal(0, _G.state.map:getWalkable(14, 15))
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))
            assert.is_true(bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE) ~= 0)

            -- Duplicate bridge on same tile rejected
            local dup, dupErr = SiegeLadder.static.place(14, 15, stoneWall, Factions.ENEMY)
            assert.is_nil(dup)
            assert.equal("bridge_exists", dupErr)

            -- WalkableWoodenWall gets 18-px step
            local woodLadder = SiegeLadder.static.place(19, 15, woodWall, Factions.ENEMY)
            assert.is_not_nil(woodLadder)
            assert.equal(18, woodLadder.bridgeHeight)
            assert.equal(18, _G.state.map:getWalkingHeight(19, 15))

            -- Tile height of 24 stays grounded visually on non-climbers
            local knight = Knight:new(14, 15, Factions.ENEMY)
            local peasant = Peasant:new(14, 15, Factions.PLAYER)
            assert.equal(0, knight:getWalkingHeight())
            assert.equal(0, peasant:getWalkingHeight())
        end)

        it("restores tile on ladder HP death without harming the supporting wall", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local ladder = SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))

            ladder:takeDamage(100, nil)
            assert.is_true(ladder.toBeDeleted)
            assert.is_false(wall.toBeDeleted)
            assert.equal(48, _G.state.map:getWalkingHeight(15, 15))
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
        end)

        it("preserves permanent StoneStairs in restoreGroundBridgeTile", function()
            StoneStairs:new(18, 18)
            assert.equal(24, _G.state.map:getWalkingHeight(18, 18))
            assert.is_false(DefenseController:restoreGroundBridgeTile(18, 18))
            assert.equal(24, _G.state.map:getWalkingHeight(18, 18))
        end)
    end)

    describe("Ladderman placement & Commander right-click targeting", function()
        it("places a SiegeLadder after 0.5s animation and transitions to light skirmisher", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local ladderman = Ladderman:new(14, 15, Factions.ENEMY)
            assert.is_true(ladderman.hasLadder)

            assert.is_true(ladderman:attackTarget(wall))
            assert.equal("Placing ladder", ladderman.state)
            assert.is_true(ladderman.isPlacingLadder)

            ladderman:update(0.3)
            assert.is_true(ladderman.hasLadder)
            assert.is_false(DefenseController:hasActiveBridgeAt(14, 15))

            ladderman:update(0.25)
            assert.is_false(ladderman.hasLadder)
            assert.equal("Idle", ladderman.state)
            assert.is_true(DefenseController:hasActiveBridgeAt(14, 15))
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))

            local okSecond, errSecond = ladderman:orderPlaceLadder(wall)
            assert.is_false(okSecond)
            assert.equal("no_ladder", errSecond)
        end)

        it("routes right-click on hostile and friendly walls to Ladderman and SiegeTower", function()
            local hostileWall = StoneWall:new(15, 15)
            hostileWall.faction = Factions.ENEMY
            local friendlyWall = StoneWall:new(20, 15)
            friendlyWall.faction = Factions.PLAYER

            local ladderman = Ladderman:new(14, 15, Factions.PLAYER)
            local tower = SiegeTower:new(19, 15, Factions.PLAYER, { preCrewed = true })
            Commander.selectedUnits = { ladderman }
            _G.getTerrainTileOnMouse = function() return 15, 15 end
            assert.is_true(Commander:mousereleased(0, 0, 2))
            assert.equal("Placing ladder", ladderman.state)
            assert.is_true(ladderman.isPlacingLadder)

            Commander.selectedUnits = { tower }
            _G.getTerrainTileOnMouse = function() return 20, 15 end
            assert.is_true(Commander:mousereleased(0, 0, 2))
            assert.is_true(tower.docked)
            assert.equal("Docked", tower.state)
        end)
    end)

    describe("infantry climb-to-melee, boiling oil vulnerability & push-off counterplay", function()
        local savedMapW, savedMapH, savedCollisionMap, savedNodes
        local size, grid, finder

        before_each(function()
            savedMapW = _G.MAP_W
            savedMapH = _G.MAP_H
            savedCollisionMap = _G.collisionMap
            savedNodes = _G.nodes

            size = 24
            _G.MAP_W, _G.MAP_H = size, size
            _G.collisionMap = ffi.new("unsigned char[" .. size .. "][" .. size .. "]", {})
            local Grid = require("libraries.jumper.grid")
            local Pathfinder = require("libraries.jumper.pathfinder")
            grid = Grid(_G.collisionMap)
            finder = Pathfinder(grid, "JPS", 0)
        end)

        after_each(function()
            if _G.nodes then
                for i = 0, size - 1 do
                    ffi.C.free(_G.nodes[i])
                end
            end
            _G.MAP_W = savedMapW
            _G.MAP_H = savedMapH
            _G.collisionMap = savedCollisionMap
            _G.nodes = savedNodes
        end)

        local function syncWindow()
            local map = _G.state.map
            for x = 0, size - 1 do
                for y = 0, size - 1 do
                    _G.nodes[x][y].walkable = map:getWalkable(x, y)
                    _G.nodes[x][y].walkingHeight = map:getWalkingHeight(x, y)
                    _G.nodes[x][y].accessFlags = map:getTileAccess(x, y)
                    _G.nodes[x][y].layer = 0
                end
            end
        end

        it("lets infantry path up SiegeLadder to engage wall archers while blocking Knight/Peasant", function()
            local wall = StoneWall:new(12, 12)
            wall.faction = Factions.PLAYER
            syncWindow()

            local archer = Archer:new(12, 12, Factions.PLAYER)
            local swordsman = Swordsman:new(10, 12, Factions.ENEMY)
            local knight = Knight:new(10, 12, Factions.ENEMY)
            local peasant = Peasant:new(10, 12, Factions.ENEMY)

            -- Sheer wall cannot be climbed before ladder placement
            local blockedPath = finder:getPath(10, 12, 12, 12, nil, false, swordsman:getPathProfile(0))
            assert.is_nil(blockedPath)

            SiegeLadder.static.place(11, 12, wall, Factions.ENEMY)
            syncWindow()

            -- Climbing infantry can now path from ground -> ladder (24) -> wall (48)
            local climbPath = finder:getPath(10, 12, 12, 12, nil, false, swordsman:getPathProfile(0))
            assert.is_not_nil(climbPath)

            -- Non-climbers remain blocked from stepping onto the ladder bridge
            assert.is_nil(finder:getPath(10, 12, 11, 12, nil, false, knight:getPathProfile(0)))
            assert.is_nil(finder:getPath(10, 12, 11, 12, nil, false, peasant:getPathProfile(0)))

            -- Swordsman targets ladder tile and damages wall archer once climbing
            local adjX, adjY, adjLayer = swordsman:findAdjacentWalkableTile(archer)
            assert.equal(11, adjX)
            assert.equal(12, adjY)
            assert.equal(0, adjLayer)

            placeUnitAt(swordsman, 11, 12, true)
            assert.equal(24, swordsman:getWalkingHeight())
            assert.is_true(swordsman:canMeleeReach(archer))
            local hpBefore = archer.health
            swordsman:attackTarget(archer)
            swordsman:updateAttacking(0.016)
            assert.is_true(archer.health < hpBefore)
        end)

        it("hits ladder climbers with BoilingOilPot while sparing rampart defenders", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local pot = BoilingOilPot:new(15, 15, Factions.PLAYER)
            SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)

            local climber = Swordsman:new(14, 15, Factions.ENEMY)
            placeUnitAt(climber, 14, 15, true)
            local wallEnemy = Swordsman:new(15, 15, Factions.ENEMY)
            placeUnitAt(wallEnemy, 15, 15, true)

            assert.equal(24, climber:getWalkingHeight())
            assert.equal(48, wallEnemy:getWalkingHeight())
            assert.is_true(pot:canHitUnit(climber))
            assert.is_false(pot:canHitUnit(wallEnemy))

            local climberHP = climber.health
            local wallEnemyHP = wallEnemy.health
            local ok, res = pot:pour(14, 15, { force = true })
            assert.is_true(ok)
            assert.equal(1, res.hits)
            assert.is_true(climber.health < climberHP)
            assert.equal(wallEnemyHP, wallEnemy.health)
        end)

        it("lets defenders push off SiegeLadder in 1.5s, knocking climbers down for 20 armor-bypassing damage", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local ladder = SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)

            local defender = Swordsman:new(15, 15, Factions.PLAYER)
            placeUnitAt(defender, 15, 15, true)
            local climber = Swordsman:new(14, 15, Factions.ENEMY)
            placeUnitAt(climber, 14, 15, true)
            local hpBefore = climber.health

            DefenseController:update(1.0)
            assert.is_false(ladder.toBeDeleted)
            assert.is_true(ladder.pushOffProgress > 0.6)

            DefenseController:update(0.6)
            assert.is_true(ladder.toBeDeleted)
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
            assert.equal(hpBefore - 20, climber.health)
            assert.equal(0, climber.elevationLayer)
        end)

        it("accelerates push-off with multiple defenders", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local wall2 = StoneWall:new(15, 16)
            wall2.faction = Factions.PLAYER
            local ladder = SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)

            local d1 = Swordsman:new(15, 15, Factions.PLAYER)
            placeUnitAt(d1, 15, 15, true)
            local d2 = Swordsman:new(15, 16, Factions.PLAYER)
            placeUnitAt(d2, 15, 16, true)

            DefenseController:update(1.05)
            assert.is_true(ladder.toBeDeleted)
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
        end)
    end)

    describe("non-bashing SiegeTower boarding ramp & teardown", function()
        it("docks without hull levitation or bashing damage and resists defender push-off", function()
            assert.equal(0, UnitStats.SiegeTower.meleeDamage)
            assert.equal(0, UnitStats.SiegeTower.structureDamageMultiplier)

            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local hpBefore = wall.health

            local uncrewed = SiegeTower:new(14, 15, Factions.ENEMY)
            local okUncrewed, errUncrewed = uncrewed:orderDockWall(wall)
            assert.is_false(okUncrewed)
            assert.equal("uncrewed", errUncrewed)
            uncrewed:die()

            local tower = SiegeTower:new(14, 15, Factions.ENEMY, { preCrewed = true })
            local defender = Swordsman:new(15, 15, Factions.PLAYER)
            placeUnitAt(defender, 15, 15, true)
            assert.is_false(tower:attackTarget(defender))

            assert.is_true(tower:orderDockWall(wall))
            assert.is_true(tower.docked)
            assert.is_true(tower.bridgeDeployed)
            assert.equal("Docked", tower.state)
            assert.equal(hpBefore, wall.health)
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))
            assert.is_true(bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE) ~= 0)

            -- Tower hull stays grounded at height 0 while infantry climb at height 24
            assert.equal(0, tower:getWalkingHeight())
            local climber = Swordsman:new(14, 15, Factions.ENEMY)
            placeUnitAt(climber, 14, 15, true)
            assert.equal(24, climber:getWalkingHeight())

            -- Defenders cannot push off a docked SiegeTower
            DefenseController:update(5.0)
            assert.is_true(tower.docked)
            assert.is_false(tower.toBeDeleted)
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))

            -- Move order automatically undocks and restores tile
            tower:gotoUserWaypoint(12, 15)
            assert.is_false(tower.docked)
            assert.is_false(tower.bridgeDeployed)
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
        end)

        it("tears down docked SiegeTower and SiegeLadder when the supporting wall collapses", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local ladder = SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)
            local tower = SiegeTower:new(16, 15, Factions.ENEMY, { preCrewed = true })
            assert.is_true(tower:dockToWall(wall))
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(24, _G.state.map:getWalkingHeight(16, 15))

            DestructionController:destroyAtLocation(15, 15, false, false, true, wall)
            assert.is_true(ladder.toBeDeleted)
            assert.is_false(tower.docked)
            assert.is_false(tower.bridgeDeployed)
            assert.equal("Idle", tower.state)
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(0, _G.state.map:getWalkingHeight(16, 15))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(16, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
        end)

        it("undocks and restores tile when a docked SiegeTower is destroyed", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local tower = SiegeTower:new(14, 15, Factions.ENEMY, { preCrewed = true })
            assert.is_true(tower:dockToWall(wall))
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))

            tower:die()
            assert.is_false(tower.docked)
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))
            assert.equal(0, bit.band(_G.state.map:getTileAccess(14, 15), nodeFfi.ACCESS_CLIMB_BRIDGE))
        end)
    end)

    describe("save/load serialization round-trip", function()
        it("persists SiegeLadder, Ladderman, and docked SiegeTower cleanly through bitser", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local ladder = SiegeLadder.static.place(14, 15, wall, Factions.ENEMY)
            ladder.pushOffProgress = 0.45
            local ladderData = bitser.loads(bitser.dumps(ladder:serialize()))
            ladder:destroy()
            assert.equal(0, _G.state.map:getWalkingHeight(14, 15))

            local restoredLadder = SiegeLadder:deserialize(ladderData)
            assert.equal(15, restoredLadder.wallGX)
            assert.equal(15, restoredLadder.wallGY)
            assert.equal(24, restoredLadder.bridgeHeight)
            assert.is_true(math.abs(restoredLadder.pushOffProgress - 0.45) < 0.001)
            assert.equal(24, _G.state.map:getWalkingHeight(14, 15))
            assert.is_true(DefenseController:hasActiveBridgeAt(14, 15))

            -- Ladderman mid-placement
            local lm = Ladderman:new(16, 15, Factions.ENEMY)
            lm.hasLadder = true
            lm.state = "Placing ladder"
            lm.isPlacingLadder = true
            lm.placeTimer = 0.25
            lm.ladderTargetWallCoords = { gx = 15, gy = 15 }
            lm.ladderPlaceTile = { gx = 16, gy = 15 }
            local lmData = bitser.loads(bitser.dumps(lm:serialize()))
            local restoredLM = Ladderman:allocate()
            restoredLM:load(lmData)
            assert.is_true(restoredLM.hasLadder)
            assert.equal("Placing ladder", restoredLM.state)
            assert.is_true(restoredLM.isPlacingLadder)
            assert.is_true(math.abs(restoredLM.placeTimer - 0.25) < 0.001)
            assert.same({ gx = 15, gy = 15 }, restoredLM.ladderTargetWallCoords)
            assert.equal(wall, restoredLM.ladderTargetWall)

            -- Legacy Ladderman save defaults hasLadder = true
            local legacyLM = Ladderman:allocate()
            legacyLM:load({
                className = "Ladderman",
                gx = 10, gy = 10, i = 10, o = 10, cx = 0, cy = 0, x = 0, y = 0,
                fx = 10500, fy = 10500,
                unitOffsetX = 30, unitOffsetY = 57,
                locationsCx = {}, locationsCy = {}, locationsI = {}, locationsO = {},
                nd = {}, faction = Factions.ENEMY, health = 45, state = "Idle",
            })
            assert.is_true(legacyLM.hasLadder)

            -- Docked SiegeTower
            local tower = SiegeTower:new(16, 15, Factions.ENEMY, { preCrewed = true })
            assert.is_true(tower:dockToWall(wall))
            local towerData = bitser.loads(bitser.dumps(tower:serialize()))
            tower:undock()
            assert.equal(0, _G.state.map:getWalkingHeight(16, 15))

            local restoredTower = SiegeTower:allocate()
            restoredTower:load(towerData)
            assert.is_true(restoredTower.docked)
            assert.is_true(restoredTower.bridgeDeployed)
            assert.equal("Docked", restoredTower.state)
            assert.equal(16, restoredTower.dockGX)
            assert.equal(15, restoredTower.dockGY)
            assert.same({ gx = 15, gy = 15 }, restoredTower.dockedWallCoords)
            assert.equal(24, _G.state.map:getWalkingHeight(16, 15))
            assert.is_true(DefenseController:hasActiveBridgeAt(16, 15))
            assert.equal(0, restoredTower:getWalkingHeight())
        end)
    end)
end)
