local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local State = require("objects.State")
local WaveController = require("objects.Controllers.WaveController")
local ScribeController = require("objects.Controllers.ScribeController")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local TimeController = require("objects.Controllers.TimeController")

describe("Phase 1: post-placement wave clock, 25s scout telegraphing & advisor/lord alerts", function()
    local savedState
    local savedWaveController
    local savedScribeController
    local savedDiplomacyController
    local savedTimeController
    local savedBuildStart
    local savedPlaySfx
    local savedPlayInterfaceSfx
    local savedDt
    local approachingEvents
    local spawnedEvents
    local onApproaching
    local onSpawned

    before_each(function()
        savedState = _G.state
        savedWaveController = _G.WaveController
        savedScribeController = _G.ScribeController
        savedDiplomacyController = _G.DiplomacyController
        savedTimeController = _G.TimeController
        savedBuildStart = _G.BuildController.start
        savedPlaySfx = _G.playSfx
        savedPlayInterfaceSfx = _G.playInterfaceSfx
        savedDt = _G.dt

        _G.state = State:new()
        _G.state.Terrain:genTerrain(0, 0)
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.dt = 0.016
        _G.playSfx = function() end
        _G.BuildController.start = false

        _G.WaveController = WaveController
        _G.ScribeController = ScribeController
        _G.DiplomacyController = DiplomacyController
        _G.TimeController = TimeController

        _G.TimeController:initialize()
        _G.WaveController:initialize()
        _G.ScribeController:clear()
        _G.ScribeController:initialize()
        _G.DiplomacyController:clear()
        _G.DiplomacyController:initialize()

        approachingEvents = {}
        spawnedEvents = {}
        onApproaching = function(wave, info)
            approachingEvents[#approachingEvents + 1] = { wave = wave, info = info }
        end
        onSpawned = function(wave, units, msg)
            spawnedEvents[#spawnedEvents + 1] = { wave = wave, units = units, msg = msg }
        end
        _G.bus.on(Events.OnWaveApproaching, onApproaching)
        _G.bus.on(Events.OnWaveSpawned, onSpawned)
    end)

    after_each(function()
        _G.bus.off(Events.OnWaveApproaching, onApproaching)
        _G.bus.off(Events.OnWaveSpawned, onSpawned)

        _G.ScribeController:clear()
        _G.DiplomacyController:clear()
        _G.BuildController.start = savedBuildStart
        _G.WaveController = savedWaveController
        _G.ScribeController = savedScribeController
        _G.DiplomacyController = savedDiplomacyController
        _G.TimeController = savedTimeController
        _G.playSfx = savedPlaySfx
        _G.playInterfaceSfx = savedPlayInterfaceSfx
        _G.dt = savedDt
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
    end)

    describe("Events enum", function()
        it("defines OnWaveApproaching = 33 while preserving existing event IDs", function()
            assert.are.equal(33, Events.OnWaveApproaching)
            assert.are.equal(26, Events.OnWaveSpawned)
            assert.are.equal(31, Events.OnSeasonChanged)
            assert.are.equal(32, Events.OnWeatherShock)
            assert.are.equal(31, Events.season_changed)
            assert.are.equal(32, Events.weather_shock)
        end)
    end)

    describe("post-placement wave clock", function()
        it("does not consume triggerTime during 45s of BuildController.start == true pre-placement gameTime", function()
            _G.BuildController.start = true
            _G.WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "north",
                    lordId = "baron_rickard",
                    units = { { type = "Spearman", count = 2 } },
                    message = "Wave 1",
                },
            })

            -- Simulate 45 seconds of pre-placement inspection / building placement
            for sec = 1, 45 do
                _G.state.gameTime = sec
                _G.WaveController:update(1.0)
            end
            assert.are.equal(0, _G.WaveController.missionElapsed)
            assert.are.equal(0, #approachingEvents)
            assert.are.equal(0, #spawnedEvents)
            local hudPre = _G.WaveController:getHudStatus()
            assert.are.equal(60, hudPre.nextWaveEta)
            assert.is_nil(hudPre.approaching)

            -- Player finishes placing Granary: BuildController.start flips false at gameTime = 45
            _G.BuildController.start = false

            -- 34s post-placement (total gameTime = 79): eta = 26s > 25s, no scout warning yet
            for i = 1, 34 do
                _G.state.gameTime = 45 + i
                _G.WaveController:update(1.0)
            end
            assert.are.equal(34, _G.WaveController.missionElapsed)
            assert.are.equal(0, #approachingEvents)
            assert.are.equal(0, #spawnedEvents)

            -- 35s post-placement (T - 25s, total gameTime = 80): scout warning fires once
            _G.state.gameTime = 80
            _G.WaveController:update(1.0)
            assert.are.equal(1, #approachingEvents)
            assert.are.equal(25, approachingEvents[1].info.leadSeconds)
            assert.are.equal("north", approachingEvents[1].info.direction)
            assert.are.equal(0, #spawnedEvents)

            -- Advance through 59s post-placement (total gameTime = 104): still pending, no duplicate scout event
            for i = 36, 59 do
                _G.state.gameTime = 45 + i
                _G.WaveController:update(1.0)
            end
            assert.are.equal(1, #approachingEvents)
            assert.are.equal(0, #spawnedEvents)
            local hudLate = _G.WaveController:getHudStatus()
            assert.are.equal(1, hudLate.approaching.leadSeconds)

            -- 60s post-placement (total gameTime = 105): wave spawns
            _G.state.gameTime = 105
            _G.WaveController:update(1.0)
            assert.are.equal(1, #spawnedEvents)
            assert.are.equal(2, _G.WaveController:getActiveRaiderCount())
            local hudAfter = _G.WaveController:getHudStatus()
            assert.is_nil(hudAfter.approaching)
            assert.is_not_nil(hudAfter.lastSpawned)
            assert.are.equal("north", hudAfter.lastSpawned.direction)
            assert.are.equal("baron_rickard", hudAfter.lastSpawned.lordId)
            assert.are.equal(1, hudAfter.lastSpawned.waveIndex)
            assert.are.equal(1, hudAfter.lastSpawned.totalWaves)
            assert.are.equal(60, hudAfter.lastSpawned.spawnedAtElapsed)
        end)

        it("anchors baseGameTime when starter buildings emit OnBuildingPlaced before update() runs", function()
            -- Matches states/game.lua where setWaves() runs before BuildController.start = true
            -- and WaveController:update() is skipped until Granary placement finishes.
            _G.WaveController:setWaves({
                {
                    triggerTime = 40,
                    spawnEdge = "east",
                    units = { { type = "Archer", count = 2 } },
                },
            })
            _G.BuildController.start = true
            _G.state.gameTime = 45
            _G.bus.emit(Events.OnBuildingPlaced, "Granary", 20, 20)
            _G.BuildController.start = false

            _G.state.gameTime = 45.5
            _G.WaveController:update(0.5)
            assert.are.equal(0, #spawnedEvents)
            assert.are.equal(0, #approachingEvents)
            assert.are.near(39.5, _G.WaveController:getHudStatus().nextWaveEta, 0.001)
        end)

        it("still triggers waves at exact timestamps when legacy tests mutate _G.state.gameTime directly", function()
            _G.WaveController:setWaves({
                {
                    triggerTime = 30,
                    spawnEdge = "west",
                    units = { { type = "Spearman", count = 2 } },
                    message = "Legacy clock raid",
                },
            })

            _G.state.gameTime = 29
            _G.WaveController:update(0.5)
            assert.are.equal(0, #spawnedEvents)
            assert.are.equal(1, #approachingEvents)
            assert.are.equal(1, approachingEvents[1].info.leadSeconds)

            _G.state.gameTime = 30
            _G.WaveController:update(0.5)
            assert.are.equal(1, #spawnedEvents)
            assert.are.equal(2, #_G.WaveController.activeRaiders)
            assert.are.equal(Factions.ENEMY, _G.WaveController.activeRaiders[1].faction)
        end)
    end)

    describe("direction, ETA, scout telegraphing & HUD status", function()
        it("resolves cardinal directions for string edges and { gx, gy } border tables", function()
            local mapW = _G.state.map:getMapWidthInTiles()
            local mapH = _G.state.map:getMapHeightInTiles()

            assert.are.equal("north", _G.WaveController:describeSpawnDirection("north"))
            assert.are.equal("south", _G.WaveController:describeSpawnDirection("SOUTH"))
            assert.are.equal("east", _G.WaveController:describeSpawnDirection("East"))
            assert.are.equal("west", _G.WaveController:describeSpawnDirection("west"))
            assert.are.equal("north", _G.WaveController:describeSpawnDirection("unknown"))

            assert.are.equal("north", _G.WaveController:describeSpawnDirection({ gx = math.floor(mapW / 2), gy = 4 }))
            assert.are.equal("south", _G.WaveController:describeSpawnDirection({ gx = math.floor(mapW / 2), gy = mapH - 5 }))
            assert.are.equal("east", _G.WaveController:describeSpawnDirection({ gx = mapW - 4, gy = math.floor(mapH / 2) }))
            assert.are.equal("west", _G.WaveController:describeSpawnDirection({ gx = 4, gy = math.floor(mapH / 2) }))
        end)

        it("computes remaining ETA for both triggerTime and triggerYear/triggerMonth waves", function()
            _G.TimeController:setCurrentDate(3, 1020)
            _G.TimeController.timer = 12

            local timeWave = { triggerTime = 100 }
            assert.are.equal(65, _G.WaveController:getWaveEtaSeconds(timeWave, 35, 3, 1020, 12))

            local dateWave = { triggerYear = 1020, triggerMonth = 5 }
            -- 2 months ahead (2 * 30s = 60s) minus 12s already elapsed in current month = 48s
            assert.are.equal(48, _G.WaveController:getWaveEtaSeconds(dateWave, 0, 3, 1020, 12))

            local pastDateWave = { triggerYear = 1020, triggerMonth = 2 }
            assert.are.equal(0, _G.WaveController:getWaveEtaSeconds(pastDateWave, 0, 3, 1020, 12))
        end)

        it("emits OnWaveApproaching once at T-25s with accurate anchor, direction, and HUD status", function()
            local mapW = _G.state.map:getMapWidthInTiles()
            local mapH = _G.state.map:getMapHeightInTiles()

            _G.WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "east",
                    lordId = "lady_seraphina",
                    scoutMessage = "Viper scouts spotted on the eastern ridge!",
                    message = "Lady Seraphina attacks from the east!",
                    units = { { type = "Archer", count = 2 } },
                },
                {
                    triggerTime = 150,
                    spawnEdge = { gx = math.floor(mapW / 2), gy = mapH - 3 },
                    lordId = "lord_malcor",
                    units = { { type = "Spearman", count = 2 } },
                },
            })

            _G.WaveController:update(34)
            assert.are.equal(0, #approachingEvents)

            _G.WaveController:update(1)
            assert.are.equal(1, #approachingEvents)
            local info = approachingEvents[1].info
            local expectedX, expectedY = _G.WaveController:resolveSpawnAnchor("east")
            assert.are.equal("east", info.direction)
            assert.are.equal(expectedX, info.anchorGX)
            assert.are.equal(expectedY, info.anchorGY)
            assert.are.equal("lady_seraphina", info.lordId)
            assert.are.equal(25, info.leadSeconds)
            assert.are.equal(1, info.waveIndex)
            assert.are.equal(2, info.totalWaves)
            assert.are.equal("Viper scouts spotted on the eastern ridge!", info.message)

            _G.WaveController:update(5)
            assert.are.equal(1, #approachingEvents)

            local hud = _G.WaveController:getHudStatus()
            assert.are.equal(2, hud.totalWaves)
            assert.are.equal(0, hud.spawnedWavesCount)
            assert.are.equal(2, hud.pendingWavesCount)
            assert.are.equal(20, hud.nextWaveEta)
            assert.are.equal("east", hud.nextWaveDirection)
            assert.are.equal("lady_seraphina", hud.nextWaveLordId)
            assert.is_not_nil(hud.approaching)
            assert.are.equal(20, hud.approaching.leadSeconds)
            assert.is_false(hud.isEndless)
            assert.is_false(hud.stopped)

            -- Advance to spawn wave 1 (60s total)
            _G.WaveController:update(20)
            assert.are.equal(1, #spawnedEvents)
            local hudBetween = _G.WaveController:getHudStatus()
            assert.are.equal(1, hudBetween.spawnedWavesCount)
            assert.are.equal(1, hudBetween.pendingWavesCount)
            assert.is_nil(hudBetween.approaching)
            assert.are.equal(90, hudBetween.nextWaveEta)
            assert.are.equal("south", hudBetween.nextWaveDirection)
            assert.are.equal("lord_malcor", hudBetween.nextWaveLordId)
            assert.are.equal("east", hudBetween.lastSpawned.direction)
            assert.are.equal(1, hudBetween.lastSpawned.waveIndex)
        end)

        it("persists scouted flags, approachingInfo, lastSpawnedInfo, and clock across bitser serialize/deserialize", function()
            _G.BuildController.start = true
            _G.WaveController:setWaves({
                {
                    triggerTime = 60,
                    spawnEdge = "west",
                    lordId = "duke_aldric",
                    units = { { type = "Spearman", count = 2 } },
                    message = "Boar raid!",
                },
            })
            _G.state.gameTime = 20
            _G.WaveController:update(1)
            _G.BuildController.start = false

            -- Reach T - 25s (35s post-placement, gameTime = 55)
            _G.state.gameTime = 55
            _G.WaveController:update(35)
            assert.are.equal(1, #approachingEvents)

            local raw = _G.WaveController:serialize()
            local roundTripped = bitser.loads(bitser.dumps(raw))

            _G.WaveController:initialize()
            _G.WaveController:deserialize(roundTripped)

            local hudRestored = _G.WaveController:getHudStatus()
            assert.is_not_nil(hudRestored.approaching)
            assert.are.equal("west", hudRestored.approaching.direction)
            assert.are.equal("duke_aldric", hudRestored.approaching.lordId)
            assert.are.equal(25, hudRestored.approaching.leadSeconds)

            -- Advance another 10s (45s post-placement): must NOT re-emit OnWaveApproaching
            _G.state.gameTime = 65
            _G.WaveController:update(10)
            assert.are.equal(1, #approachingEvents)
            assert.are.equal(15, _G.WaveController:getHudStatus().approaching.leadSeconds)

            -- Advance final 15s (60s post-placement): spawns wave once
            _G.state.gameTime = 80
            _G.WaveController:update(15)
            assert.are.equal(1, #spawnedEvents)
            assert.are.equal(60, _G.WaveController:getHudStatus().lastSpawned.spawnedAtElapsed)

            -- Legacy deserialize without new fields must default safely
            _G.WaveController:deserialize({
                waves = {
                    {
                        triggerTime = 20,
                        spawnEdge = "north",
                        units = { { type = "Archer", count = 1 } },
                    },
                },
                totalWaves = 1,
                spawnedWavesCount = 0,
            })
            local hudLegacy = _G.WaveController:getHudStatus()
            assert.are.equal(1, hudLegacy.pendingWavesCount)
            assert.are.equal(1, _G.WaveController.waves[1].waveIndex)
            assert.is_nil(hudLegacy.approaching)
            assert.is_nil(hudLegacy.lastSpawned)
        end)
    end)

    describe("ScribeController and DiplomacyController OnWaveApproaching hooks", function()
        it("triggers Scribe unhappy animation + throttled drumhorn SFX and cleans up on unsubscribe", function()
            local playedSfx = {}
            local unhappyCalls = 0
            local savedTriggerUnhappy = _G.ScribeController.triggerUnhappyEvent
            local savedFx = _G.fx
            local sentinelHorn = { fake = "drumhorn" }
            _G.fx = { drumhorn = sentinelHorn }
            _G.playInterfaceSfx = function(sfx)
                playedSfx[#playedSfx + 1] = sfx
            end
            _G.ScribeController.triggerUnhappyEvent = function()
                unhappyCalls = unhappyCalls + 1
            end

            local ok, err = pcall(function()
                _G.bus.emit(Events.OnWaveApproaching, {}, {
                    direction = "north",
                    lordId = "baron_rickard",
                    leadSeconds = 25,
                })
                assert.are.equal(1, unhappyCalls)
                assert.are.equal(1, #playedSfx)
                assert.are.equal(sentinelHorn, playedSfx[1])

                -- Cooldown suppresses rapid repeat SFX within 15s
                _G.bus.emit(Events.OnWaveApproaching, {}, {
                    direction = "east",
                    lordId = "lady_seraphina",
                    leadSeconds = 25,
                })
                assert.are.equal(2, unhappyCalls)
                assert.are.equal(1, #playedSfx)

                -- Unsubscribe detaches listener cleanly
                _G.ScribeController:unsubscribe()
                _G.ScribeController:update(20)
                _G.bus.emit(Events.OnWaveApproaching, {}, {
                    direction = "south",
                    lordId = "lord_malcor",
                    leadSeconds = 25,
                })
                assert.are.equal(2, unhappyCalls)
                assert.are.equal(1, #playedSfx)
            end)

            _G.ScribeController.triggerUnhappyEvent = savedTriggerUnhappy
            _G.fx = savedFx
            assert.is_true(ok, err)
        end)

        it("switches active lord and shows a 5.5s taunt without overwriting active toasts, then cleans up", function()
            _G.bus.emit(Events.OnWaveApproaching, {}, {
                direction = "west",
                lordId = "duke_aldric",
                leadSeconds = 25,
            })

            assert.are.equal("duke_aldric", _G.DiplomacyController:getActiveLord().id)
            local note = _G.DiplomacyController:getCurrentNotification()
            assert.is_not_nil(note)
            assert.are.equal("duke_aldric", note.lordId)
            assert.are.equal("taunt", note.eventKind)
            assert.are.equal(5.5, note.duration)

            -- When an active notification exists, OnWaveApproaching queues instead of overwriting
            _G.DiplomacyController:showMessage("baron_rickard", "breach", "Gate breached!", 6.0, true)
            _G.bus.emit(Events.OnWaveApproaching, {}, {
                direction = "south",
                lordId = "lord_malcor",
                leadSeconds = 25,
            })
            local activeNote = _G.DiplomacyController:getCurrentNotification()
            assert.are.equal("breach", activeNote.eventKind)
            assert.are.equal("Gate breached!", activeNote.text)
            assert.are.equal("lord_malcor", _G.DiplomacyController:getActiveLord().id)

            _G.DiplomacyController:dismiss()
            local queuedTaunt = _G.DiplomacyController:getCurrentNotification()
            assert.is_not_nil(queuedTaunt)
            assert.are.equal("lord_malcor", queuedTaunt.lordId)
            assert.are.equal("taunt", queuedTaunt.eventKind)

            -- Invalid lordId is ignored cleanly
            _G.DiplomacyController:dismiss()
            _G.bus.emit(Events.OnWaveApproaching, {}, {
                direction = "north",
                lordId = "non_existent_lord",
                leadSeconds = 25,
            })
            assert.is_nil(_G.DiplomacyController:getCurrentNotification())
            assert.are.equal("lord_malcor", _G.DiplomacyController:getActiveLord().id)

            -- Unsubscribe detaches listener cleanly
            _G.DiplomacyController:unsubscribe()
            _G.bus.emit(Events.OnWaveApproaching, {}, {
                direction = "east",
                lordId = "lady_seraphina",
                leadSeconds = 25,
            })
            assert.are.equal("lord_malcor", _G.DiplomacyController:getActiveLord().id)
            assert.is_nil(_G.DiplomacyController:getCurrentNotification())
        end)
    end)
end)
