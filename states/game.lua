local game = {}
local loveframes = require("libraries.loveframes")
local ActionBar = require("states.ui.ActionBar")
local states = require("states.ui.states")
local core = require("misc")
local thread, thread2, objects
---@type Terrain
local Terrain
require("shaders.postshader")
local renderLoadingScreen = require("states.ui.loading_screen")
local renderLoadingBar = require("states.ui.loading_bar")
local loadState, progress = 1, 15
local SaveManager = require("objects.Controllers.SaveManager")
local keybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")
local savegame
local playlist = require("sounds.music_playlist")
local RationController
local groupTypeMarket = require("states.ui.market.market_trade_main")
local ArmouryUI = require("states.ui.armoury.armoury_ui")
local _, MarketUI = unpack(require("states.ui.market.market_trade"))
local BarracksUI = require("states.ui.barracks.units_recruitment")
local GuildsUI = require("states.ui.guilds.guild_ui")
local WorkshopsUI = require("states.ui.workshops.workshops_ui")
local UnitsUI = require("states.ui.units.units_control")
local UnitDetails = require("states.ui.unit_details.unit_details")
local console = require "libraries.console"

local function updateProgress(prgs, lState)
    progress = prgs or progress
    loadState = lState or loadState
    game:draw()
    love.graphics.present()
end

local function delayedInit()
    updateProgress(20)
    objects = love.filesystem.load("objects/objects.lua")(objectAtlas)
    package.loaded["objects.objects"] = objects
    updateProgress(30)
    _G.BrushController = require("objects.Controllers.BrushController")
    _G.DestructionController = require("objects.Controllers.DestructionController"):new()
    _G.SleepController = require("objects.Controllers.SleepController"):new()
    RationController = require("objects.Controllers.RationController")
    _G.AleController = require("objects.Controllers.AleController")
    _G.LedgerController = require("objects.Controllers.LedgerController")
    _G.LedgerOverlay = require("states.ui.ledger.ledger_overlay")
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
    _G.Commander = require("objects.Controllers.Commander")
    _G.ArrowController = require("objects.Controllers.ArrowController")
    _G.DefenseController = require("objects.Controllers.DefenseController")
    _G.DefenseController:registerFireHook()
    _G.BannerController = require("objects.Controllers.BannerController")
    _G.DiplomacyController = require("objects.Controllers.DiplomacyController")
    _G.DiplomacyController:subscribe()
    _G.AmbienceController = require("objects.Controllers.AmbienceController")
    _G.AmbienceController:subscribe()
    _G.DebugView = require("objects.Controllers.DebugView")
    updateProgress(35)
    ----Pathfinding setup
    updateProgress(40)
    _G.finder = require("objects.Controllers.PathController")
    _G.state.newGame = savegame == "map_Fernhaven" or savegame == "map_Grasslands"
    if _G.state.newGame then
        if savegame == "map_Grasslands" then
            _G.state.viewYview = -50
            _G.state:allocateMeshes()
            for i = 0, _G.chunksWide - 1 do
                for o = 0, _G.chunksHigh - 1 do -- usually both are 32 (jumper is set like that with magic numbers)
                    _G.state.Terrain:genTerrain(i, o)
                end
            end
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
        else
            SaveManager:load(savegame)
        end
        updateProgress(70)
    else
        updateProgress(70, 3)
        SaveManager:load(savegame)
    end
    core.update()
    updateProgress(80, 4)
    objects.update(_G.dt)
    updateProgress(90, 5)
    _G.state.Terrain:update()
    updateProgress(95)
    _G.BuildController:update()
    loveframes.update()
    _G.finder:update()
    updateProgress(97)
    _G.state.map:forceRefresh()
    _G.state.Terrain:update()
    updateProgress(100)
    love.timer.sleep(0.4)
    if _G.state.missionNr then
        _G.MissionController:setMissionState(_G.state.missionNr)
    end
    loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
    ActionBar:updateGoldCount()
    ActionBar:updatePopularityCount()
    _G.state:shadeBuildings()
    if _G.AmbienceController and _G.AmbienceController.setBiome then
        local AgronomySystem = require("objects.Economy.AgronomySystem")
        _G.AmbienceController:setBiome(AgronomySystem.getActiveBiome())
        if _G.AmbienceController.syncFromWorld then
            _G.AmbienceController:syncFromWorld(true)
        end
    end
    if _G.AmbienceController and _G.AmbienceController.spawnAmbientBirds then
        local birdX, birdY = _G.state.viewXview or 0, _G.state.viewYview or 0
        if _G.spawnPointX and _G.spawnPointY and _G.IsoToScreenX and _G.IsoToScreenY then
            birdX = _G.IsoToScreenX(_G.spawnPointX, _G.spawnPointY)
            birdY = _G.IsoToScreenY(_G.spawnPointX, _G.spawnPointY)
        end
        _G.AmbienceController:spawnAmbientBirds(birdX, birdY)
    end
    _G.loaded = true
    _G.speedModifier = 1
    if _G.state.newGame then
        _G.playSpeech("place_a_keep")
        _G.BuildController.start = true
        ActionBar:showGroup("start")
        local buttons = require("states.ui.construction.level_1_new_game")
        buttons.castleButton:enable()
        buttons.stockpileButton:disable()
        buttons.granaryButton:disable()
    else
        ActionBar:showGroup("main")
    end
    _G.paused = false
    loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
