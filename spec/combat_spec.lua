local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local State = require("objects.State")
local Archer = require("objects.Units.Archer")
local Swordsman = require("objects.Units.Swordsman")
local Spearman = require("objects.Units.Spearman")
local Crossbowman = require("objects.Units.Crossbowman")
local Engineer = require("objects.Units.Engineer")
local Ladderman = require("objects.Units.Ladderman")
local Digger = require("objects.Units.Digger")
local Soldier = require("objects.Units.Soldier")
local Lord = require("objects.Units.Lord")
local bitser = require("libraries.bitser")

describe("combat system", function()
    local savedSoldiers
    local savedRecruitLocation
    local savedArrowController
    local savedDt
    local savedPlaySfx
    local killedEvents
    local onUnitKilled

    before_each(function()
        savedSoldiers = _G.soldiers
        savedRecruitLocation = _G.selectedRecruitLocation
        savedArrowController = _G.ArrowController
        savedDt = _G.dt
        savedPlaySfx = _G.playSfx

        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.soldiers = 0
        _G.selectedRecruitLocation = nil
        _G.selectedUnit = nil
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.Commander:initialize()

        killedEvents = {}
        onUnitKilled = function(victim, killer)
            killedEvents[#killedEvents + 1] = { victim = victim, killer = killer }
        end
        _G.bus.on(Events.OnUnitKilled, onUnitKilled)
    end)

    after_each(function()
        if onUnitKilled then
            _G.bus.off(Events.OnUnitKilled, onUnitKilled)
            onUnitKilled = nil
        end
        _G.soldiers = savedSoldiers
        _G.selectedRecruitLocation = savedRecruitLocation
        _G.ArrowController = savedArrowController
        _G.dt = savedDt
        _G.playSfx = savedPlaySfx
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Factions and UnitStats", function()
        it("evaluates hostility between living units accurately", function()
            local player = { faction = Factions.PLAYER, health = 50, toBeDeleted = false }
            local enemy = { faction = Factions.ENEMY, health = 50, toBeDeleted = false }
            local ally = { faction = Factions.PLAYER, health = 50, toBeDeleted = false }
            local neutral = { faction = Factions.NEUTRAL, health = 50, toBeDeleted = false }
            local deadEnemy = { faction = Factions.ENEMY, health = 0, toBeDeleted = false }
            local deletedEnemy = { faction = Factions.ENEMY, health = 50, toBeDeleted = true }
            local dyingEnemy = { faction = Factions.ENEMY, health = 10, state = "Dying", toBeDeleted = false }

            assert.is_true(Factions.isHostile(player, enemy))
            assert.is_true(Factions.isHostile(enemy, player))
            assert.is_false(Factions.isHostile(player, ally))
            assert.is_false(Factions.isHostile(player, neutral))
            assert.is_false(Factions.isHostile(enemy, neutral))
            assert.is_false(Factions.isHostile(player, deadEnemy))
            assert.is_false(Factions.isHostile(player, deletedEnemy))
            assert.is_false(Factions.isHostile(player, dyingEnemy))
        end)

        it("loads centralized stats and allows spawning without barracks", function()
            local archer = Archer:new(10, 10, Factions.ENEMY)
            assert.are.equal(Factions.ENEMY, archer.faction)
            assert.are.equal(UnitStats.Archer.maxHealth, archer.maxHealth)
            assert.are.equal(UnitStats.Archer.maxHealth, archer.health)
            assert.are.equal("defensive", archer.stance)
            assert.are.equal("Idle", archer.state)
            assert.is_true(archer.isRanged)

            local swordsman = Swordsman:new(12, 10, Factions.PLAYER)
            assert.are.equal(Factions.PLAYER, swordsman.faction)
            assert.are.equal(UnitStats.Swordsman.maxHealth, swordsman.maxHealth)
            assert.is_false(swordsman.isRanged)

            local engineer = Engineer:new(14, 10, Factions.ENEMY)
            local ladderman = Ladderman:new(15, 10, Factions.ENEMY)
            local digger = Digger:new(16, 10, Factions.ENEMY)
            assert.are.equal("Idle", engineer.state)
            assert.are.equal("Idle", ladderman.state)
            assert.are.equal("Idle", digger.state)
            assert.are.equal(UnitStats.Digger.maxHealth, digger.maxHealth)

            local lord = Lord:new(18, 10, Factions.PLAYER)
            assert.are.equal(UnitStats.Lord.maxHealth, lord.maxHealth)
            assert.are.equal(Factions.PLAYER, lord.faction)
        end)
    end)

    describe("damage and death cleanup", function()
        it("applies armor mitigation with minimum 1 damage", function()
            local swordsman = Swordsman:new(10, 10, Factions.PLAYER)
            local initialHp = swordsman.health

            local dealtNormal = swordsman:takeDamage(20)
            assert.are.equal(20 - UnitStats.Swordsman.armor, dealtNormal)
            assert.are.equal(initialHp - dealtNormal, swordsman.health)

            local dealtMin = swordsman:takeDamage(1)
            assert.are.equal(1, dealtMin)
            assert.are.equal(initialHp - dealtNormal - 1, swordsman.health)
        end)

        it("handles lethal damage, prevents double death, and updates player counters only", function()
            _G.soldiers = 2
            _G.state.population = 5

            local playerUnit = Spearman:new(10, 10, Factions.PLAYER)
            local enemyUnit = Spearman:new(12, 10, Factions.ENEMY)
            _G.Commander.selectedUnits = { playerUnit }
            _G.Commander.selectedUnitsByType = { Spearman = { playerUnit } }

            playerUnit:takeDamage(999, enemyUnit)
            assert.are.equal(0, playerUnit.health)
            assert.are.equal("Dying", playerUnit.state)
            assert.is_true(playerUnit.isDead)
            assert.is_nil(playerUnit.target)
            assert.are.equal(1, _G.soldiers)
            assert.are.equal(0, #_G.Commander.selectedUnits)
            assert.is_nil(_G.Commander.selectedUnitsByType.Spearman)

            -- Attempting to kill again is a no-op
            local killCountAfterFirst = #killedEvents
            assert.are.equal(0, playerUnit:takeDamage(999, enemyUnit))
            assert.is_false(playerUnit:die(enemyUnit))
            assert.are.equal(1, _G.soldiers)
            assert.are.equal(killCountAfterFirst, #killedEvents)

            playerUnit:finishDeath()
            assert.is_true(playerUnit.toBeDeleted)
            assert.are.equal(4, _G.state.population)

            -- Enemy death must not decrement _G.soldiers or _G.state.population
            enemyUnit:takeDamage(999, playerUnit)
            assert.are.equal("Dying", enemyUnit.state)
            assert.are.equal(1, _G.soldiers)
            enemyUnit:finishDeath()
            assert.is_true(enemyUnit.toBeDeleted)
            assert.are.equal(4, _G.state.population)
        end)

        it("guards ranged arrow callbacks if the target died in flight", function()
            local savedCallback
            _G.ArrowController = {
                shootArrow = function(_, _, _, _, onHit)
                    savedCallback = onHit
                end,
            }
            local archer = Archer:new(10, 10, Factions.PLAYER)
            local enemy = Spearman:new(16, 10, Factions.ENEMY)
            archer:performRangedAttack(enemy)
            assert.is_function(savedCallback)

            enemy:takeDamage(999, archer)
            enemy:finishDeath()
            local killEventsBefore = #killedEvents
            assert.has_no.errors(function()
                savedCallback()
            end)
            assert.are.equal(killEventsBefore, #killedEvents)
        end)
    end)

    describe("stances and target acquisition", function()
        it("stand_ground does not chase out-of-range hostiles but still engages inside attackRange", function()
            local melee = Swordsman:new(10, 10, Factions.PLAYER)
            melee:setStance("stand_ground")
            local farEnemy = Swordsman:new(14, 10, Factions.ENEMY)
            assert.is_nil(melee:scanForTargets())

            local archer = Archer:new(10, 12, Factions.PLAYER)
            archer:setStance("stand_ground")
            assert.are.equal(farEnemy, archer:scanForTargets())

            local adjacentEnemy = Swordsman:new(11, 10, Factions.ENEMY)
            assert.are.equal(adjacentEnemy, melee:scanForTargets())
        end)

        it("defensive engages within aggroRange and aggressive uses larger radius", function()
            local melee = Swordsman:new(10, 10, Factions.PLAYER)
            local midEnemy = Swordsman:new(21, 10, Factions.ENEMY) -- distance 11 (> 7 defensive, <= 15 aggressive)

            melee:setStance("defensive")
            assert.is_nil(melee:scanForTargets())

            melee:setStance("aggressive")
            assert.are.equal(midEnemy, melee:scanForTargets())

            -- Moving enemy inside defensive range allows acquisition
            midEnemy.gx = 15
            midEnemy.fx = 15500
            melee:setStance("defensive")
            assert.are.equal(midEnemy, melee:scanForTargets())
        end)
    end)

    describe("Commander controls", function()
        it("selects only PLAYER faction soldiers", function()
            local playerUnit = Archer:new(10, 10, Factions.PLAYER)
            Archer:new(10, 10, Factions.ENEMY)

            _G.Commander:selectUnitsInArea(9, 9, 11, 11)
            assert.are.equal(1, #_G.Commander.selectedUnits)
            assert.are.equal(playerUnit, _G.Commander.selectedUnits[1])
        end)

        it("applies setStance, stopSelected, attackMove, patrol, and disbandSelected", function()
            _G.soldiers = 2
            _G.state.population = 2
            local u1 = Archer:new(10, 10, Factions.PLAYER)
            local u2 = Crossbowman:new(11, 10, Factions.PLAYER)
            local enemy = Spearman:new(15, 10, Factions.ENEMY)

            _G.Commander.selectedUnits = { u1, u2 }
            _G.Commander.selectedUnitsByType = { Archer = { u1 }, Crossbowman = { u2 } }

            _G.Commander:setStance("aggressive")
            assert.are.equal("aggressive", u1.stance)
            assert.are.equal("aggressive", u2.stance)

            u1:attackTarget(enemy)
            assert.are.equal("Attacking", u1.state)
            assert.are.equal(enemy, u1.target)

            _G.Commander:stopSelected()
            assert.are.equal("Idle", u1.state)
            assert.is_nil(u1.target)
            assert.are.equal("Idle", u2.state)

            _G.Commander:beginAttackMoveMode()
            assert.are.equal("attack_move", _G.Commander.commandMode)
            _G.Commander:issueAttackMove(20, 20)
            assert.is_nil(_G.Commander.commandMode)
            assert.are.equal("Attack moving", u1.state)

            _G.Commander:beginPatrolMode()
            assert.are.equal("patrol", _G.Commander.commandMode)
            _G.Commander:issuePatrol(18, 12)
            assert.is_nil(_G.Commander.commandMode)
            assert.are.equal("Patrolling", u1.state)

            _G.Commander:disbandSelected()
            assert.are.equal(0, #_G.Commander.selectedUnits)
            assert.is_true(u1.toBeDeleted)
            assert.is_true(u2.toBeDeleted)
            assert.are.equal(0, _G.soldiers)
            assert.are.equal(0, _G.state.population)
        end)
    end)

    describe("serialization", function()
        it("round-trips faction, health, maxHealth, armor, stance, and home coordinates", function()
            local original = Swordsman:new(10, 12, Factions.ENEMY)
            original:setStance("aggressive")
            original:takeDamage(25)
            original.homeGX = 7
            original.homeGY = 8
            original.target = { gx = 1, gy = 1, health = 50, faction = Factions.PLAYER }

            local raw = original:serialize()
            local roundTripped = bitser.loads(bitser.dumps(raw))
            local restored = Soldier.deserialize(Soldier, roundTripped)

            assert.are.equal(Factions.ENEMY, restored.faction)
            assert.are.equal(original.maxHealth, restored.maxHealth)
            assert.are.equal(original.health, restored.health)
            assert.are.equal(original.armor, restored.armor)
            assert.are.equal("aggressive", restored.stance)
            assert.are.equal(7, restored.homeGX)
            assert.are.equal(8, restored.homeGY)
            assert.is_nil(restored.target)
        end)

        it("finishes death on load when saved mid-death for Soldier and Lord", function()
            _G.state.population = 2
            local soldier = Swordsman:new(10, 10, Factions.PLAYER)
            soldier:die()
            local soldierData = bitser.loads(bitser.dumps(soldier:serialize()))
            local restoredSoldier = Soldier.deserialize(Soldier, soldierData)
            assert.is_true(restoredSoldier.toBeDeleted)
            assert.are.equal(1, _G.state.population)

            local lord = Lord:new(12, 12, Factions.ENEMY)
            lord:die()
            local lordData = bitser.loads(bitser.dumps(lord:serialize()))
            local restoredLord = Lord:allocate()
            restoredLord:load(lordData)
            assert.is_true(restoredLord.toBeDeleted)
        end)

        it("resets transient movement states to Idle on load", function()
            for _, stateName in ipairs({ "Patrolling", "Attack moving", "Returning home" }) do
                local unit = Swordsman:new(10, 10, Factions.PLAYER)
                unit.state = stateName
                unit.pathState = "Found"
                local data = bitser.loads(bitser.dumps(unit:serialize()))
                local restored = Soldier.deserialize(Soldier, data)
                assert.are.equal("Idle", restored.state)
                assert.are.equal("none", restored.pathState)
            end
        end)
    end)

    describe("bug fixes and polish", function()
        it("allows Engineer, Ladderman, and Digger to attack from diagonal distance", function()
            local diagDist = math.sqrt(2)
            assert.is_true(UnitStats.Engineer.attackRange > diagDist)
            assert.is_true(UnitStats.Ladderman.attackRange > diagDist)
            assert.is_true(UnitStats.Digger.attackRange > diagDist)

            local engineer = Engineer:new(10, 10, Factions.PLAYER)
            local enemy = Swordsman:new(11, 11, Factions.ENEMY)
            local hpBefore = enemy.health
            engineer:attackTarget(enemy)
            engineer:updateAttacking(0.016)
            assert.is_true(enemy.health < hpBefore)
        end)

        it("claims guild spot and increments _G.soldiers only once per guild unit", function()
            local claims = 0
            _G.selectedRecruitLocation = {
                class = { name = "EngineersGuild" },
                getNextFreeSpot = function()
                    claims = claims + 1
                    _G.soldiers = _G.soldiers + 1
                    return 15, 15, 1
                end,
            }
            for _, cls in ipairs({ Engineer, Ladderman, Digger }) do
                local beforeClaims = claims
                local beforeSoldiers = _G.soldiers
                local unit = cls:new(10, 10, Factions.PLAYER)
                assert.are.equal("Going to guild", unit.state)
                unit:update(0.016)
                assert.are.equal(beforeClaims + 1, claims)
                assert.are.equal(beforeSoldiers + 1, _G.soldiers)
            end
        end)

        it("avoids re-pathing on stationary chase targets and falls back to Idle on No path", function()
            local attacker = Swordsman:new(10, 10, Factions.PLAYER)
            local target = Swordsman:new(15, 10, Factions.ENEMY)
            local pathRequests = 0
            attacker.requestPath = function(self)
                pathRequests = pathRequests + 1
                self.pathState = "Found"
                return true
            end
            attacker:attackTarget(target)
            attacker:updateAttacking(0.016)
            assert.are.equal(1, pathRequests)

            -- Stationary target after timer expires should not re-request
            attacker.chaseRepathTimer = 0
            attacker:updateAttacking(0.016)
            assert.are.equal(1, pathRequests)

            -- Moving target to a new tile triggers re-path
            target.gx = 16
            target.fx = 16500
            attacker.chaseRepathTimer = 0
            attacker:updateAttacking(0.016)
            assert.are.equal(2, pathRequests)

            -- No path on transient movement states falls back to Idle
            for _, stateName in ipairs({ "Attack moving", "Patrolling", "Returning home" }) do
                local unit = Swordsman:new(10, 10, Factions.PLAYER)
                unit.state = stateName
                unit.pathState = "No path"
                unit.attackMoveDestination = { gx = 20, gy = 20 }
                unit.patrolOrigin = { gx = 10, gy = 10 }
                unit.patrolDestination = { gx = 20, gy = 20 }
                unit:update(0.016)
                assert.are.equal("Idle", unit.state)
                assert.are.equal("none", unit.pathState)
            end
        end)

        it("spreads attack-move and patrol orders across distinct tiles and tracks combatants", function()
            local u1 = Archer:new(10, 10, Factions.PLAYER)
            local u2 = Crossbowman:new(11, 10, Factions.PLAYER)
            local lord = Lord:new(12, 10, Factions.PLAYER)
            assert.is_true(#_G.state.combatants == 3)

            _G.Commander.selectedUnits = { u1, u2 }
            _G.Commander:issueAttackMove(20, 20)
            assert.are.equal("Attack moving", u1.state)
            assert.are.equal("Attack moving", u2.state)
            local sameAttackDest = u1.attackMoveDestination.gx == u2.attackMoveDestination.gx
                and u1.attackMoveDestination.gy == u2.attackMoveDestination.gy
            assert.is_false(sameAttackDest)

            _G.Commander:issuePatrol(22, 22)
            assert.are.equal("Patrolling", u1.state)
            assert.are.equal("Patrolling", u2.state)
            local samePatrolDest = u1.patrolDestination.gx == u2.patrolDestination.gx
                and u1.patrolDestination.gy == u2.patrolDestination.gy
            assert.is_false(samePatrolDest)

            -- Non-combatant object in activeEntities is ignored when combatants list exists
            local dummy = { faction = Factions.ENEMY, health = 50, gx = 10, gy = 10, toBeDeleted = false }
            table.insert(_G.state.activeEntities, dummy)
            assert.is_not_nil(lord)
            assert.is_nil(u1:scanForTargets())
        end)
    end)
end)
