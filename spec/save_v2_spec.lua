-- Phase 3 specs: SKV2 binary FFI save/load, LZ4 compression, CRC32 validation,
-- atomic .tmp/.bak commit, metadata listing, zero-mutation rejection, and derived-cache rebuild.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local globalsBefore = {}
for k in pairs(_G) do
    globalsBefore[k] = true
end

local Save = require("src.core.save")
local Clock = require("src.core.clock")
local World = require("src.ecs.world")
local FfiDefs = require("src.ecs.ffi_defs")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local MapGen = require("src.sim.mapgen")
local Prefabs = require("src.data.prefabs")
local Config = require("src.terrain.TerrainConfig")

local globalsLeaked = {}
for k in pairs(_G) do
    if not globalsBefore[k] then
        globalsLeaked[#globalsLeaked + 1] = k
    end
end

local function makePopulatedWorld()
    local world = World.new({ chunksW = 2, chunksH = 2, maxEntities = 4096 })
    local view = TerrainChunkView.new(world)
    local spatial = Spatial.new(world)
    local nav = NavSurface.new(world, view)
    local clock = Clock.new({ hz = 30 })

    view:setElevation(5, 6, 1.0)
    view:setBiomeId(8, 9, Config.BIOME_ID.water)
    view:recomputeAll()

    -- Spawn a StoneGate, a Moat, a Drawbridge, and a Unit with Motion & StoragePad
    local gateEid = world:create()
    local gp = world:add("Position", gateEid)
    gp.gx, gp.gy, gp.fx, gp.fy = 10, 10, 10 * 1024 + 512, 10 * 1024 + 512
    local gs = world:add("Structure", gateEid)
    gs.prefab_id = Prefabs.REGISTRY:requireId("StoneGateEast")
    gs.faction = 1
    local gf = world:add("Fortification", gateEid)
    gf.walk_height = 48
    gf.overpass_height = 48
    gf.gate_mode = NavSurface.GATE_MODE_LOCKED_CLOSED
    gf.gate_open = 0
    gf.owner_faction = 1

    local moatEid = world:create()
    local mp = world:add("Position", moatEid)
    mp.gx, mp.gy, mp.fx, mp.fy = 20, 20, 20 * 1024 + 512, 20 * 1024 + 512
    world:add("Structure", moatEid).prefab_id = Prefabs.REGISTRY:requireId("Moat")

    local bridgeEid = world:create()
    local bp = world:add("Position", bridgeEid)
    bp.gx, bp.gy, bp.fx, bp.fy = 20, 20, 20 * 1024 + 512, 20 * 1024 + 512
    world:add("Structure", bridgeEid).prefab_id = Prefabs.REGISTRY:requireId("DrawbridgeEast")
    local bf = world:add("Fortification", bridgeEid)
    bf.gate_open = 1

    local unitEid = world:create()
    local up = world:add("Position", unitEid)
    up.gx, up.gy, up.fx, up.fy, up.dir, up.layer = 4, 4, 4 * 1024 + 256, 4 * 1024 + 768, 3, 0
    local um = world:add("Motion", unitEid)
    um.speed_fx = 2458
    um.goal_gx, um.goal_gy = 12, 12
    local uh = world:add("Health", unitEid)
    uh.hp, uh.max_hp, uh.armor, uh.faction = 75, 100, 4, 1
    local uu = world:add("Unit", unitEid)
    uu.unit_type_id, uu.faction, uu.palette = 5, 1, 2
    local uv = world:add("Visual", unitEid)
    uv.quad_id, uv.anim_id, uv.frame, uv.flags = 123, 7, 3, 1

    local padEid = world:create()
    local pad = world:add("StoragePad", padEid)
    pad.pad_kind = 1
    pad.slot_cap = 16
    pad.slots[0].variant_id = 3
    pad.slots[0].qty = 42

    -- Destroy one temp entity so free-list / generations are non-trivial.
    local tmp = world:create()
    world:destroy(tmp)

    clock:setTick(9876)
    spatial:rebuildAll()
    nav:rebuildAll(spatial)

    return world, view, spatial, nav, clock, {
        gateEid = gateEid,
        moatEid = moatEid,
        bridgeEid = bridgeEid,
        unitEid = unitEid,
        padEid = padEid,
        deadEid = tmp,
    }
end

describe("SKV2 Binary FFI Save/Load", function()
    it("causes zero _G mutations on require", function()
        assert.are.same({}, globalsLeaked)
    end)

    it("round-trips authoritative ECS state bit-identically with LZ4 compression and rebuilds derived caches", function()
        local w1, v1, s1, n1, c1, ids = makePopulatedWorld()
        local blob, info = Save.encode(w1, {
            tick = c1:getTick(),
            seed = 777123,
            meta = { name = "RoundTrip Test", preset = "fernhaven" },
        })

        assert.are.equal("SKV2", blob:sub(1, 4))
        assert.are.equal(Save.SCHEMA_VERSION, info.schemaVersion)
        assert.are.equal(Save.COMPRESSION_LZ4, info.compression)
        assert.is_true(info.compressedLen < info.uncompressedLen)

        local decoded, derr = Save.decode(blob)
        assert.is_nil(derr)
        assert.are.equal(9876, decoded.header.tick)
        assert.are.equal(777123, decoded.header.seed)
        assert.are.equal("RoundTrip Test", decoded.meta.name)
        assert.are.equal("fernhaven", decoded.meta.preset)

        -- Load into a fresh world with a stale PathPool handle that must be invalidated.
        local w2 = World.new({ chunksW = 2, chunksH = 2, maxEntities = 4096 })
        local v2 = TerrainChunkView.new(w2)
        local s2 = Spatial.new(w2)
        local n2 = NavSurface.new(w2, v2)
        local c2 = Clock.new({ hz = 30 })
        local pp2 = PathPool.new(1024)
        local staleHandle = pp2:alloc(8)
        assert.is_true(pp2:isValid(staleHandle))

        local ok, aerr = Save.applyToWorld(decoded, w2, {
            clock = c2,
            terrainView = v2,
            spatial = s2,
            navSurface = n2,
            pathPool = pp2,
        })
        assert.is_true(ok, tostring(aerr))
        assert.are.equal(9876, c2:getTick())
        assert.is_false(pp2:isValid(staleHandle))
        assert.are.equal(0, pp2:getActiveCount())

        -- Verify exact generational entity directory parity.
        assert.are.equal(w1:getAliveCount(), w2:getAliveCount())
        assert.is_false(w2:alive(ids.deadEid))
        assert.is_true(w2:alive(ids.unitEid))
        assert.is_true(w2:alive(ids.gateEid))

        -- Verify every authoritative pool matches byte-for-byte.
        for i = 1, #w1.poolList do
            local p1 = w1.poolList[i]
            local p2 = w2:getPool(p1.name)
            local cnt1, _, eids1, data1 = p1:exportBytes()
            local cnt2, _, eids2, data2 = p2:exportBytes()
            assert.are.equal(cnt1, cnt2, "count mismatch in pool " .. p1.name)
            assert.are.equal(eids1, eids2, "eids mismatch in pool " .. p1.name)
            assert.are.equal(data1, data2, "data mismatch in pool " .. p1.name)
        end

        -- Verify derived terrain, spatial & nav caches match exactly after rebuild.
        assert.are.equal(v1:getElevation(5, 6), v2:getElevation(5, 6))
        assert.are.equal(v1:getBiomeId(8, 9), v2:getBiomeId(8, 9))
        assert.are.equal(s1:countAt(20, 20), s2:countAt(20, 20))
        assert.are.equal(n1:getCell(10, 10).access_flags, n2:getCell(10, 10).access_flags)
        assert.are.equal(n1:getCell(10, 10).overpass_height1, n2:getCell(10, 10).overpass_height1)
        assert.are.equal(n1:getCell(20, 20).walkable0, n2:getCell(20, 20).walkable0)
        assert.are.equal(42, w2:get("StoragePad", ids.padEid).slots[0].qty)
        assert.are.equal(75, w2:get("Health", ids.unitEid).hp)
        assert.are.equal(123, w2:get("Visual", ids.unitEid).quad_id)
    end)

    it("rejects corrupted, truncated, wrong-magic, wrong-schema, and mismatched snapshots without mutating World", function()
        local w1 = makePopulatedWorld()
        local blob = Save.encode(w1, { tick = 42, seed = 99 })

        -- Wrong magic
        local badMagic = "SKV1" .. blob:sub(5)
        local d, err = Save.decode(badMagic)
        assert.is_nil(d)
        assert.is_string(err)

        -- Wrong schema version byte
        local badVer = blob:sub(1, 4) .. string.char(99, 0, 0, 0) .. blob:sub(9)
        d, err = Save.decode(badVer)
        assert.is_nil(d)
        assert.is_string(err)

        -- Truncated payload
        d, err = Save.decode(blob:sub(1, #blob - 1))
        assert.is_nil(d)
        assert.is_string(err)

        -- Corrupted last byte (LZ4/CRC failure)
        local lastByte = blob:byte(#blob)
        local flipped = blob:sub(1, #blob - 1) .. string.char((lastByte + 1) % 256)
        d, err = Save.decode(flipped)
        assert.is_nil(d)
        assert.is_string(err)

        -- Uncompressed CRC32 mismatch detection
        local rawBlob = Save.encode(w1, { tick = 42, seed = 99, compression = Save.COMPRESSION_NONE })
        local rb = rawBlob:byte(#rawBlob)
        local badCrc = rawBlob:sub(1, #rawBlob - 1) .. string.char((rb + 1) % 256)
        d, err = Save.decode(badCrc)
        assert.is_nil(d)
        assert.matches("CRC32", err)

        -- World mismatch leaves target world completely intact.
        local decoded = Save.decode(blob)
        assert.is_not_nil(decoded)
        local target = World.new({ chunksW = 3, chunksH = 3, maxEntities = 4096 })
        local sentinel = target:create()
        target:add("Health", sentinel).hp = 321

        local ok, aerr = Save.applyToWorld(decoded, target)
        assert.is_false(ok)
        assert.is_string(aerr)
        assert.are.equal(1, target:getAliveCount())
        assert.are.equal(321, target:get("Health", sentinel).hp)
    end)

    it("supports atomic disk save/overwrite/.bak, metadata listing without decompression, and path safety", function()
        local slot = "__skv2_test_slot__"
        Save.delete(slot)

        -- Path traversal rejected
        local badOk = Save.save(makePopulatedWorld(), "../escape")
        assert.is_false(badOk)
        badOk = Save.save(makePopulatedWorld(), "dir/file")
        assert.is_false(badOk)
        badOk = Save.load(makePopulatedWorld(), "../escape")
        assert.is_false(badOk)

        local w1, _, _, _, c1, ids = makePopulatedWorld()
        local ok1, info1 = Save.save(w1, slot, {
            tick = c1:getTick(),
            seed = 1234,
            meta = { name = "First Save", preset = "grasslands" },
        })
        assert.is_true(ok1, tostring(info1))
        assert.is_not_nil(love.filesystem.getInfo(info1.path))
        assert.is_nil(love.filesystem.getInfo(info1.path .. ".tmp"))

        -- Second save rotates first save into .bak atomically
        w1:get("Health", ids.unitEid).hp = 19
        local ok2, info2 = Save.save(w1, slot, {
            tick = 10000,
            seed = 1234,
            meta = { name = "Second Save", preset = "grasslands" },
        })
        assert.is_true(ok2, tostring(info2))
        assert.is_not_nil(love.filesystem.getInfo(info2.path .. ".bak"))

        -- Metadata read & listSaves work directly from header
        local metaEntry, merr = Save.readMetadata(slot)
        assert.is_nil(merr)
        assert.are.equal(10000, metaEntry.header.tick)
        assert.are.equal("Second Save", metaEntry.meta.name)

        local list = Save.listSaves()
        local found = false
        for i = 1, #list do
            if list[i].slot == slot then
                found = true
                assert.are.equal("Second Save", list[i].meta.name)
            end
        end
        assert.is_true(found)

        local w2 = World.new({ chunksW = 2, chunksH = 2, maxEntities = 4096 })
        local lok, lres = Save.load(w2, slot)
        assert.is_true(lok, tostring(lres))
        assert.are.equal(10000, lres.header.tick)
        assert.are.equal(19, w2:get("Health", ids.unitEid).hp)

        -- Clean up test files
        assert.is_true(Save.delete(slot))
        assert.is_nil(love.filesystem.getInfo(info1.path))
        assert.is_nil(love.filesystem.getInfo(info1.path .. ".bak"))
    end)

    it("encodes and decodes a generated 8x8-chunk (256x256) fernhaven world cleanly", function()
        local world = World.new({ chunksW = 8, chunksH = 8, maxEntities = FfiDefs.MAX_ENTITIES })
        local view = TerrainChunkView.new(world)
        local meta = MapGen.generate(world, view, { preset = "fernhaven", seed = 1337 })

        local blob, info = Save.encode(world, { tick = 150, seed = meta.seed, meta = { preset = meta.preset } })
        assert.is_true(info.compressedLen < info.uncompressedLen)

        local decoded, derr = Save.decode(blob)
        assert.is_nil(derr)
        assert.are.equal(world:getAliveCount(), decoded.header.aliveCount)
        assert.are.equal(150, decoded.header.tick)
    end)

    it("round-trips escaped backslashes/newlines in SKV2 metadata and numeric digit keybinds", function()
        local w = makePopulatedWorld()
        local tricky = "line1\\nliteral\nreal=eq\\end"
        local blob = Save.encode(w, { tick = 12, seed = 9, meta = { note = tricky } })
        local decoded, derr = Save.decode(blob)
        assert.is_nil(derr)
        assert.are.equal(tricky, decoded.meta.note)

        local KeybindManager = require("src.core.keybinds")
        local kb = KeybindManager.new({ hotkeys = { speed_1 = 9, speed_2 = 9, speed_4 = "2" } })
        assert.are.equal("9", kb:getKey("speed_1"))
        assert.are.equal("2", kb:getKey("speed_4"))
        -- Duplicate numeric/string collision leaves speed_2 unbound (default "2" already taken) instead of duplicating
        assert.are.equal("", kb:getKey("speed_2"))
    end)
end)