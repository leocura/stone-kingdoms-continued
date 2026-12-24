local b = require("busted")
local describe, it, assert, before_each, after_each = b.describe, b.it, b.assert, b.before_each, b.after_each

local RabbitHerds = require("objects.Herds.RabbitHerds")
local HopsFarm = require("objects.Structures.HopsFarm")
local JobController = require("objects.Controllers.JobController")
local TaxController = require("objects.Controllers.TaxController")
local TAXES = require("objects.Enums.Taxes")
local Events = require("objects.Enums.Events")

describe("Polish Pass 8: RabbitHerds, HopsFarm, JobController & TaxController", function()
    describe("Issue 1: RabbitHerds respawn crash & moveHerd infinite loop", function()
        local savedState
        local savedHerdController

        before_each(function()
            savedState = _G.state
            savedHerdController = _G.HerdController
        end)

        after_each(function()
            _G.state = savedState
            _G.HerdController = savedHerdController
        end)

        it("respawnHerd spawns rabbits via spawnRabbit without nil-method crash", function()
            local herds = RabbitHerds.class:new()
            local spawned = {}
            herds.spawnRabbit = function(_, gx, gy, herdIndex)
                local r = { gx = gx, gy = gy, herdIndex = herdIndex }
                table.insert(spawned, r)
                herds:registerRabbit(r)
                return r
            end

            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 512 end,
                    getMapHeightInTiles = function() return 512 end,
                    isWalkable = function() return true end,
                }
            }

            local ok = herds:respawnHerd(1)
            assert.is_true(ok)
            assert.are.equal(5, #spawned)
            assert.are.equal(202, herds.rabbitHerds[1].gx)
            assert.are.equal(233, herds.rabbitHerds[1].gy)
            assert.are.equal(5, herds.rabbitHerds[1].numberOfRabbits)
        end)

        it("respawnHerd returns false when spawn point is missing or unwalkable", function()
            local herds = RabbitHerds.class:new()
            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 512 end,
                    isWalkable = function() return false end,
                }
            }
            assert.is_false(herds:respawnHerd(1))
            assert.is_false(herds:respawnHerd(99))
        end)

        it("moveHerd terminates cleanly when completely enclosed by unwalkable tiles", function()
            local herds = RabbitHerds.class:new()
            local checks = 0
            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 128 end,
                    getMapHeightInTiles = function() return 128 end,
                    getWalkable = function()
                        checks = checks + 1
                        return 1
                    end,
                }
            }
            local herd = { gx = 50, gy = 50, waitTimer = 20, migrating = false }
            local moved = herds:moveHerd(herd)
            assert.is_false(moved)
            assert.is_true(checks > 0 and checks <= 32)
            assert.are.equal(50, herd.gx)
            assert.are.equal(50, herd.gy)
            assert.are.equal(0, herd.waitTimer)
            assert.is_false(herd.migrating)
        end)

        it("moveHerd clamps target coordinates within map bounds near borders", function()
            local herds = RabbitHerds.class:new()
            local outOfBounds = false
            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 64 end,
                    getMapHeightInTiles = function() return 32 end,
                    getWalkable = function(_, x, y)
                        if x < 0 or x >= 64 or y < 0 or y >= 32 then
                            outOfBounds = true
                            return 1
                        end
                        return 0
                    end,
                }
            }
            local cornerA = { gx = 0, gy = 0, waitTimer = 15, migrating = false }
            local cornerB = { gx = 63, gy = 31, waitTimer = 15, migrating = false }
            assert.is_true(herds:moveHerd(cornerA))
            assert.is_true(herds:moveHerd(cornerB))
            assert.is_false(outOfBounds)
            assert.is_true(cornerA.gx >= 0 and cornerA.gx < 64)
            assert.is_true(cornerA.gy >= 0 and cornerA.gy < 32)
            assert.is_true(cornerB.gx >= 0 and cornerB.gx < 64)
            assert.is_true(cornerB.gy >= 0 and cornerB.gy < 32)
        end)

        it("handles nil/missing herds safely in removeRabbit, getHerdPosition, herdReachedLocation, and deserialize", function()
            local herds = RabbitHerds.class:new()
            assert.has_no.errors(function()
                herds:removeRabbit({ herdIndex = 7 })
                herds:herdReachedLocation(7)
                herds:deserialize(nil)
                herds:deserialize({})
            end)
            local gx, gy = herds:getHerdPosition(7)
            assert.is_nil(gx)
            assert.is_nil(gy)

            local rabbit = { herdIndex = 1 }
            herds:registerRabbit(rabbit)
            herds:removeRabbit(rabbit)
            herds:removeRabbit(rabbit)
            assert.are.equal(0, herds.rabbitHerds[1].numberOfRabbits)
        end)
    end)

    describe("Issue 2: HopsFarm:join quitJob & HopsFarmPlant:reset counters", function()
        local savedJobController
        local savedTimeController

        before_each(function()
            savedJobController = _G.JobController
            savedTimeController = _G.TimeController
        end)

        after_each(function()
            _G.JobController = savedJobController
            _G.TimeController = savedTimeController
        end)

        it("HopsFarm:join calls worker:quitJob() instead of worker:die() when health == -1", function()
            local removedJob, removedObj
            _G.JobController = {
                remove = function(_, job, obj)
                    removedJob = job
                    removedObj = obj
                end
            }
            local farm = HopsFarm:allocate()
            farm.health = -1
            farm.freeSpots = 1

            local quitCalled = false
            local dieCalled = false
            local worker = {
                quitJob = function(self)
                    quitCalled = true
                    self.toBeDeleted = true
                end,
                die = function()
                    dieCalled = true
                end,
            }

            farm:join(worker)
            assert.is_true(quitCalled)
            assert.is_false(dieCalled)
            assert.are.equal("HopsFarmer", removedJob)
            assert.are.equal(farm, removedObj)
            assert.is_nil(farm.hopsWorker)
        end)

        it("HopsFarmPlant:reset clears hopsMatureCounter and startedGrowing so winter gating holds on next cycle", function()
            local HopsFarmPlant = _G.getClassByName("HopsFarmPlant")
            assert.is_truthy(HopsFarmPlant)

            local plant = HopsFarmPlant:allocate()
            plant.isPlant = true
            plant.state = 3
            plant.hasHopsResource = true
            plant.hopsMatureCounter = 7.5
            plant.startedGrowing = true
            plant.parent = { tilesSowed = 10, availablePlantTiles = 10, state = 2, tilesFullyGrown = 0 }
            plant.render = function() end

            plant:reset()
            assert.are.equal(-1, plant.state)
            assert.is_false(plant.hasHopsResource)
            assert.are.equal(0, plant.hopsMatureCounter)
            assert.is_false(plant.startedGrowing)

            -- Simulate re-sowing in Winter: plant must NOT grow because startedGrowing was reset
            plant.state = 1
            _G.TimeController = { getSeason = function() return "Winter" end }
            plant:update(10)
            assert.are.equal(1, plant.state)
            assert.are.equal(0, plant.hopsMatureCounter)
            assert.is_false(plant.startedGrowing)
        end)

        it("HopsFarmPlant:takeResource clears hopsMatureCounter and startedGrowing", function()
            local HopsFarmPlant = _G.getClassByName("HopsFarmPlant")
            local plant = HopsFarmPlant:allocate()
            plant.isPlant = true
            plant.state = 7
            plant.hasHopsResource = true
            plant.hopsMatureCounter = 4.2
            plant.startedGrowing = true
            plant.setState = function(self, st) self.state = st end

            local taken = plant:takeResource()
            assert.is_true(taken)
            assert.are.equal(0, plant.state)
            assert.is_false(plant.hasHopsResource)
            assert.are.equal(0, plant.hopsMatureCounter)
            assert.is_false(plant.startedGrowing)
        end)
    end)

    describe("Issue 3: JobController:makeWorker dead-workplace & quitJob handling", function()
        local savedGetClassByName
        local savedSpawnX, savedSpawnY

        before_each(function()
            savedGetClassByName = _G.getClassByName
            savedSpawnX, savedSpawnY = _G.spawnPointX, _G.spawnPointY
            _G.spawnPointX, _G.spawnPointY = 10, 10
        end)

        after_each(function()
            _G.getClassByName = savedGetClassByName
            _G.spawnPointX, _G.spawnPointY = savedSpawnX, savedSpawnY
        end)

        it("prunes workplaces with health == -1 without decrementing workers and hires for the next healthy workplace", function()
            local ctrl = JobController.class:new()
            ctrl.workers = 1

            local deadFarm = {
                health = -1,
                freeSpots = 1,
                sleeping = false,
                join = function() error("should not join dead workplace") end,
            }
            local joinedWorker = nil
            local healthyFarm = {
                health = 100,
                freeSpots = 1,
                sleeping = false,
                join = function(self, w)
                    joinedWorker = w
                    w.workplace = self
                    self.freeSpots = 0
                end,
            }
            ctrl:add("HopsFarmer", deadFarm)
            ctrl:add("HopsFarmer", healthyFarm)

            _G.getClassByName = function()
                return {
                    new = function(_, gx, gy, job)
                        return { gx = gx, gy = gy, job = job, state = "Idle", toBeDeleted = false }
                    end
                }
            end

            local worker = ctrl:makeWorker()
            assert.is_truthy(worker)
            assert.are.equal(joinedWorker, worker)
            assert.are.equal("Go to workplace", worker.state)
            assert.are.equal(0, ctrl.workers)
            assert.are.equal(1, #ctrl.list["HopsFarmer"])
            assert.are.equal(healthyFarm, ctrl.list["HopsFarmer"][1])
        end)

        it("does not overwrite worker.state when workplace:join marks worker.toBeDeleted via quitJob", function()
            local ctrl = JobController.class:new()
            ctrl.workers = 1

            local spawnedWorker
            local rejectingWorkplace = {
                health = 50,
                freeSpots = 1,
                sleeping = false,
                join = function(_, w)
                    w.state = "Quit"
                    w.toBeDeleted = true
                end,
            }
            ctrl:add("Woodcutter", rejectingWorkplace)

            _G.getClassByName = function()
                return {
                    new = function(_, gx, gy, job)
                        spawnedWorker = { gx = gx, gy = gy, job = job, state = "Idle", toBeDeleted = false }
                        return spawnedWorker
                    end
                }
            end

            local result = ctrl:makeWorker()
            assert.is_nil(result)
            assert.is_true(spawnedWorker.toBeDeleted)
            assert.are.equal("Quit", spawnedWorker.state)
        end)
    end)

    describe("Issue 4: TaxController autoTax event ordering & setTaxLevel taxOption sync", function()
        local origState, origTax, origCampfire, origDt, origBusEmit

        before_each(function()
            origState = _G.state
            origTax = _G.TaxController
            origCampfire = _G.campfire
            origDt = _G.dt
            origBusEmit = _G.bus.emit
        end)

        after_each(function()
            _G.state = origState
            _G.TaxController = origTax
            _G.campfire = origCampfire
            _G.dt = origDt
            _G.bus.emit = origBusEmit
        end)

        it("setTaxLevel synchronizes taxOption for all 10 tax levels and defaults invalid levels to 4", function()
            local ctrl = TaxController.class:new()
            local expected = {
                { TAXES.GenerousBribe, 1 },
                { TAXES.LargeBribe, 2 },
                { TAXES.SmallBribe, 3 },
                { TAXES.NoTaxes, 4 },
                { TAXES.LowTaxes, 5 },
                { TAXES.AverageTaxes, 6 },
                { TAXES.HighTaxes, 7 },
                { TAXES.MeanTaxes, 8 },
                { TAXES.ExtortionateTaxes, 9 },
                { TAXES.DownrightCruelTaxes, 10 },
            }
            for _, pair in ipairs(expected) do
                ctrl:setTaxLevel(pair[1])
                assert.are.equal(pair[2], ctrl.taxOption)
            end
            ctrl:setTaxLevel("InvalidLevel")
            assert.are.equal(4, ctrl.taxOption)
            assert.are.equal(0, ctrl.taxLevel)
        end)

        it("emits OnTaxCollected with pre-autoTax collected values when autoTax switches down to NoTaxes", function()
            local ctrl = TaxController.class:new()
            _G.TaxController = ctrl
            _G.campfire = { peasants = 0 }
            _G.state = { gold = 100, population = 10, popularity = 51 }
            _G.dt = TaxController.class.TAX_INTERVAL
            ctrl.autoTax = true
            ctrl:setTaxLevel(TAXES.HighTaxes)

            local taxEvents = {}
            local goldEvents = {}
            _G.bus.emit = function(event, ...)
                if event == Events.OnTaxCollected then
                    table.insert(taxEvents, { ... })
                elseif event == Events.OnGoldChanged then
                    table.insert(goldEvents, { ... })
                end
            end

            ctrl:update()

            assert.are.equal(110, _G.state.gold)
            assert.are.equal(1, #taxEvents)
            assert.are.equal(-6, taxEvents[1][1])
            assert.are.equal(1.0, taxEvents[1][2])
            assert.are.equal(10, taxEvents[1][3])
            assert.are.equal(1, #goldEvents)
            assert.are.equal(100, goldEvents[1][1])
            assert.are.equal(110, goldEvents[1][2])

            -- Post-collection, autoTax adjusted to NoTaxes for the next cycle while staying enabled
            assert.are.equal(TaxController.class.TAX_LEVELS[TAXES.NoTaxes], ctrl:getTaxLevel())
            assert.are.equal(4, ctrl.taxOption)
            assert.is_true(ctrl.autoTax)
        end)

        it("emits OnTaxCollected with pre-autoTax collected values when autoTax switches up to DownrightCruelTaxes", function()
            local ctrl = TaxController.class:new()
            _G.TaxController = ctrl
            _G.campfire = { peasants = 0 }
            _G.state = { gold = 100, population = 10, popularity = 70 }
            _G.dt = TaxController.class.TAX_INTERVAL
            ctrl.autoTax = true
            ctrl:setTaxLevel(TAXES.LowTaxes)

            local taxEvents = {}
            _G.bus.emit = function(event, ...)
                if event == Events.OnTaxCollected then
                    table.insert(taxEvents, { ... })
                end
            end

            ctrl:update()

            assert.are.equal(106, _G.state.gold)
            assert.are.equal(1, #taxEvents)
            assert.are.equal(-2, taxEvents[1][1])
            assert.are.equal(0.6, taxEvents[1][2])
            assert.are.equal(6, taxEvents[1][3])

            assert.are.equal(TaxController.class.TAX_LEVELS[TAXES.DownrightCruelTaxes], ctrl:getTaxLevel())
            assert.are.equal(10, ctrl.taxOption)
            assert.is_true(ctrl.autoTax)
        end)

        it("preserves autoTax = true across TaxController:deserialize", function()
            local ctrl = TaxController.class:new()
            _G.TaxController = ctrl
            _G.campfire = { peasants = 0 }
            _G.state = { gold = 100, population = 10, popularity = 60 }

            ctrl:deserialize({
                taxLevel = 1.0,
                timer = 5,
                taxText = "High",
                goldFactor = 1.0,
                moodFactor = -6,
                taxOption = 7,
                autoTax = true,
            })

            assert.is_true(ctrl.autoTax)
            assert.are.equal(7, ctrl.taxOption)
        end)
    end)
end)
