local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local nodeFfi = require("libraries.jumper.core.node_ffi")

local GatehouseBehavior = {}

GatehouseBehavior.AUTO_SLAM_RADIUS = 3.5
GatehouseBehavior.AUTO_CLEAR_RADIUS = 4.5
GatehouseBehavior.AUTO_OPEN_DELAY = 2.0
GatehouseBehavior.CAPTURE_DURATION = 4.0
GatehouseBehavior.ROOF_MIN_HEIGHT = 24
GatehouseBehavior.DRAWBRIDGE_LINK_DISTANCE = 2

GatehouseBehavior.VALID_MODES = {
    auto = true,
    locked_open = true,
    locked_closed = true,
}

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

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function rectChebyshevDistance(ax, ay, aw, al, bx, by, bw, bl)
    local ax2, ay2 = ax + aw - 1, ay + al - 1
    local bx2, by2 = bx + bw - 1, by + bl - 1
    local dx = math.max(0, bx - ax2, ax - bx2)
    local dy = math.max(0, by - ay2, ay - by2)
    return math.max(dx, dy)
end

local function isHostileFaction(structFaction, unitFaction)
    if unitFaction == nil or unitFaction == Factions.NEUTRAL then
        return false
    end
    local owner = structFaction
    if owner == nil then
        owner = Factions.PLAYER
    end
    if owner == Factions.NEUTRAL then
        return false
    end
    return owner ~= unitFaction
end

local function isUnitEligibleForPassage(obj)
    if not obj or obj.toBeDeleted then
        return false
    end
    if obj.isDead or obj.state == "Dying" then
        return false
    end
    -- Only living units (have fx/fy and updatePosition, not Structures/Trees)
    if obj.fx == nil or obj.fy == nil or type(obj.updatePosition) ~= "function" then
        return false
    end
    if obj.maxHealth ~= nil and (obj.health or 0) <= 0 then
        return false
    end
    -- Units on the layer = 1 overpass arch or ramparts must not be nudged when ground gate closes
    if (obj.elevationLayer or 0) ~= 0 then
        return false
    end
    if obj.getWalkingHeight and (obj:getWalkingHeight() or 0) >= GatehouseBehavior.ROOF_MIN_HEIGHT then
        return false
    end
    return true
end

local function getPreferredExitPoint(structure)
    if structure.orientation == "east" or structure.orientation == "south" then
        local w = (structure.class and structure.class.WIDTH) or 1
        local l = (structure.class and structure.class.LENGTH) or 1
        if structure.innerSide == "max" then
            if structure.orientation == "east" then
                return structure.gx + w, structure.gy + math.floor(l * 0.5)
            end
            return structure.gx + math.floor(w * 0.5), structure.gy + l
        elseif structure.innerSide == "min" then
            if structure.orientation == "east" then
                return structure.gx - 1, structure.gy + math.floor(l * 0.5)
            end
            return structure.gx + math.floor(w * 0.5), structure.gy - 1
        end
    end
    if _G.state and ((_G.state.keepX or 0) ~= 0 or (_G.state.keepY or 0) ~= 0) then
        return _G.state.keepX, _G.state.keepY
    end
    return nil, nil
end

local function isSafeGroundExit(map, tx, ty, passageSet)
    if not map then
        return false
    end
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return false
    end
    local key = tx .. "," .. ty
    if passageSet[key] then
        return false
    end
    if map:getWalkable(tx, ty) ~= 0 then
        return false
    end
    if map.getWalkingHeight and (map:getWalkingHeight(tx, ty) or 0) ~= 0 then
        return false
    end
    local dc = getDefenseController()
    if dc and dc.getMoatAt and dc:getMoatAt(tx, ty) then
        return false
    end
    return true
end

