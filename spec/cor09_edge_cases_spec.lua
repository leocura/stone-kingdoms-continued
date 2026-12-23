local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local ReligionController = require("objects.Controllers.ReligionController")
local AleController = require("objects.Controllers.AleController")
local JobController = require("objects.Controllers.JobController")
local BuildingManager = require("objects.Controllers.BuildingManager")
local StockpileController = require("objects.Controllers.StockpileController")
local FoodController = require("objects.Controllers.FoodController")
local WeaponController = require("objects.Controllers.WeaponController")
local PathController = require("objects.Controllers.PathController")
local SaveManager = require("objects.Controllers.SaveManager")
local LanguageController = require("objects.Controllers.LanguageController")
local TaxController = require("objects.Controllers.TaxController")
local RationController = require("objects.Controllers.RationController")
local TAXES = require("objects.Enums.Taxes")

describe("COR-09 controller, entity, and state edge cases", function()
    describe("ReligionController", function()
        local origBM, origState
        local ctrl

        before_each(function()
            origBM = _G.BuildingManager
            origState = _G.state
            ctrl = ReligionController.class:new()
        end)

        after_each(function()
            _G.BuildingManager = origBM
            _G.state = origState
        end)

        it("returns 0 coverage and 0 bonus when no blessable buildings exist (no NaN)", function()
            _G.state = { gameTime = 100 }
            _G.BuildingManager = {
                getAllPlayerBuildings = function()
                    return {
                        { class = { name = "Stockpile" }, lastBlessed = 95 },
                        { class = { name = "Chapel" }, lastBlessed = 95 },
                    }
                end
            }
            local coverage, bonus = ctrl:getCoverageStats()
            assert.are.equal(0, coverage)
            assert.are.equal(0, bonus)
            assert.is_true(coverage == coverage) -- not NaN
        end)

        it("excludes non-blessable buildings from blessed count", function()
            _G.state = { gameTime = 100 }
            _G.BuildingManager = {
                getAllPlayerBuildings = function()
                    return {
                        { class = { name = "Stockpile" }, lastBlessed = 95 },
                        { class = { name = "House" }, lastBlessed = -1000 },
                        { class = { name = "Bakery" }, lastBlessed = 90 },
                    }
                end
            }
            local coverage, bonus = ctrl:getCoverageStats()
            assert.are.equal(50, coverage)
            assert.are.equal(2, bonus)
        end)

        it("clears previous alreadyBlessing entries on deserialize", function()
            local oldB = { id = 1 }
            local newB = { id = 2 }
            _G.state = {
                dereferenceObject = function(_, ref)
                    return ref == "new" and newB or nil
                end
            }
            ctrl.alreadyBlessing[oldB] = 10
            ctrl:deserialize({
                updateTimer = 2,
                alreadyBlessing = { { building = "new", timestamp = 42 } }
            })
            assert.is_nil(ctrl.alreadyBlessing[oldB])
            assert.are.equal(42, ctrl.alreadyBlessing[newB])
        end)
    end)

    describe("AleController", function()
        local origState
        local ctrl

        before_each(function()
            origState = _G.state
            ctrl = AleController.class:new()
        end)

        after_each(function()
            _G.state = origState
        end)

        it("returns 0 coverage when population is 0 (no NaN or Inf)", function()
            _G.state = { population = 0 }
            ctrl:registerInn({ partyObj = { animated = true } })
            local coverage, bonus = ctrl:getAleCoverageStats()
            assert.are.equal(0, coverage)
            assert.are.equal(0, bonus)
            assert.is_true(coverage == coverage)
        end)
    end)

    describe("JobController", function()
        local ctrl

        before_each(function()
            ctrl = JobController.class:new()
        end)

        it("removes all matching workplace entries cleanly even with duplicates", function()
            local wpA = { name = "A" }
            local wpB = { name = "B" }
            ctrl:add("Woodcutter", wpA)
            ctrl:add("Woodcutter", wpA)
            ctrl:add("Woodcutter", wpB)
            ctrl:remove("Woodcutter", wpA)
            assert.are.equal(1, #ctrl.list["Woodcutter"])
            assert.are.equal(wpB, ctrl.list["Woodcutter"][1])
        end)

        it("clamps requestedWorkers at 0 in addAvailableWorker", function()
            assert.are.equal(0, ctrl.requestedWorkers)
            ctrl:addAvailableWorker()
            assert.are.equal(0, ctrl.requestedWorkers)
            assert.are.equal(1, ctrl.workers)
        end)
    end)

    describe("BuildingManager", function()
        local origBM

        before_each(function()
            origBM = _G.BuildingManager
        end)

        after_each(function()
            _G.BuildingManager = origBM
        end)

        it("returns nil from getRandomBuilding when no buildings exist", function()
            local emptyBM = BuildingManager.class:new()
            _G.BuildingManager = emptyBM
            local result = emptyBM:getRandomBuilding()
            assert.is_nil(result)
        end)
    end)

    describe("non-square map Y-axis coordinates (misc.lua)", function()
        local origCW, origCH, origWide, origHigh

        before_each(function()
            origCW, origCH = _G.chunkWidth, _G.chunkHeight
            origWide, origHigh = _G.chunksWide, _G.chunksHigh
        end)

        after_each(function()
            _G.chunkWidth, _G.chunkHeight = origCW, origCH
            _G.chunksWide, _G.chunksHigh = origWide, origHigh
        end)

        it("uses chunksHigh and chunkHeight for Y-axis checks and conversion", function()
            _G.chunksWide = 4
            _G.chunksHigh = 2
            _G.chunkWidth = 64
            _G.chunkHeight = 32

            assert.is_true(_G.isChunkCoordinateInsideMap(3, 1))
            assert.is_false(_G.isChunkCoordinateInsideMap(3, 2))

            local cx, cy, lx, ly = _G.getLocalCoordinatesFromGlobal(70, 40)
            assert.are.equal(1, cx)
            assert.are.equal(1, cy)
            assert.are.equal(6, lx)
            assert.are.equal(8, ly)
        end)
    end)

    describe("objects.lua edge cases", function()
        local origState

        before_each(function()
            origState = _G.state
        end)

        after_each(function()
            _G.state = origState
        end)

        it("destroys every object on a tile even when destroy() mutates the tile list", function()
            local destroyed = {}
            local tileList = {}
            _G.state = {
                object = { [0] = { [0] = { [0] = { [0] = tileList } } } }
            }
            local obj1, obj2
            obj1 = {
                destroy = function()
                    destroyed[#destroyed + 1] = "obj1"
                    table.remove(tileList, 1)
                end
            }
            obj2 = {
                destroy = function()
                    destroyed[#destroyed + 1] = "obj2"
                end
            }
            tileList[1] = obj1
            tileList[2] = obj2

            _G.removeObjectAt(0, 0, 0, 0)
            assert.are.same({ "obj1", "obj2" }, destroyed)
            assert.are.equal(0, #_G.state.object[0][0][0][0])
        end)

        it("safely no-ops unregisterAnimatedEntity when chunk table is absent", function()
            _G.state = { chunkObjects = {} }
            assert.has_no.errors(function()
                _G.unregisterAnimatedEntity({ cx = 99, cy = 99 })
            end)
        end)

        it("preserves class name in objectFromSubclassAtGlobal error message", function()
            local ok, err = pcall(function()
                _G.objectFromSubclassAtGlobal(1, 1, "NonExistentClassXYZ")
            end)
            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("NonExistentClassXYZ", 1, true))
        end)
    end)

    describe("storage controllers atomicity and deserialize list clearing", function()
        local origState

        before_each(function()
            origState = _G.state
        end)

        after_each(function()
            _G.state = origState
        end)

        it("StockpileController:take refuses partial mutation when pile quantities are short", function()
            local ctrl = StockpileController.class:new()
            local takeCalls = 0
            local pile = {
                type = "wood",
                quantity = 2,
                id = { parent = { take = function() takeCalls = takeCalls + 1 end } }
            }
            _G.state = { resources = { wood = 5 } }
            ctrl.resources["wood"] = { pile }

            assert.is_false(ctrl:take("wood", 4))
            assert.are.equal(0, takeCalls)
        end)

        it("FoodController:deserialize clears self.list before repopulating", function()
            local ctrl = FoodController.class:new()
            local g1 = { foodpile = {} }
            local g2 = { foodpile = {} }
            _G.state = {
                dereferenceObject = function(_, ref)
                    return ref == "g2" and g2 or g1
                end
            }
            ctrl.list = { g1 }
            ctrl:deserialize({ nodeList = {}, granaryList = { "g2" } })
            assert.are.equal(1, #ctrl.list)
            assert.are.equal(g2, ctrl.list[1])
        end)

        it("WeaponController:deserialize clears self.list before repopulating", function()
            local ctrl = WeaponController.class:new()
            local a1 = { id = 1 }
            local a2 = { id = 2 }
            _G.state = {
                dereferenceObject = function(_, ref)
                    return ref == "a2" and a2 or a1
                end
            }
            ctrl.list = { a1 }
            ctrl:deserialize({ nodeList = {}, rawWeapon = {}, armouryList = { "a2" } })
            assert.are.equal(1, #ctrl.list)
            assert.are.equal(a2, ctrl.list[1])
        end)
    end)

    describe("PathController cache safety", function()
        local origChannel
        local ctrl

        before_each(function()
            origChannel = _G.channel
            local q = {}
            _G.channel = {
                request = { push = function(_, item) q[#q + 1] = item end },
                receive = {
                    items = {},
                    push = function(self, item) self.items[#self.items + 1] = item end,
                    pop = function(self) return table.remove(self.items, 1) end,
                },
            }
            ctrl = PathController.class:new()
        end)

        after_each(function()
            _G.channel = origChannel
        end)

        it("clears pending UUID callbacks on invalidateCache and ignores late replies", function()
            local called = false
            ctrl:requestPathToMultipleGoalsWithWalkableTargetArea(
                1, 1, { { x = 2, y = 2 } }, { { 1, 1 } },
                function() called = true end
            )
            local uuid = next(ctrl.onPathFoundCallbacks)
            assert.is_string(uuid)
            ctrl:invalidateCache()
            assert.is_nil(next(ctrl.onPathFoundCallbacks))

            _G.channel.receive:push(bitser.dumps({ uuid = uuid, found = true, nodes = { { 1, 1 } } }))
            assert.has_no.errors(function()
                ctrl:update()
            end)
            assert.is_false(called)
        end)

        it("returns a defensive copy from getPath so caller mutation does not corrupt cache", function()
            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 3, ey = 3, found = true,
                nodes = { { 1, 1 }, { 2, 2 }, { 3, 3 } },
            }))
            ctrl:update()
            local first = ctrl:getPath(1, 1, 3, 3)
            table.remove(first, 1)
            local second = ctrl:getPath(1, 1, 3, 3)
            assert.are.equal(3, #second)
        end)
    end)

    describe("SaveManager load safety", function()
        local origState

        before_each(function()
            origState = _G.state
        end)

        after_each(function()
            _G.state = origState
        end)

        it("does not mutate _G.state.newGame when requested save does not exist", function()
            local sm = SaveManager.class:new()
            sm.savefiles = {}
            _G.state = { newGame = true, load = function() end }
            sm:load("does_not_exist")
            assert.is_true(_G.state.newGame)
        end)

        it("wraps around in getNextFreeName when lastNameIndex is past 1000", function()
            local sm = SaveManager.class:new()
            sm.savefiles = { { name = "savefile 2" } }
            sm.lastNameIndex = 1001
            assert.are.equal("savefile 1", sm:getNextFreeName())
        end)
    end)

    describe("LanguageController fallback", function()
        local origLang, origAll, origLines

        before_each(function()
            origLang = LanguageController.currentLanguage
            origAll = LanguageController.allTranslations
            origLines = LanguageController.lines
        end)

        after_each(function()
            LanguageController.currentLanguage = origLang
            LanguageController.allTranslations = origAll
            LanguageController.lines = origLines
        end)

        it("falls back to ENG instead of throwing on unknown locale", function()
            LanguageController:initialize()
            LanguageController.currentLanguage = "ZZZ_UNKNOWN"
            local ok = LanguageController:loadLanguage()
            assert.is_false(ok)
            assert.is_table(LanguageController.lines)
            assert.is_table(LanguageController.lines.settings)
        end)
    end)

    describe("TaxController autoTax deadband fix", function()
        local origState, origTax, origCampfire, origDt

        before_each(function()
            origState = _G.state
            origTax = _G.TaxController
            origCampfire = _G.campfire
            origDt = _G.dt
        end)

        after_each(function()
            _G.state = origState
            _G.TaxController = origTax
            _G.campfire = origCampfire
            _G.dt = origDt
        end)

        it("sets NoTaxes when popularity is 50 or 51 under autoTax", function()
            local ctrl = TaxController.class:new()
            _G.TaxController = ctrl
            _G.campfire = { peasants = 0 }
            _G.state = { gold = 100, population = 10, popularity = 51 }
            _G.dt = TaxController.class.TAX_INTERVAL
            ctrl.autoTax = true
            ctrl:setTaxLevel(TAXES.HighTaxes)
            ctrl.goldFactor = 1.0

            ctrl:update()
            assert.are.equal(TaxController.class.TAX_LEVELS[TAXES.NoTaxes], ctrl:getTaxLevel())
        end)
    end)

    describe("RationController pause-aware hover timer", function()
        local origDt

        before_each(function()
            origDt = _G.dt
        end)

        after_each(function()
            _G.dt = origDt
        end)

        it("does not decrement granary hover timer when _G.dt is 0 (paused)", function()
            local ctrl = RationController.class:new()
            local exited = false
            local fakeGranary = { exitHover = function() exited = true end }
            ctrl.granaries[fakeGranary] = 0.5
            ctrl.timer = 0
            _G.dt = 0
            ctrl:update()
            assert.is_false(exited)
            assert.are.equal(0.5, ctrl.granaries[fakeGranary])
        end)
    end)
end)
