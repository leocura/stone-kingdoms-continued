-- Chunked isometric love.graphics.newMesh scaffold (32x32 logic tiles per chunk).
-- Phase 1: 2:1 orthographic projection transform, chunk bounds/culling, and dirty-chunk rebuild API.
-- Phase 2 will shift mesh origins by (-0.5, -0.5) tiles and bind the RGBA16 control map + RG16 SDF atlas.

local Config = require("terrain.TerrainConfig")

local floor, ceil, max = math.floor, math.ceil, math.max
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
    self.dirty = {}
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

function DualGridMesh:buildChunkVertices(cx, cy, isoX, isoY)
    local ox = isoX or 0
    local oy = isoY or 0
    local x0, y0, x1, y1 = self:getChunkGridBounds(cx, cy)
    local sx0, sy0 = DualGridMesh.gridToScreen(x0, y0, self.tileWidth, self.tileHeight)
    local sx1, sy1 = DualGridMesh.gridToScreen(x1, y0, self.tileWidth, self.tileHeight)
    local sx2, sy2 = DualGridMesh.gridToScreen(x1, y1, self.tileWidth, self.tileHeight)
    local sx3, sy3 = DualGridMesh.gridToScreen(x0, y1, self.tileWidth, self.tileHeight)

    -- Two CCW triangles forming the chunk's isometric diamond; TexCoord carries world grid (x, y)
    return {
        { ox + sx0, oy + sy0, x0, y0, 1, 1, 1, 1 },
        { ox + sx1, oy + sy1, x1, y0, 1, 1, 1, 1 },
        { ox + sx2, oy + sy2, x1, y1, 1, 1, 1, 1 },
        { ox + sx0, oy + sy0, x0, y0, 1, 1, 1, 1 },
        { ox + sx2, oy + sy2, x1, y1, 1, 1, 1, 1 },
        { ox + sx3, oy + sy3, x0, y1, 1, 1, 1, 1 },
    }
end

function DualGridMesh:markChunkDirty(cx, cy)
    if self.dirty[cy] and self.dirty[cy][cx] ~= nil then
        self.dirty[cy][cx] = true
    end
end

function DualGridMesh:rebuildChunk(cx, cy, isoX, isoY)
    if not self.chunkVerts[cy] then return false end
    local verts = self:buildChunkVertices(cx, cy, isoX, isoY)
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
    local rebuilt = 0
    local dirtyList = terrainGrid:getDirtyChunks()
    for _, entry in ipairs(dirtyList) do
        if self:rebuildChunk(entry.cx, entry.cy, isoX, isoY) then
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
    self.dirty = {}
    self.chunksX = 0
    self.chunksY = 0
end

return DualGridMesh
