local b = require("busted")
local describe, it, assert, before_each, after_each = b.describe, b.it, b.assert, b.before_each, b.after_each

local Unit = require("objects.Units.Unit")
local Peasant = require("objects.Units.Peasant")
local Rabbit = require("objects.Units.Rabbit")
local Commander = require("objects.Controllers.Commander")

describe("Polish Pass 9: Unit pathfind/die/animate, Peasant/Rabbit type & Commander waypoints", function()
    describe("Issue 1: Unit:pathfind returns after noPathCallback without querying finder", function()
        local savedFinder, savedChunksWide, savedChunksHigh, savedChunkWidth, savedChunkHeight

        before_each(function()
            savedFinder = _G.finder
            savedChunksWide, savedChunksHigh = _G.chunksWide, _G.chunksHigh
            savedChunkWidth, savedChunkHeight = _G.chunkWidth, _G.chunkHeight
            _G.chunksWide, _G.chunksHigh = 4, 4
            _G.chunkWidth, _G.chunkHeight = 64, 64
        end)

        after_each(function()
            _G.finder = savedFinder
            _G.chunksWide, _G.chunksHigh = savedChunksWide, savedChunksHigh
            _G.chunkWidth, _G.chunkHeight = savedChunkWidth, savedChunkHeight
        end)

        it("returns immediately when setNoPathOnNextUpdate is true and never queries _G.finder:getPath", function()
            local getPathCalls = 0
            _G.finder = {
                getPath = function()
                    getPathCalls = getPathCalls + 1
                    return { { 1, 1 }, { 2, 2 } }
                end
            }

            local u = Unit:allocate()
            u.startx, u.starty = 10, 10
            u.endx, u.endy = 20, 20
            u.setNoPathOnNextUpdate = true
            u.pathState = "Waiting for path"

            local cbCount = 0
            local newCb = function() end
            u.noPathCallback = function()
                cbCount = cbCount + 1
                u.noPathCallback = newCb
            end

            u:pathfind()
            assert.are.equal(1, cbCount)
            assert.are.equal("No path", u.pathState)
            assert.is_false(u.setNoPathOnNextUpdate)
            assert.are.equal(0, getPathCalls)
            assert.are.equal(newCb, u.noPathCallback)
        end)

        it("returns immediately when pathState is already 'No path'", function()
            local getPathCalls = 0
            _G.finder = {
                getPath = function()
                    getPathCalls = getPathCalls + 1
                    return nil
                end
            }

            local u = Unit:allocate()
            u.startx, u.starty = 10, 10
            u.endx, u.endy = 20, 20
            u.pathState = "No path"

            u:pathfind()
            assert.are.equal(0, getPathCalls)
        end)

        it("returns without querying finder when target coordinates are out of bounds", function()
            local getPathCalls = 0
            _G.finder = {
                getPath = function()
                    getPathCalls = getPathCalls + 1
                    return nil
                end
            }

            local u = Unit:allocate()
            u.startx, u.starty = 10, 10
            u.endx, u.endy = -5, 10
            u.pathState = "Waiting for path"

            local cbCount = 0
            u.noPathCallback = function() cbCount = cbCount + 1 end

            u:pathfind()
            assert.are.equal(1, cbCount)
            assert.are.equal("No path", u.pathState)
            assert.are.equal(0, getPathCalls)
            assert.is_nil(u.noPathCallback)
        end)
    end)

    describe("Issue 2: Unit:die re-entry guard / population clamp & Unit:animate nil quad", function()
        local savedState, savedFreeVert, savedRemoveObj, savedDt

        before_each(function()
            savedState = _G.state
            savedFreeVert = _G.freeVertexFromTile
            savedRemoveObj = _G.removeObjectAt
            savedDt = _G.dt
        end)

        after_each(function()
            _G.state = savedState
            _G.freeVertexFromTile = savedFreeVert
            _G.removeObjectAt = savedRemoveObj
            _G.dt = savedDt
        end)

        it("Unit:die guards re-entry and clamps population at >= 0", function()
            local removeCalls = 0
            _G.state = { population = 1 }
            _G.freeVertexFromTile = function() end
            _G.removeObjectAt = function() removeCalls = removeCalls + 1 end

            local u = Unit:allocate()
            u.cx, u.cy, u.i, u.o = 0, 0, 1, 1
            u.vertId = 10
            u.previousVertId = 9

            u:die()
            assert.is_true(u.toBeDeleted)
            assert.are.equal(0, _G.state.population)
            assert.are.equal(1, removeCalls)
            assert.is_nil(u.vertId)
            assert.is_nil(u.previousVertId)

            -- Re-entry must be a no-op
            u:die()
            assert.are.equal(0, _G.state.population)
            assert.are.equal(1, removeCalls)

            -- Another unit dying at population == 0 must stay clamped at 0
            local u2 = Unit:allocate()
            u2.cx, u2.cy, u2.i, u2.o = 0, 0, 2, 2
            u2:die()
            assert.are.equal(0, _G.state.population)
        end)

        it("Unit:animate returns safely when getFrameInfo returns a nil quad on initial mesh allocation", function()
            _G.dt = 0.016
            _G.state = {
                objectMesh = { [0] = { [0] = { setVertex = function() error("should not setVertex") end } } },
                map = {
                    heightmap = { [0] = { [0] = { [1] = { [1] = 0 } } } },
                    shadowmap = { [0] = { [0] = { [1] = { [1] = 0 } } } },
                    walkingHeightmap = {},
                },
            }

            local u = Unit:allocate()
            u.cx, u.cy, u.i, u.o = 0, 0, 1, 1
            u.gx, u.gy = 1, 1
            u.x, u.y = 0, 0
            u.fx, u.fy = 1500, 1500
            u.lastI, u.lastO = 1, 1
            u.instancemesh = nil
            u.updatePosition = function() end
            u.animation = {
                update = function() return true end,
                getQuad = function() return nil end,
                getFrameInfo = function() return nil, 0, 0 end,
            }

            assert.has_no.errors(function()
                u:animate()
            end)
        end)
    end)

    describe("Issue 3: Peasant and Rabbit pass string type names instead of Lua's type function", function()
        local savedState, savedAddObj, savedHerdController

        before_each(function()
            savedState = _G.state
            savedAddObj = _G.addObjectAt
            savedHerdController = _G.HerdController
        end)

        after_each(function()
            _G.state = savedState
            _G.addObjectAt = savedAddObj
            _G.HerdController = savedHerdController
        end)

        it("Peasant:initialize sets self.type to 'Peasant' string", function()
            _G.addObjectAt = function() end
            _G.state = {
                activeEntities = {},
                map = {
                    heightmap = { [0] = { [0] = { [5] = { [5] = 0 } } } },
                    shadowmap = { [0] = { [0] = { [5] = { [5] = 0 } } } },
                    walkingHeightmap = {},
                },
                newId = function() return 101 end,
            }
            local p = Peasant:new(5, 5, true)
            assert.are.equal("Peasant", p.type)
            assert.are.equal("string", type(p.type))
        end)

        it("Rabbit:initialize sets self.type to 'Rabbit' string", function()
            _G.addObjectAt = function() end
            _G.state = {
                activeEntities = {},
                map = {
                    heightmap = { [0] = { [0] = { [6] = { [6] = 0 } } } },
                    shadowmap = { [0] = { [0] = { [6] = { [6] = 0 } } } },
                    walkingHeightmap = {},
                },
                newId = function() return 102 end,
            }
            _G.HerdController = {
                rabbitHerds = {
                    registerRabbit = function() end,
                }
            }
            local r = Rabbit:new(6, 6, 1)
            assert.are.equal("Rabbit", r.type)
            assert.are.equal("string", type(r.type))
        end)
    end)

    describe("Issue 4: Commander pause-aware WaypointFloat & dead-unit waypoint callback", function()
        local savedState, savedDt, savedGetTile, savedGetDelta

        before_each(function()
            savedState = _G.state
            savedDt = _G.dt
            savedGetTile = _G.getTerrainTileOnMouse
            savedGetDelta = love.timer.getDelta
        end)

        after_each(function()
            _G.state = savedState
            _G.dt = savedDt
            _G.getTerrainTileOnMouse = savedGetTile
            love.timer.getDelta = savedGetDelta
        end)

        it("WaypointFloat:draw uses _G.dt (pausing at 0) instead of love.timer.getDelta()", function()
            local cmd = Commander.class:new()
            _G.getTerrainTileOnMouse = function() return 10, 10 end
            _G.state = {
                viewXview = 0,
                viewYview = 0,
                scaleX = 1,
                map = {
                    heightmap = { [0] = { [0] = { [10] = { [10] = 0 } } } },
                    walkingHeightmap = { [10] = { [10] = 0 } },
                },
            }
            cmd.findHostileAtTile = function() return nil end
            cmd.floodfill = function() return { { 10, 10 } } end

            local unit = {
                health = 100,
                isDead = false,
                toBeDeleted = false,
                state = "Idle",
                gotoUserWaypoint = function() end,
            }
            cmd.selectedUnits = { unit }
            cmd:mousereleased(0, 0, 2)

            assert.are.equal(1, #cmd.waypointFloats)
            local wp = cmd.waypointFloats[1]

            local observedDt = nil
            wp.animation = {
                update = function(_, dt) observedDt = dt end,
                getQuad = function() return love.graphics.newQuad(0, 0, 42, 23, 336, 23) end,
            }
            love.timer.getDelta = function() return 0.5 end

            -- When paused (_G.dt = 0), WaypointFloat must pass 0, not 0.5
            _G.dt = 0
            wp:draw()
            assert.are.equal(0, observedDt)

            -- When running (_G.dt = 0.033), WaypointFloat passes _G.dt
            _G.dt = 0.033
            wp:draw()
            assert.are.equal(0.033, observedDt)

            -- remove() deactivates cleanly
            wp:remove()
            assert.is_false(wp.active)
            assert.is_nil(wp.animation)
            assert.is_false(wp:draw())
        end)

        it("does not resurrect dead units in gotoUserWaypoint callback and handles synchronous callbacks", function()
            local cmd = Commander.class:new()
            _G.getTerrainTileOnMouse = function() return 10, 10 end
            cmd.findHostileAtTile = function() return nil end
            cmd.floodfill = function() return { { 10, 10 }, { 11, 10 } } end

            local pendingCallbacks = {}
            local unitA = {
                health = 100,
                isDead = false,
                toBeDeleted = false,
                state = "Idle",
                gotoUserWaypoint = function(_, _, _, _, cb)
                    -- Fires synchronously for unitA
                    cb()
                end,
            }
            local unitB = {
                health = 100,
                isDead = false,
                toBeDeleted = false,
                state = "Idle",
                gotoUserWaypoint = function(_, _, _, _, cb)
                    -- Fires asynchronously for unitB
                    table.insert(pendingCallbacks, cb)
                end,
            }

            cmd.selectedUnits = { unitA, unitB }
            cmd:mousereleased(0, 0, 2)

            -- unitA's synchronous callback must not prematurely flip states before unitB finishes
            assert.are.equal("Idle", unitA.state)
            assert.are.equal("Idle", unitB.state)

            -- unitA dies before unitB's path completes
            unitA.isDead = true
            unitA.health = 0
            unitA.state = "Dying"

            assert.are.equal(1, #pendingCallbacks)
            pendingCallbacks[1]()

            -- Living unitB moves; dead unitA stays Dying (never resurrected)
            assert.are.equal("Going to waypoint", unitB.state)
            assert.are.equal("Dying", unitA.state)
        end)
    end)
end)
