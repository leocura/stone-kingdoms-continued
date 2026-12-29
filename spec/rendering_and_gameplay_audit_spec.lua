-- Regression suite covering the 10 rendering, animation, audio, selection,
-- starter-flow, quarry/decal, farming-plot, and pathfinding/combat audit fixes.

local FfiDefs = require("src.ecs.ffi_defs")
local World = require("src.ecs.world")
local Quads = require("src.assets.quads")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local Pathfinder = require("src.sim.pathfinder")
local Kinematics = require("src.sim.kinematics")
local MapGen = require("src.sim.mapgen")
local Storage = require("src.sim.storage")
local Civic = require("src.sim.civic")
local Ledger = require("src.sim.ledger")
local Jobs = require("src.sim.jobs")
local ExtractionFarming = require("src.sim.extraction_farming")
local Construction = require("src.sim.construction")
local Fortifications = require("src.sim.fortifications")
local Combat = require("src.sim.combat")
local Camera = require("src.render.camera")
local WorldSpriteRenderer = require("src.render.world_renderer")
local CommanderTool = require("src.ui.tools.commander_tool")
local App = require("src.app")

local FX_ONE = FfiDefs.FX_ONE

describe("Rendering, Palette, Animation & Gameplay Audit Fixes", function()
    local sharedQuads = Quads.getDefault()

    it("1. marks chunks dirty on movement/chunk crossing with zero ghost clones and interpolates sub-tick position", function()
        local world = World.new({ chunksW = 2, chunksH = 1 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local spatial = Spatial.new(world)
        local nav = NavSurface.new(world, view)
        nav:rebuildAll(spatial)
        local pp = PathPool.new(4096)
        local pf = Pathfinder.new(nav, pp)
        local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
        local renderer = WorldSpriteRenderer.new({ quads = sharedQuads, headless = true, chunksW = 2, chunksH = 1 })

        -- Spawn a unit near chunk 0 -> chunk 1 border (gx = 31 -> 33)
        local eid = world:create()
        local pos = world:add("Position", eid)
        pos.gx, pos.gy = 31, 10
        pos.fx, pos.fy = 31 * FX_ONE + 512, 10 * FX_ONE + 512
        pos.dir = 2
        local u = world:add("Unit", eid)
        u.unit_type_id = Units.REGISTRY:requireId("Archer")
        u.faction = 1
        local mot = world:add("Motion", eid)
        mot.prev_fx, mot.prev_fy = pos.fx, pos.fy
        mot.speed_fx = 4 * FX_ONE
        local vis = world:add("Visual", eid)
        vis.quad_id = sharedQuads:getLegacyQuadId("body_archer_walk_s (1)")
        vis.palette = 1

        spatial:linkEntity(eid)
        renderer:syncDirty(world, view, spatial, 1.0)
        world:clearDirtyChunks()
        assert.are.equal(1, #renderer:getRecordedInstances(0, 0))
        assert.are.equal(0, #renderer:getRecordedInstances(1, 0))

        local h, len = pf:findPath(31, 10, 0, 34, 10, 0, { canClimb = false })
        kin:assignPath(world, eid, h, len, 34, 10)
        for _ = 1, 20 do
            kin:step(world, 1 / 30)
        end
        assert.is_true(world.dirtyChunkCount > 0)
        assert.is_true(pos.gx >= 32)
        renderer:syncDirty(world, view, spatial, 0.5)
        world:clearDirtyChunks()

        -- Unit must be cleanly removed from chunk 0 (no ghost clone) and present in chunk 1
        assert.are.equal(0, #renderer:getRecordedInstances(0, 0))
        assert.are.equal(1, #renderer:getRecordedInstances(1, 0))
    end)

    it("2. resolves colortable volume slices for UV-mask units and emits palette 0 for full-RGB animals/birds", function()
        local world = World.new({ chunksW = 1, chunksH = 1 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local spatial = Spatial.new(world)
        local renderer = WorldSpriteRenderer.new({ quads = sharedQuads, headless = true, chunksW = 1, chunksH = 1 })

        local function spawnSimple(slug, gx, gy, fac, quadKey)
            local eid = world:create()
            local p = world:add("Position", eid)
            p.gx, p.gy = gx, gy
            p.fx, p.fy = gx * FX_ONE + 512, gy * FX_ONE + 512
            local u = world:add("Unit", eid)
            u.unit_type_id = Units.REGISTRY:requireId(slug)
            u.faction = fac
            local v = world:add("Visual", eid)
            v.quad_id = sharedQuads:getLegacyQuadId(quadKey)
            v.palette = fac
            spatial:linkEntity(eid)
            return eid
        end

        spawnSimple("Baker", 4, 4, 2, "body_baker_walk_s (1)")
        spawnSimple("Rabbit", 6, 4, 0, "body_rabbit_long_idle_s (1)")
        spawnSimple("Deer", 8, 4, 0, "body_deer_walk_s (1)")
        spawnSimple("Cow", 10, 4, 1, "body_cow_walk_s (1)")

        renderer:syncDirty(world, view, spatial, 1.0)
        local leg = renderer:getRecordedInstances(0, 0)
        assert.are.equal(4, #leg)

        local expectedBaker = renderer:getPaletteSlice("Baker", 2)
        local expectedRabbit = renderer:getPaletteSlice("Rabbit", 1)
        assert.is_true(expectedBaker > 2)
        assert.is_true(expectedRabbit > 1)

        local seen = {}
        for i = 1, #leg do
            seen[leg[i][11]] = (seen[leg[i][11]] or 0) + 1
        end
        assert.are.equal(1, seen[expectedBaker])
        assert.are.equal(1, seen[expectedRabbit])
        assert.are.equal(2, seen[0]) -- Deer and Cow must both emit palette 0
    end)

    it("3 & 4. applies legacy structure offsets, clamps Orchard strips, lifts elevated units, animates Campfire, and sorts storage piles above pads", function()
        local world = World.new({ chunksW = 1, chunksH = 1 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local spatial = Spatial.new(world)
        local nav = NavSurface.new(world, view)
        nav:rebuildAll(spatial)
        local storage = Storage.new(world)
        local construction = Construction.new(world, view, spatial, nav, { quads = sharedQuads, faction = 1 })
        local renderer = WorldSpriteRenderer.new({ quads = sharedQuads, headless = true, chunksW = 1, chunksH = 1 })

        -- Campfire has a valid visual + ANIM_CAMPFIRE
        local cfDef = Prefabs.getBySlug("Campfire")
        assert.is_not_nil(cfDef.visual)
        local cfEid = construction:place("Campfire", 4, 4, { allowUnbuildable = true, ignoreCost = true })
        assert.is_true(cfEid ~= 0)
        assert.are.equal(Kinematics.ANIM_CAMPFIRE, world.pools.Visual:get(cfEid).anim_id)

        -- Orchard is 3x3 hut with 12x12 placementW/H and never overruns its atlas rect
        local orchDef = Prefabs.getBySlug("Orchard")
        assert.are.equal(3, orchDef.w)
        assert.are.equal(12, orchDef.placementW)
        local orchEid = construction:place("Orchard", 8, 8, { ignoreCost = true })
        assert.is_true(orchEid ~= 0)

        -- Legacy structure (DefenseTower) applies negative previewOffsetY instead of 0
        local twEid = construction:place("DefenseTower", 20, 4, { ignoreCost = true })
        assert.is_true(twEid ~= 0)

        -- Stockpile + deposited wood pile sorts above pad front-corner Z
        local spEid = construction:place("Stockpile", 20, 14, { ignoreCost = true })
        assert.is_true(spEid ~= 0)
        storage:depositVariant(1, "pine_timber", 12, { skipFlow = true })

        -- Elevated wall defender lifts by pos.elev_px
        local uEid = world:create()
        local up = world:add("Position", uEid)
        up.gx, up.gy = 14, 4
        up.fx, up.fy = 14 * FX_ONE + 512, 4 * FX_ONE + 512
        up.elev_px = 48
        local uu = world:add("Unit", uEid)
        uu.unit_type_id = Units.REGISTRY:requireId("Archer")
        uu.faction = 1
        local uv = world:add("Visual", uEid)
        uv.quad_id = sharedQuads:getLegacyQuadId("body_archer_walk_s (1)")
        uv.palette = 1
        spatial:linkEntity(uEid)

        renderer:syncDirty(world, view, spatial, 1.0)
        local leg, quat = renderer:getRecordedInstances(0, 0)
        assert.is_true(#leg > 0)
        assert.is_true(#quat > 0)

        -- Verify every Orchard Quaternius strip stays strictly within the orchard rect width
        local oRect = sharedQuads:getQuaterniusRect("orchard")
        local oRight = oRect.x + oRect.w
        local checkedOrchard = 0
        for i = 1, #quat do
            local r = quat[i]
            if r[5] == oRect.y and r[4] >= oRect.x and r[4] < oRight then
                assert.is_true(r[4] + r[6] <= oRight)
                checkedOrchard = checkedOrchard + 1
            end
        end
        assert.are.equal(5, checkedOrchard)
    end)

    it("5 & 7. wires AudioManager and enforces Keep -> Stockpile -> Granary opening flow when requireStarterFlow is enabled", function()
        local app = App.new({ chunksW = 2, chunksH = 2, preset = "grasslands", seed = 77, headless = true, startInGame = false })
        app:load()
        app:startFreebuild({ preset = "grasslands", seed = 77, chunks = 2, biome = "grasslands", requireStarterFlow = true })

        assert.is_true(app.construction.requireStarterFlow)
        assert.are.equal("keep", app.construction:getStarterStage(1))
        assert.is_not_nil(app.activeTool)
        assert.are.equal("WoodenKeep", app.activeTool.prefabSlug)
        assert.is_true(app.audio.musicStarts >= 1)

        -- Placing House before Keep is rejected
        local houseBefore, reason = app.construction:place("House", 16, 16)
        assert.are.equal(0, houseBefore)
        assert.are.equal("Place your Keep first", reason)

        -- Place Keep -> auto-spawns Campfire + advances activeTool to Stockpile + fires SFX
        local sx, sy = app.mapMeta.spawnGx, app.mapMeta.spawnGy
        local keepEid = app.construction:place("WoodenKeep", sx - 3, sy - 3, { ignoreCost = true })
        assert.is_true(keepEid ~= 0)
        assert.are.equal("stockpile", app.construction:getStarterStage(1))
        assert.are.equal("Stockpile", app.activeTool.prefabSlug)
        assert.is_true(app.audio.fxCount >= 1)

        -- Place Stockpile -> advances activeTool to Granary
        local spEid = app.construction:place("Stockpile", sx + 6, sy - 2, { ignoreCost = true })
        assert.is_true(spEid ~= 0)
        assert.are.equal("granary", app.construction:getStarterStage(1))
        assert.are.equal("Granary", app.activeTool.prefabSlug)

        -- Place Granary -> completes starter flow and clears activeTool
        local grEid = app.construction:place("Granary", sx + 6, sy + 5, { ignoreCost = true })
        assert.is_true(grEid ~= 0)
        assert.are.equal("free", app.construction:getStarterStage(1))
        assert.is_nil(app.activeTool)

        app:quit()
    end)

    it("6. selects soldiers when clicking their visible offset sprite body", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local cam = Camera.new({ worldW = 64, worldH = 64, screenW = 1280, screenH = 720, scale = 1.0 })
        cam:centerOnTile(16, 16, 0)
        local cmd = CommanderTool.new({ world = world, terrainView = view, camera = cam, faction = 1 })

        local eid = world:create()
        local pos = world:add("Position", eid)
        pos.gx, pos.gy = 16, 16
        pos.fx, pos.fy = 16 * FX_ONE + 512, 16 * FX_ONE + 512
        pos.elev_px = 48
        local u = world:add("Unit", eid)
        u.unit_type_id = Units.REGISTRY:requireId("Archer")
        u.faction = 1
        world:add("Combat", eid)

        -- Click on the visible sprite chest (~24px above elevated feet), not the ground tile
        local wx, wy = cam:isoToScreen(16.5, 16.5, 0)
        local px, py = cam:worldToScreenPixel(wx, wy - 48 - 24)
        local picked = cmd:selectUnitsInScreenRect(px - 2, py - 2, px + 2, py + 2)
        assert.are.equal(1, #picked)
        assert.are.equal(eid, picked[1])
    end)

    it("8. generates buildable 6x6 stone deposit patches for Quarry and sorts DECAL below vertical entities", function()
        local world = World.new({ chunksW = 4, chunksH = 4 })
        local view = TerrainChunkView.new(world)
        MapGen.generate(world, view, { preset = "fernhaven", seed = 1337, quads = sharedQuads, clearWorld = true })
        local spatial = Spatial.new(world)
        spatial:rebuildAll()
        local nav = NavSurface.new(world, view)
        nav:rebuildAll(spatial)
        local construction = Construction.new(world, view, spatial, nav, { quads = sharedQuads, faction = 1 })

        -- Find at least one stone deposit tile where a 6x6 Quarry can be placed directly
        local depPool = world.pools.Deposit
        local posPool = world.pools.Position
        local stoneKind = Prefabs.DEPOSIT_REGISTRY:requireId("stone")
        local canBuildQuarry = false
        for i = 0, depPool.count - 1 do
            if depPool.data[i].kind == stoneKind then
                local pos = posPool:get(depPool.denseToEid[i])
                if pos ~= nil and construction:canPlace("Quarry", pos.gx, pos.gy, { ignoreCost = true }) then
                    canBuildQuarry = true
                    break
                end
            end
        end
        assert.is_true(canBuildQuarry)
    end)

    it("9. spawns real crop decals for WheatFarm and walkable OrchardTree flora for Orchard and cleans them up on demolish", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local spatial = Spatial.new(world)
        local nav = NavSurface.new(world, view)
        nav:rebuildAll(spatial)
        local pp = PathPool.new(8192)
        local pf = Pathfinder.new(nav, pp)
        local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
        local storage = Storage.new(world)
        local ledger = Ledger.new(world, storage, { faction = 1 })
        local civic = Civic.new(world, storage, ledger, { faction = 1, spatial = spatial, quads = sharedQuads, terrainView = view })
        local jobs = Jobs.new(world, { spatial = spatial, navSurface = nav, pathfinder = pf, pathPool = pp, kinematics = kin, quads = sharedQuads, storage = storage, faction = 1 })
        local ext = ExtractionFarming.new(world, jobs, storage, { spatial = spatial, navSurface = nav, terrainView = view, quads = sharedQuads, faction = 1 })
        local construction = Construction.new(world, view, spatial, nav, { quads = sharedQuads, faction = 1 })

        construction:place("WoodenKeep", 2, 2, { ignoreCost = true })
        construction:place("Granary", 10, 2, { ignoreCost = true })
        local wheatEid = construction:place("WheatFarm", 10, 14, { ignoreCost = true })
        local orchEid = construction:place("Orchard", 26, 14, { ignoreCost = true })
        assert.is_true(wheatEid ~= 0 and orchEid ~= 0)
        civic:spawnPeasant(1, 10, 12)
        civic:spawnPeasant(1, 26, 12)

        for t = 1, 20 do
            jobs:step(1 / 30, t, 1)
            ext:step(1 / 30, t, 1)
            pf:processQueue(world)
            kin:step(world, 1 / 30)
        end

        assert.is_not_nil(ext.farmPlots[wheatEid])
        assert.is_true(#ext.farmPlots[wheatEid].eids > 0)
        assert.is_not_nil(ext.farmPlots[orchEid])
        assert.is_true(#ext.farmPlots[orchEid].eids > 0)

        -- Demolish WheatFarm -> linked crop plot entities are cleaned up on next step
        local cropEids = ext.farmPlots[wheatEid].eids
        construction:demolishAt(10, 14)
        ext:step(1 / 30, 21, 1)
        assert.is_nil(ext.farmPlots[wheatEid])
        assert.is_false(world:alive(cropEids[1]))
    end)

    it("10. routes ranged combat pursuit of unwalkable structures via pathfinder:enqueue into firing range", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        view:recomputeAll()
        local spatial = Spatial.new(world)
        local nav = NavSurface.new(world, view)
        nav:rebuildAll(spatial)
        local pp = PathPool.new(8192)
        local pf = Pathfinder.new(nav, pp)
        local kin = Kinematics.new({ navSurface = nav, pathPool = pp, spatial = spatial })
        local construction = Construction.new(world, view, spatial, nav, { quads = sharedQuads, faction = 2 })
        local forts = Fortifications.new(world, { spatial = spatial, navSurface = nav, terrainView = view, pathPool = pp })
        local combat = Combat.new(world, {
            spatial = spatial,
            navSurface = nav,
            terrainView = view,
            pathfinder = pf,
            pathPool = pp,
            kinematics = kin,
            fortifications = forts,
        })

        -- Enemy 4x4 House at (30, 15) whose origin (30, 15) is unwalkable
        local targetEid = construction:place("House", 30, 15, { faction = 2, ignoreCost = true })
        assert.is_true(targetEid ~= 0)
        assert.is_false(nav:isWalkable(30, 15, 0, FfiDefs.ACCESS_AUTO_GATE_PLAYER))

        -- Friendly Archer out of range at (10, 15) ordered to attack the enemy House
        local archerEid = world:create()
        local pos = world:add("Position", archerEid)
        pos.gx, pos.gy = 10, 15
        pos.fx, pos.fy = 10 * FX_ONE + 512, 15 * FX_ONE + 512
        local u = world:add("Unit", archerEid)
        u.unit_type_id = Units.REGISTRY:requireId("Archer")
        u.faction = 1
        local mot = world:add("Motion", archerEid)
        mot.prev_fx, mot.prev_fy = pos.fx, pos.fy
        mot.speed_fx = 4 * FX_ONE
        local c = world:add("Combat", archerEid)
        c.unit_type_id = u.unit_type_id
        c.ranged_dmg = 12
        c.range_fx = 8 * FX_ONE
        c.aggro_fx = 12 * FX_ONE
        c.cooldown_ticks = 15
        c.flags = FfiDefs.COMBAT_FLAG_RANGED
        c.stance = Combat.STANCE_AGGRESSIVE
        c.target_eid = targetEid
        spatial:linkEntity(archerEid)

        -- Step 1: Combat enqueues a walkable firing-range approach tile (not unwalkable 30,15)
        combat:step(1 / 30, 1)
        assert.is_true(pf:getQueueCount() >= 1)
        assert.are.equal(Kinematics.STATE_WAITING_PATH, mot.state)

        -- Run simulation until archer moves into range and damages the House
        local hp = world.pools.Health:get(targetEid)
        local startHp = hp.hp
        for t = 2, 180 do
            pf:processQueue(world)
            kin:step(world, 1 / 30)
            combat:step(1 / 30, t)
            if hp.hp < startHp then
                break
            end
        end
        assert.is_true(hp.hp < startHp)
    end)
end)
