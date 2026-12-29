-- Stone Kingdoms entrypoint: dispatches headless Busted suite (--test) or pure ECS App.

local function hasTestFlag()
    local rawArgs = type(_G.arg) == "table" and _G.arg or {}
    for i = 1, #rawArgs do
        if rawArgs[i] == "--test" then
            return true
        end
    end
    return false
end

local isTestMode = hasTestFlag()
local app = nil
local isQuitting = false

local function clampFrameDt(rawDt)
    if type(rawDt) ~= "number" or rawDt ~= rawDt or rawDt < 0 then
        return 0
    end
    if rawDt > 0.1 then
        return 0.1
    end
    return rawDt
end

function love.load()
    if isTestMode then
        require("spec.love-mocks")
        local runner = require("spec.runner")
        local ok = runner.run()
        love.event.quit(ok and 0 or 1)
        return
    end

    local App = require("src.app")
    app = App.new()
    app:load()
end

function love.update(dt)
    if app then
        app:update(clampFrameDt(dt))
    end
end

function love.draw()
    if app then
        app:draw()
    end
end

function love.keypressed(key, scancode, isRepeat)
    if app then
        app:keypressed(key, scancode, isRepeat)
    end
end

function love.mousepressed(x, y, button, istouch, presses)
    if app then
        app:mousepressed(x, y, button, istouch, presses)
    end
end

function love.mousereleased(x, y, button, istouch, presses)
    if app then
        app:mousereleased(x, y, button, istouch, presses)
    end
end

function love.mousemoved(x, y, dx, dy, istouch)
    if app then
        app:mousemoved(x, y, dx, dy, istouch)
    end
end

function love.textinput(text)
    if app then
        app:textinput(text)
    end
end

function love.wheelmoved(x, y)
    if app then
        app:wheelmoved(x, y)
    end
end

function love.resize(width, height)
    if app then
        app:resize(width, height)
    end
end

function love.quit()
    if isQuitting then
        return false
    end
    isQuitting = true
    if app then
        app:quit()
    end
    return false
end

function love.run()
    if love.math then
        love.math.setRandomSeed(os.time())
    end
    if love.load then
        love.load()
    end
    if love.timer then
        love.timer.step()
    end

    local AppMaxFps = 120
    local nextTime = 0

    return function()
        if love.event then
            love.event.pump()
            for name, a, b, c, d, e, f in love.event.poll() do
                if name == "quit" then
                    if not love.quit or not love.quit() then
                        return a or 0
                    end
                end
                if love.handlers and love.handlers[name] then
                    love.handlers[name](a, b, c, d, e, f)
                end
            end
        end

        local dt = 0
        if love.timer then
            love.timer.step()
            dt = clampFrameDt(love.timer.getDelta())
        end

        if love.update then
            love.update(dt)
        end

        if love.graphics and love.graphics.isActive() then
            local r, g, b, a = love.graphics.getBackgroundColor()
            love.graphics.clear(r, g, b, a, false, 1.0) -- lequal depth contract
            love.graphics.origin()
            if love.draw then
                love.draw()
            end
            love.graphics.present()
        end

        nextTime = nextTime + 1 / AppMaxFps
        local curTime = love.timer and love.timer.getTime() or 0
        if nextTime <= curTime then
            nextTime = curTime
        elseif love.timer and love.timer.sleep then
            love.timer.sleep(math.min(nextTime - curTime, 0.008))
        end
    end
end
