-- UI theme palette, HiDPI/viewport scaling, lazy font loader, and image cache.
-- Zero _G access and safe in headless test mode without GPU/window.

local Theme = {}
Theme.__index = Theme

Theme.BASE_WIDTH = 1280
Theme.BASE_HEIGHT = 720

Theme.COLORS = {
    backdrop      = { 0.04, 0.04, 0.05, 0.68 },
    panelBg       = { 0.14, 0.12, 0.10, 0.94 },
    panelBgAlt    = { 0.19, 0.16, 0.13, 0.95 },
    panelHeader   = { 0.22, 0.18, 0.13, 0.98 },
    parchment     = { 0.86, 0.80, 0.66, 0.96 },
    parchmentDark = { 0.72, 0.64, 0.49, 0.96 },
    borderOuter   = { 0.07, 0.06, 0.05, 1.00 },
    borderIron    = { 0.44, 0.40, 0.34, 1.00 },
    borderGold    = { 0.78, 0.64, 0.32, 1.00 },
    btnNormal     = { 0.25, 0.21, 0.17, 0.96 },
    btnHover      = { 0.34, 0.28, 0.21, 0.98 },
    btnPressed    = { 0.18, 0.15, 0.12, 0.98 },
    btnSelected   = { 0.46, 0.35, 0.17, 0.98 },
    btnDisabled   = { 0.16, 0.15, 0.14, 0.75 },
    text          = { 0.95, 0.91, 0.82, 1.00 },
    textMuted     = { 0.72, 0.68, 0.59, 0.95 },
    textDark      = { 0.18, 0.14, 0.09, 1.00 },
    textGold      = { 0.94, 0.79, 0.42, 1.00 },
    textDisabled  = { 0.50, 0.48, 0.44, 0.85 },
    accent        = { 0.76, 0.58, 0.24, 1.00 },
    good          = { 0.24, 0.78, 0.34, 0.95 },
    goodFill      = { 0.24, 0.78, 0.34, 0.28 },
    bad           = { 0.86, 0.24, 0.22, 0.95 },
    badFill       = { 0.86, 0.24, 0.22, 0.30 },
    warn          = { 0.94, 0.72, 0.22, 0.96 },
    tooltipBg     = { 0.10, 0.09, 0.08, 0.95 },
    inputBg       = { 0.09, 0.08, 0.07, 0.96 },
    scrollTrack   = { 0.10, 0.09, 0.08, 0.85 },
    scrollThumb   = { 0.48, 0.41, 0.30, 0.95 },
    rowHover      = { 0.30, 0.25, 0.19, 0.85 },
    rowSelected   = { 0.42, 0.32, 0.16, 0.92 },
    shadow        = { 0.00, 0.00, 0.00, 0.45 },
}

Theme.FONT_PATHS = {
    title   = "assets/fonts/IMMORTAL.ttf",
    heading = "assets/fonts/KellySlab-Regular.ttf",
    body    = "assets/fonts/Geologica-Regular.ttf",
    bold    = "assets/fonts/Geologica-Bold.ttf",
    mono    = "assets/fonts/Vera.ttf",
}

Theme.NINE_SLICES = {
    button          = { path = "assets/ui/button.9.png", l = 8, t = 8, r = 8, b = 8 },
    button_hover    = { path = "assets/ui/button_hover.9.png", l = 8, t = 8, r = 8, b = 8 },
    button_pressed  = { path = "assets/ui/button_pressed.9.png", l = 8, t = 8, r = 8, b = 8 },
    button_disabled = { path = "assets/ui/button_disabled.9.png", l = 8, t = 8, r = 8, b = 8 },
}

Theme.SPACING = {
    xs = 4,
    sm = 8,
    md = 12,
    lg = 18,
    xl = 24,
}