end

function game:init()
end

local scrolledAmountWithinShortPeriod = 0
local scrollCountDown = 0.05
function game:update(dt)
    if (not _G.state or not _G.state.initialized) then
        delayedInit()
        _G.state.initialized = true
    else
        prof.push("core")
        ActionBar:animate()
        core.update()
        if scrollCountDown > 0 then
            scrollCountDown = scrollCountDown - love.timer.getDelta()
        elseif scrollCountDown < 0 then
            scrollCountDown = 0
            core.scale(scrolledAmountWithinShortPeriod)
        end
        prof.pop("core")
        if not _G.paused then
            local HighlightView = require("objects.Controllers.HighlightView")
            prof.push("objects")
            objects.update(dt)
            prof.pop("objects")
            _G.state.Terrain:update()
            if _G.USE_NEW_TERRAIN_RENDERER and _G.TerrainRenderer and _G.TerrainRenderer.update then
                _G.TerrainRenderer:update(dt)
            end
            if _G.USE_DUAL_GRID_TERRAIN and _G.DualGridRenderer and _G.DualGridRenderer.update then
                _G.DualGridRenderer:update(dt)
            end
            prof.push("bcontr")
            HighlightView:update()
            _G.BuildController:update()
            _G.DebugView:update()
            _G.BrushController:update()
            if not _G.BuildController.start then
                _G.TimeController:update()
                RationController:update()
                _G.AleController:update()
                _G.ReligionController:update()
                _G.HerdController:update()
                local Stable = require("objects.Structures.Stable")
                Stable.updateAll(dt)
                _G.TaxController:update()
                _G.PopularityController:update()
                _G.ScribeController:update()
                if _G.ArrowController and _G.ArrowController.update then
                    _G.ArrowController:update(dt)
                end
                _G.DestructionController:update()
                _G.DestructionController:updateVfx(dt)
                if _G.DefenseController and _G.DefenseController.update then
                    _G.DefenseController:update(dt)
                end
                if _G.BannerController and _G.BannerController.update then
                    _G.BannerController:update(dt)
                end
                if _G.DiplomacyController and _G.DiplomacyController.update then
                    _G.DiplomacyController:update(dt)
                end
                if _G.AmbienceController and _G.AmbienceController.update then
                    _G.AmbienceController:update(dt)
                end
                _G.SleepController:update()
                _G.WaveController:update(dt)
                _G.MissionStart = true
                if (loveframes.GetState() == states.STATE_ARMOURY) then
                    ArmouryUI.DisplayCurrentStock()
                end
                if (loveframes.GetState() == states.STATE_MARKET) then
                    MarketUI(groupTypeMarket.name)
                end
                if (loveframes.GetState() == states.STATE_BARRACKS) then
                    BarracksUI.DisplayCurrentStock()
                end
                if (loveframes.GetState() == states.STATE_GUILDS) then
                    GuildsUI.DisplayButtons()
                end
                if (loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION) then
                    WorkshopsUI.CheckTooltip()
                end
            end
            prof.pop("bcontr")
        end
        prof.push("ui")
        loveframes.update()
        prof.pop("ui")
        prof.push("pathfind")
        _G.finder:update()
        prof.pop("pathfind")
        local error = _G.state.thread:getError()
        assert(not error, error)
        error = _G.state.thread2:getError()
        assert(not error, error)
        -- Stop playing main menu music at game start
        if _G.BuildController.start then
            if _G.CURRENT_MUSIC and _G.CURRENT_MUSIC:isPlaying() then
                love.audio.stop(_G.CURRENT_MUSIC)
                _G.CURRENT_MUSIC = nil
                _G.CURRENT_PLAYLIST_INDEX = 0
            end
        else
            playlist()
        end
    end
