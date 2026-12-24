-- Unified Terrain Rendering Pipeline Facade & Depth Contract (ARC-02)
--
-- Consolidates the three coexisting terrain rendering pipelines behind a single
-- authoritative interface and hardware depth contract:
--   1. "dual_grid"  — DualGridRenderer + TerrainGrid + dual_grid_terrain.glsl (primary, lequal, clear 1.0)
--   2. "terrain_v2" — TerrainRenderer + TerrainBake + terrain.glsl (deprecated Pass C9 fallback, greater, clear 0.0)
--   3. "legacy"     — terrain/terrain.lua tilemap batches (deprecated legacy fallback, greater, clear 0.0)

local TerrainConfig = require("terrain.TerrainConfig")

local TerrainPipeline = {}
TerrainPipeline.__index = TerrainPipeline

TerrainPipeline.PIPELINES = {
    DUAL_GRID = "dual_grid",
    TERRAIN_V2 = "terrain_v2",
    LEGACY = "legacy",
}

local PIPELINE_CONTRACTS = {
    dual_grid = {
        id = "dual_grid",
        depthMode = TerrainConfig.DEPTH_MODE, -- "lequal" (0.0 = near, 1.0 = far)
        shadowDepthMode = TerrainConfig.DEPTH_MODE,
        spriteDepthMode = TerrainConfig.DEPTH_MODE,
        depthClearValue = 1.0,
        billboardDepthBias = TerrainConfig.BILLBOARD_DEPTH_BIAS,
        usesSpriteGrounding = true,
        usesPostGrade = true,
        ownsResourceDeposits = true,
        deprecated = false,
    },
    terrain_v2 = {
        id = "terrain_v2",
        depthMode = "greater", -- 1.0 = near, 0.0 = far
        shadowDepthMode = "greater",
        spriteDepthMode = "greater",
        depthClearValue = 0.0,
        billboardDepthBias = 0.0,
        usesSpriteGrounding = true,
        usesPostGrade = true,
        ownsResourceDeposits = true,
        deprecated = true,
    },
    legacy = {
        id = "legacy",
        depthMode = "greater",
        shadowDepthMode = "greater",
        spriteDepthMode = "greater",
        depthClearValue = 0.0,
        billboardDepthBias = 0.0,
        usesSpriteGrounding = false,
        usesPostGrade = false,
        ownsResourceDeposits = false,
        deprecated = true,
    },
}

local PIPELINE_ORDER = { "dual_grid", "terrain_v2", "legacy" }

--- Pure helper mapping a LÖVE depth comparison mode to its far-plane clear value.
function TerrainPipeline.depthClearForMode(mode)
    if mode == "lequal" or mode == "less" then
        return 1.0
    end
    return 0.0
end

function TerrainPipeline:new(opts)
    local inst = setmetatable({}, TerrainPipeline)
    opts = opts or {}
    inst.dualGridRenderer = opts.dualGridRenderer or nil
    inst.terrainRenderer = opts.terrainRenderer or nil
    return inst
end

function TerrainPipeline:getDualGridRenderer(allowRequire)
    if self.dualGridRenderer then
        return self.dualGridRenderer
    end
    if _G.DualGridRenderer then
        return _G.DualGridRenderer
    end
    if allowRequire then
        local ok, mod = pcall(require, "terrain.DualGridRenderer")
        if ok and mod then
            _G.DualGridRenderer = mod
            return mod
        end
    end
    return nil
end

function TerrainPipeline:getTerrainRenderer(allowRequire)
    if self.terrainRenderer then
        return self.terrainRenderer
    end
    if _G.TerrainRenderer then
        return _G.TerrainRenderer
    end
    if allowRequire then
        local ok, mod = pcall(require, "terrain.TerrainRenderer")
        if ok and mod then
            _G.TerrainRenderer = mod
            return mod
        end
    end
    return nil
end

function TerrainPipeline:isDualGridReady(state)
    if not _G.USE_DUAL_GRID_TERRAIN then
        return false
    end
    local st = state or _G.state
    local map = st and st.map
    if not (map and map.terrainGrid) then
        return false
    end
    -- Treat nil (freshly created grid without explicit flag) or true as ready;
    -- only an explicit `false` blocks dual-grid rendering.
    if map.terrainGridSynced == false then
        return false
    end
    return true
end

function TerrainPipeline:getActiveId(state)
    if self:isDualGridReady(state) then
        return TerrainPipeline.PIPELINES.DUAL_GRID
    end
    if _G.USE_NEW_TERRAIN_RENDERER then
        return TerrainPipeline.PIPELINES.TERRAIN_V2
    end
    return TerrainPipeline.PIPELINES.LEGACY
end

function TerrainPipeline:getContract(pipelineId)
    return PIPELINE_CONTRACTS[pipelineId] or PIPELINE_CONTRACTS.legacy
end

function TerrainPipeline:getDepthContract(state)
    local id = self:getActiveId(state)
    return self:getContract(id)
end

function TerrainPipeline:getDepthMode(state)
    return self:getDepthContract(state).depthMode
end

function TerrainPipeline:getDepthClearValue(state)
    return self:getDepthContract(state).depthClearValue
end

function TerrainPipeline:listPipelines()
    local list = {}
    for i = 1, #PIPELINE_ORDER do
        local id = PIPELINE_ORDER[i]
        local c = PIPELINE_CONTRACTS[id]
        list[i] = {
            id = c.id,
            depthMode = c.depthMode,
            depthClearValue = c.depthClearValue,
            deprecated = c.deprecated,
        }
    end
    return list
