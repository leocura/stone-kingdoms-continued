-- Deterministic 30 Hz FFI Kinematics & Animation State System.
-- Fixed-point 1/1024-tile movement with exact INV_SQRT2 diagonal speed parity,
-- layer & elevation transitions, smooth render interpolation, and zero-allocation
-- scalar pointer views over canonical FFI C-structs (0 B GC churn even on side-exits).

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local PathPoolMod = require("src.sim.path_pool")

local band = bit.band
local bor = bit.bor
local bnot = bit.bnot
local rshift = bit.rshift
local lshift = bit.lshift
local abs = math.abs
local floor = math.floor
local sqrt = math.sqrt

local FX_ONE = FfiDefs.FX_ONE
local FX_HALF = 512
local FX_SHIFT = FfiDefs.FX_SHIFT
local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local NULL_HANDLE = PathPoolMod.NULL_HANDLE
local INV_SQRT2 = 0.7071067811865476

local ACCESS_CLIMB_BRIDGE = FfiDefs.ACCESS_CLIMB_BRIDGE
local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY

local MAX_ANIMS = 4096

-- Verify canonical C-struct offsets once at module load for zero-boxing scalar pointer views.
assert(ffi.sizeof("SK_Position") == 20 and ffi.offsetof("SK_Position", "fx") == 0
    and ffi.offsetof("SK_Position", "fy") == 4 and ffi.offsetof("SK_Position", "gx") == 8
    and ffi.offsetof("SK_Position", "gy") == 10 and ffi.offsetof("SK_Position", "elev_px") == 12
    and ffi.offsetof("SK_Position", "layer") == 14 and ffi.offsetof("SK_Position", "dir") == 15)
assert(ffi.sizeof("SK_Motion") == 24 and ffi.offsetof("SK_Motion", "prev_fx") == 0
    and ffi.offsetof("SK_Motion", "prev_fy") == 4 and ffi.offsetof("SK_Motion", "path_handle") == 8
    and ffi.offsetof("SK_Motion", "path_len") == 12 and ffi.offsetof("SK_Motion", "path_idx") == 14
    and ffi.offsetof("SK_Motion", "speed_fx") == 16 and ffi.offsetof("SK_Motion", "state") == 18
    and ffi.offsetof("SK_Motion", "flags") == 19)
assert(ffi.sizeof("SK_Waypoint") == 6 and ffi.offsetof("SK_Waypoint", "gx") == 0
    and ffi.offsetof("SK_Waypoint", "gy") == 2 and ffi.offsetof("SK_Waypoint", "layer") == 4)
assert(ffi.sizeof("SK_Visual") == 10 and ffi.offsetof("SK_Visual", "anim_id") == 2
    and ffi.offsetof("SK_Visual", "frame") == 4 and ffi.offsetof("SK_Visual", "timer_ticks") == 6)
assert(ffi.sizeof("SK_Unit") == 8 and ffi.offsetof("SK_Unit", "faction") == 2)
assert(ffi.sizeof("SK_Health") == 12 and ffi.offsetof("SK_Health", "faction") == 10)

local Kinematics = {}
Kinematics.__index = Kinematics

-- SK_Motion.state constants
Kinematics.STATE_IDLE = 0
Kinematics.STATE_WAITING_PATH = 1
Kinematics.STATE_MOVING = 2
Kinematics.STATE_ARRIVED = 3
Kinematics.STATE_BLOCKED = 4

-- SK_Motion.flags bitmask
Kinematics.FLAG_CAN_CLIMB = 0x01
Kinematics.FLAG_CLIMBING = 0x02

Kinematics.INV_SQRT2 = INV_SQRT2
Kinematics.MAX_ANIMS = MAX_ANIMS

