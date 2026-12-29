-- WorldSpriteRenderer: strict render-side separation over pure FFI ECS components.
-- Owns per-chunk dynamic GPU instance Meshes for BOTH Stronghold legacy & Quaternius atlases,
-- colortable VolumeImage palettes, sprite_grounding cast shadows, ShadowLightmap tinting,
-- renderer-side 16px isometric strip emission (zero gameplay *Alias entities), and cutaway swaps.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local VisualFlags = require("src.core.visual_flags")
local Quads = require("src.assets.quads")
local ColorTables = require("src.assets.colortables")
local Prefabs = require("src.data.prefabs")
local Storage = require("src.sim.storage")
local Config = require("src.terrain.TerrainConfig")
local TerrainGrounding = require("src.terrain.TerrainGrounding")
local UniformCache = require("shaders.UniformCache")

local band = bit.band
local floor, max, min = math.floor, math.max, math.min

local CHUNK_SIZE = FfiDefs.CHUNK_SIZE
local HALF_TW = Config.HALF_TILE_WIDTH
local HALF_TH = Config.HALF_TILE_HEIGHT
local FX_INV = 1.0 / FfiDefs.FX_ONE

local QUAD_UNIT_VERTS = {
    { 0, 0, 0, 0, 1.0, 1.0, 1.0, 1.0 },
    { 1, 0, 1, 0, 1.0, 1.0, 1.0, 1.0 },
    { 0, 1, 0, 1, 1.0, 1.0, 1.0, 1.0 },
    { 1, 1, 1, 1, 1.0, 1.0, 1.0, 1.0 },
}

local INSTANCE_FORMAT = {
    { "InstancePosition", "float", 3 },
    { "UVOffset",         "float", 2 },
    { "ImageDim",         "float", 2 },
    { "ImageShade",       "float", 1 },
    { "Scale",            "float", 2 },
    { "Pallete",          "float", 1 },
}

local FLORA_STAGE_SCALES = {
    [0] = 1.0,  -- stump
    [1] = 0.54, -- very small
    [2] = 0.70, -- small
    [3] = 0.86, -- medium
    [4] = 1.0,  -- large
    [5] = 1.0,  -- dead
}

local WorldSpriteRenderer = {}
WorldSpriteRenderer.__index = WorldSpriteRenderer
WorldSpriteRenderer.FLAGS = VisualFlags

---@param opts? table { quads, headless, recordInstances, chunksW, chunksH }
---@return table
function WorldSpriteRenderer.new(opts)
    local options = opts or {}
    local self = setmetatable({
        headless = options.headless == true,
        recordInstances = options.recordInstances == true or options.headless == true,
        quads = options.quads or Quads.getDefault(),
        chunksW = 0,
        chunksH = 0,
        legacyAtlas = nil,
        quaterniusAtlas = nil,
        colortableVolume = nil,
        paletteSliceIndex = {}, -- "GroupName:idx" -> 1-based shader palette index
        cloudTex = nil,
        mainShader = nil,
        mainUniformCache = nil,
        shadowShader = nil,
        shadowUniformCache = nil,
        legacyBatches = {},
        legacyMeshes = {},
        legacyCounts = {},
        legacyCaps = {},
        quatBatches = {},
        quatMeshes = {},
        quatCounts = {},
        quatCaps = {},
        recordedLegacy = {},
        recordedQuat = {},
        dirtyChunks = {},
        elapsedTime = 0.0,
        snowAmount = 0.0,
        shadowTint = { 0.58, 0.66, 0.80 },
        _rowScratch = {},
        _legacyRows = {},
        _quatRows = {},
    }, WorldSpriteRenderer)

    if options.chunksW and options.chunksH then
        self:allocateChunks(options.chunksW, options.chunksH)
    end
    return self
end

function WorldSpriteRenderer:allocateChunks(chunksW, chunksH)
    self:releaseChunkMeshes()
    self.chunksW = chunksW
    self.chunksH = chunksH
    local total = chunksW * chunksH
    for cidx = 0, total - 1 do
        self.legacyCounts[cidx] = 0
        self.quatCounts[cidx] = 0
        self.legacyCaps[cidx] = 0
        self.quatCaps[cidx] = 0
        self.dirtyChunks[cidx] = true
    end
