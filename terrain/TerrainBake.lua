local okFfi, ffi = pcall(require, "ffi")
if not okFfi then
    ffi = nil
end

local TerrainBake = _G.class("TerrainBake")

-- Canonical upper-right isometric sun direction:
-- Grid step (+0.28, -0.96) maps in isometric screen space (sx = (gx-gy)*16, sy = (gx+gy)*8)
-- to (+19.84, -5.44), i.e. normalized 2D screen vector (+0.964, -0.264) (upper-right).
local SUN_STEP_X = 0.28
local SUN_STEP_Y = -0.96
local SUN_ELEV_TAN = 1.65
local RAY_STEPS = 16
local SHADOW_PADDING = 16
local MAX_SHORE_DIST = 10.0
local CURVATURE_SCALE = 24.0
local SLOPE_SCALE = 14.0

TerrainBake.SUN_DIR = { x = SUN_STEP_X, y = SUN_STEP_Y, z = 0.65 }
TerrainBake.SUN_SCREEN_DIR = { x = 0.964, y = -0.264, z = 0.65 }
-- Sprite shadow skew projects down-left (opposite to upper-right SUN_SCREEN_DIR)
TerrainBake.SPRITE_SHADOW_SKEW = { 0.48, 0.14 }
TerrainBake.RAY_STEPS = RAY_STEPS
TerrainBake.SHADOW_PADDING = SHADOW_PADDING
TerrainBake.MAX_SHORE_DIST = MAX_SHORE_DIST

local WATER_BIOMES = {
    sea_deep = true,
    sea_walkable = true,
    sea_beach = true,
}

local function clamp(v, lo, hi)
    if v < lo then
        return lo
    end
    if v > hi then
        return hi
    end
    return v
end

local function allocFloatArray(n)
    if ffi then
        return ffi.new("float[?]", n)
    end
    local t = {}
    for i = 0, n - 1 do
        t[i] = 0.0
    end
    return t
end

local function allocByteArray(n)
    if ffi then
        return ffi.new("uint8_t[?]", n)
    end
    local t = {}
    for i = 0, n - 1 do
        t[i] = 0
    end
    return t
end

local function readMapHeight(map, gx, gy, width, height)
    local x = clamp(gx, 0, width - 1)
    local y = clamp(gy, 0, height - 1)
    if _G.getLocalCoordinatesFromGlobal then
        local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(x, y)
        local hm = map.heightmap
        if hm and hm[cx] and hm[cx][cy] and hm[cx][cy][i] then
            return hm[cx][cy][i][o] or 0
        end
    end
    return 0
end

local function readMapIsWater(map, gx, gy, width, height)
    if gx < 0 or gy < 0 or gx >= width or gy >= height then
        return false
    end
    if _G.getWaterAt then
        local ok, res = pcall(_G.getWaterAt, gx, gy)
        if ok and res then
            return true
        end
    end
    if _G.getLocalCoordinatesFromGlobal then
        local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(gx, gy)
        local t = map.terrain
        local biome = t and t[cx] and t[cx][cy] and t[cx][cy][i] and t[cx][cy][i][o]
        if biome and WATER_BIOMES[biome] then
            return true
        end
    end
    return false
end

function TerrainBake:initialize()
    self.width = 0
    self.height = 0
    self.heights = nil
    self.waterMask = nil
    self.rawSlope = nil
    self.r = nil -- Directional Horizon Shadow [0..1]
    self.g = nil -- Curvature / Laplacian Cavity AO [0..1] (0.5 = flat)
    self.b = nil -- Basin / Shoreline SDF [0..1] (0 = deep basin, 0.5 = shore, 1 = inland)
    self.a = nil -- Smoothed Macro Slope / Talus Weight [0..1]
    self.distBufA = nil
    self.distBufB = nil
    self.imageData = nil
    self.texture = nil
    self.lastBakeMs = 0
end

