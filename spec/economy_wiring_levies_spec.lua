local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local LedgerController = require("objects.Controllers.LedgerController")
local PopularityController = require("objects.Controllers.PopularityController")
local TimeController = require("objects.Controllers.TimeController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

describe("Phase 2: FeudalLevyController Cadence, Alert & Fulfillment UI", function()
    local savedDt
    local savedState

    before_each(function()
        savedDt = _G.dt
        savedState = _G.state

        VariantRegistry.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        PopularityController:initialize()
        TimeController:initialize()
        _G.dt = TimeController.class.TIME_INTERVAL
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.hitboxes = {}
        LedgerOverlay.panelBounds = nil
        LedgerOverlay.alertBounds = nil
    end)

    after_each(function()
        _G.dt = savedDt
        _G.state = savedState

        VariantRegistry.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        PopularityController:initialize()
        TimeController:initialize()
        LedgerOverlay.setVisible(false)
        LedgerOverlay.setTab("ledger")
        LedgerOverlay.hitboxes = {}
        LedgerOverlay.panelBounds = nil
        LedgerOverlay.alertBounds = nil
    end)

    it("schedules a deterministic royal levy automatically at month 6 and month 12 when none are active", function()
        -- Advance from month 1 to month 5: no levy yet
        for _ = 1, 4 do
            TimeController:update()
        end
        assert.are.equal(5, TimeController.month)
        assert.are.equal(0, #FeudalLevyController.getActiveLevies())

        -- Advance to month 6: schedules first royal levy
        TimeController:update()
        assert.are.equal(6, TimeController.month)
        local active = FeudalLevyController.getActiveLevies()
        assert.are.equal(1, #active)
        assert.are.equal("Royal Levy (Year 1000)", active[1].label)
        assert.are.equal(20, active[1].gold)
        assert.are.equal("rye", active[1].variantId)
        assert.are.equal(5, active[1].amount)
        assert.are.equal(4, active[1].monthsRemaining)
        assert.are.equal(2, active[1].penalty)

        -- Fulfill it, then advance to month 12: schedules second levy with rotated variant
        local simState = { gold = 100 }
        assert.is_true(LedgerController:deposit("rye", 5))
        assert.is_true(FeudalLevyController.fulfillLevy(active[1].id, simState, LedgerController))

        for _ = 1, 6 do
            TimeController:update()
        end
        assert.are.equal(12, TimeController.month)
        local active2 = FeudalLevyController.getActiveLevies()
        assert.are.equal(1, #active2)
        assert.are.equal("rye_bread", active2[1].variantId)
    end)

    it("applies overdue popularity penalty when a scheduled levy expires", function()
        -- Advance to month 6 to schedule a levy (4 months due)
        for _ = 1, 5 do
            TimeController:update()
        end
        assert.are.equal(1, #FeudalLevyController.getActiveLevies())
        assert.are.equal(0, FeudalLevyController.getOverduePenalty())

        -- Advance 4 more months -> levy becomes overdue
        for _ = 1, 4 do
            TimeController:update()
        end
        assert.are.equal(2, FeudalLevyController.getOverduePenalty())

        -- Verify PopularityController applies the overdue penalty
        local savedCampfire = _G.campfireFloatPop
        local savedTax = _G.TaxController
        local savedAle = _G.AleController
        local savedRel = _G.ReligionController
        local savedFear = PopularityController.calculateFearFactor
        local RationController = require("objects.Controllers.RationController")
        local savedRationMood = RationController.getMoodLevel
        local actionBar = require("states.ui.ActionBar")
        local savedUpdatePop = actionBar.updatePopularityCount

        _G.state = { popularity = 60 }
        _G.campfireFloatPop = { updateSpeed = function() end }
        _G.TaxController = { getMoodFactor = function() return 0 end }
        _G.AleController = { getAleCoverageStats = function() return 0, 0 end }
        _G.ReligionController = { getCoverageStats = function() return 0, 0 end }
        PopularityController.calculateFearFactor = function() return 0 end
        RationController.getMoodLevel = function() return 0 end
        actionBar.updatePopularityCount = function() end
        PopularityController.timer = PopularityController.class.POPULARITY_INTERVAL

        PopularityController:update()

        assert.are.equal(-2, PopularityController.effects["levyPenalty"])
        assert.are.equal(58, _G.state.popularity)

        _G.campfireFloatPop = savedCampfire
        _G.TaxController = savedTax
        _G.AleController = savedAle
        _G.ReligionController = savedRel
        PopularityController.calculateFearFactor = savedFear
        RationController.getMoodLevel = savedRationMood
        actionBar.updatePopularityCount = savedUpdatePop
    end)

    it("builds accurate levies snapshot, fulfills via handleAction, and consumes overlay clicks", function()
        local levy = FeudalLevyController.scheduleLevy({
            label = "Crown Grain Levy",
            gold = 25,
            variantId = "rye",
            amount = 6,
            monthsDue = 1,
            penalty = 3,
        })
        FeudalLevyController.tickMonth()
        assert.are.equal(3, FeudalLevyController.getOverduePenalty())

        local simState = { gold = 10 }
        assert.is_true(LedgerController:deposit("rye", 6))

        -- Insufficient gold reflected in snapshot and handleAction feedback
        local snap1 = LedgerOverlay.buildLeviesSnapshot(simState, LedgerController)
        assert.are.equal(1, #snap1.levies)
        assert.are.equal(3, snap1.overduePenalty)
        assert.is_false(snap1.canFulfillById[levy.id])

        local okFail, errFail = LedgerOverlay.handleAction(
            { type = "fulfill_levy", levyId = levy.id }, simState, LedgerController
        )
        assert.is_false(okFail)
        assert.are.equal("insufficient_gold", errFail)
        assert.are.equal("Insufficient gold", LedgerOverlay.statusMessage)
        assert.are.equal(6, LedgerController:getBalance("rye"))

        -- Provide enough gold and fulfill via handleAction
        simState.gold = 40
        local snap2 = LedgerOverlay.buildLeviesSnapshot(simState, LedgerController)
        assert.is_true(snap2.canFulfillById[levy.id])

        local okPass = LedgerOverlay.handleAction(
            { type = "fulfill_levy", levyId = levy.id }, simState, LedgerController
        )
        assert.is_true(okPass)
        assert.are.equal("Levy fulfilled", LedgerOverlay.statusMessage)
        assert.are.equal(15, simState.gold)
        assert.are.equal(0, LedgerController:getBalance("rye"))
        assert.are.equal(0, FeudalLevyController.getOverduePenalty())
        assert.are.equal(0, #FeudalLevyController.getActiveLevies())

        -- Overlay mousepressed consumes clicks inside panel bounds and opens levies on alert pill click
        LedgerOverlay.setVisible(false)
        LedgerOverlay.alertBounds = { x = 16, y = 90, w = 178, h = 28 }
        assert.is_true(LedgerOverlay.mousepressed(40, 100, 1))
        assert.is_true(LedgerOverlay.isVisible())
        assert.are.equal("levies", LedgerOverlay.getTab())

        LedgerOverlay.panelBounds = { x = 16, y = 90, w = 340, h = 200 }
        assert.is_true(LedgerOverlay.mousepressed(50, 150, 1))
        assert.is_false(LedgerOverlay.mousepressed(500, 500, 1))
    end)
end)
