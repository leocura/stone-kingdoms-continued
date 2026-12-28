local Mission = _G.class("Mission")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local SID = require("objects.Controllers.LanguageController").lines

function Mission:initialize()
    self.locked = false
    self.name = SID.military3.name
    self.description = SID.military3.desc
    self.map = "map_Fernhaven"
    self.chunksWide = 8
    self.chunksHigh = 8
    self.lordId = "duke_aldric"
    self.rivalLords = { "duke_aldric" }
    self.goals = {
        Quest1 = {
            taskText = "Upgrade to Stone Keep (Tier): ",
            taskValue = 3,
            taskResource = "tier",
            taskDone = false,
            resourceType = "tier",
        },
        Quest2 = {
            taskText = "Stockpile Bread: ",
            taskValue = 40,
            taskResource = FOOD.bread,
            taskDone = false,
            resourceType = "food",
        },
    }
    self.lockedBuildings = {
        "tunnelersGuild",
    }
    self.lockedTradeResources = {}
    self.lockedTradeFood = {}
    self.lockedTradeWeapons = {}
    self.lockedWeapons = {}
    self.lockedProductionWeapons = {}
    self.timeLimit = 8
    self.startDate = { month = 2, year = 1025 }
    self.goalsList = ""
    self.winOnAllWavesCleared = true
    self.startPopularity = 55
    self.startGold = 1200
    self.startPopulation = 5
    self.startResources = {
        [RESOURCES.wood] = 130,
        [RESOURCES.stone] = 45,
        [RESOURCES.iron] = 10,
        [RESOURCES.wheat] = 20,
        [RESOURCES.flour] = 10,
        [RESOURCES.hop] = 0,
        [RESOURCES.tar] = 0,
        [RESOURCES.ale] = 0,
    }
    self.startFood = {
        [FOOD.bread] = 25,
        [FOOD.meat] = 15,
        [FOOD.apples] = 0,
        [FOOD.cheese] = 0,
    }
    self.startWeapon = {
        [WEAPON.bow] = 6,
        [WEAPON.crossbow] = 4,
        [WEAPON.spear] = 6,
        [WEAPON.pike] = 0,
        [WEAPON.mace] = 4,
        [WEAPON.sword] = 0,
        [WEAPON.leatherArmor] = 4,
        [WEAPON.shield] = 0,
    }
    self.startAnimals = {}
    self.startBuildings = {}
    self.waves = {
        {
            triggerTime = 150,
            spawnEdge = "west",
            lordId = "duke_aldric",
            units = {
                { type = "Spearman", count = 5 },
                { type = "Maceman", count = 3 },
                { type = "Archer", count = 3 },
            },
            message = "Duke Aldric's vanguard charges out of the west!",
        },
        {
            triggerTime = 270,
            spawnEdge = "south",
            lordId = "duke_aldric",
            units = {
                { type = "Maceman", count = 5 },
                { type = "Crossbowman", count = 4 },
                { type = "BatteringRam", count = 1 },
            },
            message = "Boar-clan macemen wheel a battering ram toward your southern gate!",
        },
        {
            triggerTime = 390,
            spawnEdge = "west",
            lordId = "duke_aldric",
            units = {
                { type = "Maceman", count = 6 },
                { type = "Swordsman", count = 3 },
                { type = "Archer", count = 4 },
                { type = "Catapult", count = 1 },
            },
            message = "Duke Aldric deploys a catapult against your western walls!",
        },
        {
            triggerTime = 525,
            spawnEdge = "south",
            lordId = "duke_aldric",
            units = {
                { type = "Maceman", count = 6 },
                { type = "Swordsman", count = 4 },
                { type = "Crossbowman", count = 4 },
                { type = "BatteringRam", count = 1 },
                { type = "Catapult", count = 2 },
            },
            message = "The Boar's main siege train thunders in from the south!",
        },
    }
end

return Mission:new()