local function collectExitCandidates(structure, passageTiles, passageSet)
    local map = _G.state and _G.state.map
    if not map then
        return {}
    end
    local candidates = {}
    local seen = {}
    local function tryAdd(tx, ty)
        local key = tx .. "," .. ty
        if seen[key] then
            return
        end
        seen[key] = true
        if isSafeGroundExit(map, tx, ty, passageSet) then
            candidates[#candidates + 1] = { tx, ty }
        end
    end

    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    local gx, gy = structure.gx or 0, structure.gy or 0

    -- First check immediate entrance/exit tiles along the passage axis for gatehouses
    if structure.getArchOverpassTiles then
        if structure.orientation == "east" then
            local midY = gy + math.floor(l * 0.5)
            tryAdd(gx - 1, midY)
            tryAdd(gx + w, midY)
        else
            local midX = gx + math.floor(w * 0.5)
            tryAdd(midX, gy - 1)
            tryAdd(midX, gy + l)
        end
    end

    -- Next check cardinal neighbors of all passage tiles (also covers 3x3 Drawbridge perimeter)
    if #candidates == 0 then
        local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for _, tile in ipairs(passageTiles) do
            for _, d in ipairs(dirs) do
                tryAdd(tile[1] + d[1], tile[2] + d[2])
            end
        end
    end

    -- Fallback: expand radius 1..2 around the footprint
    if #candidates == 0 then
        for ring = 1, 2 do
            for x = gx - ring, gx + w - 1 + ring do
                for y = gy - ring, gy + l - 1 + ring do
                    tryAdd(x, y)
                end
            end
            if #candidates > 0 then
                break
            end
        end
    end

    return candidates
end

---Smoothly nudges any ground-layer units inside a closing gatehouse or raising drawbridge passage
---to the nearest open ground tile outside the passage.
---@param structure table
---@return integer nudgedCount
function GatehouseBehavior.nudgeUnitsFromPassage(structure)
    if not structure or not _G.state or not _G.state.map or not _G.allObjectsAtGlobal then
        return 0
    end
    local passageTiles = structure.getPassageTiles and structure:getPassageTiles() or {}
    if #passageTiles == 0 then
        return 0
    end

    local passageSet = {}
    local affectedUnits = {}
    local seenUnits = {}
    for _, tile in ipairs(passageTiles) do
        local tx, ty = tile[1], tile[2]
        passageSet[tx .. "," .. ty] = true
        local objs = _G.allObjectsAtGlobal(tx, ty)
        for _, obj in ipairs(objs) do
            if not seenUnits[obj] and isUnitEligibleForPassage(obj) then
                seenUnits[obj] = true
                affectedUnits[#affectedUnits + 1] = obj
            end
        end
    end

    if #affectedUnits == 0 then
        return 0
    end

    local candidates = collectExitCandidates(structure, passageTiles, passageSet)
    if #candidates == 0 then
        return 0
    end

    local prefX, prefY = getPreferredExitPoint(structure)
    local nudged = 0
    for _, unit in ipairs(affectedUnits) do
        local bestTile = nil
        local bestDist = math.huge
        local bestPrefDist = math.huge
        for _, cand in ipairs(candidates) do
            local d = distanceBetween(unit.gx, unit.gy, cand[1] + 0.5, cand[2] + 0.5)
            local pd = (prefX and prefY) and distanceBetween(cand[1], cand[2], prefX, prefY) or 0
            if d < bestDist - 0.001 or (math.abs(d - bestDist) <= 0.001 and pd < bestPrefDist) then
                bestDist = d
                bestPrefDist = pd
                bestTile = cand
            end
        end
        if bestTile then
            unit.fx = bestTile[1] * 1000 + 500
            unit.fy = bestTile[2] * 1000 + 500
            unit:updatePosition()
            if unit.calculatePosition then
                unit:calculatePosition()
            end
            if (unit.pathState == "Found" or unit.pathState == "Waiting for path")
                and unit.endx and unit.endy and unit.requestPath then
                if unit.endx >= 0 and unit.endy >= 0 and not passageSet[unit.endx .. "," .. unit.endy] then
                    unit:requestPath(unit.endx, unit.endy, unit.noPathCallback, unit.endLayer)
                end
            end
            nudged = nudged + 1
        end
    end
    return nudged
end

function GatehouseBehavior.initFields(gate, options)
    local mode = options and options.gateMode
    gate.gateMode = (mode and GatehouseBehavior.VALID_MODES[mode]) and mode or "auto"
    gate.autoCloseTimer = 0
    gate.capturedByFaction = nil
    gate.captureProgress = 0
    gate.contested = false
end

function GatehouseBehavior.serializeFields(gate, data)
    data.gateMode = gate.gateMode or "auto"
    data.autoCloseTimer = gate.autoCloseTimer or 0
    data.capturedByFaction = gate.capturedByFaction
    data.captureProgress = gate.captureProgress or 0
    data.contested = gate.contested == true
end

function GatehouseBehavior.loadFields(gate, data)
    if data.gateMode and GatehouseBehavior.VALID_MODES[data.gateMode] then
        gate.gateMode = data.gateMode
    elseif data.isOpen == false then
        gate.gateMode = "locked_closed"
    else
        gate.gateMode = "auto"
    end
    gate.autoCloseTimer = tonumber(data.autoCloseTimer) or 0
    gate.capturedByFaction = data.capturedByFaction
    gate.captureProgress = tonumber(data.captureProgress) or 0
    gate.contested = data.contested == true

    if gate.capturedByFaction == Factions.ENEMY or gate.gateMode == "locked_open" then
        gate.isOpen = true
    elseif gate.gateMode == "locked_closed" then
        gate.isOpen = false
    elseif data.isOpen == nil then
        gate.isOpen = true
    else
        gate.isOpen = data.isOpen == true
    end
end

function GatehouseBehavior.getPassageAccessFlags(gate)
    if gate.capturedByFaction == Factions.ENEMY then
        return nodeFfi.ACCESS_ALL
    end
    if gate.gateMode == "locked_open" or gate.gateMode == "locked_closed" then
        return nodeFfi.ACCESS_ALL
    end
    return nodeFfi.ACCESS_AUTO_GATE_PLAYER
end

function GatehouseBehavior.blocksEnemyGroundTraffic(gate)
    if not gate then
        return false
    end
    if gate.capturedByFaction == Factions.ENEMY then
        return false
    end
    if gate.gateMode == "locked_open" then
        return false
    end
    return true
end

function GatehouseBehavior.minHostileDistanceToTiles(structure, tiles, maxRadius)
    local combatants = _G.state and _G.state.combatants
    if not combatants or #combatants == 0 or not tiles or #tiles == 0 then
        return math.huge
    end
    local structFaction = structure.faction or Factions.PLAYER
    local best = math.huge
    local function considerUnit(unit)
        if Factions.isAlive(unit) and isHostileFaction(structFaction, unit.faction) then
            for i = 1, #tiles do
                local tile = tiles[i]
                local d = distanceBetween(unit.gx, unit.gy, tile[1] + 0.5, tile[2] + 0.5)
                if d < best then
                    best = d
                end
            end
        end
    end
    local spatialIndex = _G.state and _G.state.combatSpatialIndex
    if spatialIndex and type(maxRadius) == "number" and maxRadius >= 0 then
        if spatialIndex.count ~= #combatants then
            spatialIndex:rebuild(combatants)
        end
        local minX, maxX = tiles[1][1], tiles[1][1]
        local minY, maxY = tiles[1][2], tiles[1][2]
        for i = 2, #tiles do
            local tx, ty = tiles[i][1], tiles[i][2]
            if tx < minX then minX = tx end
            if tx > maxX then maxX = tx end
            if ty < minY then minY = ty end
            if ty > maxY then maxY = ty end
        end
        local cx = (minX + maxX) * 0.5 + 0.5
        local cy = (minY + maxY) * 0.5 + 0.5
        local halfSpan = math.max(maxX - minX, maxY - minY) * 0.5 + 1
        spatialIndex:queryRadius(cx, cy, maxRadius + halfSpan, considerUnit)
        return best
    end
    for i = 1, #combatants do
        considerUnit(combatants[i])
    end
    return best
end

function GatehouseBehavior.playGateSfx(gate, isOpen)
    if _G.playSfx and _G.fx then
        local sfx = isOpen and _G.fx["portlift1"] or _G.fx["portdrop1"]
        if sfx then
            _G.playSfx(gate, sfx)
        end
    end
end

function GatehouseBehavior.applyPassageTiles(gate, playSound)
    local map = _G.state and _G.state.map
    if not map then
        return
    end
    local passageWalkable = gate.isOpen and 0 or 1
    local accessFlags = GatehouseBehavior.getPassageAccessFlags(gate)
    for _, tile in ipairs(gate:getPassageTiles()) do
        map:setWalkable(tile[1], tile[2], passageWalkable)
        if map.setTileAccess then
            map:setTileAccess(tile[1], tile[2], accessFlags)
        end
    end
    gate._appliedOpenState = gate.isOpen == true
    gate._appliedAccessFlags = accessFlags
    if gate.applyVisualState then
        gate:applyVisualState()
    end
    if playSound then
        GatehouseBehavior.playGateSfx(gate, gate.isOpen)
    end
end

function GatehouseBehavior.setOpenState(gate, shouldBeOpen, accessFlags, playSound)
    local wasOpen = gate.isOpen == true
    local targetOpen = shouldBeOpen == true
    local map = _G.state and _G.state.map
    local desiredAccess = accessFlags
    if desiredAccess == nil then
        desiredAccess = GatehouseBehavior.getPassageAccessFlags(gate)
    end

    if wasOpen and not targetOpen then
        GatehouseBehavior.nudgeUnitsFromPassage(gate)
    end

    gate.isOpen = targetOpen
    local changedOpen = (wasOpen ~= targetOpen)
    local needsMapSync = changedOpen
        or gate._appliedOpenState ~= targetOpen
        or gate._appliedAccessFlags ~= desiredAccess
    if map and needsMapSync then
        local passageWalkable = targetOpen and 0 or 1
        for _, tile in ipairs(gate:getPassageTiles()) do
            map:setWalkable(tile[1], tile[2], passageWalkable)
            if map.setTileAccess then
                map:setTileAccess(tile[1], tile[2], desiredAccess)
            end
        end
        gate._appliedOpenState = targetOpen
        gate._appliedAccessFlags = desiredAccess
    end
    if changedOpen and gate.applyVisualState then
        gate:applyVisualState()
    end
    if changedOpen and playSound then
        GatehouseBehavior.playGateSfx(gate, targetOpen)
    end
    return changedOpen
end

function GatehouseBehavior.syncLinkedDrawbridges(gate)
    local dc = getDefenseController()
    if dc and dc.syncDrawbridgesForGate then
        dc:syncDrawbridgesForGate(gate)
    end
end

function GatehouseBehavior.setGateMode(gate, mode)
    if not GatehouseBehavior.VALID_MODES[mode] then
        return false, "invalid_mode"
    end
    gate.gateMode = mode
    if mode ~= "auto" then
        gate.autoCloseTimer = 0
    end

    if gate.capturedByFaction == Factions.ENEMY then
        GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_ALL, false)
    elseif mode == "locked_open" then
        GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_ALL, true)
    elseif mode == "locked_closed" then
        GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_ALL, true)
    else
        local minDist = GatehouseBehavior.minHostileDistanceToTiles(
            gate, gate:getPassageTiles(), GatehouseBehavior.AUTO_CLEAR_RADIUS + 1
        )
        if minDist <= GatehouseBehavior.AUTO_SLAM_RADIUS then
            gate.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        else
            gate.autoCloseTimer = 0
            GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        end
    end

    GatehouseBehavior.syncLinkedDrawbridges(gate)
    return true, gate.gateMode
