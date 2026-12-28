local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Events = require("objects.Enums.Events")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local RationController = require("objects.Controllers.RationController")
local LedgerController = require("objects.Controllers.LedgerController")
local PathController = require("objects.Controllers.PathController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")

describe("Pass 2 state lifecycle, economy integrity, and hot-path performance", function()
    describe("State:destroy() lifecycle, DiplomacyController re-subscription, and VariantRegistry", function()
        local origState
        local origDiplomacy
        local origFinder
        local createdState

        before_each(function()
            origState = _G.state
            origDiplomacy = _G.DiplomacyController
            origFinder = _G.finder
            createdState = nil
            VariantRegistry.reset()
        end)

        after_each(function()
            if createdState then
                createdState:destroy()
                createdState = nil
            end
            VariantRegistry.reset()
            FiefTradeNetwork.reset()
            FeudalLevyController.reset()
            AgronomySystem.reset("grasslands")
            _G.DiplomacyController = origDiplomacy
            _G.finder = origFinder
            _G.state = origState
        end)

        it("resets FiefTradeNetwork, FeudalLevyController, and AgronomySystem on State:destroy()", function()
            local s = State:new()
            createdState = s
            _G.state = s
            _G.finder = PathController

            -- Dirty economy modules
            local ledger = LedgerController.class:new()
            ledger:deposit("rye", 20)
            s.gold = 500
            local okTrade = FiefTradeNetwork.executeOrder("vale_do_trigo", "rye", "buy", 5, s, ledger)
            assert.is_true(okTrade)
            assert.is_true(#FiefTradeNetwork.getHistory() > 0)

            local levy = FeudalLevyController.scheduleLevy({ gold = 50, monthsDue = 2 })
            assert.is_not_nil(levy)
            assert.are.equal(1, #FeudalLevyController.getActiveLevies())

            AgronomySystem.reset("highlands")
            AgronomySystem.recordHarvest("plot_destroy_test", "rye")
            assert.are.equal("highlands", AgronomySystem.getActiveBiome())

            -- Register a custom variant to verify State:destroy() preserves custom variants
            local okCustom = VariantRegistry.registerVariant("custom_spelt", {
                name = "Custom Spelt",
                category = "grain",
                baseValue = 5,
            })
            assert.is_true(okCustom)
            assert.is_false(VariantRegistry.isBuiltin("custom_spelt"))
            assert.is_true(VariantRegistry.isBuiltin("rye"))

            -- Cache a path to verify State:destroy() invalidates PathController cache
            PathController:initialize()
            PathController.paths[1][1][5][5] = { { 1, 1 }, { 5, 5 } }
            assert.is_table(PathController:getPath(1, 1, 5, 5))

            s:destroy()
            createdState = nil

            assert.are.equal(0, #FiefTradeNetwork.getHistory())
            assert.are.equal(0, #FeudalLevyController.getActiveLevies())
            assert.are.equal("grasslands", AgronomySystem.getActiveBiome())
            assert.is_nil(AgronomySystem.getPlotState("plot_destroy_test").lastCrop)
            assert.is_true(VariantRegistry.hasVariant("rye"))
            assert.is_true(VariantRegistry.hasVariant("custom_spelt"))
            assert.is_false(PathController:getPath(1, 1, 5, 5))
        end)

        it("re-subscribes DiplomacyController after clear() when State initializes or deserializes", function()
            _G.DiplomacyController = DiplomacyController
            DiplomacyController:clear()
            assert.is_false(DiplomacyController.subscribed)

            local s = State:new()
            createdState = s
            _G.state = s
            assert.is_true(DiplomacyController.subscribed)

            -- Emit an event and verify DiplomacyController hears it
            DiplomacyController.currentNotification = nil
            _G.bus.emit(Events.OnWaveSpawned, { lordId = "baron_rickard" }, {}, "Raid!")
            assert.is_not_nil(DiplomacyController:getCurrentNotification())

            -- Clear via destroy(), then deserialize DiplomacyController directly
            s:destroy()
            createdState = nil
            assert.is_false(DiplomacyController.subscribed)
            DiplomacyController:deserialize(nil)
            assert.is_true(DiplomacyController.subscribed)
        end)
    end)

    describe("RationController progress, tier consumption scaling, and UI caching", function()
        local origState
        local origDt

        before_each(function()
            origState = _G.state
            origDt = _G.dt
            _G.state = {
                population = 10,
                food = {},
            }
            _G.dt = 1
            RationController:initialize()
        end)

        after_each(function()
            RationController:initialize()
            _G.state = origState
            _G.dt = origDt
        end)

        it("computes getRationProgress() against counter (100) and clamps to [0, 100]", function()
            RationController.timer = 0
            assert.are.equal(0, RationController:getRationProgress())

            RationController.timer = 50
            assert.are.equal(50, RationController:getRationProgress())

            RationController.timer = 100
            assert.are.equal(100, RationController:getRationProgress())

            RationController.timer = 150
            assert.are.equal(100, RationController:getRationProgress())

            RationController.timer = -10
            assert.are.equal(0, RationController:getRationProgress())
        end)

        it("scales food consumption multiplier with garrison and elite tiers while preserving defaults", function()
            -- Default all-NormalRations preserves exact 1.0 multiplier
            assert.are.equal(1.0, RationController:getEffectiveConsumptionMultiplier())

            -- Raising garrison and elite tiers increases food consumption
            assert.is_true(RationController:setTierRationLevel("garrison", "LargeRations"))
            local withGarrison = RationController:getEffectiveConsumptionMultiplier()
            assert.is_true(withGarrison > 1.0)

            assert.is_true(RationController:setTierRationLevel("elite", "LargeRations"))
            local withBoth = RationController:getEffectiveConsumptionMultiplier()
            assert.is_true(withBoth > withGarrison)

            -- Verify timer advances faster than baseline when tiers are boosted
            RationController.timer = 0
            RationController:update()
            local boostedTimer = RationController.timer

            RationController:initialize()
            RationController.timer = 0
            RationController:update()
            local baselineTimer = RationController.timer

            assert.is_true(boostedTimer > baselineTimer)
        end)

        it("caches _lastMoodLevel so update() does not call updateUI() when mood is unchanged", function()
            local uiCalls = 0
            local origUpdateUI = RationController.updateUI
            RationController.updateUI = function(self, force)
                uiCalls = uiCalls + 1
                return origUpdateUI(self, force)
            end

            RationController.timer = 0
            RationController:update()
            RationController:update()
            RationController:update()
            assert.are.equal(0, uiCalls)

            -- Changing elite tier alters mood -> triggers UI update once
            RationController:setTierRationLevel("elite", "LargeRations")
            assert.are.equal(1, uiCalls)

            RationController:update()
            assert.are.equal(1, uiCalls)

            RationController.updateUI = origUpdateUI
        end)
    end)

    describe("LedgerOverlay pause gating, ActionBar sync, and getIconPath memoization", function()
        local origPaused
        local origBuildingManager
        local origGetInfo

        before_each(function()
            origPaused = _G.paused
            origBuildingManager = _G.BuildingManager
            origGetInfo = love.filesystem.getInfo
            _G.paused = false
            VariantRegistry.reset()
            FiefTradeNetwork.reset()
            FeudalLevyController.reset()
            LedgerOverlay.statusMessage = nil
            LedgerOverlay.setVisible(true)
            LedgerOverlay.setTab("ledger")
            LedgerOverlay.clearIconPathCache()
        end)

        after_each(function()
            _G.paused = origPaused
            _G.BuildingManager = origBuildingManager
            love.filesystem.getInfo = origGetInfo
            LedgerOverlay.clearIconPathCache()
            LedgerOverlay.setVisible(false)
            FiefTradeNetwork.reset()
            FeudalLevyController.reset()
        end)

        it("blocks trade and fulfill_levy while _G.paused == true but allows read-only tab/fief navigation", function()
            local fakeState = { gold = 500 }
            local ledger = LedgerController.class:new()
            ledger:deposit("rye", 50)
            _G.BuildingManager = {
                buildings = { Market = {} },
                count = function(_, name) return name == "Market" and 1 or 0 end,
            }
            local levy = FeudalLevyController.scheduleLevy({ gold = 50, monthsDue = 3 })

            _G.paused = true

            -- Read-only actions still work while paused
            local okTab = LedgerOverlay.handleAction({ type = "select_tab", tab = "levies" })
            assert.is_true(okTab)
            assert.are.equal("levies", LedgerOverlay.getTab())

            local okLedgerTab = LedgerOverlay.handleAction({ type = "select_tab", tab = "ledger" })
            assert.is_true(okLedgerTab)
            assert.are.equal("ledger", LedgerOverlay.getTab())

            local okFief = LedgerOverlay.handleAction({ type = "select_fief", fiefId = "abadia_dourada" })
            assert.is_true(okFief)

            local okOpen = LedgerOverlay.handleAction({ type = "open_levies" })
            assert.is_true(okOpen)
            assert.are.equal("levies", LedgerOverlay.getTab())

            -- Mutating economy actions are blocked
            local okLevy, errLevy = LedgerOverlay.handleAction(
                { type = "fulfill_levy", levyId = levy.id },
                fakeState,
                ledger
            )
            assert.is_false(okLevy)
            assert.are.equal("game_paused", errLevy)
            assert.are.equal("Game is paused", LedgerOverlay.statusMessage)
            assert.are.equal(500, fakeState.gold)

            local okTrade, errTrade = LedgerOverlay.handleAction(
                { type = "trade", fiefId = "vale_do_trigo", variantId = "rye", side = "buy", quantity = 5 },
                fakeState,
                ledger
            )
            assert.is_false(okTrade)
            assert.are.equal("game_paused", errTrade)
            assert.are.equal("Game is paused", LedgerOverlay.statusMessage)
            assert.are.equal(500, fakeState.gold)

            -- Unpausing allows them to succeed
            _G.paused = false
            local okUnpaused = LedgerOverlay.handleAction(
                { type = "fulfill_levy", levyId = levy.id },
                fakeState,
                ledger
            )
            assert.is_true(okUnpaused)
            assert.are.equal(450, fakeState.gold)
        end)

        it("memoizes LedgerOverlay.getIconPath so love.filesystem.getInfo runs at most once per variant", function()
            local infoCalls = 0
            love.filesystem.getInfo = function(path)
                infoCalls = infoCalls + 1
                return origGetInfo(path)
            end

            local first = LedgerOverlay.getIconPath("rye")
            local second = LedgerOverlay.getIconPath("rye")
            local third = LedgerOverlay.getIconPath("rye")
            assert.is_not_nil(first)
            assert.are.equal(first, second)
            assert.are.equal(first, third)
            assert.are.equal(1, infoCalls)
        end)
    end)

    describe("PathController bounded FIFO eviction and cache invalidation", function()
        before_each(function()
            PathController:initialize()
        end)

        after_each(function()
            PathController.maxCachedPaths = nil
            PathController:initialize()
        end)

        it("deduplicates rememberedPaths and evicts oldest entries FIFO when cap is exceeded", function()
            PathController.maxCachedPaths = 3

            for i = 1, 3 do
                PathController.paths[1][1][i][i] = { { 1, 1 }, { i, i } }
                -- Repeated hits on the same path must not create duplicates
                assert.is_table(PathController:getPath(1, 1, i, i))
                assert.is_table(PathController:getPath(1, 1, i, i))
            end
            assert.are.equal(3, PathController.rememberedCount)

            -- Adding a 4th path evicts the oldest (1,1 -> 1,1)
            PathController.paths[1][1][4][4] = { { 1, 1 }, { 4, 4 } }
            assert.is_table(PathController:getPath(1, 1, 4, 4))
            assert.are.equal(3, PathController.rememberedCount)
            assert.is_false(PathController:getPath(1, 1, 1, 1))
            assert.is_table(PathController:getPath(1, 1, 2, 2))
            assert.is_table(PathController:getPath(1, 1, 4, 4))
        end)

        it("clears all cached paths on invalidateCache()", function()
            PathController.paths[2][2][8][8] = { { 2, 2 }, { 8, 8 } }
            assert.is_table(PathController:getPath(2, 2, 8, 8))
            assert.are.equal(1, PathController.rememberedCount)

            PathController:invalidateCache()
            assert.are.equal(0, PathController.rememberedCount)
            assert.is_false(PathController:getPath(2, 2, 8, 8))
        end)
    end)

    describe("FeudalLevyController history pruning and SFX clone capping", function()
        before_each(function()
            FeudalLevyController.reset()
        end)

        after_each(function()
            FeudalLevyController.reset()
        end)

        it("prunes old fulfilled levies past cap while keeping pending and overdue levies", function()
            local fakeState = { gold = 100000 }
            local cap = FeudalLevyController.MAX_FULFILLED_HISTORY

            -- Create 1 overdue and 1 pending levy first
            local overdueLevy = FeudalLevyController.scheduleLevy({ gold = 10, monthsDue = 1, penalty = 2 })
            FeudalLevyController.tickMonth()
            local pendingLevy = FeudalLevyController.scheduleLevy({ gold = 10, monthsDue = 5, penalty = 2 })

            -- Create and fulfill cap + 10 levies
            for _ = 1, cap + 10 do
                local l = FeudalLevyController.scheduleLevy({ gold = 5, monthsDue = 3 })
                assert.is_true(FeudalLevyController.fulfillLevy(l.id, fakeState))
            end

            local saved = FeudalLevyController.serialize()
            local fulfilledCount = 0
            local sawOverdue = false
            local sawPending = false
            for _, l in ipairs(saved.levies) do
                if l.status == "fulfilled" then
                    fulfilledCount = fulfilledCount + 1
                elseif l.id == overdueLevy.id and l.status == "overdue" then
                    sawOverdue = true
                elseif l.id == pendingLevy.id and l.status == "pending" then
                    sawPending = true
                end
            end

            assert.are.equal(cap, fulfilledCount)
            assert.is_true(sawOverdue)
            assert.is_true(sawPending)
        end)

        it("caps concurrent cloned SFX sources and reuses stopped clones via acquireClonedSfxSource", function()
            local cloneCount = 0
            local playCount = 0
            local clones = {}

            local fakeBaseSfx = {
                clone = function()
                    cloneCount = cloneCount + 1
                    local c = {
                        playing = false,
                        isPlaying = function(self) return self.playing end,
                        play = function(self)
                            self.playing = true
                            playCount = playCount + 1
                        end,
                    }
                    clones[#clones + 1] = c
                    return c
                end,
            }

            local cap = _G.MAX_CLONED_SOURCES_PER_SFX or 8
            for _ = 1, cap + 12 do
                local src = _G.acquireClonedSfxSource(fakeBaseSfx)
                if src then
                    src:play()
                end
            end

            assert.are.equal(cap, cloneCount)
            assert.are.equal(cap, playCount)

            -- Mark one clone as stopped and verify it is reused without creating a new clone
            clones[1].playing = false
            local reused = _G.acquireClonedSfxSource(fakeBaseSfx)
            assert.are.equal(clones[1], reused)
            reused:play()
            assert.are.equal(cap, cloneCount)
            assert.are.equal(cap + 1, playCount)
        end)
    end)
end)
