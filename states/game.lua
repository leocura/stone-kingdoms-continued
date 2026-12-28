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
local GameContext = require("objects.GameContext")

local function updateProgress(prgs, lState)
    progress = prgs or progress
    loadState = lState or loadState
    game:draw()
    love.graphics.present()
end

function game.bootstrapFreebuildRaids()
    if not _G.state or not _G.state.newGame or _G.state.missionNr then
        return false
    end
    local cfg = _G.state.freebuildRaidConfig
    if type(cfg) ~= "table" or not cfg.enabled then
        return false
    end
    local configured = false
    if _G.WaveController and _G.WaveController.configureEndlessRaids then
        configured = _G.WaveController:configureEndlessRaids(cfg) == true
    end
    if configured and _G.DiplomacyController and _G.DiplomacyController.setActiveLord then
        local initialLord = cfg.lordMode
        if initialLord == "rotating" or not initialLord then
            initialLord = (_G.WaveController.waves and _G.WaveController.waves[1]
                and _G.WaveController.waves[1].lordId) or "baron_rickard"
        end
        _G.DiplomacyController:setActiveLord(initialLord)
    end
    return configured
end

local function delayedInit()
    updateProgress(20)
    objects = require("objects.objects")
    updateProgress(30)
    local ctx = GameContext:new({
        state = _G.state,
        objects = objects,
        mirrorGlobals = true,
    })
    ctx:bootstrapControllers({
        mode = "game",
        objects = objects,
        objectAtlas = objectAtlas,
    })
    game.ctx = ctx
    RationController = ctx:get("RationController")
    updateProgress(35)
    ----Pathfinding setup
    updateProgress(40)
    local lowerSave = type(savegame) == "string" and string.lower(savegame) or ""
    _G.state.newGame = lowerSave == "map_fernhaven" or lowerSave == "map_grasslands"
    if _G.state.newGame then
        _G.state.mapId = savegame
        if lowerSave == "map_grasslands" then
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
        game.bootstrapFreebuildRaids()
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
        core.update(dt)
        if not _G.paused then
            if scrollCountDown > 0 then
                scrollCountDown = scrollCountDown - (dt or 0)
            elseif scrollCountDown < 0 then
                scrollCountDown = 0
                core.scale(scrolledAmountWithinShortPeriod)
            end
        end
        prof.pop("core")
        if not _G.paused then
            local HighlightView = require("objects.Controllers.HighlightView")
            prof.push("objects")
            objects.update(dt)
            prof.pop("objects")
            local TerrainPipeline = require("terrain.TerrainPipeline")
            TerrainPipeline:update(dt, _G.state)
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
                if _G.MissionController and _G.MissionController.Display then
                    _G.MissionController:Display()
                end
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
                if (loveframes.GetState() == states.STATE_GATEHOUSE) then
                    local gateUI = package.loaded["states.ui.fortifications.gatehouse_ui"]
                    if type(gateUI) == "table" and type(gateUI.refreshUI) == "function" then
                        gateUI.refreshUI()
                    end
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
            playlist(nil, dt)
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
            local TerrainPipeline = require("terrain.TerrainPipeline")
            local depthContract = TerrainPipeline:getDepthContract(_G.state)
            local usePostGrade = TerrainPipeline:shouldUsePostGrade(_G.state)
            if _G.state.scaleX >= 2.1 or _G.paused or usePostGrade then
                love.postshader.setBuffer("render", depthContract.depthClearValue)
            end
            love.graphics.push()
            love.graphics.translate(math.floor(love.graphics.getWidth() * 0.5), math.floor(love.graphics.getHeight() * 0.5))
            TerrainPipeline:draw(_G.state)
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
            local season = _G.AmbienceController and _G.AmbienceController.season or "Spring"
            local snowAmount = (_G.AmbienceController and _G.AmbienceController.getSnowAmount)
                and _G.AmbienceController:getSnowAmount() or 0.0
            if _G.paused then
                love.postshader.addTiltshift(12)
                if usePostGrade then
                    love.postshader.applyPostGrade(season, snowAmount)
                else
                    love.postshader.draw()
                end
            elseif _G.state.scaleX >= 2.1 then
                love.postshader.addTiltshift(4)
                if usePostGrade then
                    love.postshader.applyPostGrade(season, snowAmount)
                else
                    love.postshader.draw()
                end
            elseif usePostGrade then
                love.postshader.applyPostGrade(season, snowAmount)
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
            if _G.SiegeHudOverlay and _G.SiegeHudOverlay.draw then
                _G.SiegeHudOverlay.draw()
            end
            if _G.AmbienceController and _G.AmbienceController.drawOverlay then
                _G.AmbienceController:drawOverlay()
            end
            if _G.LedgerOverlay and _G.LedgerOverlay.draw then
                _G.LedgerOverlay.draw()
            end
            if _G.BattleSummaryOverlay and _G.BattleSummaryOverlay.draw then
                _G.BattleSummaryOverlay.draw()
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
    if _G.BattleSummaryOverlay and _G.BattleSummaryOverlay.mousepressed
        and _G.BattleSummaryOverlay.mousepressed(x, y, button) then
        return
    end
    if _G.LedgerOverlay and _G.LedgerOverlay.mousepressed and _G.LedgerOverlay.mousepressed(x, y, button) then
        return
    end
    if _G.SiegeHudOverlay and _G.SiegeHudOverlay.mousepressed and _G.SiegeHudOverlay.mousepressed(x, y, button) then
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
    if _G.debugMode and console.isEnabled() then
        console.textinput(text)
    end