-- Semantic animation clip IDs registered by default in Kinematics.new()
Kinematics.ANIM_NONE = 0
Kinematics.ANIM_IDLE = 1
Kinematics.ANIM_WALK = 2
Kinematics.ANIM_WORK = 3
Kinematics.ANIM_ATTACK = 4
Kinematics.ANIM_CARRY = 5
Kinematics.ANIM_DIE = 6
Kinematics.ANIM_CAMPFIRE = 7
Kinematics.ANIM_WINDMILL_SAIL = 8
Kinematics.ANIM_OIL_FIRE = 9
Kinematics.ANIM_FLIGHT = 10

-- Maps (sy + 1) * 3 + (sx + 1) to isometric screen compass direction 0..7 matching Animations.DIRECTIONS:
-- { "n", "ne", "e", "se", "s", "sw", "w", "nw" }
local DIR_LUT = ffi.new("uint8_t[9]", { 0, 1, 2, 7, 4, 3, 6, 5, 4 })

local function markChunkDirtyFast(world, cx, cy)
    local cw = world.chunksW
    if cx < 0 or cy < 0 or cx >= cw or cy >= world.chunksH then
        return
    end
    local cidx = cy * cw + cx
    local wordIdx = rshift(cidx, 5)
    local mask = lshift(1, band(cidx, 31))
    local cur = world.dirtyChunks[wordIdx]
    if band(cur, mask) == 0 then
        world.dirtyChunks[wordIdx] = bor(cur, mask)
        world.dirtyChunkCount = world.dirtyChunkCount + 1
    end
end

local function computeIsoDir(dx, dy)
    local sx = (dx > 0) and 2 or ((dx < 0) and 0 or 1)
    local sy = (dy > 0) and 6 or ((dy < 0) and 0 or 3)
    return DIR_LUT[sy + sx]
end

local function ensureWorldViews(self, world)
    if self._viewsWorld == world then
        return self._views
    end
    local posPool = world.pools.Position
    local motPool = world.pools.Motion
    local unitPool = world.pools.Unit
    local healthPool = world.pools.Health
    local visPool = world.pools.Visual
    local views = {
        posPool = posPool,
        posI32 = posPool and ffi.cast("int32_t*", posPool.data) or nil,
        posU16 = posPool and ffi.cast("uint16_t*", posPool.data) or nil,
        posI16 = posPool and ffi.cast("int16_t*", posPool.data) or nil,
        posU8 = posPool and ffi.cast("uint8_t*", posPool.data) or nil,
        motPool = motPool,
        motI32 = motPool and ffi.cast("int32_t*", motPool.data) or nil,
        motU32 = motPool and ffi.cast("uint32_t*", motPool.data) or nil,
        motU16 = motPool and ffi.cast("uint16_t*", motPool.data) or nil,
        motU8 = motPool and ffi.cast("uint8_t*", motPool.data) or nil,
        unitPool = unitPool,
        unitU8 = unitPool and ffi.cast("uint8_t*", unitPool.data) or nil,
        healthPool = healthPool,
        healthU8 = healthPool and ffi.cast("uint8_t*", healthPool.data) or nil,
        visPool = visPool,
        visU16 = visPool and ffi.cast("uint16_t*", visPool.data) or nil,
    }
    self._viewsWorld = world
    self._views = views
    return views
end

local function factionAccessMask(v, eid)
    local faction = 0
    local unitPool = v.unitPool
    if unitPool ~= nil then
        local uIdx = unitPool:denseIndexOf(eid)
        if uIdx ~= nil then
            faction = v.unitU8[uIdx * 8 + 2]
        elseif v.healthPool ~= nil then
            local hIdx = v.healthPool:denseIndexOf(eid)
            if hIdx ~= nil then
                faction = v.healthU8[hIdx * 12 + 10]
            end
        end
    elseif v.healthPool ~= nil then
        local hIdx = v.healthPool:denseIndexOf(eid)
        if hIdx ~= nil then
            faction = v.healthU8[hIdx * 12 + 10]
        end
    end
    if faction >= 2 then
        return ACCESS_AUTO_GATE_ENEMY
    end
    return ACCESS_AUTO_GATE_PLAYER
