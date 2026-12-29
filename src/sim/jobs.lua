-- Unified in-place JobSystem & Workplace Sleep/Wake Manager.
-- Villagers switch roles strictly by mutating SK_Job in-place (zero entity deletion/respawn).
-- Table-driven from src/data/units.lua and src/data/recipes.lua. Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Registry = require("src.core.registry")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Recipes = require("src.data.recipes")
local Variants = require("src.data.variants")
local VisualFlags = require("src.core.visual_flags")
local Kinematics = require("src.sim.kinematics")
local PathPoolMod = require("src.sim.path_pool")

local band, bor, bnot, rshift = bit.band, bit.bor, bit.bnot, bit.rshift
local floor, max, min = math.floor, math.max, math.min

local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local MAX_SLOTS = FfiDefs.STORAGE_PAD_MAX_SLOTS
local NULL_HANDLE = PathPoolMod.NULL_HANDLE
local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY

local Jobs = {}
Jobs.__index = Jobs

-- Frozen worker role IDs (0 = idle peasant / no job).
Jobs.ROLE_ORDER = {
    "Woodcutter",
    "Stonemason",
    "OxHandler",
    "Miner",
    "Pitcher",
    "WheatFarmer",
    "HopsFarmer",
    "OrchardFarmer",
    "DairyFarmer",
    "Hunter",
    "Miller",
    "Baker",
    "Brewer",
    "Tanner",
    "Fletcher",
    "Poleturner",
    "Blacksmith",
    "Armourer",
    "Healer",
    "Innkeeper",
    "Priest",
}
Jobs.ROLE_REGISTRY = Registry.new("job_role", Jobs.ROLE_ORDER, { startId = 1 })

-- Unified SK_Job.stage & SK_Workshop.stage enum shared across Jobs, Production & Extraction.
Jobs.STAGE = {
    IDLE            = 0,
    SEEK_INPUT      = 1,
    FETCH_INPUT     = 2,
    GO_WORKPLACE    = 3,
    CRAFT_TICKS     = 4,
    DELIVER_OUTPUT  = 5,
    SEEK_TARGET     = 6,
    GO_TARGET       = 7,
    EXTRACT_TICKS   = 8,
    RETURN_HOME     = 9,
    RETURN_CAMPFIRE = 10,
    PATROL          = 11,
    GO_PICKUP       = 12,
}

-- Declarative workplace definitions (zero hardcoded if/elseif chains).
-- Modes map 1-based SK_Workshop.active_mode -> recipe/behavior mode slug.
Jobs.WORKPLACE_DEFS = {
    WoodcutterHut  = { role = "Woodcutter",    priority = 10, kind = "extraction", workerCap = 1, defaultMode = 1, modes = { "chop" } },
    WheatFarm      = { role = "WheatFarmer",   priority = 12, kind = "farming",    workerCap = 1, defaultMode = 1, modes = { "rye", "barley", "fine_wheat" } },
    Orchard        = { role = "OrchardFarmer", priority = 14, kind = "farming",    workerCap = 1, defaultMode = 1, modes = { "apples", "dried_fruit" }, preserveModes = { dried_fruit = true } },
    DairyFarm      = { role = "DairyFarmer",   priority = 16, kind = "farming",    workerCap = 1, defaultMode = 1, modes = { "cheese", "aged_cheese" }, preserveModes = { aged_cheese = true } },
    HunterHut = {
        role = "Hunter", priority = 18, kind = "extraction", workerCap = 1, defaultMode = 1,
        modes = { "hunt", "salted_meat", "smoked_fish" },
        preserveModes = { salted_meat = true, smoked_fish = true },
    },
    HopsFarm       = { role = "HopsFarmer",    priority = 20, kind = "farming",    workerCap = 1, defaultMode = 1, modes = { "hops" } },
    Quarry         = { role = "Stonemason",    priority = 22, kind = "extraction", workerCap = 1, defaultMode = 1, modes = { "quarry" } },
    OxTether       = { role = "OxHandler",     priority = 24, kind = "ox_tether",  workerCap = 1, defaultMode = 1, modes = { "haul" } },
    Mine           = { role = "Miner",         priority = 26, kind = "extraction", workerCap = 1, defaultMode = 1, modes = { "mine" } },
    PitchRig       = { role = "Pitcher",       priority = 28, kind = "extraction", workerCap = 1, defaultMode = 1, modes = { "pitch" } },
    Windmill       = { role = "Miller",        priority = 30, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "milling", "dried_grain" }, preserveModes = { dried_grain = true } },
    Bakery         = { role = "Baker",         priority = 32, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "bread", "hardtack" }, preserveModes = { hardtack = true } },
    Brewery        = { role = "Brewer",        priority = 34, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "ale", "spiced_ale" }, preserveModes = { spiced_ale = true } },
    TannerWorkshop = { role = "Tanner",        priority = 36, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "leatherArmor" } },
    Fletcher       = { role = "Fletcher",      priority = 40, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "bow", "crossbow" } },
    Poleturner     = { role = "Poleturner",    priority = 42, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "spear", "pike" } },
    Blacksmith     = { role = "Blacksmith",    priority = 44, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "mace", "sword" } },
    Armorer        = { role = "Armourer",      priority = 46, kind = "workshop",   workerCap = 1, defaultMode = 1, modes = { "shield" } },
    Inn            = { role = "Innkeeper",     priority = 50, kind = "service",    workerCap = 1, defaultMode = 1, modes = { "serve_ale" } },
    Apothecary     = { role = "Healer",        priority = 52, kind = "service",    workerCap = 1, defaultMode = 1, modes = { "heal" } },
    Chapel         = { role = "Priest",        priority = 80, kind = "religion",   workerCap = 1, defaultMode = 1, modes = { "bless" } },
}

