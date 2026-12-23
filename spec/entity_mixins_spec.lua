local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Barracks = require("objects.Structures.Barracks")
local StoneBarracks = require("objects.Structures.StoneBarracks")
local Cathedral = require("objects.Structures.Cathedral")
local EngineersGuild = require("objects.Structures.EngineersGuild")
local TunnelersGuild = require("objects.Structures.TunnelersGuild")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Armoury = require("objects.Structures.Armoury")
local WheatFarmer = require("objects.Units.WheatFarmer")
local HopsFarmer = require("objects.Units.HopsFarmer")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")

describe("Entity Mixins (MNT-01)", function()
    before_each(function()
        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.soldiers = 0
        if _G.stockpile and _G.stockpile.initialize then
            _G.stockpile:initialize()
        end
        if _G.foodpile and _G.foodpile.initialize then
            _G.foodpile:initialize()
        end
        if _G.weaponpile and _G.weaponpile.initialize then
            _G.weaponpile:initialize()
        end
    end)

    after_each(function()
        _G.state:destroy()
    end)

    describe("RallySpotMixin", function()
        local rallyClasses = {
            { name = "Barracks", cls = Barracks, hasFree = "anyFreeSpots", field = "freeSpots" },
            { name = "StoneBarracks", cls = StoneBarracks, hasFree = "anyFreeSpots", field = "freeSpots" },
            { name = "Cathedral", cls = Cathedral, hasFree = "anyFreeArmySpots", field = "freeArmySpots" },
            { name = "EngineersGuild", cls = EngineersGuild, hasFree = "anyFreeSpots", field = "freeSpots" },
            { name = "TunnelersGuild", cls = TunnelersGuild, hasFree = "anyFreeSpots", field = "freeSpots" },
        }

        for _, entry in ipairs(rallyClasses) do
            it(entry.name .. " checks global walkability instead of map origin (0..9, 0..9)", function()
                -- Block the entire map origin corner (0..18, 0..18)
                for ox = 0, 18 do
                    for oy = 0, 18 do
                        _G.state.map:setWalkable(ox, oy, 1)
                    end
                end
                local building = entry.cls:new(40, 40)
                assert.is_true(building[entry.hasFree](building))
                local gx, gy, dir = building:getNextFreeSpot({ id = "soldier_1" })
                assert.is_not_nil(gx)
                assert.is_not_nil(gy)
                assert.are.equal("south", dir)
                assert.is_true(gx >= 40)
                assert.is_true(gy >= 40)
                assert.is_true(_G.state.map:isWalkable(gx, gy))
            end)

            it(entry.name .. " returns nil without stack overflow when all rally spots are unwalkable", function()
                local building = entry.cls:new(40, 40)
                local cfg = entry.cls.static.RALLY_SPOT_CONFIG
                for xx = cfg.minX, cfg.maxX do
                    for yy = cfg.minY, cfg.maxY do
                        _G.state.map:setWalkable(40 + xx, 40 + yy, 1)
                    end
                end
                building:freeAllSpots()
                assert.is_false(building[entry.hasFree](building))
                local gx, gy = building:getNextFreeSpot({ id = "soldier_blocked" })
                assert.is_nil(gx)
                assert.is_nil(gy)
            end)
        end

        it("Barracks respects exclusion mask and skips globally blocked rally tiles", function()
            _G.state.map:setWalkable(40 + 0, 40 + 5, 1)
            local barracks = Barracks:new(40, 40)
            local gx, gy = barracks:getNextFreeSpot({ id = "s1" })
            assert.is_not_nil(gx)
            -- (40, 45) was blocked so it must not be chosen
            assert.is_false(gx == 40 and gy == 45)
            -- Excluded tiles must never be marked true
            assert.is_nil(barracks.freeSpots[7][2])
            assert.is_nil(barracks.freeSpots[2][7])
            assert.is_nil(barracks.freeSpots[7][7])
            assert.is_nil(barracks.freeSpots[0][0])
        end)

        it("Cathedral preserves freeArmySpots across serialize and load", function()
            local cathedral = Cathedral:new(30, 30)
            local data = cathedral:serialize()
            assert.is_table(data.freeArmySpots)
            local restored = Cathedral:allocate()
            restored.gx = 30
            restored.gy = 30
            restored:loadRallySpots(data.freeArmySpots)
            assert.is_true(restored:anyFreeArmySpots())
        end)
    end)

    describe("StoragePileMixin", function()
        it("Stockpile re-indexes .key on subsequent piles when an earlier pile empties", function()
            local sp = Stockpile:new(20, 20)
            -- Fill pile 1 completely (48 wood), pile 2 completely (48 wood), and pile 3 with 1 wood
            for _ = 1, 97 do
                assert.is_true(sp:store("wood"))
            end
            local list = _G.stockpile.resources["wood"]
            assert.are.equal(3, #list)
            assert.are.equal(1, list[1].key)
            assert.are.equal(2, list[2].key)
            assert.are.equal(3, list[3].key)

            local pile1, pile2, pile3 = list[1], list[2], list[3]
            -- Empty pile 1 directly (non-last element)
            for _ = 1, 48 do
                assert.is_true(sp:take("wood", pile1))
            end
            assert.are.equal(2, #list)
            assert.are.equal(pile2, list[1])
            assert.are.equal(1, pile2.key)
            assert.are.equal(pile3, list[2])
            assert.are.equal(2, pile3.key)
            assert.is_nil(pile1.key)
            assert.are.equal(49, _G.state.resources["wood"])

            -- Now empty pile 2 (new index 1) and verify pile 3 shifts to key 1
            for _ = 1, 48 do
                assert.is_true(sp:take("wood", pile2))
            end
            assert.are.equal(1, #list)
            assert.are.equal(pile3, list[1])
            assert.are.equal(1, pile3.key)
            assert.are.equal(1, _G.state.resources["wood"])
        end)

        it("Granary re-indexes .key when non-last food pile empties and restores notFull on fallback take", function()
            local gr = Granary:new(20, 20)
            -- Store 17 apples: pile 1 full (8), pile 2 full (8), pile 3 has 1
            for _ = 1, 17 do
                assert.is_true(gr:store(FOOD.apples))
            end
            local list = _G.foodpile.food[FOOD.apples]
            assert.are.equal(3, #list)
            local pile1, pile2, pile3 = list[1], list[2], list[3]

            -- Fallback take with nil `from` takes from pile 1 (which was full -> must increment notFullFoods)
            local notFullBefore = _G.state.notFullFoods[FOOD.apples]
            assert.is_true(gr:take(FOOD.apples, nil))
            assert.are.equal(notFullBefore + 1, _G.state.notFullFoods[FOOD.apples])

            -- Empty rest of pile 1
            for _ = 1, 7 do
                assert.is_true(gr:take(FOOD.apples, pile1))
            end
            assert.are.equal(2, #list)
            assert.are.equal(pile2, list[1])
            assert.are.equal(1, pile2.key)
            assert.are.equal(pile3, list[2])
            assert.are.equal(2, pile3.key)
        end)

        it("Armoury take fallback does not crash past 4 slots and destroy() re-indexes remaining armouries", function()
            local a1 = Armoury:new(20, 20)
            local a2 = Armoury:new(30, 20)

            -- Previously crashed at index 5 because of copy-pasted `for index = 1, 9`
            assert.is_false(a1:take(WEAPON.bow, nil))

            assert.is_true(a1:store(WEAPON.bow))
            assert.is_true(a2:store(WEAPON.bow))
            local list = _G.weaponpile.weapons[WEAPON.bow]
            assert.are.equal(2, #list)
            local pile2 = list[2]
            assert.are.equal(2, pile2.key)

            a1:destroy()
            assert.are.equal(1, #list)
            assert.are.equal(pile2, list[1])
            assert.are.equal(1, pile2.key)
            assert.are.equal(1, _G.state.weapons[WEAPON.bow])
        end)
    end)

    describe("CropFarmerMixin", function()
        local INV_SQRT2 = 1 / math.sqrt(2)

        it("anchorWorkPosition updates both gx and gy on WheatFarmer and HopsFarmer", function()
            for _, cls in ipairs({ WheatFarmer, HopsFarmer }) do
                local farmer = cls:allocate()
                farmer.gx = 1
                farmer.gy = 2
                farmer.waypointX = 17
                farmer.waypointY = 23
                farmer:anchorWorkPosition()
                assert.are.equal(17, farmer.gx)
                assert.are.equal(23, farmer.gy)
                assert.are.equal(17000, farmer.fx)
                assert.are.equal(23000, farmer.fy)
            end
        end)

        it("sets diagonalWalkSpeed = straightWalkSpeed / sqrt(2) across hoe, seed, and scythe", function()
            local mockWorkplace = {
                updateTiles = function() end,
                work = function() end
            }
            for _, cls in ipairs({ WheatFarmer, HopsFarmer }) do
                local farmer = cls:allocate()
                farmer.gx = 10
                farmer.gy = 10
                farmer.workplace = mockWorkplace
                farmer.farmlandTiles = {}
                farmer.animation = {
                    resume = function() end,
                    pause = function() end,
                    pauseAtEnd = function() end,
                    animationIdentifier = "Gather_Walk_Hoe_South"
                }
                farmer.updatePosition = function() end
                farmer.clearPath = function() end

                farmer.state = "Hoe walking to southern tile"
                farmer:hoeLand()
                assert.is_true(farmer.diagonalWalkSpeed < farmer.straightWalkSpeed)
                assert.is_true(math.abs(farmer.diagonalWalkSpeed - farmer.straightWalkSpeed * INV_SQRT2) < 1e-3)

                farmer:hoeLandCallback(3)
                assert.are.equal(2400, farmer.straightWalkSpeed)
                assert.is_true(math.abs(farmer.diagonalWalkSpeed - 2400 * INV_SQRT2) < 1e-3)

                farmer.state = "Seed walking to southern tile"
                farmer:seedLand()
                assert.is_true(farmer.diagonalWalkSpeed < farmer.straightWalkSpeed)
                assert.is_true(math.abs(farmer.diagonalWalkSpeed - farmer.straightWalkSpeed * INV_SQRT2) < 1e-3)

                farmer:seedLandCallback()
                assert.are.equal(2400, farmer.straightWalkSpeed)
                assert.is_true(math.abs(farmer.diagonalWalkSpeed - 2400 * INV_SQRT2) < 1e-3)
            end

            -- Scythe (WheatFarmer only)
            local wf = WheatFarmer:allocate()
            wf.gx = 10
            wf.gy = 10
            wf.workplace = mockWorkplace
            wf.farmlandTiles = {}
            wf.animation = {
                resume = function() end,
                pause = function() end,
                pauseAtEnd = function() end,
                animationIdentifier = "Gather_Moving_Scythe_1_South"
            }
            wf.updatePosition = function() end
            wf.clearPath = function() end

            wf.state = "Scythe walking to southern tile"
            wf:scytheLand()
            assert.is_true(wf.diagonalWalkSpeed < wf.straightWalkSpeed)
            assert.is_true(math.abs(wf.diagonalWalkSpeed - wf.straightWalkSpeed * INV_SQRT2) < 1e-3)

            wf:scytheLandCallback(3)
            assert.are.equal(2400, wf.straightWalkSpeed)
            assert.is_true(math.abs(wf.diagonalWalkSpeed - 2400 * INV_SQRT2) < 1e-3)
        end)

        it("hoeLandGetAnim and scytheLandGetAnim resolve Northeast and Southeast accurately", function()
            local wf = WheatFarmer:allocate()
            wf.state = "Working"
            wf.moveDir = "none"
            wf.animation = { animationIdentifier = "Gather_Walk_Hoe_Northeast" }
            local a1, a2, a3 = wf:hoeLandGetAnim()
            assert.are.equal("Gather_Walk_Hoe_Northeast", a1)
            assert.are.equal("Gather_Hoe_Northeast", a2)
            assert.are.equal("Gather_Hoe_Part2_Northeast", a3)

            wf.animation = { animationIdentifier = "Gather_Walk_Hoe_Southeast" }
            a1, a2, a3 = wf:hoeLandGetAnim()
            assert.are.equal("Gather_Walk_Hoe_Southeast", a1)
            assert.are.equal("Gather_Hoe_Southeast", a2)
            assert.are.equal("Gather_Hoe_Part2_Southeast", a3)

            wf.moveDir = "northeast"
            wf.currentTile = { gx = 10, gy = 10 }
            wf.isPositionAt = function(_, x, y)
                return x == 9 and y == 12
            end
            a1, a2, a3 = wf:scytheLandGetAnim()
            assert.are.equal("Gather_Moving_Scythe_1_Northeast", a1)
            assert.are.equal("Gather_Moving_Scythe_2_North", a2)
            assert.are.equal("Gather_Moving_Scythe_3_North", a3)
        end)

        it("dirSubUpdate selects Wheat vs Hops carrying animations accurately", function()
            local wf = WheatFarmer:allocate()
            wf.state = "Going to stockpile"
            wf.moveDir = "northeast"
            wf.wheat = 2
            wf:dirSubUpdate()
            assert.are.equal("Walking_Wheat_Northeast", wf.animation.animationIdentifier)

            local hf = HopsFarmer:allocate()
            hf.state = "Going to stockpile"
            hf.moveDir = "southwest"
            hf.hops = 4
            hf:dirSubUpdate()
            assert.are.equal("Walking_Hops_Southwest", hf.animation.animationIdentifier)

            hf.state = "Going to seed the land"
            hf.moveDir = "east"
            hf:dirSubUpdate()
            assert.are.equal("Walking_Apples_East", hf.animation.animationIdentifier)
        end)
    end)
end)
