-- RGBA16 Control Map GPU packer & dirty-chunk sub-region uploader.
-- Packs contiguous 32x32 SK_TerrainChunk FFI components straight into rawBuffer & GPU texture.
-- Channel layout (frozen contract, nearest filtering):
--   R: biome / 255.0
--   G: normalized elev (int16 8.8 fixed-point mapped to [0, 1])
--   B: slope / 255.0
--   A: flags / 255.0 (bit 0 = architectural beveled SDF selector)

local ffi = require("ffi")
local bit = require("bit")
local Config = require("src.terrain.TerrainConfig")

local lshift = bit.lshift
local floor, min, max = math.floor, math.min, math.max
local CHUNK_SIZE = Config.CHUNK_SIZE
local U16_MAX = 65535
local INV_ELEV_SCALE = 1.0 / Config.ELEVATION_FP_SCALE
local INV_U16 = 1.0 / U16_MAX
local INV_255 = 1.0 / 255.0

local ControlMap = {}
ControlMap.__index = ControlMap

local function toU16(norm)
    if norm <= 0.0 then return 0 end
    if norm >= 1.0 then return U16_MAX end
    return floor(norm * U16_MAX + 0.5)
end

---@param mapW? integer
---@param mapH? integer
---@param opts? table Optional { headless = boolean }
---@return table
function ControlMap.new(mapW, mapH, opts)
    local options = opts or {}
    local self = setmetatable({
        mapW = 0,
        mapH = 0,
        headless = options.headless == true,
        imageData = nil,
        texture = nil,
        chunkStaging = nil,
        edgeStaging = {},
        rawBuffer = nil,
        lastUploadMs = 0,
        lastUploadError = nil,
        uploadedChunks = 0,
        format = "rgba16",
    }, ControlMap)
    if mapW and mapH and mapW > 0 and mapH > 0 then
        self:allocate(mapW, mapH)
    end
    return self
end

function ControlMap:allocate(mapW, mapH)
    self:clear()
    local w = max(1, floor(mapW))
    local h = max(1, floor(mapH))
    self.mapW = w
    self.mapH = h
    self.rawBuffer = ffi.new("uint16_t[?]", w * h * 4)

    if not self.headless and love and love.image and love.image.newImageData then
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
                if tex.setFilter then tex:setFilter("nearest", "nearest") end
                if tex.setWrap then tex:setWrap("clamp", "clamp") end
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
    return r * INV_U16, g * INV_U16, b * INV_U16, a * INV_U16
end

function ControlMap:getStagingForSize(subW, subH)
    if subW == CHUNK_SIZE and subH == CHUNK_SIZE then
        return self.chunkStaging
    end
    local key = subW .. "x" .. subH
    local staging = self.edgeStaging[key]
    if staging then
        return staging
    end
    if love and love.image and love.image.newImageData then
        local okSt, st = pcall(love.image.newImageData, subW, subH, self.format)
        if okSt and st then
            self.edgeStaging[key] = st
            return st
        end
    end
    return nil
end

---Packs a single 32x32 SK_TerrainChunk component into rawBuffer and GPU staging texture.
function ControlMap:packChunk(terrainView, cx, cy)
    if not terrainView or not self.rawBuffer then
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

    local chunk = terrainView:getChunkComponent(cx, cy)
    if chunk == nil then
        return false, 0, 0, 0, 0
    end

    local raw = self.rawBuffer
    local biomeArr = chunk.biome
    local elevArr = chunk.elev
    local slopeArr = chunk.slope
    local flagsArr = chunk.flags

    local staging = nil
    if self.texture and self.texture.replacePixels then
        staging = self:getStagingForSize(subW, subH)
    end
    local stagePtr = nil
    local stageIsU16 = (self.format == "rgba16")
    if staging and staging.getFFIPointer then
        local okPtr, rawPtr = pcall(staging.getFFIPointer, staging)
        if okPtr and rawPtr ~= nil then
            local okCast, casted = pcall(ffi.cast, stageIsU16 and "uint16_t*" or "uint8_t*", rawPtr)
            if okCast and casted ~= nil then
                stagePtr = casted
            end
        end
    end
    local useSetPixel = (staging ~= nil and stagePtr == nil and staging.setPixel ~= nil)

    for ly = 0, subH - 1 do
        local gy = y0 + ly
        local rowOff = gy * w
        local chunkRow = lshift(ly, 5)
        local stageRow = ly * subW
        for lx = 0, subW - 1 do
            local gx = x0 + lx
            local lidx = chunkRow + lx
            local off = (rowOff + gx) * 4

            local r = toU16(biomeArr[lidx] * INV_255)
            local g = toU16(Config.normalizeElevation(elevArr[lidx] * INV_ELEV_SCALE))
            local b = toU16(slopeArr[lidx] * INV_255)
            local a = toU16(flagsArr[lidx] * INV_255)
            raw[off] = r
            raw[off + 1] = g
            raw[off + 2] = b
            raw[off + 3] = a

            if stagePtr then
                local sOff = (stageRow + lx) * 4
                if stageIsU16 then
                    stagePtr[sOff] = r
                    stagePtr[sOff + 1] = g
                    stagePtr[sOff + 2] = b
                    stagePtr[sOff + 3] = a
                else
                    stagePtr[sOff] = floor(r / 257)
                    stagePtr[sOff + 1] = floor(g / 257)
                    stagePtr[sOff + 2] = floor(b / 257)
                    stagePtr[sOff + 3] = floor(a / 257)
                end
            elseif useSetPixel then
                staging:setPixel(lx, ly, r * INV_U16, g * INV_U16, b * INV_U16, a * INV_U16)
            end
        end
    end

    if self.texture and staging and self.texture.replacePixels then
        local okUpload, uploadErr = pcall(self.texture.replacePixels, self.texture, staging, 1, 1, x0, y0)
        if okUpload then
            self.lastUploadError = nil
        else
            self.lastUploadError = tostring(uploadErr)
        end
    end

    return true, x0, y0, subW, subH
end

function ControlMap:uploadDirtyChunks(terrainView, clearDirty)
    if not terrainView then return 0, 0 end
    local dirty = terrainView:getDirtyChunks()
    if #dirty == 0 then
        self.lastUploadMs = 0
        self.uploadedChunks = 0
        return 0, 0
    end
    local t0 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    local count = 0
    for i = 1, #dirty do
        local entry = dirty[i]
        if self:packChunk(terrainView, entry.cx, entry.cy) then
            count = count + 1
            if clearDirty then
                terrainView:clearDirtyChunk(entry.cx, entry.cy)
            end
        end
    end
    local t1 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    self.lastUploadMs = (t1 - t0) * 1000.0
    self.uploadedChunks = count
    return count, self.lastUploadMs
end

function ControlMap:uploadFull(terrainView, clearDirty)
    if not terrainView then return 0, 0 end
    local t0 = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    local count = 0
    for cy = 0, terrainView.chunksY - 1 do
        for cx = 0, terrainView.chunksX - 1 do
            if self:packChunk(terrainView, cx, cy) then
                count = count + 1
                if clearDirty then
                    terrainView:clearDirtyChunk(cx, cy)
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
    if self.edgeStaging then
        for _, st in pairs(self.edgeStaging) do
            if st and st.release then
                pcall(st.release, st)
            end
        end
    end
    self.texture = nil
    self.imageData = nil
    self.chunkStaging = nil
    self.edgeStaging = {}
    self.rawBuffer = nil
    self.mapW = 0
    self.mapH = 0
    self.lastUploadMs = 0
    self.lastUploadError = nil
    self.uploadedChunks = 0
end

return ControlMap
