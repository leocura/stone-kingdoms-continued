local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local SaveManager = require("objects.Controllers.SaveManager")
local BuildingManager = require("objects.Controllers.BuildingManager")
local AleController = require("objects.Controllers.AleController")
local JobController = require("objects.Controllers.JobController")
local FoodController = require("objects.Controllers.FoodController")
local WeaponController = require("objects.Controllers.WeaponController")
local MissionController = require("objects.Controllers.MissionController")
local Events = require("objects.Enums.Events")
local State = require("objects.State")

describe("WS-4: Unified session lifecycle, serialization fixes & atomic SaveManager", function()
    it("removes dead combatants from both combatSpatialIndex and self.combatants in State:unregisterCombatant", function()
        local removedFromIndex = nil
        local fakeState = {
            combatants = {},
            combatSpatialIndex = {
                insert = function() end,
                remove = function(_, u) removedFromIndex = u end,
            },
        }
        local u1 = { id = 1 }
        local u2 = { id = 2 }
        State.registerCombatant(fakeState, u1)
        State.registerCombatant(fakeState, u2)
        assert.are.equal(2, #fakeState.combatants)

        State.unregisterCombatant(fakeState, u1)
        assert.are.equal(u1, removedFromIndex)
        assert.are.equal(1, #fakeState.combatants)
        assert.are.equal(u2, fakeState.combatants[1])
    end)

    it("clears stale buildings at the top of BuildingManager:deserialize() and ignores nil derefs", function()
        local bm = BuildingManager.class:new()
        local staleBldg = { id = 1, class = { name = "House" }, gx = 1, gy = 1 }
        local savedBldg = { id = 2, class = { name = "Bakery" }, gx = 5, gy = 5 }
        bm:add(staleBldg)
        assert.are.equal(1, bm:count("House"))

        local prevState = _G.state
        _G.state = {
            dereferenceObject = function(_, ref)
                if ref == "saved_bakery" then return savedBldg end
                return nil
            end,
        }
        bm:deserialize({ rawlist = { "saved_bakery", "missing_ref" } })
        _G.state = prevState

        assert.are.equal(0, bm:count("House"))
        assert.are.equal(1, bm:count("Bakery"))
    end)

    it("preserves yy = 5 in Campfire:serialize() freeSpots without clobbering xx = -2..4", function()
        local Campfire = require("objects.Structures.Campfire")
        local fakeCampfire = {
            freeSpots = _G.newAutotable(2),
            animatedAlias = nil,
            peasants = 2,
            maxPeasants = 10,
            health = 100,
            offsetX = 0,
            offsetY = 0,
            animated = true,
            gx = 10,
            gy = 10,
            cx = 0,
            cy = 0,
            i = 10,
            o = 10,
            class = Campfire,
        }
        fakeCampfire.freeSpots[0][5] = true
        fakeCampfire.freeSpots[0][0] = true
        fakeCampfire.freeSpots[-2][5] = "peasant_ref"

        local prevState = _G.state
        _G.state = {
            serializeObject = function(_, obj) return { ref = obj } end,
        }
        -- Inspect serialized freeSpots logic directly via Campfire.serialize
        local Object = require("objects.Object")
        local Structure = require("objects.Structure")
        local origObjSer = Object.serialize
        local origStrSer = Structure.serialize
        Object.serialize = function() return {} end
        Structure.serialize = function() return {} end

        local data = Campfire.serialize(fakeCampfire)

        Object.serialize = origObjSer
        Structure.serialize = origStrSer
        _G.state = prevState

        assert.is_true(data.freeSpots[0][5])
        assert.is_true(data.freeSpots[0][0])
        assert.is_table(data.freeSpots[-2][5])
        assert.are.equal("peasant_ref", data.freeSpots[-2][5].ref)
    end)

    it("validates AleController, JobController, FoodController, and WeaponController via SchemaDeserialize", function()
        local ale = AleController.class:new()
        ale:deserialize({ servedAleMorale = "bad", servedAleProductivity = 0/0, injected = true })
        assert.are.equal(0, ale.servedAleMorale)
        assert.are.equal(0, ale.servedAleProductivity)
        assert.is_nil(ale.injected)

        local job = JobController.class:new()
        job:deserialize({ workers = -5, requestedWorkers = "nope", rawlist = "invalid" })
        assert.are.equal(0, job.workers)
        assert.are.equal(0, job.requestedWorkers)

        local food = FoodController.class:new()
        food:deserialize({ nodeList = "not_a_table", granaryList = "not_a_table" })
        assert.is_table(food.nodeList)
        assert.are.equal(0, #food.list)

        local weapon = WeaponController.class:new()
        weapon:deserialize({ nodeList = 42, rawWeapon = "bad", armouryList = "bad" })
        assert.is_table(weapon.nodeList)
        assert.are.equal(0, #weapon.list)
    end)

    it("guards SaveManager:initialize() against stacking duplicate autosave listeners", function()
        local sm = SaveManager.class:new()
        local origInterval = SaveManager.class.static.AUTOSAVE_INTERVAL
        SaveManager.class.static.AUTOSAVE_INTERVAL = 1
        local autosaveCalls = 0
        sm.autosave = function() autosaveCalls = autosaveCalls + 1 end

        sm:initialize()
        sm:initialize()
        sm:initialize()

        _G.bus.emit(Events.OnInGameTimeChanged)
        assert.are.equal(1, autosaveCalls)

        -- Cleanup
        SaveManager.class.static.AUTOSAVE_INTERVAL = -1
        sm:initialize()
        SaveManager.class.static.AUTOSAVE_INTERVAL = origInterval
    end)

    it("destroys existing state before loading a save from Pause Menu", function()
        local bitser = require("libraries.bitser")
        local sm = SaveManager.class:new()
        sm.fromPauseMenu = true
        sm.savefiles = { { name = "test_save", isMap = false, compressed = false } }
        local savePath = string.format("%s/test_save.bin", _G.SAVEGAME_DIR)
        love.filesystem.createDirectory(_G.SAVEGAME_DIR)
        bitser.dumpLoveFile(savePath, { savename = "test_save", gold = 100 }, true)

        local order = {}
        local prevState = _G.state
        _G.state = {
            destroy = function() order[#order + 1] = "destroy" end,
            load = function() order[#order + 1] = "load" end,
        }

        local ok = sm:load("test_save")
        _G.state = prevState
        love.filesystem.remove(savePath)

        assert.is_true(ok)
        assert.are.same({ "destroy", "load" }, order)
        assert.is_false(sm.fromPauseMenu)
    end)

    it("round-trips MissionController state cleanly across serialize/deserialize", function()
        local mc = MissionController.class:new()
        mc.name = "mission_raid_test"
        mc.goldFromTax = 120
        mc.goldFromTrade = 85
        mc.winOnAllWavesCleared = true
        mc._startWeaponsApplied = true
        local saved = mc:serialize()

        local mc2 = MissionController.class:new()
        mc2:deserialize(saved)
        assert.are.equal("mission_raid_test", mc2.name)
        assert.are.equal(120, mc2.goldFromTax)
        assert.are.equal(85, mc2.goldFromTrade)
        assert.is_true(mc2.winOnAllWavesCleared)
        assert.is_true(mc2._startWeaponsApplied)
    end)
end)
