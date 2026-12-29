-- Phase 6 spec: JobSystem (in-place role switches & sleep/wake), unified ProductionSystem
-- (Wheat->Flour->Bread/Hardtack, weapon toggles, preservation modes, productivity scaling,
-- reservations, interior cutaway flags), ExtractionAndFarmingSystem (Woodcutter felling/stumps,
-- Quarry->Ox->Stockpile, Mine, PitchRig, Wheat/Hops/Orchard/Dairy farms & fallow, Hunter + herds,
-- Apothecary Healer), ProductionPanels, WorldSpriteRenderer shade states, and SKV2 mid-craft parity.

local bit = require("bit")
local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local band = bit.band

local FfiDefs = require("src.ecs.ffi_defs")
local World = require("src.ecs.world")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Config = require("src.terrain.TerrainConfig")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local Pathfinder = require("src.sim.pathfinder")
local Kinematics = require("src.sim.kinematics")
local Construction = require("src.sim.construction")
local Storage = require("src.sim.storage")
local Ledger = require("src.sim.ledger")
local Civic = require("src.sim.civic")
local Jobs = require("src.sim.jobs")
local Production = require("src.sim.production")
local ExtractionFarming = require("src.sim.extraction_farming")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Quads = require("src.assets.quads")
local VisualFlags = require("src.core.visual_flags")
local WorldSpriteRenderer = require("src.render.world_renderer")
local Save = require("src.core.save")
local Theme = require("src.ui.theme")
local Widgets = require("src.ui.widgets")
local ActionBar = require("src.ui.action_bar")
local ProductionPanels = require("src.ui.panels.production_panels")

local SIM_DT = 1 / 30
local FX_ONE = FfiDefs.FX_ONE

local function makeProdStack(chunksW, chunksH, opts)
    local options = opts or {}
    local world = World.new({ chunksW = chunksW or 2, chunksH = chunksH or 2, maxEntities = 4096 })
    local terrainView = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    spatial:rebuildAll()
    local navSurface = NavSurface.new(world, terrainView)
    navSurface:rebuildAll(spatial)
    local pathPool = PathPool.new(16384)
    local pathfinder = Pathfinder.new(navSurface, pathPool)
    local kinematics = Kinematics.new({ navSurface = navSurface, pathPool = pathPool, spatial = spatial })
    local quads = options.quads or Quads.load()
    local storage = Storage.new(world)
    local ledger = Ledger.new(world, storage, { faction = 1 })
    local civic = Civic.new(world, storage, ledger, {
        faction = 1,
        spatial = spatial,
        quads = quads,
        terrainView = terrainView,
        biome = options.biome or "river_valley",
        seed = 777,
    })
    civic:ensureState(1, { gold = 1000, popularity = 50, month = 4, year = 1000 })
    local jobs = Jobs.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        pathfinder = pathfinder,
        pathPool = pathPool,
        kinematics = kinematics,
        quads = quads,
        storage = storage,
        faction = 1,
        assignInterval = 1,
    })
    local production = Production.new(world, jobs, storage, {
        faction = 1,
        featureFlags = options.featureFlags,
    })
    local extraction = ExtractionFarming.new(world, jobs, storage, {
        spatial = spatial,
        navSurface = navSurface,
        terrainView = terrainView,
        quads = quads,
        faction = 1,
        seed = 555,
    })
    local construction = Construction.new(world, terrainView, spatial, navSurface, {
        quads = quads,
        faction = 1,
        economy = storage:makeConstructionEconomy(1, civic:makeTreasury(1)),
    })

    world:addSystem("jobs", function(_w, dt, tick) jobs:step(dt, tick, 1) end, 15)
    world:addSystem("production", function(_w, dt, tick) production:step(dt, tick, 1) end, 25)
    world:addSystem("extraction_farming", function(_w, dt, tick) extraction:step(dt, tick, 1) end, 30)
    world:addSystem("pathfinding", function(w) pathfinder:processQueue(w) end, 40)
    world:addSystem("kinematics", function(w, dt) kinematics:step(w, dt) end, 45)

    local function tickN(n)
        for t = 1, n do
            world:step(SIM_DT, t)
        end
    end

    return {
        world = world,
        terrainView = terrainView,
        spatial = spatial,
        navSurface = navSurface,
        pathPool = pathPool,
        pathfinder = pathfinder,
        kinematics = kinematics,
        quads = quads,
        storage = storage,
        ledger = ledger,
        civic = civic,
        jobs = jobs,
        production = production,
        extraction = extraction,
        construction = construction,
        tickN = tickN,
    }