end

function game:enter(_, savegameName, w, h)
    love.graphics.setBackgroundColor(26 / 255, 26 / 255, 26 / 255, 1)
    savegame = savegameName
    collectgarbage()
    collectgarbage()
    _G.chunksWide, _G.chunksHigh = w, h
    if _G.loaded then
        _G.paused = false
        loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
    end
end

function game:draw()
    if not _G.testMode then
        if _G.loaded then
            local HighlightView = require("objects.Controllers.HighlightView")
            local debugActive = _G.TerrainRenderer and _G.TerrainRenderer.getDebugMode
                and (_G.TerrainRenderer:getDebugMode() > 0)
            local usePostGrade = _G.USE_NEW_TERRAIN_RENDERER and (not debugActive)
                and love.postshader and love.postshader.applyPostGrade
            if _G.state.scaleX >= 2.1 or _G.paused or usePostGrade then
                love.postshader.setBuffer("render")
            end
            love.graphics.push()
            love.graphics.translate(math.floor(love.graphics.getWidth() * 0.5), math.floor(love.graphics.getHeight() * 0.5))
            if _G.USE_DUAL_GRID_TERRAIN and _G.state and _G.state.map and _G.state.map.terrainGrid then
                _G.DualGridRenderer = _G.DualGridRenderer or require("terrain.DualGridRenderer")
                _G.DualGridRenderer:draw(_G.state.map.terrainGrid)
            elseif _G.USE_NEW_TERRAIN_RENDERER and _G.TerrainRenderer and _G.TerrainRenderer.draw then
                _G.TerrainRenderer:draw()
            end
            if _G.DefenseController then
                if _G.DefenseController.drawGround then
                    _G.DefenseController:drawGround()
                elseif _G.DefenseController.draw then
                    _G.DefenseController:draw()
                end
            end
            objects.draw()
            local StoneGateBig = require("objects.Structures.StoneGateBig")
            StoneGateBig.drawClosedOverlays()
            if _G.BannerController and _G.BannerController.draw then
                _G.BannerController:draw()
            end
            if _G.DefenseController and _G.DefenseController.drawVfx then
                _G.DefenseController:drawVfx()
            end
            if _G.DestructionController and _G.DestructionController.drawVfx then
                _G.DestructionController:drawVfx()
            end
            if _G.AmbienceController and _G.AmbienceController.drawWorld then
                _G.AmbienceController:drawWorld()
            end
            if not _G.paused then
                HighlightView:draw()
                _G.BuildController:draw()
                _G.DebugView:draw()
                if _G.TerrainDebugOverlay and _G.TerrainDebugOverlay.draw and _G.state and _G.state.map then
                    _G.TerrainDebugOverlay:draw(_G.state.map.terrainGrid, _G.state)
                end
                _G.BrushController:draw()
                _G.ArrowController:draw()
            end
            _G.Commander:draw()
            love.graphics.pop()
            if _G.paused then
                love.postshader.addTiltshift(12)
                if usePostGrade then
                    local season = _G.AmbienceController and _G.AmbienceController.season or "Spring"
                    local trU = _G.TerrainRenderer and _G.TerrainRenderer.getUniforms and _G.TerrainRenderer:getUniforms()
                    love.postshader.applyPostGrade(season, trU and trU.u_snowAmount or 0.0)
                else
                    love.postshader.draw()
                end
            elseif _G.state.scaleX >= 2.1 then
                love.postshader.addTiltshift(4)
                if usePostGrade then
                    local season = _G.AmbienceController and _G.AmbienceController.season or "Spring"
                    local trU = _G.TerrainRenderer and _G.TerrainRenderer.getUniforms and _G.TerrainRenderer:getUniforms()
                    love.postshader.applyPostGrade(season, trU and trU.u_snowAmount or 0.0)
                else
                    love.postshader.draw()
                end
            elseif usePostGrade then
                local season = _G.AmbienceController and _G.AmbienceController.season or "Spring"
                local trU = _G.TerrainRenderer and _G.TerrainRenderer.getUniforms and _G.TerrainRenderer:getUniforms()
                love.postshader.applyPostGrade(season, trU and trU.u_snowAmount or 0.0)
            end
            core.draw()
            prof.push("ui_draw")
            loveframes.draw()
            ActionBar:draw()
            prof.pop("ui_draw")
            if not _G.paused then
                _G.ScribeController:draw()
            end
            if _G.DiplomacyController and _G.DiplomacyController.draw then
                _G.DiplomacyController:draw()
            end
            if _G.AmbienceController and _G.AmbienceController.drawOverlay then
                _G.AmbienceController:drawOverlay()
            end
            if _G.LedgerOverlay and _G.LedgerOverlay.draw then
                _G.LedgerOverlay.draw()
            end
            _G.Commander:drawMouse()
            if not _G.paused then
                local WallController = require("objects.Controllers.WallController")
                WallController:drawMouse()
            end
            console.draw()
        else
            renderLoadingScreen("")
            renderLoadingBar(loadState, progress)
            loveframes.draw()
        end
    end
