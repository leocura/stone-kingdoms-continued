local RenderUtils = {}

local cachedImages = {}

function RenderUtils.getTileElevation(gx, gy)
    if not (_G.state and _G.state.map and _G.state.map.heightmap) then
        return 0
    end
    local cx, cy, xx, yy = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local hm = _G.state.map.heightmap
    if hm[cx] and hm[cx][cy] and hm[cx][cy][xx] then
        return (hm[cx][cy][xx][yy] or 0) * 2
    end
    return 0
end

function RenderUtils.worldToScreenXY(gx, gy, scaleOverride)
    local sx = _G.IsoToScreenX(gx, gy)
    local sy = _G.IsoToScreenY(gx, gy)
    local scale = scaleOverride or (_G.state and _G.state.scaleX) or 1
    local vx = (_G.state and _G.state.viewXview) or 0
    local vy = (_G.state and _G.state.viewYview) or 0
    local fx = sx - vx - (sx - vx) * (1 - scale)
    local fy = sy - vy - (sy - vy) * (1 - scale)
    return fx, fy, scale
end

function RenderUtils.worldToScreen(gx, gy, scaleOverride)
    local tileGX, tileGY = math.floor(gx + 0.5), math.floor(gy + 0.5)
    local elevationOffsetY = RenderUtils.getTileElevation(tileGX, tileGY)
    local fx, fy, scale = RenderUtils.worldToScreenXY(gx, gy, scaleOverride)
    return fx, fy - elevationOffsetY * scale, scale
end

function RenderUtils.loadImageSafe(path)
    if not path then
        return nil
    end
    if cachedImages[path] ~= nil then
        return cachedImages[path] or nil
    end
    if love and love.graphics and love.graphics.newImage then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            if img.setFilter then
                img:setFilter("nearest", "nearest")
            end
            cachedImages[path] = img
            return img
        end
    end
    cachedImages[path] = false
    return nil
end

function RenderUtils.clearImageCache()
    cachedImages = {}
end

return RenderUtils
