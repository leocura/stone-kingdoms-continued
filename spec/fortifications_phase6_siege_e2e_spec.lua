local b = require("busted")
local assert = require("luassert")
local ffi = require("ffi")
local bitser = require("libraries.bitser")

local bit = _G.bit or require("bit")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local Object = require("objects.Object")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local nodeFfi = require("libraries.jumper.core.node_ffi")
local Grid = require("libraries.jumper.grid")
local Pathfinder = require("libraries.jumper.pathfinder")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local ArrowController = require("objects.Controllers.ArrowController")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local DiplomacyController = require("objects.Controllers.DiplomacyController")
local LanguageController = require("objects.Controllers.LanguageController")
local WaveController = require("objects.Controllers.WaveController")
local Commander = require("objects.Controllers.Commander")
local SaxonHall = require("objects.Structures.SaxonHall")
local StoneWall = require("objects.Structures.StoneWall")
local StoneGateSouth = require("objects.Structures.StoneGateSouth")
local SquareTower = require("objects.Structures.SquareTower")
local PerimeterTower = require("objects.Structures.PerimeterTower")
local DrawbridgeSouth = require("objects.Structures.DrawbridgeSouth")
local Moat = require("objects.Structures.Moat")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local SiegeLadder = require("objects.Structures.SiegeLadder")
local Archer = require("objects.Units.Archer")
local Engineer = require("objects.Units.Engineer")
local Peasant = require("objects.Units.Peasant")
local Knight = require("objects.Units.Knight")
local Maceman = require("objects.Units.Maceman")
local Spearman = require("objects.Units.Spearman")
local Ladderman = require("objects.Units.Ladderman")
local SiegeTower = require("objects.Units.SiegeTower")
local Digger = require("objects.Units.Digger")
local GatehouseUI

local function placeUnitAt(unit, gx, gy, layer)
    unit.fx = gx * 1000 + 500
    unit.fy = gy * 1000 + 500
    unit.elevationLayer = layer or 0
    unit:updatePosition()
    if unit.calculatePosition then
        unit:calculatePosition()
    end
end

local function registerBuilding(bldg)
    if bldg and _G.BuildingManager and _G.BuildingManager.buildings
        and _G.BuildingManager.buildings[bldg.class.name] then
        _G.BuildingManager:add(bldg)
    end
    return bldg
end

local function freeTestNodes(size, originalNodes)
    if _G.nodes and _G.nodes ~= originalNodes then
        for i = 0, size - 1 do
            ffi.C.free(_G.nodes[i])
        end
        _G.nodes = nil
    end
end

local function syncGridFromMap(size, originalNodes, sealRowY)
    freeTestNodes(size, originalNodes)
    _G.nodes = nil
    local map = _G.state.map
    _G.MAP_W, _G.MAP_H = size, size
    _G.collisionMap = ffi.new("unsigned char[" .. size .. "][" .. size .. "]", {})
    local grid = Grid(_G.collisionMap)
    for x = 0, size - 1 do
        for y = 0, size - 1 do
            _G.nodes[x][y].walkable = map:getWalkable(x, y)
            _G.nodes[x][y].walkingHeight = map:getWalkingHeight(x, y)
            _G.nodes[x][y].layer = 0
            grid:setTileAccess(x, y, map:getTileAccess(x, y))
            grid:setOverpassHeight(x, y, map:getOverpassHeight(x, y))
        end
    end
    if sealRowY ~= nil then
        for x = 0, size - 1 do
            if x < 9 or x > 29 then
                _G.nodes[x][sealRowY].walkable = 1
                _G.nodes[x][sealRowY].walkingHeight = 0
                grid:setTileAccess(x, sealRowY, 0)
                grid:setOverpassHeight(x, sealRowY, 0)
            end
        end
    end
    local finder = Pathfinder(grid, "JPS", 0)
    return grid, finder
end

