local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

describe("Polish Pass 1: Lazy SFX, Poison Persistence, Escape Routing, StructureStats Parity", function()
    describe("Issue 1: Lazy-loaded SFX volume limits and nil guards", function()
        it("keeps sounds/fx_volume.lua declarative and loads 0 sources on require", function()
            local fx = require("sounds.fx")
            fx.clearCache()
            assert.are.equal(0, fx.getLoadedCount())

            local volumeLimits = require("sounds.fx_volume")
            assert.are.equal("table", type(volumeLimits))
            assert.are.equal(0, fx.getLoadedCount())

            local count = 0
            for _ in pairs(volumeLimits) do
                count = count + 1
            end
            assert.are.equal(754, count)
            assert.are.same({ 0, 10 / 100 }, volumeLimits["streamlp_02"])
            assert.are.same({ 0, 70 / 100 }, volumeLimits["birdsloop_01"])

            local mainSrc = assert(io.open("main.lua", "r")):read("*a")
            assert.is_nil(mainSrc:find('require%("sounds%.fx_volume"%)'))
        end)

        it("applies volume limits lazily on first source access and survives missing/failed audio", function()
            local fx = require("sounds.fx")
            fx.clearCache()

            local capturedLimits = nil
            local savedNewSourceForLimits = love.audio.newSource
            love.audio.newSource = function()
                return {
                    setVolumeLimits = function(_, lo, hi)
                        capturedLimits = { lo, hi }
                    end,
                    getVolumeLimits = function()
                        return capturedLimits[1], capturedLimits[2]
                    end,
                }
            end
            local okLoad, src = pcall(function()
                return fx["streamlp_02"]
            end)
            love.audio.newSource = savedNewSourceForLimits
            assert.is_true(okLoad)
            assert.is_not_nil(src)
            assert.are.equal(1, fx.getLoadedCount())
            assert.is_not_nil(capturedLimits)
            assert.are.near(0, capturedLimits[1], 1e-6)
            assert.are.near(0.10, capturedLimits[2], 1e-6)

            -- Simulate failed love.audio.newSource without crashing
            local savedNewSource = love.audio.newSource
            love.audio.newSource = function()
                error("simulated corrupt ogg")
            end
            local ok, res = pcall(function()
                return fx["birdsloop_01"]
            end)
            love.audio.newSource = savedNewSource
            fx.clearCache()

            assert.is_true(ok)
            assert.is_nil(res)
        end)

        it("safely no-ops playSfx and playInterfaceSfx on nil or empty SFX inputs", function()
            local dummyObj = { x = 0, y = 0, cx = 0, cy = 0 }
            assert.has_no.errors(function()
                _G.playSfx(dummyObj, nil)
                _G.playSfx(dummyObj, {})
                _G.playInterfaceSfx(nil)
                _G.playInterfaceSfx({})
            end)
        end)
    end)

    describe("Issue 2: Poison status effects persistence and Lord / SiegeEngine ticks", function()
        it("persists and restores all 5 poison fields through Soldier:serialize and Soldier:load", function()
            local Soldier = require("objects.Units.Soldier")
            local StatusEffects = require("objects.Combat.StatusEffects")

            local attacker = { id = "attacker-42", name = "CowThrower" }
            local savedState = _G.state
            _G.state = {
                serializeObject = function(_, obj)
                    return { _ref = obj.id }
                end,
                dereferenceObject = function(_, ref)
                    if ref and ref._ref == attacker.id then
                        return attacker
                    end
                    return nil
                end,
            }

            local ok, err = pcall(function()
                local s = Soldier:allocate()
                s.class = Soldier
                s.poisoned = true
                s.poisonTimer = 6.5
                s.poisonDps = 5
                s.poisonTickAccum = 0.4
                s.poisonSource = attacker

                local serialized = {}
                StatusEffects.serialize(s, serialized)
                assert.is_true(serialized.poisoned)
                assert.are.near(6.5, serialized.poisonTimer, 1e-6)
                assert.are.equal(5, serialized.poisonDps)
                assert.are.near(0.4, serialized.poisonTickAccum, 1e-6)
                assert.are.same({ _ref = "attacker-42" }, serialized.poisonSource)

                local restored = Soldier:allocate()
                restored.class = Soldier
                StatusEffects.deserialize(restored, serialized)
                assert.is_true(restored.poisoned)
                assert.are.near(6.5, restored.poisonTimer, 1e-6)
                assert.are.equal(5, restored.poisonDps)
                assert.are.near(0.4, restored.poisonTickAccum, 1e-6)
                assert.are.equal(attacker, restored.poisonSource)

                -- Clean save resets poison fields
                local clean = {}
                StatusEffects.serialize({ poisoned = false }, clean)
                StatusEffects.deserialize(restored, clean)
                assert.is_false(restored.poisoned)
                assert.are.equal(0, restored.poisonTimer)
                assert.are.equal(0, restored.poisonDps)
                assert.are.equal(0, restored.poisonTickAccum)
                assert.is_nil(restored.poisonSource)
            end)

            _G.state = savedState
            assert.is_true(ok, tostring(err))
        end)

        it("ticks poison DoT in Lord:update and kills the Lord when HP reaches 0", function()
            local Lord = require("objects.Units.Lord")
            local lord = Lord:allocate()
            lord.class = Lord
            lord.isDead = false
            lord.state = "Idle"
            lord.toBeDeleted = false
            lord.gx = 10
            lord.gy = 10
            lord.health = 10
            lord.maxHealth = 100
            lord.poisoned = true
            lord.poisonTimer = 3.0
            lord.poisonDps = 4
            lord.poisonTickAccum = 0
            lord.attackTimer = 0
            lord.findAdjacentHostile = function() return nil end
            lord.reachedWaypoint = function() return false end
            lord.takeDamage = function(self, dmg)
                self.health = self.health - dmg
                if self.health <= 0 then
                    self.isDead = true
                    self.state = "Dying"
                end
                return dmg
            end

            lord:update(1.0)
            assert.are.equal(6, lord.health)
            assert.is_false(lord.isDead)

            lord:update(2.0)
            assert.is_true(lord.health <= 0)
            assert.is_true(lord.isDead)
        end)

        it("ticks poison on uncrewed SiegeEngine without double-ticking when crewed", function()
            local SiegeEngine = require("objects.Units.SiegeEngine")

            -- Uncrewed case
            local uncrewed = SiegeEngine:allocate()
            uncrewed.class = SiegeEngine
            uncrewed.isDead = false
            uncrewed.state = "Idle"
            uncrewed.toBeDeleted = false
            uncrewed.health = 100
            uncrewed.maxHealth = 100
            uncrewed.poisoned = true
            uncrewed.poisonTimer = 5.0
            uncrewed.poisonDps = 4
            uncrewed.poisonTickAccum = 0
            uncrewed.isCrewed = function() return false end
            local uncrewedDamage = 0
            uncrewed.takeDamage = function(self, dmg)
                uncrewedDamage = uncrewedDamage + dmg
                self.health = self.health - dmg
                return dmg
            end

            uncrewed:update(1.0)
            assert.are.equal(4, uncrewedDamage)
            assert.are.near(4.0, uncrewed.poisonTimer, 1e-6)

            -- Crewed case (must tick once via Soldier.update, not twice)
            local crewed = SiegeEngine:allocate()
            crewed.class = SiegeEngine
            crewed.isDead = false
            crewed.state = "Idle"
            crewed.toBeDeleted = false
            crewed.canAttack = true
            crewed.health = 100
            crewed.maxHealth = 100
            crewed.poisoned = true
            crewed.poisonTimer = 5.0
            crewed.poisonDps = 4
            crewed.poisonTickAccum = 0
            crewed.fx = 0
            crewed.fy = 0
            crewed.waypointX = 0
            crewed.waypointY = 0
            crewed.moveDir = "none"
            crewed.isCrewed = function() return true end
            crewed.scanForTargets = function() return nil end
            crewed.reachedWaypoint = function() return false end
            local crewedDamage = 0
            crewed.takeDamage = function(self, dmg)
                crewedDamage = crewedDamage + dmg
                self.health = self.health - dmg
                return dmg
            end

            crewed:update(1.0)
            assert.are.equal(4, crewedDamage)
            assert.are.near(4.0, crewed.poisonTimer, 1e-6)
        end)
    end)

    describe("Issue 3: Escape routing and removal of frame-polling bleed", function()
        it("removes love.keyboard.isDown('escape') polling from all modal close buttons", function()
            local files = {
                "states/ui/settings/settings.lua",
                "states/ui/main_menu/load_game.lua",
                "states/ui/economic/window.lua",
                "states/ui/freebuild/window.lua",
            }
            for _, path in ipairs(files) do
                local src = assert(io.open(path, "r")):read("*a")
                assert.is_nil(src:find('isDown%("escape"%)'), "Found escape polling in " .. path)
            end
        end)

        it("routes Escape cleanly in states/game.lua for all modal and ActionBar states", function()
            local gameSrc = assert(io.open("states/game.lua", "r")):read("*a")
            assert.is_truthy(gameSrc:find("STATE_BARRACKS"))
            assert.is_truthy(gameSrc:find("STATE_GUILDS"))
            assert.is_truthy(gameSrc:find("STATE_HOUSE"))
            assert.is_truthy(gameSrc:find("STATE_SETTINGS"))
            assert.is_truthy(gameSrc:find("STATE_MAIN_MENU_LOAD_SAVE"))
            assert.is_truthy(gameSrc:find("IncreaseGameSpeed and not _G%.paused"))

            local startMenuSrc = assert(io.open("states/start_menu.lua", "r")):read("*a")
            assert.is_truthy(startMenuSrc:find("STATE_SETTINGS"))
            assert.is_truthy(startMenuSrc:find("STATE_MAIN_MENU_LOAD_SAVE"))
            assert.is_truthy(startMenuSrc:find("STATE_FREE_BUILD_WINDOW"))
            assert.is_truthy(startMenuSrc:find("STATE_ECONOMIC_MISSION_PICKER"))
        end)
    end)

    describe("Issue 4: StructureStats full coverage and zero health drift", function()
        it("defines all 16 fortification and defense structures in StructureStats", function()
            local StructureStats = require("objects.Combat.StructureStats")
            local expected = {
                WoodenWall = 100,
                WoodenGate = 150,
                WoodenGateBig = 200,
                WoodenTower = 200,
                WoodenPerimeterTower = 250,
                WoodenDefenseTower = 300,
                StoneWall = 400,
                PerimeterTower = 500,
                StoneGate = 600,
                StoneGateBig = 700,
                DefenseTower = 700,
                SquareTower = 750,
                RoundTower = 800,
                PitchDitch = 50,
                KillingPits = 50,
                BoilingOilPot = 120,
            }

            for name, hp in pairs(expected) do
                local entry = StructureStats.get(name)
                assert.is_not_nil(entry, "Missing StructureStats entry for " .. name)
                assert.are.equal(hp, StructureStats.getHealth(name), "Health mismatch for " .. name)
                assert.is_truthy(type(entry.armor) == "number", "Missing armor for " .. name)
                assert.is_truthy(type(entry.tier) == "string", "Missing tier for " .. name)
            end
        end)

        it("wires all 10 previously drifting/missing structure classes to StructureStats.getHealth", function()
            local classes = {
                "SquareTower",
                "PerimeterTower",
                "WoodenTower",
                "WoodenPerimeterTower",
                "WoodenDefenseTower",
                "StoneGateBig",
                "WoodenGateBig",
                "BoilingOilPot",
                "KillingPits",
                "PitchDitch",
            }
            for _, name in ipairs(classes) do
                local path = "objects/Structures/" .. name .. ".lua"
                local src = assert(io.open(path, "r")):read("*a")
                assert.is_truthy(
                    src:find('StructureStats%.getHealth%("' .. name .. '"'),
                    path .. " does not read health from StructureStats.getHealth"
                )
            end
        end)
    end)
end)
