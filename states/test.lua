local test = {}
local loveframes = require("libraries.loveframes")
local ActionBar = require("states.ui.ActionBar")
local states = require("states.ui.states")
local core = require("misc")
local objects

_G.dt = 0.016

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
    objects = love.filesystem.load("objects/objects.lua")(objectAtlas)
    package.loaded["objects.objects"] = objects
    require("terrain.terrain")
    _G.BrushController = require("objects.Controllers.BrushController")
    _G.DestructionController = require("objects.Controllers.DestructionController"):new()
    _G.SleepController = require("objects.Controllers.SleepController"):new()
    _G.RationController = require("objects.Controllers.RationController")
    _G.AleController = require("objects.Controllers.AleController")
    _G.LedgerController = require("objects.Controllers.LedgerController")
    _G.ReligionController = require("objects.Controllers.ReligionController")
    _G.HerdController = require("objects.Controllers.HerdController")
    _G.TaxController = require("objects.Controllers.TaxController")
    _G.TimeController = require("objects.Controllers.TimeController")
    _G.WaveController = require("objects.Controllers.WaveController")
    _G.MissionController = require("objects.Controllers.MissionController")
    _G.PopularityController = require("objects.Controllers.PopularityController")
    _G.ScribeController = require("objects.Controllers.ScribeController")
    _G.BuildController = love.filesystem.load("objects/Controllers/BuildController.lua")(
        package.loaded["objects.objects"].object, objectAtlas)
    _G.JobController = require("objects.Controllers.JobController")
    _G.BuildingManager = require("objects.Controllers.BuildingManager")
    _G.DebugView = require("objects.Controllers.DebugView")
    _G.Commander = require("objects.Controllers.Commander")
    _G.finder = require("objects.Controllers.PathController")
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
    require('spec.objects_spec')
    love.event.quit("quit", 0)
end

return test