end

---@param opts? table { navSurface, pathPool, spatial }
---@return table
function Kinematics.new(opts)
    local options = opts or {}
    local pp = options.pathPool
    local relocCap = FfiDefs.CAPACITIES.Motion
    local inst = setmetatable({
        nav = options.navSurface,
        pathPool = pp,
        wpU16 = pp and ffi.cast("uint16_t*", pp.data) or nil,
        wpU8 = pp and ffi.cast("uint8_t*", pp.data) or nil,
        spatial = options.spatial,
        animFrameCounts = ffi.new("uint16_t[?]", MAX_ANIMS),
        animFrameTicks = ffi.new("uint16_t[?]", MAX_ANIMS),
        animLoops = ffi.new("uint8_t[?]", MAX_ANIMS),
        relocEids = ffi.new("uint32_t[?]", relocCap),
        relocCap = relocCap,
        relocCount = 0,
        _viewsWorld = nil,
        _views = nil,
    }, Kinematics)
    inst:registerAnim(Kinematics.ANIM_IDLE, 8, 6, true)
    inst:registerAnim(Kinematics.ANIM_WALK, 16, 2, true)
    inst:registerAnim(Kinematics.ANIM_WORK, 16, 3, true)
    inst:registerAnim(Kinematics.ANIM_ATTACK, 12, 2, true)
    inst:registerAnim(Kinematics.ANIM_CARRY, 16, 2, true)
    inst:registerAnim(Kinematics.ANIM_DIE, 12, 3, false)
    inst:registerAnim(Kinematics.ANIM_CAMPFIRE, 19, 3, true)
    inst:registerAnim(Kinematics.ANIM_WINDMILL_SAIL, 16, 3, true)
    inst:registerAnim(Kinematics.ANIM_OIL_FIRE, 16, 3, true)
    inst:registerAnim(Kinematics.ANIM_FLIGHT, 16, 2, true)
    return inst
end

---Registers animation clip playback parameters for an integer SK_Visual.anim_id.
function Kinematics:registerAnim(animId, frameCount, ticksPerFrame, looping)
    if animId <= 0 or animId >= MAX_ANIMS then
        return false
    end
    self.animFrameCounts[animId] = frameCount > 0 and frameCount or 1
    self.animFrameTicks[animId] = ticksPerFrame > 0 and ticksPerFrame or 1
    self.animLoops[animId] = (looping ~= false) and 1 or 0
    return true
end

---Assigns a path handle to an entity's SK_Motion component (freeing any previous handle).
function Kinematics:assignPath(world, eid, handle, pathLen, goalGx, goalGy)
    local mot = world:get("Motion", eid)
    if not mot then
        return false
    end
    if self.pathPool and mot.path_handle ~= NULL_HANDLE and mot.path_handle ~= handle then
        self.pathPool:free(mot.path_handle)
    end
    mot.path_handle = handle
    mot.path_len = pathLen
    mot.path_idx = (pathLen > 1) and 1 or 0
    mot.goal_gx = goalGx or 0
    mot.goal_gy = goalGy or 0
    if handle == NULL_HANDLE or pathLen == 0 then
        mot.state = Kinematics.STATE_BLOCKED
    elseif pathLen == 1 then
        mot.state = Kinematics.STATE_ARRIVED
    else
        mot.state = Kinematics.STATE_MOVING
    end
    return true
end