end

function WorldSpriteRenderer:markChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksW and cy < self.chunksH then
        self.dirtyChunks[cy * self.chunksW + cx] = true
    end
end

function WorldSpriteRenderer:markAllDirty()
    for cidx = 0, self.chunksW * self.chunksH - 1 do
        self.dirtyChunks[cidx] = true
    end
end

function WorldSpriteRenderer:getPaletteSlice(groupName, index)
    return self.paletteSliceIndex[groupName .. ":" .. tostring(index or 1)] or 0
end

function WorldSpriteRenderer:ensureGpuResources()
    if self.headless or not love or not love.graphics then
        return false
    end

    if not self.legacyAtlas and love.filesystem.getInfo(Quads.LEGACY_ATLAS_PATH) then
        local ok, img = pcall(love.graphics.newImage, Quads.LEGACY_ATLAS_PATH)
        if ok and img then
            if img.setFilter then img:setFilter("nearest", "nearest") end
            if img.setWrap then img:setWrap("clampzero") end
            self.legacyAtlas = img
        end
    end

    if not self.quaterniusAtlas and love.filesystem.getInfo(Quads.QUATERNIUS_ATLAS_PATH) then
        local ok, img = pcall(love.graphics.newImage, Quads.QUATERNIUS_ATLAS_PATH)
        if ok and img then
            if img.setFilter then img:setFilter("nearest", "nearest") end
            if img.setWrap then img:setWrap("clampzero") end
            self.quaterniusAtlas = img
        end
    end

    if not self.cloudTex and love.filesystem.getInfo("assets/tiles/terrain_v2_macro_cloud.png") then
        local ok, img = pcall(love.graphics.newImage, "assets/tiles/terrain_v2_macro_cloud.png")
        if ok and img then
            if img.setFilter then img:setFilter("linear", "linear") end
            if img.setWrap then img:setWrap("repeat", "repeat") end
            self.cloudTex = img
        end
    end

    if not self.colortableVolume and love.graphics.newVolumeImage then
        local slices = {}
        local sliceMap = {}
        local slugs = ColorTables.REGISTRY:slugs()
        for i = 1, #slugs do
            local group = slugs[i]
            local count = ColorTables.getCount(group)
            for pIdx = 1, count do
                local data = ColorTables.loadPaletteImageData(group, pIdx)
                if data then
                    slices[#slices + 1] = data
                    sliceMap[group .. ":" .. tostring(pIdx)] = #slices -- 1-based for shader (0 = untinted)
                end
            end
        end
        if #slices > 0 then
            local ok, vol = pcall(love.graphics.newVolumeImage, slices)
            if ok and vol then
                self.colortableVolume = vol
                self.paletteSliceIndex = sliceMap
            end
            for i = 1, #slices do
                if slices[i] and slices[i].release then
                    pcall(slices[i].release, slices[i])
                end
            end
        end
    end

    if not self.mainShader then
        local ok, sh = pcall(love.graphics.newShader, "shaders/main.glsl")
        if ok and sh then
            self.mainShader = sh
            self.mainUniformCache = UniformCache.new(sh, "WorldSpriteRenderer.main")
            if self.colortableVolume then
                self.mainUniformCache:sendIfChanged("colortables", self.colortableVolume)
            end
        end
    end

    if not self.shadowShader then
        local ok, sh = pcall(love.graphics.newShader, "shaders/sprite_grounding.glsl")
        if ok and sh then
            self.shadowShader = sh
            self.shadowUniformCache = UniformCache.new(sh, "WorldSpriteRenderer.shadow")
        end
    end

    return self.mainShader ~= nil
end

local function attachChunkBatch(atlas, capacity)
    local batch = love.graphics.newMesh(QUAD_UNIT_VERTS, "strip", "static")
    local instMesh = love.graphics.newMesh(INSTANCE_FORMAT, capacity, nil, "dynamic")
    if atlas and batch.setTexture then
        batch:setTexture(atlas)
    end
    batch:attachAttribute("InstancePosition", instMesh, "perinstance")
    batch:attachAttribute("UVOffset", instMesh, "perinstance")
    batch:attachAttribute("ImageDim", instMesh, "perinstance")
    batch:attachAttribute("ImageShade", instMesh, "perinstance")
    batch:attachAttribute("Scale", instMesh, "perinstance")
    batch:attachAttribute("Pallete", instMesh, "perinstance")
    return batch, instMesh
end

local function uploadRows(self, batches, meshes, counts, caps, cidx, rows, rowCount, atlas)
    counts[cidx] = rowCount
    if rowCount == 0 then
        return
    end
    if self.headless or not love or not love.graphics or not love.graphics.newMesh or not atlas then
        return
    end
    local cap = caps[cidx] or 0
    if not meshes[cidx] or rowCount > cap then
        local nextCap = max(rowCount, max(64, floor(cap * 1.5)))
        if meshes[cidx] and meshes[cidx].release then pcall(meshes[cidx].release, meshes[cidx]) end
        if batches[cidx] and batches[cidx].release then pcall(batches[cidx].release, batches[cidx]) end
        local batch, instMesh = attachChunkBatch(atlas, nextCap)
        batches[cidx] = batch
        meshes[cidx] = instMesh
        caps[cidx] = nextCap
    end
    -- Trim unused tail references only if reusing an oversized table via setVertices(rows, 1, rowCount)
    meshes[cidx]:setVertices(rows, 1, rowCount)
end

local function pushInstance(rows, count, x, y, z, qx, qy, qw, qh, shade, sx, sy, palette)
    local idx = count + 1
    local row = rows[idx]
    if not row then
        row = { x, y, z, qx, qy, qw, qh, shade, sx, sy, palette }
        rows[idx] = row
    else
        row[1], row[2], row[3] = x, y, z
        row[4], row[5], row[6], row[7] = qx, qy, qw, qh
        row[8] = shade
        row[9], row[10] = sx, sy
        row[11] = palette
    end
    return idx
end

local function resolveEntityQuad(self, vis, st)
    local isQuat = band(vis.flags, VisualFlags.QUATERNIUS) ~= 0
    local quads = self.quads

    -- Cutaway/interior quad swap driven purely by SK_Visual.flags + Prefabs catalog
    if band(vis.flags, VisualFlags.INTERIOR) ~= 0 and st ~= nil then
        local def = Prefabs.getById(st.prefab_id)
        local intKey = def and def.visual and def.visual.interiorKey
        if intKey then
            if quads:getQuaterniusRect(intKey) then
                return intKey, quads:getQuaterniusRect(intKey), quads:getQuaterniusOffset(intKey), true
            elseif quads:getLegacyRect(intKey) then
                return intKey, quads:getLegacyRect(intKey), quads:getLegacyOffset(intKey), false
            end
        end
    end

    if isQuat then
        local key = quads.quaterniusRegistry:slug(vis.quad_id)
        if not key then return nil end
        return key, quads:getQuaterniusRect(key), quads:getQuaterniusOffset(key), true
    else
        local key = quads.legacyRegistry:slug(vis.quad_id)
        if not key then return nil end
        return key, quads:getLegacyRect(key), quads:getLegacyOffset(key), false
    end
end

local function emitEntity(self, cx, cy, eid, pos, vis, pools, terrainView, legacyRows, lCount, quatRows, qCount)
    if band(vis.flags, VisualFlags.HIDDEN) ~= 0 or vis.quad_id == 0 then
        return lCount, qCount
    end
    local st = pools.Structure:get(eid)
    local key, rect, offset, isQuat = resolveEntityQuad(self, vis, st)
    if not rect then
        return lCount, qCount
    end

    local gx, gy = pos.gx, pos.gy
    local subX = pos.fx * FX_INV - gx - 0.5
    local subY = pos.fy * FX_INV - gy - 0.5
    -- Keep static centered items exact on (0, 0) sub-tile offset
    if subX > -0.002 and subX < 0.002 then subX = 0 end
    if subY > -0.002 and subY < 0.002 then subY = 0 end

    local localI = gx - cx * CHUNK_SIZE + subX
    local localO = gy - cy * CHUNK_SIZE + subY
    local baseX = (localI - localO) * HALF_TW
    local baseY = (localI + localO) * HALF_TH

    local elevH = terrainView:sampleHeight(gx + subX + 0.5, gy + subY + 0.5)
    local elevPx = elevH * Config.CLIFF_HEIGHT_PX
    local palette = isQuat and 0 or vis.palette
    local flipX = band(vis.flags, VisualFlags.FLIP_X) ~= 0
    local shade = 1.0
    if st ~= nil then
        local ws = pools.Workshop ~= nil and pools.Workshop:get(eid) or nil
        if st.sleeping ~= 0 or (ws ~= nil and ws.sleeping ~= 0) then
            shade = 0.55
        elseif ws ~= nil and band(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW) ~= 0 then
            shade = 0.80
        end
    end

    local scale = 1.0
    local flora = pools.Flora:get(eid)
    if isQuat and flora ~= nil then
        scale = FLORA_STAGE_SCALES[flora.stage] or 1.0
    end
    local sx = flipX and -scale or scale
    local sy = scale

    -- Renderer-side 16px isometric footprint strip emission for NxN structures (zero gameplay *Alias entities)
    local fp = pools.Footprint:get(eid)
    if band(vis.flags, VisualFlags.MULTI_STRIP) ~= 0 and fp ~= nil and fp.w >= 2 and fp.w == fp.h then
        local n = fp.w
        local structOffY = 0
        if isQuat then
            local meta = self.quads:getQuaterniusMeta(key)
            if meta and meta.structureOffset then
                structOffY = meta.structureOffset[2] or 0
            end
        elseif offset then
            structOffY = offset[2] or 0
        end
        local midCount = n - 1
        local totalStrips = 2 * n - 1
        local qx, qy, qw, qh = rect.x, rect.y, rect.w, rect.h
        local rows = isQuat and quatRows or legacyRows
        local cnt = isQuat and qCount or lCount
        local trimTail = isQuat and 2 or 8
        local instY = baseY + structOffY - elevPx

        for s = 1, totalStrips do
            local stripX, stripW, tileGx, tileGy, instX
            if s <= midCount then
                stripX = qx + 16 * (s - 1)
                stripW = 16
                tileGx = gx + (s - 1)
                tileGy = gy + (n - 1)
                instX = baseX - 16 * (n - s)
            elseif s == midCount + 1 then
                stripX = qx + 16 * midCount
                stripW = 32
                tileGx = gx + (n - 1)
                tileGy = gy + (n - 1)
                instX = baseX
            else
                local rightIdx = s - (midCount + 1)
                stripX = qx + 16 * (midCount + 1 + rightIdx)
                stripW = (s == totalStrips) and max(1, min(16, qx + qw - stripX - trimTail)) or 16
                tileGx = gx + (n - 1)
                tileGy = gy + (n - 1 - rightIdx)
                instX = baseX + 16 + 16 * rightIdx
            end
            local z = TerrainGrounding.computeInstanceZ(terrainView, tileGx, tileGy, elevH)
            cnt = pushInstance(rows, cnt, instX, instY, z, stripX, qy, stripW, qh, shade, 1.0, 1.0, palette)
        end

        if isQuat then
            return lCount, cnt
        end
        return cnt, qCount
    end

    local qox = offset and offset[1] or 0
    local qoy = offset and offset[2] or 0
    if isQuat and scale ~= 1.0 then
        qox = 16 - scale * (16 - qox)
        qoy = 8 - scale * (8 - qoy)
    end
    local x = baseX + qox
    local y = baseY + qoy - elevPx
    local z = TerrainGrounding.computeInstanceZ(terrainView, gx, gy, elevH)
    if isQuat then
        qCount = pushInstance(quatRows, qCount, x, y, z, rect.x, rect.y, rect.w, rect.h, shade, sx, sy, 0)
    else
        lCount = pushInstance(legacyRows, lCount, x, y, z, rect.x, rect.y, rect.w, rect.h, shade, sx, sy, palette)
    end
    return lCount, qCount
end

local function cloneRows(rows, count)
    local out = {}
    for i = 1, count do
        local r = rows[i]
        out[i] = { r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11] }
    end
    return out
