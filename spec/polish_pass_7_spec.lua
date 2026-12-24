local b = require("busted")
local describe, it, assert, before_each, after_each = b.describe, b.it, b.assert, b.before_each, b.after_each

local State = require("objects.State")
local RallySpotMixin = require("objects.Mixins.RallySpotMixin")
local Ox = require("objects.Units.Ox")
local RationController = require("objects.Controllers.RationController")
local FoodController = require("objects.Controllers.FoodController")
local WeaponController = require("objects.Controllers.WeaponController")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")

describe("Polish Pass 7: RallySpotMixin, Ox, Economy Controller Validation & Video Config", function()
    describe("Issue 1: RallySpotMixin occupied spot load & stale stub reclamation", function()
        local TestBarracks
        local savedState
        local savedSoldiers

        before_each(function()
            savedState = _G.state
            savedSoldiers = _G.soldiers
            _G.soldiers = 0

            TestBarracks = _G.class("PolishPass7TestBarracks")
            TestBarracks.static.RALLY_SPOT_CONFIG = {
                minX = 0,
                maxX = 1,
                minY = 0,
                maxY = 0,
                orientation = "south",
            }
            TestBarracks:include(RallySpotMixin)
            function TestBarracks:initialize(gx, gy)
                self.gx = gx
                self.gy = gy
                self:initRallySpots()
            end
        end)

        after_each(function()
            _G.state = savedState
            _G.soldiers = savedSoldiers
        end)

        it("dereferences _ref and legacy id stubs on loadRallySpots and preserves live occupants", function()
            local s1 = { id = "soldier_live_1", health = 100, gx = 10, gy = 20, state = "Idle" }
            local s2 = { id = "soldier_live_2", health = 100, gx = 11, gy = 20, state = "Idle" }
            local byId = {
                soldier_live_1 = s1,
                soldier_live_2 = s2,
            }
            _G.state = {
                map = { isWalkable = function() return true end },
                serializeObject = function(_, obj)
                    return { _ref = obj.id, info = tostring(obj.id) }
                end,
                dereferenceObject = function(_, ref)
                    local key = ref._ref or ref.id
                    return byId[key]
                end,
            }

            local b1 = TestBarracks:new(10, 20)
            local gx1, gy1 = b1:getNextFreeSpot(s1)
            local gx2, gy2 = b1:getNextFreeSpot(s2)
            assert.are.equal(10, gx1)
            assert.are.equal(20, gy1)
            assert.are.equal(11, gx2)
            assert.are.equal(20, gy2)
            assert.is_false(b1:hasFreeRallySpot())

            local serialized = b1:serializeRallySpots()
            assert.are.equal("soldier_live_1", serialized[0][0]._ref)
            assert.is_nil(serialized[0][0].id)
            -- Also simulate a legacy { id = ... } stub in the second spot
            serialized[1][0] = { id = "soldier_live_2" }

            local restored = TestBarracks:allocate()
            restored.gx = 10
            restored.gy = 20
            restored:loadRallySpots(serialized)

            assert.are.equal(s1, restored.freeSpots[0][0])
            assert.are.equal(s2, restored.freeSpots[1][0])
            assert.is_false(restored:hasFreeRallySpot())
        end)

        it("frees spots when dereferenceObject errors, returns nil, or resolves a dead/stale occupant", function()
            local deadSoldier = { id = "soldier_dead", health = 0, dead = true, gx = 10, gy = 20, state = "Dead" }
            _G.state = {
                map = { isWalkable = function() return true end },
                dereferenceObject = function(_, ref)
                    if ref._ref == "missing_ref" then
                        error("Couldn't dereference object")
                    elseif ref._ref == "dead_ref" then
                        return deadSoldier
                    end
                    return nil
                end,
            }

            local restored = TestBarracks:allocate()
            restored.gx = 10
            restored.gy = 20
            restored:loadRallySpots({
                [0] = { [0] = { _ref = "missing_ref", info = "ghost" } },
                [1] = { [0] = { _ref = "dead_ref", info = "dead" } },
            })

            assert.is_true(restored.freeSpots[0][0])
            assert.is_true(restored.freeSpots[1][0])
            assert.is_true(restored:hasFreeRallySpot())
        end)

        it("reclaims unresolved _ref stubs via reclaimStaleSpots and omits stale occupants during serialize", function()
            _G.state = {
                map = { isWalkable = function() return true end },
                serializeObject = function(_, obj)
                    return { _ref = obj.id }
                end,
            }

            local b1 = TestBarracks:new(10, 20)
            b1.freeSpots[0][0] = { _ref = "leaked_stub", info = "legacy" }
            b1.freeSpots[1][0] = { id = "dead_1", health = 0, state = "Dead" }

            -- serializeRallySpots converts stale occupants back to walkability
            local serialized = b1:serializeRallySpots()
            assert.is_true(serialized[0][0])
            assert.is_true(serialized[1][0])

            -- reclaimStaleSpots frees both spots
            local reclaimed = b1:reclaimStaleSpots()
            assert.are.equal(2, reclaimed)
            assert.is_true(b1:hasFreeRallySpot())
        end)
    end)

    describe("Issue 2: Ox load/update nil guards & stone loss prevention", function()
        local savedState
        local savedStockpile
        local savedDt

        before_each(function()
            savedState = _G.state
            savedStockpile = _G.stockpile
            savedDt = _G.dt
            _G.state = State:new()
            _G.dt = 0.5
        end)

        after_each(function()
            _G.stockpile = savedStockpile
            _G.dt = savedDt
            if _G.state and _G.state.destroy then
                _G.state:destroy()
            end
            _G.state = savedState
        end)

        it("falls back safely in Ox:load when animationIdentifier is unknown or missing", function()
            local ox = Ox:new(20, 20, nil)
            local data = ox:serialize()
            data.animation = { animationIdentifier = "nonexistent_anim_id", position = 1, timer = 0 }
            data.state = "Going to stockpile"
            data.carriedStone = nil

            local loaded = Ox:allocate()
            assert.has_no.errors(function()
                loaded:load(data)
            end)
            assert.is_not_nil(loaded.animation)
            assert.are.equal(8, loaded.carriedStone)
        end)

        it("handles nil workplace cleanly in Ox:update without crashing", function()
            local ox = Ox:new(20, 20, nil)
            ox.state = "Go to workplace"
            assert.has_no.errors(function()
                ox:update()
            end)
            assert.are.equal("Idle", ox.state)

            -- Arrival at workplace when workplace was removed mid-trip
            ox.state = "Going to workplace"
            ox.reachedWaypoint = function() return true end
            ox.reachedPathEnd = function() return true end
            ox.move = function() end
            ox.clearPath = function() end
            assert.has_no.errors(function()
                ox:update()
            end)
            assert.are.equal("Idle", ox.state)
        end)

        it("waits cleanly when stockpile.nodeList is empty and preserves remaining stone when stockpile is full", function()
            local workplace = { gx = 10, gy = 10, quantity = 8, update = function() end }
            local ox = Ox:new(11, 13, workplace)
            ox.requestPath = function(self) self.pathRequested = true end
            ox.move = function() end
            ox.clearPath = function() end

            ox:sendToStockpile()
            assert.are.equal("Go to stockpile", ox.state)
            assert.are.equal(8, ox.carriedStone)
            assert.are.equal(0, workplace.quantity)

            -- Empty nodeList: must remain in "Go to stockpile" instead of stalling in "Going to stockpile"
            _G.stockpile = { nodeList = {}, store = function() return false end }
            ox:update()
            assert.are.equal("Go to stockpile", ox.state)
            assert.is_nil(ox.pathRequested)

            -- Stockpile node appears: now transitions to "Going to stockpile"
            local capacity = 3
            local storedTotal = 0
            _G.stockpile = {
                nodeList = { { gx = 15, gy = 15 } },
                store = function(_, res)
                    if res == "stone" and capacity > 0 then
                        capacity = capacity - 1
                        storedTotal = storedTotal + 1
                        return true
                    end
                    return false
                end,
            }
            ox:update()
            assert.are.equal("Going to stockpile", ox.state)
            assert.is_true(ox.pathRequested)

            -- Arrive at stockpile with only 3 capacity: stores 3, keeps 5, waits for stockpile
            ox.reachedWaypoint = function() return true end
            ox.reachedPathEnd = function() return true end
            ox:update()
            assert.are.equal(3, storedTotal)
            assert.are.equal(5, ox.carriedStone)
            assert.are.equal("Waiting for stockpile", ox.state)

            -- Round-trip serialize/load preserves carriedStone and Waiting for stockpile state
            local saved = ox:serialize()
            assert.are.equal(5, saved.carriedStone)
            local restored = Ox:allocate()
            restored:load(saved)
            assert.are.equal(5, restored.carriedStone)
            assert.are.equal("Waiting for stockpile", restored.state)

            -- Capacity frees up: retry delivers remaining 5 stone and returns to workplace
            capacity = 10
            ox:update()
            assert.are.equal(8, storedTotal)
            assert.are.equal(0, ox.carriedStone)
            assert.are.equal("Go to workplace", ox.state)
        end)
    end)

    describe("Issue 3: RationController, FoodController & WeaponController validation hardening", function()
        local savedState

        before_each(function()
            savedState = _G.state
            RationController:initialize()
        end)

        after_each(function()
            _G.state = savedState
            RationController:initialize()
        end)

        it("RationController:setRationLevel rejects invalid levels without mutating state", function()
            assert.is_true(RationController:setRationLevel("ExtraRations"))
            local prevLevel = RationController.rationLevel
            local prevMood = RationController.moodFoodFactor
            local prevTier = RationController.tiers.commoners

            local ok1, err1 = RationController:setRationLevel("RoyalBanquet")
            assert.is_false(ok1)
            assert.are.equal("invalid_level", err1)

            local ok2, err2 = RationController:setRationLevel(nil)
            assert.is_false(ok2)
            assert.are.equal("invalid_level", err2)

            local ok3, err3 = RationController:setRationLevel(123)
            assert.is_false(ok3)
            assert.are.equal("invalid_level", err3)

            assert.are.equal(prevLevel, RationController.rationLevel)
            assert.are.equal(prevMood, RationController.moodFoodFactor)
            assert.are.equal(prevTier, RationController.tiers.commoners)
        end)

        it("RationController:deserialize filters invalid food enum strings from recentConsumedFoods", function()
            RationController:deserialize({
                rationLevel = RationController.class.RATION_LEVELS.NormalRations,
                recentConsumedFoods = { FOOD.apples, "dragonfruit", 42, FOOD.bread, "mystery_stew" },
            })
            assert.are.same({ FOOD.apples, FOOD.bread }, RationController.recentConsumedFoods)
            assert.are.equal(2, RationController:getConsumedFoodVarietyCount())
        end)

        it("FoodController:deserialize validates granary refs, foodpile tables, FOOD enums, and quantities", function()
            local ctrl = FoodController.class:new()
            local validPile = { type = FOOD.bread, quantity = 5, key = 1 }
            local badEnumPile = { type = "not_a_food", quantity = 5, key = 2 }
            local nanQtyPile = { type = FOOD.apples, quantity = 0 / 0, key = 3 }
            local zeroQtyPile = { type = FOOD.cheese, quantity = 0, key = 4 }
            local noKeyPile = { type = FOOD.meat, quantity = 3 }

            local goodGranary = {
                foodpile = { validPile, badEnumPile, nanQtyPile, zeroQtyPile, noKeyPile, "garbage_entry" },
            }
            local brokenGranary = { foodpile = "not_a_table" }

            _G.state = {
                dereferenceObject = function(_, ref)
                    if ref == "throw_ref" then
                        error("dangling granary")
                    elseif ref == "good_ref" then
                        return goodGranary
                    elseif ref == "broken_ref" then
                        return brokenGranary
                    end
                    return nil
                end,
            }

            assert.has_no.errors(function()
                ctrl:deserialize({
                    nodeList = { { gx = 5, gy = 6 }, "bad_node", { gx = "x", gy = 1 } },
                    granaryList = { "good_ref", "throw_ref", "missing_ref", "broken_ref" },
                })
            end)

            assert.are.equal(1, #ctrl.nodeList)
            assert.are.equal(2, #ctrl.list)
            assert.are.equal(validPile, ctrl.food[FOOD.bread][1])
            assert.is_nil(ctrl.food["not_a_food"])
            assert.is_nil(ctrl.food[FOOD.apples][3])
            assert.is_nil(ctrl.food[FOOD.cheese][4])
            assert.is_nil(next(ctrl.food[FOOD.meat]))
        end)

        it("WeaponController:deserialize validates WEAPON enums, pile fields, deref errors, and compacts buckets", function()
            local ctrl = WeaponController.class:new()
            local validObj = { id = "pile_obj_1" }
            local validArmoury = { id = "armoury_1" }

            _G.state = {
                dereferenceObject = function(_, ref)
                    if ref == "bad_id" then
                        error("missing weapon pile obj")
                    elseif ref == "ok_id" then
                        return validObj
                    elseif ref == "armoury_ok" then
                        return validArmoury
                    end
                    return nil
                end,
            }

            assert.has_no.errors(function()
                ctrl:deserialize({
                    nodeList = { { gx = 10, gy = 12 }, { gx = 0 / 0, gy = 1 }, 99 },
                    armouryList = { "armoury_ok", "bad_id", "nil_ref" },
                    rawWeapon = {
                        [WEAPON.bow] = {
                            { id = "bad_id", quantity = 4 },
                            { id = "ok_id", quantity = -3 },
                            { id = "ok_id", quantity = 0 / 0 },
                            "not_a_pile",
                            { id = "ok_id", quantity = 6, key = 1 },
                        },
                        laser_cannon = {
                            { id = "ok_id", quantity = 99 },
                        },
                        [WEAPON.sword] = "not_a_list",
                    },
                })
            end)

            assert.are.equal(1, #ctrl.nodeList)
            assert.are.equal(1, #ctrl.list)
            assert.are.equal(validArmoury, ctrl.list[1])
            assert.is_nil(ctrl.weapons.laser_cannon)
            assert.are.equal(1, #ctrl.weapons[WEAPON.bow])
            assert.are.equal(validObj, ctrl.weapons[WEAPON.bow][1].id)
            assert.are.equal(6, ctrl.weapons[WEAPON.bow][1].quantity)
            assert.are.equal(0, #ctrl.weapons[WEAPON.sword])
        end)
    end)

    describe("Issue 4: config_file.lua & conf.lua video validation and startup wiring", function()
        local config = require("config_file")
        local ini = require("libraries.inifile")
        local savedIniParse
        local savedIniSave
        local savedGetInfo
        local savedSetIdentity
        local savedVideo
        local savedSound

        local function copyTable(t)
            local out = {}
            for k, v in pairs(t) do
                out[k] = v
            end
            return out
        end

        before_each(function()
            savedIniParse = ini.parse
            savedIniSave = ini.save
            savedGetInfo = love.filesystem.getInfo
            savedSetIdentity = love.filesystem.setIdentity
            savedVideo = copyTable(config.video)
            savedSound = copyTable(config.sound)
            ini.save = function() end
            love.filesystem.getInfo = function() return { type = "file" } end
            love.filesystem.setIdentity = function() end
        end)

        after_each(function()
            ini.parse = savedIniParse
            ini.save = savedIniSave
            love.filesystem.getInfo = savedGetInfo
            love.filesystem.setIdentity = savedSetIdentity
            for k in pairs(config.video) do
                config.video[k] = nil
            end
            for k, v in pairs(savedVideo) do
                config.video[k] = v
            end
            for k in pairs(config.sound) do
                config.sound[k] = nil
            end
            for k, v in pairs(savedSound) do
                config.sound[k] = v
            end
        end)

        it("includes resizable=true by default and sanitizes invalid numeric/boolean video fields", function()
            ini.parse = function()
                return {
                    video = {
                        resolutionWidth = -100,
                        resolutionHeight = "1080p",
                        display = 0,
                        vsync = "yes",
                        fullscreen = 1,
                        borderless = "nope",
                        resizable = "invalid",
                        fullscreenType = "windowed_magic",
                        useNewTerrainRenderer = 42,
                    },
                    sound = {
                        master = 0 / 0,
                        effects = 150,
                        music = -10,
                        speech = "loud",
                    },
                }
            end

            config:new()

            assert.are.equal(0, config.video.resolutionWidth)
            assert.are.equal(0, config.video.resolutionHeight)
            assert.are.equal(1, config.video.display)
            assert.is_true(config.video.vsync)
            assert.is_true(config.video.fullscreen)
            assert.is_false(config.video.borderless)
            assert.is_true(config.video.resizable)
            assert.are.equal("desktop", config.video.fullscreenType)
            assert.is_true(config.video.useNewTerrainRenderer)
            assert.are.equal(100, config.sound.master)
            assert.are.equal(100, config.sound.effects)
            assert.are.equal(100, config.sound.music)
            assert.are.equal(100, config.sound.speech)
        end)

        it("preserves valid custom video values, floors fractional ints, and recovers from corrupt ini.parse", function()
            ini.parse = function()
                return {
                    video = {
                        resolutionWidth = 1920.9,
                        resolutionHeight = 1080.4,
                        display = 2.7,
                        vsync = false,
                        fullscreen = false,
                        borderless = true,
                        resizable = false,
                        fullscreenType = "exclusive",
                    },
                }
            end

            config:new()
            assert.are.equal(1920, config.video.resolutionWidth)
            assert.are.equal(1080, config.video.resolutionHeight)
            assert.are.equal(2, config.video.display)
            assert.is_false(config.video.vsync)
            assert.is_false(config.video.fullscreen)
            assert.is_true(config.video.borderless)
            assert.is_false(config.video.resizable)
            assert.are.equal("exclusive", config.video.fullscreenType)

            -- Corrupt ini.parse throwing an error falls back cleanly to defaults
            ini.parse = function()
                error("corrupt ini syntax")
            end
            assert.has_no.errors(function()
                config:new()
            end)
            assert.is_true(config.video.resizable)
            assert.are.equal("desktop", config.video.fullscreenType)
        end)

        it("conf.lua applies config.video.fullscreenType and config.video.resizable (with CLI override)", function()
            local prevArg = _G.arg
            local prevTestMode = _G.testMode
            local prevDebugMode = _G.debugMode
            local prevLang = _G.currentLang

            local confChunk = assert(love.filesystem.load("conf.lua"))
            confChunk()

            config.video.fullscreenType = "exclusive"
            config.video.resizable = false
            _G.arg = {}
            local t = { window = {}, modules = {} }
            love.conf(t)

            assert.are.equal("exclusive", t.window.fullscreentype)
            assert.is_false(t.window.resizable)

            -- CLI --resize true overrides config.video.resizable
            _G.arg = { "--resize", "true" }
            local t2 = { window = {}, modules = {} }
            love.conf(t2)
            assert.is_true(t2.window.resizable)

            -- Nil resizable falls back to true, invalid fullscreenType falls back to "desktop"
            config.video.resizable = nil
            config.video.fullscreenType = "bogus"
            _G.arg = {}
            local t3 = { window = {}, modules = {} }
            love.conf(t3)
            assert.is_true(t3.window.resizable)
            assert.are.equal("desktop", t3.window.fullscreentype)

            _G.arg = prevArg
            _G.testMode = prevTestMode
            _G.debugMode = prevDebugMode
            _G.currentLang = prevLang
        end)
    end)
end)