Jobs.WORKPLACE_BY_PREFAB_ID = {}
for slug, def in pairs(Jobs.WORKPLACE_DEFS) do
    local pid = Prefabs.REGISTRY:requireId(slug)
    def.prefabSlug = slug
    def.prefabId = pid
    def.roleId = Jobs.ROLE_REGISTRY:requireId(def.role)
    Jobs.WORKPLACE_BY_PREFAB_ID[pid] = def
end

-- Verified legacy atlas worker sprites (src/assets/raw/object_quads.lua).
Jobs.ROLE_WALK_QUADS = {
    Peasant       = "body_peasant_walk_s (1)",
    Woodcutter    = "body_woodcutter_walk_s (1)",
    Stonemason    = "body_stonemason_walk_s (1)",
    OxHandler     = "body_stonemason_walk_s (1)",
    Miner         = "body_iron_miner_walk_s (1)",
    Pitcher       = "body_pitch_worker_walk_s (1)",
    WheatFarmer   = "body_farmer_walk_s (1)",
    HopsFarmer    = "body_farmer_walk_s (1)",
    OrchardFarmer = "body_farmer_walk_s (1)",
    DairyFarmer   = "body_farmer_walk_s (1)",
    Hunter        = "body_hunter_walk_s (1)",
    Miller        = "body_miller_walk_flour_s (1)",
    Baker         = "body_baker_walk_s (1)",
    Brewer        = "body_brewer_walk_s (1)",
    Tanner        = "body_tanner_walk_s (1)",
    Fletcher      = "body_fletcher_walk_s (1)",
    Poleturner    = "body_poleturner_walk_s (1)",
    Blacksmith    = "body_blacksmith_walk_s (1)",
    Armourer      = "body_armourer_walk_s (1)",
    Healer        = "body_healer_walk_s (1)",
    Innkeeper     = "body_innkeeper_walk_s (1)",
    Priest        = "body_priest_walk_s (1)",
}

Jobs.DEFAULT_ASSIGN_INTERVAL = 15

local PEASANT_TYPE_ID = Units.REGISTRY:requireId("Peasant")
local CAMPFIRE_PREFAB_ID = Prefabs.REGISTRY:requireId("Campfire")

local function resolveWorkplaceDef(prefabOrId)
    if type(prefabOrId) == "number" then
        return Jobs.WORKPLACE_BY_PREFAB_ID[prefabOrId]
    elseif type(prefabOrId) == "string" then
        return Jobs.WORKPLACE_DEFS[Prefabs.resolveSlug(prefabOrId)]
    end
    return nil
end

function Jobs.getRoleSlug(roleId)
    if not roleId or roleId == 0 then
        return nil
    end
    return Jobs.ROLE_REGISTRY:slug(roleId)
end

function Jobs.getRoleId(slug)
    if not slug then
        return 0
    end
    return Jobs.ROLE_REGISTRY:id(slug) or 0
end

function Jobs.getWorkplaceSpec(prefabOrId)
    return resolveWorkplaceDef(prefabOrId)
end

function Jobs.getModeSlug(prefabOrId, modeIdx)
    local def = resolveWorkplaceDef(prefabOrId)
    if not def or not def.modes or #def.modes == 0 then
        return nil
    end
    local idx = modeIdx and modeIdx >= 1 and modeIdx or (def.defaultMode or 1)
    if idx > #def.modes then idx = 1 end
    return def.modes[idx]
end

function Jobs.getModeCount(prefabOrId)
    local def = resolveWorkplaceDef(prefabOrId)
    return (def and def.modes) and #def.modes or 0
end

function Jobs.isPreserveModeActive(prefabOrId, modeIdx)
    local def = resolveWorkplaceDef(prefabOrId)
    if not def or not def.preserveModes then
        return false
    end
    local slug = Jobs.getModeSlug(def.prefabId, modeIdx)
    return slug ~= nil and def.preserveModes[slug] == true
end

function Jobs.resolveDefaultRecipeId(prefabSlug, modeSlug)
    local list = Recipes.getForWorkplace(prefabSlug)
    if #list == 0 then
        return 0
    end
    local best = nil
    for i = 1, #list do
        local r = list[i]
        if (modeSlug == nil or r.mode == modeSlug or (r.mode == nil and not (modeSlug == "dried_grain" and r.kind == "workshop"))) then
            if not best or (r.priority or 99) < (best.priority or 99) then
                best = r
            end
        end
    end
    return (best and best.id) or list[1].id
end

function Jobs.getEntityFootprintRect(world, eid)
    local pos = world.pools.Position:get(eid)
    if pos == nil then
        return 0, 0, 1, 1
    end
    local fp = world.pools.Footprint:get(eid)
    if fp ~= nil then
        return pos.gx, pos.gy, max(1, fp.w), max(1, fp.h)
    end
    local st = world.pools.Structure:get(eid)
    if st ~= nil then
        local def = Prefabs.getById(st.prefab_id)
        if def then
            return pos.gx, pos.gy, max(1, def.w or 1), max(1, def.h or 1)
        end
    end
    return pos.gx, pos.gy, 1, 1
