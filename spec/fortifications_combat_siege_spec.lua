-- Phase 7 specs: Castle-siege fortifications, courtyard-oriented two-layer Gatehouses,
-- Smart "auto" slam/nudge/capture, linked Drawbridges over surviving Moats, KillingPits,
-- PitchDitch ignition/spread, BoilingOilPot onto ground & climbers, elevated ranged combat &
-- directional cover, height-isolated melee + ramp climbing + 3.0s unreachable cooldown,
-- wall-collapse fall damage & cascade, recruitment, Ladderman/SiegeLadder push-off,
-- non-bashing grounded SiegeTower boarding, Digger moat dig/fill & sapping, CommanderTool,
-- MilitaryPanels, and SKV2 mid-siege save/load round-trip.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local bit = require("bit")
local band = bit.band

local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local World = require("src.ecs.world")
local FfiDefs = require("src.ecs.ffi_defs")
local Clock = require("src.core.clock")
local Save = require("src.core.save")
local Config = require("src.terrain.TerrainConfig")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local Pathfinder = require("src.sim.pathfinder")
local Kinematics = require("src.sim.kinematics")
local Construction = require("src.sim.construction")
local Storage = require("src.sim.storage")
local Ledger = require("src.sim.ledger")
local Civic = require("src.sim.civic")
local Fortifications = require("src.sim.fortifications")
local Combat = require("src.sim.combat")
local SiegeUnits = require("src.sim.siege_units")
local CommanderTool = require("src.ui.tools.commander_tool")
local MilitaryPanels = require("src.ui.panels.military_panels")
local ActionBar = require("src.ui.action_bar")
local Camera = require("src.render.camera")

local globalsLeaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsLeaked[#globalsLeaked + 1] = k
    end
end

local function makeSiegeFixture()
    local world = World.new({ chunksW = 2, chunksH = 2, maxEntities = 4096 })
    local view = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    local nav = NavSurface.new(world, view)
    local pp = PathPool.new(16384)
    local pf = Pathfinder.new(nav, pp, { maxCacheEntries = 64, maxCacheLen = 128 })
    local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
    local storage = Storage.new(world)
    local ledger = Ledger.new(world, storage, { faction = 1 })
    local civic = Civic.new(world, storage, ledger, { faction = 1, spatial = spatial, terrainView = view })
    civic:ensureState(1, { gold = 2000 })

    local construction = Construction.new(world, view, spatial, nav, { faction = 1 })
    local forts = Fortifications.new(world, {
        spatial = spatial,
        navSurface = nav,
        terrainView = view,
        pathPool = pp,
    })
    local combat = Combat.new(world, {
        spatial = spatial,
        navSurface = nav,
        terrainView = view,
        pathfinder = pf,
        pathPool = pp,
        kinematics = kin,
        fortifications = forts,
    })
    forts:setDamageHandler(function(tid, dmg, aid, opts)
        return combat:applyDamage(tid, dmg, aid, opts)
    end)
    local siege = SiegeUnits.new(world, {
        spatial = spatial,
        navSurface = nav,
        terrainView = view,
        pathfinder = pf,
        pathPool = pp,
        kinematics = kin,
        storage = storage,
        civic = civic,
        combat = combat,
        fortifications = forts,
    })
    local camera = Camera.new({ worldW = world.worldW, worldH = world.worldH, screenW = 1280, screenH = 720 })
    local commander = CommanderTool.new({
        world = world,
        spatial = spatial,
        navSurface = nav,
        terrainView = view,
        pathfinder = pf,
        kinematics = kin,
        construction = construction,
        siegeUnits = siege,
        camera = camera,
        faction = 1,
    })

    spatial:rebuildAll()
    nav:rebuildAll(spatial)
    world:clearDirtyTiles()
    world:clearDirtyChunks()

    local function place(slug, gx, gy, opts)
        local o = opts or {}
        o.ignoreCost = (o.ignoreCost == nil) and true or o.ignoreCost
        o.allowUnbuildable = true
        o.skipStarterFlow = true
        local eid, err = construction:place(slug, gx, gy, o)
        assert.is_true(eid ~= 0, "Failed to place " .. slug .. " at " .. gx .. "," .. gy .. ": " .. tostring(err))
        return eid
    end

    local function stepTicks(n, startTick)
        local t = startTick or 0
        for _ = 1, n do
            t = t + 1
            forts:step(Clock.SIM_DT, t)
            siege:step(Clock.SIM_DT, t)
            kin:step(world, Clock.SIM_DT)
            combat:step(Clock.SIM_DT, t)
        end
        return t
    end

    return {
        world = world, view = view, spatial = spatial, nav = nav, pp = pp, pf = pf, kin = kin,
        storage = storage, ledger = ledger, civic = civic, construction = construction,
        forts = forts, combat = combat, siege = siege, camera = camera, commander = commander,
        place = place, stepTicks = stepTicks,
    }
end

describe("Phase 7: Fortifications, Two-Layer Gatehouses, Combat, Wall-Scaling & Sapping", function()
    it("causes zero _G mutations when requiring all Phase 7 modules", function()
        assert.are.same({}, globalsLeaked)
    end)

    it("enforces sheer tower decks and courtyard-oriented Gatehouse inner stairs + interior-arch-only overpass", function()
        local fx = makeSiegeFixture()
        -- Place Keep to the WEST of a StoneGateEast (inner side should be "min", lx == 0)
        fx.place("WoodenKeep", 6, 10, { faction = 1 })
        local towerEid = fx.place("SquareTower", 20, 4, { faction = 1 })
        local gateEid = fx.place("StoneGateEast", 20, 12, { faction = 1 })

        local tFort = fx.world:get("Fortification", towerEid)
        assert.are.equal(48, tFort.walk_height)
        -- All 4 outer edges of SquareTower stay sheer at 48 (no exterior ground ramp leaks!)
        assert.are.equal(48, fx.nav:getHeight(20, 4, 0))
        assert.are.equal(48, fx.nav:getHeight(25, 4, 0))
        assert.are.equal(48, fx.nav:getHeight(20, 9, 0))
        assert.are.equal(48, fx.nav:getHeight(25, 9, 0))

        local gFort = fx.world:get("Fortification", gateEid)
        assert.are.equal(FfiDefs.INNER_DIR_EAST_MIN, gFort.inner_dir)
        -- Courtyard-facing flank ends (lx == 0, ly == 0 and ly == 4) have ENTRY_HEIGHT = 24
        assert.are.equal(24, fx.nav:getHeight(20, 12, 0))
        assert.are.equal(24, fx.nav:getHeight(20, 16, 0))
        -- Outer enemy-facing flank ends (lx == 4) stay sheer at 48
        assert.are.equal(48, fx.nav:getHeight(24, 12, 0))
        assert.are.equal(48, fx.nav:getHeight(24, 16, 0))
        -- Overpass exists ONLY on interior arch passage tiles (lx = 1..3, ly = 1..3), NOT roadway ends (0 or 4)
        assert.are.equal(0, fx.nav:getHeight(20, 14, 1))
        assert.are.equal(48, fx.nav:getHeight(21, 14, 1))
        assert.are.equal(48, fx.nav:getHeight(22, 14, 1))
        assert.are.equal(48, fx.nav:getHeight(23, 14, 1))
        assert.are.equal(0, fx.nav:getHeight(24, 14, 1))
    end)

    it("runs Smart auto gate retreat, 3.5-tile slam + passage nudging, breach recognition & 4.0s roof capture", function()
        local fx = makeSiegeFixture()
        fx.place("WoodenKeep", 4, 12, { faction = 1 })
        local moatEid = fx.place("Moat", 25, 13, { faction = 1 })
        fx.place("Moat", 25, 14, { faction = 1 })
        fx.place("Moat", 25, 15, { faction = 1 })
        fx.place("Moat", 26, 13, { faction = 1 })
        fx.place("Moat", 26, 14, { faction = 1 })
        fx.place("Moat", 26, 15, { faction = 1 })
        fx.place("Moat", 27, 13, { faction = 1 })
        fx.place("Moat", 27, 14, { faction = 1 })
        fx.place("Moat", 27, 15, { faction = 1 })
        local gateEid = fx.place("StoneGateEast", 20, 12, { faction = 1 })
        for y = 0, 11 do fx.place("StoneWall", 22, y, { faction = 1 }) end
        for y = 17, 63 do fx.place("StoneWall", 22, y, { faction = 1 }) end
        local bridgeEid = fx.place("DrawbridgeEast", 25, 13, { faction = 1 })

        -- Moat entity remains alive underneath the Drawbridge!
        assert.is_true(fx.world:alive(moatEid))
        fx.forts:step(Clock.SIM_DT, 1)
        assert.are.equal(gateEid, fx.world:get("Fortification", bridgeEid).linked_eid)
        assert.is_true(fx.forts:blocksEnemyGroundTraffic(gateEid)) -- AUTO always recognized as blocking breach target

        -- Friendly unit inside interior arch while gate is open
        local friend = fx.siege:spawnUnit("Spearman", 1, 22, 14)
        -- Distant enemy outside 3.5 tiles: gate stays open, friendly passes, enemy path blocked
        local enemy = fx.siege:spawnUnit("Maceman", 2, 31, 14)
        fx.stepTicks(2, 1)
        assert.are.equal(1, fx.world:get("Fortification", gateEid).gate_open)
        local hP = fx.pf:findPath(18, 14, 0, 29, 14, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_PLAYER })
        local hE = fx.pf:findPath(18, 14, 0, 29, 14, 0, { canClimb = false, factionMask = FfiDefs.ACCESS_AUTO_GATE_ENEMY })
        assert.is_true(hP ~= PathPool.NULL_HANDLE)
        assert.are.equal(PathPool.NULL_HANDLE, hE)

        -- Move enemy within 3.5 tiles of interior arch (23, 14) -> portcullis slams & nudges friendly out safely!
        local ep = fx.world:get("Position", enemy)
        ep.gx, ep.gy = 26, 14
        ep.fx, ep.fy = 26 * FfiDefs.FX_ONE + 512, 14 * FfiDefs.FX_ONE + 512
        fx.spatial:linkEntity(enemy)
        fx.stepTicks(2, 10)
        assert.are.equal(0, fx.world:get("Fortification", gateEid).gate_open)
        assert.are.equal(0, fx.world:get("Fortification", bridgeEid).gate_open)
        local fp = fx.world:get("Position", friend)
        assert.is_true(fp.gx <= 20 or fp.gx >= 24, "Expected friendly nudged out of interior arch, got gx=" .. fp.gx)

        -- Move friendly defender away so roof capture runs uncontested for 4.0s (120 ticks)
        fp.gx, fp.gy = 8, 14
        fp.fx, fp.fy = 8 * FfiDefs.FX_ONE + 512, 14 * FfiDefs.FX_ONE + 512
        fx.spatial:linkEntity(friend)
        local capper = fx.siege:spawnUnit("Swordsman", 2, 22, 14, { layer = 1 })
        fx.world:get("Position", capper).elev_px = 48
        fx.stepTicks(125, 20)
        local status = fx.forts:getGateStatus(gateEid)
        assert.is_true(status.captured)
        assert.is_true(status.isOpen)
        assert.are.equal(1, fx.world:get("Fortification", bridgeEid).gate_open) -- linked Drawbridge forced lowered!
        assert.is_false(fx.forts:blocksEnemyGroundTraffic(gateEid))

        -- Destroy Drawbridge in combat -> surviving Moat automatically re-exposed with zero undo hooks!
        fx.combat:applyDamage(bridgeEid, 500, capper, { bypassArmor = true })
        assert.is_false(fx.world:alive(bridgeEid))
        assert.is_true(fx.world:alive(moatEid))
        assert.are.equal(0, fx.nav:getCell(25, 13).walkable0)
        assert.is_true(band(fx.nav:getCell(25, 13).access_flags, FfiDefs.ACCESS_MOAT) ~= 0)
    end)

    it("computes elevation range bonus, directional crenellation/tower/gate cover, overpass ballistics & melee isolation", function()
        local fx = makeSiegeFixture()
        fx.place("StoneWall", 10, 10, { faction = 1 })
        fx.place("Crenellation", 10, 10, { faction = 1 })
        fx.place("StoneWall", 12, 10, { faction = 1 })
        fx.place("SquareTower", 14, 10, { faction = 1 })
        fx.place("WalkableWoodenWall", 22, 10, { faction = 1 })
        fx.place("StoneGateSouth", 26, 10, { faction = 1 })
        fx.world:get("Fortification", fx.construction:getEntityAt(26, 10)).gate_mode = NavSurface.GATE_MODE_LOCKED_CLOSED
        fx.world:markRectDirty(26, 10, 5, 5)
        fx.nav:sync(fx.spatial)

        -- Range bonus formula: +floor((48 - 0) / 12) = +4
        assert.are.equal(4, Combat.getElevationRangeBonus(48, 0))
        assert.are.equal(3, Combat.getElevationRangeBonus(36, 0))
        assert.are.equal(0, Combat.getElevationRangeBonus(48, 48))
        assert.are.equal(-2, Combat.getElevationRangeBonus(0, 48))

        -- Directional cover multipliers (using floor(fx / FX_ONE), immune to +0.5 rounding bug!)
        local archerCren = fx.siege:spawnUnit("Archer", 1, 10, 10)
        fx.world:get("Position", archerCren).fx = 10 * FfiDefs.FX_ONE + 768 -- 10.75 must still sample tile 10!
        fx.world:get("Position", archerCren).elev_px = 48
        local archerBare = fx.siege:spawnUnit("Archer", 1, 12, 10)
        local archerTower = fx.siege:spawnUnit("Archer", 1, 15, 11)
        local archerWood = fx.siege:spawnUnit("Archer", 1, 22, 10)
        local archerOverpass = fx.siege:spawnUnit("Archer", 1, 28, 12, { layer = 1 })
        fx.world:get("Position", archerOverpass).elev_px = 48

        assert.are.near(0.55, fx.combat:getRangedDamageMultiplier(archerCren, 0, 48), 0.001)
        assert.are.near(0.80, fx.combat:getRangedDamageMultiplier(archerBare, 0, 48), 0.001)
        assert.are.near(0.60, fx.combat:getRangedDamageMultiplier(archerTower, 0, 48), 0.001)
        assert.are.near(0.75, fx.combat:getRangedDamageMultiplier(archerWood, 0, 36), 0.001)
        assert.are.near(0.60, fx.combat:getRangedDamageMultiplier(archerOverpass, 0, 48), 0.001)
        -- Equal elevation bypasses cover
        assert.are.near(1.0, fx.combat:getRangedDamageMultiplier(archerCren, 48, 48), 0.001)

        -- Layer-aware parabolic projectile aims onto layer = 1 gatehouse overpass (h = 48)
        local enemyArcher = fx.siege:spawnUnit("Archer", 2, 28, 18)
        local preHp = fx.world:get("Health", archerOverpass).hp
        local pEid = fx.combat:spawnProjectile(enemyArcher, archerOverpass, Combat.PROJ_ARROW, 20)
        assert.are.equal(1, fx.world:get("Projectile", pEid).layer)
        fx.stepTicks(30, 1)
        assert.is_true(fx.world:get("Health", archerOverpass).hp < preHp)

        -- Height-isolated melee: ground Maceman CANNOT strike wall Archer (|0 - 48| > 28) and drops target for 3.0s!
        local groundMace = fx.siege:spawnUnit("Maceman", 2, 12, 11)
        assert.is_false(fx.combat:canMeleeReach(groundMace, archerBare))
        fx.world:get("Combat", groundMace).target_eid = archerBare
        fx.combat:step(Clock.SIM_DT, 50)
        local mc = fx.world:get("Combat", groundMace)
        assert.are.equal(0, mc.target_eid)
        assert.are.equal(archerBare, mc.unreachable_eid)
        assert.is_true(mc.unreachable_ticks > 0)
    end)

    it("handles BoilingOilPot hitting ground & climbers, KillingPits, PitchDitch ignition/spread, Ladder push-off & SiegeTower boarding", function()
        local fx = makeSiegeFixture()
        local wallEid = fx.place("StoneWall", 15, 10, { faction = 1 })
        local oilEid = fx.place("BoilingOilPot", 15, 10, { faction = 1 })
        fx.place("KillingPits", 20, 20, { faction = 1 })
        local pitch1 = fx.place("PitchDitch", 24, 20, { faction = 1 })
        local pitch2 = fx.place("PitchDitch", 25, 20, { faction = 1 })

        -- Place SiegeLadder at (15, 11) leaning against StoneWall (15, 10) BEFORE Engineer crews the pot
        local ladderMan = fx.siege:spawnUnit("Ladderman", 2, 15, 11)
        assert.is_true(fx.siege:orderPlaceLadder(ladderMan, wallEid))
        fx.stepTicks(20, 1)
        assert.are.equal(1, fx.siege.laddersPlaced)
        assert.is_true(band(fx.nav:getCell(15, 11).access_flags, FfiDefs.ACCESS_CLIMB_BRIDGE) ~= 0)

        -- Move spent Ladderman out of pour range so the climber specifically triggers BoilingOilPot
        local lmp = fx.world:get("Position", ladderMan)
        lmp.gx, lmp.gy = 15, 20
        lmp.fx, lmp.fy = 15 * FfiDefs.FX_ONE + 512, 20 * FfiDefs.FX_ONE + 512
        fx.spatial:linkEntity(ladderMan)

        -- Now Engineer crews BoilingOilPot
        local eng = fx.siege:spawnUnit("Engineer", 1, 15, 10, { layer = 0 })
        fx.world:get("Position", eng).elev_px = 48
        assert.is_true(fx.siege:orderCrewOilPot(eng, oilEid))
        fx.stepTicks(2, 25)
        assert.is_true(band(fx.world:get("WallAttachment", oilEid).flags, FfiDefs.ATTACH_FLAG_CREWED) ~= 0)

        -- Enemy climber at h=24 on the ladder gets boiled by BoilingOilPot while h=48 Engineer is spared!
        local climber = fx.siege:spawnUnit("Swordsman", 2, 15, 11)
        fx.world:get("Position", climber).elev_px = 24
        local engPreHp = fx.world:get("Health", eng).hp
        local climbPreHp = fx.world:get("Health", climber).hp
        fx.stepTicks(5, 30)
        assert.is_true(fx.forts.oilPourCount >= 1)
        assert.is_true(fx.world:get("Health", climber).hp < climbPreHp)
        assert.are.equal(engPreHp, fx.world:get("Health", eng).hp)

        -- Defender on wall (15, 10) pushes off SiegeLadder after 1.5s (45 ticks), knocking down climber & clearing bridge!
        local ladderEid = fx.construction:getEntityAt(15, 11)
        assert.is_true(ladderEid ~= 0)
        fx.stepTicks(50, 40)
        assert.is_false(fx.world:alive(ladderEid))
        assert.are.equal(0, band(fx.nav:getCell(15, 11).access_flags, FfiDefs.ACCESS_CLIMB_BRIDGE))

        -- Grounded non-bashing SiegeTower docks flush at (15, 9) with elev_px == 0 & immune to push-off
        local wallPreHp = fx.world:get("Health", wallEid).hp
        local tower = fx.siege:spawnUnit("SiegeTower", 2, 15, 9)
        assert.is_true(fx.siege:orderDockWall(tower, wallEid))
        fx.stepTicks(60, 100)
        assert.are.equal(1, fx.siege.towersDocked)
        assert.are.equal(0, fx.world:get("Position", tower).elev_px) -- zero hull levitation!
        assert.are.equal(wallPreHp, fx.world:get("Health", wallEid).hp) -- never bashes walls!
        assert.is_true(band(fx.nav:getCell(15, 9).access_flags, FfiDefs.ACCESS_CLIMB_BRIDGE) ~= 0)

        -- KillingPits triggers on hostile ground unit
        local victim = fx.siege:spawnUnit("Spearman", 2, 20, 20)
        local vPreHp = fx.world:get("Health", victim).hp
        fx.stepTicks(2, 170)
        assert.is_true(not fx.world:alive(victim) or fx.world:get("Health", victim).hp < vPreHp)
        assert.are.equal(1, fx.forts.trapTriggerCount)

        -- PitchDitch ignition spreads to adjacent ditch tile
        assert.is_true(fx.forts:ignitePitchDitch(24, 20))
        fx.stepTicks(35, 180)
        assert.is_true(band(fx.world:get("Fortification", pitch1).flags, FfiDefs.FORT_FLAG_IGNITED) ~= 0)
        assert.is_true(band(fx.world:get("Fortification", pitch2).flags, FfiDefs.FORT_FLAG_IGNITED) ~= 0)

        -- Wall collapse applies fall damage, cascade-destroys BoilingOilPot & undocks SiegeTower cleanly!
        fx.combat:applyDamage(wallEid, 500, 0, { bypassArmor = true })
        assert.is_false(fx.world:alive(wallEid))
        assert.is_false(fx.world:alive(oilEid))
        assert.is_true(fx.world:alive(tower))
        assert.are.equal(0, band(fx.nav:getCell(15, 9).access_flags, FfiDefs.ACCESS_CLIMB_BRIDGE))
        assert.is_true(not fx.world:alive(eng) or fx.world:get("Health", eng).hp < engPreHp)
    end)

    it("enforces recruitment, moat-blocked vs completed Digger sapping, CommanderTool & SKV2 mid-siege round-trip", function()
        local fx = makeSiegeFixture()
        local barracks = fx.place("StoneBarracks", 2, 2, { faction = 1 })
        local stable = fx.place("Stable", 10, 2, { faction = 1 })
        local armoury = fx.place("Armoury", 2, 9, { faction = 1 })
        assert.is_true(armoury ~= 0)

        -- Deposit weapons & breed 1 horse via Stable
        fx.storage:depositVariant(1, "sword", 2)
        fx.storage:depositVariant(1, "shield", 2)
        fx.civic:spawnPeasant(1, 5, 8)
        fx.stepTicks(SiegeUnits.HORSE_BREED_TICKS, 1)
        assert.are.equal(1, fx.siege:getAvailableHorses(1))
        local entsBefore = fx.world:getAliveCount()
        local knight, kErr = fx.siege:recruit(barracks, "Knight")
        assert.is_true(knight ~= 0, tostring(kErr))
        assert.are.equal(entsBefore, fx.world:getAliveCount()) -- in-place peasant conversion!
        assert.are.equal(0, fx.siege:getAvailableHorses(1))
        assert.is_true(fx.world:alive(stable))

        -- Sapping whitelist: SquareTower & StoneGate rejected; StoneWall blocked by Moat until filled
        local sqTower = fx.place("SquareTower", 20, 20, { faction = 1 })
        local wall = fx.place("StoneWall", 30, 20, { faction = 1 })
        local moat = fx.place("Moat", 30, 19, { faction = 1 })
        fx.place("Moat", 29, 20, { faction = 1 })
        fx.place("Moat", 31, 20, { faction = 1 })
        fx.place("Moat", 30, 21, { faction = 1 })
        local digger = fx.siege:spawnUnit("Digger", 2, 30, 16)

        local okTower, towerErr = fx.siege:canUndermine(sqTower)
        assert.is_false(okTower)
        assert.are.equal("unsappable_fortification", towerErr)

        local okMoat, moatErr = fx.siege:orderUndermine(digger, wall)
        assert.is_false(okMoat)
        assert.are.equal("blocked_by_moat", moatErr)

        -- Fill blocking moat via Digger line order -> then sap StoneWall to collapse!
        fx.siege:orderMoatLine({ digger }, 30, 19, 30, 19, false)
        fx.stepTicks(150, 700)
        assert.is_false(fx.world:alive(moat))
        local okSap, sapErr = fx.siege:orderUndermine(digger, wall)
        assert.is_true(okSap, tostring(sapErr))
        -- Verify mid-siege SKV2 save/load preserves Digger sap task & finishes cleanly after load!
        local saveBytes = Save.encode(fx.world, { tick = 850, seed = 42 })
        assert.is_not_nil(saveBytes)
        local decoded, dErr = Save.decode(saveBytes)
        assert.is_not_nil(decoded, tostring(dErr))

        local world2 = World.new({ chunksW = 2, chunksH = 2, maxEntities = 4096 })
        local view2 = TerrainChunkView.new(world2, { defaultBiome = Config.BIOME_ID.grass })
        local sp2 = Spatial.new(world2)
        local nav2 = NavSurface.new(world2, view2)
        local okLoad, lErr = Save.applyToWorld(decoded, world2, { terrainView = view2, spatial = sp2, navSurface = nav2 })
        assert.is_true(okLoad, tostring(lErr))
        local forts2 = Fortifications.new(world2, { spatial = sp2, navSurface = nav2, terrainView = view2 })
        local combat2 = Combat.new(world2, { spatial = sp2, navSurface = nav2, terrainView = view2, fortifications = forts2 })
        forts2:setDamageHandler(function(tid, dmg, aid, opts) return combat2:applyDamage(tid, dmg, aid, opts) end)
        local siege2 = SiegeUnits.new(world2, { spatial = sp2, navSurface = nav2, terrainView = view2, combat = combat2, fortifications = forts2 })
        for i = 1, 210 do
            forts2:step(Clock.SIM_DT, 850 + i)
            siege2:step(Clock.SIM_DT, 850 + i)
            combat2:step(Clock.SIM_DT, 850 + i)
        end
        assert.are.equal(1, siege2.wallsSapped)
        assert.is_false(world2:alive(wall))

        -- CommanderTool & MilitaryPanels smoke registration
        local bar = ActionBar.new()
        MilitaryPanels.registerAll(bar, {
            world = fx.world, fortifications = fx.forts, siegeUnits = fx.siege,
            commander = fx.commander, getSelectedEntity = function() return sqTower end,
        })
        assert.is_true(bar:hasPanel("barracks"))
        assert.is_true(bar:hasPanel("guild"))
        assert.is_true(bar:hasPanel("gatehouse"))
        assert.is_true(bar:hasPanel("units_control"))

        -- CommanderTool Escape cancels commandMode before clearing selection, then falls through
        fx.commander:setSelection({ knight })
        fx.commander:beginAssignOilPotMode()
        local layer = fx.commander:toInputLayer()
        assert.is_true(layer.onKeyPressed("escape"))
        assert.is_nil(fx.commander.commandMode)
        assert.are.equal(1, #fx.commander.selectedUnits)
        assert.is_true(layer.onKeyPressed("escape"))
        assert.are.equal(0, #fx.commander.selectedUnits)
        assert.is_false(layer.onKeyPressed("escape"))
    end)

    it("fires projectiles instead of instant melee strikes when ranged units attack distant structures", function()
        local fx = makeSiegeFixture()
        local wall = fx.place("StoneWall", 25, 20, { faction = 2 })
        local archer = fx.siege:spawnUnit("Archer", 1, 16, 20, { stance = Combat.STANCE_STAND_GROUND })
        local hpBefore = fx.world:get("Health", wall).hp
        fx.world:get("Combat", archer).target_eid = wall
        fx.world:get("Combat", archer).cooldown_ticks = 0

        local firedBefore = fx.combat.projectilesFired
        fx.combat:step(Clock.SIM_DT, 1)
        assert.are.equal(firedBefore + 1, fx.combat.projectilesFired)
        assert.are.equal(hpBefore, fx.world:get("Health", wall).hp)
    end)
end)
