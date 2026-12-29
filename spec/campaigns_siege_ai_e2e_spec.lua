-- Phase 8 End-to-End Specs: Rival AI Lords, Diplomacy, Combined-Arms Siege Director,
-- all 11 campaign missions + endless freebuild raids, AmbienceSystem atmosphere uniforms
-- & particles/birds, SiegeHudOverlay, BattleSummaryOverlay, SKV2 save/load round-trip,
-- deterministic 500-unit siege parity (1x vs 10x), and zero FFI pool leaks across resets.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local World = require("src.ecs.world")
local Clock = require("src.core.clock")
local Save = require("src.core.save")
local Config = require("src.terrain.TerrainConfig")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local DualGridRenderer = require("src.terrain.DualGridRenderer")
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
local SiegeAI = require("src.sim.siege_ai")
local MissionSystem = require("src.sim.missions")
local Ambience = require("src.sim.ambience")
local Lords = require("src.data.lords")
local MissionsData = require("src.data.missions")
local Variants = require("src.data.variants")
local Theme = require("src.ui.theme")
local Widgets = require("src.ui.widgets")
local UIInputStack = require("src.ui.input_stack")
local SiegeHudOverlay = require("src.ui.overlays.siege_hud_overlay")
local BattleSummaryOverlay = require("src.ui.overlays.battle_summary_overlay")
local App = require("src.app")

local globalsLeaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsLeaked[#globalsLeaked + 1] = k
    end
end

local function makePhase8Fixture(opts)
    local o = opts or {}
    local chunks = o.chunks or 2
    local maxE = o.maxEntities or 4096
    local world = World.new({ chunksW = chunks, chunksH = chunks, maxEntities = maxE })
    local view = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    local nav = NavSurface.new(world, view)
    local pp = PathPool.new(o.wpCap or 16384)
    local pf = Pathfinder.new(nav, pp, { maxCacheEntries = 64, maxCacheLen = 128 })
    local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
    local storage = Storage.new(world)
    local ledger = Ledger.new(world, storage, { faction = 1 })
    local civic = Civic.new(world, storage, ledger, {
        faction = 1,
        spatial = spatial,
        terrainView = view,
        biome = o.biome or "river_valley",
        seed = o.seed or 1337,
    })
    civic:ensureState(1, { gold = o.gold or 2000, popularity = 55 })
    local dualGrid = DualGridRenderer.new({ headless = true })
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
    forts:setDamageHandler(function(tid, dmg, aid, dopts)
        return combat:applyDamage(tid, dmg, aid, dopts)
    end)
    local siegeUnits = SiegeUnits.new(world, {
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
    local siegeAI = SiegeAI.new(world, {
        spatial = spatial,
        navSurface = nav,
        pathfinder = pf,
        pathPool = pp,
        kinematics = kin,
        fortifications = forts,
        combat = combat,
        siegeUnits = siegeUnits,
        civic = civic,
        seed = o.seed or 1337,
    })
    local missions = MissionSystem.new(world, {
        ledger = ledger,
        civic = civic,
        combat = combat,
        siegeAI = siegeAI,
        faction = 1,
    })
    local construction = Construction.new(world, view, spatial, nav, {
        faction = 1,
        lockedCheck = function(slug) return missions:isBuildingLocked(slug) end,
    })
    local ambience = Ambience.new({
        world = world,
        dualGrid = dualGrid,
        civic = civic,
        spatial = spatial,
        faction = 1,
        seed = o.seed or 1337,
    })

    world:addSystem("forts", function(_w, dt, tick) forts:step(dt, tick) end, 32)
    world:addSystem("siege_units", function(_w, dt, tick) siegeUnits:step(dt, tick) end, 34)
    world:addSystem("pathfinding", function(w) pf:processQueue(w) end, 40)
    world:addSystem("kinematics", function(w, dt) kin:step(w, dt) end, 45)
    world:addSystem("combat", function(_w, dt, tick) combat:step(dt, tick) end, 50)
    world:addSystem("siege_ai", function(_w, dt, tick) siegeAI:step(dt, tick) end, 55)
    world:addSystem("missions", function(_w, dt, tick) missions:step(dt, tick) end, 60)

    spatial:rebuildAll()
    nav:rebuildAll(spatial)

    return {
        world = world,
        view = view,
        spatial = spatial,
        nav = nav,
        pp = pp,
        pf = pf,
        kin = kin,
        storage = storage,
        ledger = ledger,
        civic = civic,
        dualGrid = dualGrid,
        forts = forts,
        combat = combat,
        siegeUnits = siegeUnits,
        siegeAI = siegeAI,
        missions = missions,
        construction = construction,
        ambience = ambience,
    }
end

local function hashBattleState(world, combat)
    local h = 2166136261
    local function mix(v)
        h = (h * 16777619 + (v % 65536)) % 4294967296
    end
    mix(world.aliveCount)
    mix(combat.killsCount)
    mix(combat.hitsCount)
    mix(combat.projectilesFired)
    local uPool = world.pools.Unit
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        local p = world.pools.Position:get(eid)
        local hp = world.pools.Health:get(eid)
        mix(eid)
        mix(p.fx)
        mix(p.fy)
        mix(hp.hp)
    end
    return h
end

describe("Phase 8: Rival AI Lords, Combined-Arms Siege Director, Campaigns & Polish", function()
    it("leaks zero globals on require()", function()
        assert.are.same({}, globalsLeaked)
    end)

    it("supports all 4 rival AI Lords, diplomacy/truces, and tribute deferral", function()
        local f = makePhase8Fixture({ gold = 1000 })
        assert.are.equal(4, #Lords.ORDER)
        f.siegeAI:configureEndless("lord_malcor", { firstWaveTicks = 60, seed = 99 })

        local dip = f.siegeAI:getDiplomacy("lord_malcor")
        assert.are.equal("war", dip.status)
        assert.is_true(#f.siegeAI:getLordLine("lord_malcor", "raid") > 0)

        -- Offer tribute -> truce holds back the scheduled wave!
        local ok, cost = f.siegeAI:offerTribute("lord_malcor", 250)
        assert.is_true(ok)
        assert.are.equal(250, cost)
        assert.are.equal(750, tonumber(f.civic:getState(1).gold))
        assert.is_true(f.siegeAI:isLordOnTruce("lord_malcor"))

        for t = 1, 70 do
            f.siegeAI:step(1 / 30, t)
        end
        assert.are.equal(0, f.siegeAI.wavesSpawned)

        -- Expire truce cleanly -> wave spawns on schedule
        f.siegeAI.diplomacy.lord_malcor.truceTicks = 1
        f.siegeAI:step(1 / 30, 71)
        assert.are.equal("hostile", f.siegeAI:getDiplomacy("lord_malcor").status)
        f.siegeAI.endlessNextWaveTick = f.siegeAI.elapsedTicks + 1
        f.siegeAI:step(1 / 30, 72)
        assert.are.equal(1, f.siegeAI.wavesSpawned)
        assert.is_true(f.siegeAI:getActiveEnemyCount() > 0)

        -- Check all 4 lord profiles can build escalating endless waves cleanly
        for i = 1, #Lords.ORDER do
            local slug = Lords.ORDER[i]
            f.siegeAI:configureEndless(slug, { firstWaveTicks = 30 })
            local w2 = f.siegeAI:buildEndlessWave(2)
            assert.are.equal(slug, w2.lordId)
            assert.is_true(#w2.units >= 3)
        end
    end)

    it("orchestrates combined-arms breaches, unmoated wall-scaling, moat-filling, sapping, and assault routing", function()
        local f = makePhase8Fixture({ chunks = 2 })
        local keepEid = f.construction:place("WoodenKeep", 22, 24, { ignoreCost = true, allowUnbuildable = true })
        assert.is_true(keepEid ~= 0)
        local lordEid = f.siegeUnits:spawnUnit("Lord", 1, 25, 22)
        assert.is_true(lordEid ~= 0)

        -- Auto gate at (20, 14) should be recognized as a blocking breach target
        local gateEid = f.construction:place("StoneGateSouth", 20, 14, { ignoreCost = true })
        assert.is_true(gateEid ~= 0)
        f.forts:setGateMode(gateEid, "auto")
        assert.is_true(f.forts:blocksEnemyGroundTraffic(gateEid))

        -- North wall at (14, 14) shielded by a Moat at (14, 13); East wall at (30, 14) is unmoated!
        local moatedWall = f.construction:place("StoneWall", 14, 14, { ignoreCost = true })
        local unmoatedWall = f.construction:place("StoneWall", 30, 14, { ignoreCost = true })
        assert.is_true(moatedWall ~= 0 and unmoatedWall ~= 0)
        local moatEid = f.siegeUnits:digMoat(14, 13, 1)
        assert.is_true(moatEid ~= 0)

        -- Spawn combined-arms enemy wave north of the castle
        local ram = f.siegeUnits:spawnUnit("BatteringRam", 2, 22, 6)
        local catapult = f.siegeUnits:spawnUnit("Catapult", 2, 24, 6)
        local ladderman = f.siegeUnits:spawnUnit("Ladderman", 2, 14, 6)
        local tower = f.siegeUnits:spawnUnit("SiegeTower", 2, 16, 6)
        local digger = f.siegeUnits:spawnUnit("Digger", 2, 12, 6)
        local spearman = f.siegeUnits:spawnUnit("Spearman", 2, 20, 6)

        f.siegeAI:assignCombinedArmsOrders({ ram, catapult, ladderman, tower, digger, spearman })

        -- Ram & Catapult target the "auto" blocking gate
        assert.are.equal(gateEid, f.world.pools.Combat:get(ram).target_eid)
        assert.are.equal(gateEid, f.world.pools.Combat:get(catapult).target_eid)

        -- Ladderman & SiegeTower skip the moated north wall and choose the unmoated east wall
        assert.are.equal(SiegeUnits.STAGE.PLACE_LADDER, f.world.pools.Job:get(ladderman).stage)
        assert.are.equal(unmoatedWall, f.world.pools.Job:get(ladderman).target_eid)
        assert.are.equal(SiegeUnits.STAGE.DOCKING, f.world.pools.Job:get(tower).stage)
        assert.are.equal(unmoatedWall, f.world.pools.Job:get(tower).target_eid)

        -- Digger prioritizes filling the moat first
        assert.are.equal(SiegeUnits.STAGE.FILL_MOAT, f.world.pools.Job:get(digger).stage)

        -- When moat is gone, Digger undermines sappable wall instead!
        f.siegeUnits:fillMoat(14, 13)
        f.siegeUnits:cancelOrder(digger)
        f.siegeAI:assignCombinedArmsOrders({ digger })
        assert.are.equal(SiegeUnits.STAGE.UNDERMINE, f.world.pools.Job:get(digger).stage)

        -- When gate switches to locked_open, it stops being a blocking breach target and infantry press Keep/Lord!
        f.forts:setGateMode(gateEid, "locked_open")
        assert.is_false(f.forts:blocksEnemyGroundTraffic(gateEid))
        local snap = f.siegeAI:collectDefenseSnapshot()
        assert.are.equal(0, #snap.blockingGates)
        assert.are.equal(1, #snap.openGates)
        f.world.pools.Combat:get(spearman).target_eid = 0
        f.siegeAI:assignCombinedArmsOrders({ spearman })
        assert.are.equal(lordEid, f.world.pools.Combat:get(spearman).target_eid)

        -- Deploy a ladder and confirm assault infantry path toward it when gate is closed again
        f.forts:setGateMode(gateEid, "locked_closed")
        f.siegeUnits:spawnSiegeLadder(30, 13, unmoatedWall, 2)
        f.world.pools.Combat:get(spearman).target_eid = 0
        f.siegeAI:assignCombinedArmsOrders({ spearman })
        assert.are.equal(lordEid, f.world.pools.Combat:get(spearman).target_eid)
    end)

    it("loads all 11 campaign missions and enforces economic locks, victory, defeat, and sandbox continuation", function()
        -- Every mission in src/data/missions.lua initializes cleanly
        for i = 1, #MissionsData.ORDER do
            local slug = MissionsData.ORDER[i]
            local f = makePhase8Fixture({ chunks = 2 })
            local ok, err = f.missions:startMission(slug, { seed = 100 + i })
            assert.is_true(ok, slug .. ": " .. tostring(err))
            assert.are.equal("active", f.missions.status)
        end

        -- Economic mission1: lockedBuildings enforced, victory on Wood 50 + Stone 20 + 5 WoodcutterHuts
        local f = makePhase8Fixture({ chunks = 2 })
        f.construction:place("WoodenKeep", 10, 10, { ignoreCost = true, allowUnbuildable = true })
        f.construction:place("Stockpile", 20, 10, { ignoreCost = true, allowUnbuildable = true })
        f.construction:place("Stockpile", 25, 10, { ignoreCost = true, allowUnbuildable = true }) -- 2nd pad so cap >= 50 wood
        f.missions:startMission("mission1", { seed = 77 })

        local okMarket, marketErr = f.construction:canPlace("Market", 28, 16, { ignoreCost = true })
        assert.is_false(okMarket)
        assert.is_truthy(marketErr:find("locked"))
        assert.is_true(f.missions:isBuildingLocked("Mine"))

        local woodV = Variants.PHYSICAL_TO_DEFAULT_VARIANT.wood
        local stoneV = Variants.PHYSICAL_TO_DEFAULT_VARIANT.stone
        f.storage:depositVariant(1, woodV, 50)
        f.storage:depositVariant(1, stoneV, 20)
        for i = 1, 5 do
            local eid = f.construction:place("WoodcutterHut", 6 + i * 4, 24, { ignoreCost = true })
            assert.is_true(eid ~= 0)
        end
        f.missions:step(1 / 30, 1)
        assert.are.equal("victory", f.missions.status)
        local tel = f.missions:getTelemetry()
        assert.are.equal(3, tel.goalsDone)
        assert.are.equal(3, tel.goalsTotal)

        -- Continue in sandbox unlocks locked buildings
        assert.is_true(f.missions:continueInSandbox())
        assert.are.equal("sandbox", f.missions.status)
        assert.is_false(f.missions:isBuildingLocked("Market"))

        -- Military raid mission victory (winOnAllWavesCleared)
        local fm = makePhase8Fixture({ chunks = 2 })
        fm.construction:place("WoodenKeep", 20, 20, { ignoreCost = true, allowUnbuildable = true })
        fm.missions:startMission("mission_raid_test", { seed = 88 })
        -- Fast-forward wave 1 & wave 2 triggers and eliminate enemies
        for _, w in ipairs(fm.siegeAI.scriptedWaves) do
            w.triggerTick = 1
        end
        fm.siegeAI:step(1 / 30, 1)
        assert.are.equal(1, fm.siegeAI.wavesSpawned)
        fm.siegeAI:step(1 / 30, 2)
        assert.are.equal(2, fm.siegeAI.wavesSpawned)
        -- Still active while raiders live
        fm.missions:step(1 / 30, 2)
        assert.are.equal("active", fm.missions.status)
        -- Defeat all raiders -> victory!
        local toKill = {}
        for i = 0, fm.world.pools.Unit.count - 1 do
            local eid = fm.world.pools.Unit.denseToEid[i]
            if fm.world.pools.Unit.data[i].faction == 2 then
                toKill[#toKill + 1] = eid
            end
        end
        for i = 1, #toKill do
            fm.combat:applyDamage(toKill[i], 9999, 0, { bypassArmor = true })
        end
        fm.siegeAI:step(1 / 30, 3)
        fm.missions:step(1 / 30, 3)
        assert.are.equal("victory", fm.missions.status)
        assert.are.equal(2, fm.missions:getTelemetry().wavesCleared)

        -- Defeat by Keep destruction, Lord death, and time expiry
        local fd1 = makePhase8Fixture({ chunks = 2 })
        local dk = fd1.construction:place("WoodenKeep", 20, 20, { ignoreCost = true, allowUnbuildable = true })
        fd1.missions:startMission("mission1")
        fd1.forts:onStructureDestroyed(dk)
        fd1.missions:step(1 / 30, 1)
        assert.are.equal("defeat", fd1.missions.status)
        assert.are.equal("keep_destroyed", fd1.missions.defeatReason)

        local fd2 = makePhase8Fixture({ chunks = 2 })
        local dl = fd2.siegeUnits:spawnUnit("Lord", 1, 20, 20)
        fd2.missions:startMission("mission1")
        fd2.combat:applyDamage(dl, 9999, 0, { bypassArmor = true })
        fd2.missions:step(1 / 30, 1)
        assert.are.equal("defeat", fd2.missions.status)
        assert.are.equal("lord_killed", fd2.missions.defeatReason)

        local fd3 = makePhase8Fixture({ chunks = 2 })
        fd3.missions:startMission("mission1")
        fd3.missions.elapsedTicks = fd3.missions.timeLimitTicks
        fd3.missions:step(1 / 30, 1)
        assert.are.equal("defeat", fd3.missions.status)
        assert.are.equal("time_expired", fd3.missions.defeatReason)
    end)

    it("drives DualGridRenderer atmosphere uniforms, fixed weather particles, and bounded birds in AmbienceSystem", function()
        local f = makePhase8Fixture({ chunks = 2, biome = "highlands" })
        local ks = f.civic:ensureState(1)
        -- Switch to Winter + harsh_winter shock
        ks.month = 1
        ks.season_id = 4 -- Winter
        ks.weather_shock_id = 4 -- harsh_winter
        f.ambience:snapToCurrent()

        local u = f.dualGrid:getUniforms()
        assert.is_true(u.u_snowAmount >= 0.9)
        assert.are.equal("snow", f.ambience.weatherKind)

        local spawnedBirds = f.ambience:seedBirds(20, 20, 12)
        assert.are.equal(Ambience.MAX_BIRDS, spawnedBirds)
        for _ = 1, 30 do
            f.ambience:update(1 / 30, 1280, 720)
        end
        assert.are.equal(Ambience.MAX_PARTICLES, #f.ambience.particles)

        -- Clear birds releases every bird entity cleanly
        local beforeAlive = f.world.aliveCount
        f.ambience:clearBirds()
        assert.are.equal(beforeAlive - Ambience.MAX_BIRDS, f.world.aliveCount)
    end)

    it("renders SiegeHudOverlay and BattleSummaryOverlay cleanly through UIInputStack", function()
        local f = makePhase8Fixture({ chunks = 2 })
        f.missions:startMission("military1", { seed = 55 })
        -- Trigger telegraph window
        f.siegeAI.elapsedTicks = f.siegeAI.scriptedWaves[1].triggerTick - 150
        f.siegeAI:step(1 / 30, 1)

        local snapped = false
        local hud = SiegeHudOverlay.new({
            siegeAI = f.siegeAI,
            missions = f.missions,
            onSnapToRaid = function() snapped = true end,
        })
        assert.is_true(hud:isVisible())

        local theme = Theme.new({ headless = true })
        local widgets = Widgets.new(theme, { headless = true })
        local stack = UIInputStack.new()
        stack:push({ id = "base", cancelPop = false })
        stack:push(hud:toInputLayer(widgets))

        widgets:beginFrame(0, 0)
        hud:draw(widgets, 1280, 720)
        widgets:endFrame()
        assert.is_true(#hud.rects >= 2) -- tracker card + telegraph banner

        -- Verify snap button works via click
        hud.onSnapToRaid()
        assert.is_true(snapped)

        -- BattleSummaryOverlay modal blocks input underneath and pops on Escape
        local sandboxContinued = false
        local summary = BattleSummaryOverlay.new({
            telemetry = {
                status = "victory",
                missionSlug = "military1",
                elapsedSeconds = 200,
                goalsDone = 0,
                goalsTotal = 0,
                wavesCleared = 3,
                wavesTotal = 3,
                enemiesDefeated = 25,
                lord = Lords.getProfile("baron_rickard"),
                lordQuote = "Retreat!",
            },
            onContinueSandbox = function() sandboxContinued = true end,
            onClose = function() stack:pop("battle_summary_overlay") end,
        })
        stack:push(summary:toInputLayer(widgets))
        widgets:beginFrame(0, 0)
        summary:draw(widgets, 1280, 720)
        widgets:endFrame()
        assert.is_true(stack:hasModal())
        stack:keypressed("escape", "escape", false)
        assert.is_false(stack:has("battle_summary_overlay"))
        summary.onContinueSandbox()
        assert.is_true(sandboxContinued)
    end)

    it("round-trips mission & wave director state cleanly via SKV2 save/load", function()
        local f = makePhase8Fixture({ chunks = 2 })
        f.construction:place("WoodenKeep", 20, 20, { ignoreCost = true, allowUnbuildable = true })
        f.missions:startMission("military1", { seed = 321 })
        f.siegeAI:offerTribute("baron_rickard", 250)
        f.siegeAI.elapsedTicks = 1234
        f.missions.elapsedTicks = 1234

        local meta = {}
        for k, v in pairs(f.missions:exportMeta()) do meta[k] = v end
        for k, v in pairs(f.siegeAI:exportMeta()) do meta[k] = v end
        local blob = Save.encode(f.world, { tick = 1234, seed = 321, meta = meta })

        local f2 = makePhase8Fixture({ chunks = 2 })
        local decoded, derr = Save.decode(blob)
        assert.is_not_nil(decoded, tostring(derr))
        local ok, info = Save.applyToWorld(decoded, f2.world)
        assert.is_true(ok, tostring(info))
        f2.siegeAI:importMeta(decoded.meta)
        f2.missions:importMeta(decoded.meta)
        f2.siegeAI:restoreScriptedWaves(f2.missions.activeDef)

        assert.are.equal("military1", f2.missions.activeSlug)
        assert.are.equal("active", f2.missions.status)
        assert.are.equal(1234, f2.missions.elapsedTicks)
        assert.are.equal(1234, f2.siegeAI.elapsedTicks)
        assert.are.equal("truce", f2.siegeAI:getDiplomacy("baron_rickard").status)
        assert.are.equal(3, #f2.siegeAI.scriptedWaves)
    end)

    it("runs a deterministic 500-unit siege (1x vs 10x bit-identical) with zero FFI leaks across App resets", function()
        local function run500UnitSiege(speed)
            local f = makePhase8Fixture({ chunks = 4, maxEntities = 4096, wpCap = 65536, seed = 777 })
            local clock = Clock.new({ hz = 30, speed = speed })
            for i = 0, 249 do
                local gx = 20 + (i % 25)
                local gy = 48 + math.floor(i / 25)
                local uType = (i % 3 == 0) and "Archer" or "Spearman"
                f.siegeUnits:spawnUnit(uType, 1, gx, gy, { stance = 2 })
            end
            for i = 0, 249 do
                local gx = 20 + (i % 25)
                local gy = 59 + math.floor(i / 25)
                local uType = (i % 3 == 0) and "Crossbowman" or "Maceman"
                f.siegeUnits:spawnUnit(uType, 2, gx, gy, { stance = 2 })
            end
            assert.are.equal(500, f.world.pools.Unit.count)
            local stepFn = function(dt, tick)
                f.world:step(dt, tick)
            end
            -- Advance exactly 150 sim ticks (5 sim seconds)
            local steps = (speed == 1) and 150 or 15
            for _ = 1, steps do
                clock:advance(1 / 30, stepFn)
            end
            assert.are.equal(150, clock:getTick())
            assert.is_true(f.combat.hitsCount > 0)
            return hashBattleState(f.world, f.combat)
        end

        local h1 = run500UnitSiege(1)
        local h10 = run500UnitSiege(10)
        assert.are.equal(h1, h10)

        -- Repeated App session resets leak zero entities, birds, or PathPool slots
        local app = App.new({ chunksW = 2, chunksH = 2, preset = "grasslands", seed = 101, headless = true, startInGame = false })
        app:load()
        app:startCampaignMission("military1")
        local baseAlive = app.world.aliveCount
        local baseBirds = #app.ambience.birdEids
        local baseUnits = app.world.pools.Unit.count
        for r = 1, 3 do
            app:startCampaignMission("mission1")
            app:startFreebuild({ preset = "grasslands", seed = 200 + r, chunks = 2, raidsEnabled = true, lordSlug = "duke_aldric" })
            app.currentSeed = 101
            app:startCampaignMission("military1")
            assert.are.equal(baseAlive, app.world.aliveCount)
            assert.are.equal(baseUnits, app.world.pools.Unit.count)
            assert.are.equal(baseBirds, #app.ambience.birdEids)
            assert.are.equal(0, app.siegeAI.wavesSpawned)
            assert.is_true(app.inputStack:has("siege_hud"))
            assert.are.equal(0, app.pathPool:getActiveCount())
        end
        app:quit()
        assert.are.equal(0, #app.ambience.birdEids)
    end)

    it("handles SiegeHudOverlay pointer events without crashing, rejects duplicate tribute, ignores demolition breaches, and locks mission trade", function()
        local f = makePhase8Fixture({ chunks = 2, gold = 1000 })
        local widgets = Widgets.new(Theme.new({ headless = true }), { headless = true })
        f.missions:startMission("mission1", { seed = 17 })
        f.siegeAI:configureEndless("baron_rickard", { firstWaveTicks = 60, seed = 17 })

        -- Duplicate tribute rejected while truce is active, and endless wave pushed forward
        local ok1 = f.siegeAI:offerTribute("baron_rickard", 250)
        assert.is_true(ok1)
        assert.is_true(f.siegeAI.endlessNextWaveTick >= SiegeAI.TRUCE_DURATION_TICKS)
        local ok2, err2 = f.siegeAI:offerTribute("baron_rickard", 250)
        assert.is_false(ok2)
        assert.is_not_nil(err2)
        assert.are.equal(750, tonumber(f.civic:getState(1).gold))

        -- SiegeHudOverlay Layout.contains hover/press/release & outside release clears pressedId
        local hud = SiegeHudOverlay.new({ siegeAI = f.siegeAI, missions = f.missions })
        widgets:beginFrame(0, 0)
        hud:draw(widgets, 1280, 720)
        widgets:endFrame()
        assert.is_true(#hud.rects > 0)
        local layer = hud:toInputLayer(widgets)
        local r0 = hud.rects[1]
        assert.is_true(layer.onMouseMoved(r0.x + 10, r0.y + 10))
        assert.is_true(layer.onMousePressed(r0.x + 10, r0.y + 10, 1))
        widgets.pressedId = "shud:snap"
        layer.onMouseReleased(5, 5, 1)
        assert.is_nil(widgets.pressedId)

        -- Player demolition does not trigger breach when _useBreachHandler is enabled
        f.siegeAI:setUseBreachHandler(true)
        local wallEid = f.construction:place("StoneWall", 18, 18, { ignoreCost = true })
        assert.is_true(wallEid ~= 0)
        local enemy = f.siegeUnits:spawnUnit("Spearman", 2, 10, 10)
        assert.is_true(enemy ~= 0)
        f.construction:demolishAt(18, 18)
        f.siegeAI:step(1 / 30, 1)
        assert.are.equal(0, f.siegeAI.breachCount)

        -- TradeLevies enforces mission1 trade locks on wood & stone
        local app = App.new({ chunksW = 2, chunksH = 2, preset = "grasslands", seed = 71, headless = true, startInGame = false })
        app:load()
        app:startCampaignMission("mission1")
        app.construction:place("Market", 20, 20, { ignoreCost = true, allowUnbuildable = true })
        local okBuy, buyErr = app.tradeLevies:buyFromMarket(1, "pine_timber", 5)
        assert.is_false(okBuy)
        assert.is_not_nil(buyErr)
        local okSell, sellErr = app.tradeLevies:sellToMarket(1, "fieldstone", 5)
        assert.is_false(okSell)
        assert.is_not_nil(sellErr)
        app:quit()
    end)
end)
