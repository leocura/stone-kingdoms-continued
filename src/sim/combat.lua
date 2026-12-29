-- CombatSystem: pure 100% FFI spatial hash, stances, elevated ranged range bonuses,
-- tile-accurate directional crenellation/tower/gate/shield cover, layer-aware parabolic
-- ProjectileSystem (SK_Projectile) with boulder AoE & fire ignition, height-isolated melee
-- with ramp-climbing adjacency & 3.0s unreachable cooldown, and wall-collapse cascade hook.
-- Zero _G mutations.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Fortifications = require("src.sim.fortifications")
local Kinematics = require("src.sim.kinematics")
local PathPoolMod = require("src.sim.path_pool")

local band, bor, rshift = bit.band, bit.bor, bit.rshift
local floor, abs, max, min, sqrt, ceil = math.floor, math.abs, math.max, math.min, math.sqrt, math.ceil

local FX_ONE = FfiDefs.FX_ONE
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local SLOT_MASK = FfiDefs.SLOT_MASK
local NULL_HANDLE = PathPoolMod.NULL_HANDLE

local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY

local COMBAT_FLAG_RANGED = FfiDefs.COMBAT_FLAG_RANGED
local COMBAT_FLAG_SHIELD_COVER = FfiDefs.COMBAT_FLAG_SHIELD_COVER
local COMBAT_FLAG_FIRE_ARROWS = FfiDefs.COMBAT_FLAG_FIRE_ARROWS
local COMBAT_FLAG_DOCKED = FfiDefs.COMBAT_FLAG_DOCKED

local PROJ_FLAG_FIRE = FfiDefs.PROJ_FLAG_FIRE
local PROJ_FLAG_HIGH_ARC = FfiDefs.PROJ_FLAG_HIGH_ARC

local SIM_HZ = 30
local HASH_CELL_SHIFT = 2 -- 4x4 tiles per combat spatial hash cell

local Combat = {}
Combat.__index = Combat

Combat.STANCE_STAND_GROUND = 0
Combat.STANCE_DEFENSIVE = 1
Combat.STANCE_AGGRESSIVE = 2

Combat.MELEE_HEIGHT_TOLERANCE = 28
Combat.UNREACHABLE_COOLDOWN_TICKS = SIM_HZ * 3 -- 3.0s
Combat.MAX_FOOTPRINT_SPAN = 12

Combat.PROJ_ARROW = 1
Combat.PROJ_BOLT = 2
Combat.PROJ_FIRE_ARROW = 3
Combat.PROJ_BALLISTA_BOLT = 4
Combat.PROJ_BOULDER_SMALL = 5
Combat.PROJ_BOULDER_MEDIUM = 6
Combat.PROJ_BOULDER = 7

Combat.PROJ_KIND_BY_NAME = {
    arrow = Combat.PROJ_ARROW,
    bolt = Combat.PROJ_BOLT,
    fire_arrow = Combat.PROJ_FIRE_ARROW,
    ballista_bolt = Combat.PROJ_BALLISTA_BOLT,
    boulder_small = Combat.PROJ_BOULDER_SMALL,
    boulder_medium = Combat.PROJ_BOULDER_MEDIUM,
    boulder = Combat.PROJ_BOULDER,
}

-- Parabolic gravity in fixed-point pixels/tick^2 (1024 = 1 px) and AoE radius in tiles.
local PROJ_SPECS = {
    [Combat.PROJ_ARROW]         = { speedTicks = 2.0, gravity = 180, aoe = 0.0, highArc = false },
    [Combat.PROJ_BOLT]          = { speedTicks = 1.4, gravity = 90,  aoe = 0.0, highArc = false },
    [Combat.PROJ_FIRE_ARROW]    = { speedTicks = 2.2, gravity = 190, aoe = 0.0, highArc = false, fire = true },
    [Combat.PROJ_BALLISTA_BOLT] = { speedTicks = 1.3, gravity = 60,  aoe = 0.0, highArc = false },
    [Combat.PROJ_BOULDER_SMALL] = { speedTicks = 3.2, gravity = 280, aoe = 1.5, highArc = true },
    [Combat.PROJ_BOULDER_MEDIUM]= { speedTicks = 3.8, gravity = 320, aoe = 2.0, highArc = true },
    [Combat.PROJ_BOULDER]       = { speedTicks = 4.4, gravity = 360, aoe = 2.5, highArc = true },
}

local STONE_TOWER_OR_GATE = {
    SquareTower = true, RoundTower = true, DefenseTower = true, PerimeterTower = true,
    StoneGate = true, StoneGateBig = true, StoneGateEast = true, StoneGateSouth = true,
    StoneGateEastBig = true, StoneGateSouthBig = true,
}

local WOOD_COVER_STRUCT = {
    WoodenTower = true, WoodenPerimeterTower = true, WoodenDefenseTower = true,
    WalkableWoodenWall = true, WoodenGate = true, WoodenGateBig = true,
    WoodenGateEast = true, WoodenGateSouth = true, WoodenGateEastBig = true, WoodenGateSouthBig = true,
}

local STONE_WALL_ID = Prefabs.REGISTRY:requireId("StoneWall")
local CRENELLATION_ID = Prefabs.REGISTRY:requireId("Crenellation")

local function factionAccessMask(fac)
    return (fac >= 2) and ACCESS_AUTO_GATE_ENEMY or ACCESS_AUTO_GATE_PLAYER
end

local function isHostile(facA, facB)
    return Fortifications.isHostile(facA, facB)
