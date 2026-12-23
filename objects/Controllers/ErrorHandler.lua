-- Derived from native LÖVE handler
-- https://love2d.org/wiki/love.errorhandler

local utf8 = require("utf8")

local ErrorHandler = {}
ErrorHandler.CRASH_LOG_DIR = "crashes"

local function error_printer(msg, layer)
    print((debug.traceback("Error: " .. tostring(msg), 1 + (layer or 1)):gsub("\n[^\n]+$", "")))
end

local function sanitizeUtf8(text)
    local str = tostring(text or "")
    local sanitized = {}
    for char in str:gmatch(utf8.charpattern) do
        table.insert(sanitized, char)
    end
    return table.concat(sanitized)
end

function ErrorHandler.formatCrashReport(msg, trace, opts)
    opts = opts or {}
    local timestamp = opts.timestamp or os.date("%Y-%m-%d %H:%M:%S")
    local osName = opts.osName or (love and love.system and love.system.getOS and love.system.getOS() or "Unknown")
    local loveVersion = opts.loveVersion
    if not loveVersion and love and love.getVersion then
        local major, minor, rev, codename = love.getVersion()
        loveVersion = string.format("%s.%s.%s (%s)", tostring(major), tostring(minor), tostring(rev), tostring(codename))
    end
    local gameVersion = opts.gameVersion or tostring(_G.version or "unknown")
    local cleanMsg = sanitizeUtf8(msg)
    local cleanTrace = sanitizeUtf8(trace or debug.traceback("", 2))

    local lines = {
        "=== Stone Kingdoms Continued Crash Report ===",
        "Timestamp: " .. tostring(timestamp),
        "Game Version: " .. gameVersion,
        "LÖVE Version: " .. tostring(loveVersion or "unknown"),
        "OS: " .. tostring(osName),
        "Sentry Enabled: " .. tostring(opts.sentryEnabled == true),
        "",
        "Error:",
        cleanMsg,
        "",
        "Traceback:",
        cleanTrace,
        ""
    }
    return table.concat(lines, "\n")
end

function ErrorHandler.writeCrashLog(msg, trace, opts)
    opts = opts or {}
    if not love or not love.filesystem then
        return nil, "love.filesystem unavailable"
    end
    local dir = opts.dir or ErrorHandler.CRASH_LOG_DIR
    local stamp = opts.fileTimestamp or os.date("%Y-%m-%d_%H-%M-%S")
    local filename = opts.filename or string.format("%s/crash_%s.log", dir, stamp)

    local okDir = love.filesystem.createDirectory(dir)
    if not okDir then
        return nil, "failed to create crash log directory: " .. tostring(dir)
    end

    local report = ErrorHandler.formatCrashReport(msg, trace, opts)
    local okWrite, writeErr = love.filesystem.write(filename, report)
    if not okWrite then
        return nil, "failed to write crash log: " .. tostring(writeErr)
    end
    return filename, nil
end

function love.errorhandler(msg)
    -- Log the error
    local config = require("config_file")
    msg = tostring(msg)
    local sentryEnabled = config.general and config.general.enableSentry == true
    local trace = debug.traceback("", 2)

    if _G.rvn and sentryEnabled and not _G.testMode then
        local id, err = _G.rvn:captureException({ {
            ["type"] = msg,
        } })
        if not id then
            print(err)
        end
    end

    -- Write a local crash log (especially important when Sentry is disabled)
    if not _G.testMode then
        local okLog, logPathOrErr, logErr = pcall(ErrorHandler.writeCrashLog, msg, trace, {
            sentryEnabled = sentryEnabled,
        })
        if okLog and logPathOrErr then
            print("Saved local crash log to: " .. tostring(logPathOrErr))
        else
            print("Failed to write local crash log: " .. tostring(logErr or logPathOrErr))
        end
    end

    error_printer(msg, 2)

    -- Try to backup latest autosave
    if (config.general and config.general.autosaveCrashBackup or false) then
        local ok, backupErr = pcall(function()
            local SaveManager = require("objects.Controllers.SaveManager")
            local copied, copyErr = SaveManager:copy('autosave', 'autosave error backup ' .. os.date("%Y-%m-%d %H-%M-%S"))
            if copied == false and copyErr then
                print("Autosave crash backup skipped: " .. tostring(copyErr))
            end
        end)
        if not ok then
            print("Failed to create autosave crash backup: " .. tostring(backupErr))
        end
    end

    -- Render blue screen of death
    if not love.window or not love.graphics or not love.event then
        return
    end

    if not love.graphics.isCreated() or not love.window.isOpen() then
        local success, status = pcall(love.window.setMode, 800, 600)
        if not success or not status then
            return
        end
    end

    -- Reset state.
    if love.mouse then
        love.mouse.setVisible(true)
        love.mouse.setGrabbed(false)
        love.mouse.setRelativeMode(false)
        if love.mouse.isCursorSupported() then
            love.mouse.setCursor()
        end
    end
    if love.joystick then
        -- Stop all joystick vibrations.
        for _, v in ipairs(love.joystick.getJoysticks()) do
            v:setVibration()
        end
    end
    if love.audio then love.audio.stop() end

    love.graphics.reset()
    love.graphics.setNewFont(14)

    love.graphics.setColor(1, 1, 1)

    love.graphics.origin()

    local sanitizedmsg = sanitizeUtf8(msg)

    local err = {}

    table.insert(err, "Error\n")
    table.insert(err, sanitizedmsg)

    if #sanitizedmsg ~= #msg then
        table.insert(err, "Invalid UTF-8 string in error message.")
    end

    table.insert(err, "\n")

    for l in trace:gmatch("(.-)\n") do
        if not l:match("boot.lua") then
            l = l:gsub("stack traceback:", "Traceback\n")
            table.insert(err, l)
        end
    end

    local p = table.concat(err, "\n")

    p = p:gsub("\t", "")
    p = p:gsub("%[string \"(.-)\"%]", "%1")

    local function draw()
        if not love.graphics.isActive() then return end
        local pos = 70
        love.graphics.clear(89 / 255, 157 / 255, 220 / 255)
        love.graphics.printf(p, pos, pos, love.graphics.getWidth() - pos)
        love.graphics.present()
    end

    local fullErrorText = p
    local function copyToClipboard()
        if not love.system then return end
        love.system.setClipboardText(fullErrorText)
        p = p .. "\nCopied to clipboard!"
    end

    if love.system then
        p = p .. "\n\nPress Ctrl+C or tap to copy this error"
    end

    return function()
        love.event.pump()

        for e, a in love.event.poll() do
            if e == "quit" then
                return 1
            elseif e == "keypressed" and a == "escape" then
                return 1
            elseif e == "keypressed" and a == "c" and love.keyboard.isDown("lctrl", "rctrl") then
                copyToClipboard()
            elseif e == "touchpressed" then
                local name = love.window.getTitle()
                if #name == 0 or name == "Untitled" then name = "Game" end
                local buttons = { "OK", "Cancel" }
                if love.system then
                    buttons[3] = "Copy to clipboard"
                end
                local pressed = love.window.showMessageBox("Quit " .. name .. "?", "", buttons)
                if pressed == 1 then
                    return 1
                elseif pressed == 3 then
                    copyToClipboard()
                end
            end
        end

        draw()

        if love.timer then
            love.timer.sleep(0.1)
        end
    end
end

return ErrorHandler
