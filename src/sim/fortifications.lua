-- FortificationSystem: pure 100% FFI castle-siege fortification controller.
-- Manages Smart "auto" Gatehouses (3.5-tile slam, safe passage nudging, 4.0s roof capture/reclaim),
-- linked Drawbridges over surviving Moat entities, KillingPits, PitchDitch ignition/spread,
-- BoilingOilPot pouring onto ground & climbers, SiegeLadder defender push-off, and
-- fortification-collapse fall damage & attachment cascade. Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Prefabs = require("src.data.prefabs")
local Config = require("src.terrain.TerrainConfig")
local NavSurface = require("src.sim.nav_surface")
local Kinematics = require("src.sim.kinematics")
local PathPoolMod = require("src.sim.path_pool")

local band, bor, bnot, rshift = bit.band, bit.bor, bit.bnot, bit.rshift
local floor, max, min = math.floor, math.max, math.min

local FX_ONE = FfiDefs.FX_ONE
local FX_HALF = 512
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX
local NULL_HANDLE = PathPoolMod.NULL_HANDLE

local FORT_FLAG_CLIMB_BRIDGE = FfiDefs.FORT_FLAG_CLIMB_BRIDGE
local FORT_FLAG_CAPTURED = FfiDefs.FORT_FLAG_CAPTURED
local FORT_FLAG_CONTESTED = FfiDefs.FORT_FLAG_CONTESTED
local FORT_FLAG_IGNITED = FfiDefs.FORT_FLAG_IGNITED
local FORT_FLAG_SPRUNG = FfiDefs.FORT_FLAG_SPRUNG
local FORT_FLAG_BURNED = FfiDefs.FORT_FLAG_BURNED

local ATTACH_FLAG_PUSHING = FfiDefs.ATTACH_FLAG_PUSHING
local ATTACH_FLAG_CREWED = FfiDefs.ATTACH_FLAG_CREWED
local COMBAT_FLAG_DOCKED = FfiDefs.COMBAT_FLAG_DOCKED

local GATE_MODE_AUTO = NavSurface.GATE_MODE_AUTO
local GATE_MODE_LOCKED_OPEN = NavSurface.GATE_MODE_LOCKED_OPEN
local GATE_MODE_LOCKED_CLOSED = NavSurface.GATE_MODE_LOCKED_CLOSED

local SIM_HZ = 30

local Fortifications = {}
Fortifications.__index = Fortifications

Fortifications.AUTO_SLAM_RADIUS = 3.5
Fortifications.AUTO_CLEAR_RADIUS = 4.5
Fortifications.AUTO_OPEN_DELAY_TICKS = SIM_HZ * 2        -- 2.0s
Fortifications.CAPTURE_DURATION_TICKS = SIM_HZ * 4       -- 4.0s
Fortifications.LADDER_PUSH_HALF_STEPS = SIM_HZ * 3       -- 45 ticks * 2 = 1.5s base
Fortifications.LADDER_KNOCKDOWN_DMG = 20
Fortifications.OIL_DEFAULT_CHARGES = 10
Fortifications.OIL_DEFAULT_COOLDOWN_TICKS = SIM_HZ * 6   -- 6.0s
Fortifications.OIL_DEFAULT_DAMAGE = 55
Fortifications.OIL_DEFAULT_POUR_RANGE = 3.5
Fortifications.OIL_DEFAULT_AOE = 2.0
Fortifications.PITCH_BURN_TICKS = SIM_HZ * 8             -- 8.0s
Fortifications.PITCH_TICK_INTERVAL = 15                  -- 0.5s
Fortifications.PITCH_DAMAGE_PER_TICK = 12
Fortifications.PITCH_SPREAD_INTERVAL = 30                -- 1.0s
Fortifications.KILLING_PITS_DAMAGE = 70
Fortifications.KILLING_PITS_RADIUS = 0.75
Fortifications.DRAWBRIDGE_LINK_DIST = 2

local OIL_PREFAB_ID = Prefabs.REGISTRY:requireId("BoilingOilPot")
local LADDER_PREFAB_ID = Prefabs.REGISTRY:requireId("SiegeLadder")
local PITCH_PREFAB_ID = Prefabs.REGISTRY:requireId("PitchDitch")
local PITS_PREFAB_ID = Prefabs.REGISTRY:requireId("KillingPits")

local MODE_NAMES = {
    [GATE_MODE_AUTO] = "auto",
    [GATE_MODE_LOCKED_OPEN] = "locked_open",
    [GATE_MODE_LOCKED_CLOSED] = "locked_closed",
}

function Fortifications.isHostile(facA, facB)
    return facA ~= 0 and facB ~= 0 and facA ~= facB
end

function Fortifications.canUnitClimb(world, eid)
    local mot = world.pools.Motion:get(eid)
    return mot ~= nil and band(mot.flags, Kinematics.FLAG_CAN_CLIMB) ~= 0
end

function Fortifications.getBaseElevPx(terrainView, gx, gy)
    if terrainView == nil then
        return 0
    end
    local px = floor(terrainView:getElevation(gx, gy) * CLIFF_HEIGHT_PX + 0.5)
    return px > 0 and px or 0
end

---Returns effective unit elevation height (0 for non-climbing units/siege engines/cavalry).
function Fortifications.getUnitHeight(world, navSurface, eid)
    if not Fortifications.canUnitClimb(world, eid) then
        return 0
    end
    local pos = world.pools.Position:get(eid)
    if pos == nil then
        return 0
    end
    if pos.elev_px > 0 then
        return tonumber(pos.elev_px)
    end
    if navSurface ~= nil then
        return navSurface:getHeight(pos.gx, pos.gy, pos.layer)
    end
    return 0
end

---Returns { w, h } footprint of an entity from SK_Footprint or prefab default.
function Fortifications.getRect(world, eid)
    local pos = world.pools.Position:get(eid)
    if pos == nil then
        return 0, 0, 1, 1
    end
    local fp = world.pools.Footprint:get(eid)
    if fp ~= nil then
        return pos.gx, pos.gy, fp.w, fp.h
    end
    local st = world.pools.Structure:get(eid)
    if st ~= nil then
        local def = Prefabs.getById(st.prefab_id)
        if def ~= nil then
            return pos.gx, pos.gy, def.w or 1, def.h or 1
        end
    end
    return pos.gx, pos.gy, 1, 1
end