end

function GatehouseBehavior.toggleGate(gate)
    if gate.isOpen then
        gate.gateMode = "locked_closed"
        gate.autoCloseTimer = 0
        GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_ALL, true)
    else
        gate.gateMode = "auto"
        gate.autoCloseTimer = 0
        GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
    end
    GatehouseBehavior.syncLinkedDrawbridges(gate)
    return gate.isOpen
end

local function countRoofInfantry(gate)
    local w = (gate.class and gate.class.WIDTH) or 1
    local l = (gate.class and gate.class.LENGTH) or 1
    local minX, maxX = gate.gx, gate.gx + w - 1
    local minY, maxY = gate.gy, gate.gy + l - 1
    local playerCount = 0
    local enemyCount = 0
    local seen = {}
    local function consider(obj)
        if obj and not seen[obj] and Factions.isAlive(obj)
            and obj.canClimb and obj:canClimb()
            and obj.getWalkingHeight and (obj:getWalkingHeight() or 0) >= GatehouseBehavior.ROOF_MIN_HEIGHT then
            local tx = math.floor(obj.gx or -1)
            local ty = math.floor(obj.gy or -1)
            if tx >= minX and tx <= maxX and ty >= minY and ty <= maxY then
                seen[obj] = true
                if obj.faction == Factions.PLAYER then
                    playerCount = playerCount + 1
                elseif obj.faction == Factions.ENEMY then
                    enemyCount = enemyCount + 1
                end
            end
        end
    end
    local combatants = _G.state and _G.state.combatants
    local spatialIndex = _G.state and _G.state.combatSpatialIndex
    if spatialIndex and combatants then
        if #combatants == 0 then
            return 0, 0
        end
        if spatialIndex.count ~= #combatants then
            spatialIndex:rebuild(combatants)
        end
        local cx = gate.gx + w * 0.5
        local cy = gate.gy + l * 0.5
        local radius = math.max(w, l) * 0.5 + 1.5
        spatialIndex:queryRadius(cx, cy, radius, consider)
        return playerCount, enemyCount
    end
    if not _G.allObjectsAtGlobal then
        return 0, 0
    end
    for x = 0, w - 1 do
        for y = 0, l - 1 do
            local objs = _G.allObjectsAtGlobal(gate.gx + x, gate.gy + y)
            for i = 1, #objs do
                consider(objs[i])
            end
        end
    end
    return playerCount, enemyCount
