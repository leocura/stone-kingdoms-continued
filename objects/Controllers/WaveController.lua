local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local Object = require("objects.Object")

local AI_INTERVAL = 1.0
local DEFAULT_AGGRO_RANGE = 8
local MAX_FLOODFILL_VISITED = 600
local MONTH_SECONDS = 30.0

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

local ASSAULT_INFANTRY_NAMES = {
    Spearman = true,
    Maceman = true,
    Swordsman = true,
    Pikeman = true,
}

local WALL_BRIDGE_MAX_DIST = 18
local RAMPART_DEFENDER_RANGE = 12
local MAX_RAMPART_BFS_VISITED = 200
local ELEVATED_MIN_HEIGHT = 24
local MAX_STEP_HEIGHT = 28

local function getDefenseController()
    if _G.DefenseController then
        return _G.DefenseController
    end
    local ok, dc = pcall(require, "objects.Controllers.DefenseController")
    if ok then
        _G.DefenseController = dc
        return dc
    end
    return nil
end

local function getSiegeLadderClass()
    local ok, cls = pcall(require, "objects.Structures.SiegeLadder")
    if ok then
        return cls
    end
    return nil
end

local function rectChebyshevDistance(ax, ay, aw, al, bx, by, bw, bl)
    local ax2, ay2 = ax + aw - 1, ay + al - 1
    local bx2, by2 = bx + bw - 1, by + bl - 1
    local dx = math.max(0, bx - ax2, ax - bx2)
    local dy = math.max(0, by - ay2, ay - by2)
    return math.max(dx, dy)
end

local function isUnitInsideStructureFootprint(unit, structure)
    if not unit or not structure or structure.gx == nil or structure.gy == nil then
        return false
    end
    local tx, ty
    if unit.getTileCoords then
        tx, ty = unit:getTileCoords()
    else
        tx, ty = math.floor(unit.gx or 0), math.floor(unit.gy or 0)
    end
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    return tx >= structure.gx and tx < structure.gx + w
        and ty >= structure.gy and ty < structure.gy + l
end

local function isTargetUnreachable(unit, target)
    local cache = unit and unit.unreachableTargets
    if not cache or not target then
        return false
    end
    local expiry = cache[target]
    if not expiry then
        return false
    end
    local now = (_G.state and _G.state.gameTime) or 0
    return expiry > now
end

local UnitStats = require("objects.Combat.UnitStats")
local AILordProfiles = require("objects.Controllers.AILordProfiles")

local ENDLESS_INTENSITIES = {
    light = { graceSeconds = 240, intervalSeconds = 180, unitScale = 0.85, maxUnits = 14, siegeStartWave = 4 },
    standard = { graceSeconds = 150, intervalSeconds = 120, unitScale = 1.00, maxUnits = 20, siegeStartWave = 3 },
    relentless = { graceSeconds = 90, intervalSeconds = 75, unitScale = 1.25, maxUnits = 28, siegeStartWave = 2 },
}

local ENDLESS_PROFILE_ORDER = {
    "baron_rickard",
    "lady_seraphina",
    "duke_aldric",
    "lord_malcor",
}

local VALID_ENDLESS_LORDS = {
    baron_rickard = true,
    lady_seraphina = true,
    duke_aldric = true,
    lord_malcor = true,
    rotating = true,
}

local CARDINAL_EDGES = { "north", "east", "south", "west" }
local EDGE_TO_INDEX = { north = 1, east = 2, south = 3, west = 4 }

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

local function structureBlocksEnemyGroundTraffic(structure)
    if not structure then
        return false
    end
    if structure.blocksEnemyGroundTraffic then
        return structure:blocksEnemyGroundTraffic()
    end
    return structure.isOpen ~= true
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

local function buildApproachingInfo(controller, wave, eta)
    local anchorGX, anchorGY = controller:resolveSpawnAnchor(wave.spawnEdge)
    return {
        direction = controller:describeSpawnDirection(wave.spawnEdge),
        anchorGX = anchorGX,
        anchorGY = anchorGY,
        lordId = wave.lordId,
        leadSeconds = eta,
        waveIndex = wave.waveIndex,
        totalWaves = controller.totalWaves,
        message = wave.scoutMessage or wave.message,
    }
end

---@class WaveController
local WaveController = _G.class("WaveController")
WaveController.static.SCOUT_LEAD_TIME = 25.0
WaveController.static.ENDLESS_INTENSITIES = ENDLESS_INTENSITIES

function WaveController:initialize()
    self.waves = {}
    self.totalWaves = 0
    self.spawnedWavesCount = 0
    self.activeRaiders = {}
    self.aiTimer = 0
    self.stopped = false
    self.enabled = true
    self.lastMessage = nil
    self.missionElapsed = 0
    self.baseGameTime = (_G.state and _G.state.gameTime) or 0
    self.awaitingPlacement = (_G.BuildController and _G.BuildController.start) == true
    self.approachingInfo = nil
    self.lastSpawnedInfo = nil
    self.endlessConfig = nil
end