end

local function getEntityTile(pos)
    return floor(pos.fx / FX_ONE), floor(pos.fy / FX_ONE)
end

local function distTilePointToRect(px, py, rx, ry, rw, rh)
    local cx = px
    if cx < rx then cx = rx
    elseif cx > rx + rw then cx = rx + rw end
    local cy = py
    if cy < ry then cy = ry
    elseif cy > ry + rh then cy = ry + rh end
    local dx, dy = px - cx, py - cy
    return sqrt(dx * dx + dy * dy)
end

---Pure ranged elevation range bonus: +floor((attackerH - targetH) / 12), clamped [-2, +6].
function Combat.getElevationRangeBonus(attackerH, targetH)
    local bonus = floor(((attackerH or 0) - (targetH or 0)) / 12)
    if bonus < -2 then return -2 end
    if bonus > 6 then return 6 end
    return bonus
end

---Pure FFI combat spatial hash (4x4 tile cells, zero Lua tables per tick).
local CombatHash = {}
CombatHash.__index = CombatHash

function CombatHash.new(worldW, worldH, maxEntities)
    local hw = max(1, ceil(worldW / 4))
    local hh = max(1, ceil(worldH / 4))
    local cellCount = hw * hh
    return setmetatable({
        hashW = hw,
        hashH = hh,
        cellCount = cellCount,
        maxEntities = maxEntities,
        headEid = ffi.new("uint32_t[?]", cellCount),
        nextEid = ffi.new("uint32_t[?]", maxEntities),
    }, CombatHash)
end

function CombatHash:rebuild(world)
    local head = self.headEid
    local nxt = self.nextEid
    ffi.fill(head, self.cellCount * 4, 0)
    local hw, hh = self.hashW, self.hashH
    local posPool = world.pools.Position
    local unitPool = world.pools.Unit
    for i = 0, unitPool.count - 1 do
        local eid = unitPool.denseToEid[i]
        if world:alive(eid) then
            local pos = posPool:get(eid)
            if pos ~= nil then
                local cx = rshift(pos.gx, HASH_CELL_SHIFT)
                local cy = rshift(pos.gy, HASH_CELL_SHIFT)
                if cx >= 0 and cy >= 0 and cx < hw and cy < hh then
                    local cidx = cy * hw + cx
                    nxt[band(eid, SLOT_MASK)] = head[cidx]
                    head[cidx] = eid
                end
            end
        end
    end
end

---@param world table FFI ECS World
---@param opts? table { spatial, navSurface, terrainView, pathfinder, pathPool, kinematics, fortifications }
---@return table
function Combat.new(world, opts)
    if not world then
        error("Combat.new requires an ECS World instance", 2)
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
        fortifications = options.fortifications,
        audio = options.audio,
        hash = CombatHash.new(world.worldW, world.worldH, world.maxEntities),
        hitsCount = 0,
        projectilesFired = 0,
        projectilesImpacted = 0,
        killsCount = 0,
        enemyUnitsKilled = 0,
        playerUnitsKilled = 0,
        playerStructuresLost = 0,
        _killsScratch = {},
    }, Combat)
end

function Combat:resetCounters()
    self.hitsCount = 0
    self.projectilesFired = 0
    self.projectilesImpacted = 0
    self.killsCount = 0
    self.enemyUnitsKilled = 0
    self.playerUnitsKilled = 0
    self.playerStructuresLost = 0
end

function Combat:setFortifications(forts)
    self.fortifications = forts
end

function Combat:getUnitHeight(eid)
    return Fortifications.getUnitHeight(self.world, self.navSurface, eid)
end

function Combat:getEntityFaction(eid)
    local u = self.world.pools.Unit:get(eid)
    if u ~= nil then return u.faction end
    local st = self.world.pools.Structure:get(eid)
    if st ~= nil then return st.faction end
    local hp = self.world.pools.Health:get(eid)
    if hp ~= nil then return hp.faction end
    return 0
end

