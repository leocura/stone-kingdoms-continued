-- SiegeAndRecruitmentSystem: pure 100% FFI recruitment, horse breeding, Engineer oil crewing,
-- Ladderman SiegeLadder placement, non-bashing grounded SiegeTower docking, and Digger
-- Bresenham moat dig/fill + perimeter wall/small-tower sapping (blocked by unfilled Moats).
-- All specialist task state lives strictly in SK_Job / SK_Fortification / SK_Combat / SK_Workshop
-- for bit-exact SKV2 save/load parity. Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local VisualFlags = require("src.core.visual_flags")
local Config = require("src.terrain.TerrainConfig")
local Fortifications = require("src.sim.fortifications")
local Kinematics = require("src.sim.kinematics")
local PathPoolMod = require("src.sim.path_pool")
local Construction = require("src.sim.construction")

local band, bor, bnot, lshift, rshift = bit.band, bit.bor, bit.bnot, bit.lshift, bit.rshift
local floor, abs, max, min, sqrt = math.floor, math.abs, math.max, math.min, math.sqrt

local FX_ONE = FfiDefs.FX_ONE
local FX_HALF = 512
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local NULL_HANDLE = PathPoolMod.NULL_HANDLE
local BIT_WATER = Config.BIT_WATER
local BIT_CLIFF_WALL = Config.BIT_CLIFF_WALL

local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY
local ACCESS_MOAT = FfiDefs.ACCESS_MOAT
local ACCESS_CLIMB_BRIDGE = FfiDefs.ACCESS_CLIMB_BRIDGE

local JOB_FLAG_HAS_LADDER = FfiDefs.JOB_FLAG_HAS_LADDER
local FORT_FLAG_CLIMB_BRIDGE = FfiDefs.FORT_FLAG_CLIMB_BRIDGE
local FORT_FLAG_NON_BLOCKING = FfiDefs.FORT_FLAG_NON_BLOCKING
local ATTACH_FLAG_CREWED = FfiDefs.ATTACH_FLAG_CREWED
local COMBAT_FLAG_RANGED = FfiDefs.COMBAT_FLAG_RANGED
local COMBAT_FLAG_SIEGE = FfiDefs.COMBAT_FLAG_SIEGE
local COMBAT_FLAG_CREWED = FfiDefs.COMBAT_FLAG_CREWED
local COMBAT_FLAG_SHIELD_COVER = FfiDefs.COMBAT_FLAG_SHIELD_COVER
local COMBAT_FLAG_DOCKED = FfiDefs.COMBAT_FLAG_DOCKED

local SIM_HZ = 30

local SiegeUnits = {}
SiegeUnits.__index = SiegeUnits

-- Specialist task stages encoded directly in SK_Job.stage (military units have SK_Job.role == 0).
SiegeUnits.STAGE = {
    NONE         = 0,
    GO_OIL       = 20,
    OPERATE_OIL  = 21,
    PLACE_LADDER = 22,
    DOCKING      = 23,
    DOCKED       = 24,
    DIG_MOAT     = 25,
    FILL_MOAT    = 26,
    UNDERMINE    = 27,
}

SiegeUnits.LADDER_PLACE_TICKS = floor(SIM_HZ * 0.5 + 0.5) -- 0.5s
SiegeUnits.MOAT_WORK_TICKS = floor(SIM_HZ * 2.5 + 0.5)    -- 2.5s
SiegeUnits.SAP_TICKS = SIM_HZ * 6                         -- 6.0s
SiegeUnits.SAP_DAMAGE = 550                               -- collapses 400 HP StoneWall & 500 HP PerimeterTower
SiegeUnits.HORSE_BREED_TICKS = SIM_HZ * 20                -- 20s per horse
SiegeUnits.STABLE_MAX_HORSES = 4
SiegeUnits.KEEP_MOAT_BUFFER = 1

-- Declarative recruitment rosters per building slug.
SiegeUnits.RECRUIT_ROSTER = {
    Barracks = { "Archer", "Spearman" },
    StoneBarracks = { "Archer", "Spearman", "Crossbowman", "Maceman", "Pikeman", "Swordsman", "Knight" },
    Cathedral = { "Monk" },
    EngineersGuild = { "Engineer", "Ladderman", "PortableShield", "Ballista", "Catapult", "Mangonel", "Trebuchet", "BatteringRam", "SiegeTower" },
    TunnelersGuild = { "Digger" },
}

-- Strict Stronghold undermining whitelist (heavy towers & all Gatehouses are immune).
SiegeUnits.SAPPABLE_PREFABS = {
    StoneWall = true,
    WalkableWoodenWall = true,
    WoodenWall = true,
    StoneStairs = true,
    WoodenStairs = true,
    WoodenTower = true,
    WoodenPerimeterTower = true,
    PerimeterTower = true,
}

-- Climbable curtain walls for SiegeLadder and SiegeTower docking.
SiegeUnits.CLIMBABLE_WALL_PREFABS = {
    StoneWall = 24,
    WalkableWoodenWall = 18,
}

local OIL_PREFAB_ID = Prefabs.REGISTRY:requireId("BoilingOilPot")
local LADDER_PREFAB_ID = Prefabs.REGISTRY:requireId("SiegeLadder")
local MOAT_PREFAB_ID = Prefabs.REGISTRY:requireId("Moat")
local STABLE_PREFAB_ID = Prefabs.REGISTRY:requireId("Stable")
local PEASANT_TYPE_ID = Units.REGISTRY:requireId("Peasant")
local ENGINEER_TYPE_ID = Units.REGISTRY:requireId("Engineer")
local LADDERMAN_TYPE_ID = Units.REGISTRY:requireId("Ladderman")
local DIGGER_TYPE_ID = Units.REGISTRY:requireId("Digger")
local SIEGE_TOWER_TYPE_ID = Units.REGISTRY:requireId("SiegeTower")

-- Verified legacy atlas unit quads (src/assets/raw/object_quads.lua).
local UNIT_QUADS = {
    Archer         = "body_archer_walk_s (1)",
    Crossbowman    = "body_crossbowman_walk_s (1)",
    Spearman       = "body_spearman_walk_s (1)",
    Maceman        = "body_maceman_walk_s (1)",
    Pikeman        = "body_pikeman_walk_s (1)",
    Swordsman      = "body_swordsman_walk_s (1)",
    Knight         = "body_knight_walk_s (1)",
    Monk           = "body_monk_walk_s (1)",
    Engineer       = "body_engineer_walk_s (1)",
    Ladderman      = "body_ladderman_walk_s (1)",
    Digger         = "body_tunnelor_walk_s (1)",
    Lord           = "body_lord_walk_s (1)",
    Catapult       = "body_catapult_s (1)",
    Trebuchet      = "body_trebuchet_s (1)",
    Ballista       = "body_catapult_s (1)",
    Mangonel       = "body_mangonel_s (1)",
    BatteringRam   = "body_battering_ram_s (1)",
    SiegeTower     = "body_siege_tower_s (1)",
    PortableShield = "body_shield_s (1)",
}

