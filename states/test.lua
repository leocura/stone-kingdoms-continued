local test = {}
local loveframes = require("libraries.loveframes")
local ActionBar = require("states.ui.ActionBar")
local states = require("states.ui.states")
local core = require("misc")
local GameContext = require("objects.GameContext")
local loader = require("libraries.lily")
local objects

_G.dt = 0.016

function test.cleanupBeforeExit()
    if loader and loader.quit then
        pcall(loader.quit)
    end
    if _G.state and _G.state.destroy then
        pcall(function()
            _G.state:destroy()
        end)
    end
end

function test.waitForPathfindingThreads(thread1, thread2, timeoutSeconds)
    local timeout = timeoutSeconds or 5.0
    local pollInterval = 0.005
    local readyChannel1 = love.thread.getChannel("pathfindingReady1")
    local readyChannel2 = love.thread.getChannel("pathfindingReady2")
    local ready1 = false
    local ready2 = false
    local startTime = love.timer.getTime()

    while not (ready1 and ready2) do
        local err1 = thread1 and thread1:getError()
        assert(not err1, err1)
        local err2 = thread2 and thread2:getError()
        assert(not err2, err2)

        if not ready1 and readyChannel1:pop() then
            ready1 = true
        end
        if not ready2 and readyChannel2:pop() then
            ready2 = true
        end
        if ready1 and ready2 then
            break
        end

        if (love.timer.getTime() - startTime) >= timeout then
            error(string.format(
                "Timed out after %.2fs waiting for pathfinding threads (ready1=%s, ready2=%s)",
                timeout, tostring(ready1), tostring(ready2)
            ))
        end
        love.timer.sleep(pollInterval)
    end
end

function test:enter()
    _G.updateKeepUpgradeButton = function()
    end
    _G.chunksWide, _G.chunksHigh = 2, 2
    local State = require("objects.State")
    _G.state = State:new()
    objects = require("objects.objects")
    require("terrain.terrain")
    local ctx = GameContext:new({
        state = _G.state,
        objects = objects,
        mirrorGlobals = true,
    })
    ctx:bootstrapControllers({
        mode = "test",
        objects = objects,
        objectAtlas = _G.objectAtlas,
    })
    test.ctx = ctx
    _G.state.newGame = true
    _G.state.viewYview = -50
    _G.state:allocateMeshes()
    for i = 0, _G.chunksWide - 1 do
        for o = 0, _G.chunksHigh - 1 do
            _G.state.Terrain:genTerrain(i, o)
        end
    end
    _G.channel.mapUpdate:push("final")
    _G.channel2.mapUpdate:push("final")
    core.update()
    objects.update(_G.dt)
    _G.BuildController:update()
    loveframes.update()
    _G.finder:update()
    test.waitForPathfindingThreads(_G.state.thread, _G.state.thread2, 5.0)
    loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
    ActionBar:updateGoldCount()
    ActionBar:updatePopularityCount()
    _G.loaded = true
    _G.playSfx = function()
    end
    _G.playInterfaceSfx = function()
    end
    _G.playSpeech = function()
    end
    if _G.arg and _G.arg[1] == "." then
        table.remove(_G.arg, 1)
    end

    -- Ensure background threads and FFI state are torn down cleanly even when
    -- busted exits early via os.exit() on test failures (TST-02).
    local okBusted, busted = pcall(require, "busted")
    if okBusted and busted and busted.subscribe then
        busted.subscribe({ "exit" }, function()
            test.cleanupBeforeExit()
        end)
    end

    require('spec.objects_spec')
    test.cleanupBeforeExit()
    love.event.quit("quit", 0)
end

return test
