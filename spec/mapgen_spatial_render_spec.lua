-- Phase 2 specs for ProceduralMapGen, DerivedSpatialSystem, Camera, WorldSpriteRenderer, and App.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local bit = require("bit")
local World = require("src.ecs.world")
local FfiDefs = require("src.ecs.ffi_defs")
local Quads = require("src.assets.quads")
local Prefabs = require("src.data.prefabs")
local VisualFlags = require("src.core.visual_flags")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local MapGen = require("src.sim.mapgen")
local Camera = require("src.render.camera")
local WorldSpriteRenderer = require("src.render.world_renderer")
local App = require("src.app")

local sharedQuads = Quads.getDefault()

describe("Phase 2: ProceduralMapGen Determinism & Presets", function()
    it("generates byte-identical TerrainChunks and entity counts for the same seed", function()
        local w1 = World.new({ chunksW = 4, chunksH = 4 })
        local v1 = TerrainChunkView.new(w1)
        local m1 = MapGen.generate(w1, v1, { preset = "fernhaven", seed = 2026, quads = sharedQuads })

        local w2 = World.new({ chunksW = 4, chunksH = 4 })
        local v2 = TerrainChunkView.new(w2)
        local m2 = MapGen.generate(w2, v2, { preset = "fernhaven", seed = 2026, quads = sharedQuads })

        assert.are.equal(m1.floraCount, m2.floraCount)
        assert.are.equal(m1.depositCount, m2.depositCount)
        assert.is_true(m1.floraCount > 50)
        assert.is_true(m1.depositCount > 10)
        assert.is_true(m1.flatStats.meetsPad)

        local _, _, _, b1 = w1:getPool("TerrainChunk"):exportBytes()
        local _, _, _, b2 = w2:getPool("TerrainChunk"):exportBytes()
        assert.are.equal(b1, b2)

        -- Different seed changes terrain deterministically
        local w3 = World.new({ chunksW = 4, chunksH = 4 })
        local v3 = TerrainChunkView.new(w3)
        MapGen.generate(w3, v3, { preset = "fernhaven", seed = 9999, quads = sharedQuads })
        local _, _, _, b3 = w3:getPool("TerrainChunk"):exportBytes()
        assert.is_true(b1 ~= b3)
    end)

    it("generates valid playable grasslands preset with open central keep pad", function()
        local w = World.new({ chunksW = 4, chunksH = 4 })
        local v = TerrainChunkView.new(w)
        local meta = MapGen.generate(w, v, { preset = "grasslands", seed = 4242, quads = sharedQuads })
        assert.are.equal("grasslands", meta.preset)
        assert.is_true(meta.flatStats.flatRatio >= 0.70)
        assert.is_true(meta.flatStats.meetsPad)
        assert.is_true(meta.floraCount > 20)
        assert.is_true(meta.depositCount > 10)
        assert.is_true(v:canPlaceFootprint(meta.spawnGx - 4, meta.spawnGy - 4, 8, 8, false))
    end)
end)

