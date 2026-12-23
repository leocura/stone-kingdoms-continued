-- Chunked isometric love.graphics.newMesh scaffold (32x32 logic tiles per chunk).
-- Phase 1: 2:1 orthographic projection transform, chunk bounds/culling, and dirty-chunk rebuild API.
-- Phase 2: shifted mesh origins by (-0.5, -0.5) tiles and RGBA16 control map + RG16 SDF atlas.
-- PRF-02: per-chunk conservative ray-footprint elevation bounds (VertexElevBounds) so flat chunks
--         skip the 24-step raymarch loop entirely on the GPU.

local Config = require("terrain.TerrainConfig")

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local CHUNK_SIZE = Config.CHUNK_SIZE

local DualGridMesh = _G.class("DualGridMesh")

-- 2:1 orthographic isometric projection (grid coords -> local screen pixels)
function DualGridMesh.gridToScreen(x, y, tileW, tileH)
    local tw = tileW or Config.TILE_WIDTH
    local th = tileH or Config.TILE_HEIGHT
    return (x - y) * (tw * 0.5), (x + y) * (th * 0.5)
end

-- Exact inverse of gridToScreen (local screen pixels -> fractional grid coords)
function DualGridMesh.screenToGrid(sx, sy, tileW, tileH)
    local tw = tileW or Config.TILE_WIDTH
    local th = tileH or Config.TILE_HEIGHT
    local halfW = tw * 0.5
    local halfH = th * 0.5
    local u = sx / halfW
    local v = sy / halfH
    return (u + v) * 0.5, (v - u) * 0.5
end

local VERTEX_FORMAT = {
    { "VertexPosition", "float", 2 },
    { "VertexTexCoord", "float", 2 },
    { "VertexColor", "byte", 4 },
    { "VertexElevBounds", "float", 2 },
}

function DualGridMesh:initialize(mapW, mapH)
    self.mapW = 0
    self.mapH = 0
    self.chunksX = 0
    self.chunksY = 0
    self.chunkSize = CHUNK_SIZE
    self.tileWidth = Config.TILE_WIDTH
    self.tileHeight = Config.TILE_HEIGHT
    -- Phase 2 Dual-Grid offset: shift chunk render meshes by (-0.5, -0.5) tiles relative to logic grid.
    self.gridOffsetX = -0.5
    self.gridOffsetY = -0.5
    self.meshes = {}
    self.chunkVerts = {}
    self.chunkElevationBounds = {}
    self.dirty = {}
    self.lastGlobalMinElev = nil
    self.lastGlobalMaxElev = nil
    if mapW and mapH and mapW > 0 and mapH > 0 then
        self:allocate(mapW, mapH)
    end
end

function DualGridMesh:allocate(mapW, mapH)
    self:clear()
    self.mapW = max(1, floor(mapW))
    self.mapH = max(1, floor(mapH))
    self.chunksX = ceil(self.mapW / self.chunkSize)
    self.chunksY = ceil(self.mapH / self.chunkSize)
    for cy = 0, self.chunksY - 1 do
        self.meshes[cy] = {}
        self.chunkVerts[cy] = {}
        self.chunkElevationBounds[cy] = {}
        self.dirty[cy] = {}
        for cx = 0, self.chunksX - 1 do
            self.dirty[cy][cx] = true
        end
    end
    return self
end

function DualGridMesh:getChunkCount()
    return self.chunksX * self.chunksY
end

function DualGridMesh:getChunkGridBounds(cx, cy)
    local x0 = cx * self.chunkSize + self.gridOffsetX
    local y0 = cy * self.chunkSize + self.gridOffsetY
    local x1 = x0 + self.chunkSize
    local y1 = y0 + self.chunkSize
    return x0, y0, x1, y1
end

function DualGridMesh:getChunkScreenBounds(cx, cy, isoX, isoY)
    local ox = isoX or 0
    local oy = isoY or 0
    local x0, y0, x1, y1 = self:getChunkGridBounds(cx, cy)
    local lx = DualGridMesh.gridToScreen(x0, y1, self.tileWidth, self.tileHeight)
    local rx = DualGridMesh.gridToScreen(x1, y0, self.tileWidth, self.tileHeight)
    local _, ty = DualGridMesh.gridToScreen(x0, y0, self.tileWidth, self.tileHeight)
    local _, by = DualGridMesh.gridToScreen(x1, y1, self.tileWidth, self.tileHeight)
    return ox + lx, oy + ty, ox + rx, oy + by
end

