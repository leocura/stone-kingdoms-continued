local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local Unit = require("objects.Units.Unit")
local Commander = require("objects.Controllers.Commander")
local RallySpotMixin = require("objects.Mixins.RallySpotMixin")
local SleepController = require("objects.Controllers.SleepController")
local DestructionController = require("objects.Controllers.DestructionController")
local JobController = require("objects.Controllers.JobController")
local Events = require("objects.Enums.Events")

describe("WS-5: Core loop, unit pathing, RallySpotMixin, SleepController & Commander decoupling", function()
    it("recovers from cardinal-only walkable neighbor and returns true on same-tile requestPath (G-14)", function()
        local requested = nil
        local prevState = _G.state
        local prevFinder = _G.finder

        _G.state = {
            map = {
                getWalkable = function(_, gx, gy)
                    -- Only cardinal neighbor (11, 10) and destination (15, 10) are walkable
                    if (gx == 11 and gy == 10) or (gx == 15 and gy == 10) then
                        return 0
                    end
                    return 1
                end,
            },
        }
        _G.finder = {
            requestPath = function(_, sx, sy, ex, ey)
                requested = { sx = sx, sy = sy, ex = ex, ey = ey }
            end,
        }

        local fakeUnit = {
            gx = 10,
            gy = 10,
            fx = 10000,
            fy = 10000,
            updatePosition = function(self)
                self.gx = self.fx / 1000
                self.gy = self.fy / 1000
            end,
        }

        -- Same-tile early exit must return true
        local sameRes = Unit.requestPath(fakeUnit, 10, 10)
        assert.is_true(sameRes)
        assert.are.equal("Found", fakeUnit.pathState)

        -- Cardinal-only unstuck nudge: (10,10) blocked, only (11,10) is walkable
        local ok = Unit.requestPath(fakeUnit, 15, 10)
        assert.is_true(ok)
        assert.is_table(requested)
        assert.are.equal(11, requested.sx)
        assert.are.equal(10, requested.sy)

        _G.state = prevState
        _G.finder = prevFinder
    end)

    it("preserves live soldier assignments when RallySpotMixin is full and reclaims only dead/deleted spots (G-11)", function()
        local prevState = _G.state
        local prevSoldiers = _G.soldiers
        _G.soldiers = 0
        _G.state = {
            map = {
                isWalkable = function() return true end,
            },
        }

        local TestBarracks = _G.class("WS5TestBarracks")
        TestBarracks:include(RallySpotMixin)
        TestBarracks.static.RALLY_SPOT_CONFIG = {
            minX = 0,
            maxX = 1,
            minY = 0,
            maxY = 0,
            orientation = "south",
        }
        local bar = TestBarracks:allocate()
        bar.gx = 10
        bar.gy = 10
        bar:initRallySpots()

        local s1 = { health = 100, gx = 10, gy = 10, state = "Idle" }
        local s2 = { health = 100, gx = 11, gy = 10, state = "Idle" }
        local s3 = { health = 100, gx = 10, gy = 11, state = "Idle" }

        local x1, y1 = bar:getNextFreeSpot(s1)
        local x2, y2 = bar:getNextFreeSpot(s2)
        assert.are.equal(10, x1)
        assert.are.equal(10, y1)
        assert.are.equal(11, x2)
        assert.are.equal(10, y2)
        assert.are.equal(2, _G.soldiers)

        -- Full with live occupants: must return nil and NOT wipe s1/s2 or increment _G.soldiers
        local x3 = bar:getNextFreeSpot(s3)
        assert.is_nil(x3)
        assert.are.equal(s1, bar.freeSpots[0][0])
        assert.are.equal(s2, bar.freeSpots[1][0])
        assert.are.equal(2, _G.soldiers)

        -- Once s1 dies, only s1's spot is reclaimed while s2 stays intact
        s1.health = 0
        local rx, ry = bar:getNextFreeSpot(s3)
        assert.are.equal(10, rx)
        assert.are.equal(10, ry)
        assert.are.equal(s3, bar.freeSpots[0][0])
        assert.are.equal(s2, bar.freeSpots[1][0])

        _G.state = prevState
        _G.soldiers = prevSoldiers
    end)

    it("emits zero selection events from Commander:drawMouse() (G-13)", function()
        local cmd = Commander.class:new()
        cmd.isDown = true
        cmd.initialMX = 10
        cmd.initialMY = 10
        cmd.initialPressGX = 5
        cmd.initialPressGY = 5

        local eventsFired = 0
        local h1 = _G.bus.on(Events.OnUnitsSelected, function() eventsFired = eventsFired + 1 end)
        local h2 = _G.bus.on(Events.OnUnitsDeselected, function() eventsFired = eventsFired + 1 end)

        cmd:drawMouse()

        _G.bus.off(Events.OnUnitsSelected, h1)
        _G.bus.off(Events.OnUnitsDeselected, h2)
        assert.are.equal(0, eventsFired)
    end)

    it("allows SleepController to toggle buildings dragged along the same row or column (G-17)", function()
        local sc = SleepController:new()
        sc.active = true
        local prevSC = _G.SleepController
        local prevTileFn = _G.getTerrainTileOnMouse
        local origIsDown = love.mouse.isDown
        local origGetPos = love.mouse.getPosition
        _G.SleepController = sc

        local calls = {}
        sc.sleepAtLocation = function(_, gx, gy)
            calls[#calls + 1] = { gx, gy }
        end

        love.mouse.isDown = function() return true end
        love.mouse.getPosition = function() return 0, 0 end

        -- Drag horizontally: (10, 5) -> (11, 5) -> (12, 5)
        local seq = { { 10, 5 }, { 11, 5 }, { 12, 5 } }
        local idx = 0
        _G.getTerrainTileOnMouse = function()
            idx = idx + 1
            return seq[idx][1], seq[idx][2]
        end

        sc:update()
        sc:update()
        sc:update()

        love.mouse.isDown = origIsDown
        love.mouse.getPosition = origGetPos
        _G.getTerrainTileOnMouse = prevTileFn
        _G.SleepController = prevSC

        assert.are.equal(3, #calls)
        assert.are.same({ 10, 5 }, calls[1])
        assert.are.same({ 11, 5 }, calls[2])
        assert.are.same({ 12, 5 }, calls[3])
    end)

    it("does not clobber health of indestructible structures in DestructionController (G-17)", function()
        local dc = DestructionController:new()
        local indestructible = {
            health = 1000,
            class = { DESTRUCTIBLE = false },
        }
        local prevObjAt = _G.objectFromSubclassAtGlobal
        _G.objectFromSubclassAtGlobal = function() return indestructible end

        dc:destroyAtLocation(5, 5, false)

        _G.objectFromSubclassAtGlobal = prevObjAt
        assert.are.equal(1000, indestructible.health)
    end)

    it("does not decrement JobController.workers below zero under unlimitedWorkers (G-17)", function()
        local jc = JobController.class:new()
        jc.unlimitedWorkers = true
        jc.workers = 0
        local joined = nil
        local fakeWp = {
            freeSpots = 1,
            sleeping = false,
            join = function(_, w) joined = w end,
        }
        jc:add("Woodcutter", fakeWp)

        local prevGetClass = _G.getClassByName
        _G.getClassByName = function()
            return { new = function() return { state = "Idle" } end }
        end
        local worker = jc:makeWorker()
        _G.getClassByName = prevGetClass

        assert.is_truthy(worker)
        assert.are.equal(worker, joined)
        assert.are.equal(0, jc.workers)
    end)
end)
