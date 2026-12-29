-- Pure rectangle math and viewport-anchored layout helpers for the custom UI layer.
-- Zero _G access and zero Love dependencies.

local Layout = {}

local floor, max, min = math.floor, math.max, math.min

function Layout.rect(x, y, w, h)
    return { x = x, y = y, w = w, h = h }
end

function Layout.contains(r, px, py)
    if not r or not px or not py then
        return false
    end
    return px >= r.x and py >= r.y and px <= r.x + r.w and py <= r.y + r.h
end

function Layout.inset(r, left, top, right, bottom)
    local l = left or 0
    local t = top or l
    local ri = right or l
    local b = bottom or t
    return {
        x = r.x + l,
        y = r.y + t,
        w = max(0, r.w - l - ri),
        h = max(0, r.h - t - b),
    }
end

function Layout.center(viewportW, viewportH, w, h)
    local cw = min(w, viewportW)
    local ch = min(h, viewportH)
    return {
        x = floor((viewportW - cw) * 0.5),
        y = floor((viewportH - ch) * 0.5),
        w = cw,
        h = ch,
    }
end

---Anchors a box relative to a parent rect using hAlign ("left"|"center"|"right") and vAlign ("top"|"center"|"bottom").
function Layout.anchor(parent, w, h, hAlign, vAlign, ox, oy)
    local offX = ox or 0
    local offY = oy or 0
    local x
    if hAlign == "right" then
        x = parent.x + parent.w - w + offX
    elseif hAlign == "center" then
        x = parent.x + floor((parent.w - w) * 0.5) + offX
    else
        x = parent.x + offX
    end
    local y
    if vAlign == "bottom" then
        y = parent.y + parent.h - h + offY
    elseif vAlign == "center" then
        y = parent.y + floor((parent.h - h) * 0.5) + offY
    else
        y = parent.y + offY
    end
    return { x = x, y = y, w = w, h = h }
end

function Layout.clampToViewport(r, viewportW, viewportH, margin)
    local m = margin or 4
    local w = min(r.w, max(0, viewportW - m * 2))
    local h = min(r.h, max(0, viewportH - m * 2))
    local x = max(m, min(viewportW - w - m, r.x))
    local y = max(m, min(viewportH - h - m, r.y))
    return { x = floor(x), y = floor(y), w = w, h = h }
end

---Returns an array of vertically stacked sub-rects inside parent.
function Layout.vstack(parent, count, itemH, gap)
    local g = gap or 0
    local out = {}
    local y = parent.y
    for i = 1, count do
        out[i] = { x = parent.x, y = y, w = parent.w, h = itemH }
        y = y + itemH + g
    end
    return out
end

---Returns an array of horizontally stacked sub-rects inside parent.
function Layout.hstack(parent, count, itemW, gap)
    local g = gap or 0
    local out = {}
    local x = parent.x
    for i = 1, count do
        out[i] = { x = x, y = parent.y, w = itemW, h = parent.h }
        x = x + itemW + g
    end
    return out
end

---Splits a rect evenly into `cols` equal columns.
function Layout.columns(parent, cols, gap)
    local g = gap or 0
    local cw = floor((parent.w - g * (cols - 1)) / max(1, cols))
    local out = {}
    local x = parent.x
    for i = 1, cols do
        out[i] = { x = x, y = parent.y, w = cw, h = parent.h }
        x = x + cw + g
    end
    return out
end

---Returns a row-major grid of cell rects.
function Layout.grid(parent, cols, cellW, cellH, gapX, gapY, count)
    local gx = gapX or 0
    local gy = gapY or gx
    local out = {}
    local n = count or cols
    for i = 1, n do
        local idx = i - 1
        local col = idx % cols
        local row = floor(idx / cols)
        out[i] = {
            x = parent.x + col * (cellW + gx),
            y = parent.y + row * (cellH + gy),
            w = cellW,
            h = cellH,
        }
    end
    return out
end

return Layout
