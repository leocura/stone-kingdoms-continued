if _G.testMode then
    require("spec.love-mocks")
end

require("global")
local LanguageController = require("objects.Controllers.LanguageController")
local Gamestate = require("libraries.gamestate")
local SaveManager = require("objects.Controllers.SaveManager")
local KeybindManager = require("objects.Controllers.KeybindManager")
local test = require("states.test")
local lurker = nil
local loader = require("libraries.lily")
local config = require("config_file")

--extend native error handler
require("objects.Controllers.ErrorHandler")
function love.load()
    local function getAvailableResolutions()
        local result = {}
        local modes = love.window.getFullscreenModes(config.video.display)
        for _, mode in ipairs(modes) do
            result[#result + 1] = mode
        end
        return result
    end

    local function isResolutonSupported(resolutions)
        local resolutionW, resolutionH = config.video.resolutionWidth, config.video.resolutionHeight
        for _, r in ipairs(resolutions) do
            if (r.width == resolutionW and r.height == resolutionH) then
                return true
            end
        end

        return false
    end

    local supportedResolutions = getAvailableResolutions()
    if next(supportedResolutions) == nil then
        local _, _, flags = love.window.getMode()
        local currentDisplay = flags.display
        config.video.display = currentDisplay
        config:save()
        supportedResolutions = getAvailableResolutions()
    end

    if config.video.fullscreen == true and not isResolutonSupported(supportedResolutions) then
        local maxResolution = supportedResolutions[1]
        if maxResolution then
            config.video.resolutionWidth, config.video.resolutionHeight = maxResolution.width, maxResolution.height
            config:save()
            love.event.quit("restart")
        end
    end

    local success = love.filesystem.createDirectory("saves")
    if not success then
        error("couldn't create save directory")
    end
    SaveManager:getSaveFiles()
    Gamestate.registerEvents()
    LanguageController:initialize()
    LanguageController:loadLanguage()
    _G.fx = require("sounds.fx")
    if _G.testMode then
        _G.objectAtlas = love.graphics.newImage("assets/tiles/stronghold_assets_packed_v12-hd.png")
        if love.filesystem.getInfo("assets/tiles/quaternius_atlas.png") then
            _G.quaterniusAtlas = love.graphics.newImage("assets/tiles/quaternius_atlas.png")
        end
        Gamestate.switch(test)
        return
    else
        local splashscreen = require("states.splash_screen")
        Gamestate.switch(splashscreen)
    end
    local quaterniusAtlasPath = "assets/tiles/quaternius_atlas.png"
    local hasQuaterniusAtlas = love.filesystem.getInfo(quaterniusAtlasPath) ~= nil
    local pendingAtlases = hasQuaterniusAtlas and 2 or 1
    local function onAtlasLoaded()
        pendingAtlases = pendingAtlases - 1
        if pendingAtlases <= 0 then
            loader.quit()
        end
    end
    loader.newImage("assets/tiles/stronghold_assets_packed_v12-hd.png"):onComplete(function(_, image)
        print("loading...")
        _G.objectAtlas = image
        print("loaded object atlas")
        onAtlasLoaded()
    end)
    if hasQuaterniusAtlas then
        loader.newImage(quaterniusAtlasPath):onComplete(function(_, image)
            _G.quaterniusAtlas = image
            if _G.state and _G.state.bindQuaterniusAtlas then
                _G.state:bindQuaterniusAtlas(image)
            end
            print("loaded quaternius atlas")
            onAtlasLoaded()
        end)
    end
    local cursorImg = love.image.newImageData("assets/ui/cursor.png")
    local cursor = love.mouse.newCursor(cursorImg, 2, 2)
    love.mouse.setCursor(cursor)
    _G.speechFx = require("sounds.speech")
    KeybindManager:loadKeybinds()
end

function love.resize(width, height)
    local uiBase = package.loaded["states.ui.base"]
    if uiBase and uiBase.onResize then
        uiBase.onResize(width, height)
    else
        if uiBase and uiBase.updateDimensions then
            uiBase.updateDimensions(width, height)
        end
        if width and height then
            _G.ScreenWidth = width
            _G.ScreenHeight = height
        end
    end
    if love.postshader and love.postshader.refreshScreenSize then
        love.postshader.refreshScreenSize()
    end
end

local isQuitting = false
function love.quit()
    if isQuitting then
        return false
    end
    isQuitting = true
    local windowSound = package.loaded["states.ui.settings.window_sound"]
    if windowSound and windowSound.flushSoundConfig then
        windowSound.flushSoundConfig(true)
    elseif _G.flushSoundConfig then
        _G.flushSoundConfig(true)
    end
    loader.quit()
    if _G.state and _G.state.destroy then
        _G.state:destroy()
    end
    return false
end

local cnt = 0
local previousFrame = 0
function love.run()
    if love.math then
        love.math.setRandomSeed(os.time())
    end
    if love.load then
        love.load()
    end

    -- We don't want the first frame's dt to include time taken by love.load.
    if love.timer then
        love.timer.step()
    end
    _G.dt = 0
    -- Main loop time.
    local nextTime = 0

    return function()
        -- Process events.
        if love.event then
            love.event.pump()
            for name, a, b, c, d, e, f in love.event.poll() do
                if name == "quit" then
                    if not love.quit or not love.quit() then
                        return a
                    end
                end
                love.handlers[name](a, b, c, d, e, f)
            end
        end

        -- Update dt, as we'll be passing it to update
        nextTime = nextTime + 1 / _G.MAX_FPS
        if love.timer then
            love.timer.step()
            _G.dt = _G.clampFrameDt(love.timer.getDelta()) * _G.speedModifier
        end
        if _G.paused then
            _G.dt = 0
        end
        cnt = cnt + 1
        if cnt == 10 then
            _G.previousFrameTime = tonumber(math.floor(previousFrame / 10))
            cnt = 0
            previousFrame = 0
        end
        -- Call update and draw
        local startTimeFPS = love.timer.getTime()
        prof.push("frame")
        prof.push("update")
        if love.update then
            love.update(_G.dt)
        end -- will pass 0 if love.timer is disabled
        prof.pop("update")
        prof.push("draw")
        if love.graphics and love.graphics.isActive() then
            local r, g, b, a = love.graphics.getBackgroundColor()
            love.graphics.clear(r, g, b, a, false, 1.0) -- lequal depth contract
            love.graphics.origin()
            if love.draw then
                love.draw()
            end
        end
        local frameElapsed = love.timer.getTime() - startTimeFPS
        if frameElapsed > 0 then
            previousFrame = previousFrame + 1 / frameElapsed
        end

        local curTime = love.timer.getTime()
        if nextTime <= curTime then
            nextTime = curTime
            _G.manualGc(0, 256, false)
        else
            _G.manualGc(nextTime - curTime, 256, false)
        end
        if love.graphics then
            love.graphics.present()
        end
        prof.pop("draw")
        if _G.debugMode then
            lurker = lurker or require("lurker")
            prof.push("lurker")
            lurker.update()
            prof.pop("lurker")
        end
        prof.pop("frame")
    end
end
