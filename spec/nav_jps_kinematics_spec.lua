-- Phase 3 specs: DerivedNavSystem (zero imperative undo), PathPool & LRU PathCache,
-- pure-FFI two-layer JPS PathfindingSystem, and fixed-point KinematicsSystem.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local bit = require("bit")
local band = bit.band

local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local World = require("src.ecs.world")
local Clock = require("src.core.clock")
local FfiDefs = require("src.ecs.ffi_defs")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local Pathfinder = require("src.sim.pathfinder")
local Kinematics = require("src.sim.kinematics")
local Prefabs = require("src.data.prefabs")
local Config = require("src.terrain.TerrainConfig")
local Units = require("src.data.units")

local globalsLeaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsLeaked[#globalsLeaked + 1] = k
    end
end

local function makeFlatWorld(chunksW, chunksH, maxEntities)
    local world = World.new({
        chunksW = chunksW or 2,
        chunksH = chunksH or 2,
        maxEntities = maxEntities or 4096,
    })
    local view = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    local nav = NavSurface.new(world, view)
    local pp = PathPool.new(16384)
    local pf = Pathfinder.new(nav, pp, { maxCacheEntries = 64, maxCacheLen = 64 })
    local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
    spatial:rebuildAll()
    nav:rebuildAll(spatial)
    world:clearDirtyTiles()
    world:clearDirtyChunks()
    return world, view, spatial, nav, pp, pf, kin
end

local function spawnStructure(world, slug, gx, gy, opts)
    local o = opts or {}
    local def = Prefabs.getBySlug(slug)
    assert.is_not_nil(def, "unknown prefab " .. tostring(slug))
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx, pos.gy = gx, gy
    pos.fx, pos.fy = gx * FfiDefs.FX_ONE + 512, gy * FfiDefs.FX_ONE + 512
    local st = world:add("Structure", eid)
    st.prefab_id = def.id
    st.faction = o.faction or 1
    local fw = o.w or def.w or 1
    local fh = o.h or def.h or 1
    if fw > 1 or fh > 1 then
        local fp = world:add("Footprint", eid)
        fp.w, fp.h = fw, fh
    end
    if def.isGate or def.isDrawbridge or def.isRampart or o.withFort then
        local fort = world:add("Fortification", eid)
        fort.prefab_id = def.id
        fort.walk_height = o.walkHeight or def.walkHeight or 0
        fort.entry_height = o.entryHeight or def.entryHeight or 0
        fort.overpass_height = o.overpassHeight or def.overpassHeight or 0
        fort.gate_mode = o.gateMode or NavSurface.GATE_MODE_AUTO
        fort.gate_open = (o.gateOpen == nil) and 1 or o.gateOpen
        fort.owner_faction = o.faction or 1
        fort.inner_dir = o.innerDir or 0
        fort.flags = o.fortFlags or 0
    end
    world:markRectDirty(gx, gy, fw, fh)
    return eid, fw, fh
end

local function spawnMover(world, gx, gy, opts)
    local o = opts or {}
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx, pos.gy = gx, gy
    pos.fx, pos.fy = gx * FfiDefs.FX_ONE + 512, gy * FfiDefs.FX_ONE + 512
    pos.layer = o.layer or 0
    local mot = world:add("Motion", eid)
    mot.prev_fx, mot.prev_fy = pos.fx, pos.fy
    mot.speed_fx = o.speedFx or Units.DEFAULT_STRAIGHT_SPEED_FX
    mot.flags = (o.canClimb == false) and 0 or Kinematics.FLAG_CAN_CLIMB
    local u = world:add("Unit", eid)
    u.faction = o.faction or 1
    local vis = world:add("Visual", eid)
    vis.anim_id = o.animId or 0
    return eid, pos, mot, vis
end

describe("DerivedNavSystem (Pure Dirty-Tile Two-Layer Projection)", function()
    it("causes zero _G mutations when requiring all Phase 3 sim modules", function()
        assert.are.same({}, globalsLeaked)
    end)

    it("derives drawbridge-over-moat walkability purely from surviving entities with zero undo hooks", function()
        local world, _, spatial, nav = makeFlatWorld(1, 1, 1024)
        local initialVer = nav:getVersion()

        -- 1. Place Moat (3x3) -> blocked with ACCESS_MOAT
        spawnStructure(world, "Moat", 10, 10, { w = 3, h = 3 })
        spatial:rebuildAll()
        nav:sync(spatial)
        world:clearDirtyTiles()
        assert.are.equal(0, nav:getCell(11, 11).walkable0)
        assert.is_true(band(nav:getCell(11, 11).access_flags, FfiDefs.ACCESS_MOAT) ~= 0)
        assert.is_true(nav:getVersion() > initialVer)

        -- 2. Place lowered Drawbridge directly over the Moat -> walkable ground
        local bridgeEid = spawnStructure(world, "DrawbridgeEast", 10, 10, { gateOpen = 1 })
        spatial:rebuildAll()
        nav:sync(spatial)
        world:clearDirtyTiles()
        assert.are.equal(1, nav:getCell(11, 11).walkable0)
        assert.is_true(band(nav:getCell(11, 11).access_flags, FfiDefs.ACCESS_WALKABLE) ~= 0)
        assert.are.equal(0, band(nav:getCell(11, 11).access_flags, FfiDefs.ACCESS_MOAT))

        -- 3. Raise Drawbridge -> blocked with ACCESS_MOAT again
        world:get("Fortification", bridgeEid).gate_open = 0
        world:markRectDirty(10, 10, 3, 3)
        nav:sync(spatial)
        world:clearDirtyTiles()
        assert.are.equal(0, nav:getCell(11, 11).walkable0)
        assert.is_true(band(nav:getCell(11, 11).access_flags, FfiDefs.ACCESS_MOAT) ~= 0)

        -- 4. Lower again, then destroy Drawbridge without ANY revert hook -> surviving Moat re-exposed!
        world:get("Fortification", bridgeEid).gate_open = 1
        world:markRectDirty(10, 10, 3, 3)
        nav:sync(spatial)
        world:clearDirtyTiles()
        assert.are.equal(1, nav:getCell(11, 11).walkable0)

        world:destroy(bridgeEid)
        world:markRectDirty(10, 10, 3, 3)
        spatial:rebuildAll()
        nav:sync(spatial)
        world:clearDirtyTiles()
        assert.are.equal(0, nav:getCell(11, 11).walkable0)
        assert.is_true(band(nav:getCell(11, 11).access_flags, FfiDefs.ACCESS_MOAT) ~= 0)
    end)

    it("enforces flora, stump, shrub, and deposit walkability rules", function()
        local world, _, spatial, nav = makeFlatWorld(1, 1, 1024)
        local treeSpecies = Prefabs.FLORA_REGISTRY:requireId("OakTree")
        local shrubSpecies = Prefabs.FLORA_REGISTRY:requireId("Shrub")
        local rockKind = Prefabs.DEPOSIT_REGISTRY:requireId("rock_1x1")
        local stoneKind = Prefabs.DEPOSIT_REGISTRY:requireId("stone")

        local tree = world:create()
        local tp = world:add("Position", tree); tp.gx, tp.gy = 5, 5
        local tf = world:add("Flora", tree); tf.species, tf.stage = treeSpecies, 4

        local shrub = world:create()
        local sp = world:add("Position", shrub); sp.gx, sp.gy = 6, 5
        local sf = world:add("Flora", shrub); sf.species, sf.stage = shrubSpecies, 1

        local rock = world:create()
        local rp = world:add("Position", rock); rp.gx, rp.gy = 7, 5
        world:add("Deposit", rock).kind = rockKind

        local stone = world:create()
        local stp = world:add("Position", stone); stp.gx, stp.gy = 8, 5
        world:add("Deposit", stone).kind = stoneKind

        world:markRectDirty(5, 5, 4, 1)
        spatial:rebuildAll()
        nav:sync(spatial)
        assert.are.equal(0, nav:getCell(5, 5).walkable0)
        assert.are.equal(1, nav:getCell(6, 5).walkable0)
        assert.are.equal(0, nav:getCell(7, 5).walkable0)
        assert.are.equal(1, nav:getCell(8, 5).walkable0)

        -- Felling tree to stump (stage 0) restores walkability via dirty-tile recompute.
        tf.stage = 0
        world:markTileDirty(5, 5)
        nav:sync(spatial)
        assert.are.equal(1, nav:getCell(5, 5).walkable0)
    end)
end)

describe("Two-Layer Gatehouse Pathing, Climb Profiles, Cache & Multi-Goal JPS", function()
    it("supports simultaneous roof overpass crossing over a locked_closed gatehouse", function()
        local world, _, spatial, nav, pp, pf = makeFlatWorld(1, 1, 1024)

        -- Horizontal wall-barrier spanning x=0..31 at y=10..14 with a 5x5 StoneGateSouth at x=12, y=10
        -- (wall connects along x; ground arch passage cuts north-south along y at x=13..15)
        for x = 0, 11 do
            spawnStructure(world, "StoneWall", x, 12)
        end
        for x = 17, 31 do
            spawnStructure(world, "StoneWall", x, 12)
        end
        spawnStructure(world, "StoneGateSouth", 12, 10, {
            gateMode = NavSurface.GATE_MODE_LOCKED_CLOSED,
            gateOpen = 0,
            faction = 1,
        })
        -- Attach stairs onto western wall at (10, 11) and eastern wall at (18, 11)
        spawnStructure(world, "StoneStairs", 10, 11)
        spawnStructure(world, "StoneStairs", 18, 11)
        spatial:rebuildAll()
        nav:rebuildAll(spatial)
        world:clearDirtyTiles()

        -- 1. Ground path through locked_closed gatehouse is blocked for BOTH player and enemy.
        local hP, lenP = pf:findPath(14, 7, 0, 14, 17, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        assert.are.equal(PathPool.NULL_HANDLE, hP)
        assert.are.equal(0, lenP)

        local hE, lenE = pf:findPath(14, 7, 0, 14, 17, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.are.equal(PathPool.NULL_HANDLE, hE)
        assert.are.equal(0, lenE)

        -- 2. Simultaneously, climbing units cross the gatehouse roof (layer 1, overpass_height1 = 48)!
        local hTop, lenTop, fromCache = pf:findPath(10, 12, 0, 18, 12, 0, { canClimb = true, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        assert.is_false(fromCache)
        assert.is_true(hTop ~= PathPool.NULL_HANDLE)
        assert.is_true(lenTop >= 3)

        local sawOverpassLayer1 = false
        for i = 0, lenTop - 1 do
            local wp = pp:getWaypoint(hTop, i)
            if wp.layer == 1 and wp.gx >= 12 and wp.gx <= 16 and wp.gy >= 10 and wp.gy <= 14 then
                sawOverpassLayer1 = true
            end
        end
        assert.is_true(sawOverpassLayer1)

        -- 3. Repeat identical query hits LRU PathCache BEFORE running JPS (0 expansions).
        local prevSearches = pf.searchesRun
        local hCached, lenCached, hit = pf:findPath(10, 12, 0, 18, 12, 0, { canClimb = true, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        assert.is_true(hit)
        assert.are.equal(lenTop, lenCached)
        assert.are.equal(prevSearches, pf.searchesRun)
        assert.are.equal(0, pf.lastExpansions)
        assert.is_true(pp:isValid(hCached))

        -- 4. Changing gate mode to locked_open bumps navVersion, invalidating cache automatically.
        local gateEid
        spatial:forEachAt(12, 10, function(eid) gateEid = eid end)
        world:get("Fortification", gateEid).gate_mode = NavSurface.GATE_MODE_LOCKED_OPEN
        world:markRectDirty(12, 10, 5, 5)
        nav:sync(spatial)

        local hTop2, _, hit2 = pf:findPath(10, 12, 0, 18, 12, 0, { canClimb = true, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        assert.is_false(hit2)
        assert.is_true(hTop2 ~= PathPool.NULL_HANDLE)

        -- Now ground units pass right under the arch on layer 0!
        local hGround, lenGround = pf:findPath(14, 7, 0, 14, 17, 0, { canClimb = false, factionMask = 0 })
        assert.is_true(hGround ~= PathPool.NULL_HANDLE)
        assert.is_true(lenGround >= 2)
    end)

    it("filters closed smart auto-gates by faction and ladders by canClimb profile", function()
        local world, _, spatial, nav, pp, pf = makeFlatWorld(1, 1, 1024)
        for x = 0, 11 do spawnStructure(world, "StoneWall", x, 12) end
        for x = 17, 31 do spawnStructure(world, "StoneWall", x, 12) end
        spawnStructure(world, "StoneGateSouth", 12, 10, {
            gateMode = NavSurface.GATE_MODE_AUTO,
            gateOpen = 0,
            faction = 1,
            innerDir = FfiDefs.INNER_DIR_SOUTH_MAX, -- y=14 courtyard, y=10 sheer outer enemy face
        })
        -- Attach a SiegeLadder at (8, 11) against wall (8, 12)
        local ladderEid = world:create()
        local lp = world:add("Position", ladderEid)
        lp.gx, lp.gy = 8, 11
        local att = world:add("WallAttachment", ladderEid)
        att.kind = Prefabs.REGISTRY:requireId("SiegeLadder")
        att.active = 1
        att.host_gx, att.host_gy = 8, 12

        spatial:rebuildAll()
        nav:rebuildAll(spatial)
        world:clearDirtyTiles()

        -- Friendly player unit passes through closed player auto-gate on layer 0.
        local hPlayer = pf:findPath(14, 7, 0, 14, 17, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        assert.is_true(hPlayer ~= PathPool.NULL_HANDLE)

        -- Enemy unit is BLOCKED by closed player auto-gate on layer 0.
        local hEnemy = pf:findPath(14, 7, 0, 14, 17, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.are.equal(PathPool.NULL_HANDLE, hEnemy)

        -- Climbing enemy can scale the SiegeLadder directly onto the sheer wall (0 -> 48)!
        local hClimb = pf:findPath(8, 10, 0, 8, 12, 0, { canClimb = true, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.is_true(hClimb ~= PathPool.NULL_HANDLE)

        -- Non-climbing enemy (Knight / Siege engine) cannot use the ladder.
        local hNoClimb = pf:findPath(8, 10, 0, 8, 12, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.are.equal(PathPool.NULL_HANDLE, hNoClimb)

        -- Destroying the ladder revokes climbing access cleanly without undo hooks.
        world:destroy(ladderEid)
        world:markTileDirty(8, 11)
        spatial:rebuildAll()
        nav:sync(spatial)
        local hAfter = pf:findPath(8, 10, 0, 8, 12, 0, { canClimb = true, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.are.equal(PathPool.NULL_HANDLE, hAfter)
        assert.is_true(pp:isValid(hClimb))
    end)

    it("supports multi-goal building entry without mutating NavCell and enforces LRU eviction & per-tick budget", function()
        local world, _, spatial, nav, pp, pf = makeFlatWorld(2, 2, 1024)
        -- Block a 4x4 building footprint at (20, 20)
        spawnStructure(world, "House", 20, 20)
        spatial:rebuildAll()
        nav:rebuildAll(spatial)
        local preVer = nav:getVersion()

        local goals = {
            { gx = 19, gy = 21 },
            { gx = 24, gy = 21 },
            { gx = 21, gy = 19 },
            { gx = 21, gy = 24 },
        }
        local h, len, ggx, ggy = pf:findPathToGoals(10, 21, 0, goals, { canClimb = false })
        assert.is_true(h ~= PathPool.NULL_HANDLE)
        assert.is_true(len >= 2)
        assert.are.equal(19, ggx) -- closest perimeter tile
        assert.are.equal(21, ggy)
        assert.are.equal(preVer, nav:getVersion()) -- zero NavCell mutation
        assert.are.equal(0, nav:getCell(21, 21).walkable0)

        -- LRU eviction check with tiny cache
        local tinyCache = PathPool.PathCache.new({ maxEntries = 2, maxPathLen = 32 })
        local wps = pp.data
        wps[0].gx, wps[0].gy = 1, 1
        assert.is_true(tinyCache:insert(1, 1, 0, 2, 2, 0, 1, 1, wps, 1))
        assert.is_true(tinyCache:insert(2, 2, 0, 3, 3, 0, 1, 1, wps, 1))
        assert.is_not_nil(tinyCache:lookup(1, 1, 0, 2, 2, 0, 1, 1)) -- touch first -> second becomes LRU
        assert.is_true(tinyCache:insert(3, 3, 0, 4, 4, 0, 1, 1, wps, 1))
        assert.are.equal(1, tinyCache.evictions)
        assert.is_not_nil(tinyCache:lookup(1, 1, 0, 2, 2, 0, 1, 1))
        assert.is_nil(tinyCache:lookup(2, 2, 0, 3, 3, 0, 1, 1))

        -- Per-tick expansion budget processes FIFO queue across multiple ticks cleanly.
        local u1 = spawnMover(world, 2, 2)
        local u2 = spawnMover(world, 2, 4)
        assert.is_true(pf:enqueue(u1, 2, 2, 0, 40, 40, 0, false, 0))
        assert.is_true(pf:enqueue(u2, 2, 4, 0, 42, 40, 0, false, 0))
        local proc1 = pf:processQueue(world, 1)
        assert.are.equal(1, proc1)
        assert.are.equal(1, pf:getQueueCount())
        local proc2 = pf:processQueue(world, 4096)
        assert.are.equal(1, proc2)
        assert.are.equal(0, pf:getQueueCount())
    end)

    it("invalidates stale PathPool handles on free and clear", function()
        local pp = PathPool.new(512)
        local h1 = pp:alloc(10)
        local h2 = pp:alloc(40)
        assert.is_true(pp:isValid(h1))
        assert.is_true(pp:isValid(h2))
        assert.are.equal(2, pp:getActiveCount())

        assert.is_true(pp:free(h1))
        assert.is_false(pp:isValid(h1))
        assert.is_false(pp:free(h1)) -- double-free safe
        assert.are.equal(1, pp:getActiveCount())

        local h1b = pp:alloc(10)
        assert.is_true(pp:isValid(h1b))
        assert.is_false(pp:isValid(h1)) -- old generation remains dead

        pp:clear()
        assert.is_false(pp:isValid(h1b))
        assert.is_false(pp:isValid(h2))
        assert.are.equal(0, pp:getActiveCount())
    end)
end)

describe("KinematicsSystem (Fixed-Point Determinism, Diagonal Parity, Interpolation & AnimState)", function()
    it("maintains exact INV_SQRT2 diagonal speed parity and smooth interpolation", function()
        local world, _, _, _, _, pf, kin = makeFlatWorld(2, 2, 1024)
        local uStraight, pS, mS = spawnMover(world, 5, 5, { canClimb = false, speedFx = 2458 })
        local uDiag, pD, mD = spawnMover(world, 5, 5, { canClimb = false, speedFx = 2458 })

        local hS, lenS = pf:findPath(5, 5, 0, 15, 5, 0, { canClimb = false })
        local hD, lenD = pf:findPath(5, 5, 0, 15, 15, 0, { canClimb = false })
        kin:assignPath(world, uStraight, hS, lenS, 15, 5)
        kin:assignPath(world, uDiag, hD, lenD, 15, 15)

        local dt = Clock.SIM_DT
        local ticksS, ticksD = 0, 0
        for t = 1, 300 do
            kin:step(world, dt)
            if t == 1 then
                local ifx, ify = Kinematics.getInterpolatedPos(pS, mS, 0.5)
                assert.are.equal(mS.prev_fx + (pS.fx - mS.prev_fx) * 0.5, ifx)
                assert.are.equal(mS.prev_fy, ify)
                assert.are.equal(3, pS.dir) -- +x -> SE in iso
                assert.are.equal(4, pD.dir) -- +x,+y -> S in iso
            end
            if ticksS == 0 and mS.state == Kinematics.STATE_ARRIVED then ticksS = t end
            if ticksD == 0 and mD.state == Kinematics.STATE_ARRIVED then ticksD = t end
        end

        assert.is_true(ticksS > 0 and ticksD > 0)
        assert.are.equal(15, pS.gx)
        assert.are.equal(5, pS.gy)
        assert.are.equal(15, pD.gx)
        assert.are.equal(15, pD.gy)
        local ratio = ticksD / ticksS
        assert.is_true(math.abs(ratio - math.sqrt(2)) < 0.03,
            string.format("expected diag/straight ratio ~1.414, got %.4f (%d/%d)", ratio, ticksD, ticksS))
    end)

    it("produces bit-for-bit identical 1x vs 10x movement outcomes and progresses AnimState", function()
        local function runAtSpeed(speed, frames, frameDt)
            local world, _, _, _, _, pf, kin = makeFlatWorld(2, 2, 1024)
            kin:registerAnim(1, 4, 3, true)  -- looping
            kin:registerAnim(2, 3, 2, false) -- one-shot
            local u1, p1, _, v1 = spawnMover(world, 3, 3, { canClimb = false, animId = 1 })
            local u2, p2, _, v2 = spawnMover(world, 3, 10, { canClimb = false, animId = 2 })
            local h1, l1 = pf:findPath(3, 3, 0, 28, 19, 0, { canClimb = false })
            local h2, l2 = pf:findPath(3, 10, 0, 22, 25, 0, { canClimb = false })
            kin:assignPath(world, u1, h1, l1, 28, 19)
            kin:assignPath(world, u2, h2, l2, 22, 25)

            local clock = Clock.new({ hz = 30, speed = speed })
            for _ = 1, frames do
                clock:advance(frameDt, function(dt)
                    kin:step(world, dt)
                end)
            end
            return clock:getTick(), p1.fx, p1.fy, p1.dir, p2.fx, p2.fy, v1.frame, v2.frame
        end

        local t1, x1, y1, d1, x2, y2, f1, f2 = runAtSpeed(1, 150, 1 / 30)
        local t10, X1, Y1, D1, X2, Y2, F1, F2 = runAtSpeed(10, 15, 1 / 30)
        assert.are.equal(150, t1)
        assert.are.equal(t1, t10)
        assert.are.equal(x1, X1)
        assert.are.equal(y1, Y1)
        assert.are.equal(d1, D1)
        assert.are.equal(x2, X2)
        assert.are.equal(y2, Y2)
        assert.are.equal(f1, F1)
        assert.are.equal(f2, F2)
        -- 150 ticks / 3 ticks-per-frame = 50 frame advances mod 4 = 2
        assert.are.equal(2, f1)
        -- One-shot clamps at last frame (frameCount - 1 = 2)
        assert.are.equal(2, f2)
    end)

    it("stops cleanly at STATE_BLOCKED if a gate closes mid-path and incurs zero Lua heap growth across 1000 ticks", function()
        local world, _, spatial, nav, _, pf, kin = makeFlatWorld(2, 2, 1024)
        local gateEid = spawnStructure(world, "StoneGateSouth", 10, 10, {
            gateMode = NavSurface.GATE_MODE_LOCKED_OPEN,
            gateOpen = 1,
        })
        for x = 0, 9 do spawnStructure(world, "StoneWall", x, 12) end
        for x = 15, 31 do spawnStructure(world, "StoneWall", x, 12) end
        spatial:rebuildAll()
        nav:rebuildAll(spatial)

        local uBlock, _, mBlock = spawnMover(world, 12, 6, { canClimb = false })
        local hB, lB = pf:findPath(12, 6, 0, 12, 18, 0, { canClimb = false })
        kin:assignPath(world, uBlock, hB, lB, 12, 18)

        -- Lock the gate closed BEFORE the mover reaches y=10
        kin:step(world, Clock.SIM_DT)
        world:get("Fortification", gateEid).gate_mode = NavSurface.GATE_MODE_LOCKED_CLOSED
        world:get("Fortification", gateEid).gate_open = 0
        world:markRectDirty(10, 10, 5, 5)
        nav:sync(spatial)

        for _ = 1, 200 do
            kin:step(world, Clock.SIM_DT)
        end
        assert.are.equal(Kinematics.STATE_BLOCKED, mBlock.state)

        -- Zero Lua heap growth check with 200 active movers over 1,000 ticks.
        for i = 1, 200 do
            local gy = (i % 14) + 30
            local eid = spawnMover(world, 2, gy, { canClimb = false, animId = 1 })
            local hw, lw = pf:findPath(2, gy, 0, 60, gy, 0, { canClimb = false })
            kin:assignPath(world, eid, hw, lw, 60, gy)
        end
        kin:registerAnim(1, 8, 4, true)

        -- Warm up JIT and stabilize GC
        for _ = 1, 20 do
            kin:step(world, Clock.SIM_DT)
        end
        collectgarbage("collect")
        collectgarbage("collect")
        local memBefore = collectgarbage("count")

        collectgarbage("stop")
        for _ = 1, 1000 do
            kin:step(world, Clock.SIM_DT)
        end
        local memAfter = collectgarbage("count")
        collectgarbage("restart")

        local growthKB = memAfter - memBefore
        assert.is_true(growthKB < 32,
            string.format("expected ~0 KB Lua heap growth across 1000 ticks, got %.2f KB", growthKB))
    end)
end)