local function packTile(gx, gy)
    return bor(band(gx, 0xFFFF), lshift(band(gy, 0xFFFF), 16))
end

local function unpackTile(packed)
    return band(packed, 0xFFFF), band(rshift(packed, 16), 0xFFFF)
end

local function factionAccessMask(fac)
    return (fac >= 2) and ACCESS_AUTO_GATE_ENEMY or ACCESS_AUTO_GATE_PLAYER
end

local function markTileDirtyAndSync(self, gx, gy)
    self.world:markTileDirty(gx, gy)
    if self.spatial and self.spatial.sync then
        self.spatial:sync()
    end
    if self.navSurface and self.navSurface.sync then
        self.navSurface:sync(self.spatial)
    end
end

local function clearPath(self, eid)
    local mot = self.world.pools.Motion:get(eid)
    if mot ~= nil then
        if self.pathPool and mot.path_handle ~= NULL_HANDLE then
            self.pathPool:free(mot.path_handle)
        end
        mot.path_handle = NULL_HANDLE
        mot.path_len = 0
        mot.path_idx = 0
        mot.state = Kinematics.STATE_IDLE
    end
end

local function assignPathToTile(self, eid, gx, gy, layer)
    local ap = self.world.pools.Position:get(eid)
    local u = self.world.pools.Unit:get(eid)
    local mot = self.world.pools.Motion:get(eid)
    if ap == nil or mot == nil then
        return false
    end
    if ap.gx == gx and ap.gy == gy and (layer == nil or ap.layer == layer) then
        mot.state = Kinematics.STATE_ARRIVED
        return true
    end
    if self.pathfinder == nil or self.kinematics == nil then
        return false
    end
    local fMask = factionAccessMask(u and u.faction or 1)
    local canClimb = band(mot.flags, Kinematics.FLAG_CAN_CLIMB) ~= 0
    local tgtLayer = layer ~= nil and layer or 0
    local handle, plen = self.pathfinder:findPath(ap.gx, ap.gy, ap.layer, gx, gy, tgtLayer, {
        canClimb = canClimb,
        factionMask = fMask,
    })
    if handle == NULL_HANDLE or plen <= 0 then
        return false
    end
    self.kinematics:assignPath(self.world, eid, handle, plen, gx, gy)
    return true
end

local function hasMoatEntityAt(world, spatial, gx, gy)
    if spatial and spatial.headEid then
        local cur = spatial.headEid[gy * world.worldW + gx]
        local guard = 0
        while cur ~= 0 and guard < 65536 do
            guard = guard + 1
            local p = world.pools.Position:get(cur)
            if not p then break end
            local nxt = p.next_in_tile
            if world:alive(cur) and p.gx == gx and p.gy == gy then
                local st = world.pools.Structure:get(cur)
                if st ~= nil and st.prefab_id == MOAT_PREFAB_ID then
                    return cur
                end
            end
            cur = nxt
        end
    end
    return 0
end

local function findBlockingStructureAt(world, spatial, gx, gy)
    if not spatial or not spatial.headEid then
        return 0, nil
    end
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local fpPool = world.pools.Footprint
    local x0 = max(0, gx - 12)
    local y0 = max(0, gy - 12)
    for ay = y0, gy do
        local rowOff = ay * world.worldW
        for ax = x0, gx do
            local cur = spatial.headEid[rowOff + ax]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local p = posPool:get(cur)
                if not p then break end
                local nxt = p.next_in_tile
                if world:alive(cur) and p.gx == ax and p.gy == ay then
                    local st = stPool:get(cur)
                    if st ~= nil then
                        local def = Prefabs.getById(st.prefab_id)
                        local fp = fpPool:get(cur)
                        local fw = fp ~= nil and fp.w or (def and def.w or 1)
                        local fh = fp ~= nil and fp.h or (def and def.h or 1)
                        if gx < ax + fw and gy < ay + fh then
                            return cur, def
                        end
                    end
                end
                cur = nxt
            end
        end
    end
    return 0, nil
end

local function configureUnitComponents(world, eid, def, faction, quads)
    local u = world.pools.Unit:get(eid) or world:add("Unit", eid)
    u.unit_type_id = def.id
    u.faction = faction
    u.palette = faction
    u.flags = 0
    u.mood = 50
    u.mount_flags = def.requiresHorse and 1 or 0

    local hp = world.pools.Health:get(eid) or world:add("Health", eid)
    hp.hp = def.maxHealth or 100
    hp.max_hp = hp.hp
    hp.armor = def.armor or 0
    hp.faction = faction
    hp.damage_state = 0

    local mot = world.pools.Motion:get(eid) or world:add("Motion", eid)
    local spdMult = def.moveSpeed or 1.0
    mot.speed_fx = floor(Units.DEFAULT_STRAIGHT_SPEED_FX * spdMult + 0.5)
    mot.flags = def.canClimb and Kinematics.FLAG_CAN_CLIMB or 0
    mot.state = Kinematics.STATE_IDLE

    local c = world.pools.Combat:get(eid) or world:add("Combat", eid)
    c.melee_dmg = def.meleeDamage or 0
    c.ranged_dmg = def.rangedDamage or 0
    c.range_fx = floor((def.attackRange or 1.5) * FX_ONE + 0.5)
    c.aggro_fx = floor((def.aggroRange or 0) * FX_ONE + 0.5)
    c.cooldown_ticks = max(1, floor((def.attackCooldown or 1.2) * SIM_HZ + 0.5))
    c.timer_ticks = 0
    c.unreachable_ticks = 0
    c.stance = 2 -- aggressive by default
    c.unit_type_id = def.id
    local cFlags = 0
    if def.isRanged then cFlags = bor(cFlags, COMBAT_FLAG_RANGED) end
    if def.isSiege then
        cFlags = bor(cFlags, bor(COMBAT_FLAG_SIEGE, COMBAT_FLAG_CREWED))
    end
    if def.shieldCover then cFlags = bor(cFlags, COMBAT_FLAG_SHIELD_COVER) end
    c.flags = cFlags
    c.target_eid = 0
    c.unreachable_eid = 0

    local j = world.pools.Job:get(eid) or world:add("Job", eid)
    j.role = 0 -- military units never get drafted into civic jobs
    j.stage = SiegeUnits.STAGE.NONE
    j.carry_qty = 0
    j.carry_variant_id = 0
    j.workplace_eid = 0
    j.target_eid = 0
    j.timer_ticks = 0
    j.flags = (def.slug == "Ladderman") and JOB_FLAG_HAS_LADDER or 0

    local vis = world.pools.Visual:get(eid) or world:add("Visual", eid)
    if quads then
        local key = UNIT_QUADS[def.slug]
        local qid = key and quads:getLegacyQuadId(key) or 0
        if qid and qid ~= 0 then
            vis.quad_id = qid
            vis.flags = band(vis.flags, bnot(VisualFlags.QUATERNIUS))
        end
    end
    vis.palette = (def and def.colortable) and math.max(1, faction or 1) or 0