function WaveController:setWaves(waves)
    self.waves = {}
    self.activeRaiders = {}
    self.aiTimer = 0
    self.stopped = false
    self.lastMessage = nil
    self.missionElapsed = 0
    self.baseGameTime = (_G.state and _G.state.gameTime) or 0
    self.awaitingPlacement = (_G.BuildController and _G.BuildController.start) == true
    self.approachingInfo = nil
    self.lastSpawnedInfo = nil
    self.endlessConfig = nil
    if waves then
        for i, wave in ipairs(waves) do
            local copy = deepCopy(wave)
            if copy.waveIndex == nil then
                copy.waveIndex = i
            end
            self.waves[#self.waves + 1] = copy
        end
    end
    self.totalWaves = #self.waves
    self.spawnedWavesCount = 0
end

---Configures endless Freebuild Raider wave generation (or disables it if peaceful/disabled).
---@param config table|nil
---@return boolean
function WaveController:configureEndlessRaids(config)
    if type(config) ~= "table" or not config.enabled or config.lordMode == "peaceful" then
        self.endlessConfig = nil
        return false
    end
    local lordMode = config.lordMode
    if type(lordMode) ~= "string" or not VALID_ENDLESS_LORDS[lordMode] then
        self.endlessConfig = nil
        return false
    end
    local intensity = ENDLESS_INTENSITIES[config.intensity] and config.intensity or "standard"

    self.waves = {}
    self.activeRaiders = {}
    self.aiTimer = 0
    self.stopped = false
    self.enabled = true
    self.lastMessage = nil
    self.missionElapsed = 0
    self.baseGameTime = (_G.state and _G.state.gameTime) or 0
    self.awaitingPlacement = (_G.BuildController and _G.BuildController.start) == true
    self.approachingInfo = nil
    self.lastSpawnedInfo = nil
    self.totalWaves = 0
    self.spawnedWavesCount = 0

    self.endlessConfig = {
        enabled = true,
        lordMode = lordMode,
        intensity = intensity,
        generatedCount = 0,
        lastTriggerTime = 0,
    }
    self:enqueueNextEndlessWave()
    return true
end

---Synthesizes a deterministic, pathfinding-safe endless wave for the given wave number.
---@param waveNumber number
---@param configOverride? table
---@return table
function WaveController:buildEndlessWave(waveNumber, configOverride)
    local cfg = configOverride or self.endlessConfig or { lordMode = "rotating", intensity = "standard" }
    local num = math.max(1, math.floor(tonumber(waveNumber) or 1))
    local intensityKey = ENDLESS_INTENSITIES[cfg.intensity] and cfg.intensity or "standard"
    local preset = ENDLESS_INTENSITIES[intensityKey]

    local lordMode = cfg.lordMode or "rotating"
    local lordId
    if lordMode == "rotating" then
        lordId = ENDLESS_PROFILE_ORDER[((num - 1) % #ENDLESS_PROFILE_ORDER) + 1]
    else
        lordId = VALID_ENDLESS_LORDS[lordMode] and lordMode or ENDLESS_PROFILE_ORDER[1]
    end
    local profile = AILordProfiles.getProfile(lordId) or AILordProfiles.getDefaultProfile()
    lordId = profile.id

    local preferred = (profile.waveTemplate and profile.waveTemplate.spawnEdge) or "north"
    local baseIdx = EDGE_TO_INDEX[string.lower(tostring(preferred))] or 1
    local edgeStep = (lordMode == "rotating") and math.floor((num - 1) / #ENDLESS_PROFILE_ORDER) or (num - 1)
    local spawnEdge = CARDINAL_EDGES[((baseIdx - 1 + edgeStep) % 4) + 1]

    local scaleFactor = (1 + 0.18 * (num - 1)) * preset.unitScale
    local maxUnits = math.min(28, preset.maxUnits)
    local maxSiege = 0
    if num >= preset.siegeStartWave then
        if num < 5 then
            maxSiege = 1
        elseif num <= 8 then
            maxSiege = 2
        else
            maxSiege = 3
        end
    end

    local templateUnits = (profile.waveTemplate and profile.waveTemplate.units)
        or { { type = "Spearman", count = 3 }, { type = "Archer", count = 2 } }
    local nonSiege = {}
    local siege = {}
    local siegeTotal = 0
    local nonSiegeTotal = 0

    for _, spec in ipairs(templateUnits) do
        local uType = spec.type
        local baseCount = math.max(1, tonumber(spec.count) or 1)
        local stats = UnitStats.get(uType)
        local isSiege = (stats and stats.isSiege == true) or false
        if isSiege then
            if maxSiege > 0 and siegeTotal < maxSiege then
                local scaled = math.max(1, math.floor(baseCount * scaleFactor + 0.5))
                local allowed = math.min(scaled, maxSiege - siegeTotal)
                if allowed > 0 then
                    siege[#siege + 1] = { type = uType, count = allowed }
                    siegeTotal = siegeTotal + allowed
                end
            end
        else
            local scaled = math.max(1, math.floor(baseCount * scaleFactor + 0.5))
            nonSiege[#nonSiege + 1] = { type = uType, count = scaled }
            nonSiegeTotal = nonSiegeTotal + scaled
        end
    end

    local escalationUnits = profile.escalationUnits or {}
    for _, spec in ipairs(escalationUnits) do
        local uType = spec.type
        local minWave = math.max(2, tonumber(spec.minWave) or 2)
        if uType and WaveController.isValidUnitType(uType) then
            local stats = UnitStats.get(uType)
            local isSiege = (spec.isSiege == true) or (stats and stats.isSiege == true) or false
            local baseCount = math.max(1, tonumber(spec.count) or 1)
            if isSiege then
                local siegeMinWave = math.max(preset.siegeStartWave, minWave)
                if maxSiege > 0 and num >= siegeMinWave then
                    if siegeTotal < maxSiege then
                        local allowed = math.min(baseCount, maxSiege - siegeTotal)
                        siege[#siege + 1] = { type = uType, count = allowed }
                        siegeTotal = siegeTotal + allowed
                    elseif maxSiege == 1 and #siege > 0
                        and (num == siegeMinWave or (num % 2 == 1)) then
                        siege[1] = { type = uType, count = 1 }
                    elseif maxSiege >= 2 and #siege > 0 and siege[#siege].count > 1 then
                        siege[#siege].count = siege[#siege].count - 1
                        siege[#siege + 1] = { type = uType, count = 1 }
                    end
                end
            elseif num >= minWave then
                local scaled = math.max(1, math.floor(baseCount * scaleFactor + 0.5))
                if spec.maxCount then
                    scaled = math.min(scaled, math.max(1, tonumber(spec.maxCount) or scaled))
                end
                nonSiege[#nonSiege + 1] = { type = uType, count = scaled }
                nonSiegeTotal = nonSiegeTotal + scaled
            end
        end
    end

    local nonSiegeBudget = math.max(0, maxUnits - siegeTotal)
    if nonSiegeTotal > nonSiegeBudget and #nonSiege > 0 then
        local ratio = nonSiegeBudget / nonSiegeTotal
        local allocated = 0
        local remainders = {}
        for i, entry in ipairs(nonSiege) do
            local exact = entry.count * ratio
            local floored = (nonSiegeBudget >= #nonSiege) and math.max(1, math.floor(exact)) or math.floor(exact)
            remainders[i] = { index = i, frac = exact - math.floor(exact) }
            entry.count = floored
            allocated = allocated + floored
        end
        if allocated < nonSiegeBudget then
            table.sort(remainders, function(a, b)
                if a.frac ~= b.frac then
                    return a.frac > b.frac
                end
                return a.index < b.index
            end)
            local rem = nonSiegeBudget - allocated
            local rIdx = 1
            while rem > 0 and #remainders > 0 do
                local target = nonSiege[remainders[rIdx].index]
                target.count = target.count + 1
                rem = rem - 1
                rIdx = (rIdx % #remainders) + 1
            end
        elseif allocated > nonSiegeBudget then
            local excess = allocated - nonSiegeBudget
            while excess > 0 do
                local trimmed = false
                for i = #nonSiege, 1, -1 do
                    if nonSiege[i].count > 1 and excess > 0 then
                        nonSiege[i].count = nonSiege[i].count - 1
                        excess = excess - 1
                        trimmed = true
                    end
                end
                if not trimmed then
                    for i = #nonSiege, 1, -1 do
                        if nonSiege[i].count > 0 and excess > 0 then
                            nonSiege[i].count = nonSiege[i].count - 1
                            excess = excess - 1
                        end
                    end
                    break
                end
            end
        end
    end

    local units = {}
    for _, entry in ipairs(nonSiege) do
        if entry.count > 0 then
            units[#units + 1] = entry
        end
    end
    for _, entry in ipairs(siege) do
        if entry.count > 0 then
            units[#units + 1] = entry
        end
    end

    local triggerTime
    if num == 1 then
        triggerTime = preset.graceSeconds
    elseif self.endlessConfig and self.endlessConfig.lastTriggerTime and self.endlessConfig.lastTriggerTime > 0 then
        triggerTime = self.endlessConfig.lastTriggerTime + preset.intervalSeconds
    else
        triggerTime = preset.graceSeconds + (num - 1) * preset.intervalSeconds
    end

    local dirTitle = spawnEdge:sub(1, 1):upper() .. spawnEdge:sub(2)
    return {
        waveIndex = num,
        triggerTime = triggerTime,
        spawnEdge = spawnEdge,
        lordId = lordId,
        units = units,
        scoutMessage = string.format("Scouts report %s's raiders marching from the %s!", profile.name, dirTitle),
        message = string.format("Wave #%d: %s attacks from the %s!", num, profile.name, dirTitle),
    }
end

---Appends the next endless wave to the queue and advances endless wave tracking.
---@return table|nil
function WaveController:enqueueNextEndlessWave()
    if not self.endlessConfig or not self.endlessConfig.enabled then
        return nil
    end
    local nextNumber = (self.endlessConfig.generatedCount or 0) + 1
    local wave = self:buildEndlessWave(nextNumber)
    self.endlessConfig.generatedCount = nextNumber
    self.endlessConfig.lastTriggerTime = wave.triggerTime
    wave.waveIndex = nextNumber
    self.waves[#self.waves + 1] = wave
    self.totalWaves = math.max(self.totalWaves or 0, nextNumber)
    return wave
end

function WaveController:stop()
    self.stopped = true
end

function WaveController:describeSpawnDirection(spawnEdge)
    if type(spawnEdge) == "string" then
        local lower = string.lower(spawnEdge)
        if lower == "north" or lower == "south" or lower == "east" or lower == "west" then
            return lower
        end
        return "north"
    end
    if type(spawnEdge) == "table" then
        local gx = tonumber(spawnEdge.gx or spawnEdge[1])
        local gy = tonumber(spawnEdge.gy or spawnEdge[2])
        if gx == nil or gy == nil then
            return "north"
        end
        local mapW = (_G.state and _G.state.map and _G.state.map:getMapWidthInTiles())
            or (_G.chunksWide * _G.chunkWidth)
        local mapH = (_G.state and _G.state.map and _G.state.map:getMapHeightInTiles())
            or (_G.chunksHigh * _G.chunkHeight)
        mapW = math.max(1, mapW or 1)
        mapH = math.max(1, mapH or 1)
        local maxX = math.max(1, mapW - 1)
        local maxY = math.max(1, mapH - 1)
        local cx = math.max(0, math.min(maxX, gx))
        local cy = math.max(0, math.min(maxY, gy))
        local northDist = cy / maxY
        local southDist = (maxY - cy) / maxY
        local westDist = cx / maxX
        local eastDist = (maxX - cx) / maxX
        local bestDir = "north"
        local bestDist = northDist
        if southDist < bestDist then
            bestDir = "south"
            bestDist = southDist
        end
        if eastDist < bestDist then
            bestDir = "east"
            bestDist = eastDist
        end
        if westDist < bestDist then
            bestDir = "west"
        end
        return bestDir
    end
    return "north"
end

function WaveController:getEffectiveTime()
    local rawGameTime = (_G.state and _G.state.gameTime) or 0
    local gameTimeDelta = math.max(0, rawGameTime - (self.baseGameTime or 0))
    return math.max(self.missionElapsed or 0, gameTimeDelta)
end

function WaveController:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)
    if not wave then
        return nil
    end
    local t = effectiveTime ~= nil and effectiveTime or self:getEffectiveTime()
    if wave.triggerTime ~= nil then
        return math.max(0, wave.triggerTime - t)
    end
    if wave.triggerYear ~= nil or wave.triggerMonth ~= nil then
        local curMonth = currentMonth or (_G.TimeController and _G.TimeController.month) or 1
        local curYear = currentYear
            or (_G.TimeController and _G.TimeController.getCurrentYear and _G.TimeController:getCurrentYear())
            or (_G.TimeController and _G.TimeController.year)
            or 1000
        local mTimer = monthTimer ~= nil and monthTimer
            or (_G.TimeController and _G.TimeController.timer)
            or 0
        local targetYear = wave.triggerYear ~= nil and wave.triggerYear or curYear
        local targetMonth = wave.triggerMonth ~= nil and wave.triggerMonth or 1
        local monthsDiff = (targetYear - curYear) * 12 + (targetMonth - curMonth)
        return math.max(0, monthsDiff * MONTH_SECONDS - mTimer)
    end
    return nil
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

    if self.approachingInfo and self.approachingInfo.waveIndex == wave.waveIndex then
        self.approachingInfo = nil
    end
    self.lastSpawnedInfo = {
        direction = self:describeSpawnDirection(wave.spawnEdge),
        anchorGX = anchorGX,
        anchorGY = anchorGY,
        lordId = wave.lordId,
        waveIndex = self.spawnedWavesCount,
        totalWaves = self.totalWaves,
        message = message,
        spawnedAtElapsed = self.missionElapsed or 0,
    }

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
    if self.endlessConfig and self.endlessConfig.enabled then
        return false
    end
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
                            and structureBlocksEnemyGroundTraffic(struct)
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
                and structureBlocksEnemyGroundTraffic(building)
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
            if name and BLOCKING_STRUCTURE_NAMES[name] and structureBlocksEnemyGroundTraffic(building) then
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
    local profile = raider.getPathProfile and raider:getPathProfile(0) or nil
    local cached = _G.finder:getPath(sx, sy, tx, ty, profile)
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

function WaveController:findBestWallForScaling(raider, keep)
    if not raider or not _G.BuildingManager or not _G.BuildingManager.getAllPlayerBuildings then
        return nil
    end
    local SiegeLadder = getSiegeLadderClass()
    if not SiegeLadder then
        return nil
    end
    local buildings = _G.BuildingManager:getAllPlayerBuildings()
    local dc = getDefenseController()

    local elevatedArchers = {}
    local combatants = _G.state and _G.state.combatants
    if combatants then
        for i = 1, #combatants do
            local u = combatants[i]
            if Factions.isAlive(u) and u.faction == Factions.PLAYER and u.isRanged
                and u.getWalkingHeight and (u:getWalkingHeight() or 0) >= ELEVATED_MIN_HEIGHT then
                elevatedArchers[#elevatedArchers + 1] = u
            end
        end
    end

    local gatehouses = {}
    if dc and dc.gatehouses then
        for gate in pairs(dc.gatehouses) do
            if gate and not gate.toBeDeleted and (gate.health or 0) > 0 then
                gatehouses[#gatehouses + 1] = gate
            end
        end
    end

    local bridgedWalls = {}
    if dc and dc.siegeLadders then
        for ladder in pairs(dc.siegeLadders) do
            if ladder and not ladder.toBeDeleted and ladder.isBridgeActive ~= false
                and (ladder.health or 0) > 0 and ladder.wallGX ~= nil and ladder.wallGY ~= nil then
                bridgedWalls[ladder.wallGX .. "," .. ladder.wallGY] = true
            end
        end
    end
    if dc and dc.dockedSiegeTowers then
        for tower in pairs(dc.dockedSiegeTowers) do
            if tower and not tower.toBeDeleted and not tower.isDead and (tower.health or 0) > 0
                and tower.docked and tower.dockedWallGX ~= nil and tower.dockedWallGY ~= nil then
                bridgedWalls[tower.dockedWallGX .. "," .. tower.dockedWallGY] = true
            end
        end
    end

    local kx, ky
    if keep then
        kx, ky = nearestPointOnStructure(raider.gx, raider.gy, keep)
    end

    local bestWall, bestPX, bestPY = nil, nil, nil
    local bestScore = math.huge
    for _, building in ipairs(buildings) do
        if SiegeLadder.static.isClimbableWall(building) then
            local px, py = SiegeLadder.static.findValidTileForWall(building, raider.gx, raider.gy)
            if px and py then
                local score = distanceBetween(raider.gx, raider.gy, px, py)
                if kx and ky then
                    score = score + pointToSegmentDistance(building.gx, building.gy, raider.gx, raider.gy, kx, ky) * 0.6
                end
                for i = 1, #elevatedArchers do
                    if distanceBetween(elevatedArchers[i].gx, elevatedArchers[i].gy, building.gx, building.gy) <= 2.5 then
                        score = score - 4.0
                        break
                    end
                end
                for i = 1, #gatehouses do
                    local g = gatehouses[i]
                    local gw = (g.class and g.class.WIDTH) or 5
                    local gl = (g.class and g.class.LENGTH) or 5
                    if rectChebyshevDistance(building.gx, building.gy, 1, 1, g.gx, g.gy, gw, gl) <= 2 then
                        score = score - 3.0
                        break
                    end
                end
                if bridgedWalls[building.gx .. "," .. building.gy] then
                    score = score + 6.0
                end
                if score < bestScore then
                    bestScore = score
                    bestWall = building
                    bestPX = px
                    bestPY = py
                end
            end
        end
    end
    return bestWall, bestPX, bestPY
end

function WaveController:findBlockingMoat(raider, keep)
    if not raider then
        return nil
    end
    local dc = getDefenseController()
    if not dc or not dc.moats then
        return nil
    end

    local forts = {}
    local seenFort = {}
    local function addFort(f)
        if f and not seenFort[f] and not f.toBeDeleted and (f.health or 0) > 0 and f.class then
            local cname = f.class.name
            if BLOCKING_STRUCTURE_NAMES[cname] or cname == "PerimeterTower"
                or cname == "WoodenPerimeterTower" or cname == "WoodenTower" then
                seenFort[f] = true
                forts[#forts + 1] = f
            end
        end
    end
    if _G.BuildingManager and _G.BuildingManager.getAllPlayerBuildings then
        for _, b in ipairs(_G.BuildingManager:getAllPlayerBuildings()) do
            addFort(b)
        end
    end
    if dc.gatehouses then
        for g in pairs(dc.gatehouses) do
            addFort(g)
        end
    end

    local rx, ry = raider.gx, raider.gy
    local kx, ky
    if keep then
        kx, ky = nearestPointOnStructure(rx, ry, keep)
    end

    local bestMoat = nil
    local bestScore = math.huge
    for _, moat in pairs(dc.moats) do
        if moat and not moat.toBeDeleted and (moat.health or 1) > 0 and not moat.filled then
            local canReach = true
            if raider.findAdjacentTileForMoatWork then
                local ax, ay = raider:findAdjacentTileForMoatWork(moat.gx, moat.gy)
                canReach = (ax ~= nil and ay ~= nil)
            end
            if canReach then
                local dist = distanceBetween(rx, ry, moat.gx, moat.gy)
                local onCorridor = (kx and ky)
                    and pointToSegmentDistance(moat.gx, moat.gy, rx, ry, kx, ky) <= 3.5
                    or false
                local blocksFort = false
                for i = 1, #forts do
                    local f = forts[i]
                    local fw = (f.class and f.class.WIDTH) or 1
                    local fl = (f.class and f.class.LENGTH) or 1
                    if rectChebyshevDistance(moat.gx, moat.gy, 1, 1, f.gx, f.gy, fw, fl) <= 1 then
                        local fortDist = distanceToStructure(rx, ry, f)
                        if not keep or onCorridor or dist <= fortDist + 1.5 then
                            blocksFort = true
                            break
                        end
                    end
                end
                if onCorridor or blocksFort then
                    local score = dist - (onCorridor and 3.0 or 0)
                    if score < bestScore then
                        bestScore = score
                        bestMoat = moat
                    end
                end
            end
        end
    end
    return bestMoat
end

function WaveController:findActiveWallBridge(raider, maxDist)
    if not raider then
        return nil
    end
    local dc = getDefenseController()
    if not dc then
        return nil
    end
    local limit = maxDist or WALL_BRIDGE_MAX_DIST
    local bestBridge, bestBX, bestBY, bestWX, bestWY = nil, nil, nil, nil, nil
    local bestDist = math.huge

    local function consider(bridge, bx, by, wx, wy, faction)
        if bx == nil or by == nil then
            return
        end
        if faction ~= nil and raider.faction ~= nil and faction ~= raider.faction then
            return
        end
        local d = distanceBetween(raider.gx, raider.gy, bx, by)
        if d <= limit and d < bestDist then
            bestDist = d
            bestBridge = bridge
            bestBX = bx
            bestBY = by
            bestWX = wx
            bestWY = wy
        end
    end

    if dc.siegeLadders then
        for ladder in pairs(dc.siegeLadders) do
            if ladder and not ladder.toBeDeleted and ladder.isBridgeActive ~= false
                and (ladder.health or 0) > 0 then
                consider(ladder, ladder.gx, ladder.gy, ladder.wallGX, ladder.wallGY, ladder.faction)
            end
        end
    end
    if dc.dockedSiegeTowers then
        for tower in pairs(dc.dockedSiegeTowers) do
            if tower and not tower.toBeDeleted and not tower.isDead and (tower.health or 0) > 0
                and tower.docked and tower.dockGX ~= nil and tower.dockGY ~= nil then
                consider(tower, tower.dockGX, tower.dockGY, tower.dockedWallGX, tower.dockedWallGY, tower.faction)
            end
        end
    end

    return bestBridge, bestBX, bestBY, bestWX, bestWY
end

function WaveController:findSappableFortification(raider, keep)
    if not raider or not raider.canUndermine or not raider.findApproachTileForSap then
        return nil
    end
    if not _G.BuildingManager or not _G.BuildingManager.getAllPlayerBuildings then
        return nil
    end
    local buildings = _G.BuildingManager:getAllPlayerBuildings()
    local rx, ry = raider.gx, raider.gy
    local kx, ky
    if keep then
        kx, ky = nearestPointOnStructure(rx, ry, keep)
    end
    local best, bestAX, bestAY = nil, nil, nil
    local bestScore = math.huge
    for _, building in ipairs(buildings) do
        if isAliveDestructibleStructure(building) and raider:canUndermine(building) then
            local ax, ay = raider:findApproachTileForSap(building)
            if ax and ay then
                local raiderDist = distanceBetween(rx, ry, ax, ay)
                local score = raiderDist
                if kx and ky then
                    local bx, by = structureCenter(building)
                    local lineDist = pointToSegmentDistance(bx, by, rx, ry, kx, ky)
                    score = lineDist * 2.0 + raiderDist
                end
                if score < bestScore then
                    bestScore = score
                    best = building
                    bestAX = ax
                    bestAY = ay
                end
            end
        end
    end
    return best, bestAX, bestAY
end

function WaveController:findClosestElevatedPlayerDefender(raider, maxRange)
    local candidates = _G.state and _G.state.combatants
    if not candidates or not raider then
        return nil
    end
    local radius = maxRange or RAMPART_DEFENDER_RANGE
    local best = nil
    local bestDist = math.huge
    for _, obj in ipairs(candidates) do
        if obj ~= raider and obj.faction == Factions.PLAYER and Factions.isAlive(obj)
            and obj.getWalkingHeight and (obj:getWalkingHeight() or 0) >= ELEVATED_MIN_HEIGHT
            and not isTargetUnreachable(raider, obj) then
            local dist = distanceBetween(raider.gx, raider.gy, obj.gx, obj.gy)
            if dist <= radius and dist < bestDist then
                best = obj
                bestDist = dist
            end
        end
    end
    return best
end

function WaveController:findCaptureableGatehouse(raider)
    if not raider then
        return nil
    end
    local map = _G.state and _G.state.map
    local dc = getDefenseController()
    if not map or not dc or not dc.gatehouses then
        return nil
    end

    local targets = {}
    local hasTarget = false
    local function addTargetTile(gate, tx, ty, layer)
        if map.isLayerWalkable and map:isLayerWalkable(tx, ty, layer) then
            local h = map.getEffectiveWalkingHeight and map:getEffectiveWalkingHeight(tx, ty, layer) or 0
            if h >= ELEVATED_MIN_HEIGHT then
                local key = tx .. "," .. ty .. "," .. layer
                if not targets[key] then
                    targets[key] = { gate = gate, gx = tx, gy = ty, layer = layer }
                    hasTarget = true
                end
            end
        end
    end

    for gate in pairs(dc.gatehouses) do
        if gate and not gate.toBeDeleted and (gate.health or 0) > 0
            and (gate.faction or Factions.PLAYER) ~= raider.faction
            and gate.capturedByFaction ~= raider.faction then
            if gate.getArchOverpassTiles then
                local arch = gate:getArchOverpassTiles()
                for i = 1, #arch do
                    addTargetTile(gate, arch[i][1], arch[i][2], 1)
                end
            end
            local gw = (gate.class and gate.class.WIDTH) or 1
            local gl = (gate.class and gate.class.LENGTH) or 1
            for dx = 0, gw - 1 do
                for dy = 0, gl - 1 do
                    addTargetTile(gate, gate.gx + dx, gate.gy + dy, 0)
                end
            end
        end
    end
    if not hasTarget then
        return nil
    end

    local rtx, rty
    if raider.getTileCoords then
        rtx, rty = raider:getTileCoords()
    else
        rtx, rty = math.floor(raider.gx or 0), math.floor(raider.gy or 0)
    end
    local rLayer = raider.elevationLayer or 0
    local startKey = rtx .. "," .. rty .. "," .. rLayer
    if targets[startKey] then
        local hit = targets[startKey]
        return hit.gate, hit.gx, hit.gy, hit.layer
    end

    local mapW = map:getMapWidthInTiles()
    local mapH = map:getMapHeightInTiles()
    local queue = { { rtx, rty, rLayer } }
    local head = 1
    local visited = { [startKey] = true }
    local visitedCount = 1
    local dirs = {
        { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
    }

    local function isElevatedStepOk(cx, cy, ch, nx, ny, nl)
        if nx < 0 or nx >= mapW or ny < 0 or ny >= mapH then
            return false, 0
        end
        if not map:isLayerWalkable(nx, ny, nl) then
            return false, 0
        end
        local nh = map:getEffectiveWalkingHeight(nx, ny, nl)
        if nh < ELEVATED_MIN_HEIGHT or math.abs(nh - ch) > MAX_STEP_HEIGHT then
            return false, 0
        end
        if nx ~= cx and ny ~= cy then
            local flankOk = false
            for _, fl in ipairs({ 0, 1 }) do
                if (map:isLayerWalkable(nx, cy, fl)
                    and math.abs(map:getEffectiveWalkingHeight(nx, cy, fl) - ch) <= MAX_STEP_HEIGHT
                    and math.abs(map:getEffectiveWalkingHeight(nx, cy, fl) - nh) <= MAX_STEP_HEIGHT)
                    or (map:isLayerWalkable(cx, ny, fl)
                    and math.abs(map:getEffectiveWalkingHeight(cx, ny, fl) - ch) <= MAX_STEP_HEIGHT
                    and math.abs(map:getEffectiveWalkingHeight(cx, ny, fl) - nh) <= MAX_STEP_HEIGHT) then
                    flankOk = true
                    break
                end
            end
            if not flankOk then
                return false, 0
            end
        end
        return true, nh
    end

    while head <= #queue and visitedCount <= MAX_RAMPART_BFS_VISITED do
        local node = queue[head]
        head = head + 1
        local cx, cy, cl = node[1], node[2], node[3]
        local ch = map:getEffectiveWalkingHeight(cx, cy, cl)
        for i = 1, #dirs do
            local nx, ny = cx + dirs[i][1], cy + dirs[i][2]
            for _, nl in ipairs({ 0, 1 }) do
                local key = nx .. "," .. ny .. "," .. nl
                if not visited[key] then
                    local ok = isElevatedStepOk(cx, cy, ch, nx, ny, nl)
                    if ok then
                        if targets[key] then
                            local hit = targets[key]
                            return hit.gate, hit.gx, hit.gy, hit.layer
                        end
                        visited[key] = true
                        visitedCount = visitedCount + 1
                        queue[#queue + 1] = { nx, ny, nl }
                    end
                end
            end
        end
    end

    return nil
end

function WaveController:updateRaiderAI()
    self:cleanupActiveRaiders()
    if self.stopped then
        return
    end
    local keep = self:findPlayerKeep()
    for _, raider in ipairs(self.activeRaiders) do
        local clsName = raider.class and raider.class.name
        local handled = false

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
            handled = true
        elseif clsName == "Ladderman" and raider.hasLadder then
            if raider.state == "Placing ladder" and raider.resolveLadderTargetWall and raider:resolveLadderTargetWall() then
                handled = true
            else
                local wall = self:findBestWallForScaling(raider, keep)
                if wall and raider.orderPlaceLadder and raider:orderPlaceLadder(wall) then
                    handled = true
                end
            end
        elseif clsName == "SiegeTower" then
            if raider.docked then
                handled = true
            elseif raider.isCrewed and raider:isCrewed() then
                if raider.state == "Docking" and raider.resolveDockTargetWall and raider:resolveDockTargetWall() then
                    handled = true
                else
                    local wall = self:findBestWallForScaling(raider, keep)
                    if wall and raider.orderDockWall and raider:orderDockWall(wall) then
                        handled = true
                    end
                end
            else
                handled = true
            end
        elseif clsName == "Digger" then
            if (raider.state == "Filling moat" or raider.state == "Digging moat" or raider.state == "Undermining")
                and raider.currentTask then
                handled = true
            else
                local moat = self:findBlockingMoat(raider, keep)
                if moat and raider.orderFillMoat and raider:orderFillMoat({ { gx = moat.gx, gy = moat.gy } }) then
                    handled = true
                else
                    local sapTarget = self:findSappableFortification(raider, keep)
                    if sapTarget and raider.orderUndermine and raider:orderUndermine(sapTarget) then
                        handled = true
                    end
                end
            end
        elseif clsName and ASSAULT_INFANTRY_NAMES[clsName] then
            local raiderH = (raider.getWalkingHeight and raider:getWalkingHeight()) or 0
            if raiderH >= ELEVATED_MIN_HEIGHT then
                raider._scalingBridge = nil
                local fightingElevated = raider.state == "Attacking" and raider.target
                    and raider.isValidTarget and raider:isValidTarget(raider.target)
                    and raider.pathState ~= "No path"
                    and raider.target.getWalkingHeight
                    and (raider.target:getWalkingHeight() or 0) >= ELEVATED_MIN_HEIGHT
                if fightingElevated then
                    handled = true
                else
                    local wallDef = self:findClosestElevatedPlayerDefender(raider, RAMPART_DEFENDER_RANGE)
                    if wallDef and raider.attackTarget and raider:attackTarget(wallDef) then
                        handled = true
                    else
                        local gate, gx, gy, layer = self:findCaptureableGatehouse(raider)
                        if gate then
                            if isUnitInsideStructureFootprint(raider, gate) then
                                if raider.clearPath then
                                    raider:clearPath()
                                end
                                raider.pathState = "none"
                                raider.state = "Idle"
                            else
                                local alreadyHeading = (raider.pathState == "Waiting for path" or raider.pathState == "Found")
                                    and raider.endx == gx and raider.endy == gy
                                    and (raider.endLayer or 0) == (layer or 0)
                                if not alreadyHeading and raider.requestPath then
                                    local requested = raider:requestPath(gx, gy, nil, layer)
                                    if requested ~= false then
                                        raider.state = "Going to waypoint"
                                    end
                                end
                            end
                            handled = true
                        end
                    end
                end
            else
                local fightingGroundUnit = raider.state == "Attacking" and raider.target
                    and raider.isValidTarget and raider:isValidTarget(raider.target)
                    and raider.pathState ~= "No path"
                    and (not raider.target.class or not BLOCKING_STRUCTURE_NAMES[raider.target.class.name])
                if not fightingGroundUnit and keep and self:isPathBlockedTo(raider, keep) then
                    local bridge, bx, by, wx, wy = self:findActiveWallBridge(raider, WALL_BRIDGE_MAX_DIST)
                    if bridge then
                        local goalX = wx ~= nil and wx or bx
                        local goalY = wy ~= nil and wy or by
                        local alreadyClimbing = raider._scalingBridge
                            and (raider.pathState == "Waiting for path" or raider.pathState == "Found")
                            and raider.endx == goalX and raider.endy == goalY
                        if not alreadyClimbing and raider.requestPath then
                            local requested = raider:requestPath(goalX, goalY, nil, 0)
                            if requested ~= false then
                                raider._scalingBridge = true
                                raider.state = "Going to waypoint"
                            end
                        end
                        handled = true
                    end
                end
            end
        end

        if not handled then
            if raider.state == "Attacking" and raider.target and raider.isValidTarget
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
end

function WaveController:getHudStatus()
    local effectiveTime = self:getEffectiveTime()
    local currentMonth = (_G.TimeController and _G.TimeController.month) or 1
    local currentYear = (_G.TimeController and _G.TimeController.getCurrentYear
        and _G.TimeController:getCurrentYear())
        or (_G.TimeController and _G.TimeController.year)
        or 1000
    local monthTimer = (_G.TimeController and _G.TimeController.timer) or 0

    local soonestWave = nil
    local soonestEta = nil
    for _, wave in ipairs(self.waves) do
        local eta = self:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)
        if eta ~= nil and (soonestEta == nil or eta < soonestEta) then
            soonestEta = eta
            soonestWave = wave
        end
    end

    if self.approachingInfo then
        for _, wave in ipairs(self.waves) do
            if wave.waveIndex == self.approachingInfo.waveIndex then
                local eta = self:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)
                if eta ~= nil then
                    self.approachingInfo.leadSeconds = eta
                end
                break
            end
        end
    end

    local activeCount = self:getActiveRaiderCount()
    local isEndless = self.endlessConfig ~= nil and self.endlessConfig.enabled == true
    local endlessWaveNumber = nil
    if isEndless then
        endlessWaveNumber = math.max(1, self.spawnedWavesCount + ((activeCount == 0) and 1 or 0))
    end

    return {
        totalWaves = self.totalWaves,
        spawnedWavesCount = self.spawnedWavesCount,
        pendingWavesCount = #self.waves,
        activeRaiderCount = activeCount,
        nextWaveEta = soonestEta,
        nextWaveDirection = soonestWave and self:describeSpawnDirection(soonestWave.spawnEdge) or nil,
        nextWaveLordId = soonestWave and soonestWave.lordId or nil,
        approaching = self.approachingInfo,
        lastSpawned = self.lastSpawnedInfo,
        isEndless = isEndless,
        endlessWaveNumber = endlessWaveNumber,
        stopped = self.stopped,
    }
end

function WaveController:update(dt)
    if self.stopped or not self.enabled then
        return
    end
    dt = dt or _G.dt or 0
    local rawGameTime = (_G.state and _G.state.gameTime) or 0
    if _G.BuildController and _G.BuildController.start then
        self.awaitingPlacement = true
        self.baseGameTime = rawGameTime
        return
    end
    if self.awaitingPlacement then
        self.awaitingPlacement = false
        self.baseGameTime = rawGameTime
    end

    self.missionElapsed = (self.missionElapsed or 0) + dt
    local effectiveTime = self:getEffectiveTime()
    local currentMonth = (_G.TimeController and _G.TimeController.month) or 1
    local currentYear = (_G.TimeController and _G.TimeController:getCurrentYear()) or 1000
    local monthTimer = (_G.TimeController and _G.TimeController.timer) or 0

    for _, wave in ipairs(self.waves) do
        local eta = self:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)
        if eta ~= nil and not wave._scouted and eta > 0 and eta <= WaveController.static.SCOUT_LEAD_TIME then
            wave._scouted = true
            local info = buildApproachingInfo(self, wave, eta)
            if not self.approachingInfo or eta <= (self.approachingInfo.leadSeconds or math.huge) then
                self.approachingInfo = info
            end
            if _G.bus and _G.bus.emit then
                _G.bus.emit(Events.OnWaveApproaching, wave, info)
            end
        end
    end

    local dueWaves = {}
    local remainingWaves = {}
    for _, wave in ipairs(self.waves) do
        if self:shouldTriggerWave(wave, effectiveTime, currentMonth, currentYear) then
            dueWaves[#dueWaves + 1] = wave
        else
            remainingWaves[#remainingWaves + 1] = wave
        end
    end
    self.waves = remainingWaves
    for _, wave in ipairs(dueWaves) do
        self:spawnWave(wave)
    end

    if self.endlessConfig and self.endlessConfig.enabled and #self.waves == 0 and not self.stopped then
        self:enqueueNextEndlessWave()
    end

    if self.approachingInfo then
        local matched = nil
        for _, wave in ipairs(self.waves) do
            if wave.waveIndex == self.approachingInfo.waveIndex then
                matched = wave
                break
            end
        end
        if matched then
            local liveEta = self:getWaveEtaSeconds(matched, effectiveTime, currentMonth, currentYear, monthTimer)
            if liveEta ~= nil then
                self.approachingInfo.leadSeconds = liveEta
            end
        else
            self.approachingInfo = nil
        end
    end
    if not self.approachingInfo then
        local soonestScouted = nil
        local soonestScoutedEta = math.huge
        for _, wave in ipairs(self.waves) do
            if wave._scouted then
                local eta = self:getWaveEtaSeconds(wave, effectiveTime, currentMonth, currentYear, monthTimer)
                if eta ~= nil and eta > 0 and eta < soonestScoutedEta then
                    soonestScouted = wave
                    soonestScoutedEta = eta
                end
            end
        end
        if soonestScouted then
            self.approachingInfo = buildApproachingInfo(self, soonestScouted, soonestScoutedEta)
        end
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
        missionElapsed = self.missionElapsed or 0,
        baseGameTime = self.baseGameTime or 0,
        awaitingPlacement = self.awaitingPlacement == true,
        approachingInfo = deepCopy(self.approachingInfo),
        lastSpawnedInfo = deepCopy(self.lastSpawnedInfo),
        endlessConfig = self.endlessConfig and deepCopy(self.endlessConfig) or nil,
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
    for i, wave in ipairs(self.waves) do
        if wave.waveIndex == nil then
            wave.waveIndex = self.spawnedWavesCount + i
        end
    end
    self.aiTimer = data.aiTimer or 0
    self.stopped = data.stopped == true
    self.enabled = data.enabled ~= false
    self.lastMessage = data.lastMessage
    self.missionElapsed = tonumber(data.missionElapsed) or 0
    self.baseGameTime = tonumber(data.baseGameTime) or 0
    self.awaitingPlacement = data.awaitingPlacement == true
    self.approachingInfo = type(data.approachingInfo) == "table" and deepCopy(data.approachingInfo) or nil
    self.lastSpawnedInfo = type(data.lastSpawnedInfo) == "table" and deepCopy(data.lastSpawnedInfo) or nil
    self.endlessConfig = type(data.endlessConfig) == "table" and deepCopy(data.endlessConfig) or nil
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

_G.bus.on(Events.OnBuildingPlaced, function()
    if _G.BuildController and _G.BuildController.start then
        instance.awaitingPlacement = true
        instance.baseGameTime = (_G.state and _G.state.gameTime) or 0
    end
end)

return instance
