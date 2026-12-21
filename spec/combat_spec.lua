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
local ArrowController = require("objects.Controllers.ArrowController")
local StoneWall = require("objects.Structures.StoneWall")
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

    describe("generalized projectile system", function()
        local savedDestruction

        before_each(function()
            savedDestruction = _G.DestructionController
        end)

        after_each(function()
            _G.DestructionController = savedDestruction
            ArrowController:clearImpactHooks()
            ArrowController.landingEffects = {}
        end)

        local function forceImpact(proj, tx, ty)
            proj.fx = tx * 10
            proj.fy = ty * 10
            proj.vsp = 0
            proj._y = 490 + 1
            proj:update(0.01)
        end

        it("registers all projectile types and loads all body_missile atlas families", function()
            local expectedTypes = {
                "arrow", "crossbow_bolt", "flaming_arrow", "ballista_bolt",
                "boulder", "boulder_medium", "boulder_small", "diseased_cow",
            }
            for _, t in ipairs(expectedTypes) do
                assert.is_table(ArrowController.PROJECTILE_TYPES[t])
            end

            local quads = ArrowController:getMissileQuads()
            assert.is_table(quads)
            for dir = 1, 16 do
                assert.are.equal(9, #quads.arrow[dir])
                assert.are.equal(9, #quads.ballista_bolt[dir])
                assert.are.equal(9, #quads.fire_arrow[dir])
            end
            assert.are.equal(8, #quads.stone_big)
            assert.are.equal(8, #quads.stone_medium)
            assert.are.equal(8, #quads.stone_small)
            assert.are.equal(16, #quads.stone_shadow)
            assert.are.equal(12, #quads.cow_flying)
            assert.are.equal(5, #quads.cow_landing)
            assert.are.equal(7, #quads.cow_shadow)
        end)

        it("returns nil with explicit reason for out_of_range and too_close shots", function()
            local origin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = Factions.PLAYER }
            local p1, err1 = ArrowController:shootArrow(origin, 90, 10)
            assert.is_nil(p1)
            assert.are.equal("out_of_range", err1)

            local p2, err2 = ArrowController:shootProjectile("arrow", origin, 10, 10)
            assert.is_nil(p2)
            assert.are.equal("too_close", err2)
        end)

        it("keeps shootArrow backward compatible and wires Crossbowman to crossbow_bolt", function()
            _G.ArrowController = ArrowController
            local archer = Archer:new(10, 10, Factions.PLAYER)
            local xbow = Crossbowman:new(10, 12, Factions.PLAYER)
            local enemy = Spearman:new(18, 10, Factions.ENEMY)

            local hit = false
            local arrow = ArrowController:shootArrow(archer, 18, 10, function() hit = true end)
            assert.is_not_nil(arrow)
            assert.are.equal("arrow", arrow.projectileType)
            assert.are.equal("arrow_images", arrow.renderer)
            forceImpact(arrow, 18, 10)
            assert.is_true(hit)
            assert.is_true(arrow.toBeDeleted)

            _G.state.projectiles = {}
            assert.is_true(xbow:performRangedAttack(enemy))
            assert.are.equal(1, #_G.state.projectiles)
            local bolt = _G.state.projectiles[1]
            assert.are.equal("crossbow_bolt", bolt.projectileType)
            assert.are.equal("atlas_directional", bolt.renderer)
            assert.are.equal(UnitStats.Crossbowman.attackCooldown, xbow.attackTimer)
            assert.are.equal(UnitStats.Crossbowman.attackRange, xbow.attackRange)
            -- Crenellation damage reduction still applies to bolts
            local wall = StoneWall:new(20, 20)
            wall:setCrenelated(true)
            assert.are.equal(12, ArrowController:modifyDamageForTile(20, 20, 20))
        end)

        it("applies boulder AoE splash damage to hostiles and destroys structures with noRefund = true", function()
            local destroyCalls = {}
            _G.DestructionController = {
                destroyAtLocation = function(_, gx, gy, force, targetAlias, noRefund)
                    destroyCalls[#destroyCalls + 1] = {
                        gx = gx, gy = gy, force = force, targetAlias = targetAlias, noRefund = noRefund,
                    }
                end,
            }

            local origin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = Factions.ENEMY }
            local nearPlayer = Spearman:new(20, 20, Factions.PLAYER)
            local rimPlayer = Spearman:new(22, 20, Factions.PLAYER)
            local farPlayer = Spearman:new(25, 20, Factions.PLAYER)
            local friendlyEnemy = Spearman:new(20, 20, Factions.ENEMY)
            local wall = StoneWall:new(20, 21)
            wall.faction = Factions.PLAYER
            wall.health = 50
            wall.maxHealth = 100

            local nearHpBefore = nearPlayer.health
            local rimHpBefore = rimPlayer.health
            local farHpBefore = farPlayer.health
            local friendlyHpBefore = friendlyEnemy.health

            local boulder = ArrowController:shootProjectile("boulder", origin, 20, 20)
            assert.is_not_nil(boulder)
            assert.is_false(boulder.lowArc)
            assert.are.equal("atlas_spin", boulder.renderer)
            forceImpact(boulder, 20, 20)

            assert.is_true(nearPlayer.health < nearHpBefore)
            assert.is_true(rimPlayer.health < rimHpBefore)
            assert.is_true((nearHpBefore - nearPlayer.health) > (rimHpBefore - rimPlayer.health))
            assert.are.equal(farHpBefore, farPlayer.health)
            assert.are.equal(friendlyHpBefore, friendlyEnemy.health)
            assert.are.equal(0, wall.health)
            assert.are.equal(1, #destroyCalls)
            assert.is_true(destroyCalls[1].noRefund)
        end)

        it("fires flaming_arrow, diseased_cow poison/landing, and ballista_bolt knockback hooks", function()
            local origin = { gx = 10, gy = 10, fx = 10000, fy = 10000, faction = Factions.PLAYER }
            local globalFireHit = nil
            local localFireHit = nil
            ArrowController:registerFireImpactHook(function(gx, gy, proj)
                globalFireHit = { gx = gx, gy = gy, kind = proj.projectileType }
            end)

            local fireArrow = ArrowController:shootProjectile("flaming_arrow", origin, 18, 10, {
                onFireImpact = function(proj, gx, gy)
                    localFireHit = { gx = gx, gy = gy, kind = proj.projectileType }
                end,
            })
            assert.is_not_nil(fireArrow)
            forceImpact(fireArrow, 18, 10)
            assert.are.same({ gx = 18, gy = 10, kind = "flaming_arrow" }, globalFireHit)
            assert.are.same({ gx = 18, gy = 10, kind = "flaming_arrow" }, localFireHit)

            local poisonHookFired = false
            ArrowController:registerPoisonImpactHook(function() poisonHookFired = true end)
            local enemy = Spearman:new(20, 12, Factions.ENEMY)
            local cow = ArrowController:shootProjectile("diseased_cow", origin, 20, 12)
            assert.is_not_nil(cow)
            forceImpact(cow, 20, 12)
            assert.is_true(poisonHookFired)
            assert.is_true(enemy.poisoned)
            assert.is_true(enemy.poisonTimer > 0)
            assert.are.equal(1, #ArrowController.landingEffects)

            local knockTarget = Spearman:new(22, 10, Factions.ENEMY)
            local knockCalled = false
            local ballistaBolt = ArrowController:shootProjectile("ballista_bolt", origin, 22, 10, {
                onKnockback = function(unit)
                    if unit == knockTarget then
                        knockCalled = true
                    end
                end,
            })
            assert.is_not_nil(ballistaBolt)
            assert.are.equal("atlas_directional", ballistaBolt.renderer)
            forceImpact(ballistaBolt, 22, 10)
            assert.is_true(knockCalled)
        end)
    end)
end)
