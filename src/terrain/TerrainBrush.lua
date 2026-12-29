-- Map-editor & procedural-gen brush helpers painting elevation tiers and slope ramps
-- directly onto SK_TerrainChunk ECS components with isolated dirty-chunk updates.

local Config = require("src.terrain.TerrainConfig")

local floor, ceil, sqrt, max, min = math.floor, math.ceil, math.sqrt, math.max, math.min

local TerrainBrush = {}

local function clampInt(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function quantize(val, step)
    if not step or step <= 0 then
        return val
    end
    return floor(val / step + 0.5) * step
end

local function brushWeight(dx, dy, radius, shape, blendEdge)
    local dist
    if shape == "square" then
        local ax = dx < 0 and -dx or dx
        local ay = dy < 0 and -dy or dy
        dist = ax > ay and ax or ay
    else
        dist = sqrt(dx * dx + dy * dy)
    end
    if dist > radius + 1e-6 then
        return 0.0
    end
    local feather = blendEdge or 0.0
    if feather <= 0.0 or radius <= 0.0 then
        return 1.0
    end
    local inner = max(0.0, radius * (1.0 - clamp(feather, 0.0, 1.0)))
    if dist <= inner then
        return 1.0
    end
    local t = (dist - inner) / max(1e-6, radius - inner)
    return 1.0 - t * t * (3.0 - 2.0 * t)
end

function TerrainBrush.paintElevation(view, cx, cy, radius, targetHeight, opts)
    local o = opts or {}
    local r = max(0, tonumber(radius) or 0)
    local mode = o.mode or "set"
    local shape = o.shape or "circle"
    local skipWater = o.skipWater ~= false
    local step = o.step
    local blendEdge = o.blendEdge or 0.0
    local setSlope = o.slopeRadius

    local baseHeight = targetHeight
    if mode == "flatten" and baseHeight == nil then
        baseHeight = view:getElevation(clampInt(floor(cx), 0, view.mapW - 1), clampInt(floor(cy), 0, view.mapH - 1))
    end
    baseHeight = baseHeight or 0.0

    local x0 = clampInt(floor(cx - r), 0, view.mapW - 1)
    local y0 = clampInt(floor(cy - r), 0, view.mapH - 1)
    local x1 = clampInt(ceil(cx + r), 0, view.mapW - 1)
    local y1 = clampInt(ceil(cy + r), 0, view.mapH - 1)

    local modified = 0
    for y = y0, y1 do
        for x = x0, x1 do
            local w = brushWeight(x - cx, y - cy, r, shape, blendEdge)
            if w > 0.0 then
                local skip = skipWater and Config.isWaterBiomeId(view:getBiomeId(x, y))
                if not skip then
                    local cur = view:getElevation(x, y)
                    local nextH
                    if mode == "raise" then
                        nextH = cur + baseHeight * w
                    elseif mode == "lower" then
                        nextH = cur - baseHeight * w
                    else
                        nextH = cur + (baseHeight - cur) * w
                    end
                    nextH = quantize(nextH, step)
                    local changed = view:setElevation(x, y, nextH)
                    if setSlope ~= nil and view:setSlopeRadius(x, y, setSlope) then
                        changed = true
                    end
                    if changed then
                        modified = modified + 1
                    end
                end
            end
        end
    end

    if modified > 0 then
        view:recomputeRegion(x0 - 1, y0 - 1, x1 + 1, y1 + 1)
    end
    return { modified = modified, minX = x0, minY = y0, maxX = x1, maxY = y1 }
end

function TerrainBrush.paintSlopeRadius(view, cx, cy, radius, slopeRadiusByte, opts)
    local o = opts or {}
    local r = max(0, tonumber(radius) or 0)
    local shape = o.shape or "circle"
    local skipWater = o.skipWater ~= false
    local val = clampInt(floor((slopeRadiusByte or 0) + 0.5), 0, 255)

    local x0 = clampInt(floor(cx - r), 0, view.mapW - 1)
    local y0 = clampInt(floor(cy - r), 0, view.mapH - 1)
    local x1 = clampInt(ceil(cx + r), 0, view.mapW - 1)
    local y1 = clampInt(ceil(cy + r), 0, view.mapH - 1)

    local modified = 0
    for y = y0, y1 do
        for x = x0, x1 do
            if brushWeight(x - cx, y - cy, r, shape, 0.0) > 0.0 then
                local skip = skipWater and Config.isWaterBiomeId(view:getBiomeId(x, y))
                if not skip and view:setSlopeRadius(x, y, val) then
                    modified = modified + 1
                end
            end
        end
    end

    if modified > 0 then
        view:recomputeRegion(x0 - 1, y0 - 1, x1 + 1, y1 + 1)
    end
    return { modified = modified, minX = x0, minY = y0, maxX = x1, maxY = y1 }
end

function TerrainBrush.paintPlateau(view, cx, cy, radius, tierHeight, slopeRadiusByte, opts)
    local o = opts or {}
    return TerrainBrush.paintElevation(view, cx, cy, radius, tierHeight, {
        mode = "set",
        shape = o.shape or "circle",
        step = o.step,
        slopeRadius = slopeRadiusByte ~= nil and slopeRadiusByte or 0,
        skipWater = o.skipWater,
    })
end

function TerrainBrush.paintRampLine(view, x0, y0, x1, y1, halfWidth, hStart, hEnd, slopeRadiusByte)
    local hw = max(0.5, tonumber(halfWidth) or 1.5)
    local sRad = clampInt(floor((slopeRadiusByte ~= nil and slopeRadiusByte or 255) + 0.5), 0, 255)

    local dx = x1 - x0
    local dy = y1 - y0
    local lenSq = dx * dx + dy * dy
    local invLenSq = lenSq > 1e-6 and (1.0 / lenSq) or 0.0

    local minX = clampInt(floor(min(x0, x1) - hw), 0, view.mapW - 1)
    local maxX = clampInt(ceil(max(x0, x1) + hw), 0, view.mapW - 1)
    local minY = clampInt(floor(min(y0, y1) - hw), 0, view.mapH - 1)
    local maxY = clampInt(ceil(max(y0, y1) + hw), 0, view.mapH - 1)

    local modified = 0
    for y = minY, maxY do
        for x = minX, maxX do
            local t = 0.0
            if invLenSq > 0.0 then
                t = clamp(((x - x0) * dx + (y - y0) * dy) * invLenSq, 0.0, 1.0)
            end
            local px = x0 + dx * t
            local py = y0 + dy * t
            local dist = sqrt((x - px) * (x - px) + (y - py) * (y - py))
            if dist <= hw + 1e-6 and not Config.isWaterBiomeId(view:getBiomeId(x, y)) then
                local hTarget = hStart + (hEnd - hStart) * t
                local c1 = view:setElevation(x, y, hTarget)
                local c2 = view:setSlopeRadius(x, y, sRad)
                if c1 or c2 then
                    modified = modified + 1
                end
            end
        end
    end

    if modified > 0 then
        view:recomputeRegion(minX - 1, minY - 1, maxX + 1, maxY + 1)
    end
    return { modified = modified, minX = minX, minY = minY, maxX = maxX, maxY = maxY }
end

return TerrainBrush
