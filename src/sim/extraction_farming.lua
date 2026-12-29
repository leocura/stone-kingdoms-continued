-- Unified Extraction, Farming, Livestock, Wildlife Herds, Healer Patrol & Ambient Townfolk System.
-- Runs deterministically at 30 Hz over pure FFI ECS components (SK_Workshop, SK_Job, SK_Flora,
-- SK_Deposit, SK_Unit, SK_Position, SK_Motion). Zero Lua-table authoritative state, zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Biomes = require("src.data.biomes")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Variants = require("src.data.variants")
local Recipes = require("src.data.recipes")
local VisualFlags = require("src.core.visual_flags")
local Jobs = require("src.sim.jobs")
local Civic = require("src.sim.civic")
local Kinematics = require("src.sim.kinematics")

local band, bor, bnot, bxor, lshift, rshift = bit.band, bit.bor, bit.bnot, bit.bxor, bit.lshift, bit.rshift
local floor, max, min = math.floor, math.max, math.min

local FX_ONE = FfiDefs.FX_ONE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local STAGE = Jobs.STAGE
local BACKOFF_TICKS = 30

local WOODCUTTER_PREFAB_ID = Prefabs.REGISTRY:requireId("WoodcutterHut")
local QUARRY_PREFAB_ID = Prefabs.REGISTRY:requireId("Quarry")
local OX_TETHER_PREFAB_ID = Prefabs.REGISTRY:requireId("OxTether")
local MINE_PREFAB_ID = Prefabs.REGISTRY:requireId("Mine")
local PITCH_RIG_PREFAB_ID = Prefabs.REGISTRY:requireId("PitchRig")
local HUNTER_PREFAB_ID = Prefabs.REGISTRY:requireId("HunterHut")
local WHEAT_FARM_PREFAB_ID = Prefabs.REGISTRY:requireId("WheatFarm")
local HOPS_FARM_PREFAB_ID = Prefabs.REGISTRY:requireId("HopsFarm")
local ORCHARD_PREFAB_ID = Prefabs.REGISTRY:requireId("Orchard")
local DAIRY_FARM_PREFAB_ID = Prefabs.REGISTRY:requireId("DairyFarm")
local APOTHECARY_PREFAB_ID = Prefabs.REGISTRY:requireId("Apothecary")

local OAK_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("OakTree")
local PINE_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("PineTree")
local BIRCH_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("BirchTree")
local CHESTNUT_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("ChestnutTree")
local SHRUB_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("Shrub")
local ORCHARD_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("OrchardTree")

local STONE_DEPOSIT_ID = Prefabs.DEPOSIT_REGISTRY:requireId("stone")
local IRON_DEPOSIT_ID = Prefabs.DEPOSIT_REGISTRY:requireId("iron")
local PITCH_DEPOSIT_ID = Prefabs.DEPOSIT_REGISTRY:requireId("pitch")

local OAK_TIMBER_ID = Variants.REGISTRY:requireId("oak_timber")
local PINE_TIMBER_ID = Variants.REGISTRY:requireId("pine_timber")
local FIELDSTONE_ID = Variants.REGISTRY:requireId("fieldstone")
local IRON_ORE_ID = Variants.REGISTRY:requireId("iron_ore")
local PITCH_ID = Variants.REGISTRY:requireId("pitch")
local VENISON_ID = Variants.REGISTRY:requireId("venison")

local OX_TYPE_ID = Units.REGISTRY:requireId("Ox")
local COW_TYPE_ID = Units.REGISTRY:requireId("Cow")
local DEER_TYPE_ID = Units.REGISTRY:requireId("Deer")
local RABBIT_TYPE_ID = Units.REGISTRY:requireId("Rabbit")
local DOG_TYPE_ID = Units.REGISTRY:requireId("Dog")

local AMBIENT_TYPES = { "TownMan", "TownLady", "TownBoy", "TownGirl", "TownMother", "TownTrader" }
local AMBIENT_TYPE_IDS = {}
for i = 1, #AMBIENT_TYPES do
    AMBIENT_TYPE_IDS[Units.REGISTRY:requireId(AMBIENT_TYPES[i])] = true
end

local STUMP_QUADS = {
    [OAK_SPECIES_ID] = "tree_oak_stump",
    [PINE_SPECIES_ID] = "tree_pine_stump",
    [BIRCH_SPECIES_ID] = "tree_birch_stump",
    [CHESTNUT_SPECIES_ID] = "tree_chestnut_stump",
}

local CROP_FAMILY_IDS = {
    grain = 1,
    flax = 2,
    roots = 3,
    hops = 4,
    apples = 5,
    cheese = 6,
}

local UNIT_SPRITES = {
    Ox         = "body_ox_walk_s (1)",
    OxCarry    = "body_ox_walk_stone_s (1)",
    Cow        = "body_cow_walk_s (1)",
    Deer       = "body_deer_walk_s (1)",
    Rabbit     = "body_rabbit_long_idle_s (1)",
    Dog        = "body_dog_walk_s (1)",
    TownMan    = "body_peasant_walk_s (1)",
    TownLady   = "body_lady_walk_s (1)",
    TownBoy    = "body_boy_walk_s (1)",
    TownGirl   = "body_girl_walk_s (1)",
    TownMother = "body_mother_walk_s (1)",
    TownTrader = "body_horse_trader_walk_s (1)",
}

local ExtractionFarming = {}
ExtractionFarming.__index = ExtractionFarming

ExtractionFarming.MAX_QUARRY_STAGED_STONE = 64
ExtractionFarming.MAX_DAIRY_STAGED_HIDES = 16
ExtractionFarming.MAX_DEER_HERD = 8
ExtractionFarming.MAX_RABBIT_HERD = 6

local function u32(v)
    local b = band(v, 0xFFFFFFFF)
    if b < 0 then return b + 4294967296 end
    return b
end

local function stepRng(self)
    local s = self.rngState
    if s == 0 then s = 0x9E3779B9 end
    s = bxor(s, lshift(s, 13))
    s = bxor(s, rshift(s, 17))
    s = bxor(s, lshift(s, 5))
    s = u32(s)
    self.rngState = s
    return s
end

local function getKingdomInfo(world, fac)
    local pool = world.pools.KingdomState
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if world:alive(eid) and pool.data[i].faction == fac then
            local ks = pool.data[i]
            return Biomes.REGISTRY:slug(ks.biome_id) or "grasslands",
                Biomes.SEASON_REGISTRY:slug(ks.season_id) or "Spring",
                Biomes.SHOCK_REGISTRY:slug(ks.weather_shock_id) or "none"
        end
    end
    return "grasslands", "Spring", "none"
end

local function markChunkDirty(world, gx, gy)
    world:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
end

