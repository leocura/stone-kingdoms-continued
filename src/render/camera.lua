-- Isometric camera with smooth eased zoom, WASD/arrow/edge/right-drag pan, and frustum culling.
-- Zero _G access and fully testable headlessly via injected input tables.

local Config = require("src.terrain.TerrainConfig")

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local HALF_TW = Config.HALF_TILE_WIDTH
local HALF_TH = Config.HALF_TILE_HEIGHT
local CLIFF_PX = Config.CLIFF_HEIGHT_PX

local Camera = {}
Camera.__index = Camera

local function outCubic(t, b, c, d)
    local p = t / d - 1.0
    return c * (p * p * p + 1.0) + b
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

---@param opts? table { worldW, worldH, screenW, screenH, isoX, isoY, scale, panSpeed, edgePanMargin }
---@return table
function Camera.new(opts)
    local options = opts or {}
    local scale = clamp(options.scale or 0.75, 0.3, 4.0)
    local self = setmetatable({
        worldW = options.worldW or 256,
        worldH = options.worldH or 256,
        screenW = options.screenW or 1280,
        screenH = options.screenH or 720,
        isoX = options.isoX or 0,
        isoY = options.isoY or 0,
        viewX = options.viewX or 0,
        viewY = options.viewY or 0,
        scale = scale,
        startScale = scale,
        targetScale = scale,
        easeTimer = 0.2,
        easeDuration = 0.2,
        minScale = options.minScale or 0.3,
        maxScale = options.maxScale or 4.0,
        panSpeed = options.panSpeed or 650,
        edgePanMargin = options.edgePanMargin or 4,
        enableEdgePan = options.enableEdgePan ~= false,
        enableRightDrag = options.enableRightDrag ~= false,
        enableWASDPan = options.enableWASDPan ~= false,
        enableArrowPan = options.enableArrowPan ~= false,
        _dragging = false,
        _lastMouseX = 0,
        _lastMouseY = 0,
    }, Camera)
    return self
end

function Camera:setScreenSize(w, h)
    if w and w > 0 then self.screenW = w end
    if h and h > 0 then self.screenH = h end
end

function Camera:setWorldSize(w, h)
    if w and w > 0 then self.worldW = w end
    if h and h > 0 then self.worldH = h end
end

function Camera:isoToScreen(gx, gy, elevH)
    local h = elevH or 0.0
    return self.isoX + (gx - gy) * HALF_TW, self.isoY + (gx + gy) * HALF_TH - h * CLIFF_PX
end

function Camera:screenToIso(sx, sy)
    local u = (sx - self.isoX) / HALF_TW
    local v = (sy - self.isoY) / HALF_TH
    return (u + v) * 0.5, (v - u) * 0.5
end

function Camera:screenPixelToWorld(px, py)
    return (px - self.screenW * 0.5) / self.scale + self.viewX,
        (py - self.screenH * 0.5) / self.scale + self.viewY
end

function Camera:worldToScreenPixel(wx, wy)
    return (wx - self.viewX) * self.scale + self.screenW * 0.5,
        (wy - self.viewY) * self.scale + self.screenH * 0.5
end

function Camera:screenPixelToGrid(px, py)
    local wx, wy = self:screenPixelToWorld(px, py)
    return self:screenToIso(wx, wy)
end

function Camera:centerOnTile(gx, gy, elevH)
    local wx, wy = self:isoToScreen(gx, gy, elevH)
    self.viewX = wx
    self.viewY = wy
    self:clampToWorld()
    self:syncAudioListener()
end

function Camera:clampToWorld()
    local minWX = self.isoX - self.worldH * HALF_TW
    local maxWX = self.isoX + self.worldW * HALF_TW
    local minWY = self.isoY - 128
    local maxWY = self.isoY + (self.worldW + self.worldH) * HALF_TH + 128
    self.viewX = clamp(self.viewX, minWX, maxWX)
    self.viewY = clamp(self.viewY, minWY, maxWY)
end

function Camera:zoom(wheelY)
    if not wheelY or wheelY == 0 then
        return
    end
    self.startScale = self.scale
    self.easeTimer = 0.0
    local nextTarget
    if wheelY > 0 then
        local step = (self.scale >= 3 and 1.0) or (self.scale >= 2 and 0.5) or (self.scale >= 1 and 0.25) or 0.1
        nextTarget = self.scale + step * wheelY
    else
        local step = (self.scale >= 3 and 1.0) or (self.scale > 1 and 0.25) or (self.scale == 1 and 0.25) or 0.1
        nextTarget = self.scale + step * wheelY
    end
    self.targetScale = clamp(nextTarget, self.minScale, self.maxScale)
end

