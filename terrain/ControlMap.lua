-- RGBA16 Control Map GPU packer & dirty-chunk sub-region uploader.
-- Phase 2 of the Dual-Grid + SDF terrain revamp.
-- Channel layout (frozen contract, nearest filtering):
--   R: biome_id / 255.0
--   G: normalized elevation_grid (int16 8.8 fixed-point mapped to [0, 1])
--   B: slope_radius_grid / 255.0
--   A: tile_flags_grid / 255.0 (bit 0 = architectural beveled SDF selector)

local okFfi, ffi = pcall(require, "ffi")
if not okFfi then
    ffi = nil
end

local Config = require("terrain.TerrainConfig")

local floor, min, max = math.floor, math.min, math.max
local CHUNK_SIZE = Config.CHUNK_SIZE
local U16_MAX = 65535

local ControlMap = _G.class("ControlMap")

local function toU16(norm)
    if norm <= 0.0 then return 0 end
    if norm >= 1.0 then return U16_MAX end
    return floor(norm * U16_MAX + 0.5)
end

local function packTexelInto(ptr, off, biomeId, elevFloat, slopeRad, tileFlags)
    local r = toU16((biomeId or 0) / 255.0)
    local g = toU16(Config.normalizeElevation(elevFloat or 0.0))
    local b = toU16((slopeRad or 0) / 255.0)
    local a = toU16((tileFlags or 0) / 255.0)
    ptr[off] = r
    ptr[off + 1] = g
    ptr[off + 2] = b
    ptr[off + 3] = a
end

function ControlMap:initialize(mapW, mapH)
    self.mapW = 0
    self.mapH = 0
    self.imageData = nil
    self.texture = nil
    self.chunkStaging = nil -- reusable 32x32 RGBA16 ImageData for fast sub-region replacePixels
    self.rawBuffer = nil    -- CPU-side uint16_t[mapW*mapH*4] backing store (also used headless)
    self.lastUploadMs = 0
    self.uploadedChunks = 0
    self.format = "rgba16"
    if mapW and mapH and mapW > 0 and mapH > 0 then
        self:allocate(mapW, mapH)
    end
end

function ControlMap:allocate(mapW, mapH)
    self:clear()
    local w = max(1, floor(mapW))
    local h = max(1, floor(mapH))
    self.mapW = w
    self.mapH = h

    if ffi then
        self.rawBuffer = ffi.new("uint16_t[?]", w * h * 4)
    else
        local t = {}
        for i = 0, w * h * 4 - 1 do
            t[i] = 0
        end
        self.rawBuffer = t
    end

    if love and love.image and love.image.newImageData and not _G.testMode then
        local okId, id = pcall(love.image.newImageData, w, h, "rgba16")
        if okId and id then
            self.imageData = id
            self.format = "rgba16"
        else
            local okFb, fb = pcall(love.image.newImageData, w, h, "rgba8")
            if okFb and fb then
                self.imageData = fb
                self.format = "rgba8"
            end
        end

        local okSt, st = pcall(love.image.newImageData, CHUNK_SIZE, CHUNK_SIZE, self.format)
        if okSt and st then
            self.chunkStaging = st
        end

        if self.imageData and love.graphics and love.graphics.newImage then
            local okTex, tex = pcall(love.graphics.newImage, self.imageData)
            if okTex and tex then
                if tex.setFilter then
                    tex:setFilter("nearest", "nearest")
                end
                if tex.setWrap then
                    tex:setWrap("clamp", "clamp")
                end
                self.texture = tex
            end
        end
    end
    return self
end

function ControlMap:getTexture()
    return self.texture
end

function ControlMap:getTexel(gx, gy)
    if not self.rawBuffer or gx < 0 or gy < 0 or gx >= self.mapW or gy >= self.mapH then
        return 0, 0, 0, 0
    end
    local off = (gy * self.mapW + gx) * 4
    return self.rawBuffer[off], self.rawBuffer[off + 1], self.rawBuffer[off + 2], self.rawBuffer[off + 3]
end

function ControlMap:getTexelNormalized(gx, gy)
    local r, g, b, a = self:getTexel(gx, gy)
    local inv = 1.0 / U16_MAX
    return r * inv, g * inv, b * inv, a * inv
end

