local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local nodeFfi = require("libraries.jumper.core.node_ffi")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local WaveController = require("objects.Controllers.WaveController")
local loveframes = require("libraries.loveframes")
local uiStates = require("states.ui.states")
local ActionBar
local GatehouseUI
local StoneGate = require("objects.Structures.StoneGate")
local StoneGateEast = require("objects.Structures.StoneGateEast")
local StoneGateBig = require("objects.Structures.StoneGateBig")
local WoodenGate = require("objects.Structures.WoodenGate")
local WoodenGateBig = require("objects.Structures.WoodenGateBig")
local DrawbridgeEast = require("objects.Structures.DrawbridgeEast")
local DrawbridgeSouth = require("objects.Structures.DrawbridgeSouth")
local Moat = require("objects.Structures.Moat")
local SaxonHall = require("objects.Structures.SaxonHall")
local Peasant = require("objects.Units.Peasant")
local Archer = require("objects.Units.Archer")
local Swordsman = require("objects.Units.Swordsman")
local Spearman = require("objects.Units.Spearman")
local Knight = require("objects.Units.Knight")
local BatteringRam = require("objects.Units.BatteringRam")
local buildings = require("objects.buildings")

local function placeUnitAt(unit, gx, gy, layer)
    unit.fx = gx * 1000 + 500
    unit.fy = gy * 1000 + 500
    unit.elevationLayer = layer or 0
    unit:updatePosition()
    if unit.calculatePosition then
        unit:calculatePosition()
    end
end