-- Computes exact conservative [minH, maxH] over every logic tile reachable by an
-- isometric column ray p(h) = p0 + (h, h) originating inside chunk (cx, cy).
function DualGridMesh:computeChunkElevationBounds(cx, cy, terrainGrid)
    if not terrainGrid or not terrainGrid.getElevation then
        return Config.ELEVATION_NORM_MIN, Config.ELEVATION_NORM_MAX
    end
    local gMin, gMax = 0.0, 0.0
    if terrainGrid.getElevationRange then
        gMin, gMax = terrainGrid:getElevationRange()
    end
    if (gMax - gMin) <= 0.001 then
        return gMin, gMax
    end
    local x0, y0, x1, y1 = self:getChunkGridBounds(cx, cy)
    local minShift = floor(min(0.0, gMin)) - 1
    local maxShift = ceil(max(0.0, gMax)) + 1
    local rx0 = max(0, floor(x0) + minShift)
    local ry0 = max(0, floor(y0) + minShift)
    local rx1 = min((terrainGrid.mapW or self.mapW) - 1, ceil(x1) + maxShift)
    local ry1 = min((terrainGrid.mapH or self.mapH) - 1, ceil(y1) + maxShift)

    local localMin = math.huge
    local localMax = -math.huge
    for ty = ry0, ry1 do
        for tx = rx0, rx1 do
            local h = terrainGrid:getElevation(tx, ty)
            if h < localMin then localMin = h end
            if h > localMax then localMax = h end
        end
    end
    if localMin == math.huge then
        return gMin, gMax
    end
    return localMin, localMax
end

function DualGridMesh:getChunkElevationBounds(cx, cy)
    local row = self.chunkElevationBounds[cy]
    local bounds = row and row[cx]
    if bounds then
        return bounds[1], bounds[2]
    end
    return Config.ELEVATION_NORM_MIN, Config.ELEVATION_NORM_MAX
end

function DualGridMesh:isChunkFlat(cx, cy)
    local minH, maxH = self:getChunkElevationBounds(cx, cy)
    return (maxH - minH) <= 0.001
end

function DualGridMesh:buildChunkVertices(cx, cy, isoX, isoY, minElev, maxElev)
    local ox = isoX or 0
    local oy = isoY or 0
    local loH = minElev ~= nil and minElev or Config.ELEVATION_NORM_MIN
    local hiH = maxElev ~= nil and maxElev or Config.ELEVATION_NORM_MAX
    local x0, y0, x1, y1 = self:getChunkGridBounds(cx, cy)
    local sx0, sy0 = DualGridMesh.gridToScreen(x0, y0, self.tileWidth, self.tileHeight)
    local sx1, sy1 = DualGridMesh.gridToScreen(x1, y0, self.tileWidth, self.tileHeight)
    local sx2, sy2 = DualGridMesh.gridToScreen(x1, y1, self.tileWidth, self.tileHeight)
    local sx3, sy3 = DualGridMesh.gridToScreen(x0, y1, self.tileWidth, self.tileHeight)

    -- Two CCW triangles forming the chunk's isometric diamond; TexCoord carries world grid (x, y)
    -- and VertexElevBounds carries conservative local [minH, maxH] for GPU raymarch culling.
    return {
        { ox + sx0, oy + sy0, x0, y0, 1, 1, 1, 1, loH, hiH },
        { ox + sx1, oy + sy1, x1, y0, 1, 1, 1, 1, loH, hiH },
        { ox + sx2, oy + sy2, x1, y1, 1, 1, 1, 1, loH, hiH },
        { ox + sx0, oy + sy0, x0, y0, 1, 1, 1, 1, loH, hiH },
        { ox + sx2, oy + sy2, x1, y1, 1, 1, 1, 1, loH, hiH },
        { ox + sx3, oy + sy3, x0, y1, 1, 1, 1, 1, loH, hiH },
    }
end

function DualGridMesh:markChunkDirty(cx, cy)
    if self.dirty[cy] and self.dirty[cy][cx] ~= nil then
        self.dirty[cy][cx] = true
    end
end

function DualGridMesh:rebuildChunk(cx, cy, isoX, isoY, terrainGrid)
    if not self.chunkVerts[cy] then return false end
    local minH, maxH = self:computeChunkElevationBounds(cx, cy, terrainGrid)
    if self.chunkElevationBounds[cy] then
        local existingBounds = self.chunkElevationBounds[cy][cx]
        if existingBounds then
            existingBounds[1] = minH
            existingBounds[2] = maxH
        else
            self.chunkElevationBounds[cy][cx] = { minH, maxH }
        end
    end
    local verts = self:buildChunkVertices(cx, cy, isoX, isoY, minH, maxH)
    self.chunkVerts[cy][cx] = verts

    if love and love.graphics and love.graphics.newMesh and not _G.testMode then
        local existing = self.meshes[cy][cx]
        if existing and existing.setVertices then
            existing:setVertices(verts)
        else
            local ok, mesh = pcall(love.graphics.newMesh, VERTEX_FORMAT, verts, "triangles", "static")
            if ok and mesh then
                self.meshes[cy][cx] = mesh
            end
        end
    end
    self.dirty[cy][cx] = false
    return true