---Tile-accurate directional parapet, tower, gatehouse, and PortableShield cover multiplier.
---High ground / equal elevation (attackerH + 12 >= targetH) bypasses parapet cover.
function Combat:getRangedDamageMultiplier(targetEid, attackerH, targetH, targetGx, targetGy)
    local world = self.world
    local mult = 1.0
    local tx, ty = targetGx, targetGy
    local tFac = 0

    if targetEid ~= 0 and world:alive(targetEid) then
        local pos = world.pools.Position:get(targetEid)
        if pos ~= nil then
            tx, ty = getEntityTile(pos)
        end
        tFac = self:getEntityFaction(targetEid)
    end

    if tx ~= nil and ty ~= nil and (attackerH or 0) + 12 < (targetH or 0) then
        local hasStoneWall = false
        local hasCrenellation = false
        local hasStoneCover = false
        local hasWoodCover = false

        local structPool = world.pools.Structure
        local posPool = world.pools.Position
        local fpPool = world.pools.Footprint
        local x0 = max(0, tx - Combat.MAX_FOOTPRINT_SPAN)
        local y0 = max(0, ty - Combat.MAX_FOOTPRINT_SPAN)

        if self.spatial and self.spatial.headEid then
            local headEid = self.spatial.headEid
            local ww = world.worldW
            for ay = y0, ty do
                local rowOff = ay * ww
                for ax = x0, tx do
                    local cur = headEid[rowOff + ax]
                    local guard = 0
                    while cur ~= 0 and guard < 65536 do
                        guard = guard + 1
                        local sp = posPool:get(cur)
                        if not sp then break end
                        local nxt = sp.next_in_tile
                        if world:alive(cur) and sp.gx == ax and sp.gy == ay then
                            local st = structPool:get(cur)
                            if st ~= nil then
                                local def = Prefabs.getById(st.prefab_id)
                                if def ~= nil and not def.isWallAttachment then
                                    local fp = fpPool:get(cur)
                                    local fw = fp ~= nil and fp.w or (def.w or 1)
                                    local fh = fp ~= nil and fp.h or (def.h or 1)
                                    if tx < ax + fw and ty < ay + fh then
                                        if st.prefab_id == CRENELLATION_ID then
                                            hasCrenellation = true
                                        elseif st.prefab_id == STONE_WALL_ID then
                                            hasStoneWall = true
                                        elseif STONE_TOWER_OR_GATE[def.slug] then
                                            hasStoneCover = true
                                        elseif WOOD_COVER_STRUCT[def.slug] then
                                            hasWoodCover = true
                                        end
                                    end
                                end
                            end
                        end
                        cur = nxt
                    end
                end
            end
        end

        if hasStoneWall and hasCrenellation then
            mult = 0.55
        elseif hasStoneCover then
            mult = 0.60
        elseif hasWoodCover then
            mult = 0.75
        elseif hasStoneWall then
            mult = 0.80
        end
    end

    -- Friendly PortableShield ranged reduction (50% within 2.0 tiles)
    if tx ~= nil and ty ~= nil and tFac ~= 0 then
        local cPool = world.pools.Combat
        local posPool = world.pools.Position
        local uPool = world.pools.Unit
        local rSq = 2.0 * 2.0
        for i = 0, cPool.count - 1 do
            local seid = cPool.denseToEid[i]
            if world:alive(seid) and band(cPool.data[i].flags, COMBAT_FLAG_SHIELD_COVER) ~= 0 then
                local su = uPool:get(seid)
                if su ~= nil and su.faction == tFac then
                    local sp = posPool:get(seid)
                    if sp ~= nil then
                        local sx, sy = getEntityTile(sp)
                        local dx, dy = sx - tx, sy - ty
                        if dx * dx + dy * dy <= rSq then
                            mult = mult * 0.5
                            break
                        end
                    end
                end
            end
        end
    end

    return mult
end

function Combat:getEffectiveRangeFx(attackerEid, targetEid)
    local c = self.world.pools.Combat:get(attackerEid)
    if c == nil then
        return 0
    end
    local baseFx = c.range_fx
    if band(c.flags, COMBAT_FLAG_RANGED) == 0 then
        return baseFx
    end
    local ah = self:getUnitHeight(attackerEid)
    local th = (targetEid and targetEid ~= 0 and self.world:alive(targetEid))
        and (self.world.pools.Structure:has(targetEid) and 0 or self:getUnitHeight(targetEid))
        or 0
    local bonusTiles = Combat.getElevationRangeBonus(ah, th)
    return max(FX_ONE, baseFx + bonusTiles * FX_ONE)
end

---True for Structure targets; for unit targets requires |hA - hB| <= 28.
function Combat:canMeleeReach(attackerEid, targetEid)
    if not self.world:alive(attackerEid) or not self.world:alive(targetEid) then
        return false
    end
    if self.world.pools.Structure:has(targetEid) then
        return true
    end
    local ah = self:getUnitHeight(attackerEid)
    local th = self:getUnitHeight(targetEid)
    return abs(ah - th) <= Combat.MELEE_HEIGHT_TOLERANCE
end

