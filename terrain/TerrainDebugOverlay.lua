-- Toggleable debug overlay visualizing TerrainGrid footprint_grid bitflags.
-- Phase 1 of the Dual-Grid + SDF terrain revamp.

local bit = _G.bit or require("bit")
local Config = require("terrain.TerrainConfig")

local band = bit.band
local floor = math.floor

local TerrainDebugOverlay = _G.class("TerrainDebugOverlay")

-- Distinct translucent colors per footprint_grid bitflag (priority: water > cliff > occupied > slope > road > flat)
TerrainDebugOverlay.COLORS = {
    water    = { 0.15, 0.45, 0.95, 0.42 },
    cliff    = { 0.92, 0.18, 0.18, 0.48 },
    occupied = { 0.95, 0.55, 0.12, 0.46 },
    slope    = { 0.95, 0.85, 0.18, 0.42 },
    road     = { 0.88, 0.88, 0.90, 0.36 },
    flat     = { 0.18, 0.82, 0.32, 0.24 },
}

function TerrainDebugOverlay:initialize()
    self.active = false
    self.radius = 24
end

function TerrainDebugOverlay:isActive()
    return self.active == true
end

function TerrainDebugOverlay:setActive(enabled)
    self.active = enabled == true
    return self.active
end

function TerrainDebugOverlay:toggle()
    self.active = not self.active
    return self.active
end

function TerrainDebugOverlay.getColorForFlags(flags)
    if band(flags, Config.BIT_WATER) ~= 0 then
        return TerrainDebugOverlay.COLORS.water, "water"
    elseif band(flags, Config.BIT_CLIFF_WALL) ~= 0 then
        return TerrainDebugOverlay.COLORS.cliff, "cliff"
    elseif band(flags, Config.BIT_OCCUPIED) ~= 0 then
        return TerrainDebugOverlay.COLORS.occupied, "occupied"
    elseif band(flags, Config.BIT_WALKABLE_SLOPE) ~= 0 then
        return TerrainDebugOverlay.COLORS.slope, "slope"
    elseif band(flags, Config.BIT_ROAD) ~= 0 then
        return TerrainDebugOverlay.COLORS.road, "road"
    elseif band(flags, Config.BIT_FLAT_GROUND) ~= 0 then
        return TerrainDebugOverlay.COLORS.flat, "flat"
    end
    return TerrainDebugOverlay.COLORS.cliff, "unknown"
end

function TerrainDebugOverlay:draw(terrainGrid, stateOverride)
    if not self.active or not terrainGrid then
        return 0
    end
    if not love or not love.graphics or not love.graphics.polygon or _G.testMode then
        return 0
    end
    local st = stateOverride or _G.state
    if not st then
        return 0
    end
    local scale = st.scaleX or 1.0
    local vx = st.viewXview or 0
    local vy = st.viewYview or 0
    local isoX = _G.IsoX or 0
    local isoY = _G.IsoY or 0
    local halfW = Config.HALF_TILE_WIDTH
    local halfH = Config.HALF_TILE_HEIGHT
    local cliffPx = Config.CLIFF_HEIGHT_PX

    local centerX = 0
    local centerY = 0
    if _G.ScreenToIsoX and _G.ScreenToIsoY then
        centerX = floor(_G.ScreenToIsoX(vx - isoX, vy - isoY))
        centerY = floor(_G.ScreenToIsoY(vx - isoX, vy - isoY))
    end

    local r = self.radius
    local minX = math.max(0, centerX - r)
    local maxX = math.min(terrainGrid.mapW - 1, centerX + r)
    local minY = math.max(0, centerY - r)
    local maxY = math.min(terrainGrid.mapH - 1, centerY + r)

    local drawn = 0
    love.graphics.push("all")
    for gy = minY, maxY do
        for gx = minX, maxX do
            local flags = terrainGrid:getFootprint(gx, gy)
            local col = TerrainDebugOverlay.getColorForFlags(flags)
            local h = terrainGrid:getElevation(gx, gy)
            local sx = isoX + (gx - gy) * halfW
            local sy = isoY + (gx + gy) * halfH - h * cliffPx
            local fx = (sx - vx) * scale
            local fy = (sy - vy) * scale
            love.graphics.setColor(col[1], col[2], col[3], col[4])
            love.graphics.polygon("fill",
                fx, fy + halfH * scale,
                fx + halfW * scale, fy,
                fx + halfW * 2 * scale, fy + halfH * scale,
                fx + halfW * scale, fy + halfH * 2 * scale
            )
            drawn = drawn + 1
        end
    end
    love.graphics.pop()
    return drawn
end

return TerrainDebugOverlay:new()