end

---@param world table FFI ECS World
---@param opts? table { spatial, navSurface, terrainView, pathfinder, pathPool, kinematics, storage, civic, combat, fortifications, quads }
---@return table
function SiegeUnits.new(world, opts)
    if not world then
        error("SiegeUnits.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    return setmetatable({
        world = world,
        spatial = options.spatial,
        navSurface = options.navSurface,
        terrainView = options.terrainView,
        pathfinder = options.pathfinder,
        pathPool = options.pathPool,
        kinematics = options.kinematics,
        storage = options.storage,
        civic = options.civic,
        combat = options.combat,
        fortifications = options.fortifications,
        quads = options.quads,
        recruitedCount = 0,
        laddersPlaced = 0,
        towersDocked = 0,
        moatsDug = 0,
        moatsFilled = 0,
        wallsSapped = 0,
    }, SiegeUnits)
end

---Spawns a military/siege unit entity directly (used by recruitment, AI, and tests).
function SiegeUnits:spawnUnit(unitSlug, faction, gx, gy, opts)
    local def = Units.getBySlug(unitSlug)
    if not def then
        return 0, "Unknown unit type: " .. tostring(unitSlug)
    end
    local world = self.world
    local tx = max(0, min(world.worldW - 1, floor(gx)))
    local ty = max(0, min(world.worldH - 1, floor(gy)))
    local layer = (opts and opts.layer) or 0
    local eid = world:create()

    local pos = world:add("Position", eid)
    pos.gx = tx
    pos.gy = ty
    pos.fx = tx * FX_ONE + FX_HALF
    pos.fy = ty * FX_ONE + FX_HALF
    pos.layer = layer
    if def.canClimb and self.navSurface ~= nil then
        pos.elev_px = self.navSurface:getHeight(tx, ty, layer)
    else
        pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, tx, ty)
    end
    pos.dir = 4
    pos.next_in_tile = 0

    local mot = world:add("Motion", eid)
    mot.prev_fx = pos.fx
    mot.prev_fy = pos.fy

    configureUnitComponents(world, eid, def, faction or 1, self.quads)
    if opts and opts.stance ~= nil then
        world.pools.Combat:get(eid).stance = opts.stance
    end

    if self.spatial and self.spatial.linkEntity then
        self.spatial:linkEntity(eid)
    end
    world:markChunkDirty(rshift(tx, CHUNK_SHIFT), rshift(ty, CHUNK_SHIFT))
    return eid, nil
end

---Returns total horses currently bred across a faction's Stables.
function SiegeUnits:getAvailableHorses(faction)
    local world = self.world
    local stPool = world.pools.Structure
    local wsPool = world.pools.Workshop
    local total = 0
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].prefab_id == STABLE_PREFAB_ID and stPool.data[i].faction == faction then
            local ws = wsPool:get(eid)
            if ws ~= nil then
                total = total + ws.staged_qty
            end
        end
    end
    return total
end

function SiegeUnits:consumeHorse(faction)
    local world = self.world
    local stPool = world.pools.Structure
    local wsPool = world.pools.Workshop
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].prefab_id == STABLE_PREFAB_ID and stPool.data[i].faction == faction then
            local ws = wsPool:get(eid)
            if ws ~= nil and ws.staged_qty > 0 then
                ws.staged_qty = ws.staged_qty - 1
                return true
            end
        end
    end
    return false
end

local function findIdlePeasant(world, faction)
    local uPool = world.pools.Unit
    local jPool = world.pools.Job
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if world:alive(eid) and uPool.data[i].faction == faction and uPool.data[i].unit_type_id == PEASANT_TYPE_ID then
            local j = jPool:get(eid)
            if j == nil or (j.role == 0 and j.stage == 0) then
                return eid
            end
        end
    end
    return 0
end

---Recruits a soldier, specialist, or siege engine from a Barracks/Guild/Cathedral.
---Converts an idle Peasant in-place (zero entity count churn) unless opts.spawnDirect is true.
---@return integer eid, string|nil err
function SiegeUnits:recruit(buildingEid, unitSlug, opts)
    local world = self.world
    if not world:alive(buildingEid) then
        return 0, "Invalid recruitment building"
    end
    local st = world.pools.Structure:get(buildingEid)
    local bdef = st and Prefabs.getById(st.prefab_id) or nil
    if bdef == nil then
        return 0, "Not a structure"
    end
    local roster = SiegeUnits.RECRUIT_ROSTER[bdef.slug]
    if not roster then
        return 0, bdef.slug .. " cannot recruit units"
    end
    local allowed = false
    for i = 1, #roster do
        if roster[i] == unitSlug then
            allowed = true
            break
        end
    end
    if not allowed then
        return 0, unitSlug .. " cannot be recruited at " .. bdef.slug
    end

    local udef = Units.getBySlug(unitSlug)
    if not udef then
        return 0, "Unknown unit: " .. tostring(unitSlug)
    end
    local options = opts or {}
    local fac = st.faction
    local goldCost = udef.goldCost or 0
    local woodCost = udef.woodCost or 0
    local ks = self.civic and self.civic:ensureState(fac) or nil

    if not options.ignoreCost then
        if goldCost > 0 and ks ~= nil and ks.gold < goldCost then
            return 0, "Insufficient gold"
        end
        if woodCost > 0 and self.storage and self.storage:getTotalPhysical(fac, "wood") < woodCost then
            return 0, "Insufficient wood"
        end
        if udef.weapons and #udef.weapons > 0 and self.storage then
            for i = 1, #udef.weapons do
                local w = udef.weapons[i]
                if self.storage:getTotalPhysical(fac, w) < 1 then
                    return 0, "Missing weapon: " .. w
                end
            end
        end
        if udef.requiresHorse and self:getAvailableHorses(fac) < 1 then
            return 0, "No bred horse available (build a Stable)"
        end
    end

    local peasantEid = 0
    if not udef.isSiege and not options.spawnDirect then
        peasantEid = findIdlePeasant(world, fac)
        if peasantEid == 0 then
            return 0, "No idle peasant available"
        end
    end

    -- Atomic withdrawal with rollback on unexpected failure
    if not options.ignoreCost then
        local spentWood = {}
        local spentWeapons = {}
        if woodCost > 0 and self.storage then
            local got, brk = self.storage:withdrawPhysical(fac, "wood", woodCost, self.storage.POLICY.LOWEST_VALUE)
            if got < woodCost then
                for i = 1, #brk do self.storage:depositVariant(fac, brk[i].variantId, brk[i].qty, { skipFlow = true }) end
                return 0, "Insufficient wood"
            end
            spentWood = brk
        end
        if udef.weapons and #udef.weapons > 0 and self.storage then
            for i = 1, #udef.weapons do
                local w = udef.weapons[i]
                local got, brk = self.storage:withdrawPhysical(fac, w, 1, self.storage.POLICY.LOWEST_VALUE)
                if got < 1 then
                    for j = 1, #spentWood do self.storage:depositVariant(fac, spentWood[j].variantId, spentWood[j].qty, { skipFlow = true }) end
                    for j = 1, #spentWeapons do self.storage:depositVariant(fac, spentWeapons[j].variantId, spentWeapons[j].qty, { skipFlow = true }) end
                    return 0, "Missing weapon: " .. w
                end
                spentWeapons[#spentWeapons + 1] = brk[1]
            end
        end
        if udef.requiresHorse then
            if not self:consumeHorse(fac) then
                for j = 1, #spentWood do self.storage:depositVariant(fac, spentWood[j].variantId, spentWood[j].qty, { skipFlow = true }) end
                for j = 1, #spentWeapons do self.storage:depositVariant(fac, spentWeapons[j].variantId, spentWeapons[j].qty, { skipFlow = true }) end
                return 0, "No bred horse available"
            end
        end
        if goldCost > 0 and ks ~= nil then
            ks.gold = ks.gold - goldCost
            ks.total_gold_spent = ks.total_gold_spent + goldCost
        end
    end

    local bx, by, bw, bh = Fortifications.getRect(world, buildingEid)
    local spawnX, spawnY = max(0, min(world.worldW - 1, bx + bw)), max(0, min(world.worldH - 1, by + floor(bh * 0.5)))
    if self.navSurface ~= nil and not self.navSurface:isWalkable(spawnX, spawnY, 0, factionAccessMask(fac)) then
        local foundSpawn = false
        for r = 1, 6 do
            for dy = -r, r do
                for dx = -r, r do
                    if abs(dx) == r or abs(dy) == r then
                        local cx = max(0, min(world.worldW - 1, bx + dx + (dx > 0 and bw - 1 or 0)))
                        local cy = max(0, min(world.worldH - 1, by + dy + (dy > 0 and bh - 1 or 0)))
                        if self.navSurface:isWalkable(cx, cy, 0, factionAccessMask(fac)) then
                            spawnX, spawnY = cx, cy
                            foundSpawn = true
                            break
                        end
                    end
                end
                if foundSpawn then break end
            end
            if foundSpawn then break end
        end
    end

    local eid
    if peasantEid ~= 0 then
        -- Convert idle Peasant strictly in-place (zero entity deletion/respawn!)
        eid = peasantEid
        clearPath(self, eid)
        local pos = world.pools.Position:get(eid)
        pos.gx, pos.gy = spawnX, spawnY
        pos.fx, pos.fy = spawnX * FX_ONE + FX_HALF, spawnY * FX_ONE + FX_HALF
        pos.layer = 0
        pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, spawnX, spawnY)
        local mot = world.pools.Motion:get(eid)
        if mot ~= nil then
            mot.prev_fx, mot.prev_fy = pos.fx, pos.fy
        end
        configureUnitComponents(world, eid, udef, fac, self.quads)
        if self.spatial and self.spatial.linkEntity then
            self.spatial:linkEntity(eid)
        end
        world:markChunkDirty(rshift(spawnX, CHUNK_SHIFT), rshift(spawnY, CHUNK_SHIFT))
    else
        eid = self:spawnUnit(unitSlug, fac, spawnX, spawnY)
    end
    self.recruitedCount = self.recruitedCount + 1
    return eid, nil