---Applies damage to a unit or structure, handling armor, ranged cover, death cleanup & collapse cascade.
function Combat:applyDamage(targetEid, rawDmg, attackerEid, opts)
    local world = self.world
    if rawDmg <= 0 or not world:alive(targetEid) then
        return false, 0
    end
    local hp = world.pools.Health:get(targetEid)
    if hp == nil then
        return false, 0
    end
    local options = opts or {}
    local dmg = rawDmg
    local st = world.pools.Structure:get(targetEid)
    local isStruct = st ~= nil

    if options.isRanged and not options.bypassArmor then
        local ah = options.originHeight or ((attackerEid and attackerEid ~= 0) and self:getUnitHeight(attackerEid) or 0)
        local th = options.targetHeight or (isStruct and 0 or self:getUnitHeight(targetEid))
        local cover = self:getRangedDamageMultiplier(targetEid, ah, th)
        dmg = max(1, floor(dmg * cover + 0.5))
    end

    if isStruct and options.structureMult and options.structureMult ~= 1.0 then
        dmg = max(0, floor(dmg * options.structureMult + 0.5))
        if dmg == 0 then
            return false, 0
        end
    end

    local dealt = options.bypassArmor and dmg or max(1, dmg - hp.armor)
    hp.hp = hp.hp - dealt
    self.hitsCount = self.hitsCount + 1

    -- Damage state visual/flag threshold
    if hp.max_hp > 0 then
        local pct = hp.hp / hp.max_hp
        hp.damage_state = (pct <= 0.33) and 2 or ((pct <= 0.66) and 1 or 0)
    end

    -- Defensive/aggressive aggro response on taking damage (never chase elevated attackers if unable to climb)
    if not isStruct and attackerEid and attackerEid ~= 0 and world:alive(attackerEid) then
        local tc = world.pools.Combat:get(targetEid)
        if tc ~= nil and tc.target_eid == 0 and tc.stance ~= Combat.STANCE_STAND_GROUND then
            local canReach = band(tc.flags, COMBAT_FLAG_RANGED) ~= 0
                or Fortifications.canUnitClimb(world, targetEid)
                or self:canMeleeReach(targetEid, attackerEid)
            if canReach and isHostile(hp.faction, self:getEntityFaction(attackerEid)) then
                tc.target_eid = attackerEid
            end
        end
    end

    if hp.hp <= 0 then
        hp.hp = 0
        self.killsCount = self.killsCount + 1
        local deadFac = hp.faction
        if isStruct then
            if deadFac == 1 then
                self.playerStructuresLost = self.playerStructuresLost + 1
            end
            if self.fortifications then
                self.fortifications:onStructureDestroyed(targetEid)
            else
                local gx, gy, fw, fh = Fortifications.getRect(world, targetEid)
                if self.spatial then self.spatial:unlinkEntity(targetEid) end
                world:destroy(targetEid)
                world:markRectDirty(gx, gy, fw, fh)
            end
        else
            if deadFac == 1 then
                self.playerUnitsKilled = self.playerUnitsKilled + 1
            elseif deadFac >= 2 then
                self.enemyUnitsKilled = self.enemyUnitsKilled + 1
            end
            -- Clear BoilingOilPot CREWED bit if the last assigned Engineer dies in combat.
            local deadJob = world.pools.Job:get(targetEid)
            if deadJob ~= nil and deadJob.stage == 21 and deadJob.target_eid ~= 0 and world:alive(deadJob.target_eid) then
                local potEid = deadJob.target_eid
                local anyOther = false
                local jPool = world.pools.Job
                for ji = 0, jPool.count - 1 do
                    local oe = jPool.denseToEid[ji]
                    if oe ~= targetEid and world:alive(oe) and jPool.data[ji].target_eid == potEid and jPool.data[ji].stage == 21 then
                        anyOther = true
                        break
                    end
                end
                if not anyOther then
                    local att = world.pools.WallAttachment:get(potEid)
                    if att ~= nil then
                        att.flags = band(att.flags, bit.bnot(FfiDefs.ATTACH_FLAG_CREWED))
                    end
                end
            end
            -- Release any Combat references or Motion paths cleanly
            local mot = world.pools.Motion:get(targetEid)
            if mot ~= nil and self.pathPool and mot.path_handle ~= NULL_HANDLE then
                self.pathPool:free(mot.path_handle)
                mot.path_handle = NULL_HANDLE
            end
            -- If a docked SiegeTower dies, nav tile dirty update automatically removes its climb bridge.
            local pos = world.pools.Position:get(targetEid)
            if pos ~= nil then
                world:markTileDirty(pos.gx, pos.gy)
                world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
            end
            if self.spatial then self.spatial:unlinkEntity(targetEid) end
            world:destroy(targetEid)
            if self.navSurface and self.spatial then
                self.navSurface:sync(self.spatial)
            end
        end
        return true, dealt
    end
    return false, dealt
end

---Spawns a layer-aware parabolic projectile in the fixed FFI Projectile pool.
function Combat:spawnProjectile(ownerEid, targetEid, kindId, dmg, opts)
    local world = self.world
    local op = ownerEid ~= 0 and world.pools.Position:get(ownerEid) or nil
    local options = opts or {}
    local startFx = options.startFx or (op and op.fx or 0)
    local startFy = options.startFy or (op and op.fy or 0)
    local originH = options.originHeight
    if originH == nil then
        originH = (ownerEid ~= 0) and self:getUnitHeight(ownerEid) or 0
    end
    local startFz = originH * FX_ONE

    local targetFx, targetFy, targetH, targetLayer
    if targetEid ~= 0 and world:alive(targetEid) then
        local tp = world.pools.Position:get(targetEid)
        if world.pools.Structure:has(targetEid) then
            local _, _, w, h = Fortifications.getRect(world, targetEid)
            targetFx = (tp.gx + w * 0.5) * FX_ONE
            targetFy = (tp.gy + h * 0.5) * FX_ONE
            targetH = options.targetHeight or 0
            targetLayer = options.targetLayer or 0
        else
            targetFx = tp.fx
            targetFy = tp.fy
            targetH = options.targetHeight ~= nil and options.targetHeight or self:getUnitHeight(targetEid)
            targetLayer = options.targetLayer ~= nil and options.targetLayer or tp.layer
        end
    else
        targetFx = options.targetFx or startFx
        targetFy = options.targetFy or startFy
        targetH = options.targetHeight or 0
        targetLayer = options.targetLayer or 0
    end

    local projEid = world:create()
    local proj = world:add("Projectile", projEid)
    local k = kindId or Combat.PROJ_ARROW
    local spec = PROJ_SPECS[k] or PROJ_SPECS[Combat.PROJ_ARROW]
    local dx = targetFx - startFx
    local dy = targetFy - startFy
    local distTiles = sqrt(dx * dx + dy * dy) / FX_ONE
    local flightTicks = max(spec.highArc and 10 or 4, floor(distTiles * spec.speedTicks + 0.5))
    local targetFz = targetH * FX_ONE

    proj.fx = startFx
    proj.fy = startFy
    proj.fz = startFz
    proj.vfx = floor(dx / flightTicks + 0.5)
    proj.vfy = floor(dy / flightTicks + 0.5)
    proj.vfz = floor((targetFz - startFz + 0.5 * spec.gravity * flightTicks * flightTicks) / flightTicks + 0.5)
    proj.dmg = dmg or 0
    proj.aoe_fx = floor((options.aoe or spec.aoe or 0) * FX_ONE + 0.5)
    proj.kind = k
    proj.age_ticks = 0
    proj.faction = options.faction or self:getEntityFaction(ownerEid)
    proj.layer = targetLayer
    local pFlags = 0
    if options.fire or spec.fire then pFlags = bor(pFlags, PROJ_FLAG_FIRE) end
    if spec.highArc then pFlags = bor(pFlags, PROJ_FLAG_HIGH_ARC) end
    proj.flags = pFlags
    -- Store expected flight duration in pad (uint8_t, capped 255 ticks = 8.5s)
    proj.pad = min(255, flightTicks)
    proj.owner_eid = ownerEid or 0
    proj.target_eid = targetEid or 0

    self.projectilesFired = self.projectilesFired + 1
    return projEid