end

local function emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
    local piles = Storage.getVisualPilesForPad(world, eid)
    if #piles == 0 then
        return lCount
    end
    local quads = self.quads
    local gx, gy = pos.gx, pos.gy
    local elevH = terrainView:sampleHeight(gx + 0.5, gy + 0.5)
    local elevPx = elevH * Config.CLIFF_HEIGHT_PX
    for i = 1, #piles do
        local p = piles[i]
        local rect = quads:getLegacyRect(p.quadName)
        if rect then
            local offset = quads:getLegacyOffset(p.quadName)
            local tx = gx + p.ox
            local ty = gy + p.oy
            local localI = tx - cx * CHUNK_SIZE
            local localO = ty - cy * CHUNK_SIZE
            local x = (localI - localO) * HALF_TW + (offset and offset[1] or 0)
            local y = (localI + localO) * HALF_TH + (offset and offset[2] or 0) - elevPx
            local z = TerrainGrounding.computeInstanceZ(terrainView, tx, ty, elevH) + (0.5 / max(1, terrainView.mapW + terrainView.mapH))
            lCount = pushInstance(legacyRows, lCount, x, y, z, rect.x, rect.y, rect.w, rect.h, 1.0, 1.0, 1.0, 0)
        end
    end
    return lCount
end

---Rebuilds dynamic GPU instance buffers for a single chunk (cx, cy).
function WorldSpriteRenderer:rebuildChunk(cx, cy, world, terrainView, spatial)
    local cidx = cy * self.chunksW + cx
    local visPool = world:getPool("Visual")
    local padPool = world:getPool("StoragePad")
    local pools = {
        Structure = world:getPool("Structure"),
        Flora = world:getPool("Flora"),
        Footprint = world:getPool("Footprint"),
        Workshop = world:getPool("Workshop"),
    }
    local legacyRows = self._legacyRows
    local quatRows = self._quatRows
    local lCount, qCount = 0, 0

    if spatial then
        spatial:forEachInChunk(cx, cy, function(eid, pos)
            local vis = visPool:get(eid)
            if vis ~= nil then
                lCount, qCount = emitEntity(self, cx, cy, eid, pos, vis, pools, terrainView, legacyRows, lCount, quatRows, qCount)
            end
            if padPool ~= nil and padPool:has(eid) then
                lCount = emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
            end
        end)
    else
        local posPool = world:getPool("Position")
        local x0 = cx * CHUNK_SIZE
        local y0 = cy * CHUNK_SIZE
        local x1 = x0 + CHUNK_SIZE - 1
        local y1 = y0 + CHUNK_SIZE - 1
        for i = 0, visPool.count - 1 do
            local eid = visPool.denseToEid[i]
            local pos = posPool:get(eid)
            if pos ~= nil and pos.gx >= x0 and pos.gx <= x1 and pos.gy >= y0 and pos.gy <= y1 then
                lCount, qCount = emitEntity(self, cx, cy, eid, pos, visPool.data[i], pools, terrainView, legacyRows, lCount, quatRows, qCount)
                if padPool ~= nil and padPool:has(eid) then
                    lCount = emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
                end
            end
        end
    end

    uploadRows(self, self.legacyBatches, self.legacyMeshes, self.legacyCounts, self.legacyCaps,
        cidx, legacyRows, lCount, self.legacyAtlas)
    uploadRows(self, self.quatBatches, self.quatMeshes, self.quatCounts, self.quatCaps,
        cidx, quatRows, qCount, self.quaterniusAtlas)

    if self.recordInstances then
        self.recordedLegacy[cidx] = cloneRows(legacyRows, lCount)
        self.recordedQuat[cidx] = cloneRows(quatRows, qCount)
    end
    self.dirtyChunks[cidx] = false
    return lCount, qCount
