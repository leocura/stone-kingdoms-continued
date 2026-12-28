local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Factions = require("objects.Enums.Factions")
local Moat = require("objects.Structures.Moat")
local Drawbridge = require("objects.Structures.Drawbridge")
local DrawbridgeEast = require("objects.Structures.DrawbridgeEast")
local DrawbridgeSouth = require("objects.Structures.DrawbridgeSouth")
local PitchDitch = require("objects.Structures.PitchDitch")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local KillingPits = require("objects.Structures.KillingPits")
local Digger = require("objects.Units.Digger")
local Engineer = require("objects.Units.Engineer")
local Swordsman = require("objects.Units.Swordsman")
local DefenseController = require("objects.Controllers.DefenseController")
local ArrowController = require("objects.Controllers.ArrowController")
local tileQuads = require("objects.object_quads")

describe("castle defenses", function()
    local savedArrowController
    local savedDefenseController
    local savedPlaySfx
    local savedDt

    before_each(function()
        savedArrowController = _G.ArrowController
        savedDefenseController = _G.DefenseController
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt

        _G.ArrowController = ArrowController
        if ArrowController.clearImpactHooks then
            ArrowController:clearImpactHooks()
        end
        _G.DefenseController = DefenseController
        DefenseController:clear()
        DefenseController:registerFireHook()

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
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Moat and Digger", function()
        it("blocks walkability when dug, restores on fill/destroy, and persists across save/load", function()
            local gx, gy = 18, 18
            local digger = Digger:new(gx - 1, gy, Factions.PLAYER)

            local moat, err = digger:digMoat(gx, gy)
            assert.is_not_nil(moat)
            assert.is_nil(err)
            assert.are.equal(1, _G.state.map:getWalkable(gx, gy))
            assert.are.same(moat, DefenseController:getMoatAt(gx, gy))

            local dup, dupErr = digger:digMoat(gx, gy)
            assert.are.same(moat, dup)
            assert.are.equal("already_moat", dupErr)

            local saved = bitser.loads(bitser.dumps(moat:serialize()))
            moat:destroy()
            assert.are.equal(0, _G.state.map:getWalkable(gx, gy))
            assert.is_nil(DefenseController:getMoatAt(gx, gy))

            local restored = Moat:deserialize(saved)
            assert.is_false(restored.filled)
            assert.are.equal(1, _G.state.map:getWalkable(gx, gy))
            assert.are.same(restored, DefenseController:getMoatAt(gx, gy))
            restored:destroy()

            -- Fill a live moat dug by the digger
            local moat2 = digger:digMoat(gx + 1, gy)
            assert.is_not_nil(moat2)
            assert.are.equal(1, _G.state.map:getWalkable(gx + 1, gy))
            local filled, fillErr = digger:fillMoat(gx + 1, gy)
            assert.is_true(filled)
            assert.is_nil(fillErr)
            assert.are.equal(0, _G.state.map:getWalkable(gx + 1, gy))
            assert.is_nil(DefenseController:getMoatAt(gx + 1, gy))
        end)
    end)

    describe("Drawbridge", function()
        it("toggles walkability and directional quads and handles legacy saves", function()
            local gx, gy = 22, 22
            local bridge = DrawbridgeEast:new(gx, gy)
            assert.is_true(bridge.isLowered)
            assert.are.equal(tileQuads["drawbridge_east (1)"], bridge.tile)
            for _, tile in ipairs(bridge:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
            end

            local stateAfterToggle = bridge:toggle()
            assert.is_false(stateAfterToggle)
            assert.are.equal(tileQuads["drawbridge_east (8)"], bridge.tile)
            for _, tile in ipairs(bridge:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
            end

            local saved = bitser.loads(bitser.dumps(bridge:serialize()))
            bridge:destroy()
            local restored = DrawbridgeEast:deserialize(saved)
            assert.is_false(restored.isLowered)
            assert.are.equal(tileQuads["drawbridge_east (8)"], restored.tile)
            for _, tile in ipairs(restored:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
            end

            -- Legacy save missing isLowered/bridgeMode defaults to lowered/walkable
            saved.isLowered = nil
            saved.bridgeMode = nil
            local legacy = Drawbridge:deserialize(saved)
            assert.is_true(legacy.isLowered)
            for _, tile in ipairs(legacy:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
            end
            legacy:destroy()

            local bridgeS = DrawbridgeSouth:new(28, 22)
            assert.are.equal(tileQuads["drawbridge_south (1)"], bridgeS.tile)
            bridgeS:toggle()
            assert.are.equal(tileQuads["drawbridge_south (8)"], bridgeS.tile)
            bridgeS:destroy()
        end)
    end)

    describe("PitchDitch ignition, spread, and burn DoT", function()
        it("ignites from flaming arrows, spreads to neighbors, burns ground units, and expires", function()
            local d1 = PitchDitch:new(30, 30)
            local d2 = PitchDitch:new(31, 30)
            assert.are.equal(0, _G.state.map:getWalkable(30, 30))
            assert.is_false(d1.ignited)
            assert.is_false(d2.ignited)

            local groundEnemy = Swordsman:new(30, 30, Factions.ENEMY)
            _G.state.map:setWalkingHeight(30, 30, 0)
            _G.state.map:setWalkingHeight(35, 35, 48)
            local elevatedDefender = Swordsman:new(35, 35, Factions.PLAYER)
            local startEnemyHP = groundEnemy.health
            local startElevatedHP = elevatedDefender.health

            -- Unignited pitch deals no damage
            DefenseController:update(1.0)
            assert.are.equal(startEnemyHP, groundEnemy.health)

            -- Flaming arrow impact hook ignites pitch ditch
            local shooter = { gx = 20, gy = 30, fx = 20 * 1000, fy = 30 * 1000, faction = Factions.PLAYER }
            local proj = ArrowController:shootProjectile("flaming_arrow", shooter, 30, 30)
            assert.is_not_nil(proj)
            proj:applyImpactEffects(30, 30)
            assert.is_true(d1.ignited)

            -- Spread fires after delay and damages ground enemy
            DefenseController:update(0.5)
            assert.is_true(d2.ignited)
            assert.is_true(groundEnemy.health < startEnemyHP)

            -- Elevated unit on wall tile is spared
            local dWall = PitchDitch:new(35, 35)
            dWall:ignite()
            dWall:update(1.0)
            assert.are.equal(startElevatedHP, elevatedDefender.health)

            -- Serialization preserves burning state
            local saved = bitser.loads(bitser.dumps(d1:serialize()))
            local restored = PitchDitch:deserialize(saved)
            assert.is_true(restored.ignited)
            assert.is_true(restored.burnTimer > 0)

            -- Burning expires and marks spent
            d1:update(d1.burnTimer + 1)
            assert.is_false(d1.ignited)
            assert.is_true(d1.spent)
            assert.is_false(d1:ignite())
        end)
    end)

    describe("BoilingOilPot", function()
        it("requires an engineer, enforces cooldown/range/charges, pours AoE, and ignites pitch", function()
            local pot = BoilingOilPot:new(40, 40)
            local enemy = Swordsman:new(41, 40, Factions.ENEMY)
            local ally = Swordsman:new(40, 41, Factions.PLAYER)
            local ditch = PitchDitch:new(41, 40)
            local startEnemyHP = enemy.health
            local startAllyHP = ally.health

            -- Uncrewed cannot pour
            local okUncrewed, errUncrewed = pot:pour(41, 40)
            assert.is_false(okUncrewed)
            assert.are.equal("uncrewed", errUncrewed)

            -- Assign engineer
            local eng = Engineer:new(40, 40, Factions.PLAYER)
            local assigned = pot:assignEngineer(eng)
            assert.is_true(assigned)
            assert.is_true(pot:isCrewed())

            -- Out of range rejected
            local okRange, errRange = pot:pour(60, 60)
            assert.is_false(okRange)
            assert.are.equal("out_of_range", errRange)

            -- Pour hits enemy, spares ally, ignites pitch ditch, spawns oil drop VFX
            local okPour, info = pot:pour(41, 40)
            assert.is_true(okPour)
            assert.are.equal(1, info.hits)
            assert.is_true(info.ignited >= 1)
            assert.is_true(ditch.ignited)
            assert.is_true(enemy.health < startEnemyHP)
            assert.are.equal(startAllyHP, ally.health)
            assert.is_true(#DefenseController.oilDropVfx >= 2)
            assert.are.equal(BoilingOilPot.static.DEFAULT_CHARGES - 1, pot.oilCharges)

            -- Cooldown blocks immediate re-pour
            local okCd, errCd = pot:pour(41, 40)
            assert.is_false(okCd)
            assert.are.equal("cooldown", errCd)

            -- Serialization preserves charges and cooldown
            local saved = bitser.loads(bitser.dumps(pot:serialize()))
            local restored = BoilingOilPot:deserialize(saved)
            assert.are.equal(pot.oilCharges, restored.oilCharges)
            assert.is_true(restored.cooldownTimer > 0)

            -- Dead engineer auto-prunes
            eng.isDead = true
            assert.is_false(pot:isCrewed())
        end)
    end)

    describe("KillingPits", function()
        it("triggers once on hostile ground units and spares allies", function()
            local pit = KillingPits:new(50, 50)
            assert.are.equal(0, _G.state.map:getWalkable(50, 50))
            assert.is_false(pit.triggered)

            local ally = Swordsman:new(50, 50, Factions.PLAYER)
            local allyHP = ally.health
            DefenseController:update(0.1)
            assert.is_false(pit.triggered)
            assert.are.equal(allyHP, ally.health)

            local enemy = Swordsman:new(50, 50, Factions.ENEMY)
            local enemyHP = enemy.health
            DefenseController:update(0.1)
            assert.is_true(pit.triggered)
            assert.are.equal(0, pit.usesLeft)
            assert.is_true(enemy.health < enemyHP)

            local afterFirst = enemy.health
            DefenseController:update(0.1)
            assert.are.equal(afterFirst, enemy.health)

            local saved = bitser.loads(bitser.dumps(pit:serialize()))
            local restored = KillingPits:deserialize(saved)
            assert.is_true(restored.triggered)
            assert.are.equal(0, restored.usesLeft)
        end)
    end)

    describe("defense registrations and assets", function()
        it("registers all defense buildings and exposes non-empty atlas quad sets", function()
            local buildings = require("objects.buildings")
            for _, key in ipairs({
                "Moat", "DrawbridgeEast", "DrawbridgeSouth", "PitchDitch", "BoilingOilPot", "KillingPits"
            }) do
                assert.is_not_nil(buildings[key], "missing building entry: " .. key)
                assert.is_not_nil(buildings[key].quad, "missing quad for: " .. key)
            end
            assert.are.equal(1, buildings["PitchDitch"].cost.tar)
            assert.is_true(#Drawbridge.static.QUADS.east == 8)
            assert.is_true(#Drawbridge.static.QUADS.south == 8)
            assert.is_true(#Drawbridge.static.QUADS.chain == 4)
            assert.is_true(#Drawbridge.static.QUADS.moats == 4)
            assert.is_true(#BoilingOilPot.static.ANIMATIONS.pot == 61)
            assert.is_true(#BoilingOilPot.static.ANIMATIONS.fill == 32)
            assert.is_true(#BoilingOilPot.static.ANIMATIONS.fire == 16)
            assert.is_true(#BoilingOilPot.static.ANIMATIONS.ladder == 29)
            assert.is_not_nil(BoilingOilPot.static.TANK_QUAD)
            assert.is_true(#KillingPits.static.ANIMATIONS.killing_pits == 32)
        end)
    end)
end)
