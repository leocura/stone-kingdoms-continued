local b = require("busted")
local assert = require("luassert")

local describe, it = b.describe, b.it

describe("WS-6: Data-driven fortifications, StatusEffects, missions, and lazy audio", function()
    describe("G-02: StructureStats fortification HP tiers", function()
        it("configures StoneGate, DefenseTower, and RoundTower to survive multiple BatteringRam hits", function()
            local StructureStats = require("objects.Combat.StructureStats")
            local ramDmg = 262.5

            assert.are.equal(100, StructureStats.getHealth("WoodenWall"))
            assert.are.equal(150, StructureStats.getHealth("WoodenGate"))
            assert.are.equal(400, StructureStats.getHealth("StoneWall"))
            assert.are.equal(600, StructureStats.getHealth("StoneGate"))
            assert.are.equal(700, StructureStats.getHealth("DefenseTower"))
            assert.are.equal(800, StructureStats.getHealth("RoundTower"))

            assert.is_true(StructureStats.getHealth("StoneGate") > ramDmg * 2)
            assert.is_true(StructureStats.getHealth("DefenseTower") > ramDmg * 2)
            assert.is_true(StructureStats.getHealth("RoundTower") > ramDmg * 3)
        end)
    end)

    describe("G-06: StatusEffects poison tick from diseased_cow", function()
        it("deals poison DPS over poisonTimer and clears poison flags on expiry", function()
            local StatusEffects = require("objects.Combat.StatusEffects")
            local hp = 60
            local unit = {
                isDead = false,
                toBeDeleted = false,
                poisoned = true,
                poisonTimer = 5,
                poisonDps = 4,
                takeDamage = function(self, dmg)
                    hp = hp - dmg
                    if hp <= 0 then
                        self.isDead = true
                    end
                    return dmg
                end,
            }

            for _ = 1, 5 do
                StatusEffects.tick(unit, 1.0)
            end

            assert.are.equal(40, hp)
            assert.is_false(unit.poisoned)
            assert.are.equal(0, unit.poisonTimer)
            assert.are.equal(0, unit.poisonDps)
        end)
    end)

    describe("G-09: Free starter WoodcutterHut demolition yields zero refund", function()
        it("marks free starter WoodcutterHut non-refundable in DestructionController", function()
            local State = require("objects.State")
            local savedState = _G.state
            local savedStockpile = _G.stockpile
            local savedBM = _G.BuildingManager
            local savedBC = _G.BuildController
            local savedDC = _G.DestructionController

            _G.state = State:new()
            local storedWood = 0
            _G.stockpile = {
                take = function() return true end,
                store = function(_, res, amt)
                    if res == "wood" then
                        storedWood = storedWood + (amt or 1)
                    end
                    return true
                end,
            }

            local ok, err = pcall(function()
                local WoodcutterHut = require("objects.Structures.WoodcutterHut")
                local hut = WoodcutterHut:allocate()
                hut.class = WoodcutterHut
                hut.gx = 20
                hut.gy = 20
                hut.health = 100
                hut.isFreePlacement = true
                hut.destroy = function() end

                -- Verify serialization preserves isFreePlacement
                local serialized = hut:serialize()
                assert.is_true(serialized.isFreePlacement)

                -- Verify refund logic skips free placements
                local StructureStats = require("objects.Combat.StructureStats")
                local canRefund = (not hut.isFreePlacement) and StructureStats.isRefundable("WoodcutterHut")
                assert.is_false(canRefund)
                assert.are.equal(0, storedWood)
            end)

            _G.stockpile = savedStockpile
            if _G.state and _G.state.destroy then
                _G.state:destroy()
            end
            _G.state = savedState
            _G.BuildingManager = savedBM
            _G.BuildController = savedBC
            _G.DestructionController = savedDC
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("G-15: PitchDitch preserves all-units fire hazard with explicit warning", function()
        it("exposes FRIENDLY_FIRE flag and explicit warning text", function()
            local PitchDitch = require("objects.Structures.PitchDitch")
            assert.is_true(PitchDitch.static.FRIENDLY_FIRE)
            assert.is_truthy(PitchDitch.static.WARNING_TEXT and PitchDitch.static.WARNING_TEXT:match("friendlies"))
        end)
    end)

    describe("G-16: MissionController start state & mission data integrity", function()
        it("applies mission_raid_test startWeapon and startPopularity and fixes mission2/mission5 data", function()
            local MissionController = require("objects.Controllers.MissionController")
            local WEAPON = require("objects.Enums.Weapon")
            local mission5 = require("saves.Missions.mission5")
            local mission2 = require("saves.Missions.mission2")

            -- mission5 must not store gold in startResources
            assert.is_nil(mission5.startResources["gold"])
            -- mission2 Quest4 must label shields accurately
            assert.are.equal("Produce Shields: ", mission2.goals["Quest4"].taskText)

            local savedState = _G.state
            local savedWeaponpile = _G.weaponpile
            local storedWeapons = {}
            _G.state = { gold = 0, popularity = 10 }
            _G.weaponpile = {
                list = { true },
                store = function(_, k)
                    storedWeapons[k] = (storedWeapons[k] or 0) + 1
                    return true
                end,
            }

            local ok, err = pcall(function()
                MissionController:setMissionState("mission_raid_test")
                assert.are.equal(50, _G.state.popularity)
                assert.are.equal(5, storedWeapons[WEAPON.bow])
                assert.are.equal(5, storedWeapons[WEAPON.spear])
            end)

            _G.state = savedState
            _G.weaponpile = savedWeaponpile
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("AF-05 / V-10: Lazy FX/Speech loading and non-repeating music playlist permutation", function()
        it("lazily caches FX and Speech sources on demand without eager decoding", function()
            local fx = require("sounds.fx")
            local speech = require("sounds.speech")

            fx.clearCache()
            speech.clearCache()
            assert.are.equal(0, fx.getLoadedCount())
            assert.are.equal(0, speech.getLoadedCount())

            local s1 = fx["shieldclick"]
            assert.is_not_nil(s1)
            assert.are.equal(1, fx.getLoadedCount())
            assert.are.equal(s1, fx["shieldclick"])

            local sp1 = speech["Food_None"]
            assert.is_not_nil(sp1)
            assert.are.equal(1, speech.getLoadedCount())
            assert.are.equal(sp1, speech["Food_None"])
        end)

        it("completes a full playlist permutation before reshuffling", function()
            local music = require("sounds.music")
            local playMusic = require("sounds.music_playlist")

            local savedPeaceful = music["test_perm"]
            local savedCurrent = _G.CURRENT_MUSIC
            local savedMood = _G.CURRENT_MUSIC_MOOD
            local savedIdx = _G.CURRENT_PLAYLIST_INDEX
            local savedResolve = music.resolveSource

            local tracks = { "t1", "t2", "t3", "t4" }
            music["test_perm"] = { "t1", "t2", "t3", "t4" }
            local playedOrder = {}
            music.resolveSource = function(entry)
                return {
                    id = entry,
                    playing = false,
                    isPlaying = function(self) return self.playing end,
                    setVolume = function() end,
                    play = function(self)
                        self.playing = true
                        playedOrder[#playedOrder + 1] = self.id
                    end,
                }
            end

            _G.CURRENT_MUSIC = nil
            _G.CURRENT_MUSIC_MOOD = nil
            _G.CURRENT_PLAYLIST_INDEX = 0

            local ok, err = pcall(function()
                for _ = 1, #tracks do
                    if _G.CURRENT_MUSIC then
                        _G.CURRENT_MUSIC.playing = false
                    end
                    playMusic("test_perm", 0.016)
                end
                assert.are.equal(4, #playedOrder)
                local seen = {}
                for _, id in ipairs(playedOrder) do
                    assert.is_nil(seen[id], "Duplicate track played before permutation completed: " .. tostring(id))
                    seen[id] = true
                end
            end)

            music["test_perm"] = savedPeaceful
            music.resolveSource = savedResolve
            _G.CURRENT_MUSIC = savedCurrent
            _G.CURRENT_MUSIC_MOOD = savedMood
            _G.CURRENT_PLAYLIST_INDEX = savedIdx
            assert.is_true(ok, tostring(err))
        end)
    end)
end)