describe("Phase 2: DerivedSpatialSystem", function()
    it("indexes multiple entities per tile via intrusive FFI linked lists and prunes stale links", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local spatial = Spatial.new(world)
        local e1 = world:create()
        local p1 = world:add("Position", e1)
        p1.gx, p1.gy = 10, 12

        local e2 = world:create()
        local p2 = world:add("Position", e2)
        p2.gx, p2.gy = 10, 12

        local e3 = world:create()
        local p3 = world:add("Position", e3)
        p3.gx, p3.gy = 40, 40

        spatial:rebuildAll()
        assert.are.equal(2, spatial:countAt(10, 12))
        assert.are.equal(1, spatial:countAt(40, 40))

        -- Incremental O(1) relocate moves e2 to (15, 16)
        assert.is_true(spatial:relocate(e2, 15, 16))
        assert.are.equal(1, spatial:countAt(10, 12))
        assert.are.equal(1, spatial:countAt(15, 16))

        -- Destroying e1 skips stale node immediately and sync rebuilds cleanly
        world:destroy(e1)
        assert.are.equal(0, spatial:countAt(10, 12))
        assert.is_true(spatial:sync())
        assert.are.equal(0, spatial:getHead(10, 12))

        -- Chunk iteration finds e3 inside chunk (1, 1)
        local seen = {}
        spatial:forEachInChunk(1, 1, function(eid)
            seen[#seen + 1] = eid
        end)
        assert.are.same({ e3 }, seen)
    end)
end)

describe("Phase 2: Camera Transforms & Eased Zoom", function()
    it("round-trips grid <-> world <-> screen pixel transforms cleanly", function()
        local cam = Camera.new({ worldW = 256, worldH = 256, screenW = 1280, screenH = 720, scale = 1.25 })
        cam:centerOnTile(128, 128, 0.0)
        local px, py = cam:worldToScreenPixel(cam.viewX, cam.viewY)
        assert.is_near(640, px, 1e-3)
        assert.is_near(360, py, 1e-3)
        local gx, gy = cam:screenPixelToGrid(640, 360)
        assert.is_near(128, gx, 1e-3)
        assert.is_near(128, gy, 1e-3)

        -- Eased zoom clamps to [0.3, 4.0]
        cam:zoom(1)
        for _ = 1, 10 do cam:update(0.05, {}) end
        assert.is_true(cam.scale > 1.25)
        cam:zoom(100)
        for _ = 1, 10 do cam:update(0.05, {}) end
        assert.are.equal(4.0, cam.scale)
        cam:zoom(-100)
        for _ = 1, 10 do cam:update(0.05, {}) end
        assert.are.equal(0.3, cam.scale)
    end)

    it("pans smoothly via WASD and right-mouse drag", function()
        local cam = Camera.new({ worldW = 256, worldH = 256, screenW = 1280, screenH = 720, scale = 1.0, enableEdgePan = false })
        cam:centerOnTile(100, 100, 0)
        local startX = cam.viewX
        cam:update(0.1, {
            isDown = function(k) return k == "d" end,
            isMouseDown = function() return false end,
            getMousePosition = function() return 640, 360 end,
        })
        assert.is_true(cam.viewX > startX)
    end)
end)

describe("Phase 2: WorldSpriteRenderer Dual-Atlas, Strips & Cutaway", function()
    it("routes legacy & Quaternius sprites, emits 16px strips without *Alias entities, and swaps interiors", function()
        local world = World.new({ chunksW = 2, chunksH = 2 })
        local view = TerrainChunkView.new(world)
        local spatial = Spatial.new(world)
        local renderer = WorldSpriteRenderer.new({
            quads = sharedQuads,
            headless = true,
            recordInstances = true,
            chunksW = 2,
            chunksH = 2,
        })

        -- 1. Legacy decal sprite (pitch)
        local eLegacy = world:create()
        local pl = world:add("Position", eLegacy)
        pl.gx, pl.gy = 4, 4
        pl.fx, pl.fy = 4 * FfiDefs.FX_ONE + 512, 4 * FfiDefs.FX_ONE + 512
        local vl = world:add("Visual", eLegacy)
        vl.quad_id = sharedQuads:getLegacyQuadId("pitch_animation (1)")
        vl.flags = VisualFlags.DECAL

        -- 2. Quaternius 6x6 structure with MULTI_STRIP (1 single ECS entity -> 11 strips!)
        local apoDef = Prefabs.getBySlug("Apothecary")
        local eStruct = world:create()
        local ps = world:add("Position", eStruct)
        ps.gx, ps.gy = 10, 10
        ps.fx, ps.fy = 10 * FfiDefs.FX_ONE + 512, 10 * FfiDefs.FX_ONE + 512
        local fp = world:add("Footprint", eStruct)
        fp.w, fp.h = apoDef.w, apoDef.h
        local st = world:add("Structure", eStruct)
        st.prefab_id = apoDef.id
        local vs = world:add("Visual", eStruct)
        vs.quad_id = sharedQuads:getQuaterniusQuadId(apoDef.visual.quaterniusKey)
        vs.flags = bit.bor(VisualFlags.QUATERNIUS, VisualFlags.MULTI_STRIP)

        spatial:rebuildAll()
        renderer:syncDirty(world, view, spatial)
        local legInst, quatInst = renderer:getRecordedInstances(0, 0)
        assert.are.equal(1, #legInst)
        assert.are.equal(2 * apoDef.w - 1, #quatInst)
        -- Still only 2 authoritative ECS entities (zero *Alias entities!)
        assert.are.equal(2 + 4, world:getAliveCount()) -- 4 terrain chunks + 2 discrete entities
        -- All strip instances share identical screen-space Y
        local stripY = quatInst[1][2]
        for i = 2, #quatInst do
            assert.is_near(stripY, quatInst[i][2], 1e-3)
        end

        -- Flip INTERIOR flag -> cutaway swap emits interior quad without spawning a *Cooking entity
        local extQx, extQy = quatInst[1][4], quatInst[1][5]
        vs.flags = bit.bor(VisualFlags.QUATERNIUS, VisualFlags.INTERIOR)
        world:markChunkDirty(0, 0)
        renderer:syncDirty(world, view, spatial)
        local _, quatInt = renderer:getRecordedInstances(0, 0)
        assert.are.equal(1, #quatInt)
        local intRect = sharedQuads:getQuaterniusRect(apoDef.visual.interiorKey)
        assert.is_not_nil(intRect)
        assert.are.equal(intRect.x, quatInt[1][4])
        assert.are.equal(intRect.y, quatInt[1][5])
        assert.is_true(extQx ~= quatInt[1][4] or extQy ~= quatInt[1][5])

        -- Verify ECS Visual struct contains zero GPU references
        assert.are.equal("cdata", type(vs))
        assert.is_false(pcall(function() return vs.vertId end))
        assert.is_false(pcall(function() return vs.instancemesh end))
    end)
end)

describe("Phase 2: App Shell Headless Lifecycle", function()
    it("boots, updates, switches presets, toggles debug overlays, and shuts down with zero _G leaks", function()
        local before = {}
        for k in pairs(_G) do before[k] = true end

        local app = App.new({ chunksW = 4, chunksH = 4, preset = "fernhaven", seed = 1337, headless = true, quads = sharedQuads })
        app:load()
        assert.is_true(app.loaded)
        assert.is_true(app.spriteRenderer:getChunkStats().totalInstances > 50)

        app:update(1 / 30, {})
        app:update(1 / 30, {})
        assert.are.equal(2, app.clock:getTick())

        app:keypressed("f7", "f7", false)
        assert.are.equal(1, app.dualGrid.debugView)
        app:keypressed("f8", "f8", false)
        assert.is_true(app.debugOverlay:isActive())
        app:keypressed("f6", "f6", false)
        assert.are.equal("grasslands", app.mapMeta.preset)
        app:keypressed("r", "r", false)
        assert.are.equal(1337 + 97, app.mapMeta.seed)
        app:quit()

        for k in pairs(_G) do
            assert.is_true(before[k], "App leaked global: " .. tostring(k))
        end
    end)
end)
