local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local Object = require("objects.Object")
local State = require("objects.State")
local Campfire = require("objects.Structures.Campfire")
local UnitStats = require("objects.Combat.UnitStats")
local WaveController = require("objects.Controllers.WaveController")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local MissionController = require("objects.Controllers.MissionController")
local TimeController = require("objects.Controllers.TimeController")
local LanguageController = require("objects.Controllers.LanguageController")
local SiegeHudOverlay = require("states.ui.siege.siege_hud_overlay")
local loveframes = require("libraries.loveframes")

local function rectsOverlap(a, bRect)
    return a.x < (bRect.x + bRect.width)
        and (a.x + a.width) > bRect.x
        and a.y < (bRect.y + bRect.height)
        and (a.y + a.height) > bRect.y
end

local function sumWaveUnits(wave)
    local total = 0
    for _, spec in ipairs(wave.units or {}) do
        total = total + (spec.count or 0)
    end
    return total
end

local function sumSiegeUnits(wave)
    local total = 0
    for _, spec in ipairs(wave.units or {}) do
        local stats = UnitStats.get(spec.type)
        if stats and stats.isSiege == true then
            total = total + (spec.count or 0)
        end
    end
    return total
end

describe("Phase 6: Endless Raider Generator & Freebuild Rival Raiders Mode", function()
    local savedState
    local savedWaveController
    local savedDiplomacyController
    local savedMissionController
    local savedTimeController
    local savedBuildStart
    local savedPlaySfx
    local savedPlaySpeech
    local savedDt
    local savedCampfire
    local savedSpawnX
    local savedSpawnY
    local savedUiState
    local freebuildWindow

    before_each(function()
        savedState = _G.state
        savedWaveController = _G.WaveController
        savedDiplomacyController = _G.DiplomacyController
        savedMissionController = _G.MissionController
        savedTimeController = _G.TimeController
        savedBuildStart = _G.BuildController.start
        savedPlaySfx = _G.playSfx
        savedPlaySpeech = _G.playSpeech
        savedDt = _G.dt
        savedCampfire = _G.campfire
        savedSpawnX = _G.spawnPointX
        savedSpawnY = _G.spawnPointY
        savedUiState = loveframes.GetState()

        LanguageController:initialize()

        -- Guard against earlier specs (economy_wiring_agronomy_spec / polish_pass_2_spec)
        -- assigning Object.deserialize instead of Object.static.deserialize, which via
        -- middleclass propagates into subclass __instanceDict and shadows Unit.static.deserialize.
        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.playSpeech = function() end
        _G.BuildController.start = false

        _G.WaveController = WaveController
        _G.DiplomacyController = DiplomacyController
        _G.MissionController = MissionController
        _G.TimeController = TimeController

        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.MissionController:initialize()
        _G.DiplomacyController:clear()
        _G.DiplomacyController:initialize()
        SiegeHudOverlay.reset()

        freebuildWindow = require("states.ui.freebuild.window")
        freebuildWindow.resetRaidSelection()
    end)

    after_each(function()
        _G.DiplomacyController:clear()
        _G.BuildController.start = savedBuildStart
        _G.WaveController = savedWaveController
        _G.DiplomacyController = savedDiplomacyController
        _G.MissionController = savedMissionController
        _G.TimeController = savedTimeController
        _G.playSfx = savedPlaySfx
        _G.playSpeech = savedPlaySpeech
        _G.dt = savedDt
        _G.campfire = savedCampfire
        _G.spawnPointX = savedSpawnX
        _G.spawnPointY = savedSpawnY
        loveframes.SetState(savedUiState)
        if freebuildWindow then
            freebuildWindow.resetRaidSelection()
        end
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
    end)

    describe("Localization, frame geometry, and Freebuild UI controls", function()
        it("loads ui.freebuild Raider and Intensity localization strings", function()
            local fb = LanguageController.lines
                and LanguageController.lines.ui
                and LanguageController.lines.ui.freebuild
            assert.is_table(fb)
            assert.are.equal("Rival Raiders: Peaceful", fb.raidersPeaceful)
            assert.are.equal("Raiders: %s", fb.raidersFormat)
            assert.are.equal("All Lords (Rotating)", fb.raidersRotating)
            assert.are.equal("Intensity: %s", fb.intensityFormat)
            assert.are.equal("Light", fb.intensityLight)
            assert.are.equal("Standard", fb.intensityStandard)
            assert.are.equal("Relentless", fb.intensityRelentless)
        end)

        it("places frRaidLord and frRaidIntensity cleanly in the band between frMapPreview and frDescription", function()
            local frames = freebuildWindow.frames
            assert.is_table(frames)
            assert.is_table(frames.frRaidLord)
            assert.is_table(frames.frRaidIntensity)
            assert.are.equal(frames.frStart, freebuildWindow.frStart)

            assert.is_false(rectsOverlap(frames.frRaidLord, frames.frRaidIntensity))
            assert.is_false(rectsOverlap(frames.frRaidLord, frames.frMapPreview))
            assert.is_false(rectsOverlap(frames.frRaidLord, frames.frDescription))
            assert.is_false(rectsOverlap(frames.frRaidLord, frames.frList))
            assert.is_false(rectsOverlap(frames.frRaidIntensity, frames.frMapPreview))
            assert.is_false(rectsOverlap(frames.frRaidIntensity, frames.frDescription))
            assert.is_false(rectsOverlap(frames.frRaidIntensity, frames.frStart))

            assert.is_true(frames.frRaidLord.y > frames.frMapPreview.y + frames.frMapPreview.height)
            assert.is_true(frames.frRaidLord.y + frames.frRaidLord.height < frames.frDescription.y)
            assert.is_true(frames.frRaidIntensity.x + frames.frRaidIntensity.width <= frames.frWindow.x + frames.frWindow.width)
        end)

        it("cycles Rival Raiders and Intensity selectors and passes freebuildRaidConfig on Start", function()
            assert.are.equal("Rival Raiders: Peaceful", freebuildWindow.raidLordButton:GetText())
            assert.are.equal("Intensity: Standard", freebuildWindow.raidIntensityButton:GetText())
            assert.is_false(freebuildWindow.raidIntensityButton:GetEnabled())

            -- Intensity button must ignore clicks while Peaceful is active
            freebuildWindow.raidIntensityButton:OnClick()
            assert.are.equal("Intensity: Standard", freebuildWindow.raidIntensityButton:GetText())

            local expectedLordSequence = {
                { mode = "baron_rickard", label = "Raiders: Baron Rickard", enabled = true },
                { mode = "lady_seraphina", label = "Raiders: Lady Seraphina", enabled = true },
                { mode = "duke_aldric", label = "Raiders: Duke Aldric", enabled = true },
                { mode = "lord_malcor", label = "Raiders: Lord Malcor", enabled = true },
                { mode = "rotating", label = "Raiders: All Lords (Rotating)", enabled = true },
                { mode = "peaceful", label = "Rival Raiders: Peaceful", enabled = false },
            }
            for _, step in ipairs(expectedLordSequence) do
                freebuildWindow.raidLordButton:OnClick()
                local cfg = freebuildWindow.getRaidConfig()
                assert.are.equal(step.mode, cfg.lordMode)
                assert.are.equal(step.label, freebuildWindow.raidLordButton:GetText())
                assert.are.equal(step.enabled, freebuildWindow.raidIntensityButton:GetEnabled())
            end

            -- Select a rival lord and cycle intensity Light -> Standard -> Relentless -> Light
            freebuildWindow.raidLordButton:OnClick()
            assert.are.equal("baron_rickard", freebuildWindow.getRaidConfig().lordMode)
            freebuildWindow.raidIntensityButton:OnClick()
            assert.are.equal("relentless", freebuildWindow.getRaidConfig().intensity)
            assert.are.equal("Intensity: Relentless", freebuildWindow.raidIntensityButton:GetText())
            freebuildWindow.raidIntensityButton:OnClick()
            assert.are.equal("light", freebuildWindow.getRaidConfig().intensity)
            assert.are.equal("Intensity: Light", freebuildWindow.raidIntensityButton:GetText())
            freebuildWindow.raidIntensityButton:OnClick()
            assert.are.equal("standard", freebuildWindow.getRaidConfig().intensity)
            assert.are.equal("Intensity: Standard", freebuildWindow.raidIntensityButton:GetText())

            -- Verify buttonStart.OnClick attaches freebuildRaidConfig for Raider mode and nil for Peaceful
            local Gamestate = require("libraries.gamestate")
            local savedSwitch = Gamestate.switch
            local switchedArgs = {}
            Gamestate.switch = function(...)
                switchedArgs[#switchedArgs + 1] = { ... }
            end

            local ok, err = pcall(function()
                freebuildWindow.mapList[1]:onClick()
                freebuildWindow.setRaidLord("lord_malcor")
                freebuildWindow.setRaidIntensity("relentless")
                freebuildWindow.buttonStart:OnClick()

                assert.are.equal(1, #switchedArgs)
                assert.are.equal("map_Fernhaven", switchedArgs[1][2])
                assert.is_table(_G.state.freebuildRaidConfig)
                assert.is_true(_G.state.freebuildRaidConfig.enabled)
                assert.are.equal("lord_malcor", _G.state.freebuildRaidConfig.lordMode)
                assert.are.equal("relentless", _G.state.freebuildRaidConfig.intensity)

                freebuildWindow.setRaidLord("peaceful")
                freebuildWindow.buttonStart:OnClick()
                assert.is_nil(_G.state.freebuildRaidConfig)
            end)

            Gamestate.switch = savedSwitch
            assert.is_true(ok, err)
        end)
    end)

    describe("Peaceful vs Endless Raider generation & pacing", function()
        it("spawns 0 waves in Peaceful Freebuild and rejects invalid endless configs", function()
            assert.is_false(_G.WaveController:configureEndlessRaids(nil))
            assert.is_false(_G.WaveController:configureEndlessRaids({ enabled = false, lordMode = "baron_rickard" }))
            assert.is_false(_G.WaveController:configureEndlessRaids({ enabled = true, lordMode = "peaceful" }))
            assert.is_false(_G.WaveController:configureEndlessRaids({ enabled = true, lordMode = "unknown_lord" }))

            for _ = 1, 300 do
                _G.state.gameTime = (_G.state.gameTime or 0) + 1
                _G.WaveController:update(1.0)
            end

            assert.are.equal(0, _G.WaveController.spawnedWavesCount)
            assert.are.equal(0, _G.WaveController:getActiveRaiderCount())
            assert.is_false(_G.WaveController:getHudStatus().isEndless)
            assert.is_false(SiegeHudOverlay.isActive())
        end)

        it("triggers Light (240/180), Standard (150/120), and Relentless (90/75) waves at exact intervals", function()
            local expectedTimings = {
                { intensity = "light", grace = 240, interval = 180 },
                { intensity = "standard", grace = 150, interval = 120 },
                { intensity = "relentless", grace = 90, interval = 75 },
            }

            for _, spec in ipairs(expectedTimings) do
                local spawned = {}
                local approaching = {}
                local onSpawn = function(wave, units)
                    spawned[#spawned + 1] = { wave = wave, count = #units }
                end
                local onApproach = function(wave, info)
                    approaching[#approaching + 1] = {
                        wave = wave,
                        direction = info and info.direction,
                        leadSeconds = info and info.leadSeconds,
                    }
                end
                _G.bus.on(Events.OnWaveSpawned, onSpawn)
                _G.bus.on(Events.OnWaveApproaching, onApproach)

                local ok, err = pcall(function()
                    _G.state.gameTime = 0
                    assert.is_true(_G.WaveController:configureEndlessRaids({
                        enabled = true,
                        lordMode = "baron_rickard",
                        intensity = spec.intensity,
                    }))

                    local hud0 = _G.WaveController:getHudStatus()
                    assert.is_true(hud0.isEndless)
                    assert.are.equal(1, hud0.endlessWaveNumber)
                    assert.are.equal(spec.grace, hud0.nextWaveEta)
                    assert.is_true(SiegeHudOverlay.isActive())

                    -- Pre-placement hold must not advance endless timers
                    _G.BuildController.start = true
                    for s = 1, 30 do
                        _G.state.gameTime = s
                        _G.WaveController:update(1.0)
                    end
                    assert.are.equal(0, _G.WaveController.missionElapsed)
                    assert.are.equal(0, #spawned)
                    _G.BuildController.start = false

                    -- Advance up to 1s before Wave 1 graceSeconds
                    for s = 1, spec.grace - 1 do
                        _G.state.gameTime = 30 + s
                        _G.WaveController:update(1.0)
                    end
                    assert.are.equal(0, #spawned)
                    assert.are.equal(1, #approaching)
                    assert.are.equal(25, approaching[1].leadSeconds)

                    -- Exact Wave 1 spawn tick
                    _G.state.gameTime = 30 + spec.grace
                    _G.WaveController:update(1.0)
                    assert.are.equal(1, #spawned)
                    assert.are.equal(spec.grace, spawned[1].wave.triggerTime)
                    assert.are.equal(1, _G.WaveController.spawnedWavesCount)
                    assert.are.equal(1, #_G.WaveController.waves)
                    assert.are.equal(spec.grace + spec.interval, _G.WaveController.waves[1].triggerTime)
                    assert.is_false(_G.WaveController:allWavesCleared())

                    -- Advance across intervalSeconds - 1s: Wave 2 scout fires, Wave 2 not yet spawned
                    for s = 1, spec.interval - 1 do
                        _G.state.gameTime = 30 + spec.grace + s
                        _G.WaveController:update(1.0)
                    end
                    assert.are.equal(1, #spawned)
                    assert.are.equal(2, #approaching)

                    -- Exact Wave 2 spawn tick
                    _G.state.gameTime = 30 + spec.grace + spec.interval
                    _G.WaveController:update(1.0)
                    assert.are.equal(2, #spawned)
                    assert.are.equal(spec.grace + spec.interval, spawned[2].wave.triggerTime)
                    assert.are.equal(spec.grace + 2 * spec.interval, _G.WaveController.waves[1].triggerTime)
                end)

                _G.bus.off(Events.OnWaveSpawned, onSpawn)
                _G.bus.off(Events.OnWaveApproaching, onApproach)
                assert.is_true(ok, err)
            end
        end)

        it("enforces 14 / 20 / 28 unit caps and siege gating through Wave #25 across all lords", function()
            local presets = WaveController.class.static.ENDLESS_INTENSITIES
            local lords = { "baron_rickard", "lady_seraphina", "duke_aldric", "lord_malcor", "rotating" }

            for intensityKey, preset in pairs(presets) do
                for _, lordMode in ipairs(lords) do
                    for waveNum = 1, 25 do
                        local wave = _G.WaveController:buildEndlessWave(waveNum, {
                            lordMode = lordMode,
                            intensity = intensityKey,
                        })
                        local total = sumWaveUnits(wave)
                        local siegeCount = sumSiegeUnits(wave)
                        assert.is_true(total >= 1, string.format("%s/%s wave %d empty", intensityKey, lordMode, waveNum))
                        assert.is_true(total <= preset.maxUnits,
                            string.format("%s/%s wave %d exceeded cap: %d > %d",
                                intensityKey, lordMode, waveNum, total, preset.maxUnits))
                        assert.is_true(total <= 28)

                        if waveNum < preset.siegeStartWave then
                            assert.are.equal(0, siegeCount,
                                string.format("%s/%s wave %d spawned early siege", intensityKey, lordMode, waveNum))
                        elseif waveNum < 5 then
                            assert.is_true(siegeCount <= 1)
                        elseif waveNum <= 8 then
                            assert.is_true(siegeCount <= 2)
                        else
                            assert.is_true(siegeCount <= 3)
                        end

                        for _, spec in ipairs(wave.units) do
                            assert.is_true(WaveController.isValidUnitType(spec.type))
                            assert.is_true(spec.count > 0)
                        end
                    end
                end
            end
        end)

        it("rotates lords and cardinal spawn edges deterministically in rotating mode and never sets allWavesCleared", function()
            assert.is_true(_G.WaveController:configureEndlessRaids({
                enabled = true,
                lordMode = "rotating",
                intensity = "standard",
            }))

            local expectedLords = {
                "baron_rickard",
                "lady_seraphina",
                "duke_aldric",
                "lord_malcor",
                "baron_rickard",
                "lady_seraphina",
                "duke_aldric",
                "lord_malcor",
            }
            local firstCycleEdges = {}

            for waveNum = 1, 8 do
                local wave = _G.WaveController:buildEndlessWave(waveNum, {
                    lordMode = "rotating",
                    intensity = "standard",
                })
                assert.are.equal(expectedLords[waveNum], wave.lordId)
                if waveNum <= 4 then
                    firstCycleEdges[wave.spawnEdge] = true
                end
            end
            assert.is_true(firstCycleEdges.north)
            assert.is_true(firstCycleEdges.east)
            assert.is_true(firstCycleEdges.south)
            assert.is_true(firstCycleEdges.west)

            -- Even with 0 active raiders, endless Freebuild never reports allWavesCleared()
            assert.are.equal(0, _G.WaveController:getActiveRaiderCount())
            assert.is_false(_G.WaveController:allWavesCleared())
            _G.MissionController.winOnAllWavesCleared = false
            _G.MissionController:Display()
            assert.is_false(_G.MissionController.youWin)
        end)
    end)

    describe("states/game.lua bootstrap & full State serialize/deserialize persistence", function()
        it("bootstraps endless raids in game.bootstrapFreebuildRaids and preserves config on map load", function()
            local game = require("states.game")

            -- Peaceful Freebuild does not activate endless mode
            _G.state.newGame = true
            _G.state.missionNr = nil
            _G.state.freebuildRaidConfig = nil
            assert.is_false(game.bootstrapFreebuildRaids())
            assert.is_false(_G.WaveController:getHudStatus().isEndless)

            -- Campaign mission ignores freebuildRaidConfig
            _G.state.missionNr = "military1"
            _G.state.freebuildRaidConfig = { enabled = true, lordMode = "lady_seraphina", intensity = "light" }
            assert.is_false(game.bootstrapFreebuildRaids())

            -- Freebuild with Rival Raiders activates endless mode + Diplomacy active lord
            _G.state.missionNr = nil
            _G.state.freebuildRaidConfig = { enabled = true, lordMode = "lady_seraphina", intensity = "relentless" }
            assert.is_true(game.bootstrapFreebuildRaids())
            assert.is_true(_G.WaveController:getHudStatus().isEndless)
            assert.are.equal("lady_seraphina", _G.DiplomacyController:getActiveLord().id)
            assert.are.equal(90, _G.WaveController:getHudStatus().nextWaveEta)

            -- Simulating map_Fernhaven load where map data has nil freebuildRaidConfig preserves chosen config
            _G.state.newGame = true
            local mapLikeData = _G.state:serialize()
            mapLikeData.freebuildRaidConfig = nil
            _G.state.freebuildRaidConfig = { enabled = true, lordMode = "duke_aldric", intensity = "light" }
            _G.state:deserialize(mapLikeData)
            assert.is_table(_G.state.freebuildRaidConfig)
            assert.are.equal("duke_aldric", _G.state.freebuildRaidConfig.lordMode)
            assert.are.equal("light", _G.state.freebuildRaidConfig.intensity)
        end)

        it("persists endless raid config, wave counters, and live raiders across full State bitser round-trip", function()
            _G.BuildController.start = false
            _G.spawnPointX, _G.spawnPointY = 15, 15
            _G.campfire = Campfire:new(15, 15)

            _G.state.newGame = true
            _G.state.missionNr = nil
            _G.state.freebuildRaidConfig = {
                enabled = true,
                lordMode = "rotating",
                intensity = "standard",
            }
            local game = require("states.game")
            assert.is_true(game.bootstrapFreebuildRaids())

            -- Advance to 150s so Wave #1 (Baron Rickard) spawns and Wave #2 (Lady Seraphina, t=270) queues
            for s = 1, 150 do
                _G.state.gameTime = s
                _G.WaveController:update(1.0)
            end
            local preSaveCount = _G.WaveController:getActiveRaiderCount()
            assert.is_true(preSaveCount > 0)
            assert.are.equal(1, _G.WaveController.spawnedWavesCount)
            assert.are.equal(1, #_G.WaveController.waves)
            assert.are.equal("lady_seraphina", _G.WaveController.waves[1].lordId)
            assert.are.equal(270, _G.WaveController.waves[1].triggerTime)

            local raw = _G.state:serialize()
            assert.are.equal(preSaveCount, #raw.waveController.activeRaiders)
            local roundTripped = bitser.loads(bitser.dumps(raw))
            assert.are.equal(preSaveCount, #roundTripped.waveController.activeRaiders)

            _G.state:destroy()
            _G.state = State:new()
            _G.state.newGame = false
            _G.state.Terrain:genTerrain(0, 0)
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            _G.WaveController = WaveController
            _G.WaveController:initialize()
            _G.DiplomacyController = DiplomacyController
            _G.DiplomacyController:clear()
            _G.DiplomacyController:initialize()

            _G.state:deserialize(roundTripped)

            assert.is_table(_G.state.freebuildRaidConfig)
            assert.is_true(_G.state.freebuildRaidConfig.enabled)
            assert.are.equal("rotating", _G.state.freebuildRaidConfig.lordMode)
            assert.are.equal("standard", _G.state.freebuildRaidConfig.intensity)

            local restoredHud = _G.WaveController:getHudStatus()
            assert.is_true(restoredHud.isEndless)
            assert.are.equal(1, restoredHud.spawnedWavesCount)
            assert.are.equal(1, restoredHud.pendingWavesCount)
            assert.are.equal(preSaveCount, restoredHud.activeRaiderCount)
            assert.are.equal(120, restoredHud.nextWaveEta)
            assert.are.equal("lady_seraphina", restoredHud.nextWaveLordId)

            -- Defeating Wave #1 raiders still leaves endless mode active
            while #_G.WaveController.activeRaiders > 0 do
                _G.WaveController.activeRaiders[1]:takeDamage(9999)
            end
            assert.are.equal(0, _G.WaveController:getActiveRaiderCount())
            assert.is_false(_G.WaveController:allWavesCleared())
            assert.are.equal(2, _G.WaveController:getHudStatus().endlessWaveNumber)

            -- Advance 120s more (to t=270): Wave #2 spawns and Wave #3 (Duke Aldric, t=390) queues
            for s = 151, 270 do
                _G.state.gameTime = s
                _G.WaveController:update(1.0)
            end
            assert.are.equal(2, _G.WaveController.spawnedWavesCount)
            assert.is_true(_G.WaveController:getActiveRaiderCount() > 0)
            assert.are.equal(1, #_G.WaveController.waves)
            assert.are.equal("duke_aldric", _G.WaveController.waves[1].lordId)
            assert.are.equal(390, _G.WaveController.waves[1].triggerTime)
            assert.are.equal(Factions.ENEMY, _G.WaveController.activeRaiders[1].faction)
        end)
    end)
end)