function TerrainBake:clear()
    if self.texture and self.texture.release then
        pcall(self.texture.release, self.texture)
    end
    if self.imageData and self.imageData.release then
        pcall(self.imageData.release, self.imageData)
    end
    self.width = 0
    self.height = 0
    self.heights = nil
    self.waterMask = nil
    self.rawSlope = nil
    self.r = nil
    self.g = nil
    self.b = nil
    self.a = nil
    self.distBufA = nil
    self.distBufB = nil
    self.imageData = nil
    self.texture = nil
    self.lastBakeMs = 0
end

function TerrainBake:getDimensions()
    return self.width, self.height
end

function TerrainBake:getTexture()
    return self.texture
end

function TerrainBake:getPixel(gx, gy)
    if not self.r or self.width <= 0 or self.height <= 0 then
        return 1.0, 0.5, 1.0, 0.0
    end
    local x = clamp(math.floor(gx or 0), 0, self.width - 1)
    local y = clamp(math.floor(gy or 0), 0, self.height - 1)
    local idx = y * self.width + x
    return self.r[idx] or 1.0, self.g[idx] or 0.5, self.b[idx] or 1.0, self.a[idx] or 0.0
end

local function sampleGrid(grid, x, y, w, h)
    local cx = x < 0 and 0 or (x >= w and (w - 1) or x)
    local cy = y < 0 and 0 or (y >= h and (h - 1) or y)
    return grid[cy * w + cx]
end

local function sampleGridBilinear(grid, fx, fy, w, h)
    local x0 = math.floor(fx)
    local y0 = math.floor(fy)
    local tx = fx - x0
    local ty = fy - y0
    if x0 < 0 then x0 = 0 elseif x0 >= w then x0 = w - 1 end
    if y0 < 0 then y0 = 0 elseif y0 >= h then y0 = h - 1 end
    local x1 = x0 + 1
    local y1 = y0 + 1
    if x1 >= w then x1 = w - 1 end
    if y1 >= h then y1 = h - 1 end
    if tx < 0 then tx = 0 elseif tx > 1 then tx = 1 end
    if ty < 0 then ty = 0 elseif ty > 1 then ty = 1 end
    local r0 = y0 * w
    local r1 = y1 * w
    local v00 = grid[r0 + x0]
    local v10 = grid[r0 + x1]
    local v01 = grid[r1 + x0]
    local v11 = grid[r1 + x1]
    local top = v00 + (v10 - v00) * tx
    local bot = v01 + (v11 - v01) * tx
    return top + (bot - top) * ty
end

--- Fast 2-pass Chamfer distance transform over 0-indexed uint8 mask.
local function computeChamferDistance(mask, targetByte, w, h, dist)
    local inf = MAX_SHORE_DIST + 2.0
    local n = w * h
    for i = 0, n - 1 do
        dist[i] = (mask[i] == targetByte) and 0.0 or inf
    end
    local diag = 1.41421356
    -- Forward pass
    for y = 0, h - 1 do
        local row = y * w
        local prevRow = (y - 1) * w
        for x = 0, w - 1 do
            local idx = row + x
            local d = dist[idx]
            if d > 0.0 then
                if x > 0 then
                    local nd = dist[idx - 1] + 1.0
                    if nd < d then d = nd end
                end
                if y > 0 then
                    local up = prevRow + x
                    local nd = dist[up] + 1.0
                    if nd < d then d = nd end
                    if x > 0 then
                        local ndl = dist[up - 1] + diag
                        if ndl < d then d = ndl end
                    end
                    if x + 1 < w then
                        local ndr = dist[up + 1] + diag
                        if ndr < d then d = ndr end
                    end
                end
                dist[idx] = d
            end
        end
    end
    -- Backward pass
    for y = h - 1, 0, -1 do
        local row = y * w
        local nextRow = (y + 1) * w
        for x = w - 1, 0, -1 do
            local idx = row + x
            local d = dist[idx]
            if d > 0.0 then
                if x + 1 < w then
                    local nd = dist[idx + 1] + 1.0
                    if nd < d then d = nd end
                end
                if y + 1 < h then
                    local dn = nextRow + x
                    local nd = dist[dn] + 1.0
                    if nd < d then d = nd end
                    if x + 1 < w then
                        local ndr = dist[dn + 1] + diag
                        if ndr < d then d = ndr end
                    end
                    if x > 0 then
                        local ndl = dist[dn - 1] + diag
                        if ndl < d then d = ndl end
                    end
                end
                dist[idx] = d
            end
        end
    end
    return dist
