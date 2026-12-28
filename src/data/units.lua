-- Exhaustive declarative catalog of all 63 legacy unit classes (objects/Units/*.lua),
-- merging UnitStats.lua, barracks UNIT_COSTS, guilds SIEGE_COSTS, animations, and colortables.

local Registry = require("src.core.registry")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")
local Animations = require("src.assets.animations")
local ColorTables = require("src.assets.colortables")

local Units = {}

Units.ORDER = {
    "AmbientCivilian", "Archer", "Armourer", "Baker", "Ballista", "BatteringRam", "Bear",
    "Blacksmith", "Brewer", "Catapult", "Chicken", "Cow", "Crossbowman", "Crow",
    "DairyFarmer", "Deer", "Digger", "Dog", "Drunkard", "Engineer", "Fletcher",
    "Healer", "HopsFarmer", "Hunter", "Innkeeper", "Knight", "Ladderman", "Lord",
    "Maceman", "Mangonel", "Miller", "Miner", "Monk", "OrchardFarmer", "Ox",
    "OxHandler", "Peasant", "Pikeman", "Pitcher", "Poleturner", "PortableShield",
    "Priest", "Rabbit", "Seagull", "SiegeEngine", "SiegeTower", "Soldier", "Spearman",
    "Stonemason", "Swordsman", "Tanner", "TownBoy", "TownGirl", "TownLady", "TownMan",
    "TownMother", "TownTrader", "Trebuchet", "Unit", "WheatFarmer", "Wolf", "Woodcutter",
    "Worker",
}

Units.REGISTRY = Registry.new("unit", Units.ORDER, { startId = 1 })

Units.KINDS = { "base", "peasant", "worker", "soldier", "siege", "lord", "ambient", "animal", "bird" }
Units.KIND_REGISTRY = Registry.new("unit_kind", Units.KINDS, { startId = 1 })

Units.STANCES = { "stand_ground", "defensive", "aggressive" }
Units.STANCE_REGISTRY = Registry.new("unit_stance", Units.STANCES, { startId = 0 })

-- Canonical movement constants (legacy Unit.lua: straight=2400/1000, diagonal=1500/1000;
-- Phase 3 KinematicsSystem uses exact INV_SQRT2 scaling in 1/1024 fixed-point units).
Units.DEFAULT_STRAIGHT_SPEED_FX = math.floor(2.4 * 1024 + 0.5)
Units.DEFAULT_DIAGONAL_SPEED_FX = math.floor(2.4 * 1024 * 0.7071067811865476 + 0.5)
Units.DEFAULT_UNIT_STATS = {
    maxHealth = 100, meleeDamage = 5, rangedDamage = 0, armor = 0,
    attackRange = 1.5, aggroRange = 7, attackCooldown = 1.2, moveSpeed = 1.0, isRanged = false,
}

Units.DEFS = {
    -- Base abstract classes preserved for 1:1 parity accounting
    Unit = { kind = "base", isBase = true },
    Worker = { kind = "base", isBase = true },
    Soldier = { kind = "base", isBase = true },
    SiegeEngine = { kind = "base", isBase = true },
    AmbientCivilian = { kind = "base", isBase = true },

    -- Peasant & Lord
    Peasant = { kind = "peasant", maxHealth = 50, armor = 0, moveSpeed = 1.0, animSet = "Peasant", colortable = "Peasant" },
    Lord = {
        kind = "lord", maxHealth = 400, meleeDamage = 32, rangedDamage = 0, armor = 10,
        attackRange = 1.5, aggroRange = 8, attackCooldown = 0.9, moveSpeed = 1.0,
        isRanged = false, canClimb = true, animSet = "Lord", colortable = "Lord",
    },

    -- Barracks soldiers (exact UnitStats.lua + barracks/units_recruitment.lua parity)
    Archer = {
        kind = "soldier", maxHealth = 60, meleeDamage = 4, rangedDamage = 12, armor = 1,
        attackRange = 16, aggroRange = 16, attackCooldown = 1.2, moveSpeed = 1.1,
        isRanged = true, canClimb = true, goldCost = 12, weapons = { "bow" },
        recruitBuilding = "Barracks", animSet = "Archer", colortable = "Archer",
    },
    Crossbowman = {
        kind = "soldier", maxHealth = 85, meleeDamage = 6, rangedDamage = 22, armor = 3,
        attackRange = 14, aggroRange = 14, attackCooldown = 2.0, moveSpeed = 0.9,
        isRanged = true, canClimb = true, goldCost = 20, weapons = { "crossbow", "leatherArmor" },
        recruitBuilding = "StoneBarracks", animSet = "Crossbowman", colortable = "Crossbowman",
    },
    Spearman = {
        kind = "soldier", maxHealth = 75, meleeDamage = 10, rangedDamage = 0, armor = 2,
        attackRange = 1.5, aggroRange = 7, attackCooldown = 1.1, moveSpeed = 1.0,
        isRanged = false, canClimb = true, goldCost = 8, weapons = { "spear" },
        recruitBuilding = "Barracks", animSet = "Spearman", colortable = "Spearman",
    },
    Maceman = {
        kind = "soldier", maxHealth = 110, meleeDamage = 24, rangedDamage = 0, armor = 4,
        attackRange = 1.5, aggroRange = 7, attackCooldown = 1.0, moveSpeed = 1.2,
        isRanged = false, canClimb = true, goldCost = 20, weapons = { "mace", "leatherArmor" },
        recruitBuilding = "StoneBarracks", animSet = "Maceman", colortable = "Maceman",
    },
    Pikeman = {
        kind = "soldier", maxHealth = 140, meleeDamage = 14, rangedDamage = 0, armor = 6,
        attackRange = 1.5, aggroRange = 7, attackCooldown = 1.2, moveSpeed = 0.85,
        isRanged = false, canClimb = true, goldCost = 20, weapons = { "pike", "shield" },
        recruitBuilding = "StoneBarracks", animSet = "Pikeman", colortable = "Pikeman",
    },
    Swordsman = {
        kind = "soldier", maxHealth = 180, meleeDamage = 28, rangedDamage = 0, armor = 8,
        attackRange = 1.5, aggroRange = 7, attackCooldown = 1.0, moveSpeed = 0.75,
        isRanged = false, canClimb = true, goldCost = 40, weapons = { "sword", "shield" },
        recruitBuilding = "StoneBarracks", animSet = "Swordsman", colortable = "Swordsman",
    },
    Knight = {
        kind = "soldier", maxHealth = 220, meleeDamage = 34, rangedDamage = 0, armor = 9,
        attackRange = 1.6, aggroRange = 8, attackCooldown = 0.95, moveSpeed = 1.35,
        isRanged = false, canClimb = false, goldCost = 40, weapons = { "sword", "shield" },
        requiresHorse = true, recruitBuilding = "StoneBarracks", animSet = "Knight", colortable = "Swordsman",
    },
    Monk = {
        kind = "soldier", maxHealth = 90, meleeDamage = 14, rangedDamage = 0, armor = 2,
        attackRange = 1.5, aggroRange = 7, attackCooldown = 1.0, moveSpeed = 1.1,
        isRanged = false, canClimb = true, goldCost = 10, weapons = {},
        recruitBuilding = "Cathedral", animSet = "Monk", colortable = "Monk",
    },

    -- Guild specialists (exact UnitStats.lua + guilds/guild_ui.lua parity)
    Engineer = {
        kind = "soldier", maxHealth = 50, meleeDamage = 4, rangedDamage = 0, armor = 0,
        attackRange = 1.6, aggroRange = 5, attackCooldown = 1.5, moveSpeed = 0.95,
        isRanged = false, canClimb = true, goldCost = 12, weapons = {},
        recruitBuilding = "EngineersGuild", animSet = "Engineer", colortable = "Engineer",
    },
    Ladderman = {
        kind = "soldier", maxHealth = 45, meleeDamage = 2, rangedDamage = 0, armor = 0,
        attackRange = 1.6, aggroRange = 5, attackCooldown = 1.5, moveSpeed = 1.0,
        isRanged = false, canClimb = true, goldCost = 12, weapons = {},
        recruitBuilding = "EngineersGuild", animSet = "Ladderman", colortable = "Ladderman",
    },
    Digger = {
        kind = "soldier", maxHealth = 65, meleeDamage = 8, rangedDamage = 0, armor = 1,
        attackRange = 1.6, aggroRange = 5, attackCooldown = 1.2, moveSpeed = 0.95,
        isRanged = false, canClimb = false, goldCost = 12, weapons = {},
        recruitBuilding = "TunnelersGuild", animSet = "Digger", colortable = "Tunnelor",
    },

    -- Siege engines (exact UnitStats.lua parity)
    Catapult = {
        kind = "siege", maxHealth = 160, meleeDamage = 0, rangedDamage = 60, armor = 4,
        attackRange = 22, aggroRange = 24, attackCooldown = 4.0, moveSpeed = 0.45,
        isRanged = true, isSiege = true, isMobile = true, crewRequired = 2,
        structureDamageMultiplier = 3.0, projectileType = "boulder_medium",
        goldCost = 150, woodCost = 20, recruitBuilding = "EngineersGuild",
        animSet = "Catapult", colortable = "Catapult",
    },
    Trebuchet = {
        kind = "siege", maxHealth = 200, meleeDamage = 0, rangedDamage = 90, armor = 5,
        attackRange = 28, aggroRange = 30, attackCooldown = 6.0, moveSpeed = 0.0,
        isRanged = true, isSiege = true, isMobile = false, crewRequired = 3,
        structureDamageMultiplier = 4.0, projectileType = "boulder",
        goldCost = 200, woodCost = 30, recruitBuilding = "EngineersGuild",
        animSet = "Trebuchet", colortable = "Trebuchet",
    },
    Ballista = {
        kind = "siege", maxHealth = 130, meleeDamage = 0, rangedDamage = 45, armor = 3,
        attackRange = 20, aggroRange = 22, attackCooldown = 2.8, moveSpeed = 0.4,
        isRanged = true, isSiege = true, isMobile = true, crewRequired = 2,
        structureDamageMultiplier = 1.5, projectileType = "ballista_bolt",
        goldCost = 100, woodCost = 15, recruitBuilding = "EngineersGuild",
        animSet = "Ballista", colortable = "Catapult",
    },
    Mangonel = {
        kind = "siege", maxHealth = 150, meleeDamage = 0, rangedDamage = 35, armor = 3,
        attackRange = 22, aggroRange = 24, attackCooldown = 4.5, moveSpeed = 0.0,
        isRanged = true, isSiege = true, isMobile = false, crewRequired = 2,
        structureDamageMultiplier = 2.0, projectileType = "boulder_small",
        goldCost = 150, woodCost = 20, recruitBuilding = "EngineersGuild",
        animSet = "Mangonel", colortable = "Mangonel",
    },
    BatteringRam = {
        kind = "siege", maxHealth = 320, meleeDamage = 75, rangedDamage = 0, armor = 10,
        attackRange = 1.8, aggroRange = 14, attackCooldown = 2.2, moveSpeed = 0.4,
        isRanged = false, isSiege = true, isMobile = true, crewRequired = 4,
        structureDamageMultiplier = 3.5, goldCost = 150, woodCost = 25,
        recruitBuilding = "EngineersGuild", animSet = "BatteringRam", colortable = "BatteringRam",
    },
    SiegeTower = {
        kind = "siege", maxHealth = 400, meleeDamage = 0, rangedDamage = 0, armor = 12,
        attackRange = 2.0, aggroRange = 14, attackCooldown = 2.0, moveSpeed = 0.35,
        isRanged = false, isSiege = true, isMobile = true, crewRequired = 4,
        structureDamageMultiplier = 0, goldCost = 200, woodCost = 30,
        recruitBuilding = "EngineersGuild", animSet = "SiegeTower", colortable = "SiegeTower",
    },
    PortableShield = {
        kind = "siege", maxHealth = 260, meleeDamage = 0, rangedDamage = 0, armor = 14,
        attackRange = 1.0, aggroRange = 0, attackCooldown = 1.0, moveSpeed = 0.6,
        isRanged = false, isSiege = true, isMobile = true, canAttack = false,
        shieldCover = true, rangedDamageReduction = 0.5, shieldRadius = 2.0,
        crewRequired = 1, structureDamageMultiplier = 1.0,
        goldCost = 50, woodCost = 10, recruitBuilding = "EngineersGuild",
        animSet = "PortableShield", colortable = "Shield",
    },

    -- Workers & Job roles (in-place JobComponent roles in Phase 6)
    Armourer = { kind = "worker", workplace = "Armorer", colortable = "Armourer" },
    Baker = { kind = "worker", workplace = "Bakery", colortable = "Baker" },
    Blacksmith = { kind = "worker", workplace = "Blacksmith", colortable = "Blacksmith" },
    Brewer = { kind = "worker", workplace = "Brewery", colortable = "Brewer" },
    DairyFarmer = { kind = "worker", workplace = "DairyFarm", colortable = "Farmer" },
    Drunkard = { kind = "worker", workplace = "Inn", colortable = "Peasant" },
    Fletcher = { kind = "worker", workplace = "Fletcher", colortable = "Fletcher" },
    Healer = { kind = "worker", workplace = "Apothecary", colortable = "Healer" },
    HopsFarmer = { kind = "worker", workplace = "HopsFarm", colortable = "Farmer" },
    Hunter = { kind = "worker", workplace = "HunterHut", colortable = "Hunter" },
    Innkeeper = { kind = "worker", workplace = "Inn", colortable = "Innkeeper" },
    Miller = { kind = "worker", workplace = "Windmill", colortable = "Miller" },
    Miner = { kind = "worker", workplace = "Mine", colortable = "Miner" },
    OrchardFarmer = { kind = "worker", workplace = "Orchard", colortable = "Farmer" },
    OxHandler = { kind = "worker", workplace = "OxTether", colortable = "Stonemason" },
    Pitcher = { kind = "worker", workplace = "PitchRig", colortable = "Pitcher" },
    Poleturner = { kind = "worker", workplace = "Poleturner", colortable = "Poleturner" },
    Priest = { kind = "worker", workplace = "Chapel", colortable = "Priest" },
    Stonemason = { kind = "worker", workplace = "Quarry", colortable = "Stonemason" },
    Tanner = { kind = "worker", workplace = "TannerWorkshop", colortable = "Tanner" },
    WheatFarmer = { kind = "worker", workplace = "WheatFarm", colortable = "Farmer" },
    Woodcutter = { kind = "worker", workplace = "WoodcutterHut", colortable = "Woodcutter" },

    -- Ambient townsfolk
    TownBoy = { kind = "ambient", maxHealth = 30, moveSpeed = 0.85, colortable = "Boy" },
    TownGirl = { kind = "ambient", maxHealth = 30, moveSpeed = 0.85, colortable = "Girl" },
    TownLady = { kind = "ambient", maxHealth = 35, moveSpeed = 0.8, colortable = "Lady" },
    TownMan = { kind = "ambient", maxHealth = 40, moveSpeed = 0.85, colortable = "Peasant" },
    TownMother = { kind = "ambient", maxHealth = 35, moveSpeed = 0.75, colortable = "Mother" },
    TownTrader = { kind = "ambient", maxHealth = 40, moveSpeed = 0.85, colortable = "Trader" },

    -- Animals, wildlife, livestock & birds
    Bear = { kind = "animal", maxHealth = 120, meleeDamage = 18, armor = 2, moveSpeed = 0.9 },
    Chicken = { kind = "animal", maxHealth = 10, moveSpeed = 0.6, colortable = "Chicken" },
    Cow = { kind = "animal", maxHealth = 80, moveSpeed = 0.45 },
    Deer = { kind = "animal", maxHealth = 30, moveSpeed = 1.15 },
    Dog = { kind = "animal", maxHealth = 25, meleeDamage = 4, moveSpeed = 1.1 },
    Ox = { kind = "animal", maxHealth = 120, moveSpeed = 0.55 },
    Rabbit = { kind = "animal", maxHealth = 10, moveSpeed = 1.0, colortable = "Rabbit" },
    Wolf = { kind = "animal", maxHealth = 45, meleeDamage = 9, moveSpeed = 1.2 },
    Crow = { kind = "bird", maxHealth = 1, moveSpeed = 0.42 },
    Seagull = { kind = "bird", maxHealth = 1, moveSpeed = 0.35 },
}

Units.BY_ID = {}
for i = 1, #Units.ORDER do
    local slug = Units.ORDER[i]
    local def = Units.DEFS[slug]
    def.id = i
    def.slug = slug
    def.kindId = Units.KIND_REGISTRY:requireId(def.kind)
    def.maxHealth = def.maxHealth or Units.DEFAULT_UNIT_STATS.maxHealth
    def.meleeDamage = def.meleeDamage or 0
    def.rangedDamage = def.rangedDamage or 0
    def.armor = def.armor or 0
    def.attackRange = def.attackRange or Units.DEFAULT_UNIT_STATS.attackRange
    def.aggroRange = def.aggroRange or 0
    def.attackCooldown = def.attackCooldown or Units.DEFAULT_UNIT_STATS.attackCooldown
    def.moveSpeed = def.moveSpeed or Units.DEFAULT_UNIT_STATS.moveSpeed
    def.isRanged = def.isRanged == true
    def.isSiege = def.isSiege == true
    def.canClimb = def.canClimb == true
    if def.animSet then
        def.animSetId = Animations.SET_REGISTRY:requireId(def.animSet)
    end
    if def.colortable then
        def.colortableId = ColorTables.REGISTRY:requireId(def.colortable)
    end
    if def.workplace then
        def.workplacePrefabId = Prefabs.REGISTRY:requireId(def.workplace)
    end
    if def.recruitBuilding then
        def.recruitBuildingId = Prefabs.REGISTRY:requireId(def.recruitBuilding)
    end
    if def.weapons then
        local wids = {}
        for j = 1, #def.weapons do
            wids[j] = Variants.resolveId(def.weapons[j])
        end
        def.weaponIds = wids
    end
    Units.BY_ID[i] = def
end

function Units.getBySlug(slug)
    return Units.DEFS[slug]
end

function Units.getById(id)
    return Units.BY_ID[id]
end

return Units
