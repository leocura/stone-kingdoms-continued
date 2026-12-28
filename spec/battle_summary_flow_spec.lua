local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local loveframes = require("libraries.loveframes")
local Gamestate = require("libraries.gamestate")
local Events = require("objects.Enums.Events")
local KeyEvents = require("objects.Enums.KeyEvents")
local Factions = require("objects.Enums.Factions")
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local Object = require("objects.Object")
local State = require("objects.State")
local GameContext = require("objects.GameContext")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local LanguageController = require("objects.Controllers.LanguageController")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local AmbienceController = require("objects.Controllers.AmbienceController")
local TimeController = require("objects.Controllers.TimeController")
local SaveManager = require("objects.Controllers.SaveManager")
local BuildingManager = require("objects.Controllers.BuildingManager")
local Campfire = require("objects.Structures.Campfire")
local Lord = require("objects.Units.Lord")
local Spearman = require("objects.Units.Spearman")
local SiegeHudOverlay = require("states.ui.siege.siege_hud_overlay")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
local BattleSummaryOverlay = require("states.ui.siege.battle_summary_overlay")
local states = require("states.ui.states")

local function removeCampaignFiles()
    if love and love.filesystem and love.filesystem.remove then
        love.filesystem.remove(MissionController.class.ECONOMIC_CAMPAIGN_PATH)
        love.filesystem.remove(MissionController.class.MILITARY_CAMPAIGN_PATH)
    end
end

local function rectsOverlap(a, bRect)
    if not a or not bRect then
        return false
    end
    return a.x < (bRect.x + bRect.w)
        and (a.x + a.w) > bRect.x
        and a.y < (bRect.y + bRect.h)
        and (a.y + a.h) > bRect.y
end

local function winSingleWaveMission(missionId, lordId)
    _G.spawnPointX, _G.spawnPointY = 15, 15
    _G.campfire = Campfire:new(15, 15)
    _G.state.missionNr = missionId
    MissionController:setMissionState(missionId)
    WaveController:setWaves({
        {
            triggerTime = 1,
            spawnEdge = "north",
            lordId = lordId,
            units = { { type = "Spearman", count = 1 } },
        },
    })
    WaveController:update(2)
    while #WaveController.activeRaiders > 0 do
        WaveController.activeRaiders[1]:die()
    end
end

