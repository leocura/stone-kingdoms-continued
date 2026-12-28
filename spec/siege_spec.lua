local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Factions = require("objects.Enums.Factions")
local State = require("objects.State")
local UnitStats = require("objects.Combat.UnitStats")
local WaveController = require("objects.Controllers.WaveController")
local ArrowController = require("objects.Controllers.ArrowController")
local SiegeEngine = require("objects.Units.SiegeEngine")
local Catapult = require("objects.Units.Catapult")
local Trebuchet = require("objects.Units.Trebuchet")
local Ballista = require("objects.Units.Ballista")
local Mangonel = require("objects.Units.Mangonel")
local BatteringRam = require("objects.Units.BatteringRam")
local SiegeTower = require("objects.Units.SiegeTower")
local PortableShield = require("objects.Units.PortableShield")
local Engineer = require("objects.Units.Engineer")
local Archer = require("objects.Units.Archer")
local StoneWall = require("objects.Structures.StoneWall")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenTower = require("objects.Structures.WoodenTower")
local SaxonHall = require("objects.Structures.SaxonHall")
local Campfire = require("objects.Structures.Campfire")
local bitser = require("libraries.bitser")

describe("siege engines and siege-breach AI", function()
    local savedWaveController
    local savedDestructionController
    local savedArrowController
    local savedStockpile
    local savedPlaySfx
    local savedDt
    local savedSelectedRecruit
    local savedUnlimitedWorkers

    before_each(function()
        savedWaveController = _G.WaveController
        savedDestructionController = _G.DestructionController
        savedArrowController = _G.ArrowController
        savedStockpile = _G.stockpile
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedSelectedRecruit = _G.selectedRecruitLocation
        savedUnlimitedWorkers = _G.JobController and _G.JobController.unlimitedWorkers

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.selectedRecruitLocation = nil
        if _G.JobController then
            _G.JobController.unlimitedWorkers = false
        end
        _G.BuildingManager:initialize()
        _G.WaveController = WaveController
        _G.WaveController:initialize()
        _G.ArrowController = ArrowController.class:new()
    end)

    after_each(function()
        if _G.DefenseController and _G.DefenseController.clear then
            _G.DefenseController:clear()
        end
        _G.WaveController = savedWaveController
        _G.DestructionController = savedDestructionController
        _G.ArrowController = savedArrowController
        _G.stockpile = savedStockpile
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        _G.selectedRecruitLocation = savedSelectedRecruit
        if _G.JobController then
            _G.JobController.unlimitedWorkers = savedUnlimitedWorkers
        end
        if _G.state then
            _G.state:destroy()
        end
    end)

    it("instantiates all 7 siege engines with UnitStats, camp quads, and Shield palette mapping", function()
        local classes = {
            Catapult, Trebuchet, Ballista, Mangonel, BatteringRam, SiegeTower, PortableShield,
        }
        assert.is_table(SiegeEngine.static.CAMP_QUADS.brazier)
        assert.equal(8, #SiegeEngine.static.CAMP_QUADS.brazier)
        assert.is_table(SiegeEngine.static.CAMP_QUADS.tent)
        assert.equal(3, #SiegeEngine.static.CAMP_QUADS.tent)
        assert.is_table(_G.colortables["Shield"])

        for idx, cls in ipairs(classes) do
            local st = UnitStats.get(cls.name)
            assert.is_true(st.isSiege, cls.name .. " must be marked isSiege")
            local unit = cls:new(10 + idx, 10, Factions.PLAYER)
            assert.is_true(unit.isSiege)
            assert.equal(st.maxHealth, unit.maxHealth)
            assert.equal(st.crewRequired, unit.crewRequired)
            assert.equal(st.structureDamageMultiplier, unit.structureDamageMultiplier)
            assert.is_false(unit:isCrewed())
        end

        local shield = PortableShield:new(20, 10, Factions.PLAYER)
        assert.equal("Shield", shield.class.PALETTE_CLASS)
        assert.equal("Shield", shield.palleteOverride)
        assert.is_false(shield.canAttack)
        assert.is_true(shield.shieldCover)
    end)

    it("requires engineer crew to operate and releases surviving crew on death", function()
        local cat = Catapult:new(15, 15, Factions.PLAYER)
        local wall = StoneWall:new(25, 15)
        wall.faction = Factions.PLAYER
        local enemyCat = Catapult:new(15, 15, Factions.ENEMY)
        assert.is_false(enemyCat:isCrewed())
        assert.is_false(enemyCat:attackTarget(wall))

        local eng1 = Engineer:new(14, 15, Factions.PLAYER)
        local eng2 = Engineer:new(14, 16, Factions.PLAYER)
        assert.is_true(cat:assignEngineer(eng1))
        assert.is_false(cat:isCrewed())
        assert.equal("Operating siege", eng1.state)

        assert.is_true(cat:assignEngineer(eng2))
        assert.is_true(cat:isCrewed())
        assert.equal(2, cat:getCrewCount())

        local okFull, errFull = cat:assignEngineer(Engineer:new(14, 17, Factions.PLAYER))
        assert.is_false(okFull)
        assert.equal("crew_full", errFull)

        cat:die()
        assert.is_nil(eng1.assignedSiegeEngine)
        assert.is_nil(eng2.assignedSiegeEngine)
        assert.equal("Idle", eng1.state)
        assert.equal("Idle", eng2.state)
    end)

    it("enforces atomic gold, wood, and engineer checks in SiegeEngine.buildFromGuild", function()
        local takenWood = 0
        _G.stockpile = {
            take = function(_, resource, amount)
                if resource ~= "wood" then
                    return false
                end
                if (_G.state.resources.wood or 0) < amount then
                    return false
                end
                _G.state.resources.wood = _G.state.resources.wood - amount
                takenWood = takenWood + amount
                return true
            end,
        }

        _G.state.gold = 50
        _G.state.resources.wood = 100
        local e1 = Engineer:new(10, 10, Factions.PLAYER)
        local e2 = Engineer:new(11, 10, Factions.PLAYER)
        local res, err = SiegeEngine.buildFromGuild("Catapult", 12, 12)
        assert.is_nil(res)
        assert.equal("insufficient_gold", err)
        assert.equal(50, _G.state.gold)
        assert.equal(100, _G.state.resources.wood)
        assert.equal(0, takenWood)
        assert.is_nil(e1.assignedSiegeEngine)

        _G.state.gold = 200
        _G.state.resources.wood = 5
        res, err = SiegeEngine.buildFromGuild("Catapult", 12, 12)
        assert.is_nil(res)
        assert.equal("insufficient_wood", err)
        assert.equal(200, _G.state.gold)
        assert.equal(5, _G.state.resources.wood)
        assert.is_nil(e1.assignedSiegeEngine)

        _G.state.resources.wood = 40
        e2:die()
        res, err = SiegeEngine.buildFromGuild("Catapult", 12, 12)
        assert.is_nil(res)
        assert.equal("insufficient_engineers", err)
        assert.equal(200, _G.state.gold)
        assert.equal(40, _G.state.resources.wood)
        assert.is_nil(e1.assignedSiegeEngine)

        local e3 = Engineer:new(12, 10, Factions.PLAYER)
        res, err = SiegeEngine.buildFromGuild("Catapult", 12, 12)
        assert.is_not_nil(res)
        assert.is_nil(err)
        assert.equal(50, _G.state.gold)
        assert.equal(20, _G.state.resources.wood)
        assert.equal(20, takenWood)
        assert.is_true(res:isCrewed())
        assert.equal(res, e1.assignedSiegeEngine)
        assert.equal(res, e3.assignedSiegeEngine)
    end)

    it("fires configured projectiles and destroys structures once with noRefund = true", function()
        local destroyCalls = {}
        _G.DestructionController = {
            destroyAtLocation = function(_, gx, gy, force, targetAlias, noRefund)
                destroyCalls[#destroyCalls + 1] = {
                    gx = gx, gy = gy, force = force, targetAlias = targetAlias, noRefund = noRefund,
                }
            end,
        }

        local treb = Trebuchet:new(10, 10, Factions.ENEMY, { preCrewed = true })
        local wall = StoneWall:new(20, 10)
        wall.health = 50
        wall.maxHealth = 100

        assert.is_true(treb:performRangedAttack(wall))
        assert.equal(1, #_G.state.projectiles)
        local proj = _G.state.projectiles[1]
        assert.equal("boulder", proj.projectileType)

        for _ = 1, 200 do
            proj:update(0.05)
            if not proj.flying then
                break
            end
        end
        assert.is_false(proj.flying)
        assert.equal(0, wall.health)
        assert.equal(1, #destroyCalls)
        assert.is_true(destroyCalls[1].noRefund)

        local ballista = Ballista:new(10, 15, Factions.ENEMY, { preCrewed = true })
        local targetUnit = Archer:new(20, 15, Factions.PLAYER)
        assert.is_true(ballista:performRangedAttack(targetUnit))
        assert.equal("ballista_bolt", _G.state.projectiles[2].projectileType)

        local mangonel = Mangonel:new(10, 20, Factions.ENEMY, { preCrewed = true })
        assert.is_true(mangonel:performRangedAttack(targetUnit))
        assert.equal("boulder_small", _G.state.projectiles[3].projectileType)
    end)

    it("applies ram melee breach damage and docks SiegeTower without wall bashing", function()
        local destroyCalls = {}
        _G.DestructionController = {
            destroyAtLocation = function(_, gx, gy, _, _, noRefund)
                destroyCalls[#destroyCalls + 1] = { gx = gx, gy = gy, noRefund = noRefund }
            end,
        }

        local ram = BatteringRam:new(14, 15, Factions.ENEMY, { preCrewed = true })
        local gate = WoodenGate:new(15, 15)
        gate.health = 200
        gate.maxHealth = 200

        assert.is_true(ram:performMeleeAttack(gate))
        assert.equal(0, gate.health)
        assert.equal(1, #destroyCalls)
        assert.is_true(destroyCalls[1].noRefund)

        assert.equal(0, UnitStats.SiegeTower.meleeDamage)
        assert.equal(0, UnitStats.SiegeTower.structureDamageMultiplier)
        local tower = SiegeTower:new(14, 20, Factions.ENEMY, { preCrewed = true })
        assert.is_false(tower.bridgeDeployed)
        assert.is_false(tower.docked)
        local wall = StoneWall:new(15, 20)
        wall.health = 300
        wall.maxHealth = 300
        assert.is_true(tower:performMeleeAttack(wall))
        assert.is_true(tower.bridgeDeployed)
        assert.is_true(tower.docked)
        assert.is_not_nil(tower.bridgeQuadKey)
        assert.equal(300, wall.health)
        assert.equal(24, _G.state.map:getWalkingHeight(14, 20))
        assert.equal(0, tower:getWalkingHeight())
    end)

    it("provides ranged damage reduction via crewed PortableShield", function()
        local shield = PortableShield:new(20, 20, Factions.PLAYER, { preCrewed = true })
        assert.equal(0.5, SiegeEngine.getRangedProtectionAt(21, 20, Factions.PLAYER))
        assert.equal(1, SiegeEngine.getRangedProtectionAt(21, 20, Factions.ENEMY))
        assert.equal(1, SiegeEngine.getRangedProtectionAt(30, 30, Factions.PLAYER))
        shield:die()
        assert.equal(1, SiegeEngine.getRangedProtectionAt(21, 20, Factions.PLAYER))
    end)

    it("round-trips siege engine state via bitser and tolerates legacy save tables", function()
        local cat = Catapult:new(16, 16, Factions.PLAYER, { preCrewed = true })
        cat.health = 120
        local data = cat:serialize()
        local encoded = bitser.dumps(data)
        local decoded = bitser.loads(encoded)

        local restored = Catapult:allocate()
        restored:load(decoded)
        assert.is_true(restored.isSiege)
        assert.is_true(restored.isPreCrewed)
        assert.is_true(restored:isCrewed())
        assert.equal(120, restored.health)
        assert.equal("boulder_medium", restored.projectileType)

        -- Legacy save omitting all siege-specific fields
        local legacy = {
            className = "Catapult",
            gx = 18, gy = 18, i = 18, o = 18, cx = 0, cy = 0, x = 0, y = 0,
            fx = 18500, fy = 18500,
            unitOffsetX = 30, unitOffsetY = 57,
            locationsCx = {}, locationsCy = {}, locationsI = {}, locationsO = {},
            nd = {},
            faction = Factions.ENEMY, health = 90, state = "Idle",
        }
        local legacyCat = Catapult:deserialize(legacy)
        assert.is_true(legacyCat.isSiege)
        assert.equal(2, legacyCat.crewRequired)
        assert.equal(3.0, legacyCat.structureDamageMultiplier)
        assert.is_false(legacyCat:isCrewed())
    end)

    it("spawns pre-crewed siege waves and directs siege AI to breach walls/gates before keep", function()
        local campfire = Campfire:new(40, 40)
        assert.is_not_nil(campfire)
        local keep = SaxonHall:new(40, 40)
        _G.BuildingManager:add(keep)
        local wall = StoneWall:new(30, 20)
        _G.BuildingManager:add(wall)
        local tower = WoodenTower:new(35, 25)
        _G.BuildingManager:add(tower)

        local spawned = _G.WaveController:spawnWave({
            spawnEdge = { gx = 30, gy = 12 },
            units = {
                { type = "Catapult", count = 1 },
                { type = "Trebuchet", count = 1 },
                { type = "PortableShield", count = 1 },
            },
            message = "Siege wave!",
        })
        assert.equal(3, #spawned)
        local cat, treb, shield = spawned[1], spawned[2], spawned[3]
        assert.is_true(cat:isCrewed())
        assert.is_true(treb:isCrewed())
        assert.is_true(shield:isCrewed())

        local target, kind = _G.WaveController:selectRaiderTarget(cat)
        assert.equal("breach", kind)
        assert.equal(wall, target)

        -- Immobile Trebuchet orders directly without needing pathfinding
        assert.is_true(_G.WaveController:orderRaiderToTarget(treb, keep, keep))
        assert.equal(wall, treb.target)

        -- PortableShield is never sent to attack
        local shieldTarget, shieldKind = _G.WaveController:selectRaiderTarget(shield)
        assert.is_nil(shieldTarget)
        assert.is_nil(shieldKind)

        _G.WaveController:updateRaiderAI()
        assert.equal(wall, cat.target)
        assert.equal(wall, treb.target)
        assert.is_nil(shield.target)
    end)
end)
