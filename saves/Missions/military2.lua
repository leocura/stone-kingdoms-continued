local Mission = _G.class("Mission")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local SID = require("objects.Controllers.LanguageController").lines

function Mission:initialize()
    self.locked = false
    self.name = SID.military2.name
    self.description = SID.military2.desc
    self.map = "map_Fernhaven"
    self.chunksWide = 8
    self.chunksHigh = 8
    self.lordId = "lady_seraphina"
    self.rivalLords = { "lady_seraphina" }
    self.goals = {}
    self.lockedBuildings = {
        "stoneBuildings",
        "engineersGuild",
        "tunnelersGuild",
        "stable",
    }
    self.lockedTradeResources = {}
    self.lockedTradeFood = {}
    self.lockedTradeWeapons = {}
    self.lockedWeapons = {}
    self.lockedProductionWeapons = {}
    self.timeLimit = 0
    self.startDate = { month = 4, year = 1022 }
    self.goalsList = ""
    self.winOnAllWavesCleared = true
    self.startPopularity = 55
    self.startGold = 1000
    self.startPopulation = 5
    self.startResources = {
        [RESOURCES.wood] = 100,
        [RESOURCES.stone] = 30,
        [RESOURCES.iron] = 0,
        [RESOURCES.tar] = 0,
        [RESOURCES.wheat] = 10,
        [RESOURCES.flour] = 0,
        [RESOURCES.hop] = 0,
        [RESOURCES.ale] = 0,
    }
    self.startFood = {
        [FOOD.bread] = 35,
        [FOOD.cheese] = 15,
        [FOOD.apples] = 15,
        [FOOD.meat] = 0,
    }
    self.startWeapon = {
        [WEAPON.bow] = 8,
        [WEAPON.crossbow] = 4,
        [WEAPON.spear] = 0,
        [WEAPON.pike] = 0,
        [WEAPON.mace] = 4,
        [WEAPON.sword] = 0,
        [WEAPON.leatherArmor] = 8,
        [WEAPON.shield] = 0,
    }
    self.startAnimals = {}
    self.startBuildings = {}
    self.waves = {
        {
            triggerTime = 120,
            spawnEdge = "east",
            lordId = "lady_seraphina",
            units = {
                { type = "Archer", count = 4 },
                { type = "Crossbowman", count = 2 },
            },
            message = "Lady Seraphina's skirmishers loose probing volleys from the east!",
        },
        {
            triggerTime = 225,
            spawnEdge = "north",
            lordId = "lady_seraphina",
            units = {
                { type = "Crossbowman", count = 4 },
                { type = "Spearman", count = 3 },
                { type = "PortableShield", count = 1 },
                { type = "Ladderman", count = 2 },
            },
            message = "Viper laddermen and shield bearers advance from the north!",
        },
        {
            triggerTime = 330,
            spawnEdge = "east",
            lordId = "lady_seraphina",
            units = {
                { type = "Crossbowman", count = 5 },
                { type = "Archer", count = 4 },
                { type = "PortableShield", count = 2 },
                { type = "Digger", count = 2 },
            },
            message = "Sappers and shielded crossbowmen press your eastern flank!",
        },
        {
            triggerTime = 450,
            spawnEdge = "north",
            lordId = "lady_seraphina",
            units = {
                { type = "Crossbowman", count = 6 },
                { type = "Archer", count = 5 },
                { type = "PortableShield", count = 3 },
                { type = "Pikeman", count = 4 },
            },
            message = "Lady Seraphina commits her full retinue from the northern ridge!",
        },
    }
end

return Mission:new()
