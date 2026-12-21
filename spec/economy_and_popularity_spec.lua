local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")
local State = require("objects.State")
local Structure = require("objects.Structure")
local Gallows = require("objects.Structures.Gallows")
local Gibbet = require("objects.Structures.Gibbet")
local Stable = require("objects.Structures.Stable")
local WheatFarm = require("objects.Structures.WheatFarm")
local HopsFarm = require("objects.Structures.HopsFarm")
local OrchardFarmer = require("objects.Units.OrchardFarmer")
local Swordsman = require("objects.Units.Swordsman")
local Knight = require("objects.Units.Knight")
local Archer = require("objects.Units.Archer")
local Lord = require("objects.Units.Lord")
local Healer = require("objects.Units.Healer")
local PopularityController = require("objects.Controllers.PopularityController")
local RationController = require("objects.Controllers.RationController")
local bitser = require("libraries.bitser")

local function createFakeWeaponPile()
    local pile = {
        takeCalls = {},
        storeCalls = {},
        failOnCall = nil,
    }
    function pile:take(weapon)
        self.takeCalls[#self.takeCalls + 1] = weapon
        if self.failOnCall and #self.takeCalls == self.failOnCall then
            return false
        end
        if (_G.state.weapons[weapon] or 0) <= 0 then
            return false
        end
        _G.state.weapons[weapon] = _G.state.weapons[weapon] - 1
        return true
    end
    function pile:store(weapon)
        self.storeCalls[#self.storeCalls + 1] = weapon
        _G.state.weapons[weapon] = (_G.state.weapons[weapon] or 0) + 1
        return true
    end
    return pile
end

describe("economy and popularity loops", function()
    local savedWeaponpile
    local savedFoodpile
    local savedStockpile
    local savedFinder
    local savedJobController
    local savedCampfire
    local savedPlaySpeech
    local savedPlaySfx
    local savedDt
    local savedTaxController
    local savedAleController
    local savedReligionController
    local savedCampfireFloatPop
    local savedBuildingManager

    before_each(function()
        savedWeaponpile = _G.weaponpile
        savedFoodpile = _G.foodpile
        savedStockpile = _G.stockpile
        savedFinder = _G.finder
        savedJobController = _G.JobController
        savedCampfire = _G.campfire
        savedPlaySpeech = _G.playSpeech
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedTaxController = _G.TaxController
        savedAleController = _G.AleController
        savedReligionController = _G.ReligionController
        savedCampfireFloatPop = _G.campfireFloatPop
        savedBuildingManager = _G.BuildingManager

        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSpeech = function() end
        _G.playSfx = function() end
        _G.state.gold = 0
        _G.state.population = 10
        _G.state.popularity = 50
        _G.state.gameTime = 0
        for _, v in pairs(WEAPON) do
            _G.state.weapons[v] = 0
        end
        for _, v in pairs(FOOD) do
            _G.state.food[v] = 0
        end
        _G.campfire = { peasants = 5, maxPeasants = 20 }
        _G.BuildingManager:initialize()
        PopularityController:initialize()
        RationController:initialize()
    end)

    after_each(function()
        _G.weaponpile = savedWeaponpile
        _G.foodpile = savedFoodpile
        _G.stockpile = savedStockpile
        _G.finder = savedFinder
        _G.JobController = savedJobController
        _G.campfire = savedCampfire
        _G.playSpeech = savedPlaySpeech
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        _G.TaxController = savedTaxController
        _G.AleController = savedAleController
        _G.ReligionController = savedReligionController
        _G.campfireFloatPop = savedCampfireFloatPop
        _G.BuildingManager = savedBuildingManager
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Armoury and Barracks recruitment", function()
        it("uses a single UNIT_COSTS source of truth with Pikeman requiring pike + shield", function()
            local ok, recruitment = pcall(require, "states.ui.barracks.units_recruitment")
            assert.is_true(ok)
            local costs = recruitment.UNIT_COSTS
            assert.are.equal(12, costs.Archer.gold)
            assert.are.equal(8, costs.Spearman.gold)
            assert.are.equal(20, costs.Pikeman.gold)
            assert.are.equal(40, costs.Swordsman.gold)
            assert.are.same({ WEAPON.pike, WEAPON.shield }, costs.Pikeman.weapons)
            assert.is_true(costs.Knight.requiresHorse)
        end)

        it("allows recruitment with exact gold and consumes pike + shield for Pikeman", function()
            local recruitment = require("states.ui.barracks.units_recruitment")
            local made = {}
            _G.JobController = {
                unlimitedWorkers = false,
                makeSoldier = function(_, soldierType)
                    made[#made + 1] = soldierType
                end,
            }
            _G.weaponpile = createFakeWeaponPile()

            _G.state.gold = 20
            _G.state.weapons[WEAPON.pike] = 1
            _G.state.weapons[WEAPON.shield] = 1
            _G.state.weapons[WEAPON.leatherArmor] = 2

            assert.is_true(recruitment.canRecruit("Pikeman"))
            assert.is_true(recruitment.tryRecruit("Pikeman"))
            assert.are.equal(0, _G.state.gold)
            assert.are.equal(0, _G.state.weapons[WEAPON.pike])
            assert.are.equal(0, _G.state.weapons[WEAPON.shield])
            assert.are.equal(2, _G.state.weapons[WEAPON.leatherArmor])
            assert.are.same({ "Pikeman" }, made)

            -- Exact gold for Spearman (8g)
            _G.state.gold = 8
            _G.state.weapons[WEAPON.spear] = 1
            assert.is_true(recruitment.tryRecruit("Spearman"))
            assert.are.equal(0, _G.state.gold)
            assert.are.equal(0, _G.state.weapons[WEAPON.spear])

            -- Knight requires a horse from a Stable
            _G.state.gold = 100
            _G.state.weapons[WEAPON.sword] = 5
            _G.state.weapons[WEAPON.shield] = 5
            assert.is_false(recruitment.canRecruit("Knight"))
            assert.is_false(recruitment.tryRecruit("Knight"))
            assert.are.equal(100, _G.state.gold)
            assert.are.equal(5, _G.state.weapons[WEAPON.sword])
            assert.are.equal(5, _G.state.weapons[WEAPON.shield])

            -- Stable placement is now enabled
            local buildings = require("objects.buildings")
            assert.is_true(buildings.Stable:specialRequirements(10, 10))
        end)

        it("tracks Stable horse breeding, save/load defaults, and atomic Knight recruitment", function()
            local recruitment = require("states.ui.barracks.units_recruitment")
            local UnitStats = require("objects.Combat.UnitStats")
            local made = {}
            local failMakeSoldier = false
            _G.JobController = {
                unlimitedWorkers = false,
                makeSoldier = function(_, soldierType)
                    if failMakeSoldier then
                        return false
                    end
                    made[#made + 1] = soldierType
                    return true
                end,
            }
            _G.weaponpile = createFakeWeaponPile()

            local stable = Stable:new(10, 10)
            _G.BuildingManager:add(stable)
            assert.are.equal(0, stable:getAvailableHorses())
            assert.are.equal(4, stable.maxHorses)

            -- Breeding advances with dt and caps at maxHorses (4)
            stable:update(Stable.static.BREED_INTERVAL)
            assert.are.equal(1, stable:getAvailableHorses())
            stable:update(Stable.static.BREED_INTERVAL * 10)
            assert.are.equal(4, stable:getAvailableHorses())
            assert.are.equal(0, stable.breedTimer)

            -- Legacy load defaults horse fields safely
            local legacyData = stable:serialize()
            legacyData.horses = nil
            legacyData.maxHorses = nil
            legacyData.breedTimer = nil
            local legacyRestored = Stable:allocate()
            legacyRestored:load(legacyData)
            assert.are.equal(0, legacyRestored:getAvailableHorses())
            assert.are.equal(4, legacyRestored.maxHorses)
            assert.are.equal(0, legacyRestored.breedTimer)

            -- Round-trip preserves horses and breedTimer
            assert.is_true(stable:takeHorse())
            assert.are.equal(3, stable:getAvailableHorses())
            stable:update(7)
            local serial = bitser.loads(bitser.dumps(stable:serialize()))
            local restored = Stable:allocate()
            restored:load(serial)
            assert.are.equal(3, restored:getAvailableHorses())
            assert.are.equal(4, restored.maxHorses)
            assert.are.equal(7, restored.breedTimer)

            -- Knight fails atomically when gold is short (does not consume horse/weapons)
            _G.state.gold = 39
            _G.state.weapons[WEAPON.sword] = 2
            _G.state.weapons[WEAPON.shield] = 2
            _G.campfire.peasants = 2
            assert.is_false(recruitment.tryRecruit("Knight"))
            assert.are.equal(39, _G.state.gold)
            assert.are.equal(2, _G.state.weapons[WEAPON.sword])
            assert.are.equal(2, _G.state.weapons[WEAPON.shield])
            assert.are.equal(3, stable:getAvailableHorses())

            -- Knight rolls back horse, weapons, and gold when makeSoldier returns false
            _G.state.gold = 40
            failMakeSoldier = true
            assert.is_false(recruitment.tryRecruit("Knight"))
            assert.are.equal(40, _G.state.gold)
            assert.are.equal(2, _G.state.weapons[WEAPON.sword])
            assert.are.equal(2, _G.state.weapons[WEAPON.shield])
            assert.are.equal(3, stable:getAvailableHorses())

            -- Knight succeeds atomically with exact gold, sword, shield, horse, peasant
            failMakeSoldier = false
            assert.is_true(recruitment.canRecruit("Knight"))
            assert.is_true(recruitment.tryRecruit("Knight"))
            assert.are.equal(0, _G.state.gold)
            assert.are.equal(1, _G.state.weapons[WEAPON.sword])
            assert.are.equal(1, _G.state.weapons[WEAPON.shield])
            assert.are.equal(2, stable:getAvailableHorses())
            assert.are.same({ "Knight" }, made)

            -- Verify Knight unit instantiates with registered UnitStats
            local knightUnit = Knight:new(20, 20, Factions.PLAYER)
            assert.are.equal(UnitStats.Knight.maxHealth, knightUnit.maxHealth)
            assert.are.equal(UnitStats.Knight.meleeDamage, knightUnit.meleeDamage)
        end)

        it("fails atomically when gold, peasants, or weapons are missing or weapon take fails", function()
            local recruitment = require("states.ui.barracks.units_recruitment")
            local made = {}
            _G.JobController = {
                unlimitedWorkers = false,
                makeSoldier = function(_, soldierType)
                    made[#made + 1] = soldierType
                end,
            }
            _G.weaponpile = createFakeWeaponPile()

            -- Missing second weapon (shield)
            _G.state.gold = 50
            _G.state.weapons[WEAPON.pike] = 1
            _G.state.weapons[WEAPON.shield] = 0
            assert.is_false(recruitment.tryRecruit("Pikeman"))
            assert.are.equal(50, _G.state.gold)
            assert.are.equal(1, _G.state.weapons[WEAPON.pike])
            assert.are.equal(0, #_G.weaponpile.takeCalls)

            -- Insufficient gold (1 less than exact cost)
            _G.state.gold = 19
            _G.state.weapons[WEAPON.shield] = 1
            assert.is_false(recruitment.tryRecruit("Pikeman"))
            assert.are.equal(19, _G.state.gold)
            assert.are.equal(1, _G.state.weapons[WEAPON.pike])
            assert.are.equal(1, _G.state.weapons[WEAPON.shield])

            -- No peasants
            _G.state.gold = 20
            _G.campfire.peasants = 0
            assert.is_false(recruitment.tryRecruit("Pikeman"))
            assert.are.equal(20, _G.state.gold)
            assert.are.equal(1, _G.state.weapons[WEAPON.pike])
            assert.are.equal(1, _G.state.weapons[WEAPON.shield])

            -- Mid-transaction failure rolls back first weapon
            _G.campfire.peasants = 5
            _G.weaponpile.failOnCall = 2
            assert.is_false(recruitment.tryRecruit("Pikeman"))
            assert.are.equal(20, _G.state.gold)
            assert.are.equal(1, _G.state.weapons[WEAPON.pike])
            assert.are.equal(1, _G.state.weapons[WEAPON.shield])
            assert.are.same({ WEAPON.pike }, _G.weaponpile.storeCalls)
            assert.are.equal(0, #made)
        end)

        it("binds Armoury metal armor stock to WEAPON.shield", function()
            local armoury = require("states.ui.armoury.armoury_ui")
            _G.state.weapons[WEAPON.shield] = 7
            armoury.DisplayCurrentStock()

            local foundSeven = false
            local loveframes = require("libraries.loveframes")
            local states = require("states.ui.states")
            for _, obj in ipairs(loveframes.base.children) do
                if obj.state == states.STATE_ARMOURY and obj.GetText then
                    local txt = obj:GetText()
                    if tostring(txt) == "7" then
                        foundSeven = true
                        break
                    end
                end
            end
            assert.is_true(foundSeven)
        end)
    end)

    describe("Fear Factor buildings, PopularityController, and hooks", function()
        it("creates, counts, and round-trips Gallows and Gibbet", function()
            local gallows = Gallows:new(10, 10)
            local gibbet = Gibbet:new(14, 10)
            _G.BuildingManager:add(gallows)
            _G.BuildingManager:add(gibbet)

            assert.is_true(Gallows.DESTRUCTIBLE)
            assert.is_true(Gibbet.DESTRUCTIBLE)
            assert.are.equal(2, Gallows.WIDTH)
            assert.are.equal(2, Gibbet.WIDTH)
            assert.are.equal(2, _G.BuildingManager:getCountOfNegativeBuildings())

            local gData = bitser.loads(bitser.dumps(gallows:serialize()))
            local restoredGallows = Gallows:deserialize(gData)
            assert.are.equal(10, restoredGallows.gx)
            assert.are.equal(10, restoredGallows.gy)

            local bData = bitser.loads(bitser.dumps(gibbet:serialize()))
            local restoredGibbet = Gibbet:deserialize(bData)
            assert.are.equal(14, restoredGibbet.gx)
            assert.are.equal(10, restoredGibbet.gy)
        end)

        it("round-trips Gallows and Gibbet through State without duplicating aliases and blocks walkability until destroyed",
            function()
            local savedStart = _G.BuildController.start
            _G.BuildController.start = true
            local gallows = Gallows:new(10, 10)
            local gibbet = Gibbet:new(14, 10)
            _G.BuildingManager:add(gallows)
            _G.BuildingManager:add(gibbet)

            for xx = 0, 1 do
                for yy = 0, 1 do
                    assert.are.equal(1, _G.state.map:getWalkable(10 + xx, 10 + yy))
                    assert.are.equal(1, _G.state.map:getWalkable(14 + xx, 10 + yy))
                end
            end

            local saved = bitser.loads(bitser.dumps(_G.state:serialize()))
            _G.BuildController.start = savedStart
            local oldState = _G.state
            _G.state = State:new()
            _G.state.newGame = true
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            _G.state:deserialize(saved)
            oldState:cleanupPathfindingThreads()

            for _, origin in ipairs({ { 10, 10, "Gallows", "GallowsAlias" }, { 14, 10, "Gibbet", "GibbetAlias" } }) do
                local gx, gy, mainName, aliasName = origin[1], origin[2], origin[3], origin[4]
                for xx = 0, 1 do
                    for yy = 0, 1 do
                        local objs = _G.allObjectsFromSubclassAtGlobal(gx + xx, gy + yy, Structure)
                        assert.are.equal(1, #objs)
                        if xx == 0 and yy == 0 then
                            assert.are.equal(mainName, objs[1].class.name)
                            assert.is_true(objs[1].animated)
                            assert.is_not_nil(objs[1].animation)
                        else
                            assert.are.equal(aliasName, objs[1].class.name)
                        end
                        assert.are.equal(1, _G.state.map:getWalkable(gx + xx, gy + yy))
                    end
                end
            end

            _G.DestructionController:destroyAtLocation(10, 10, false, false, true)
            _G.DestructionController:destroyAtLocation(14, 10, false, false, true)
            for xx = 0, 1 do
                for yy = 0, 1 do
                    assert.are.equal(0, _G.state.map:getWalkable(10 + xx, 10 + yy))
                    assert.are.equal(0, _G.state.map:getWalkable(14 + xx, 10 + yy))
                end
            end
        end)

        it("restores Gallows and Gibbet walkability on deserialize for legacy saves", function()
            local gallows = Gallows:new(10, 10)
            local gibbet = Gibbet:new(14, 10)
            local gData = bitser.loads(bitser.dumps(gallows:serialize()))
            local bData = bitser.loads(bitser.dumps(gibbet:serialize()))

            for xx = 0, 1 do
                for yy = 0, 1 do
                    _G.state.map:setWalkable(10 + xx, 10 + yy, 0)
                    _G.state.map:setWalkable(14 + xx, 10 + yy, 0)
                end
            end

            Gallows:deserialize(gData)
            Gibbet:deserialize(bData)

            for xx = 0, 1 do
                for yy = 0, 1 do
                    assert.are.equal(1, _G.state.map:getWalkable(10 + xx, 10 + yy))
                    assert.are.equal(1, _G.state.map:getWalkable(14 + xx, 10 + yy))
                end
            end
        end)

        it("clamps fearFactor to [-5, +5] and computes productivity and combat multipliers", function()
            local posCount = 0
            local negCount = 0
            _G.BuildingManager = {
                getCountOfPositiveBuildings = function() return posCount end,
                getCountOfNegativeBuildings = function() return negCount end,
            }
            _G.state.population = 10

            -- Neutral
            posCount, negCount = 2, 2
            assert.are.equal(0, PopularityController:calculateFearFactor())
            assert.are.equal(1.0, PopularityController:getProductivityMultiplier())
            assert.are.equal(1.0, PopularityController:getCombatStrengthMultiplier())

            -- Good clamped to +5
            posCount, negCount = 9, 0
            assert.are.equal(5, PopularityController:calculateFearFactor())
            assert.is_near(0.75, PopularityController:getProductivityMultiplier(), 1e-6)
            assert.is_near(1.25, PopularityController:getCombatStrengthMultiplier(), 1e-6)

            -- Population penalty for positive buildings
            _G.state.population = 33 -- ceil(33/16) - 1 = 2 penalty
            posCount, negCount = 5, 0
            assert.are.equal(3, PopularityController:calculateFearFactor())
            assert.is_near(0.85, PopularityController:getProductivityMultiplier(), 1e-6)
            assert.is_near(1.15, PopularityController:getCombatStrengthMultiplier(), 1e-6)

            -- Bad clamped to -5
            posCount, negCount = 0, 8
            assert.are.equal(-5, PopularityController:calculateFearFactor())
            assert.is_near(1.50, PopularityController:getProductivityMultiplier(), 1e-6)
            assert.is_near(0.75, PopularityController:getCombatStrengthMultiplier(), 1e-6)

            -- Bad -2
            posCount, negCount = 1, 3
            assert.are.equal(-2, PopularityController:calculateFearFactor())
            assert.is_near(1.20, PopularityController:getProductivityMultiplier(), 1e-6)
            assert.is_near(0.90, PopularityController:getCombatStrengthMultiplier(), 1e-6)
        end)

        it("applies fearFactor in PopularityController:update and defaults on deserialize", function()
            _G.BuildingManager = {
                getCountOfPositiveBuildings = function() return 0 end,
                getCountOfNegativeBuildings = function() return 3 end,
            }
            _G.TaxController = { getMoodFactor = function() return 0 end }
            _G.AleController = { getAleCoverageStats = function() return 0, 0 end }
            _G.ReligionController = { getCoverageStats = function() return 0, 0 end }
            _G.campfireFloatPop = { updateSpeed = function() end }
            RationController.recentConsumedFoods = { FOOD.apples }
            RationController.previousConsumedFoods = 1
            RationController.consumedFoodsMood = 0
            RationController.moodFoodFactor = 0

            _G.state.popularity = 50
            PopularityController.timer = PopularityController.class.POPULARITY_INTERVAL
            PopularityController:update()

            assert.are.equal(-3, PopularityController.effects.fearFactor)
            assert.are.equal(-3, PopularityController.effects.positiveBuildings)
            assert.are.equal(47, _G.state.popularity)

            PopularityController:deserialize({ moodFoodFactor = 0, moodTaxFactor = 0 })
            assert.are.equal(0, PopularityController.fearFactor)
            assert.are.equal(0, PopularityController.effects.fearFactor)
        end)

        it("scales player Soldier damage and Structure:animateProduction dt", function()
            local posCount = 4
            local negCount = 0
            _G.BuildingManager = {
                getCountOfPositiveBuildings = function() return posCount end,
                getCountOfNegativeBuildings = function() return negCount end,
            }
            _G.state.population = 10

            local playerSoldier = Swordsman:new(10, 10, Factions.PLAYER)
            local enemySoldier = Swordsman:new(12, 10, Factions.ENEMY)
            -- fear = +4 -> combat = 1.20, productivity = 0.80
            assert.is_near(24, playerSoldier:getEffectiveDamage(20), 1e-6)
            assert.are.equal(20, enemySoldier:getEffectiveDamage(20))

            local capturedDt
            local dummyStructure = setmetatable({}, { __index = Structure })
            local origAnimate = Structure.animate
            Structure.animate = function(_, dt)
                capturedDt = dt
            end
            local ok, err = pcall(function()
                dummyStructure:animateProduction(1.0, true)
                assert.is_near(0.80, capturedDt, 1e-6)

                posCount, negCount = 0, 4 -- fear = -4 -> combat = 0.80, productivity = 1.40
                assert.is_near(16, playerSoldier:getEffectiveDamage(20), 1e-6)
                assert.are.equal(20, enemySoldier:getEffectiveDamage(20))
                dummyStructure:animateProduction(1.0, true)
                assert.is_near(1.40, capturedDt, 1e-6)
            end)
            Structure.animate = origAnimate
            if not ok then error(err) end
        end)

        it("scales WheatFarmPlant, HopsFarmPlant, and OrchardFarmer work rate with Fear Factor", function()
            assert.is_not_nil(WheatFarm)
            assert.is_not_nil(HopsFarm)
            local WheatFarmPlant = _G.getClassByName("WheatFarmPlant")
            local HopsFarmPlant = _G.getClassByName("HopsFarmPlant")
            local posCount = 0
            local negCount = 0
            _G.BuildingManager = {
                getCountOfPositiveBuildings = function() return posCount end,
                getCountOfNegativeBuildings = function() return negCount end,
            }
            _G.state.population = 10

            local wheatParent = {
                availablePlantTiles = 0,
                tilesSowed = 0,
                tilesFullyGrown = 0,
                state = 2,
                gx = 20,
                gy = 20,
                cx = 0,
                cy = 0,
                i = 0,
                o = 0,
                class = { WIDTH = 3, LENGTH = 3, HEIGHT = 14 },
            }
            local wheatPlant = WheatFarmPlant:new(20, 20, wheatParent)
            wheatParent.tilesSowed = wheatParent.availablePlantTiles
            wheatPlant.state = 1
            wheatPlant.startedGrowing = true

            local hopsParent = {
                availablePlantTiles = 0,
                tilesSowed = 0,
                tilesFullyGrown = 0,
                state = 2,
                gx = 22,
                gy = 20,
                cx = 0,
                cy = 0,
                i = 0,
                o = 0,
                class = { WIDTH = 3, LENGTH = 3, HEIGHT = 14 },
            }
            local hopsPlant = HopsFarmPlant:new(22, 20, hopsParent, true)
            hopsParent.tilesSowed = hopsParent.availablePlantTiles
            hopsPlant.state = 1
            hopsPlant.startedGrowing = true

            -- Negative fear (-5): 1.5x faster
            posCount, negCount = 0, 5
            wheatPlant.wheatMatureCounter = 0
            hopsPlant.hopsMatureCounter = 0
            wheatPlant:update(1.0)
            hopsPlant:update(1.0)
            assert.is_near(1.5, wheatPlant.wheatMatureCounter, 1e-6)
            assert.is_near(1.5, hopsPlant.hopsMatureCounter, 1e-6)

            -- Positive fear (+5): 0.75x slower
            posCount, negCount = 5, 0
            wheatPlant.wheatMatureCounter = 0
            hopsPlant.hopsMatureCounter = 0
            wheatPlant:update(1.0)
            hopsPlant:update(1.0)
            assert.is_near(0.75, wheatPlant.wheatMatureCounter, 1e-6)
            assert.is_near(0.75, hopsPlant.hopsMatureCounter, 1e-6)

            -- OrchardFarmer working animation scales with productivity multiplier
            local farmer = OrchardFarmer:new(24, 20, "OrchardFarmer")
            farmer.state = "Working"
            local animDt
            local realAnim = farmer.animation
            local origUpdate = realAnim.update
            realAnim.update = function(self, dt)
                animDt = dt
                return origUpdate(self, dt)
            end
            _G.dt = 1.0
            posCount, negCount = 0, 5
            farmer:animate()
            assert.is_near(1.5, animDt, 1e-6)
            assert.is_near(1.0, _G.dt, 1e-6)

            posCount, negCount = 5, 0
            farmer:animate()
            assert.is_near(0.75, animDt, 1e-6)
            assert.is_near(1.0, _G.dt, 1e-6)
        end)
    end)

    describe("RationController food variety and starvation", function()
        local function setupFakeFoodpile()
            _G.foodpile = {
                taken = {},
                take = function(self, foodType, amount)
                    amount = amount or 1
                    if (_G.state.food[foodType] or 0) < amount then
                        return false
                    end
                    _G.state.food[foodType] = _G.state.food[foodType] - amount
                    self.taken[#self.taken + 1] = foodType
                    return true
                end,
            }
        end

        it("grants no variety bonus from mere granary presence before food is actually eaten", function()
            setupFakeFoodpile()
            _G.state.food[FOOD.apples] = 5
            _G.state.food[FOOD.bread] = 5
            _G.state.food[FOOD.cheese] = 5
            _G.state.food[FOOD.meat] = 5

            RationController.timer = 0
            _G.dt = 0.1
            RationController:update()

            assert.are.equal(0, #_G.foodpile.taken)
            assert.are.equal(0, RationController.consumedFoodsMood)
            assert.are.equal(0, RationController:getConsumedFoodVarietyCount())
        end)

        it("tracks actually eaten food types across cycles and resets to 0 on starvation", function()
            setupFakeFoodpile()
            _G.state.food[FOOD.apples] = 5
            _G.state.food[FOOD.bread] = 5
            _G.state.food[FOOD.cheese] = 5
            _G.state.food[FOOD.meat] = 5

            local expectedMoods = { 0, 1, 3, 5 }
            for cycle = 1, 4 do
                RationController.timer = 100
                RationController:update()
                assert.are.equal(cycle, RationController:getConsumedFoodVarietyCount())
                assert.are.equal(expectedMoods[cycle], RationController.consumedFoodsMood)
            end

            -- Serialization round-trip preserves recentConsumedFoods
            local saved = bitser.loads(bitser.dumps(RationController:serialize()))
            RationController:initialize()
            RationController:deserialize(saved)
            assert.are.equal(4, RationController:getConsumedFoodVarietyCount())
            assert.are.equal(5, RationController.consumedFoodsMood)

            -- Empty granary -> starvation resets consumedFoodsMood to 0
            for _, foodType in pairs(FOOD) do
                _G.state.food[foodType] = 0
            end
            RationController.timer = 100
            RationController:update()
            assert.are.equal(0, RationController.consumedFoodsMood)
            assert.are.equal(0, RationController.previousConsumedFoods)
            assert.are.equal(0, RationController:getConsumedFoodVarietyCount())
            assert.are.equal(RationController.class.MOOD_LEVELS.NoRations, RationController:getMoodLevel())
        end)

        it("decays variety bonus when only one food type remains available", function()
            setupFakeFoodpile()
            _G.state.food[FOOD.apples] = 10
            _G.state.food[FOOD.bread] = 1
            _G.state.food[FOOD.cheese] = 0
            _G.state.food[FOOD.meat] = 0

            -- Eat apples and bread
            RationController.timer = 100
            RationController:update()
            RationController.timer = 100
            RationController:update()
            assert.are.equal(2, RationController:getConsumedFoodVarietyCount())
            assert.are.equal(1, RationController.consumedFoodsMood)

            -- Bread is now gone; eat only apples for a full window
            for _ = 1, RationController.class.RECENT_FOOD_WINDOW do
                RationController.timer = 100
                RationController:update()
            end
            assert.are.equal(1, RationController:getConsumedFoodVarietyCount())
            assert.are.equal(0, RationController.consumedFoodsMood)
        end)

        it("clears stale variety bonus when switching to NoRations", function()
            local savedScribe = _G.ScribeController
            _G.ScribeController = {
                triggerUnhappyEvent = function() end,
                triggerHappyEvent = function() end,
            }
            RationController.recentConsumedFoods = { FOOD.apples, FOOD.bread, FOOD.cheese }
            RationController.consumedFoodsMood = 3
            RationController.previousConsumedFoods = 3

            RationController:setRationLevel("NoRations")
            assert.are.equal(0, #RationController.recentConsumedFoods)
            assert.are.equal(0, RationController.consumedFoodsMood)
            assert.are.equal(0, RationController.previousConsumedFoods)
            assert.are.equal(0, RationController:getConsumedFoodVarietyCount())

            RationController:setRationLevel("NormalRations")
            assert.are.equal(0, RationController.consumedFoodsMood)
            assert.are.equal(0, RationController:getConsumedFoodVarietyCount())
            _G.ScribeController = savedScribe
        end)
    end)

    describe("Structure:findExitPointTo unreachable storage warnings", function()
        local warnings
        local onWarning

        before_each(function()
            warnings = {}
            onWarning = function(storageType, source, reason)
                warnings[#warnings + 1] = {
                    storageType = storageType,
                    source = source,
                    reason = reason,
                }
            end
            _G.bus.on(Events.OnStorageUnreachable, onWarning)
            _G.stockpile = { nodeList = {} }
            _G.foodpile = { nodeList = {} }
            _G.weaponpile = { nodeList = {} }
        end)

        after_each(function()
            _G.bus.off(Events.OnStorageUnreachable, onWarning)
        end)

        local function makeTestStructure()
            local s = setmetatable({
                gx = 5,
                gy = 5,
                class = { WIDTH = 2, LENGTH = 2 },
                spawnpointGX = 0,
                spawnpointGY = 0,
            }, { __index = Structure })
            return s
        end

        it("emits missing storage warnings with throttling per storage type", function()
            local s = makeTestStructure()
            local cbResults = {}
            local cb = function(found) cbResults[#cbResults + 1] = found end

            _G.state.gameTime = 1
            s:findExitPointTo("Stockpile", cb)
            s:findExitPointTo("Stockpile", cb) -- throttled
            s:findExitPointTo("Granary", cb)   -- different storage type emits
            assert.are.same({ false, false, false }, cbResults)
            assert.are.equal(2, #warnings)
            assert.are.equal("Stockpile", warnings[1].storageType)
            assert.are.equal("missing", warnings[1].reason)
            assert.are.equal("Granary", warnings[2].storageType)
            assert.are.equal("missing", warnings[2].reason)

            _G.state.gameTime = 12 -- past 10s throttle
            s:findExitPointTo("Stockpile", cb)
            assert.are.equal(3, #warnings)
            assert.are.equal("Stockpile", warnings[3].storageType)
        end)

        it("emits unreachable warning when pathfinding fails for Armoury", function()
            _G.weaponpile = { nodeList = { { gx = 20, gy = 20 } } }
            _G.finder = {
                requestPathToMultipleGoalsWithWalkableTargetArea = function(_, _, _, _, _, callback)
                    callback(nil)
                end,
            }
            local s = makeTestStructure()
            local foundFlag
            _G.state.gameTime = 5
            s:findExitPointTo("Armoury", function(found) foundFlag = found end)
            assert.is_false(foundFlag)
            assert.are.equal(-1, s.spawnpointGX)
            assert.are.equal(-1, s.spawnpointGY)
            assert.are.equal(1, #warnings)
            assert.are.equal("Armoury", warnings[1].storageType)
            assert.are.equal("unreachable", warnings[1].reason)
        end)
    end)

    describe("Healer periodic healing", function()
        it("heals injured nearby player Soldiers and Lord up to maxHealth every 3s", function()
            local healer = Healer:new(10, 10, "Healer")
            healer.state = "Going to heal"
            healer.pathState = "none"

            local injuredSoldier = Swordsman:new(12, 10, Factions.PLAYER) -- dist 2
            injuredSoldier.health = injuredSoldier.maxHealth - 10
            local almostFullLord = Lord:new(10, 14, Factions.PLAYER) -- dist 4 (boundary inclusive)
            almostFullLord.health = almostFullLord.maxHealth - 2
            local fullArcher = Archer:new(11, 11, Factions.PLAYER)
            local farSoldier = Swordsman:new(15, 10, Factions.PLAYER) -- dist 5 (outside radius)
            farSoldier.health = 10
            local enemySoldier = Swordsman:new(11, 10, Factions.ENEMY)
            enemySoldier.health = 10

            -- Before 3s: no healing
            assert.are.equal(0, healer:healNearbyUnits(2.5))
            assert.are.equal(injuredSoldier.maxHealth - 10, injuredSoldier.health)

            -- Crossing 3s: heals injured nearby player units only
            assert.are.equal(2, healer:healNearbyUnits(0.6))
            assert.are.equal(injuredSoldier.maxHealth - 5, injuredSoldier.health)
            assert.are.equal(almostFullLord.maxHealth, almostFullLord.health)
            assert.are.equal(fullArcher.maxHealth, fullArcher.health)
            assert.are.equal(10, farSoldier.health)
            assert.are.equal(10, enemySoldier.health)
        end)

        it("does not heal while inside workplace or searching for a job", function()
            local healer = Healer:new(10, 10, "Healer")
            local injured = Swordsman:new(11, 10, Factions.PLAYER)
            injured.health = 10

            healer.state = "Working in workplace"
            healer:update(5)
            assert.are.equal(10, injured.health)

            healer.state = "Find a job"
            _G.JobController = { findJob = function() end }
            healer:update(5)
            assert.are.equal(10, injured.health)
        end)

        it("persists healTimer across serialize and deserialize", function()
            local healer = Healer:new(10, 10, "Healer")
            healer.healTimer = 1.75
            local data = bitser.loads(bitser.dumps(healer:serialize()))
            local restored = Healer:allocate()
            restored.getRandomBuildingInArea = function() end
            restored:load(data)
            assert.is_near(1.75, restored.healTimer, 1e-6)
        end)
    end)

    describe("Tanner leather armor production chain", function()
        it("registers TannerWorkshop in buildings and JobController and requires an Armoury", function()
            local buildings = require("objects.buildings")
            local spec = buildings.TannerWorkshop
            assert.is_table(spec)
            assert.are.equal(4, spec.w)
            assert.are.equal(4, spec.h)
            assert.is_table(_G.JobController.list.Tanner)

            local armouryCount = 0
            local origBM = _G.BuildingManager
            _G.BuildingManager = {
                count = function(_, name)
                    return name == "Armoury" and armouryCount or 0
                end
            }
            local ok, err = pcall(function()
                assert.is_falsy((spec:specialRequirements(10, 10)))
                armouryCount = 1
                assert.is_true(spec:specialRequirements(10, 10))
            end)
            _G.BuildingManager = origBM
            if not ok then error(err) end
        end)

        it("takes cows from DairyFarm without lowering human population and resets milking safely", function()
            local DairyFarm = require("objects.Structures.DairyFarm")
            local Cow = require("objects.Units.Cow")
            local origBM = _G.BuildingManager
            local origJob = _G.JobController
            _G.JobController = { add = function() end, remove = function() end }
            _G.BuildingManager = { add = function() end, remove = function() end }

            local ok, err = pcall(function()
                _G.state.population = 10
                local farm = DairyFarm:new(20, 20)
                local cow1 = Cow:new(25, 23)
                local cow2 = Cow:new(22, 25)
                local cow3 = Cow:new(25, 25)
                farm.cowBreed.cowOne = cow1
                farm.cowBreed.cowTwo = cow2
                farm.cowBreed.cowThree = cow3
                farm.cowCounter = 3

                -- Simulate active milking when a tanner harvests a cow
                farm.cowMilking.animated = true
                farm.cowMilkingFarmer.animated = true
                farm.worker = { state = "Working" }

                assert.is_true(farm:hasAvailableCow())
                assert.is_true(farm:takeCow())
                assert.are.equal(2, farm.cowCounter)
                assert.is_true(cow3.toBeDeleted)
                assert.is_nil(farm.cowBreed.cowThree)
                assert.are.equal(10, _G.state.population)
                assert.is_false(farm.cowMilking.animated)
                assert.is_false(farm.cowMilkingFarmer.animated)
                assert.are.equal("Waiting", farm.worker.state)

                assert.is_true(farm:takeCow())
                assert.is_true(farm:takeCow())
                assert.are.equal(0, farm.cowCounter)
                assert.is_false(farm:hasAvailableCow())
                assert.is_false(farm:takeCow())
                assert.are.equal(10, _G.state.population)

                farm.worker = nil
                farm:destroy()
            end)
            _G.BuildingManager = origBM
            _G.JobController = origJob
            if not ok then error(err) end
        end)

        it("completes the DairyFarm -> Tanner -> TannerWorkshop -> Armoury leatherArmor loop and round-trips state",
            function()
                local DairyFarm = require("objects.Structures.DairyFarm")
                local TannerWorkshop = require("objects.Structures.TannerWorkshop")
                local Tanner = require("objects.Units.Tanner")
                local Cow = require("objects.Units.Cow")

                local origBM = _G.BuildingManager
                local origJob = _G.JobController
                local farms = {}
                _G.JobController = { add = function() end, remove = function() end, findJob = function() end }
                _G.BuildingManager = {
                    add = function() end,
                    remove = function() end,
                    getCountOfPositiveBuildings = function() return 0 end,
                    getCountOfNegativeBuildings = function() return 0 end,
                    getPlayerBuildings = function(_, cls)
                        local name = type(cls) == "string" and cls or cls.name
                        if name == "DairyFarm" then return farms end
                        return {}
                    end
                }

                local ok, err = pcall(function()
                    local wp = createFakeWeaponPile()
                    wp.nodeList = { { gx = 30, gy = 30 } }
                    _G.weaponpile = wp

                    local farm = DairyFarm:new(10, 10)
                    farm.cowBreed.cowOne = Cow:new(15, 13)
                    farm.cowCounter = 1
                    farms[1] = farm

                    local workshop = TannerWorkshop:new(20, 20)
                    local tanner = Tanner:new(20, 24, "Tanner")
                    workshop:join(tanner)

                    -- Worker with no cows waits; with cow available, targets farm and harvests hide
                    tanner.targetFarm = farm
                    tanner.state = "Going to dairy farm"
                    tanner.nd = { { 11, 14 } }
                    tanner.path = { { 11, 14 } }
                    tanner.count = 1
                    tanner.waypointX = 11.5
                    tanner.waypointY = 14.5
                    tanner.gx = 11.5
                    tanner.gy = 14.5
                    tanner.reachedWaypoint = function() return true end
                    tanner.reachedPathEnd = function() return true end
                    tanner:update()
                    assert.are.equal("Go to workplace with HIDE", tanner.state)
                    assert.are.equal(0, farm.cowCounter)

                    -- Worker delivers hide to workshop -> starts crafting stage 1
                    tanner.state = "Going to workplace with HIDE"
                    tanner.jobUpdate = function() end
                    workshop:work(tanner)
                    assert.is_true(workshop.working)
                    assert.is_true(workshop.leatherCrafting.animated)
                    assert.are.equal("Tanning_1", workshop.leatherCrafting.animation.animationIdentifier)

                    -- Round-trip workshop + crafting child serialization while active
                    local serialData = bitser.loads(bitser.dumps({
                        workshop = workshop:serialize(),
                        crafting = workshop.leatherCrafting:serialize(),
                    }))
                    assert.are.equal("Tanning_1", serialData.crafting.animation.animationIdentifier)

                    -- Advance crafting callbacks through stages 1 -> 2 -> 3 -> Armoury delivery
                    workshop.leatherCrafting:craftCallback_1()()
                    assert.are.equal("Tanning_2", workshop.leatherCrafting.animation.animationIdentifier)
                    workshop.leatherCrafting:craftCallback_2()()
                    assert.are.equal("Tanning_3", workshop.leatherCrafting.animation.animationIdentifier)

                    local origFindExit = workshop.findExitPointTo
                    workshop.findExitPointTo = function(self, storageType, cb)
                        assert.are.equal("Armoury", storageType)
                        self.spawnpointGX = self.gx
                        self.spawnpointGY = self.gy + 4
                        cb(true)
                    end
                    workshop.leatherCrafting:craftCallback_3()()
                    workshop.findExitPointTo = origFindExit
                    assert.is_false(workshop.working)
                    assert.are.equal("Go to armoury", tanner.state)

                    -- Deliver leatherArmor into Armoury weaponpile
                    tanner.state = "Going to armoury"
                    tanner:update()
                    assert.are.equal(1, _G.state.weapons[WEAPON.leatherArmor])
                    assert.are.same({ WEAPON.leatherArmor }, wp.storeCalls)
                    assert.are.equal("Go to dairy farm", tanner.state)

                    -- Serialize/deserialize Tanner safely with nil targetFarm (legacy save compat)
                    local tData = bitser.loads(bitser.dumps(tanner:serialize()))
                    tData.targetFarm = nil
                    local restoredTanner = Tanner:allocate()
                    restoredTanner:load(tData)
                    assert.is_nil(restoredTanner.targetFarm)
                    assert.are.equal("Go to dairy farm", restoredTanner.state)

                    workshop:destroy()
                    farm:destroy()
                end)
                _G.BuildingManager = origBM
                _G.JobController = origJob
                if not ok then error(err) end
            end)
    end)
end)
