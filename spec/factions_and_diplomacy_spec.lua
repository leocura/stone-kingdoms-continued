local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local Factions = require("objects.Enums.Factions")
local Events = require("objects.Enums.Events")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local BannerController = require("objects.Controllers.BannerController")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local WaveController = require("objects.Controllers.WaveController")

local Knight = require("objects.Units.Knight")
local Ballista = require("objects.Units.Ballista")
local Digger = require("objects.Units.Digger")
local Lord = require("objects.Units.Lord")
local Archer = require("objects.Units.Archer")
local Barracks = require("objects.Structures.Barracks")
local DefenseTower = require("objects.Structures.DefenseTower")
local Keep = require("objects.Structures.Keep")
local WoodenTower = require("objects.Structures.WoodenTower")
local StoneWall = require("objects.Structures.StoneWall")

describe("Factions, Palettes, Banners & AI Lords (Phase 5)", function()
    before_each(function()
        _G.state = State:new()
        _G.state.gameTime = 100
        _G.BannerController = BannerController
        _G.DiplomacyController = DiplomacyController
        _G.WaveController = WaveController
        _G.BannerController:clear()
        _G.DiplomacyController:clear()
        _G.DiplomacyController:initialize()
        _G.WaveController:initialize()
    end)

    after_each(function()
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("safe palette fallback & class mappings", function()
        it("never crashes when usePallete receives a missing class or palette number", function()
            local dummy = Object:new(10, 10, "Dummy")
            assert.is_false(dummy:usePallete(999, "NonExistentClass"))
            assert.are.equal(0, dummy.pallete)
            assert.is_nil(dummy.palleteNumber)
            assert.is_false(dummy:usePallete(nil))
        end)

        it("maps Digger to Tunnelor colortable and Ballista to Catapult colortable", function()
            assert.are.equal("Tunnelor", Digger.static.PALETTE_CLASS)
            assert.are.equal("Catapult", Ballista.static.PALETTE_CLASS)

            local digger = Digger:new(12, 12, Factions.ENEMY)
            assert.are.equal("Tunnelor", digger.palleteOverride)
            assert.is_true((digger.pallete or 0) > 0)

            local ballista = Ballista:new(14, 14, Factions.ENEMY, { preCrewed = true })
            assert.are.equal("Catapult", ballista.palleteOverride)
            assert.is_true((ballista.pallete or 0) > 0)
        end)

        it("keeps Knight valid with safe fallback palette (no crash, pallete = 0)", function()
            local knight = Knight:new(15, 15, Factions.ENEMY)
            assert.are.equal(Factions.ENEMY, knight.faction)
            assert.are.equal(0, knight.pallete)
        end)

        it("provides faction colors and names for neutral, player, and enemy", function()
            local pColor = Factions.getColor(Factions.PLAYER)
            local eColor = Factions.getColor(Factions.ENEMY)
            local nColor = Factions.getColor(Factions.NEUTRAL)
            assert.are.equal(4, #pColor)
            assert.is_true(pColor[3] > pColor[1]) -- Player blue
            assert.is_true(eColor[1] > eColor[3]) -- Enemy crimson
            assert.are.equal(4, #nColor)
            assert.are.equal("Player", Factions.getName(Factions.PLAYER))
            assert.are.equal("Enemy", Factions.getName(Factions.ENEMY))
        end)
    end)

    describe("faction & palette persistence across serialize/load", function()
        it("persists faction, palleteNumber, and palleteOverride on Archer, Ballista, Knight, and Lord", function()
            local archer = Archer:new(20, 20, Factions.ENEMY)
            local aData = archer:serialize()
            assert.are.equal(Factions.ENEMY, aData.faction)
            assert.are.equal("3", tostring(aData.palleteNumber))
            local aLoaded = Archer:deserialize(aData)
            assert.are.equal(Factions.ENEMY, aLoaded.faction)
            assert.are.equal("3", tostring(aLoaded.palleteNumber))
            assert.is_true((aLoaded.pallete or 0) > 0)

            local ballista = Ballista:new(22, 22, Factions.ENEMY, { preCrewed = true })
            local bData = ballista:serialize()
            assert.are.equal("Catapult", bData.palleteOverride)
            local bLoaded = Ballista:deserialize(bData)
            assert.are.equal(Factions.ENEMY, bLoaded.faction)
            assert.are.equal("Catapult", bLoaded.palleteOverride)
            assert.is_true((bLoaded.pallete or 0) > 0)

            local knight = Knight:new(24, 24, Factions.ENEMY)
            local kData = knight:serialize()
            assert.are.equal(Factions.ENEMY, kData.faction)
            local kLoaded = Knight:deserialize(kData)
            assert.are.equal(Factions.ENEMY, kLoaded.faction)
            assert.are.equal(0, kLoaded.pallete)

            local lord = Lord:new(26, 26, Factions.ENEMY, { lordProfileId = "lord_malcor", palette = 7 })
            local lData = lord:serialize()
            assert.are.equal("lord_malcor", lData.lordProfileId)
            assert.are.equal(7, lData.lordPalette)
            assert.are.equal("7", tostring(lData.palleteNumber))
            local lLoaded = Lord:deserialize(lData)
            assert.are.equal(Factions.ENEMY, lLoaded.faction)
            assert.are.equal("lord_malcor", lLoaded.lordProfileId)
            assert.are.equal("7", tostring(lLoaded.palleteNumber))
            assert.is_true((lLoaded.pallete or 0) > 0)
        end)

        it("defaults DiplomacyController cleanly when deserializing legacy saves", function()
            _G.DiplomacyController:setActiveLord("lady_seraphina")
            _G.DiplomacyController:deserialize(nil)
            assert.are.equal("baron_rickard", _G.DiplomacyController:getActiveLord().id)

            _G.DiplomacyController:setActiveLord("duke_aldric")
            local saved = _G.DiplomacyController:serialize()
            _G.DiplomacyController:setActiveLord("baron_rickard")
            _G.DiplomacyController:deserialize(saved)
            assert.are.equal("duke_aldric", _G.DiplomacyController:getActiveLord().id)
        end)
    end)

    describe("BannerController animated flag families & faction tinting", function()
        it("registers all 5 flag quad families for keeps, barracks, and towers", function()
            local rules = BannerController.class.static.BANNER_RULES
            local families = {}
            for _, rule in pairs(rules) do
                families[rule.flagType] = true
            end
            assert.is_true(families.flag_type_1)
            assert.is_true(families.flag_type_2)
            assert.is_true(families.flag_type_3)
            assert.is_true(families.flag_type_4)
            assert.is_true(families.anim_flag_small)
        end)

        it("tracks active banners, advances animation frames, and tints by faction/AI Lord", function()
            local keep = Keep:new(30, 30)
            local barracks = Barracks:new(42, 30)
            local dTower = DefenseTower:new(50, 30)
            local wTower = WoodenTower:new(58, 30)
            wTower.faction = Factions.ENEMY
            wTower.lordProfileId = "lady_seraphina"

            assert.is_true(_G.BannerController:registerStructure(keep))
            assert.is_true(_G.BannerController:registerStructure(barracks))
            assert.is_true(_G.BannerController:registerStructure(dTower))
            assert.is_true(_G.BannerController:registerStructure(wTower))

            local banners = _G.BannerController:getActiveBanners()
            assert.are.equal(4, #banners)

            local byClass = {}
            for _, banner in ipairs(banners) do
                byClass[banner.className] = banner
                assert.is_not_nil(banner.quad)
            end
            assert.are.equal("flag_type_1", byClass.Keep.flagType)
            assert.are.equal("flag_type_3", byClass.Barracks.flagType)
            assert.are.equal("flag_type_4", byClass.DefenseTower.flagType)
            assert.are.equal("anim_flag_small", byClass.WoodenTower.flagType)

            local serp = AILordProfiles.getProfile("lady_seraphina")
            assert.are.near(serp.color[1], byClass.WoodenTower.tintColor[1], 0.01)
            assert.is_true(byClass.Keep.tintColor[3] > byClass.Keep.tintColor[1])

            local initialFrame = byClass.Keep.frameIndex
            _G.BannerController:update(0.25)
            local nextBanners = _G.BannerController:getActiveBanners()
            local nextKeep
            for _, bEntry in ipairs(nextBanners) do
                if bEntry.className == "Keep" then
                    nextKeep = bEntry
                end
            end
            assert.is_not_equal(initialFrame, nextKeep.frameIndex)
        end)
    end)

    describe("AI Lord profiles & DiplomacyController event hooks", function()
        it("defines 4 distinct AI Lord profiles with portrait files and dialogue lines", function()
            local profiles = AILordProfiles.getAllProfiles()
            assert.are.equal(4, #profiles)
            for _, p in ipairs(profiles) do
                assert.is_string(p.id)
                assert.is_string(p.name)
                assert.is_string(p.title)
                assert.is_number(p.palette)
                assert.is_not_nil(p.lines.raid)
                assert.is_not_nil(p.lines.breach)
                assert.is_not_nil(p.lines.victory)
                assert.is_not_nil(p.lines.defeat)
                local info = love.filesystem.getInfo(p.portrait)
                assert.is_not_nil(info, "Missing portrait: " .. tostring(p.portrait))
            end
        end)

        it("switches active AI Lord and displays taunt notifications on raid wave spawn", function()
            local seenMessage = nil
            local h = _G.bus.on(Events.OnDiplomacyMessage, function(note)
                seenMessage = note
            end)

            local spawned = _G.WaveController:spawnWave({
                lordId = "duke_aldric",
                spawnEdge = { gx = 20, gy = 20 },
                units = {
                    { type = "Spearman", count = 2 },
                },
                message = "The Boar arrives!",
            })
            assert.are.equal(2, #spawned)
            assert.are.equal("duke_aldric", spawned[1].lordProfileId)
            assert.are.equal("5", tostring(spawned[1].palleteNumber))
            assert.are.equal("duke_aldric", _G.DiplomacyController:getActiveLord().id)
            assert.is_not_nil(seenMessage)
            assert.are.equal("raid", seenMessage.eventKind)
            assert.are.equal("Duke Aldric", seenMessage.name)

            _G.DiplomacyController:update(DiplomacyController.class.static.DEFAULT_DISPLAY_DURATION + 1)
            assert.is_nil(_G.DiplomacyController:getCurrentNotification())

            _G.bus.off(Events.OnDiplomacyMessage, h)
        end)

        it("triggers breach diplomacy notification when walls are destroyed with noRefund", function()
            local wall = StoneWall:new(40, 40)
            _G.DestructionController:destroyAtLocation(wall.gx, wall.gy, true, false, true)
            local note = _G.DiplomacyController:getCurrentNotification()
            assert.is_not_nil(note)
            assert.are.equal("breach", note.eventKind)
        end)

        it("triggers defeat/victory lines on mission completion and failure events", function()
            _G.DiplomacyController:setActiveLord("lord_malcor")
            _G.bus.emit(Events.OnMissionCompleted)
            local winNote = _G.DiplomacyController:getCurrentNotification()
            assert.is_not_nil(winNote)
            assert.are.equal("defeat", winNote.eventKind)
            assert.are.equal("Lord Malcor", winNote.name)

            _G.bus.emit(Events.OnMissionFailed, "lord_died")
            local loseNote = _G.DiplomacyController:getCurrentNotification()
            assert.is_not_nil(loseNote)
            assert.are.equal("victory", loseNote.eventKind)
            assert.are.equal("Lord Malcor", loseNote.name)
        end)
    end)
end)
