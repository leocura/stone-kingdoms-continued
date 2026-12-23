local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

describe("Phase 0 tactical fixes", function()
    describe("G-01: Peasant tryToGetAJob casing", function()
        it("triggers getAJob when a peasant queued before Waiting enters Waiting", function()
            local Peasant = require("objects.Units.Peasant")
            local calledGetAJob = 0

            local peasant = Peasant:allocate()
            peasant.state = "Going to campfire"
            peasant.pathState = "No path"
            peasant.gx = 10
            peasant.gy = 10
            peasant.tryToGetAJob = false
            peasant.reachedWaypoint = function() return false end
            peasant.updateDirection = function() end
            peasant.move = function() end

            -- Calling getAJob before Waiting must queue tryToGetAJob
            peasant:getAJob()
            assert.is_true(peasant.tryToGetAJob)
            assert.is_nil(peasant.tryTogetAJob)

            -- Once peasant transitions to Waiting, update() must invoke getAJob()
            peasant.state = "Waiting"
            peasant.getAJob = function(self)
                calledGetAJob = calledGetAJob + 1
                self.state = "Going to door"
            end
            peasant:update()
            assert.are.equal(1, calledGetAJob)
            assert.are.equal("Going to door", peasant.state)
            assert.is_false(peasant.tryToGetAJob)
        end)

        it("sets tryToGetAJob on peasant released via Campfire:getFreePeasant()", function()
            local Campfire = require("objects.Structures.Campfire")
            local fakePeasant = { state = "Waiting" }
            local fakeCampfire = Campfire:allocate()
            fakeCampfire.freeSpots = _G.newAutotable(2)
            fakeCampfire.freeSpots[0][0] = fakePeasant
            fakeCampfire.peasants = 1
            fakeCampfire.animatedAlias = {
                animated = true,
                offsetY = -38,
                render = function() end,
                cx = 0, cy = 0, i = 0, o = 0,
            }
            local Structure = require("objects.Structure")
            local savedRender = Structure.render
            Structure.render = function() end

            local ok, res = pcall(function()
                return fakeCampfire:getFreePeasant()
            end)
            Structure.render = savedRender
            assert.is_true(ok, tostring(res))
            assert.are.equal(fakePeasant, res)
            assert.is_true(fakePeasant.tryToGetAJob)
            assert.is_nil(fakePeasant.tryTogetAJob)
        end)
    end)

    describe("G-03 / AF-01: Overdue levy popularity monthly cadence and UI warning", function()
        it("applies overdue levy penalty once per 30s month rather than every 3s tick", function()
            local FeudalLevyController = require("objects.Economy.FeudalLevyController")
            local PopularityController = require("objects.Controllers.PopularityController")
            local RationController = require("objects.Controllers.RationController")
            local actionBar = require("states.ui.ActionBar")

            FeudalLevyController.reset()
            FeudalLevyController.scheduleLevy({
                label = "Crown Grain Levy",
                gold = 50,
                monthsDue = 1,
                penalty = 2,
            })
            FeudalLevyController.tickMonth()
            assert.are.equal(2, FeudalLevyController.getOverduePenalty())

            local savedState = _G.state
            local savedCampfire = _G.campfireFloatPop
            local savedTax = _G.TaxController
            local savedAle = _G.AleController
            local savedRel = _G.ReligionController
            local savedFear = PopularityController.calculateFearFactor
            local savedRationMood = RationController.getMoodLevel
            local savedUpdatePop = actionBar.updatePopularityCount
            local savedDt = _G.dt

            _G.state = { popularity = 60 }
            _G.campfireFloatPop = { updateSpeed = function() end }
            _G.TaxController = { getMoodFactor = function() return 0 end }
            _G.AleController = { getAleCoverageStats = function() return 0, 0 end }
            _G.ReligionController = { getCoverageStats = function() return 0, 0 end }
            PopularityController.calculateFearFactor = function() return 0 end
            RationController.getMoodLevel = function() return 0 end
            actionBar.updatePopularityCount = function() end
            PopularityController.timer = 0
            PopularityController.levyPenaltyTimer = 0
            _G.dt = PopularityController.class.POPULARITY_INTERVAL

            local ok, err = pcall(function()
                -- Advance 30 seconds (10 ticks of 3s each)
                for _ = 1, 10 do
                    PopularityController:update()
                end
                -- Must drop by 2 (single monthly penalty), NOT 20
                assert.are.equal(58, _G.state.popularity)
                assert.are.equal(-2, PopularityController.effects["levyPenalty"])
            end)

            _G.state = savedState
            _G.campfireFloatPop = savedCampfire
            _G.TaxController = savedTax
            _G.AleController = savedAle
            _G.ReligionController = savedRel
            PopularityController.calculateFearFactor = savedFear
            RationController.getMoodLevel = savedRationMood
            actionBar.updatePopularityCount = savedUpdatePop
            _G.dt = savedDt
            FeudalLevyController.reset()
            assert.is_true(ok, tostring(err))
        end)

        it("exposes monthly penalty cadence and grace warning in LedgerOverlay snapshot", function()
            local FeudalLevyController = require("objects.Economy.FeudalLevyController")
            local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

            FeudalLevyController.reset()
            FeudalLevyController.scheduleLevy({
                label = "Grace Test Levy",
                gold = 10,
                monthsDue = 1,
                penalty = 2,
            })

            local snap = LedgerOverlay.buildLeviesSnapshot({ gold = 0 }, nil)
            assert.are.equal("month", snap.penaltyCadence)
            assert.is_true(snap.hasGraceWarning)
            FeudalLevyController.reset()
        end)
    end)

    describe("G-05: CampfireFloatPop deserialize preserves redAnimation vs greenAnimation", function()
        it("keeps redAnimation bound to red identifier after saving at popularity >= 50", function()
            local Campfire = require("objects.Structures.Campfire")
            local State = require("objects.State")
            local savedState = _G.state
            local savedCampfireFloatPop = _G.campfireFloatPop
            local savedSpawnX, savedSpawnY = _G.spawnPointX, _G.spawnPointY

            _G.state = State:new()
            _G.state.popularity = 60
            _G.spawnPointX = 10
            _G.spawnPointY = 10

            local ok, err = pcall(function()
                local cf = Campfire:new(10, 10)
                assert.is_not_nil(cf)
                local fp = _G.campfireFloatPop
                assert.is_not_nil(fp)
                assert.are.equal("Peasants coming float", fp.animation.animationIdentifier)

                local serialized = fp:serialize()
                local restored = fp.class:deserialize(serialized)

                assert.are.equal("Peasants coming float", restored.animation.animationIdentifier)
                assert.are.equal("Peasants coming float", restored.greenAnimation.animationIdentifier)
                assert.are.equal("Peasants leaving float", restored.redAnimation.animationIdentifier)
                assert.are_not.equal(restored.greenAnimation, restored.redAnimation)

                -- Drop popularity below 50: updateSpeed must switch to redAnimation
                _G.state.popularity = 30
                restored:updateSpeed(0.5)
                assert.are.equal("Peasants leaving float", restored.animation.animationIdentifier)
                assert.are.equal(restored.redAnimation, restored.animation)
            end)

            if _G.state and _G.state.destroy then
                _G.state:destroy()
            end
            _G.state = savedState
            _G.campfireFloatPop = savedCampfireFloatPop
            _G.spawnPointX, _G.spawnPointY = savedSpawnX, savedSpawnY
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("G-08: Unconditional dt clamping and active incremental GC", function()
        it("clamps 5 consecutive large dt=1.0 frames unconditionally and keeps GC running", function()
            for _ = 1, 5 do
                local clamped = _G.clampFrameDt(1.0)
                assert.is_true(clamped <= 0.05)
                assert.are.equal(0.016, clamped)
            end
            assert.are.equal(0.016, _G.clampFrameDt(0.016))
            assert.are.equal(0, _G.clampFrameDt(-1))

            -- Calling manualGc with disableOtherwise=false must leave GC active
            collectgarbage("stop")
            _G.manualGc(0, 256, false)
            if collectgarbage("isrunning") ~= nil then
                assert.is_true(collectgarbage("isrunning"))
            end
        end)
    end)

    describe("V-02: LedgerOverlay category icons exist on disk", function()
        it("maps every category in ICON_PATHS_BY_CATEGORY to an existing asset file", function()
            local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
            assert.is_table(LedgerOverlay.ICON_PATHS_BY_CATEGORY)
            local count = 0
            for cat, path in pairs(LedgerOverlay.ICON_PATHS_BY_CATEGORY) do
                count = count + 1
                local info = love.filesystem.getInfo(path)
                assert.is_not_nil(info, "Missing icon file for category " .. tostring(cat) .. ": " .. tostring(path))
            end
            assert.is_true(count >= 6)
        end)
    end)
end)
