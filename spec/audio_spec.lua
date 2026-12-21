local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local ScribeController = require("objects.Controllers.ScribeController")
local Knight = require("objects.Units.Knight")
local Engineer = require("objects.Units.Engineer")
local Ladderman = require("objects.Units.Ladderman")
local Digger = require("objects.Units.Digger")
local Monk = require("objects.Units.Monk")
local Lord = require("objects.Units.Lord")
local Catapult = require("objects.Units.Catapult")
local Trebuchet = require("objects.Units.Trebuchet")
local Mangonel = require("objects.Units.Mangonel")
local Ballista = require("objects.Units.Ballista")

describe("Phase 6: Audio wiring & unit voice sets", function()
    describe("unit voice sets", function()
        local voiceUnits = {
            { name = "Knight", cls = Knight },
            { name = "Engineer", cls = Engineer },
            { name = "Ladderman", cls = Ladderman },
            { name = "Digger", cls = Digger },
            { name = "Monk", cls = Monk },
            { name = "Lord", cls = Lord },
        }

        for _, entry in ipairs(voiceUnits) do
            it("configures Move, Selected, and Inaccessible sounds for " .. entry.name, function()
                local cls = entry.cls
                assert.is_table(cls.static.SELECTED_SOUNDS)
                assert.is_true(#cls.static.SELECTED_SOUNDS >= 3)
                assert.is_table(cls.static.MOVE_SOUNDS)
                assert.is_true(#cls.static.MOVE_SOUNDS >= 3)
                assert.is_not_nil(cls.static.MOVE_INACCESSIBLE_SOUND)
                for _, s in ipairs(cls.static.SELECTED_SOUNDS) do
                    assert.is_not_nil(s)
                end
                for _, s in ipairs(cls.static.MOVE_SOUNDS) do
                    assert.is_not_nil(s)
                end
            end)
        end

        it("configures mounted SFX on Knight and siege fire/load SFX on engines", function()
            assert.is_true(#Knight.static.CHARGE_SOUNDS >= 4)
            assert.is_true(#Knight.static.MOUNT_MOVE_SFX >= 3)
            assert.is_true(#Catapult.static.ATTACK_SOUNDS >= 3)
            assert.is_true(#Catapult.static.LOAD_SOUNDS >= 3)
            assert.is_true(#Trebuchet.static.ATTACK_SOUNDS >= 3)
            assert.is_true(#Trebuchet.static.LOAD_SOUNDS >= 2)
            assert.is_true(#Mangonel.static.ATTACK_SOUNDS >= 3)
            assert.is_true(#Mangonel.static.LOAD_SOUNDS >= 3)
            assert.is_true(#Ballista.static.LOAD_SOUNDS >= 3)
        end)

        it("plays Lord selected voice sound when clicking a player Lord", function()
            local origPlaySfx = _G.playSfx
            local origSelected = _G.selectedUnit
            local played = {}
            _G.playSfx = function(obj, sfx)
                played[#played + 1] = { obj = obj, sfx = sfx }
            end
            local lord = setmetatable({ faction = Factions.PLAYER, class = Lord }, { __index = Lord })
            lord:onClick()
            assert.are.equal(lord, _G.selectedUnit)
            assert.are.equal(1, #played)
            assert.is_not_nil(played[1].sfx)
            _G.playSfx = origPlaySfx
            _G.selectedUnit = origSelected
        end)
    end)

    describe("ScribeController advisor speech and event wiring", function()
        local origPlaySpeech
        local origPlayInterfaceSfx
        local spoken
        local playedSfx

        before_each(function()
            spoken = {}
            playedSfx = {}
            origPlaySpeech = _G.playSpeech
            origPlayInterfaceSfx = _G.playInterfaceSfx
            _G.playSpeech = function(key)
                spoken[#spoken + 1] = key
                return true
            end
            _G.playInterfaceSfx = function(sfx)
                playedSfx[#playedSfx + 1] = sfx
            end
            ScribeController:clear()
            ScribeController:initialize()
        end)

        after_each(function()
            ScribeController:clear()
            _G.playSpeech = origPlaySpeech
            _G.playInterfaceSfx = origPlayInterfaceSfx
        end)

        it("throttles resource warning speech via cooldown", function()
            assert.is_true(ScribeController:onResourceNeeded("wood"))
            assert.is_false(ScribeController:onResourceNeeded("wood"))
            assert.are.equal(1, #spoken)
            assert.is_truthy(spoken[1]:match("^Resource_Need_Wood_[1-5]$"))

            ScribeController:update(15)
            assert.is_true(ScribeController:onResourceNeeded("wood"))
            assert.are.equal(2, #spoken)
        end)

        it("plays Pop_Emigrate and Pop_Immigrate on popularity threshold crossings", function()
            _G.bus.emit(Events.OnPopulationChange, 55, 45)
            assert.are.equal("Pop_Emigrate", spoken[#spoken])

            _G.bus.emit(Events.OnPopulationChange, 52, 65)
            assert.are.equal("Pop_Immigrate", spoken[#spoken])
        end)

        it("plays not_enough_workers on unreachable storage and drumhorn/cheer2 on wave/victory", function()
            _G.bus.emit(Events.OnStorageUnreachable)
            assert.are.equal("not_enough_workers", spoken[#spoken])

            _G.bus.emit(Events.OnWaveSpawned, {}, {}, "Raid!")
            assert.are.equal(1, #playedSfx)

            _G.bus.emit(Events.OnMissionCompleted)
            assert.are.equal(2, #playedSfx)
        end)

        it("handles storage full advisor calls and low-food warning throttling", function()
            assert.is_true(ScribeController:onStorageFull("granary"))
            assert.are.equal("granary_full", spoken[#spoken])
            assert.is_true(ScribeController:onStorageFull("stockpile"))
            assert.are.equal("stockpile_full", spoken[#spoken])
            assert.is_true(ScribeController:onStorageFull("armory"))
            assert.are.equal("armory_full", spoken[#spoken])

            assert.is_true(ScribeController:onFoodLow())
            assert.is_truthy(spoken[#spoken]:match("^Food_Warning[1-5]$"))
            assert.is_false(ScribeController:onFoodLow())
        end)

        it("returns false cleanly when ScribeController receives no key or unknown speech", function()
            local speech = require("sounds.speech")
            assert.is_nil(speech["NonExistent_Advisor_Key_999"])
            assert.is_false(ScribeController:playAdvisorSpeech(nil))
            assert.is_false(ScribeController:onStorageFull("unknown_storage"))
            assert.is_false(ScribeController:onResourceNeeded("unknown_resource"))
        end)
    end)
end)