-- Single-step fixed-point movement update using zero-boxing primitive FFI pointer views.
local function advanceMoverStep(self, world, v, eid, pIdx, mIdx, stepBudget)
    local p5 = pIdx * 5
    local p10 = pIdx * 10
    local p20 = pIdx * 20
    local m6 = mIdx * 6
    local m12 = mIdx * 12
    local m24 = mIdx * 24

    local posI32 = v.posI32
    local posU16 = v.posU16
    local posI16 = v.posI16
    local posU8 = v.posU8
    local motI32 = v.motI32
    local motU32 = v.motU32
    local motU16 = v.motU16
    local motU8 = v.motU8

    local fx = posI32[p5]
    local fy = posI32[p5 + 1]
    motI32[m6] = fx
    motI32[m6 + 1] = fy

    if motU8[m24 + 18] ~= Kinematics.STATE_MOVING then
        motU8[m24 + 19] = band(motU8[m24 + 19], bnot(Kinematics.FLAG_CLIMBING))
        return
    end

    local pathPool = self.pathPool
    local handle = motU32[m6 + 2]
    local wpBase = pathPool and pathPool:getOffset(handle) or nil
    if wpBase == nil then
        motU32[m6 + 2] = NULL_HANDLE
        motU16[m12 + 6] = 0
        motU16[m12 + 7] = 0
        motU8[m24 + 18] = Kinematics.STATE_IDLE
        motU8[m24 + 19] = band(motU8[m24 + 19], bnot(Kinematics.FLAG_CLIMBING))
        return
    end

    local pIdxW = motU16[m12 + 7]
    local pathLen = motU16[m12 + 6]
    if pIdxW >= pathLen then
        motU8[m24 + 18] = Kinematics.STATE_ARRIVED
        motU8[m24 + 19] = band(motU8[m24 + 19], bnot(Kinematics.FLAG_CLIMBING))
        return
    end

    local wi = wpBase + pIdxW
    local wpGx = self.wpU16[wi * 3]
    local wpGy = self.wpU16[wi * 3 + 1]
    local wpLayer = self.wpU8[wi * 6 + 4]
    local targetFx = wpGx * FX_ONE + FX_HALF
    local targetFy = wpGy * FX_ONE + FX_HALF
    local dx = targetFx - fx
    local dy = targetFy - fy
    local nav = self.nav

    if dx == 0 and dy == 0 then
        posU8[p20 + 14] = wpLayer
        if nav ~= nil then
            local ci = posU16[p10 + 5] * nav.worldW + posU16[p10 + 4]
            posI16[p10 + 6] = (wpLayer == 1) and nav.cellsU16[ci * 3 + 2] or nav.cellsU16[ci * 3 + 1]
        end
        motU16[m12 + 7] = pIdxW + 1
        if pIdxW + 1 >= pathLen then
            motU8[m24 + 18] = Kinematics.STATE_ARRIVED
        end
        return
    end

    posU8[p20 + 15] = computeIsoDir(dx, dy)
    local nextFx, nextFy, reached
    local adx = abs(dx)
    local ady = abs(dy)
    if ady == 0 then
        if adx <= stepBudget then
            nextFx, nextFy, reached = targetFx, targetFy, true
        else
            nextFx, nextFy, reached = fx + ((dx > 0) and stepBudget or -stepBudget), fy, false
        end
    elseif adx == 0 then
        if ady <= stepBudget then
            nextFx, nextFy, reached = targetFx, targetFy, true
        else
            nextFx, nextFy, reached = fx, fy + ((dy > 0) and stepBudget or -stepBudget), false
        end
    elseif adx == ady then
        -- Exact INV_SQRT2 45-degree diagonal speed parity.
        local dStep = floor(stepBudget * INV_SQRT2 + 0.5)
        if dStep <= 0 then dStep = 1 end
        if adx <= dStep then
            nextFx, nextFy, reached = targetFx, targetFy, true
        else
            nextFx = fx + ((dx > 0) and dStep or -dStep)
            nextFy = fy + ((dy > 0) and dStep or -dStep)
            reached = false
        end
    else
        local dist = sqrt(dx * dx + dy * dy)
        if dist <= stepBudget then
            nextFx, nextFy, reached = targetFx, targetFy, true
        else
            local invD = stepBudget / dist
            nextFx = fx + floor(dx * invD + 0.5)
            nextFy = fy + floor(dy * invD + 0.5)
            reached = false
        end
    end

    local gx = posU16[p10 + 4]
    local gy = posU16[p10 + 5]
    local newGx = rshift(nextFx, FX_SHIFT)
    local newGy = rshift(nextFy, FX_SHIFT)
    local climbed = false

    if newGx ~= gx or newGy ~= gy then
        local layer = posU8[p20 + 14]
        local nextLayer = (newGx == wpGx and newGy == wpGy) and wpLayer or layer
        if nav ~= nil then
            local canClimb = band(motU8[m24 + 19], Kinematics.FLAG_CAN_CLIMB) ~= 0
            local fMask = factionAccessMask(v, eid)
            if not nav:canStep(gx, gy, layer, newGx, newGy, nextLayer, canClimb, fMask) then
                if not nav:canStep(gx, gy, layer, newGx, newGy, wpLayer, canClimb, fMask) then
                    motU8[m24 + 18] = Kinematics.STATE_BLOCKED
                    return
                end
                nextLayer = wpLayer
            end
            local ww = nav.worldW
            local nci = newGy * ww + newGx
            local oci = gy * ww + gx
            local prevH = (layer == 1) and nav.cellsU16[oci * 3 + 2] or nav.cellsU16[oci * 3 + 1]
            local nextH = (nextLayer == 1) and nav.cellsU16[nci * 3 + 2] or nav.cellsU16[nci * 3 + 1]
            if abs(nextH - prevH) >= 8 or band(nav.cellsU8[nci * 6 + 1], ACCESS_CLIMB_BRIDGE) ~= 0 then
                climbed = true
            end
            posI16[p10 + 6] = nextH
        end
        posU16[p10 + 4] = newGx
        posU16[p10 + 5] = newGy
        posU8[p20 + 14] = nextLayer
        if self.spatial ~= nil and self.relocCount < self.relocCap then
            self.relocEids[self.relocCount] = eid
            self.relocCount = self.relocCount + 1
        end
    end

    posI32[p5] = nextFx
    posI32[p5 + 1] = nextFy
    if nextFx ~= fx or nextFy ~= fy or newGx ~= gx or newGy ~= gy then
        local oldCx, oldCy = rshift(gx, CHUNK_SHIFT), rshift(gy, CHUNK_SHIFT)
        markChunkDirtyFast(world, oldCx, oldCy)
        local newCx, newCy = rshift(newGx, CHUNK_SHIFT), rshift(newGy, CHUNK_SHIFT)
        if newCx ~= oldCx or newCy ~= oldCy then
            markChunkDirtyFast(world, newCx, newCy)
        end
    end

    if reached then
        posU8[p20 + 14] = wpLayer
        if nav ~= nil then
            local ci = newGy * nav.worldW + newGx
            posI16[p10 + 6] = (wpLayer == 1) and nav.cellsU16[ci * 3 + 2] or nav.cellsU16[ci * 3 + 1]
        end
        motU16[m12 + 7] = pIdxW + 1
        if pIdxW + 1 >= pathLen then
            motU8[m24 + 18] = Kinematics.STATE_ARRIVED
        end
    end

    if climbed then
        motU8[m24 + 19] = bor(motU8[m24 + 19], Kinematics.FLAG_CLIMBING)
    else
        motU8[m24 + 19] = band(motU8[m24 + 19], bnot(Kinematics.FLAG_CLIMBING))
    end
    local visPool = v.visPool
    if visPool ~= nil then
        local vIdx = visPool:denseIndexOf(eid)
        if vIdx ~= nil then
            local v5 = vIdx * 5
            local curAid = v.visU16[v5 + 1]
            if motU8[m24 + 18] == Kinematics.STATE_MOVING then
                if curAid == 0 or curAid == Kinematics.ANIM_IDLE or curAid == Kinematics.ANIM_WORK or curAid == Kinematics.ANIM_ATTACK then
                    v.visU16[v5 + 1] = Kinematics.ANIM_WALK
                    v.visU16[v5 + 2] = 0
                    v.visU16[v5 + 3] = 0
                end
            elseif curAid == Kinematics.ANIM_WALK or curAid == Kinematics.ANIM_CARRY then
                v.visU16[v5 + 1] = Kinematics.ANIM_IDLE
                v.visU16[v5 + 2] = 0
                v.visU16[v5 + 3] = 0
            end
        end
    end
