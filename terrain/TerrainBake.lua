local TerrainBake = _G.class("TerrainBake")

-- Fixed isometric sun direction (upper-right key light), shared across TerrainBake,
-- TerrainRenderer, shaders/terrain.glsl, and Phase 6 sprite grounding shadows.
local SUN_STEP_X = 0.78
local SUN_STEP_Y = -0.62
local SUN_ELEV_TAN = 1.65
local RAY_STEPS = 16
local SHADOW_PADDING = 16
local MAX_SHORE_DIST = 10.0
local CURVATURE_SCALE = 24.0
local SLOPE_SCALE = 14.0

TerrainBake.SUN_DIR = { x = SUN_STEP_X, y = SUN_STEP_Y, z = 0.65 }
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
    local idx = y * self.width + x + 1
    return self.r[idx] or 1.0, self.g[idx] or 0.5, self.b[idx] or 1.0, self.a[idx] or 0.0
end

local function sampleGrid(grid, x, y, w, h)
    local cx = clamp(x, 0, w - 1)
    local cy = clamp(y, 0, h - 1)
    return grid[cy * w + cx + 1]
end

local function sampleGridBilinear(grid, fx, fy, w, h)
    local x0 = clamp(math.floor(fx), 0, w - 1)
    local y0 = clamp(math.floor(fy), 0, h - 1)
    local x1 = clamp(x0 + 1, 0, w - 1)
    local y1 = clamp(y0 + 1, 0, h - 1)
    local tx = fx - x0
    local ty = fy - y0
    if tx < 0 then tx = 0 elseif tx > 1 then tx = 1 end
    if ty < 0 then ty = 0 elseif ty > 1 then ty = 1 end
    local v00 = grid[y0 * w + x0 + 1]
    local v10 = grid[y0 * w + x1 + 1]
    local v01 = grid[y1 * w + x0 + 1]
    local v11 = grid[y1 * w + x1 + 1]
    local top = v00 + (v10 - v00) * tx
    local bot = v01 + (v11 - v01) * tx
    return top + (bot - top) * ty
end

--- Fast 2-pass Chamfer distance transform over a boolean mask on [x0..x1, y0..y1].
local function computeChamferDistance(mask, targetVal, w, h)
    local inf = MAX_SHORE_DIST + 2.0
    local dist = {}
    local n = w * h
    for i = 1, n do
        if mask[i] == targetVal then
            dist[i] = 0.0
        else
            dist[i] = inf
        end
    end
    local diag = 1.41421356
    -- Forward pass
    for y = 0, h - 1 do
        local row = y * w
        for x = 0, w - 1 do
            local idx = row + x + 1
            local d = dist[idx]
            if d > 0.0 then
                if x > 0 then
                    local nd = dist[idx - 1] + 1.0
                    if nd < d then d = nd end
                end
                if y > 0 then
                    local up = (y - 1) * w + x + 1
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
        for x = w - 1, 0, -1 do
            local idx = row + x + 1
            local d = dist[idx]
            if d > 0.0 then
                if x + 1 < w then
                    local nd = dist[idx + 1] + 1.0
                    if nd < d then d = nd end
                end
                if y + 1 < h then
                    local dn = (y + 1) * w + x + 1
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

    -- First update raw slope in a 1-tile padded window so smoothed slope has valid neighbors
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
            rawSlope[row + x + 1] = clamp(math.sqrt(dx * dx + dy * dy) / SLOPE_SCALE, 0.0, 1.0)
        end
    end

    for y = minY, maxY do
        local row = y * w
        for x = minX, maxX do
            local idx = row + x + 1
            local h0 = heights[idx]

            -- R: Directional Horizon Shadow via 16-step heightmap raymarch toward sun
            local maxOcc = 0.0
            for step = 1, RAY_STEPS do
                local sx = x + SUN_STEP_X * step
                local sy = y + SUN_STEP_Y * step
                if sx < 0 or sy < 0 or sx >= w - 1 or sy >= h - 1 then
                    break
                end
                local hs = sampleGridBilinear(heights, sx, sy, w, h)
                local rayH = h0 + step * SUN_ELEV_TAN
                local diff = hs - rayH
                if diff > 0.0 then
                    -- Soft penumbra falloff proportional to excess elevation and proximity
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
            local sum3 = 0.0
            for oy = -1, 1 do
                for ox = -1, 1 do
                    sum3 = sum3 + sampleGrid(heights, x + ox, y + oy, w, h)
                end
            end
            local avg3 = sum3 / 9.0
            local sum5 =
                sampleGrid(heights, x - 2, y, w, h)
                + sampleGrid(heights, x + 2, y, w, h)
                + sampleGrid(heights, x, y - 2, w, h)
                + sampleGrid(heights, x, y + 2, w, h)
                + sampleGrid(heights, x - 2, y - 2, w, h)
                + sampleGrid(heights, x + 2, y - 2, w, h)
                + sampleGrid(heights, x - 2, y + 2, w, h)
                + sampleGrid(heights, x + 2, y + 2, w, h)
            local avg5 = sum5 / 8.0
            local laplacian = (h0 - avg3) * 0.65 + (h0 - avg5) * 0.35
            gArr[idx] = clamp(0.5 + laplacian / CURVATURE_SCALE, 0.0, 1.0)

            -- A: 3x3 low-pass smoothed macro slope / talus weight
            local slSum = 0.0
            for oy = -1, 1 do
                for ox = -1, 1 do
                    slSum = slSum + sampleGrid(rawSlope, x + ox, y + oy, w, h)
                end
            end
            aArr[idx] = clamp(slSum / 9.0, 0.0, 1.0)
        end
    end
end

function TerrainBake:computeShoreSDF()
    local w = self.width
    local h = self.height
    local n = w * h
    local waterMask = self.waterMask
    local distToWater = computeChamferDistance(waterMask, true, w, h)
    local distToLand = computeChamferDistance(waterMask, false, w, h)
    local bArr = self.b
    local invMax = 0.5 / MAX_SHORE_DIST
    for i = 1, n do
        if waterMask[i] then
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
    for y = minY, maxY do
        local row = y * w
        for x = minX, maxX do
            local idx = row + x + 1
            id:setPixel(x, y, rArr[idx], gArr[idx], bArr[idx], aArr[idx])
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

    self.width = w
    self.height = h
    self.heights = {}
    self.waterMask = {}
    self.rawSlope = {}
    self.r = {}
    self.g = {}
    self.b = {}
    self.a = {}

    local heightFn = map.getHeightAt
    local waterFn = map.isWaterAt
    for y = 0, h - 1 do
        local row = y * w
        for x = 0, w - 1 do
            local idx = row + x + 1
            if heightFn then
                self.heights[idx] = heightFn(map, x, y) or 0
            else
                self.heights[idx] = readMapHeight(map, x, y, w, h)
            end
            if waterFn then
                self.waterMask[idx] = waterFn(map, x, y) == true
            else
                self.waterMask[idx] = readMapIsWater(map, x, y, w, h)
            end
            self.rawSlope[idx] = 0.0
            self.r[idx] = 1.0
            self.g[idx] = 0.5
            self.b[idx] = 1.0
            self.a[idx] = 0.0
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
            local idx = row + x + 1
            if heightFn then
                self.heights[idx] = heightFn(map, x, y) or 0
            else
                self.heights[idx] = readMapHeight(map, x, y, w, h)
            end
            local isW = waterFn and (waterFn(map, x, y) == true) or readMapIsWater(map, x, y, w, h)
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
