local Mission = _G.class("Mission")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local SID = require("objects.Controllers.LanguageController").lines

function Mission:initialize()
    self.locked = false
    self.name = SID.military5.name
    self.description = SID.military5.desc
    self.map = "map_Fernhaven"
    self.chunksWide = 8
    self.chunksHigh = 8
    self.lordId = "lord_malcor"
    self.rivalLords = {
        "baron_rickard",
        "lady_seraphina",
        "duke_aldric",
        "lord_malcor",
    }
    self.goals = {
        Quest1 = {
            taskText = "Upgrade to Fortress (Tier): ",
            taskValue = 4,
            taskResource = "tier",
            taskDone = false,
            resourceType = "tier",
        },
    }
    self.lockedBuildings = {}
    self.lockedTradeResources = {}
    self.lockedTradeFood = {}
    self.lockedTradeWeapons = {}
    self.lockedWeapons = {}
    self.lockedProductionWeapons = {}
    self.timeLimit = 12
    self.startDate = { month = 1, year = 1032 }
    self.goalsList = ""
    self.winOnAllWavesCleared = true
    self.startPopularity = 60
    self.startGold = 1800
    self.startPopulation = 5
    self.startResources = {
        [RESOURCES.wood] = 160,
        [RESOURCES.stone] = 130,
        [RESOURCES.iron] = 30,
        [RESOURCES.tar] = 20,
        [RESOURCES.wheat] = 25,
        [RESOURCES.flour] = 15,
        [RESOURCES.hop] = 15,
        [RESOURCES.ale] = 15,
    }
    self.startFood = {
        [FOOD.bread] = 50,
        [FOOD.cheese] = 25,
        [FOOD.meat] = 25,
        [FOOD.apples] = 25,
    }
    self.startWeapon = {
        [WEAPON.bow] = 10,
        [WEAPON.crossbow] = 8,
        [WEAPON.spear] = 8,
        [WEAPON.pike] = 6,
        [WEAPON.sword] = 6,
        [WEAPON.mace] = 0,
        [WEAPON.leatherArmor] = 8,
        [WEAPON.shield] = 12,
    }
    self.startAnimals = {}
    self.startBuildings = {}
    self.waves = {
        {
            triggerTime = 165,
            spawnEdge = "north",
            lordId = "baron_rickard",
            units = {
                { type = "Spearman", count = 6 },
                { type = "Archer", count = 5 },
                { type = "Maceman", count = 3 },
                { type = "BatteringRam", count = 1 },
            },
            message = "Baron Rickard opens the coalition siege from the north!",
        },
        {
            triggerTime = 270,
            spawnEdge = "east",
            lordId = "lady_seraphina",
            units = {
                { type = "Crossbowman", count = 6 },
                { type = "Archer", count = 5 },
                { type = "PortableShield", count = 2 },
                { type = "Digger", count = 3 },
            },
            message = "Lady Seraphina's skirmishers and sappers strike from the east!",
        },
        {
            triggerTime = 380,
            spawnEdge = "west",
            lordId = "duke_aldric",
            units = {
                { type = "Maceman", count = 6 },
                { type = "Swordsman", count = 4 },
                { type = "Crossbowman", count = 4 },
                { type = "Catapult", count = 2 },
            },
            message = "Duke Aldric's heavy infantry and catapults roll in from the west!",
        },
        {
            triggerTime = 495,
            spawnEdge = "south",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 6 },
                { type = "Swordsman", count = 5 },
                { type = "Crossbowman", count = 5 },
                { type = "Trebuchet", count = 2 },
            },
            message = "Lord Malcor brings trebuchets to shatter your southern curtain wall!",
        },
        {
            triggerTime = 600,
            spawnEdge = "north",
            lordId = "baron_rickard",
            units = {
                { type = "Maceman", count = 5 },
                { type = "Knight", count = 4 },
                { type = "Archer", count = 6 },
                { type = "BatteringRam", count = 1 },
                { type = "Catapult", count = 1 },
            },
            message = "Coalition pincer: Baron Rickard's knights storm the northern gate!",
        },
        {
            triggerTime = 635,
            spawnEdge = "south",
            lordId = "lord_malcor",
            units = {
                { type = "Pikeman", count = 6 },
                { type = "Swordsman", count = 5 },
                { type = "Knight", count = 4 },
                { type = "Crossbowman", count = 5 },
                { type = "Trebuchet", count = 2 },
                { type = "SiegeTower", count = 1 },
            },
            message = "Coalition climax: Lord Malcor assaults the south with full siege power!",
        },
    }
end

return Mission:new()