end

---Cancels active specialist orders cleanly and undocks a SiegeTower if moving.
function SiegeUnits:cancelOrder(eid)
    local world = self.world
    if not world:alive(eid) then
        return
    end
    local j = world.pools.Job:get(eid)
    if j ~= nil then
        if j.stage == SiegeUnits.STAGE.OPERATE_OIL and j.target_eid ~= 0 and world:alive(j.target_eid) then
            local potEid = j.target_eid
            j.target_eid = 0
            j.stage = SiegeUnits.STAGE.NONE
            -- Clear CREWED bit only if no other Engineer still crews this pot
            local anyOther = false
            local jPool = world.pools.Job
            for i = 0, jPool.count - 1 do
                local oe = jPool.denseToEid[i]
                if oe ~= eid and world:alive(oe) and jPool.data[i].target_eid == potEid and jPool.data[i].stage == SiegeUnits.STAGE.OPERATE_OIL then
                    anyOther = true
                    break
                end
            end
            if not anyOther then
                local att = world.pools.WallAttachment:get(potEid)
                if att ~= nil then
                    att.flags = band(att.flags, bnot(ATTACH_FLAG_CREWED))
                end
            end
        elseif j.stage == SiegeUnits.STAGE.DOCKED or j.stage == SiegeUnits.STAGE.DOCKING then
            self:undockTower(eid)
        else
            j.stage = SiegeUnits.STAGE.NONE
            j.target_eid = 0
            j.workplace_eid = 0
            j.timer_ticks = 0
        end
    end
end

---Orders an Engineer to move onto the rampart and operate a friendly BoilingOilPot.
function SiegeUnits:orderCrewOilPot(engineerEid, potEid)
    local world = self.world
    if not world:alive(engineerEid) or not world:alive(potEid) then
        return false, "Invalid engineer or oil pot"
    end
    local u = world.pools.Unit:get(engineerEid)
    if u == nil or u.unit_type_id ~= ENGINEER_TYPE_ID then
        return false, "Only Engineers can crew boiling oil pots"
    end
    local att = world.pools.WallAttachment:get(potEid)
    local pst = world.pools.Structure:get(potEid)
    if att == nil or att.kind ~= OIL_PREFAB_ID or pst == nil or pst.faction ~= u.faction then
        return false, "Target is not a friendly boiling oil pot"
    end
    local pp = world.pools.Position:get(potEid)
    if pp == nil then
        return false, "Invalid oil pot position"
    end
    self:cancelOrder(engineerEid)
    local j = world.pools.Job:get(engineerEid) or world:add("Job", engineerEid)
    j.stage = SiegeUnits.STAGE.GO_OIL
    j.target_eid = potEid
    j.timer_ticks = 0

    local tgtLayer = 0
    if self.navSurface ~= nil and self.navSurface:isWalkable(pp.gx, pp.gy, 1, factionAccessMask(u.faction)) then
        tgtLayer = 1
    end
    if not assignPathToTile(self, engineerEid, pp.gx, pp.gy, tgtLayer) then
        local ep = world.pools.Position:get(engineerEid)
        if ep == nil or abs(ep.gx - pp.gx) > 1 or abs(ep.gy - pp.gy) > 1 then
            j.stage = SiegeUnits.STAGE.NONE
            j.target_eid = 0
            return false, "No path to boiling oil pot"
        end
    end
    return true, nil
end

