-- Exhaustive declarative catalog of physical goods, variants (including iron, pitch, hops,
-- and all 8 weapons), storage pad capacities, taxes, rations, and neighboring fiefs.
-- Every category, physical good, and variant compiles to immutable integer Registry IDs.

local Registry = require("src.core.registry")

local Variants = {}

-- Storage pad kinds (maps directly to SK_StoragePad.pad_kind)
Variants.PAD_KINDS = {
    "stockpile",
    "granary",
    "armoury",
}
Variants.PAD_KIND_REGISTRY = Registry.new("storage_pad_kind", Variants.PAD_KINDS, { startId = 1 })

-- Physical base resources, foods, and weapons (exact legacy Enums parity)
Variants.RESOURCES = {
    "wood", "stone", "wheat", "iron", "flour", "hop", "tar", "ale",
}
Variants.FOODS = {
    "apples", "bread", "cheese", "meat",
}
Variants.WEAPONS = {
    "bow", "crossbow", "spear", "pike", "mace", "sword", "leatherArmor", "shield",
}

Variants.GOOD_PRICES = {
    meat = { gold = 8, quantity = 1 },
    cheese = { gold = 8, quantity = 1 },
    apples = { gold = 8, quantity = 1 },
    bread = { gold = 8, quantity = 1 },
    wheat = { gold = 32, quantity = 1 },
    flour = { gold = 32, quantity = 1 },
    wood = { gold = 4, quantity = 1 },
    stone = { gold = 14, quantity = 1 },
    iron = { gold = 45, quantity = 1 },
    tar = { gold = 30, quantity = 1 },
    spear = { gold = 20, quantity = 1 },
    bow = { gold = 31, quantity = 1 },
    mace = { gold = 58, quantity = 1 },
    crossbow = { gold = 58, quantity = 1 },
    sword = { gold = 58, quantity = 1 },
    pike = { gold = 36, quantity = 1 },
    leatherArmor = { gold = 25, quantity = 1 },
    shield = { gold = 58, quantity = 1 },
    ale = { gold = 20, quantity = 1 },
    hop = { gold = 15, quantity = 1 },
}

-- Canonical storage pad per-good capacities (per built Stockpile / Granary / Armoury)
Variants.PAD_CAPACITIES = {
    stockpile = {
        wood = 48,
        stone = 48,
        wheat = 32,
        iron = 48,
        flour = 32,
        hop = 16,
        tar = 16,
        ale = 16,
    },
    granary = {
        apples = 8,
        bread = 32,
        cheese = 16,
        meat = 16,
    },
    armoury = {
        bow = 16,
        crossbow = 16,
        spear = 16,
        pike = 16,
        mace = 16,
        sword = 16,
        leatherArmor = 16,
        shield = 16,
    },
}

-- All categories (builtin + resources/weapons + extended chains)
Variants.CATEGORY_ORDER = {
    -- Legacy VariantRegistry built-in categories
    "grain",
    "flour",
    "bread",
    "meat",
    "apples",
    "cheese",
    "ale",
    "timber",
    "stone",
    -- Physical goods explicitly tracked as pad-authoritative variants
    "iron",
    "pitch",
    "hops",
    -- All 8 weapons
    "bow",
    "crossbow",
    "spear",
    "pike",
    "mace",
    "sword",
    "leatherArmor",
    "shield",
    -- Extended chain categories
    "flax",
    "cloth",
    "roots",
    "sheep",
    "bees",
    "wax",
}
Variants.CATEGORY_REGISTRY = Registry.new("good_category", Variants.CATEGORY_ORDER, { startId = 1 })

Variants.DEFAULT_VARIANT_BY_CATEGORY = {
    grain = "rye",
    flour = "rye_flour",
    bread = "rye_bread",
    meat = "venison",
    apples = "orchard_apples",
    cheese = "farm_cheese",
    ale = "small_ale",
    timber = "pine_timber",
    stone = "fieldstone",
    iron = "iron_ore",
    pitch = "pitch",
    hops = "hops",
    bow = "bow",
    crossbow = "crossbow",
    spear = "spear",
    pike = "pike",
    mace = "mace",
    sword = "sword",
    leatherArmor = "leatherArmor",
    shield = "shield",
}

