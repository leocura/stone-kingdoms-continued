local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local LedgerController = require("objects.Controllers.LedgerController")
local TimeController = require("objects.Controllers.TimeController")

describe("P1-3: Off-Map Fief Trade Network & Feudal Levies", function()
    before_each(function()
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        TimeController:initialize()
    end)

    after_each(function()
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        LedgerController:initialize()
        TimeController:initialize()
    end)

    describe("FiefTradeNetwork", function()
        it("prices specialty goods cheaper to buy and demanded goods higher to sell", function()
            local buyGrainAtGrainFief = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "fine_wheat", "buy")
            local sellAleAtGrainFief = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "strong_ale", "sell")
            local sellGrainAtGrainFief = FiefTradeNetwork.getUnitPrice("vale_do_trigo", "fine_wheat", "sell")

            assert.is_number(buyGrainAtGrainFief)
            assert.is_true(sellAleAtGrainFief > sellGrainAtGrainFief)
            assert.is_true(buyGrainAtGrainFief < 6) -- discounted specialty
        end)

        it("executes buy and sell orders atomically across gold, ledger, and fief stock", function()
            local simState = { gold = 100 }
            assert.is_true(LedgerController:setCategoryCapacity("grain", 10))

            -- Exceeds grain ledger capacity -> gold and fief stock unchanged
            local okCap, errCap = FiefTradeNetwork.executeOrder(
                "vale_do_trigo", "rye", "buy", 11, simState, LedgerController
            )
            assert.is_false(okCap)
            assert.are.equal("capacity_exceeded", errCap)
            assert.are.equal(100, simState.gold)

            -- Valid buy order
            local okBuy, receipt = FiefTradeNetwork.executeOrder(
                "vale_do_trigo", "rye", "buy", 5, simState, LedgerController
            )
            assert.is_true(okBuy)
            assert.are.equal(5, LedgerController:getBalance("rye"))
            assert.are.equal(100 - receipt.totalPrice, simState.gold)
            assert.are.equal(55, FiefTradeNetwork.getFief("vale_do_trigo").stock.rye)

            -- Insufficient gold leaves ledger unchanged
            simState.gold = 0
            local okGold, errGold = FiefTradeNetwork.executeOrder(
                "vale_do_trigo", "barley", "buy", 5, simState, LedgerController
            )
            assert.is_false(okGold)
            assert.are.equal("insufficient_gold", errGold)
            assert.are.equal(0, LedgerController:getBalance("barley"))

            -- Sell order
            assert.is_true(LedgerController:deposit("strong_ale", 2))
            local okSell, sellReceipt = FiefTradeNetwork.executeOrder(
                "vale_do_trigo", "strong_ale", "sell", 2, simState, LedgerController
            )
            assert.is_true(okSell)
            assert.are.equal(0, LedgerController:getBalance("strong_ale"))
            assert.are.equal(sellReceipt.totalPrice, simState.gold)
        end)

        it("restocks depleted fief stock on tickMonth and round-trips serialization", function()
            local simState = { gold = 500 }
            assert.is_true(FiefTradeNetwork.executeOrder(
                "vale_do_trigo", "rye", "buy", 20, simState, LedgerController
            ))
            assert.are.equal(40, FiefTradeNetwork.getFief("vale_do_trigo").stock.rye)

            FiefTradeNetwork.tickMonth()
            assert.is_true(FiefTradeNetwork.getFief("vale_do_trigo").stock.rye > 40)

            local saved = FiefTradeNetwork.serialize()
            FiefTradeNetwork.deserialize(nil)
            assert.are.equal(60, FiefTradeNetwork.getFief("vale_do_trigo").stock.rye)
            FiefTradeNetwork.deserialize(saved)
            assert.is_true(FiefTradeNetwork.getFief("vale_do_trigo").stock.rye < 60)
        end)
    end)

    describe("FeudalLevyController", function()
        it("fulfills gold and variant levies atomically and applies overdue penalties", function()
            local simState = { gold = 200 }
            assert.is_true(LedgerController:deposit("rye", 10))

            local levy = FeudalLevyController.scheduleLevy({
                label = "Crown Grain Tax",
                gold = 50,
                variantId = "rye",
                amount = 10,
                monthsDue = 2,
                penalty = 3,
            })
            assert.is_not_nil(levy)
            assert.are.equal(1, #FeudalLevyController.getActiveLevies())

            -- Advance 2 months -> overdue
            FeudalLevyController.tickMonth()
            assert.are.equal(0, FeudalLevyController.getOverduePenalty())
            local overdue = FeudalLevyController.tickMonth()
            assert.are.equal(1, #overdue)
            assert.are.equal(3, FeudalLevyController.getOverduePenalty())

            -- Insufficient gold fails atomically without taking rye
            simState.gold = 10
            local okShort, errShort = FeudalLevyController.fulfillLevy(levy.id, simState, LedgerController)
            assert.is_false(okShort)
            assert.are.equal("insufficient_gold", errShort)
            assert.are.equal(10, LedgerController:getBalance("rye"))

            -- Valid fulfillment clears penalty
            simState.gold = 100
            assert.is_true(FeudalLevyController.fulfillLevy(levy.id, simState, LedgerController))
            assert.are.equal(50, simState.gold)
            assert.are.equal(0, LedgerController:getBalance("rye"))
            assert.are.equal(0, FeudalLevyController.getOverduePenalty())
            assert.are.equal(0, #FeudalLevyController.getActiveLevies())
        end)

        it("round-trips levies cleanly and handles nil legacy saves", function()
            FeudalLevyController.scheduleLevy({ label = "Bridge Tithe", gold = 40, monthsDue = 1, penalty = 2 })
            FeudalLevyController.tickMonth()
            local saved = FeudalLevyController.serialize()

            FeudalLevyController.deserialize(nil)
            assert.are.equal(0, FeudalLevyController.getOverduePenalty())
            assert.are.equal(0, #FeudalLevyController.getActiveLevies())

            FeudalLevyController.deserialize(saved)
            assert.are.equal(2, FeudalLevyController.getOverduePenalty())
            assert.are.equal(1, #FeudalLevyController.getActiveLevies())
        end)
    end)

    describe("Stage 3 review hardening", function()
        it("clamps month to 1..12 and rejects mismatched shock during TimeController:deserialize", function()
            TimeController:deserialize({ month = 15, year = 1005, activeShock = "summer_drought" })
            assert.are.equal(3, TimeController.month)
            assert.are.equal("Spring", TimeController:getSeason())
            assert.are.equal("none", TimeController.activeShock)
        end)
    end)
end)