-- Packs a single 32x32 logic chunk from TerrainGrid into rawBuffer (and staging ImageData when GPU active).
function ControlMap:packChunk(terrainGrid, cx, cy)
    if not terrainGrid or not self.rawBuffer then
        return false, 0, 0, 0, 0
    end
    local w = self.mapW
    local h = self.mapH
    local x0 = cx * CHUNK_SIZE
    local y0 = cy * CHUNK_SIZE
    if x0 >= w or y0 >= h then
        return false, 0, 0, 0, 0
    end
    local x1 = min(x0 + CHUNK_SIZE - 1, w - 1)
    local y1 = min(y0 + CHUNK_SIZE - 1, h - 1)
    local subW = x1 - x0 + 1
    local subH = y1 - y0 + 1

    local biomeArr = terrainGrid.biome_grid
    local elevArr = terrainGrid.elevation_grid
    local slopeArr = terrainGrid.slope_radius_grid
    local flagsArr = terrainGrid.tile_flags_grid
    local raw = self.rawBuffer
    local invScale = 1.0 / Config.ELEVATION_FP_SCALE

    local stagePtr = nil
    local stageIsU16 = (self.format == "rgba16")
    if self.chunkStaging and ffi and self.chunkStaging.getFFIPointer then
        stagePtr = ffi.cast(stageIsU16 and "uint16_t*" or "uint8_t*", self.chunkStaging:getFFIPointer())
    end

    for y = y0, y1 do
        local rowOff = y * w
        local ly = y - y0
        local stageRow = ly * CHUNK_SIZE
        for x = x0, x1 do
            local idx = rowOff + x
            local off = idx * 4
            local bId = biomeArr[idx]
            local elev = elevArr[idx] * invScale
            local slp = slopeArr[idx]
            local flg = flagsArr[idx]
            packTexelInto(raw, off, bId, elev, slp, flg)

            if stagePtr then
                local sOff = (stageRow + (x - x0)) * 4
                if stageIsU16 then
                    stagePtr[sOff] = raw[off]
                    stagePtr[sOff + 1] = raw[off + 1]
                    stagePtr[sOff + 2] = raw[off + 2]
                    stagePtr[sOff + 3] = raw[off + 3]
                else
                    stagePtr[sOff] = floor(raw[off] / 257)
                    stagePtr[sOff + 1] = floor(raw[off + 1] / 257)
                    stagePtr[sOff + 2] = floor(raw[off + 2] / 257)
                    stagePtr[sOff + 3] = floor(raw[off + 3] / 257)
                end
            end
        end
    end

    if self.texture and self.chunkStaging and self.texture.replacePixels then
        if subW == CHUNK_SIZE and subH == CHUNK_SIZE then
            pcall(self.texture.replacePixels, self.texture, self.chunkStaging, 1, 1, x0, y0)
        elseif self.imageData then
            self.imageData:paste(self.chunkStaging, x0, y0, 0, 0, subW, subH)
            pcall(self.texture.replacePixels, self.texture, self.imageData)
        end
    end

    return true, x0, y0, subW, subH
end

-- Packs and uploads every dirty 32x32 chunk from TerrainGrid, recording upload time in ms.
function ControlMap:uploadDirtyChunks(terrainGrid, clearDirty)
    if not terrainGrid then return 0, 0 end
    local dirty = terrainGrid:getDirtyChunks()
    if #dirty == 0 then
        self.lastUploadMs = 0
        self.uploadedChunks = 0
        return 0, 0
    end
    local t0 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    local count = 0
    for _, entry in ipairs(dirty) do
        if self:packChunk(terrainGrid, entry.cx, entry.cy) then
            count = count + 1
            if clearDirty then
                terrainGrid:clearDirtyChunk(entry.cx, entry.cy)
            end
        end
    end
    local t1 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    self.lastUploadMs = (t1 - t0) * 1000.0
    self.uploadedChunks = count
    return count, self.lastUploadMs
end

-- Full-map pack (used on map load).
function ControlMap:uploadFull(terrainGrid, clearDirty)
    if not terrainGrid then return 0, 0 end
    local t0 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    local count = 0
    for cy = 0, terrainGrid.chunksY - 1 do
        for cx = 0, terrainGrid.chunksX - 1 do
            if self:packChunk(terrainGrid, cx, cy) then
                count = count + 1
                if clearDirty then
                    terrainGrid:clearDirtyChunk(cx, cy)
                end
            end
        end
    end
    local t1 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    self.lastUploadMs = (t1 - t0) * 1000.0
    self.uploadedChunks = count
    return count, self.lastUploadMs
end

function ControlMap:clear()
    if self.texture and self.texture.release then
        pcall(self.texture.release, self.texture)
    end
    if self.imageData and self.imageData.release then
        pcall(self.imageData.release, self.imageData)
    end
    if self.chunkStaging and self.chunkStaging.release then
        pcall(self.chunkStaging.release, self.chunkStaging)
    end
    self.texture = nil
    self.imageData = nil
    self.chunkStaging = nil
    self.rawBuffer = nil
    self.mapW = 0
    self.mapH = 0
    self.lastUploadMs = 0
    self.uploadedChunks = 0
end

return ControlMap
