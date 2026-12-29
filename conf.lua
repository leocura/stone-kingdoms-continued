-- Stone Kingdoms LÖVE configuration (pure, zero legacy _G globals).

local function hasFlag(flag)
    local rawArgs = type(_G.arg) == "table" and _G.arg or {}
    for i = 1, #rawArgs do
        if rawArgs[i] == flag then
            return true
        end
    end
    return false
end

local function tobool(v)
    return v == true or v == 1 or v == "true" or v == "1"
end

function love.conf(t)
    if jit and jit.arch == "arm64" then
        jit.off()
    end

    local testMode = hasFlag("--test")
    local config = require("config_file")
    local resolutionWidth = config.video.resolutionWidth
    local resolutionHeight = config.video.resolutionHeight
    local fullscreen = config.video.fullscreen
    local resizable = config.video.resizable
    if resizable == nil then
        resizable = true
    end
    local borderless = config.video.borderless
    local fullscreenType = config.video.fullscreenType
    if fullscreenType ~= "desktop" and fullscreenType ~= "exclusive" then
        fullscreenType = "desktop"
    end

    local rawArgs = type(_G.arg) == "table" and _G.arg or {}
    for i = 1, #rawArgs do
        local val = rawArgs[i]
        if val == "--resolution" then
            local parsedW = tonumber(rawArgs[i + 1])
            local parsedH = tonumber(rawArgs[i + 2])
            if parsedW and parsedW > 0 and parsedH and parsedH > 0 then
                resolutionWidth = parsedW
                resolutionHeight = parsedH
            end
        elseif val == "--fullscreen" and rawArgs[i + 1] ~= nil then
            fullscreen = tobool(rawArgs[i + 1])
            borderless = fullscreen
        elseif val == "--resize" and rawArgs[i + 1] ~= nil then
            resizable = tobool(rawArgs[i + 1])
        end
    end

    t.identity = "StoneKingdoms"
    t.version = "11.4"
    t.console = config.general.attachConsole
    t.accelerometerjoystick = false
    t.externalstorage = false
    t.gammacorrect = false
    t.window.title = "Stone Kingdoms"
    t.window.icon = nil
    t.window.width = resolutionWidth
    t.window.height = resolutionHeight
    t.window.borderless = borderless
    t.window.resizable = resizable
    t.window.depth = 24
    t.window.minwidth = 640
    t.window.minheight = 360
    t.window.fullscreen = fullscreen
    t.window.fullscreentype = fullscreenType
    t.window.vsync = config.video.vsync
    t.window.msaa = 1
    t.window.display = config.video.display
    t.window.highdpi = false

    t.modules.audio = not testMode
    t.modules.event = true
    t.modules.graphics = not testMode
    t.modules.image = true
    t.modules.joystick = false
    t.modules.keyboard = true
    t.modules.math = true
    t.modules.mouse = true
    t.modules.physics = false
    t.modules.sound = true
    t.modules.system = true
    t.modules.timer = true
    t.modules.touch = true
    t.modules.video = false
    t.modules.window = not testMode
    t.modules.thread = true
end
