local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert
local before_each, after_each = b.before_each, b.after_each

local TerrainPipeline = require("terrain.TerrainPipeline")
local TerrainConfig = require("terrain.TerrainConfig")
local DualGridRenderer = require("terrain.DualGridRenderer")

describe("TerrainPipeline unified interface & depth contract (ARC-02 / COR-01)", function()
    local savedDualFlag, savedNewFlag

    before_each(function()
        savedDualFlag = _G.USE_DUAL_GRID_TERRAIN
        savedNewFlag = _G.USE_NEW_TERRAIN_RENDERER
    end)

    after_each(function()
        _G.USE_DUAL_GRID_TERRAIN = savedDualFlag
        _G.USE_NEW_TERRAIN_RENDERER = savedNewFlag
    end)

    it("maps depth comparison modes to matching far-plane clear values", function()
        assert.are.equal(1.0, TerrainPipeline.depthClearForMode("lequal"))
        assert.are.equal(1.0, TerrainPipeline.depthClearForMode("less"))
        assert.are.equal(0.0, TerrainPipeline.depthClearForMode("greater"))
        assert.are.equal(0.0, TerrainPipeline.depthClearForMode("gequal"))
        assert.are.equal(0.0, TerrainPipeline.depthClearForMode("always"))
    end)

    it("resolves dual_grid contract with lequal depth and 1.0 clear when ready", function()
        _G.USE_DUAL_GRID_TERRAIN = true
        _G.USE_NEW_TERRAIN_RENDERER = true
        local fakeState = { map = { terrainGrid = {}, terrainGridSynced = true } }

        assert.are.equal("dual_grid", TerrainPipeline:getActiveId(fakeState))
        local contract = TerrainPipeline:getDepthContract(fakeState)
        assert.are.equal(TerrainConfig.DEPTH_MODE, contract.depthMode)
        assert.are.equal(TerrainConfig.DEPTH_MODE, contract.shadowDepthMode)
        assert.are.equal(TerrainConfig.DEPTH_MODE, contract.spriteDepthMode)
        assert.are.equal(1.0, contract.depthClearValue)
        assert.are.equal(TerrainConfig.BILLBOARD_DEPTH_BIAS, contract.billboardDepthBias)
        assert.is_true(contract.usesSpriteGrounding)
        assert.is_true(contract.usesPostGrade)
        assert.is_true(contract.ownsResourceDeposits)
        assert.is_false(contract.deprecated)
    end)

    it("falls back cleanly when dual_grid terrainGrid is unsynced so terrain and sprites share one depth mode", function()
        _G.USE_DUAL_GRID_TERRAIN = true
        _G.USE_NEW_TERRAIN_RENDERER = true
        local unsyncedState = { map = { terrainGrid = {}, terrainGridSynced = false } }

        assert.are.equal("terrain_v2", TerrainPipeline:getActiveId(unsyncedState))
        local contract = TerrainPipeline:getDepthContract(unsyncedState)
        assert.are.equal("greater", contract.depthMode)
        assert.are.equal("greater", contract.spriteDepthMode)
        assert.are.equal(0.0, contract.depthClearValue)
        assert.is_true(contract.deprecated)
    end)

    it("resolves legacy contract when both modern flags are disabled", function()
        _G.USE_DUAL_GRID_TERRAIN = false
        _G.USE_NEW_TERRAIN_RENDERER = false
        local fakeState = { map = {} }

        assert.are.equal("legacy", TerrainPipeline:getActiveId(fakeState))
        local contract = TerrainPipeline:getDepthContract(fakeState)
        assert.are.equal("greater", contract.depthMode)
        assert.are.equal(0.0, contract.depthClearValue)
        assert.is_false(contract.usesSpriteGrounding)
        assert.is_false(contract.usesPostGrade)
        assert.is_false(contract.ownsResourceDeposits)
        assert.is_true(contract.deprecated)
    end)

    it("keeps DualGridRenderer and TerrainRenderer self-declared depth contracts aligned", function()
        local dgContract = TerrainPipeline:getContract("dual_grid")
        assert.are.equal(dgContract.depthMode, DualGridRenderer:getDepthMode())
        assert.are.equal(dgContract.depthClearValue, DualGridRenderer:getDepthClearValue())

        if _G.TerrainRenderer and _G.TerrainRenderer.getDepthMode then
            local v2Contract = TerrainPipeline:getContract("terrain_v2")
            assert.are.equal(v2Contract.depthMode, _G.TerrainRenderer:getDepthMode())
            assert.are.equal(v2Contract.depthClearValue, _G.TerrainRenderer:getDepthClearValue())
        end
    end)

    it("dispatches update, draw, clear, and setActivePipeline through injected backends", function()
        local calls = {}
        local mockDG = {
            update = function(_, dt) calls[#calls + 1] = "dg_update:" .. tostring(dt) end,
            draw = function(_, grid) calls[#calls + 1] = "dg_draw:" .. tostring(grid.id); return 4 end,
            clear = function() calls[#calls + 1] = "dg_clear" end,
        }
        local mockV2 = {
            update = function(_, dt) calls[#calls + 1] = "v2_update:" .. tostring(dt) end,
            draw = function() calls[#calls + 1] = "v2_draw"; return 2 end,
            markAllDirty = function() calls[#calls + 1] = "v2_dirty" end,
            clear = function() calls[#calls + 1] = "v2_clear" end,
        }
        local fakeState = {
            map = {
                terrainGrid = { id = "grid1" },
                terrainGridSynced = true,
                forceRefresh = function() calls[#calls + 1] = "map_refresh" end,
            },
            Terrain = {
                update = function() calls[#calls + 1] = "legacy_update" end,
                clearLegacyTerrainVertices = function() calls[#calls + 1] = "clear_legacy_verts" end,
            },
        }

        local pipe = TerrainPipeline:new({ dualGridRenderer = mockDG, terrainRenderer = mockV2 })

        local ok1, active1 = pipe:setActivePipeline("dual_grid", fakeState)
        assert.is_true(ok1)
        assert.are.equal("dual_grid", active1)
        pipe:update(0.016, fakeState)
        assert.are.equal(4, pipe:draw(fakeState))

        local ok2, active2 = pipe:setActivePipeline("terrain_v2", fakeState)
        assert.is_true(ok2)
        assert.are.equal("terrain_v2", active2)
        pipe:update(0.016, fakeState)
        assert.are.equal(2, pipe:draw(fakeState))

        local ok3, active3 = pipe:setActivePipeline("legacy", fakeState)
        assert.is_true(ok3)
        assert.are.equal("legacy", active3)
        assert.are.equal(0, pipe:draw(fakeState))

        local okBad, errBad = pipe:setActivePipeline("nonexistent", fakeState)
        assert.is_false(okBad)
        assert.is_truthy(tostring(errBad):find("unknown terrain pipeline", 1, true))

        pipe:clear()
        local joined = table.concat(calls, ",")
        assert.is_truthy(joined:find("dg_draw:grid1", 1, true))
        assert.is_truthy(joined:find("v2_draw", 1, true))
        assert.is_truthy(joined:find("dg_clear", 1, true))
        assert.is_truthy(joined:find("v2_clear", 1, true))
    end)

    it("lists all three pipelines with deprecation metadata", function()
        local list = TerrainPipeline:listPipelines()
        assert.are.equal(3, #list)
        assert.are.equal("dual_grid", list[1].id)
        assert.is_false(list[1].deprecated)
        assert.are.equal("terrain_v2", list[2].id)
        assert.is_true(list[2].deprecated)
        assert.are.equal("legacy", list[3].id)
        assert.is_true(list[3].deprecated)
    end)

    it("caches _G.TerrainRenderer on lazy require and draws terrain_v2 when _G.TerrainRenderer starts nil", function()
        local savedTR = _G.TerrainRenderer
        local savedLoaded = package.loaded["terrain.TerrainRenderer"]
        local drawn = 0
        local updated = 0
        local fakeTR = {
            update = function(_, dt) updated = updated + (dt or 0) end,
            draw = function() drawn = drawn + 1; return 7 end,
            markAllDirty = function() end,
        }

        _G.USE_DUAL_GRID_TERRAIN = nil
        _G.USE_NEW_TERRAIN_RENDERER = true
        _G.TerrainRenderer = nil
        package.loaded["terrain.TerrainRenderer"] = fakeTR

        local ok, err = pcall(function()
            local pipe = TerrainPipeline:new()
            local fakeState = { map = {} }
            assert.are.equal("terrain_v2", pipe:getActiveId(fakeState))
            pipe:update(0.25, fakeState)
            assert.are.equal(fakeTR, _G.TerrainRenderer)
            assert.are.equal(0.25, updated)
            assert.are.equal(7, pipe:draw(fakeState))
            assert.are.equal(1, drawn)
        end)

        _G.TerrainRenderer = savedTR
        package.loaded["terrain.TerrainRenderer"] = savedLoaded
        assert.is_true(ok, tostring(err))
    end)
end)