end

---Advances all SK_Motion and animated SK_Visual components by one fixed simulation tick.
---@param world table FFI ECS World
---@param dt number Fixed simulation delta (1/30 s)
function Kinematics:step(world, dt)
    local v = ensureWorldViews(self, world)
    local motPool = v.motPool
    local posPool = v.posPool

    if motPool ~= nil and posPool ~= nil then
        self.relocCount = 0
        local count = motPool.count
        local eids = motPool.denseToEid
        local motU16 = v.motU16
        for i = 0, count - 1 do
            local eid = eids[i]
            local pIdx = posPool:denseIndexOf(eid)
            if pIdx ~= nil then
                local stepBudget = floor(motU16[i * 12 + 8] * dt + 0.5)
                if stepBudget < 0 then
                    stepBudget = 0
                end
                advanceMoverStep(self, world, v, eid, pIdx, i, stepBudget)
            end
        end
        local spatial = self.spatial
        if spatial ~= nil then
            local rCount = self.relocCount
            local rEids = self.relocEids
            for k = 0, rCount - 1 do
                spatial:linkEntity(rEids[k])
            end
        end
    end

    -- Zero-allocation SK_Visual AnimState frame progression via scalar uint16_t view.
    local visPool = v.visPool
    if visPool ~= nil then
        local vCount = visPool.count
        local visU16 = v.visU16
        local visEids = visPool.denseToEid
        local posU16 = v.posU16
        local fCounts = self.animFrameCounts
        local fTicks = self.animFrameTicks
        local loops = self.animLoops
        for i = 0, vCount - 1 do
            local v5 = i * 5
            local aid = visU16[v5 + 1]
            if aid > 0 and aid < MAX_ANIMS then
                local fc = fCounts[aid]
                if fc > 0 then
                    local t = visU16[v5 + 3] + 1
                    local tpf = fTicks[aid]
                    if t >= tpf then
                        visU16[v5 + 3] = 0
                        local oldFrame = visU16[v5 + 2]
                        local nextFrame = oldFrame + 1
                        if nextFrame >= fc then
                            nextFrame = (loops[aid] ~= 0) and 0 or (fc - 1)
                        end
                        if nextFrame ~= oldFrame then
                            visU16[v5 + 2] = nextFrame
                            if posPool ~= nil then
                                local pIdx = posPool:denseIndexOf(visEids[i])
                                if pIdx ~= nil then
                                    local p10 = pIdx * 10
                                    markChunkDirtyFast(world, rshift(posU16[p10 + 4], CHUNK_SHIFT), rshift(posU16[p10 + 5], CHUNK_SHIFT))
                                end
                            end
                        end
                    else
                        visU16[v5 + 3] = t
                    end
                end
            end
        end
    end
end

---Computes smoothly interpolated render coordinates in fixed-point and tile space.
---@param pos ffi.cdata* SK_Position
---@param mot ffi.cdata*|nil SK_Motion
---@param alpha number Interpolation factor in [0, 1]
---@return number interpFx, number interpFy, number tileX, number tileY
function Kinematics.getInterpolatedPos(pos, mot, alpha)
    if mot == nil then
        return pos.fx, pos.fy, pos.fx / FX_ONE, pos.fy / FX_ONE
    end
    local a = alpha or 0
    local ifx = mot.prev_fx + (pos.fx - mot.prev_fx) * a
    local ify = mot.prev_fy + (pos.fy - mot.prev_fy) * a
    return ifx, ify, ifx / FX_ONE, ify / FX_ONE
end

Kinematics.computeIsoDir = computeIsoDir

return Kinematics