end

function TerrainBake:computeRegionChannels(minX, minY, maxX, maxY)
    local w = self.width
    local h = self.height
    local heights = self.heights
    local rawSlope = self.rawSlope
    local rArr = self.r
    local gArr = self.g
    local aArr = self.a
    local sqrt = math.sqrt

    local sMinX = clamp(minX - 1, 0, w - 1)
    local sMinY = clamp(minY - 1, 0, h - 1)
    local sMaxX = clamp(maxX + 1, 0, w - 1)
    local sMaxY = clamp(maxY + 1, 0, h - 1)
    for y = sMinY, sMaxY do
        local row = y * w
        for x = sMinX, sMaxX do
            local hL = sampleGrid(heights, x - 1, y, w, h)
            local hR = sampleGrid(heights, x + 1, y, w, h)
            local hU = sampleGrid(heights, x, y - 1, w, h)
            local hD = sampleGrid(heights, x, y + 1, w, h)
            local dx = (hR - hL) * 0.5
            local dy = (hD - hU) * 0.5
            rawSlope[row + x] = clamp(sqrt(dx * dx + dy * dy) / SLOPE_SCALE, 0.0, 1.0)
        end
    end

    local inv9 = 1.0 / 9.0
    local inv8 = 1.0 / 8.0
    local invCurv = 1.0 / CURVATURE_SCALE
    for y = minY, maxY do
        local row = y * w
        for x = minX, maxX do
            local idx = row + x
            local h0 = heights[idx]

            -- R: Directional Horizon Shadow via 16-step heightmap raymarch toward upper-right sun
            local maxOcc = 0.0
            for step = 1, RAY_STEPS do
                local sx = x + SUN_STEP_X * step
                local sy = y + SUN_STEP_Y * step
                if sx < 0 or sy < 0 or sx >= w - 1 or sy >= h - 1 then
                    break
                end
                local hs = sampleGridBilinear(heights, sx, sy, w, h)
                local diff = hs - (h0 + step * SUN_ELEV_TAN)
                if diff > 0.0 then
                    local penumbra = clamp(diff / (6.0 + step * 0.35), 0.0, 1.0)
                    if penumbra > maxOcc then
                        maxOcc = penumbra
                        if maxOcc >= 0.999 then
                            break
                        end
                    end
                end
            end
            rArr[idx] = clamp(1.0 - maxOcc, 0.0, 1.0)

            -- G: Curvature / Laplacian Cavity AO (3x3 + 5x5 neighborhood average)
            local sum3 =
                sampleGrid(heights, x - 1, y - 1, w, h)
                + sampleGrid(heights, x, y - 1, w, h)
                + sampleGrid(heights, x + 1, y - 1, w, h)
                + sampleGrid(heights, x - 1, y, w, h)
                + h0
                + sampleGrid(heights, x + 1, y, w, h)
                + sampleGrid(heights, x - 1, y + 1, w, h)
                + sampleGrid(heights, x, y + 1, w, h)
                + sampleGrid(heights, x + 1, y + 1, w, h)
            local sum5 =
                sampleGrid(heights, x - 2, y, w, h)
                + sampleGrid(heights, x + 2, y, w, h)
                + sampleGrid(heights, x, y - 2, w, h)
                + sampleGrid(heights, x, y + 2, w, h)
                + sampleGrid(heights, x - 2, y - 2, w, h)
                + sampleGrid(heights, x + 2, y - 2, w, h)
                + sampleGrid(heights, x - 2, y + 2, w, h)
                + sampleGrid(heights, x + 2, y + 2, w, h)
            local laplacian = (h0 - sum3 * inv9) * 0.65 + (h0 - sum5 * inv8) * 0.35
            gArr[idx] = clamp(0.5 + laplacian * invCurv, 0.0, 1.0)

            -- A: 3x3 low-pass smoothed macro slope / talus weight
            local slSum =
                sampleGrid(rawSlope, x - 1, y - 1, w, h)
                + sampleGrid(rawSlope, x, y - 1, w, h)
                + sampleGrid(rawSlope, x + 1, y - 1, w, h)
                + sampleGrid(rawSlope, x - 1, y, w, h)
                + rawSlope[idx]
                + sampleGrid(rawSlope, x + 1, y, w, h)
                + sampleGrid(rawSlope, x - 1, y + 1, w, h)
                + sampleGrid(rawSlope, x, y + 1, w, h)
                + sampleGrid(rawSlope, x + 1, y + 1, w, h)
            aArr[idx] = clamp(slSum * inv9, 0.0, 1.0)
        end
    end