Theme.RADIUS = {
    sm = 3,
    md = 5,
    lg = 7,
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

---@param opts? table { headless, uiScale }
---@return table
function Theme.new(opts)
    local options = opts or {}
    return setmetatable({
        headless = options.headless == true,
        userScale = clamp(tonumber(options.uiScale) or 1.0, 0.75, 2.0),
        scale = 1.0,
        colors = Theme.COLORS,
        spacing = Theme.SPACING,
        radius = Theme.RADIUS,
        _fonts = {},
        _images = {},
        _nineQuads = {},
    }, Theme)
end

function Theme:setUserScale(userScale)
    self.userScale = clamp(tonumber(userScale) or 1.0, 0.75, 2.0)
    return self.userScale
end

function Theme:computeScale(screenW, screenH)
    local sw = math.max(320, screenW or Theme.BASE_WIDTH)
    local sh = math.max(240, screenH or Theme.BASE_HEIGHT)
    local auto = math.min(sw / Theme.BASE_WIDTH, sh / Theme.BASE_HEIGHT)
    auto = clamp(auto, 0.75, 1.5)
    self.scale = clamp(auto * self.userScale, 0.70, 2.0)
    return self.scale
end

function Theme:getFont(kind, size)
    local px = math.max(10, math.floor((size or 14) + 0.5))
    local key = (kind or "body") .. ":" .. tostring(px)
    local cached = self._fonts[key]
    if cached ~= nil then
        return cached or nil
    end
    if self.headless or not (love and love.graphics and love.graphics.newFont) then
        self._fonts[key] = false
        return nil
    end
    local path = Theme.FONT_PATHS[kind] or Theme.FONT_PATHS.body
    local font = nil
    if love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(path) then
        local ok, f = pcall(love.graphics.newFont, path, px)
        if ok and f then
            font = f
        end
    end
    if not font then
        local ok, f = pcall(love.graphics.newFont, px)
        if ok and f then
            font = f
        end
    end
    self._fonts[key] = font or false
    return font
end

function Theme:getImage(path)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    local cached = self._images[path]
    if cached ~= nil then
        return cached or nil
    end
    if self.headless or not (love and love.graphics and love.graphics.newImage) then
        self._images[path] = false
        return nil
    end
    if love.filesystem and love.filesystem.getInfo and not love.filesystem.getInfo(path) then
        self._images[path] = false
        return nil
    end
    local ok, img = pcall(love.graphics.newImage, path)
    if ok and img then
        self._images[path] = img
        return img
    end
    self._images[path] = false
    return nil
end

function Theme:getNineSlice(name)
    local spec = Theme.NINE_SLICES[name]
    if not spec then
        return nil, nil
    end
    local img = self:getImage(spec.path)
    if not img then
        return nil, spec
    end
    local quads = self._nineQuads[name]
    if quads == nil then
        if not (love and love.graphics and love.graphics.newQuad) then
            return nil, spec
        end
        local iw, ih = img:getDimensions()
        local l, t, r, b = spec.l, spec.t, spec.r, spec.b
        local mw = math.max(1, iw - l - r)
        local mh = math.max(1, ih - t - b)
        quads = {
            love.graphics.newQuad(0, 0, l, t, iw, ih),
            love.graphics.newQuad(l, 0, mw, t, iw, ih),
            love.graphics.newQuad(l + mw, 0, r, t, iw, ih),
            love.graphics.newQuad(0, t, l, mh, iw, ih),
            love.graphics.newQuad(l, t, mw, mh, iw, ih),
            love.graphics.newQuad(l + mw, t, r, mh, iw, ih),
            love.graphics.newQuad(0, t + mh, l, b, iw, ih),
            love.graphics.newQuad(l, t + mh, mw, b, iw, ih),
            love.graphics.newQuad(l + mw, t + mh, r, b, iw, ih),
        }
        self._nineQuads[name] = quads
    end
    return img, spec, quads
end

function Theme:clearCaches()
    for _, img in pairs(self._images) do
        if img and img.release then
            pcall(img.release, img)
        end
    end
    self._images = {}
    self._fonts = {}
    self._nineQuads = {}
end

return Theme