function Camera:getZFromZoom()
    if self.scale < 1 then
        return (1 - self.scale) * 50
    elseif self.scale > 1 then
        return self.scale
    end
    return 1
end

function Camera:syncAudioListener()
    if love and love.audio and love.audio.setPosition then
        love.audio.setPosition(self.viewX / 100.0, self.viewY / 100.0, self:getZFromZoom())
    end
end

function Camera:update(dt, input)
    local delta = dt or 0
    if delta < 0 then delta = 0 end

    if self.startScale ~= self.targetScale then
        self.easeTimer = self.easeTimer + delta
        if self.easeTimer >= self.easeDuration then
            self.easeTimer = self.easeDuration
            self.scale = self.targetScale
            self.startScale = self.targetScale
        else
            self.scale = outCubic(self.easeTimer, self.startScale, self.targetScale - self.startScale, self.easeDuration)
        end
    end

    local isDown = input and input.isDown or (love and love.keyboard and love.keyboard.isDown)
    local mouseDown = input and input.isMouseDown or (love and love.mouse and love.mouse.isDown)
    local getMousePos = input and input.getMousePosition or (love and love.mouse and love.mouse.getPosition)

    local moved = false
    local mx, my = 0, 0
    if getMousePos then
        mx, my = getMousePos()
    end

    local rightHeld = self.enableRightDrag and mouseDown and mouseDown(2)
    if rightHeld then
        if self._dragging then
            local dx = mx - self._lastMouseX
            local dy = my - self._lastMouseY
            if dx ~= 0 or dy ~= 0 then
                self.viewX = self.viewX - dx / self.scale
                self.viewY = self.viewY - dy / self.scale
                moved = true
            end
        end
        self._dragging = true
        self._lastMouseX = mx
        self._lastMouseY = my
    else
        self._dragging = false
    end

    local panX, panY = 0, 0
    if isDown then
        if (self.enableWASDPan and isDown("a")) or (self.enableArrowPan and isDown("left")) then panX = panX - 1 end
        if (self.enableWASDPan and isDown("d")) or (self.enableArrowPan and isDown("right")) then panX = panX + 1 end
        if (self.enableWASDPan and isDown("w")) or (self.enableArrowPan and isDown("up")) then panY = panY - 1 end
        if (self.enableWASDPan and isDown("s")) or (self.enableArrowPan and isDown("down")) then panY = panY + 1 end
    end

    if self.enableEdgePan and not rightHeld and getMousePos and (mx > 0 or my > 0) then
        local margin = self.edgePanMargin
        if mx <= margin then panX = panX - 1 end
        if mx >= self.screenW - 1 - margin then panX = panX + 1 end
        if my <= margin then panY = panY - 1 end
        if my >= self.screenH - 1 - margin then panY = panY + 1 end
    end

    if panX ~= 0 or panY ~= 0 then
        local speed = (self.panSpeed / max(0.35, self.scale)) * delta
        self.viewX = self.viewX + panX * speed
        self.viewY = self.viewY + panY * speed
        moved = true
    end

    if moved then
        self:clampToWorld()
        self:syncAudioListener()
    end
end

function Camera:getViewBounds(padX, padY)
    local px = padX or 160
    local py = padY or 220
    local minX, minY = self:screenPixelToWorld(-px, -py)
    local maxX, maxY = self:screenPixelToWorld(self.screenW + px, self.screenH + py)
    return {
        minX = minX,
        minY = minY,
        maxX = maxX,
        maxY = maxY,
    }
end

function Camera:getVisibleChunkRange(chunkSize, chunksW, chunksH, padChunks)
    local cs = chunkSize or Config.CHUNK_SIZE
    local pad = padChunks or 1
    local vb = self:getViewBounds(160, 220)
    local gx0, gy0 = self:screenToIso(vb.minX, vb.minY)
    local gx1, gy1 = self:screenToIso(vb.maxX, vb.minY)
    local gx2, gy2 = self:screenToIso(vb.minX, vb.maxY)
    local gx3, gy3 = self:screenToIso(vb.maxX, vb.maxY)
    local minG = min(gx0, gx1, gx2, gx3)
    local maxG = max(gx0, gx1, gx2, gx3)
    local minH = min(gy0, gy1, gy2, gy3)
    local maxH = max(gy0, gy1, gy2, gy3)
    local cx0 = max(0, floor(minG / cs) - pad)
    local cy0 = max(0, floor(minH / cs) - pad)
    local cx1 = min(chunksW - 1, ceil(maxG / cs) + pad)
    local cy1 = min(chunksH - 1, ceil(maxH / cs) + pad)
    return cx0, cy0, cx1, cy1
end

return Camera