end

---Returns Chebyshev distance from mover's tile (gx, gy) to target entity's footprint rectangle.
function Jobs.distToEntityRect(world, moverEid, targetEid)
    local mp = world.pools.Position:get(moverEid)
    local tp = world.pools.Position:get(targetEid)
    if mp == nil or tp == nil then
        return 999999
    end
    local tx, ty, tw, th = Jobs.getEntityFootprintRect(world, targetEid)
    local dx = 0
    if mp.gx < tx then dx = tx - mp.gx
    elseif mp.gx >= tx + tw then dx = mp.gx - (tx + tw - 1) end
    local dy = 0
    if mp.gy < ty then dy = ty - mp.gy
    elseif mp.gy >= ty + th then dy = mp.gy - (ty + th - 1) end
    return max(dx, dy)
end

function Jobs.isNearEntity(world, moverEid, targetEid, maxDist)
    if not world:alive(moverEid) or not world:alive(targetEid) then
        return false
    end
    return Jobs.distToEntityRect(world, moverEid, targetEid) <= (maxDist or 1)
end

---Collects walkable perimeter tiles adjacent to targetEid's footprint (handles 1x1 and NxN).
function Jobs.getPerimeterGoals(world, navSurface, targetEid, factionMask)
    if not world:alive(targetEid) then
        return {}
    end
    local tx, ty, tw, th = Jobs.getEntityFootprintRect(world, targetEid)
    local ww, wh = world.worldW, world.worldH
    local x0 = max(0, tx - 1)
    local y0 = max(0, ty - 1)
    local x1 = min(ww - 1, tx + tw)
    local y1 = min(wh - 1, ty + th)
    local goals = {}
    local mask = factionMask or ACCESS_AUTO_GATE_PLAYER

    for gy = y0, y1 do
        for gx = x0, x1 do
            local onBorder = (gx == tx - 1 or gx == tx + tw or gy == ty - 1 or gy == ty + th)
            if onBorder then
                if navSurface == nil or navSurface:isWalkable(gx, gy, 0, mask) then
                    goals[#goals + 1] = { gx = gx, gy = gy, layer = 0 }
                end
            end
        end
    end
    -- Include target tile itself if walkable (e.g. Campfire, felled stump, walkable deposit).
    if #goals == 0 then
        for gy = max(0, ty), min(wh - 1, ty + th - 1) do
            for gx = max(0, tx), min(ww - 1, tx + tw - 1) do
                if navSurface == nil or navSurface:isWalkable(gx, gy, 0, mask) then
                    goals[#goals + 1] = { gx = gx, gy = gy, layer = 0 }
                end
            end
        end
    end
    return goals
end

local function entityFactionMask(world, eid)
    local u = world.pools.Unit:get(eid)
    local fac = u ~= nil and u.faction or 1
    return (fac >= 2) and ACCESS_AUTO_GATE_ENEMY or ACCESS_AUTO_GATE_PLAYER
end

local function markEntityChunkDirty(world, eid)
    local pos = world.pools.Position:get(eid)
    if pos ~= nil then
        world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
    end
end

local function findKingdomProductivityPct(world, faction)
    local pool = world.pools.KingdomState
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if world:alive(eid) and pool.data[i].faction == faction then
            local pct = tonumber(pool.data[i].productivity_pct) or 100
            if pct < 50 then return 50 end
            if pct > 150 then return 150 end
            return pct
        end
    end
    return 100
end

---@param world table FFI ECS World
---@param opts? table { spatial, navSurface, pathfinder, pathPool, kinematics, quads, storage, faction, assignInterval }
---@return table
function Jobs.new(world, opts)
    if not world then
        error("Jobs.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    return setmetatable({
        world = world,
        spatial = options.spatial,
        navSurface = options.navSurface,
        pathfinder = options.pathfinder,
        pathPool = options.pathPool,
        kinematics = options.kinematics,
        quads = options.quads,
        storage = options.storage,
        faction = options.faction or 1,
        assignInterval = options.assignInterval or Jobs.DEFAULT_ASSIGN_INTERVAL,
        _assignTimer = 0,
        _lastStructCount = -1,
        _lastUnitCount = -1,
    }, Jobs)
end

function Jobs:reset()
    self._assignTimer = 0
    self._lastStructCount = -1
    self._lastUnitCount = -1
end

function Jobs:getProductivityPct(faction)
    return findKingdomProductivityPct(self.world, faction or self.faction)
end

function Jobs:scaleTicks(faction, baseTicks)
    local pct = self:getProductivityPct(faction)
    return max(1, floor((baseTicks or 30) * 100 / pct + 0.5))
end

function Jobs:setWorkerVisual(workerEid, roleSlug, customQuadKey)
    if not self.quads or not self.world:alive(workerEid) then
        return false
    end
    local vis = self.world.pools.Visual:get(workerEid)
    if vis == nil then
        return false
    end
    local key = customQuadKey or Jobs.ROLE_WALK_QUADS[roleSlug or "Peasant"] or Jobs.ROLE_WALK_QUADS.Peasant
    local qid = self.quads:getLegacyQuadId(key) or 0
    if qid == 0 then
        qid = self.quads:getLegacyQuadId(Jobs.ROLE_WALK_QUADS.Peasant) or 0
    end
    if qid ~= 0 and (vis.quad_id ~= qid or band(vis.flags, VisualFlags.QUATERNIUS) ~= 0) then
        vis.quad_id = qid
        vis.flags = band(vis.flags, bnot(VisualFlags.QUATERNIUS))
        markEntityChunkDirty(self.world, workerEid)
        return true
    end
    return false
end

function Jobs:setWorkplaceVisualWorking(workplaceEid, isWorking)
    if not self.world:alive(workplaceEid) then
        return
    end
    local ws = self.world.pools.Workshop:get(workplaceEid)
    local vis = self.world.pools.Visual:get(workplaceEid)
    local changed = false
    if ws ~= nil then
        local hasFlag = band(ws.flags, FfiDefs.WORKSHOP_FLAG_WORKING) ~= 0
        if isWorking and not hasFlag then
            ws.flags = bor(ws.flags, FfiDefs.WORKSHOP_FLAG_WORKING)
            changed = true
        elseif not isWorking and hasFlag then
            ws.flags = band(ws.flags, bnot(FfiDefs.WORKSHOP_FLAG_WORKING))
            changed = true
        end
    end
    if vis ~= nil then
        local hasInt = band(vis.flags, VisualFlags.INTERIOR) ~= 0
        if isWorking and not hasInt then
            vis.flags = bor(vis.flags, VisualFlags.INTERIOR)
            changed = true
        elseif not isWorking and hasInt then
            vis.flags = band(vis.flags, bnot(VisualFlags.INTERIOR))
            changed = true
        end
    end
    if changed then
        markEntityChunkDirty(self.world, workplaceEid)
    end
end

function Jobs:clearWorkplaceReservation(workplaceEid)
    local ws = self.world.pools.Workshop:get(workplaceEid)
    if ws == nil then
        return
    end
    ws.reserved_variant_id = 0
    ws.reserved_qty = 0
    ws.flags = band(ws.flags, bnot(FfiDefs.WORKSHOP_FLAG_INPUT_RESERVED))
end

function Jobs:releaseTargetReservation(workerEid, targetEid)
    if not targetEid or targetEid == 0 or not self.world:alive(targetEid) then
        return
    end
    local fl = self.world.pools.Flora:get(targetEid)
    if fl ~= nil and fl.reserved_by == workerEid then
        fl.reserved_by = 0
    end
    local dep = self.world.pools.Deposit:get(targetEid)
    if dep ~= nil and dep.reserved_by == workerEid then
        dep.reserved_by = 0
    end
    local preyJob = self.world.pools.Job:get(targetEid)
    if preyJob ~= nil and preyJob.target_eid == workerEid then
        local u = self.world.pools.Unit:get(targetEid)
        if u ~= nil then
            local udef = Units.getById(u.unit_type_id)
            if udef and udef.kind == "animal" then
                preyJob.target_eid = 0
            end
        end
    end
end

function Jobs:stopMotion(eid)
    local mot = self.world.pools.Motion:get(eid)
    if mot == nil then
        return
    end
    if self.pathPool and mot.path_handle ~= NULL_HANDLE then
        self.pathPool:free(mot.path_handle)
    end
    mot.path_handle = NULL_HANDLE
    mot.path_len = 0
    mot.path_idx = 0
    mot.state = Kinematics.STATE_IDLE
end

function Jobs:pathToEntity(workerEid, targetEid, opts)
    local world = self.world
    if not world:alive(workerEid) or not world:alive(targetEid) then
        return false
    end
    if Jobs.isNearEntity(world, workerEid, targetEid, (opts and opts.arrivalDist) or 1) then
        self:stopMotion(workerEid)
        local mot = world.pools.Motion:get(workerEid)
        if mot ~= nil then
            mot.state = Kinematics.STATE_ARRIVED
        end
        return true
    end
    local pos = world.pools.Position:get(workerEid)
    local mot = world.pools.Motion:get(workerEid)
    if pos == nil or mot == nil then
        return false
    end
    if not self.pathfinder or not self.kinematics then
        return false
    end
    local fMask = entityFactionMask(world, workerEid)
    local goals = Jobs.getPerimeterGoals(world, self.navSurface, targetEid, fMask)
    if #goals == 0 then
        return false
    end
    if self.navSurface then
        self.navSurface:sync(self.spatial)
    end
    local handle, len, ggx, ggy = self.pathfinder:findPathToGoals(pos.gx, pos.gy, pos.layer, goals, {
        canClimb = false,
        factionMask = fMask,
        maxExpansions = (opts and opts.maxExpansions) or 4096,
    })
    if handle == NULL_HANDLE or len <= 0 then
        self:stopMotion(workerEid)
        mot.state = Kinematics.STATE_BLOCKED
        return false
    end
    self.kinematics:assignPath(world, workerEid, handle, len, ggx, ggy)
    return true
end

function Jobs:pathToTile(workerEid, gx, gy, opts)
    local world = self.world
    if not world:alive(workerEid) then
        return false
    end
    local pos = world.pools.Position:get(workerEid)
    local mot = world.pools.Motion:get(workerEid)
    if pos == nil or mot == nil then
        return false
    end
    local tx = max(0, min(world.worldW - 1, floor(gx)))
    local ty = max(0, min(world.worldH - 1, floor(gy)))
    if pos.gx == tx and pos.gy == ty then
        self:stopMotion(workerEid)
        mot.state = Kinematics.STATE_ARRIVED
        return true
    end
    if not self.pathfinder or not self.kinematics then
        return false
    end
    if self.navSurface then
        self.navSurface:sync(self.spatial)
    end
    if mot.state == Kinematics.STATE_WAITING_PATH and mot.goal_gx == tx and mot.goal_gy == ty then
        return true
    end
    local fMask = entityFactionMask(world, workerEid)
    if self.pathfinder:enqueue(workerEid, pos.gx, pos.gy, pos.layer, tx, ty, 0, false, fMask) then
        mot.state = Kinematics.STATE_WAITING_PATH
        mot.goal_gx = tx
        mot.goal_gy = ty
        return true
    end
    local handle, len = self.pathfinder:findPath(pos.gx, pos.gy, pos.layer, tx, ty, 0, {
        canClimb = false,
        factionMask = fMask,
        maxExpansions = (opts and opts.maxExpansions) or 4096,
    })
    if handle == NULL_HANDLE or len <= 0 then
        self:stopMotion(workerEid)
        mot.state = Kinematics.STATE_BLOCKED
        return false
    end
    self.kinematics:assignPath(world, workerEid, handle, len, tx, ty)
    return true
end

function Jobs:isArrivedAtEntity(workerEid, targetEid, maxDist)
    if not self.world:alive(workerEid) or not self.world:alive(targetEid) then
        return false
    end
    local d = Jobs.distToEntityRect(self.world, workerEid, targetEid)
    if d <= (maxDist or 1) then
        return true
    end
    local mot = self.world.pools.Motion:get(workerEid)
    if mot ~= nil and mot.state == Kinematics.STATE_ARRIVED and d <= (maxDist or 1) + 1 then
        return true
    end
    return false
end

function Jobs:findNearestCampfireOrKeep(faction, fromGx, fromGy)
    local world = self.world
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local bestCamp = 0
    local bestCampDist = 1e18
    local bestKeep = 0
    local bestKeepDist = 1e18

    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].faction == faction then
            local pid = stPool.data[i].prefab_id
            local pos = posPool:get(eid)
            if pos ~= nil then
                local dx = pos.gx - fromGx
                local dy = pos.gy - fromGy
                local d2 = dx * dx + dy * dy
                if pid == CAMPFIRE_PREFAB_ID then
                    if d2 < bestCampDist or (d2 == bestCampDist and eid < bestCamp) then
                        bestCampDist = d2
                        bestCamp = eid
                    end
                else
                    local def = Prefabs.getById(pid)
                    if def and def.keepTier and def.keepTier > 0 then
                        if d2 < bestKeepDist or (d2 == bestKeepDist and eid < bestKeep) then
                            bestKeepDist = d2
                            bestKeep = eid
                        end
                    end
                end
            end
        end
    end
    return (bestCamp ~= 0) and bestCamp or bestKeep