---Checks whether a SiegeLadder or SiegeTower bridge can sit on ground tile (gx, gy) against wallEid.
function SiegeUnits.canPlaceBridgeAt(world, navSurface, terrainView, spatial, gx, gy, wallEid)
    if not world:alive(wallEid) then
        return false, 0, "Invalid target wall"
    end
    local wst = world.pools.Structure:get(wallEid)
    local wpos = world.pools.Position:get(wallEid)
    if wst == nil or wpos == nil then
        return false, 0, "Target is not a wall"
    end
    local wdef = Prefabs.getById(wst.prefab_id)
    local bridgeH = wdef and SiegeUnits.CLIMBABLE_WALL_PREFABS[wdef.slug] or nil
    if not bridgeH then
        return false, 0, "Target wall cannot be scaled"
    end
    if gx < 0 or gy < 0 or gx >= world.worldW or gy >= world.worldH then
        return false, 0, "Out of bounds"
    end
    local wx, wy = wpos.gx, wpos.gy
    if math.abs(gx - wx) + math.abs(gy - wy) ~= 1 then
        return false, 0, "Must be cardinally adjacent to wall"
    end
    if terrainView ~= nil then
        local fpBits = terrainView.footprint[gy * world.worldW + gx]
        if band(fpBits, BIT_WATER) ~= 0 or band(fpBits, BIT_CLIFF_WALL) ~= 0 then
            return false, 0, "Blocked by terrain"
        end
    end
    if navSurface ~= nil then
        local cell = navSurface:getCell(gx, gy)
        if cell == nil or cell.walkable0 == 0 then
            return false, 0, "Tile is not walkable ground"
        end
        if band(cell.access_flags, ACCESS_MOAT) ~= 0 or band(cell.access_flags, ACCESS_CLIMB_BRIDGE) ~= 0 then
            return false, 0, "Tile blocked by moat or existing bridge"
        end
        local baseElev = Fortifications.getBaseElevPx(terrainView, gx, gy)
        if cell.height0 > baseElev + 8 then
            return false, 0, "Tile is already elevated"
        end
    end
    if spatial and hasMoatEntityAt(world, spatial, gx, gy) ~= 0 then
        return false, 0, "Blocked by moat"
    end
    if spatial then
        local bEid = findBlockingStructureAt(world, spatial, gx, gy)
        if bEid ~= 0 then
            return false, 0, "Blocked by structure"
        end
    end
    return true, bridgeH, nil
end

function SiegeUnits:findValidBridgeTileForWall(wallEid, fromGx, fromGy)
    local world = self.world
    local wpos = world.pools.Position:get(wallEid)
    if wpos == nil then
        return -1, -1, 0
    end
    local wx, wy = wpos.gx, wpos.gy
    local bestX, bestY, bestH, bestD2 = -1, -1, 0, 1e18
    local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    for i = 1, 4 do
        local cx, cy = wx + dirs[i][1], wy + dirs[i][2]
        local ok, bh = SiegeUnits.canPlaceBridgeAt(world, self.navSurface, self.terrainView, self.spatial, cx, cy, wallEid)
        if ok then
            local dx, dy = cx - fromGx, cy - fromGy
            local d2 = dx * dx + dy * dy
            if d2 < bestD2 then
                bestD2 = d2
                bestX, bestY, bestH = cx, cy, bh
            end
        end
    end
    return bestX, bestY, bestH
end

---Spawns a SiegeLadder entity at (gx, gy) leaning against wallEid.
function SiegeUnits:spawnSiegeLadder(gx, gy, wallEid, faction)
    local ok, bridgeH, err = SiegeUnits.canPlaceBridgeAt(self.world, self.navSurface, self.terrainView, self.spatial, gx, gy, wallEid)
    if not ok then
        return 0, err
    end
    local world = self.world
    local wpos = world.pools.Position:get(wallEid)
    local def = Prefabs.getById(LADDER_PREFAB_ID)
    local eid = world:create()

    local pos = world:add("Position", eid)
    pos.gx, pos.gy = gx, gy
    pos.fx, pos.fy = gx * FX_ONE + FX_HALF, gy * FX_ONE + FX_HALF
    pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, gx, gy)
    pos.layer = 0
    pos.dir = Kinematics.computeIsoDir(wpos.gx - gx, wpos.gy - gy)

    local fp = world:add("Footprint", eid)
    fp.w, fp.h = 1, 1
    fp.kind = def.categoryId
    fp.material = def.materialId

    local st = world:add("Structure", eid)
    st.prefab_id = LADDER_PREFAB_ID
    st.faction = faction
    st.parent_eid = wallEid

    local hp = world:add("Health", eid)
    hp.hp = def.hp or 80
    hp.max_hp = hp.hp
    hp.armor = def.armor or 0
    hp.faction = faction

    local att = world:add("WallAttachment", eid)
    att.host_eid = wallEid
    att.kind = LADDER_PREFAB_ID
    att.charges = bridgeH -- encode stone (24) / wood (18) climb height directly in FFI
    att.timer_ticks = 0
    att.push_ticks = 0
    att.active = 1
    att.flags = 0
    att.host_gx = wpos.gx
    att.host_gy = wpos.gy

    local vis = world:add("Visual", eid)
    vis.quad_id = (self.quads and self.quads:getLegacyQuadId("anim_boiled_oil_ladder (1)")) or 0
    vis.flags = 0

    if self.spatial and self.spatial.linkEntity then
        self.spatial:linkEntity(eid)
    end
    markTileDirtyAndSync(self, gx, gy)
    self.laddersPlaced = self.laddersPlaced + 1
    return eid, nil
end

---Orders a Ladderman carrying a ladder to place a SiegeLadder against wallEid.
function SiegeUnits:orderPlaceLadder(laddermanEid, wallEid)
    local world = self.world
    if not world:alive(laddermanEid) then
        return false, "Invalid ladderman"
    end
    local u = world.pools.Unit:get(laddermanEid)
    local j = world.pools.Job:get(laddermanEid)
    if u == nil or u.unit_type_id ~= LADDERMAN_TYPE_ID then
        return false, "Not a ladderman"
    end
    if j == nil or band(j.flags, JOB_FLAG_HAS_LADDER) == 0 then
        return false, "Ladderman has no ladder left"
    end
    local pos = world.pools.Position:get(laddermanEid)
    local tx, ty = self:findValidBridgeTileForWall(wallEid, pos.gx, pos.gy)
    if tx < 0 then
        return false, "No valid wall-adjacent ground tile"
    end
    self:cancelOrder(laddermanEid)
    if not assignPathToTile(self, laddermanEid, tx, ty, 0) then
        return false, "No path to wall tile"
    end
    j.stage = SiegeUnits.STAGE.PLACE_LADDER
    j.target_eid = wallEid
    j.workplace_eid = packTile(tx, ty)
    j.timer_ticks = 0
    return true, nil
end

