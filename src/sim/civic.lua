-- CivicSystem: pure deterministic 30 Hz FFI simulation of kingdom time/seasons,
-- weather shocks, agronomy multipliers, per-slot seasonal spoilage, stratified rations,
-- taxes/bribes, Inn ale coverage, religion blessings, fear/good factor, popularity,
-- productivity, housing capacity, and Campfire peasant immigration/emigration.
-- Authoritative state lives strictly in SK_KingdomState, SK_StoragePad, Unit, and Structure pools.
-- Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Biomes = require("src.data.biomes")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Storage = require("src.sim.storage")
local VisualFlags = require("src.core.visual_flags")

local bxor, lshift, rshift = bit.bxor, bit.lshift, bit.rshift
local band = bit.band
local floor, min, max, ceil = math.floor, math.min, math.max, math.ceil

local FX_ONE = FfiDefs.FX_ONE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local MAX_SLOTS = FfiDefs.STORAGE_PAD_MAX_SLOTS
local SIM_HZ = 30

local Civic = {}
Civic.__index = Civic

Civic.DEFAULT_MONTH_TICKS = SIM_HZ * 60
Civic.DEFAULT_TAX_TICKS = SIM_HZ * Variants.TAX_INTERVAL
Civic.DEFAULT_RATION_TICKS = SIM_HZ * Variants.RATION_INTERVAL
Civic.DEFAULT_ALE_TICKS = SIM_HZ * 30
Civic.DEFAULT_SPOILAGE_TICKS = SIM_HZ * 60
Civic.DEFAULT_POP_TICKS = SIM_HZ
Civic.DEFAULT_IMMIGRATION_TICKS = SIM_HZ * 4
Civic.DEFAULT_START_GOLD = 1000
Civic.DEFAULT_START_POPULARITY = 50
Civic.KEEP_BASE_HOUSING = 8

Civic.RELIGION_SPECS = {
    Chapel    = { coverage = 15, bonus = 1 },
    Church    = { coverage = 35, bonus = 2 },
    Cathedral = { coverage = 65, bonus = 4 },
}

local GARRISON_TYPES = {
    Archer = true, Crossbowman = true, Spearman = true, Maceman = true,
    Pikeman = true, Swordsman = true, Engineer = true, Ladderman = true,
    Digger = true, Monk = true,
}
local ELITE_TYPES = {
    Knight = true, Lord = true,
}

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local function u32(v)
    local b = band(v, 0xFFFFFFFF)
    if b < 0 then return b + 4294967296 end
    return b
end

local function nextRng(ks)
    local s = tonumber(ks.rng_state) or 1337
    if s == 0 then s = 0x9E3779B9 end
    s = bxor(s, lshift(s, 13))
    s = bxor(s, rshift(s, 17))
    s = bxor(s, lshift(s, 5))
    s = u32(s)
    ks.rng_state = s
    return s
end

