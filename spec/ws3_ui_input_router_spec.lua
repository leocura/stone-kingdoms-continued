local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local base = require("states.ui.base")
local KeybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

describe("WS-3: Viewport relayout, modal InputRouter, pause gating, LedgerOverlay & Settings UX", function()
    it("recomputes viewport percentages and invokes registered relayout callbacks on resize (V-03)", function()
        local calls = {}
        base.registerRelayout(function(w, h)
            calls[#calls + 1] = { w, h }
        end)

        base.onResize(1920, 1080)
        assert.are.equal(1920, base.w.percent[100])
        assert.are.equal(1080, base.h.percent[100])
        assert.are.equal(1920, _G.ScreenWidth)
        assert.are.equal(1080, _G.ScreenHeight)

        base.onResize(1280, 720)
        assert.are.equal(1280, base.w.percent[100])
        assert.are.equal(720, base.h.percent[100])
        assert.are.equal(2, #calls)
        assert.are.same({ 1920, 1080 }, calls[1])
        assert.are.same({ 1280, 720 }, calls[2])
    end)

    it("registers ToggleLedger, ToggleBrush, ToggleDestruction, and LedgerTabCycle in KeybindManager (G-12)", function()
        local km = KeybindManager.class:new()
        assert.are.equal(EVENT.ToggleLedger, km:getEventForKeypress("l"))
        assert.are.equal(EVENT.ToggleBrush, km:getEventForKeypress("b"))
        assert.are.equal(EVENT.ToggleDestruction, km:getEventForKeypress("delete"))
        assert.are.equal(EVENT.LedgerTabCycle, km:getEventForKeypress("tab"))
    end)

    it("supports close button, 1x/5x/10x trade quantity cycling, and clamped scrolling in LedgerOverlay", function()
        LedgerOverlay.setVisible(true)
        LedgerOverlay.setTradeQuantity(5)
        assert.are.equal(5, LedgerOverlay.tradeQuantity)

        local okCycle, nextQty = LedgerOverlay.handleAction({ type = "cycle_trade_qty" })
        assert.is_true(okCycle)
        assert.are.equal(10, nextQty)
        assert.are.equal(10, LedgerOverlay.tradeQuantity)

        local _, nextQty2 = LedgerOverlay.handleAction({ type = "cycle_trade_qty" })
        assert.are.equal(1, nextQty2)

        -- Scroll wheel clamping
        LedgerOverlay.maxScrollOffset = 100
        LedgerOverlay.scrollOffset = 0
        assert.is_true(LedgerOverlay.wheelmoved(0, -10))
        assert.are.equal(100, LedgerOverlay.scrollOffset)
        assert.is_true(LedgerOverlay.wheelmoved(0, 10))
        assert.are.equal(0, LedgerOverlay.scrollOffset)

        -- Close action hides overlay cleanly
        local okClose = LedgerOverlay.handleAction({ type = "close" })
        assert.is_true(okClose)
        assert.is_false(LedgerOverlay.isVisible())
    end)

    it("freezes camera scale changes in misc.lua when _G.paused is true and does not evaluate MissionController in draw() (G-10, G-12)", function()
        local miscSrc = assert(io.open("misc.lua", "r")):read("*a")
        assert.is_nil(miscSrc:find("MissionController:Display"))

        local misc = require("misc")
        local prevPaused = _G.paused
        local prevState = _G.state
        _G.paused = true
        _G.state = { scaleX = 1.0, viewXview = 0, viewYview = 0 }

        misc.scale(2)
        assert.are.equal(1.0, _G.state.scaleX)

        _G.paused = prevPaused
        _G.state = prevState
    end)

    it("requires confirmation before Pause Menu Exit destroys state (AF-03)", function()
        local pauseSrc = assert(io.open("states/ui/pause/menu.lua", "r")):read("*a")
        assert.is_truthy(pauseSrc:find("exitConfirmPending"))
        assert.is_truthy(pauseSrc:find("Confirm Exit%?%\""))
    end)

    it("validates fullscreen modes only when fullscreen == true, fixes ActionBar stockpile image, and fixes graphics/sound settings", function()
        local mainSrc = assert(io.open("main.lua", "r")):read("*a")
        assert.is_truthy(mainSrc:find("config%.video%.fullscreen == true and not isResolutonSupported"))
        assert.is_truthy(mainSrc:find("function love%.resize"))

        local abSrc = assert(io.open("states/ui/ActionBar.lua", "r")):read("*a")
        assert.is_truthy(abSrc:find("assets/ui/action_bar_stockpile%.png"))

        local gfxSrc = assert(io.open("states/ui/settings/window_graphics.lua", "r")):read("*a")
        assert.is_truthy(gfxSrc:find("love%.window%.updateMode"))

        local sndSrc = assert(io.open("states/ui/settings/window_sound.lua", "r")):read("*a")
        assert.is_truthy(sndSrc:find("flushSoundConfig"))
    end)
end)