local function findPathPoints(finder, sx, sy, ex, ey, profile)
    local path = finder:getPath(sx, sy, ex, ey, nil, false, profile)
    if not path then
        return nil
    end
    local pts = {}
    for node in path:nodes() do
        pts[#pts + 1] = { node._x, node._y, node.layer or 0 }
    end
    return pts
end

local function buildCastleFixture()
    -- Keep south of curtain so StoneGateSouth resolves innerSide == "max" (y = 24)
    _G.state.keepX = 20
    _G.state.keepY = 32
    local keep = registerBuilding(SaxonHall:new(18, 30))
    keep.faction = Factions.PLAYER

    -- Crenellated curtain walls connecting SquareTower (9..14) -> Gate (18..22) -> PerimeterTower (26..29)
    local westWalls = {}
    for x = 15, 17 do
        local w = registerBuilding(StoneWall:new(x, 20))
        w:setCrenelated(true)
        w.faction = Factions.PLAYER
        westWalls[#westWalls + 1] = w
    end
    local eastWalls = {}
    for x = 23, 25 do
        local w = registerBuilding(StoneWall:new(x, 20))
        w:setCrenelated(true)
        w.faction = Factions.PLAYER
        eastWalls[#eastWalls + 1] = w
    end

    local squareTower = registerBuilding(SquareTower:new(9, 20))
    squareTower.faction = Factions.PLAYER
    local perimeterTower = registerBuilding(PerimeterTower:new(26, 20))
    perimeterTower.faction = Factions.PLAYER

    local gate = registerBuilding(StoneGateSouth:new(18, 20))
    gate.faction = Factions.PLAYER

    -- Moat row in front of gate with DrawbridgeSouth spanning (19..21, 18)
    local moatCoords = { { 19, 18 }, { 20, 18 }, { 21, 18 } }
    for _, c in ipairs(moatCoords) do
        Moat:new(c[1], c[2])
    end
    for _, c in ipairs(moatCoords) do
        local existing = DefenseController:getMoatAt(c[1], c[2])
        if existing then
            existing:destroy()
        end
    end
    local bridge = registerBuilding(DrawbridgeSouth:new(19, 17, moatCoords))
    bridge.faction = Factions.PLAYER

    -- BoilingOilPot mounted on crenellated wall (17, 20) adjacent to gatehouse
    local pot = BoilingOilPot:new(17, 20, Factions.PLAYER)
    local engineer = Engineer:new(17, 20, Factions.PLAYER)
    placeUnitAt(engineer, 17, 20, 0)
    pot:assignEngineer(engineer)

    -- Player Archer on east wall (23, 20)
    local archer = Archer:new(23, 20, Factions.PLAYER)
    placeUnitAt(archer, 23, 20, 0)

    return {
        keep = keep,
        westWalls = westWalls,
        eastWalls = eastWalls,
        squareTower = squareTower,
        perimeterTower = perimeterTower,
        gate = gate,
        bridge = bridge,
        pot = pot,
        engineer = engineer,
        archer = archer,
        moatCoords = moatCoords,
    }
end

describe("fortifications phase 6: combined-arms siege AI, localization & E2E castle siege", function()
    local savedPlaySfx
    local savedDt
    local savedDefenseController
    local savedDestructionController
    local savedWaveController
    local savedDiplomacyController
    local savedArrowController
    local savedLangCur
    local savedLangLines
    local savedCurrentLangGlobal
    local savedMapW, savedMapH, savedCollisionMap, savedNodes
    local savedFinder

    before_each(function()
        if not GatehouseUI then
            GatehouseUI = require("states.ui.fortifications.gatehouse_ui")
        end
        savedPlaySfx = _G.playSfx
        savedDt = _G.dt
        savedDefenseController = _G.DefenseController
        savedDestructionController = _G.DestructionController
        savedWaveController = _G.WaveController
        savedDiplomacyController = _G.DiplomacyController
        savedArrowController = _G.ArrowController
        savedLangCur = LanguageController.currentLanguage
        savedLangLines = LanguageController.lines
        savedCurrentLangGlobal = _G.currentLang
        savedMapW, savedMapH = _G.MAP_W, _G.MAP_H
        savedCollisionMap = _G.collisionMap
        savedNodes = _G.nodes
        savedFinder = _G.finder

        if Object.__declaredMethods and rawget(Object.__declaredMethods, "deserialize") ~= nil then
            Object.deserialize = nil
        end

        _G.DefenseController = DefenseController
        DefenseController:clear()
        _G.DestructionController = DestructionController
        DestructionController.active = false
        _G.WaveController = WaveController
        WaveController:initialize()
        _G.DiplomacyController = DiplomacyController
        DiplomacyController:clear()
        DiplomacyController:initialize()
        _G.ArrowController = ArrowController
        ArrowController:clear()
        Commander.selectedUnits = {}
        Commander.selectedUnitsByType = {}
        Commander.commandMode = nil

        _G.currentLang = "ENG"
        LanguageController.currentLanguage = "ENG"
        LanguageController:initialize()

        _G.state = State:new()
        _G.channel.mapUpdate:clear()
        _G.channel2.mapUpdate:clear()
        _G.state.Terrain:genTerrain(0, 0)
        _G.dt = 0.016
        _G.playSfx = function() end
    end)

    after_each(function()
        freeTestNodes(40, savedNodes)
        _G.MAP_W, _G.MAP_H = savedMapW, savedMapH
        _G.collisionMap = savedCollisionMap
        _G.nodes = savedNodes
        _G.finder = savedFinder

        GatehouseUI.setStructure(nil)
        Commander.selectedUnits = {}
        Commander.selectedUnitsByType = {}
        Commander.commandMode = nil
        DiplomacyController:clear()
        DefenseController:clear()
        ArrowController:clear()
        _G.DefenseController = savedDefenseController
        _G.DestructionController = savedDestructionController
        _G.WaveController = savedWaveController
        _G.DiplomacyController = savedDiplomacyController
        _G.ArrowController = savedArrowController
        _G.currentLang = savedCurrentLangGlobal
        LanguageController.currentLanguage = savedLangCur
        LanguageController.lines = savedLangLines
        _G.playSfx = savedPlaySfx
        _G.dt = savedDt
        if _G.state then
            _G.state:destroy()
        end
    end)

    describe("AI Lord escalation rosters & siege caps", function()
        it("keeps wave-1 deterministic templates intact while introducing specialists on escalated waves", function()
            local expectedSpecialists = {
                { lord = "baron_rickard", unit = "Ladderman", wave = 2, intensity = "standard" },
                { lord = "lady_seraphina", unit = "Ladderman", wave = 2, intensity = "standard" },
                { lord = "duke_aldric", unit = "SiegeTower", wave = 3, intensity = "standard" },
                { lord = "duke_aldric", unit = "SiegeTower", wave = 5, intensity = "standard", alsoHas = "Catapult" },
                { lord = "lord_malcor", unit = "Digger", wave = 2, intensity = "standard" },
            }

            for _, profile in ipairs(AILordProfiles.getAllProfiles()) do
                local wave1 = WaveController:buildEndlessWave(1, {
                    lordMode = profile.id,
                    intensity = "standard",
                })
                local w1Types = {}
                for _, entry in ipairs(wave1.units) do
                    w1Types[entry.type] = true
                end
                assert.is_nil(w1Types.Ladderman)
                assert.is_nil(w1Types.SiegeTower)
                assert.is_nil(w1Types.Digger)
            end

            for _, check in ipairs(expectedSpecialists) do
                local wave = WaveController:buildEndlessWave(check.wave, {
                    lordMode = check.lord,
                    intensity = check.intensity,
                })
                local present = {}
                local siegeCount = 0
                local total = 0
                for _, entry in ipairs(wave.units) do
                    present[entry.type] = (present[entry.type] or 0) + entry.count
                    total = total + entry.count
                    local stats = UnitStats.get(entry.type)
                    if stats and stats.isSiege then
                        siegeCount = siegeCount + entry.count
                    end
                end
                assert.is_true((present[check.unit] or 0) >= 1,
                    string.format("Expected %s for %s wave %d", check.unit, check.lord, check.wave))
                if check.alsoHas then
                    assert.is_true((present[check.alsoHas] or 0) >= 1,
                        string.format("Expected %s alongside %s", check.alsoHas, check.unit))
                end
                assert.is_true(total <= 20)
                if check.wave < 5 then
                    assert.is_true(siegeCount <= 1)
                else
                    assert.is_true(siegeCount <= 2)
                end
            end

            -- Duke Aldric wave 1..3 under light intensity (siegeStartWave = 4) must still have 0 siege
            for w = 1, 3 do
                local wave = WaveController:buildEndlessWave(w, {
                    lordMode = "duke_aldric",
                    intensity = "light",
                })
                for _, entry in ipairs(wave.units) do
                    local stats = UnitStats.get(entry.type)
                    assert.is_false(stats and stats.isSiege == true or false)
                end
            end
        end)
    end)

    describe("Localization (ENG/POR) & gate capture diplomacy alerts", function()
        it("switches Gatehouse UI strings and Diplomacy gate alerts between ENG and POR", function()
            local castle = buildCastleFixture()
            GatehouseUI.setStructure(castle.gate)

            local engVM = GatehouseUI.buildViewModel(castle.gate)
            assert.equal("Stone Gatehouse", engVM.title)
            assert.equal("Open (Auto)", engVM.badge)
            assert.equal("Auto", engVM.options[1].label)
            assert.equal("Lock Open", engVM.options[2].label)
            assert.equal("Lock Closed", engVM.options[3].label)
            assert.is_true(engVM.hasLinkedDrawbridge)
            assert.equal("Linked Drawbridge: Lowered", engVM.linkedLabel)

            _G.bus.emit(Events.OnGateCaptured, castle.gate)
            local capNoteEng = DiplomacyController:getCurrentNotification()
            assert.is_not_nil(capNoteEng)
            assert.equal("gate_captured", capNoteEng.eventKind)
            assert.equal("A gatehouse has fallen to the enemy!", capNoteEng.text)

            _G.bus.emit(Events.OnGateReclaimed, castle.gate)
            local recNoteEng = DiplomacyController:getCurrentNotification()
            assert.is_not_nil(recNoteEng)
            assert.equal("gate_reclaimed", recNoteEng.eventKind)
            assert.equal("Your garrison has reclaimed the gatehouse!", recNoteEng.text)

            -- Switch dynamically to Portuguese
            LanguageController.currentLanguage = "POR"
            assert.is_true(LanguageController:loadLanguage())

            local porVM = GatehouseUI.refreshUI(castle.gate)
            assert.equal("Portão de Pedra", porVM.title)
            assert.equal("Aberto (Auto)", porVM.badge)
            assert.equal("Automático", porVM.options[1].label)
            assert.equal("Travar Aberto", porVM.options[2].label)
            assert.equal("Travar Fechado", porVM.options[3].label)
            assert.equal("Ponte Levadiça Ligada: Baixada", porVM.linkedLabel)
            assert.equal(
                "Cave ou aterre um fosso (clique/arraste), ou clique em muralha ou torre pequena para miná-la.",
                LanguageController.lines.fortifications.units.digMoatTooltip
            )
            assert.equal(
                "Ordene um Engenheiro a operar um Caldeirão de Óleo aliado em muralha, torre ou portão.",
                LanguageController.lines.fortifications.units.crewOilPotTooltip
            )

            _G.bus.emit(Events.OnGateCaptured, castle.gate)
            local capNotePor = DiplomacyController:getCurrentNotification()
            assert.equal("Um portão caiu nas mãos do inimigo!", capNotePor.text)
            _G.bus.emit(Events.OnGateReclaimed, castle.gate)
            local recNotePor = DiplomacyController:getCurrentNotification()
            assert.equal("Sua guarnição retomou o portão!", recNotePor.text)
        end)
    end)

    describe("Combined-arms WaveController siege AI", function()
        it("directs Ladderman, SiegeTower, Digger, and assault infantry through coordinated siege roles", function()
            local castle = buildCastleFixture()
            local _, finder = syncGridFromMap(40, savedNodes, 20)
            _G.finder = {
                getPath = function(_, sx, sy, ex, ey, profile)
                    local pts = findPathPoints(finder, sx, sy, ex, ey, profile)
                    return pts or 2
                end,
            }

            -- Put an unfilled moat blocking west wall (16, 19) directly ahead of Digger at (16, 16)
            local blockingMoat = Moat:new(16, 19)

            local ladderman = Ladderman:new(24, 16, Factions.ENEMY)
            placeUnitAt(ladderman, 24, 16, 0)
            local siegeTower = SiegeTower:new(23, 15, Factions.ENEMY, { preCrewed = true })
            placeUnitAt(siegeTower, 23, 15, 0)
            local digger = Digger:new(16, 16, Factions.ENEMY)
            placeUnitAt(digger, 16, 16, 0)
            local maceman = Maceman:new(24, 17, Factions.ENEMY)
            placeUnitAt(maceman, 24, 17, 0)

            -- Stub async path requests cleanly so we test role decisions synchronously
            ladderman.requestPath = function(self, tx, ty)
                self.endx, self.endy, self.pathState = tx, ty, "Waiting for path"
                return true
            end
            siegeTower.requestPath = function(self, tx, ty)
                self.endx, self.endy, self.pathState = tx, ty, "Waiting for path"
                return true
            end
            digger.requestPath = function(self, tx, ty)
                self.endx, self.endy, self.pathState = tx, ty, "Waiting for path"
                return true
            end
            maceman.requestPath = function(self, tx, ty, _, layer)
                self.endx, self.endy, self.endLayer, self.pathState = tx, ty, layer or 0, "Waiting for path"
                return true
            end

            WaveController.activeRaiders = { ladderman, siegeTower, digger, maceman }

            -- Tick 1: Ladderman & SiegeTower target climbable walls; Digger fills blocking moat
            WaveController:updateRaiderAI()
            assert.equal("Placing ladder", ladderman.state)
            assert.is_not_nil(ladderman.ladderTargetWall)
            assert.equal("Docking", siegeTower.state)
            assert.is_not_nil(siegeTower.dockTargetWall)
            assert.equal("Filling moat", digger.state)
            assert.is_not_nil(digger.currentTask)
            assert.equal(blockingMoat.gx, digger.currentTask.gx)
            assert.equal(blockingMoat.gy, digger.currentTask.gy)

            -- Digger's active moat-fill task must not be reset on subsequent AI ticks
            digger.workTimer = 1.8
            digger.currentTask.isWorking = true
            WaveController:updateRaiderAI()
            assert.equal(1.8, digger.workTimer)

            -- After moat is filled, Digger switches to undermining an unmoated sappable wall/small tower
            digger:fillMoat(blockingMoat.gx, blockingMoat.gy)
            digger:clearDiggerOrders()
            digger.state = "Idle"
            WaveController:updateRaiderAI()
            assert.equal("Undermining", digger.state)
            assert.is_not_nil(digger.currentSapTarget)
            assert.is_true(digger:canUndermine(digger.currentSapTarget))
            assert.is_not_equal("SquareTower", digger.currentSapTarget.class.name)
            assert.is_not_equal("StoneGateSouth", digger.currentSapTarget.class.name)

            -- Place a ladder at (24, 19) -> wall (24, 20); ground Maceman climbs it instead of bashing walls
            local ladder = SiegeLadder.static.place(24, 19, castle.eastWalls[2], Factions.ENEMY)
            assert.is_not_nil(ladder)
            WaveController:updateRaiderAI()
            assert.is_true(maceman._scalingBridge == true)
            assert.equal("Going to waypoint", maceman.state)
            assert.equal(24, maceman.endx)
            assert.equal(20, maceman.endy)

            -- Once elevated on the wall, Maceman attacks elevated player Archer first
            placeUnitAt(maceman, 24, 20, 0)
            WaveController:updateRaiderAI()
            assert.is_nil(maceman._scalingBridge)
            assert.equal("Attacking", maceman.state)
            assert.equal(castle.archer, maceman.target)

            -- Once Archer is eliminated, Maceman clears remaining elevated Engineer on west wall
            castle.archer:die()
            maceman.target = nil
            maceman.state = "Idle"
            WaveController:updateRaiderAI()
            assert.equal("Attacking", maceman.state)
            assert.equal(castle.engineer, maceman.target)

            -- Once all elevated defenders are cleared, Maceman marches onto uncaptured StoneGate roof
            castle.engineer:die()
            maceman.target = nil
            maceman.state = "Idle"
            WaveController:updateRaiderAI()
            assert.equal("Going to waypoint", maceman.state)
            assert.is_true(maceman.endx >= castle.gate.gx and maceman.endx < castle.gate.gx + 5)
            assert.is_true(maceman.endy >= castle.gate.gy and maceman.endy < castle.gate.gy + 5)

            -- Standing on gatehouse roof holds position while capturing
            placeUnitAt(maceman, 20, 22, 1)
            maceman.pathState = "none"
            maceman.state = "Idle"
            WaveController:updateRaiderAI()
            assert.equal("Idle", maceman.state)
            DefenseController:update(4.1)
            assert.equal(Factions.ENEMY, castle.gate.capturedByFaction)
            assert.is_true(castle.gate.isOpen)
            assert.is_true(castle.bridge.isLowered)

            -- After capture, Maceman stops holding roof and descends toward Keep
            WaveController:updateRaiderAI()
            assert.equal("Attack moving", maceman.state)
            assert.is_not_nil(maceman.attackMoveDestination)
            assert.is_true(maceman.attackMoveDestination.gy > castle.gate.gy)
        end)
    end)

    describe("End-to-end castle siege battle flow & persistence", function()
        it("executes all 6 siege stages cleanly from archer overpass to full bitser round-trip", function()
            local castle = buildCastleFixture()
            assert.equal("max", castle.gate.innerSide)

            -- 1. Archer climbs inner courtyard stairs, crosses layer=1 arch while gate closes,
            --    gets +4 range bonus & 0.55x crenellated cover; civilians/cavalry refuse to climb.
            local groundArcher = Archer:new(23, 14, Factions.ENEMY)
            placeUnitAt(groundArcher, 23, 14, 0)
            local peasant = Peasant:new(20, 26)
            placeUnitAt(peasant, 20, 26, 0)
            local knight = Knight:new(20, 27, Factions.PLAYER)
            placeUnitAt(knight, 20, 27, 0)

            assert.equal(4, castle.archer:getElevationRangeBonus(groundArcher))
            assert.are.near(0.55, ArrowController:getRangedDamageMultiplier(23, 20, 0, 48), 0.001)
            assert.is_false(peasant:canClimb())
            assert.is_false(knight:canClimb())
            assert.is_true(castle.archer:canClimb())

            local _, finder = syncGridFromMap(40, savedNodes, 20)
            -- Ground peasant walks freely north through "auto" gate before enemies approach
            local peasantPath = findPathPoints(finder, 20, 26, 20, 15, peasant:getPathProfile(0))
            assert.is_not_nil(peasantPath)
            -- Enemy ground unit is blocked by "auto" gate even while open for player
            local enemyProbe = Spearman:new(20, 14, Factions.ENEMY)
            placeUnitAt(enemyProbe, 20, 14, 0)
            local enemyGatePath = findPathPoints(finder, 20, 14, 20, 26, enemyProbe:getPathProfile(0))
            assert.is_nil(enemyGatePath)
            assert.is_true(castle.gate:blocksEnemyGroundTraffic())
            assert.equal(castle.gate, WaveController:findNearestBreachTarget(enemyProbe, castle.keep))

            -- 2. Move enemy close (<= 3.5 tiles): gate slams shut & nudges mid-passage peasant safely out
            placeUnitAt(peasant, 20, 22, 0)
            placeUnitAt(enemyProbe, 20, 19, 0)
            DefenseController:update(0.1)
            assert.is_false(castle.gate.isOpen)
            assert.is_false(castle.bridge.isLowered)
            assert.is_true(peasant.gy >= 25 or peasant.gy <= 19)

            -- Archer can still cross layer=1 arch overpass while layer=0 gate below is closed!
            local _, closedFinder = syncGridFromMap(40, savedNodes)
            local overpassPath = findPathPoints(closedFinder, 19, 24, 23, 20, castle.archer:getPathProfile(0))
            assert.is_not_nil(overpassPath)
            local sawLayer1 = false
            for _, pt in ipairs(overpassPath) do
                if pt[3] == 1 then
                    sawLayer1 = true
                    break
                end
            end
            assert.is_true(sawLayer1)
            freeTestNodes(40, savedNodes)

            -- 3. Enemy Digger cannot sap StoneGate/SquareTower; fills blocking moat then undermines wall
            local digger = Digger:new(17, 16, Factions.ENEMY)
            placeUnitAt(digger, 17, 16, 0)
            local canSapGate, gateErr = digger:canUndermine(castle.gate)
            assert.is_false(canSapGate)
            assert.equal("unsappable_fortification", gateErr)
            local canSapTower, towerErr = digger:canUndermine(castle.squareTower)
            assert.is_false(canSapTower)
            assert.equal("unsappable_fortification", towerErr)

            -- Ground melee cannot hit archer on sheer 48-px wall
            local groundMelee = Maceman:new(23, 19, Factions.ENEMY)
            placeUnitAt(groundMelee, 23, 19, 0)
            assert.is_false(groundMelee:canMeleeReach(castle.archer))

            -- Moat blocks sapping west wall (17, 20) until filled
            local wallMoat = Moat:new(17, 19)
            local sapOk, sapErr = digger:orderUndermine(castle.westWalls[3])
            assert.is_false(sapOk)
            assert.equal("blocked_by_moat", sapErr)
            digger:fillMoat(wallMoat.gx, wallMoat.gy)

            local sapStartHp = castle.engineer.health
            assert.is_true(digger:orderUndermine(castle.westWalls[3]))
            placeUnitAt(digger, 17, 19, 0)
            digger:update(0.05) -- starts undermining animation at approach tile
            assert.equal("Undermining", digger.state)
            digger:update(Digger.static.SAP_DURATION + 0.1)
            -- Wall collapsed, mounted oil pot cascade-destroyed, and Engineer took fall damage!
            assert.is_true(castle.westWalls[3].toBeDeleted)
            assert.is_true(castle.pot.toBeDeleted)
            assert.is_true(castle.engineer.health < sapStartHp)

            -- 4. Enemy Ladderman places SiegeLadder (climber hit by oil & push-off); SiegeTower docks grounded
            local ladderman = Ladderman:new(24, 19, Factions.ENEMY)
            placeUnitAt(ladderman, 24, 19, 0)
            assert.is_true(ladderman:orderPlaceLadder(castle.eastWalls[2]))
            ladderman:update(Ladderman.static.PLACE_DURATION + 0.1)
            assert.is_false(ladderman.hasLadder)
            local ladder = DefenseController:getActiveBridgeAt(24, 19)
            assert.is_not_nil(ladder)

            -- Test push-off against climber on ladder + boiling oil climber eligibility
            local climber = Maceman:new(24, 19, Factions.ENEMY)
            placeUnitAt(climber, 24, 19, 0)
            local oilOnEastWall = BoilingOilPot:new(24, 20, Factions.PLAYER)
            assert.is_true(oilOnEastWall:canHitUnit(climber))
            assert.is_false(oilOnEastWall:canHitUnit(castle.archer))
            local climberStartHp = climber.health
            ladder:update(SiegeLadder.static.PUSH_OFF_DURATION + 0.1)
            assert.is_true(ladder.toBeDeleted)
            assert.is_true(climber.health < climberStartHp)

            -- Test SiegeTower docking without hull levitation & push-off immunity
            local tower = SiegeTower:new(25, 19, Factions.ENEMY, { preCrewed = true })
            placeUnitAt(tower, 25, 19, 0)
            assert.is_true(tower:dockToWall(castle.eastWalls[3]))
            assert.is_true(tower.docked)
            assert.equal(0, tower:getWalkingHeight())
            assert.equal(24, _G.state.map:getWalkingHeight(25, 19))
            assert.is_true(bit.band(_G.state.map:getTileAccess(25, 19), nodeFfi.ACCESS_CLIMB_BRIDGE) ~= 0)
            -- Even with player Archer adjacent on wall (25,20), SiegeTower stays docked
            placeUnitAt(castle.archer, 25, 20, 0)
            DefenseController:update(3.0)
            assert.is_true(tower.docked)

            -- 5. Boarded Maceman marches onto StoneGate roof, captures it, lowers drawbridge & opens gate
            local capturedEvents = 0
            local capHandle = _G.bus.on(Events.OnGateCaptured, function()
                capturedEvents = capturedEvents + 1
            end)
            placeUnitAt(castle.archer, 10, 22, 0) -- move defender off gate area
            placeUnitAt(climber, 20, 22, 1)
            DefenseController:update(4.1)
            _G.bus.off(Events.OnGateCaptured, capHandle)
            assert.equal(1, capturedEvents)
            assert.equal(Factions.ENEMY, castle.gate.capturedByFaction)
            assert.is_true(castle.gate.isOpen)
            assert.is_true(castle.bridge.isLowered)
            assert.equal(nodeFfi.ACCESS_ALL, _G.state.map:getTileAccess(20, 22))

            -- Keep a fresh SiegeLadder & queued Digger for step 6 persistence verification
            local savedLadder = SiegeLadder.static.place(23, 19, castle.eastWalls[1], Factions.ENEMY)
            assert.is_not_nil(savedLadder)
            local queuedDigger = Digger:new(12, 16, Factions.ENEMY)
            placeUnitAt(queuedDigger, 12, 16, 0)
            queuedDigger:orderDigMoat({ { gx = 12, gy = 17 }, { gx = 13, gy = 17 } })

            -- 6. Full State bitser serialize / deserialize round-trip
            local raw = _G.state:serialize()
            local blob = bitser.dumps(raw)
            local restoredData = bitser.loads(blob)

            _G.state:destroy()
            DefenseController:clear()
            _G.state = State:new()
            _G.state.Terrain:genTerrain(0, 0)
            _G.channel.mapUpdate:clear()
            _G.channel2.mapUpdate:clear()
            _G.state:deserialize(restoredData)

            local rMap = _G.state.map
            -- Overpass height & bridge access bits survived round-trip
            assert.equal(48, rMap:getOverpassHeight(20, 22))
            assert.equal(24, rMap:getWalkingHeight(25, 19))
            assert.is_true(bit.band(rMap:getTileAccess(25, 19), nodeFfi.ACCESS_CLIMB_BRIDGE) ~= 0)
            assert.equal(24, rMap:getWalkingHeight(23, 19))

            -- Verify restored Gatehouse, Drawbridge, SiegeLadder, docked SiegeTower, climber layer, & Digger queue
            local foundGate, foundBridge, foundLadder, foundTower, foundClimber, foundDigger
            for _, cx in pairs(_G.state.object) do
                for _, cy in pairs(cx or {}) do
                    for _, lx in pairs(cy or {}) do
                        for _, cell in pairs(lx or {}) do
                            for _, e in ipairs(cell or {}) do
                                if e and e.class then
                                    local cname = e.class.name
                                    if cname == "StoneGateSouth" then
                                        foundGate = e
                                    elseif cname == "DrawbridgeSouth" then
                                        foundBridge = e
                                    elseif cname == "SiegeLadder" then
                                        foundLadder = e
                                    elseif cname == "SiegeTower" then
                                        foundTower = e
                                    elseif cname == "Maceman" and e.elevationLayer == 1 then
                                        foundClimber = e
                                    elseif cname == "Digger" and e.currentTask and e.currentTask.kind == "dig_moat" then
                                        foundDigger = e
                                    end
                                end
                            end
                        end
                    end
                end
            end

            assert.is_not_nil(foundGate)
            assert.equal("max", foundGate.innerSide)
            assert.equal("auto", foundGate.gateMode)
            assert.equal(Factions.ENEMY, foundGate.capturedByFaction)

            assert.is_not_nil(foundBridge)
            assert.equal("auto", foundBridge.bridgeMode)
            assert.equal(3, #(foundBridge.underlyingMoatCoords or {}))

            assert.is_not_nil(foundLadder)
            assert.equal(23, foundLadder.gx)
            assert.equal(19, foundLadder.gy)

            assert.is_not_nil(foundTower)
            assert.is_true(foundTower.docked)
            assert.equal(25, foundTower.dockGX)
            assert.equal(19, foundTower.dockGY)

            assert.is_not_nil(foundClimber)
            assert.equal(1, foundClimber.elevationLayer)

            assert.is_not_nil(foundDigger)
            assert.equal("dig_moat", foundDigger.currentTask.kind)
        end)
    end)
end)
