-- Exhaustive declarative production, preservation, extended, extraction, and farming recipe catalog.
-- Drives the unified table-driven ProductionSystem (Phase 6) with uint32_t 30 Hz tick timers.

local Registry = require("src.core.registry")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")

local Recipes = {}

local SIM_HZ = 30
local function secToTicks(sec)
    return math.max(1, math.floor(sec * SIM_HZ + 0.5))
end

local ORDERED_RECIPES = {
    -- Milling (Wheat -> Flour, matching ProductionChains.lua)
    {
        slug = "mill_fine_wheat", workplace = "Windmill", kind = "workshop", toggleGroup = "milling", mode = "milling",
        inputs = { { variant = "fine_wheat", qty = 1 } },
        outputs = { { variant = "fine_flour", qty = 1 } },
        craftTicks = secToTicks(4.0), priority = 1,
    },
    {
        slug = "mill_rye", workplace = "Windmill", kind = "workshop", toggleGroup = "milling", mode = "milling",
        inputs = { { variant = "rye", qty = 1 } },
        outputs = { { variant = "rye_flour", qty = 1 } },
        craftTicks = secToTicks(4.0), priority = 2,
    },
    {
        slug = "mill_barley", workplace = "Windmill", kind = "workshop", toggleGroup = "milling", mode = "milling",
        inputs = { { variant = "barley", qty = 1 } },
        outputs = { { variant = "rye_flour", qty = 1 } },
        craftTicks = secToTicks(4.0), priority = 3,
    },

    -- Baking (Flour -> 4 loaves Bread, matching ProductionChains.BREAD_LOAVES_PER_FLOUR = 4)
    {
        slug = "bake_white_bread", workplace = "Bakery", kind = "workshop", toggleGroup = "bread", mode = "bread",
        inputs = { { variant = "fine_flour", qty = 1 } },
        outputs = { { variant = "white_bread", qty = 4 } },
        craftTicks = secToTicks(4.5), priority = 1, allowLegacyFallback = true,
    },
    {
        slug = "bake_rye_bread", workplace = "Bakery", kind = "workshop", toggleGroup = "bread", mode = "bread",
        inputs = { { variant = "rye_flour", qty = 1 } },
        outputs = { { variant = "rye_bread", qty = 4 } },
        craftTicks = secToTicks(4.5), priority = 2, allowLegacyFallback = true,
    },
    {
        slug = "preserve_hardtack_rye", workplace = "Bakery", kind = "preservation", toggleGroup = "bread", mode = "hardtack",
        inputs = { { variant = "rye_bread", qty = 1 } },
        outputs = { { variant = "hardtack", qty = 1 } },
        craftTicks = secToTicks(3.5), priority = 1,
    },
    {
        slug = "preserve_hardtack_white", workplace = "Bakery", kind = "preservation", toggleGroup = "bread", mode = "hardtack",
        inputs = { { variant = "white_bread", qty = 1 } },
        outputs = { { variant = "hardtack", qty = 1 } },
        craftTicks = secToTicks(3.5), priority = 2,
    },

    -- Brewing (Hops / Barley -> Ale, plus Spiced Ale preservation mode)
    {
        slug = "brew_strong_ale", workplace = "Brewery", kind = "workshop", toggleGroup = "ale", mode = "ale",
        inputs = { { variant = "barley", qty = 1 } },
        outputs = { { variant = "strong_ale", qty = 1 } },
        craftTicks = secToTicks(5.0), priority = 1,
    },
    {
        slug = "brew_small_ale", workplace = "Brewery", kind = "workshop", toggleGroup = "ale", mode = "ale",
        inputs = { { variant = "hops", qty = 1 } },
        outputs = { { variant = "small_ale", qty = 1 } },
        craftTicks = secToTicks(5.0), priority = 2, allowLegacyFallback = true,
    },
    {
        slug = "preserve_spiced_ale_strong", workplace = "Brewery", kind = "preservation", toggleGroup = "ale", mode = "spiced_ale",
        inputs = { { variant = "strong_ale", qty = 1 } },
        outputs = { { variant = "spiced_ale", qty = 1 } },
        craftTicks = secToTicks(4.0), priority = 1,
    },
    {
        slug = "preserve_spiced_ale_small", workplace = "Brewery", kind = "preservation", toggleGroup = "ale", mode = "spiced_ale",
        inputs = { { variant = "small_ale", qty = 1 } },
        outputs = { { variant = "spiced_ale", qty = 1 } },
        craftTicks = secToTicks(4.0), priority = 2,
    },

    -- Preservation v2 (grain drying + meat/fruit/cheese preservation for Phase 6)
    {
        slug = "dry_grain_rye", workplace = "Windmill", kind = "preservation", toggleGroup = "dried_grain", mode = "dried_grain",
        inputs = { { variant = "rye", qty = 1 } },
        outputs = { { variant = "dried_grain", qty = 1 } },
        craftTicks = secToTicks(3.0), featureFlag = "enableDriedGrain",
    },
    {
        slug = "preserve_salted_meat", workplace = "HunterHut", kind = "preservation", toggleGroup = "meat", mode = "salted_meat",
        inputs = { { variant = "venison", qty = 1 } },
        outputs = { { variant = "salted_meat", qty = 1 } },
        craftTicks = secToTicks(4.0),
    },
    {
        slug = "preserve_smoked_fish", workplace = "HunterHut", kind = "preservation", toggleGroup = "meat", mode = "smoked_fish",
        inputs = { { variant = "venison", qty = 1 } },
        outputs = { { variant = "smoked_fish", qty = 1 } },
        craftTicks = secToTicks(4.0),
    },
    {
        slug = "preserve_dried_fruit", workplace = "Orchard", kind = "preservation", toggleGroup = "apples", mode = "dried_fruit",
        inputs = { { variant = "orchard_apples", qty = 1 } },
        outputs = { { variant = "dried_fruit", qty = 1 } },
        craftTicks = secToTicks(4.0),
    },
    {
        slug = "preserve_aged_cheese", workplace = "DairyFarm", kind = "preservation", toggleGroup = "cheese", mode = "aged_cheese",
        inputs = { { variant = "farm_cheese", qty = 1 } },
        outputs = { { variant = "aged_cheese", qty = 1 } },
        craftTicks = secToTicks(5.0),
    },

    -- Extended chains (legacy ExtendedChains.lua)
    {
        slug = "weave_linen", workplace = "TannerWorkshop", kind = "extended",
        inputs = { { variant = "flax_fiber", qty = 1 } },
        outputs = { { variant = "linen_cloth", qty = 1 } },
        craftTicks = secToTicks(4.0), featureFlag = "enableExtendedChains",
    },
    {
        slug = "weave_wool", workplace = "TannerWorkshop", kind = "extended",
        inputs = { { variant = "raw_wool", qty = 1 } },
        outputs = { { variant = "wool_cloth", qty = 1 } },
        craftTicks = secToTicks(4.0), featureFlag = "enableExtendedChains",
    },
    {
        slug = "extract_honey_and_wax", workplace = "Apothecary", kind = "extended",
        inputs = { { variant = "honeycomb", qty = 1 } },
        outputs = { { variant = "honey", qty = 1 }, { variant = "beeswax", qty = 1 } },
        craftTicks = secToTicks(4.0), featureFlag = "enableExtendedChains",
    },

    -- Weapons & Armor workshops
    {
        slug = "craft_bow", workplace = "Fletcher", kind = "workshop", toggleGroup = "fletcher", mode = "bow",
        inputs = { { variant = "pine_timber", qty = 2 } },
        outputs = { { variant = "bow", qty = 1 } },
        craftTicks = secToTicks(6.0),
    },
    {
        slug = "craft_crossbow", workplace = "Fletcher", kind = "workshop", toggleGroup = "fletcher", mode = "crossbow",
        inputs = { { variant = "pine_timber", qty = 3 } },
        outputs = { { variant = "crossbow", qty = 1 } },
        craftTicks = secToTicks(7.5),
    },
    {
        slug = "craft_spear", workplace = "Poleturner", kind = "workshop", toggleGroup = "poleturner", mode = "spear",
        inputs = { { variant = "pine_timber", qty = 1 } },
        outputs = { { variant = "spear", qty = 1 } },
        craftTicks = secToTicks(5.0),
    },
    {
        slug = "craft_pike", workplace = "Poleturner", kind = "workshop", toggleGroup = "poleturner", mode = "pike",
        inputs = { { variant = "pine_timber", qty = 2 } },
        outputs = { { variant = "pike", qty = 1 } },
        craftTicks = secToTicks(6.5),
    },
    {
        slug = "craft_mace", workplace = "Blacksmith", kind = "workshop", toggleGroup = "blacksmith", mode = "mace",
        inputs = { { variant = "iron_ore", qty = 1 } },
        outputs = { { variant = "mace", qty = 1 } },
        craftTicks = secToTicks(6.5),
    },
    {
        slug = "craft_sword", workplace = "Blacksmith", kind = "workshop", toggleGroup = "blacksmith", mode = "sword",
        inputs = { { variant = "iron_ore", qty = 1 } },
        outputs = { { variant = "sword", qty = 1 } },
        craftTicks = secToTicks(7.0),
    },
    {
        slug = "craft_iron_armor", workplace = "Armorer", kind = "workshop",
        inputs = { { variant = "iron_ore", qty = 1 } },
        outputs = { { variant = "shield", qty = 1 } },
        craftTicks = secToTicks(7.5),
    },
    {
        slug = "craft_leather_armor", workplace = "TannerWorkshop", kind = "workshop",
        inputs = {}, -- Tannery draws hides from DairyFarm cows in Phase 6 (matching legacy Tanner/Cow flow)
        outputs = { { variant = "leatherArmor", qty = 1 } },
        craftTicks = secToTicks(6.5), requiresCow = true,
    },

    -- Extraction & Gathering
    {
        slug = "chop_timber", workplace = "WoodcutterHut", kind = "extraction",
        inputs = {},
        outputs = { { variant = "pine_timber", qty = 4 } },
        craftTicks = secToTicks(5.0), requiresFlora = "tree",
    },
    {
        slug = "quarry_stone", workplace = "Quarry", kind = "extraction",
        inputs = {},
        outputs = { { variant = "fieldstone", qty = 8 } },
        craftTicks = secToTicks(8.0), requiresDeposit = "stone", stagedForOx = true,
    },
    {
        slug = "mine_iron", workplace = "Mine", kind = "extraction",
        inputs = {},
        outputs = { { variant = "iron_ore", qty = 1 } },
        craftTicks = secToTicks(7.0), requiresDeposit = "iron",
    },
    {
        slug = "extract_pitch", workplace = "PitchRig", kind = "extraction",
        inputs = {},
        outputs = { { variant = "pitch", qty = 1 } },
        craftTicks = secToTicks(7.0), requiresDeposit = "pitch",
    },
    {
        slug = "hunt_venison", workplace = "HunterHut", kind = "extraction",
        inputs = {},
        outputs = { { variant = "venison", qty = 2 } },
        craftTicks = secToTicks(6.0), requiresWildlife = true,
    },

    -- Farming & Civic Services
    {
        slug = "farm_rye", workplace = "WheatFarm", kind = "farming", toggleGroup = "grain_crop", mode = "rye",
        inputs = {},
        outputs = { { variant = "rye", qty = 4 } },
        craftTicks = secToTicks(12.0), seasonal = true,
    },
    {
        slug = "farm_barley", workplace = "WheatFarm", kind = "farming", toggleGroup = "grain_crop", mode = "barley",
        inputs = {},
        outputs = { { variant = "barley", qty = 4 } },
        craftTicks = secToTicks(12.0), seasonal = true,
    },
    {
        slug = "farm_fine_wheat", workplace = "WheatFarm", kind = "farming", toggleGroup = "grain_crop", mode = "fine_wheat",
        inputs = {},
        outputs = { { variant = "fine_wheat", qty = 3 } },
        craftTicks = secToTicks(13.0), seasonal = true,
    },
    {
        slug = "farm_hops", workplace = "HopsFarm", kind = "farming",
        inputs = {},
        outputs = { { variant = "hops", qty = 4 } },
        craftTicks = secToTicks(12.0), seasonal = true,
    },
    {
        slug = "farm_apples", workplace = "Orchard", kind = "farming",
        inputs = {},
        outputs = { { variant = "orchard_apples", qty = 4 } },
        craftTicks = secToTicks(12.0), seasonal = true,
    },
    {
        slug = "farm_cheese", workplace = "DairyFarm", kind = "farming",
        inputs = {},
        outputs = { { variant = "farm_cheese", qty = 2 } },
        craftTicks = secToTicks(10.0), producesHides = true,
    },
    {
        slug = "serve_ale", workplace = "Inn", kind = "service",
        inputs = { { category = "ale", qty = 1, policy = "highest_morale" } },
        outputs = {},
        craftTicks = secToTicks(8.0),
    },
    {
        slug = "prepare_remedy", workplace = "Apothecary", kind = "service",
        inputs = {},
        outputs = {},
        craftTicks = secToTicks(6.0), healsIllness = true,
    },
}

