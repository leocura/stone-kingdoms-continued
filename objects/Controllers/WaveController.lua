local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local Object = require("objects.Object")

local AI_INTERVAL = 1.0
local DEFAULT_AGGRO_RANGE = 8
local MAX_FLOODFILL_VISITED = 600

local KEEP_CLASS_NAMES = {
    "SaxonHall",
    "WoodenKeep",
    "Keep",
    "Fortress",
    "Stronghold",
}

local BLOCKING_STRUCTURE_NAMES = {
    StoneGate = true,
    StoneGateEast = true,
    StoneGateSouth = true,
    StoneGateBig = true,
    StoneGateBigEast = true,
    StoneGateBigSouth = true,
    StoneGateEastBig = true,
    StoneGateSouthBig = true,
    WoodenGate = true,
    WoodenGateEast = true,
    WoodenGateSouth = true,
    WoodenGateBig = true,
    WoodenGateBigEast = true,
    WoodenGateBigSouth = true,
    WoodenGateEastBig = true,
    WoodenGateSouthBig = true,
    WoodenWall = true,
    WalkableWoodenWall = true,
    StoneWall = true,
}

local TOWER_STRUCTURE_NAMES = {
    WoodenTower = true,
    WoodenPerimeterTower = true,
    WoodenDefenseTower = true,
    PerimeterTower = true,
    DefenseTower = true,
    RoundTower = true,
    SquareTower = true,
}

local UnitStats = require("objects.Combat.UnitStats")

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function nearestPointOnStructure(gx, gy, structure)
    local sx = structure.gx or 0
    local sy = structure.gy or 0
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    local tx = math.max(sx, math.min(gx, sx + w - 1))
    local ty = math.max(sy, math.min(gy, sy + l - 1))
    return tx, ty
end

local function distanceToStructure(gx, gy, structure)
    if not structure then
        return math.huge
    end
    local tx, ty = nearestPointOnStructure(gx, gy, structure)
    return distanceBetween(gx, gy, tx, ty)
end

local function structureCenter(structure)
    local sx = structure.gx or 0
    local sy = structure.gy or 0
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    return sx + (w - 1) * 0.5, sy + (l - 1) * 0.5
end

local function deepCopy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[deepCopy(k)] = deepCopy(v)
    end
    return copy
end

local function resolveStructureTarget(obj)
    local target = obj and obj.parent or obj
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    return target
end

local function isAliveDestructibleStructure(structure)
    if not structure or not structure.class then
        return false
    end
    if not structure.class.DESTRUCTIBLE then
        return false
    end
    if structure.toBeDeleted then
        return false
    end
    return (structure.health or 0) > 0
end

