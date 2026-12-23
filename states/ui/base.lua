local w = {
    percent = {}
}
local h = {
    percent = {}
}

local function updateDimensions(screenWidth, screenHeight)
    local sw, sh = screenWidth, screenHeight
    if not sw or not sh then
        sw, sh = love.graphics.getDimensions()
    end
    for i = 1, 100 do
        w.percent[i] = sw * (i / 100)
        h.percent[i] = sh * (i / 100)
    end
    return sw, sh
end

local relayoutCallbacks = {}

local function registerRelayout(fn)
    if type(fn) ~= "function" then
        return false
    end
    for _, existing in ipairs(relayoutCallbacks) do
        if existing == fn then
            return true
        end
    end
    relayoutCallbacks[#relayoutCallbacks + 1] = fn
    return true
end

local function onResize(screenWidth, screenHeight)
    local sw, sh = updateDimensions(screenWidth, screenHeight)
    _G.ScreenWidth = sw
    _G.ScreenHeight = sh
    for _, fn in ipairs(relayoutCallbacks) do
        pcall(fn, sw, sh)
    end
    return sw, sh
end

updateDimensions()

return {
    w = w,
    h = h,
    updateDimensions = updateDimensions,
    registerRelayout = registerRelayout,
    onResize = onResize,
}