end

function Jobs:findNearestPadWithVariant(faction, variantId, fromGx, fromGy, minQty)
    if not self.storage then
        return 0
    end
    local def = Variants.getById(variantId)
    if not def then
        return 0
    end
    local need = minQty or 1
    local pads = self.storage:getPadEntityIds(faction, def.padKindId)
    local posPool = self.world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 1, #pads do
        local pid = pads[i]
        if self.storage:getPadVariantQty(pid, variantId) >= need then
            local pos = posPool:get(pid)
            local d2 = 0
            if pos ~= nil then
                local dx = pos.gx - fromGx
                local dy = pos.gy - fromGy
                d2 = dx * dx + dy * dy
            end
            if d2 < bestD2 or (d2 == bestD2 and pid < bestEid) then
                bestD2 = d2
                bestEid = pid
            end
        end
    end
    return bestEid
end

function Jobs:findNearestPadWithFreeSpace(faction, physSlug, fromGx, fromGy)
    if not self.storage then
        return 0
    end
    local kindSlug = self.storage.PHYSICAL_PAD_KIND[physSlug]
    if not kindSlug then
        return 0
    end
    local pads = self.storage:getPadEntityIds(faction, kindSlug)
    local posPool = self.world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 1, #pads do
        local pid = pads[i]
        if self.storage:getPadFreeForPhysical(pid, physSlug) > 0 then
            local pos = posPool:get(pid)
            local d2 = 0
            if pos ~= nil then
                local dx = pos.gx - fromGx
                local dy = pos.gy - fromGy
                d2 = dx * dx + dy * dy
            end
            if d2 < bestD2 or (d2 == bestD2 and pid < bestEid) then
                bestD2 = d2
                bestEid = pid
            end
        end
    end
    return bestEid