-- Maps legacy physical resource/food/weapon slug -> canonical default variant slug
Variants.PHYSICAL_TO_DEFAULT_VARIANT = {
    wood = "pine_timber",
    stone = "fieldstone",
    wheat = "rye",
    iron = "iron_ore",
    flour = "rye_flour",
    hop = "hops",
    tar = "pitch",
    ale = "small_ale",
    apples = "orchard_apples",
    bread = "rye_bread",
    cheese = "farm_cheese",
    meat = "venison",
    bow = "bow",
    crossbow = "crossbow",
    spear = "spear",
    pike = "pike",
    mace = "mace",
    sword = "sword",
    leatherArmor = "leatherArmor",
    shield = "shield",
}

local ORDERED_VARIANTS = {
    -- Built-in 16 variants from legacy VariantRegistry.lua
    {
        slug = "rye", name = "Rye", category = "grain", physicalResource = "wheat", padKind = "stockpile",
        baseValue = 3, nutrition = 0.85, morale = -0.2, productivity = 0.0, spoilageRate = 0.015,
        plantable = true, tint = { 0.76, 0.65, 0.45, 1 }, group = "builtin",
    },
    {
        slug = "barley", name = "Barley", category = "grain", physicalResource = "wheat", padKind = "stockpile",
        baseValue = 4, nutrition = 0.9, morale = 0.0, productivity = 0.0, spoilageRate = 0.018,
        plantable = true, tint = { 0.88, 0.78, 0.48, 1 }, group = "builtin",
    },
    {
        slug = "fine_wheat", name = "Fine Wheat", category = "grain", physicalResource = "wheat", padKind = "stockpile",
        baseValue = 6, nutrition = 1.15, morale = 0.4, productivity = 0.05, spoilageRate = 0.025,
        plantable = true, tint = { 0.98, 0.88, 0.56, 1 }, group = "builtin",
    },
    {
        slug = "rye_flour", name = "Rye Flour", category = "flour", physicalResource = "flour", padKind = "stockpile",
        baseValue = 5, nutrition = 0.9, morale = -0.1, productivity = 0.0, spoilageRate = 0.02,
        tint = { 0.78, 0.70, 0.56, 1 }, group = "builtin",
    },
    {
        slug = "fine_flour", name = "Fine Flour", category = "flour", physicalResource = "flour", padKind = "stockpile",
        baseValue = 9, nutrition = 1.2, morale = 0.5, productivity = 0.05, spoilageRate = 0.03,
        tint = { 0.98, 0.96, 0.88, 1 }, group = "builtin",
    },
    {
        slug = "rye_bread", name = "Rye Bread", category = "bread", physicalResource = "bread", padKind = "granary",
        baseValue = 7, nutrition = 1.0, morale = 0.0, productivity = 0.02, spoilageRate = 0.04,
        tint = { 0.72, 0.55, 0.36, 1 }, group = "builtin",
    },
    {
        slug = "white_bread", name = "White Bread", category = "bread", physicalResource = "bread", padKind = "granary",
        baseValue = 12, nutrition = 1.3, morale = 1.0, productivity = 0.08, spoilageRate = 0.07,
        tint = { 0.98, 0.89, 0.68, 1 }, group = "builtin",
    },
    {
        slug = "venison", name = "Venison", category = "meat", physicalResource = "meat", padKind = "granary",
        baseValue = 10, nutrition = 1.2, morale = 0.6, productivity = 0.02, spoilageRate = 0.07,
        tint = { 0.78, 0.36, 0.30, 1 }, group = "builtin",
    },
    {
        slug = "orchard_apples", name = "Orchard Apples", category = "apples", physicalResource = "apples", padKind = "granary",
        baseValue = 6, nutrition = 0.9, morale = 0.3, productivity = 0.01, spoilageRate = 0.05,
        tint = { 0.86, 0.28, 0.24, 1 }, group = "builtin",
    },
    {
        slug = "farm_cheese", name = "Farm Cheese", category = "cheese", physicalResource = "cheese", padKind = "granary",
        baseValue = 9, nutrition = 1.1, morale = 0.5, productivity = 0.02, spoilageRate = 0.03,
        tint = { 0.95, 0.84, 0.38, 1 }, group = "builtin",
    },
    {
        slug = "small_ale", name = "Small Ale", category = "ale", physicalResource = "ale", padKind = "stockpile",
        baseValue = 8, nutrition = 0.3, morale = 0.5, productivity = 0.03, spoilageRate = 0.03,
        tint = { 0.85, 0.72, 0.38, 1 }, group = "builtin",
    },
    {
        slug = "strong_ale", name = "Strong Ale", category = "ale", physicalResource = "ale", padKind = "stockpile",
        baseValue = 15, nutrition = 0.4, morale = 1.5, productivity = 0.06, spoilageRate = 0.02,
        tint = { 0.74, 0.46, 0.18, 1 }, group = "builtin",
    },
    {
        slug = "pine_timber", name = "Pine Timber", category = "timber", physicalResource = "wood", padKind = "stockpile",
        baseValue = 4, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.82, 0.68, 0.46, 1 }, group = "builtin",
    },
    {
        slug = "oak_timber", name = "Oak Timber", category = "timber", physicalResource = "wood", padKind = "stockpile",
        baseValue = 9, nutrition = 0.0, morale = 0.1, productivity = 0.05, spoilageRate = 0.0,
        tint = { 0.62, 0.45, 0.28, 1 }, group = "builtin",
    },
    {
        slug = "fieldstone", name = "Fieldstone", category = "stone", physicalResource = "stone", padKind = "stockpile",
        baseValue = 6, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.72, 0.72, 0.70, 1 }, group = "builtin",
    },
    {
        slug = "ashlar_stone", name = "Ashlar Stone", category = "stone", physicalResource = "stone", padKind = "stockpile",
        baseValue = 14, nutrition = 0.0, morale = 0.2, productivity = 0.08, spoilageRate = 0.0,
        tint = { 0.86, 0.85, 0.80, 1 }, group = "builtin",
    },

    -- Pad-authoritative raw strategic goods (iron, pitch, hops)
    {
        slug = "iron_ore", name = "Iron Ingot", category = "iron", physicalResource = "iron", padKind = "stockpile",
        baseValue = 45, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.56, 0.58, 0.64, 1 }, group = "strategic",
    },
    {
        slug = "pitch", name = "Pitch", category = "pitch", physicalResource = "tar", padKind = "stockpile",
        baseValue = 30, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.20, 0.18, 0.20, 1 }, group = "strategic",
    },
    {
        slug = "hops", name = "Hops", category = "hops", physicalResource = "hop", padKind = "stockpile",
        baseValue = 15, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.02,
        tint = { 0.44, 0.68, 0.34, 1 }, group = "strategic",
    },

    -- All 8 weapons (pad-authoritative in Armoury StoragePad)
    {
        slug = "bow", name = "Bow", category = "bow", physicalResource = "bow", padKind = "armoury",
        baseValue = 31, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.68, 0.50, 0.30, 1 }, group = "weapon",
    },
    {
        slug = "crossbow", name = "Crossbow", category = "crossbow", physicalResource = "crossbow", padKind = "armoury",
        baseValue = 58, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.52, 0.44, 0.36, 1 }, group = "weapon",
    },
    {
        slug = "spear", name = "Spear", category = "spear", physicalResource = "spear", padKind = "armoury",
        baseValue = 20, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.72, 0.62, 0.44, 1 }, group = "weapon",
    },
    {
        slug = "pike", name = "Pike", category = "pike", physicalResource = "pike", padKind = "armoury",
        baseValue = 36, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.64, 0.64, 0.66, 1 }, group = "weapon",
    },
    {
        slug = "mace", name = "Mace", category = "mace", physicalResource = "mace", padKind = "armoury",
        baseValue = 58, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.46, 0.48, 0.52, 1 }, group = "weapon",
    },
    {
        slug = "sword", name = "Sword", category = "sword", physicalResource = "sword", padKind = "armoury",
        baseValue = 58, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.78, 0.80, 0.84, 1 }, group = "weapon",
    },
    {
        slug = "leatherArmor", name = "Leather Armor", category = "leatherArmor", physicalResource = "leatherArmor", padKind = "armoury",
        baseValue = 25, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.58, 0.40, 0.24, 1 }, group = "weapon",
    },
    {
        slug = "shield", name = "Iron Armor", category = "shield", physicalResource = "shield", padKind = "armoury",
        baseValue = 58, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.66, 0.68, 0.74, 1 }, group = "weapon",
    },

    -- Preservation chains (legacy PreservationChains.lua)
    {
        slug = "dried_grain", name = "Dried Grain", category = "grain", physicalResource = "wheat", padKind = "stockpile",
        baseValue = 6, nutrition = 0.9, morale = 0.0, productivity = 0.0, spoilageRate = 0.002,
        tint = { 0.80, 0.72, 0.50, 1 }, group = "preservation", featureFlag = "enableDriedGrain",
    },
    {
        slug = "hardtack", name = "Hardtack", category = "bread", physicalResource = "bread", padKind = "granary",
        baseValue = 9, nutrition = 0.95, morale = -0.25, productivity = 0.01, spoilageRate = 0.004,
        tint = { 0.68, 0.58, 0.42, 1 }, group = "preservation",
    },
    {
        slug = "spiced_ale", name = "Spiced Ale", category = "ale", physicalResource = "ale", padKind = "stockpile",
        baseValue = 18, nutrition = 0.35, morale = 1.6, productivity = 0.05, spoilageRate = 0.003,
        tint = { 0.66, 0.38, 0.16, 1 }, group = "preservation",
    },

    -- Planned Phase 6 preservation food variants
    {
        slug = "salted_meat", name = "Salted Meat", category = "meat", physicalResource = "meat", padKind = "granary",
        baseValue = 13, nutrition = 1.15, morale = 0.25, productivity = 0.02, spoilageRate = 0.008,
        tint = { 0.68, 0.38, 0.34, 1 }, group = "preservation_v2",
    },
    {
        slug = "smoked_fish", name = "Smoked Fish", category = "meat", physicalResource = "meat", padKind = "granary",
        baseValue = 12, nutrition = 1.1, morale = 0.35, productivity = 0.02, spoilageRate = 0.009,
        tint = { 0.58, 0.54, 0.52, 1 }, group = "preservation_v2",
    },
    {
        slug = "dried_fruit", name = "Dried Fruit", category = "apples", physicalResource = "apples", padKind = "granary",
        baseValue = 9, nutrition = 0.9, morale = 0.2, productivity = 0.01, spoilageRate = 0.006,
        tint = { 0.72, 0.36, 0.26, 1 }, group = "preservation_v2",
    },
    {
        slug = "aged_cheese", name = "Aged Cheese", category = "cheese", physicalResource = "cheese", padKind = "granary",
        baseValue = 14, nutrition = 1.15, morale = 0.85, productivity = 0.03, spoilageRate = 0.005,
        tint = { 0.88, 0.72, 0.28, 1 }, group = "preservation_v2",
    },

    -- Extended chains (legacy ExtendedChains.lua)
    {
        slug = "flax_fiber", name = "Flax Fiber", category = "flax", physicalResource = "wheat", padKind = "stockpile",
        baseValue = 5, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.005,
        tint = { 0.72, 0.76, 0.52, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "linen_cloth", name = "Linen Cloth", category = "cloth", physicalResource = "wood", padKind = "stockpile",
        baseValue = 13, nutrition = 0.0, morale = 0.4, productivity = 0.04, spoilageRate = 0.0,
        tint = { 0.90, 0.88, 0.78, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "turnips", name = "Turnips", category = "roots", physicalResource = "apples", padKind = "granary",
        baseValue = 3, nutrition = 0.8, morale = -0.1, productivity = 0.0, spoilageRate = 0.012,
        tint = { 0.82, 0.72, 0.78, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "carrots", name = "Carrots", category = "roots", physicalResource = "apples", padKind = "granary",
        baseValue = 4, nutrition = 0.95, morale = 0.2, productivity = 0.02, spoilageRate = 0.015,
        tint = { 0.92, 0.56, 0.22, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "raw_wool", name = "Raw Wool", category = "sheep", physicalResource = "wood", padKind = "stockpile",
        baseValue = 6, nutrition = 0.0, morale = 0.0, productivity = 0.0, spoilageRate = 0.0,
        tint = { 0.88, 0.86, 0.80, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "wool_cloth", name = "Wool Cloth", category = "cloth", physicalResource = "wood", padKind = "stockpile",
        baseValue = 16, nutrition = 0.0, morale = 0.6, productivity = 0.05, spoilageRate = 0.0,
        tint = { 0.78, 0.74, 0.68, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "honeycomb", name = "Honeycomb", category = "bees", physicalResource = "cheese", padKind = "granary",
        baseValue = 8, nutrition = 0.5, morale = 0.4, productivity = 0.02, spoilageRate = 0.004,
        tint = { 0.94, 0.78, 0.24, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "honey", name = "Honey", category = "bees", physicalResource = "cheese", padKind = "granary",
        baseValue = 15, nutrition = 0.6, morale = 1.2, productivity = 0.04, spoilageRate = 0.001,
        tint = { 0.96, 0.68, 0.14, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
    {
        slug = "beeswax", name = "Beeswax", category = "wax", physicalResource = "tar", padKind = "stockpile",
        baseValue = 11, nutrition = 0.0, morale = 0.2, productivity = 0.03, spoilageRate = 0.0,
        tint = { 0.88, 0.78, 0.40, 1 }, group = "extended", featureFlag = "enableExtendedChains",
    },
}

local variantSlugs = {}
for i = 1, #ORDERED_VARIANTS do
    variantSlugs[i] = ORDERED_VARIANTS[i].slug
end

Variants.REGISTRY = Registry.new("variant", variantSlugs, { startId = 1 })
Variants.DEFS = {}
Variants.BY_ID = {}
Variants.BY_CATEGORY = {}

for i = 1, #ORDERED_VARIANTS do
    local def = ORDERED_VARIANTS[i]
    def.id = i
    def.categoryId = Variants.CATEGORY_REGISTRY:requireId(def.category)
    def.padKindId = Variants.PAD_KIND_REGISTRY:requireId(def.padKind)
    def.plantable = def.plantable == true
    Variants.DEFS[def.slug] = def
    Variants.BY_ID[i] = def
    local list = Variants.BY_CATEGORY[def.category]
    if not list then
        list = {}
        Variants.BY_CATEGORY[def.category] = list
    end
    list[#list + 1] = i
end

-- Tax tables (exact legacy TaxController.lua parity)
Variants.TAX_ORDER = {
    "GenerousBribe", "LargeBribe", "SmallBribe", "NoTaxes", "LowTaxes",
    "AverageTaxes", "HighTaxes", "MeanTaxes", "ExtortionateTaxes", "DownrightCruelTaxes",
}
Variants.TAX_REGISTRY = Registry.new("tax_level", Variants.TAX_ORDER, { startId = 1 })
Variants.TAX_INTERVAL = 30
Variants.TAX_LEVELS = {
    GenerousBribe = -1.0,
    LargeBribe = -0.8,
    SmallBribe = -0.6,
    NoTaxes = 0,
    LowTaxes = 0.6,
    AverageTaxes = 0.8,
    HighTaxes = 1.0,
    MeanTaxes = 1.2,
    ExtortionateTaxes = 1.4,
    DownrightCruelTaxes = 1.6,
}
Variants.TAX_MOOD_LEVELS = {
    GenerousBribe = 7,
    LargeBribe = 5,
    SmallBribe = 3,
    NoTaxes = 0,
    LowTaxes = -2,
    AverageTaxes = -4,
    HighTaxes = -6,
    MeanTaxes = -8,
    ExtortionateTaxes = -12,
    DownrightCruelTaxes = -16,
}

-- Ration tables (exact legacy RationController.lua parity)
Variants.RATION_ORDER = {
    "NoRations", "SmallRations", "NormalRations", "ExtraRations", "LargeRations",
}
Variants.RATION_REGISTRY = Registry.new("ration_level", Variants.RATION_ORDER, { startId = 1 })
Variants.RATION_TIERS = { "commoners", "garrison", "elite" }
Variants.RATION_INTERVAL = 30
Variants.RATION_LEVELS = {
    NoRations = 0,
    SmallRations = 0.5,
    NormalRations = 1,
    ExtraRations = 1.5,
    LargeRations = 2,
}
Variants.RATION_MOOD_LEVELS = {
    NoRations = -8,
    SmallRations = -4,
    NormalRations = 0,
    ExtraRations = 4,
    LargeRations = 8,
}
Variants.FOOD_DIVERSITY_BONUS = { 0, 0, 1, 3, 5 }
Variants.TIER_MORALE_MULTIPLIERS = {
    NoRations = 0.75, SmallRations = 0.90, NormalRations = 1.00, ExtraRations = 1.08, LargeRations = 1.15,
}
Variants.TIER_PRODUCTIVITY_DELTAS = {
    NoRations = -0.15, SmallRations = -0.05, NormalRations = 0.00, ExtraRations = 0.05, LargeRations = 0.10,
}
Variants.TIER_POLITICS_DELTAS = {
    NoRations = -2, SmallRations = -1, NormalRations = 0, ExtraRations = 1, LargeRations = 2,
}

-- Neighboring fief trade network (exact legacy FiefTradeNetwork.lua parity)
Variants.DEFAULT_FIEFS = {
    {
        id = "vale_do_trigo",
        name = "Vale do Trigo",
        specialty = "grain",
        demand = { "ale", "stone" },
        stock = { rye = 60, barley = 45, fine_wheat = 25, small_ale = 5 },
        priceModifier = 1.0,
    },
    {
        id = "abadia_dourada",
        name = "Abadia Dourada",
        specialty = "ale",
        demand = { "grain", "bread" },
        stock = { strong_ale = 30, small_ale = 40, white_bread = 20, rye = 10 },
        priceModifier = 1.05,
    },
    {
        id = "porto_cinza",
        name = "Porto Cinza",
        specialty = "stone",
        demand = { "timber", "bread", "ale" },
        stock = { fieldstone = 50, ashlar_stone = 25, oak_timber = 30, pine_timber = 40 },
        priceModifier = 1.1,
    },
}

-- Resolves any legacy resource/food/weapon slug or variant slug into its uint16_t variant ID.
function Variants.resolveId(slugOrPhysical)
    local id = Variants.REGISTRY:id(slugOrPhysical)
    if id then
        return id
    end
    local mapped = Variants.PHYSICAL_TO_DEFAULT_VARIANT[slugOrPhysical]
    return mapped and Variants.REGISTRY:id(mapped) or nil
end

function Variants.getById(id)
    return Variants.BY_ID[id]
end

function Variants.getBySlug(slug)
    return Variants.DEFS[slug]
end

return Variants