local function findDepositUnderEntity(world, spatial, eid, depositKindId)
    if not spatial then
        return 0
    end
    local x0, y0, w, h = Jobs.getEntityFootprintRect(world, eid)
    local depPool = world.pools.Deposit
    local posPool = world.pools.Position
    local headEid = spatial.headEid
    local ww = world.worldW
    local bestEid = 0
    local bestAmt = 0
    for gy = y0, min(world.worldH - 1, y0 + h - 1) do
        local rowOff = gy * ww
        for gx = x0, min(world.worldW - 1, x0 + w - 1) do
            local cur = headEid[rowOff + gx]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local pos = posPool:get(cur)
                if not pos then break end
                local nxt = pos.next_in_tile
                if world:alive(cur) and pos.gx == gx and pos.gy == gy then
                    local dep = depPool:get(cur)
                    if dep ~= nil and dep.kind == depositKindId and dep.amount > bestAmt then
                        bestAmt = dep.amount
                        bestEid = cur
                    end
                end
                cur = nxt
            end
        end
    end
    return bestEid
end

local function findNearestWalkableTile(self, cx, cy, maxRadius)
    local world = self.world
    local nav = self.navSurface
    local rMax = maxRadius or 5
    for r = 0, rMax do
        for dy = -r, r do
            for dx = -r, r do
                if r == 0 or math.abs(dx) == r or math.abs(dy) == r then
                    local tx, ty = cx + dx, cy + dy
                    if tx >= 0 and ty >= 0 and tx < world.worldW and ty < world.worldH then
                        if nav == nil or nav:isWalkable(tx, ty, 0, FfiDefs.ACCESS_AUTO_GATE_PLAYER) then
                            return tx, ty
                        end
                    end
                end
            end
        end
    end
    return max(0, min(world.worldW - 1, cx)), max(0, min(world.worldH - 1, cy))
end

local function spawnSimpleUnit(self, unitSlug, fac, gx, gy, workplaceEid)
    local world = self.world
    if world.pools.Unit.count >= world.pools.Unit.capacity then
        return 0
    end
    local udef = Units.getBySlug(unitSlug)
    if not udef then
        return 0
    end
    local tx, ty = findNearestWalkableTile(self, floor(gx), floor(gy), 4)
    local eid = world:create()

    local pos = world:add("Position", eid)
    pos.gx = tx
    pos.gy = ty
    pos.fx = tx * FX_ONE + 512
    pos.fy = ty * FX_ONE + 512
    pos.elev_px = self.terrainView and floor(self.terrainView:getElevation(tx, ty) * 16 + 0.5) or 0
    pos.layer = 0
    pos.dir = 0
    pos.next_in_tile = 0

    local u = world:add("Unit", eid)
    u.unit_type_id = udef.id
    u.faction = fac
    u.palette = fac
    u.flags = 0
    u.mood = 50
    u.mount_flags = 0

    local hp = world:add("Health", eid)
    hp.hp = udef.maxHealth or 40
    hp.max_hp = hp.hp
    hp.armor = udef.armor or 0
    hp.faction = fac
    hp.damage_state = 0

    local mot = world:add("Motion", eid)
    mot.prev_fx = pos.fx
    mot.prev_fy = pos.fy
    mot.speed_fx = max(256, floor(Units.DEFAULT_STRAIGHT_SPEED_FX * (udef.moveSpeed or 0.6) + 0.5))

    local job = world:add("Job", eid)
    job.role = 0
    job.stage = STAGE.IDLE
    job.workplace_eid = workplaceEid or 0

    local vis = world:add("Visual", eid)
    local qkey = UNIT_SPRITES[unitSlug]
    if self.quads and qkey then
        vis.quad_id = self.quads:getLegacyQuadId(qkey) or 0
    end
    vis.flags = 0
    vis.palette = fac

    if self.spatial then
        self.spatial:linkEntity(eid)
    end
    markChunkDirty(world, tx, ty)
    return eid
end

---@param world table FFI ECS World
---@param jobs table JobSystem
---@param storage table StorageSystem
---@param opts? table { spatial, navSurface, terrainView, quads, faction, seed }
---@return table
function ExtractionFarming.new(world, jobs, storage, opts)
    if not world then error("ExtractionFarming.new requires World", 2) end
    if not jobs then error("ExtractionFarming.new requires JobSystem", 2) end
    if not storage then error("ExtractionFarming.new requires StorageSystem", 2) end
    local options = opts or {}
    return setmetatable({
        world = world,
        jobs = jobs,
        storage = storage,
        spatial = options.spatial or jobs.spatial,
        navSurface = options.navSurface or jobs.navSurface,
        terrainView = options.terrainView,
        quads = options.quads or jobs.quads,
        faction = options.faction or 1,
        rngState = u32(options.seed or 9001),
        farmPlots = {},
    }, ExtractionFarming)
end

function ExtractionFarming:reset(seed)
    self.rngState = u32(seed or self.rngState or 9001)
    self.farmPlots = {}
end

function ExtractionFarming:exportMeta()
    return {
        ext_rng = tostring(self.rngState),
    }
end

function ExtractionFarming:importMeta(meta)
    if type(meta) == "table" and meta.ext_rng then
        self.rngState = u32(tonumber(meta.ext_rng) or self.rngState)
    end
end

