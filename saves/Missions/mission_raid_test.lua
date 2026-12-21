local Mission = _G.class('Mission')
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")

function Mission:initialize()
    self.locked = false
    self.name = "Raid Defense Test"
    self.description = "Defend your keep and Lord against incoming enemy raids."
    self.goals = {}
    self.lockedBuildings = {}
    self.lockedTradeResources = {}
    self.lockedTradeFood = {}
    self.lockedTradeWeapons = {}
    self.lockedWeapons = {}
    self.timeLimit = 0
    self.startDate = { month = 1, year = 1000 }
    self.goalsList = ""
    self.startPopularity = 50
    self.startGold = 1500
    self.startPopulation = 5
    self.winOnAllWavesCleared = true
    self.startResources = {
        [RESOURCES.wood] = 40,
        [RESOURCES.hop] = 0,
        [RESOURCES.stone] = 40,
        [RESOURCES.iron] = 0,
        [RESOURCES.tar] = 0,
        [RESOURCES.flour] = 0,
        [RESOURCES.ale] = 0,
        [RESOURCES.wheat] = 0,
    }
    self.startFood = {
        [FOOD.meat] = 10,
        [FOOD.apples] = 10,
        [FOOD.bread] = 20,
        [FOOD.cheese] = 10,
    }
    self.startWeapon = {
        [WEAPON.bow] = 5,
        [WEAPON.crossbow] = 0,
        [WEAPON.spear] = 5,
        [WEAPON.pike] = 0,
        [WEAPON.mace] = 0,
        [WEAPON.sword] = 0,
        [WEAPON.leatherArmor] = 0,
        [WEAPON.shield] = 0,
    }
    self.startAnimals = {}
    self.startBuildings = {}
    self.waves = {
        {
            triggerTime = 60,
            spawnEdge = "north",
            units = {
                { type = "Spearman", count = 4 },
                { type = "Archer", count = 2 },
            },
            message = "A scouting raid approaches from the north!",
        },
        {
            triggerTime = 150,
            spawnEdge = "east",
            units = {
                { type = "Spearman", count = 5 },
                { type = "Archer", count = 3 },
                { type = "Swordsman", count = 2 },
            },
            message = "A heavy raiding party approaches from the east!",
        },
    }
end

return Mission:new()