end

function GatehouseBehavior.updateCapture(gate, dt)
    local delta = dt or 0
    local playerCount, enemyCount = countRoofInfantry(gate)

    if enemyCount > 0 and playerCount == 0 then
        if gate.capturedByFaction == Factions.ENEMY then
            gate.contested = false
            gate.captureProgress = 1.0
            return
        end
        gate.contested = true
        gate.captureProgress = math.min(1.0, (gate.captureProgress or 0) + delta / GatehouseBehavior.CAPTURE_DURATION)
        if gate.captureProgress >= 1.0 then
            gate.captureProgress = 1.0
            gate.capturedByFaction = Factions.ENEMY
            gate.contested = false
            GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_ALL, true)
            GatehouseBehavior.syncLinkedDrawbridges(gate)
            if _G.bus and _G.bus.emit then
                _G.bus.emit(Events.OnGateCaptured, gate)
            end
        end
    elseif playerCount > 0 and enemyCount == 0 then
        gate.contested = false
        gate.captureProgress = math.max(0, (gate.captureProgress or 0) - delta / GatehouseBehavior.CAPTURE_DURATION)
        if gate.capturedByFaction == Factions.ENEMY and gate.captureProgress <= 0 then
            gate.capturedByFaction = nil
            gate.captureProgress = 0
            GatehouseBehavior.setGateMode(gate, gate.gateMode or "auto")
            if _G.bus and _G.bus.emit then
                _G.bus.emit(Events.OnGateReclaimed, gate)
            end
        end
    elseif playerCount > 0 and enemyCount > 0 then
        gate.contested = true
        -- Freeze captureProgress while roof melee resolves
    else
        gate.contested = false
        if gate.capturedByFaction ~= Factions.ENEMY and (gate.captureProgress or 0) > 0 then
            gate.captureProgress = math.max(0, gate.captureProgress - delta / GatehouseBehavior.CAPTURE_DURATION)
        end
    end