end

local function spawnDepositTile(s, kindSlug, gx, gy, amount)
    local eid = s.world:create()
    local pos = s.world:add("Position", eid)
    pos.gx, pos.gy = gx, gy
    pos.fx, pos.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
    local dep = s.world:add("Deposit", eid)
    dep.kind = Prefabs.DEPOSIT_REGISTRY:requireId(kindSlug)
    dep.amount = amount or 100
    s.spatial:linkEntity(eid)
    s.world:markTileDirty(gx, gy)
    s.navSurface:sync(s.spatial)
    return eid
end

local function spawnTree(s, speciesSlug, gx, gy, amount)
    local eid = s.world:create()
    local pos = s.world:add("Position", eid)
    pos.gx, pos.gy = gx, gy
    pos.fx, pos.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
    local fl = s.world:add("Flora", eid)
    fl.species = Prefabs.FLORA_REGISTRY:requireId(speciesSlug)
    fl.stage = 4
    fl.amount = amount or 4
    local vis = s.world:add("Visual", eid)
    vis.quad_id = s.quads:getQuaterniusQuadId("env_oak_1") or 1
    vis.flags = VisualFlags.QUATERNIUS + VisualFlags.SWAY
    s.spatial:linkEntity(eid)
    s.world:markTileDirty(gx, gy)
    s.navSurface:sync(s.spatial)
    return eid
end

local function countUnitsBySlug(world, slug)
    local tid = Units.REGISTRY:requireId(slug)
    local pool = world.pools.Unit
    local n = 0
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if world:alive(eid) and pool.data[i].unit_type_id == tid then
            n = n + 1
        end
    end
    return n
end

describe("Phase 6 JobSystem in-place role switching & sleep/wake", function()
    it("assigns, sleeps/releases, wakes/rehires, and handles demolished workplaces with zero entity churn", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Campfire", 10, 10, { ignoreCost = true, allowUnbuildable = true })
        local bakeryEid = s.construction:place("Bakery", 16, 10, { ignoreCost = true })
        local pEid = s.civic:spawnPeasant(1, 11, 10)
        local beforeAlive = s.world:getAliveCount()

        s.jobs:assignIdlePeasants(1)
        assert.are.equal(beforeAlive, s.world:getAliveCount())
        assert.is_true(s.world:alive(pEid))
        local job = s.world.pools.Job:get(pEid)
        local ws = s.world.pools.Workshop:get(bakeryEid)
        assert.are.equal(Jobs.getRoleId("Baker"), job.role)
        assert.are.equal(bakeryEid, job.workplace_eid)
        assert.are.equal(pEid, ws.worker_eid)
        assert.are.equal(0, s.civic:getPopulationBreakdown(1).idlePeasants)

        -- Sleep workplace -> releases exact same villager entity back to Campfire
        assert.is_true(s.jobs:setSleeping(bakeryEid, true))
        assert.is_true(s.jobs:isSleeping(bakeryEid))
        assert.are.equal(beforeAlive, s.world:getAliveCount())
        assert.are.equal(0, job.role)
        assert.are.equal(0, job.workplace_eid)
        assert.are.equal(0, ws.worker_eid)
        assert.are.equal(1, s.civic:getPopulationBreakdown(1).idlePeasants)

        -- Renderer dims sleeping structure
        local renderer = WorldSpriteRenderer.new({ quads = s.quads, headless = true, chunksW = 2, chunksH = 2 })
        s.spatial:sync()
        renderer:rebuildChunk(0, 0, s.world, s.terrainView, s.spatial)
        local legRows, quatRows = renderer:getRecordedInstances(0, 0)
        local foundDim = false
        for i = 1, #quatRows do
            if quatRows[i][8] < 0.6 then foundDim = true end
        end
        for i = 1, #legRows do
            if legRows[i][8] < 0.6 then foundDim = true end
        end
        assert.is_true(foundDim)

        -- Wake -> re-hires exact same peasant entity
        assert.is_true(s.jobs:setSleeping(bakeryEid, false))
        s.jobs:assignIdlePeasants(1)
        assert.are.equal(beforeAlive, s.world:getAliveCount())
        assert.are.equal(Jobs.getRoleId("Baker"), job.role)
        assert.are.equal(pEid, ws.worker_eid)

        -- Demolish workplace -> peasant survives and returns to idle pool
        assert.is_true(s.construction:demolishAt(16, 10))
        s.tickN(1)
        assert.is_true(s.world:alive(pEid))
        assert.are.equal(0, job.role)
        assert.are.equal(0, job.workplace_eid)
        assert.are.equal(1, s.civic:getPopulationBreakdown(1).idlePeasants)
    end)
end)

