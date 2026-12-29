-- WallDragTool: Bresenham drag-line preview & batch placement tool for linear prefabs
-- (StoneWall, WoodenWall, WalkableWoodenWall, Moat, Crenellation, KillingPits, PitchDitch, Stairs).
-- Right-click cancels an active drag before popping the tool. Zero _G mutations.

local Config = require("src.terrain.TerrainConfig")
local Prefabs = require("src.data.prefabs")
local Construction = require("src.sim.construction")

local CLIFF_PX = Config.CLIFF_HEIGHT_PX

local WallDragTool = {}
WallDragTool.__index = WallDragTool

local function drawTileDiamond(camera, terrainView, gx, gy, fill, stroke)
    local elev = terrainView:getElevation(gx, gy) * CLIFF_PX
    local x0, y0 = camera:isoToScreen(gx, gy, 0)
    local x1, y1 = camera:isoToScreen(gx + 1, gy, 0)
    local x2, y2 = camera:isoToScreen(gx + 1, gy + 1, 0)
    local x3, y3 = camera:isoToScreen(gx, gy + 1, 0)
    y0, y1, y2, y3 = y0 - elev, y1 - elev, y2 - elev, y3 - elev
    love.graphics.setColor(fill[1], fill[2], fill[3], fill[4])
    love.graphics.polygon("fill", x0, y0, x1, y1, x2, y2, x3, y3)
    love.graphics.setColor(stroke[1], stroke[2], stroke[3], stroke[4])
    love.graphics.polygon("line", x0, y0, x1, y1, x2, y2, x3, y3)
end

---@param opts table { construction, camera, terrainView, prefabSlug, onPlaced, onError, onCancel }
---@return table
function WallDragTool.new(opts)
    local def = Prefabs.getBySlug(opts.prefabSlug)
    return setmetatable({
        id = "active_tool",
        kind = "wall_tool",
        construction = opts.construction,
        camera = opts.camera,
        terrainView = opts.terrainView,
        prefabSlug = opts.prefabSlug,
        def = def,
        dragging = false,
        anchorGx = -1,
        anchorGy = -1,
        hoverGx = -1,
        hoverGy = -1,
        previewTiles = {},
        onPlaced = opts.onPlaced,
        onError = opts.onError,
        onCancel = opts.onCancel,
    }, WallDragTool)
end

function WallDragTool:rebuildPreview()
    if self.hoverGx < 0 or self.hoverGy < 0 then
        self.previewTiles = {}
        return
    end
    local pts = self.dragging
        and Construction.previewLine(self.anchorGx, self.anchorGy, self.hoverGx, self.hoverGy)
        or { { gx = self.hoverGx, gy = self.hoverGy } }
    local out = {}
    for i = 1, #pts do
        local p = pts[i]
        local ok, reason = self.construction:canPlace(self.prefabSlug, p.gx, p.gy)
        out[i] = { gx = p.gx, gy = p.gy, ok = ok, reason = reason }
    end
    self.previewTiles = out
end

function WallDragTool:updateHover(screenX, screenY)
    local gx, gy = self.camera:screenPixelToGrid(screenX, screenY)
    self.hoverGx = math.floor(gx)
    self.hoverGy = math.floor(gy)
    self:rebuildPreview()
end

function WallDragTool:beginDrag(gx, gy)
    self.dragging = true
    self.anchorGx = gx
    self.anchorGy = gy
    self.hoverGx = gx
    self.hoverGy = gy
    self:rebuildPreview()
end

function WallDragTool:commitDrag()
    if not self.dragging then
        return { placed = {}, failed = {}, count = 0 }
    end
    local res = self.construction:placeLine(self.prefabSlug, self.anchorGx, self.anchorGy, self.hoverGx, self.hoverGy)
    self.dragging = false
    self:rebuildPreview()
    if res.count > 0 and self.onPlaced then
        self.onPlaced(res)
    elseif res.count == 0 and res.failed[1] and self.onError then
        self.onError(res.failed[1].reason or "Cannot place here")
    end
    return res
end

function WallDragTool:cancelDrag()
    if self.dragging then
        self.dragging = false
        self:rebuildPreview()
        return true
    end
    return false
end

function WallDragTool:drawWorld(theme)
    if not (love and love.graphics) or #self.previewTiles == 0 then
        return
    end
    local c = theme and theme.colors or {
        good = { 0.24, 0.78, 0.34, 0.95 },
        goodFill = { 0.24, 0.78, 0.34, 0.28 },
        bad = { 0.86, 0.24, 0.22, 0.95 },
        badFill = { 0.86, 0.24, 0.22, 0.30 },
    }
    love.graphics.push("all")
    for i = 1, #self.previewTiles do
        local t = self.previewTiles[i]
        drawTileDiamond(self.camera, self.terrainView, t.gx, t.gy,
            t.ok and c.goodFill or c.badFill,
            t.ok and c.good or c.bad)
    end
    love.graphics.pop()
end

function WallDragTool:drawScreen(widgets, screenW, _screenH)
    if #self.previewTiles == 0 then return end
    local okCount = 0
    local badReason = nil
    for i = 1, #self.previewTiles do
        if self.previewTiles[i].ok then
            okCount = okCount + 1
        elseif not badReason then
            badReason = self.previewTiles[i].reason
        end
    end
    local sx, sy = self.camera:worldToScreenPixel(self.camera:isoToScreen(self.hoverGx, self.hoverGy, self.terrainView:getElevation(self.hoverGx, self.hoverGy)))
    local tx = math.max(12, math.min(screenW - 220, sx + 16))
    local label = self.dragging
        and string.format("%s × %d", self.prefabSlug, okCount)
        or (badReason or self.prefabSlug)
    widgets:drawText(label, tx, math.max(12, sy - 24), {
        fontSize = 12,
        color = okCount > 0 and widgets.theme.colors.good or widgets.theme.colors.bad,
    })
end

function WallDragTool:toInputLayer()
    return {
        id = self.id,
        kind = "active_tool",
        modal = false,
        cancelPop = true,
        onCancel = function()
            if self:cancelDrag() then
                return false
            end
            if self.onCancel then
                self.onCancel()
                return false
            end
            return true
        end,
        onMouseMoved = function(x, y)
            self:updateHover(x, y)
            return false
        end,
        onMousePressed = function(x, y, button)
            if button == 2 then
                if not self:cancelDrag() and self.onCancel then
                    self.onCancel()
                end
                return true
            elseif button == 1 then
                local gx, gy = self.camera:screenPixelToGrid(x, y)
                self:beginDrag(math.floor(gx), math.floor(gy))
                return true
            end
            return false
        end,
        onMouseReleased = function(x, y, button)
            if button == 1 and self.dragging then
                local gx, gy = self.camera:screenPixelToGrid(x, y)
                self.hoverGx = math.floor(gx)
                self.hoverGy = math.floor(gy)
                self:commitDrag()
                return true
            end
            return false
        end,
    }
end

return WallDragTool
