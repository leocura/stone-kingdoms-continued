if jit.arch == "arm64" then
    print("Detected ARM processor, turning off JIT")
    jit.off()
end

local function tobool(v)
    return v and ((type(v) == "number") and (v == 1) or ((type(v) == "string") and (v == "true")))
end

function love.conf(t)
    _G.testMode = false
    _G.args = {}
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
    local language = config.general.language

    if not language then
        language = "ENG"
    end

    local rawArgs = type(_G.arg) == "table" and _G.arg or {}
    local testArgIndex = nil
    for ind, val in ipairs(rawArgs) do
        if val == "--test" then
            _G.testMode = true
            testArgIndex = ind
        elseif val == "--debug" then
            _G.debugMode = true
        elseif val == "new" then
            love.filesystem.remove("status.bin")
        elseif val == "--resolution" then
            local parsedW = tonumber(rawArgs[ind + 1])
            local parsedH = tonumber(rawArgs[ind + 2])
            if parsedW and parsedW > 0 and parsedH and parsedH > 0 then
                resolutionWidth = parsedW
                resolutionHeight = parsedH
            end
        elseif val == "--fullscreen" then
            if rawArgs[ind + 1] ~= nil then
                fullscreen = tobool(rawArgs[ind + 1])
                borderless = fullscreen
            end
        elseif val == "--resize" then
            if rawArgs[ind + 1] ~= nil then
                resizable = tobool(rawArgs[ind + 1])
            end
        elseif val == "--pol" or val == "--POL" then
            language = "POL"
        elseif val == "--por" or val == "--POR" then
            language = "POR"
        end
    end
    if testArgIndex and type(_G.arg) == "table" then
        table.remove(_G.arg, testArgIndex)
    end

    _G.currentLang = language

    -- Apply config
    t.identity = "StoneKingdoms"             -- The name of the save directory (string)
    t.version = "11.4"                       -- The LÖVE version this game was made for (string)
    t.console = config.general.attachConsole -- Attach a console (boolean, Windows only)
    t.accelerometerjoystick = false          -- Expose mobile accelerometer as a Joystick (boolean)
    t.externalstorage = false                -- Use external storage on Android (boolean)
    t.gammacorrect = false                   -- Enable gamma-correct rendering, when supported by the system (boolean)
    t.window.title = "Stone Kingdoms"        -- The window title (string)
    t.window.icon = nil                      -- Filepath to an image to use as the window's icon (string)
    t.window.width = resolutionWidth         -- The window width (number)
    t.window.height = resolutionHeight       -- The window height (number)
    t.window.borderless = borderless         -- Remove all border visuals from the window (boolean)
    t.window.resizable = resizable           -- Let the window be user-resizable (boolean)
    t.window.depth = 24
    t.window.minwidth = 1                    -- Minimum window width if the window is resizable (number)
    t.window.minheight = 1                   -- Minimum window height if the window is resizable (number)
    t.window.fullscreen = fullscreen         -- config.video.fullscreen -- Enable fullscreen (boolean)
    t.window.fullscreentype = fullscreenType -- "desktop" or "exclusive" fullscreen mode (string)
    t.window.vsync = config.video.vsync      -- Enable vertical sync (boolean)
    t.window.msaa = 1                        -- The number of samples to use with multi-sampled antialiasing (number)
    t.window.display = config.video.display  -- Index of the monitor to show the window in (number)
    t.window.highdpi = false                 -- Enable high-dpi mode for the window on a Retina display (boolean)
    t.window.x = nil                         -- Window x-coordinate in display (number)
    t.window.y = nil                         -- Window y-coordinate in display (number)

    t.modules.audio = not _G.testMode        -- Enable the audio module (boolean)
    t.modules.event = true                   -- Enable the event module (boolean)
    t.modules.graphics = not _G.testMode     -- Enable the graphics module (boolean)
    t.modules.image = true                   -- Enable the image module (boolean)
    t.modules.joystick = false               -- Enable the joystick module (boolean)
    t.modules.keyboard = true                -- Enable the keyboard module (boolean)
    t.modules.math = true                    -- Enable the math module (boolean)
    t.modules.mouse = true                   -- Enable the mouse module (boolean)
    t.modules.physics = false                -- Enable the physics module (boolean)
    t.modules.sound = true                   -- Enable the sound module (boolean)
    t.modules.system = true                  -- Enable the system module (boolean)
    t.modules.timer = true                   -- Enable timer module (disabling yields 0 dt)
    t.modules.touch = true                   -- Enable the touch module (boolean)
    t.modules.video = false                  -- Enable the video module (boolean)
    t.modules.window = not _G.testMode       -- Enable the window module (boolean)
    t.modules.thread = true                  -- Enable the thread module (boolean)
end