describe("Phase 6 ProductionSystem unified chains, reservations & productivity", function()
    it("runs Wheat -> Flour -> Bread -> Hardtack, toggles interior flags, and prevents double-claiming inputs", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Stockpile", 10, 10, { ignoreCost = true })
        s.construction:place("Granary", 16, 10, { ignoreCost = true })
        local farmEid = s.construction:place("WheatFarm", 10, 18, { ignoreCost = true })
        local millEid = s.construction:place("Windmill", 16, 18, { ignoreCost = true })
        local bakery1 = s.construction:place("Bakery", 22, 18, { ignoreCost = true })
        local bakery2 = s.construction:place("Bakery", 27, 18, { ignoreCost = true })

        -- Set WheatFarm to fine_wheat and confirm single wheat input reservation prevents double-claim
        s.jobs:ensureWorkplaces(1)
        s.production:setWorkplaceMode(farmEid, "fine_wheat")
        s.storage:depositVariant(1, "fine_flour", 1)

        local b1Worker = s.civic:spawnPeasant(1, 22, 17)
        local b2Worker = s.civic:spawnPeasant(1, 27, 17)
        s.jobs:assignWorker(b1Worker, bakery1)
        s.jobs:assignWorker(b2Worker, bakery2)

        -- One step: only ONE bakery reserves the single fine_flour unit!
        s.tickN(1)
        local ws1 = s.world.pools.Workshop:get(bakery1)
        local ws2 = s.world.pools.Workshop:get(bakery2)
        local reservedCount = (ws1.reserved_qty > 0 and 1 or 0) + (ws2.reserved_qty > 0 and 1 or 0)
        assert.are.equal(1, reservedCount)

        -- Step until bakery1 bakes 4 white_bread into Granary & confirm INTERIOR cutaway flag flips ON during craft
        local sawInterior = false
        for t = 1, 900 do
            s.world:step(SIM_DT, t)
            local vis1 = s.world.pools.Visual:get(bakery1)
            if vis1 ~= nil and band(vis1.flags, VisualFlags.INTERIOR) ~= 0 then
                sawInterior = true
            end
            if s.ledger:getVariantQty("white_bread") >= 4 then
                break
            end
        end
        assert.is_true(sawInterior)
        assert.are.equal(4, s.ledger:getVariantQty("white_bread"))
        assert.are.equal(0, s.ledger:getVariantQty("fine_flour"))

        -- Switch bakery1 to hardtack preservation mode -> turns 1 white_bread into hardtack!
        s.production:setWorkplaceMode(bakery1, "hardtack")
        for t = 901, 1800 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("hardtack") >= 1 then
                break
            end
        end
        assert.is_true(s.ledger:getVariantQty("hardtack") >= 1)
        assert.is_true(s.ledger:getVariantQty("white_bread") < 4)

        -- Staff WheatFarm + Windmill and confirm Wheat -> Flour end-to-end
        local fWorker = s.civic:spawnPeasant(1, 10, 17)
        local mWorker = s.civic:spawnPeasant(1, 16, 17)
        s.jobs:assignWorker(fWorker, farmEid)
        s.jobs:assignWorker(mWorker, millEid)
        for t = 1801, 3600 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("fine_flour") >= 1 or s.ledger:getVariantQty("white_bread") >= 8 then
                break
            end
        end
        assert.is_true(
            s.ledger:getVariantQty("fine_wheat") >= 1
            or s.ledger:getVariantQty("fine_flour") >= 1
            or s.ledger:getVariantQty("white_bread") >= 4
        )
    end)

    it("scales workshop craft duration ticks by kingdom productivity_pct", function()
        local s = makeProdStack(2, 2)
        local ks = s.civic:ensureState(1)
        ks.productivity_pct = 125
        local fast = s.jobs:scaleTicks(1, 100)
        ks.productivity_pct = 75
        local slow = s.jobs:scaleTicks(1, 100)
        assert.is_true(fast < slow)
        assert.are.equal(80, fast)
        assert.are.equal(133, slow)
    end)
end)

