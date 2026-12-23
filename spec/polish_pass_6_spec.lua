local b = require("busted")
local assert = require("luassert")
local describe, it = b.describe, b.it

describe("Polish Pass 6", function()
    local function readFile(path)
        local f = assert(io.open(path, "r"))
        local content = f:read("*a")
        f:close()
        return content
    end

    describe("1. Sound config debounce, quit flush & active SFX/speech rescaling", function()
        it("keeps window_sound elements widget-only while exposing flushSoundConfig and flushing on debounce, release, and quit", function()
            local config = require("config_file")
            local savedConfigSave = config.save
            local savedGetTime = love.timer.getTime
            local savedMaster = config.sound.master
            local savedMusic = config.sound.music
            local savedEffects = config.sound.effects
            local savedSpeech = config.sound.speech
            local savedOpts = {
                MASTER_VOLUME = _G.OPTIONS.MASTER_VOLUME,
                MUSIC_VOLUME = _G.OPTIONS.MUSIC_VOLUME,
                SFX_VOLUME = _G.OPTIONS.SFX_VOLUME,
                SPEECH_VOLUME = _G.OPTIONS.SPEECH_VOLUME,
            }

            local now = 10.0
            local saveCount = 0
            love.timer.getTime = function()
                return now
            end
            config.save = function()
                saveCount = saveCount + 1
            end

            package.loaded["states.ui.settings.window_sound"] = nil
            local ok, err = pcall(function()
                local elements = require("states.ui.settings.window_sound")
                assert.is_table(elements)
                for _, v in pairs(elements) do
                    assert.are.equal("table", type(v), "window_sound elements must remain widget-only")
                end
                assert.is_function(elements.flushSoundConfig)
                assert.is_function(elements.isSoundConfigDirty)
                assert.are.equal(elements.flushSoundConfig, _G.flushSoundConfig)
                assert.is_false(elements.isSoundConfigDirty())

                -- Locate slider handles (widgets with OnMouseDown and Update)
                local handles = {}
                for _, el in pairs(elements) do
                    if type(el) == "table" and type(el.OnMouseDown) == "function" and type(el.Update) == "function" then
                        handles[#handles + 1] = el
                    end
                end
                assert.are.equal(4, #handles, "expected 4 sound slider handles")

                -- First drag triggers immediate debounced flush because (10.0 - 0) >= 0.35
                handles[1]:Update(500)
                assert.are.equal(1, saveCount)
                assert.is_false(elements.isSoundConfigDirty())

                -- Rapid drag within 0.35s stays dirty and does not write to disk yet
                now = 10.10
                handles[2]:Update(600)
                assert.are.equal(1, saveCount)
                assert.is_true(elements.isSoundConfigDirty())

                -- Debounced flush once 0.35s elapses
                now = 10.50
                handles[3]:Update(400)
                assert.are.equal(2, saveCount)
                assert.is_false(elements.isSoundConfigDirty())

                -- Rapid drag followed by real mouse release flushes immediately via widgets.lua -> OnRelease
                now = 10.55
                local savedIsDown = love.mouse.isDown
                love.mouse.isDown = function() return true end
                handles[4]:OnMouseDown()
                handles[4]:Update(750)
                assert.are.equal(2, saveCount)
                assert.is_true(elements.isSoundConfigDirty())
                love.mouse.isDown = function() return false end
                handles[4]:Update()
                love.mouse.isDown = savedIsDown
                assert.are.equal(3, saveCount)
                assert.is_false(elements.isSoundConfigDirty())

                -- Rapid drag without release -> flushSoundConfig(true) (as called by love.quit) flushes
                now = 10.60
                handles[1]:Update(800)
                assert.are.equal(3, saveCount)
                assert.is_true(elements.isSoundConfigDirty())
                assert.is_true(elements.flushSoundConfig(true))
                assert.are.equal(4, saveCount)
                assert.is_false(elements.isSoundConfigDirty())
                -- Second flush when clean is a no-op
                assert.is_false(elements.flushSoundConfig(true))
                assert.are.equal(4, saveCount)
            end)

            config.save = savedConfigSave
            love.timer.getTime = savedGetTime
            config.sound.master = savedMaster
            config.sound.music = savedMusic
            config.sound.effects = savedEffects
            config.sound.speech = savedSpeech
            _G.OPTIONS.MASTER_VOLUME = savedOpts.MASTER_VOLUME
            _G.OPTIONS.MUSIC_VOLUME = savedOpts.MUSIC_VOLUME
            _G.OPTIONS.SFX_VOLUME = savedOpts.SFX_VOLUME
            _G.OPTIONS.SPEECH_VOLUME = savedOpts.SPEECH_VOLUME
            assert.is_true(ok, tostring(err))
        end)

        it("wires flushSoundConfig(true) into love.quit() in main.lua and settings close", function()
            local mainSrc = readFile("main.lua")
            local quitBlock = mainSrc:match("function love%.quit%(%)(.-)\nend")
            assert.is_not_nil(quitBlock)
            assert.is_truthy(quitBlock:find("flushSoundConfig%(true%)"))

            local settingsSrc = readFile("states/ui/settings/settings.lua")
            assert.is_truthy(settingsSrc:find("flushSoundConfig%(true%)"))
        end)

        it("rescales active SFX, speech, and music sources when volumes change and prunes stopped sources", function()
            local savedOpts = {
                MASTER_VOLUME = _G.OPTIONS.MASTER_VOLUME,
                MUSIC_VOLUME = _G.OPTIONS.MUSIC_VOLUME,
                SFX_VOLUME = _G.OPTIONS.SFX_VOLUME,
                SPEECH_VOLUME = _G.OPTIONS.SPEECH_VOLUME,
            }
            local savedCurrentMusic = _G.CURRENT_MUSIC

            local function makeMockSource(limit, playing)
                local src = {
                    playing = playing ~= false,
                    vol = 0,
                    relative = false,
                    limit = limit or 1,
                    isPlaying = function(self) return self.playing end,
                    getVolumeLimits = function(self) return 0, self.limit end,
                    setVolume = function(self, v) self.vol = v end,
                    getVolume = function(self) return self.vol end,
                    setRelative = function(self, r) self.relative = r end,
                    isRelative = function(self) return self.relative end,
                    setPosition = function() end,
                    setPitch = function() end,
                    play = function(self) self.playing = true end,
                }
                src.clone = function()
                    return makeMockSource(src.limit, true)
                end
                return src
            end

            local ok, err = pcall(function()
                _G.OPTIONS.MASTER_VOLUME = 1.0
                _G.OPTIONS.SFX_VOLUME = 1.0
                _G.OPTIONS.SPEECH_VOLUME = 1.0
                _G.OPTIONS.MUSIC_VOLUME = 1.0

                local loopingSfx = makeMockSource(0.5, true)
                local stoppedSfx = makeMockSource(0.8, true)
                local musicSrc = makeMockSource(1.0, true)
                _G.CURRENT_MUSIC = musicSrc

                _G.registerActiveSfx(loopingSfx, 0.5)
                _G.registerActiveSfx(stoppedSfx, 0.8)
                _G.rescaleActiveAudio("sfx")
                assert.is_near(0.5, loopingSfx.vol, 1e-6)
                local globalSrc = readFile("global.lua")
                assert.is_truthy(globalSrc:find("activeSfxSources%[sfx%] = volumeLimit"))
                assert.is_truthy(globalSrc:find("activeSpeechSources%[sfx%] = volumeLimit"))

                stoppedSfx.playing = false

                -- Lower SFX volume: active looping SFX rescales, stopped SFX is untouched/pruned
                _G.OPTIONS.SFX_VOLUME = 0.4
                _G.rescaleActiveAudio("sfx")
                assert.is_near(0.2, loopingSfx.vol, 1e-6)
                assert.is_near(0.8, stoppedSfx.vol, 1e-6)

                -- Lower Master volume: rescales BOTH active SFX and active music
                _G.OPTIONS.MASTER_VOLUME = 0.5
                _G.OPTIONS.MUSIC_VOLUME = 0.8
                _G.rescaleActiveAudio("master")
                assert.is_near(0.1, loopingSfx.vol, 1e-6)
                assert.is_near(0.4, musicSrc.vol, 1e-6)
            end)

            _G.OPTIONS.MASTER_VOLUME = savedOpts.MASTER_VOLUME
            _G.OPTIONS.MUSIC_VOLUME = savedOpts.MUSIC_VOLUME
            _G.OPTIONS.SFX_VOLUME = savedOpts.SFX_VOLUME
            _G.OPTIONS.SPEECH_VOLUME = savedOpts.SPEECH_VOLUME
            _G.CURRENT_MUSIC = savedCurrentMusic
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("2. Music playlist crossfade & shuffle loose ends", function()
        it("passes dt from states/game.lua and states/start_menu.lua so crossfades advance while paused", function()
            local gameSrc = readFile("states/game.lua")
            assert.is_truthy(gameSrc:find("playlist%(nil, dt%)"))

            local menuSrc = readFile("states/start_menu.lua")
            assert.is_truthy(menuSrc:find('playlist%("menu", dt%)'))
        end)

        it("fades from actual track volume, advances when paused (_G.dt == 0), and preserves per-mood permutations across transitions", function()
            local music = require("sounds.music")
            package.loaded["sounds.music_playlist"] = nil
            local playMusic = require("sounds.music_playlist")

            local savedMoodA = music["pp6_mood_a"]
            local savedMoodB = music["pp6_mood_b"]
            local savedResolve = music.resolveSource
            local savedCurrent = _G.CURRENT_MUSIC
            local savedMood = _G.CURRENT_MUSIC_MOOD
            local savedIdx = _G.CURRENT_PLAYLIST_INDEX
            local savedDt = _G.dt
            local savedPaused = _G.paused
            local savedOpts = {
                MASTER_VOLUME = _G.OPTIONS.MASTER_VOLUME,
                MUSIC_VOLUME = _G.OPTIONS.MUSIC_VOLUME,
            }

            local function makeTrack(id)
                local t = {
                    id = id,
                    playing = false,
                    vol = 0,
                    stopped = false,
                    isPlaying = function(self) return self.playing end,
                    getVolume = function(self) return self.vol end,
                    setVolume = function(self, v) self.vol = v end,
                    play = function(self) self.playing = true end,
                    stop = function(self)
                        self.playing = false
                        self.stopped = true
                    end,
                }
                return t
            end

            music["pp6_mood_a"] = { "a1", "a2", "a3" }
            music["pp6_mood_b"] = { "b1", "b2" }
            music.resolveSource = function(entry)
                return makeTrack(entry)
            end

            _G.OPTIONS.MASTER_VOLUME = 1.0
            _G.OPTIONS.MUSIC_VOLUME = 1.0
            _G.CURRENT_MUSIC = nil
            _G.CURRENT_MUSIC_MOOD = nil
            _G.CURRENT_PLAYLIST_INDEX = 0

            local ok, err = pcall(function()
                -- Start mood A, track 1
                playMusic("pp6_mood_a", 0.016)
                local firstA = _G.CURRENT_MUSIC
                assert.is_not_nil(firstA)
                local firstAId = firstA.id

                -- Simulate track currently playing at reduced volume 0.30 (not targetVolume 1.0)
                firstA.vol = 0.30

                -- Switch to mood B while paused (_G.dt = 0)
                _G.paused = true
                _G.dt = 0
                playMusic("pp6_mood_b", 0.016)
                assert.are.equal("pp6_mood_b", _G.CURRENT_MUSIC_MOOD)
                assert.are_not.equal(firstA, _G.CURRENT_MUSIC)

                -- Advance fade with explicit dt while _G.dt == 0 (halfway through 0.75s)
                playMusic("pp6_mood_b", 0.375)
                -- Must fade from 0.30 (not spike to 1.0!) -> ~0.15 at 50% progress
                assert.is_true(firstA.vol <= 0.16 and firstA.vol >= 0.14,
                    "expected fading track volume ~0.15 from 0.30 start, got " .. tostring(firstA.vol))

                -- Finish fade
                playMusic("pp6_mood_b", 0.5)
                assert.is_near(0, firstA.vol, 1e-6)

                -- Switch back to mood A: must NOT reshuffle or replay firstAId until permutation finishes
                playMusic("pp6_mood_a", 0.016)
                local secondAId = _G.CURRENT_MUSIC.id
                assert.are_not.equal(firstAId, secondAId,
                    "mood A should resume permutation instead of reshuffling/repeating track 1")

                -- Advance mood A to track 3 -> all 3 distinct tracks played before any repeat
                _G.CURRENT_MUSIC.playing = false
                playMusic("pp6_mood_a", 0.016)
                local thirdAId = _G.CURRENT_MUSIC.id
                assert.are_not.equal(firstAId, thirdAId)
                assert.are_not.equal(secondAId, thirdAId)
            end)

            music["pp6_mood_a"] = savedMoodA
            music["pp6_mood_b"] = savedMoodB
            music.resolveSource = savedResolve
            _G.CURRENT_MUSIC = savedCurrent
            _G.CURRENT_MUSIC_MOOD = savedMood
            _G.CURRENT_PLAYLIST_INDEX = savedIdx
            _G.dt = savedDt
            _G.paused = savedPaused
            _G.OPTIONS.MASTER_VOLUME = savedOpts.MASTER_VOLUME
            _G.OPTIONS.MUSIC_VOLUME = savedOpts.MUSIC_VOLUME
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("3. Dual-grid water fast-path shoreline parity & uniform comment alignment", function()
        it("applies shared atmosphere tint and shadow lightmap helpers to both water and land", function()
            local src = readFile("shaders/dual_grid_terrain.glsl")
            local Config = require("terrain.TerrainConfig")

            -- Shared GLSL helpers exist
            assert.is_truthy(src:find("vec3 applyAtmosphereTint%(vec3 col%)"))
            assert.is_truthy(src:find("vec3 applyShadowLightmap%(vec3 col, vec2 p%)"))

            -- Water fast-path uses both shared helpers instead of raw lightmap multiply
            local waterBlock = src:match("if %(hitWater && u_debugView == 0%)(.-)return vec4%(waterColor")
            assert.is_not_nil(waterBlock, "water fast-path block not found")
            assert.is_truthy(waterBlock:find("applyAtmosphereTint%(waterColor%)"))
            assert.is_truthy(waterBlock:find("applyShadowLightmap%(waterColor, p%)"))
            assert.is_nil(waterBlock:find("Texel%(u_shadowLightmap"))

            -- Land path also delegates to both shared helpers
            local afterWater = src:sub((src:find("return vec4%(waterColor", 1) or 1) + 1)
            assert.is_truthy(afterWater:find("finalColor = applyAtmosphereTint%(finalColor%);"))
            assert.is_truthy(afterWater:find("finalColor = applyShadowLightmap%(finalColor, p%);"))

            -- Inline uniform default comments match TerrainConfig constants
            assert.is_truthy(src:find(string.format("u_wRamp;%%s+// default %.2f", Config.W_RAMP)))
            assert.is_truthy(src:find(string.format("u_cliffLipHeight;%%s+// default %.2f", Config.CLIFF_LIP_HEIGHT)))
            assert.is_truthy(src:find(string.format("u_cliffAoHeight;%%s+// default %.2f", Config.CLIFF_AO_HEIGHT)))
        end)

        it("compiles dual_grid_terrain.glsl cleanly when love.graphics.newShader is available", function()
            if love and love.graphics and love.graphics.newShader then
                local okSh, shOrErr = pcall(love.graphics.newShader, "shaders/dual_grid_terrain.glsl")
                assert.is_true(okSh, "dual_grid_terrain.glsl failed to compile: " .. tostring(shOrErr))
            end
        end)
    end)

    describe("4. State self vs _G.state and resource/food/weapon default merges", function()
        it("uses self instead of _G.state in serializeChunkObjects, deserializeActiveEntities, and processLazyReferences", function()
            local State = require("objects.State")
            local savedGlobalState = _G.state
            local savedChunksWide = _G.chunksWide
            local savedChunksHigh = _G.chunksHigh

            local ok, err = pcall(function()
                _G.chunksWide = 1
                _G.chunksHigh = 1

                -- Create an isolated State-like instance distinct from _G.state
                local otherGlobal = {
                    chunkObjects = { [0] = { [0] = { { id = 999, serialize = function() return { id = 999 } end } } } },
                    activeEntities = { "global_sentinel" },
                    lazyCalled = false,
                    processLazyReferences = function(self) self.lazyCalled = true end,
                }
                _G.state = otherGlobal

                local myObj = { id = 42, serialize = function() return { id = 42, tag = "mine" } end }
                local inst = setmetatable({
                    chunkObjects = { [0] = { [0] = { [myObj] = myObj } } },
                    serializedObjectIds = {},
                    activeEntities = { "stale_entity" },
                    dereferenceObject = function(_, ref) return { deref = ref.id } end,
                }, { __index = State })

                local chunkData = inst:serializeChunkObjects()
                assert.are.equal(1, #chunkData[0][0])
                assert.are.equal(42, chunkData[0][0][1].id)

                local active = inst:deserializeActiveEntities({ { id = 7 }, { id = 8 } })
                assert.are.equal(inst.activeEntities, active)
                assert.are.equal(2, #inst.activeEntities)
                assert.are.equal(7, inst.activeEntities[1].deref)
                assert.are.equal(8, inst.activeEntities[2].deref)
                -- Must NOT have mutated _G.state.activeEntities
                assert.are.equal(1, #otherGlobal.activeEntities)
                assert.are.equal("global_sentinel", otherGlobal.activeEntities[1])
            end)

            _G.state = savedGlobalState
            _G.chunksWide = savedChunksWide
            _G.chunksHigh = savedChunksHigh
            assert.is_true(ok, tostring(err))
        end)

        it("merges missing resource, food, and weapon defaults during State:deserialize and calls self:processLazyReferences", function()
            local State = require("objects.State")
            local RESOURCES = require("objects.Enums.Resources")
            local FOOD = require("objects.Enums.Food")
            local WEAPON = require("objects.Enums.Weapon")

            local stateSrc = readFile("objects/State.lua")
            assert.is_nil(stateSrc:find("_G%.state:processLazyReferences"))
            assert.is_truthy(stateSrc:find("self:processLazyReferences%(%)"))
            assert.is_nil(stateSrc:find("_G%.state%.chunkObjects"))
            assert.is_nil(stateSrc:find("_G%.state%.activeEntities"))

            -- Exercise State:deserialize with partial/legacy save tables
            local savedGlobalState = _G.state
            local savedControllers = {
                JobController = _G.JobController,
                TaxController = _G.TaxController,
                PopularityController = _G.PopularityController,
                BuildController = _G.BuildController,
                BuildingManager = _G.BuildingManager,
                foodpile = _G.foodpile,
                TimeController = _G.TimeController,
                ReligionController = _G.ReligionController,
                HerdController = _G.HerdController,
                weaponpile = _G.weaponpile,
                stockpile = _G.stockpile,
                WaveController = _G.WaveController,
                DiplomacyController = _G.DiplomacyController,
                AmbienceController = _G.AmbienceController,
                LedgerController = _G.LedgerController,
                AleController = _G.AleController,
                MissionController = _G.MissionController,
                SleepController = _G.SleepController,
                finder = _G.finder,
            }
            local noopCtrl = { deserialize = function() end, invalidateCache = function() end }
            for k in pairs(savedControllers) do
                _G[k] = noopCtrl
            end
            local RationController = require("objects.Controllers.RationController")
            local savedRationDeser = RationController.deserialize
            RationController.deserialize = function() end

            local ok, err = pcall(function()
                local globalLazyCalled = false
                _G.state = {
                    processLazyReferences = function()
                        globalLazyCalled = true
                    end,
                }

                local selfLazyCalled = false
                local inst = setmetatable({
                    newGame = false,
                    map = {
                        deserialize = function() end,
                        forceRefresh = function() end,
                        biome = "grasslands",
                    },
                    deserializeChunkObjects = function() end,
                    deserializeObjects = function() return {} end,
                    processLazyReferences = function()
                        selfLazyCalled = true
                    end,
                    updateKeepUpgradeButton = function() end,
                }, { __index = State })

                inst:deserialize({
                    map = {},
                    serializedObjectIds = {},
                    resources = { wood = 25, stone = 0 / 0 }, -- missing hop/iron/etc. + NaN stone
                    food = { [FOOD.bread] = 12 },             -- missing meat/apples/cheese
                    weapons = nil,                            -- completely missing legacy table
                    notFullStockpiles = { wood = 2 },
                    notFullFoods = nil,
                    notFullArmoury = { [WEAPON.bow] = 1 },
                    popularity = 60,
                    gold = 500,
                    postitiveBuildings = 0,
                    spawnPointX = 10,
                    spawnPointY = 10,
                    chunkObjects = {},
                    object = {},
                })

                assert.is_true(selfLazyCalled, "expected self:processLazyReferences() to be called")
                assert.is_false(globalLazyCalled, "expected _G.state:processLazyReferences() NOT to be called")

                -- Resources merged with defaults + NaN sanitized to 0
                assert.are.equal(25, inst.resources.wood)
                assert.are.equal(0, inst.resources.stone)
                for _, key in pairs(RESOURCES) do
                    assert.are.equal("number", type(inst.resources[key]), "missing resource default: " .. key)
                    assert.are.equal("number", type(inst.notFullStockpiles[key]), "missing notFullStockpiles default: " .. key)
                end
                assert.are.equal(2, inst.notFullStockpiles.wood)

                -- Food merged with defaults
                assert.are.equal(12, inst.food[FOOD.bread])
                for _, key in pairs(FOOD) do
                    assert.are.equal("number", type(inst.food[key]), "missing food default: " .. key)
                    assert.are.equal("number", type(inst.notFullFoods[key]), "missing notFullFoods default: " .. key)
                end

                -- Weapons merged with defaults even when load.weapons == nil
                for _, key in pairs(WEAPON) do
                    assert.are.equal(0, inst.weapons[key], "missing weapon default: " .. key)
                    assert.are.equal("number", type(inst.notFullArmoury[key]), "missing notFullArmoury default: " .. key)
                end
                assert.are.equal(1, inst.notFullArmoury[WEAPON.bow])
            end)

            RationController.deserialize = savedRationDeser
            for k, v in pairs(savedControllers) do
                _G[k] = v
            end
            _G.state = savedGlobalState
            assert.is_true(ok, tostring(err))
        end)
    end)
end)