end

function game:mousepressed(x, y, button, istouch)
    if not _G.loaded then return end
    if _G.LedgerOverlay and _G.LedgerOverlay.mousepressed and _G.LedgerOverlay.mousepressed(x, y, button) then
        return
    end
    if loveframes.mousepressed(x, y, button) then
        return
    end
    if _G.paused then return end
    if objects.mousepressed(x, y, button, istouch) then
        return
    end
    if _G.Commander:mousepressed(x, y, button) then
        return
    end
    if button == 2 then
        if not _G.BuildController.start then
            _G.BuildController:disable()
            local WallController = require("objects.Controllers.WallController")
            WallController.clicked = false
            if _G.BuildController.onBuildCallback then
                _G.BuildController.onBuildCallback()
                _G.BuildController.onBuildCallback = nil
            end
        end
        if not _G.BuildController.start and (loveframes.GetState() ~= states.STATE_INGAME_CONSTRUCTION or not ActionBar.hasSelectedButton) then
            if #_G.Commander.selectedUnits < 1 then
                ActionBar.lastCommand = nil
                ActionBar:switchMode()
            end
        else
            ActionBar:unselectAll()
        end
    end
    _G.BrushController:mousepressed(button)
end

function game:textinput(text)
    console.textinput(text)
end

function game:keypressed(key, scancode, isRepeat)
    if love.keyboard.isScancodeDown("`") and love.keyboard.isScancodeDown("lshift") then
        console:toggleEnable()
        return
    end
    if console.isEnabled() then
        console.keypressed(key, scancode, isRepeat)
        return
    end
    if key == "f7" and not isRepeat and _G.TerrainRenderer and _G.TerrainRenderer.cycleDebugMode then
        _G.TerrainRenderer:cycleDebugMode()
        return
    end
    if key == "f8" and not isRepeat then
        _G.TerrainDebugOverlay = _G.TerrainDebugOverlay or require("terrain.TerrainDebugOverlay")
        _G.TerrainDebugOverlay:toggle()
        return
    end
    if key == "l" and not isRepeat and _G.LedgerOverlay and _G.LedgerOverlay.toggle then
        _G.LedgerOverlay.toggle()
        return
    end
    if not isRepeat and _G.LedgerOverlay and _G.LedgerOverlay.isVisible and _G.LedgerOverlay.isVisible() then
        if key == "tab" and _G.LedgerOverlay.cycleTab then
            _G.LedgerOverlay.cycleTab()
            return
        elseif key == "1" and _G.LedgerOverlay.setTab then
            _G.LedgerOverlay.setTab("ledger")
            return
        elseif key == "2" and _G.LedgerOverlay.setTab then
            _G.LedgerOverlay.setTab("trade")
            return
        elseif key == "3" and _G.LedgerOverlay.setTab then
            _G.LedgerOverlay.setTab("levies")
            return
        end
    end
    ActionBar:keypressed(key, scancode)

    local event = keybindManager:getEventForKeypress(key)

    if event == EVENT.Screenshot then
        -- Screenshot
        local filename = string.format("%s_%d.png", _G.version, os.time())
        love.graphics.captureScreenshot(filename)
        print(string.format("Screenshot [%s] saved in [%s]", filename, love.filesystem.getSaveDirectory()))
    elseif event == EVENT.IncreaseGameSpeed then
        if _G.speedModifier == 0.5 then
            _G.speedModifier = _G.speedModifier + 0.5
        elseif _G.speedModifier < 10 then
            _G.speedModifier = _G.speedModifier + 1
        end
    elseif event == EVENT.NormalizeGameSpeed then
        _G.speedModifier = 1
    elseif event == EVENT.DecreaseGameSpeed then
        if _G.speedModifier <= 1 then
            _G.speedModifier = _G.speedModifier - 0.5
        else
            _G.speedModifier = _G.speedModifier - 1
        end
        if _G.speedModifier < 0.5 then
            _G.speedModifier = 0.5
        end
    elseif event == EVENT.Escape then
        if _G.BuildController.start then
            if loveframes.GetState() ~= states.STATE_PAUSE_MENU then
                loveframes.SetState(states.STATE_PAUSE_MENU)
                loveframes.TogglePause()
                ActionBar:showGroup("start")
                return
            end
            if loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION then
                loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
                loveframes.TogglePause()
                return
            end
        elseif (loveframes.GetState() == states.STATE_PAUSE_MENU or
                loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION) then
            if _G.BuildController.active and not _G.BuildController.start then
                ActionBar:unselectAll()
                _G.BuildController:disable()
                return
            end
            if _G.DestructionController.active then
                -- unselect the demolish button
                ActionBar:unselectAll()
                _G.DestructionController:disable()
                return
            end
            if ActionBar.currentGroup ~= "main" then
                if not _G.BuildController.start then
                    ActionBar:showGroup("main")
                end
                return
            end
        elseif (loveframes.GetState() == states.STATE_MARKET or
                loveframes.GetState() == states.STATE_STOCKPILE or
                loveframes.GetState() == states.STATE_GRANARY or
                loveframes.GetState() == states.STATE_MARKET_MAIN or
                loveframes.GetState() == states.STATE_KEEP_TAX or
                loveframes.GetState() == states.STATE_ARMOURY or
                loveframes.GetState() == states.STATE_UNIT_DETAILS or
                loveframes.GetState() == states.STATE_UNITS or
                loveframes.GetState() == states.STATE_INN or
                loveframes.GetState() == states.STATE_RELIGION) then
            ActionBar:switchMode()
            return
        end
        loveframes.TogglePause()
    elseif event == EVENT.ToggleDebugView then
        _G.DebugView:toggle()
    elseif event == EVENT.CenterViewToKeep and _G.state.keepX then
        _G.state.viewXview = _G.IsoToScreenX(_G.state.keepX, _G.state.keepY)
        _G.state.viewYview = _G.IsoToScreenY(_G.state.keepX, _G.state.keepY)
    elseif event == EVENT.CenterViewToGranary and _G.state.granaryX then
        _G.state.viewXview = _G.IsoToScreenX(_G.state.granaryX, _G.state.granaryY)
        _G.state.viewYview = _G.IsoToScreenY(_G.state.granaryX, _G.state.granaryY)
    end