describe("Phase 6 Extraction, Quarry/Ox, Weapons/Armor, Farms, Herds & Healer", function()
    it("fells trees into walkable stumps and produces Timber -> Weapons/Armor into Armoury pads", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Stockpile", 10, 10, { ignoreCost = true })
        s.construction:place("Granary", 16, 10, { ignoreCost = true })
        s.construction:place("Armoury", 22, 10, { ignoreCost = true })

        local wcEid = s.construction:place("WoodcutterHut", 10, 18, { ignoreCost = true })
        local treeEid = spawnTree(s, "OakTree", 14, 18, 4)
        assert.is_false(s.navSurface:isWalkable(14, 18, 0))

        spawnDepositTile(s, "iron", 17, 18, 10)
        local mineEid = s.construction:place("Mine", 16, 18, { ignoreCost = true })
        spawnDepositTile(s, "pitch", 22, 18, 10)
        local pitchEid = s.construction:place("PitchRig", 21, 18, { ignoreCost = true })

        local wc = s.civic:spawnPeasant(1, 10, 17)
        local mn = s.civic:spawnPeasant(1, 16, 17)
        local pt = s.civic:spawnPeasant(1, 21, 17)
        s.jobs:assignWorker(wc, wcEid)
        s.jobs:assignWorker(mn, mineEid)
        s.jobs:assignWorker(pt, pitchEid)

        for t = 1, 1500 do
            s.world:step(SIM_DT, t)
            if s.ledger:getPhysicalQty("wood") >= 4
                and s.ledger:getPhysicalQty("iron") >= 1
                and s.ledger:getPhysicalQty("tar") >= 1 then
                break
            end
        end
        assert.is_true(s.ledger:getPhysicalQty("wood") >= 4)
        assert.is_true(s.ledger:getPhysicalQty("iron") >= 1)
        assert.is_true(s.ledger:getPhysicalQty("tar") >= 1)

        -- Tree became a stage-0 stump and NavSurface flipped tile walkable automatically!
        local fl = s.world.pools.Flora:get(treeEid)
        assert.are.equal(0, fl.stage)
        assert.are.equal(0, fl.amount)
        s.navSurface:sync(s.spatial)
        assert.is_true(s.navSurface:isWalkable(14, 18, 0))

        -- Now test DairyFarm (cheese + hides) -> TannerWorkshop (leatherArmor) and Fletcher/Poleturner/Blacksmith/Armorer
        local dairyEid = s.construction:place("DairyFarm", 30, 10, { ignoreCost = true })
        local tannerEid = s.construction:place("TannerWorkshop", 26, 18, { ignoreCost = true })
        local fletcherEid = s.construction:place("Fletcher", 26, 23, { ignoreCost = true })
        local poleEid = s.construction:place("Poleturner", 31, 23, { ignoreCost = true })
        local bsEid = s.construction:place("Blacksmith", 36, 23, { ignoreCost = true })
        local armEid = s.construction:place("Armorer", 41, 23, { ignoreCost = true })
        s.jobs:ensureWorkplaces(1)

        -- Seed ample timber + iron on Stockpile and give DairyFarm 1 staged hide via cheese harvest
        s.storage:depositVariant(1, "pine_timber", 12)
        s.storage:depositVariant(1, "iron_ore", 6)
        s.production:setWorkplaceMode(fletcherEid, "crossbow")
        s.production:setWorkplaceMode(poleEid, "pike")
        s.production:setWorkplaceMode(bsEid, "sword")

        s.jobs:assignWorker(s.civic:spawnPeasant(1, 30, 9), dairyEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 26, 17), tannerEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 26, 22), fletcherEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 31, 22), poleEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 36, 22), bsEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 41, 22), armEid)

        for t = 1501, 4200 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("crossbow") >= 1
                and s.ledger:getVariantQty("pike") >= 1
                and s.ledger:getVariantQty("sword") >= 1
                and s.ledger:getVariantQty("shield") >= 1
                and s.ledger:getVariantQty("leatherArmor") >= 1
                and s.ledger:getVariantQty("farm_cheese") >= 1 then
                break
            end
        end

        assert.is_true(s.ledger:getVariantQty("farm_cheese") >= 1)
        assert.is_true(s.ledger:getVariantQty("leatherArmor") >= 1)
        assert.is_true(s.ledger:getVariantQty("crossbow") >= 1)
        assert.is_true(s.ledger:getVariantQty("pike") >= 1)
        assert.is_true(s.ledger:getVariantQty("sword") >= 1)
        assert.is_true(s.ledger:getVariantQty("shield") >= 1)
        assert.are.equal(2, countUnitsBySlug(s.world, "Cow"))
    end)

    it("transports stone via Quarry -> OxTether Ox -> Stockpile and cleans up orphaned Ox on demolish", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Stockpile", 10, 10, { ignoreCost = true })
        for dy = 0, 5 do
            for dx = 0, 5 do
                spawnDepositTile(s, "stone", 18 + dx, 18 + dy, 40)
            end
        end
        local quarryEid = s.construction:place("Quarry", 18, 18, { ignoreCost = true })
        local tetherEid = s.construction:place("OxTether", 15, 18, { ignoreCost = true })
        assert.is_true(quarryEid ~= 0 and tetherEid ~= 0)

        s.jobs:ensureWorkplaces(1)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 17, 18), quarryEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 14, 18), tetherEid)

        for t = 1, 1600 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("fieldstone") >= 8 then
                break
            end
        end
        assert.are.equal(1, countUnitsBySlug(s.world, "Ox"))
        assert.is_true(s.ledger:getVariantQty("fieldstone") >= 8)

        -- Demolish OxTether -> orphaned Ox is cleaned up automatically
        assert.is_true(s.construction:demolishAt(15, 18))
        s.tickN(1)
        assert.are.equal(0, countUnitsBySlug(s.world, "Ox"))
    end)

    it("supports farm fallow recovery, Hunter + herd, preserve modes on Orchard/Dairy/Hunter, and Healer curing", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Granary", 10, 10, { ignoreCost = true })
        s.construction:place("Stockpile", 16, 10, { ignoreCost = true })

        local wheatEid = s.construction:place("WheatFarm", 10, 18, { ignoreCost = true })
        local orchardEid = s.construction:place("Orchard", 24, 18, { ignoreCost = true })
        local dairyEid = s.construction:place("DairyFarm", 38, 18, { ignoreCost = true })
        local hunterEid = s.construction:place("HunterHut", 10, 28, { ignoreCost = true })
        local apothEid = s.construction:place("Apothecary", 18, 28, { ignoreCost = true })
        s.jobs:ensureWorkplaces(1)

        -- Repeated fallow recovery test
        local wWs = s.world.pools.Workshop:get(wheatEid)
        wWs.fertility_pct = 80
        s.jobs:setFallow(wheatEid, true)
        assert.is_true(s.jobs:isFallow(wheatEid))
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 10, 17), wheatEid)
        s.tickN(310)
        assert.is_true(wWs.fertility_pct > 80)

        -- Hunter stalks & harvests Deer -> venison in Granary
        local prey = s.extraction:spawnWildlifeHerd("Deer", 1, 14, 28)
        assert.are.equal(1, #prey)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 10, 27), hunterEid)
        for t = 1, 1200 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("venison") >= 2 then
                break
            end
        end
        assert.are.equal(2, s.ledger:getVariantQty("venison"))
        assert.is_false(s.world:alive(prey[1]))

        -- Switch HunterHut / Orchard / DairyFarm into preservation modes!
        s.storage:depositVariant(1, "orchard_apples", 1)
        s.storage:depositVariant(1, "farm_cheese", 1)
        s.production:setWorkplaceMode(hunterEid, "salted_meat")
        s.production:setWorkplaceMode(orchardEid, "dried_fruit")
        s.production:setWorkplaceMode(dairyEid, "aged_cheese")
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 24, 17), orchardEid)
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 38, 17), dairyEid)

        for t = 1201, 3000 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("salted_meat") >= 1
                and s.ledger:getVariantQty("dried_fruit") >= 1
                and s.ledger:getVariantQty("aged_cheese") >= 1 then
                break
            end
        end
        assert.is_true(s.ledger:getVariantQty("salted_meat") >= 1)
        assert.is_true(s.ledger:getVariantQty("dried_fruit") >= 1)
        assert.is_true(s.ledger:getVariantQty("aged_cheese") >= 1)

        -- Apothecary Healer patrols & cures an ill villager (on open ground south of Orchard)
        local sickEid = s.civic:spawnPeasant(1, 26, 32)
        s.extraction:setIll(sickEid, 2000)
        assert.is_true(s.extraction:isIll(sickEid))
        s.jobs:assignWorker(s.civic:spawnPeasant(1, 18, 27), apothEid)
        for t = 3001, 4000 do
            s.world:step(SIM_DT, t)
            if not s.extraction:isIll(sickEid) then
                break
            end
        end
        assert.is_false(s.extraction:isIll(sickEid))
    end)