---Resolves courtyard-facing inner_dir toward the owning faction's Keep.
function Fortifications.resolveGateInnerDir(world, def, gx, gy, faction)
    local isEast = (def.gateDir ~= "south")
    local w, h = def.w or 1, def.h or 1
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local fpPool = world.pools.Footprint

    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].faction == faction then
            local d = Prefabs.getById(stPool.data[i].prefab_id)
            if d and d.keepTier and d.keepTier > 0 then
                local kp = posPool:get(eid)
                if kp ~= nil then
                    local kfp = fpPool:get(eid)
                    local kw = kfp ~= nil and kfp.w or (d.w or 1)
                    local kh = kfp ~= nil and kfp.h or (d.h or 1)
                    local kcx = kp.gx + kw * 0.5
                    local kcy = kp.gy + kh * 0.5
                    if isEast then
                        return (kcx <= gx + w * 0.5) and FfiDefs.INNER_DIR_EAST_MIN or FfiDefs.INNER_DIR_EAST_MAX
                    end
                    return (kcy <= gy + h * 0.5) and FfiDefs.INNER_DIR_SOUTH_MIN or FfiDefs.INNER_DIR_SOUTH_MAX
                end
            end
        end
    end
    return isEast and FfiDefs.INNER_DIR_EAST_MIN or FfiDefs.INNER_DIR_SOUTH_MIN
end

---Returns interior arch passage tile coordinates ({ gx, gy }[]) for a gatehouse.
function Fortifications.getGateInteriorArchTiles(def, fort, gx, gy, w, h)
    local out = {}
    for ly = 0, h - 1 do
        for lx = 0, w - 1 do
            if NavSurface.gateTileRole(def, fort, lx, ly, w, h) == "interior_arch" then
                out[#out + 1] = { gx = gx + lx, gy = gy + ly }
            end
        end
    end
    return out
end

local function parseMode(mode)
    if type(mode) == "number" then
        if mode == GATE_MODE_LOCKED_OPEN or mode == GATE_MODE_LOCKED_CLOSED then
            return mode
        end
        return GATE_MODE_AUTO
    elseif type(mode) == "string" then
        if mode == "locked_open" or mode == "open" then
            return GATE_MODE_LOCKED_OPEN
        elseif mode == "locked_closed" or mode == "closed" then
            return GATE_MODE_LOCKED_CLOSED
        end
    end
    return GATE_MODE_AUTO
end

local function rectChebyshevDist(ax, ay, aw, ah, bx, by, bw, bh)
    local dx = 0
    if ax + aw - 1 < bx then
        dx = bx - (ax + aw - 1)
    elseif bx + bw - 1 < ax then
        dx = ax - (bx + bw - 1)
    end
    local dy = 0
    if ay + ah - 1 < by then
        dy = by - (ay + ah - 1)
    elseif by + bh - 1 < ay then
        dy = ay - (by + bh - 1)
    end
    return dx > dy and dx or dy
end

local function markRectDirtyAndSync(self, gx, gy, w, h)
    self.world:markRectDirty(gx, gy, w, h)
    if self.spatial and self.spatial.sync then
        self.spatial:sync()
    end
    if self.navSurface and self.navSurface.sync then
        self.navSurface:sync(self.spatial)
    end
end

local function clearUnitPath(self, eid)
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

local function releaseCrewEngineers(self, potEid)
    local jobPool = self.world.pools.Job
    for i = 0, jobPool.count - 1 do
        local ue = jobPool.denseToEid[i]
        if self.world:alive(ue) and jobPool.data[i].target_eid == potEid then
            jobPool.data[i].target_eid = 0
            jobPool.data[i].stage = 0
            clearUnitPath(self, ue)
        end
    end
end

local function applyRawDamage(self, targetEid, dmg, attackerEid, opts)
    if dmg <= 0 or not self.world:alive(targetEid) then
        return false
    end
    if self.onDamage then
        return self.onDamage(targetEid, dmg, attackerEid or 0, opts)
    end
    local hp = self.world.pools.Health:get(targetEid)
    if hp == nil then
        return false
    end
    local bypass = opts and opts.bypassArmor == true
    local dealt = bypass and dmg or max(1, dmg - hp.armor)
    hp.hp = hp.hp - dealt
    if hp.hp <= 0 then
        hp.hp = 0
        local st = self.world.pools.Structure:get(targetEid)
        if st ~= nil then
            self:onStructureDestroyed(targetEid)
        else
            clearUnitPath(self, targetEid)
            if self.spatial and self.spatial.unlinkEntity then
                self.spatial:unlinkEntity(targetEid)
            end
            local pos = self.world.pools.Position:get(targetEid)
            if pos ~= nil then
                self.world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
            end
            self.world:destroy(targetEid)
        end
        return true
    end
    return false
end

---@param world table FFI ECS World
---@param opts? table { spatial, navSurface, terrainView, pathPool, onEvent, onDamage, onIgnite, requireCrew }
---@return table
function Fortifications.new(world, opts)
    if not world then
        error("Fortifications.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    return setmetatable({
        world = world,
        spatial = options.spatial,
        navSurface = options.navSurface,
        terrainView = options.terrainView,
        pathPool = options.pathPool,
        onEvent = options.onEvent,
        onDamage = options.onDamage,
        onHostileFortDestroyed = options.onHostileFortDestroyed,
        audio = options.audio,
        recentOilPours = {},
        requireCrew = options.requireCrew ~= false,
        oilPourCount = 0,
        lastOilPourTick = 0,
        trapTriggerCount = 0,
        collapseCount = 0,
        events = {},
    }, Fortifications)
end

function Fortifications:setDamageHandler(fn)
    self.onDamage = fn
end

function Fortifications:setBreachHandler(fn)
    self.onHostileFortDestroyed = fn
end