---Docks a grounded non-bashing SiegeTower flush against wallEid (immune to push-off).
function SiegeUnits:dockTowerToWall(towerEid, wallEid)
    local world = self.world
    if not world:alive(towerEid) or not world:alive(wallEid) then
        return false, "Invalid siege tower or wall"
    end
    local pos = world.pools.Position:get(towerEid)
    local u = world.pools.Unit:get(towerEid)
    if pos == nil or u == nil or u.unit_type_id ~= SIEGE_TOWER_TYPE_ID then
        return false, "Not a siege tower"
    end
    local ok, bridgeH, err = SiegeUnits.canPlaceBridgeAt(world, self.navSurface, self.terrainView, self.spatial, pos.gx, pos.gy, wallEid)
    if not ok then
        return false, err
    end
    local fort = world.pools.Fortification:get(towerEid) or world:add("Fortification", towerEid)
    fort.prefab_id = 0
    fort.walk_height = bridgeH
    fort.entry_height = bridgeH
    fort.overpass_height = 0
    fort.owner_faction = u.faction
    fort.flags = bor(FORT_FLAG_CLIMB_BRIDGE, FORT_FLAG_NON_BLOCKING)
    fort.linked_eid = wallEid

    local c = world.pools.Combat:get(towerEid)
    if c ~= nil then
        c.flags = bor(c.flags, COMBAT_FLAG_DOCKED)
        c.target_eid = 0
    end
    local j = world.pools.Job:get(towerEid) or world:add("Job", towerEid)
    j.stage = SiegeUnits.STAGE.DOCKED
    j.target_eid = wallEid
    j.workplace_eid = packTile(pos.gx, pos.gy)

    clearPath(self, towerEid)
    local wpos = world.pools.Position:get(wallEid)
    pos.dir = Kinematics.computeIsoDir(wpos.gx - pos.gx, wpos.gy - pos.gy)
    -- Zero hull levitation: SiegeTower has canClimb = false -> elev_px stays grounded!
    pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, pos.gx, pos.gy)
    markTileDirtyAndSync(self, pos.gx, pos.gy)
    self.towersDocked = self.towersDocked + 1
    return true, nil
end

function SiegeUnits:undockTower(towerEid)
    local world = self.world
    if not world:alive(towerEid) then
        return false
    end
    local fort = world.pools.Fortification:get(towerEid)
    if fort ~= nil and band(fort.flags, FORT_FLAG_CLIMB_BRIDGE) ~= 0 then
        fort.flags = band(fort.flags, bnot(FORT_FLAG_CLIMB_BRIDGE))
        fort.walk_height = 0
        fort.linked_eid = 0
    end
    local c = world.pools.Combat:get(towerEid)
    if c ~= nil then
        c.flags = band(c.flags, bnot(COMBAT_FLAG_DOCKED))
    end
    local j = world.pools.Job:get(towerEid)
    if j ~= nil then
        j.stage = SiegeUnits.STAGE.NONE
        j.target_eid = 0
        j.workplace_eid = 0
    end
    local pos = world.pools.Position:get(towerEid)
    if pos ~= nil then
        markTileDirtyAndSync(self, pos.gx, pos.gy)
    end
    return true
end

function SiegeUnits:orderDockWall(towerEid, wallEid)
    local world = self.world
    if not world:alive(towerEid) or not world:alive(wallEid) then
        return false, "Invalid tower or wall"
    end
    local u = world.pools.Unit:get(towerEid)
    if u == nil or u.unit_type_id ~= SIEGE_TOWER_TYPE_ID then
        return false, "Not a siege tower"
    end
    local pos = world.pools.Position:get(towerEid)
    local tx, ty = self:findValidBridgeTileForWall(wallEid, pos.gx, pos.gy)
    if tx < 0 then
        return false, "No valid wall-adjacent ground tile"
    end
    self:cancelOrder(towerEid)
    if not assignPathToTile(self, towerEid, tx, ty, 0) then
        return false, "No path to wall tile"
    end
    local j = world.pools.Job:get(towerEid) or world:add("Job", towerEid)
    j.stage = SiegeUnits.STAGE.DOCKING
    j.target_eid = wallEid
    j.workplace_eid = packTile(tx, ty)
    return true, nil
end

---Strict Stronghold undermining check (walls & small/perimeter towers only; never heavy towers or gates).
function SiegeUnits:canUndermine(targetEid)
    local world = self.world
    if not world:alive(targetEid) then
        return false, "invalid_target"
    end
    local st = world.pools.Structure:get(targetEid)
    if st == nil then
        return false, "unsappable_fortification"
    end
    local def = Prefabs.getById(st.prefab_id)
    if def == nil or not SiegeUnits.SAPPABLE_PREFABS[def.slug] then
        return false, "unsappable_fortification"
    end
    return true, nil
end

