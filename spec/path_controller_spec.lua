local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local State = require("objects.State")
local PathControllerSingleton = require("objects.Controllers.PathController")
local PathController = PathControllerSingleton.class

local function makeMockChannel()
    local queue = {}
    return {
        queue = queue,
        push = function(self, item)
            self.queue[#self.queue + 1] = item
        end,
        pop = function(self)
            if #self.queue == 0 then
                return nil
            end
            return table.remove(self.queue, 1)
        end,
        clear = function(self)
            for i = #self.queue, 1, -1 do
                self.queue[i] = nil
            end
        end,
    }
end

describe("PathController critical-path coverage (TST-03)", function()
    local originalChannel
    local controller

    before_each(function()
        originalChannel = _G.channel
        _G.channel = {
            request = makeMockChannel(),
            receive = makeMockChannel(),
            mapUpdate = makeMockChannel(),
        }
        controller = PathController:new()
    end)

    after_each(function()
        _G.channel = originalChannel
    end)

    describe("cache lookup and invalidation", function()
        it("returns false on cache miss and invalidates cache cleanly", function()
            assert.is_false(controller:getPath(1, 2, 3, 4))
            assert.are.equal(0, controller.cacheGeneration)

            _G.channel.receive:push(bitser.dumps({
                sx = 1,
                sy = 2,
                ex = 3,
                ey = 4,
                found = true,
                nodes = { { 1, 2 }, { 2, 3 }, { 3, 4 } },
            }))
            controller:update()
            assert.are.equal(1, controller.rememberedCount)
            assert.are.same({ { 1, 2 }, { 2, 3 }, { 3, 4 } }, controller:getPath(1, 2, 3, 4))

            controller:invalidateCache()
            assert.are.equal(1, controller.cacheGeneration)
            assert.are.equal(0, controller.rememberedCount)
            assert.are.equal(1, controller.rememberedHead)
            assert.are.equal(0, controller.rememberedTail)
            assert.are.equal(0, controller.framesPassed)
            assert.is_false(controller:getPath(1, 2, 3, 4))
        end)

        it("caches unwalkable/not-found results as 1 and returns sentinel 2 from getPath", function()
            _G.channel.receive:push(bitser.dumps({
                sx = 5,
                sy = 5,
                ex = 9,
                ey = 9,
                found = false,
            }))
            controller:update()
            assert.are.equal(2, controller:getPath(5, 5, 9, 9))
        end)
    end)

    describe("request dispatch and UUID callbacks", function()
        it("pushes single-goal and multi-goal payloads to the request channel", function()
            controller:requestPath(2, 3, 10, 11)
            local req1 = _G.channel.request:pop()
            assert.are.same({ sx = 2, sy = 3, ex = 10, ey = 11, generation = 0 }, req1)

            local goals = { { x = 8, y = 8 }, { x = 9, y = 9 } }
            controller:requestPathToMultipleGoals(2, 3, goals)
            local req2 = _G.channel.request:pop()
            assert.are.equal(2, req2.sx)
            assert.are.equal(3, req2.sy)
            assert.are.same(goals, req2.endNodes)
        end)

        it("errors when requestPathToMultipleGoalsWithWalkableTargetArea receives empty endNodes", function()
            assert.has_error(function()
                controller:requestPathToMultipleGoalsWithWalkableTargetArea(1, 1, {}, {}, function() end)
            end)
        end)

        it("invokes and clears UUID callback on both found and not-found responses", function()
            local foundResult = nil
            controller:requestPathToMultipleGoalsWithWalkableTargetArea(
                1, 1, { { x = 4, y = 4 } }, { { 1, 1 } },
                function(nodes) foundResult = nodes end
            )
            local reqFound = _G.channel.request:pop()
            assert.is_string(reqFound.uuid)

            _G.channel.receive:push(bitser.dumps({
                uuid = reqFound.uuid,
                found = true,
                nodes = { { 2, 2 }, { 4, 4 } },
            }))
            controller:update()
            assert.are.same({ { 2, 2 }, { 4, 4 } }, foundResult)
            assert.is_nil(controller.onPathFoundCallbacks[reqFound.uuid])

            local notFoundResult = "unset"
            controller:requestPathToMultipleGoalsWithWalkableTargetArea(
                1, 1, { { x = 4, y = 4 } }, { { 1, 1 } },
                function(nodes) notFoundResult = nodes end
            )
            local reqMiss = _G.channel.request:pop()

            _G.channel.receive:push(bitser.dumps({
                uuid = reqMiss.uuid,
                found = false,
            }))
            controller:update()
            assert.is_false(notFoundResult)
            assert.is_nil(controller.onPathFoundCallbacks[reqMiss.uuid])
        end)
    end)

    describe("bounded FIFO eviction and periodic decay", function()
        it("evicts oldest cached paths when maxCachedPaths is exceeded", function()
            controller.maxCachedPaths = 3
            for i = 1, 4 do
                _G.channel.receive:push(bitser.dumps({
                    sx = i,
                    sy = 1,
                    ex = i + 10,
                    ey = 1,
                    found = true,
                    nodes = { { i, 1 }, { i + 10, 1 } },
                }))
            end
            controller:update()

            assert.are.equal(3, controller.rememberedCount)
            assert.is_false(controller:getPath(1, 1, 11, 1))
            assert.is_table(controller:getPath(2, 1, 12, 1))
            assert.is_table(controller:getPath(3, 1, 13, 1))
            assert.is_table(controller:getPath(4, 1, 14, 1))
        end)

        it("deduplicates repeated keys without inflating rememberedCount", function()
            for _ = 1, 3 do
                _G.channel.receive:push(bitser.dumps({
                    sx = 1,
                    sy = 1,
                    ex = 5,
                    ey = 5,
                    found = true,
                    nodes = { { 1, 1 }, { 5, 5 } },
                }))
            end
            controller:update()
            assert.are.equal(1, controller.rememberedCount)
        end)

        it("evicts one oldest entry after 250 update frames when multiple paths are cached", function()
            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 2, ey = 2, found = true, nodes = { { 1, 1 }, { 2, 2 } },
            }))
            _G.channel.receive:push(bitser.dumps({
                sx = 3, sy = 3, ex = 4, ey = 4, found = true, nodes = { { 3, 3 }, { 4, 4 } },
            }))
            controller:update()
            assert.are.equal(2, controller.rememberedCount)

            for _ = 1, 251 do
                controller:update()
            end
            assert.are.equal(1, controller.rememberedCount)
            assert.is_false(controller:getPath(1, 1, 2, 2))
            assert.is_table(controller:getPath(3, 3, 4, 4))
        end)
    end)

    describe("live background pathfinding thread integration", function()
        local prevState

        before_each(function()
            _G.channel = originalChannel
            prevState = _G.state
            _G.state = State:new()
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            local testState = require("states.test")
            testState.waitForPathfindingThreads(_G.state.thread, _G.state.thread2, 5.0)
            _G.finder:invalidateCache()
        end)

        after_each(function()
            _G.state:destroy()
            _G.state = prevState
        end)

        it("computes and caches a real path across walkable tiles via worker threads", function()
            _G.finder:requestPath(10, 10, 16, 14)
            local deadline = love.timer.getTime() + 3.0
            local result = false
            while love.timer.getTime() < deadline do
                _G.finder:update()
                result = _G.finder:getPath(10, 10, 16, 14)
                if result then
                    break
                end
                love.timer.sleep(0.005)
            end
            assert.is_table(result)
            assert.is_true(#result >= 2)
            assert.are.same({ 16, 14 }, result[#result])
        end)
    end)
end)
