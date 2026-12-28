local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

describe("Polish Pass 3 regressions", function()
    describe("1. BoilingOilPot faction/engineer relink & PitchDitch walkability on load", function()
        local BoilingOilPot = require("objects.Structures.BoilingOilPot")
        local PitchDitch = require("objects.Structures.PitchDitch")
        local Factions = require("objects.Enums.Factions")

        local savedState, savedDefenseController, savedRegisterAnimated

        before_each(function()
            savedState = _G.state
            savedDefenseController = _G.DefenseController
            savedRegisterAnimated = _G.registerAnimatedEntity
        end)

        after_each(function()
            _G.state = savedState
            _G.DefenseController = savedDefenseController
            _G.registerAnimatedEntity = savedRegisterAnimated
        end)

        it("persists faction and relinks assignedEngineer.assignedOilPot on BoilingOilPot load", function()
            local eng = {
                id = "eng-7",
                faction = Factions.ENEMY,
                isDead = false,
                toBeDeleted = false,
                state = "Idle",
                class = { name = "Engineer" },
            }
            local registered = {}
            _G.DefenseController = {
                registerBoilingOilPot = function(_, p) registered[#registered + 1] = p end,
                unregisterBoilingOilPot = function() end,
            }
            _G.registerAnimatedEntity = function() end
            _G.state = {
                rawObjectIds = { ["eng-7"] = eng },
                serializeObject = function(_, obj) return { _ref = obj.id } end,
                dereferenceObject = function(self, ref) return self.rawObjectIds[ref._ref or ref.id] end,
                object = setmetatable({}, {
                    __index = function()
                        return setmetatable({}, {
                            __index = function()
                                return setmetatable({}, {
                                    __index = function()
                                        return setmetatable({}, { __index = function() return {} end })
                                    end,
                                })
                            end,
                        })
                    end,
                }),
                map = {
                    setWalkable = function() end,
                    getWalkingHeight = function() return 0 end,
                    heightmap = setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return {} end }) end }) end }),
                },
            }

            local pot = BoilingOilPot:allocate()
            pot.gx = 10
            pot.gy = 12
            pot.cx = 0
            pot.cy = 0
            pot.i = 10
            pot.o = 12
            pot.id = "pot-1"
            pot.type = "BoilingOilPot"
            pot.faction = Factions.ENEMY
            pot.health = 120
            pot.maxHealth = 120
            pot.oilCharges = 7
            pot.cooldown = 6.0
            pot.cooldownTimer = 1.5
            pot.damage = 55
            pot.pourRange = 3.5
            pot.aoeRadius = 2.0
            pot.unlimitedOil = false
            pot.pouring = false
            assert.is_true(pot:assignEngineer(eng))
            assert.are.equal(pot, eng.assignedOilPot)

            local data = pot:serialize()
            assert.are.equal(Factions.ENEMY, data.faction)
            assert.are.same({ _ref = "eng-7" }, data.assignedEngineer)

            -- Simulate fresh load where engineer has lost its assignedOilPot back-reference
            eng.assignedOilPot = nil
            local restored = BoilingOilPot:allocate()
            local Structure = require("objects.Structure")
            local origRender = Structure.render
            local origLoad = Structure.load
            Structure.render = function() end
            Structure.load = function(self, d)
                self.health = d.health or 120
                self.faction = d.faction
            end
            local ok, err = pcall(function()
                restored:load(data)
            end)
            Structure.render = origRender
            Structure.load = origLoad
            assert.is_true(ok, tostring(err))

            assert.are.equal(Factions.ENEMY, restored.faction)
            assert.are.equal(eng, restored.assignedEngineer)
            assert.are.equal(restored, eng.assignedOilPot)

            -- Pruning a dead engineer clears the back-reference
            eng.isDead = true
            restored:pruneEngineer()
            assert.is_nil(restored.assignedEngineer)
            assert.is_nil(eng.assignedOilPot)
        end)

        it("rejects hostile or dead engineers during BoilingOilPot:load", function()
            local hostileEng = {
                id = "eng-hostile",
                faction = Factions.ENEMY,
                isDead = false,
                toBeDeleted = false,
                state = "Idle",
                class = { name = "Engineer" },
            }
            _G.DefenseController = { registerBoilingOilPot = function() end }
            _G.registerAnimatedEntity = function() end
            _G.state = {
                rawObjectIds = { ["eng-hostile"] = hostileEng },
                dereferenceObject = function(self, ref) return self.rawObjectIds[ref._ref or ref.id] end,
            }

            local Structure = require("objects.Structure")
            local origRender = Structure.render
            local origLoad = Structure.load
            Structure.render = function() end
            Structure.load = function() end

            local restored = BoilingOilPot:allocate()
            local ok, err = pcall(function()
                restored:load({
                    gx = 5,
                    gy = 6,
                    cx = 0,
                    cy = 0,
                    i = 5,
                    o = 6,
                    id = "pot-2",
                    faction = Factions.PLAYER,
                    assignedEngineer = { _ref = "eng-hostile" },
                })
            end)
            Structure.render = origRender
            Structure.load = origLoad
            assert.is_true(ok, tostring(err))

            assert.is_nil(restored.assignedEngineer)
            assert.is_nil(hostileEng.assignedOilPot)
        end)

        it("restores walkability and ignitedBy on PitchDitch:load", function()
            local walkableCalls = {}
            local attacker = { id = "archer-9", faction = Factions.PLAYER }
            _G.DefenseController = { registerPitchDitch = function() end }
            _G.state = {
                rawObjectIds = { ["archer-9"] = attacker },
                serializeObject = function(_, obj) return { _ref = obj.id } end,
                dereferenceObject = function(self, ref) return self.rawObjectIds[ref._ref or ref.id] end,
                map = {
                    setWalkable = function(_, gx, gy, val)
                        walkableCalls[#walkableCalls + 1] = { gx = gx, gy = gy, val = val }
                    end,
                },
            }

            local ditch = PitchDitch:allocate()
            ditch.gx = 20
            ditch.gy = 25
            ditch.cx = 0
            ditch.cy = 0
            ditch.i = 20
            ditch.o = 25
            ditch.id = "ditch-1"
            ditch.type = "PitchDitch"
            ditch.ignited = false
            ditch.spent = false
            ditch.burnDuration = 12
            ditch.dps = 24
            assert.is_true(ditch:ignite(10, attacker))

            local data = ditch:serialize()
            assert.is_true(data.ignited)
            assert.are.same({ _ref = "archer-9" }, data.ignitedBy)

            local Structure = require("objects.Structure")
            local origRender = Structure.render
            local origLoad = Structure.load
            Structure.render = function() end
            Structure.load = function() end

            local restored = PitchDitch:allocate()
            local ok, err = pcall(function()
                restored:load(data)
            end)
            Structure.render = origRender
            Structure.load = origLoad
            assert.is_true(ok, tostring(err))

            assert.are.equal(attacker, restored.ignitedBy)
            assert.are.equal(1, #walkableCalls)
            assert.are.same({ gx = 20, gy = 25, val = 0 }, walkableCalls[1])

            restored:extinguish(true)
            assert.is_nil(restored.ignitedBy)
            assert.is_true(restored.spent)
        end)
    end)

    describe("2. MissionController save/load gaps & starting weapons retry", function()
        local MissionController = require("objects.Controllers.MissionController")
        local TimeController = require("objects.Controllers.TimeController")
        local Events = require("objects.Enums.Events")

        local savedState, savedWeaponpile

        before_each(function()
            savedState = _G.state
            savedWeaponpile = _G.weaponpile
            _G.state = {
                gold = 500,
                popularity = 50,
                resources = { wood = 0 },
                food = {},
                weapons = {},
            }
            TimeController:setCurrentDate(1, 1005)
        end)

        after_each(function()
            _G.state = savedState
            _G.weaponpile = savedWeaponpile
        end)

        it("round-trips missionName, missionNumber, timeLimit, NoTimeLimit, goals, saved, and pending weapons", function()
            local mc = MissionController.class:new()
            mc.name = "Timber Quota"
            mc.missionName = "mission2"
            mc.missionNumber = 2
            mc.startDate = 1000
            mc.timeLimit = 1020
            mc.NoTimeLimit = false
            mc.goals = {
                woodGoal = {
                    resourceType = "resources",
                    taskResource = "wood",
                    taskValue = 50,
                    taskText = "Wood: ",
                    taskDone = false,
                },
            }
            mc.saved = true
            mc.youWin = true
            mc.startWeapon = { bow = 4, spear = 2 }
            mc._pendingStartWeapons = { bow = 2, spear = 0 }
            mc._startWeaponsApplied = false

            local data = mc:serialize()
            assert.are.equal("mission2", data.missionName)
            assert.are.equal(2, data.missionNumber)
            assert.are.equal(1020, data.timeLimit)
            assert.is_false(data.NoTimeLimit)
            assert.is_true(data.saved)
            assert.are.equal(50, data.goals.woodGoal.taskValue)

            local restored = MissionController.class:new()
            restored:deserialize(data)
            assert.are.equal("mission2", restored.missionName)
            assert.are.equal(2, restored.missionNumber)
            assert.are.equal(1020, restored.timeLimit)
            assert.is_false(restored.NoTimeLimit)
            assert.is_true(restored.saved)
            assert.are.equal(50, restored.goals.woodGoal.taskValue)
            assert.are.equal(2, restored._pendingStartWeapons.bow)
            assert.is_false(restored._startWeaponsApplied)

            -- Loading an already-won saved mission must not re-emit OnMissionCompleted
            local completedCount = 0
            local onComplete = function()
                completedCount = completedCount + 1
            end
            _G.bus.on(Events.OnMissionCompleted, onComplete)
            restored:Display()
            if _G.bus.off then
                _G.bus.off(Events.OnMissionCompleted, onComplete)
            end
            assert.are.equal(0, completedCount)
            assert.is_false(restored.youLose)
        end)

        it("retries pending starting weapons automatically when an armoury appears and handles partial capacity", function()
            local mc = MissionController.class:new()
            mc.missionName = "mission_weapons_test"
            mc.NoTimeLimit = true
            mc.startWeapon = { bow = 3, spear = 2 }
            mc._pendingStartWeapons = nil
            mc._startWeaponsApplied = false

            -- No armoury yet
            local stored = {}
            local capacity = 0
            _G.weaponpile = {
                list = {},
                store = function(_, w)
                    if #stored >= capacity then
                        return false
                    end
                    stored[#stored + 1] = w
                    return true
                end,
            }

            assert.is_false(mc:setWeapons())
            assert.is_false(mc._startWeaponsApplied)
            assert.are.equal(0, #stored)

            -- First armoury has room for only 2 weapons
            _G.weaponpile.list = { { id = "arm-1" } }
            capacity = 2
            mc:Display()
            assert.are.equal(2, #stored)
            assert.is_false(mc._startWeaponsApplied)

            -- Second armoury expands capacity; Display() retries only the remaining 3 weapons
            capacity = 10
            mc:Display()
            assert.are.equal(5, #stored)
            assert.is_true(mc._startWeaponsApplied)

            -- Subsequent calls are idempotent no-ops
            assert.is_false(mc:setWeapons())
            mc:Display()
            assert.are.equal(5, #stored)
        end)
    end)

    describe("3. State:destroy resets ArrowController, WallController, and HighlightView", function()
        local ArrowController = require("objects.Controllers.ArrowController")
        local WallController = require("objects.Controllers.WallController")
        local HighlightView = require("objects.Controllers.HighlightView")

        it("clears hooks, landingEffects, wall drag state, and hovered structure via clear()", function()
            ArrowController:clear()
            ArrowController:registerFireImpactHook(function() end)
            ArrowController:registerPoisonImpactHook(function() end)
            ArrowController:spawnLandingEffect("cow_landing", 1, 2)
            assert.are.equal(1, #ArrowController.fireImpactHooks)
            assert.are.equal(1, #ArrowController.poisonImpactHooks)
            assert.are.equal(1, #ArrowController.landingEffects)

            ArrowController:clear()
            assert.are.equal(0, #ArrowController.fireImpactHooks)
            assert.are.equal(0, #ArrowController.poisonImpactHooks)
            assert.are.equal(0, #ArrowController.landingEffects)

            WallController.clicked = true
            WallController.initialGX = 10
            WallController.initialGY = 11
            WallController.lastFinalGX = 15
            WallController.lastFinalGY = 16
            WallController.buildingCount = 6
            WallController:setWallType("StoneWall")
            WallController:clear()
            assert.is_false(WallController.clicked)
            assert.is_nil(WallController.initialGX)
            assert.is_nil(WallController.initialGY)
            assert.is_nil(WallController.lastFinalGX)
            assert.is_nil(WallController.lastFinalGY)
            assert.are.equal(0, WallController.buildingCount)
            assert.are.equal("WoodenWall", WallController.wallType)

            local exitHoverCalled = false
            HighlightView.lastStructure = {
                hover = true,
                exitHover = function() exitHoverCalled = true end,
            }
            HighlightView.lastScale = 2
            HighlightView.leftCornerX = 99
            HighlightView.points = { 1, 2, 3, 4 }
            HighlightView:clear()
            assert.is_true(exitHoverCalled)
            assert.is_nil(HighlightView.lastStructure)
            assert.is_nil(HighlightView.lastScale)
            assert.is_nil(HighlightView.leftCornerX)
            assert.are.same({}, HighlightView.points)
        end)

        it("wires ArrowController, WallController, and HighlightView clear calls into State:destroy via GameContext", function()
            local GameContext = require("objects.GameContext")
            local manifestByKey = {}
            for _, entry in ipairs(GameContext.CONTROLLER_MANIFEST) do
                manifestByKey[entry.key] = entry
            end
            assert.is_not_nil(manifestByKey.ArrowController)
            assert.is_function(manifestByKey.ArrowController.reset)
            assert.is_not_nil(manifestByKey.WallController)
            assert.is_function(manifestByKey.WallController.reset)
            assert.is_not_nil(manifestByKey.HighlightView)
            assert.is_function(manifestByKey.HighlightView.reset)

            local fh = io.open("objects/State.lua", "r")
            assert.is_not_nil(fh)
            local src = fh:read("*a")
            fh:close()

            local destroyStart = src:find("function State:destroy%(%)")
            assert.is_not_nil(destroyStart)
            local destroyEnd = src:find("function State:allocateMeshes", destroyStart)
            assert.is_not_nil(destroyEnd)
            local body = src:sub(destroyStart, destroyEnd)

            assert.is_not_nil(body:find("resetSession"))
        end)
    end)

    describe("4. UI/widget leaks & settings glitches", function()
        it("guards ActionBar debug population listener against leaks and handles negative gold", function()
            local ActionBar = require("states.ui.ActionBar")
            local Events = require("objects.Enums.Events")
            local savedDebug = _G.debugMode
            local savedState = _G.state
            local savedBusOn = _G.bus.on

            local onCalls = 0
            _G.bus.on = function(ev, fn)
                if ev == Events.OnPopulationChange then
                    onCalls = onCalls + 1
                end
                return savedBusOn(ev, fn)
            end
            _G.debugMode = true
            _G.state = { gold = -42, population = 5, maxPopulation = 10 }

            local lastGoldText = nil
            local lastPopText = nil
            local mockBar = {
                goldText = {
                    SetFont = function() end,
                    SetText = function(_, txt) lastGoldText = txt end,
                },
                populationText = {
                    SetFont = function() end,
                    SetText = function(_, txt) lastPopText = txt end,
                },
            }

            ActionBar.updateGoldCount(mockBar)
            assert.are.equal("-42", lastGoldText)

            ActionBar.updatePopulationCount(mockBar)
            ActionBar.updatePopulationCount(mockBar)
            ActionBar.updatePopulationCount(mockBar)
            assert.are.equal(1, onCalls)
            assert.are.equal("5/10", lastPopText)

            _G.bus.on = savedBusOn
            _G.debugMode = savedDebug
            _G.state = savedState
        end)

        it("avoids orphan rowBackground in widgets.addButton and eliminates slider float noise", function()
            local loveframes = require("libraries.loveframes")
            local widgets = require("states.ui.settings.widgets")

            local createdCount = 0
            local origCreate = loveframes.Create
            loveframes.Create = function(...)
                createdCount = createdCount + 1
                return origCreate(...)
            end

            local elements = {}
            local row = widgets.addRow(elements, 1, false)
            createdCount = 0
            widgets.addButton(elements, row, "Test", widgets.alignment.RIGHT, function() end)
            -- Exactly 2 loveframes objects: button.back (image) + button.label (text); no orphan rowBackground
            assert.are.equal(2, createdCount)
            assert.are.equal(2, #elements)
            loveframes.Create = origCreate

            -- Slider formatting produces clean integer percentages without float noise (e.g. 14%, 29%)
            local sliderElements = {}
            local sRow = widgets.addRow(sliderElements, 2, false)
            local lastCbVal = nil
            local slider = widgets.addSlider(sliderElements, sRow, 50, function(v) lastCbVal = v end)
            local scaleBar = sliderElements[1]
            local scaleHand = sliderElements[2]
            assert.is_not_nil(scaleBar)
            assert.is_not_nil(scaleHand)

            -- Trigger at 14% along the slider range (where 0.14 * 100 in IEEE-754 is 14.000000000000002)
            local settingsFrames = require("states.ui.settings.settings_frames")
            local frScaleHand = settingsFrames[1]["frSettingsScaleHand_2"]
            local minX = frScaleHand.x
            local maxX = frScaleHand.x + frScaleHand.width - (scaleHand:GetImageHeight() * scaleHand:GetScaleY()) / 2
            local raw14 = minX + (maxX - minX) * 0.14
            scaleHand:Update(raw14)
            assert.are.equal(0.14, lastCbVal)
            local labelText = slider.label:GetText()
            assert.are.equal("14%", labelText)
        end)

        it("eliminates globals and missing-language crashes in window_interface.lua", function()
            local savedLang = _G.currentLang
            _G.indexOf = nil
            _G.changeCurrentTranslation = nil
            _G.xboffset = nil
            _G.currentLang = "NONEXISTENT_LANG"
            package.loaded["states.ui.settings.window_interface"] = nil

            local ok, mod = pcall(require, "states.ui.settings.window_interface")
            _G.currentLang = savedLang

            assert.is_true(ok, tostring(mod))
            assert.are.equal("table", type(mod))
            assert.is_true(#mod > 0)
            assert.is_nil(_G.indexOf)
            assert.is_nil(_G.changeCurrentTranslation)
            assert.is_nil(_G.xboffset)
        end)

        it("implements paginated hotkeys view in window_hotkeys.lua and clears placeholder warnings", function()
            local KeybindManager = require("objects.Controllers.KeybindManager")
            local EVENT = require("objects.Enums.KeyEvents")
            package.loaded["states.ui.settings.window_hotkeys"] = nil
            local elements = require("states.ui.settings.window_hotkeys")

            assert.are.equal("table", type(elements))
            assert.is_true(#elements > 10)
            for _, el in ipairs(elements) do
                assert.are.equal("table", type(el))
            end

            -- Modify a keybind, click Reset button, and verify KeybindManager resets to defaults
            KeybindManager:mapKey("z", EVENT.CamUp)
            assert.is_true(KeybindManager:isKeyAssignedToEvent("z", EVENT.CamUp))

            -- Find the Reset button (last image widget created before its text label)
            local resetBtn = elements[#elements - 1]
            assert.is_not_nil(resetBtn.OnClick)
            resetBtn:OnClick()
            assert.is_false(KeybindManager:isKeyAssignedToEvent("z", EVENT.CamUp))

            -- SettingsWindow no longer displays "Not yet implemented" for hotkeys or interface
            local fh = io.open("states/ui/settings/SettingsWindow.lua", "r")
            assert.is_not_nil(fh)
            local swSrc = fh:read("*a")
            fh:close()
            assert.is_nil(swSrc:find("Not yet implemented", 1, true))
        end)
    end)
end)
