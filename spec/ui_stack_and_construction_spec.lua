-- Phase 4 specs: Custom UI Toolkit, LIFO UIInputStack, Menus/Settings, KeybindManager,
-- declarative ActionBar, ConstructionSystem predicates, WallDragTool, and attachment-first demolition.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local World = require("src.ecs.world")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local Construction = require("src.sim.construction")
local Prefabs = require("src.data.prefabs")
local Config = require("src.terrain.TerrainConfig")
local KeybindManager = require("src.core.keybinds")
local Theme = require("src.ui.theme")
local Layout = require("src.ui.layout")
local Widgets = require("src.ui.widgets")
local UIInputStack = require("src.ui.input_stack")
local ActionBar = require("src.ui.action_bar")
local SettingsModal = require("src.ui.screens.settings_modal")
local BuildTool = require("src.ui.tools.build_tool")
local WallDragTool = require("src.ui.tools.wall_tool")
local DemolishTool = require("src.ui.tools.demolish_tool")
local Camera = require("src.render.camera")
local App = require("src.app")

local function makeTestWorld(chunksW, chunksH)
    local cw, ch = chunksW or 2, chunksH or 2
    local world = World.new({ chunksW = cw, chunksH = ch })
    local view = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    local nav = NavSurface.new(world, view)
    local construction = Construction.new(world, view, spatial, nav)
    spatial:rebuildAll()
    nav:rebuildAll(spatial)
    return world, view, spatial, nav, construction
end

local function spawnDeposit(world, spatial, kindSlug, gx, gy, amount)
    local eid = world:create()
    local pos = world:add("Position", eid)
    pos.gx = gx
    pos.gy = gy
    pos.fx = gx * 1024 + 512
    pos.fy = gy * 1024 + 512
    local dep = world:add("Deposit", eid)
    dep.kind = Prefabs.DEPOSIT_REGISTRY:requireId(kindSlug)
    dep.amount = amount or 1000
    dep.stage = 1
    spatial:linkEntity(eid)
    return eid
end