end

function TerrainPipeline:ownsResourceDeposits(state)
    return self:getDepthContract(state).ownsResourceDeposits
end

function TerrainPipeline:isDebugOverlayActive(state)
    local id = self:getActiveId(state)
    if id == TerrainPipeline.PIPELINES.DUAL_GRID then
        local dgr = self:getDualGridRenderer(false)
        if dgr and dgr.debugView and dgr.debugView > 0 then
            return true
        end
        return false
    end
    local tr = self:getTerrainRenderer()
    if tr and tr.getDebugMode and (tr:getDebugMode() > 0) then
        return true
    end
    return false
end

function TerrainPipeline:shouldUsePostGrade(state)
    local contract = self:getDepthContract(state)
    if not contract.usesPostGrade then
        return false
    end
    if self:isDebugOverlayActive(state) then
        return false
    end
    if love and love.postshader and love.postshader.applyPostGrade then
        return true
    end
    return false
end

function TerrainPipeline:getShadowLightmapTexture(state)
    if self:getActiveId(state) ~= TerrainPipeline.PIPELINES.DUAL_GRID then
        return nil
    end
    local dgr = self:getDualGridRenderer(false)
    if dgr and dgr.getShadowLightmapTexture then
        return dgr:getShadowLightmapTexture()
    end
    return nil
end

function TerrainPipeline:getAtmosphereUniforms()
    local amb = _G.AmbienceController
    local atmo = amb and amb.currentAtmosphere or nil
    local dgr = self:getDualGridRenderer(false)
    local dgrU = dgr and dgr.getUniforms and dgr:getUniforms() or nil
    local snow = (atmo and atmo.u_snowAmount) or (dgrU and dgrU.u_snowAmount) or 0.0
    local shadowTint = (atmo and atmo.u_shadowTint) or (dgrU and dgrU.u_shadowTint) or { 0.58, 0.66, 0.80 }
    local elapsedTime = (dgr and dgr.elapsedTime) or 0.0
    return {
        snowAmount = snow,
        shadowTint = shadowTint,
        cloudTex = nil,
        elapsedTime = elapsedTime,
    }
end

function TerrainPipeline:update(dt, state)
    local st = state or _G.state
    if st and st.Terrain and st.Terrain.update then
        st.Terrain:update()
    end
    local id = self:getActiveId(st)
    if id == TerrainPipeline.PIPELINES.DUAL_GRID then
        local dgr = self:getDualGridRenderer(false)
        if dgr and dgr.update then
            dgr:update(dt)
        end
    elseif id == TerrainPipeline.PIPELINES.TERRAIN_V2 then
        local tr = self:getTerrainRenderer(true)
        if tr and tr.update then
            tr:update(dt)
        end
    end
end

function TerrainPipeline:draw(state, viewBounds)
    local st = state or _G.state
    local id = self:getActiveId(st)
    if id == TerrainPipeline.PIPELINES.DUAL_GRID then
        local dgr = self:getDualGridRenderer(true)
        if dgr and dgr.draw and st and st.map and st.map.terrainGrid then
            return dgr:draw(st.map.terrainGrid, viewBounds)
        end
        return 0
    elseif id == TerrainPipeline.PIPELINES.TERRAIN_V2 then
        local tr = self:getTerrainRenderer(true)
        if tr and tr.draw then
            return tr:draw()
        end
        return 0
    end
    -- Legacy pipeline renders via objectMesh batches in objects.draw().
    return 0
end

function TerrainPipeline:setActivePipeline(pipelineId, state)
    local st = state or _G.state
    local target = PIPELINE_CONTRACTS[pipelineId]
    if not target then
        return false, "unknown terrain pipeline: " .. tostring(pipelineId)
    end
    if pipelineId == TerrainPipeline.PIPELINES.DUAL_GRID then
        _G.USE_DUAL_GRID_TERRAIN = true
        _G.USE_NEW_TERRAIN_RENDERER = true
        if st and st.Terrain and st.Terrain.clearLegacyTerrainVertices then
            st.Terrain:clearLegacyTerrainVertices()
        end
    elseif pipelineId == TerrainPipeline.PIPELINES.TERRAIN_V2 then
        _G.USE_DUAL_GRID_TERRAIN = false
        _G.USE_NEW_TERRAIN_RENDERER = true
        if st and st.Terrain and st.Terrain.clearLegacyTerrainVertices then
            st.Terrain:clearLegacyTerrainVertices()
        end
        local tr = self:getTerrainRenderer(true)
        if tr and tr.markAllDirty then
            tr:markAllDirty()
        end
    else
        _G.USE_DUAL_GRID_TERRAIN = false
        _G.USE_NEW_TERRAIN_RENDERER = false
        if st and st.map and st.map.forceRefresh then
            st.map:forceRefresh()
        end
        if st and st.Terrain and st.Terrain.update then
            st.Terrain:update()
        end
    end
    return true, self:getActiveId(st)
end

function TerrainPipeline:clear()
    local tr = self:getTerrainRenderer()
    if tr and tr.clear then
        tr:clear()
    end
    local dgr = self:getDualGridRenderer(false)
    if dgr and dgr.clear then
        dgr:clear()
    end
end

local defaultInstance = TerrainPipeline:new()
defaultInstance.class = TerrainPipeline
defaultInstance.new = TerrainPipeline.new
defaultInstance.PIPELINES = TerrainPipeline.PIPELINES
defaultInstance.depthClearForMode = TerrainPipeline.depthClearForMode

return defaultInstance
