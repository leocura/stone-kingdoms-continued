local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

local GameContext = require("objects.GameContext")
local Object = require("objects.Object")

describe("ARC-01: GameContext & load-time _G snapshot elimination", function()
    describe("GameContext service registry and isolation", function()
        it("registers, retrieves, and requires services in isolated mode without touching _G", function()
            local sentinelKey = "__arc01_isolated_test_service"
            assert.is_nil(_G[sentinelKey])

            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            local svc = { name = "mock" }
            ctx:register(sentinelKey, svc)

            assert.is_true(ctx:has(sentinelKey))
            assert.are.equal(svc, ctx:get(sentinelKey))
            assert.are.equal(svc, ctx:require(sentinelKey))
            assert.are.equal(ctx, svc.ctx)
            assert.is_nil(_G[sentinelKey])

            assert.has_error(function()
                ctx:require("NonExistentService")
            end)

            ctx:unregister(sentinelKey)
            assert.is_false(ctx:has(sentinelKey))
            assert.is_nil(ctx:get(sentinelKey))
            assert.is_nil(svc.ctx)
        end)

        it("invokes bindContext(ctx) on services that implement it", function()
            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            local boundTo = nil
            local svc = {
                bindContext = function(self, incomingCtx)
                    self.ctx = incomingCtx
                    boundTo = incomingCtx
                end,
            }
            ctx:register("CustomController", svc)
            assert.are.equal(ctx, boundTo)
            assert.are.equal(ctx, svc.ctx)
        end)

        it("mirrors to _G in Strangler Fig mode and cleans up on reset(clearGlobals=true)", function()
            local sentinelKey = "__arc01_mirrored_service"
            local globalAlias = "__arc01_mirrored_global"
            local resetCalled = false
            local svc = {
                reset = function()
                    resetCalled = true
                end,
            }

            local ctx = GameContext:new({
                mirrorGlobals = true,
                fallbackToGlobals = false,
            })
            ctx:register(sentinelKey, svc, globalAlias)
            assert.are.equal(svc, _G[globalAlias])

            ctx:reset({ clearGlobals = true, resetServices = true })
            assert.is_true(resetCalled)
            assert.is_nil(_G[globalAlias])
            assert.is_nil(ctx:get(sentinelKey))
            assert.is_nil(svc.ctx)
        end)

        it("resolves services via explicit instance.ctx before falling back to globals", function()
            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            local mockTax = { moodFactor = 99 }
            ctx:register("TaxController", mockTax)

            local consumer = { ctx = ctx }
            assert.are.equal(mockTax, GameContext.resolveService(consumer, "TaxController"))
            assert.is_nil(GameContext.resolveService(consumer, "AleController"))
        end)
    end)

    describe("CONTROLLER_MANIFEST ordering and bootstrap", function()
        it("declares unique keys with dependencies strictly before dependents", function()
            local seenIndex = {}
            for idx, entry in ipairs(GameContext.CONTROLLER_MANIFEST) do
                assert.is_string(entry.key)
                assert.is_nil(seenIndex[entry.key], "Duplicate manifest key: " .. tostring(entry.key))
                seenIndex[entry.key] = idx
                if entry.dependsOn then
                    for _, depKey in ipairs(entry.dependsOn) do
                        assert.is_not_nil(
                            seenIndex[depKey],
                            "Dependency '" .. depKey .. "' must precede '" .. entry.key .. "'"
                        )
                        assert.is_true(seenIndex[depKey] < idx)
                    end
                end
            end
        end)

        it("bootstraps mock overrides in deterministic order and filters game-only entries in test mode", function()
            local events = {}
            local customManifest = {
                {
                    key = "FirstCtrl",
                    mode = "both",
                    load = function() return { id = 1 } end,
                },
                {
                    key = "GameOnlyCtrl",
                    mode = "game",
                    load = function() return { id = 2 } end,
                    postInit = function()
                        events[#events + 1] = "game_post_init"
                    end,
                },
                {
                    key = "SecondCtrl",
                    mode = "both",
                    load = function() return { id = 3 } end,
                    postInit = function(inst)
                        events[#events + 1] = "second_" .. tostring(inst.id)
                    end,
                },
            }

            local testCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            testCtx:bootstrapControllers({
                mode = "test",
                manifest = customManifest,
            })
            assert.are.same({ "FirstCtrl", "SecondCtrl" }, testCtx.bootstrapOrder)
            assert.is_nil(testCtx:get("GameOnlyCtrl"))
            assert.are.same({ "second_3" }, events)

            events = {}
            local gameCtx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
            })
            gameCtx:bootstrapControllers({
                mode = "game",
                manifest = customManifest,
                overrides = {
                    SecondCtrl = { id = 99 },
                },
            })
            assert.are.same({ "FirstCtrl", "GameOnlyCtrl", "SecondCtrl" }, gameCtx.bootstrapOrder)
            assert.are.equal(99, gameCtx:get("SecondCtrl").id)
            assert.are.same({ "game_post_init", "second_99" }, events)
        end)

        it("exposes the active test-bootstrapped GameContext with core controllers bound", function()
            local current = GameContext.getCurrent()
            assert.is_not_nil(current)
            assert.are.equal(_G.PopularityController, current:get("PopularityController"))
            assert.are.equal(current, _G.PopularityController.ctx)
            assert.are.equal(_G.finder, current:get("finder"))
            assert.are.equal(_G.stockpile, current:get("stockpile"))
            assert.are.equal(_G.foodpile, current:get("foodpile"))
            assert.are.equal(_G.weaponpile, current:get("weaponpile"))
            assert.are.equal(_G.TaxController, current:get("TaxController"))
        end)
    end)

    describe("PopularityController context injection", function()
        it("initializes safely even when _G.TaxController is nil and uses isolated GameContext", function()
            local PopularityControllerClass = _G.PopularityController.class
            local savedTax = _G.TaxController
            local ok, err = pcall(function()
                _G.TaxController = nil

                local mockState = { popularity = 50, population = 10 }
                local updatedSpeed = nil
                local barUpdated = false
                local isolatedCtx = GameContext:new({
                    state = mockState,
                    mirrorGlobals = false,
                    fallbackToGlobals = false,
                    services = {
                        TaxController = {
                            moodFactor = -2,
                            getMoodFactor = function() return -2 end,
                        },
                        RationController = {
                            moodFoodFactor = 4,
                            getMoodLevel = function() return 4 end,
                            getVariantProductivityBonus = function() return 0.1 end,
                            getTierProductivityDelta = function() return 0.05 end,
                            getGarrisonMoraleMultiplier = function() return 1.2 end,
                        },
                        AleController = {
                            getAleCoverageStats = function() return 1, 2 end,
                            getVariantProductivityBonus = function() return 0.05 end,
                        },
                        ReligionController = {
                            getCoverageStats = function() return 1, 1 end,
                        },
                        BuildingManager = {
                            getCountOfPositiveBuildings = function() return 3 end,
                            getCountOfNegativeBuildings = function() return 1 end,
                        },
                        campfireFloatPop = {
                            updateSpeed = function(_, speed)
                                updatedSpeed = speed
                            end,
                        },
                        ActionBar = {
                            updatePopularityCount = function()
                                barUpdated = true
                            end,
                        },
                    },
                })

                local pop = PopularityControllerClass:new(isolatedCtx)
                assert.are.equal(4, pop.moodFoodFactor)
                assert.are.equal(-2, pop.moodTaxFactor)
                assert.are.equal(2, pop:getFearFactor())

                -- fear = 2 -> base = 1 - 0.10 = 0.90; + 0.10 + 0.05 + 0.05 = 1.10
                assert.is_true(math.abs(pop:getProductivityMultiplier() - 1.10) < 1e-6)
                -- fear = 2 -> (1 + 0.10) * 1.2 = 1.32
                assert.is_true(math.abs(pop:getCombatStrengthMultiplier() - 1.32) < 1e-6)

                pop.timer = PopularityControllerClass.POPULARITY_INTERVAL
                pop:update()
                assert.is_true(barUpdated)
                assert.is_not_nil(updatedSpeed)
                assert.are.equal(-2, pop.effects.tax)
                assert.are.equal(4, pop.effects.rations)
                assert.are.equal(2, pop.effects.ale)
                assert.are.equal(1, pop.effects.religion)
                assert.are.equal(2, pop.effects.fearFactor)
            end)
            _G.TaxController = savedTax
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("Load-time _G snapshot elimination", function()
        it("misc.lua coordinate transforms read live _G.IsoX/_G.IsoY/_G.tileWidth/_G.tileHeight", function()
            local origIsoX, origIsoY = _G.IsoX, _G.IsoY
            local origTW, origTH = _G.tileWidth, _G.tileHeight

            local ok, err = pcall(function()
                _G.IsoX = 100
                _G.IsoY = 200
                _G.tileWidth = 40
                _G.tileHeight = 20

                assert.are.equal(100 + (3 - 1) * 20, _G.IsoToScreenX(3, 1))
                assert.are.equal(200 + (3 + 1) * 10, _G.IsoToScreenY(3, 1))
                assert.are.equal((3 - 1) * 20, _G.ogIsoToScreenX(3, 1))
                assert.are.equal((3 + 1) * 10, _G.ogIsoToScreenY(3, 1))

                local sx = _G.IsoToScreenX(5, 2)
                local sy = _G.IsoToScreenY(5, 2)
                assert.is_true(math.abs(_G.ScreenToIsoX(sx, sy) - 5) < 1e-6)
                assert.is_true(math.abs(_G.ScreenToIsoY(sx, sy) - 2) < 1e-6)
            end)

            _G.IsoX, _G.IsoY = origIsoX, origIsoY
            _G.tileWidth, _G.tileHeight = origTW, origTH
            assert.is_true(ok, tostring(err))
        end)

        it("objects.lua active and chunk fields resolve live against the current _G.state", function()
            local objectsModule = require("objects.objects")
            local origState = _G.state
            local fakeActive = { { tag = "live_entity" } }
            local fakeChunk = { { tag = "live_chunk" } }
            local fakeState = {
                activeEntities = fakeActive,
                object = setmetatable({}, {
                    __index = function()
                        return setmetatable({}, {
                            __index = function()
                                return fakeChunk
                            end,
                        })
                    end,
                }),
            }

            local ok, err = pcall(function()
                _G.state = fakeState
                assert.are.equal(fakeActive, objectsModule.active)
                assert.are.equal(fakeActive, objectsModule.getActive())
                assert.are.equal(fakeChunk, objectsModule.chunk)
                assert.are.equal(fakeChunk, objectsModule.getChunk())
            end)

            _G.state = origState
            assert.is_true(ok, tostring(err))
        end)

        it("Object:initialize reads live _G.chunkWidth/_G.tileWidth/_G.tileHeight", function()
            local origCW, origCH = _G.chunkWidth, _G.chunkHeight
            local origTW, origTH = _G.tileWidth, _G.tileHeight
            local origIsoX, origIsoY = _G.IsoX, _G.IsoY

            local ok, err = pcall(function()
                _G.chunkWidth = 16
                _G.chunkHeight = 16
                _G.tileWidth = 40
                _G.tileHeight = 20
                _G.IsoX = 10
                _G.IsoY = 20

                local instance = Object:new(18, 17, "test")
                assert.are.equal(1, instance.cx)
                assert.are.equal(1, instance.cy)
                assert.are.equal(2, instance.i)
                assert.are.equal(1, instance.o)
                assert.are.equal(10 + (2 - 1) * 20, instance.x)
                assert.are.equal(20 + (2 + 1) * 10, instance.y)
            end)

            _G.chunkWidth, _G.chunkHeight = origCW, origCH
            _G.tileWidth, _G.tileHeight = origTW, origTH
            _G.IsoX, _G.IsoY = origIsoX, origIsoY
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("Phase 0: GameContext lifecycle, teardown & serialization registry", function()
        it("runs resetSession in reverse bootstrapOrder and reverse lifecycleHook order in isolated mode", function()
            local events = {}
            local manifest = {
                {
                    key = "BaseService",
                    mode = "both",
                    load = function() return { name = "base" } end,
                    reset = function() events[#events + 1] = "reset:BaseService" end,
                },
                {
                    key = "DependentService",
                    mode = "both",
                    dependsOn = { "BaseService" },
                    load = function() return { name = "dep" } end,
                    reset = function() events[#events + 1] = "reset:DependentService" end,
                },
            }

            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
                manifest = manifest,
            })
            ctx:bootstrapControllers({ mode = "test", manifest = manifest })
            ctx:register("DynamicService", {
                reset = function() events[#events + 1] = "reset:DynamicService" end,
            })
            ctx:registerLifecycleHook("HookA", {
                reset = function() events[#events + 1] = "hook:HookA" end,
            })
            ctx:registerLifecycleHook("HookB", {
                reset = function() events[#events + 1] = "hook:HookB" end,
            })

            local order = ctx:resetSession({ biome = "desert" })
            assert.are.same({
                "reset:DependentService",
                "reset:BaseService",
                "reset:DynamicService",
                "hook:HookB",
                "hook:HookA",
            }, events)
            assert.are.same({
                "DependentService",
                "BaseService",
                "DynamicService",
                "hook:HookB",
                "hook:HookA",
            }, order)
            -- Services remain registered for the next session
            assert.is_true(ctx:has("BaseService"))
            assert.is_true(ctx:has("DependentService"))

            assert.is_true(ctx:unregisterLifecycleHook("HookA"))
            assert.is_false(ctx:unregisterLifecycleHook("HookA"))
        end)

        it("round-trips serializeServices and deserializeServices across preObjects and postObjects phases", function()
            local log = {}
            local manifest = {
                {
                    key = "PreCtrl",
                    mode = "both",
                    load = function()
                        return {
                            val = 10,
                            serialize = function(self) return { val = self.val } end,
                            deserialize = function(self, d)
                                self.val = d.val
                                log[#log + 1] = "pre:" .. tostring(d.val)
                            end,
                        }
                    end,
                    saveKey = "preCtrl",
                    savePhase = "preObjects",
                },
                {
                    key = "OptionalPostCtrl",
                    mode = "both",
                    load = function()
                        return {
                            val = 20,
                            serialize = function(self) return { val = self.val } end,
                            deserialize = function(self, d)
                                self.val = d.val
                                log[#log + 1] = "post:" .. tostring(d.val)
                            end,
                        }
                    end,
                    saveKey = "optPostCtrl",
                    savePhase = "postObjects",
                    deserializeOptional = true,
                    onPostDeserialize = function(_, st)
                        log[#log + 1] = "postHook:" .. tostring(st.newGame == true)
                    end,
                },
            }

            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
                manifest = manifest,
            })
            ctx:bootstrapControllers({ mode = "test", manifest = manifest })
            ctx:registerLifecycleHook("CustomSub", {
                serialize = function(data) data.customSub = { ok = true } end,
                deserialize = function(load, st)
                    log[#log + 1] = "sub:" .. tostring(load.customSub and load.customSub.ok) .. ":" .. tostring(st.newGame == true)
                end,
            })

            local payload = {}
            ctx:serializeServices(payload, { newGame = false })
            assert.are.same({ val = 10 }, payload.preCtrl)
            assert.are.same({ val = 20 }, payload.optPostCtrl)
            assert.are.same({ ok = true }, payload.customSub)

            -- Deserialize with optPostCtrl omitted -> optional deserialize skipped, onPostDeserialize still runs
            ctx:get("PreCtrl").val = 0
            ctx:get("OptionalPostCtrl").val = 99
            local partialLoad = { preCtrl = { val = 42 }, customSub = { ok = true } }
            ctx:deserializeServices(partialLoad, "preObjects", { newGame = false })
            ctx:deserializeServices(partialLoad, "postObjects", { newGame = false })

            assert.are.equal(42, ctx:get("PreCtrl").val)
            assert.are.equal(99, ctx:get("OptionalPostCtrl").val)
            assert.are.same({ "pre:42", "postHook:false", "sub:true:false" }, log)
        end)

        it("synchronizes state.ctx on setState and routes terrain shims live without stale closures", function()
            local origState = _G.state
            local origCtx = _G.gameContext
            local calls = {}

            local stateA = {
                Terrain = {
                    getTerrainTileOnMouse = function(_, mx, my)
                        calls[#calls + 1] = "A:mouse:" .. mx .. "," .. my
                        return 1, 2
                    end,
                    terrainSetTileAt = function(_, gx, gy)
                        calls[#calls + 1] = "A:set:" .. gx .. "," .. gy
                        return "A"
                    end,
                },
            }
            local stateB = {
                Terrain = {
                    getTerrainTileOnMouse = function(_, mx, my)
                        calls[#calls + 1] = "B:mouse:" .. mx .. "," .. my
                        return 3, 4
                    end,
                    terrainSetTileAt = function(_, gx, gy)
                        calls[#calls + 1] = "B:set:" .. gx .. "," .. gy
                        return "B"
                    end,
                },
            }

            local ok, err = pcall(function()
                local ctx = GameContext:new({
                    state = stateA,
                    mirrorGlobals = true,
                    fallbackToGlobals = true,
                })
                GameContext.setCurrent(ctx)
                assert.are.equal(ctx, stateA.ctx)

                local gx1, gy1 = _G.getTerrainTileOnMouse(10, 20)
                assert.are.equal(1, gx1)
                assert.are.equal(2, gy1)
                assert.are.equal("A", _G.terrainSetTileAt(5, 6))

                ctx:setState(stateB)
                assert.is_nil(stateA.ctx)
                assert.are.equal(ctx, stateB.ctx)

                local gx2, gy2 = _G.getTerrainTileOnMouse(30, 40)
                assert.are.equal(3, gx2)
                assert.are.equal(4, gy2)
                assert.are.equal("B", _G.terrainSetTileAt(7, 8))

                assert.are.same({
                    "A:mouse:10,20",
                    "A:set:5,6",
                    "B:mouse:30,40",
                    "B:set:7,8",
                }, calls)
            end)

            _G.gameContext = origCtx
            _G.state = origState
            assert.is_true(ok, tostring(err))
        end)

        it("supports isolated world metric overrides without touching _G", function()
            local ctx = GameContext:new({
                mirrorGlobals = false,
                fallbackToGlobals = false,
                isoOrigin = { 12, 34 },
                tileDimensions = { 64, 32 },
                chunkDimensions = { 32, 32 },
                mapDimensionsInChunks = { 8, 8 },
            })
            local ix, iy = ctx:getIsoOrigin()
            local tw, th = ctx:getTileDimensions()
            local cw, ch = ctx:getChunkDimensions()
            local mw, mh = ctx:getMapDimensionsInChunks()
            assert.are.same({ 12, 34 }, { ix, iy })
            assert.are.same({ 64, 32 }, { tw, th })
            assert.are.same({ 32, 32 }, { cw, ch })
            assert.are.same({ 8, 8 }, { mw, mh })
        end)

        it("declares reset hooks for SiegeHudOverlay, LedgerOverlay, WallController, and HighlightView", function()
            local byKey = {}
            for _, entry in ipairs(GameContext.CONTROLLER_MANIFEST) do
                byKey[entry.key] = entry
            end
            for _, key in ipairs({ "SiegeHudOverlay", "LedgerOverlay", "WallController", "HighlightView", "ArrowController" }) do
                assert.is_not_nil(byKey[key], "Missing manifest entry for " .. key)
                assert.is_function(byKey[key].reset, "Missing reset hook for " .. key)
            end
        end)
    end)
end)