end

---Searches adjacent elevation-filtered tiles around targetEid and returns best reachable path.
function Combat:findBestMeleeApproach(attackerEid, targetEid)
    local world = self.world
    local nav = self.navSurface
    local pf = self.pathfinder
    if nav == nil or not world:alive(attackerEid) or not world:alive(targetEid) then
        return NULL_HANDLE, 0, -1, -1, 0
    end
    local ap = world.pools.Position:get(attackerEid)
    if ap == nil then
        return NULL_HANDLE, 0, -1, -1, 0
    end
    local fac = self:getEntityFaction(attackerEid)
    local fMask = factionAccessMask(fac)
    local canClimb = Fortifications.canUnitClimb(world, attackerEid)
    local isStruct = world.pools.Structure:has(targetEid)
    local tx, ty, tw, th = Fortifications.getRect(world, targetEid)
    local targetH = isStruct and 0 or self:getUnitHeight(targetEid)

    local goals = {}
    local ww, wh = world.worldW, world.worldH
    for gy = max(0, ty - 1), min(wh - 1, ty + th) do
        for gx = max(0, tx - 1), min(ww - 1, tx + tw) do
            local onBorder = (gx == tx - 1 or gx == tx + tw or gy == ty - 1 or gy == ty + th)
            if onBorder then
                for layer = 0, 1 do
                    if (layer == 0 or canClimb) and nav:isWalkable(gx, gy, layer, fMask) then
                        local candH = nav:getHeight(gx, gy, layer)
                        if isStruct then
                            if layer == 0 and (candH == 0 or canClimb) then
                                goals[#goals + 1] = { gx = gx, gy = gy, layer = 0 }
                            end
                        else
                            if (candH == 0 or canClimb) and abs(candH - targetH) <= Combat.MELEE_HEIGHT_TOLERANCE then
                                goals[#goals + 1] = { gx = gx, gy = gy, layer = layer }
                            end
                        end
                    end
                end
            end
        end
    end

    if #goals == 0 then
        return NULL_HANDLE, 0, -1, -1, 0
    end
    if pf == nil then
        return NULL_HANDLE, 0, goals[1].gx, goals[1].gy, goals[1].layer
    end
    return pf:findPathToGoals(ap.gx, ap.gy, ap.layer, goals, {
        canClimb = canClimb,
        factionMask = fMask,
    })
end


---Finds a walkable tile within firing range of a target (essential when attacking unwalkable structures).
function Combat:findRangedApproachTile(attackerEid, targetEid, effRangeFx, fMask, canClimb)
    local world = self.world
    local nav = self.navSurface
    if nav == nil or not world:alive(attackerEid) or not world:alive(targetEid) then
        return -1, -1, 0
    end
    local ap = world.pools.Position:get(attackerEid)
    local tp = world.pools.Position:get(targetEid)
    if ap == nil or tp == nil then
        return -1, -1, 0
    end
    local isStruct = world.pools.Structure:has(targetEid)
    if not isStruct and nav:isWalkable(tp.gx, tp.gy, tp.layer, fMask) then
        return tp.gx, tp.gy, tp.layer
    end
    local rx, ry, rw, rh = Fortifications.getRect(world, targetEid)
    local rangeTiles = max(1, floor((effRangeFx or (FX_ONE * 4)) / FX_ONE) - 1)
    local ww, wh = world.worldW, world.worldH
    local bestGx, bestGy, bestLayer = -1, -1, 0
    local bestDistSq = 1e18

    -- Search a bounded ring around the target structure for the closest walkable firing tile
    local pad = min(rangeTiles, 6)
    local x0 = max(0, rx - pad)
    local x1 = min(ww - 1, rx + rw - 1 + pad)
    local y0 = max(0, ry - pad)
    local y1 = min(wh - 1, ry + rh - 1 + pad)
    for gy = y0, y1 do
        for gx = x0, x1 do
            local inside = gx >= rx and gx < rx + rw and gy >= ry and gy < ry + rh
            if not inside then
                local dToStruct = distTilePointToRect(gx + 0.5, gy + 0.5, rx, ry, rw, rh)
                if dToStruct <= rangeTiles + 0.5 then
                    local layer = 0
                    local ok = nav:isWalkable(gx, gy, 0, fMask)
                    if not ok and canClimb and nav:isWalkable(gx, gy, 1, fMask) then
                        ok = true
                        layer = 1
                    end
                    if ok then
                        local dx = gx - ap.gx
                        local dy = gy - ap.gy
                        local d2 = dx * dx + dy * dy
                        if d2 < bestDistSq then
                            bestDistSq = d2
                            bestGx, bestGy, bestLayer = gx, gy, layer
                        end
                    end
                end
            end
        end
    end
    return bestGx, bestGy, bestLayer
end

function Combat:findNearestHostile(attackerEid)
    local world = self.world
    local c = world.pools.Combat:get(attackerEid)
    local ap = world.pools.Position:get(attackerEid)
    if c == nil or ap == nil then
        return 0
    end
    local fac = self:getEntityFaction(attackerEid)
    local isRanged = band(c.flags, COMBAT_FLAG_RANGED) ~= 0
    local ah = self:getUnitHeight(attackerEid)
    local aggroTiles = c.aggro_fx / FX_ONE
    if c.stance == Combat.STANCE_STAND_GROUND then
        aggroTiles = (c.range_fx / FX_ONE) + (isRanged and min(6, floor(ah / 12)) or 0)
    elseif isRanged then
        aggroTiles = aggroTiles + min(6, floor(ah / 12))
    end
    if aggroTiles <= 0 then
        return 0
    end

    local scanCells = ceil(aggroTiles / 4) + 1
    local acx = rshift(ap.gx, HASH_CELL_SHIFT)
    local acy = rshift(ap.gy, HASH_CELL_SHIFT)
    local h = self.hash
    local head = h.headEid
    local nxt = h.nextEid
    local posPool = world.pools.Position
    local uPool = world.pools.Unit
    local skipEid = (c.unreachable_ticks > 0) and c.unreachable_eid or 0
    local bestEid = 0
    local bestDistSq = 1e18

    for cy = max(0, acy - scanCells), min(h.hashH - 1, acy + scanCells) do
        local rowOff = cy * h.hashW
        for cx = max(0, acx - scanCells), min(h.hashW - 1, acx + scanCells) do
            local cur = head[rowOff + cx]
            local guard = 0
            while cur ~= 0 and guard < 4096 do
                guard = guard + 1
                if cur ~= attackerEid and cur ~= skipEid and world:alive(cur) then
                    local tu = uPool:get(cur)
                    if tu ~= nil and isHostile(fac, tu.faction) then
                        local tp = posPool:get(cur)
                        if tp ~= nil then
                            local dx = (tp.fx - ap.fx) / FX_ONE
                            local dy = (tp.fy - ap.fy) / FX_ONE
                            local d2 = dx * dx + dy * dy
                            local th = self:getUnitHeight(cur)
                            local maxRange = aggroTiles
                            if c.stance == Combat.STANCE_STAND_GROUND and isRanged then
                                maxRange = max(1, c.range_fx / FX_ONE + Combat.getElevationRangeBonus(ah, th))
                            end
                            if d2 <= maxRange * maxRange and (d2 < bestDistSq or (d2 == bestDistSq and cur < bestEid)) then
                                if isRanged or self:canMeleeReach(attackerEid, cur) or Fortifications.canUnitClimb(world, attackerEid) then
                                    bestDistSq = d2
                                    bestEid = cur
                                end
                            end
                        end
                    end
                end
                cur = nxt[band(cur, SLOT_MASK)]
            end
        end
    end

    return bestEid
end

local function stepProjectiles(self)
    local world = self.world
    local projPool = world.pools.Projectile
    local posPool = world.pools.Position
    local unitPool = world.pools.Unit
    local structPool = world.pools.Structure
    local toImpact = {}

    for i = 0, projPool.count - 1 do
        local peid = projPool.denseToEid[i]
        if world:alive(peid) then
            local p = projPool.data[i]
            local spec = PROJ_SPECS[p.kind] or PROJ_SPECS[Combat.PROJ_ARROW]
            p.age_ticks = p.age_ticks + 1
            p.fx = p.fx + p.vfx
            p.fy = p.fy + p.vfy
            p.fz = p.fz + p.vfz - floor(0.5 * spec.gravity)
            p.vfz = p.vfz - spec.gravity

            local flightLimit = (p.pad > 0) and p.pad or 90
            if p.age_ticks >= flightLimit or p.fz <= 0 then
                toImpact[#toImpact + 1] = peid
            end
        end
    end

    for k = 1, #toImpact do
        local peid = toImpact[k]
        if world:alive(peid) then
            local p = projPool:get(peid)
            local gx = floor(p.fx / FX_ONE)
            local gy = floor(p.fy / FX_ONE)
            local dmg = p.dmg
            local aoe = p.aoe_fx / FX_ONE
            local owner = p.owner_eid
            local target = p.target_eid
            local fac = p.faction
            local layer = p.layer
            local isFire = band(p.flags, PROJ_FLAG_FIRE) ~= 0
            local originH = 0
            if owner ~= 0 and world:alive(owner) then
                originH = self:getUnitHeight(owner)
            end
            local structMult = 1.0
            if owner ~= 0 and world:alive(owner) then
                local oc = world.pools.Combat:get(owner)
                local odef = oc and Units.getById(oc.unit_type_id) or nil
                if odef and odef.structureDamageMultiplier then
                    structMult = odef.structureDamageMultiplier
                end
            end

            -- Snapshot projectile coordinates before destroying projectile entity
            local impFx, impFy, impFz = p.fx, p.fy, max(0, p.fz)
            world:destroy(peid)
            self.projectilesImpacted = self.projectilesImpacted + 1

            if isFire and self.fortifications then
                self.fortifications:ignitePitchDitch(gx, gy)
            end

            if aoe > 0 then
                -- Artillery AoE splash damage across both hostile units and structures
                local aoeSq = aoe * aoe
                local hitUnits = {}
                for i = 0, unitPool.count - 1 do
                    local uid = unitPool.denseToEid[i]
                    if world:alive(uid) and isHostile(fac, unitPool.data[i].faction) then
                        local up = posPool:get(uid)
                        if up ~= nil then
                            local dx = (up.fx - impFx) / FX_ONE
                            local dy = (up.fy - impFy) / FX_ONE
                            if dx * dx + dy * dy <= aoeSq then
                                hitUnits[#hitUnits + 1] = uid
                            end
                        end
                    end
                end
                for i = 1, #hitUnits do
                    self:applyDamage(hitUnits[i], dmg, owner, { isRanged = true, originHeight = originH })
                end

                local hitStructs = {}
                for i = 0, structPool.count - 1 do
                    local sid = structPool.denseToEid[i]
                    if world:alive(sid) and isHostile(fac, structPool.data[i].faction) then
                        local sx, sy, sw, sh = Fortifications.getRect(world, sid)
                        if distTilePointToRect(impFx / FX_ONE, impFy / FX_ONE, sx, sy, sw, sh) <= aoe then
                            hitStructs[#hitStructs + 1] = sid
                        end
                    end
                end
                for i = 1, #hitStructs do
                    if world:alive(hitStructs[i]) then
                        self:applyDamage(hitStructs[i], dmg, owner, { isRanged = true, structureMult = structMult })
                    end
                end
            else
                -- Single-target layer-aware arrow/bolt hit
                local hitEid = 0
                if target ~= 0 and world:alive(target) then
                    hitEid = target
                else
                    local bestD2 = 0.85 * 0.85
                    for i = 0, unitPool.count - 1 do
                        local uid = unitPool.denseToEid[i]
                        if world:alive(uid) and isHostile(fac, unitPool.data[i].faction) then
                            local up = posPool:get(uid)
                            if up ~= nil and up.layer == layer then
                                local dx = (up.fx - impFx) / FX_ONE
                                local dy = (up.fy - impFy) / FX_ONE
                                local d2 = dx * dx + dy * dy
                                if d2 <= bestD2 then
                                    bestD2 = d2
                                    hitEid = uid
                                end
                            end
                        end
                    end
                end
                if hitEid ~= 0 then
                    local th = world.pools.Structure:has(hitEid) and 0 or self:getUnitHeight(hitEid)
                    self:applyDamage(hitEid, dmg, owner, {
                        isRanged = true,
                        originHeight = originH,
                        targetHeight = th,
                        structureMult = structMult,
                        impactFz = impFz,
                    })
                end
            end
        end
    end
end

local function stepCombatants(self)
    local world = self.world
    local cPool = world.pools.Combat
    local posPool = world.pools.Position
    local motPool = world.pools.Motion

    -- Snapshot living combatants so lethal strikes never skip elements after swap-remove.
    local count = cPool.count
    local eids = {}
    for i = 0, count - 1 do
        eids[i + 1] = cPool.denseToEid[i]
    end

    for i = 1, count do
        local eid = eids[i]
        if world:alive(eid) then
            local c = cPool:get(eid)
            local pos = posPool:get(eid)
            local mot = motPool:get(eid)
            if c ~= nil and pos ~= nil then
                if c.timer_ticks > 0 then
                    c.timer_ticks = c.timer_ticks - 1
                end
                if c.unreachable_ticks > 0 then
                    c.unreachable_ticks = c.unreachable_ticks - 1
                    if c.unreachable_ticks == 0 then
                        c.unreachable_eid = 0
                    end
                end

                local udef = Units.getById(c.unit_type_id)
                local canAttack = (udef == nil or udef.canAttack ~= false)
                    and (c.melee_dmg > 0 or c.ranged_dmg > 0)
                local isDockedTower = band(c.flags, COMBAT_FLAG_DOCKED) ~= 0

                if canAttack and not isDockedTower then
                    local target = c.target_eid
                    if target ~= 0 and (not world:alive(target) or (c.unreachable_ticks > 0 and target == c.unreachable_eid)) then
                        c.target_eid = 0
                        target = 0
                    end

                    -- Auto-acquire hostile if idle
                    if target == 0 then
                        target = self:findNearestHostile(eid)
                        c.target_eid = target
                    end

                    if target ~= 0 and world:alive(target) then
                        local tp = posPool:get(target)
                        local isStruct = world.pools.Structure:has(target)
                        if tp ~= nil then
                            local dx, dy
                            if isStruct then
                                local rx, ry, rw, rh = Fortifications.getRect(world, target)
                                local dist = distTilePointToRect(pos.fx / FX_ONE, pos.fy / FX_ONE, rx, ry, rw, rh)
                                dx = dist * FX_ONE
                                dy = 0
                            else
                                dx = tp.fx - pos.fx
                                dy = tp.fy - pos.fy
                            end
                            local distFx = sqrt(dx * dx + dy * dy)
                            local isRanged = band(c.flags, COMBAT_FLAG_RANGED) ~= 0 and c.ranged_dmg > 0
                            local effRangeFx = self:getEffectiveRangeFx(eid, target)
                            local meleeReach = self:canMeleeReach(eid, target)
                            local meleeRangeFx = (isStruct and not isRanged) and (max(FX_ONE * 1.8, c.range_fx)) or (FX_ONE * 1.8)

                            -- Melee strike only when vertically reachable (fallback to ranged fire when separated vertically!)
                            if c.melee_dmg > 0 and distFx <= meleeRangeFx and meleeReach then
                                if c.timer_ticks == 0 then
                                    c.timer_ticks = max(1, c.cooldown_ticks)
                                    local mult = (udef and udef.structureDamageMultiplier) or 1.0
                                    local vis = world.pools.Visual:get(eid)
                                    if vis ~= nil then
                                        vis.anim_id = Kinematics.ANIM_ATTACK
                                        vis.frame = 0
                                    end
                                    if self.audio then
                                        self.audio:playFx("swordbasic_01")
                                    end
                                    self:applyDamage(target, c.melee_dmg, eid, {
                                        isRanged = false,
                                        structureMult = isStruct and mult or 1.0,
                                    })
                                end
                            elseif isRanged and distFx <= effRangeFx then
                                if c.timer_ticks == 0 then
                                    c.timer_ticks = max(1, c.cooldown_ticks)
                                    local pKind = Combat.PROJ_ARROW
                                    if band(c.flags, COMBAT_FLAG_FIRE_ARROWS) ~= 0 then
                                        pKind = Combat.PROJ_FIRE_ARROW
                                    elseif udef and udef.projectileType and Combat.PROJ_KIND_BY_NAME[udef.projectileType] then
                                        pKind = Combat.PROJ_KIND_BY_NAME[udef.projectileType]
                                    elseif udef and udef.slug == "Crossbowman" then
                                        pKind = Combat.PROJ_BOLT
                                    end
                                    local vis = world.pools.Visual:get(eid)
                                    if vis ~= nil then
                                        vis.anim_id = Kinematics.ANIM_ATTACK
                                        vis.frame = 0
                                    end
                                    if self.audio then
                                        local cue = (pKind == Combat.PROJ_BOLT) and "cbow_01" or "bowtwang 22k"
                                        self.audio:playFx(cue)
                                    end
                                    self:spawnProjectile(eid, target, pKind, c.ranged_dmg, {
                                        originHeight = self:getUnitHeight(eid),
                                        targetHeight = isStruct and 0 or self:getUnitHeight(target),
                                        targetLayer = isStruct and 0 or tp.layer,
                                    })
                                end
                            elseif c.stance ~= Combat.STANCE_STAND_GROUND and mot ~= nil then
                                -- Pursue or climb ramps toward melee range
                                if not isRanged and not meleeReach then
                                    if mot.state == Kinematics.STATE_BLOCKED then
                                        c.unreachable_eid = target
                                        c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                        c.target_eid = 0
                                    elseif mot.state ~= Kinematics.STATE_MOVING then
                                        local handle, plen, ggx, ggy = self:findBestMeleeApproach(eid, target)
                                        if handle ~= NULL_HANDLE and plen > 0 and self.kinematics then
                                            self.kinematics:assignPath(world, eid, handle, plen, ggx, ggy)
                                        else
                                            -- Cannot reach elevated target (no ramp/ladder) -> 3.0s cooldown drop!
                                            c.unreachable_eid = target
                                            c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                            c.target_eid = 0
                                        end
                                    end
                                elseif isRanged and distFx > effRangeFx then
                                    if mot.state == Kinematics.STATE_BLOCKED then
                                        c.unreachable_eid = target
                                        c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                        c.target_eid = 0
                                    elseif mot.state ~= Kinematics.STATE_MOVING and mot.state ~= Kinematics.STATE_WAITING_PATH
                                        and self.pathfinder and self.kinematics then
                                        local fMask = factionAccessMask(self:getEntityFaction(eid))
                                        local canClimb = Fortifications.canUnitClimb(world, eid)
                                        local ggx, ggy, glayer = self:findRangedApproachTile(eid, target, effRangeFx, fMask, canClimb)
                                        if ggx >= 0 and ggy >= 0 then
                                            if self.pathfinder:enqueue(eid, pos.gx, pos.gy, pos.layer, ggx, ggy, glayer, canClimb, fMask) then
                                                mot.state = Kinematics.STATE_WAITING_PATH
                                                mot.goal_gx = ggx
                                                mot.goal_gy = ggy
                                            else
                                                local handle, plen = self.pathfinder:findPath(pos.gx, pos.gy, pos.layer, ggx, ggy, glayer, {
                                                    canClimb = canClimb,
                                                    factionMask = fMask,
                                                })
                                                if handle ~= NULL_HANDLE and plen > 0 then
                                                    self.kinematics:assignPath(world, eid, handle, plen, ggx, ggy)
                                                end
                                            end
                                        else
                                            c.unreachable_eid = target
                                            c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                            c.target_eid = 0
                                        end
                                    end
                                elseif not isRanged and distFx > meleeRangeFx and mot.state ~= Kinematics.STATE_MOVING then
                                    local handle, plen, ggx, ggy = self:findBestMeleeApproach(eid, target)
                                    if handle ~= NULL_HANDLE and plen > 0 and self.kinematics then
                                        self.kinematics:assignPath(world, eid, handle, plen, ggx, ggy)
                                    else
                                        c.unreachable_eid = target
                                        c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                        c.target_eid = 0
                                    end
                                end
                            elseif not isRanged and not meleeReach and c.stance == Combat.STANCE_STAND_GROUND then
                                c.unreachable_eid = target
                                c.unreachable_ticks = Combat.UNREACHABLE_COOLDOWN_TICKS
                                c.target_eid = 0
                            end
                        end
                    end
                end
            end
        end
    end
end

function Combat:step(_dt, _tick)
    if self.spatial and self.spatial.sync then
        self.spatial:sync()
    end
    self.hash:rebuild(self.world)
    stepProjectiles(self)
    stepCombatants(self)
end

return Combat