local function withMockGraphics(fn)
    local origTestMode = _G.testMode
    local saved = {
        getColor = love.graphics.getColor,
        setColor = love.graphics.setColor,
        getLineWidth = love.graphics.getLineWidth,
        setLineWidth = love.graphics.setLineWidth,
        rectangle = love.graphics.rectangle,
        line = love.graphics.line,
        circle = love.graphics.circle,
        ellipse = love.graphics.ellipse,
        print = love.graphics.print,
        printf = love.graphics.printf,
    }
    local capturedTexts = {}
    love.graphics.getColor = function() return 1, 1, 1, 1 end
    love.graphics.setColor = function() end
    love.graphics.getLineWidth = function() return 1 end
    love.graphics.setLineWidth = function() end
    love.graphics.rectangle = function() end
    love.graphics.line = function() end
    love.graphics.circle = function() end
    love.graphics.ellipse = function() end
    love.graphics.print = function(txt)
        capturedTexts[#capturedTexts + 1] = tostring(txt)
    end
    love.graphics.printf = function(txt)
        capturedTexts[#capturedTexts + 1] = tostring(txt)
    end
    _G.testMode = false

    local ok, err = pcall(fn, capturedTexts)

    _G.testMode = origTestMode
    for k, v in pairs(saved) do
        love.graphics[k] = v
    end
    assert.is_true(ok, tostring(err))
    return capturedTexts
end

describe("Phase 7: Interactive Victory / Defeat Battle Summary Modal & End-to-End Flow", function()
    local savedState
    local savedWaveController
    local savedDiplomacyController
    local savedMissionController
    local savedAmbienceController
    local savedTimeController
    local savedSiegeHudOverlay
    local savedLedgerOverlay
    local savedBattleSummaryOverlay
    local savedBuildStart
    local savedPaused
    local savedLoaded
    local savedChunksW
    local savedChunksH
    local savedPlaySfx
    local savedPlaySpeech
    local savedDt
    local savedCampfire
    local savedSpawnX
    local savedSpawnY
    local savedUiState

    before_each(function()
        savedState = _G.state
        savedWaveController = _G.WaveController
        savedDiplomacyController = _G.DiplomacyController
        savedMissionController = _G.MissionController
        savedAmbienceController = _G.AmbienceController
        savedTimeController = _G.TimeController
        savedSiegeHudOverlay = _G.SiegeHudOverlay
        savedLedgerOverlay = _G.LedgerOverlay
        savedBattleSummaryOverlay = _G.BattleSummaryOverlay
        savedBuildStart = _G.BuildController.start
        savedPaused = _G.paused
        savedLoaded = _G.loaded
        savedChunksW = _G.chunksWide
        savedChunksH = _G.chunksHigh
        savedPlaySfx = _G.playSfx
        savedPlaySpeech = _G.playSpeech
        savedDt = _G.dt
        savedCampfire = _G.campfire
        savedSpawnX = _G.spawnPointX
        savedSpawnY = _G.spawnPointY
        savedUiState = loveframes.GetState()

        removeCampaignFiles()
        LanguageController:initialize()

        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.chunksWide = 8
        _G.chunksHigh = 8
        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.playSpeech = function() end
        _G.BuildController.start = false
        _G.paused = false
        _G.loaded = true

        _G.BuildingManager = BuildingManager
        _G.WaveController = WaveController
        _G.DiplomacyController = DiplomacyController
        _G.MissionController = MissionController
        _G.AmbienceController = AmbienceController
        _G.TimeController = TimeController
        _G.SiegeHudOverlay = SiegeHudOverlay
        _G.LedgerOverlay = LedgerOverlay
        _G.BattleSummaryOverlay = BattleSummaryOverlay

        _G.BuildingManager:initialize()
        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.MissionController:initialize()
        _G.MissionController:subscribe()
        _G.DiplomacyController:clear()
        _G.DiplomacyController:initialize()
        _G.AmbienceController:clear()
        _G.AmbienceController:initialize()
        SiegeHudOverlay.reset()
        LedgerOverlay.setVisible(false)
        BattleSummaryOverlay.unsubscribe()
        BattleSummaryOverlay.reset()
        BattleSummaryOverlay.subscribe()
    end)

    after_each(function()
        BattleSummaryOverlay.unsubscribe()
        BattleSummaryOverlay.reset()
        _G.AmbienceController:clear()
        _G.DiplomacyController:clear()
        LedgerOverlay.setVisible(false)
        SiegeHudOverlay.reset()

        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end

        removeCampaignFiles()
        loveframes.SetState(savedUiState)

        _G.BuildController.start = savedBuildStart
        _G.paused = savedPaused
        _G.loaded = savedLoaded
        _G.chunksWide = savedChunksW
        _G.chunksHigh = savedChunksH
        _G.playSfx = savedPlaySfx
        _G.playSpeech = savedPlaySpeech
        _G.dt = savedDt
        _G.campfire = savedCampfire
        _G.spawnPointX = savedSpawnX
        _G.spawnPointY = savedSpawnY
        _G.WaveController = savedWaveController
        _G.DiplomacyController = savedDiplomacyController
        _G.MissionController = savedMissionController
        _G.AmbienceController = savedAmbienceController
        _G.TimeController = savedTimeController
        _G.SiegeHudOverlay = savedSiegeHudOverlay
        _G.LedgerOverlay = savedLedgerOverlay
        _G.BattleSummaryOverlay = savedBattleSummaryOverlay
        _G.state = savedState
    end)

    describe("Localization & GameContext manifest registration", function()
        it("loads ui.summary strings cleanly", function()
            local summary = LanguageController.lines
                and LanguageController.lines.ui
                and LanguageController.lines.ui.summary
            assert.is_table(summary)
            assert.are.equal("VICTORY!", summary.victoryTitle)
            assert.are.equal("DEFEAT", summary.defeatTitle)
            assert.are.equal("Next Mission", summary.nextMissionButton)
            assert.are.equal("Keep Playing", summary.keepPlayingButton)
            assert.are.equal("Retry Mission", summary.retryButton)
            assert.are.equal("Load Save", summary.loadSaveButton)
            assert.are.equal("Main Menu", summary.mainMenuButton)
        end)

        it("registers BattleSummaryOverlay in GameContext.CONTROLLER_MANIFEST with game mode", function()
            local entry = nil
            for _, item in ipairs(GameContext.CONTROLLER_MANIFEST) do
                if item.key == "BattleSummaryOverlay" then
                    entry = item
                    break
                end
            end
            assert.is_not_nil(entry)
            assert.are.equal("game", entry.mode)
            assert.are.equal("BattleSummaryOverlay", entry.globalKey)

            BattleSummaryOverlay.unsubscribe()
            BattleSummaryOverlay.visible = true

            local gameCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            gameCtx:bootstrapControllers({
                mode = "game",
                manifest = { entry },
            })
            assert.are.equal(BattleSummaryOverlay, gameCtx:get("BattleSummaryOverlay"))
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_true(BattleSummaryOverlay.subscribed)

            local testCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            testCtx:bootstrapControllers({
                mode = "test",
                manifest = { entry },
            })
            assert.is_nil(testCtx:get("BattleSummaryOverlay"))
        end)
    end)

    describe("Victory modal, telemetry snapshot, AmbienceController coexistence & actions", function()
        it("auto-pauses on Military victory, captures telemetry + lord defeat quote, and offers Next Mission for military1..4", function()
            _G.spawnPointX, _G.spawnPointY = 15, 15
            _G.campfire = Campfire:new(15, 15)
            _G.state.missionNr = "military1"
            _G.state.mapId = "map_Fernhaven"
            MissionController:setMissionState("military1")
            _G.state.gold = 1425
            _G.state.popularity = 74

            -- Open LedgerOverlay first to ensure victory modal auto-closes it
            LedgerOverlay.setVisible(true)
            assert.is_true(LedgerOverlay.isVisible())

            -- Use a fast 2-wave set to verify wave/combat stats accumulation end-to-end
            WaveController:setWaves({
                {
                    triggerTime = 10,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                },
                {
                    triggerTime = 20,
                    spawnEdge = "west",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 1 } },
                },
            })

            WaveController:update(10)
            while #WaveController.activeRaiders > 0 do
                WaveController.activeRaiders[1]:die()
            end
            WaveController:update(10)
            while #WaveController.activeRaiders > 0 do
                WaveController.activeRaiders[1]:die()
            end

            -- Simulate 1 player casualty, 1 lost building, 1 breached wall
            local playerTroop = Spearman:new(14, 14, Factions.PLAYER)
            playerTroop:die()
            _G.bus.emit(Events.OnBuildingDestroyed, { class = { name = "WoodcutterHut" } }, true)
            _G.bus.emit(Events.OnWallBreached, { class = { name = "WoodenWall" } })

            MissionController:Display()

            assert.is_true(MissionController.youWin)
            assert.is_true(_G.paused)
            assert.is_true(BattleSummaryOverlay.isVisible())
            assert.is_false(LedgerOverlay.isVisible())

            local summary = BattleSummaryOverlay.getSummary()
            assert.is_not_nil(summary)
            assert.are.equal("victory", summary.outcome)
            assert.are.equal("waves_cleared", summary.reason)
            assert.are.equal("military1", summary.missionName)
            assert.are.equal("military", summary.track)
            assert.are.equal(1, summary.missionIndex)
            assert.are.equal("military2", summary.nextMissionName)
            assert.are.equal("map_Fernhaven", summary.mapId)
            assert.are.equal(8, summary.chunksWide)
            assert.are.equal(8, summary.chunksHigh)

            assert.is_not_nil(summary.lordProfile)
            assert.are.equal("baron_rickard", summary.lordProfile.id)
            assert.are.equal(AILordProfiles.getLine("baron_rickard", "defeat", 1), summary.closingQuote)

            assert.are.equal(2, summary.stats.wavesCleared)
            assert.are.equal(2, summary.stats.totalWaves)
            assert.is_false(summary.stats.isEndless)
            assert.are.equal(3, summary.stats.raidersSlain)
            assert.are.equal(1, summary.stats.troopsLost)
            assert.are.equal(1, summary.stats.structuresLost)
            assert.are.equal(1, summary.stats.wallsBreached)
            assert.are.equal(1425, summary.stats.treasuryGold)
            assert.are.equal(74, summary.stats.popularity)
            assert.is_true(summary.stats.elapsedSeconds >= 20)

            -- Layout geometry & buttons
            local layout = BattleSummaryOverlay.computeLayout(1280, 720)
            assert.is_true(layout.visible)
            assert.are.same({ x = 330, y = 125, w = 620, h = 470 }, layout.modalBounds)
            assert.is_true(layout.bannerDrawRect.w <= 560.01)
            assert.is_true(layout.bannerDrawRect.h <= 110.01)
            assert.are.equal(76, layout.lordStripRect.h)
            assert.are.equal(8, #layout.statCells)
            assert.are.equal(5, #layout.buttons)
            assert.is_not_nil(layout.buttonsById.next_mission)
            assert.is_not_nil(layout.buttonsById.keep_playing)
            assert.is_not_nil(layout.buttonsById.retry)
            assert.is_not_nil(layout.buttonsById.load_save)
            assert.is_not_nil(layout.buttonsById.main_menu)

            for i = 1, #layout.buttons do
                for j = i + 1, #layout.buttons do
                    assert.is_false(rectsOverlap(layout.buttons[i], layout.buttons[j]))
                end
            end

            -- AmbienceController keeps getEndBanner() for compatibility, but skips drawing while modal is visible
            local banner = AmbienceController:getEndBanner()
            assert.is_not_nil(banner)
            assert.are.equal("victory", banner.kind)

            local drawnTexts = withMockGraphics(function()
                AmbienceController:drawOverlay()
            end)
            assert.are.equal(0, #drawnTexts)
        end)

        it("omits Rival Lord strip for Economic victory and omits Next Mission on mission5 / military5", function()
            _G.state.missionNr = "mission1"
            MissionController:setMissionState("mission1")
            _G.state.resources[RESOURCES.wood] = 100
            _G.state.resources[RESOURCES.stone] = 40
            for i = 1, 5 do
                BuildingManager:add({
                    id = 5000 + i,
                    gx = 10 + i,
                    gy = 10,
                    class = { name = "WoodcutterHut" },
                })
            end
            MissionController:Display()

            local ecoSummary = BattleSummaryOverlay.getSummary()
            assert.are.equal("victory", ecoSummary.outcome)
            assert.are.equal("objectives_complete", ecoSummary.reason)
            assert.are.equal("mission2", ecoSummary.nextMissionName)
            assert.is_nil(ecoSummary.lordProfile)
            assert.is_nil(ecoSummary.closingQuote)

            local ecoLayout = BattleSummaryOverlay.computeLayout(1280, 720)
            assert.is_nil(ecoLayout.lordStripRect)
            assert.is_not_nil(ecoLayout.buttonsById.next_mission)
            assert.is_not_nil(ecoLayout.buttonsById.keep_playing)

            -- military5 omits next_mission
            BattleSummaryOverlay.reset()
            _G.paused = false
            _G.state.missionNr = "military5"
            MissionController:setMissionState("military5")
            _G.state.tier = 4
            WaveController:setWaves({
                { triggerTime = 1, spawnEdge = "south", lordId = "lord_malcor", units = { { type = "Spearman", count = 1 } } },
            })
            _G.spawnPointX, _G.spawnPointY = 15, 15
            _G.campfire = Campfire:new(15, 15)
            WaveController:update(2)
            WaveController.activeRaiders[1]:die()
            MissionController:Display()

            local finalSummary = BattleSummaryOverlay.getSummary()
            assert.are.equal("victory", finalSummary.outcome)
            assert.is_nil(finalSummary.nextMissionName)
            assert.are.equal("lord_malcor", finalSummary.lordProfile.id)
            local finalLayout = BattleSummaryOverlay.computeLayout(1280, 720)
            assert.is_nil(finalLayout.buttonsById.next_mission)
            assert.is_not_nil(finalLayout.buttonsById.keep_playing)
            assert.is_false(BattleSummaryOverlay.triggerAction("next_mission"))
        end)

        it("switches to next mission via mousepressed on Next Mission button", function()
            winSingleWaveMission("military3", "duke_aldric")
            _G.state.tier = 3
            _G.state.food[FOOD.bread] = 40
            MissionController:Display()

            local layout = BattleSummaryOverlay.refreshLayout(1280, 720)
            local btn = layout.buttonsById.next_mission
            assert.is_not_nil(btn)

            local savedSwitch = Gamestate.switch
            local switched = nil
            Gamestate.switch = function(targetState, mapId, w, h)
                switched = { targetState = targetState, mapId = mapId, w = w, h = h }
            end

            local ok, err = pcall(function()
                assert.is_true(BattleSummaryOverlay.mousepressed(btn.x + 10, btn.y + 10, 1))
            end)
            Gamestate.switch = savedSwitch
            assert.is_true(ok, tostring(err))

            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_false(_G.paused)
            assert.is_false(_G.loaded)
            assert.are.equal("military4", _G.state.missionNr)
            assert.is_false(_G.state.initialized)
            assert.is_not_nil(switched)
            assert.are.equal(require("states.game"), switched.targetState)
            assert.are.equal("map_Fernhaven", switched.mapId)
            assert.are.equal(8, switched.w)
            assert.are.equal(8, switched.h)
        end)

        it("unpauses via keep_playing (and Escape on victory) without reopening on later ticks", function()
            winSingleWaveMission("military1", "baron_rickard")
            MissionController:Display()

            assert.is_true(BattleSummaryOverlay.isVisible())
            assert.is_true(_G.paused)

            assert.is_true(BattleSummaryOverlay.keypressed("escape", KeyEvents.Escape))
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_false(_G.paused)
            assert.is_true(MissionController.battleStats.continuedSandbox)
            assert.is_nil(AmbienceController:getEndBanner())

            -- Subsequent MissionController:Display() and OnMissionCompleted events must NOT re-open modal
            MissionController:Display()
            _G.bus.emit(Events.OnMissionCompleted, "military1")
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_false(_G.paused)
        end)
    end)

    describe("Defeat modal (lord_died & time_limit), Escape guard & input isolation", function()
        it("auto-pauses on Lord death, hides Victory buttons, consumes clicks, and ignores Escape", function()
            _G.state.missionNr = "military4"
            MissionController:setMissionState("military4")
            local lord = Lord:new(15, 15, Factions.PLAYER)

            lord:die()

            assert.is_true(MissionController.youLose)
            assert.are.equal("lord_died", MissionController.failReason)
            assert.is_true(_G.paused)
            assert.is_true(BattleSummaryOverlay.isVisible())

            local summary = BattleSummaryOverlay.getSummary()
            assert.are.equal("defeat", summary.outcome)
            assert.are.equal("lord_died", summary.reason)
            assert.are.equal("lord_malcor", summary.lordProfile.id)
            assert.are.equal(AILordProfiles.getLine("lord_malcor", "victory", 1), summary.closingQuote)

            local layout = BattleSummaryOverlay.refreshLayout(1280, 720)
            assert.is_nil(layout.buttonsById.next_mission)
            assert.is_nil(layout.buttonsById.keep_playing)
            assert.are.equal(3, #layout.buttons)
            assert.is_not_nil(layout.buttonsById.retry)
            assert.is_not_nil(layout.buttonsById.load_save)
            assert.is_not_nil(layout.buttonsById.main_menu)

            assert.is_false(BattleSummaryOverlay.triggerAction("keep_playing"))
            assert.is_false(BattleSummaryOverlay.triggerAction("next_mission"))

            -- Escape on Defeat must NOT unpause or close the modal
            assert.is_true(BattleSummaryOverlay.keypressed("escape", KeyEvents.Escape))
            assert.is_true(BattleSummaryOverlay.isVisible())
            assert.is_true(_G.paused)

            -- Clicking outside modal bounds is still consumed
            assert.is_true(BattleSummaryOverlay.mousepressed(10, 10, 1))
            assert.is_true(BattleSummaryOverlay.isVisible())

            -- Verify states/game.lua routes keypressed/mousepressed cleanly without leaking
            local game = require("states.game")
            _G.loaded = true
            game:keypressed("escape", "escape", false)
            game:keypressed("l", "l", false)
            game:mousepressed(10, 10, 1)
            assert.is_true(BattleSummaryOverlay.isVisible())
            assert.is_true(_G.paused)
            assert.is_false(LedgerOverlay.isVisible())
        end)

        it("opens Defeat modal with duke_aldric victory quote when time_limit expires on military3", function()
            _G.state.missionNr = "military3"
            MissionController:setMissionState("military3")
            TimeController:setCurrentDate(2, 1033)
            MissionController:Display()

            assert.is_true(MissionController.youLose)
            assert.are.equal("time_limit", MissionController.failReason)
            assert.is_true(_G.paused)
            assert.is_true(BattleSummaryOverlay.isVisible())

            local summary = BattleSummaryOverlay.getSummary()
            assert.are.equal("defeat", summary.outcome)
            assert.are.equal("time_limit", summary.reason)
            assert.are.equal("duke_aldric", summary.lordProfile.id)
            assert.are.equal(AILordProfiles.getLine("duke_aldric", "victory", 1), summary.closingQuote)
        end)
    end)

    describe("Retry, Load Save, Main Menu & won-save deserialization", function()
        it("retries both Campaign missions and Endless Freebuild Raider configs cleanly", function()
            local savedSwitch = Gamestate.switch
            local switched = nil
            Gamestate.switch = function(targetState, mapId, w, h)
                switched = { targetState = targetState, mapId = mapId, w = w, h = h }
            end

            local ok, err = pcall(function()
                -- 1) Campaign retry
                _G.state.missionNr = "military2"
                MissionController:setMissionState("military2")
                _G.bus.emit(Events.OnMissionFailed, "lord_died")
                assert.is_true(BattleSummaryOverlay.triggerAction("retry"))

                assert.is_false(BattleSummaryOverlay.isVisible())
                assert.is_false(_G.paused)
                assert.are.equal("military2", _G.state.missionNr)
                assert.is_nil(_G.state.freebuildRaidConfig)
                assert.are.equal("map_Fernhaven", switched.mapId)
                assert.are.equal(8, switched.w)
                assert.are.equal(8, switched.h)

                -- 2) Freebuild Raiders retry (map_Grasslands 2x2)
                BattleSummaryOverlay.subscribe()
                _G.state.missionNr = nil
                _G.state.mapId = "map_Grasslands"
                _G.chunksWide = 2
                _G.chunksHigh = 2
                _G.state.freebuildRaidConfig = {
                    enabled = true,
                    lordMode = "lady_seraphina",
                    intensity = "relentless",
                }
                _G.WaveController:configureEndlessRaids(_G.state.freebuildRaidConfig)
                _G.bus.emit(Events.OnMissionFailed, "lord_died")

                local fbSummary = BattleSummaryOverlay.getSummary()
                assert.are.equal("lady_seraphina", fbSummary.lordProfile.id)
                assert.is_true(fbSummary.stats.isEndless)
                assert.are.equal("map_Grasslands", fbSummary.mapId)
                assert.are.equal(2, fbSummary.chunksWide)
                assert.are.equal(2, fbSummary.chunksHigh)

                assert.is_true(BattleSummaryOverlay.triggerAction("retry"))
                assert.is_nil(_G.state.missionNr)
                assert.are.same({
                    enabled = true,
                    lordMode = "lady_seraphina",
                    intensity = "relentless",
                }, _G.state.freebuildRaidConfig)
                assert.are.equal("map_Grasslands", switched.mapId)
                assert.are.equal(2, switched.w)
                assert.are.equal(2, switched.h)
            end)

            Gamestate.switch = savedSwitch
            assert.is_true(ok, err)
        end)

        it("transitions to Load Save and Main Menu cleanly", function()
            _G.state.missionNr = "military1"
            MissionController:setMissionState("military1")
            _G.bus.emit(Events.OnMissionFailed, "lord_died")

            local savedUpdateInterface = SaveManager.updateInterface
            local loadArgs = nil
            SaveManager.updateInterface = function(_, fromPause)
                loadArgs = fromPause
            end
            local okLoad, errLoad = pcall(function()
                assert.is_true(BattleSummaryOverlay.triggerAction("load_save"))
            end)
            SaveManager.updateInterface = savedUpdateInterface
            assert.is_true(okLoad, errLoad)
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_true(_G.paused)
            assert.are.equal(states.STATE_MAIN_MENU_LOAD_SAVE, loveframes.GetState())
            assert.is_true(loadArgs)

            -- Re-open for main_menu check
            _G.MissionController:initialize()
            _G.bus.emit(Events.OnMissionFailed, "lord_died")
            assert.is_true(BattleSummaryOverlay.isVisible())

            local savedSwitch = Gamestate.switch
            local menuTarget = nil
            Gamestate.switch = function(targetState)
                menuTarget = targetState
            end
            local okMenu, errMenu = pcall(function()
                assert.is_true(BattleSummaryOverlay.triggerAction("main_menu"))
            end)
            Gamestate.switch = savedSwitch
            assert.is_true(okMenu, errMenu)
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_false(_G.paused)
            assert.are.equal(require("states.start_menu"), menuTarget)
        end)

        it("resumes already-won saved games in sandbox continuation without popping BattleSummaryOverlay", function()
            winSingleWaveMission("military2", "lady_seraphina")
            MissionController:Display()

            assert.is_true(BattleSummaryOverlay.isVisible())
            assert.is_true(BattleSummaryOverlay.triggerAction("keep_playing"))
            assert.is_false(BattleSummaryOverlay.isVisible())

            local raw = _G.state:serialize()
            -- Also verify guard when a saved payload has youWin == true & continuedSandbox == false
            raw.missionController.battleStats.continuedSandbox = false
            local roundTripped = bitser.loads(bitser.dumps(raw))

            _G.state:destroy()
            _G.state = State:new()
            _G.state.newGame = false
            _G.state.Terrain:genTerrain(0, 0)
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")

            _G.state:deserialize(roundTripped)

            assert.is_true(_G.MissionController.youWin)
            assert.is_true(_G.MissionController.battleStats.continuedSandbox)
            assert.is_false(BattleSummaryOverlay.isVisible())
            assert.is_false(_G.paused)

            _G.MissionController:Display()
            assert.is_false(BattleSummaryOverlay.isVisible())

            -- Verify non-won deserialized saves remain subscribed for future completion
            local activeRaw = _G.state:serialize()
            activeRaw.missionController.youWin = false
            activeRaw.missionController.saved = false
            activeRaw.missionController.battleStats.continuedSandbox = false
            activeRaw.waveController.waves = {
                {
                    triggerTime = 100,
                    spawnEdge = "east",
                    lordId = "lady_seraphina",
                    units = { { type = "Spearman", count = 1 } },
                },
            }
            activeRaw.waveController.totalWaves = 2
            _G.state:destroy()
            _G.state = State:new()
            _G.state.newGame = false
            _G.state.Terrain:genTerrain(0, 0)
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            _G.spawnPointX, _G.spawnPointY = 15, 15
            _G.campfire = Campfire:new(15, 15)
            _G.state:deserialize(activeRaw)
            _G.MissionController:Display()
            assert.is_false(_G.MissionController.youWin)
            assert.is_false(BattleSummaryOverlay.isVisible())

            _G.WaveController:update(100)
            while #_G.WaveController.activeRaiders > 0 do
                _G.WaveController.activeRaiders[1]:die()
            end
            _G.MissionController:Display()
            assert.is_true(_G.MissionController.youWin)
            assert.is_true(BattleSummaryOverlay.isVisible())
        end)

        it("renders BattleSummaryOverlay.draw() cleanly in mocked graphics mode", function()
            _G.state.missionNr = "military4"
            MissionController:setMissionState("military4")
            _G.bus.emit(Events.OnMissionFailed, "lord_died")

            local texts = withMockGraphics(function()
                BattleSummaryOverlay.draw()
            end)
            assert.is_true(#texts >= 10)
        end)
    end)
end)