end

function GatehouseBehavior.updateGate(gate, dt)
    if not gate or gate.toBeDeleted or (gate.health or 0) <= 0 then
        return
    end
    local delta = dt or 0
    GatehouseBehavior.updateCapture(gate, delta)

    if gate.capturedByFaction == Factions.ENEMY then
        GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_ALL, false)
        return
    end

    if gate.gateMode == "locked_open" then
        gate.autoCloseTimer = 0
        GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_ALL, false)
    elseif gate.gateMode == "locked_closed" then
        gate.autoCloseTimer = 0
        GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_ALL, false)
    else
        -- Smart "auto" mode
        local minDist = GatehouseBehavior.minHostileDistanceToTiles(
            gate, gate:getPassageTiles(), GatehouseBehavior.AUTO_CLEAR_RADIUS + 1
        )
        if minDist <= GatehouseBehavior.AUTO_SLAM_RADIUS then
            gate.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        elseif not gate.isOpen then
            if minDist <= GatehouseBehavior.AUTO_CLEAR_RADIUS then
                gate.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            else
                gate.autoCloseTimer = math.max(0, (gate.autoCloseTimer or 0) - delta)
                if gate.autoCloseTimer <= 0 then
                    GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
                else
                    GatehouseBehavior.setOpenState(gate, false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, false)
                end
            end
        else
            gate.autoCloseTimer = 0
            GatehouseBehavior.setOpenState(gate, true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, false)
        end
    end
