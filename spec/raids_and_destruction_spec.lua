local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local State = require("objects.State")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local WoodenWall = require("objects.Structures.WoodenWall")
local StoneWall = require("objects.Structures.StoneWall")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenGateEast = require("objects.Structures.WoodenGateEast")
local StoneGate = require("objects.Structures.StoneGate")
local StoneGateEast = require("objects.Structures.StoneGateEast")
local SaxonHall = require("objects.Structures.SaxonHall")
local WoodenTower = require("objects.Structures.WoodenTower")
local WoodenPerimeterTower = require("objects.Structures.WoodenPerimeterTower")
local WoodenDefenseTower = require("objects.Structures.WoodenDefenseTower")
local PerimeterTower = require("objects.Structures.PerimeterTower")
local DefenseTower = require("objects.Structures.DefenseTower")
local Campfire = require("objects.Structures.Campfire")
local Spearman = require("objects.Units.Spearman")
local Archer = require("objects.Units.Archer")
local Lord = require("objects.Units.Lord")
local ArrowController = require("objects.Controllers.ArrowController")
local bitser = require("libraries.bitser")

describe("raids, destructible structures, and defeat conditions", function()
    local savedMissionController
    local savedWaveController
    local savedDestructionController
    local savedFinder
    local savedPlaySfx
    local savedDt
    local lordDiedEvents
    local failedEvents
    local waveEvents
    local structureDamagedEvents
    local onLordDied
    local onMissionFailed
    local onWaveSpawned
    local onStructureDamaged

    before_each(function()
        savedMissionController = _G.MissionController
        savedWaveController = _G.WaveController
        savedDestructionController = _G.DestructionController
        savedFinder = _G.finder
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.BuildingManager:initialize()
        _G.MissionController = MissionController
        _G.WaveController = WaveController
        _G.MissionController:initialize()
        _G.WaveController:initialize()

        lordDiedEvents = {}
        failedEvents = {}
        waveEvents = {}
        structureDamagedEvents = {}

        onLordDied = function(lord, killer)
            lordDiedEvents[#lordDiedEvents + 1] = { lord = lord, killer = killer }
        end
        onMissionFailed = function(reason, lord, killer)
            failedEvents[#failedEvents + 1] = { reason = reason, lord = lord, killer = killer }
        end
        onWaveSpawned = function(wave, units, msg)
            waveEvents[#waveEvents + 1] = { wave = wave, units = units, msg = msg }
        end
        onStructureDamaged = function(target, damage, attacker, health, maxHealth)
            structureDamagedEvents[#structureDamagedEvents + 1] = {
                target = target,
                damage = damage,
                attacker = attacker,
                health = health,
                maxHealth = maxHealth,
            }
        end

        _G.bus.on(Events.OnLordDied, onLordDied)
        _G.bus.on(Events.OnMissionFailed, onMissionFailed)
        _G.bus.on(Events.OnWaveSpawned, onWaveSpawned)
        _G.bus.on(Events.OnStructureDamaged, onStructureDamaged)
    end)

    after_each(function()
        _G.bus.off(Events.OnLordDied, onLordDied)
        _G.bus.off(Events.OnMissionFailed, onMissionFailed)
        _G.bus.off(Events.OnWaveSpawned, onWaveSpawned)
        _G.bus.off(Events.OnStructureDamaged, onStructureDamaged)

        _G.MissionController = savedMissionController
        _G.WaveController = savedWaveController
        _G.DestructionController = savedDestructionController
        _G.finder = savedFinder
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Structure:takeDamage", function()
        it("delegates alias damage to parent, reduces HP, and destroys with noRefund = true", function()
            local destroyCalls = {}
            _G.DestructionController = {
                destroyAtLocation = function(_, gx, gy, force, targetAlias, noRefund)
                    destroyCalls[#destroyCalls + 1] = {
                        gx = gx,
                        gy = gy,
                        force = force,
                        targetAlias = targetAlias,
                        noRefund = noRefund,
                    }
                    return true
                end,
            }

            _G.state.gold = 500
            _G.state.resources.wood = 20

            local wall = WoodenWall:new(10, 10)
            local alias = {
                parent = wall,
                gx = 10,
                gy = 10,
                class = wall.class,
                health = wall.health,
                takeDamage = wall.takeDamage,
            }

            local initialHp = wall.health
            local dealt = alias:takeDamage(30, nil)
            assert.are.equal(30, dealt)
            assert.are.equal(initialHp - 30, wall.health)
            assert.are.equal(1, #structureDamagedEvents)
            assert.are.equal(wall, structureDamagedEvents[1].target)
            assert.are.equal(0, #destroyCalls)

            alias:takeDamage(initialHp, nil)
            assert.are.equal(0, wall.health)
            assert.are.equal(1, #destroyCalls)
            assert.are.equal(wall.gx, destroyCalls[1].gx)
            assert.are.equal(wall.gy, destroyCalls[1].gy)
            assert.is_true(destroyCalls[1].noRefund)
            assert.are.equal(500, _G.state.gold)
            assert.are.equal(20, _G.state.resources.wood)
        end)

        it("ignores damage on non-destructible structures like SaxonHall", function()
            local keep = SaxonHall:new(15, 15)
            local initialHp = keep.health
            assert.are.equal(0, keep:takeDamage(50, nil))
            assert.are.equal(initialHp, keep.health)
            assert.are.equal(0, #structureDamagedEvents)
        end)

        it("transitions damageState from intact -> damaged -> burning -> destroyed and defaults legacy loads", function()
            local wall = WoodenWall:new(18, 18)
            wall.health = 100
            wall.maxHealth = 100
            assert.are.equal("intact", wall:getDamageState())
            assert.is_false(wall.isBurning)

            wall:takeDamage(30, nil)
            assert.are.equal("damaged", wall.damageState)
            assert.is_false(wall.isBurning)

            wall:takeDamage(30, nil)
            assert.are.equal("burning", wall.damageState)
            assert.is_true(wall.isBurning)

            -- Legacy save without damageState/isBurning derives state from health/maxHealth
            local legacy = wall:serialize()
            legacy.damageState = nil
            legacy.isBurning = nil
            local restored = WoodenWall:allocate()
            restored:load(legacy)
            assert.are.equal("burning", restored.damageState)
            assert.is_true(restored.isBurning)
            assert.is_true(_G.Commander.damagedStructures[restored] == true)
            _G.Commander.damagedStructures[restored] = nil
        end)

        it("spawns rubble, chip, and smoke VFX on destruction without refunding or blocking tiles", function()
            _G.DestructionController:initialize()
            _G.state.gold = 250
            _G.state.resources.wood = 10

            local wall = WoodenWall:new(22, 22)
            _G.DestructionController:destroyAtLocation(wall.gx, wall.gy, false, false, true)
            assert.are.equal(250, _G.state.gold)
            assert.are.equal(10, _G.state.resources.wood)
            assert.are.equal(0, #_G.allObjectsAtGlobal(22, 22))
            assert.is_true(#_G.DestructionController.vfxOverlays >= 3)

            local kinds = {}
            for _, v in ipairs(_G.DestructionController.vfxOverlays) do
                kinds[v.kind] = true
            end
            assert.is_true(kinds.rubble == true)
            assert.is_true(kinds.chips == true)
            assert.is_true(kinds.smoke == true)

            -- VFX overlays age and expire cleanly
            _G.DestructionController:updateVfx(60)
            assert.are.equal(0, #_G.DestructionController.vfxOverlays)
        end)

        it("maps all 5 destroyed tower quads and loads all damage/fire assets cleanly", function()
            local dc = _G.DestructionController
            dc:initialize()
            assert.are.equal(2, #dc.class.FIRE_LOOP_ASSETS)
            for name, frames in pairs(dc.class.DAMAGE_QUAD_FAMILIES) do
                assert.is_true(#frames > 0, "empty damage quad family: " .. name)
                for i, q in ipairs(frames) do
                    assert.is_not_nil(q, "nil quad in " .. name .. "[" .. i .. "]")
                end
            end
            local cases = {
                { cls = WoodenDefenseTower, expected = "large_wooden_tower_destroyed" },
                { cls = WoodenPerimeterTower, expected = "medium_wooden_tower_destroyed" },
                { cls = WoodenTower, expected = "wood_tower_destroyed" },
                { cls = PerimeterTower, expected = "stone_lookout_tower_destroyed" },
                { cls = DefenseTower, expected = "wood_and_stone_lookout_destroyed" },
            }
            for _, c in ipairs(cases) do
                local key, quad, isTower = dc:selectRubbleVisual({ class = c.cls })
                assert.are.equal(c.expected, key)
                assert.is_not_nil(quad)
                assert.is_true(isTower)
            end
        end)
    end)

    describe("Lord death and defeat condition", function()
        it("emits OnLordDied and triggers MissionController defeat state at 0 HP", function()
            local lord = Lord:new(12, 12, Factions.PLAYER)
            local enemy = Spearman:new(13, 12, Factions.ENEMY)
            _G.WaveController:setWaves({
                {
                    triggerTime = 100,
                    spawnEdge = "north",
                    units = { { type = "Spearman", count = 1 } },
                },
            })

            lord:takeDamage(999, enemy)

            assert.are.equal(0, lord.health)
            assert.is_true(lord.isDead)
            assert.are.equal(1, #lordDiedEvents)
            assert.are.equal(lord, lordDiedEvents[1].lord)
            assert.are.equal(1, #failedEvents)
            assert.are.equal("lord_died", failedEvents[1].reason)
            assert.is_true(_G.MissionController.youLose)
            assert.are.equal("DEFEATED! Your Lord has fallen.", _G.MissionController.goalsList)
            assert.is_true(_G.WaveController.stopped)
        end)

        it("removes the Lord from _G.state.combatants after finishDeath()", function()
            local lord = Lord:new(12, 12, Factions.PLAYER)
            local foundBefore = false
            for _, unit in ipairs(_G.state.combatants) do
                if unit == lord then
                    foundBefore = true
                end
            end
            assert.is_true(foundBefore)

            lord:takeDamage(999, nil)
            lord:finishDeath()

            for _, unit in ipairs(_G.state.combatants) do
                assert.are_not.equal(lord, unit)
            end
        end)
    end)

    describe("WaveController spawning and activeRaiders cleanup", function()
        it("triggers waves at triggerTime, spawns exact enemy counts, and cleans up dead raiders", function()
            _G.WaveController:setWaves({
                {
                    triggerTime = 30,
                    spawnEdge = { gx = 10, gy = 10 },
                    units = {
                        { type = "Spearman", count = 3 },
                        { type = "Archer", count = 2 },
                    },
                    message = "Test raid incoming!",
                },
            })

            _G.state.gameTime = 29
            _G.WaveController:update(0.5)
            assert.are.equal(0, #_G.WaveController.activeRaiders)
            assert.are.equal(0, #waveEvents)

            _G.state.gameTime = 30
            _G.WaveController:update(0.5)
            assert.are.equal(5, #_G.WaveController.activeRaiders)
            assert.are.equal(1, #waveEvents)
            assert.are.equal("Test raid incoming!", waveEvents[1].msg)

            local counts = { Spearman = 0, Archer = 0 }
            for _, raider in ipairs(_G.WaveController.activeRaiders) do
                assert.are.equal(Factions.ENEMY, raider.faction)
                counts[raider.class.name] = (counts[raider.class.name] or 0) + 1
            end
            assert.are.equal(3, counts.Spearman)
            assert.are.equal(2, counts.Archer)

            -- Kill raiders one by one and confirm cleanup
            local first = _G.WaveController.activeRaiders[1]
            first:takeDamage(999)
            assert.are.equal(4, _G.WaveController:getActiveRaiderCount())

            while #_G.WaveController.activeRaiders > 0 do
                _G.WaveController.activeRaiders[1]:takeDamage(999)
            end
            assert.are.equal(0, _G.WaveController:getActiveRaiderCount())
            assert.is_true(_G.WaveController:allWavesCleared())
        end)
    end)

    describe("blocked-path fallback AI", function()
        it("targets the nearest blocking gate or wall when no path exists to Keep", function()
            local keep = SaxonHall:new(20, 20)
            _G.BuildingManager:add(keep)
            _G.state.keepX = keep.gx
            _G.state.keepY = keep.gy

            local nearWall = WoodenWall:new(15, 20)
            local farWall = StoneWall:new(18, 20)
            _G.BuildingManager:add(nearWall)
            _G.BuildingManager:add(farWall)

            local raider = Spearman:new(10, 20, Factions.ENEMY)
            raider.pathState = "No path"
            _G.WaveController.activeRaiders = { raider }

            _G.WaveController:updateRaiderAI()
            assert.are.equal(nearWall, raider.target)
            assert.are.equal("Attacking", raider.state)
        end)

        it("targets a blocking WoodenGate when path to Keep is blocked", function()
            local keep = SaxonHall:new(20, 20)
            _G.BuildingManager:add(keep)
            _G.state.keepX = keep.gx
            _G.state.keepY = keep.gy

            local gate = WoodenGate:new(13, 18, "east")
            gate:toggleGate()

            local raider = Spearman:new(8, 20, Factions.ENEMY)
            raider.pathState = "No path"
            _G.WaveController.activeRaiders = { raider }

            _G.WaveController:updateRaiderAI()
            assert.are.equal(gate, raider.target)
            assert.are.equal("Attacking", raider.state)
        end)

        it("treats auto gates as blocking targets and skips locked_open gates in line-walk and fallback", function()
            local keep = SaxonHall:new(30, 20)
            _G.BuildingManager:add(keep)
            _G.state.keepX = keep.gx
            _G.state.keepY = keep.gy

            local woodenGate = WoodenGateEast:new(12, 18, "east")
            local stoneGate = StoneGateEast:new(18, 18, "east")
            assert.is_true(woodenGate.isOpen)
            assert.is_true(stoneGate.isOpen)
            assert.are.equal("auto", woodenGate:getGateMode())
            assert.are.equal("auto", stoneGate:getGateMode())
            _G.BuildingManager:add(woodenGate)
            _G.BuildingManager:add(stoneGate)

            local raider = Spearman:new(8, 20, Factions.ENEMY)
            -- Smart "auto" gates remain valid blocking breach targets even while open for friendlies
            assert.are.equal(woodenGate, _G.WaveController:findBlockingStructure(raider, keep))

            woodenGate:setGateMode("locked_open")
            stoneGate:setGateMode("locked_open")
            assert.is_nil(_G.WaveController:findBlockingStructure(raider, keep))

            local wall = WoodenWall:new(25, 20)
            _G.BuildingManager:add(wall)
            assert.are.equal(wall, _G.WaveController:findBlockingStructure(raider, keep))

            -- Also verify BuildingManager fallback skips locked_open gates when line-walk misses them
            local savedLookup = _G.allObjectsFromSubclassAtGlobal
            _G.allObjectsFromSubclassAtGlobal = function() return {} end
            local ok, result = pcall(function()
                return _G.WaveController:findBlockingStructure(raider, keep)
            end)
            _G.allObjectsFromSubclassAtGlobal = savedLookup
            assert.is_true(ok)
            assert.are.equal(wall, result)
        end)

        it("sets attackMoveDestination when ordering a raider toward the Keep", function()
            local keep = SaxonHall:new(20, 20)
            _G.BuildingManager:add(keep)
            _G.state.keepX = keep.gx
            _G.state.keepY = keep.gy

            local raider = Spearman:new(10, 20, Factions.ENEMY)
            raider.findAdjacentWalkableTile = function() return 19, 20 end
            raider.requestPath = function() return true end

            local ordered = _G.WaveController:orderRaiderToTarget(raider, keep, keep)
            assert.is_true(ordered)
            assert.are.equal("Attack moving", raider.state)
            assert.is_not_nil(raider.attackMoveDestination)
            assert.are.equal(19, raider.attackMoveDestination.gx)
            assert.are.equal(20, raider.attackMoveDestination.gy)
        end)
    end)

    describe("ranged attacks on multi-tile structures", function()
        it("clamps Archer ranged shots and damage tile check to the nearest StoneGate footprint tile", function()
            local gate = StoneGate:new(10, 10, "east")
            assert.are.equal(5, gate.class.WIDTH)
            assert.are.equal(5, gate.class.LENGTH)
            -- SE corner of 5x5 gate at (10,10) is (14,14). Place Archer just within attackRange of (14,14)
            -- but out of range of the NW origin (10,10).
            local archer = Archer:new(24, 24, Factions.ENEMY)
            archer.attackRange = 16
            local distToNearest = archer:distanceTo(gate)
            assert.is_true(distToNearest <= archer.attackRange)

            local savedArrowController = _G.ArrowController
            local capturedShot = nil
            local capturedModTile = nil
            local capturedCallback = nil
            _G.ArrowController = {
                shootArrow = function(_, unit, tx, ty, cb)
                    capturedShot = { unit = unit, tx = tx, ty = ty }
                    capturedCallback = cb
                    return { flying = true }
                end,
                modifyDamageForTile = function(_, damage, tx, ty)
                    capturedModTile = { damage = damage, tx = tx, ty = ty }
                    return damage
                end,
            }

            local ok, fired = pcall(function()
                local didFire = archer:performRangedAttack(gate)
                if capturedCallback then
                    capturedCallback()
                end
                return didFire
            end)
            _G.ArrowController = savedArrowController
            assert.is_true(ok, fired)
            assert.is_true(fired)
            assert.is_not_nil(capturedShot)
            assert.are.equal(14, capturedShot.tx)
            assert.are.equal(14, capturedShot.ty)
            assert.is_not_nil(capturedCallback)
            assert.is_not_nil(capturedModTile)
            assert.are.equal(14, capturedModTile.tx)
            assert.are.equal(14, capturedModTile.ty)
        end)

        it("actually spawns a flying Arrow via real ArrowController from within range of SE corner", function()
            local savedArrowController = _G.ArrowController
            _G.ArrowController = ArrowController
            local gate = StoneGate:new(10, 10, "east")
            local archer = Archer:new(25, 25, Factions.ENEMY)
            archer.attackRange = 16
            _G.state.projectiles = {}

            local ok, fired = pcall(function()
                return archer:performRangedAttack(gate)
            end)
            _G.ArrowController = savedArrowController
            assert.is_true(ok)
            assert.is_true(fired)
            assert.are.equal(1, #_G.state.projectiles)
            assert.is_true(_G.state.projectiles[1].flying)
        end)
    end)

    describe("MissionController victory without missionNr", function()
        it("sets youWin = true when clearing mission_raid_test waves with _G.state.missionNr == nil", function()
            local savedDump = bitser.dumpLoveFile
            local savedGetInfo = love.filesystem.getInfo
            bitser.dumpLoveFile = function() end
            love.filesystem.getInfo = function() return nil end

            local ok, err = pcall(function()
                _G.state.missionNr = nil
                _G.MissionController:setMissionState("mission_raid_test")
                assert.is_true(_G.MissionController.winOnAllWavesCleared)
                assert.is_false(_G.MissionController.youWin)

                -- Clear all waves immediately
                _G.WaveController.waves = {}
                _G.WaveController.activeRaiders = {}
                _G.WaveController.spawnedWavesCount = _G.WaveController.totalWaves

                _G.WaveController:update(0.016)
                assert.is_true(_G.MissionController.youWin)
            end)

            bitser.dumpLoveFile = savedDump
            love.filesystem.getInfo = savedGetInfo
            assert.is_true(ok, err)
        end)
    end)

    describe("Commander damaged structure healthbars", function()
        it("draws a healthbar for a damaged structure even with no selected units", function()
            local savedDraw = love.graphics.draw
            local drawCount = 0
            love.graphics.draw = function()
                drawCount = drawCount + 1
            end

            local ok, err = pcall(function()
                _G.Commander.selectedUnits = {}
                local wall = WoodenWall:new(12, 12)
                wall:takeDamage(30, nil)
                _G.Commander:draw()
                assert.are.equal(1, drawCount)

                -- Prune once destroyed
                wall.toBeDeleted = true
                drawCount = 0
                _G.Commander:draw()
                assert.are.equal(0, drawCount)
            end)

            love.graphics.draw = savedDraw
            assert.is_true(ok, err)
        end)
    end)

    describe("WaveController serialization", function()
        it("preserves remaining waves, counters, timers, and stopped state across serialize/deserialize", function()
            _G.WaveController:setWaves({
                {
                    triggerTime = 10,
                    spawnEdge = "north",
                    units = { { type = "Spearman", count = 2 } },
                    message = "Wave 1",
                },
                {
                    triggerTime = 45,
                    spawnEdge = "west",
                    units = { { type = "Archer", count = 3 } },
                    message = "Wave 2",
                },
            })

            _G.state.gameTime = 10
            _G.WaveController:update(0.4)
            assert.are.equal(1, #_G.WaveController.waves)
            assert.are.equal(1, _G.WaveController.spawnedWavesCount)

            local raw = _G.WaveController:serialize()
            local roundTripped = bitser.loads(bitser.dumps(raw))

            local restored = WaveController.class:new()
            restored:deserialize(roundTripped)

            assert.are.equal(2, restored.totalWaves)
            assert.are.equal(1, restored.spawnedWavesCount)
            assert.are.equal(1, #restored.waves)
            assert.are.equal(45, restored.waves[1].triggerTime)
            assert.are.equal("west", restored.waves[1].spawnEdge)
            assert.are.equal("Archer", restored.waves[1].units[1].type)
            assert.are.equal(3, restored.waves[1].units[1].count)
            assert.are.equal("Wave 2", restored.waves[1].message)
            assert.are.equal("Wave 1", restored.lastMessage)
            assert.is_false(restored.stopped)
            assert.is_true(math.abs(restored.aiTimer - 0.4) < 0.001)
        end)

        it("restores live activeRaiders across full State serialize/deserialize round-trip", function()
            local savedBuildStart = _G.BuildController.start
            local savedCampfire = _G.campfire
            local savedSpawnX, savedSpawnY = _G.spawnPointX, _G.spawnPointY
            _G.BuildController.start = false
            _G.spawnPointX, _G.spawnPointY = 15, 15
            _G.campfire = Campfire:new(15, 15)

            _G.WaveController:setWaves({
                {
                    triggerTime = 10,
                    spawnEdge = { gx = 10, gy = 10 },
                    units = {
                        { type = "Spearman", count = 2 },
                    },
                    message = "Mid-raid wave",
                },
            })
            _G.state.gameTime = 10
            _G.WaveController:update(0.1)
            assert.are.equal(2, _G.WaveController:getActiveRaiderCount())
            assert.is_false(_G.WaveController:allWavesCleared())

            local ok, err = pcall(function()
                local data = _G.state:serialize()
                local roundTripped = bitser.loads(bitser.dumps(data))

                _G.state:destroy()
                _G.state = State:new()
                _G.state.newGame = false
                _G.state.Terrain:genTerrain(0, 0)
                _G.channel.mapUpdate:push("final")
                _G.channel2.mapUpdate:push("final")
                _G.WaveController = WaveController
                _G.WaveController:initialize()

                _G.state:deserialize(roundTripped)

                assert.are.equal(2, _G.WaveController:getActiveRaiderCount())
                assert.is_false(_G.WaveController:allWavesCleared())

                while #_G.WaveController.activeRaiders > 0 do
                    _G.WaveController.activeRaiders[1]:takeDamage(999)
                end
                assert.are.equal(0, _G.WaveController:getActiveRaiderCount())
                assert.is_true(_G.WaveController:allWavesCleared())
            end)

            _G.BuildController.start = savedBuildStart
            _G.campfire = savedCampfire
            _G.spawnPointX, _G.spawnPointY = savedSpawnX, savedSpawnY
            assert.is_true(ok, err)
        end)
    end)
end)
