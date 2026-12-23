local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

local DualGridMesh = require("terrain.DualGridMesh")
local DualGridRenderer = require("terrain.DualGridRenderer")
local TerrainGrid = require("terrain.TerrainGrid")
local UniformCache = require("shaders.UniformCache")
local Object = require("objects.Object")
local Structure = require("objects.Structure")

local function makeMockShader(validUniforms, failUniforms)
    local hasCalls = {}
    local sends = {}
    local sentTableRefs = {}
    local shader = {
        hasUniform = function(_, name)
            hasCalls[name] = (hasCalls[name] or 0) + 1
            if validUniforms == nil then
                return true
            end
            return validUniforms[name] == true
        end,
        send = function(_, name, ...)
            if failUniforms and failUniforms[name] then
                error("forced send failure for " .. tostring(name))
            end
            local first = select(1, ...)
            sends[#sends + 1] = { name = name, args = { ... } }
            if type(first) == "table" then
                sentTableRefs[name] = sentTableRefs[name] or {}
                sentTableRefs[name][#sentTableRefs[name] + 1] = first
            end
        end,
    }
    return shader, hasCalls, sends, sentTableRefs
end

describe("PRF-02: DualGridMesh per-chunk elevation bounds & shader optimization", function()
    it("marks flat chunks with tight [0, 0] elevation bounds in vertices", function()
        local grid = TerrainGrid:new(96, 96)
        local mesh = DualGridMesh:new(96, 96)
        mesh:rebuildDirtyFromGrid(grid, 0, 0)

        local lo, hi = mesh:getChunkElevationBounds(0, 0)
        assert.are.equal(0.0, lo)
        assert.are.equal(0.0, hi)
        assert.is_true(mesh:isChunkFlat(0, 0))

        local verts = mesh.chunkVerts[0][0]
        assert.are.equal(6, #verts)
        for i = 1, 6 do
            assert.are.equal(0.0, verts[i][9])
            assert.are.equal(0.0, verts[i][10])
        end
    end)

    it("keeps distant flat chunks flat even when another chunk has high terrain", function()
        local grid = TerrainGrid:new(96, 96)
        for ty = 70, 80 do
            for tx = 70, 80 do
                grid:setElevation(tx, ty, 4.0)
            end
        end
        local mesh = DualGridMesh:new(96, 96)
        mesh:rebuildDirtyFromGrid(grid, 0, 0)

        -- Chunk (0, 0) covers [0..31, 0..31] + ray shift <= 5 -> max tile 37, far from mountain at 70..80
        assert.is_true(mesh:isChunkFlat(0, 0))
        local lo0, hi0 = mesh:getChunkElevationBounds(0, 0)
        assert.are.equal(0.0, lo0)
        assert.are.equal(0.0, hi0)

        -- Mountain chunk (2, 2) covers [64..95, 64..95] and must see [0.0, 4.0]
        assert.is_false(mesh:isChunkFlat(2, 2))
        local lo2, hi2 = mesh:getChunkElevationBounds(2, 2)
        assert.are.equal(0.0, lo2)
        assert.are.equal(4.0, hi2)
    end)

    it("propagates conservative bounds to NW neighbor chunks reachable by column ray", function()
        local grid = TerrainGrid:new(64, 64)
        -- Tile (33, 33) is in chunk (1, 1) but at height 4.0 its column ray reaches p0 = (29, 29) in chunk (0, 0)
        grid:setElevation(33, 33, 4.0)
        local mesh = DualGridMesh:new(64, 64)
        mesh:rebuildDirtyFromGrid(grid, 0, 0)

        assert.is_false(mesh:isChunkFlat(0, 0))
        local _, hi0 = mesh:getChunkElevationBounds(0, 0)
        assert.are.equal(4.0, hi0)
    end)

    it("includes VertexElevBounds and clamped post-parallax derivatives in dual_grid_terrain.glsl", function()
        local src = love.filesystem.read("shaders/dual_grid_terrain.glsl")
        assert.is_string(src)
        assert.is_truthy(src:find("attribute vec2 VertexElevBounds;", 1, true))
        assert.is_truthy(src:find("varying vec2 v_chunkElevBounds;", 1, true))
        assert.is_truthy(src:find("dFdx(hitUv)", 1, true))
        assert.is_truthy(src:find("dFdy(hitUv)", 1, true))
        assert.is_truthy(src:find("MAX_DERIV_SCALE", 1, true))

        -- When running under a real GL context (e.g. Xvfb), verify the shader actually compiles
        if love and love.graphics and love.graphics.newShader and love.graphics.getSupported then
            local okSup, supported = pcall(love.graphics.getSupported)
            if okSup and type(supported) == "table" and supported.glsl3 then
                local okSh, shOrErr = pcall(love.graphics.newShader, "shaders/dual_grid_terrain.glsl")
                assert.is_true(okSh, "dual_grid_terrain.glsl failed to compile: " .. tostring(shOrErr))
                if shOrErr and shOrErr.release then
                    pcall(shOrErr.release, shOrErr)
                end
            end
        end
    end)
end)

describe("PRF-03: UniformCache deduplication, buffer reuse, and log-once errors", function()
    it("caches hasUniform once per name and skips unchanged scalar/vector/array sends", function()
        local shader, hasCalls, sends, sentRefs = makeMockShader({
            u_time = true,
            u_mapSize = true,
            u_sunDir = true,
            u_allowRotation = true,
        })
        local logs = {}
        local uc = UniformCache.new(shader, "test_shader", function(msg)
            logs[#logs + 1] = msg
        end)

        assert.is_true(uc:sendIfChanged("u_time", 1.0))
        assert.is_false(uc:sendIfChanged("u_time", 1.0))
        assert.is_true(uc:sendIfChanged("u_time", 2.0))
        assert.are.equal(1, hasCalls.u_time)

        -- Vec2 buffer reuse & dirty skip
        assert.is_true(uc:sendVec2IfChanged("u_mapSize", 64, 64))
        assert.is_false(uc:sendVec2IfChanged("u_mapSize", 64, 64))
        assert.is_true(uc:sendVec2IfChanged("u_mapSize", 128, 64))
        assert.are.equal(2, #sentRefs.u_mapSize)
        assert.are.equal(sentRefs.u_mapSize[1], sentRefs.u_mapSize[2])

        -- Vec3 buffer reuse & dirty skip
        assert.is_true(uc:sendVec3IfChanged("u_sunDir", 0.1, 0.2, 0.9))
        assert.is_false(uc:sendVec3IfChanged("u_sunDir", 0.1, 0.2, 0.9))
        assert.is_true(uc:sendVec3IfChanged("u_sunDir", 0.2, 0.2, 0.9))
        assert.are.equal(2, #sentRefs.u_sunDir)
        assert.are.equal(sentRefs.u_sunDir[1], sentRefs.u_sunDir[2])

        -- Array dirty skip
        local lut = { 1, 1, 1, 1, 1, 1, 0, 0 }
        assert.is_true(uc:sendArrayIfChanged("u_allowRotation", lut))
        assert.is_false(uc:sendArrayIfChanged("u_allowRotation", lut))
        lut[7] = 1
        assert.is_true(uc:sendArrayIfChanged("u_allowRotation", lut))

        -- Missing uniform cached once, never sent
        assert.is_false(uc:sendIfChanged("u_missing", 42))
        assert.is_false(uc:sendIfChanged("u_missing", 43))
        assert.are.equal(1, hasCalls.u_missing)

        assert.are.equal(0, #logs)
        assert.are.equal(8, #sends)
    end)

    it("logs shader send errors once per uniform name instead of silently swallowing them", function()
        local shader = makeMockShader({ u_bad = true }, { u_bad = true })
        local logs = {}
        local uc = UniformCache.new(shader, "broken_shader", function(msg)
            logs[#logs + 1] = msg
        end)

        assert.is_false(uc:send("u_bad", 1))
        assert.is_false(uc:send("u_bad", 2))
        assert.is_false(uc:send("u_bad", 3))
        assert.are.equal(1, #logs)
        assert.is_truthy(logs[1]:find("u_bad", 1, true))
        assert.are.equal(3, uc:getStats().errors)
    end)

    it("DualGridRenderer:sendUniforms skips static uniforms on subsequent frames", function()
        local prevShader = DualGridRenderer.shader
        local prevCache = DualGridRenderer.uniformCache
        local prevMapW, prevMapH = DualGridRenderer.mapW, DualGridRenderer.mapH
        local prevSdf = DualGridRenderer.sdfAtlas
        local prevTime = DualGridRenderer.elapsedTime

        local shader, _, sends = makeMockShader(nil)
        local grid = TerrainGrid:new(32, 32)
        DualGridRenderer.shader = shader
        DualGridRenderer.uniformCache = nil
        DualGridRenderer.mapW = 32
        DualGridRenderer.mapH = 32
        DualGridRenderer.sdfAtlas = "mock_sdf"
        DualGridRenderer.elapsedTime = 1.0

        DualGridRenderer:sendUniforms(grid, "mock_cm", "mock_lm")
        local firstFrameSends = #sends
        assert.is_true(firstFrameSends >= 30)

        -- Second frame: only elapsedTime changes -> only u_time should be sent
        DualGridRenderer.elapsedTime = 1.016
        DualGridRenderer:sendUniforms(grid, "mock_cm", "mock_lm")
        assert.are.equal(firstFrameSends + 1, #sends)
        assert.are.equal("u_time", sends[#sends].name)

        DualGridRenderer.shader = prevShader
        DualGridRenderer.uniformCache = prevCache
        DualGridRenderer.mapW = prevMapW
        DualGridRenderer.mapH = prevMapH
        DualGridRenderer.sdfAtlas = prevSdf
        DualGridRenderer.elapsedTime = prevTime
    end)
end)

describe("ARC-05: Alias IS_ALIAS / unserializable flags replace hardcoded Object.lua chain", function()
    it("removes the hardcoded Alias exclusion chain from objects/Object.lua", function()
        local src = love.filesystem.read("objects/Object.lua")
        assert.is_string(src)
        assert.is_nil(src:find('data.className ~= "ApothecaryAlias"', 1, true))
        assert.is_nil(src:find('string.find(data.className or tostring(self.class), "Alias")', 1, true))
    end)

    it("serializes serializable aliases and skips unserializable aliases via class flags", function()
        local SerializableAlias = _G.class("CustomTestSerializableAlias", Structure)
        SerializableAlias.static.IS_ALIAS = true

        local UnserializableAlias = _G.class("CustomTestUnserializableAlias", Structure)
        UnserializableAlias.static.IS_ALIAS = true
        UnserializableAlias.static.unserializable = true

        local okInst = SerializableAlias:allocate()
        okInst.gx, okInst.gy, okInst.cx, okInst.cy = 4, 5, 0, 0
        local okData = Object.serialize(okInst)
        assert.are.equal("CustomTestSerializableAlias", okData.className)
        assert.are.equal(4, okData.gx)

        local skipInst = UnserializableAlias:allocate()
        skipInst.gx, skipInst.gy, skipInst.cx, skipInst.cy = 4, 5, 0, 0
        local skipData = Object.serialize(skipInst)
        assert.are.same({}, skipData)
    end)

    it("marks real unserializable aliases (KeepAlias, Rock_2x2Alias) and serializable aliases (OrchardAlias)", function()
        require("objects.Structures.Keep")
        require("objects.Environment.Rock_2x2")
        require("objects.Structures.Orchard")

        local KeepAlias = _G.getClassByName("KeepAlias")
        local Rock2x2Alias = _G.getClassByName("Rock_2x2Alias")
        local OrchardAlias = _G.getClassByName("OrchardAlias")

        assert.is_truthy(KeepAlias)
        assert.is_true(KeepAlias.IS_ALIAS)
        assert.is_true(KeepAlias.unserializable)

        assert.is_truthy(Rock2x2Alias)
        assert.is_true(Rock2x2Alias.IS_ALIAS)
        assert.is_true(Rock2x2Alias.unserializable)

        assert.is_truthy(OrchardAlias)
        assert.is_true(OrchardAlias.IS_ALIAS)
        assert.is_falsy(OrchardAlias.unserializable)
    end)
end)
