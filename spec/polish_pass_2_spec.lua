local b = require("busted")
local describe, it, assert, before_each, after_each =
    b.describe, b.it, b.assert, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local SaveManager = require("objects.Controllers.SaveManager")
local LedgerController = require("objects.Controllers.LedgerController")
local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local ProductionChains = require("objects.Economy.ProductionChains")
local Baker = require("objects.Units.Baker")
local Bakery = require("objects.Structures.Bakery")

describe("Polish Pass 2 regression suite", function()
    describe("1. SaveManager pre-validation, Windows atomicity & delete cleanup", function()
        local origSaveDir, origState, origSavefiles, origMaps, origDefaultMap, origChunkSize
        local testDir

        before_each(function()
            origSaveDir = _G.SAVEGAME_DIR
            origState = _G.state
            origSavefiles = SaveManager.savefiles
            origMaps = SaveManager.maps
            origDefaultMap = SaveManager.defaultMap
            origChunkSize = SaveManager.savefileChunkSize

            testDir = "test_polish_pass_2_saves_" .. tostring(math.random(100000, 999999))
            _G.SAVEGAME_DIR = testDir
            love.filesystem.createDirectory(testDir)
            SaveManager.savefiles = {}
            SaveManager.maps = {}
            SaveManager.defaultMap = {}
            SaveManager.savefileChunkSize = {}
            SaveManager.fromPauseMenu = false
        end)

        after_each(function()
            if testDir and love.filesystem.getInfo(testDir) then
                for _, item in ipairs(love.filesystem.getDirectoryItems(testDir)) do
                    love.filesystem.remove(testDir .. "/" .. item)
                end
                love.filesystem.remove(testDir)
            end
            _G.SAVEGAME_DIR = origSaveDir
            _G.state = origState
            SaveManager.savefiles = origSavefiles
            SaveManager.maps = origMaps
            SaveManager.defaultMap = origDefaultMap
            SaveManager.savefileChunkSize = origChunkSize
            SaveManager.fromPauseMenu = false
        end)

        it("aborts SaveManager:load before destroying _G.state when save file is missing or corrupt", function()
            local destroyed = false
            local loaded = false
            _G.state = {
                newGame = true,
                destroy = function() destroyed = true end,
                load = function() loaded = true end,
            }

            -- Missing .bin file
            SaveManager.fromPauseMenu = true
            SaveManager.savefiles = { { name = "missing_bin", isMap = false, compressed = false } }
            local okMissing, errMissing = SaveManager:load("missing_bin")
            assert.is_false(okMissing)
            assert.is_string(errMissing)
            assert.is_false(destroyed)
            assert.is_false(loaded)
            assert.is_true(SaveManager.fromPauseMenu)
            assert.is_true(_G.state.newGame)

            -- Corrupt .bin file
            love.filesystem.write(testDir .. "/corrupt_save.bin", "not-valid-bitser-payload")
            SaveManager.savefiles = { { name = "corrupt_save", isMap = false, compressed = false } }
            local okCorrupt, errCorrupt = SaveManager:load("corrupt_save")
            assert.is_false(okCorrupt)
            assert.is_string(errCorrupt)
            assert.is_false(destroyed)
            assert.is_false(loaded)
            assert.is_true(SaveManager.fromPauseMenu)
        end)

        it("passes preloadedData to _G.state:load after pre-validation succeeds", function()
            local order = {}
            local receivedPreloaded = nil
            bitser.dumpLoveFile(testDir .. "/valid_save.bin", { savename = "valid_save", gold = 420 }, true)
            SaveManager.fromPauseMenu = true
            SaveManager.savefiles = { { name = "valid_save", isMap = false, compressed = false } }
            _G.state = {
                destroy = function() order[#order + 1] = "destroy" end,
                load = function(_, _, _, preloaded)
                    order[#order + 1] = "load"
                    receivedPreloaded = preloaded
                end,
            }

            local ok = SaveManager:load("valid_save")
            assert.is_true(ok)
            assert.are.same({ "destroy", "load" }, order)
            assert.is_table(receivedPreloaded)
            assert.are.equal(420, receivedPreloaded.gold)
            assert.is_false(SaveManager.fromPauseMenu)
        end)

        it("handles Windows-style os.rename (fails when destination exists) via backup swap", function()
            local version = 1
            _G.state = {
                save = function()
                    return { version = version }, {
                        name = "win_save",
                        dateModified = "2026-12-23 10:00:0" .. tostring(version),
                        w = 4,
                        h = 4,
                    }
                end,
            }

            SaveManager:save("win_save")

            -- Simulate Windows os.rename refusing to overwrite an existing destination
            local origRename = os.rename
            local renameCalls = 0
            os.rename = function(src, dst) -- luacheck: ignore 122
                renameCalls = renameCalls + 1
                local f = io.open(dst, "rb")
                if f then
                    f:close()
                    return nil, "File exists"
                end
                return origRename(src, dst)
            end

            version = 2
            local okSave, errSave = pcall(function()
                SaveManager:save("win_save")
            end)
            os.rename = origRename -- luacheck: ignore 122

            assert.is_true(okSave, tostring(errSave))
            assert.is_true(renameCalls >= 4)
            local loaded = bitser.loadLoveFile(testDir .. "/win_save.bin", true)
            assert.are.equal(2, loaded.version)
            assert.is_nil(love.filesystem.getInfo(testDir .. "/win_save.bin.bak"))
            assert.is_nil(love.filesystem.getInfo(testDir .. "/win_save_metadata.bin.bak"))
            assert.is_nil(love.filesystem.getInfo(testDir .. "/win_save.bin.tmp"))
            assert.is_nil(love.filesystem.getInfo(testDir .. "/win_save_metadata.bin.tmp"))
        end)

        it("rolls back committed state file when metadata commit fails", function()
            local version = 1
            _G.state = {
                save = function()
                    return { version = version }, {
                        name = "rollback_save",
                        dateModified = "2026-12-23 11:00:0" .. tostring(version),
                        w = 5,
                        h = 5,
                    }
                end,
            }
            SaveManager:save("rollback_save")

            -- Force metadata commit to fail in both rename and fallback write
            local origRename = os.rename
            local origWrite = love.filesystem.write
            os.rename = function(src, dst) -- luacheck: ignore 122
                if tostring(src):find("_metadata%.bin%.tmp") then
                    return nil, "simulated meta rename failure"
                end
                return origRename(src, dst)
            end
            love.filesystem.write = function(path, data)
                if tostring(path):find("_metadata%.bin$") then
                    return false, "simulated meta write failure"
                end
                return origWrite(path, data)
            end

            version = 2
            local okSave = pcall(function()
                SaveManager:save("rollback_save")
            end)

            os.rename = origRename -- luacheck: ignore 122
            love.filesystem.write = origWrite

            assert.is_false(okSave)
            -- Previous version 1 state & metadata must still be intact!
            local restored = bitser.loadLoveFile(testDir .. "/rollback_save.bin", true)
            local restoredMeta = bitser.loadLoveFile(testDir .. "/rollback_save_metadata.bin", false)
            assert.are.equal(1, restored.version)
            assert.are.equal("2026-12-23 11:00:01", restoredMeta.dateModified)
        end)

        it("clears savefileChunkSize and maps entry on SaveManager:delete", function()
            _G.state = {
                save = function()
                    return { gold = 50 }, {
                        name = "chunk_test",
                        isMap = true,
                        dateModified = "2026-12-23 12:00:00",
                        w = 12,
                        h = 14,
                    }
                end,
            }
            SaveManager:save("chunk_test")
            SaveManager:registerMapMetadata(SaveManager.savefiles[1])
            local w1, h1 = SaveManager:getMapSizeInChunks("chunk_test")
            assert.are.equal(12, w1)
            assert.are.equal(14, h1)
            assert.is_not_nil(SaveManager:getMapMetadata("chunk_test"))

            SaveManager:delete("chunk_test")
            assert.is_nil(SaveManager.savefileChunkSize["chunk_test"])
            assert.is_nil(SaveManager:getMapMetadata("chunk_test"))
            local w2, h2 = SaveManager:getMapSizeInChunks("chunk_test")
            assert.are.equal(8, w2)
            assert.are.equal(8, h2)
        end)
    end)

    describe("2. LedgerOverlay scroll scissor/translate & tradeQuantity wiring", function()
        local origLedger, origBM, origState, origTestMode

        before_each(function()
            origLedger = _G.LedgerController
            origBM = _G.BuildingManager
            origState = _G.state
            origTestMode = _G.testMode

            _G.LedgerController = LedgerController.class:new()
            _G.BuildingManager = {
                buildings = { Market = { {} } },
                count = function(_, name) return name == "Market" and 1 or 0 end,
            }
            _G.state = { gold = 1000 }
            FiefTradeNetwork.reset()
            LedgerOverlay.setVisible(false)
            LedgerOverlay.setTab("ledger")
            LedgerOverlay.setTradeQuantity(5)
            LedgerOverlay.scrollOffset = 0
            LedgerOverlay.maxScrollOffset = 0
            LedgerOverlay.hitboxes = {}
        end)

        after_each(function()
            _G.LedgerController = origLedger
            _G.BuildingManager = origBM
            _G.state = origState
            _G.testMode = origTestMode
            LedgerOverlay.setVisible(false)
            LedgerOverlay.setTab("ledger")
            LedgerOverlay.setTradeQuantity(5)
            LedgerOverlay.scrollOffset = 0
        end)

        it("wires LedgerOverlay.tradeQuantity (1x/5x/10x) and capOk into buildTradeSnapshot", function()
            -- Cap grain at 10 and deposit 7 -> remaining capacity is 3
            _G.LedgerController:setCategoryCapacity("grain", 10)
            _G.LedgerController:deposit("fine_wheat", 7)

            LedgerOverlay.setTradeQuantity(1)
            local snap1 = LedgerOverlay.buildTradeSnapshot("vale_do_trigo", _G.state, _G.LedgerController)
            assert.are.equal(1, snap1.tradeQuantity)
            local wheat1
            for _, r in ipairs(snap1.rows) do
                if r.variantId == "fine_wheat" then wheat1 = r break end
            end
            assert.is_not_nil(wheat1)
            assert.is_true(wheat1.capOk)
            assert.is_true(wheat1.canBuy)
            assert.is_true(wheat1.canSell)

            -- At 5x, remaining capacity (3) < 5 so capOk and canBuy must be false, while canSell (bal 7 >= 5) is true
            LedgerOverlay.setTradeQuantity(5)
            local snap5 = LedgerOverlay.buildTradeSnapshot("vale_do_trigo", _G.state, _G.LedgerController)
            assert.are.equal(5, snap5.tradeQuantity)
            local wheat5
            for _, r in ipairs(snap5.rows) do
                if r.variantId == "fine_wheat" then wheat5 = r break end
            end
            assert.is_false(wheat5.capOk)
            assert.is_false(wheat5.canBuy)
            assert.is_false(wheat5.canBuy5)
            assert.is_true(wheat5.canSell)

            -- At 10x, balance (7) < 10 so canSell must also be false
            LedgerOverlay.setTradeQuantity(10)
            local snap10 = LedgerOverlay.buildTradeSnapshot("vale_do_trigo", _G.state, _G.LedgerController)
            local wheat10
            for _, r in ipairs(snap10.rows) do
                if r.variantId == "fine_wheat" then wheat10 = r break end
            end
            assert.is_false(wheat10.capOk)
            assert.is_false(wheat10.canBuy)
            assert.is_false(wheat10.canSell)
        end)

        it("applies setScissor, translate(0, -scrollOffset), and hitbox clipping in draw()", function()
            local origGfx = love.graphics
            local scissorCalls = {}
            local translateCalls = {}
            love.graphics = {
                getHeight = function() return 260 end,
                getScissor = function() return nil end,
                setScissor = function(sx, sy, sw, sh)
                    scissorCalls[#scissorCalls + 1] = { sx = sx, sy = sy, sw = sw, sh = sh }
                end,
                translate = function(tx, ty)
                    translateCalls[#translateCalls + 1] = { tx = tx, ty = ty }
                end,
                push = function() end,
                pop = function() end,
                setColor = function() end,
                setLineWidth = function() end,
                rectangle = function() end,
                print = function() end,
                printf = function() end,
                draw = function() end,
            }

            _G.testMode = false
            LedgerOverlay.setVisible(true)
            LedgerOverlay.setTab("trade")
            LedgerOverlay.setSelectedFief("vale_do_trigo")

            -- First draw computes maxScrollOffset on compact 260px height
            LedgerOverlay.draw()
            assert.is_true(LedgerOverlay.maxScrollOffset > 0)

            -- Scroll down by 40px and redraw
            scissorCalls = {}
            translateCalls = {}
            LedgerOverlay.scrollOffset = 40
            LedgerOverlay.draw()

            love.graphics = origGfx

            -- Verify scissor was set for body and reset afterward
            assert.is_true(#scissorCalls >= 2)
            assert.is_number(scissorCalls[1].sx)
            assert.is_number(scissorCalls[1].sy)
            assert.is_true(scissorCalls[1].sh > 0)
            assert.is_nil(scissorCalls[#scissorCalls].sx)

            -- Verify translate applied -40
            assert.are.equal(1, #translateCalls)
            assert.are.equal(0, translateCalls[1].tx)
            assert.are.equal(-40, translateCalls[1].ty)

            -- Verify every registered hitbox inside the body stays within panel bounds
            local bounds = LedgerOverlay.panelBounds
            for _, hb in ipairs(LedgerOverlay.hitboxes) do
                assert.is_true(hb.y >= bounds.y)
                assert.is_true((hb.y + hb.h) <= (bounds.y + bounds.h))
            end

            -- Switching tabs resets scrollOffset
            LedgerOverlay.setTab("ledger")
            assert.are.equal(0, LedgerOverlay.scrollOffset)
        end)
    end)

    describe("3. LedgerController capacity reset, balance listeners & spoilage clamping", function()
        it("resets stockpile and granary capacities to 0 when all storage buildings are destroyed", function()
            local ledger = LedgerController.class:new()
            ledger:recalculateCapacities({ true, true }, { true })
            assert.are.equal(2 * 4 * 36, ledger:getCategoryCapacity("grain"))
            assert.are.equal(1 * 4 * 64, ledger:getCategoryCapacity("bread"))

            ledger:recalculateCapacities({}, {})
            assert.are.equal(0, ledger:getCategoryCapacity("grain"))
            assert.are.equal(0, ledger:getCategoryCapacity("flour"))
            assert.are.equal(0, ledger:getCategoryCapacity("ale"))
            assert.are.equal(0, ledger:getCategoryCapacity("timber"))
            assert.are.equal(0, ledger:getCategoryCapacity("stone"))
            assert.are.equal(0, ledger:getCategoryCapacity("bread"))
            assert.are.equal(0, ledger:getCategoryCapacity("meat"))
            assert.are.equal(0, ledger:getCategoryCapacity("apples"))
            assert.are.equal(0, ledger:getCategoryCapacity("cheese"))
        end)

        it("notifies registered balance listeners on all mutations and supports unregister", function()
            local ledger = LedgerController.class:new()
            local events = {}
            local function listener(cat, varId, delta, reason)
                events[#events + 1] = { cat = cat, varId = varId, delta = delta, reason = reason }
            end
            ledger:registerBalanceListener(listener)

            assert.is_true(ledger:deposit("fine_wheat", 10))
            assert.is_true(ledger:withdraw("fine_wheat", 2))
            assert.is_true(ledger:depositBatch({ rye = 4 }))
            assert.is_true(ledger:withdrawBatch({ rye = 1 }))
            assert.is_true(ledger:convert({ fine_wheat = 2 }, { fine_flour = 2 }))
            assert.is_true(ledger:consumeCategory("grain", 1))
            ledger:applySpoilage(1.0, 1.0)

            local reasons = {}
            for _, ev in ipairs(events) do
                reasons[ev.reason] = (reasons[ev.reason] or 0) + 1
            end
            assert.are.equal(1, reasons.deposit)
            assert.are.equal(1, reasons.withdraw)
            assert.are.equal(1, reasons.deposit_batch)
            assert.are.equal(1, reasons.withdraw_batch)
            assert.are.equal(1, reasons.convert_in)
            assert.are.equal(1, reasons.convert_out)
            assert.are.equal(1, reasons.consume)
            assert.is_true((reasons.spoilage or 0) >= 1)

            local beforeUnreg = #events
            assert.is_true(ledger:unregisterBalanceListener(listener))
            assert.is_true(ledger:deposit("fine_wheat", 5))
            assert.are.equal(beforeUnreg, #events)
        end)

        it("clamps syncPhysicalSpoilage accumulator without losing untaken units or going negative", function()
            local origFoodpile, origState = _G.foodpile, _G.state
            local ledger = LedgerController.class:new()
            local shouldSucceed = true
            _G.state = { food = { bread = 1 } }
            _G.foodpile = {
                take = function(_, key, qty)
                    if not shouldSucceed then
                        return false
                    end
                    _G.state.food[key] = _G.state.food[key] - qty
                    return true
                end,
            }

            -- 2.4 spoiled when only 1 physical bread exists -> takes 1, retains 1.4 in accumulator
            local removed1 = ledger:syncPhysicalSpoilage({ white_bread = 2.4 })
            assert.are.equal(1, removed1)
            assert.are.equal(0, _G.state.food.bread)
            assert.is_true(math.abs(ledger._spoilagePhysicalAccum.bread - 1.4) < 1e-6)

            -- If take() fails, accumulator must not be decremented
            _G.state.food.bread = 2
            shouldSucceed = false
            local removed2 = ledger:syncPhysicalSpoilage({ white_bread = 0.6 })
            assert.are.equal(0, removed2)
            assert.is_true(math.abs(ledger._spoilagePhysicalAccum.bread - 2.0) < 1e-6)

            -- Float epsilon boundary must clamp accumulator >= 0
            ledger._spoilagePhysicalAccum.bread = 0
            shouldSucceed = true
            _G.state.food.bread = 5
            local removed3 = ledger:syncPhysicalSpoilage({ white_bread = 1.0 - 5e-10 })
            assert.are.equal(1, removed3)
            assert.is_true(ledger._spoilagePhysicalAccum.bread >= 0)

            _G.foodpile = origFoodpile
            _G.state = origState
        end)
    end)

    describe("4. Baker / Bakery economy wiring & empty nodeList stall", function()
        local origFoodpile, origStockpile, origLedger, origDt

        before_each(function()
            origFoodpile = _G.foodpile
            origStockpile = _G.stockpile
            origLedger = _G.LedgerController
            origDt = _G.dt
            _G.dt = 0.016
        end)

        after_each(function()
            _G.foodpile = origFoodpile
            _G.stockpile = origStockpile
            _G.LedgerController = origLedger
            _G.dt = origDt
        end)

        it("initializes, toggles, validates, and serializes Bakery.preserveMode", function()
            local fakeBakery = {
                class = Bakery,
                preserveMode = "bread",
                health = 400,
                working = false,
                unloading = false,
                offsetX = 0,
                offsetY = 0,
                freeSpots = 1,
            }
            assert.are.equal("bread", Bakery.getPreserveMode(fakeBakery))
            assert.are.equal("hardtack", Bakery.togglePreserveMode(fakeBakery))
            assert.are.equal("hardtack", Bakery.getPreserveMode(fakeBakery))
            local okBad, errBad = Bakery.setPreserveMode(fakeBakery, "invalid_mode")
            assert.is_false(okBad)
            assert.are.equal("invalid_preserve_mode", errBad)
            assert.are.equal("hardtack", Bakery.getPreserveMode(fakeBakery))

            local Structure = require("objects.Structure")
            local origSer = Structure.serialize
            Structure.serialize = function() return {} end
            local data = Bakery.serialize(fakeBakery)
            Structure.serialize = origSer
            assert.are.equal("hardtack", data.preserveMode)

            local restored = { class = Bakery }
            local Object = require("objects.Object")
            local origObjDeser = Object.deserialize
            local origStrLoad = Structure.load
            local origStrRender = Structure.render
            Object.deserialize = function() end
            Structure.load = function() end
            Structure.render = function() end
            Bakery.load(restored, data)
            Object.deserialize = origObjDeser
            Structure.load = origStrLoad
            Structure.render = origStrRender
            assert.are.equal("hardtack", restored.preserveMode)
        end)

        it("keeps Baker in retry state on empty foodpile/stockpile nodeList and resumes once a node exists", function()
            local pathCalls = {}
            local baker = {
                gx = 10,
                gy = 10,
                state = "Go to granary",
                pathState = "Idle",
                waitTimer = 0,
                moveDir = "none",
                count = 1,
                requestPath = function(_, tx, ty)
                    pathCalls[#pathCalls + 1] = { tx = tx, ty = ty }
                end,
                reachedWaypoint = function() return false end,
                move = function() end,
                updateDirection = function() end,
                dirSubUpdate = function() end,
            }

            -- Empty granary nodeList: must NOT stall in "Going to granary"
            _G.foodpile = { nodeList = {} }
            Baker.update(baker)
            assert.are.equal("Go to granary", baker.state)
            assert.are.equal(0, #pathCalls)

            -- Once a granary node exists, Baker transitions and requests path
            _G.foodpile = { nodeList = { { gx = 15, gy = 15 } } }
            Baker.update(baker)
            assert.are.equal("Going to granary", baker.state)
            assert.are.equal(1, #pathCalls)
            assert.are.equal(15, pathCalls[1].tx)

            -- Empty stockpile nodeList: must NOT stall in "Going to stockpile for flour"
            baker.state = "Go to stockpile for flour"
            _G.stockpile = { nodeList = {} }
            Baker.update(baker)
            assert.are.equal("Go to stockpile for flour", baker.state)
            assert.are.equal(1, #pathCalls)

            -- Once a stockpile node exists, Baker transitions and requests path
            _G.stockpile = { nodeList = { { gx = 20, gy = 22 } } }
            Baker.update(baker)
            assert.are.equal("Going to stockpile for flour", baker.state)
            assert.are.equal(2, #pathCalls)
            assert.are.equal(20, pathCalls[2].tx)
        end)

        it("uses legacy fallback in Baker bread delivery and converts to hardtack when workplace.preserveMode is hardtack", function()
            local ledger = LedgerController.class:new()
            _G.LedgerController = ledger
            local storedCount = 0
            _G.foodpile = {
                store = function()
                    storedCount = storedCount + 1
                    return true
                end,
            }

            local baker = {
                gx = 10,
                gy = 10,
                state = "Going to granary",
                pathState = "Idle",
                waitTimer = 0,
                moveDir = "north",
                count = 1,
                workplace = { preserveMode = "hardtack" },
                move = function() end,
                reachedWaypoint = function() return true end,
                reachedPathEnd = function() return true end,
                clearPath = function() end,
            }

            -- No flour in ledger (physical-only legacy flour), yet granary accepts bread
            Baker.update(baker)
            assert.are.equal(ProductionChains.BREAD_LOAVES_PER_FLOUR, storedCount)
            -- Legacy fallback deposited rye_bread and preserveMode=="hardtack" converted it to hardtack
            assert.are.equal(0, ledger:getBalance("rye_bread"))
            assert.are.equal(ProductionChains.BREAD_LOAVES_PER_FLOUR, ledger:getBalance("hardtack"))
            assert.are.equal("Go to stockpile for flour", baker.state)
        end)
    end)
end)