end)

describe("Phase 6 ProductionPanels & SKV2 mid-craft save/load parity", function()
    it("registers all 4 ActionBar panels cleanly and renders headlessly", function()
        local s = makeProdStack(2, 2)
        local selected = s.construction:place("Fletcher", 12, 12, { ignoreCost = true })
        s.jobs:ensureWorkplaces(1)
        local bar = ActionBar.new()
        ProductionPanels.registerAll(bar, {
            world = s.world,
            jobs = s.jobs,
            production = s.production,
            civic = s.civic,
            getSelectedEntity = function() return selected end,
            faction = 1,
        })
        assert.is_true(bar:hasPanel("workshop"))
        assert.is_true(bar:hasPanel("weapon_workshop"))
        assert.is_true(bar:hasPanel("preserve_workshop"))
        assert.is_true(bar:hasPanel("farm"))

        local widgets = Widgets.new(Theme.new({ headless = true }), { headless = true })
        for _, mode in ipairs({ "workshop", "weapon_workshop", "preserve_workshop", "farm" }) do
            assert.is_true(bar:setMode(mode))
            widgets:beginFrame(0, 0)
            bar:draw(widgets, 1280, 720)
            widgets:endFrame()
        end
    end)

    it("round-trips mid-craft Workshop/Job FFI state via SKV2 with bit-identical outcome", function()
        local s = makeProdStack(2, 2)
        s.construction:place("Stockpile", 10, 10, { ignoreCost = true })
        s.construction:place("Granary", 16, 10, { ignoreCost = true })
        local bakeryEid = s.construction:place("Bakery", 10, 18, { ignoreCost = true })
        s.storage:depositVariant(1, "fine_flour", 1)
        local bakerEid = s.civic:spawnPeasant(1, 10, 17)
        s.jobs:assignWorker(bakerEid, bakeryEid)

        -- Advance until Bakery is mid-craft (stage == CRAFT_TICKS, timer_ticks > 0)
        local savedTick = 0
        for t = 1, 800 do
            s.world:step(SIM_DT, t)
            local ws = s.world.pools.Workshop:get(bakeryEid)
            if ws.stage == Jobs.STAGE.CRAFT_TICKS and ws.timer_ticks >= 10 then
                savedTick = t
                break
            end
        end
        assert.is_true(savedTick > 0)
        local wsBefore = s.world.pools.Workshop:get(bakeryEid)
        local midTimer = wsBefore.timer_ticks
        local midDur = wsBefore.duration_ticks
        local midRecipe = wsBefore.recipe_id

        -- Encode SKV2 snapshot mid-craft
        local blob = Save.encode(s.world, { tick = savedTick, seed = 777 })
        local decoded, derr = Save.decode(blob)
        assert.is_nil(derr)

        -- Finish run on original world
        for t = savedTick + 1, savedTick + 800 do
            s.world:step(SIM_DT, t)
            if s.ledger:getVariantQty("white_bread") >= 4 then
                break
            end
        end
        assert.are.equal(4, s.ledger:getVariantQty("white_bread"))

        -- Load snapshot into a brand-new world and verify bit-identical mid-craft state & completion
        local s2 = makeProdStack(2, 2)
        local ok, aerr = Save.applyToWorld(decoded, s2.world, {
            terrainView = s2.terrainView,
            spatial = s2.spatial,
            navSurface = s2.navSurface,
            pathPool = s2.pathPool,
            pathfinder = s2.pathfinder,
            storage = s2.storage,
            ledger = s2.ledger,
            civic = s2.civic,
        })
        assert.is_true(ok, tostring(aerr))
        local wsAfter = s2.world.pools.Workshop:get(bakeryEid)
        assert.are.equal(midTimer, wsAfter.timer_ticks)
        assert.are.equal(midDur, wsAfter.duration_ticks)
        assert.are.equal(midRecipe, wsAfter.recipe_id)
        assert.are.equal(Jobs.STAGE.CRAFT_TICKS, wsAfter.stage)
        local visAfter = s2.world.pools.Visual:get(bakeryEid)
        assert.is_true(band(visAfter.flags, VisualFlags.INTERIOR) ~= 0)

        for t = savedTick + 1, savedTick + 800 do
            s2.world:step(SIM_DT, t)
            if s2.ledger:getVariantQty("white_bread") >= 4 then
                break
            end
        end
        assert.are.equal(4, s2.ledger:getVariantQty("white_bread"))
        assert.are.equal(s.ledger:getVariantQty("white_bread"), s2.ledger:getVariantQty("white_bread"))
    end)

    it("selects Windmill dried_grain recipes without shadowing by milling recipes and preserves JOB_FLAG_ILL", function()
        local bitMod = require("bit")
        local RecipesMod = require("src.data.recipes")
        local s = makeProdStack(2, 2)
        s.construction:place("Stockpile", 10, 10, { ignoreCost = true })
        s.construction:place("Granary", 16, 10, { ignoreCost = true })
        s.construction:place("Armoury", 24, 10, { ignoreCost = true })
        local millEid = s.construction:place("Windmill", 10, 18, { ignoreCost = true })
        local tannerEid = s.construction:place("TannerWorkshop", 20, 18, { ignoreCost = true })
        local dairyEid = s.construction:place("DairyFarm", 28, 18, { ignoreCost = true })
        assert.is_true(millEid ~= 0 and tannerEid ~= 0 and dairyEid ~= 0)
        s.jobs:ensureWorkplaces(1)
        s.production.featureFlags.enableDriedGrain = true
        s.storage:depositVariant(1, "fine_wheat", 4)
        s.storage:depositVariant(1, "rye", 4)
        s.world.pools.Workshop:get(dairyEid).staged_qty = 2
        s.production:setWorkplaceMode(millEid, "dried_grain")

        local millerEid = s.civic:spawnPeasant(1, 10, 17)
        s.jobs:assignWorker(millerEid, millEid)
        local workerEid = s.civic:spawnPeasant(1, 20, 17)
        s.jobs:assignWorker(workerEid, tannerEid)
        local job = s.world.pools.Job:get(workerEid)
        job.flags = bitMod.bor(job.flags, FfiDefs.JOB_FLAG_ILL)
        local carried = false
        for t = 1, 200 do
            s.world:step(SIM_DT, t)
            if bitMod.band(job.flags, FfiDefs.JOB_FLAG_CARRY_INPUT) ~= 0 then
                carried = true
                assert.is_true(bitMod.band(job.flags, FfiDefs.JOB_FLAG_ILL) ~= 0)
                break
            end
        end
        assert.is_true(carried)

        local millWs = s.world.pools.Workshop:get(millEid)
        assert.is_true(millWs.recipe_id ~= 0)
        local picked = RecipesMod.getById(millWs.recipe_id)
        assert.is_not_nil(picked)
        assert.are.equal("dried_grain", picked.mode)
        assert.is_true(bitMod.band(job.flags, FfiDefs.JOB_FLAG_ILL) ~= 0)
    end)
end)
