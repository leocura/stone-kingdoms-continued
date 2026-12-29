-- DemolishTool: attachment-first demolition cursor and highlight overlay on UIInputStack.
-- Highlights the exact target returned by ConstructionSystem:getEntityAt(gx, gy) (prioritizing
-- wall attachments, crenellations, and drawbridges over their host wall/moat). Zero _G mutations.

local Config = require("src.terrain.TerrainConfig")

local CLIFF_PX = Config.CLIFF_HEIGHT_PX

local DemolishTool = {}
DemolishTool.__index = DemolishTool

---@param opts table { construction, camera, terrainView, onDemolished, onError, onCancel }
---@return table
function DemolishTool.new(opts)
    return setmetatable({
        id = "active_tool",
        kind = "demolish_tool",
        construction = opts.construction,
        camera = opts.camera,
        terrainView = opts.terrainView,
        hoverGx = -1,
        hoverGy = -1,
        target = nil, -- { eid, def, gx, gy, w, h }
        onDemolished = opts.onDemolished,
        onError = opts.onError,
        onCancel = opts.onCancel,
    }, DemolishTool)
end

function DemolishTool:updateHover(screenX, screenY)
    local gx, gy = self.camera:screenPixelToGrid(screenX, screenY)
    self.hoverGx = math.floor(gx)
    self.hoverGy = math.floor(gy)
    local eid, def, ax, ay, fw, fh = self.construction:getEntityAt(self.hoverGx, self.hoverGy)
    if eid ~= 0 and def then
        self.target = { eid = eid, def = def, gx = ax, gy = ay, w = fw, h = fh }
    else
        self.target = nil
    end
end

function DemolishTool:tryDemolishAt(gx, gy)
    local ok, err, info = self.construction:demolishAt(gx, gy)
    if ok then
        if self.onDemolished then
            self.onDemolished(info)
        end
        local eid, def, ax, ay, fw, fh = self.construction:getEntityAt(gx, gy)
        self.target = (eid ~= 0 and def) and { eid = eid, def = def, gx = ax, gy = ay, w = fw, h = fh } or nil
        return true, info
    end
    if self.onError then
        self.onError(err or "Nothing to demolish")
    end
    return false, err
end

function DemolishTool:drawWorld(theme)
    if not (love and love.graphics) or not self.target then
        return
    end
    local t = self.target
    local c = theme and theme.colors or {
        bad = { 0.86, 0.24, 0.22, 0.95 },
        badFill = { 0.86, 0.24, 0.22, 0.30 },
    }
    local elev = self.terrainView:getElevation(t.gx, t.gy) * CLIFF_PX
    local x0, y0 = self.camera:isoToScreen(t.gx, t.gy, 0)
    local x1, y1 = self.camera:isoToScreen(t.gx + t.w, t.gy, 0)
    local x2, y2 = self.camera:isoToScreen(t.gx + t.w, t.gy + t.h, 0)
    local x3, y3 = self.camera:isoToScreen(t.gx, t.gy + t.h, 0)
    love.graphics.push("all")
    love.graphics.setColor(c.badFill[1], c.badFill[2], c.badFill[3], c.badFill[4])
    love.graphics.polygon("fill", x0, y0 - elev, x1, y1 - elev, x2, y2 - elev, x3, y3 - elev)
    love.graphics.setColor(c.bad[1], c.bad[2], c.bad[3], c.bad[4])
    love.graphics.polygon("line", x0, y0 - elev, x1, y1 - elev, x2, y2 - elev, x3, y3 - elev)
    love.graphics.pop()
end

function DemolishTool:drawScreen(widgets, screenW, _screenH)
    if not self.target then return end
    local t = self.target
    local sx, sy = self.camera:worldToScreenPixel(self.camera:isoToScreen(t.gx, t.gy, self.terrainView:getElevation(t.gx, t.gy)))
    local label = "Demolish " .. t.def.slug
    if not t.def.destructible then
        label = t.def.slug .. " (protected)"
    elseif t.def.isWallAttachment then
        label = "Remove " .. t.def.slug .. " (attachment)"
    elseif t.def.keepsHost then
        label = "Remove " .. t.def.slug
    end
    widgets:drawText(label, math.max(12, math.min(screenW - 240, sx + 16)), math.max(12, sy - 24), {
        fontSize = 12,
        color = widgets.theme.colors.bad,
    })
end

function DemolishTool:toInputLayer()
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
                self:tryDemolishAt(self.hoverGx, self.hoverGy)
                return true
            end
            return false
        end,
    }
end

return DemolishTool