end

---Ensures every living workplace structure has an initialized SK_Workshop component.
---Existing SK_Workshop components (e.g. from SKV2 load) are never overwritten.
function Jobs:ensureWorkplaces(faction)
    local fac = faction or self.faction
    local world = self.world
    local stPool = world.pools.Structure
    local wsPool = world.pools.Workshop
    local created = 0

    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool.data[i]
            if st.faction == fac then
                local spec = Jobs.WORKPLACE_BY_PREFAB_ID[st.prefab_id]
                if spec and not wsPool:has(eid) then
                    local ws = world:add("Workshop", eid)
                    local modeIdx = spec.defaultMode or 1
                    local modeSlug = Jobs.getModeSlug(spec.prefabId, modeIdx)
                    ws.prefab_id = spec.prefabId
                    ws.active_mode = modeIdx
                    ws.recipe_id = Jobs.resolveDefaultRecipeId(spec.prefabSlug, modeSlug)
                    ws.timer_ticks = 0
                    ws.duration_ticks = 0
                    ws.worker_eid = 0
                    ws.staged_qty = 0
                    ws.reserved_variant_id = 0
                    ws.reserved_qty = 0
                    ws.sleeping = st.sleeping
                    ws.stage = Jobs.STAGE.IDLE
                    ws.worker_cap = spec.workerCap or 1
                    ws.fertility_pct = 100
                    ws.repeat_count = 0
                    ws.last_family_id = 0
                    ws.flags = 0
                    created = created + 1
                end
            end
        end
    end
    return created