local function pointToSegmentDistance(px, py, x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    local lenSq = dx * dx + dy * dy
    if lenSq <= 0.0001 then
        return distanceBetween(px, py, x1, y1)
    end
    local t = ((px - x1) * dx + (py - y1) * dy) / lenSq
    t = math.max(0, math.min(1, t))
    local projX = x1 + t * dx
    local projY = y1 + t * dy
    return distanceBetween(px, py, projX, projY)
end

---@class WaveController
local WaveController = _G.class("WaveController")

function WaveController:initialize()
    self.waves = {}
    self.totalWaves = 0
    self.spawnedWavesCount = 0
    self.activeRaiders = {}
    self.aiTimer = 0
    self.stopped = false
    self.enabled = true
    self.lastMessage = nil
end

function WaveController:setWaves(waves)
    self.waves = {}
    self.activeRaiders = {}
    self.aiTimer = 0
    self.stopped = false
    self.lastMessage = nil
    if waves then
        for _, wave in ipairs(waves) do
            self.waves[#self.waves + 1] = deepCopy(wave)
        end
    end
    self.totalWaves = #self.waves
    self.spawnedWavesCount = 0
end

function WaveController:stop()
    self.stopped = true
end

function WaveController:resolveSpawnAnchor(spawnEdge)
    local mapW = (_G.state and _G.state.map and _G.state.map:getMapWidthInTiles()) or (_G.chunksWide * _G.chunkWidth)
    local mapH = (_G.state and _G.state.map and _G.state.map:getMapHeightInTiles()) or (_G.chunksHigh * _G.chunkHeight)
    if type(spawnEdge) == "table" then
        local gx = math.floor(spawnEdge.gx or spawnEdge[1] or math.floor(mapW / 2))
        local gy = math.floor(spawnEdge.gy or spawnEdge[2] or 2)
        return math.max(0, math.min(mapW - 1, gx)), math.max(0, math.min(mapH - 1, gy))
    end
    if spawnEdge == "south" then
        return math.floor(mapW / 2), math.max(0, mapH - 3)
    elseif spawnEdge == "east" then
        return math.max(0, mapW - 3), math.floor(mapH / 2)
    elseif spawnEdge == "west" then
        return math.min(2, mapW - 1), math.floor(mapH / 2)
    end
    -- Default: north edge
    return math.floor(mapW / 2), math.min(2, mapH - 1)
end

function WaveController:findWalkableSpawnCluster(anchorGX, anchorGY, count)
    count = math.max(1, count or 1)
    local map = _G.state and _G.state.map
    if not map then
        local fallback = {}
        for i = 1, count do
            fallback[i] = { gx = anchorGX, gy = anchorGY }
        end
        return fallback
    end

    local mapW = map:getMapWidthInTiles()
    local mapH = map:getMapHeightInTiles()
    local startX = math.max(0, math.min(mapW - 1, math.floor(anchorGX)))
    local startY = math.max(0, math.min(mapH - 1, math.floor(anchorGY)))

    local results = {}
    local queue = { { startX, startY } }
    local head = 1
    local visited = { [startX .. "," .. startY] = true }
    local visitedCount = 1
    local dirs = {
        { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
    }

    while head <= #queue and #results < count and visitedCount <= MAX_FLOODFILL_VISITED do
        local node = queue[head]
        head = head + 1
        local gx, gy = node[1], node[2]
        if map:getWalkable(gx, gy) == 0 then
            results[#results + 1] = { gx = gx, gy = gy }
        end
        if #results >= count then
            break
        end
        for _, d in ipairs(dirs) do
            local nx, ny = gx + d[1], gy + d[2]
            if nx >= 0 and nx < mapW and ny >= 0 and ny < mapH then
                local key = nx .. "," .. ny
                if not visited[key] then
                    visited[key] = true
                    visitedCount = visitedCount + 1
                    queue[#queue + 1] = { nx, ny }
                end
            end
        end
    end

    if #results == 0 then
        for i = 1, count do
            results[i] = { gx = startX, gy = startY }
        end
    elseif #results < count then
        local foundCount = #results
        for i = foundCount + 1, count do
            local src = results[((i - 1) % foundCount) + 1]
            results[i] = { gx = src.gx, gy = src.gy }
        end
    end

    return results
end

local ALLOWED_UNIT_TYPES = {
    AmbientCivilian = true,
    Archer = true,
    Armourer = true,
    Baker = true,
    Ballista = true,
    BatteringRam = true,
    Bear = true,
    Blacksmith = true,
    Brewer = true,
    Catapult = true,
    Chicken = true,
    Cow = true,
    Crossbowman = true,
    Crow = true,
    DairyFarmer = true,
    Deer = true,
    Digger = true,
    Dog = true,
    Drunkard = true,
    Engineer = true,
    Fletcher = true,
    Healer = true,
    HopsFarmer = true,
    Hunter = true,
    Innkeeper = true,
    Knight = true,
    Ladderman = true,
    Lord = true,
    Maceman = true,
    Mangonel = true,
    Miller = true,
    Miner = true,
    Monk = true,
    OrchardFarmer = true,
    Ox = true,
    OxHandler = true,
    Peasant = true,
    Pikeman = true,
    Pitcher = true,
    Poleturner = true,
    PortableShield = true,
    Priest = true,
    Rabbit = true,
    Seagull = true,
    SiegeEngine = true,
    SiegeTower = true,
    Soldier = true,
    Spearman = true,
    Stonemason = true,
    Swordsman = true,
    Tanner = true,
    TownBoy = true,
    TownGirl = true,
    TownLady = true,
    TownMan = true,
    TownMother = true,
    TownTrader = true,
    Trebuchet = true,
    WheatFarmer = true,
    Wolf = true,
    Woodcutter = true,
}

function WaveController.isValidUnitType(unitType)
    if type(unitType) ~= "string" or unitType == "" then
        return false
    end
    if not unitType:match("^[%a][%w_]*$") then
        return false
    end
    if ALLOWED_UNIT_TYPES[unitType] then
        return true
    end
    if love and love.filesystem and love.filesystem.getInfo then
        local info = love.filesystem.getInfo("objects/Units/" .. unitType .. ".lua")
        if info and info.type == "file" then
            return true
        end
    end
    return false
end

local function resolveUnitClass(unitType)
    if not WaveController.isValidUnitType(unitType) then
        return nil
    end
    local ok, mod = pcall(require, "objects.Units." .. unitType)
    if ok and mod then
        return mod
    end
    if _G.getClassByName then
        return _G.getClassByName(unitType)
    end
    return nil
end

function WaveController:spawnWave(wave)
    if not wave then
        return {}
    end
    local unitSpecs = wave.units or {}
    local totalUnits = 0
    for _, spec in ipairs(unitSpecs) do
        totalUnits = totalUnits + math.max(0, spec.count or 0)
    end
    if totalUnits == 0 then
        return {}
    end

    local anchorGX, anchorGY = self:resolveSpawnAnchor(wave.spawnEdge)
    local tiles = self:findWalkableSpawnCluster(anchorGX, anchorGY, totalUnits)
    local spawned = {}
    local tileIdx = 1

    for _, spec in ipairs(unitSpecs) do
        local cls = resolveUnitClass(spec.type)
        local count = math.max(0, spec.count or 0)
        if cls then
            local stats = UnitStats.get(spec.type)
            local isSiege = (cls.static and cls.static.IS_SIEGE) or (stats and stats.isSiege) or false
            for _ = 1, count do
                local tile = tiles[tileIdx] or tiles[#tiles]
                tileIdx = tileIdx + 1
                local unit
                if isSiege then
                    unit = cls:new(tile.gx, tile.gy, Factions.ENEMY, { preCrewed = true })
                    unit.isSiege = true
                else
                    unit = cls:new(tile.gx, tile.gy, Factions.ENEMY)
                end
                unit.faction = Factions.ENEMY
                if wave.lordId then
                    unit.lordProfileId = wave.lordId
                    local AILordProfiles = require("objects.Controllers.AILordProfiles")
                    local profile = AILordProfiles.getProfile(wave.lordId)
                    if profile and profile.palette and unit.usePallete then
                        unit.lordPalette = profile.palette
                        unit:usePallete(profile.palette, unit.class and unit.class.PALETTE_CLASS or nil)
                    end
                end
                if unit.setStance then
                    unit:setStance("aggressive")
                end
                self.activeRaiders[#self.activeRaiders + 1] = unit
                spawned[#spawned + 1] = unit
            end
        end
    end

    local message = wave.message or "A raiding party approaches!"
    self.lastMessage = message
    self.spawnedWavesCount = self.spawnedWavesCount + 1

    if _G.playSfx and _G.fx and _G.fx["battlehorn"] and spawned[1] then
        _G.playSfx(spawned[1], _G.fx["battlehorn"], true)
    end
    if _G.bus then
        _G.bus.emit(Events.OnWaveSpawned, wave, spawned, message)
    end
    print(message)
    return spawned
end

function WaveController:spawnRaid(options)
    local wave = options or {
        spawnEdge = "north",
        units = {
            { type = "Spearman", count = 3 },
            { type = "Archer", count = 2 },
        },
        message = "A raiding party approaches!",
    }
    return self:spawnWave(wave)
end

function WaveController:cleanupActiveRaiders()
    local alive = {}
    for _, raider in ipairs(self.activeRaiders) do
        if Factions.isAlive(raider) then
            alive[#alive + 1] = raider
        end
    end
    self.activeRaiders = alive
    return #self.activeRaiders
end

function WaveController:removeRaider(unit)
    if not unit then
        return false
    end
    for i = #self.activeRaiders, 1, -1 do
        if self.activeRaiders[i] == unit then
            table.remove(self.activeRaiders, i)
            return true
        end
    end
    return false
end

function WaveController:getActiveRaiderCount()
    return self:cleanupActiveRaiders()
end

function WaveController:allWavesCleared()
    self:cleanupActiveRaiders()
    return (not self.stopped)
        and (self.totalWaves > 0)
        and (#self.waves == 0)
        and (#self.activeRaiders == 0)
end

function WaveController:shouldTriggerWave(wave, gameTime, currentMonth, currentYear)
    if wave.triggerTime ~= nil then
        return gameTime >= wave.triggerTime
    end
    if wave.triggerYear ~= nil then
        if currentYear > wave.triggerYear then
            return true
        end
        if currentYear == wave.triggerYear then
            return currentMonth >= (wave.triggerMonth or 1)
        end
        return false
    end
    if wave.triggerMonth ~= nil then
        return currentMonth >= wave.triggerMonth
    end
    return false
end

function WaveController:findClosestPlayerSoldier(raider, maxRange)
    local candidates = _G.state and _G.state.combatants
    if not candidates then
        return nil
    end
    local radius = maxRange or raider.aggroRange or DEFAULT_AGGRO_RANGE
    local best = nil
    local bestDist = math.huge
    for _, obj in ipairs(candidates) do
        if obj ~= raider and obj.class and obj.class.name ~= "Lord"
            and obj.faction == Factions.PLAYER and Factions.isAlive(obj) then
            local dist = distanceBetween(raider.gx, raider.gy, obj.gx, obj.gy)
            if dist <= radius and dist < bestDist then
                best = obj
                bestDist = dist
            end
        end
    end
    return best
end

function WaveController:findPlayerLord()
    local candidates = _G.state and _G.state.combatants
    if not candidates then
        return nil
    end
    for _, obj in ipairs(candidates) do
        if obj.class and obj.class.name == "Lord"
            and obj.faction == Factions.PLAYER and Factions.isAlive(obj) then
            return obj
        end
    end
    return nil
end

function WaveController:findPlayerKeep()
    if _G.BuildingManager and _G.BuildingManager.getPlayerBuildings then
        for _, keepClass in ipairs(KEEP_CLASS_NAMES) do
            if not _G.BuildingManager.buildings or _G.BuildingManager.buildings[keepClass] then
                local keeps = _G.BuildingManager:getPlayerBuildings(keepClass)
                if keeps and keeps[1] then
                    return keeps[1]
                end
            end
        end
    end
    if _G.state and _G.state.keepX and _G.state.keepY
        and (_G.state.keepX ~= 0 or _G.state.keepY ~= 0) then
        return {
            gx = _G.state.keepX,
            gy = _G.state.keepY,
            class = { name = "Keep", WIDTH = 1, LENGTH = 1, DESTRUCTIBLE = false },
            isSyntheticKeep = true,
        }
    end
    return nil
end

function WaveController:findNearestDestructibleBuilding(raider)
    if not _G.BuildingManager or not _G.BuildingManager.getAllPlayerBuildings then
        return nil
    end
    local buildings = _G.BuildingManager:getAllPlayerBuildings()
    local best = nil
    local bestDist = math.huge
    for _, building in ipairs(buildings) do
        if isAliveDestructibleStructure(building) then
            local dist = distanceToStructure(raider.gx, raider.gy, building)
            if dist < bestDist then
                best = building
                bestDist = dist
            end
        end
    end
    return best
end

function WaveController:findBlockingStructure(raider, target)
    if not raider or not target then
        return nil
    end
    local sx, sy = math.floor(raider.gx), math.floor(raider.gy)
    local tx, ty = nearestPointOnStructure(sx, sy, target)
    local gx1, gy1 = math.floor(tx), math.floor(ty)

    -- 1. Walk along the line from raider to target checking world objects directly.
    local dx = gx1 - sx
    local dy = gy1 - sy
    local steps = math.max(math.abs(dx), math.abs(dy))
    local seen = {}
    if steps > 0 and _G.allObjectsFromSubclassAtGlobal then
        for i = 0, steps do
            local cx = math.floor(sx + (dx * i / steps) + 0.5)
            local cy = math.floor(sy + (dy * i / steps) + 0.5)
            local key = cx .. "," .. cy
            if not seen[key] then
                seen[key] = true
                local objs = _G.allObjectsFromSubclassAtGlobal(cx, cy, Object)
                if objs then
                    for _, obj in ipairs(objs) do
                        local struct = resolveStructureTarget(obj)
                        if struct and struct.class and BLOCKING_STRUCTURE_NAMES[struct.class.name]
                            and struct.isOpen ~= true
                            and isAliveDestructibleStructure(struct) then
                            return struct
                        end
                    end
                end
            end
        end
    end

    -- 2. Fallback: nearest blocking gate/wall registered in BuildingManager near the line.
    if _G.BuildingManager and _G.BuildingManager.getAllPlayerBuildings then
        local buildings = _G.BuildingManager:getAllPlayerBuildings()
        local best = nil
        local bestScore = math.huge
        for _, building in ipairs(buildings) do
            if building.class and BLOCKING_STRUCTURE_NAMES[building.class.name]
                and building.isOpen ~= true
                and isAliveDestructibleStructure(building) then
                local bx, by = structureCenter(building)
                local lineDist = pointToSegmentDistance(bx, by, sx, sy, gx1, gy1)
                local raiderDist = distanceToStructure(raider.gx, raider.gy, building)
                local score = lineDist * 2 + raiderDist
                if score < bestScore then
                    best = building
                    bestScore = score
                end
            end
        end
        return best
    end

    return nil
end

function WaveController:findNearestBreachTarget(raider, keep)
    if not raider then
        return nil
    end
    if keep then
        local onLine = self:findBlockingStructure(raider, keep)
        if onLine then
            return onLine
        end
    end
    if not _G.BuildingManager or not _G.BuildingManager.getAllPlayerBuildings then
        return nil
    end
    local buildings = _G.BuildingManager:getAllPlayerBuildings()
    local bestBlock, bestBlockDist = nil, math.huge
    local bestTower, bestTowerDist = nil, math.huge
    for _, building in ipairs(buildings) do
        if isAliveDestructibleStructure(building) then
            local name = building.class and building.class.name
            local dist = distanceToStructure(raider.gx, raider.gy, building)
            if name and BLOCKING_STRUCTURE_NAMES[name] and building.isOpen ~= true then
                if dist < bestBlockDist then
                    bestBlock = building
                    bestBlockDist = dist
                end
            elseif name and TOWER_STRUCTURE_NAMES[name] then
                if dist < bestTowerDist then
                    bestTower = building
                    bestTowerDist = dist
                end
            end
        end
    end
    return bestBlock or bestTower
end

function WaveController:isPathBlockedTo(raider, target)
    if raider.pathState == "No path" then
        return true
    end
    if not _G.finder or not _G.finder.getPath or not target then
        return false
    end
    local sx, sy = math.floor(raider.gx), math.floor(raider.gy)
    local tx, ty
    if raider.findAdjacentWalkableTile and not target.isSyntheticKeep then
        tx, ty = raider:findAdjacentWalkableTile(target)
    end
    if not tx or not ty then
        tx = math.floor(target.gx)
        ty = math.floor(target.gy)
    end
    local cached = _G.finder:getPath(sx, sy, tx, ty)
    return cached == 2
end

function WaveController:orderRaiderToTarget(raider, target, keep)
    if not target then
        return false
    end
    local blockedTarget = target
    if keep then
        blockedTarget = keep
    end

    local isKeep = target.isSyntheticKeep
        or (target.class and target.class.DESTRUCTIBLE == false)

    -- Immobile siege engines (e.g. Trebuchet/Mangonel) fire directly without pathfinding.
    if raider.isSiege and raider.isMobile == false then
        if not isKeep and raider.attackTarget then
            return raider:attackTarget(target)
        end
        local breach = self:findNearestBreachTarget(raider, keep)
            or self:findNearestDestructibleBuilding(raider)
        if breach and raider.attackTarget then
            return raider:attackTarget(breach)
        end
        if target and raider.attackTarget then
            return raider:attackTarget(target)
        end
        return false
    end

    if self:isPathBlockedTo(raider, target) then
        local blocker = self:findBlockingStructure(raider, blockedTarget)
            or self:findBlockingStructure(raider, target)
        if blocker and raider.attackTarget then
            return raider:attackTarget(blocker)
        end
        if isKeep then
            local fallbackBuilding = self:findNearestDestructibleBuilding(raider)
            if fallbackBuilding and raider.attackTarget then
                return raider:attackTarget(fallbackBuilding)
            end
            return false
        end
    end

    if isKeep then
        local dist = distanceToStructure(raider.gx, raider.gy, target)
        if dist <= 2.0 then
            local fallbackBuilding = self:findNearestDestructibleBuilding(raider)
            if fallbackBuilding and raider.attackTarget then
                return raider:attackTarget(fallbackBuilding)
            end
            return false
        end
        local tx, ty
        if raider.findAdjacentWalkableTile then
            tx, ty = raider:findAdjacentWalkableTile(target)
        end
        if tx and ty and raider.requestPath then
            local requested = raider:requestPath(tx, ty)
            if requested == false then
                local blocker = self:findBlockingStructure(raider, target)
                if blocker and raider.attackTarget then
                    return raider:attackTarget(blocker)
                end
            else
                raider.attackMoveDestination = { gx = tx, gy = ty }
                raider.state = "Attack moving"
                return true
            end
        else
            local blocker = self:findBlockingStructure(raider, target)
            if blocker and raider.attackTarget then
                return raider:attackTarget(blocker)
            end
        end
        return false
    end

    if raider.attackTarget then
        return raider:attackTarget(target)
    end
    return false
end

function WaveController:selectRaiderTarget(raider)
    if raider and raider.isSiege then
        if raider.canAttack == false then
            return nil, nil
        end
        local keep = self:findPlayerKeep()
        local breach = self:findNearestBreachTarget(raider, keep)
        if breach then
            return breach, "breach"
        end
        local building = self:findNearestDestructibleBuilding(raider)
        if building then
            return building, "building"
        end
        local soldier = self:findClosestPlayerSoldier(raider, raider.aggroRange or DEFAULT_AGGRO_RANGE)
        if soldier then
            return soldier, "soldier"
        end
        local lord = self:findPlayerLord()
        if lord then
            return lord, "lord"
        end
        if keep then
            return keep, "keep"
        end
        return nil, nil
    end

    local soldier = self:findClosestPlayerSoldier(raider, raider.aggroRange or DEFAULT_AGGRO_RANGE)
    if soldier then
        return soldier, "soldier"
    end
    local lord = self:findPlayerLord()
    if lord then
        return lord, "lord"
    end
    local keep = self:findPlayerKeep()
    if keep then
        return keep, "keep"
    end
    local building = self:findNearestDestructibleBuilding(raider)
    if building then
        return building, "building"
    end
    return nil, nil
end

function WaveController:updateRaiderAI()
    self:cleanupActiveRaiders()
    if self.stopped then
        return
    end
    local keep = self:findPlayerKeep()
    for _, raider in ipairs(self.activeRaiders) do
        if raider.isSiege and raider.canAttack == false then
            -- Escort units like PortableShield follow advancing siege/infantry instead of attacking.
            local anchor = nil
            local bestDist = math.huge
            for _, ally in ipairs(self.activeRaiders) do
                if ally ~= raider and ally.canAttack ~= false and Factions.isAlive(ally) then
                    local d = distanceBetween(raider.gx, raider.gy, ally.gx, ally.gy)
                    if d < bestDist then
                        bestDist = d
                        anchor = ally
                    end
                end
            end
            if anchor and bestDist > 2.5 and raider.requestPath then
                local tx, ty = math.floor(anchor.gx), math.floor(anchor.gy)
                local alreadyTargeting = raider.pathState == "Waiting for path"
                    or (raider.endx and raider.endy and distanceBetween(raider.endx, raider.endy, tx, ty) <= 1.5 and raider.pathState == "Found")
                if not alreadyTargeting then
                    raider:requestPath(tx, ty)
                end
            end
        elseif raider.state == "Attacking" and raider.target and raider.isValidTarget
            and raider:isValidTarget(raider.target) then
            if raider.pathState == "No path" then
                local blocker = self:findBlockingStructure(raider, keep or raider.target)
                if blocker and blocker ~= raider.target and raider.attackTarget then
                    raider:attackTarget(blocker)
                end
            end
        else
            local target, kind = self:selectRaiderTarget(raider)
            if target then
                local blockRef = (kind == "keep" and target) or keep or target
                self:orderRaiderToTarget(raider, target, blockRef)
            end
        end
    end
end

function WaveController:update(dt)
    if self.stopped or not self.enabled then
        return
    end
    dt = dt or _G.dt or 0
    local gameTime = (_G.state and _G.state.gameTime) or 0
    local currentMonth = (_G.TimeController and _G.TimeController.month) or 1
    local currentYear = (_G.TimeController and _G.TimeController:getCurrentYear()) or 1000

    local dueWaves = {}
    local remainingWaves = {}
    for _, wave in ipairs(self.waves) do
        if self:shouldTriggerWave(wave, gameTime, currentMonth, currentYear) then
            dueWaves[#dueWaves + 1] = wave
        else
            remainingWaves[#remainingWaves + 1] = wave
        end
    end
    self.waves = remainingWaves
    for _, wave in ipairs(dueWaves) do
        self:spawnWave(wave)
    end

    self:cleanupActiveRaiders()
    self.aiTimer = (self.aiTimer or 0) + dt
    if self.aiTimer >= AI_INTERVAL then
        self.aiTimer = self.aiTimer - AI_INTERVAL
        self:updateRaiderAI()
    end

    if _G.MissionController and _G.MissionController.winOnAllWavesCleared and self:allWavesCleared() then
        if _G.MissionController.Display then
            _G.MissionController:Display()
        end
    end
end

function WaveController:serialize()
    self:cleanupActiveRaiders()
    local raiderRefs = {}
    if _G.state and _G.state.serializeObject then
        for _, raider in ipairs(self.activeRaiders) do
            raiderRefs[#raiderRefs + 1] = _G.state:serializeObject(raider)
        end
    end
    return {
        waves = deepCopy(self.waves),
        totalWaves = self.totalWaves,
        spawnedWavesCount = self.spawnedWavesCount,
        aiTimer = self.aiTimer,
        stopped = self.stopped,
        enabled = self.enabled,
        lastMessage = self.lastMessage,
        activeRaiders = raiderRefs,
    }
end

function WaveController:deserialize(data)
    if not data then
        self:initialize()
        return
    end
    self.waves = deepCopy(data.waves or {})
    self.totalWaves = data.totalWaves or #self.waves
    self.spawnedWavesCount = data.spawnedWavesCount or 0
    self.aiTimer = data.aiTimer or 0
    self.stopped = data.stopped == true
    self.enabled = data.enabled ~= false
    self.lastMessage = data.lastMessage
    self.activeRaiders = {}
    if data.activeRaiders and _G.state and _G.state.rawObjectIds and _G.state.dereferenceObject then
        for _, ref in ipairs(data.activeRaiders) do
            local raider = _G.state:dereferenceObject(ref)
            if raider and Factions.isAlive(raider) then
                self.activeRaiders[#self.activeRaiders + 1] = raider
            end
        end
    end
end

local instance = WaveController:new()

_G.bus.on(Events.OnUnitKilled, function(victim)
    instance:removeRaider(victim)
end)

return instance
