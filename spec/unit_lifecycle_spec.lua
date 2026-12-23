local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Unit = require("objects.Units.Unit")
local Events = require("objects.Enums.Events")
local BuildingManager = require("objects.Controllers.BuildingManager")

local function makeStubBuilding(className, id, gx, gy, leaveResult)
    return {
        id = id,
        gx = gx or 10,
        gy = gy or 10,
        class = { name = className },
        leave = leaveResult ~= nil and function()
            return leaveResult
        end or nil,
    }
end

describe("Unit lifecycle & BuildingManager coverage (TST-03)", function()
    before_each(function()
        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        BuildingManager:initialize()
    end)

    after_each(function()
        _G.state:destroy()
    end)

    describe("Unit lifecycle", function()
        it("initializes coordinates, registers on object grid and active entities, and checks isPositionAt", function()
            local u = Unit:new(12, 14, "TestUnit")
            assert.are.equal(12, u.gx)
            assert.are.equal(14, u.gy)
            assert.are.equal(12500, u.fx)
            assert.are.equal(14500, u.fy)
            assert.are.equal("none", u.pathState)
            assert.are.equal("none", u.moveDir)
            assert.are.equal(u, _G.isObjectAt(u.cx, u.cy, u.i, u.o, u))
            assert.is_true(u:isPositionAt(11.5, 13.5))
            assert.is_false(u:isPositionAt(12, 14))
        end)

        it("advances waypoints via setNextWaypoint and resets moveDir", function()
            local u = Unit:new(10, 10, "TestUnit")
            u.path = true
            u.nd = { { 11, 10 }, { 12, 11 } }
            u.count = 2
            u.moveDir = "east"
            u:setNextWaypoint()
            assert.are.equal(12.5, u.waypointX)
            assert.are.equal(11.5, u.waypointY)
            assert.are.equal("none", u.moveDir)
        end)

        it("decrements population, flags toBeDeleted, and unregisters from object grid on die()", function()
            _G.state.population = 5
            local u = Unit:new(15, 15, "TestUnit")
            assert.are.equal(u, _G.isObjectAt(u.cx, u.cy, u.i, u.o, u))

            u:die()
            assert.are.equal(4, _G.state.population)
            assert.is_true(u.toBeDeleted)
            assert.is_nil(u.animation)
            assert.is_false(_G.isObjectAt(u.cx, u.cy, u.i, u.o, u))
        end)

        it("serializes core position and pathfinding state fields", function()
            local u = Unit:new(8, 9, "TestUnit")
            u.endx = 20
            u.endy = 21
            u.pathState = "Waiting for path"
            u.moveDir = "north"

            local data = u:serialize()
            assert.are.equal(8, data.gx)
            assert.are.equal(9, data.gy)
            assert.are.equal(20, data.endx)
            assert.are.equal(21, data.endy)
            assert.are.equal("Waiting for path", data.pathState)
            assert.are.equal("north", data.moveDir)
        end)
    end)

    describe("BuildingManager registration, queries, and events", function()
        it("adds and removes buildings, counts by string or class table, and emits housing events", function()
            local placedCount = 0
            local destroyedCount = 0
            local maxPopCount = 0

            local offPlaced = _G.bus.on(Events.OnBuildingPlaced, function()
                placedCount = placedCount + 1
            end)
            local offDestroyed = _G.bus.on(Events.OnBuildingDestroyed, function()
                destroyedCount = destroyedCount + 1
            end)
            local offMaxPop = _G.bus.on(Events.OnMaxPopChanged, function()
                maxPopCount = maxPopCount + 1
            end)

            local house = makeStubBuilding("House", 101, 20, 20)
            local bakery = makeStubBuilding("Bakery", 102, 24, 24)

            BuildingManager:add(house)
            BuildingManager:add(bakery)
            assert.are.equal(1, BuildingManager:count("House"))
            assert.are.equal(1, BuildingManager:count({ name = "Bakery" }))
            assert.are.equal(2, placedCount)
            assert.are.equal(1, maxPopCount)

            assert.is_true(BuildingManager:remove(house))
            assert.is_false(BuildingManager:remove(house))
            assert.are.equal(0, BuildingManager:count("House"))
            assert.are.equal(1, destroyedCount)
            assert.are.equal(2, maxPopCount)

            if type(offPlaced) == "function" then offPlaced() end
            if type(offDestroyed) == "function" then offDestroyed() end
            if type(offMaxPop) == "function" then offMaxPop() end
        end)

        it("returns defensive copies from getPlayerBuildings", function()
            local h1 = makeStubBuilding("House", 201, 10, 10)
            BuildingManager:add(h1)

            local list = BuildingManager:getPlayerBuildings("House")
            assert.are.equal(1, #list)
            list[1] = nil
            assert.are.equal(1, BuildingManager:count("House"))
        end)

        it("counts positive (good) and negative (fear) buildings accurately", function()
            BuildingManager:add(makeStubBuilding("SmallGarden", 301, 10, 10))
            BuildingManager:add(makeStubBuilding("Maypole", 302, 12, 10))
            BuildingManager:add(makeStubBuilding("Well", 303, 14, 10))
            BuildingManager:add(makeStubBuilding("Gallows", 304, 16, 10))
            BuildingManager:add(makeStubBuilding("Dungeon", 305, 18, 10))

            assert.are.equal(3, BuildingManager:getCountOfPositiveBuildings())
            assert.are.equal(2, BuildingManager:getCountOfNegativeBuildings())
        end)

        it("queries nearby buildings within Manhattan radius and filters walls in listAllActiveBuildings", function()
            local origin = makeStubBuilding("Keep", 400, 30, 30)
            local near = makeStubBuilding("Bakery", 401, 32, 31)
            local far = makeStubBuilding("Bakery", 402, 60, 60)
            local wall = makeStubBuilding("StoneWall", 403, 31, 30)

            BuildingManager:add(origin)
            BuildingManager:add(near)
            BuildingManager:add(far)
            BuildingManager:add(wall)

            local nearby = BuildingManager:getAllNearbyBuildings(origin, 5)
            assert.are.equal(3, #nearby)

            local allWithWalls = BuildingManager:listAllActiveBuildings(false)
            assert.are.equal(4, #allWithWalls)

            local allWithoutWalls = BuildingManager:listAllActiveBuildings(true)
            assert.are.equal(3, #allWithoutWalls)
            for _, bld in ipairs(allWithoutWalls) do
                assert.are_not.equal("StoneWall", bld.class.name)
            end
        end)

        it("stops at the first workplace where makeWorkerLeave succeeds", function()
            local b1 = makeStubBuilding("Bakery", 501, 10, 10, false)
            local b2 = makeStubBuilding("Bakery", 502, 12, 10, true)
            BuildingManager:add(b1)
            BuildingManager:add(b2)

            assert.is_true(BuildingManager:makeWorkerLeave())
        end)

        it("returns false from makeWorkerLeave when no building releases a worker", function()
            BuildingManager:add(makeStubBuilding("Bakery", 503, 10, 10, false))
            assert.is_false(BuildingManager:makeWorkerLeave())
        end)
    end)
end)
