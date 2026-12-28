local Mission = _G.class("Mission")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local SID = require("objects.Controllers.LanguageController").lines

function Mission:initialize()
    self.locked = false
    self.name = SID.military4.name
    self.description = SID.military4.desc
    self.map = "map_Fernhaven"
    self.chunksWide = 8
    self.chunksHigh = 8
    self.lordId = "lord_malcor"
    self.rivalLords = { "lord_malcor" }
    self.goals = {
        Quest1 = {
            taskText = "Build: ",
            taskValue = 1,
            taskResource = "EngineersGuild",
            taskDone = false,
            resourceType = "buildings",
        },
        Quest2 = {
            taskText = "Treasury Gold: ",
            taskValue = 1500,
            taskResource = "gold",
            taskDone = false,
            resourceType = "gold",
        },
    }
    self.lockedBuildings = {}
    self.lockedTradeResources = {}
    self.lockedTradeFood = {}
    self.lockedTradeWeapons = {}
    self.lockedWeapons = {}
    self.lockedProductionWeapons = {}
    self.timeLimit = 10
    self.startDate = { month = 8, year = 1028 }
    self.goalsList = ""
    self.winOnAllWavesCleared = true
    self.startPopularity = 50
    self.startGold = 400
    self.startPopulation = 5
    self.startResources = {
        [RESOURCES.wood] = 140,
        [RESOURCES.stone] = 110,
        [RESOURCES.iron] = 20,
        [RESOURCES.tar] = 16,
        [RESOURCES.wheat] = 15,
        [RESOURCES.flour] = 10,
        [RESOURCES.hop] = 10,
        [RESOURCES.ale] = 10,
    }
    self.startFood = {
        [FOOD.bread] = 35,
        [FOOD.cheese] = 20,
        [FOOD.meat] = 0,
        [FOOD.apples] = 0,
    }
    self.startWeapon = {
        [WEAPON.bow] = 8,
        [WEAPON.crossbow] = 6,
        [WEAPON.spear] = 0,
        [WEAPON.pike] = 6,
        [WEAPON.mace] = 0,
        [WEAPON.sword] = 0,
        [WEAPON.leatherArmor] = 6,
        [WEAPON.shield] = 6,
    }
    self.startAnimals = {}
    self.startBuildings = {}
    self.waves = {
        {
            triggerTime = 150,
            spawnEdge = "south",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 5 },
                { type = "Crossbowman", count = 4 },
            },
            message = "Lord Malcor's ironclad scouts close in from the south!",
        },
        {
            triggerTime = 260,
            spawnEdge = "east",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 5 },
                { type = "Crossbowman", count = 5 },
                { type = "Mangonel", count = 1 },
            },
            message = "A Crow mangonel opens fire from the eastern approaches!",
        },
        {
            triggerTime = 375,
            spawnEdge = "south",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 6 },
                { type = "Swordsman", count = 4 },
                { type = "Crossbowman", count = 4 },
                { type = "Trebuchet", count = 1 },
            },
            message = "Lord Malcor erects a trebuchet along your southern frontier!",
        },
        {
            triggerTime = 495,
            spawnEdge = "west",
            lordId = "lord_malcor",
            units = {
                { type = "Swordsman", count = 6 },
                { type = "Crossbowman", count = 6 },
                { type = "SiegeTower", count = 1 },
                { type = "BatteringRam", count = 1 },
            },
            message = "A towering Siege Tower and Battering Ram advance from the west!",
        },
        {
            triggerTime = 630,
            spawnEdge = "south",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 6 },
                { type = "Swordsman", count = 5 },
                { type = "Crossbowman", count = 6 },
                { type = "Trebuchet", count = 2 },
                { type = "SiegeTower", count = 1 },
            },
            message = "Lord Malcor unleashes his full siege battery from the south!",
        },
    }
end

return Mission:new()
