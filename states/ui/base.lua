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

updateDimensions()

return {
    w = w,
    h = h,
    updateDimensions = updateDimensions,
}
