local b = require 'busted'
local assert = require 'luassert'
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local ExtendedChains = require("objects.Economy.ExtendedChains")
local LedgerController = require("objects.Controllers.LedgerController")
local TimeController = require("objects.Controllers.TimeController")

describe("Stage 7 hardening regressions", function()
    before_each(function()
        VariantRegistry.reset()
        ExtendedChains.registerVariants()
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        _G.LedgerController = LedgerController
        TimeController:initialize()
    end)

    after_each(function()
        VariantRegistry.reset()
        ExtendedChains.registerVariants()
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        TimeController:initialize()
    end)

    it("prevents same-fief buy/sell arbitrage on high-stock demanded goods", function()
        FiefTradeNetwork.deserialize({
            fiefs = {
                vale_do_trigo = {
                    stock = { strong_ale = 100 },
                    priceModifier = 1.0,
                },
            },
            history = {},
        })
        local buyPrice = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "strong_ale", "buy")
        local sellPrice = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "strong_ale", "sell")
        assert.is_number(buyPrice)
        assert.is_number(sellPrice)
        assert.is_true(buyPrice > sellPrice)
    end)

    it("ignores non-finite priceModifier and validates/caps trade history on deserialize", function()
        local history = {}
        for i = 1, 40 do
            history[i] = {
                fiefId = "vale_do_trigo",
                variantId = "rye",
                side = "buy",
                quantity = 1,
                unitPrice = 4,
                totalPrice = 4,
            }
        end
        history[#history + 1] = {
            fiefId = "vale_do_trigo",
            variantId = "rye",
            side = "invalid_side",
            quantity = 1,
            unitPrice = 4,
            totalPrice = 4,
        }
        FiefTradeNetwork.deserialize({
            fiefs = {
                vale_do_trigo = {
                    stock = { rye = 25 },
                    priceModifier = math.huge,
                },
            },
            history = history,
        })
        local fief = FiefTradeNetwork.getFief("vale_do_trigo")
        assert.are.equal(1.0, fief.priceModifier)
        local restored = FiefTradeNetwork.getHistory()
        assert.are.equal(32, #restored)
    end)

    it("rejects NaN/inf obligations, invalid penalty, and variant-less amount in FeudalLevyController", function()
        local levy1, err1 = FeudalLevyController.scheduleLevy({ gold = 0 / 0 })
        assert.is_nil(levy1)
        assert.are.equal("invalid_obligation", err1)

        local levy2, err2 = FeudalLevyController.scheduleLevy({ gold = math.huge })
        assert.is_nil(levy2)
        assert.are.equal("invalid_obligation", err2)

        local levy3, err3 = FeudalLevyController.scheduleLevy({ gold = 10, penalty = 0 / 0 })
        assert.is_nil(levy3)
        assert.are.equal("invalid_penalty", err3)

        local levy4, err4 = FeudalLevyController.scheduleLevy({ amount = 5 })
        assert.is_nil(levy4)
        assert.are.equal("invalid_variant_obligation", err4)
    end)

    it("recomputes overduePenalty and advances nextId past max id on FeudalLevyController deserialize", function()
        FeudalLevyController.deserialize({
            nextId = 1,
            overduePenalty = 999,
            levies = {
                { id = 5, gold = 10, monthsRemaining = 0, penalty = 3, status = "overdue" },
                { id = 12, gold = 20, monthsRemaining = 2, penalty = 4, status = "pending" },
                { id = 15, gold = 5, monthsRemaining = 0, penalty = 2, status = "bogus" },
            },
        })
        assert.are.equal(3, FeudalLevyController.getOverduePenalty())
        local added = FeudalLevyController.scheduleLevy({ gold = 15, monthsDue = 2 })
        assert.is_table(added)
        assert.are.equal(16, added.id)
    end)

    it("guards TimeController:deserialize against NaN/inf month and refreshes currentMonth", function()
        TimeController.month = 6
        TimeController.currentMonth = TimeController.class.TIME_MONTHS[6]

        TimeController:deserialize({ month = 0 / 0 })
        assert.are.equal(1, TimeController.month)
        assert.are.equal(TimeController.class.TIME_MONTHS[1], TimeController.currentMonth)

        TimeController:deserialize({ month = math.huge })
        assert.are.equal(1, TimeController.month)
        assert.are.equal(TimeController.class.TIME_MONTHS[1], TimeController.currentMonth)

        TimeController:deserialize({ month = 4 })
        assert.are.equal(4, TimeController.month)
        assert.are.equal(TimeController.class.TIME_MONTHS[4], TimeController.currentMonth)
    end)

    it("rejects invalid batches and rolls back extractHoneyAndWax on insufficient honeycomb", function()
        local ok1, err1 = ExtendedChains.weaveLinen(0, LedgerController)
        assert.is_false(ok1)
        assert.are.equal("invalid_amount", err1)

        local ok2, err2 = ExtendedChains.weaveWool(0 / 0, LedgerController)
        assert.is_false(ok2)
        assert.are.equal("invalid_amount", err2)

        LedgerController:deposit("honeycomb", 2)
        local ok3 = ExtendedChains.extractHoneyAndWax(5, LedgerController)
        assert.is_false(ok3)
        assert.are.equal(2, LedgerController:getBalance("honeycomb"))
        assert.are.equal(0, LedgerController:getBalance("honey"))
        assert.are.equal(0, LedgerController:getBalance("beeswax"))
    end)
end)
