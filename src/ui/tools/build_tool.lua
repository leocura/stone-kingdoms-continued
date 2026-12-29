-- BuildTool: single-structure ghost preview & placement tool pushed onto UIInputStack.
-- Evaluates ConstructionSystem:canPlace declaratively, draws isometric footprint preview,
-- and cancels cleanly on right-click or Escape. Zero _G mutations.

local Config = require("src.terrain.TerrainConfig")
local Prefabs = require("src.data.prefabs")

local HALF_TW = Config.HALF_TILE_WIDTH
local HALF_TH = Config.HALF_TILE_HEIGHT
local CLIFF_PX = Config.CLIFF_HEIGHT_PX

local BuildTool = {}
BuildTool.__index = BuildTool

local function drawIsoFootprint(camera, terrainView, gx, gy, w, h, fill, stroke)
    local elev = terrainView:getElevation(gx, gy) * CLIFF_PX
    local x0, y0 = camera:isoToScreen(gx, gy, 0)
    local x1, y1 = camera:isoToScreen(gx + w, gy, 0)
    local x2, y2 = camera:isoToScreen(gx + w, gy + h, 0)
    local x3, y3 = camera:isoToScreen(gx, gy + h, 0)
    y0, y1, y2, y3 = y0 - elev, y1 - elev, y2 - elev, y3 - elev
    love.graphics.setColor(fill[1], fill[2], fill[3], fill[4])
    love.graphics.polygon("fill", x0, y0, x1, y1, x2, y2, x3, y3)
    love.graphics.setColor(stroke[1], stroke[2], stroke[3], stroke[4])
    love.graphics.polygon("line", x0, y0, x1, y1, x2, y2, x3, y3)
end

---@param opts table { construction, camera, terrainView, prefabSlug, onPlaced, onError, onCancel }
---@return table
function BuildTool.new(opts)
    local def = Prefabs.getBySlug(opts.prefabSlug)
    return setmetatable({
        id = "active_tool",
        kind = "build_tool",
        construction = opts.construction,
        camera = opts.camera,
        terrainView = opts.terrainView,
        spriteRenderer = opts.spriteRenderer,
        prefabSlug = opts.prefabSlug,
        def = def,
        hoverGx = -1,
        hoverGy = -1,
        canPlaceHere = false,
        invalidReason = nil,
        onPlaced = opts.onPlaced,
        onError = opts.onError,
        onCancel = opts.onCancel,
    }, BuildTool)
end

function BuildTool:updateHover(screenX, screenY)
    local gx, gy = self.camera:screenPixelToGrid(screenX, screenY)
    self.hoverGx = math.floor(gx)
    self.hoverGy = math.floor(gy)
    local ok, reason = self.construction:canPlace(self.prefabSlug, self.hoverGx, self.hoverGy)
    self.canPlaceHere = ok
    self.invalidReason = reason
end

function BuildTool:tryPlaceAt(gx, gy)
    local eid, err = self.construction:place(self.prefabSlug, gx, gy)
    if eid ~= 0 then
        if self.onPlaced then
            self.onPlaced(eid, self.prefabSlug, gx, gy)
        end
        -- Re-evaluate validity at cursor after placing
        local ok, reason = self.construction:canPlace(self.prefabSlug, gx, gy)
        self.canPlaceHere = ok
        self.invalidReason = reason
        return true, eid
    end
    if self.onError then
        self.onError(err or "Cannot place here")
    end
    return false, err
end

function BuildTool:drawWorld(theme)
    if not (love and love.graphics) or not self.def or self.hoverGx < 0 or self.hoverGy < 0 then
        return
    end
    local c = theme and theme.colors or {
        good = { 0.24, 0.78, 0.34, 0.95 },
        goodFill = { 0.24, 0.78, 0.34, 0.28 },
        bad = { 0.86, 0.24, 0.22, 0.95 },
        badFill = { 0.86, 0.24, 0.22, 0.30 },
    }
    local fill = self.canPlaceHere and c.goodFill or c.badFill
    local stroke = self.canPlaceHere and c.good or c.bad
    love.graphics.push("all")
    local pw = self.def.placementW or self.def.w
    local ph = self.def.placementH or self.def.h
    if pw > self.def.w or ph > self.def.h then
        local plotFill = { fill[1], fill[2], fill[3], fill[4] * 0.5 }
        local plotStroke = { stroke[1], stroke[2], stroke[3], stroke[4] * 0.65 }
        drawIsoFootprint(self.camera, self.terrainView, self.hoverGx, self.hoverGy, pw, ph, plotFill, plotStroke)
    end
    drawIsoFootprint(self.camera, self.terrainView, self.hoverGx, self.hoverGy, self.def.w, self.def.h, fill, stroke)
    local drewSprite = false
    if self.spriteRenderer and self.spriteRenderer.drawBuildingGhostWorld then
        drewSprite = self.spriteRenderer:drawBuildingGhostWorld(
            self.def, self.hoverGx, self.hoverGy, self.terrainView, self.camera, self.canPlaceHere
        )
    end
    if not drewSprite then
        local cx, cy = self.camera:isoToScreen(self.hoverGx + self.def.w * 0.5, self.hoverGy + self.def.h * 0.5, self.terrainView:getElevation(self.hoverGx, self.hoverGy))
        love.graphics.setColor(stroke[1], stroke[2], stroke[3], 0.95)
        love.graphics.print(self.def.slug, cx - HALF_TW * 0.6, cy - HALF_TH * 0.8)
    end
    love.graphics.pop()
end

function BuildTool:drawScreen(widgets, screenW, _screenH)
    if not self.invalidReason or self.hoverGx < 0 or self.hoverGy < 0 then
        return
    end
    local sx, sy = self.camera:worldToScreenPixel(self.camera:isoToScreen(self.hoverGx, self.hoverGy, self.terrainView:getElevation(self.hoverGx, self.hoverGy)))
    local clampedX = math.max(12, math.min(screenW - 220, sx + 16))
    widgets:drawText(self.invalidReason, clampedX, math.max(12, sy - 24), {
        fontSize = 12,
        color = widgets.theme.colors.bad,
    })
end

function BuildTool:toInputLayer()
    return {
        id = self.id,
        kind = "active_tool",
        modal = false,
        cancelPop = true,
        onCancel = function()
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
                if self.onCancel then self.onCancel() end
                return true
            elseif button == 1 then
                self:updateHover(x, y)
                self:tryPlaceAt(self.hoverGx, self.hoverGy)
                return true
            end
            return false
        end,
    }
end

return BuildTool