end

function WorldSpriteRenderer:syncDirty(world, terrainView, spatial)
    if self.chunksW ~= world.chunksW or self.chunksH ~= world.chunksH then
        self:allocateChunks(world.chunksW, world.chunksH)
    end
    self:ensureGpuResources()

    world:forEachDirtyChunk(function(cx, cy)
        self.dirtyChunks[cy * self.chunksW + cx] = true
    end)

    local rebuilt = 0
    for cy = 0, self.chunksH - 1 do
        local row = cy * self.chunksW
        for cx = 0, self.chunksW - 1 do
            if self.dirtyChunks[row + cx] then
                self:rebuildChunk(cx, cy, world, terrainView, spatial)
                rebuilt = rebuilt + 1
            end
        end
    end
    return rebuilt
end

function WorldSpriteRenderer:update(dt)
    self.elapsedTime = self.elapsedTime + (dt or 0.0)
end

function WorldSpriteRenderer:getChunkStats()
    local legacyTotal, quatTotal = 0, 0
    for cidx = 0, self.chunksW * self.chunksH - 1 do
        legacyTotal = legacyTotal + (self.legacyCounts[cidx] or 0)
        quatTotal = quatTotal + (self.quatCounts[cidx] or 0)
    end
    return {
        chunksW = self.chunksW,
        chunksH = self.chunksH,
        legacyInstances = legacyTotal,
        quaterniusInstances = quatTotal,
        totalInstances = legacyTotal + quatTotal,
    }
