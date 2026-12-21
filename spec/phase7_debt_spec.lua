local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local SaveManager = require("objects.Controllers.SaveManager")
local Quarry = require("objects.Structures.Quarry")
local WoodcutterHut = require("objects.Structures.WoodcutterHut")
local Woodcutter = require("objects.Units.Woodcutter")
local Stockpile = require("objects.Structures.Stockpile")
local Healer = require("objects.Units.Healer")
local Lord = require("objects.Units.Lord")
local Factions = require("objects.Enums.Factions")
local uiBase = require("states.ui.base")

describe("Phase 7: High-priority TODOs & codebase debt", function()
    local savedState

    before_each(function()
        savedState = _G.state
        _G.state = State:new()
    end)

    after_each(function()
        if _G.state then
            _G.state:destroy()
        end
        _G.state = savedState
    end)

    describe("Map correctness", function()
        it("guards setWalkableWater on non-water tiles and allows water tiles", function()
            local map = _G.state.map
            map:setWalkable(10, 10, 1)
            assert.is_false(map:setWalkableWater(10, 10))
            assert.are.equal(1, map:getWalkable(10, 10))

            map.water[10][10] = true
            assert.is_true(map:setWalkableWater(10, 10))
            assert.are.equal(0, map:getWalkable(10, 10))
        end)

        it("keeps cliff tiles unwalkable when removeWater clears water", function()
            local map = _G.state.map
            local gx, gy = 20, 20
            map.water[gx][gy] = true
            map:setWalkable(gx, gy, 1)
            -- Create a steep drop (> 8) from (20,20) to (21,20)
            map.heightmap[0][0][gx][gy] = 20
            map.heightmap[0][0][gx + 1][gy] = 0

            map:removeWater(gx, gy)

            assert.is_false(map:isWaterAt(gx, gy))
            assert.is_true(map:isCliffAt(gx, gy))
            assert.are.equal(1, map:getWalkable(gx, gy))
            -- Flat neighbor should be restored to walkable
            assert.are.equal(0, map:getWalkable(gx + 1, gy))
        end)

        it("resizes collisionMap and walkingHeightmap dynamically while preserving overlapping data", function()
            local map = _G.state.map
            local origW, origH = map.mapWidthInTiles, map.mapHeightInTiles
            map:setWalkable(3, 4, 1)
            map:setWalkingHeight(3, 4, 24)

            assert.is_true(map:resize(origW + 8, origH + 8))
            assert.are.equal(origW + 8, map.mapWidthInTiles)
            assert.are.equal(origH + 8, map.mapHeightInTiles)
            assert.are.equal(1, map:getWalkable(3, 4))
            assert.are.equal(24, map:getWalkingHeight(3, 4))
            assert.is_false(map:resize(origW + 8, origH + 8))
        end)
    end)

    describe("SaveManager multi-map and pagination", function()
        local origSavefiles, origMaps, origDefaultMap, origUI, origPagination, origPage

        before_each(function()
            origSavefiles = SaveManager.savefiles
            origMaps = SaveManager.maps
            origDefaultMap = SaveManager.defaultMap
            origUI = SaveManager.userInterface
            origPagination = SaveManager.paginationControls
            origPage = SaveManager.currentPage
            SaveManager.savefiles = {}
            SaveManager.maps = {}
            SaveManager.defaultMap = {}
            SaveManager.userInterface = {}
            SaveManager.paginationControls = nil
            SaveManager.currentPage = 1
        end)

        after_each(function()
            SaveManager.savefiles = origSavefiles
            SaveManager.maps = origMaps
            SaveManager.defaultMap = origDefaultMap
            SaveManager.userInterface = origUI
            SaveManager.paginationControls = origPagination
            SaveManager.currentPage = origPage
        end)

        it("tracks multiple maps and prefers map_Fernhaven as defaultMap", function()
            SaveManager:registerMapMetadata({ name = "map_Custom", isMap = true, w = 4, h = 4 })
            SaveManager:registerMapMetadata({ name = "map_Fernhaven", isMap = true, w = 8, h = 8 })
            SaveManager:registerMapMetadata({ name = "map_Valley", isMap = true, w = 6, h = 6 })

            assert.is_not_nil(SaveManager:getMapMetadata("map_Custom"))
            assert.is_not_nil(SaveManager:getMapMetadata("map_Valley"))
            assert.are.equal("map_Fernhaven", SaveManager.defaultMap.name)
        end)

        it("skips map entries and paginates save files across pages", function()
            SaveManager.savefiles[#SaveManager.savefiles + 1] = {
                name = "map_Fernhaven",
                isMap = true,
                mapName = "Fernhaven",
                dateModified = "2026-01-01 00:00:00",
                version = "1.0",
            }
            for i = 1, 10 do
                SaveManager.savefiles[#SaveManager.savefiles + 1] = {
                    name = "save " .. i,
                    isMap = false,
                    mapName = "Fernhaven",
                    dateModified = "2026-01-01 00:00:00",
                    version = "1.0",
                }
            end

            local shown = {}
            for slot = 1, 8 do
                SaveManager:registerListItem({
                    hide = function() shown[slot] = nil end,
                    setValues = function(_, name) shown[slot] = name end,
                    show = function() end,
                }, slot)
            end

            local prevVisible, nextVisible, pageLabel
            SaveManager:registerPaginationControls(
                { SetVisible = function(_, v) prevVisible = v end },
                { SetVisible = function(_, v) nextVisible = v end },
                { SetVisible = function() end, SetText = function(_, t) pageLabel = t end }
            )

            assert.are.equal(10, #SaveManager:getSaveEntries())
            assert.are.equal(2, SaveManager:getPageCount())

            SaveManager:updateInterface(false)
            assert.are.equal("save 1", shown[1])
            assert.are.equal("save 8", shown[8])
            assert.is_false(prevVisible)
            assert.is_true(nextVisible)
            assert.are.equal("1 / 2", pageLabel)

            SaveManager:nextPage()
            assert.are.equal("save 9", shown[1])
            assert.are.equal("save 10", shown[2])
            assert.is_nil(shown[3])
            assert.is_true(prevVisible)
            assert.is_false(nextVisible)
            assert.are.equal("2 / 2", pageLabel)

            assert.are.equal(2, SaveManager:nextPage())
            SaveManager:prevPage()
            assert.are.equal("save 1", shown[1])
        end)
    end)

    describe("Economy & worker TODO fixes", function()
        it("Woodcutter:checkTrees uses dynamic map bounds rather than hardcoded 2047", function()
            local Tree = require("objects.Environment.Tree")
            local fakeTree = {
                class = { isSubclassOf = function(_, cls) return cls == Tree end },
                cuttable = true,
                marked = false,
                gx = 5,
                gy = 5,
            }
            local outOfBoundsTree = {
                class = { isSubclassOf = function(_, cls) return cls == Tree end },
                cuttable = true,
                marked = false,
                gx = _G.state.map:getMapWidthInTiles() - 1,
                gy = 5,
            }
            _G.state.chunkObjects[0] = { [0] = { fakeTree, outOfBoundsTree } }
            local dummy = setmetatable({ cx = 0, cy = 0, gx = 6, gy = 5, stump = false }, { __index = Woodcutter })
            local found = dummy:checkTrees(0, 0)
            assert.are.equal(fakeTree, found)
        end)

        it("Quarry:leave(true) calls quitJob instead of leaveVillage so peasants are not deleted", function()
            local origJobController = _G.JobController
            local addedJob = false
            _G.JobController = {
                add = function() addedJob = true end,
                initialize = function() end,
            }
            local quitCalled, leaveVillageCalled = false, false
            local worker = {
                gx = 12,
                gy = 12,
                fx = 12500,
                fy = 12500,
                quitJob = function() quitCalled = true end,
                leaveVillage = function() leaveVillageCalled = true end,
            }
            local fakeQuarry = setmetatable({
                class = Quarry,
                gx = 10,
                gy = 10,
                liftWorker = worker,
                pullWorker = nil,
                shapeWorker = nil,
                freeSpots = 0,
                working = true,
                lifter = { deactivate = function() end, stop = function() end },
                puller = { deactivate = function() end, stop = function() end },
                shaper = { deactivate = function() end, stop = function() end },
                float = { activate = function() end },
            }, { __index = Quarry })

            local ok, err = pcall(function()
                assert.is_true(fakeQuarry:leave(true))
                assert.is_true(addedJob)
                assert.is_true(quitCalled)
                assert.is_false(leaveVillageCalled)
                assert.are.equal(1, fakeQuarry.freeSpots)
                assert.are.equal(0, _G.state.map:getWalkable(worker.gx, worker.gy))
            end)
            _G.JobController = origJobController
            assert.is_true(ok, err)
        end)

        it("WoodcutterHut:findNearestTreesViaFloodfill checks diagonal neighbors safely", function()
            local origObjFromSub = _G.objectFromSubclassAtGlobal
            local Tree = require("objects.Environment.Tree")
            local diagTree = { gx = 11, gy = 11, isDiag = true }
            _G.objectFromSubclassAtGlobal = function(x, y, cls)
                if cls == Tree and x == 11 and y == 11 then
                    return diagTree
                end
                return nil
            end
            for x = 9, 12 do
                for y = 9, 12 do
                    _G.state.map:setWalkable(x, y, 1)
                end
            end
            local ok, err = pcall(function()
                local fakeHut = setmetatable({ gx = 10, gy = 10 }, { __index = WoodcutterHut })
                local trees = fakeHut:findNearestTreesViaFloodfill()
                assert.are.equal(1, #trees)
                assert.are.equal(diagTree, trees[1])
            end)
            _G.objectFromSubclassAtGlobal = origObjFromSub
            assert.is_true(ok, err)
        end)

        it("Stockpile:registerNode avoids duplicating an existing nodeList entry", function()
            local origNodeList = _G.stockpile.nodeList
            _G.stockpile.nodeList = { { gx = 12, gy = 12 } }
            local dummy = setmetatable({ gx = 10, gy = 10 }, { __index = Stockpile })
            assert.is_false(dummy:registerNode())
            assert.are.equal(1, #_G.stockpile.nodeList)
            local other = setmetatable({ gx = 20, gy = 20 }, { __index = Stockpile })
            assert.is_true(other:registerNode())
            assert.are.equal(2, #_G.stockpile.nodeList)
            _G.stockpile.nodeList = origNodeList
        end)

        it("Healer:findWalkableTileAround falls back to perimeter tiles and blocked structures", function()
            local map = _G.state.map
            local fakeBuilding = { gx = 15, gy = 15, class = { WIDTH = 2, LENGTH = 2 } }
            local dummy = setmetatable({}, { __index = Healer })
            -- Block front tile (16, 18)
            map:setWalkable(16, 18, 1)
            local tx, ty = dummy:findWalkableTileAround(fakeBuilding)
            assert.is_not_nil(tx)
            assert.is_true(map:isWalkable(tx, ty))

            -- Block entire perimeter
            for xx = -1, 2 do
                for yy = -1, 2 do
                    map:setWalkable(15 + xx, 15 + yy, 1)
                end
            end
            local bx, by = dummy:findWalkableTileAround(fakeBuilding)
            assert.is_nil(bx)
            assert.is_nil(by)
        end)
    end)

    describe("Lord ambient behaviors", function()
        it("finds unordered recruits and marks them ordered only once", function()
            local lord = Lord:new(10, 10, Factions.PLAYER)
            local recruit = {
                faction = Factions.PLAYER,
                isDead = false,
                toBeDeleted = false,
                orderedByLord = false,
                gx = 14,
                gy = 14,
                class = { name = "Archer" },
            }
            table.insert(_G.state.combatants, recruit)

            assert.are.equal(recruit, lord:findUnorderedRecruit())
            recruit.orderedByLord = true
            assert.is_nil(lord:findUnorderedRecruit())
        end)

        it("samples waypoints around the anchor within radius and rejects unwalkable tiles", function()
            local lord = Lord:new(20, 20, Factions.PLAYER)
            local anchor = { gx = 20, gy = 20 }
            for _ = 1, 20 do
                local tx, ty = lord:getRandomWaypoint(5, anchor)
                if tx ~= -1 then
                    assert.is_true(math.abs(tx - 20) <= 5)
                    assert.is_true(math.abs(ty - 20) <= 5)
                end
            end
            for x = 15, 25 do
                for y = 15, 25 do
                    _G.state.map:setWalkable(x, y, 1)
                end
            end
            local bx, by = lord:getRandomWaypoint(5, anchor)
            assert.are.equal(-1, bx)
            assert.are.equal(-1, by)
        end)
    end)

    describe("UI base resize support", function()
        it("updates percentage layout coordinates on resize", function()
            local oldW, oldH = uiBase.w.percent[100], uiBase.h.percent[100]
            uiBase.updateDimensions(1920, 1080)
            assert.are.equal(1920, uiBase.w.percent[100])
            assert.are.equal(960, uiBase.w.percent[50])
            assert.are.equal(1080, uiBase.h.percent[100])
            assert.are.equal(540, uiBase.h.percent[50])
            uiBase.updateDimensions(oldW, oldH)
        end)
    end)
end)