---Checks cardinal approach tiles and Bresenham lines for unfilled Moats blocking sapping.
function SiegeUnits:findApproachTileForSap(diggerEid, targetEid)
    local world = self.world
    local dpos = world.pools.Position:get(diggerEid)
    if dpos == nil or not world:alive(targetEid) then
        return -1, -1, "invalid_target"
    end
    local tx, ty, tw, th = Fortifications.getRect(world, targetEid)
    local sawMoat = false
    local bestX, bestY, bestD2 = -1, -1, 1e18

    local candidates = {}
    for x = tx, tx + tw - 1 do
        candidates[#candidates + 1] = { x, ty - 1 }
        candidates[#candidates + 1] = { x, ty + th }
    end
    for y = ty, ty + th - 1 do
        candidates[#candidates + 1] = { tx - 1, y }
        candidates[#candidates + 1] = { tx + tw, y }
    end

    for i = 1, #candidates do
        local cx, cy = candidates[i][1], candidates[i][2]
        if cx >= 0 and cy >= 0 and cx < world.worldW and cy < world.worldH then
            local hasMoat = hasMoatEntityAt(world, self.spatial, cx, cy) ~= 0
            if not hasMoat and self.navSurface ~= nil then
                local cell = self.navSurface:getCell(cx, cy)
                hasMoat = (cell ~= nil and band(cell.access_flags, ACCESS_MOAT) ~= 0)
            end
            if hasMoat then
                sawMoat = true
            else
                -- Check Bresenham approach line for a blocking moat trench
                local lineBlockedByMoat = false
                local pts = Construction.previewLine(dpos.gx, dpos.gy, cx, cy)
                for p = 1, #pts do
                    local pt = pts[p]
                    if hasMoatEntityAt(world, self.spatial, pt.gx, pt.gy) ~= 0 then
                        lineBlockedByMoat = true
                        sawMoat = true
                        break
                    end
                    if self.navSurface ~= nil then
                        local c = self.navSurface:getCell(pt.gx, pt.gy)
                        if c ~= nil and band(c.access_flags, ACCESS_MOAT) ~= 0 then
                            lineBlockedByMoat = true
                            sawMoat = true
                            break
                        end
                    end
                end
                if not lineBlockedByMoat then
                    local okWalk = (self.navSurface == nil) or self.navSurface:isWalkable(cx, cy, 0, factionAccessMask(self.world.pools.Unit:get(diggerEid).faction))
                    if okWalk then
                        local dx, dy = cx - dpos.gx, cy - dpos.gy
                        local d2 = dx * dx + dy * dy
                        if d2 < bestD2 then
                            bestD2 = d2
                            bestX, bestY = cx, cy
                        end
                    end
                end
            end
        end
    end

    if bestX >= 0 then
        return bestX, bestY, nil
    end
    return -1, -1, sawMoat and "blocked_by_moat" or "no_approach_tile"
end

---Atomic moat digger mutator (creates a Moat ECS entity and marks tile dirty).
function SiegeUnits:digMoat(gx, gy, faction)
    local world = self.world
    local tx, ty = floor(gx), floor(gy)
    if tx < 0 or ty < 0 or tx >= world.worldW or ty >= world.worldH then
        return 0, "Out of bounds"
    end
    if self.terrainView ~= nil then
        local fpBits = self.terrainView.footprint[ty * world.worldW + tx]
        if band(fpBits, BIT_WATER) ~= 0 or band(fpBits, BIT_CLIFF_WALL) ~= 0 then
            return 0, "Cannot dig moat here"
        end
    end
    if hasMoatEntityAt(world, self.spatial, tx, ty) ~= 0 then
        return 0, "Moat already exists"
    end
    local blkEid = findBlockingStructureAt(world, self.spatial, tx, ty)
    if blkEid ~= 0 then
        return 0, "Blocked by structure"
    end

    local def = Prefabs.getById(MOAT_PREFAB_ID)
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx, pos.gy = tx, ty
    pos.fx, pos.fy = tx * FX_ONE + FX_HALF, ty * FX_ONE + FX_HALF
    pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, tx, ty)
    pos.layer = 0

    local fp = world:add("Footprint", eid)
    fp.w, fp.h = 1, 1
    fp.kind = def.categoryId
    fp.material = def.materialId

    local st = world:add("Structure", eid)
    st.prefab_id = MOAT_PREFAB_ID
    st.faction = faction or 1

    local fort = world:add("Fortification", eid)
    fort.prefab_id = MOAT_PREFAB_ID
    fort.owner_faction = faction or 1

    local vis = world:add("Visual", eid)
    vis.quad_id = (self.quads and self.quads:getLegacyQuadId("drawbridge_moats (1)")) or 0
    vis.flags = VisualFlags.DECAL

    if self.spatial and self.spatial.linkEntity then
        self.spatial:linkEntity(eid)
    end
    markTileDirtyAndSync(self, tx, ty)
    self.moatsDug = self.moatsDug + 1
    return eid, nil
end

---Atomic moat fill mutator (destroys surviving Moat entity at (gx, gy), never destroys a Drawbridge).
function SiegeUnits:fillMoat(gx, gy)
    local world = self.world
    local tx, ty = floor(gx), floor(gy)
    if tx < 0 or ty < 0 or tx >= world.worldW or ty >= world.worldH then
        return false
    end
    local moatEid = hasMoatEntityAt(world, self.spatial, tx, ty)
    if moatEid == 0 then
        return false
    end
    if self.spatial and self.spatial.unlinkEntity then
        self.spatial:unlinkEntity(moatEid)
    end
    world:destroy(moatEid)
    markTileDirtyAndSync(self, tx, ty)
    self.moatsFilled = self.moatsFilled + 1
    return true
end

local function advanceDiggerLineStep(self, diggerEid, j)
    local x0, y0 = unpackTile(j.workplace_eid)
    local x1, y1 = unpackTile(j.target_eid)
    local pts = Construction.previewLine(x0, y0, x1, y1)
    local stride = max(1, j.carry_variant_id)
    local idx = j.carry_qty + 1 -- 1-based into pts
    while idx <= #pts do
        local pt = pts[idx]
        local isDig = (j.stage == SiegeUnits.STAGE.DIG_MOAT)
        local hasMoat = hasMoatEntityAt(self.world, self.spatial, pt.gx, pt.gy) ~= 0
        if (isDig and not hasMoat) or (not isDig and hasMoat) then
            j.carry_qty = idx - 1
            j.timer_ticks = 0
            -- Path adjacent to (pt.gx, pt.gy)
            local ap = self.world.pools.Position:get(diggerEid)
            local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
            local bestX, bestY, bestD2 = pt.gx, pt.gy, 1e18
            local foundAdj = false
            for d = 1, 4 do
                local nx, ny = pt.gx + dirs[d][1], pt.gy + dirs[d][2]
                if self.navSurface == nil or self.navSurface:isWalkable(nx, ny, 0, factionAccessMask(self.world.pools.Unit:get(diggerEid).faction)) then
                    local dx, dy = nx - ap.gx, ny - ap.gy
                    local d2 = dx * dx + dy * dy
                    if d2 < bestD2 then
                        bestD2 = d2
                        bestX, bestY = nx, ny
                        foundAdj = true
                    end
                end
            end
            local pathOk
            if foundAdj then
                pathOk = assignPathToTile(self, diggerEid, bestX, bestY, 0)
            else
                pathOk = assignPathToTile(self, diggerEid, pt.gx, pt.gy, 0)
            end
            if pathOk then
                return true
            end
        end
        idx = idx + stride
    end
    j.stage = SiegeUnits.STAGE.NONE
    j.target_eid = 0
    j.workplace_eid = 0
    j.carry_qty = 0
    j.carry_variant_id = 0
    j.timer_ticks = 0
    return false
end

---Distributes a Bresenham dig or fill moat line across selected Diggers (stored 100% in SK_Job).
function SiegeUnits:orderMoatLine(diggerEids, x0, y0, x1, y1, isDig)
    if not diggerEids or #diggerEids == 0 then
        return 0
    end
    local valid = {}
    for i = 1, #diggerEids do
        local eid = diggerEids[i]
        local u = self.world.pools.Unit:get(eid)
        if self.world:alive(eid) and u ~= nil and u.unit_type_id == DIGGER_TYPE_ID then
            valid[#valid + 1] = eid
        end
    end
    if #valid == 0 then
        return 0
    end
    local count = #valid
    local assigned = 0
    for i = 1, count do
        local eid = valid[i]
        self:cancelOrder(eid)
        local j = self.world.pools.Job:get(eid) or self.world:add("Job", eid)
        j.stage = isDig and SiegeUnits.STAGE.DIG_MOAT or SiegeUnits.STAGE.FILL_MOAT
        j.workplace_eid = packTile(floor(x0), floor(y0))
        j.target_eid = packTile(floor(x1), floor(y1))
        j.carry_qty = i - 1       -- 0-based start offset along Bresenham line
        j.carry_variant_id = count -- stride across diggers
        j.timer_ticks = 0
        if advanceDiggerLineStep(self, eid, j) then
            assigned = assigned + 1
        end
    end
    return assigned
end

function SiegeUnits:orderUndermine(diggerEid, targetEid)
    local world = self.world
    if not world:alive(diggerEid) then
        return false, "invalid_digger"
    end
    local u = world.pools.Unit:get(diggerEid)
    if u == nil or u.unit_type_id ~= DIGGER_TYPE_ID then
        return false, "not_a_digger"
    end
    local ok, err = self:canUndermine(targetEid)
    if not ok then
        return false, err
    end
    local sx, sy, sapErr = self:findApproachTileForSap(diggerEid, targetEid)
    if sx < 0 then
        return false, sapErr
    end
    self:cancelOrder(diggerEid)
    if not assignPathToTile(self, diggerEid, sx, sy, 0) then
        return false, "no_path_to_wall"
    end
    local j = world.pools.Job:get(diggerEid) or world:add("Job", diggerEid)
    j.stage = SiegeUnits.STAGE.UNDERMINE
    j.target_eid = targetEid
    j.workplace_eid = packTile(sx, sy)
    j.timer_ticks = 0
    return true, nil
end

local function stepStables(self)
    local world = self.world
    local stPool = world.pools.Structure
    local wsPool = world.pools.Workshop
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].prefab_id == STABLE_PREFAB_ID then
            local ws = wsPool:get(eid)
            if ws == nil then
                ws = world:add("Workshop", eid)
                ws.prefab_id = STABLE_PREFAB_ID
                ws.duration_ticks = SiegeUnits.HORSE_BREED_TICKS
                ws.timer_ticks = 0
                ws.staged_qty = 0
                ws.worker_cap = 0
            end
            if ws.sleeping == 0 and stPool.data[i].sleeping == 0 and ws.staged_qty < SiegeUnits.STABLE_MAX_HORSES then
                ws.timer_ticks = ws.timer_ticks + 1
                local dur = (ws.duration_ticks > 0) and ws.duration_ticks or SiegeUnits.HORSE_BREED_TICKS
                if ws.timer_ticks >= dur then
                    ws.timer_ticks = 0
                    ws.staged_qty = ws.staged_qty + 1
                end
            end
        end
    end
end

local function stepSpecialists(self)
    local world = self.world
    local jPool = world.pools.Job
    local posPool = world.pools.Position
    local attPool = world.pools.WallAttachment
    local eids = {}
    for i = 0, jPool.count - 1 do
        local j = jPool.data[i]
        if j.stage >= SiegeUnits.STAGE.GO_OIL and j.stage <= SiegeUnits.STAGE.UNDERMINE then
            eids[#eids + 1] = jPool.denseToEid[i]
        end
    end

    for k = 1, #eids do
        local eid = eids[k]
        if world:alive(eid) then
            local j = jPool:get(eid)
            local pos = posPool:get(eid)
            local u = world.pools.Unit:get(eid)
            if j ~= nil and pos ~= nil and u ~= nil then
                local stg = j.stage
                if stg == SiegeUnits.STAGE.GO_OIL then
                    local potEid = j.target_eid
                    if potEid == 0 or not world:alive(potEid) then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    else
                        local pp = posPool:get(potEid)
                        if pp ~= nil and abs(pos.gx - pp.gx) <= 1 and abs(pos.gy - pp.gy) <= 1 then
                            j.stage = SiegeUnits.STAGE.OPERATE_OIL
                            local att = attPool:get(potEid)
                            if att ~= nil then
                                att.flags = bor(att.flags, ATTACH_FLAG_CREWED)
                            end
                            clearPath(self, eid)
                        end
                    end
                elseif stg == SiegeUnits.STAGE.OPERATE_OIL then
                    local potEid = j.target_eid
                    if potEid == 0 or not world:alive(potEid) then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    else
                        local att = attPool:get(potEid)
                        if att ~= nil and band(att.flags, ATTACH_FLAG_CREWED) == 0 then
                            att.flags = bor(att.flags, ATTACH_FLAG_CREWED)
                        end
                    end
                elseif stg == SiegeUnits.STAGE.PLACE_LADDER then
                    local wallEid = j.target_eid
                    local px, py = unpackTile(j.workplace_eid)
                    if wallEid == 0 or not world:alive(wallEid) or band(j.flags, JOB_FLAG_HAS_LADDER) == 0 then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    elseif pos.gx == px and pos.gy == py then
                        j.timer_ticks = j.timer_ticks + 1
                        if j.timer_ticks >= SiegeUnits.LADDER_PLACE_TICKS then
                            local lid = self:spawnSiegeLadder(px, py, wallEid, u.faction)
                            if lid ~= 0 then
                                j.flags = band(j.flags, bnot(JOB_FLAG_HAS_LADDER))
                            end
                            j.stage = SiegeUnits.STAGE.NONE
                            j.target_eid = 0
                            j.workplace_eid = 0
                            j.timer_ticks = 0
                        end
                    end
                elseif stg == SiegeUnits.STAGE.DOCKING then
                    local wallEid = j.target_eid
                    local dx, dy = unpackTile(j.workplace_eid)
                    if wallEid == 0 or not world:alive(wallEid) then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    elseif pos.gx == dx and pos.gy == dy then
                        local docked = self:dockTowerToWall(eid, wallEid)
                        if not docked then
                            j.stage = SiegeUnits.STAGE.NONE
                            j.target_eid = 0
                        end
                    end
                elseif stg == SiegeUnits.STAGE.DIG_MOAT or stg == SiegeUnits.STAGE.FILL_MOAT then
                    local x0, y0 = unpackTile(j.workplace_eid)
                    local x1, y1 = unpackTile(j.target_eid)
                    local pts = Construction.previewLine(x0, y0, x1, y1)
                    local pt = pts[j.carry_qty + 1]
                    if pt == nil then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    else
                        local dist = sqrt((pos.fx / FX_ONE - (pt.gx + 0.5)) ^ 2 + (pos.fy / FX_ONE - (pt.gy + 0.5)) ^ 2)
                        if dist <= 1.85 then
                            j.timer_ticks = j.timer_ticks + 1
                            if j.timer_ticks >= SiegeUnits.MOAT_WORK_TICKS then
                                if stg == SiegeUnits.STAGE.DIG_MOAT then
                                    self:digMoat(pt.gx, pt.gy, u.faction)
                                else
                                    self:fillMoat(pt.gx, pt.gy)
                                end
                                j.carry_qty = j.carry_qty + max(1, j.carry_variant_id)
                                j.timer_ticks = 0
                                advanceDiggerLineStep(self, eid, j)
                            end
                        end
                    end
                elseif stg == SiegeUnits.STAGE.UNDERMINE then
                    local targetEid = j.target_eid
                    local sx, sy = unpackTile(j.workplace_eid)
                    if targetEid == 0 or not world:alive(targetEid) then
                        j.stage = SiegeUnits.STAGE.NONE
                        j.target_eid = 0
                    elseif abs(pos.gx - sx) <= 1 and abs(pos.gy - sy) <= 1 then
                        j.timer_ticks = j.timer_ticks + 1
                        if j.timer_ticks >= SiegeUnits.SAP_TICKS then
                            j.stage = SiegeUnits.STAGE.NONE
                            j.target_eid = 0
                            j.workplace_eid = 0
                            j.timer_ticks = 0
                            self.wallsSapped = self.wallsSapped + 1
                            if self.combat then
                                self.combat:applyDamage(targetEid, SiegeUnits.SAP_DAMAGE, eid, { bypassArmor = true })
                            elseif self.fortifications then
                                self.fortifications:onStructureDestroyed(targetEid)
                            end
                        end
                    end
                end
            end
        end
    end
end

function SiegeUnits:step(_dt, _tick)
    stepStables(self)
    stepSpecialists(self)
end

return SiegeUnits