end

function GatehouseBehavior.findLinkedGatehouse(bridge)
    local dc = getDefenseController()
    if not dc or not dc.gatehouses or not bridge then
        return nil
    end
    local bw = (bridge.class and bridge.class.WIDTH) or 3
    local bl = (bridge.class and bridge.class.LENGTH) or 3
    local best = nil
    local bestDist = math.huge
    for gate in pairs(dc.gatehouses) do
        if gate and not gate.toBeDeleted and (gate.health or 0) > 0 then
            local gw = (gate.class and gate.class.WIDTH) or 5
            local gl = (gate.class and gate.class.LENGTH) or 5
            local d = rectChebyshevDistance(bridge.gx, bridge.gy, bw, bl, gate.gx, gate.gy, gw, gl)
            if d <= GatehouseBehavior.DRAWBRIDGE_LINK_DISTANCE and d < bestDist then
                best = gate
                bestDist = d
            end
        end
    end
    return best
end

function GatehouseBehavior.findLinkedDrawbridge(gate)
    local dc = getDefenseController()
    if not dc or not dc.drawbridges or not gate then
        return nil
    end
    local gw = (gate.class and gate.class.WIDTH) or 5
    local gl = (gate.class and gate.class.LENGTH) or 5
    local best = nil
    local bestDist = math.huge
    for bridge in pairs(dc.drawbridges) do
        if bridge and not bridge.toBeDeleted and (bridge.health or 0) > 0 then
            local bw = (bridge.class and bridge.class.WIDTH) or 3
            local bl = (bridge.class and bridge.class.LENGTH) or 3
            local d = rectChebyshevDistance(gate.gx, gate.gy, gw, gl, bridge.gx, bridge.gy, bw, bl)
            if d <= GatehouseBehavior.DRAWBRIDGE_LINK_DISTANCE and d < bestDist then
                best = bridge
                bestDist = d
            end
        end
    end
    return best
end

function GatehouseBehavior.getStatusBadge(struct)
    if not struct then
        return "Unknown"
    end
    local isBridge = struct.isLowered ~= nil
    if not isBridge then
        if struct.capturedByFaction == Factions.ENEMY then
            return "Captured!"
        end
        if struct.contested then
            return "Contested!"
        end
        local mode = struct.gateMode or "auto"
        if mode == "locked_open" then
            return "Locked Open"
        elseif mode == "locked_closed" then
            return "Locked Closed"
        end
        return struct.isOpen and "Open (Auto)" or "Closed (Auto)"
    end

    local linked = GatehouseBehavior.findLinkedGatehouse(struct)
    if linked and linked.capturedByFaction == Factions.ENEMY then
        return "Captured!"
    end
    local mode = struct.bridgeMode or "auto"
    if mode == "locked_open" then
        return "Locked Open"
    elseif mode == "locked_closed" then
        return "Locked Closed"
    end
    return struct.isLowered and "Open (Auto)" or "Closed (Auto)"
end

function GatehouseBehavior.openUI(structure)
    if not structure then
        return false
    end
    local okAB, ActionBar = pcall(require, "states.ui.ActionBar")
    if not okAB or not ActionBar then
        return false
    end
    if ActionBar.setChosenGatehouse then
        ActionBar:setChosenGatehouse(structure)
    else
        ActionBar.chosenGatehouse = structure
        local okUI, gateUI = pcall(require, "states.ui.fortifications.gatehouse_ui")
        if okUI and type(gateUI) == "table" and type(gateUI.setStructure) == "function" then
            gateUI.setStructure(structure)
        end
    end
    ActionBar:switchMode("gatehouse")
    return true
end

return GatehouseBehavior
