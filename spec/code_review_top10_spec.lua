local b = require("busted")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local assert = require("luassert")

local State = require("objects.State")
local PathController = require("objects.Controllers.PathController")
local ArrowController = require("objects.Controllers.ArrowController")
local DefenseController = require("objects.Controllers.DefenseController")
local GatehouseBehavior = require("objects.Combat.GatehouseBehavior")
local CombatSpatialIndex = require("objects.CombatSpatialIndex")
local EconomySync = require("objects.Economy.EconomySync")
local ExtendedChains = require("objects.Economy.ExtendedChains")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local LedgerController = require("objects.Controllers.LedgerController")
local Factions = require("objects.Enums.Factions")
local Spearman = require("objects.Units.Spearman")
local Knight = require("objects.Units.Knight")
local StoneWall = require("objects.Structures.StoneWall")
local StoneGate = require("objects.Structures.StoneGate")
local Drawbridge = require("objects.Structures.Drawbridge")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local PitchDitch = require("objects.Structures.PitchDitch")
local Unit = require("objects.Units.Unit")

describe("Top 10 critical code quality fixes", function()
    local savedState
    local savedArrow
    local savedDefense
    local savedFinder
    local savedCommander

    before_each(function()
        savedState = _G.state
        savedArrow = _G.ArrowController
        savedDefense = _G.DefenseController
        savedFinder = _G.finder
        savedCommander = _G.Commander

        _G.state = State:new()
        _G.state.initialized = true
        _G.ArrowController = ArrowController
        ArrowController:clear()
        _G.DefenseController = DefenseController
        DefenseController:clear()
    end)

    after_each(function()
        ArrowController:clear()
        DefenseController:clear()
        if _G.state and _G.state ~= savedState and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = savedState
        _G.ArrowController = savedArrow
        _G.DefenseController = savedDefense
        _G.finder = savedFinder
        _G.Commander = savedCommander
    end)

    it("1. computes layer-1 profileKey when requestPathToMultipleGoals has a single layered goal", function()
        local pushed = {}
        local origChannel = _G.channel
        _G.channel = {
            request = {
                push = function(_, req)
                    pushed[#pushed + 1] = req
                end,
            },
            receive = {
                pop = function()
                    return nil
                end,
            },
        }
        local ok, err = pcall(function()
            local pc = PathController.class:new()
            pc:requestPathToMultipleGoals(10, 10, { { x = 15, y = 15, layer = 1 } }, {
                faction = Factions.PLAYER,
                canClimb = true,
                startLayer = 0,
                endLayer = 0,
            })
            assert.are.equal(1, #pushed)
            assert.are.equal(1, pushed[1].profile.endLayer)
            assert.are.equal("1:1:0:1", pushed[1].profileKey)

            -- Also works when caller passes nil profile
            pc:requestPathToMultipleGoals(10, 10, { { x = 15, y = 15, layer = 1 } }, nil)
            assert.are.equal(2, #pushed)
            assert.are.equal("1:1:0:1", pushed[2].profileKey)
        end)
        _G.channel = origChannel
        assert.is_true(ok, tostring(err))
    end)

    it("2. pathfinding_thread uses truthy path + path.fill instead of non-existent path.found", function()
        local f = assert(io.open("libraries/pathfinding_thread.lua", "r"))
        local src = f:read("*a")
        f:close()
        assert.is_nil(src:find("path%.found", 1, false))
        assert.is_truthy(src:find("if path and pathRequest%.walkableNodes and path%.fill then", 1, false))
        assert.is_truthy(src:find("pathRequest%.profileKey = makeProfileKey%(profile%)", 1, false))
    end)

    it("3. prevents squad movement deadlock when a squadmate gets No path or dies while waiting", function()
        local Commander = _G.Commander
        local u1 = Spearman:new(20, 20, Factions.PLAYER)
        local u2 = Spearman:new(21, 20, Factions.PLAYER)
        local origGetTile = _G.getTerrainTileOnMouse
        local origFindHostile = Commander.findHostileAtTile
        _G.getTerrainTileOnMouse = function() return 25, 20 end
        Commander.findHostileAtTile = function() return nil end
        Commander.selectedUnits = { u1, u2 }

        -- Stub floodfill to return 2 valid ground tiles and requestPath to stay pending
        local origFloodfill = Commander.floodfill
        local origReq1 = u1.requestPath
        local origReq2 = u2.requestPath
        Commander.floodfill = function()
            return { { 25, 20, 0 }, { 26, 20, 0 } }
        end
        u1.requestPath = function(self)
            self.pathState = "Waiting for path"
            return true
        end
        u2.requestPath = function(self)
            self.pathState = "Waiting for path"
            return true
        end

        Commander.dragging = false
        Commander:mousereleased(0, 0, 2)
        Commander.floodfill = origFloodfill
        u1.requestPath = origReq1
        u2.requestPath = origReq2

        assert.are.equal("Waiting to go to waypoint", u1.state)
        assert.are.equal("Waiting to go to waypoint", u2.state)

        -- u1 finds a path, u2 fails with No path -> u1 must NOT deadlock; u2 returns to Idle
        u1.pathState = "Found"
        u1:update(0.016)
        assert.are.equal("Waiting to go to waypoint", u1.state)

        u2.pathState = "No path"
        u2:update(0.016)
        assert.are.equal("Idle", u2.state)
        assert.are.equal("Going to waypoint", u1.state)

        -- Also verify death releases barrier
        local u3 = Spearman:new(22, 20, Factions.PLAYER)
        local u4 = Spearman:new(23, 20, Factions.PLAYER)
        Commander.selectedUnits = { u3, u4 }
        Commander.floodfill = function()
            return { { 27, 20, 0 }, { 28, 20, 0 } }
        end
        u3.requestPath = function(self)
            self.pathState = "Waiting for path"
            return true
        end
        u4.requestPath = function(self)
            self.pathState = "Waiting for path"
            return true
        end
        Commander:mousereleased(0, 0, 2)
        Commander.floodfill = origFloodfill
        _G.getTerrainTileOnMouse = origGetTile
        Commander.findHostileAtTile = origFindHostile

        u3.pathState = "Found"
        u3:update(0.016)
        u4:die()
        assert.are.equal("Going to waypoint", u3.state)
    end)

    it("4. preserves full unit selection when floodfill returns fewer tiles than selected units", function()
        local Commander = _G.Commander
        local u1 = Spearman:new(20, 22, Factions.PLAYER)
        local u2 = Spearman:new(21, 22, Factions.PLAYER)
        local u3 = Spearman:new(22, 22, Factions.PLAYER)
        local origGetTile = _G.getTerrainTileOnMouse
        local origFindHostile = Commander.findHostileAtTile
        _G.getTerrainTileOnMouse = function() return 25, 22 end
        Commander.findHostileAtTile = function() return nil end
        Commander.selectedUnits = { u1, u2, u3 }

        local origFloodfill = Commander.floodfill
        Commander.floodfill = function()
            return { { 25, 22, 0 } } -- only 1 tile available (e.g. narrow tower top)
        end
        Commander.dragging = false
        Commander:mousereleased(0, 0, 2)
        assert.are.equal(3, #Commander.selectedUnits)

        -- Zero walkable tiles must also preserve selection
        Commander.floodfill = function()
            return {}
        end
        Commander:mousereleased(0, 0, 2)
        Commander.floodfill = origFloodfill
        _G.getTerrainTileOnMouse = origGetTile
        Commander.findHostileAtTile = origFindHostile
        assert.are.equal(3, #Commander.selectedUnits)
    end)

    it("5. snapshots spatial buckets and combatants list so mid-loop kills never skip AOE targets", function()
        -- CombatSpatialIndex:queryRadius safe against swap-remove during callback
        local idx = CombatSpatialIndex:new(16)
        local units = {}
        for i = 1, 5 do
            units[i] = { gx = 10 + i * 0.1, gy = 10 }
            idx:insert(units[i])
        end
        local visited = 0
        idx:queryRadius(10, 10, 4, function(u)
            visited = visited + 1
            idx:remove(u)
        end)
        assert.are.equal(5, visited)
        assert.are.equal(0, idx.count)

        -- BoilingOilPot:pour hits ALL 4 low-HP enemies even when each dies and unregisters mid-loop
        local pot = BoilingOilPot:new(30, 30)
        pot.oilCharges = 5
        local enemies = {}
        for i = 1, 4 do
            local e = Spearman:new(30, 31, Factions.ENEMY)
            e.health = 1
            enemies[i] = e
        end
        local ok, res = pot:pour(30, 31, { force = true })
        assert.is_true(ok)
        assert.are.equal(4, type(res) == 'table' and res.hits or res)
        for i = 1, 4 do
            assert.is_true(enemies[i].isDead == true or enemies[i].state == "Dying")
        end

        -- PitchDitch:applyBurnDamage hits ALL 3 low-HP enemies even when each dies mid-loop
        local ditch = PitchDitch:new(35, 35)
        local burnEnemies = {}
        for i = 1, 3 do
            local e = Spearman:new(35, 35, Factions.ENEMY)
            e.health = 1
            burnEnemies[i] = e
        end
        local burnHits = ditch:applyBurnDamage(50)
        assert.are.equal(3, burnHits)
        for i = 1, 3 do
            assert.is_true(burnEnemies[i].isDead == true or burnEnemies[i].state == "Dying")
        end
    end)

    it("6. prevents splash knockback from teleporting ground or non-climbing units onto sheer walls", function()
        local wall = StoneWall:new(32, 30)
        assert.is_not_nil(wall)
        assert.is_true((_G.state.map:getWalkingHeight(32, 30) or 0) >= 36)

        -- Ground Spearman right in front of a 48px wall must not be knocked onto the wall top
        local groundFoot = Spearman:new(31, 30, Factions.ENEMY)
        groundFoot.health = 500
        local knight = Knight:new(31, 30, Factions.ENEMY)
        knight.health = 500

        local boulder = ArrowController:shootProjectile("boulder", {
            gx = 20, gy = 30, fx = 20000, fy = 30000, faction = Factions.PLAYER,
        }, 30, 30)
        assert.is_not_nil(boulder)
        boulder:applyImpactEffects(30, 30)

        assert.are_not.equal(32, math.floor(groundFoot.gx))
        assert.are.equal(0, groundFoot:getWalkingHeight())
        assert.are_not.equal(32, math.floor(knight.gx))
        assert.are.equal(0, knight:getWalkingHeight())
    end)

    it("7. resets elevationLayer from 1 to 0 when transitioning to a layer-0 waypoint on an overpass tile", function()
        local map = _G.state.map
        map:setOverpassHeight(25, 25, 48)
        local u = Spearman:new(25, 25, Factions.PLAYER)
        u.elevationLayer = 1
        u.pathState = "Found"
        u.waypointX = 25.5
        u.waypointY = 25.5
        u.waypointLayer = 0
        u.fx = 25500
        u.fy = 25500
        u:updatePosition()
        assert.are.equal(0, u.elevationLayer)
    end)

    it("8. Unit:pathfind invokes noPathCallback on empty nd[0] and retries on single-axis start drift", function()
        -- 8a: empty nd[0] invokes noPathCallback
        local called = false
        local u = Spearman:new(15, 15, Factions.PLAYER)
        u.gx, u.gy = 15, 15
        u.startx, u.starty = 15, 15
        u.endx, u.endy = 20, 15
        u.pathState = "Waiting for path"
        u.noPathCallback = function()
            called = true
        end
        _G.finder = {
            getPath = function()
                return { { 15, 15, 0 } }
            end,
        }
        local res = Unit.pathfind(u)
        assert.is_false(res)
        assert.are.equal("No path", u.pathState)
        assert.is_true(called)

        -- 8b: single-axis drift (only gx changed, gy unchanged) retries requestPath on path == 2
        local retried = false
        local u2 = Spearman:new(16, 15, Factions.PLAYER)
        u2.gx, u2.gy = 16.2, 15.2
        u2.startx, u2.starty = 15, 15 -- drifted on X only!
        u2.endx, u2.endy = 20, 15
        u2.pathState = "Waiting for path"
        u2.requestPath = function()
            retried = true
        end
        _G.finder = {
            getPath = function()
                return 2
            end,
        }
        Unit.pathfind(u2)
        assert.is_true(retried)
    end)

    it("9. avoids redundant per-frame map writes in GatehouseBehavior and Drawbridge steady state", function()
        local gate = StoneGate:new(40, 40, "south")
        local bridge = Drawbridge:new(41, 45, "south")

        -- Warm up one tick so initial state is applied
        GatehouseBehavior.updateGate(gate, 0.016)
        bridge:update(0.016)

        local map = _G.state.map
        local origSetWalkable = map.setWalkable
        local origSetAccess = map.setTileAccess
        local writes = 0
        map.setWalkable = function(self, ...)
            writes = writes + 1
            return origSetWalkable(self, ...)
        end
        map.setTileAccess = function(self, ...)
            writes = writes + 1
            return origSetAccess(self, ...)
        end

        local ok, err = pcall(function()
            GatehouseBehavior.updateGate(gate, 0.016)
            bridge:update(0.016)
            assert.are.equal(0, writes)
        end)
        map.setWalkable = origSetWalkable
        map.setTileAccess = origSetAccess
        assert.is_true(ok, tostring(err))
    end)

    it("10. routes extended food variants (turnips, carrots, honeycomb, honey) to foodpile/state.food", function()
        VariantRegistry.reset(true)
        ExtendedChains.registerVariants()

        for _, vid in ipairs({ "turnips", "carrots", "honeycomb", "honey" }) do
            local binding = EconomySync.getBindingForVariant(vid)
            assert.is_not_nil(binding, "expected binding for " .. vid)
            assert.are.equal("foodpile", binding.storeKey, vid .. " must bind to foodpile")
            assert.are.equal("food", binding.stateKey, vid .. " must bind to state.food")
        end

        -- Verify LedgerController:syncPhysicalSpoilage takes from foodpile, not stockpile
        local foodTaken = {}
        local stockTaken = {}
        local origFoodpile = _G.foodpile
        local origStockpile = _G.stockpile
        _G.foodpile = {
            take = function(_, key, amt)
                foodTaken[key] = (foodTaken[key] or 0) + amt
                return true
            end,
        }
        _G.stockpile = {
            take = function(_, key, amt)
                stockTaken[key] = (stockTaken[key] or 0) + amt
                return true
            end,
        }
        _G.state.food.apples = 10
        _G.state.food.cheese = 10
        _G.state.resources.apples = 10
        _G.state.resources.cheese = 10

        local ok, err = pcall(function()
            local ledger = LedgerController.class:new()
            local removed = ledger:syncPhysicalSpoilage({ turnips = 2, honey = 3 })
            assert.are.equal(5, removed)
            assert.are.equal(2, foodTaken.apples)
            assert.are.equal(3, foodTaken.cheese)
            assert.is_nil(stockTaken.apples)
            assert.is_nil(stockTaken.cheese)
        end)
        _G.foodpile = origFoodpile
        _G.stockpile = origStockpile
        assert.is_true(ok, tostring(err))
    end)
end)