end

function TerrainBake:computeShoreSDF()
    local w = self.width
    local h = self.height
    local n = w * h
    local waterMask = self.waterMask
    local distToWater = computeChamferDistance(waterMask, 1, w, h, self.distBufA)
    local distToLand = computeChamferDistance(waterMask, 0, w, h, self.distBufB)
    local bArr = self.b
    local invMax = 0.5 / MAX_SHORE_DIST
    for i = 0, n - 1 do
        if waterMask[i] == 1 then
            bArr[i] = clamp(0.5 - distToLand[i] * invMax, 0.0, 0.5)
        else
            bArr[i] = clamp(0.5 + distToWater[i] * invMax, 0.5, 1.0)
        end
    end
end

function TerrainBake:uploadTexture(minX, minY, maxX, maxY)
    if _G.testMode or not love or not love.image or not love.graphics then
        return
    end
    local w = self.width
    local h = self.height
    if w <= 0 or h <= 0 then
        return
    end
    if not self.imageData or self.imageData:getWidth() ~= w or self.imageData:getHeight() ~= h then
        if self.imageData and self.imageData.release then
            pcall(self.imageData.release, self.imageData)
        end
        local okId, id = pcall(love.image.newImageData, w, h)
        if not okId or not id then
            return
        end
        self.imageData = id
        minX, minY, maxX, maxY = 0, 0, w - 1, h - 1
    end

    local id = self.imageData
    local rArr, gArr, bArr, aArr = self.r, self.g, self.b, self.a
    if ffi and id.getFFIPointer then
        local ptr = ffi.cast("uint8_t*", id:getFFIPointer())
        for y = minY, maxY do
            local row = y * w
            for x = minX, maxX do
                local idx = row + x
                local off = idx * 4
                ptr[off] = math.floor(rArr[idx] * 255.0 + 0.5)
                ptr[off + 1] = math.floor(gArr[idx] * 255.0 + 0.5)
                ptr[off + 2] = math.floor(bArr[idx] * 255.0 + 0.5)
                ptr[off + 3] = math.floor(aArr[idx] * 255.0 + 0.5)
            end
        end
    else
        for y = minY, maxY do
            local row = y * w
            for x = minX, maxX do
                local idx = row + x
                id:setPixel(x, y, rArr[idx], gArr[idx], bArr[idx], aArr[idx])
            end
        end
    end

    if self.texture and self.texture.replacePixels
        and self.texture:getWidth() == w and self.texture:getHeight() == h then
        pcall(self.texture.replacePixels, self.texture, id)
    else
        if self.texture and self.texture.release then
            pcall(self.texture.release, self.texture)
        end
        local okTex, tex = pcall(love.graphics.newImage, id)
        if okTex and tex then
            if tex.setFilter then
                tex:setFilter("linear", "linear")
            end
            if tex.setWrap then
                tex:setWrap("clamp", "clamp")
            end
            self.texture = tex
        end
    end