end

function game:keypressed(key, scancode, isRepeat)
    if _G.debugMode and love.keyboard.isScancodeDown("`") and love.keyboard.isScancodeDown("lshift") then
        console:toggleEnable()
        return
    end
    if _G.debugMode and console.isEnabled() then
        console.keypressed(key, scancode, isRepeat)
        return
    end
    if key == "f7" and not isRepeat then
        local dgr = _G.DualGridRenderer or require("terrain.DualGridRenderer")
        if dgr and dgr.setDebugView then
            dgr:setDebugView(((dgr.debugView or 0) + 1) % 9)
        end
        return
    end
    if key == "f8" and not isRepeat then
        _G.TerrainDebugOverlay = _G.TerrainDebugOverlay or require("terrain.TerrainDebugOverlay")
        _G.TerrainDebugOverlay:toggle()
        return
    end
    local event = keybindManager:getEventForKeypress(key)

    if _G.BattleSummaryOverlay and _G.BattleSummaryOverlay.isVisible and _G.BattleSummaryOverlay.isVisible() then
        if not isRepeat and _G.BattleSummaryOverlay.keypressed then
            _G.BattleSummaryOverlay.keypressed(key, event)
        end
        return
    end

    if event == EVENT.ToggleLedger and not isRepeat and _G.LedgerOverlay and _G.LedgerOverlay.toggle then
        _G.LedgerOverlay.toggle()
        return
    end
    if _G.LedgerOverlay and _G.LedgerOverlay.isVisible and _G.LedgerOverlay.isVisible() then
        if not isRepeat then
            if event == EVENT.Escape then
                _G.LedgerOverlay.setVisible(false)
            elseif (event == EVENT.LedgerTabCycle or key == "tab") and _G.LedgerOverlay.cycleTab then
                _G.LedgerOverlay.cycleTab()
            elseif key == "1" and _G.LedgerOverlay.setTab then
                _G.LedgerOverlay.setTab("ledger")
            elseif key == "2" and _G.LedgerOverlay.setTab then
                _G.LedgerOverlay.setTab("levies")
            end
        end
        return
    end
    ActionBar:keypressed(key, scancode)

    if event == EVENT.Screenshot then
        -- Screenshot
        local filename = string.format("%s_%d.png", _G.version, os.time())
        love.graphics.captureScreenshot(filename)
        print(string.format("Screenshot [%s] saved in [%s]", filename, love.filesystem.getSaveDirectory()))
    elseif event == EVENT.IncreaseGameSpeed and not _G.paused then
        if _G.speedModifier == 0.5 then
            _G.speedModifier = _G.speedModifier + 0.5
        elseif _G.speedModifier < 10 then
            _G.speedModifier = _G.speedModifier + 1
        end
    elseif event == EVENT.NormalizeGameSpeed and not _G.paused then
        _G.speedModifier = 1
    elseif event == EVENT.DecreaseGameSpeed and not _G.paused then
        if _G.speedModifier <= 1 then
            _G.speedModifier = _G.speedModifier - 0.5
        else
            _G.speedModifier = _G.speedModifier - 1
        end
        if _G.speedModifier < 0.5 then
            _G.speedModifier = 0.5
        end
    elseif event == EVENT.Escape then
        if isRepeat then
            return
        end
        if _G.SleepController and _G.SleepController.active then
            _G.SleepController:disable()
            return
        end
        if _G.BrushController and _G.BrushController.activated and _G.BrushController:activated() then
            _G.BrushController:toggle()
            return
        end
        if _G.Commander and _G.Commander.commandMode then
            _G.Commander.commandMode = nil
            if _G.Commander.clearDigDrag then
                _G.Commander:clearDigDrag()
            end
            return
        end
        local uiState = loveframes.GetState()
        if uiState == states.STATE_SETTINGS then
            local config = require("config_file")
            config:save()
            loveframes.SetState(states.STATE_PAUSE_MENU)
            return
        elseif (uiState == states.STATE_MAIN_MENU_LOAD_SAVE or
                uiState == states.STATE_FREE_BUILD_WINDOW or
                uiState == states.STATE_ECONOMIC_MISSION_PICKER) then
            loveframes.SetState(states.STATE_PAUSE_MENU)
            return
        end
        if _G.BuildController.start then
            if uiState ~= states.STATE_PAUSE_MENU then
                loveframes.SetState(states.STATE_PAUSE_MENU)
                loveframes.TogglePause()
                ActionBar:showGroup("start")
                return
            end
        elseif (uiState == states.STATE_PAUSE_MENU or
                uiState == states.STATE_INGAME_CONSTRUCTION) then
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
        elseif (uiState == states.STATE_MARKET or
                uiState == states.STATE_STOCKPILE or
                uiState == states.STATE_GRANARY or
                uiState == states.STATE_MARKET_MAIN or
                uiState == states.STATE_MARKET_FIEFS or
                uiState == states.STATE_WHEAT_FARM or
                uiState == states.STATE_PRESERVE_WORKSHOP or
                uiState == states.STATE_GATEHOUSE or
                uiState == states.STATE_KEEP_TAX or
                uiState == states.STATE_ARMOURY or
                uiState == states.STATE_BARRACKS or
                uiState == states.STATE_GUILDS or
                uiState == states.STATE_HOUSE or
                uiState == states.STATE_UNIT_DETAILS or
                uiState == states.STATE_UNITS or
                uiState == states.STATE_INN or
                uiState == states.STATE_RELIGION) then
            ActionBar:switchMode()
            return
        end
        if _G.MissionController and _G.MissionController.youLose == true
            and _G.BattleSummaryOverlay and _G.BattleSummaryOverlay.getSummary
            and _G.BattleSummaryOverlay.getSummary() then
            _G.BattleSummaryOverlay.visible = true
            _G.paused = true
            loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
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
    elseif event == EVENT.CenterViewToRaid and not isRepeat then
        if _G.SiegeHudOverlay and _G.SiegeHudOverlay.snapCameraToRaid then
            _G.SiegeHudOverlay.snapCameraToRaid()
        end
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
    if _G.BattleSummaryOverlay and _G.BattleSummaryOverlay.isVisible and _G.BattleSummaryOverlay.isVisible() then
        return
    end
    if _G.LedgerOverlay and _G.LedgerOverlay.isVisible and _G.LedgerOverlay.isVisible()
        and _G.LedgerOverlay.wheelmoved and _G.LedgerOverlay.wheelmoved(x, y) then
        return
    end
    if _G.paused then
        return
    end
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
    local event = keybindManager:getEventForKeypress(key)
    if event == EVENT.ToggleBrush then
        _G.BrushController:toggle()
    elseif event == EVENT.ToggleDestruction then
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

console.addCommand("setTerrainPipeline", function(pipelineId)
    local TerrainPipeline = require("terrain.TerrainPipeline")
    local ok, res = TerrainPipeline:setActivePipeline(pipelineId, _G.state)
    if ok then
        print("Active terrain pipeline = " .. tostring(res))
    else
        print("Failed to set terrain pipeline: " .. tostring(res))
    end
end, "Select active terrain pipeline (dual_grid).")

console.addCommand("setTerrainDebugMode", function(mode)
    local dgr = _G.DualGridRenderer or require("terrain.DualGridRenderer")
    if dgr and dgr.setDebugView then
        local m = dgr:setDebugView(mode)
        print("DualGridRenderer u_debugView = " .. tostring(m))
    end
end, "Set Dual-Grid terrain shader debug view (0=terrain, 1..8=debug modes).")

console.addCommand("toggleFootprintOverlay", function()
    _G.TerrainDebugOverlay = _G.TerrainDebugOverlay or require("terrain.TerrainDebugOverlay")
    local active = _G.TerrainDebugOverlay:toggle()
    print("TerrainDebugOverlay active = " .. tostring(active))
end, "Toggle Dual-Grid footprint_grid bitflag debug overlay (F8).")

return game
