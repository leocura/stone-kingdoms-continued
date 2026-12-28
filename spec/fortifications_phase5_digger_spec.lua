local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local Factions = require("objects.Enums.Factions")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local Commander = require("objects.Controllers.Commander")
local Digger = require("objects.Units.Digger")
local Archer = require("objects.Units.Archer")
local Moat = require("objects.Structures.Moat")
local StoneWall = require("objects.Structures.StoneWall")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local WoodenWall = require("objects.Structures.WoodenWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local WoodenStairs = require("objects.Structures.WoodenStairs")
local WoodenTower = require("objects.Structures.WoodenTower")
local WoodenPerimeterTower = require("objects.Structures.WoodenPerimeterTower")
local PerimeterTower = require("objects.Structures.PerimeterTower")
local DefenseTower = require("objects.Structures.DefenseTower")
local WoodenDefenseTower = require("objects.Structures.WoodenDefenseTower")
local SquareTower = require("objects.Structures.SquareTower")
local RoundTower = require("objects.Structures.RoundTower")
local StoneGate = require("objects.Structures.StoneGate")
local StoneGateBig = require("objects.Structures.StoneGateBig")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenGateBig = require("objects.Structures.WoodenGateBig")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")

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

local function simulateDrag(startGX, startGY, endGX, endGY)
    _G.getTerrainTileOnMouse = function(mx, my)
        return mx, my
    end
    assert.is_true(Commander:mousepressed(startGX, startGY, 1))
    assert.is_true(Commander.digDragActive)
    assert.is_true(Commander:mousereleased(endGX, endGY, 1))
end

local function simulateRightClick(gx, gy)
    _G.getTerrainTileOnMouse = function(mx, my)
        return mx, my
    end
    return Commander:mousereleased(gx, gy, 2)
end

describe("fortifications phase 5: Digger UI, line-drag moat workflow & undermining", function()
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
        Commander:clearDigDrag()
        Commander.lastWarning = nil
        Commander._consumeLeftRelease = false
        Commander._consumeRightRelease = false
        Commander.isDown = false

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
        Commander:clearDigDrag()
        Commander.lastWarning = nil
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

    describe("line-drag moat digging & filling with selection retention", function()
        it("distributes dig_moat Bresenham lines round-robin across selected Diggers and keeps selection", function()
            local d1 = Digger:new(10, 14, Factions.PLAYER)
            local d2 = Digger:new(11, 14, Factions.PLAYER)
            placeUnitAt(d1, 10, 14, true)
            placeUnitAt(d2, 11, 14, true)
            Commander.selectedUnits = { d1, d2 }
            Commander.selectedUnitsByType = { Digger = { d1, d2 } }

            Commander:beginDigMode()
            assert.equal("dig_moat", Commander.commandMode)

            simulateDrag(10, 15, 13, 15)
            assert.is_nil(Commander.commandMode)
            assert.is_false(Commander.digDragActive)
            assert.equal(2, #Commander.selectedUnits)
            assert.equal(d1, Commander.selectedUnits[1])
            assert.equal(d2, Commander.selectedUnits[2])

            assert.equal("Digging moat", d1.state)
            assert.equal("Digging moat", d2.state)
            assert.equal(10, d1.currentTask.gx)
            assert.equal(15, d1.currentTask.gy)
            assert.equal(1, #d1.diggerQueue)
            assert.equal(12, d1.diggerQueue[1].gx)
            assert.equal(11, d2.currentTask.gx)
            assert.equal(15, d2.currentTask.gy)
            assert.equal(1, #d2.diggerQueue)
            assert.equal(13, d2.diggerQueue[1].gx)

            -- Advance through first moat tile (2.5s)
            d1:update(1.5)
            assert.is_nil(DefenseController:getMoatAt(10, 15))
            d1:update(1.1)
            assert.is_not_nil(DefenseController:getMoatAt(10, 15))
            assert.equal(1, _G.state.map:getWalkable(10, 15))
            assert.equal(12, d1.currentTask.gx)

            d2:update(2.6)
            assert.is_not_nil(DefenseController:getMoatAt(11, 15))
            assert.equal(1, _G.state.map:getWalkable(11, 15))
            assert.equal(13, d2.currentTask.gx)

            -- Complete remaining queued tiles directly from adjacent tiles
            placeUnitAt(d1, 12, 14, true)
            d1:update(0.1)
            d1:update(2.6)
            assert.is_not_nil(DefenseController:getMoatAt(12, 15))
            assert.equal("Idle", d1.state)

            placeUnitAt(d2, 13, 14, true)
            d2:update(0.1)
            d2:update(2.6)
            assert.is_not_nil(DefenseController:getMoatAt(13, 15))
            assert.equal("Idle", d2.state)

            -- Now drag over existing Moats to fill them round-robin while keeping selection
            Commander:beginDigMode()
            simulateDrag(10, 15, 13, 15)
            assert.equal(2, #Commander.selectedUnits)
            assert.equal("Filling moat", d1.state)
            assert.equal("Filling moat", d2.state)
            assert.equal(10, d1.currentTask.gx)
            assert.equal(11, d2.currentTask.gx)

            placeUnitAt(d1, 10, 14, true)
            d1:update(0.1)
            d1:update(2.6)
            assert.is_nil(DefenseController:getMoatAt(10, 15))
            assert.equal(0, _G.state.map:getWalkable(10, 15))

            placeUnitAt(d2, 11, 14, true)
            d2:update(0.1)
            d2:update(2.6)
            assert.is_nil(DefenseController:getMoatAt(11, 15))
            assert.equal(0, _G.state.map:getWalkable(11, 15))
        end)

        it("skips Keep radius, water, cliffs, and occupied structures on a dig line", function()
            _G.state.keepX, _G.state.keepY = 10, 10
            _G.state.map:setWater(20, 20)
            local cx, cy, lx, ly = _G.getLocalCoordinatesFromGlobal(22, 20)
            _G.state.map.heightmap[cx][cy][lx][ly] = 6
            StoneWall:new(24, 20)

            assert.is_false(Commander:canDigMoatTile(10, 10))
            assert.is_false(Commander:canDigMoatTile(17, 17))
            assert.is_true(Commander:canDigMoatTile(18, 18))
            assert.is_false(Commander:canDigMoatTile(20, 20))
            assert.is_false(Commander:canDigMoatTile(22, 20))
            assert.is_false(Commander:canDigMoatTile(24, 20))
            assert.is_true(Commander:canDigMoatTile(21, 20))
            assert.is_true(Commander:canDigMoatTile(23, 20))

            local plan = Commander:classifyDigLine(20, 20, 24, 20)
            assert.equal("dig_moat", plan.mode)
            assert.same({ { gx = 21, gy = 20 }, { gx = 23, gy = 20 } }, plan.tiles)
        end)

        it("cancels dig_moat mode on right-click without clearing selection", function()
            local digger = Digger:new(12, 12, Factions.PLAYER)
            Commander.selectedUnits = { digger }
            Commander:beginDigMode()
            _G.getTerrainTileOnMouse = function(mx, my)
                return mx, my
            end
            assert.is_true(Commander:mousepressed(15, 15, 2))
            assert.is_nil(Commander.commandMode)
            assert.is_false(Commander.digDragActive)
            assert.is_true(Commander:mousereleased(15, 15, 2))
            assert.equal(1, #Commander.selectedUnits)
            assert.equal("Idle", digger.state)
        end)
    end)

    describe("sapping whitelist & undermining mechanics", function()
        it("allows walls, stairs, and small/perimeter towers and rejects heavy towers and gatehouses", function()
            local digger = Digger:new(10, 10, Factions.ENEMY)

            local allowed = {
                StoneWall:new(15, 10),
                WalkableWoodenWall:new(18, 10),
                WoodenWall:new(21, 10),
                StoneStairs:new(24, 10),
                WoodenStairs:new(27, 10),
                WoodenTower:new(30, 10),
                WoodenPerimeterTower:new(34, 10),
                PerimeterTower:new(40, 10),
            }
            for _, s in ipairs(allowed) do
                local ok, err = digger:canUndermine(s)
                assert.is_true(ok, "Expected sappable: " .. s.class.name)
                assert.is_nil(err)
            end

            local disallowed = {
                DefenseTower:new(10, 20),
                WoodenDefenseTower:new(16, 20),
                SquareTower:new(22, 20),
                RoundTower:new(28, 20),
                StoneGate:new(35, 20),
                StoneGateBig:new(42, 20),
                WoodenGate:new(10, 32),
                WoodenGateBig:new(16, 32),
            }
            for _, s in ipairs(disallowed) do
                local ok, err = digger:canUndermine(s)
                assert.is_false(ok, "Expected unsappable: " .. s.class.name)
                assert.equal("unsappable_fortification", err)
            end

            -- Clicking an unsappable fortification in dig_moat mode warns and keeps selection
            Commander.selectedUnits = { digger }
            Commander:beginDigMode()
            simulateDrag(22, 20, 22, 20)
            assert.equal("Cannot undermine this fortification.", Commander.lastWarning)
            assert.equal(1, #Commander.selectedUnits)
            assert.equal("Idle", digger.state)
        end)

        it("undermines StoneWall and PerimeterTower after 6.0s and triggers defender fall damage and oil cascade", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local wallArcher = Archer:new(15, 15, Factions.PLAYER)
            placeUnitAt(wallArcher, 15, 15, true)
            local startArcherHP = wallArcher.health
            local pot = BoilingOilPot:new(15, 15)
            pot.faction = Factions.PLAYER

            local digger = Digger:new(14, 15, Factions.ENEMY)
            placeUnitAt(digger, 14, 15, true)
            local ok, err = digger:orderUndermine(wall)
            assert.is_true(ok)
            assert.is_nil(err)
            assert.equal("Undermining", digger.state)
            assert.is_true(digger.currentTask.isWorking)

            digger:update(3.0)
            assert.is_false(wall.toBeDeleted)
            assert.equal(400, wall.health)

            digger:update(3.1)
            assert.is_true(wall.toBeDeleted)
            assert.is_true(pot.toBeDeleted)
            assert.is_true(wallArcher.health < startArcherHP)
            assert.equal(0, wallArcher.elevationLayer)
            assert.equal("Idle", digger.state)

            -- PerimeterTower (500 HP, 4x4) collapses on 550 sap damage with deck fall damage
            local tower = PerimeterTower:new(25, 25)
            tower.faction = Factions.PLAYER
            local towerArcher = Archer:new(26, 26, Factions.PLAYER)
            placeUnitAt(towerArcher, 26, 26, true)
            local startTowerArcherHP = towerArcher.health

            local d2 = Digger:new(24, 26, Factions.ENEMY)
            placeUnitAt(d2, 24, 26, true)
            assert.is_true(d2:orderUndermine(tower))
            d2:update(6.1)
            assert.is_true(tower.toBeDeleted)
            assert.is_true(towerArcher.health < startTowerArcherHP)
            assert.equal(0, towerArcher.elevationLayer)
            assert.equal("Idle", d2.state)
        end)

        it("blocks sapping when an unfilled Moat sits between the Digger and wall until filled", function()
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            Moat:new(14, 15)

            local digger = Digger:new(12, 15, Factions.ENEMY)
            placeUnitAt(digger, 12, 15, true)
            local ok, err = digger:orderUndermine(wall)
            assert.is_false(ok)
            assert.equal("blocked_by_moat", err)

            Commander.selectedUnits = { digger }
            Commander:beginDigMode()
            simulateDrag(15, 15, 15, 15)
            assert.equal("Moat blocks undermining - fill it first.", Commander.lastWarning)

            -- Opposite dry side is still unblocked
            local innerDigger = Digger:new(17, 15, Factions.ENEMY)
            placeUnitAt(innerDigger, 17, 15, true)
            local okOpp, errOpp = innerDigger:orderUndermine(wall)
            assert.is_true(okOpp)
            assert.is_nil(errOpp)
            innerDigger:stop()

            -- Filling the blocking moat unlocks sapping for the outer digger
            assert.is_true(digger:orderFillMoat({ { gx = 14, gy = 15 } }))
            placeUnitAt(digger, 13, 15, true)
            digger:update(0.1)
            digger:update(2.6)
            assert.is_nil(DefenseController:getMoatAt(14, 15))
            assert.equal(0, _G.state.map:getWalkable(14, 15))

            local okAfter, errAfter = digger:orderUndermine(wall)
            assert.is_true(okAfter)
            assert.is_nil(errAfter)
            assert.equal("Undermining", digger.state)

            -- Completely moated wall blocks undermining from every side
            local ringWall = StoneWall:new(30, 30)
            Moat:new(29, 30)
            Moat:new(31, 30)
            Moat:new(30, 29)
            Moat:new(30, 31)
            local dRing = Digger:new(33, 30, Factions.ENEMY)
            local okRing, errRing = dRing:orderUndermine(ringWall)
            assert.is_false(okRing)
            assert.equal("blocked_by_moat", errRing)
        end)
    end)

    describe("context right-click & persistence", function()
        it("routes right-click on Moat to fill and sappable enemy wall to undermine", function()
            local digger = Digger:new(13, 15, Factions.PLAYER)
            placeUnitAt(digger, 13, 15, true)
            Commander.selectedUnits = { digger }

            Moat:new(14, 15)
            assert.is_true(simulateRightClick(14, 15))
            assert.equal("Filling moat", digger.state)
            assert.equal(14, digger.currentTask.gx)

            -- Enemy sappable wall triggers undermine rather than melee swing
            local enemyWall = StoneWall:new(18, 15)
            enemyWall.faction = Factions.ENEMY
            placeUnitAt(digger, 17, 15, true)
            assert.is_true(simulateRightClick(18, 15))
            assert.equal("Undermining", digger.state)
            assert.equal(enemyWall, digger.currentSapTarget)

            -- Blocked moat warns without falling back to melee attackTarget
            Moat:new(17, 20)
            local moatedEnemyWall = StoneWall:new(18, 20)
            moatedEnemyWall.faction = Factions.ENEMY
            placeUnitAt(digger, 15, 20, true)
            Commander.lastWarning = nil
            assert.is_true(simulateRightClick(18, 20))
            assert.equal("Moat blocks undermining - fill it first.", Commander.lastWarning)
            assert.is_nil(digger.target)

            -- Unsappable enemy SquareTower does not enter Undermining
            local enemyTower = SquareTower:new(25, 25)
            enemyTower.faction = Factions.ENEMY
            assert.is_true(simulateRightClick(25, 25))
            assert.not_equal("Undermining", digger.state)
        end)

        it("cancels queued tasks on stop/move/die and round-trips through bitser serialization", function()
            local d = Digger:new(10, 14, Factions.PLAYER)
            placeUnitAt(d, 10, 14, true)
            assert.is_true(d:orderDigMoat({ { gx = 10, gy = 15 }, { gx = 11, gy = 15 } }))
            d:update(1.0)
            assert.equal(1, #d.diggerQueue)
            assert.is_true(d.workTimer >= 1.0)

            d:stop()
            assert.equal(0, #d.diggerQueue)
            assert.is_nil(d.currentTask)
            assert.equal(0, d.workTimer)

            -- Round-trip mid-undermine
            local wall = StoneWall:new(15, 15)
            wall.faction = Factions.PLAYER
            local sapper = Digger:new(14, 15, Factions.ENEMY)
            placeUnitAt(sapper, 14, 15, true)
            assert.is_true(sapper:orderUndermine(wall))
            sapper:update(3.2)

            local data = bitser.loads(bitser.dumps(sapper:serialize()))
            local restored = Digger:allocate()
            restored:load(data)
            assert.equal("Undermining", restored.state)
            assert.is_true(restored.currentTask.isWorking)
            assert.is_true(math.abs(restored.workTimer - 3.2) < 0.001)
            assert.equal(wall, restored.currentSapTarget)

            restored:update(2.9)
            assert.is_true(wall.toBeDeleted)
            assert.equal("Idle", restored.state)

            -- Legacy save without Digger queue fields loads cleanly
            local legacy = Digger:allocate()
            legacy:load({
                className = "Digger",
                gx = 10, gy = 10, i = 10, o = 10, cx = 0, cy = 0, x = 0, y = 0,
                fx = 10500, fy = 10500,
                unitOffsetX = 30, unitOffsetY = 57,
                locationsCx = {}, locationsCy = {}, locationsI = {}, locationsO = {},
                nd = {}, faction = Factions.PLAYER, health = 60, state = "Idle",
            })
            assert.same({}, legacy.diggerQueue)
            assert.is_nil(legacy.currentTask)
            assert.equal(0, legacy.workTimer)
        end)
    end)
end)