local function pickWeatherShock(ks, seasonSlug)
    local roll = nextRng(ks) % 100
    if roll < 70 then
        return "none"
    end
    local candidates = {}
    for i = 1, #Biomes.SHOCK_ORDER do
        local slug = Biomes.SHOCK_ORDER[i]
        local def = Biomes.SHOCK_DEFS[slug]
        if slug ~= "none" and def and def.seasons and def.seasons[seasonSlug] then
            candidates[#candidates + 1] = slug
        end
    end
    if #candidates == 0 then
        return "none"
    end
    return candidates[(nextRng(ks) % #candidates) + 1]
end

---Pure agronomy yield multiplier combining biome, season, weather shock, rotation, and fallow recovery.
function Civic.computeYieldMultiplier(biomeSlug, seasonSlug, shockSlug, plotOpts)
    local ag = Biomes.AGRONOMY
    local biomeDef = Biomes.getBySlug(biomeSlug) or Biomes.DEFS.grasslands
    local seasonDef = Biomes.SEASON_DEFS[seasonSlug] or Biomes.SEASON_DEFS.Spring
    local shockDef = Biomes.SHOCK_DEFS[shockSlug or "none"] or Biomes.SHOCK_DEFS.none

    local mult = (biomeDef.baseFertility or 1.0) * (seasonDef.yieldMultiplier or 1.0)
    local shockDelta = shockDef.yieldDelta or 0.0
    if shockSlug == "summer_drought" then
        shockDelta = shockDelta * (2.0 - (biomeDef.droughtResistance or 1.0))
    end
    mult = mult * max(0.2, 1.0 + shockDelta)

    if plotOpts then
        local fert = clamp(plotOpts.fertility or 1.0, ag.minFertility, ag.maxFertility)
        mult = mult * fert
        if plotOpts.category and Biomes.isCategoryFavored(biomeDef.slug, plotOpts.category) then
            mult = mult * ag.favoredCategoryMult
        end
        if plotOpts.repeatCount and plotOpts.repeatCount > 0 then
            local pen = max(ag.sameFamilyPenaltyFloor, 1.0 - plotOpts.repeatCount * ag.sameFamilyPenaltyPerRepeat)
            mult = mult * pen
        elseif plotOpts.rotated then
            mult = mult * ag.rotationBonus
        end
    end
    return clamp(mult, ag.minYieldMult, ag.maxYieldMult)
end

---@param world table FFI ECS World
---@param storage table StorageSystem
---@param ledger? table DerivedLedger
---@param opts? table { faction, spatial, quads, terrainView, biome, seed, monthTicks, taxTicks, rationTicks, aleTicks, spoilageTicks, popTicks, immigrationTicks, onMonthAdvance }
---@return table
function Civic.new(world, storage, ledger, opts)
    if not world then error("Civic.new requires World", 2) end
    if not storage then error("Civic.new requires StorageSystem", 2) end
    local options = opts or {}
    return setmetatable({
        world = world,
        storage = storage,
        ledger = ledger,
        spatial = options.spatial,
        quads = options.quads,
        terrainView = options.terrainView,
        faction = options.faction or 1,
        defaultBiome = options.biome or "river_valley",
        defaultSeed = options.seed or 1337,
        monthDurationTicks = options.monthTicks or Civic.DEFAULT_MONTH_TICKS,
        taxIntervalTicks = options.taxTicks or Civic.DEFAULT_TAX_TICKS,
        rationIntervalTicks = options.rationTicks or Civic.DEFAULT_RATION_TICKS,
        aleIntervalTicks = options.aleTicks or Civic.DEFAULT_ALE_TICKS,
        spoilageIntervalTicks = options.spoilageTicks or Civic.DEFAULT_SPOILAGE_TICKS,
        popIntervalTicks = options.popTicks or Civic.DEFAULT_POP_TICKS,
        immigrationIntervalTicks = options.immigrationTicks or Civic.DEFAULT_IMMIGRATION_TICKS,
        onMonthAdvance = options.onMonthAdvance,
        _stateEidByFaction = {},
    }, Civic)
end

function Civic:resetCache()
    self._stateEidByFaction = {}
end

function Civic:findStateEid(faction)
    local fac = faction or self.faction
    local cached = self._stateEidByFaction[fac]
    if cached and self.world:alive(cached) then
        local ks = self.world.pools.KingdomState:get(cached)
        if ks ~= nil and ks.faction == fac then
            return cached
        end
    end
    local pool = self.world.pools.KingdomState
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if self.world:alive(eid) and pool.data[i].faction == fac then
            self._stateEidByFaction[fac] = eid
            return eid
        end
    end
    return 0
end

---Ensures an authoritative SK_KingdomState entity exists for faction and returns its cdata struct.
function Civic:ensureState(faction, initOpts)
    local fac = faction or self.faction
    local existingEid = self:findStateEid(fac)
    if existingEid ~= 0 then
        return self.world.pools.KingdomState:get(existingEid), existingEid
    end
    local opts = initOpts or {}
    local eid = self.world:create()
    local ks = self.world:add("KingdomState", eid)
    local month = clamp(floor(opts.month or 3), 1, 12)
    local seasonSlug = Biomes.getSeasonForMonth(month)
    local biomeSlug = opts.biome or self.defaultBiome
    if not Biomes.DEFS[biomeSlug] then biomeSlug = "grasslands" end

    ks.gold = floor(opts.gold or Civic.DEFAULT_START_GOLD)
    ks.popularity_fp = floor((opts.popularity or Civic.DEFAULT_START_POPULARITY) * 100 + 0.5)
    ks.tax_gold_earned = 0
    ks.trade_gold_earned = 0
    ks.total_gold_spent = 0
    ks.year = floor(opts.year or 1000)
    ks.month = month
    ks.season_id = Biomes.SEASON_REGISTRY:requireId(seasonSlug)
    ks.biome_id = Biomes.REGISTRY:requireId(biomeSlug)
    ks.weather_shock_id = Biomes.SHOCK_REGISTRY:requireId("none")
    ks.tax_level_id = Variants.TAX_REGISTRY:requireId(opts.taxLevel or "NoTaxes")
    ks.ration_commoners_id = Variants.RATION_REGISTRY:requireId(opts.rationLevel or "NormalRations")
    ks.ration_garrison_id = Variants.RATION_REGISTRY:requireId(opts.rationLevel or "NormalRations")
    ks.ration_elite_id = Variants.RATION_REGISTRY:requireId(opts.rationLevel or "NormalRations")
    ks.faction = fac
    ks.housing_cap = Civic.KEEP_BASE_HOUSING
    ks.productivity_pct = 100
    ks.levy_counter = 0
    ks.royal_favor = 50
    ks.rng_state = u32((opts.seed or self.defaultSeed) + fac * 9973)
    if ks.rng_state == 0 then ks.rng_state = 1337 end
    ks.tax_mood = Variants.TAX_MOOD_LEVELS[opts.taxLevel or "NoTaxes"] or 0
    ks.ration_mood = Variants.RATION_MOOD_LEVELS[opts.rationLevel or "NormalRations"] or 0

    self._stateEidByFaction[fac] = eid
    return ks, eid
end

function Civic:getState(faction)
    return self:ensureState(faction)
end

-- Treasury helpers (backed strictly by SK_KingdomState.gold)
function Civic:getGold(faction)
    return tonumber(self:ensureState(faction).gold)
end

function Civic:addGold(faction, amount)
    local ks = self:ensureState(faction)
    local delta = floor(tonumber(amount) or 0)
    ks.gold = max(0, ks.gold + delta)
    return tonumber(ks.gold)
end

function Civic:spendGold(faction, amount)
    local ks = self:ensureState(faction)
    local cost = floor(tonumber(amount) or 0)
    if cost <= 0 then return true end
    if ks.gold < cost then return false end
    ks.gold = ks.gold - cost
    ks.total_gold_spent = ks.total_gold_spent + cost
    return true
end

function Civic:makeTreasury(faction)
    local fac = faction or self.faction
    local selfCivic = self
    return {
        getGold = function() return selfCivic:getGold(fac) end,
        addGold = function(n) return selfCivic:addGold(fac, n) end,
        spendGold = function(n) return selfCivic:spendGold(fac, n) end,
    }
end

-- Policy setters
function Civic:setTaxLevel(faction, slugOrId)
    local ks = self:ensureState(faction)
    local id = type(slugOrId) == "number" and slugOrId or Variants.TAX_REGISTRY:id(slugOrId)
    local slug = id and Variants.TAX_REGISTRY:slug(id)
    if not slug then return false end
    ks.tax_level_id = id
    ks.tax_mood = Variants.TAX_MOOD_LEVELS[slug] or 0
    self:recomputeFactors(faction)
    return true
end

function Civic:setRationLevel(faction, tier, slugOrId)
    local ks = self:ensureState(faction)
    local id = type(slugOrId) == "number" and slugOrId or Variants.RATION_REGISTRY:id(slugOrId)
    local slug = id and Variants.RATION_REGISTRY:slug(id)
    if not slug then return false end
    if tier == "all" or tier == nil or tier == "commoners" then
        ks.ration_commoners_id = id
    end
    if tier == "all" or tier == "garrison" then
        ks.ration_garrison_id = id
    end
    if tier == "all" or tier == "elite" then
        ks.ration_elite_id = id
    end
    self:recomputeFactors(faction)
    return true
end

function Civic:getTaxLevel(faction)
    local ks = self:ensureState(faction)
    return Variants.TAX_REGISTRY:slug(ks.tax_level_id) or "NoTaxes"
end

function Civic:getRationLevel(faction, tier)
    local ks = self:ensureState(faction)
    if tier == "garrison" then
        return Variants.RATION_REGISTRY:slug(ks.ration_garrison_id) or "NormalRations"
    elseif tier == "elite" then
        return Variants.RATION_REGISTRY:slug(ks.ration_elite_id) or "NormalRations"
    end
    return Variants.RATION_REGISTRY:slug(ks.ration_commoners_id) or "NormalRations"
end

function Civic:setDate(faction, month, year)
    local ks = self:ensureState(faction)
    ks.month = clamp(floor(month or ks.month), 1, 12)
    if year then ks.year = max(1, floor(year)) end
    local seasonSlug = Biomes.getSeasonForMonth(ks.month)
    ks.season_id = Biomes.SEASON_REGISTRY:requireId(seasonSlug)
end

function Civic:setWeatherShock(faction, shockSlug)
    local ks = self:ensureState(faction)
    local id = Biomes.SHOCK_REGISTRY:id(shockSlug)
    if not id then return false end
    ks.weather_shock_id = id
    return true
end

---Counts active unit entities grouped into civic ration tiers + idle peasants.
function Civic:getPopulationBreakdown(faction)
    local fac = faction or self.faction
    local world = self.world
    local unitPool = world.pools.Unit
    local jobPool = world.pools.Job
    local commoners, garrison, elite, idlePeasants = 0, 0, 0, 0
    local peasantTypeId = Units.REGISTRY:requireId("Peasant")
    local idleEids = {}

    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) then
            local u = unitPool.data[i]
            if u.faction == fac then
                local slug = Units.REGISTRY:slug(u.unit_type_id)
                if slug and ELITE_TYPES[slug] then
                    elite = elite + 1
                elseif slug and GARRISON_TYPES[slug] then
                    garrison = garrison + 1
                elseif slug then
                    local udef = Units.DEFS[slug]
                    if udef and (udef.kind == "peasant" or udef.kind == "worker") then
                        commoners = commoners + 1
                        if u.unit_type_id == peasantTypeId then
                            local job = jobPool:get(eid)
                            if job == nil or job.role == 0 then
                                idlePeasants = idlePeasants + 1
                                idleEids[#idleEids + 1] = eid
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(idleEids)
    return {
        total = commoners + garrison + elite,
        commoners = commoners,
        garrison = garrison,
        elite = elite,
        idlePeasants = idlePeasants,
        idleEids = idleEids,
    }
end

---Counts housing capacity, inns, religion structures, and fear/good factor from ECS Structures.
function Civic:scanStructures(faction)
    local fac = faction or self.faction
    local world = self.world
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local housingCap = 0
    local hasKeep = false
    local innCount = 0
    local chapelCount, churchCount, cathedralCount = 0, 0, 0
    local religionCap = 0
    local religionBonusMax = 0
    local fearSum = 0
    local campfirePos = nil
    local keepPos = nil

    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool.data[i]
            if st.faction == fac then
                local def = Prefabs.getById(st.prefab_id)
                if def then
                    if def.keepTier and def.keepTier > 0 then
                        hasKeep = true
                        if not keepPos then
                            local pos = posPool:get(eid)
                            if pos ~= nil then keepPos = { gx = pos.gx, gy = pos.gy } end
                        end
                    end
                    if def.housingCap and def.housingCap > 0 then
                        housingCap = housingCap + def.housingCap
                    end
                    if def.slug == "Inn" and st.sleeping == 0 then
                        innCount = innCount + 1
                    end
                    local rel = Civic.RELIGION_SPECS[def.slug]
                    if rel and st.sleeping == 0 then
                        if def.slug == "Chapel" then chapelCount = chapelCount + 1
                        elseif def.slug == "Church" then churchCount = churchCount + 1
                        elseif def.slug == "Cathedral" then cathedralCount = cathedralCount + 1
                        end
                        religionCap = religionCap + rel.coverage
                        religionBonusMax = religionBonusMax + rel.bonus
                    end
                    if def.fearDelta and def.fearDelta ~= 0 then
                        fearSum = fearSum + def.fearDelta
                    end
                    if def.slug == "Campfire" and not campfirePos then
                        local pos = posPool:get(eid)
                        if pos ~= nil then campfirePos = { gx = pos.gx, gy = pos.gy } end
                    end
                end
            end
        end
    end

    if hasKeep then
        housingCap = housingCap + Civic.KEEP_BASE_HOUSING
    end

    return {
        housingCap = housingCap,
        hasKeep = hasKeep,
        innCount = innCount,
        chapelCount = chapelCount,
        churchCount = churchCount,
        cathedralCount = cathedralCount,
        religionCap = religionCap,
        religionBonusMax = min(8, religionBonusMax),
        fearFactor = clamp(fearSum, -5, 5),
        campfirePos = campfirePos,
        keepPos = keepPos,
    }
end

---Recomputes structural civic factors (housing, overcrowding, religion, fear/good, diversity, productivity).
function Civic:recomputeFactors(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local popInfo = self:getPopulationBreakdown(fac)
    local stInfo = self:scanStructures(fac)
    local pop = popInfo.total

    ks.housing_cap = min(65535, stInfo.housingCap)
    ks.fear_factor = stInfo.fearFactor

    if pop > stInfo.housingCap and stInfo.housingCap >= 0 then
        ks.overcrowding_mood = -min(12, ceil((pop - stInfo.housingCap) * 0.5))
    else
        ks.overcrowding_mood = 0
    end

    local blessedPct = 0
    if stInfo.religionCap > 0 then
        blessedPct = pop > 0 and min(100, floor(stInfo.religionCap * 100 / pop)) or 100
    end
    ks.blessed_pct = blessedPct
    ks.religion_mood = stInfo.religionBonusMax > 0
        and floor(stInfo.religionBonusMax * blessedPct / 100 + 0.5)
        or 0

    local variety = 0
    if self.ledger then
        variety = self.ledger:getFoodDiversityCount()
    else
        for i = 1, #Variants.FOODS do
            if self.storage:getTotalPhysical(fac, Variants.FOODS[i]) > 0 then
                variety = variety + 1
            end
        end
    end
    variety = clamp(variety, 0, 4)
    ks.food_variety_count = variety
    ks.diversity_bonus = Variants.FOOD_DIVERSITY_BONUS[variety + 1] or 0

    local taxSlug = self:getTaxLevel(fac)
    if taxSlug == "NoTaxes" then
        ks.tax_mood = 0
    end

    local commonSlug = self:getRationLevel(fac, "commoners")
    local garrisonSlug = self:getRationLevel(fac, "garrison")
    local eliteSlug = self:getRationLevel(fac, "elite")
    local prodDelta
    if pop > 0 then
        prodDelta = (popInfo.commoners * (Variants.TIER_PRODUCTIVITY_DELTAS[commonSlug] or 0)
            + popInfo.garrison * (Variants.TIER_PRODUCTIVITY_DELTAS[garrisonSlug] or 0)
            + popInfo.elite * (Variants.TIER_PRODUCTIVITY_DELTAS[eliteSlug] or 0)) / pop
    else
        prodDelta = Variants.TIER_PRODUCTIVITY_DELTAS[commonSlug] or 0
    end
    local fearProdDelta = -ks.fear_factor * 0.05
    local prodMult = clamp(1.0 + prodDelta + fearProdDelta, 0.5, 1.5)
    ks.productivity_pct = floor(prodMult * 100 + 0.5)
end

function Civic:getPopularityTarget(faction)
    local ks = self:ensureState(faction)
    local sum = 50
        + ks.tax_mood
        + ks.ration_mood
        + ks.diversity_bonus
        + ks.ale_mood
        + ks.religion_mood
        + ks.fear_factor
        + ks.overcrowding_mood
    return clamp(sum, 0, 100)
end

function Civic:getPopularityBreakdown(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local target = self:getPopularityTarget(fac)
    return {
        current = ks.popularity_fp / 100.0,
        target = target,
        base = 50,
        tax = ks.tax_mood,
        rations = ks.ration_mood,
        diversity = ks.diversity_bonus,
        ale = ks.ale_mood,
        religion = ks.religion_mood,
        fearGood = ks.fear_factor,
        overcrowding = ks.overcrowding_mood,
        productivityPct = ks.productivity_pct,
        blessedPct = ks.blessed_pct,
        aleCoveragePct = ks.ale_coverage_pct,
        foodVariety = ks.food_variety_count,
    }
end

function Civic:setPopularityImmediate(faction, val)
    local ks = self:ensureState(faction)
    ks.popularity_fp = floor(clamp(val, 0, 100) * 100 + 0.5)
end

---Executes one tax/bribe cycle.
function Civic:processTaxTick(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local popInfo = self:getPopulationBreakdown(fac)
    local pop = popInfo.total
    local slug = self:getTaxLevel(fac)
    local rate = Variants.TAX_LEVELS[slug] or 0
    local mood = Variants.TAX_MOOD_LEVELS[slug] or 0

    local delta = 0
    if pop > 0 and rate ~= 0 then
        if rate > 0 then
            delta = floor(pop * rate + 0.5)
        else
            delta = -floor(pop * (-rate) + 0.5)
        end
    end

    if delta < 0 and ks.gold < -delta then
        ks.tax_mood = 0
        return 0, false
    end

    ks.gold = ks.gold + delta
    if delta > 0 then
        ks.tax_gold_earned = ks.tax_gold_earned + delta
    elseif delta < 0 then
        ks.total_gold_spent = ks.total_gold_spent + (-delta)
    end
    ks.tax_mood = mood
    return delta, true
end

---Executes one stratified ration cycle withdrawing highest-spoilage foods from Granaries first.
function Civic:processRationTick(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local popInfo = self:getPopulationBreakdown(fac)
    local pop = popInfo.total

    local tiers = {
        { key = "commoners", count = popInfo.commoners, slug = self:getRationLevel(fac, "commoners") },
        { key = "garrison",  count = popInfo.garrison,  slug = self:getRationLevel(fac, "garrison") },
        { key = "elite",     count = popInfo.elite,     slug = self:getRationLevel(fac, "elite") },
    }

    local totalConsumed = 0
    local weightedMood = 0
    local consumedVariants = {}

    local function consumeFoodBatch(need)
        local rem = need
        local got = 0
        -- Withdraw most perishable food across all Granary food categories
        while rem > 0 do
            local bestCat = nil
            local bestSpoil = -1
            for i = 1, #Variants.FOODS do
                local phys = Variants.FOODS[i]
                if self.storage:getTotalPhysical(fac, phys) > 0 then
                    local pads = self.storage:getPadEntityIds(fac, "granary")
                    local padPool = self.world.pools.StoragePad
                    for p = 1, #pads do
                        local pad = padPool:get(pads[p])
                        local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
                        for s = 0, cap - 1 do
                            local slot = pad.slots[s]
                            if slot.variant_id ~= 0 and slot.qty > 0 then
                                local def = Variants.getById(slot.variant_id)
                                if def and def.physicalResource == phys and def.spoilageRate > bestSpoil then
                                    bestSpoil = def.spoilageRate
                                    bestCat = phys
                                end
                            end
                        end
                    end
                end
            end
            if not bestCat then break end
            local taken, breakdown = self.storage:withdrawPhysical(fac, bestCat, rem, Storage.POLICY.HIGHEST_SPOILAGE, { allowPartial = true })
            if taken <= 0 then break end
            rem = rem - taken
            got = got + taken
            for b = 1, #breakdown do
                consumedVariants[#consumedVariants + 1] = breakdown[b]
            end
        end
        return got
    end

    for i = 1, #tiers do
        local t = tiers[i]
        if t.count > 0 then
            local mult = Variants.RATION_LEVELS[t.slug] or 0
            local targetMood = Variants.RATION_MOOD_LEVELS[t.slug] or 0
            local need = (mult > 0) and max(1, floor(t.count * mult + 0.5)) or 0
            local got = need > 0 and consumeFoodBatch(need) or 0
            totalConsumed = totalConsumed + got
            local tierMood = targetMood
            if need > 0 and got < need then
                local ratio = got / need
                tierMood = floor((-8) + (targetMood - (-8)) * ratio + 0.5)
            end
            weightedMood = weightedMood + tierMood * t.count
        end
    end

    if pop > 0 then
        ks.ration_mood = floor(weightedMood / pop + 0.5)
    else
        ks.ration_mood = Variants.RATION_MOOD_LEVELS[tiers[1].slug] or 0
    end
    self:recomputeFactors(fac)
    return totalConsumed, consumedVariants
end

---Executes one Inn ale coverage cycle.
function Civic:processAleTick(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local popInfo = self:getPopulationBreakdown(fac)
    local stInfo = self:scanStructures(fac)
    local inns = stInfo.innCount
    if inns <= 0 then
        ks.ale_coverage_pct = 0
        ks.ale_mood = 0
        return 0
    end
    local supplied = 0
    for _ = 1, inns do
        local got = self.storage:withdrawPhysical(fac, "ale", 1, Storage.POLICY.HIGHEST_SPOILAGE)
        if got > 0 then
            supplied = supplied + 1
        end
    end
    local coverage = 0
    if supplied > 0 then
        coverage = popInfo.total > 0 and min(100, floor(supplied * 30 * 100 / popInfo.total)) or 100
    end
    ks.ale_coverage_pct = coverage
    if supplied == 0 then
        ks.ale_mood = 0
    elseif coverage >= 100 then
        ks.ale_mood = min(8, 4 + max(0, supplied - 1))
    else
        ks.ale_mood = floor(coverage * 4 / 100 + 0.5)
    end
    return supplied
end

---Executes one seasonal spoilage pass across every individual StoragePad slot (basis-point exact).
function Civic:processSpoilageTick(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local seasonSlug = Biomes.SEASON_REGISTRY:slug(ks.season_id) or "Spring"
    local shockSlug = Biomes.SHOCK_REGISTRY:slug(ks.weather_shock_id) or "none"
    local seasonDef = Biomes.SEASON_DEFS[seasonSlug] or Biomes.SEASON_DEFS.Spring
    local shockDef = Biomes.SHOCK_DEFS[shockSlug] or Biomes.SHOCK_DEFS.none

    local pads = self.storage:getPadEntityIds(fac, nil)
    local padPool = self.world.pools.StoragePad
    local posPool = self.world.pools.Position
    local totalLost = 0
    local anyChanged = false

    for i = 1, #pads do
        local padEid = pads[i]
        local pad = padPool:get(padEid)
        local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
        local padChanged = false
        for s = 0, cap - 1 do
            local slot = pad.slots[s]
            if slot.variant_id ~= 0 and slot.qty > 0 then
                local def = Variants.getById(slot.variant_id)
                if def and def.spoilageRate and def.spoilageRate > 0 then
                    local effMult = max(0.0, (seasonDef.spoilageMultiplier or 1.0) + (shockDef.spoilageDelta or 0.0))
                    local effRate = def.spoilageRate * effMult
                    if effRate > 0 then
                        local rateBp = floor(effRate * 10000 + 0.5)
                        local totalBp = pad.spoil_bp[s] + slot.qty * rateBp
                        if totalBp >= 10000 then
                            local lost = min(slot.qty, floor(totalBp / 10000))
                            local remBp = totalBp - lost * 10000
                            slot.qty = slot.qty - lost
                            totalLost = totalLost + lost
                            padChanged = true
                            if slot.qty == 0 then
                                slot.variant_id = 0
                                pad.spoil_bp[s] = 0
                            else
                                pad.spoil_bp[s] = min(65535, remBp)
                            end
                            if self.ledger and self.ledger.recordFlow then
                                self.ledger:recordFlow(def.id, -lost)
                            end
                        else
                            pad.spoil_bp[s] = min(65535, totalBp)
                        end
                    end
                end
            end
        end
        if padChanged then
            anyChanged = true
            local pos = posPool:get(padEid)
            if pos ~= nil then
                self.world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
            end
        end
    end

    if anyChanged then
        ks.spoilage_lost_total = ks.spoilage_lost_total + totalLost
        self.storage:bumpVersion()
    end
    return totalLost
end

---Spawns a Peasant entity at (gx, gy) linked into Spatial and returns its eid.
function Civic:spawnPeasant(faction, gx, gy)
    local fac = faction or self.faction
    local world = self.world
    local tx = clamp(floor(gx or floor(world.worldW * 0.5)), 0, world.worldW - 1)
    local ty = clamp(floor(gy or floor(world.worldH * 0.5)), 0, world.worldH - 1)
    local eid = world:create()

    local elevPx = 0
    if self.terrainView then
        elevPx = floor(self.terrainView:getElevation(tx, ty) * 16 + 0.5)
    end
    local pos = world:add("Position", eid)
    pos.gx = tx
    pos.gy = ty
    pos.fx = tx * FX_ONE + 512
    pos.fy = ty * FX_ONE + 512
    pos.elev_px = elevPx
    pos.layer = 0
    pos.dir = 0
    pos.next_in_tile = 0

    local u = world:add("Unit", eid)
    u.unit_type_id = Units.REGISTRY:requireId("Peasant")
    u.faction = fac
    u.palette = fac
    u.flags = 0
    u.mood = 50
    u.mount_flags = 0

    local udef = Units.DEFS.Peasant
    local hp = world:add("Health", eid)
    hp.hp = udef and udef.maxHealth or 50
    hp.max_hp = hp.hp
    hp.armor = udef and udef.armor or 0
    hp.faction = fac
    hp.damage_state = 0

    local job = world:add("Job", eid)
    job.role = 0
    job.stage = 0

    local mot = world:add("Motion", eid)
    mot.prev_fx = pos.fx
    mot.prev_fy = pos.fy
    mot.speed_fx = Units.DEFAULT_STRAIGHT_SPEED_FX

    local vis = world:add("Visual", eid)
    local qid = 0
    local vflags = 0
    if self.quads then
        qid = self.quads:getLegacyQuadId("body_peasant_walk_s (1)") or 0
        if qid == 0 then
            qid = self.quads:getLegacyQuadId("body_peasant_idle (1)") or 0
        end
        vflags = 0
    end
    vis.quad_id = qid
    vis.flags = vflags
    vis.palette = (fac and fac > 0) and fac or 1

    if self.spatial and self.spatial.linkEntity then
        self.spatial:linkEntity(eid)
    end
    world:markChunkDirty(rshift(tx, CHUNK_SHIFT), rshift(ty, CHUNK_SHIFT))
    return eid
end

---Executes one Campfire immigration / emigration evaluation.
function Civic:processImmigrationTick(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local popVal = ks.popularity_fp / 100.0
    local popInfo = self:getPopulationBreakdown(fac)
    local stInfo = self:scanStructures(fac)
    ks.housing_cap = min(65535, stInfo.housingCap)

    local anchor = stInfo.campfirePos or stInfo.keepPos or { gx = floor(self.world.worldW * 0.5), gy = floor(self.world.worldH * 0.5) }
    if popVal >= 55 and popInfo.total < stInfo.housingCap then
        local eid = self:spawnPeasant(fac, anchor.gx, anchor.gy)
        return 1, eid
    elseif popVal < 50 and #popInfo.idleEids > 0 then
        local victim = popInfo.idleEids[#popInfo.idleEids]
        if self.spatial and self.spatial.unlinkEntity then
            self.spatial:unlinkEntity(victim)
        end
        local pos = self.world.pools.Position:get(victim)
        if pos ~= nil then
            self.world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
        end
        self.world:destroy(victim)
        return -1, victim
    end
    return 0, 0
end

---Advances the calendar by one month, rolling deterministic seasonal weather shocks.
function Civic:advanceMonth(faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)
    local prevSeason = Biomes.SEASON_REGISTRY:slug(ks.season_id) or "Spring"
    local nextMonth = ks.month + 1
    if nextMonth > 12 then
        nextMonth = 1
        ks.year = ks.year + 1
    end
    ks.month = nextMonth
    local nextSeason = Biomes.getSeasonForMonth(nextMonth)
    ks.season_id = Biomes.SEASON_REGISTRY:requireId(nextSeason)

    local shockSlug = Biomes.SHOCK_REGISTRY:slug(ks.weather_shock_id) or "none"
    if nextSeason ~= prevSeason then
        shockSlug = pickWeatherShock(ks, nextSeason)
        ks.weather_shock_id = Biomes.SHOCK_REGISTRY:requireId(shockSlug)
    end
    if self.onMonthAdvance then
        self.onMonthAdvance(fac, nextMonth, tonumber(ks.year), nextSeason, shockSlug)
    end
    return nextMonth, tonumber(ks.year), nextSeason, shockSlug
end

function Civic:getCalendar(faction)
    local ks = self:ensureState(faction)
    local seasonSlug = Biomes.SEASON_REGISTRY:slug(ks.season_id) or "Spring"
    local shockSlug = Biomes.SHOCK_REGISTRY:slug(ks.weather_shock_id) or "none"
    local biomeSlug = Biomes.REGISTRY:slug(ks.biome_id) or "grasslands"
    local shockDef = Biomes.SHOCK_DEFS[shockSlug] or Biomes.SHOCK_DEFS.none
    return {
        month = ks.month,
        year = tonumber(ks.year),
        season = seasonSlug,
        biome = biomeSlug,
        weatherShock = shockSlug,
        weatherLabel = shockDef.label or "Normal Season",
        spoilageLostTotal = tonumber(ks.spoilage_lost_total),
    }
end

---Steps one deterministic 30 Hz fixed simulation tick for self.faction.
function Civic:step(_dt, _tick, faction)
    local fac = faction or self.faction
    local ks = self:ensureState(fac)

    ks.day_ticks = ks.day_ticks + 1
    if ks.day_ticks >= self.monthDurationTicks then
        ks.day_ticks = 0
        self:advanceMonth(fac)
    end

    ks.tax_ticks = ks.tax_ticks + 1
    if ks.tax_ticks >= self.taxIntervalTicks then
        ks.tax_ticks = 0
        self:processTaxTick(fac)
    end

    ks.ration_ticks = ks.ration_ticks + 1
    if ks.ration_ticks >= self.rationIntervalTicks then
        ks.ration_ticks = 0
        self:processRationTick(fac)
    end

    ks.ale_ticks = ks.ale_ticks + 1
    if ks.ale_ticks >= self.aleIntervalTicks then
        ks.ale_ticks = 0
        self:processAleTick(fac)
    end

    ks.spoilage_ticks = ks.spoilage_ticks + 1
    if ks.spoilage_ticks >= self.spoilageIntervalTicks then
        ks.spoilage_ticks = 0
        self:processSpoilageTick(fac)
    end

    ks.pop_ticks = ks.pop_ticks + 1
    if ks.pop_ticks >= self.popIntervalTicks then
        ks.pop_ticks = 0
        self:recomputeFactors(fac)
        local targetFp = self:getPopularityTarget(fac) * 100
        local cur = ks.popularity_fp
        local stepFp = 200 -- up to 2.0 popularity per sim second
        if cur < targetFp then
            ks.popularity_fp = min(targetFp, cur + stepFp)
        elseif cur > targetFp then
            ks.popularity_fp = max(targetFp, cur - stepFp)
        end
    end

    ks.immigration_ticks = ks.immigration_ticks + 1
    if ks.immigration_ticks >= self.immigrationIntervalTicks then
        ks.immigration_ticks = 0
        self:processImmigrationTick(fac)
    end
end

-- Helper sanity check referencing VisualFlags cleanly
Civic.VISUAL_FLAGS = VisualFlags

return Civic
