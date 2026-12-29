-- Toggleable debug overlay visualizing derived footprint bitflags over TerrainChunkView.
-- Pure plain metatable module with zero _G dependencies.

local bit = require("bit")
local Config = require("src.terrain.TerrainConfig")

local band = bit.band
local floor = math.floor

local TerrainDebugOverlay = {}
TerrainDebugOverlay.__index = TerrainDebugOverlay

TerrainDebugOverlay.COLORS = {
    water    = { 0.15, 0.45, 0.95, 0.42 },
    cliff    = { 0.92, 0.18, 0.18, 0.48 },
    occupied = { 0.95, 0.55, 0.12, 0.46 },
    slope    = { 0.95, 0.85, 0.18, 0.42 },
    road     = { 0.88, 0.88, 0.90, 0.36 },
    flat     = { 0.18, 0.82, 0.32, 0.24 },
}

function TerrainDebugOverlay.new(opts)
    local options = opts or {}
    return setmetatable({
        active = false,
        radius = options.radius or 24,
        headless = options.headless == true,
    }, TerrainDebugOverlay)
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

---Draws diamond footprint overlays inside world camera space (or direct screen space if camera has screenPixel).
---@param terrainView table TerrainChunkView
---@param camera table Camera providing viewX, viewY, isoX, isoY, screenToIso
---@return integer tilesDrawn
function TerrainDebugOverlay:draw(terrainView, camera)
    if not self.active or self.headless or not terrainView or not camera then
        return 0
    end
    if not love or not love.graphics or not love.graphics.polygon then
        return 0
    end
    local isoX = camera.isoX or 0
    local isoY = camera.isoY or 0
    local halfW = Config.HALF_TILE_WIDTH
    local halfH = Config.HALF_TILE_HEIGHT
    local cliffPx = Config.CLIFF_HEIGHT_PX

    local centerX, centerY = camera:screenToIso(camera.viewX or 0, camera.viewY or 0)
    centerX = floor(centerX)
    centerY = floor(centerY)

    local r = self.radius
    local minX = math.max(0, centerX - r)
    local maxX = math.min(terrainView.mapW - 1, centerX + r)
    local minY = math.max(0, centerY - r)
    local maxY = math.min(terrainView.mapH - 1, centerY + r)

    local drawn = 0
    love.graphics.push("all")
    for gy = minY, maxY do
        for gx = minX, maxX do
            local flags = terrainView:getFootprint(gx, gy)
            local col = TerrainDebugOverlay.getColorForFlags(flags)
            local h = terrainView:getElevation(gx, gy)
            local sx = isoX + (gx - gy) * halfW
            local sy = isoY + (gx + gy) * halfH - h * cliffPx
            love.graphics.setColor(col[1], col[2], col[3], col[4])
            love.graphics.polygon("fill",
                sx, sy + halfH,
                sx + halfW, sy,
                sx + halfW * 2, sy + halfH,
                sx + halfW, sy + halfH * 2
            )
            drawn = drawn + 1
        end
    end
    love.graphics.pop()
    return drawn
end

return TerrainDebugOverlay