end

function game:mousereleased(x, y, button, istouch)
    -- TODO: Check if event is consumed
    if _G.Commander:mousereleased(x, y, button) then
        return
    end
    loveframes.mousereleased(x, y, button)
    _G.BrushController:mousereleased(button)
end

function game:wheelmoved(x, y)
    if scrollCountDown == 0 then
        scrollCountDown = 0.05
        scrolledAmountWithinShortPeriod = y
    else
        scrolledAmountWithinShortPeriod = scrolledAmountWithinShortPeriod + y
    end
end

function game:keyreleased(key, scancode)
    if console.isEnabled() then
        return
    end
    -- if not _G.BuildController.start then
    if key == "b" then
        _G.BrushController:toggle()
    elseif key == "delete" then
        _G.DestructionController:toggle()
    end

    if _G.BrushController:activated() then
        _G.BrushController:keyReleased(key)
    end
    -- end
end

console.addCommand("spawnRaid", function()
    if _G.WaveController then
        _G.WaveController:spawnRaid()
    end
end, "Spawn an enemy raiding party immediately.")

console.addCommand("startRaidMission", function()
    _G.state.missionNr = "mission_raid_test"
    if _G.MissionController then
        _G.MissionController:setMissionState("mission_raid_test")
    end
end, "Start the raid test mission.")

