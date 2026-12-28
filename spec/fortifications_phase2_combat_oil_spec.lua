local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local Object = require("objects.Object")
local objects = require("objects.objects")
local Commander = require("objects.Controllers.Commander")
local ArrowController = require("objects.Controllers.ArrowController")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local Archer = require("objects.Units.Archer")
local Swordsman = require("objects.Units.Swordsman")
local Knight = require("objects.Units.Knight")
local Engineer = require("objects.Units.Engineer")
local Peasant = require("objects.Units.Peasant")
local StoneWall = require("objects.Structures.StoneWall")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local SquareTower = require("objects.Structures.SquareTower")
local WoodenTower = require("objects.Structures.WoodenTower")
local StoneGate = require("objects.Structures.StoneGate")
local WoodenGate = require("objects.Structures.WoodenGate")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local buildings = require("objects.buildings")

describe("fortifications phase 2: elevated combat, cover, melee reach, collapse & boiling oil", function()
    local savedPlaySfx
    local savedDt
    local savedArrowController
    local savedDefenseController
    local savedDestructionController
    local savedBuildController
    local savedBrushController
    local savedCommander
    local savedGetTileOnMouse
    local savedSelectedUnit

    before_each(function()
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedArrowController = _G.ArrowController
        savedDefenseController = _G.DefenseController
        savedDestructionController = _G.DestructionController
        savedBuildController = _G.BuildController
        savedBrushController = _G.BrushController
        savedCommander = _G.Commander
        savedGetTileOnMouse = _G.getTerrainTileOnMouse
        savedSelectedUnit = _G.selectedUnit

        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.ArrowController = ArrowController
        if ArrowController.clearImpactHooks then
            ArrowController:clearImpactHooks()
        end
        _G.DefenseController = DefenseController
        DefenseController:clear()
        _G.DestructionController = DestructionController
        DestructionController.active = false
        _G.Commander = Commander
        Commander:initialize()
        _G.selectedUnit = nil

        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
    end)

    after_each(function()
        DefenseController:clear()
        if ArrowController.clearImpactHooks then
            ArrowController:clearImpactHooks()
        end
        _G.ArrowController = savedArrowController
        _G.DefenseController = savedDefenseController
        _G.DestructionController = savedDestructionController
        _G.BuildController = savedBuildController
        _G.BrushController = savedBrushController
        _G.Commander = savedCommander
        _G.getTerrainTileOnMouse = savedGetTileOnMouse
        _G.selectedUnit = savedSelectedUnit
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("deterministic mouse input priority", function()
        it("forwards build clicks past clickable structures and prioritizes structures over civilians", function()
            local clickX, clickY = 20, 20
            _G.getTerrainTileOnMouse = function() return clickX, clickY end

            local gate = StoneGate:new(18, 18, "east")
            local structClicks = 0
            gate.onClick = function() structClicks = structClicks + 1 end
            local peasant = Peasant:new(clickX, clickY)
            assert.is_not_nil(peasant)

            local unitDetailsEmitted = 0
            local onDetails = function() unitDetailsEmitted = unitDetailsEmitted + 1 end
            _G.bus.on(Events.OnUnitDetailsSelected, onDetails)

            local buildClicks = 0
            _G.BuildController = {
                active = true,
                start = false,
                mousepressed = function()
                    buildClicks = buildClicks + 1
                    return true
                end,
            }
            _G.BrushController = { active = false }

            -- BuildController.active takes precedence over gate:onClick and civilian unit_details
            local consumedBuild = objects.mousepressed(100, 100, 1)
            assert.is_true(consumedBuild)
            assert.are.equal(1, buildClicks)
            assert.are.equal(0, structClicks)
            assert.are.equal(0, unitDetailsEmitted)

            -- Destruction / Brush / CommandMode block structure:onClick and return false
            _G.BuildController.active = false
            _G.DestructionController.active = true
            assert.is_false(objects.mousepressed(100, 100, 1))
            assert.are.equal(0, structClicks)
            _G.DestructionController.active = false

            _G.BrushController.active = true
            assert.is_false(objects.mousepressed(100, 100, 1))
            assert.are.equal(0, structClicks)
            _G.BrushController.active = false

            Commander.commandMode = "attack_move"
            assert.is_false(objects.mousepressed(100, 100, 1))
            assert.are.equal(0, structClicks)
            Commander.commandMode = nil

            -- Normal click prioritizes clickable Structure over civilian passing through
            assert.is_true(objects.mousepressed(100, 100, 1))
            assert.are.equal(1, structClicks)
            assert.are.equal(0, unitDetailsEmitted)

            _G.bus.off(Events.OnUnitDetailsSelected, onDetails)
        end)

        it("prevents duplicate legacy right-click move and preserves selection after commandMode clicks", function()
            _G.getTerrainTileOnMouse = function() return 30, 30 end
            _G.BuildController = { active = false, start = false }
            _G.BrushController = { active = false }

            local archer = Archer:new(15, 15, Factions.PLAYER)
            local legacyMoves = 0
            _G.selectedUnit = {
                gotoUserWaypoint = function() legacyMoves = legacyMoves + 1 end,
            }
            Commander.selectedUnits = { archer }

            -- Right-click in objects.lua yields when Commander has selectedUnits
            assert.is_false(objects.mousepressed(200, 200, 2))
            assert.are.equal(0, legacyMoves)

            -- Left-press + release in commandMode consumes release and keeps selectedUnits intact
            Commander:beginAttackMoveMode()
            assert.is_true(Commander:mousepressed(200, 200, 1))
            assert.is_nil(Commander.commandMode)
            assert.is_true(Commander:mousereleased(200, 200, 1))
            assert.are.equal(1, #Commander.selectedUnits)
            assert.are.equal(archer, Commander.selectedUnits[1])
            assert.are.equal("Attack moving", archer.state)
        end)
    end)

    describe("elevation range bonuses, cover & overpass ballistics", function()
        it("applies directional cover using unit tile coords and bypasses cover from equal/higher elevation", function()
            local stoneWall = StoneWall:new(30, 20)
            local woodWall = WalkableWoodenWall:new(32, 20)
            local tower = SquareTower:new(20, 30)
            local woodTower = WoodenTower:new(30, 30)
            local stoneGate = StoneGate:new(40, 10, "east")
            local woodGate = WoodenGate:new(40, 20, "east")

            -- Legacy 2-arg call keeps 0.6 on crenellated StoneWall
            stoneWall:setCrenelated(true)
            assert.are.equal(0.6, ArrowController:getRangedDamageMultiplier(30, 20))
            assert.are.equal(12, ArrowController:modifyDamageForTile(20, 30, 20))

            -- Ground -> fortifications
            assert.are.equal(0.55, ArrowController:getRangedDamageMultiplier(30, 20, 0, 48))
            stoneWall:setCrenelated(false)
            assert.are.equal(0.80, ArrowController:getRangedDamageMultiplier(30, 20, 0, 48))
            stoneWall:setCrenelated(true)
            assert.are.equal(0.60, ArrowController:getRangedDamageMultiplier(tower.gx + 2, tower.gy + 2, 0, 48))
            assert.are.equal(0.60, ArrowController:getRangedDamageMultiplier(stoneGate.gx + 2, stoneGate.gy + 2, 0, 48))
            assert.are.equal(0.75, ArrowController:getRangedDamageMultiplier(woodWall.gx, woodWall.gy, 0, 36))
            assert.are.equal(0.75, ArrowController:getRangedDamageMultiplier(woodTower.gx + 1, woodTower.gy + 1, 0, 36))
            assert.are.equal(0.75, ArrowController:getRangedDamageMultiplier(woodGate.gx + 1, woodGate.gy + 1, 0, 36))

            -- Equal / higher elevation bypasses cover (attackerHeight + 12 >= targetHeight)
            assert.are.equal(1.0, ArrowController:getRangedDamageMultiplier(30, 20, 48, 48))
            assert.are.equal(1.0, ArrowController:getRangedDamageMultiplier(30, 20, 36, 48))
            assert.are.equal(1.0, ArrowController:getRangedDamageMultiplier(30, 20, 60, 48))

            -- Wall-mounted BoilingOilPot is ignored when evaluating cover
            BoilingOilPot:new(30, 20)
            assert.are.equal(0.55, ArrowController:getRangedDamageMultiplier(30, 20, 0, 48))

            -- Live combat with moved unit at .5 coords hits real tile (30, 20) cover
            local wallArcher = Archer:new(30, 20, Factions.PLAYER)
            wallArcher.gx, wallArcher.gy = 30.5, 20.5
            wallArcher.fx, wallArcher.fy = 30500, 20500
            local groundArcher = Archer:new(20, 20, Factions.ENEMY)
            groundArcher.rangedDamage = 20
            local hpBefore = wallArcher.health
            groundArcher:performRangedAttack(wallArcher)
            local proj = _G.state.projectiles[#_G.state.projectiles]
            assert.is_not_nil(proj)
            proj.fx, proj.fy, proj.vsp, proj._y = 30 * 10, 20 * 10, 0, 491
            proj:update(0.01)
            local expectedDmg = math.max(1, math.floor(20 * 0.55 + 0.5) - (wallArcher.armor or 0))
            assert.are.equal(hpBefore - expectedDmg, wallArcher.health)
        end)

        it("applies elevation range bonuses and aims projectiles accurately at gatehouse overpasses", function()
            StoneWall:new(10, 10)
            WalkableWoodenWall:new(10, 12)
            local gate = StoneGate:new(25, 10, "east")
            local archX, archY = gate.gx + 2, gate.gy + 2

            local stoneArcher = Archer:new(10, 10, Factions.PLAYER)
            local woodArcher = Archer:new(10, 12, Factions.PLAYER)
            local groundEnemy = Archer:new(31, 10, Factions.ENEMY) -- dist 21 from stoneArcher

            assert.are.equal(4, stoneArcher:getElevationRangeBonus(groundEnemy))
            assert.are.equal(3, woodArcher:getElevationRangeBonus(groundEnemy))
            assert.are.equal(0, stoneArcher:getElevationRangeBonus(stoneArcher))
            assert.are.equal(-2, groundEnemy:getElevationRangeBonus(stoneArcher))

            -- Stand-ground range acquisition honors elevation bonus/penalty
            stoneArcher.attackRange = 18
            stoneArcher:setStance("stand_ground")
            assert.are.equal(groundEnemy, stoneArcher:scanForTargets())

            local closeGround = Archer:new(27, 8, Factions.ENEMY) -- ground h=0, dist ~17.1 (> 18 - 2 = 16)
            closeGround.attackRange = 18
            closeGround:setStance("stand_ground")
            assert.are.equal(0, closeGround:getWalkingHeight())
            assert.is_nil(closeGround:scanForTargets())

            -- Ground -> layer 1 gatehouse arch aims/impacts at h = 48
            local hitLayer1 = 0
            local roofShot = ArrowController:shootProjectile("arrow", groundEnemy, archX, archY, {
                originHeight = 0,
                targetHeight = 48,
                targetLayer = 1,
                onHit = function() hitLayer1 = hitLayer1 + 1 end,
            })
            assert.is_not_nil(roofShot)
            roofShot.fx, roofShot.fy, roofShot.vsp, roofShot._y = archX * 10, archY * 10, 0, 490 - 40
            roofShot:update(0.01)
            assert.is_false(roofShot.flying)
            assert.are.equal(1, hitLayer1)

            -- Ground -> ground through open gate passage flies past the arch at layer 0 without colliding at h = 48
            local groundShot = ArrowController:shootProjectile("arrow", groundEnemy, gate.gx - 5, archY, {
                originHeight = 0,
                targetHeight = 0,
                targetLayer = 0,
            })
            assert.is_not_nil(groundShot)
            groundShot.fx, groundShot.fy, groundShot.vsp, groundShot._y = archX * 10, archY * 10, 0, 490 - 40
            groundShot:update(0.01)
            assert.is_true(groundShot.flying)
        end)
    end)

    describe("height-aware melee reach and unreachable target fallback", function()
        it("prevents ground melee from hitting wall defenders, routes to ramps, and drops unreachable targets", function()
            StoneWall:new(30, 20)
            local wallArcher = Archer:new(30, 20, Factions.PLAYER)
            local groundSwordsman = Swordsman:new(30, 19, Factions.ENEMY)
            local groundArcher = Archer:new(29, 20, Factions.ENEMY)

            assert.is_false(groundSwordsman:canMeleeReach(wallArcher))
            assert.is_false(groundArcher:canMeleeReach(wallArcher))
            assert.is_true(groundSwordsman:canMeleeReach(StoneWall:new(35, 20)))

            -- Isolated wall archer has no reachable melee tile
            local rx, ry = groundSwordsman:findAdjacentWalkableTile(wallArcher)
            assert.is_nil(rx)
            assert.is_nil(ry)

            -- Knight (canClimb == false) never aggros elevated attackers or picks elevated tiles
            local knight = Knight:new(30, 18, Factions.ENEMY)
            knight:takeDamage(5, wallArcher)
            assert.is_nil(knight.target)
            assert.are.equal("Idle", knight.state)

            -- Stand-ground melee does not aggro elevated attacker
            local standMelee = Swordsman:new(31, 19, Factions.ENEMY)
            standMelee:setStance("stand_ground")
            standMelee:takeDamage(5, wallArcher)
            assert.is_nil(standMelee.target)

            -- Ground archer vertically separated fires ranged instead of melee fallback at dist <= 1.5
            local projBefore = #_G.state.projectiles
            groundArcher:attackTarget(wallArcher)
            groundArcher:updateAttacking(0.016)
            assert.are.equal(projBefore + 1, #_G.state.projectiles)

            -- Ground melee drops unreachable wall archer into 3.0s cooldown and avoids re-aggroing
            local wallHPBefore = wallArcher.health
            groundSwordsman:attackTarget(wallArcher)
            groundSwordsman:updateAttacking(0.016)
            assert.are.equal(wallHPBefore, wallArcher.health)
            assert.is_nil(groundSwordsman.target)
            assert.is_true(groundSwordsman:isTargetUnreachable(wallArcher))
            assert.is_nil(groundSwordsman:findNearestHostile())

            -- Does not re-aggro while cooldown active
            groundSwordsman:takeDamage(5, wallArcher)
            assert.is_nil(groundSwordsman.target)

            -- After 3.0s elapse, cooldown expires
            _G.state.gameTime = (_G.state.gameTime or 0) + 3.1
            assert.is_false(groundSwordsman:isTargetUnreachable(wallArcher))

            -- Adding adjacent StoneStairs gives melee attacker a valid ramp tile to climb
            StoneStairs:new(30, 21)
            local sx, sy, sLayer = groundSwordsman:findAdjacentWalkableTile(wallArcher)
            assert.are.equal(30, sx)
            assert.are.equal(21, sy)
            assert.are.equal(0, sLayer)
            assert.is_true(groundSwordsman:canMeleeReach(wallArcher) == false)
            assert.is_true(knight:findAdjacentWalkableTile(wallArcher) == nil)
        end)
    end)

    describe("collapse fall damage, BoilingOilPot attachments & Engineer crew workflow", function()
        it("validates BoilingOilPot placement, prioritizes attachment demolition, and cascades on wall collapse", function()
            local oilSpec = buildings["BoilingOilPot"]
            assert.is_true(BoilingOilPot.static.IS_WALL_ATTACHMENT)
            assert.is_false(oilSpec:specialRequirements(10, 10)) -- flat ground

            StoneStairs:new(10, 12)
            assert.is_false(oilSpec:specialRequirements(10, 12)) -- height 24 < 36

            local woodWall = WalkableWoodenWall:new(12, 12)
            assert.is_true(oilSpec:specialRequirements(12, 12)) -- height 36 >= 36
            assert.is_not_nil(woodWall)

            local wall = StoneWall:new(20, 20)
            assert.is_true(oilSpec:specialRequirements(20, 20))
            local pot = BoilingOilPot:new(20, 20, Factions.PLAYER)
            assert.are.equal(48, pot:getMountedElevation())
            -- Duplicate pot on same tile rejected
            assert.is_false(oilSpec:specialRequirements(20, 20))

            -- Direct demolition destroys ONLY the BoilingOilPot, keeping the StoneWall intact
            DestructionController:destroyAtLocation(20, 20, false, false, false)
            assert.is_true(pot.toBeDeleted)
            assert.is_false(wall.toBeDeleted)
            assert.are.equal(48, _G.state.map:getWalkingHeight(20, 20))

            -- Mount a new pot + Engineer + Archer on the wall, then collapse the wall in combat
            local pot2 = BoilingOilPot:new(20, 20, Factions.PLAYER)
            local eng = Engineer:new(20, 20, Factions.PLAYER)
            assert.is_true(eng:orderCrewOilPot(pot2))
            assert.are.equal("Operating oil", eng.state)
            local defender = Swordsman:new(20, 20, Factions.PLAYER)
            local startDefHP = defender.health
            local expectedFall = math.max(25, math.floor(defender.maxHealth * 0.45) + 15)

            wall:takeDamage(999, nil)
            assert.is_true(wall.toBeDeleted)
            assert.is_true(pot2.toBeDeleted)
            assert.are.equal(0, defender.elevationLayer)
            assert.are.equal(startDefHP - expectedFall, defender.health)
            if not eng.isDead then
                assert.are.equal("Idle", eng.state)
                assert.is_nil(eng.assignedOilPot)
            end
        end)

        it("hits ground attackers and ladder climbers while sparing rampart defenders, and spares under-gate units", function()
            StoneWall:new(25, 25)
            local pot = BoilingOilPot:new(25, 25, Factions.PLAYER)
            local eng = Engineer:new(25, 25, Factions.PLAYER)
            assert.is_true(eng:orderCrewOilPot(pot))

            local groundEnemy = Swordsman:new(25, 26, Factions.ENEMY)
            _G.state.map:setWalkingHeight(25, 24, 24)
            local climberEnemy = Swordsman:new(25, 24, Factions.ENEMY)
            _G.state.map:setWalkingHeight(26, 25, 36)
            local woodWallEnemy = Swordsman:new(26, 25, Factions.ENEMY)
            _G.state.map:setWalkingHeight(24, 25, 48)
            local stoneWallEnemy = Swordsman:new(24, 25, Factions.ENEMY)

            local gHP = groundEnemy.health
            local cHP = climberEnemy.health
            local wHP = woodWallEnemy.health
            local sHP = stoneWallEnemy.health

            local ok, info = pot:pour(25, 25)
            assert.is_true(ok)
            assert.are.equal(2, info.hits)
            assert.is_true(groundEnemy.health < gHP)
            assert.is_true(climberEnemy.health < cHP)
            assert.are.equal(wHP, woodWallEnemy.health)
            assert.are.equal(sHP, stoneWallEnemy.health)

            -- Gate collapse damages layer 1 overpass defender and spares layer 0 unit underneath
            local gate = StoneGate:new(35, 10, "east")
            local archX, archY = gate.gx + 2, gate.gy + 2
            local roofDef = Swordsman:new(archX, archY, Factions.PLAYER)
            roofDef.elevationLayer = 1
            local roadUnit = Swordsman:new(archX, archY, Factions.PLAYER)
            roadUnit.elevationLayer = 0
            local roofStart = roofDef.health
            local roadStart = roadUnit.health

            gate:takeDamage(999, nil)
            assert.is_true(roofDef.health < roofStart)
            assert.are.equal(0, roofDef.elevationLayer)
            assert.are.equal(roadStart, roadUnit.health)
        end)

        it("supports Engineer right-click assignment, stop release, and save/load persistence", function()
            StoneWall:new(15, 15)
            local pot = BoilingOilPot:new(15, 15, Factions.PLAYER)
            local eng = Engineer:new(15, 15, Factions.PLAYER)

            _G.getTerrainTileOnMouse = function() return 15, 15 end
            Commander.selectedUnits = { eng }
            assert.is_true(Commander:mousereleased(100, 100, 2))
            assert.are.equal("Operating oil", eng.state)
            assert.is_true(pot:isCrewed())

            -- Serialize and restore Engineer + BoilingOilPot (simulate State:load id table)
            local engData = bitser.loads(bitser.dumps(eng:serialize()))
            local potData = bitser.loads(bitser.dumps(pot:serialize()))
            eng:stop()
            assert.is_false(pot:isCrewed())
            assert.are.equal("Idle", eng.state)
            pot:destroy()

            local restoredPot = BoilingOilPot:deserialize(potData)
            local restoredEng = Engineer:allocate()
            restoredEng:load(engData)
            assert.are.equal("Operating oil", restoredEng.state)
            assert.are.equal(restoredPot, restoredEng.assignedOilPot)
            assert.are.equal(restoredEng, restoredPot.assignedEngineer)
        end)
    end)
end)