end

function Jobs:getIdlePeasants(faction)
    local fac = faction or self.faction
    local world = self.world
    local unitPool = world.pools.Unit
    local jobPool = world.pools.Job
    local out = {}
    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) then
            local u = unitPool.data[i]
            if u.faction == fac and u.unit_type_id == PEASANT_TYPE_ID then
                local job = jobPool:get(eid)
                if job == nil or (job.role == 0 and job.workplace_eid == 0) then
                    out[#out + 1] = eid
                end
            end
        end
    end
    table.sort(out)
    return out
end

---Assigns a living villager entity to workplaceEid strictly IN-PLACE (zero entity churn).
---@return boolean assigned
function Jobs:assignWorker(workerEid, workplaceEid)
    local world = self.world
    if not world:alive(workerEid) or not world:alive(workplaceEid) then
        return false
    end
    local u = world.pools.Unit:get(workerEid)
    local st = world.pools.Structure:get(workplaceEid)
    if u == nil or st == nil or u.faction ~= st.faction then
        return false
    end
    local spec = Jobs.WORKPLACE_BY_PREFAB_ID[st.prefab_id]
    if not spec then
        return false
    end
    self:ensureWorkplaces(st.faction)
    local ws = world.pools.Workshop:get(workplaceEid)
    if ws == nil or ws.sleeping ~= 0 then
        return false
    end
    if ws.worker_eid ~= 0 and ws.worker_eid ~= workerEid then
        if world:alive(ws.worker_eid) then
            return false
        end
        ws.worker_eid = 0
        ws.stage = Jobs.STAGE.IDLE
        ws.timer_ticks = 0
        self:clearWorkplaceReservation(workplaceEid)
        self:setWorkplaceVisualWorking(workplaceEid, false)
    end

    local job = world.pools.Job:get(workerEid)
    if job == nil then
        job = world:add("Job", workerEid)
    end
    -- If villager was working elsewhere, cleanly vacate previous workplace first.
    if job.workplace_eid ~= 0 and job.workplace_eid ~= workplaceEid then
        self:releaseWorker(workerEid, false)
        job = world.pools.Job:get(workerEid)
    end

    self:releaseTargetReservation(workerEid, job.target_eid)
    self:stopMotion(workerEid)

    job.role = spec.roleId
    job.stage = Jobs.STAGE.IDLE
    job.carry_qty = 0
    job.carry_variant_id = 0
    job.workplace_eid = workplaceEid
    job.target_eid = 0
    job.timer_ticks = 0
    -- Preserve JOB_FLAG_ILL across role switches so healers can still cure sick workers.
    job.flags = band(job.flags, FfiDefs.JOB_FLAG_ILL)

    ws.worker_eid = workerEid
    ws.stage = Jobs.STAGE.IDLE
    ws.timer_ticks = 0

    self:setWorkerVisual(workerEid, spec.role)
    self:pathToEntity(workerEid, workplaceEid)
    return true
end

---Releases a villager back to idle peasant at Campfire strictly IN-PLACE (zero entity churn).
---@return boolean released
function Jobs:releaseWorker(workerEid, sendToCampfire)
    local world = self.world
    if not world:alive(workerEid) then
        return false
    end
    local job = world.pools.Job:get(workerEid)
    if job == nil then
        return false
    end

    local wpEid = job.workplace_eid
    local prevTarget = job.target_eid
    self:releaseTargetReservation(workerEid, prevTarget)
    self:stopMotion(workerEid)

    if wpEid ~= 0 and world:alive(wpEid) then
        local ws = world.pools.Workshop:get(wpEid)
        if ws ~= nil and ws.worker_eid == workerEid then
            ws.worker_eid = 0
            ws.stage = Jobs.STAGE.IDLE
            ws.timer_ticks = 0
            self:clearWorkplaceReservation(wpEid)
            self:setWorkplaceVisualWorking(wpEid, false)
        end
    end

    if job.carry_qty > 0 and job.carry_variant_id ~= 0 and self.storage then
        local pos = world.pools.Position:get(workerEid)
        local u = world.pools.Unit:get(workerEid)
        if u ~= nil then
            self.storage:depositVariant(u.faction, job.carry_variant_id, job.carry_qty, {
                gx = pos and pos.gx or nil,
                gy = pos and pos.gy or nil,
                skipFlow = true,
            })
        end
    end

    job.role = 0
    job.workplace_eid = 0
    job.target_eid = 0
    job.carry_qty = 0
    job.carry_variant_id = 0
    job.timer_ticks = 0
    job.flags = band(job.flags, FfiDefs.JOB_FLAG_ILL)
    self:setWorkerVisual(workerEid, "Peasant")

    if sendToCampfire ~= false then
        local pos = world.pools.Position:get(workerEid)
        local u = world.pools.Unit:get(workerEid)
        if pos ~= nil and u ~= nil then
            local campEid = self:findNearestCampfireOrKeep(u.faction, pos.gx, pos.gy)
            if campEid ~= 0 then
                job.stage = Jobs.STAGE.RETURN_CAMPFIRE
                job.target_eid = campEid
                self:pathToEntity(workerEid, campEid)
                return true
            end
        end
    end
    job.stage = Jobs.STAGE.IDLE
    return true
end

function Jobs:isSleeping(workplaceEid)
    local ws = self.world.pools.Workshop:get(workplaceEid)
    if ws ~= nil then
        return ws.sleeping ~= 0
    end
    local st = self.world.pools.Structure:get(workplaceEid)
    return st ~= nil and st.sleeping ~= 0
end

---Toggles workplace sleep/wake state cleanly, releasing its worker on sleep without deleting entities.
function Jobs:setSleeping(workplaceEid, sleeping)
    local world = self.world
    if not world:alive(workplaceEid) then
        return false
    end
    local st = world.pools.Structure:get(workplaceEid)
    if st == nil then
        return false
    end
    local sleepByte = sleeping and 1 or 0
    local changed = (st.sleeping ~= sleepByte)
    st.sleeping = sleepByte

    local ws = world.pools.Workshop:get(workplaceEid)
    if ws ~= nil then
        if ws.sleeping ~= sleepByte then
            changed = true
        end
        ws.sleeping = sleepByte
        if sleeping then
            local wEid = ws.worker_eid
            if wEid ~= 0 and world:alive(wEid) then
                self:releaseWorker(wEid, true)
            else
                ws.worker_eid = 0
                ws.stage = Jobs.STAGE.IDLE
                ws.timer_ticks = 0
                self:clearWorkplaceReservation(workplaceEid)
                self:setWorkplaceVisualWorking(workplaceEid, false)
            end
        end
    end
    if changed then
        markEntityChunkDirty(world, workplaceEid)
    end
    return true
end

function Jobs:toggleSleeping(workplaceEid)
    return self:setSleeping(workplaceEid, not self:isSleeping(workplaceEid))
end

---Changes a workplace's active recipe/crop/weapon/preserve mode (and resets stale un-fetched claims).
function Jobs:setWorkplaceMode(workplaceEid, modeSlugOrIdx)
    local world = self.world
    if not world:alive(workplaceEid) then
        return false
    end
    local ws = world.pools.Workshop:get(workplaceEid)
    if ws == nil then
        return false
    end
    local spec = Jobs.WORKPLACE_BY_PREFAB_ID[ws.prefab_id]
    if not spec or not spec.modes or #spec.modes == 0 then
        return false
    end
    local targetIdx = nil
    if type(modeSlugOrIdx) == "number" then
        if modeSlugOrIdx >= 1 and modeSlugOrIdx <= #spec.modes then
            targetIdx = floor(modeSlugOrIdx)
        end
    elseif type(modeSlugOrIdx) == "string" then
        for i = 1, #spec.modes do
            if spec.modes[i] == modeSlugOrIdx then
                targetIdx = i
                break
            end
        end
    end
    if not targetIdx then
        return false
    end
    if ws.active_mode == targetIdx then
        return true
    end

    ws.active_mode = targetIdx
    local modeSlug = spec.modes[targetIdx]
    ws.recipe_id = Jobs.resolveDefaultRecipeId(spec.prefabSlug, modeSlug)
    ws.stage = Jobs.STAGE.IDLE
    ws.timer_ticks = 0
    ws.duration_ticks = 0
    self:clearWorkplaceReservation(workplaceEid)
    self:setWorkplaceVisualWorking(workplaceEid, false)

    local wEid = ws.worker_eid
    if wEid ~= 0 and world:alive(wEid) then
        local job = world.pools.Job:get(wEid)
        if job ~= nil and job.stage ~= Jobs.STAGE.DELIVER_OUTPUT then
            self:releaseTargetReservation(wEid, job.target_eid)
            if job.carry_qty > 0 and job.carry_variant_id ~= 0 and self.storage then
                local pos = world.pools.Position:get(wEid)
                local u = world.pools.Unit:get(wEid)
                if u ~= nil then
                    self.storage:depositVariant(u.faction, job.carry_variant_id, job.carry_qty, {
                        gx = pos and pos.gx or nil,
                        gy = pos and pos.gy or nil,
                        skipFlow = true,
                    })
                end
            end
            job.stage = Jobs.STAGE.IDLE
            job.target_eid = 0
            job.carry_qty = 0
            job.carry_variant_id = 0
            job.timer_ticks = 0
            self:stopMotion(wEid)
        end
    end
    return true
end

function Jobs:setFallow(farmEid, isFallow)
    local ws = self.world.pools.Workshop:get(farmEid)
    if ws == nil then
        return false
    end
    local was = band(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW) ~= 0
    local want = isFallow == true
    if was == want then
        return true
    end
    if want then
        ws.flags = bor(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW)
        ws.timer_ticks = 0
        self:setWorkplaceVisualWorking(farmEid, false)
        if ws.worker_eid ~= 0 and self.world:alive(ws.worker_eid) then
            local job = self.world.pools.Job:get(ws.worker_eid)
            if job ~= nil and job.stage ~= Jobs.STAGE.DELIVER_OUTPUT then
                job.stage = Jobs.STAGE.GO_WORKPLACE
                job.timer_ticks = 0
            end
        end
    else
        ws.flags = band(ws.flags, bnot(FfiDefs.WORKSHOP_FLAG_FALLOW))
    end
    markEntityChunkDirty(self.world, farmEid)
    return true
end

function Jobs:isFallow(farmEid)
    local ws = self.world.pools.Workshop:get(farmEid)
    return ws ~= nil and band(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW) ~= 0
end

---Deterministically assigns idle peasants to open awake workplaces ordered by (priority, eid).
---@return integer assignedCount
function Jobs:assignIdlePeasants(faction)
    local fac = faction or self.faction
    self:ensureWorkplaces(fac)
    local idle = self:getIdlePeasants(fac)
    if #idle == 0 then
        return 0
    end

    local world = self.world
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local open = {}

    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            local ws = wsPool.data[i]
            if st ~= nil and st.faction == fac and ws.sleeping == 0 then
                if ws.worker_eid == 0 or not world:alive(ws.worker_eid) then
                    if ws.worker_eid ~= 0 then
                        ws.worker_eid = 0
                        ws.stage = Jobs.STAGE.IDLE
                        ws.timer_ticks = 0
                        self:clearWorkplaceReservation(eid)
                        self:setWorkplaceVisualWorking(eid, false)
                    end
                    local spec = Jobs.WORKPLACE_BY_PREFAB_ID[ws.prefab_id]
                    if spec then
                        open[#open + 1] = { eid = eid, priority = spec.priority or 50 }
                    end
                end
            end
        end
    end

    if #open == 0 then
        return 0
    end

    table.sort(open, function(a, b)
        if a.priority ~= b.priority then
            return a.priority < b.priority
        end
        return a.eid < b.eid
    end)

    local assigned = 0
    local count = min(#idle, #open)
    for i = 1, count do
        if self:assignWorker(idle[i], open[i].eid) then
            assigned = assigned + 1
        end
    end
    return assigned
end

---Returns a table mapping variantId -> total currently reserved qty across faction workshops.
function Jobs:collectReservations(faction)
    local fac = faction or self.faction
    local world = self.world
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local reserved = {}
    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local ws = wsPool.data[i]
            if ws.reserved_variant_id ~= 0 and ws.reserved_qty > 0 then
                local st = stPool:get(eid)
                if st ~= nil and st.faction == fac then
                    local vid = ws.reserved_variant_id
                    reserved[vid] = (reserved[vid] or 0) + ws.reserved_qty
                end
            end
        end
    end
    return reserved
end

---Advances orphaned-worker cleanup, workplace registration, and periodic idle-peasant staffing.
function Jobs:step(_dt, _tick, faction)
    local fac = faction or self.faction
    local world = self.world
    local jobPool = world.pools.Job
    local wsPool = world.pools.Workshop

    -- 1. Clean up workers whose workplace was destroyed/demolished or reassigned (in-place release!).
    local orphanedWorkers = nil
    for i = 0, jobPool.count - 1 do
        local eid = jobPool.denseToEid[i]
        if world:alive(eid) then
            local job = jobPool.data[i]
            if job.role ~= 0 and job.workplace_eid ~= 0 then
                local wpAlive = world:alive(job.workplace_eid)
                local ws = wpAlive and wsPool:get(job.workplace_eid) or nil
                if not wpAlive or (ws ~= nil and ws.worker_eid ~= 0 and ws.worker_eid ~= eid) then
                    if not orphanedWorkers then orphanedWorkers = {} end
                    orphanedWorkers[#orphanedWorkers + 1] = eid
                end
            end
        end
    end
    if orphanedWorkers then
        for i = 1, #orphanedWorkers do
            self:releaseWorker(orphanedWorkers[i], true)
        end
    end

    -- 2. Clear dead/released worker pointers on workshops (frees any held input reservation).
    for i = 0, wsPool.count - 1 do
        local wpEid = wsPool.denseToEid[i]
        if world:alive(wpEid) then
            local ws = wsPool.data[i]
            if ws.worker_eid ~= 0 then
                local valid = world:alive(ws.worker_eid)
                if valid then
                    local j = jobPool:get(ws.worker_eid)
                    valid = (j ~= nil and j.workplace_eid == wpEid)
                end
                if not valid then
                    ws.worker_eid = 0
                    ws.stage = Jobs.STAGE.IDLE
                    ws.timer_ticks = 0
                    self:clearWorkplaceReservation(wpEid)
                    self:setWorkplaceVisualWorking(wpEid, false)
                end
            end
        end
    end

    -- 3. Ensure new workplaces exist and staff idle peasants promptly on changes or interval.
    local structCount = world.pools.Structure.count
    local unitCount = world.pools.Unit.count
    self._assignTimer = self._assignTimer + 1
    if structCount ~= self._lastStructCount
        or unitCount ~= self._lastUnitCount
        or self._assignTimer >= self.assignInterval then
        self._assignTimer = 0
        self._lastStructCount = structCount
        self._lastUnitCount = unitCount
        self:assignIdlePeasants(fac)
    end
end

-- Helper sanity check referencing MAX_SLOTS cleanly
Jobs.MAX_SLOTS = MAX_SLOTS

return Jobs