end

function WorldSpriteRenderer:getRecordedInstances(cx, cy)
    local cidx = cy * self.chunksW + cx
    return self.recordedLegacy[cidx] or {}, self.recordedQuat[cidx] or {}
end

---Draws visible sprite chunks in world camera space (shadows -> baked contact AO -> opaque pass).
---@param terrainView table
---@param dualGridRenderer table|nil
---@param camera table
---@return integer drawCalls
function WorldSpriteRenderer:draw(terrainView, dualGridRenderer, camera)
    if self.headless or not love or not love.graphics or not love.graphics.drawInstanced then
        return 0
    end
    if not self:ensureGpuResources() then
        return 0
    end

    local cw, ch = self.chunksW, self.chunksH
    local cx0, cy0, cx1, cy1 = camera:getVisibleChunkRange(CHUNK_SIZE, cw, ch, 1)
    local isoX, isoY = camera.isoX or 0, camera.isoY or 0
    local mapW, mapH = terrainView.mapW, terrainView.mapH
    if dualGridRenderer then
        if dualGridRenderer.snowAmount ~= nil then
            self.snowAmount = dualGridRenderer.snowAmount
        end
        if dualGridRenderer.shadowTint then
            self.shadowTint[1] = dualGridRenderer.shadowTint[1] or self.shadowTint[1]
            self.shadowTint[2] = dualGridRenderer.shadowTint[2] or self.shadowTint[2]
            self.shadowTint[3] = dualGridRenderer.shadowTint[3] or self.shadowTint[3]
        end
    end
    local lmTex = dualGridRenderer and dualGridRenderer:getShadowLightmapTexture() or nil
    local drawCalls = 0

    -- Pass 1: Dynamic cast shadows for legacy sprites (sprite_grounding.glsl, depth write off)
    if self.shadowShader and self.shadowUniformCache and self.legacyAtlas then
        local guc = self.shadowUniformCache
        love.graphics.setDepthMode(Config.DEPTH_MODE, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(self.shadowShader)
        guc:sendVec3IfChanged("u_shadowTint", self.shadowTint[1], self.shadowTint[2], self.shadowTint[3])
        guc:sendIfChanged("u_shadowAlpha", 0.24)
        guc:sendVec2IfChanged("u_sunSkew", Config.SPRITE_SHADOW_SKEW[1], Config.SPRITE_SHADOW_SKEW[2])
        guc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then guc:sendIfChanged("u_shadowLightmap", lmTex) end
        guc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        guc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        guc:sendVec2IfChanged("u_tileSize", Config.TILE_WIDTH, Config.TILE_HEIGHT)
        guc:sendIfChanged("u_shadowDepthBias", Config.SHADOW_DEPTH_BIAS)
        for cy = cy0, cy1 do
            for cx = cx0, cx1 do
                local cidx = cy * cw + cx
                local cnt = self.legacyCounts[cidx] or 0
                local batch = self.legacyBatches[cidx]
                if cnt > 0 and batch then
                    local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                    local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                    guc:sendVec2IfChanged("u_chunkOrigin", ox, oy)
                    love.graphics.drawInstanced(batch, cnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    -- Pass 2: Soft baked ground-contact shadow pass for Quaternius sprites (0 < alpha < 1, depth write off)
    local muc = self.mainUniformCache
    if muc and self.quaterniusAtlas then
        love.graphics.setDepthMode(Config.DEPTH_MODE, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(self.mainShader)
        muc:sendIfChanged("u_alphaMode", 1)
        muc:sendIfChanged("u_billboardDepthBias", -Config.SHADOW_DEPTH_BIAS)
        for cy = cy0, cy1 do
            for cx = cx0, cx1 do
                local cidx = cy * cw + cx
                local cnt = self.quatCounts[cidx] or 0
                local batch = self.quatBatches[cidx]
                if cnt > 0 and batch then
                    local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                    local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                    muc:sendVec2IfChanged("u_chunkOrigin", ox, oy)
                    love.graphics.drawInstanced(batch, cnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    -- Pass 3: Opaque sprite pass (legacy + Quaternius, depth test lequal, depth write true)
    love.graphics.setDepthMode(Config.DEPTH_MODE, true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(self.mainShader)
    if muc then
        muc:sendIfChanged("u_alphaMode", 0)
        muc:sendIfChanged("u_snowAmount", self.snowAmount)
        muc:sendVec3IfChanged(
            "u_groundFootTint",
            0.42 + 0.44 * self.snowAmount,
            0.48 + 0.42 * self.snowAmount,
            0.34 + 0.61 * self.snowAmount
        )
        muc:sendIfChanged("u_time", self.elapsedTime)
        muc:sendIfChanged("u_hasCloud", self.cloudTex and 1.0 or 0.0)
        if self.cloudTex then muc:sendIfChanged("u_cloudTex", self.cloudTex) end
        muc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then muc:sendIfChanged("u_shadowLightmap", lmTex) end
        muc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        muc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        muc:sendVec2IfChanged("u_tileSize", Config.TILE_WIDTH, Config.TILE_HEIGHT)
        muc:sendIfChanged("u_billboardDepthBias", Config.BILLBOARD_DEPTH_BIAS)
    end
    for cy = cy0, cy1 do
        for cx = cx0, cx1 do
            local cidx = cy * cw + cx
            local lCnt = self.legacyCounts[cidx] or 0
            local qCnt = self.quatCounts[cidx] or 0
            if lCnt > 0 or qCnt > 0 then
                local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                if muc then muc:sendVec2IfChanged("u_chunkOrigin", ox, oy) end
                if lCnt > 0 and self.legacyBatches[cidx] then
                    love.graphics.drawInstanced(self.legacyBatches[cidx], lCnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
                if qCnt > 0 and self.quatBatches[cidx] then
                    love.graphics.drawInstanced(self.quatBatches[cidx], qCnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode()
    return drawCalls
end

function WorldSpriteRenderer:releaseChunkMeshes()
    for _, m in pairs(self.legacyMeshes) do
        if m and m.release then pcall(m.release, m) end
    end
    for _, b in pairs(self.legacyBatches) do
        if b and b.release then pcall(b.release, b) end
    end
    for _, m in pairs(self.quatMeshes) do
        if m and m.release then pcall(m.release, m) end
    end
    for _, b in pairs(self.quatBatches) do
        if b and b.release then pcall(b.release, b) end
    end
    self.legacyMeshes = {}
    self.legacyBatches = {}
    self.quatMeshes = {}
    self.quatBatches = {}
    self.legacyCounts = {}
    self.quatCounts = {}
    self.legacyCaps = {}
    self.quatCaps = {}
    self.recordedLegacy = {}
    self.recordedQuat = {}
end

function WorldSpriteRenderer:destroy()
    self:releaseChunkMeshes()
    if self.legacyAtlas and self.legacyAtlas.release then pcall(self.legacyAtlas.release, self.legacyAtlas) end
    if self.quaterniusAtlas and self.quaterniusAtlas.release then pcall(self.quaterniusAtlas.release, self.quaterniusAtlas) end
    if self.colortableVolume and self.colortableVolume.release then pcall(self.colortableVolume.release, self.colortableVolume) end
    if self.cloudTex and self.cloudTex.release then pcall(self.cloudTex.release, self.cloudTex) end
    if self.mainShader and self.mainShader.release then pcall(self.mainShader.release, self.mainShader) end
    if self.shadowShader and self.shadowShader.release then pcall(self.shadowShader.release, self.shadowShader) end
    self.legacyAtlas = nil
    self.quaterniusAtlas = nil
    self.colortableVolume = nil
    self.cloudTex = nil
    self.mainShader = nil
    self.mainUniformCache = nil
    self.shadowShader = nil
    self.shadowUniformCache = nil
end

return WorldSpriteRenderer