end

function DualGridMesh:rebuildDirtyFromGrid(terrainGrid, isoX, isoY)
    if not terrainGrid then return 0 end
    local gMin, gMax = 0.0, 0.0
    if terrainGrid.getElevationRange then
        gMin, gMax = terrainGrid:getElevationRange()
    end
    local rangeExpanded = (self.lastGlobalMinElev ~= nil and gMin < self.lastGlobalMinElev)
        or (self.lastGlobalMaxElev ~= nil and gMax > self.lastGlobalMaxElev)
    self.lastGlobalMinElev = gMin
    self.lastGlobalMaxElev = gMax

    local dirtyList = terrainGrid:getDirtyChunks()
    if rangeExpanded then
        local rebuiltAll = 0
        for cy = 0, self.chunksY - 1 do
            for cx = 0, self.chunksX - 1 do
                if self:rebuildChunk(cx, cy, isoX, isoY, terrainGrid) then
                    rebuiltAll = rebuiltAll + 1
                end
            end
        end
        return rebuiltAll
    end

    local toRebuild = {}
    local function enqueue(cx, cy)
        if cx < 0 or cy < 0 or cx >= self.chunksX or cy >= self.chunksY then
            return
        end
        local key = cy * self.chunksX + cx
        if not toRebuild[key] then
            toRebuild[key] = { cx = cx, cy = cy }
        end
    end

    local reachUp = ceil(max(0.0, gMax) / self.chunkSize)
    local reachDown = ceil(max(0.0, -gMin) / self.chunkSize)
    for _, entry in ipairs(dirtyList) do
        enqueue(entry.cx, entry.cy)
        -- Isometric column rays p(h) = p0 + (h, h) from NW chunks can intersect positive elevation here
        for d = 1, reachUp do
            enqueue(entry.cx - d, entry.cy - d)
            enqueue(entry.cx - d, entry.cy)
            enqueue(entry.cx, entry.cy - d)
        end
        -- Rays from SE chunks can intersect negative elevation (water troughs) here
        for d = 1, reachDown do
            enqueue(entry.cx + d, entry.cy + d)
            enqueue(entry.cx + d, entry.cy)
            enqueue(entry.cx, entry.cy + d)
        end
    end

    local rebuilt = 0
    for _, entry in pairs(toRebuild) do
        if self:rebuildChunk(entry.cx, entry.cy, isoX, isoY, terrainGrid) then
            rebuilt = rebuilt + 1
        end
    end
    return rebuilt
end

function DualGridMesh:isChunkVisible(cx, cy, minSX, minSY, maxSX, maxSY, isoX, isoY)
    local x0, y0, x1, y1 = self:getChunkScreenBounds(cx, cy, isoX, isoY)
    return not (x1 < minSX or x0 > maxSX or y1 < minSY or y0 > maxSY)
end

function DualGridMesh:draw(shader, viewBounds, isoX, isoY)
    if not love or not love.graphics or not love.graphics.draw or _G.testMode then
        return 0
    end
    local drawn = 0
    if shader then
        love.graphics.setShader(shader)
    end
    for cy = 0, self.chunksY - 1 do
        for cx = 0, self.chunksX - 1 do
            local mesh = self.meshes[cy] and self.meshes[cy][cx]
            if mesh then
                local visible = true
                if viewBounds then
                    visible = self:isChunkVisible(
                        cx, cy, viewBounds.minX, viewBounds.minY, viewBounds.maxX, viewBounds.maxY, isoX, isoY
                    )
                end
                if visible then
                    love.graphics.draw(mesh)
                    drawn = drawn + 1
                end
            end
        end
    end
    if shader then
        love.graphics.setShader()
    end
    return drawn
end

function DualGridMesh:clear()
    for cy = 0, self.chunksY - 1 do
        if self.meshes[cy] then
            for cx = 0, self.chunksX - 1 do
                local m = self.meshes[cy][cx]
                if m and m.release then
                    pcall(m.release, m)
                end
            end
        end
    end
    self.meshes = {}
    self.chunkVerts = {}
    self.chunkElevationBounds = {}
    self.dirty = {}
    self.lastGlobalMinElev = nil
    self.lastGlobalMaxElev = nil
    self.chunksX = 0
    self.chunksY = 0
end

return DualGridMesh
