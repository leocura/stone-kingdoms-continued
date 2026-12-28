local Mission = _G.class("Mission")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local SID = require("objects.Controllers.LanguageController").lines

function Mission:initialize()
    self.locked = false
    self.name = SID.military1.name
    self.description = SID.military1.desc
    self.map = "map_Fernhaven"
    self.chunksWide = 8
    self.chunksHigh = 8
    self.lordId = "baron_rickard"
    self.rivalLords = { "baron_rickard" }
    self.goals = {}
    self.lockedBuildings = {
        "stoneBuildings",
        "quarry",
        "ox",
        "ironMine",
        "pitchRig",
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
    self.startDate = { month = 3, year = 1020 }
    self.goalsList = ""
    self.winOnAllWavesCleared = true
    self.startPopularity = 60
    self.startGold = 800
    self.startPopulation = 5
    self.startResources = {
        [RESOURCES.wood] = 120,
        [RESOURCES.stone] = 15,
        [RESOURCES.wheat] = 0,
        [RESOURCES.flour] = 0,
        [RESOURCES.hop] = 0,
        [RESOURCES.iron] = 0,
        [RESOURCES.tar] = 0,
        [RESOURCES.ale] = 0,
    }
    self.startFood = {
        [FOOD.bread] = 40,
        [FOOD.apples] = 20,
        [FOOD.cheese] = 0,
        [FOOD.meat] = 0,
    }
    self.startWeapon = {
        [WEAPON.bow] = 6,
        [WEAPON.crossbow] = 0,
        [WEAPON.spear] = 6,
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
            triggerTime = 135,
            spawnEdge = "north",
            lordId = "baron_rickard",
            units = {
                { type = "Spearman", count = 4 },
                { type = "Archer", count = 2 },
            },
            message = "Baron Rickard's scouts emerge from the northern woods!",
        },
        {
            triggerTime = 240,
            spawnEdge = "west",
            lordId = "baron_rickard",
            units = {
                { type = "Spearman", count = 5 },
                { type = "Archer", count = 4 },
            },
            message = "Wolf-clan raiders press toward your western palisade!",
        },
        {
            triggerTime = 360,
            spawnEdge = "north",
            lordId = "baron_rickard",
            units = {
                { type = "Spearman", count = 6 },
                { type = "Archer", count = 5 },
                { type = "Maceman", count = 2 },
                { type = "BatteringRam", count = 1 },
            },
            message = "Baron Rickard brings a battering ram against your gates!",
        },
    }
end

return Mission:new()