---Spawns a wildlife herd (Deer or Rabbit) near (centerGx, centerGy), honoring herd caps.
function ExtractionFarming:spawnWildlifeHerd(unitSlug, count, centerGx, centerGy)
    local cap = (unitSlug == "Deer" and ExtractionFarming.MAX_DEER_HERD)
        or (unitSlug == "Rabbit" and ExtractionFarming.MAX_RABBIT_HERD)
        or nil
    local existing = 0
    if cap then
        local tid = Units.REGISTRY:id(unitSlug)
        local uPool = self.world.pools.Unit
        for i = 0, uPool.count - 1 do
            if self.world:alive(uPool.denseToEid[i]) and uPool.data[i].unit_type_id == tid then
                existing = existing + 1
            end
        end
    end
    local want = cap and max(0, min(count or 3, cap - existing)) or (count or 3)
    local spawned = {}
    for _ = 1, want do
        local ox = (stepRng(self) % 7) - 3
        local oy = (stepRng(self) % 7) - 3
        local eid = spawnSimpleUnit(self, unitSlug, 0, centerGx + ox, centerGy + oy, 0)
        if eid ~= 0 then
            spawned[#spawned + 1] = eid
        end
    end
    return spawned
end

---Seeds a modest, deterministic wildlife herd outside the starter clearing.
function ExtractionFarming:seedHerds(spawnGx, spawnGy)
    local w, h = self.world.worldW, self.world.worldH
    local d1x = max(6, min(w - 6, spawnGx - 22))
    local d1y = max(6, min(h - 6, spawnGy - 18))
    local d2x = max(6, min(w - 6, spawnGx + 26))
    local d2y = max(6, min(h - 6, spawnGy + 20))
    local spawned = 0
    spawned = spawned + #self:spawnWildlifeHerd("Deer", 4, d1x, d1y)
    spawned = spawned + #self:spawnWildlifeHerd("Rabbit", 4, d2x, d2y)
    return spawned
end

---Spawns a small, bounded ambient townfolk + dog population near Keep/Campfire.
function ExtractionFarming:spawnAmbientPopulation(centerGx, centerGy, count)
    local n = min(8, max(0, count or 4))
    local fac = self.faction
    local spawned = {}
    for i = 1, n do
        local slug = (i == n) and "Dog" or AMBIENT_TYPES[((i - 1) % #AMBIENT_TYPES) + 1]
        local ox = (i % 3) - 1
        local oy = floor((i - 1) / 3) - 1
        local eid = spawnSimpleUnit(self, slug, fac, centerGx + ox * 2, centerGy + oy * 2, 0)
        if eid ~= 0 then
            spawned[#spawned + 1] = eid
        end
    end
    return spawned
end

---Marks a villager entity ill for durationTicks so Apothecary Healers patrol & cure them.
function ExtractionFarming:setIll(eid, durationTicks)
    if not self.world:alive(eid) then
        return false
    end
    local job = self.world.pools.Job:get(eid)
    if job == nil then
        job = self.world:add("Job", eid)
    end
    local ticks = max(1, min(65535, floor(durationTicks or 900)))
    job.ill_ticks = ticks
    job.flags = bor(job.flags, FfiDefs.JOB_FLAG_ILL)
    return true
end

function ExtractionFarming:isIll(eid)
    local job = self.world.pools.Job:get(eid)
    return job ~= nil and (job.ill_ticks > 0 or band(job.flags, FfiDefs.JOB_FLAG_ILL) ~= 0)
end

local function findNearestStandingTree(world, fromGx, fromGy, workerEid)
    local flPool = world.pools.Flora
    local posPool = world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 0, flPool.count - 1 do
        local eid = flPool.denseToEid[i]
        if world:alive(eid) then
            local fl = flPool.data[i]
            if fl.species ~= SHRUB_SPECIES_ID and fl.species ~= ORCHARD_SPECIES_ID and fl.stage >= 1 and fl.amount > 0 then
                local free = (fl.reserved_by == 0 or fl.reserved_by == workerEid or not world:alive(fl.reserved_by))
                if free then
                    local pos = posPool:get(eid)
                    if pos ~= nil then
                        local dx = pos.gx - fromGx
                        local dy = pos.gy - fromGy
                        local d2 = dx * dx + dy * dy
                        if d2 < bestD2 or (d2 == bestD2 and eid < bestEid) then
                            bestD2 = d2
                            bestEid = eid
                        end
                    end
                end
            end
        end
    end
    return bestEid
end

local function fellTreeToStump(self, treeEid)
    local world = self.world
    local fl = world.pools.Flora:get(treeEid)
    local pos = world.pools.Position:get(treeEid)
    local vis = world.pools.Visual:get(treeEid)
    if fl == nil or pos == nil then
        return PINE_TIMBER_ID, 4
    end
    local species = fl.species
    local timberId = (species == OAK_SPECIES_ID) and OAK_TIMBER_ID or PINE_TIMBER_ID
    local yieldQty = max(1, min(8, fl.amount > 0 and min(4, fl.amount) or 4))

    fl.amount = 0
    fl.stage = 0
    fl.reserved_by = 0

    if vis ~= nil and self.quads then
        local stumpKey = STUMP_QUADS[species] or "tree_pine_stump"
        local stumpId = self.quads:getQuaterniusQuadId(stumpKey) or 0
        if stumpId ~= 0 then
            vis.quad_id = stumpId
            vis.flags = bor(band(vis.flags, bnot(VisualFlags.SWAY)), VisualFlags.QUATERNIUS, VisualFlags.DECAL)
        end
    end
    world:markTileDirty(pos.gx, pos.gy)
    return timberId, yieldQty
end

local function handleDelivery(self, fac, wpEid, ws, moverEid, job, mot, pos, nextStage)
    if job.carry_qty <= 0 or job.carry_variant_id == 0 then
        job.stage = nextStage
        if ws ~= nil then ws.stage = nextStage end
        return
    end
    local outDef = Variants.getById(job.carry_variant_id)
    if not outDef then
        job.carry_qty = 0
        job.carry_variant_id = 0
        job.stage = nextStage
        return
    end
    local padEid = job.target_eid
    if padEid == 0 or not self.world:alive(padEid)
        or self.storage:getPadFreeForPhysical(padEid, outDef.physicalResource) <= 0 then
        padEid = self.jobs:findNearestPadWithFreeSpace(fac, outDef.physicalResource, pos.gx, pos.gy)
        if padEid == 0 then
            job.target_eid = 0
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        job.target_eid = padEid
        self.jobs:pathToEntity(moverEid, padEid)
    end
    if not self.jobs:isArrivedAtEntity(moverEid, padEid, 1) then
        if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
            if not self.jobs:pathToEntity(moverEid, padEid) then
                job.timer_ticks = BACKOFF_TICKS
            end
        end
        return
    end
    local deposited, rem = self.storage:depositVariant(fac, job.carry_variant_id, job.carry_qty, {
        preferredPadEid = padEid,
        gx = pos.gx,
        gy = pos.gy,
    })
    if deposited > 0 then
        job.carry_qty = rem
    end
    if job.carry_qty <= 0 then
        job.carry_variant_id = 0
        job.target_eid = 0
        job.stage = nextStage
        if ws ~= nil then ws.stage = nextStage end
        if wpEid ~= 0 then
            local _ = wpEid
        end
    else
        job.target_eid = 0
        job.timer_ticks = BACKOFF_TICKS
    end
end

local function stepWoodcutter(self, fac, wpEid, ws, wEid, job, pos, mot)
    local stage = job.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET then
        local treeEid = findNearestStandingTree(self.world, pos.gx, pos.gy, wEid)
        if treeEid == 0 then
            job.stage = STAGE.SEEK_TARGET
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        local fl = self.world.pools.Flora:get(treeEid)
        fl.reserved_by = wEid
        job.target_eid = treeEid
        job.stage = STAGE.GO_TARGET
        ws.stage = STAGE.GO_TARGET
        self.jobs:pathToEntity(wEid, treeEid)
    elseif stage == STAGE.GO_TARGET then
        local treeEid = job.target_eid
        local fl = self.world.pools.Flora:get(treeEid)
        if treeEid == 0 or not self.world:alive(treeEid) or fl == nil or fl.stage == 0 or fl.amount == 0 then
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
            return
        end
        if not self.jobs:isArrivedAtEntity(wEid, treeEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, treeEid) then
                    self.jobs:releaseTargetReservation(wEid, treeEid)
                    job.target_eid = 0
                    job.stage = STAGE.SEEK_TARGET
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        local r = Recipes.getBySlug("chop_timber")
        ws.recipe_id = r and r.id or 0
        ws.timer_ticks = 0
        ws.duration_ticks = self.jobs:scaleTicks(fac, r and r.craftTicks or 150)
        ws.stage = STAGE.EXTRACT_TICKS
        job.stage = STAGE.EXTRACT_TICKS
        self.jobs:stopMotion(wEid)
    elseif stage == STAGE.EXTRACT_TICKS then
        local treeEid = job.target_eid
        local fl = (treeEid ~= 0 and self.world:alive(treeEid)) and self.world.pools.Flora:get(treeEid) or nil
        if fl == nil or fl.stage == 0 or fl.amount == 0 then
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
            return
        end
        ws.timer_ticks = ws.timer_ticks + 1
        local wVis = self.world.pools.Visual:get(wEid)
        if wVis ~= nil and wVis.anim_id ~= Kinematics.ANIM_WORK then
            wVis.anim_id = Kinematics.ANIM_WORK
        end
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            local timberId, qty = fellTreeToStump(self, treeEid)
            job.carry_variant_id = timberId
            job.carry_qty = qty
            job.target_eid = 0
            job.stage = STAGE.DELIVER_OUTPUT
            ws.stage = STAGE.DELIVER_OUTPUT
        end
    elseif stage == STAGE.DELIVER_OUTPUT then
        handleDelivery(self, fac, wpEid, ws, wEid, job, mot, pos, STAGE.SEEK_TARGET)
    end
end

local function stepDepositExtractor(self, fac, wpEid, ws, wEid, job, pos, mot, opts)
    local stage = job.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET or stage == STAGE.GO_WORKPLACE then
        if not self.jobs:isArrivedAtEntity(wEid, wpEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, wpEid) then
                    job.timer_ticks = BACKOFF_TICKS
                    return
                end
            end
            job.stage = STAGE.GO_WORKPLACE
            return
        end
        local depEid = findDepositUnderEntity(self.world, self.spatial, wpEid, opts.depositKindId)
        if depEid == 0 then
            ws.flags = band(ws.flags, bnot(FfiDefs.WORKSHOP_FLAG_HAS_DEPOSIT))
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        ws.flags = bor(ws.flags, FfiDefs.WORKSHOP_FLAG_HAS_DEPOSIT)
        local r = Recipes.getBySlug(opts.recipeSlug)
        ws.recipe_id = r and r.id or 0
        ws.timer_ticks = 0
        ws.duration_ticks = self.jobs:scaleTicks(fac, r and r.craftTicks or 210)
        ws.stage = STAGE.EXTRACT_TICKS
        job.stage = STAGE.EXTRACT_TICKS
        job.target_eid = depEid
        self.jobs:stopMotion(wEid)
        self.jobs:setWorkplaceVisualWorking(wpEid, true)
    elseif stage == STAGE.EXTRACT_TICKS then
        if opts.stagedCap and ws.staged_qty >= opts.stagedCap then
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        if opts.stagedCap then
            self.jobs:setWorkplaceVisualWorking(wpEid, true)
        end
        ws.timer_ticks = ws.timer_ticks + 1
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            local depEid = job.target_eid
            local dep = (depEid ~= 0 and self.world:alive(depEid)) and self.world.pools.Deposit:get(depEid) or nil
            if dep == nil or dep.amount == 0 then
                self.jobs:setWorkplaceVisualWorking(wpEid, false)
                job.stage = STAGE.SEEK_TARGET
                return
            end
            local room = opts.stagedCap and max(0, opts.stagedCap - ws.staged_qty) or opts.yieldQty
            local extracted = min(opts.yieldQty, dep.amount, room)
            if extracted <= 0 then
                self.jobs:setWorkplaceVisualWorking(wpEid, false)
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            dep.amount = dep.amount - extracted
            if opts.stagedCap then
                ws.staged_qty = min(opts.stagedCap, ws.staged_qty + extracted)
                ws.timer_ticks = 0
                -- Stay in EXTRACT_TICKS until staged stone cap is hit or deposit empties.
                if ws.staged_qty >= opts.stagedCap then
                    self.jobs:setWorkplaceVisualWorking(wpEid, false)
                end
            else
                self.jobs:setWorkplaceVisualWorking(wpEid, false)
                job.carry_variant_id = opts.variantId
                job.carry_qty = extracted
                job.target_eid = 0
                job.stage = STAGE.DELIVER_OUTPUT
                ws.stage = STAGE.DELIVER_OUTPUT
            end
        end
    elseif stage == STAGE.DELIVER_OUTPUT then
        handleDelivery(self, fac, wpEid, ws, wEid, job, mot, pos, STAGE.GO_WORKPLACE)
    end
end

local function ensureCompanionUnit(self, wpEid, unitSlug, fac, targetCount)
    local world = self.world
    local unitPool = world.pools.Unit
    local jobPool = world.pools.Job
    local typeId = Units.REGISTRY:requireId(unitSlug)
    local found = 0
    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) and unitPool.data[i].unit_type_id == typeId then
            local j = jobPool:get(eid)
            if j ~= nil and j.workplace_eid == wpEid then
                found = found + 1
            end
        end
    end
    local wpPos = world.pools.Position:get(wpEid)
    if wpPos == nil then return end
    while found < targetCount do
        local spawned = spawnSimpleUnit(self, unitSlug, fac, wpPos.gx + 1, wpPos.gy + 1, wpEid)
        if spawned == 0 then break end
        found = found + 1
    end
end

local function findNearestQuarryWithStone(world, fac, fromGx, fromGy)
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local ws = wsPool.data[i]
            if ws.prefab_id == QUARRY_PREFAB_ID and ws.staged_qty > 0 then
                local st = stPool:get(eid)
                if st ~= nil and st.faction == fac then
                    local pos = posPool:get(eid)
                    local d2 = 0
                    if pos ~= nil then
                        local dx = pos.gx - fromGx
                        local dy = pos.gy - fromGy
                        d2 = dx * dx + dy * dy
                    end
                    if d2 < bestD2 or (d2 == bestD2 and eid < bestEid) then
                        bestD2 = d2
                        bestEid = eid
                    end
                end
            end
        end
    end
    return bestEid
end

local function stepOxHauler(self, fac, tetherEid, ws, oxEid, oxJob)
    local pos = self.world.pools.Position:get(oxEid)
    local mot = self.world.pools.Motion:get(oxEid)
    if pos == nil or oxJob == nil then
        return
    end
    if oxJob.timer_ticks > 0 then
        oxJob.timer_ticks = oxJob.timer_ticks - 1
        return
    end
    if oxJob.stage ~= STAGE.DELIVER_OUTPUT and (ws.sleeping ~= 0 or ws.worker_eid == 0 or not self.world:alive(ws.worker_eid)) then
        return
    end

    local stage = oxJob.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET then
        local qEid = findNearestQuarryWithStone(self.world, fac, pos.gx, pos.gy)
        if qEid == 0 then
            oxJob.timer_ticks = BACKOFF_TICKS
            return
        end
        oxJob.target_eid = qEid
        oxJob.stage = STAGE.GO_PICKUP
        ws.stage = STAGE.GO_PICKUP
        self.jobs:pathToEntity(oxEid, qEid)
    elseif stage == STAGE.GO_PICKUP then
        local qEid = oxJob.target_eid
        local qWs = (qEid ~= 0 and self.world:alive(qEid)) and self.world.pools.Workshop:get(qEid) or nil
        if qWs == nil or qWs.staged_qty <= 0 then
            oxJob.target_eid = 0
            oxJob.stage = STAGE.SEEK_TARGET
            oxJob.timer_ticks = BACKOFF_TICKS
            return
        end
        if not self.jobs:isArrivedAtEntity(oxEid, qEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(oxEid, qEid) then
                    oxJob.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        local load = min(8, qWs.staged_qty)
        qWs.staged_qty = qWs.staged_qty - load
        oxJob.carry_variant_id = FIELDSTONE_ID
        oxJob.carry_qty = load
        oxJob.target_eid = 0
        oxJob.stage = STAGE.DELIVER_OUTPUT
        ws.stage = STAGE.DELIVER_OUTPUT
        if self.quads then
            local vis = self.world.pools.Visual:get(oxEid)
            local cid = self.quads:getLegacyQuadId(UNIT_SPRITES.OxCarry) or 0
            if vis ~= nil and cid ~= 0 then
                vis.quad_id = cid
                markChunkDirty(self.world, pos.gx, pos.gy)
            end
        end
    elseif stage == STAGE.DELIVER_OUTPUT then
        local hadCarry = oxJob.carry_qty
        handleDelivery(self, fac, tetherEid, ws, oxEid, oxJob, mot, pos, STAGE.RETURN_HOME)
        if hadCarry > 0 and oxJob.carry_qty == 0 then
            if self.quads then
                local vis = self.world.pools.Visual:get(oxEid)
                local wid = self.quads:getLegacyQuadId(UNIT_SPRITES.Ox) or 0
                if vis ~= nil and wid ~= 0 then
                    vis.quad_id = wid
                    markChunkDirty(self.world, pos.gx, pos.gy)
                end
            end
            self.jobs:pathToEntity(oxEid, tetherEid)
        end
    elseif stage == STAGE.RETURN_HOME then
        if self.jobs:isArrivedAtEntity(oxEid, tetherEid, 2) then
            oxJob.stage = STAGE.SEEK_TARGET
            ws.stage = STAGE.IDLE
        elseif mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
            if not self.jobs:pathToEntity(oxEid, tetherEid) then
                oxJob.stage = STAGE.SEEK_TARGET
            end
        end
    end
end


local function destroyFarmPlot(self, wpEid)
    local plot = self.farmPlots[wpEid]
    if not plot then
        return
    end
    local world = self.world
    for i = 1, #plot.eids do
        local peid = plot.eids[i]
        if world:alive(peid) then
            if self.spatial and self.spatial.unlinkEntity then
                self.spatial:unlinkEntity(peid)
            end
            world:destroy(peid)
        end
    end
    self.farmPlots[wpEid] = nil
end

local function ensureFarmPlot(self, wpEid, ws)
    local existing = self.farmPlots[wpEid]
    if existing then
        return existing
    end
    local world = self.world
    local pos = world.pools.Position:get(wpEid)
    local def = Prefabs.getById(ws.prefab_id)
    if pos == nil or def == nil then
        return nil
    end
    local px, py = pos.gx, pos.gy
    local hw, hh = def.w or 3, def.h or 3
    local pw = def.placementW or hw
    local ph = def.placementH or hh
    local plot = { kind = def.slug, eids = {}, stage = 0 }
    self.farmPlots[wpEid] = plot
    if pw <= hw and ph <= hh then
        return plot
    end
    local ww, wh = world.worldW, world.worldH
    local quads = self.quads
    local tv = self.terrainView

    local function tileFreeForPlot(gx, gy)
        if gx < 0 or gy < 0 or gx >= ww or gy >= wh then
            return false
        end
        if gx >= px and gx < px + hw and gy >= py and gy < py + hh then
            return false
        end
        if tv and tv.isWater and tv:isWater(gx, gy) then
            return false
        end
        return true
    end

    if def.slug == "WheatFarm" or def.slug == "HopsFarm" then
        local qKey = (def.slug == "WheatFarm") and "tile_farmland_stage_0 (1)" or "tile_farmland_hops_1 (1)"
        local qid = quads and quads:getLegacyQuadId(qKey) or 0
        for dy = 0, ph - 1, 2 do
            for dx = 0, pw - 1, 2 do
                local gx, gy = px + dx, py + dy
                if tileFreeForPlot(gx, gy) and world.aliveCount < world.maxEntities - 64 then
                    local ceid = world:create()
                    local cp = world:add("Position", ceid)
                    cp.gx, cp.gy = gx, gy
                    cp.fx, cp.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
                    cp.elev_px = 0
                    cp.layer = 0
                    cp.dir = 0
                    local cv = world:add("Visual", ceid)
                    cv.quad_id = qid
                    cv.flags = VisualFlags.DECAL
                    cv.palette = 0
                    if self.spatial and self.spatial.linkEntity then
                        self.spatial:linkEntity(ceid)
                    end
                    plot.eids[#plot.eids + 1] = ceid
                end
            end
        end
    elseif def.slug == "Orchard" then
        local qid = quads and quads:getLegacyQuadId("tree_apple (1)") or 0
        for dy = 1, ph - 2, 3 do
            for dx = 1, pw - 2, 3 do
                local gx, gy = px + dx, py + dy
                if tileFreeForPlot(gx, gy) and world.aliveCount < world.maxEntities - 64 then
                    local teid = world:create()
                    local tp = world:add("Position", teid)
                    tp.gx, tp.gy = gx, gy
                    tp.fx, tp.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
                    tp.elev_px = 0
                    tp.layer = 0
                    tp.dir = 0
                    local fl = world:add("Flora", teid)
                    fl.species = ORCHARD_SPECIES_ID
                    fl.stage = 4
                    fl.amount = 8
                    fl.reserved_by = 0
                    local tv2 = world:add("Visual", teid)
                    tv2.quad_id = qid
                    tv2.flags = 0
                    tv2.palette = 0
                    if self.spatial and self.spatial.linkEntity then
                        self.spatial:linkEntity(teid)
                    end
                    plot.eids[#plot.eids + 1] = teid
                end
            end
        end
    elseif def.slug == "DairyFarm" then
        local qid = quads and quads:getLegacyQuadId("tile_farmland_hay (1)") or 0
        for dy = 1, ph - 2, 3 do
            for dx = 1, pw - 2, 3 do
                local gx, gy = px + dx, py + dy
                if tileFreeForPlot(gx, gy) and world.aliveCount < world.maxEntities - 64 then
                    local heid = world:create()
                    local hp2 = world:add("Position", heid)
                    hp2.gx, hp2.gy = gx, gy
                    hp2.fx, hp2.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
                    hp2.elev_px = 0
                    hp2.layer = 0
                    hp2.dir = 0
                    local hv = world:add("Visual", heid)
                    hv.quad_id = qid
                    hv.flags = VisualFlags.DECAL
                    hv.palette = 0
                    if self.spatial and self.spatial.linkEntity then
                        self.spatial:linkEntity(heid)
                    end
                    plot.eids[#plot.eids + 1] = heid
                end
            end
        end
    end
    return plot
end

local function updateFarmPlotVisualStage(self, plot, ratio)
    if not plot or not self.quads then
        return
    end
    if plot.kind == "WheatFarm" then
        local stIdx = min(4, max(0, floor(ratio * 4 + 0.5)))
        if stIdx ~= plot.stage then
            plot.stage = stIdx
            local qid = self.quads:getLegacyQuadId("tile_farmland_stage_" .. tostring(stIdx) .. " (1)") or 0
            if qid ~= 0 then
                for i = 1, #plot.eids do
                    local peid = plot.eids[i]
                    local vis = self.world:alive(peid) and self.world.pools.Visual:get(peid) or nil
                    if vis ~= nil then
                        vis.quad_id = qid
                        local pp = self.world.pools.Position:get(peid)
                        if pp ~= nil then
                            self.world:markChunkDirty(floor(pp.gx / 32), floor(pp.gy / 32))
                        end
                    end
                end
            end
        end
    elseif plot.kind == "HopsFarm" then
        local stIdx = (ratio >= 0.5) and 2 or 1
        if stIdx ~= plot.stage then
            plot.stage = stIdx
            local qid = self.quads:getLegacyQuadId("tile_farmland_hops_" .. tostring(stIdx) .. " (1)") or 0
            if qid ~= 0 then
                for i = 1, #plot.eids do
                    local peid = plot.eids[i]
                    local vis = self.world:alive(peid) and self.world.pools.Visual:get(peid) or nil
                    if vis ~= nil then
                        vis.quad_id = qid
                        local pp = self.world.pools.Position:get(peid)
                        if pp ~= nil then
                            self.world:markChunkDirty(floor(pp.gx / 32), floor(pp.gy / 32))
                        end
                    end
                end
            end
        end
    end
end

local function stepFarm(self, fac, wpEid, ws, wEid, job, pos, mot)
    local plot = ensureFarmPlot(self, wpEid, ws)
    local isFallow = band(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW) ~= 0
    local stage = job.stage

    if stage == STAGE.DELIVER_OUTPUT then
        handleDelivery(self, fac, wpEid, ws, wEid, job, mot, pos, STAGE.GO_WORKPLACE)
        return
    end

    if isFallow then
        -- Recover soil fertility gently while resting fallow (never plants or drains).
        ws.timer_ticks = ws.timer_ticks + 1
        if ws.timer_ticks >= 300 then
            ws.timer_ticks = 0
            local capPct = floor((1.0 + Biomes.AGRONOMY.fallowCapOffset) * 100 + 0.5)
            local gain = floor(Biomes.AGRONOMY.fallowRecoveryDefault * 100 + 0.5)
            ws.fertility_pct = min(capPct, max(ws.fertility_pct, min(capPct, ws.fertility_pct + gain)))
        end
        return
    end

    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET or stage == STAGE.GO_WORKPLACE then
        if not self.jobs:isArrivedAtEntity(wEid, wpEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, wpEid) then
                    job.timer_ticks = BACKOFF_TICKS
                    return
                end
            end
            job.stage = STAGE.GO_WORKPLACE
            return
        end
        local modeSlug = Jobs.getModeSlug(ws.prefab_id, ws.active_mode)
        local rId = Jobs.resolveDefaultRecipeId(Jobs.WORKPLACE_BY_PREFAB_ID[ws.prefab_id].prefabSlug, modeSlug)
        local r = Recipes.getById(rId)
        if not r or not r.outputs or #r.outputs == 0 then
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        local _, seasonSlug = getKingdomInfo(self.world, fac)
        local seasonDef = Biomes.SEASON_DEFS[seasonSlug] or Biomes.SEASON_DEFS.Spring
        local seasonalTicks = seasonDef.growing and r.craftTicks or floor(r.craftTicks * 1.5 + 0.5)
        ws.recipe_id = r.id
        ws.timer_ticks = 0
        ws.duration_ticks = self.jobs:scaleTicks(fac, seasonalTicks)
        ws.stage = STAGE.EXTRACT_TICKS
        job.stage = STAGE.EXTRACT_TICKS
        self.jobs:stopMotion(wEid)
        self.jobs:setWorkplaceVisualWorking(wpEid, true)

    elseif stage == STAGE.EXTRACT_TICKS then
        local r = Recipes.getById(ws.recipe_id)
        if not r or not r.outputs or #r.outputs == 0 then
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.stage = STAGE.GO_WORKPLACE
            return
        end
        ws.timer_ticks = ws.timer_ticks + 1
        local wVis = self.world.pools.Visual:get(wEid)
        if wVis ~= nil and wVis.anim_id ~= Kinematics.ANIM_WORK then
            wVis.anim_id = Kinematics.ANIM_WORK
        end
        if plot ~= nil then
            updateFarmPlotVisualStage(self, plot, ws.timer_ticks / max(1, ws.duration_ticks))
        end
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            local out = r.outputs[1]
            local outDef = Variants.getById(out.variantId)
            local famSlug = (outDef and (Biomes.AGRONOMY.cropFamilies[outDef.slug] or outDef.category)) or "grain"
            local famId = CROP_FAMILY_IDS[famSlug] or 1
            local prevFam = ws.last_family_id
            local repeatCnt = ws.repeat_count
            local rotated = (prevFam ~= 0 and prevFam ~= famId)
            if prevFam == famId and ws.prefab_id == WHEAT_FARM_PREFAB_ID then
                repeatCnt = min(10, repeatCnt + 1)
                ws.fertility_pct = max(
                    floor(Biomes.AGRONOMY.minFertility * 100 + 0.5),
                    ws.fertility_pct - floor(Biomes.AGRONOMY.repeatFertilityDrain * 100 + 0.5)
                )
            elseif rotated then
                repeatCnt = 0
                ws.fertility_pct = min(
                    floor(Biomes.AGRONOMY.maxFertility * 100 + 0.5),
                    ws.fertility_pct + floor(Biomes.AGRONOMY.rotationFertilityGain * 100 + 0.5)
                )
            end
            ws.last_family_id = famId
            ws.repeat_count = repeatCnt

            local biomeSlug, seasonSlug, shockSlug = getKingdomInfo(self.world, fac)
            local mult = Civic.computeYieldMultiplier(biomeSlug, seasonSlug, shockSlug, {
                fertility = ws.fertility_pct / 100.0,
                category = outDef and outDef.category,
                repeatCount = repeatCnt,
                rotated = rotated,
            })
            local yieldQty = max(1, floor(out.qty * mult + 0.5))
            if r.producesHides then
                ws.staged_qty = min(ExtractionFarming.MAX_DAIRY_STAGED_HIDES, ws.staged_qty + 1)
            end
            job.carry_variant_id = out.variantId
            job.carry_qty = yieldQty
            job.target_eid = 0
            job.stage = STAGE.DELIVER_OUTPUT
            ws.stage = STAGE.DELIVER_OUTPUT
        end

    elseif stage == STAGE.DELIVER_OUTPUT then
        handleDelivery(self, fac, wpEid, ws, wEid, job, mot, pos, STAGE.GO_WORKPLACE)
    end
end

local function findNearestPrey(world, fromGx, fromGy, hunterEid)
    local unitPool = world.pools.Unit
    local jobPool = world.pools.Job
    local posPool = world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) then
            local tid = unitPool.data[i].unit_type_id
            if tid == DEER_TYPE_ID or tid == RABBIT_TYPE_ID then
                local pj = jobPool:get(eid)
                local free = (pj == nil or pj.target_eid == 0 or pj.target_eid == hunterEid or not world:alive(pj.target_eid))
                if free then
                    local pos = posPool:get(eid)
                    if pos ~= nil then
                        local dx = pos.gx - fromGx
                        local dy = pos.gy - fromGy
                        local d2 = dx * dx + dy * dy
                        if d2 < bestD2 or (d2 == bestD2 and eid < bestEid) then
                            bestD2 = d2
                            bestEid = eid
                        end
                    end
                end
            end
        end
    end
    return bestEid
end

local function stepHunter(self, fac, wpEid, ws, wEid, job, pos, mot)
    local stage = job.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET then
        local preyEid = findNearestPrey(self.world, pos.gx, pos.gy, wEid)
        if preyEid == 0 then
            job.stage = STAGE.SEEK_TARGET
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        local pj = self.world.pools.Job:get(preyEid)
        if pj ~= nil then
            pj.target_eid = wEid
        end
        job.target_eid = preyEid
        job.stage = STAGE.GO_TARGET
        ws.stage = STAGE.GO_TARGET
        self.jobs:pathToEntity(wEid, preyEid)
    elseif stage == STAGE.GO_TARGET then
        local preyEid = job.target_eid
        if preyEid == 0 or not self.world:alive(preyEid) then
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
            return
        end
        if not self.jobs:isArrivedAtEntity(wEid, preyEid, 2) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_ARRIVED or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, preyEid) then
                    self.jobs:releaseTargetReservation(wEid, preyEid)
                    job.target_eid = 0
                    job.stage = STAGE.SEEK_TARGET
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        local r = Recipes.getBySlug("hunt_venison")
        ws.recipe_id = r and r.id or 0
        ws.timer_ticks = 0
        ws.duration_ticks = self.jobs:scaleTicks(fac, r and r.craftTicks or 180)
        ws.stage = STAGE.EXTRACT_TICKS
        job.stage = STAGE.EXTRACT_TICKS
        self.jobs:stopMotion(wEid)
    elseif stage == STAGE.EXTRACT_TICKS then
        local preyEid = job.target_eid
        if preyEid == 0 or not self.world:alive(preyEid) then
            job.stage = STAGE.SEEK_TARGET
            return
        end
        ws.timer_ticks = ws.timer_ticks + 1
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            local u = self.world.pools.Unit:get(preyEid)
            local meatQty = (u ~= nil and u.unit_type_id == RABBIT_TYPE_ID) and 1 or 2
            if self.spatial then self.spatial:unlinkEntity(preyEid) end
            local pp = self.world.pools.Position:get(preyEid)
            if pp ~= nil then markChunkDirty(self.world, pp.gx, pp.gy) end
            self.world:destroy(preyEid)

            -- Re-fetch cdata pointer because swap-remove inside Job pool may relocate wEid.
            job = self.world.pools.Job:get(wEid)
            ws = self.world.pools.Workshop:get(wpEid)
            if job ~= nil then
                job.carry_variant_id = VENISON_ID
                job.carry_qty = meatQty
                job.target_eid = 0
                job.stage = STAGE.DELIVER_OUTPUT
            end
            if ws ~= nil then
                ws.stage = STAGE.DELIVER_OUTPUT
            end
        end
    elseif stage == STAGE.DELIVER_OUTPUT then
        handleDelivery(self, fac, wpEid, ws, wEid, job, mot, pos, STAGE.SEEK_TARGET)
    end
end

local function findNearestIllVillager(world, fac, fromGx, fromGy)
    local jobPool = world.pools.Job
    local unitPool = world.pools.Unit
    local posPool = world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 0, jobPool.count - 1 do
        local eid = jobPool.denseToEid[i]
        if world:alive(eid) then
            local j = jobPool.data[i]
            if j.ill_ticks > 0 or band(j.flags, FfiDefs.JOB_FLAG_ILL) ~= 0 then
                local u = unitPool:get(eid)
                if u ~= nil and u.faction == fac then
                    local pos = posPool:get(eid)
                    if pos ~= nil then
                        local dx = pos.gx - fromGx
                        local dy = pos.gy - fromGy
                        local d2 = dx * dx + dy * dy
                        if d2 < bestD2 or (d2 == bestD2 and eid < bestEid) then
                            bestD2 = d2
                            bestEid = eid
                        end
                    end
                end
            end
        end
    end
    return bestEid
end

local function stepHealer(self, fac, wpEid, ws, wEid, job, pos, mot)
    local stage = job.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_TARGET or stage == STAGE.PATROL then
        local patientEid = findNearestIllVillager(self.world, fac, pos.gx, pos.gy)
        if patientEid ~= 0 then
            job.target_eid = patientEid
            job.stage = STAGE.GO_TARGET
            ws.stage = STAGE.GO_TARGET
            self.jobs:pathToEntity(wEid, patientEid)
        else
            -- Gentle patrol near Apothecary when all villagers are healthy.
            if mot == nil or mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_ARRIVED or mot.state == Kinematics.STATE_BLOCKED then
                local ox = (stepRng(self) % 5) - 2
                local oy = (stepRng(self) % 5) - 2
                local wpPos = self.world.pools.Position:get(wpEid)
                if wpPos ~= nil then
                    local tx, ty = findNearestWalkableTile(self, wpPos.gx + ox, wpPos.gy + oy, 2)
                    self.jobs:pathToTile(wEid, tx, ty)
                end
                job.stage = STAGE.PATROL
                job.timer_ticks = 90
            end
        end
    elseif stage == STAGE.GO_TARGET then
        local patientEid = job.target_eid
        if patientEid == 0 or not self.world:alive(patientEid) or not self:isIll(patientEid) then
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
            return
        end
        if not self.jobs:isArrivedAtEntity(wEid, patientEid, 2) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_ARRIVED or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, patientEid) then
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        local r = Recipes.getBySlug("prepare_remedy")
        ws.recipe_id = r and r.id or 0
        ws.timer_ticks = 0
        ws.duration_ticks = self.jobs:scaleTicks(fac, r and r.craftTicks or 180)
        ws.stage = STAGE.EXTRACT_TICKS
        job.stage = STAGE.EXTRACT_TICKS
        self.jobs:stopMotion(wEid)
        self.jobs:setWorkplaceVisualWorking(wpEid, true)
    elseif stage == STAGE.EXTRACT_TICKS then
        local patientEid = job.target_eid
        if patientEid == 0 or not self.world:alive(patientEid) or not self:isIll(patientEid) then
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
            return
        end
        ws.timer_ticks = ws.timer_ticks + 1
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            local pj = self.world.pools.Job:get(patientEid)
            if pj ~= nil then
                pj.ill_ticks = 0
                pj.flags = band(pj.flags, bnot(FfiDefs.JOB_FLAG_ILL))
            end
            local pu = self.world.pools.Unit:get(patientEid)
            if pu ~= nil and pu.mood < 90 then
                pu.mood = min(100, pu.mood + 10)
            end
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.target_eid = 0
            job.stage = STAGE.SEEK_TARGET
        end
    end
end

local function stepHerdsAndAmbient(self, fac)
    local world = self.world
    local unitPool = world.pools.Unit
    local jobPool = world.pools.Job
    local posPool = world.pools.Position
    local motPool = world.pools.Motion
    local orphaned = nil

    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) then
            local u = unitPool.data[i]
            local uFac = u.faction
            if uFac == fac or (uFac == 0 and fac == self.faction) then
                local tid = u.unit_type_id
                local j = jobPool:get(eid)
                -- Decrement illness timer cleanly (even if healer hasn't arrived yet).
                if j ~= nil and j.ill_ticks > 0 then
                    j.ill_ticks = j.ill_ticks - 1
                    if j.ill_ticks == 0 then
                        j.flags = band(j.flags, bnot(FfiDefs.JOB_FLAG_ILL))
                    end
                end

                -- Clean up orphaned companion animals (Ox / Cow) whose workplace was destroyed.
                if (tid == OX_TYPE_ID or tid == COW_TYPE_ID) and j ~= nil and j.workplace_eid ~= 0 then
                    if not world:alive(j.workplace_eid) then
                        if not orphaned then orphaned = {} end
                        orphaned[#orphaned + 1] = eid
                    end
                end

                -- Gentle deterministic wandering for grazing Cow/Deer/Rabbit/Dog/Ambient townfolk.
                if tid == COW_TYPE_ID or tid == DEER_TYPE_ID or tid == RABBIT_TYPE_ID or tid == DOG_TYPE_ID or AMBIENT_TYPE_IDS[tid] then
                    local mot = motPool:get(eid)
                    if j ~= nil and j.stage == STAGE.IDLE and (mot == nil or mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_ARRIVED) then
                        if j.timer_ticks > 0 then
                            j.timer_ticks = j.timer_ticks - 1
                        else
                            j.timer_ticks = 90 + (stepRng(self) % 90)
                            local pos = posPool:get(eid)
                            if pos ~= nil then
                                local ox = (stepRng(self) % 5) - 2
                                local oy = (stepRng(self) % 5) - 2
                                if ox ~= 0 or oy ~= 0 then
                                    local tx, ty = findNearestWalkableTile(self, pos.gx + ox, pos.gy + oy, 2)
                                    self.jobs:pathToTile(eid, tx, ty, { maxExpansions = 512 })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if orphaned then
        for i = 1, #orphaned do
            local eid = orphaned[i]
            local oj = jobPool:get(eid)
            local u = unitPool:get(eid)
            if oj ~= nil and oj.carry_qty > 0 and oj.carry_variant_id ~= 0 and self.storage and u ~= nil then
                local p = posPool:get(eid)
                self.storage:depositVariant(u.faction, oj.carry_variant_id, oj.carry_qty, {
                    gx = p and p.gx or nil,
                    gy = p and p.gy or nil,
                    skipFlow = true,
                })
            end
            if self.spatial then self.spatial:unlinkEntity(eid) end
            local p = posPool:get(eid)
            if p ~= nil then markChunkDirty(world, p.gx, p.gy) end
            world:destroy(eid)
        end
    end
end

---Steps all extraction, farming, ox-hauling, healer patrol, livestock, and wildlife herd ticks.
function ExtractionFarming:step(_dt, _tick, faction)
    for wpEid in pairs(self.farmPlots) do
        if not self.world:alive(wpEid) then
            destroyFarmPlot(self, wpEid)
        end
    end
    local fac = faction or self.faction
    local world = self.world
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local jobPool = world.pools.Job
    local posPool = world.pools.Position
    local motPool = world.pools.Motion
    local unitPool = world.pools.Unit

    stepHerdsAndAmbient(self, fac)

    local eids = {}
    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            if st ~= nil and st.faction == fac then
                eids[#eids + 1] = eid
            end
        end
    end
    table.sort(eids)

    for i = 1, #eids do
        local wpEid = eids[i]
        local ws = wsPool:get(wpEid)
        if ws ~= nil and ws.sleeping == 0 then
            local pid = ws.prefab_id

            -- Ensure livestock companions exist even while unstaffed/waiting.
            if pid == OX_TETHER_PREFAB_ID then
                ensureCompanionUnit(self, wpEid, "Ox", fac, 1)
                -- Drive companion Ox linked to this tether.
                for uIdx = 0, unitPool.count - 1 do
                    local oxEid = unitPool.denseToEid[uIdx]
                    if world:alive(oxEid) and unitPool.data[uIdx].unit_type_id == OX_TYPE_ID then
                        local oj = jobPool:get(oxEid)
                        if oj ~= nil and oj.workplace_eid == wpEid then
                            stepOxHauler(self, fac, wpEid, ws, oxEid, oj)
                            break
                        end
                    end
                end
            elseif pid == DAIRY_FARM_PREFAB_ID then
                ensureCompanionUnit(self, wpEid, "Cow", fac, 2)
            end

            -- Skip workplaces currently handled by ProductionSystem (e.g. preservation modes).
            if not Jobs.isPreserveModeActive(pid, ws.active_mode) then
                local wEid = ws.worker_eid
                if wEid ~= 0 and world:alive(wEid) then
                    local job = jobPool:get(wEid)
                    local pos = posPool:get(wEid)
                    local mot = motPool:get(wEid)
                    if job ~= nil and pos ~= nil and job.workplace_eid == wpEid then
                        if job.timer_ticks > 0 and job.stage ~= STAGE.EXTRACT_TICKS then
                            job.timer_ticks = job.timer_ticks - 1
                        elseif pid == WOODCUTTER_PREFAB_ID then
                            stepWoodcutter(self, fac, wpEid, ws, wEid, job, pos, mot)
                        elseif pid == QUARRY_PREFAB_ID then
                            stepDepositExtractor(self, fac, wpEid, ws, wEid, job, pos, mot, {
                                depositKindId = STONE_DEPOSIT_ID,
                                recipeSlug = "quarry_stone",
                                variantId = FIELDSTONE_ID,
                                yieldQty = 8,
                                stagedCap = ExtractionFarming.MAX_QUARRY_STAGED_STONE,
                            })
                        elseif pid == MINE_PREFAB_ID then
                            stepDepositExtractor(self, fac, wpEid, ws, wEid, job, pos, mot, {
                                depositKindId = IRON_DEPOSIT_ID,
                                recipeSlug = "mine_iron",
                                variantId = IRON_ORE_ID,
                                yieldQty = 1,
                            })
                        elseif pid == PITCH_RIG_PREFAB_ID then
                            stepDepositExtractor(self, fac, wpEid, ws, wEid, job, pos, mot, {
                                depositKindId = PITCH_DEPOSIT_ID,
                                recipeSlug = "extract_pitch",
                                variantId = PITCH_ID,
                                yieldQty = 1,
                            })
                        elseif pid == HUNTER_PREFAB_ID then
                            stepHunter(self, fac, wpEid, ws, wEid, job, pos, mot)
                        elseif pid == WHEAT_FARM_PREFAB_ID or pid == HOPS_FARM_PREFAB_ID
                            or pid == ORCHARD_PREFAB_ID or pid == DAIRY_FARM_PREFAB_ID then
                            stepFarm(self, fac, wpEid, ws, wEid, job, pos, mot)
                        elseif pid == APOTHECARY_PREFAB_ID then
                            stepHealer(self, fac, wpEid, ws, wEid, job, pos, mot)
                        end
                    end
                end
            end
        end
    end
end

ExtractionFarming.UNIT_SPRITES = UNIT_SPRITES
ExtractionFarming.CROP_FAMILY_IDS = CROP_FAMILY_IDS

return ExtractionFarming