describe("UIInputStack & KeybindManager", function()
    it("unwinds LIFO exactly one layer per Escape press", function()
        local stack = UIInputStack.new()
        local log = {}
        stack:push({
            id = "base",
            cancelPop = false,
            onCancel = function()
                log[#log + 1] = "base_cancel"
                return false
            end,
        })
        stack:push({
            id = "tool",
            cancelPop = true,
            onPop = function() log[#log + 1] = "tool_pop" end,
        })
        stack:push({
            id = "modal",
            modal = true,
            cancelPop = true,
            onPop = function() log[#log + 1] = "modal_pop" end,
        })

        stack:keypressed("escape", "escape", false)
        assert.are.same({ "modal_pop" }, log)
        assert.is_false(stack:has("modal"))
        assert.is_true(stack:has("tool"))

        stack:keypressed("escape", "escape", false)
        assert.are.same({ "modal_pop", "tool_pop" }, log)
        assert.is_false(stack:has("tool"))
        assert.is_true(stack:has("base"))

        stack:keypressed("escape", "escape", false)
        assert.are.same({ "modal_pop", "tool_pop", "base_cancel" }, log)
        assert.is_true(stack:has("base"))
    end)

    it("blocks pointer, wheel, and key events beneath a modal", function()
        local stack = UIInputStack.new()
        local lowerHits = 0
        stack:push({
            id = "world",
            cancelPop = false,
            onMousePressed = function() lowerHits = lowerHits + 1; return true end,
            onWheelMoved = function() lowerHits = lowerHits + 1; return true end,
            onKeyPressed = function() lowerHits = lowerHits + 1; return true end,
        })
        stack:push({
            id = "settings_modal",
            modal = true,
            onMousePressed = function() return false end,
        })

        assert.is_true(stack:mousepressed(100, 100, 1))
        assert.is_true(stack:wheelmoved(0, 1))
        assert.is_true(stack:keypressed("b", "b", false))
        assert.are.equal(0, lowerHits)

        stack:pop("settings_modal")
        assert.is_true(stack:mousepressed(100, 100, 1))
        assert.are.equal(1, lowerHits)
    end)

    it("cancels hotkey capture inside SettingsModal before closing the modal", function()
        local cfg = { hotkeys = {}, video = {}, sound = {}, camera = {}, interface = {} }
        local kb = KeybindManager.new(cfg)
        local theme = Theme.new({ headless = true })
        local widgets = Widgets.new(theme, { headless = true })
        local stack = UIInputStack.new()

        local modal = SettingsModal.new({
            config = cfg,
            keybinds = kb,
            onClose = function() stack:pop("settings_modal") end,
        })
        modal.activeTab = "hotkeys"
        modal.capturingActionId = "demolish"
        stack:push(modal:toInputLayer(widgets))

        -- First Escape cancels capture only; modal stays open.
        stack:keypressed("escape", "escape", false)
        assert.is_nil(modal.capturingActionId)
        assert.is_true(stack:has("settings_modal"))

        -- Second Escape closes modal.
        stack:keypressed("escape", "escape", false)
        assert.is_false(stack:has("settings_modal"))
    end)

    it("swaps conflicting hotkeys and rejects reserved Escape", function()
        local cfg = { hotkeys = {} }
        local kb = KeybindManager.new(cfg)
        assert.are.equal("x", kb:getKey("demolish"))
        assert.are.equal("b", kb:getKey("cat_castle"))

        local okEsc = kb:rebind("demolish", "escape")
        assert.is_false(okEsc)

        local ok, swapped = kb:rebind("demolish", "b")
        assert.is_true(ok)
        assert.are.equal("cat_castle", swapped)
        assert.are.equal("b", kb:getKey("demolish"))
        assert.are.equal("x", kb:getKey("cat_castle"))

        kb:resetDefaults()
        assert.are.equal("x", kb:getKey("demolish"))
        assert.are.equal("b", kb:getKey("cat_castle"))
    end)
end)

describe("Custom UI Widgets, ActionBar & App integration", function()
    it("supports widget button hits, scroll clamping, and declarative ActionBar panel registration", function()
        local theme = Theme.new({ headless = true })
        local widgets = Widgets.new(theme, { headless = true })
        local clicked = false
        local customDrawn = false

        local bar = ActionBar.new({
            onSelectBuild = function(slug) clicked = slug end,
        })
        assert.is_true(bar:hasPanel("build"))
        bar:registerPanel("custom_economy", {
            title = "Economy",
            draw = function(_b, _w, rect)
                customDrawn = rect.w > 0
            end,
        })
        assert.is_true(bar:hasPanel("custom_economy"))

        widgets:beginFrame(100, 100)
        bar:draw(widgets, 1280, 720)
        widgets:endFrame()

        -- Click the Farms category button hitbox
        local farmHb = nil
        for i = 1, #widgets.hitboxes do
            if widgets.hitboxes[i].id == "ab:cat:farms" then
                farmHb = widgets.hitboxes[i]
                break
            end
        end
        assert.is_not_nil(farmHb)
        local cx = farmHb.rect.x + 10
        local cy = farmHb.rect.y + 10
        assert.is_true(widgets:handleMousePressed(cx, cy, 1))
        assert.is_true(widgets:handleMouseReleased(cx, cy, 1))
        assert.are.equal("farms", bar.activeGroupId)
        assert.are.equal("farm", bar.activeSubCategory)
        assert.is_true(#bar:getVisiblePrefabs() > 0)

        -- Verify registered custom panel renders cleanly
        assert.is_true(bar:setMode("custom_economy"))
        widgets:beginFrame(0, 0)
        bar:draw(widgets, 1280, 720)
        widgets:endFrame()
        assert.is_true(customDrawn)
        assert.is_false(clicked)

        -- Verify Layout clamping helper
        local clamped = Layout.clampToViewport(Layout.rect(1200, 700, 200, 120), 1280, 720, 8)
        assert.is_true(clamped.x + clamped.w <= 1272)
        assert.is_true(clamped.y + clamped.h <= 712)
    end)

    it("prioritizes active BuildTool over world_selection and ActionBar over active BuildTool", function()
        local before = {}
        for k in pairs(_G) do before[k] = true end

        local app = App.new({
            chunksW = 2, chunksH = 2, preset = "grasslands", seed = 77,
            headless = true, startInGame = false,
        })
        app:load()
        assert.is_true(app.inputStack:has("main_menu"))
        assert.is_false(app.inGame)

        -- Start freebuild cleanly into live game
        app:startFreebuild({ preset = "grasslands", seed = 77, chunks = 2, biome = "grasslands" })
        assert.is_true(app.inGame)
        assert.is_false(app.inputStack:has("main_menu"))
        assert.is_true(app.inputStack:has("action_bar"))

        -- Place a House directly at (20, 20)
        local houseEid = app.construction:place("House", 20, 20)
        assert.is_true(houseEid ~= 0)

        -- Select StoneWall -> pushes linear WallDragTool BELOW action_bar and ABOVE world_selection
        local wallTool = app:selectBuildTool("StoneWall")
        assert.is_not_nil(wallTool)
        assert.are.equal("wall_tool", wallTool.kind)
        local ids = app.inputStack:getIds()
        assert.are.same({ "camera", "world_selection", "commander_tool", "active_tool", "action_bar" }, ids)

        -- Clicking inside ActionBar consumes click via action_bar, NOT active_tool
        app.widgets:beginFrame(0, 0)
        app.actionBar:draw(app.widgets, 1280, 720)
        app.widgets:endFrame()
        local barY = app.actionBar.barRect.y + 10
        local barX = app.actionBar.barRect.x + 10
        local handled, who = app.inputStack:mousepressed(barX, barY, 1)
        assert.is_true(handled)
        assert.are.equal("action_bar", who)

        -- Clicking in world over the House hits active_tool instead of world_selection
        local wx, wy = app.camera:isoToScreen(20.5, 20.5, app.terrainView:getElevation(20, 20))
        local px, py = app.camera:worldToScreenPixel(wx, wy)
        local worldHandled, worldWho = app.inputStack:mousepressed(px, py, 1)
        assert.is_true(worldHandled)
        assert.are.equal("active_tool", worldWho)
        assert.are.equal(0, app.selectedEntity)

        -- First Escape cancels active drag; second Escape pops active_tool; third opens PauseModal
        app:keypressed("escape", "escape", false)
        assert.is_true(app.inputStack:has("active_tool"))
        app:keypressed("escape", "escape", false)
        assert.is_false(app.inputStack:has("active_tool"))
        app:keypressed("escape", "escape", false)
        assert.is_true(app.inputStack:has("pause_modal"))
        app:keypressed("escape", "escape", false)
        assert.is_false(app.inputStack:has("pause_modal"))

        app:quit()
        for k in pairs(_G) do
            assert.is_true(before[k], "App Phase 4 leaked global: " .. tostring(k))
        end
    end)
end)

describe("ConstructionSystem declarative predicates & attachment-first demolition", function()
    it("validates exact footprint deposit coverage for Quarry, Mine, and PitchRig", function()
        local world, _, spatial, _, construction = makeTestWorld(2, 2)

        -- Quarry is 6x6 = 36 tiles, requires >= 0.8 coverage (29 tiles)
        local okEmpty, reasonEmpty = construction:canPlace("Quarry", 10, 10)
        assert.is_false(okEmpty)
        assert.matches("stone", reasonEmpty)

        local count = 0
        for dy = 0, 5 do
            for dx = 0, 5 do
                if count < 28 then
                    spawnDeposit(world, spatial, "stone", 10 + dx, 10 + dy)
                    count = count + 1
                end
            end
        end
        local ok28 = construction:canPlace("Quarry", 10, 10)
        assert.is_false(ok28) -- 28/36 = 0.777 < 0.8

        spawnDeposit(world, spatial, "stone", 15, 15) -- 29/36 = 0.805 >= 0.8
        local qEid, qErr = construction:place("Quarry", 10, 10)
        assert.is_true(qEid ~= 0, tostring(qErr))

        -- OxTether requires Quarry within radius 25
        local okFar = construction:canPlace("OxTether", 50, 50)
        assert.is_false(okFar)
        local oxEid, oxErr = construction:place("OxTether", 18, 12)
        assert.is_true(oxEid ~= 0, tostring(oxErr))

        -- Mine (4x4) requires >= 1 iron tile inside exact footprint
        assert.is_false(construction:canPlace("Mine", 30, 10))
        spawnDeposit(world, spatial, "iron", 32, 12)
        local mEid = construction:place("Mine", 30, 10)
        assert.is_true(mEid ~= 0)

        -- PitchRig (4x4) requires >= 1 pitch tile inside exact footprint
        assert.is_false(construction:canPlace("PitchRig", 30, 30))
        spawnDeposit(world, spatial, "pitch", 31, 31)
        local pEid = construction:place("PitchRig", 30, 30)
        assert.is_true(pEid ~= 0)
    end)

    it("enforces Armoury prerequisite, storage adjacency, and Keep tier upgrade replacement", function()
        local world, _, _, _, construction = makeTestWorld(2, 2)
        construction.requireStarterFlow = true

        assert.are.equal("keep", construction:getStarterStage())
        assert.is_false(construction:canPlace("House", 20, 20))

        local hallEid, hallErr = construction:place("SaxonHall", 10, 10)
        assert.is_true(hallEid ~= 0, tostring(hallErr))
        assert.are.equal("stockpile", construction:getStarterStage())

        local sp1 = construction:place("Stockpile", 20, 10)
        assert.is_true(sp1 ~= 0)
        assert.are.equal("granary", construction:getStarterStage())

        local gr1 = construction:place("Granary", 20, 18)
        assert.is_true(gr1 ~= 0)
        assert.are.equal("free", construction:getStarterStage())

        -- Second Stockpile must be orthogonally adjacent to existing Stockpile at (20,10,5x5)
        assert.is_false(construction:canPlace("Stockpile", 30, 10))
        assert.is_false(construction:canPlace("Stockpile", 25, 15)) -- diagonal corner only
        local sp2, sp2Err = construction:place("Stockpile", 25, 10)
        assert.is_true(sp2 ~= 0, tostring(sp2Err))

        -- Weapon workshops require an Armoury
        assert.is_false(construction:canPlace("Fletcher", 40, 10))
        assert.is_true(construction:place("Armoury", 35, 10) ~= 0)
        assert.is_true(construction:place("Fletcher", 40, 10) ~= 0)

        -- Keep upgrade replacement: same tier rejected; higher tier replaces old Keep in-place
        assert.is_false(construction:canPlace("SaxonHall", 10, 10))
        local keepEid, keepErr = construction:place("Keep", 10, 10)
        assert.is_true(keepEid ~= 0, tostring(keepErr))
        assert.is_false(world:alive(hallEid))
        assert.is_true(world:alive(keepEid))

        -- Non-destructible Keep resists normal demolition
        local demOk = construction:demolishAt(10, 10)
        assert.is_false(demOk)
        assert.is_true(world:alive(keepEid))
    end)

    it("supports Bresenham WallDragTool lines, gate wall replacement, and attachment-first demolition", function()
        local world, view, _, nav, construction = makeTestWorld(2, 2)
        local cam = Camera.new({ worldW = world.worldW, worldH = world.worldH, screenW = 1280, screenH = 720 })

        -- Drag a 5-tile StoneWall line from (10, 10) to (14, 10)
        local wallTool = WallDragTool.new({
            construction = construction,
            camera = cam,
            terrainView = view,
            prefabSlug = "StoneWall",
        })
        wallTool:beginDrag(10, 10)
        wallTool.hoverGx = 14
        wallTool.hoverGy = 10
        wallTool:rebuildPreview()
        assert.are.equal(5, #wallTool.previewTiles)
        local lineRes = wallTool:commitDrag()
        assert.are.equal(5, lineRes.count)
        assert.are.equal(48, nav:getHeight(12, 10, 0))

        -- WoodenStairs is not in BoilingOilPot allowedObstacles
        local wsEid = construction:place("WoodenStairs", 10, 20)
        assert.is_true(wsEid ~= 0)
        local okStairs = construction:canPlace("BoilingOilPot", 10, 20)
        assert.is_false(okStairs)

        -- Allowed host (WalkableWoodenWall) with lowered walk_height (< 36) rejects BoilingOilPot on height
        local wwEid = construction:place("WalkableWoodenWall", 12, 20)
        assert.is_true(wwEid ~= 0)
        world:get("Fortification", wwEid).walk_height = 24
        local okLow, reasonLow = construction:canPlace("BoilingOilPot", 12, 20)
        assert.is_false(okLow)
        assert.matches("height", reasonLow)

        -- Stack Crenellation and BoilingOilPot on StoneWall (12, 10)
        local crenEid, crenErr = construction:place("Crenellation", 12, 10)
        assert.is_true(crenEid ~= 0, tostring(crenErr))
        local oilEid, oilErr = construction:place("BoilingOilPot", 12, 10)
        assert.is_true(oilEid ~= 0, tostring(oilErr))
        -- Duplicate BoilingOilPot on same tile rejected
        assert.is_false(construction:canPlace("BoilingOilPot", 12, 10))

        -- Attachment-first demolition via DemolishTool: OilPot -> Crenellation -> StoneWall
        local wallEid = lineRes.placed[3].eid
        local demolishTool = DemolishTool.new({
            construction = construction,
            camera = cam,
            terrainView = view,
        })
        local ok1, info1 = demolishTool:tryDemolishAt(12, 10)
        assert.is_true(ok1)
        assert.are.equal("BoilingOilPot", info1.def.slug)
        assert.is_false(world:alive(oilEid))
        assert.is_true(world:alive(crenEid))
        assert.is_true(world:alive(wallEid))

        local ok2, info2 = demolishTool:tryDemolishAt(12, 10)
        assert.is_true(ok2)
        assert.are.equal("Crenellation", info2.def.slug)
        assert.is_false(world:alive(crenEid))
        assert.is_true(world:alive(wallEid))

        local ok3, info3 = demolishTool:tryDemolishAt(12, 10)
        assert.is_true(ok3)
        assert.are.equal("StoneWall", info3.def.slug)
        assert.is_false(world:alive(wallEid))
        assert.are.equal(0, nav:getHeight(12, 10, 0))

        -- Replacing StoneWall tiles with StoneGateEast (5x5) destroys covered wall segments
        local gateEid, gateErr = construction:place("StoneGateEast", 10, 8)
        assert.is_true(gateEid ~= 0, tostring(gateErr))
        assert.is_false(world:alive(lineRes.placed[1].eid))
        assert.is_true(nav:isWalkable(12, 10, 1, 0)) -- layer 1 overpass active

        -- DrawbridgeEast over 3x3 Moat leaves Moat intact on demolition and restores impassability
        for my = 30, 32 do
            for mx = 30, 32 do
                assert.is_true(construction:place("Moat", mx, my) ~= 0)
            end
        end
        assert.is_false(nav:isWalkable(31, 31, 0, 0))
        local dbEid, dbErr = construction:place("DrawbridgeEast", 30, 30)
        assert.is_true(dbEid ~= 0, tostring(dbErr))
        assert.is_true(nav:isWalkable(31, 31, 0, 0))

        local demDb, demDbErr, demDbInfo = construction:demolishAt(31, 31)
        assert.is_true(demDb, tostring(demDbErr))
        assert.are.equal("DrawbridgeEast", demDbInfo.def.slug)
        assert.is_false(world:alive(dbEid))
        -- Surviving Moat immediately makes derived nav tile impassable again with zero undo hooks
        assert.is_false(nav:isWalkable(31, 31, 0, 0))
        local moatEid, moatDef = construction:getEntityAt(31, 31)
        assert.is_true(moatEid ~= 0)
        assert.are.equal("Moat", moatDef.slug)

        -- Also verify BuildTool single placement helper works cleanly
        local houseTool = BuildTool.new({
            construction = construction,
            camera = cam,
            terrainView = view,
            prefabSlug = "House",
        })
        local hOk, hEid = houseTool:tryPlaceAt(40, 40)
        assert.is_true(hOk)
        assert.is_true(world:alive(hEid))
    end)

    it("keeps ConstructionSystem free of hardcoded building-name branches", function()
        local f = assert(io.open("src/sim/construction.lua", "rb"))
        local src = f:read("*a")
        f:close()
        local forbidden = {
            "\"Quarry\"", "\"Mine\"", "\"PitchRig\"", "\"BoilingOilPot\"",
            "\"Crenellation\"", "\"DrawbridgeEast\"", "\"StoneWall\"", "\"Armoury\"",
            "\"SaxonHall\"", "\"Stockpile\"", "\"Granary\"", "\"OxTether\"",
        }
        for i = 1, #forbidden do
            assert.is_nil(src:find(forbidden[i], 1, true), "Found hardcoded prefab name " .. forbidden[i] .. " in construction.lua")
        end
    end)

    it("preserves live world when loading a corrupt save and uses valid theme border colors in production panels", function()
        local Save = require("src.core.save")
        assert.is_not_nil(Theme.COLORS.borderIron)
        assert.is_nil(Theme.COLORS.border)

        local app = App.new({ chunksW = 2, chunksH = 2, preset = "grasslands", seed = 55, headless = true, startInGame = false })
        app:load()
        app:startCampaignMission("mission1")
        local aliveBefore = app.world.aliveCount
        local slot = "__sk_corrupt_guard_test__"
        love.filesystem.createDirectory(Save.SAVES_DIR)
        love.filesystem.write(Save.SAVES_DIR .. "/" .. slot .. Save.EXTENSION, "CORRUPT_SKV2_DATA")

        local ok, err = app:loadFromSlot(slot)
        assert.is_false(ok)
        assert.is_not_nil(err)
        assert.are.equal("mission1", app.activeMissionSlug)
        assert.are.equal(aliveBefore, app.world.aliveCount)
        Save.delete(slot)

        -- Restart session keeps the active campaign mission
        app.clock:advance(1 / 30, app._stepFn)
        app:restartSession()
        assert.are.equal("mission1", app.activeMissionSlug)
        assert.are.equal("active", app.missions.status)
        app:quit()
    end)
end)