console.addCommand("setWeather", function(mode)
    if _G.AmbienceController then
        local ok = _G.AmbienceController:setWeather(mode or "clear")
        if not ok then
            print("Valid weather modes: clear, rain, snow, fog, autumn")
        end
    end
end, "Set weather overlay (clear, rain, snow, fog, autumn).")

console.addCommand("setSeason", function(seasonId, shockId)
    if _G.AmbienceController and _G.AmbienceController.setSeason then
        local ok = _G.AmbienceController:setSeason(seasonId or "Spring", shockId or "none", true)
        if not ok then
            print("Valid seasons: Spring, Summer, Autumn, Winter")
        end
    end
end, "Set season atmosphere (Spring, Summer, Autumn, Winter) and optional shock.")

console.addCommand("toggleWeather", function()
    if _G.AmbienceController then
        _G.AmbienceController:setWeatherEnabled(not _G.AmbienceController:isWeatherEnabled())
    end
end, "Toggle weather ambience overlay on or off.")

console.addCommand("toggleTerrainRenderer", function()
    _G.USE_NEW_TERRAIN_RENDERER = not _G.USE_NEW_TERRAIN_RENDERER
    if _G.USE_NEW_TERRAIN_RENDERER then
        if _G.state and _G.state.Terrain and _G.state.Terrain.clearLegacyTerrainVertices then
            _G.state.Terrain:clearLegacyTerrainVertices()
        end
        if _G.TerrainRenderer and _G.TerrainRenderer.markAllDirty then
            _G.TerrainRenderer:markAllDirty()
        end
    else
        if _G.state and _G.state.map and _G.state.map.forceRefresh then
            _G.state.map:forceRefresh()
        end
        if _G.state and _G.state.Terrain and _G.state.Terrain.update then
            _G.state.Terrain:update()
        end
    end
    print("USE_NEW_TERRAIN_RENDERER = " .. tostring(_G.USE_NEW_TERRAIN_RENDERER))
end, "Toggle between new TerrainRenderer (Pass C) and legacy objectMesh terrain.")

console.addCommand("setTerrainDebugMode", function(mode)
    if _G.TerrainRenderer and _G.TerrainRenderer.setDebugMode then
        local m = _G.TerrainRenderer:setDebugMode(mode)
        print("TerrainRenderer u_debugMode = " .. tostring(m))
    end
end, "Set Pass C9 terrain shader debug mode (0=final, 1=normals, 2=shadow, 3=AO, 4=SDF, 5=weights).")

console.addCommand("toggleFootprintOverlay", function()
    _G.TerrainDebugOverlay = _G.TerrainDebugOverlay or require("terrain.TerrainDebugOverlay")
    local active = _G.TerrainDebugOverlay:toggle()
    print("TerrainDebugOverlay active = " .. tostring(active))
end, "Toggle Dual-Grid footprint_grid bitflag debug overlay (F8).")

console.addCommand("gotoTerrainBookmark", function(idx)
    local bms = _G.TerrainRenderer and _G.TerrainRenderer.VERIFICATION_BOOKMARKS
    local bm = bms and bms[tonumber(idx) or 1]
    if bm and _G.state then
        _G.state.viewXview = bm.x
        _G.state.viewYview = bm.y
        _G.state.scaleX = bm.scale
        print(string.format("Bookmark %d (%s): x=%d y=%d scale=%.2f", bm.id, bm.name, bm.x, bm.y, bm.scale))
    end
end, "Jump camera to deterministic Pass C9 verification bookmark (1..4) on map_fernhaven.bin.")

return game
