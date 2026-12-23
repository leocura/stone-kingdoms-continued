local b = require("busted")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local assert = require("luassert")

local State = require("objects.State")
local CombatSpatialIndex = require("objects.CombatSpatialIndex")
local Factions = require("objects.Enums.Factions")
local Swordsman = require("objects.Units.Swordsman")
local Archer = require("objects.Units.Archer")
local ArrowController = require("objects.Controllers.ArrowController")

describe("PRF-01 CombatSpatialIndex and Soldier hot-path optimizations", function()
    describe("CombatSpatialIndex unit operations", function()
        it("inserts, updates across cells, swap-removes, and queries radii accurately", function()
            local idx = CombatSpatialIndex:new(16)
            local u1 = { id = 1, gx = 5, gy = 5 }
            local u2 = { id = 2, gx = 6, gy = 6 }
            local u3 = { id = 3, gx = 80, gy = 80 }

            assert.is_true(idx:insert(u1))
            assert.is_true(idx:insert(u2))
            assert.is_true(idx:insert(u3))
            assert.are.equal(3, idx.count)
            assert.is_true(idx:contains(u1))

            local near = {}
            idx:queryRadius(5, 5, 10, function(u)
                near[u.id] = true
            end)
            assert.is_true(near[1])
            assert.is_true(near[2])
            assert.is_nil(near[3])

            -- Move u1 across cell boundary to near u3
            u1.gx, u1.gy = 82, 82
            assert.is_true(idx:update(u1))
            assert.is_false(idx:update(u1)) -- same cell is no-op

            local nearOrigin = {}
            idx:queryRadius(5, 5, 5, function(u)
                nearOrigin[u.id] = true
            end)
            assert.is_nil(nearOrigin[1])
            assert.is_true(nearOrigin[2])

            local nearFar = {}
            idx:queryRadius(80, 80, 5, function(u)
                nearFar[u.id] = true
            end)
            assert.is_true(nearFar[1])
            assert.is_true(nearFar[3])

            -- Remove u1 and verify u3 remains intact
            assert.is_true(idx:remove(u1))
            assert.is_false(idx:remove(u1))
            assert.are.equal(2, idx.count)
            assert.is_false(idx:contains(u1))
            assert.is_true(idx:contains(u3))
        end)
    end)

    describe("Soldier spatial scan parity and hot-path safety", function()
        local savedState
        local savedArrow
        local savedRecruit

        before_each(function()
            savedState = _G.state
            savedArrow = _G.ArrowController
            savedRecruit = _G.selectedRecruitLocation
            _G.selectedRecruitLocation = nil
            _G.state = State:new()
            _G.state.initialized = true
            _G.ArrowController = ArrowController
        end)

        after_each(function()
            if _G.state and _G.state ~= savedState and _G.state.destroy then
                _G.state:destroy()
            end
            _G.state = savedState
            _G.ArrowController = savedArrow
            _G.selectedRecruitLocation = savedRecruit
        end)

        it("matches brute-force nearest hostile across 200+ combatants and all stances", function()
            local hero = Swordsman:new(64, 64, Factions.PLAYER)
            -- Spread 200 distant enemies across the map
            for i = 1, 200 do
                local gx = ((i * 23) % 400) + 100
                local gy = ((i * 37) % 400) + 100
                Swordsman:new(gx, gy, Factions.ENEMY)
            end
            local farInAggressive = Swordsman:new(76, 64, Factions.ENEMY) -- dist 12
            local midEnemy = Swordsman:new(69, 64, Factions.ENEMY) -- dist 5
            local closeEnemy = Swordsman:new(65, 64, Factions.ENEMY) -- dist 1

            hero:setStance("stand_ground")
            assert.are.equal(closeEnemy, hero:findNearestHostile())

            closeEnemy:finishDeath()
            assert.is_false(_G.state.combatSpatialIndex:contains(closeEnemy))

            hero:setStance("defensive")
            assert.are.equal(midEnemy, hero:findNearestHostile())

            midEnemy:finishDeath()
            hero:setStance("defensive")
            assert.is_nil(hero:findNearestHostile())

            hero:setStance("aggressive")
            assert.are.equal(farInAggressive, hero:findNearestHostile())
        end)

        it("updates spatial bucket when a soldier crosses cell boundaries via updatePosition()", function()
            local hero = Swordsman:new(10, 10, Factions.PLAYER)
            local mover = Swordsman:new(50, 50, Factions.ENEMY)
            assert.is_nil(hero:findNearestHostile(10))

            -- Move mover across cells using fx/fy + updatePosition
            mover.fx = 14000
            mover.fy = 10000
            mover:updatePosition()
            assert.are.equal(mover, hero:findNearestHostile(10))
        end)

        it("auto-rebuilds spatial index when combatants are manually inserted into _G.state.combatants", function()
            local hero = Swordsman:new(20, 20, Factions.PLAYER)
            local manualEnemy = {
                gx = 23,
                gy = 20,
                faction = Factions.ENEMY,
                health = 50,
                isDead = false,
                toBeDeleted = false,
            }
            table.insert(_G.state.combatants, manualEnemy)
            assert.are.equal(manualEnemy, hero:findNearestHostile(10))
        end)

        it("caches directional animation keys and handles ranged hits with hoisted SiegeEngine lookup", function()
            local archer = Archer:new(20, 20, Factions.PLAYER)
            local enemy = Swordsman:new(26, 20, Factions.ENEMY)

            local fakeAnims = {
                walk_w = { 1, 2 },
                walk_ne = { 1, 2 },
            }
            local anim1 = archer:getDirectionalAnimation(fakeAnims, "walk", 0.1, nil, "none", false)
            local anim2 = archer:getDirectionalAnimation(fakeAnims, "walk", 0.1, nil, "northeast", false)
            assert.is_not_nil(anim1)
            assert.is_not_nil(anim2)
            assert.has_error(function()
                archer:getDirectionalAnimation(fakeAnims, "walk", 0.1, nil, "invalid_dir", false)
            end)

            local hpBefore = enemy.health
            assert.is_true(archer:performRangedAttack(enemy))
            local proj = _G.state.projectiles[#_G.state.projectiles]
            assert.is_not_nil(proj)
            proj:onHit(enemy.gx, enemy.gy)
            assert.is_true(enemy.health < hpBefore)
        end)
    end)
end)