function Fortifications:_emit(kind, eid, a, b)
    if #self.events >= 256 then
        table.remove(self.events, 1)
    end
    self.events[#self.events + 1] = { kind = kind, eid = eid, a = a, b = b }
    if self.onEvent then
        self.onEvent(kind, eid, a, b)
    end
end

---Sets gatehouse or drawbridge mode ("auto", "locked_open", "locked_closed" or integer 0..2).
function Fortifications:setGateMode(eid, mode)
    local world = self.world
    if not world:alive(eid) then
        return false
    end
    local fort = world.pools.Fortification:get(eid)
    local st = world.pools.Structure:get(eid)
    if fort == nil or st == nil then
        return false
    end
    local def = Prefabs.getById(st.prefab_id)
    if not def or (not def.isGate and not def.isDrawbridge) then
        return false
    end
    local m = parseMode(mode)
    local wasOpen = (fort.gate_open ~= 0)
    fort.gate_mode = m
    if band(fort.flags, FORT_FLAG_CAPTURED) ~= 0 then
        fort.gate_open = 1
    elseif m == GATE_MODE_LOCKED_OPEN then
        fort.gate_open = 1
        fort.cooldown_ticks = 0
    elseif m == GATE_MODE_LOCKED_CLOSED then
        fort.gate_open = 0
        fort.cooldown_ticks = 0
    end
    local gx, gy, fw, fh = Fortifications.getRect(world, eid)
    if wasOpen and fort.gate_open == 0 then
        self:nudgeUnitsFromPassage(eid, def, fort, gx, gy, fw, fh)
    end
    markRectDirtyAndSync(self, gx, gy, fw, fh)
    return true
end

function Fortifications:toggleGate(eid)
    local fort = self.world.pools.Fortification:get(eid)
    if fort == nil then
        return false
    end
    if fort.gate_mode == GATE_MODE_LOCKED_CLOSED then
        return self:setGateMode(eid, GATE_MODE_AUTO)
    end
    return self:setGateMode(eid, GATE_MODE_LOCKED_CLOSED)
end

---Returns true when distant AI raiders/rams should treat this gate/drawbridge as a blocking breach target.
function Fortifications:blocksEnemyGroundTraffic(eid)
    local world = self.world
    if not world:alive(eid) then
        return false
    end
    local fort = world.pools.Fortification:get(eid)
    local st = world.pools.Structure:get(eid)
    if fort == nil or st == nil then
        return false
    end
    local def = Prefabs.getById(st.prefab_id)
    if not def or (not def.isGate and not def.isDrawbridge) then
        return false
    end
    if band(fort.flags, FORT_FLAG_CAPTURED) ~= 0 then
        return false
    end
    if fort.gate_mode == GATE_MODE_LOCKED_OPEN then
        return false
    end
    return true
end

---Returns UI-friendly status snapshot for a Gatehouse or Drawbridge entity.
function Fortifications:getGateStatus(eid)
    local world = self.world
    if not world:alive(eid) then
        return nil
    end
    local fort = world.pools.Fortification:get(eid)
    local st = world.pools.Structure:get(eid)
    local hp = world.pools.Health:get(eid)
    local def = st and Prefabs.getById(st.prefab_id) or nil
    if fort == nil or def == nil or (not def.isGate and not def.isDrawbridge) then
        return nil
    end
    local mode = fort.gate_mode
    local isOpen = fort.gate_open ~= 0
    local captured = band(fort.flags, FORT_FLAG_CAPTURED) ~= 0
    local contested = band(fort.flags, FORT_FLAG_CONTESTED) ~= 0
    local label
    if captured then
        label = "Captured!"
    elseif contested then
        label = "Contested!"
    elseif mode == GATE_MODE_LOCKED_OPEN then
        label = "Locked Open"
    elseif mode == GATE_MODE_LOCKED_CLOSED then
        label = "Locked Closed"
    else
        label = isOpen and "Open (Auto)" or "Closed (Auto)"
    end
    return {
        eid = eid,
        slug = def.slug,
        isGate = def.isGate == true,
        isDrawbridge = def.isDrawbridge == true,
        hp = hp and hp.hp or 0,
        maxHp = hp and hp.max_hp or 0,
        mode = mode,
        modeName = MODE_NAMES[mode] or "auto",
        isOpen = isOpen,
        captured = captured,
        contested = contested,
        captureProgress = min(1.0, fort.capture_ticks / Fortifications.CAPTURE_DURATION_TICKS),
        ownerFaction = fort.owner_faction,
        linkedEid = fort.linked_eid,
        statusLabel = label,
    }
end

---Auto-links unlinked Drawbridges to the nearest Gatehouse within Chebyshev distance 2.
function Fortifications:autoLinkDrawbridges()
    local world = self.world
    local fortPool = world.pools.Fortification
    local stPool = world.pools.Structure
    local linked = 0

    for i = 0, fortPool.count - 1 do
        local eid = fortPool.denseToEid[i]
        if world:alive(eid) and fortPool.data[i].linked_eid == 0 then
            local st = stPool:get(eid)
            local def = st and Prefabs.getById(st.prefab_id) or nil
            if def and def.isDrawbridge then
                local bx, by, bw, bh = Fortifications.getRect(world, eid)
                local bestGate = 0
                local bestDist = Fortifications.DRAWBRIDGE_LINK_DIST + 1
                for j = 0, fortPool.count - 1 do
                    local gid = fortPool.denseToEid[j]
                    if gid ~= eid and world:alive(gid) then
                        local gst = stPool:get(gid)
                        local gdef = gst and Prefabs.getById(gst.prefab_id) or nil
                        if gdef and gdef.isGate and gst.faction == st.faction then
                            local gx, gy, gw, gh = Fortifications.getRect(world, gid)
                            local d = rectChebyshevDist(bx, by, bw, bh, gx, gy, gw, gh)
                            if d < bestDist or (d == bestDist and gid < bestGate) then
                                bestDist = d
                                bestGate = gid
                            end
                        end
                    end
                end
                if bestGate ~= 0 then
                    fortPool.data[i].linked_eid = bestGate
                    local gf = fortPool:get(bestGate)
                    if gf ~= nil and gf.linked_eid == 0 then
                        gf.linked_eid = eid
                    end
                    markRectDirtyAndSync(self, bx, by, bw, bh)
                    linked = linked + 1
                end
            end
        end
    end
    return linked
end

---Smoothly nudges ground units (layer == 0) out of closing gatehouse interior arch or raising drawbridge.
function Fortifications:nudgeUnitsFromPassage(_eid, def, fort, gx, gy, fw, fh)
    local world = self.world
    local posPool = world.pools.Position
    local unitPool = world.pools.Unit
    local motPool = world.pools.Motion
    local baseElev = Fortifications.getBaseElevPx(self.terrainView, gx, gy)

    -- Build candidate exit tiles just outside the passage (courtyard-preferred on ties).
    local exits = {}
    if def.isGate then
        local d = fort.inner_dir
        local isEast = (d == FfiDefs.INNER_DIR_EAST_MIN or d == FfiDefs.INNER_DIR_EAST_MAX or (d == 0 and def.gateDir ~= "south"))
        local isMin = (d == 0 or d == FfiDefs.INNER_DIR_EAST_MIN or d == FfiDefs.INNER_DIR_SOUTH_MIN)
        local innerX, innerY, outerX, outerY
        if isEast then
            innerX = isMin and (gx - 1) or (gx + fw)
            outerX = isMin and (gx + fw) or (gx - 1)
            local midY = gy + floor(fh * 0.5)
            innerY, outerY = midY, midY
            exits[#exits + 1] = { gx = innerX, gy = innerY, pref = 0 }
            exits[#exits + 1] = { gx = outerX, gy = outerY, pref = 1 }
            exits[#exits + 1] = { gx = isMin and gx or (gx + fw - 1), gy = midY, pref = 0 }
            exits[#exits + 1] = { gx = isMin and (gx + fw - 1) or gx, gy = midY, pref = 1 }
        else
            innerY = isMin and (gy - 1) or (gy + fh)
            outerY = isMin and (gy + fh) or (gy - 1)
            local midX = gx + floor(fw * 0.5)
            innerX, outerX = midX, midX
            exits[#exits + 1] = { gx = innerX, gy = innerY, pref = 0 }
            exits[#exits + 1] = { gx = outerX, gy = outerY, pref = 1 }
            exits[#exits + 1] = { gx = midX, gy = isMin and gy or (gy + fh - 1), pref = 0 }
            exits[#exits + 1] = { gx = midX, gy = isMin and (gy + fh - 1) or gy, pref = 1 }
        end
    else
        -- Drawbridge perimeter exits
        for ax = gx - 1, gx + fw do
            if ax == gx - 1 or ax == gx + fw then
                for ay = gy, gy + fh - 1 do
                    exits[#exits + 1] = { gx = ax, gy = ay, pref = 0 }
                end
            end
        end
        for ay = gy - 1, gy + fh do
            if ay == gy - 1 or ay == gy + fh then
                for ax = gx, gx + fw - 1 do
                    exits[#exits + 1] = { gx = ax, gy = ay, pref = 0 }
                end
            end
        end
    end

    local nudged = 0
    for i = 0, unitPool.count - 1 do
        local uid = unitPool.denseToEid[i]
        if world:alive(uid) then
            local pos = posPool:get(uid)
            if pos ~= nil and pos.layer == 0 then
                local ux, uy = pos.gx, pos.gy
                if ux >= gx and uy >= gy and ux < gx + fw and uy < gy + fh then
                    local insideClosing
                    if def.isGate then
                        local role = NavSurface.gateTileRole(def, fort, ux - gx, uy - gy, fw, fh)
                        insideClosing = (role == "interior_arch")
                    else
                        insideClosing = (pos.elev_px <= baseElev + 8)
                    end
                    if insideClosing then
                        local bestX, bestY, bestScore = -1, -1, 1e18
                        for e = 1, #exits do
                            local ex = exits[e]
                            if ex.gx >= 0 and ex.gy >= 0 and ex.gx < world.worldW and ex.gy < world.worldH then
                                local ok = true
                                if self.navSurface ~= nil then
                                    local cell = self.navSurface:getCell(ex.gx, ex.gy)
                                    ok = (cell ~= nil and cell.walkable0 ~= 0 and cell.height0 <= baseElev + 16)
                                end
                                if ok then
                                    local dx, dy = ex.gx - ux, ex.gy - uy
                                    local score = dx * dx + dy * dy + ex.pref * 0.25
                                    if score < bestScore then
                                        bestScore = score
                                        bestX, bestY = ex.gx, ex.gy
                                    end
                                end
                            end
                        end
                        if bestX >= 0 then
                            pos.gx = bestX
                            pos.gy = bestY
                            pos.fx = bestX * FX_ONE + FX_HALF
                            pos.fy = bestY * FX_ONE + FX_HALF
                            pos.elev_px = Fortifications.getBaseElevPx(self.terrainView, bestX, bestY)
                            local mot = motPool:get(uid)
                            if mot ~= nil then
                                mot.prev_fx = pos.fx
                                mot.prev_fy = pos.fy
                            end
                            if self.spatial and self.spatial.linkEntity then
                                self.spatial:linkEntity(uid)
                            end
                            world:markChunkDirty(rshift(bestX, CHUNK_SHIFT), rshift(bestY, CHUNK_SHIFT))
                            nudged = nudged + 1
                        end
                    end
                end
            end
        end
    end
    return nudged
end

---Ignites a PitchDitch at (gx, gy) (called by fire arrows, boiling oil, or spreading fire).
function Fortifications:ignitePitchDitch(gx, gy)
    local world = self.world
    local structPool = world.pools.Structure
    local posPool = world.pools.Position
    local fortPool = world.pools.Fortification
    local ignited = false

    for i = 0, structPool.count - 1 do
        local eid = structPool.denseToEid[i]
        if world:alive(eid) and structPool.data[i].prefab_id == PITCH_PREFAB_ID then
            local pos = posPool:get(eid)
            if pos ~= nil and pos.gx == gx and pos.gy == gy then
                local fort = fortPool:get(eid)
                if fort ~= nil and band(fort.flags, bor(FORT_FLAG_IGNITED, FORT_FLAG_BURNED)) == 0 then
                    fort.flags = bor(fort.flags, FORT_FLAG_IGNITED)
                    fort.cooldown_ticks = Fortifications.PITCH_BURN_TICKS
                    fort.charges = 0
                    world:markChunkDirty(rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT))
                    ignited = true
                end
            end
        end
    end
    return ignited
end

---Handles fortification destruction in combat: lethal/heavy fall damage on elevated defenders,
---cascade-destroys mounted BoilingOilPots and adjacent SiegeLadders, undocks docked SiegeTowers,
---and relies strictly on DerivedNavSystem dirty-tile recompute (re-exposing any surviving Moat).
function Fortifications:onStructureDestroyed(eid)
    local world = self.world
    if not world:alive(eid) then
        return 0
    end
    local pos = world.pools.Position:get(eid)
    local st = world.pools.Structure:get(eid)
    local def = st and Prefabs.getById(st.prefab_id) or nil
    if pos == nil or def == nil then
        if self.spatial then self.spatial:unlinkEntity(eid) end
        world:destroy(eid)
        return 0
    end

    local gx, gy, fw, fh = Fortifications.getRect(world, eid)
    local baseElev = Fortifications.getBaseElevPx(self.terrainView, gx, gy)
    local walkH = def.walkHeight or 0
    local fort = world.pools.Fortification:get(eid)
    if fort ~= nil and fort.walk_height > walkH then
        walkH = fort.walk_height
    end
    local fellCount = 0

    -- 1. If a rampart/gate/tower collapses (walkHeight >= 24), inflict collapse fall damage on elevated units.
    if walkH >= 24 then
        local unitPool = world.pools.Unit
        local hpPool = world.pools.Health
        local posPool = world.pools.Position
        local victims = {}
        for i = 0, unitPool.count - 1 do
            local uid = unitPool.denseToEid[i]
            if world:alive(uid) then
                local up = posPool:get(uid)
                if up ~= nil and up.gx >= gx and up.gy >= gy and up.gx < gx + fw and up.gy < gy + fh then
                    local uh = Fortifications.getUnitHeight(world, self.navSurface, uid)
                    if uh >= baseElev + 24 then
                        victims[#victims + 1] = uid
                    elseif up.layer == 1 then
                        up.layer = 0
                        up.elev_px = baseElev
                    end
                end
            end
        end
        for v = 1, #victims do
            local uid = victims[v]
            if world:alive(uid) then
                local up = posPool:get(uid)
                if up ~= nil then
                    up.layer = 0
                    up.elev_px = baseElev
                end
                clearUnitPath(self, uid)
                local uhp = hpPool:get(uid)
                local fallDmg = uhp and max(25, floor(uhp.max_hp * 0.45) + 15) or 35
                applyRawDamage(self, uid, fallDmg, 0, { bypassArmor = true, isFall = true })
                fellCount = fellCount + 1
            end
        end
        self.collapseCount = self.collapseCount + 1
    end

    -- 2. Cascade-destroy WallAttachments (BoilingOilPot on footprint + SiegeLadder leaning against it).
    local attPool = world.pools.WallAttachment
    local toDestroyAtt = {}
    for i = 0, attPool.count - 1 do
        local aid = attPool.denseToEid[i]
        if world:alive(aid) then
            local att = attPool.data[i]
            if att.host_eid == eid then
                toDestroyAtt[#toDestroyAtt + 1] = aid
            elseif att.kind == LADDER_PREFAB_ID and att.host_gx >= gx and att.host_gy >= gy and att.host_gx < gx + fw and att.host_gy < gy + fh then
                toDestroyAtt[#toDestroyAtt + 1] = aid
            end
        end
    end
    for i = 1, #toDestroyAtt do
        local aid = toDestroyAtt[i]
        if world:alive(aid) then
            local att = attPool:get(aid)
            local ap = world.pools.Position:get(aid)
            if att ~= nil and att.kind == OIL_PREFAB_ID then
                releaseCrewEngineers(self, aid)
            elseif att ~= nil and att.kind == LADDER_PREFAB_ID and ap ~= nil then
                local ast = world.pools.Structure:get(aid)
                self:_knockDownLadderClimbers(ap.gx, ap.gy, ast and ast.faction or 0)
            end
            if ap ~= nil then
                world:markTileDirty(ap.gx, ap.gy)
            end
            if self.spatial then self.spatial:unlinkEntity(aid) end
            world:destroy(aid)
        end
    end

    -- 3. Undock any SiegeTower docked against this collapsed wall.
    local fortPool = world.pools.Fortification
    local combatPool = world.pools.Combat
    for i = 0, fortPool.count - 1 do
        local tid = fortPool.denseToEid[i]
        if tid ~= eid and world:alive(tid) and fortPool.data[i].linked_eid == eid then
            local f = fortPool.data[i]
            if band(f.flags, FORT_FLAG_CLIMB_BRIDGE) ~= 0 then
                f.flags = band(f.flags, bnot(FORT_FLAG_CLIMB_BRIDGE))
                f.walk_height = 0
                f.linked_eid = 0
                local c = combatPool:get(tid)
                if c ~= nil then
                    c.flags = band(c.flags, bnot(COMBAT_FLAG_DOCKED))
                end
                local tp = world.pools.Position:get(tid)
                if tp ~= nil then
                    world:markTileDirty(tp.gx, tp.gy)
                end
            else
                -- Clear stale drawbridge <-> gatehouse link cleanly
                f.linked_eid = 0
            end
        end
    end

    -- 4. Destroy the fortification entity itself & mark footprint dirty (Moat re-exposed automatically).
    if self.onHostileFortDestroyed and st.prefab_id ~= 0 and not def.isMoat and (def.isGate or def.isDrawbridge or def.isRampart) then
        self.onHostileFortDestroyed(eid, st.faction, gx, gy, def.slug)
    end
    if self.spatial then
        self.spatial:unlinkEntity(eid)
    end
    world:destroy(eid)
    markRectDirtyAndSync(self, gx, gy, fw, fh)
    return fellCount
end

function Fortifications:_knockDownLadderClimbers(lx, ly, ladderFaction)
    local world = self.world
    local unitPool = world.pools.Unit
    local posPool = world.pools.Position
    local baseElev = Fortifications.getBaseElevPx(self.terrainView, lx, ly)
    local victims = {}
    for i = 0, unitPool.count - 1 do
        local uid = unitPool.denseToEid[i]
        if world:alive(uid) then
            local up = posPool:get(uid)
            if up ~= nil and up.gx == lx and up.gy == ly and Fortifications.canUnitClimb(world, uid) then
                -- Spare ground defenders standing at the base of the ladder unless actually climbing.
                if up.elev_px > baseElev + 4 or (ladderFaction and ladderFaction ~= 0 and unitPool.data[i].faction == ladderFaction) then
                    victims[#victims + 1] = uid
                end
            end
        end
    end
    for i = 1, #victims do
        local uid = victims[i]
        if world:alive(uid) then
            local up = posPool:get(uid)
            if up ~= nil then
                up.layer = 0
                up.elev_px = baseElev
            end
            clearUnitPath(self, uid)
            applyRawDamage(self, uid, Fortifications.LADDER_KNOCKDOWN_DMG, 0, { bypassArmor = true, isFall = true })
        end
    end
end

local function stepGatehousesAndBridges(self)
    local world = self.world
    local fortPool = world.pools.Fortification
    local stPool = world.pools.Structure
    local unitPool = world.pools.Unit
    local posPool = world.pools.Position

    -- Collect snapshots so mutations do not perturb iteration order.
    local gates = {}
    local bridges = {}
    for i = 0, fortPool.count - 1 do
        local eid = fortPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            local def = st and Prefabs.getById(st.prefab_id) or nil
            if def ~= nil then
                if def.isGate then
                    gates[#gates + 1] = eid
                elseif def.isDrawbridge then
                    bridges[#bridges + 1] = eid
                end
            end
        end
    end

    -- 1. Gatehouses
    for g = 1, #gates do
        local eid = gates[g]
        local fort = fortPool:get(eid)
        local st = stPool:get(eid)
        local def = Prefabs.getById(st.prefab_id)
        local gx, gy, fw, fh = Fortifications.getRect(world, eid)
        local baseElev = Fortifications.getBaseElevPx(self.terrainView, gx, gy)
        local owner = fort.owner_faction
        local wasCaptured = band(fort.flags, FORT_FLAG_CAPTURED) ~= 0
        local wasOpen = (fort.gate_open ~= 0)
        local dirty = false

        -- Roof capture / reclaim evaluation (canClimb infantry at >= baseElev + 24)
        local ownerRoof, hostileRoof, capturerFac = 0, 0, 0
        local archTiles = Fortifications.getGateInteriorArchTiles(def, fort, gx, gy, fw, fh)
        local minDistSq = 1e18

        for u = 0, unitPool.count - 1 do
            local uid = unitPool.denseToEid[u]
            if world:alive(uid) then
                local up = posPool:get(uid)
                local uf = unitPool.data[u].faction
                if up ~= nil then
                    if up.gx >= gx and up.gy >= gy and up.gx < gx + fw and up.gy < gy + fh then
                        if Fortifications.canUnitClimb(world, uid) then
                            local uh = Fortifications.getUnitHeight(world, self.navSurface, uid)
                            if uh >= baseElev + 24 then
                                if uf == owner then
                                    ownerRoof = ownerRoof + 1
                                elseif Fortifications.isHostile(owner, uf) then
                                    hostileRoof = hostileRoof + 1
                                    capturerFac = uf
                                end
                            end
                        end
                    end
                    if Fortifications.isHostile(owner, uf) then
                        local ux = up.fx / FX_ONE
                        local uy = up.fy / FX_ONE
                        for a = 1, #archTiles do
                            local at = archTiles[a]
                            local dx = ux - (at.gx + 0.5)
                            local dy = uy - (at.gy + 0.5)
                            local d2 = dx * dx + dy * dy
                            if d2 < minDistSq then
                                minDistSq = d2
                            end
                        end
                    end
                end
            end
        end

        if hostileRoof > 0 and ownerRoof == 0 then
            fort.flags = bor(fort.flags, FORT_FLAG_CONTESTED)
            if not wasCaptured then
                fort.capture_ticks = fort.capture_ticks + 1
                if fort.capture_ticks >= Fortifications.CAPTURE_DURATION_TICKS then
                    fort.capture_ticks = Fortifications.CAPTURE_DURATION_TICKS
                    fort.flags = bor(fort.flags, FORT_FLAG_CAPTURED)
                    fort.gate_open = 1
                    fort.cooldown_ticks = 0
                    dirty = true
                    self:_emit("gate_captured", eid, owner, capturerFac)
                    -- Force linked Drawbridge lowered immediately
                    if fort.linked_eid ~= 0 and world:alive(fort.linked_eid) then
                        local lf = fortPool:get(fort.linked_eid)
                        if lf ~= nil then
                            lf.flags = bor(lf.flags, FORT_FLAG_CAPTURED)
                            lf.gate_open = 1
                            local lx, ly, lw, lh = Fortifications.getRect(world, fort.linked_eid)
                            world:markRectDirty(lx, ly, lw, lh)
                        end
                    end
                end
            end
        elseif ownerRoof > 0 and hostileRoof == 0 then
            fort.flags = band(fort.flags, bnot(FORT_FLAG_CONTESTED))
            if fort.capture_ticks > 0 then
                fort.capture_ticks = fort.capture_ticks - 1
            end
            if wasCaptured and fort.capture_ticks == 0 then
                fort.flags = band(fort.flags, bnot(FORT_FLAG_CAPTURED))
                dirty = true
                self:_emit("gate_reclaimed", eid, owner, owner)
                if fort.linked_eid ~= 0 and world:alive(fort.linked_eid) then
                    local lf = fortPool:get(fort.linked_eid)
                    if lf ~= nil then
                        lf.flags = band(lf.flags, bnot(FORT_FLAG_CAPTURED))
                        local lx, ly, lw, lh = Fortifications.getRect(world, fort.linked_eid)
                        world:markRectDirty(lx, ly, lw, lh)
                    end
                end
            end
        elseif hostileRoof > 0 and ownerRoof > 0 then
            fort.flags = bor(fort.flags, FORT_FLAG_CONTESTED)
        else
            fort.flags = band(fort.flags, bnot(FORT_FLAG_CONTESTED))
            if not wasCaptured and fort.capture_ticks > 0 then
                fort.capture_ticks = fort.capture_ticks - 1
            end
        end

        -- Gate open/close state machine
        local capturedNow = band(fort.flags, FORT_FLAG_CAPTURED) ~= 0
        if capturedNow or fort.gate_mode == GATE_MODE_LOCKED_OPEN then
            if fort.gate_open == 0 then
                fort.gate_open = 1
                dirty = true
            end
        elseif fort.gate_mode == GATE_MODE_LOCKED_CLOSED then
            if fort.gate_open ~= 0 then
                fort.gate_open = 0
                dirty = true
            end
        else -- GATE_MODE_AUTO
            local slamSq = Fortifications.AUTO_SLAM_RADIUS * Fortifications.AUTO_SLAM_RADIUS
            local clearSq = Fortifications.AUTO_CLEAR_RADIUS * Fortifications.AUTO_CLEAR_RADIUS
            if minDistSq <= slamSq then
                fort.cooldown_ticks = Fortifications.AUTO_OPEN_DELAY_TICKS
                if fort.gate_open ~= 0 then
                    fort.gate_open = 0
                    dirty = true
                end
            elseif minDistSq > clearSq then
                if fort.cooldown_ticks > 0 then
                    fort.cooldown_ticks = fort.cooldown_ticks - 1
                end
                if fort.cooldown_ticks == 0 and fort.gate_open == 0 then
                    fort.gate_open = 1
                    dirty = true
                end
            end
        end

        if wasOpen and fort.gate_open == 0 then
            self:nudgeUnitsFromPassage(eid, def, fort, gx, gy, fw, fh)
        end
        if dirty then
            world:markRectDirty(gx, gy, fw, fh)
        end
    end

    -- 2. Drawbridges
    for b = 1, #bridges do
        local eid = bridges[b]
        local fort = fortPool:get(eid)
        local st = stPool:get(eid)
        local def = Prefabs.getById(st.prefab_id)
        local gx, gy, fw, fh = Fortifications.getRect(world, eid)
        local wasOpen = (fort.gate_open ~= 0)
        local dirty = false

        local linkedGate = (fort.linked_eid ~= 0 and world:alive(fort.linked_eid)) and fortPool:get(fort.linked_eid) or nil
        if linkedGate ~= nil then
            local gateCaptured = band(linkedGate.flags, FORT_FLAG_CAPTURED) ~= 0
            if gateCaptured then
                if band(fort.flags, FORT_FLAG_CAPTURED) == 0 then
                    fort.flags = bor(fort.flags, FORT_FLAG_CAPTURED)
                    dirty = true
                end
                if fort.gate_open == 0 then
                    fort.gate_open = 1
                    dirty = true
                end
            else
                if band(fort.flags, FORT_FLAG_CAPTURED) ~= 0 then
                    fort.flags = band(fort.flags, bnot(FORT_FLAG_CAPTURED))
                    dirty = true
                end
                if fort.gate_mode == GATE_MODE_LOCKED_OPEN then
                    if fort.gate_open == 0 then fort.gate_open = 1; dirty = true end
                elseif fort.gate_mode == GATE_MODE_LOCKED_CLOSED then
                    if fort.gate_open ~= 0 then fort.gate_open = 0; dirty = true end
                else
                    -- Mirror linked gate open/closed state in AUTO mode
                    if fort.gate_open ~= linkedGate.gate_open then
                        fort.gate_open = linkedGate.gate_open
                        dirty = true
                    end
                end
            end
        else
            if fort.gate_mode == GATE_MODE_LOCKED_OPEN then
                if fort.gate_open == 0 then fort.gate_open = 1; dirty = true end
            elseif fort.gate_mode == GATE_MODE_LOCKED_CLOSED then
                if fort.gate_open ~= 0 then fort.gate_open = 0; dirty = true end
            else
                -- Unlinked AUTO drawbridge checks hostile proximity directly
                local owner = fort.owner_faction
                local cx, cy = gx + fw * 0.5, gy + fh * 0.5
                local minDistSq = 1e18
                for u = 0, unitPool.count - 1 do
                    local uid = unitPool.denseToEid[u]
                    if world:alive(uid) and Fortifications.isHostile(owner, unitPool.data[u].faction) then
                        local up = posPool:get(uid)
                        if up ~= nil then
                            local dx = up.fx / FX_ONE - cx
                            local dy = up.fy / FX_ONE - cy
                            local d2 = dx * dx + dy * dy
                            if d2 < minDistSq then minDistSq = d2 end
                        end
                    end
                end
                local slamSq = Fortifications.AUTO_SLAM_RADIUS * Fortifications.AUTO_SLAM_RADIUS
                local clearSq = Fortifications.AUTO_CLEAR_RADIUS * Fortifications.AUTO_CLEAR_RADIUS
                if minDistSq <= slamSq then
                    fort.cooldown_ticks = Fortifications.AUTO_OPEN_DELAY_TICKS
                    if fort.gate_open ~= 0 then fort.gate_open = 0; dirty = true end
                elseif minDistSq > clearSq then
                    if fort.cooldown_ticks > 0 then fort.cooldown_ticks = fort.cooldown_ticks - 1 end
                    if fort.cooldown_ticks == 0 and fort.gate_open == 0 then fort.gate_open = 1; dirty = true end
                end
            end
        end

        if wasOpen and fort.gate_open == 0 then
            self:nudgeUnitsFromPassage(eid, def, fort, gx, gy, fw, fh)
        end
        if dirty then
            world:markRectDirty(gx, gy, fw, fh)
        end
    end
end

local function stepTraps(self, tick)
    local world = self.world
    local fortPool = world.pools.Fortification
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local unitPool = world.pools.Unit
    local spreadCoords = {}

    for i = 0, fortPool.count - 1 do
        local eid = fortPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            local pid = st and st.prefab_id or 0
            local fort = fortPool.data[i]
            local pos = posPool:get(eid)
            if pos ~= nil and pid == PITS_PREFAB_ID and band(fort.flags, FORT_FLAG_SPRUNG) == 0 then
                local tx, ty = pos.gx, pos.gy
                local baseElev = Fortifications.getBaseElevPx(self.terrainView, tx, ty)
                local radSq = Fortifications.KILLING_PITS_RADIUS * Fortifications.KILLING_PITS_RADIUS
                local triggered = false
                for u = 0, unitPool.count - 1 do
                    local uid = unitPool.denseToEid[u]
                    if world:alive(uid) and Fortifications.isHostile(st.faction, unitPool.data[u].faction) then
                        local up = posPool:get(uid)
                        if up ~= nil and Fortifications.getUnitHeight(world, self.navSurface, uid) <= baseElev + 8 then
                            local dx = up.fx / FX_ONE - (tx + 0.5)
                            local dy = up.fy / FX_ONE - (ty + 0.5)
                            if dx * dx + dy * dy <= radSq then
                                applyRawDamage(self, uid, Fortifications.KILLING_PITS_DAMAGE, eid, { bypassArmor = true })
                                triggered = true
                                break
                            end
                        end
                    end
                end
                if triggered then
                    fort.flags = bor(fort.flags, FORT_FLAG_SPRUNG)
                    self.trapTriggerCount = self.trapTriggerCount + 1
                    world:markTileDirty(tx, ty)
                end
            elseif pos ~= nil and pid == PITCH_PREFAB_ID and band(fort.flags, FORT_FLAG_IGNITED) ~= 0 then
                local tx, ty = pos.gx, pos.gy
                local baseElev = Fortifications.getBaseElevPx(self.terrainView, tx, ty)
                if fort.cooldown_ticks > 0 then
                    fort.cooldown_ticks = fort.cooldown_ticks - 1
                end
                if tick % Fortifications.PITCH_TICK_INTERVAL == 0 then
                    local victims = {}
                    for u = 0, unitPool.count - 1 do
                        local uid = unitPool.denseToEid[u]
                        if world:alive(uid) then
                            local up = posPool:get(uid)
                            if up ~= nil and Fortifications.getUnitHeight(world, self.navSurface, uid) <= baseElev + 8 then
                                local dx = up.fx / FX_ONE - (tx + 0.5)
                                local dy = up.fy / FX_ONE - (ty + 0.5)
                                if dx * dx + dy * dy <= 0.85 * 0.85 then
                                    victims[#victims + 1] = uid
                                end
                            end
                        end
                    end
                    for v = 1, #victims do
                        applyRawDamage(self, victims[v], Fortifications.PITCH_DAMAGE_PER_TICK, eid, { bypassArmor = true })
                    end
                end
                if tick % Fortifications.PITCH_SPREAD_INTERVAL == 0 then
                    spreadCoords[#spreadCoords + 1] = { tx + 1, ty }
                    spreadCoords[#spreadCoords + 1] = { tx - 1, ty }
                    spreadCoords[#spreadCoords + 1] = { tx, ty + 1 }
                    spreadCoords[#spreadCoords + 1] = { tx, ty - 1 }
                end
                if fort.cooldown_ticks == 0 then
                    fort.flags = bor(band(fort.flags, bnot(FORT_FLAG_IGNITED)), FORT_FLAG_BURNED)
                    world:markTileDirty(tx, ty)
                end
            end
        end
    end

    for s = 1, #spreadCoords do
        local c = spreadCoords[s]
        self:ignitePitchDitch(c[1], c[2])
    end
end

local function stepWallAttachments(self, tick)
    local world = self.world
    local attPool = world.pools.WallAttachment
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local unitPool = world.pools.Unit

    local laddersToPush = {}
    local laddersToDestroy = {}
    local oilToPour = {}

    for i = 0, attPool.count - 1 do
        local aid = attPool.denseToEid[i]
        if world:alive(aid) then
            local att = attPool.data[i]
            if att.active ~= 0 then
                local pos = posPool:get(aid)
                local st = stPool:get(aid)
                if pos ~= nil and st ~= nil then
                    if att.kind == OIL_PREFAB_ID then
                        if att.timer_ticks > 0 then
                            att.timer_ticks = att.timer_ticks - 1
                        end
                        local crewed = (not self.requireCrew) or (band(att.flags, ATTACH_FLAG_CREWED) ~= 0)
                        if crewed and att.charges > 0 and att.timer_ticks == 0 then
                            local def = Prefabs.getById(OIL_PREFAB_ID)
                            local pRange = (def and def.params and def.params.pourRange) or Fortifications.OIL_DEFAULT_POUR_RANGE
                            local potElev = 0
                            if self.navSurface ~= nil then
                                potElev = max(self.navSurface:getHeight(pos.gx, pos.gy, 0), self.navSurface:getHeight(pos.gx, pos.gy, 1))
                            end
                            local maxTargetH = max(0, potElev - 12)
                            local foundHostile = false
                            local rSq = pRange * pRange
                            for u = 0, unitPool.count - 1 do
                                local uid = unitPool.denseToEid[u]
                                if world:alive(uid) and Fortifications.isHostile(st.faction, unitPool.data[u].faction) then
                                    local up = posPool:get(uid)
                                    if up ~= nil then
                                        local uh = Fortifications.getUnitHeight(world, self.navSurface, uid)
                                        if uh <= maxTargetH then
                                            local dx = up.fx / FX_ONE - (pos.gx + 0.5)
                                            local dy = up.fy / FX_ONE - (pos.gy + 0.5)
                                            if dx * dx + dy * dy <= rSq then
                                                foundHostile = true
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                            if foundHostile then
                                oilToPour[#oilToPour + 1] = { aid = aid, gx = pos.gx, gy = pos.gy, fac = st.faction, maxTargetH = maxTargetH }
                            end
                        end
                    elseif att.kind == LADDER_PREFAB_ID then
                        if att.host_eid ~= 0 and not world:alive(att.host_eid) then
                            laddersToDestroy[#laddersToDestroy + 1] = { aid = aid, gx = pos.gx, gy = pos.gy }
                        else
                            local baseElev = Fortifications.getBaseElevPx(self.terrainView, att.host_gx, att.host_gy)
                            local defenders = 0
                            for u = 0, unitPool.count - 1 do
                                local uid = unitPool.denseToEid[u]
                                if world:alive(uid) and Fortifications.isHostile(st.faction, unitPool.data[u].faction) then
                                    if Fortifications.canUnitClimb(world, uid) then
                                        local up = posPool:get(uid)
                                        if up ~= nil and Fortifications.getUnitHeight(world, self.navSurface, uid) >= baseElev + 36 then
                                            local dx = up.fx / FX_ONE - (att.host_gx + 0.5)
                                            local dy = up.fy / FX_ONE - (att.host_gy + 0.5)
                                            if dx * dx + dy * dy <= 1.5 * 1.5 then
                                                defenders = defenders + 1
                                            end
                                        end
                                    end
                                end
                            end
                            if defenders > 0 then
                                att.flags = bor(att.flags, ATTACH_FLAG_PUSHING)
                                att.push_ticks = att.push_ticks + (2 + (defenders - 1))
                                if att.push_ticks >= Fortifications.LADDER_PUSH_HALF_STEPS then
                                    laddersToPush[#laddersToPush + 1] = { aid = aid, gx = pos.gx, gy = pos.gy }
                                end
                            else
                                att.flags = band(att.flags, bnot(ATTACH_FLAG_PUSHING))
                                if att.push_ticks > 0 then
                                    att.push_ticks = att.push_ticks - 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Execute BoilingOilPot pours
    for o = 1, #oilToPour do
        local info = oilToPour[o]
        local att = attPool:get(info.aid)
        if att ~= nil and att.charges > 0 then
            local def = Prefabs.getById(OIL_PREFAB_ID)
            local aoe = (def and def.params and def.params.aoeRadius) or Fortifications.OIL_DEFAULT_AOE
            local dmg = (def and def.params and def.params.damage) or Fortifications.OIL_DEFAULT_DAMAGE
            local cdSec = (def and def.params and def.params.cooldown) or 6.0
            local aoeSq = aoe * aoe
            att.charges = att.charges - 1
            att.timer_ticks = max(1, floor(cdSec * SIM_HZ + 0.5))
            self.oilPourCount = self.oilPourCount + 1
    self.recentOilPours[#self.recentOilPours + 1] = { gx = info.gx, gy = info.gy, time = (love and love.timer and love.timer.getTime) and love.timer.getTime() or 0 }
    if self.audio then
        self.audio:playFx("oildump_1")
    end
            self.lastOilPourTick = tick

            -- Hit ground attackers (h = 0) AND climbers (h = 18/24), sparing rampart defenders (h >= 36).
            local victims = {}
            for u = 0, unitPool.count - 1 do
                local uid = unitPool.denseToEid[u]
                if world:alive(uid) and Fortifications.isHostile(info.fac, unitPool.data[u].faction) then
                    local up = posPool:get(uid)
                    if up ~= nil and Fortifications.getUnitHeight(world, self.navSurface, uid) <= info.maxTargetH then
                        local dx = up.fx / FX_ONE - (info.gx + 0.5)
                        local dy = up.fy / FX_ONE - (info.gy + 0.5)
                        if dx * dx + dy * dy <= aoeSq then
                            victims[#victims + 1] = uid
                        end
                    end
                end
            end
            for v = 1, #victims do
                applyRawDamage(self, victims[v], dmg, info.aid, { bypassArmor = true })
            end
            -- Also ignite any PitchDitch inside pour AoE
            local rInt = floor(aoe + 0.5)
            for py = info.gy - rInt, info.gy + rInt do
                for px = info.gx - rInt, info.gx + rInt do
                    local dx, dy = px - info.gx, py - info.gy
                    if dx * dx + dy * dy <= aoeSq then
                        self:ignitePitchDitch(px, py)
                    end
                end
            end
            self:_emit("oil_poured", info.aid, #victims, att.charges)
        end
    end

    -- Push off / tear down SiegeLadders
    for i = 1, #laddersToPush do
        local info = laddersToPush[i]
        if world:alive(info.aid) then
            local ast = world.pools.Structure:get(info.aid)
            self:_knockDownLadderClimbers(info.gx, info.gy, ast and ast.faction or 0)
            if self.spatial then self.spatial:unlinkEntity(info.aid) end
            world:destroy(info.aid)
            markRectDirtyAndSync(self, info.gx, info.gy, 1, 1)
            self:_emit("ladder_pushed_off", info.aid, info.gx, info.gy)
        end
    end
    for i = 1, #laddersToDestroy do
        local info = laddersToDestroy[i]
        if world:alive(info.aid) then
            local ast = world.pools.Structure:get(info.aid)
            self:_knockDownLadderClimbers(info.gx, info.gy, ast and ast.faction or 0)
            if self.spatial then self.spatial:unlinkEntity(info.aid) end
            world:destroy(info.aid)
            markRectDirtyAndSync(self, info.gx, info.gy, 1, 1)
        end
    end
end

---Fixed 30 Hz step for all Gatehouses, Drawbridges, Traps, BoilingOilPots, and SiegeLadders.
function Fortifications:step(_dt, tick)
    local t = tick or 0
    if self.spatial and self.spatial.sync then
        self.spatial:sync()
    end
    self:autoLinkDrawbridges()
    stepGatehousesAndBridges(self)
    if self.world.dirtyTileCount > 0 and self.navSurface then
        self.navSurface:sync(self.spatial)
    end
    stepTraps(self, t)
    stepWallAttachments(self, t)
end

return Fortifications