end

--- Full bake of all 4 RGBA channels from a map (or synthetic height/water callbacks for unit tests).
---@param map table
---@param width integer|nil
---@param height integer|nil
---@return boolean
function TerrainBake:bakeFull(map, width, height)
    if not map then
        return false
    end
    local t0 = love and love.timer and love.timer.getTime and love.timer.getTime() or 0
    local w = width or ((_G.chunksWide or 0) * (_G.chunkWidth or 64))
    local h = height or ((_G.chunksHigh or _G.chunksWide or 0) * (_G.chunkHeight or _G.chunkWidth or 64))
    if w <= 0 or h <= 0 then
        return false
    end

    local n = w * h
    if self.width ~= w or self.height ~= h or not self.heights then
        self.width = w
        self.height = h
        self.heights = allocFloatArray(n)
        self.waterMask = allocByteArray(n)
        self.rawSlope = allocFloatArray(n)
        self.r = allocFloatArray(n)
        self.g = allocFloatArray(n)
        self.b = allocFloatArray(n)
        self.a = allocFloatArray(n)
        self.distBufA = allocFloatArray(n)
        self.distBufB = allocFloatArray(n)
    end

    local heightFn = map.getHeightAt
    local waterFn = map.isWaterAt
    for y = 0, h - 1 do
        local row = y * w
        for x = 0, w - 1 do
            local idx = row + x
            if heightFn then
                self.heights[idx] = heightFn(map, x, y) or 0
            else
                self.heights[idx] = readMapHeight(map, x, y, w, h)
            end
            local isW = waterFn and (waterFn(map, x, y) == true) or readMapIsWater(map, x, y, w, h)
            self.waterMask[idx] = isW and 1 or 0
        end
    end

    self:computeRegionChannels(0, 0, w - 1, h - 1)
    self:computeShoreSDF()
    self:uploadTexture(0, 0, w - 1, h - 1)

    if love and love.timer and love.timer.getTime then
        self.lastBakeMs = (love.timer.getTime() - t0) * 1000.0
    end
    return true
end

--- Dirty-rect rebake API with automatic 16-tile shadow padding halo.
---@param map table
---@param minX integer
---@param minY integer
---@param maxX integer
---@param maxY integer
---@return boolean
function TerrainBake:updateRegion(map, minX, minY, maxX, maxY)
    if not map or not self.heights or self.width <= 0 or self.height <= 0 then
        return self:bakeFull(map)
    end
    local w = self.width
    local h = self.height
    local padMinX = clamp(math.floor(minX) - SHADOW_PADDING, 0, w - 1)
    local padMinY = clamp(math.floor(minY) - SHADOW_PADDING, 0, h - 1)
    local padMaxX = clamp(math.floor(maxX) + SHADOW_PADDING, 0, w - 1)
    local padMaxY = clamp(math.floor(maxY) + SHADOW_PADDING, 0, h - 1)

    local heightFn = map.getHeightAt
    local waterFn = map.isWaterAt
    local waterChanged = false
    for y = padMinY, padMaxY do
        local row = y * w
        for x = padMinX, padMaxX do
            local idx = row + x
            if heightFn then
                self.heights[idx] = heightFn(map, x, y) or 0
            else
                self.heights[idx] = readMapHeight(map, x, y, w, h)
            end
            local isW = (waterFn and (waterFn(map, x, y) == true) or readMapIsWater(map, x, y, w, h)) and 1 or 0
            if isW ~= self.waterMask[idx] then
                self.waterMask[idx] = isW
                waterChanged = true
            end
        end
    end

    self:computeRegionChannels(padMinX, padMinY, padMaxX, padMaxY)
    if waterChanged then
        self:computeShoreSDF()
        self:uploadTexture(0, 0, w - 1, h - 1)
    else
        self:uploadTexture(padMinX, padMinY, padMaxX, padMaxY)
    end
    return true
end

return TerrainBake