describe("fortifications phase 3: smart gatehouses, moat-restoring drawbridges, capture & UI", function()
    local savedPlaySfx
    local savedDt
    local savedDefenseController
    local savedDestructionController
    local savedWaveController

    before_each(function()
        if not ActionBar then
            ActionBar = require("states.ui.ActionBar")
            GatehouseUI = require("states.ui.fortifications.gatehouse_ui")
        end
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedDefenseController = _G.DefenseController
        savedDestructionController = _G.DestructionController
        savedWaveController = _G.WaveController

        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.DefenseController = DefenseController
        DefenseController:clear()
        _G.DestructionController = DestructionController
        DestructionController.active = false
        _G.WaveController = WaveController
        WaveController:initialize()

        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
    end)

    after_each(function()
        GatehouseUI.setStructure(nil)
        ActionBar:switchMode()
        DefenseController:clear()
        _G.DefenseController = savedDefenseController
        _G.DestructionController = savedDestructionController
        _G.WaveController = savedWaveController
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("Smart auto mode access control & pathfinding", function()
        local savedMapW, savedMapH, savedCollisionMap, savedNodes
        local size, grid, finder

        before_each(function()
            savedMapW = _G.MAP_W
            savedMapH = _G.MAP_H
            savedCollisionMap = _G.collisionMap
            savedNodes = _G.nodes

            size = 20
            _G.MAP_W, _G.MAP_H = size, size
            _G.collisionMap = ffi.new("unsigned char[" .. size .. "][" .. size .. "]", {})
            local Grid = require("libraries.jumper.grid")
            local Pathfinder = require("libraries.jumper.pathfinder")
            grid = Grid(_G.collisionMap)
            finder = Pathfinder(grid, "JPS", 0)
        end)

        after_each(function()
            if _G.nodes then
                for i = 0, size - 1 do
                    ffi.C.free(_G.nodes[i])
                end
                ffi.C.free(_G.nodes)
            end
            _G.MAP_W = savedMapW
            _G.MAP_H = savedMapH
            _G.collisionMap = savedCollisionMap
            _G.nodes = savedNodes
        end)

        local function syncWindow(ox, oy)
            local map = _G.state.map
            for x = 0, size - 1 do
                for y = 0, size - 1 do
                    local mx, my = ox + x, oy + y
                    _G.nodes[x][y].walkable = map:getWalkable(mx, my)
                    _G.nodes[x][y].walkingHeight = map:getWalkingHeight(mx, my)
                    _G.nodes[x][y].accessFlags = map:getTileAccess(mx, my)
                    _G.nodes[x][y].layer = 0
                end
            end
        end

        it("lets friendlies and civilians pass auto gates while blocking enemy ground pathing", function()
            local ox, oy = 10, 10
            local gate = StoneGate:new(ox + 5, oy + 5, "east", { innerSide = "min" })
            assert.are.equal("auto", gate:getGateMode())
            assert.is_true(gate.isOpen)
            for _, tile in ipairs(gate:getPassageTiles()) do
                assert.are.equal(0, _G.state.map:getWalkable(tile[1], tile[2]))
                assert.are.equal(nodeFfi.ACCESS_AUTO_GATE_PLAYER, _G.state.map:getTileAccess(tile[1], tile[2]))
            end

            syncWindow(ox, oy)
            local playerPath = finder:getPath(3, 7, 11, 7, nil, false, { faction = Factions.PLAYER, canClimb = true })
            local neutralPath = finder:getPath(3, 7, 11, 7, nil, false, { faction = Factions.NEUTRAL, canClimb = false })
            assert.is_not_nil(playerPath)
            assert.is_not_nil(neutralPath)

            -- Surround gate row with walls so enemy cannot simply flank around the 5x5 gate
            for y = 0, size - 1 do
                if y < 5 or y > 9 then
                    _G.nodes[7][y].walkable = 1
                end
            end
            local enemyPath = finder:getPath(3, 7, 11, 7, nil, false, { faction = Factions.ENEMY, canClimb = true })
            assert.is_nil(enemyPath)

            -- locked_open clears access restrictions and admits enemies
            assert.is_true(gate:setGateMode("locked_open"))
            syncWindow(ox, oy)
            for y = 0, size - 1 do
                if y < 5 or y > 9 then
                    _G.nodes[7][y].walkable = 1
                end
            end
            assert.is_not_nil(finder:getPath(3, 7, 11, 7, nil, false, { faction = Factions.ENEMY, canClimb = true }))

            -- locked_closed blocks everyone on layer = 0
            assert.is_true(gate:setGateMode("locked_closed"))
            assert.is_false(gate.isOpen)
            syncWindow(ox, oy)
            for y = 0, size - 1 do
                if y < 5 or y > 9 then
                    _G.nodes[7][y].walkable = 1
                end
            end
            assert.is_nil(finder:getPath(3, 7, 11, 7, nil, false, { faction = Factions.PLAYER, canClimb = true }))
        end)
    end)

    describe("Auto-slam hysteresis & safe passage unit nudging", function()
        it("slams at <= 3.5 tiles, nudges ground units out without touching arch defenders, and re-opens after clear delay", function()
            local gx, gy = 20, 20
            local gate = StoneGate:new(gx, gy, "east", { innerSide = "min" })
            local peasant = Peasant:new(gx + 2, gy + 2)
            placeUnitAt(peasant, gx + 2, gy + 2, 0)
            peasant.pathState = "Found"
            peasant.endx = gx - 3
            peasant.endy = gy + 2
            local requestedRePath = false
            peasant.requestPath = function(_, ex, ey)
                requestedRePath = (ex == gx - 3 and ey == gy + 2)
                return true
            end

            local archArcher = Archer:new(gx + 2, gy + 2, Factions.PLAYER)
            placeUnitAt(archArcher, gx + 2, gy + 2, 1)
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, archArcher:getWalkingHeight())

            -- Hostile at distance 5 (> 3.5): stays open
            local enemy = Spearman:new(gx + 9, gy + 2, Factions.ENEMY)
            placeUnitAt(enemy, gx + 9, gy + 2, 0)
            DefenseController:update(0.5)
            assert.is_true(gate.isOpen)

            -- Hostile moves to distance 3 (<= 3.5 from passage tile gx+4, gy+2): slams shut
            placeUnitAt(enemy, gx + 7, gy + 2, 0)
            DefenseController:update(0.1)
            assert.is_false(gate.isOpen)
            for _, tile in ipairs(gate:getPassageTiles()) do
                assert.are.equal(1, _G.state.map:getWalkable(tile[1], tile[2]))
                assert.are.equal(nodeFfi.ACCESS_AUTO_GATE_PLAYER, _G.state.map:getTileAccess(tile[1], tile[2]))
            end

            -- Ground peasant was equidistant between inner (gx-1) and outer (gx+5), tie-broken to innerSide ("min")
            local px, py = peasant:getTileCoords()
            assert.are.equal(gx - 1, px)
            assert.are.equal(gy + 2, py)
            assert.is_true(requestedRePath)

            -- Archer on layer = 1 overpass arch is completely untouched
            local ax, ay = archArcher:getTileCoords()
            assert.are.equal(gx + 2, ax)
            assert.are.equal(gy + 2, ay)
            assert.are.equal(1, archArcher.elevationLayer)
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, archArcher:getWalkingHeight())

            -- Hostile backs into hysteresis band (4.0 tiles away from gx+4): stays closed
            placeUnitAt(enemy, gx + 8, gy + 2, 0)
            DefenseController:update(2.5)
            assert.is_false(gate.isOpen)

            -- Hostile retreats past 4.5 tiles: re-opens after AUTO_OPEN_DELAY (2.0s)
            placeUnitAt(enemy, gx + 10, gy + 2, 0)
            DefenseController:update(1.5)
            assert.is_false(gate.isOpen)
            DefenseController:update(0.6)
            assert.is_true(gate.isOpen)
            assert.are.equal(0, _G.state.map:getWalkable(gx + 2, gy + 2))
            assert.are.equal(nodeFfi.ACCESS_AUTO_GATE_PLAYER, _G.state.map:getTileAccess(gx + 2, gy + 2))
        end)
    end)

    describe("WaveController distant breach recognition & profile forwarding", function()
        it("targets uncaptured auto gates from 50+ tiles away and forwards raider path profile", function()
            local keep = SaxonHall:new(10, 20)
            _G.BuildingManager:add(keep)
            _G.state.keepX, _G.state.keepY = keep.gx, keep.gy

            local gate = StoneGateEast:new(20, 18)
            _G.BuildingManager:add(gate)
            assert.is_true(gate.isOpen)
            assert.is_true(gate:blocksEnemyGroundTraffic())

            local distantRaider = Spearman:new(75, 20, Factions.ENEMY)
            local distantRam = BatteringRam:new(78, 20, Factions.ENEMY, { preCrewed = true })
            assert.are.equal(gate, WaveController:findBlockingStructure(distantRaider, keep))
            assert.are.equal(gate, WaveController:findNearestBreachTarget(distantRam, keep))

            local capturedProfile = nil
            local savedFinder = _G.finder
            _G.finder = {
                getPath = function(_, _, _, _, _, profile)
                    capturedProfile = profile
                    return 2
                end
            }
            local blocked = WaveController:isPathBlockedTo(distantRaider, keep)
            _G.finder = savedFinder
            assert.is_true(blocked)
            assert.is_not_nil(capturedProfile)
            assert.are.equal(Factions.ENEMY, capturedProfile.faction)

            -- locked_open disables breach recognition
            gate:setGateMode("locked_open")
            assert.is_false(gate:blocksEnemyGroundTraffic())
            assert.is_nil(WaveController:findBlockingStructure(distantRaider, keep))
        end)
    end)

    describe("Roof capture, contested freeze & reclaim", function()
        it("captures after 4.0s uncontested, opens portcullis & linked drawbridge, freezes when contested, and reclaims", function()
            local capturedEvents = {}
            local reclaimedEvents = {}
            local unsubCap = _G.bus.on(Events.OnGateCaptured, function(g)
                capturedEvents[#capturedEvents + 1] = g
            end)
            local unsubRec = _G.bus.on(Events.OnGateReclaimed, function(g)
                reclaimedEvents[#reclaimedEvents + 1] = g
            end)

            local gate = StoneGate:new(25, 20, "east", { innerSide = "min" })
            gate:setGateMode("locked_closed")
            local bridge = DrawbridgeEast:new(30, 21)
            bridge:setBridgeMode("locked_closed")
            assert.is_false(gate.isOpen)
            assert.is_false(bridge.isLowered)
            assert.are.equal(bridge, gate:getLinkedDrawbridge())
            assert.are.equal(gate, bridge:getLinkedGatehouse())

            -- Non-climbing Knight & ground enemy must NOT capture the gatehouse roof
            local groundEnemy = Swordsman:new(27, 22, Factions.ENEMY)
            placeUnitAt(groundEnemy, 27, 22, 0)
            local enemyKnight = Knight:new(27, 21, Factions.ENEMY)
            placeUnitAt(enemyKnight, 27, 21, 0)
            DefenseController:update(5.0)
            assert.is_nil(gate.capturedByFaction)
            assert.are.equal(0, gate.captureProgress)

            -- Enemy infantry on the gatehouse roof (h = 48) advances capture progress
            local roofEnemy = Swordsman:new(27, 21, Factions.ENEMY)
            placeUnitAt(roofEnemy, 27, 21, 0)
            assert.are.equal(StoneGate.static.WALKABLE_HEIGHT, roofEnemy:getWalkingHeight())
            DefenseController:update(2.0)
            assert.is_true(gate.contested)
            assert.is_near(0.5, gate.captureProgress, 0.01)
            assert.is_nil(gate.capturedByFaction)

            -- Player defender stepping onto roof freezes captureProgress
            local roofDefender = Swordsman:new(27, 23, Factions.PLAYER)
            placeUnitAt(roofDefender, 27, 23, 0)
            DefenseController:update(3.0)
            assert.is_true(gate.contested)
            assert.is_near(0.5, gate.captureProgress, 0.01)
            assert.is_nil(gate.capturedByFaction)

            -- Defender dies; enemy finishes remaining 2.0s and captures gate + forces drawbridge lowered
            roofDefender.isDead = true
            roofDefender.health = 0
            DefenseController:update(2.1)
            assert.are.equal(Factions.ENEMY, gate.capturedByFaction)
            assert.is_true(gate.isOpen)
            assert.are.equal(nodeFfi.ACCESS_ALL, _G.state.map:getTileAccess(27, 22))
            assert.is_true(bridge.isLowered)
            assert.are.equal(nodeFfi.ACCESS_ALL, _G.state.map:getTileAccess(31, 22))
            assert.are.equal(1, #capturedEvents)
            assert.is_false(gate:blocksEnemyGroundTraffic())

            -- Enemy killed, player infantry reclaims roof over 4.0s and restores prior "locked_closed" mode
            roofEnemy.isDead = true
            roofEnemy.health = 0
            local reclaimer = Swordsman:new(27, 23, Factions.PLAYER)
            placeUnitAt(reclaimer, 27, 23, 0)
            DefenseController:update(4.1)
            assert.is_nil(gate.capturedByFaction)
            assert.are.equal(0, gate.captureProgress)
            assert.is_false(gate.isOpen)
            assert.are.equal("locked_closed", gate:getGateMode())
            assert.are.equal(1, #reclaimedEvents)

            if unsubCap then unsubCap() end
            if unsubRec then unsubRec() end
        end)
    end)

    describe("Linked Drawbridge & moat restoration", function()
        it("records underlying moats via buildings.lua, restores them after revertWalkability, and avoids phantom moats on teardown", function()
            local gx, gy = 40, 20
            Moat:new(gx, gy)
            Moat:new(gx + 1, gy + 1)
            Moat:new(gx + 2, gy + 2)
            assert.are.equal(1, _G.state.map:getWalkable(gx, gy))

            buildings.DrawbridgeEast:build(gx, gy)
            local bridge = _G.objectFromClassAtGlobal(gx, gy, "DrawbridgeEast")
            assert.is_truthy(bridge)
            assert.are.equal(3, #bridge.underlyingMoatCoords)
            assert.is_nil(DefenseController:getMoatAt(gx, gy))
            assert.are.equal(0, _G.state.map:getWalkable(gx, gy))
            assert.are.equal(nodeFfi.ACCESS_AUTO_GATE_PLAYER, _G.state.map:getTileAccess(gx, gy))

            -- Combat destruction triggers onDestroyedInWorld() AFTER revertWalkability
            bridge:takeDamage(bridge.health, nil)
            assert.is_true(bridge.toBeDeleted)
            for _, c in ipairs({ { gx, gy }, { gx + 1, gy + 1 }, { gx + 2, gy + 2 } }) do
                assert.is_not_nil(DefenseController:getMoatAt(c[1], c[2]))
                assert.are.equal(1, _G.state.map:getWalkable(c[1], c[2]))
            end
            -- Non-moat tiles remain walkable
            assert.is_nil(DefenseController:getMoatAt(gx + 1, gy))
            assert.are.equal(0, _G.state.map:getWalkable(gx + 1, gy))

            -- Direct destroy() (teardown/save-load) does NOT spawn phantom moats
            local b2x, b2y = 46, 20
            local bridge2 = DrawbridgeSouth:new(b2x, b2y, { { b2x, b2y } })
            bridge2:destroy()
            assert.is_nil(DefenseController:getMoatAt(b2x, b2y))
            assert.are.equal(0, _G.state.map:getWalkable(b2x, b2y))
        end)

        it("auto-links to adjacent gatehouse and raises when linked auto gate slams shut", function()
            local gate = StoneGate:new(30, 30, "east", { innerSide = "min" })
            local bridge = DrawbridgeEast:new(35, 31)
            local peasant = Peasant:new(36, 32)
            placeUnitAt(peasant, 36, 32, 0)
            assert.is_true(bridge.isLowered)

            local enemy = Spearman:new(37, 32, Factions.ENEMY)
            placeUnitAt(enemy, 37, 32, 0)
            DefenseController:update(0.1)
            assert.is_false(gate.isOpen)
            assert.is_false(bridge.isLowered)
            assert.are.equal(1, _G.state.map:getWalkable(36, 32))

            -- Unit standing on bridge was nudged safely off the 3x3 bridge footprint
            local px, py = peasant:getTileCoords()
            local insideBridge = px >= 35 and px <= 37 and py >= 31 and py <= 33
            assert.is_false(insideBridge)
        end)
    end)

    describe("Gatehouse ActionBar UI panel (STATE_GATEHOUSE = 24)", function()
        it("opens on click, displays badges & linked status, and switches modes via selectMode", function()
            assert.are.equal(24, uiStates.STATE_GATEHOUSE)
            local gate = StoneGate:new(20, 35, "east", { innerSide = "min" })
            local bridge = DrawbridgeEast:new(25, 36)

            gate:onClick()
            assert.are.equal(uiStates.STATE_GATEHOUSE, loveframes.GetState())
            assert.are.equal("gatehouse", ActionBar:getCurrentGroup())

            local vm = GatehouseUI.buildViewModel()
            assert.is_true(vm.hasStructure)
            assert.are.equal("Stone Gatehouse", vm.title)
            assert.are.equal("Open (Auto)", vm.badge)
            assert.is_true(vm.hasLinkedDrawbridge)
            assert.are.equal("Lowered", vm.linkedDrawbridgeStatus)
            assert.is_true(GatehouseUI.widgets.modeButtons[1]._selected)

            local okClose = GatehouseUI.selectMode("locked_closed")
            assert.is_true(okClose)
            assert.is_false(gate.isOpen)
            assert.are.equal("Locked Closed", GatehouseUI.buildViewModel().badge)
            assert.is_true(GatehouseUI.widgets.modeButtons[3]._selected)

            local okOpen = GatehouseUI.selectMode("locked_open")
            assert.is_true(okOpen)
            assert.is_true(gate.isOpen)
            assert.are.equal("Locked Open", GatehouseUI.buildViewModel().badge)

            gate.contested = true
            assert.are.equal("Contested!", GatehouseUI.buildViewModel().badge)
            gate.capturedByFaction = Factions.ENEMY
            assert.are.equal("Captured!", GatehouseUI.buildViewModel().badge)

            -- Drawbridge opens the same panel cleanly
            bridge:onClick()
            local bvm = GatehouseUI.buildViewModel()
            assert.is_true(bvm.isDrawbridge)
            assert.are.equal("Drawbridge", bvm.title)
            assert.are.equal("Captured!", bvm.badge)
            assert.are.equal("Captured!", bvm.linkedGatehouseStatus)

            -- Switching away clears active gatehouse reference
            ActionBar:switchMode()
            assert.is_nil(ActionBar.chosenGatehouse)
            assert.is_nil(GatehouseUI.currentStructure)
        end)
    end)

    describe("Serialization round-trip", function()
        it("persists mode, capture state, timers across all 4 gatehouse classes and drawbridges", function()
            for idx, spec in ipairs({
                { cls = StoneGate, gx = 18, gy = 50, ori = "east" },
                { cls = StoneGateBig, gx = 26, gy = 60, ori = "south" },
                { cls = WoodenGate, gx = 34, gy = 70, ori = "east" },
                { cls = WoodenGateBig, gx = 42, gy = 80, ori = "south" },
            }) do
                assert.is_true(idx > 0)
                local g = spec.cls:new(spec.gx, spec.gy, spec.ori, { innerSide = "max", gateMode = "auto" })
                g.autoCloseTimer = 1.25
                g.captureProgress = 0.6
                g.contested = true
                g.capturedByFaction = Factions.ENEMY
                local data = bitser.loads(bitser.dumps(g:serialize()))
                g:destroy()
                local restored = spec.cls:deserialize(data)
                assert.are.equal("auto", restored.gateMode)
                assert.is_near(1.25, restored.autoCloseTimer, 0.001)
                assert.is_near(0.6, restored.captureProgress, 0.001)
                assert.is_true(restored.contested)
                assert.are.equal(Factions.ENEMY, restored.capturedByFaction)
                assert.is_true(restored.isOpen)
                restored:destroy()
            end

            local bridge = DrawbridgeEast:new(50, 50, { { 50, 50 }, { 51, 51 } })
            bridge:setBridgeMode("locked_closed")
            local bData = bitser.loads(bitser.dumps(bridge:serialize()))
            bridge:destroy()
            local bRestored = DrawbridgeEast:deserialize(bData)
            assert.are.equal("locked_closed", bRestored.bridgeMode)
            assert.is_false(bRestored.isLowered)
            assert.are.same({ { 50, 50 }, { 51, 51 } }, bRestored.underlyingMoatCoords)
            bRestored:destroy()
        end)
    end)
end)
