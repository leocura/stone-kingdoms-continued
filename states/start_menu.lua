local startMenu = {}
require("states.ui.init")
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local keybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")
local renderLoadingScreen = require("states.ui.loading_screen")
local playlist = require("sounds.music_playlist")
local console = require "libraries.console"
console.addCommand("debug", function()
    if not _G.debugMode then
        print("Debug mode is disabled. Launch with --debug to attach the debugger.")
        return
    end
    local haslldebugger, lldebugger = pcall(require, "lldebugger")
    if haslldebugger then
        lldebugger.start()
        print("Debugger attached!")
    else
        print("Couldn't enable debug.")
        print("You need to start the game using VSCode Run and Debug in order to use the debugger!")
    end
end, "Attach VSCode debugger")

local startMenuFadeIn = 1.5
local startMenuDisplay = 4

local startMenuTimer = 0
local startMenuAplha = 0


function startMenu:enter()
    loveframes.SetState(states.STATE_MAIN_MENU)
    playlist("menu")
end

function startMenu:textinput(text)
    if _G.debugMode and console.isEnabled() then
        console.textinput(text)
    end
end

local framesFromStart = 0
function startMenu:update(dt)
    playlist("menu", dt)
    if _G.objectAtlas then
        startMenuTimer = startMenuTimer + dt
    end
    if 0 < startMenuTimer and startMenuTimer < startMenuFadeIn then
        startMenuAplha = startMenuTimer / startMenuFadeIn
    end
    if startMenuFadeIn < startMenuTimer and startMenuTimer < startMenuDisplay then
        startMenuAplha = 1
    end

    if framesFromStart < 30 then
        framesFromStart = framesFromStart + 1
        if framesFromStart == 30 then
            _G.playSpeech("General_Startgame")
        end
    end
    loveframes.update()
end

function startMenu:draw()
    renderLoadingScreen("", startMenuAplha)
    love.graphics.setColor(1, 1, 1, 1)
    if _G.objectAtlas then
        loveframes.draw()
    else
        local screenWidth = love.graphics.getWidth()
        local screenHeight = love.graphics.getHeight()

        local textWidth = love.graphics.getFont():getWidth("Loading textures...")
        local textHeight = love.graphics.getFont():getHeight()

        local x = (screenWidth - textWidth) / 2
        local y = (screenHeight - textHeight) / 2

        love.graphics.print("Loading textures...", x, y)
    end
    love.graphics.print(_G.version, _G.ScreenWidth - love.graphics.getFont():getWidth(_G.version .. "----"),
        _G.ScreenHeight - love.graphics.getFont():getHeight() * 2)
    if _G.debugMode then
        console.draw()
    end
end

function startMenu:keypressed(key, scancode, isRepeat)
    if _G.debugMode and love.keyboard.isScancodeDown("`") and love.keyboard.isScancodeDown("lshift") then
        console:toggleEnable()
        return
    end
    if _G.debugMode and console.isEnabled() then
        console.keypressed(key, scancode, isRepeat)
        return
    end
    if isRepeat then
        return
    end
    local event = keybindManager:getEventForKeypress(key)
    if event == EVENT.Escape or key == "escape" then
        local uiState = loveframes.GetState()
        if uiState == states.STATE_SETTINGS then
            local config = require("config_file")
            config:save()
            loveframes.SetState(states.STATE_MAIN_MENU)
        elseif (uiState == states.STATE_MAIN_MENU_LOAD_SAVE or
                uiState == states.STATE_FREE_BUILD_WINDOW or
                uiState == states.STATE_ECONOMIC_MISSION_PICKER) then
            loveframes.SetState(states.STATE_MAIN_MENU)
        end
    end
end

function startMenu:mousepressed(x, y, button)
    loveframes.mousepressed(x, y, button)
end

function startMenu:mousereleased(x, y, button)
    loveframes.mousereleased(x, y, button)
end

return startMenu
