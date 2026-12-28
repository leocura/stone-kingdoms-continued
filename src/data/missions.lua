-- Exhaustive declarative catalog of all 11 campaign & raid test missions.
-- Extracted verbatim from saves/Missions/*.lua with integer Registry IDs.

local Registry = require("src.core.registry")
local Lords = require("src.data.lords")
local Units = require("src.data.units")
local Variants = require("src.data.variants")

local Missions = {}

Missions.ORDER = {
    "mission1",
    "mission2",
    "mission3",
    "mission4",
    "mission5",
    "military1",
    "military2",
    "military3",
    "military4",
    "military5",
    "mission_raid_test",
}
Missions.REGISTRY = Registry.new("mission", Missions.ORDER, { startId = 1 })

Missions.DEFS = {
    mission1 = {
        descKey = "mission1.desc",
        goals = {
            Quest1 = {
                resourceType = "resources",
                taskDone = false,
                taskResource = "wood",
                taskText = "Collect Wood: ",
                taskValue = 50,
            },
            Quest2 = {
                resourceType = "resources",
                taskDone = false,
                taskResource = "stone",
                taskText = "Collect Stone: ",
                taskValue = 20,
            },
            Quest3 = {
                resourceType = "buildings",
                taskDone = false,
                taskResource = "WoodcutterHut",
                taskText = "Build: ",
                taskValue = 5,
            },
        },
        locked = false,
        lockedBuildings = {
            "ironMine",
            "market",
        },
        lockedTradeResources = {
            "wood",
            "stone",
        },
        lockedWeapons = {},
        nameKey = "mission1.name",
        slug = "mission1",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 1,
            year = 1000,
        },
        startFood = {
            apples = 0,
            bread = 30,
            cheese = 0,
            meat = 0,
        },
        startGold = 1000,
        startPopularity = 50,
        startPopulation = 5,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 10,
            tar = 0,
            wheat = 0,
            wood = 10,
        },
        startWeapon = {
            bow = 0,
            crossbow = 0,
            leatherArmor = 0,
            mace = 0,
            pike = 0,
            shield = 0,
            spear = 0,
            sword = 0,
        },
        timeLimit = 5,
    },
    mission2 = {
        descKey = "mission2.desc",
        goals = {
            Quest1 = {
                resourceType = "weapons",
                taskDone = false,
                taskResource = "bow",
                taskText = "Produce Bow: ",
                taskValue = 40,
            },
            Quest2 = {
                resourceType = "weapons",
                taskDone = false,
                taskResource = "spear",
                taskText = "Produce Spear: ",
                taskValue = 40,
            },
            Quest3 = {
                resourceType = "weapons",
                taskDone = false,
                taskResource = "mace",
                taskText = "Produce Mace: ",
                taskValue = 40,
            },
            Quest4 = {
                resourceType = "weapons",
                taskDone = false,
                taskResource = "shield",
                taskText = "Produce Shields: ",
                taskValue = 40,
            },
        },
        lockedTradeFood = {},
        lockedTradeResources = {
            "iron",
        },
        lockedTradeWeapons = {
            "bow",
            "spear",
            "mace",
            "shield",
        },
        nameKey = "mission2.name",
        slug = "mission2",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 1,
            year = 1000,
        },
        startFood = {
            apples = 0,
            bread = 30,
            cheese = 0,
            meat = 0,
        },
        startGold = 0,
        startPopularity = 50,
        startPopulation = 0,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 50,
            tar = 0,
            wheat = 0,
            wood = 30,
        },
        startWeapon = {
            bow = 0,
            crossbow = 0,
            leatherArmor = 0,
            mace = 0,
            pike = 0,
            shield = 0,
            spear = 0,
            sword = 0,
        },
        timeLimit = 20,
    },
    mission3 = {
        descKey = "mission3.desc",
        goals = {
            Quest1 = {
                resourceType = "food",
                taskDone = false,
                taskResource = "apples",
                taskText = "Produce Apples: ",
                taskValue = 150,
            },
            Quest2 = {
                resourceType = "food",
                taskDone = false,
                taskResource = "cheese",
                taskText = "Produce Cheese: ",
                taskValue = 100,
            },
            Quest3 = {
                resourceType = "food",
                taskDone = false,
                taskResource = "meat",
                taskText = "Produce Meat: ",
                taskValue = 100,
            },
            Quest4 = {
                resourceType = "food",
                taskDone = false,
                taskResource = "bread",
                taskText = "Produce Bread: ",
                taskValue = 150,
            },
        },
        nameKey = "mission3.name",
        slug = "mission3",
        startDate = {
            month = 5,
            year = 1140,
        },
        startFood = {
            apples = 25,
            bread = 0,
            cheese = 0,
            meat = 25,
        },
        startGold = 1000,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 0,
            tar = 0,
            wheat = 0,
            wood = 40,
        },
        timeLimit = 20,
    },
    mission4 = {
        descKey = "mission4.desc",
        goals = {
            Quest1 = {
                resourceType = "goldTax",
                taskDone = false,
                taskResource = "gold",
                taskText = "Acquire Gold from tax: ",
                taskValue = 3000,
            },
            Quest2 = {
                resourceType = "goldTrade",
                taskDone = false,
                taskResource = "gold",
                taskText = "Acquire Gold from trade: ",
                taskValue = 2000,
            },
        },
        nameKey = "mission4.name",
        slug = "mission4",
        startDate = {
            month = 7,
            year = 762,
        },
        startFood = {
            apples = 0,
            bread = 30,
            cheese = 0,
            meat = 0,
        },
        startGold = 500,
        startPopularity = 50,
        startPopulation = 0,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 40,
            tar = 0,
            wheat = 0,
            wood = 25,
        },
        timeLimit = 0,
    },
    mission5 = {
        NoTimeLimit = false,
        descKey = "mission5.desc",
        goals = {
            Quest1 = {
                resourceType = "buildings",
                taskDone = false,
                taskResource = "Cathedral",
                taskText = "Build: ",
                taskValue = 1,
            },
        },
        lockedBuildings = {},
        lockedTradeList = {},
        lockedWeapons = {},
        nameKey = "mission5.name",
        slug = "mission5",
        startDate = {
            month = 9,
            year = 1017,
        },
        startFood = {
            apples = 0,
            bread = 0,
            cheese = 0,
            meat = 50,
        },
        startGold = 0,
        startPopularity = 50,
        startPopulation = 0,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 0,
            tar = 0,
            wheat = 0,
            wood = 40,
        },
        startWeapon = {
            bow = 0,
            crossbow = 0,
            leatherArmor = 0,
            mace = 0,
            pike = 0,
            shield = 0,
            spear = 0,
            sword = 0,
        },
        timeLimit = 10,
    },
    military1 = {
        chunksHigh = 8,
        chunksWide = 8,
        descKey = "military1.desc",
        goals = {},
        locked = false,
        lockedBuildings = {
            "stoneBuildings",
            "quarry",
            "ox",
            "ironMine",
            "pitchRig",
            "engineersGuild",
            "tunnelersGuild",
            "stable",
        },
        lockedProductionWeapons = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        lordId = "baron_rickard",
        map = "map_Fernhaven",
        nameKey = "military1.name",
        rivalLords = {
            "baron_rickard",
        },
        slug = "military1",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 3,
            year = 1020,
        },
        startFood = {
            apples = 20,
            bread = 40,
            cheese = 0,
            meat = 0,
        },
        startGold = 800,
        startPopularity = 60,
        startPopulation = 5,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 15,
            tar = 0,
            wheat = 0,
            wood = 120,
        },
        startWeapon = {
            bow = 6,
            crossbow = 0,
            leatherArmor = 0,
            mace = 0,
            pike = 0,
            shield = 0,
            spear = 6,
            sword = 0,
        },
        timeLimit = 0,
        waves = {
            {
                lordId = "baron_rickard",
                message = "Baron Rickard's scouts emerge from the northern woods!",
                spawnEdge = "north",
                triggerTime = 135,
                units = {
                    {
                        count = 4,
                        type = "Spearman",
                    },
                    {
                        count = 2,
                        type = "Archer",
                    },
                },
            },
            {
                lordId = "baron_rickard",
                message = "Wolf-clan raiders press toward your western palisade!",
                spawnEdge = "west",
                triggerTime = 240,
                units = {
                    {
                        count = 5,
                        type = "Spearman",
                    },
                    {
                        count = 4,
                        type = "Archer",
                    },
                },
            },
            {
                lordId = "baron_rickard",
                message = "Baron Rickard brings a battering ram against your gates!",
                spawnEdge = "north",
                triggerTime = 360,
                units = {
                    {
                        count = 6,
                        type = "Spearman",
                    },
                    {
                        count = 5,
                        type = "Archer",
                    },
                    {
                        count = 2,
                        type = "Maceman",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
    military2 = {
        chunksHigh = 8,
        chunksWide = 8,
        descKey = "military2.desc",
        goals = {},
        locked = false,
        lockedBuildings = {
            "stoneBuildings",
            "engineersGuild",
            "tunnelersGuild",
            "stable",
        },
        lockedProductionWeapons = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        lordId = "lady_seraphina",
        map = "map_Fernhaven",
        nameKey = "military2.name",
        rivalLords = {
            "lady_seraphina",
        },
        slug = "military2",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 4,
            year = 1022,
        },
        startFood = {
            apples = 15,
            bread = 35,
            cheese = 15,
            meat = 0,
        },
        startGold = 1000,
        startPopularity = 55,
        startPopulation = 5,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 30,
            tar = 0,
            wheat = 10,
            wood = 100,
        },
        startWeapon = {
            bow = 8,
            crossbow = 4,
            leatherArmor = 8,
            mace = 4,
            pike = 0,
            shield = 0,
            spear = 0,
            sword = 0,
        },
        timeLimit = 0,
        waves = {
            {
                lordId = "lady_seraphina",
                message = "Lady Seraphina's skirmishers loose probing volleys from the east!",
                spawnEdge = "east",
                triggerTime = 120,
                units = {
                    {
                        count = 4,
                        type = "Archer",
                    },
                    {
                        count = 2,
                        type = "Crossbowman",
                    },
                },
            },
            {
                lordId = "lady_seraphina",
                message = "Viper laddermen and shield bearers advance from the north!",
                spawnEdge = "north",
                triggerTime = 225,
                units = {
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                    {
                        count = 3,
                        type = "Spearman",
                    },
                    {
                        count = 1,
                        type = "PortableShield",
                    },
                    {
                        count = 2,
                        type = "Ladderman",
                    },
                },
            },
            {
                lordId = "lady_seraphina",
                message = "Sappers and shielded crossbowmen press your eastern flank!",
                spawnEdge = "east",
                triggerTime = 330,
                units = {
                    {
                        count = 5,
                        type = "Crossbowman",
                    },
                    {
                        count = 4,
                        type = "Archer",
                    },
                    {
                        count = 2,
                        type = "PortableShield",
                    },
                    {
                        count = 2,
                        type = "Digger",
                    },
                },
            },
            {
                lordId = "lady_seraphina",
                message = "Lady Seraphina commits her full retinue from the northern ridge!",
                spawnEdge = "north",
                triggerTime = 450,
                units = {
                    {
                        count = 6,
                        type = "Crossbowman",
                    },
                    {
                        count = 5,
                        type = "Archer",
                    },
                    {
                        count = 3,
                        type = "PortableShield",
                    },
                    {
                        count = 4,
                        type = "Pikeman",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
    military3 = {
        chunksHigh = 8,
        chunksWide = 8,
        descKey = "military3.desc",
        goals = {
            Quest1 = {
                resourceType = "tier",
                taskDone = false,
                taskResource = "tier",
                taskText = "Upgrade to Stone Keep (Tier): ",
                taskValue = 3,
            },
            Quest2 = {
                resourceType = "food",
                taskDone = false,
                taskResource = "bread",
                taskText = "Stockpile Bread: ",
                taskValue = 40,
            },
        },
        locked = false,
        lockedBuildings = {
            "tunnelersGuild",
        },
        lockedProductionWeapons = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        lordId = "duke_aldric",
        map = "map_Fernhaven",
        nameKey = "military3.name",
        rivalLords = {
            "duke_aldric",
        },
        slug = "military3",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 2,
            year = 1025,
        },
        startFood = {
            apples = 0,
            bread = 25,
            cheese = 0,
            meat = 15,
        },
        startGold = 1200,
        startPopularity = 55,
        startPopulation = 5,
        startResources = {
            ale = 0,
            flour = 10,
            hop = 0,
            iron = 10,
            stone = 45,
            tar = 0,
            wheat = 20,
            wood = 130,
        },
        startWeapon = {
            bow = 6,
            crossbow = 4,
            leatherArmor = 4,
            mace = 4,
            pike = 0,
            shield = 0,
            spear = 6,
            sword = 0,
        },
        timeLimit = 8,
        waves = {
            {
                lordId = "duke_aldric",
                message = "Duke Aldric's vanguard charges out of the west!",
                spawnEdge = "west",
                triggerTime = 150,
                units = {
                    {
                        count = 5,
                        type = "Spearman",
                    },
                    {
                        count = 3,
                        type = "Maceman",
                    },
                    {
                        count = 3,
                        type = "Archer",
                    },
                },
            },
            {
                lordId = "duke_aldric",
                message = "Boar-clan macemen wheel a battering ram toward your southern gate!",
                spawnEdge = "south",
                triggerTime = 270,
                units = {
                    {
                        count = 5,
                        type = "Maceman",
                    },
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                },
            },
            {
                lordId = "duke_aldric",
                message = "Duke Aldric deploys a catapult against your western walls!",
                spawnEdge = "west",
                triggerTime = 390,
                units = {
                    {
                        count = 6,
                        type = "Maceman",
                    },
                    {
                        count = 3,
                        type = "Swordsman",
                    },
                    {
                        count = 4,
                        type = "Archer",
                    },
                    {
                        count = 1,
                        type = "Catapult",
                    },
                },
            },
            {
                lordId = "duke_aldric",
                message = "The Boar's main siege train thunders in from the south!",
                spawnEdge = "south",
                triggerTime = 525,
                units = {
                    {
                        count = 6,
                        type = "Maceman",
                    },
                    {
                        count = 4,
                        type = "Swordsman",
                    },
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                    {
                        count = 2,
                        type = "Catapult",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
    military4 = {
        chunksHigh = 8,
        chunksWide = 8,
        descKey = "military4.desc",
        goals = {
            Quest1 = {
                resourceType = "buildings",
                taskDone = false,
                taskResource = "EngineersGuild",
                taskText = "Build: ",
                taskValue = 1,
            },
            Quest2 = {
                resourceType = "gold",
                taskDone = false,
                taskResource = "gold",
                taskText = "Treasury Gold: ",
                taskValue = 1500,
            },
        },
        locked = false,
        lockedBuildings = {},
        lockedProductionWeapons = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        lordId = "lord_malcor",
        map = "map_Fernhaven",
        nameKey = "military4.name",
        rivalLords = {
            "lord_malcor",
        },
        slug = "military4",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 8,
            year = 1028,
        },
        startFood = {
            apples = 0,
            bread = 35,
            cheese = 20,
            meat = 0,
        },
        startGold = 400,
        startPopularity = 50,
        startPopulation = 5,
        startResources = {
            ale = 10,
            flour = 10,
            hop = 10,
            iron = 20,
            stone = 110,
            tar = 16,
            wheat = 15,
            wood = 140,
        },
        startWeapon = {
            bow = 8,
            crossbow = 6,
            leatherArmor = 6,
            mace = 0,
            pike = 6,
            shield = 6,
            spear = 0,
            sword = 0,
        },
        timeLimit = 10,
        waves = {
            {
                lordId = "lord_malcor",
                message = "Lord Malcor's ironclad scouts close in from the south!",
                spawnEdge = "south",
                triggerTime = 150,
                units = {
                    {
                        count = 5,
                        type = "Pikeman",
                    },
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "A Crow mangonel opens fire from the eastern approaches!",
                spawnEdge = "east",
                triggerTime = 260,
                units = {
                    {
                        count = 5,
                        type = "Pikeman",
                    },
                    {
                        count = 5,
                        type = "Crossbowman",
                    },
                    {
                        count = 1,
                        type = "Mangonel",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "Lord Malcor erects a trebuchet along your southern frontier!",
                spawnEdge = "south",
                triggerTime = 375,
                units = {
                    {
                        count = 6,
                        type = "Pikeman",
                    },
                    {
                        count = 4,
                        type = "Swordsman",
                    },
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                    {
                        count = 1,
                        type = "Trebuchet",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "A towering Siege Tower and Battering Ram advance from the west!",
                spawnEdge = "west",
                triggerTime = 495,
                units = {
                    {
                        count = 6,
                        type = "Swordsman",
                    },
                    {
                        count = 6,
                        type = "Crossbowman",
                    },
                    {
                        count = 1,
                        type = "SiegeTower",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "Lord Malcor unleashes his full siege battery from the south!",
                spawnEdge = "south",
                triggerTime = 630,
                units = {
                    {
                        count = 6,
                        type = "Pikeman",
                    },
                    {
                        count = 5,
                        type = "Swordsman",
                    },
                    {
                        count = 6,
                        type = "Crossbowman",
                    },
                    {
                        count = 2,
                        type = "Trebuchet",
                    },
                    {
                        count = 1,
                        type = "SiegeTower",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
    military5 = {
        chunksHigh = 8,
        chunksWide = 8,
        descKey = "military5.desc",
        goals = {
            Quest1 = {
                resourceType = "tier",
                taskDone = false,
                taskResource = "tier",
                taskText = "Upgrade to Fortress (Tier): ",
                taskValue = 4,
            },
        },
        locked = false,
        lockedBuildings = {},
        lockedProductionWeapons = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        lordId = "lord_malcor",
        map = "map_Fernhaven",
        nameKey = "military5.name",
        rivalLords = {
            "baron_rickard",
            "lady_seraphina",
            "duke_aldric",
            "lord_malcor",
        },
        slug = "military5",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 1,
            year = 1032,
        },
        startFood = {
            apples = 25,
            bread = 50,
            cheese = 25,
            meat = 25,
        },
        startGold = 1800,
        startPopularity = 60,
        startPopulation = 5,
        startResources = {
            ale = 15,
            flour = 15,
            hop = 15,
            iron = 30,
            stone = 130,
            tar = 20,
            wheat = 25,
            wood = 160,
        },
        startWeapon = {
            bow = 10,
            crossbow = 8,
            leatherArmor = 8,
            mace = 0,
            pike = 6,
            shield = 12,
            spear = 8,
            sword = 6,
        },
        timeLimit = 12,
        waves = {
            {
                lordId = "baron_rickard",
                message = "Baron Rickard opens the coalition siege from the north!",
                spawnEdge = "north",
                triggerTime = 165,
                units = {
                    {
                        count = 6,
                        type = "Spearman",
                    },
                    {
                        count = 5,
                        type = "Archer",
                    },
                    {
                        count = 3,
                        type = "Maceman",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                },
            },
            {
                lordId = "lady_seraphina",
                message = "Lady Seraphina's skirmishers and sappers strike from the east!",
                spawnEdge = "east",
                triggerTime = 270,
                units = {
                    {
                        count = 6,
                        type = "Crossbowman",
                    },
                    {
                        count = 5,
                        type = "Archer",
                    },
                    {
                        count = 2,
                        type = "PortableShield",
                    },
                    {
                        count = 3,
                        type = "Digger",
                    },
                },
            },
            {
                lordId = "duke_aldric",
                message = "Duke Aldric's heavy infantry and catapults roll in from the west!",
                spawnEdge = "west",
                triggerTime = 380,
                units = {
                    {
                        count = 6,
                        type = "Maceman",
                    },
                    {
                        count = 4,
                        type = "Swordsman",
                    },
                    {
                        count = 4,
                        type = "Crossbowman",
                    },
                    {
                        count = 2,
                        type = "Catapult",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "Lord Malcor brings trebuchets to shatter your southern curtain wall!",
                spawnEdge = "south",
                triggerTime = 495,
                units = {
                    {
                        count = 6,
                        type = "Pikeman",
                    },
                    {
                        count = 5,
                        type = "Swordsman",
                    },
                    {
                        count = 5,
                        type = "Crossbowman",
                    },
                    {
                        count = 2,
                        type = "Trebuchet",
                    },
                },
            },
            {
                lordId = "baron_rickard",
                message = "Coalition pincer: Baron Rickard's knights storm the northern gate!",
                spawnEdge = "north",
                triggerTime = 600,
                units = {
                    {
                        count = 5,
                        type = "Maceman",
                    },
                    {
                        count = 4,
                        type = "Knight",
                    },
                    {
                        count = 6,
                        type = "Archer",
                    },
                    {
                        count = 1,
                        type = "BatteringRam",
                    },
                    {
                        count = 1,
                        type = "Catapult",
                    },
                },
            },
            {
                lordId = "lord_malcor",
                message = "Coalition climax: Lord Malcor assaults the south with full siege power!",
                spawnEdge = "south",
                triggerTime = 635,
                units = {
                    {
                        count = 6,
                        type = "Pikeman",
                    },
                    {
                        count = 5,
                        type = "Swordsman",
                    },
                    {
                        count = 4,
                        type = "Knight",
                    },
                    {
                        count = 5,
                        type = "Crossbowman",
                    },
                    {
                        count = 2,
                        type = "Trebuchet",
                    },
                    {
                        count = 1,
                        type = "SiegeTower",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
    mission_raid_test = {
        description = "Defend your keep and Lord against incoming enemy raids.",
        goals = {},
        locked = false,
        lockedBuildings = {},
        lockedTradeFood = {},
        lockedTradeResources = {},
        lockedTradeWeapons = {},
        lockedWeapons = {},
        name = "Raid Defense Test",
        slug = "mission_raid_test",
        startAnimals = {},
        startBuildings = {},
        startDate = {
            month = 1,
            year = 1000,
        },
        startFood = {
            apples = 10,
            bread = 20,
            cheese = 10,
            meat = 10,
        },
        startGold = 1500,
        startPopularity = 50,
        startPopulation = 5,
        startResources = {
            ale = 0,
            flour = 0,
            hop = 0,
            iron = 0,
            stone = 40,
            tar = 0,
            wheat = 0,
            wood = 40,
        },
        startWeapon = {
            bow = 5,
            crossbow = 0,
            leatherArmor = 0,
            mace = 0,
            pike = 0,
            shield = 0,
            spear = 5,
            sword = 0,
        },
        timeLimit = 0,
        waves = {
            {
                message = "A scouting raid approaches from the north!",
                spawnEdge = "north",
                triggerTime = 60,
                units = {
                    {
                        count = 4,
                        type = "Spearman",
                    },
                    {
                        count = 2,
                        type = "Archer",
                    },
                },
            },
            {
                message = "A heavy raiding party approaches from the east!",
                spawnEdge = "east",
                triggerTime = 150,
                units = {
                    {
                        count = 5,
                        type = "Spearman",
                    },
                    {
                        count = 3,
                        type = "Archer",
                    },
                    {
                        count = 2,
                        type = "Swordsman",
                    },
                },
            },
        },
        winOnAllWavesCleared = true,
    },
}

Missions.BY_ID = {}
for i = 1, #Missions.ORDER do
    local slug = Missions.ORDER[i]
    local m = Missions.DEFS[slug]
    m.id = i
    if m.lordId then
        m.lordNumericId = Lords.REGISTRY:requireId(m.lordId)
    end
    if m.rivalLords then
        local rids = {}
        for j = 1, #m.rivalLords do
            rids[j] = Lords.REGISTRY:requireId(m.rivalLords[j])
        end
        m.rivalLordIds = rids
    end
    if m.waves then
        for j = 1, #m.waves do
            local w = m.waves[j]
            if w.lordId then
                w.lordNumericId = Lords.REGISTRY:requireId(w.lordId)
            end
            for u = 1, #w.units do
                w.units[u].unitTypeId = Units.REGISTRY:requireId(w.units[u].type)
            end
        end
    end
    local startVariantQtys = {}
    for _, tblName in ipairs({ "startResources", "startFood", "startWeapon" }) do
        local tbl = m[tblName]
        if tbl then
            for k, qty in pairs(tbl) do
                if qty > 0 then
                    local vid = Variants.resolveId(k)
                    if vid then
                        startVariantQtys[vid] = qty
                    end
                end
            end
        end
    end
    m.startVariantQtys = startVariantQtys
    Missions.BY_ID[i] = m
end

function Missions.getBySlug(slug)
    return Missions.DEFS[slug]
end

function Missions.getById(id)
    return Missions.BY_ID[id]
end

return Missions