Recipes.BREAD_LOAVES_PER_FLOUR = 4

local slugs = {}
for i = 1, #ORDERED_RECIPES do
    slugs[i] = ORDERED_RECIPES[i].slug
end

Recipes.REGISTRY = Registry.new("recipe", slugs, { startId = 1 })
Recipes.DEFS = {}
Recipes.BY_ID = {}
Recipes.BY_WORKPLACE = {}

for i = 1, #ORDERED_RECIPES do
    local r = ORDERED_RECIPES[i]
    r.id = i
    r.workplacePrefabId = Prefabs.REGISTRY:requireId(r.workplace)
    for j = 1, #r.inputs do
        local inp = r.inputs[j]
        if inp.variant then
            inp.variantId = Variants.REGISTRY:requireId(inp.variant)
        end
        if inp.category then
            inp.categoryId = Variants.CATEGORY_REGISTRY:requireId(inp.category)
        end
    end
    for j = 1, #r.outputs do
        local out = r.outputs[j]
        out.variantId = Variants.REGISTRY:requireId(out.variant)
    end
    Recipes.DEFS[r.slug] = r
    Recipes.BY_ID[i] = r
    local wpList = Recipes.BY_WORKPLACE[r.workplace]
    if not wpList then
        wpList = {}
        Recipes.BY_WORKPLACE[r.workplace] = wpList
    end
    wpList[#wpList + 1] = i
end

function Recipes.getById(id)
    return Recipes.BY_ID[id]
end

function Recipes.getBySlug(slug)
    return Recipes.DEFS[slug]
end

function Recipes.getForWorkplace(prefabSlug)
    local ids = Recipes.BY_WORKPLACE[Prefabs.resolveSlug(prefabSlug)]
    if not ids then
        return {}
    end
    local out = {}
    for i = 1, #ids do
        out[i] = Recipes.BY_ID[ids[i]]
    end
    return out
end

return Recipes
