local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local json = require("libraries.json")
local State = require("objects.State")
local KeyEvents = require("objects.Enums.KeyEvents")
local KeybindManager = require("objects.Controllers.KeybindManager")
local GameContext = require("objects.GameContext")
local LanguageController = require("objects.Controllers.LanguageController")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local TimeController = require("objects.Controllers.TimeController")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local SiegeHudOverlay = require("states.ui.siege.siege_hud_overlay")

local function rectsOverlap(a, bRect)
    if not a or not bRect then
        return false
    end
    return a.x < (bRect.x + bRect.w)
        and (a.x + a.w) > bRect.x
        and a.y < (bRect.y + bRect.h)
        and (a.y + a.h) > bRect.y
end

describe("Phase 3: Tactical Siege & Objective HUD Overlay + Directional Snap-Camera", function()
    local savedState
    local savedMissionController
    local savedWaveController
    local savedTimeController
    local savedSiegeHudOverlay
    local savedBuildStart
    local savedPlaySfx
    local savedPlayInterfaceSfx
    local savedLoaded
    local savedPaused
    local hadOriginalKeybinds
    local originalKeybindsContent

    before_each(function()
        savedState = _G.state
        savedMissionController = _G.MissionController
        savedWaveController = _G.WaveController
        savedTimeController = _G.TimeController
        savedSiegeHudOverlay = _G.SiegeHudOverlay
        savedBuildStart = _G.BuildController.start
        savedPlaySfx = _G.playSfx
        savedPlayInterfaceSfx = _G.playInterfaceSfx
        savedLoaded = _G.loaded
        savedPaused = _G.paused

        hadOriginalKeybinds = love.filesystem.getInfo("keybinds.json") ~= nil
        if hadOriginalKeybinds then
            originalKeybindsContent = love.filesystem.read("keybinds.json")
        else
            originalKeybindsContent = nil
        end

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.playSfx = function() end
        _G.playInterfaceSfx = function() end
        _G.BuildController.start = false
        _G.paused = false

        _G.MissionController = MissionController
        _G.WaveController = WaveController
        _G.TimeController = TimeController
        _G.SiegeHudOverlay = SiegeHudOverlay

        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.MissionController:initialize()
        SiegeHudOverlay.reset()
        KeybindManager:initialize()
    end)

    after_each(function()
        if hadOriginalKeybinds and originalKeybindsContent ~= nil then
            love.filesystem.write("keybinds.json", originalKeybindsContent)
        else
            love.filesystem.remove("keybinds.json")
        end
        KeybindManager:initialize()

        SiegeHudOverlay.reset()
        _G.BuildController.start = savedBuildStart
        _G.playSfx = savedPlaySfx
        _G.playInterfaceSfx = savedPlayInterfaceSfx
        _G.loaded = savedLoaded
        _G.paused = savedPaused
        _G.MissionController = savedMissionController
        _G.WaveController = savedWaveController
        _G.TimeController = savedTimeController
        _G.SiegeHudOverlay = savedSiegeHudOverlay
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
    end)

    describe("Keybind and localization registration", function()
        it("registers CenterViewToRaid bound to space in KeyEvents and KeybindManager", function()
            assert.are.equal("CenterViewToRaid", KeyEvents.CenterViewToRaid)
            assert.are.equal(KeyEvents.CenterViewToRaid, KeybindManager:getEventForKeypress("space"))
            local defaults = KeybindManager:getDefaultKeybinds()
            assert.are.same({ "space" }, defaults[KeyEvents.CenterViewToRaid])

            local partial = { [KeyEvents.CamUp] = { "w" } }
            love.filesystem.write("keybinds.json", json.encode(partial))
            KeybindManager:loadKeybinds()
            assert.are.equal(KeyEvents.CenterViewToRaid, KeybindManager:getEventForKeypress("space"))
        end)

        it("loads ui.siege localization strings cleanly", function()
            LanguageController:initialize()
            local siege = LanguageController.lines
                and LanguageController.lines.ui
                and LanguageController.lines.ui.siege
            assert.is_table(siege)
            assert.are.equal("Siege Watch", siege.defaultTitle)
            assert.are.equal("Wave %d / %d", siege.waveProgress)
            assert.are.equal("All Waves Cleared", siege.allWavesCleared)
            assert.are.equal("Raider Wave #%d", siege.endlessWave)
            assert.are.equal("Next assault: %s (%s)", siege.nextAssault)
            assert.are.equal("Raiders active: %d", siege.activeRaiders)
            assert.are.equal("Scouts: %s from the %s! (%ds)", siege.scoutsWarning)
            assert.are.equal("RAID: %s attacking from the %s!", siege.raidActive)
            assert.are.equal("Snap Camera (Space)", siege.snapCamera)
        end)
    end)

    describe("Visibility across Peaceful Freebuild, Economic, Military, and Endless Raider modes", function()
        it("remains hidden in Peaceful Freebuild and invisible to mousepressed", function()
            _G.state.missionNr = nil
            local vm = SiegeHudOverlay.buildViewModel()
            assert.is_false(SiegeHudOverlay.shouldDisplay(vm))
            assert.is_false(SiegeHudOverlay.isActive())

            local layout = SiegeHudOverlay.computeLayout(1280, 720, vm)
            assert.is_false(layout.visible)
            assert.is_nil(layout.panelBounds)
            assert.is_false(SiegeHudOverlay.mousepressed(1280 - 100, 120, 1))
        end)

        it("displays Economic mission objectives and remaining time cleanly", function()
            _G.state.missionNr = "mission1"
            MissionController:setMissionState("mission1")
            MissionController:Display()

            assert.is_true(SiegeHudOverlay.isActive())
            local vm = SiegeHudOverlay.buildViewModel()
            assert.is_true(SiegeHudOverlay.shouldDisplay(vm))
            assert.are.equal("Timber and Stone", vm.title)
            assert.is_false(vm.showWaveSection)
            assert.is_true(vm.showObjectivesSection)
            assert.are.equal(3, #vm.goals)
            assert.are.equal("Time Remaining: 5 yr", vm.deadlineText)
        end)

        it("displays wave progress, endless Freebuild raiders, and active raid status", function()
            local endlessVm = SiegeHudOverlay.buildViewModel({
                waveController = {
                    missionElapsed = 10,
                    getHudStatus = function()
                        return {
                            totalWaves = 0,
                            spawnedWavesCount = 0,
                            pendingWavesCount = 1,
                            activeRaiderCount = 0,
                            nextWaveEta = 120,
                            nextWaveDirection = "east",
                            nextWaveLordId = "lady_seraphina",
                            isEndless = true,
                            stopped = false,
                        }
                    end,
                },
            })
            assert.is_true(SiegeHudOverlay.shouldDisplay(endlessVm))
            assert.are.equal("Siege Watch", endlessVm.title)
            assert.are.equal("Raider Wave #1", endlessVm.waveText)
            assert.are.equal("Next assault: 02:00 (East)", endlessVm.nextAssaultText)
            assert.are.equal("Raiders active: 0", endlessVm.raidersText)
        end)
    end)

    describe("Layout geometry & DiplomacyController clearance", function()
        it("never overlaps DiplomacyController at 1280x720 or 1920x1080 (expanded or collapsed)", function()
            _G.state.missionNr = "mission1"
            MissionController:setMissionState("mission1")
            MissionController:Display()
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                },
            })
            WaveController:update(35)

            local vm = SiegeHudOverlay.buildViewModel()
            for _, res in ipairs({ { 1280, 720 }, { 1920, 1080 } }) do
                local screenW, screenH = res[1], res[2]
                local diploRect = { x = screenW - 376, y = 16, w = 360, h = 84 }

                local expanded = SiegeHudOverlay.computeLayout(screenW, screenH, vm, false)
                assert.is_true(expanded.visible)
                assert.are.equal(screenW - 326, expanded.panelBounds.x)
                assert.are.equal(112, expanded.panelBounds.y)
                assert.are.equal(310, expanded.panelBounds.w)
                assert.is_true(expanded.panelBounds.y >= diploRect.y + diploRect.h + 12)
                assert.is_false(rectsOverlap(expanded.panelBounds, diploRect))
                assert.is_not_nil(expanded.collapseHitbox)
                assert.are.equal(22, expanded.collapseHitbox.w)
                assert.are.equal(22, expanded.collapseHitbox.h)
                assert.is_not_nil(expanded.alertSnapHitbox)

                local collapsed = SiegeHudOverlay.computeLayout(screenW, screenH, vm, true)
                assert.is_true(collapsed.visible)
                assert.are.equal(SiegeHudOverlay.HEADER_HEIGHT, collapsed.panelBounds.h)
                assert.is_true(collapsed.panelBounds.h < expanded.panelBounds.h)
                assert.is_false(rectsOverlap(collapsed.panelBounds, diploRect))
                assert.is_nil(collapsed.alertSnapHitbox)
            end
        end)

        it("toggles compact height via collapse button click and consumes clicks inside panelBounds", function()
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                },
            })
            WaveController:update(35)

            local layout = SiegeHudOverlay.refreshLayout(1280, 720)
            local expandedH = layout.panelBounds.h
            assert.is_true(expandedH > SiegeHudOverlay.HEADER_HEIGHT)
            assert.is_not_nil(SiegeHudOverlay.alertSnapHitbox)

            local ch = SiegeHudOverlay.collapseHitbox
            assert.is_true(SiegeHudOverlay.mousepressed(ch.x + 5, ch.y + 5, 1))
            assert.is_true(SiegeHudOverlay.isCollapsed())
            assert.are.equal(SiegeHudOverlay.HEADER_HEIGHT, SiegeHudOverlay.panelBounds.h)
            assert.is_nil(SiegeHudOverlay.alertSnapHitbox)

            -- Inside collapsed panel still consumes click; outside returns false
            assert.is_true(SiegeHudOverlay.mousepressed(SiegeHudOverlay.panelBounds.x + 20, SiegeHudOverlay.panelBounds.y + 10, 1))
            assert.is_false(SiegeHudOverlay.mousepressed(10, 10, 1))

            -- Expand again
            ch = SiegeHudOverlay.collapseHitbox
            assert.is_true(SiegeHudOverlay.mousepressed(ch.x + 5, ch.y + 5, 1))
            assert.is_false(SiegeHudOverlay.isCollapsed())
            assert.are.equal(expandedH, SiegeHudOverlay.panelBounds.h)
        end)
    end)

    describe("25s directional scout banner and wave progression", function()
        it("shows approaching scouts at T-25s, arrived raid for 10s, and clears after 10s", function()
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                },
                {
                    triggerTime = 180,
                    spawnEdge = "east",
                    lordId = "lady_seraphina",
                    units = { { type = "Archer", count = 2 } },
                },
            })

            WaveController:update(34)
            local vm34 = SiegeHudOverlay.buildViewModel()
            assert.is_nil(vm34.alert)
            assert.are.equal("Wave 1 / 2", vm34.waveText)
            assert.are.equal("Next assault: 00:26 (North)", vm34.nextAssaultText)

            WaveController:update(1) -- t = 35 (25s lead)
            local vm35 = SiegeHudOverlay.buildViewModel()
            assert.is_not_nil(vm35.alert)
            assert.are.equal("approaching", vm35.alert.kind)
            assert.are.equal("Scouts: Baron Rickard from the NORTH! (25s)", vm35.alert.text)
            assert.are.same(AILordProfiles.getProfile("baron_rickard").color, vm35.alert.color)

            WaveController:update(25) -- t = 60 (wave 1 spawns)
            local vm60 = SiegeHudOverlay.buildViewModel()
            assert.is_not_nil(vm60.alert)
            assert.are.equal("arrived", vm60.alert.kind)
            assert.are.equal("RAID: Baron Rickard attacking from the NORTH!", vm60.alert.text)
            assert.are.equal(2, vm60.activeRaiderCount)
            assert.are.equal("Wave 1 / 2", vm60.waveText)
            assert.are.equal("Raiders active: 2", vm60.raidersText)

            WaveController:update(10.1) -- t = 70.1 (>10s after spawn)
            local vm70 = SiegeHudOverlay.buildViewModel()
            assert.is_nil(vm70.alert)
            assert.are.equal(2, vm70.activeRaiderCount)

            -- Clear wave 1 raiders (copying list since OnUnitKilled removes elements during iteration)
            while #WaveController.activeRaiders > 0 do
                WaveController.activeRaiders[#WaveController.activeRaiders]:die()
            end
            WaveController:cleanupActiveRaiders()
            local vmBetween = SiegeHudOverlay.buildViewModel()
            assert.are.equal("Wave 2 / 2", vmBetween.waveText)
            assert.are.equal(0, vmBetween.activeRaiderCount)

            -- Spawn and clear wave 2
            WaveController:update(120)
            while #WaveController.activeRaiders > 0 do
                WaveController.activeRaiders[#WaveController.activeRaiders]:die()
            end
            WaveController:cleanupActiveRaiders()
            local vmDone = SiegeHudOverlay.buildViewModel()
            assert.is_true(vmDone.allWavesCleared)
            assert.are.equal("All Waves Cleared", vmDone.waveText)
        end)
    end)

    describe("Snap camera priority, click hitbox, and Space hotkey", function()
        it("returns false when no raid target exists", function()
            local ok = SiegeHudOverlay.snapCameraToRaid()
            assert.is_false(ok)
        end)

        it("prioritizes approaching anchor, then alive activeRaiders, then lastSpawned", function()
            local expectedApproachX, expectedApproachY = _G.IsoToScreenX(5, 2), _G.IsoToScreenY(5, 2)
            local expectedRaiderX, expectedRaiderY = _G.IsoToScreenX(44, 33), _G.IsoToScreenY(44, 33)
            local expectedLastX, expectedLastY = _G.IsoToScreenX(90, 60), _G.IsoToScreenY(90, 60)

            local fakeWc = {
                approachingInfo = { anchorGX = 5, anchorGY = 2 },
                activeRaiders = {
                    { gx = 12, gy = 12, health = 0, isDead = true },
                    { gx = 44, gy = 33, health = 80 },
                },
                lastSpawnedInfo = { anchorGX = 90, anchorGY = 60 },
            }

            local ok1, gx1, gy1 = SiegeHudOverlay.snapCameraToRaid({ waveController = fakeWc })
            assert.is_true(ok1)
            assert.are.equal(5, gx1)
            assert.are.equal(2, gy1)
            assert.are.equal(expectedApproachX, _G.state.viewXview)
            assert.are.equal(expectedApproachY, _G.state.viewYview)

            fakeWc.approachingInfo = nil
            local ok2, gx2, gy2 = SiegeHudOverlay.snapCameraToRaid({ waveController = fakeWc })
            assert.is_true(ok2)
            assert.are.equal(44, gx2)
            assert.are.equal(33, gy2)
            assert.are.equal(expectedRaiderX, _G.state.viewXview)
            assert.are.equal(expectedRaiderY, _G.state.viewYview)

            fakeWc.activeRaiders[2].health = 0
            local ok3, gx3, gy3 = SiegeHudOverlay.snapCameraToRaid({ waveController = fakeWc })
            assert.is_true(ok3)
            assert.are.equal(90, gx3)
            assert.are.equal(60, gy3)
            assert.are.equal(expectedLastX, _G.state.viewXview)
            assert.are.equal(expectedLastY, _G.state.viewYview)
        end)

        it("centers camera when clicking alertSnapHitbox or pressing Space in states/game.lua", function()
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = { gx = 18, gy = 4 },
                    lordId = "duke_aldric",
                    units = { { type = "Spearman", count = 2 } },
                },
            })
            WaveController:update(35)

            local layout = SiegeHudOverlay.refreshLayout(1280, 720)
            local sb = layout.alertSnapHitbox
            assert.is_not_nil(sb)

            _G.state.viewXview = 0
            _G.state.viewYview = 0
            assert.is_true(SiegeHudOverlay.mousepressed(sb.x + 10, sb.y + 8, 1))
            assert.are.equal(_G.IsoToScreenX(18, 4), _G.state.viewXview)
            assert.are.equal(_G.IsoToScreenY(18, 4), _G.state.viewYview)

            local okGame, game = pcall(require, "states.game")
            assert.is_true(okGame, tostring(game))
            _G.loaded = true
            _G.state.viewXview = -999
            _G.state.viewYview = -999
            game:keypressed("space", "space", false)
            assert.are.equal(_G.IsoToScreenX(18, 4), _G.state.viewXview)
            assert.are.equal(_G.IsoToScreenY(18, 4), _G.state.viewYview)

            _G.state.viewXview = -555
            _G.state.viewYview = -555
            game:mousepressed(sb.x + 10, sb.y + 8, 1)
            assert.are.equal(_G.IsoToScreenX(18, 4), _G.state.viewXview)
            assert.are.equal(_G.IsoToScreenY(18, 4), _G.state.viewYview)
        end)
    end)

    describe("GameContext and misc.lua integration", function()
        it("registers SiegeHudOverlay in GameContext.CONTROLLER_MANIFEST with game-only mode", function()
            local found = nil
            for _, entry in ipairs(GameContext.CONTROLLER_MANIFEST) do
                if entry.key == "SiegeHudOverlay" then
                    found = entry
                    break
                end
            end
            assert.is_not_nil(found)
            assert.are.equal("game", found.mode)
            assert.are.equal("SiegeHudOverlay", found.globalKey)

            SiegeHudOverlay.setCollapsed(true)
            local gameCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            gameCtx:bootstrapControllers({
                mode = "game",
                manifest = { found },
            })
            assert.are.equal(SiegeHudOverlay, gameCtx:get("SiegeHudOverlay"))
            assert.is_false(SiegeHudOverlay.isCollapsed())

            local testCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            testCtx:bootstrapControllers({
                mode = "test",
                manifest = { found },
            })
            assert.is_nil(testCtx:get("SiegeHudOverlay"))
        end)

        it("suppresses raw misc.lua goalsList drawing whenever SiegeHudOverlay is active", function()
            local misc = require("misc")
            local printed = {}
            local origPrint = love.graphics.print
            local origSpeed = _G.speedModifier
            local origTimeCtrl = _G.TimeController
            love.graphics.print = function(text)
                printed[#printed + 1] = tostring(text)
            end
            _G.speedModifier = 1
            _G.TimeController = nil

            MissionController.goalsList = "Tasks:\nRaw Legacy Goal"
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    units = { { type = "Spearman", count = 1 } },
                },
            })
            assert.is_true(SiegeHudOverlay.isActive())

            local okActive, errActive = pcall(misc.draw)
            assert.is_true(okActive, tostring(errActive))
            for _, txt in ipairs(printed) do
                assert.is_nil(txt:find("Raw Legacy Goal", 1, true))
            end

            -- When SiegeHudOverlay is inactive, misc.lua fallback remains intact
            printed = {}
            WaveController:initialize()
            assert.is_false(SiegeHudOverlay.isActive())
            local okInactive, errInactive = pcall(misc.draw)
            assert.is_true(okInactive, tostring(errInactive))
            local sawFallback = false
            for _, txt in ipairs(printed) do
                if txt:find("Raw Legacy Goal", 1, true) then
                    sawFallback = true
                end
            end
            assert.is_true(sawFallback)

            love.graphics.print = origPrint
            _G.speedModifier = origSpeed
            _G.TimeController = origTimeCtrl
        end)

        it("renders expanded and collapsed states cleanly via SiegeHudOverlay.draw()", function()
            _G.state.missionNr = "mission1"
            MissionController:setMissionState("mission1")
            MissionController:Display()
            WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                },
            })
            WaveController:update(35)

            local origTestMode = _G.testMode
            local origSetColor = love.graphics.setColor
            local origRect = love.graphics.rectangle
            local origSetLineWidth = love.graphics.setLineWidth
            local origLine = love.graphics.line
            local origPrint = love.graphics.print
            local origPrintf = love.graphics.printf
            local drawTexts = {}

            love.graphics.setColor = function() end
            love.graphics.rectangle = function() end
            love.graphics.setLineWidth = function() end
            love.graphics.line = function() end
            love.graphics.print = function(text)
                drawTexts[#drawTexts + 1] = tostring(text)
            end
            love.graphics.printf = function(text)
                drawTexts[#drawTexts + 1] = tostring(text)
            end
            _G.testMode = false

            local okExpanded, errExpanded = pcall(SiegeHudOverlay.draw)
            SiegeHudOverlay.setCollapsed(true)
            local okCollapsed, errCollapsed = pcall(SiegeHudOverlay.draw)

            _G.testMode = origTestMode
            love.graphics.setColor = origSetColor
            love.graphics.rectangle = origRect
            love.graphics.setLineWidth = origSetLineWidth
            love.graphics.line = origLine
            love.graphics.print = origPrint
            love.graphics.printf = origPrintf

            assert.is_true(okExpanded, tostring(errExpanded))
            assert.is_true(okCollapsed, tostring(errCollapsed))
            assert.is_true(#drawTexts > 5)
        end)
    end)
end)
