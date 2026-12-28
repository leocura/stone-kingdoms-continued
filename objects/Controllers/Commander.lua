local anim = require("libraries.anim8")
local queue = require("libraries.queue")
local bresenham = require("libraries.bresenham")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")

local waypointSheet = love.graphics.newImage("assets/ui/unit_control/waypoint_float_strip.png")
local imageW, imageH = 336, 23
local waypointQuads = {
    love.graphics.newQuad(0, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(1 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(2 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(3 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(4 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(5 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(6 * 42, 0, 42, 23, imageW, imageH),
    love.graphics.newQuad(7 * 42, 0, 42, 23, imageW, imageH)
}
waypointQuads = _G.addReverse(waypointQuads)

local WaypointFloat = _G.class("WaypointFloat")
function WaypointFloat:initialize(gx, gy, layer)
    self.animation = anim.newAnimation(waypointQuads, 0.05)
    self.gx, self.gy = gx, gy
    self.layer = layer or 0
    self.active = true
end

function WaypointFloat:draw()
    if not self.active or not self.animation then return false end
    self.animation:update(_G.dt or 0)
    local gx, gy = self.gx, self.gy
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local map = _G.state.map
    local walkHeight = 0
    if map.getEffectiveWalkingHeight then
        walkHeight = map:getEffectiveWalkingHeight(self.gx, self.gy, self.layer or 0)
    elseif map.walkingHeightmap and map.walkingHeightmap[self.gx] then
        walkHeight = map.walkingHeightmap[self.gx][self.gy] or 0
    end
    local elevationOffsetY = (map.heightmap[cx][cy][x][y] or 0) * 2 - walkHeight
    local fx = _G.IsoToScreenX(gx, gy) - _G.state.viewXview - ((_G.IsoToScreenX(gx, gy)) - _G.state.viewXview) * (1 - _G.state.scaleX) - 10 * _G.state.scaleX
    local fy = _G.IsoToScreenY(gx, gy) - _G.state.viewYview - ((_G.IsoToScreenY(gx, gy)) - _G.state.viewYview) * (1 - _G.state.scaleX) - 5 * _G.state.scaleX
    love.graphics.draw(
        waypointSheet,
        self.animation:getQuad(),
        fx,
        fy + (-elevationOffsetY) * _G.state.scaleX,
        0, _G.state.scaleX
    )
end

function WaypointFloat:remove()
    self.animation = nil
    self.active = false
end

---@class Commander
---@field public selectedUnits table<Unit>
---@field private initialize function
local Commander = _G.class("Commander")
function Commander:initialize()
    self.initialPressGX = nil
    self.initialPressGY = nil
    self.initialMX, self.initialMY = nil, nil
    self.isDown = false
    self.selectedUnits = {}
    self.selectedUnitsByType = {}
    self.centerPosition = nil
    self.waypointFloats = {}
    self.commandMode = nil
    self._consumeLeftRelease = false
    self._consumeRightRelease = false
    self.digDragActive = false
    self.digDragStartGX = nil
    self.digDragStartGY = nil
    self.digDragEndGX = nil
    self.digDragEndGY = nil
    self.lastWarning = nil
    self.damagedStructures = {}
end

---removes dead or deleted units from the current selection
---@return boolean changed whether any units were removed
function Commander:pruneDeadUnits()
    local changed = false
    local alive = {}
    local byType = {}
    for _, unit in ipairs(self.selectedUnits) do
        if Factions.isAlive(unit) then
            alive[#alive + 1] = unit
            local typeName = unit.class and unit.class.name
            if typeName then
                if not byType[typeName] then
                    byType[typeName] = { unit }
                else
                    byType[typeName][#byType[typeName] + 1] = unit
                end
            end
        else
            changed = true
        end
    end
    if changed then
        self.selectedUnits = alive
        self.selectedUnitsByType = byType
    end
    return changed
end

---removes a single unit from the current selection and notifies the UI
---@param unit table
---@return boolean removed
function Commander:removeUnit(unit)
    local removed = false
    local remaining = {}
    local byType = {}
    for _, selected in ipairs(self.selectedUnits) do
        if selected == unit then
            removed = true
        elseif Factions.isAlive(selected) then
            remaining[#remaining + 1] = selected
            local typeName = selected.class and selected.class.name
            if typeName then
                if not byType[typeName] then
                    byType[typeName] = { selected }
                else
                    byType[typeName][#byType[typeName] + 1] = selected
                end
            end
        end
    end
    if removed then
        self.selectedUnits = remaining
        self.selectedUnitsByType = byType
        if _G.bus then
            if #self.selectedUnits == 0 then
                _G.bus.emit(Events.OnUnitsDeselected)
            else
                _G.bus.emit(Events.OnUnitsSelected, self.selectedUnitsByType)
            end
        end
    end
    return removed
end

---finds a living hostile unit or attackable structure at the given tile
---@param gx integer
---@param gy integer
---@return table|nil
function Commander:findHostileAtTile(gx, gy)
    if not _G.allObjectsAtGlobal then
        return nil
    end
    local probe = { faction = Factions.PLAYER, health = 1 }
    local objects = _G.allObjectsAtGlobal(gx, gy)
    local Soldier = require("objects.Units.Soldier")
    local Lord = require("objects.Units.Lord")
    local Structure = require("objects.Structure")
    local fallbackStructure = nil
    for _, obj in ipairs(objects) do
        if obj.class and Factions.isHostile(probe, obj) then
            local isSoldierOrLord = obj.class == Lord or (obj.class.isSubclassOf and (
                obj.class:isSubclassOf(Soldier) or obj.class:isSubclassOf(Lord)
            ))
            if isSoldierOrLord then
                return obj
            elseif not fallbackStructure and obj.class.isSubclassOf and obj.class:isSubclassOf(Structure) then
                fallbackStructure = obj
            end
        end
    end
    return fallbackStructure
end

---sets the stance on all currently selected living units
---@param stance string "stand_ground" | "defensive" | "aggressive"
function Commander:setStance(stance)
    self:pruneDeadUnits()
    for _, unit in ipairs(self.selectedUnits) do
        if unit.setStance then
            unit:setStance(stance)
        end
    end
end

---stops all currently selected living units
function Commander:stopSelected()
    self.commandMode = nil
    self:clearDigDrag()
    self:clearWaypoints()
    self:pruneDeadUnits()
    for _, unit in ipairs(self.selectedUnits) do
        if unit.stop then
            unit:stop()
        end
    end
end

---disbands and removes all currently selected units cleanly
function Commander:disbandSelected()
    self.commandMode = nil
    self:clearDigDrag()
    self:clearWaypoints()
    local unitsToDisband = {}
    for i, unit in ipairs(self.selectedUnits) do
        unitsToDisband[i] = unit
    end
    self.selectedUnits = {}
    self.selectedUnitsByType = {}
    for _, unit in ipairs(unitsToDisband) do
        if unit and not unit.toBeDeleted then
            if unit.die then
                unit:die()
            end
            if unit.finishDeath and not unit.toBeDeleted then
                unit:finishDeath()
            end
        end
    end
    if _G.bus then
        _G.bus.emit(Events.OnUnitsDeselected)
    end
end

---enters click-to-attack-move command mode
function Commander:beginAttackMoveMode()
    self:clearDigDrag()
    self.commandMode = "attack_move"
end

---issues an attack-move order to all selected units
---@param gx integer
---@param gy integer
function Commander:issueAttackMove(gx, gy)
    self.commandMode = nil
    self:clearWaypoints()
    self:pruneDeadUnits()
    if #self.selectedUnits == 0 then
        return
    end
    local positions = self:floodfill(gx, gy, #self.selectedUnits)
    for idx, unit in ipairs(self.selectedUnits) do
        if not positions[idx] then
            break
        end
        if unit.attackMove then
            unit:attackMove(positions[idx][1], positions[idx][2])
        end
    end
end

---finds a living friendly BoilingOilPot at the given tile
---@param gx integer
---@param gy integer
---@return table|nil
function Commander:findFriendlyOilPotAtTile(gx, gy)
    if not _G.state or not _G.state.object or not _G.objectFromClassAtGlobal then
        return nil
    end
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(gx, gy) then
        return nil
    end
    local pot = _G.objectFromClassAtGlobal(gx, gy, "BoilingOilPot")
    if pot and not pot.toBeDeleted and (pot.health or 1) > 0
        and (pot.faction == nil or pot.faction == Factions.PLAYER) then
        return pot
    end
    return nil
end

---finds a living climbable wall (StoneWall or WalkableWoodenWall) at the given tile
---@param gx integer
---@param gy integer
---@return table|nil
function Commander:findClimbableWallAtTile(gx, gy)
    if not _G.state or not _G.state.object then
        return nil
    end
    local SiegeLadder = require("objects.Structures.SiegeLadder")
    return SiegeLadder.static.findClimbableWallAt(gx, gy)
end

---enters click-to-assign-oil-pot command mode for selected Engineers
function Commander:beginAssignOilPotMode()
    self:clearDigDrag()
    self.commandMode = "assign_oil_pot"
end

---orders an available selected Engineer to crew the friendly BoilingOilPot at (gx, gy)
---@param gx integer
---@param gy integer
---@return boolean ordered
function Commander:issueAssignOilPot(gx, gy)
    self.commandMode = nil
    self:pruneDeadUnits()
    local pot = self:findFriendlyOilPotAtTile(gx, gy)
    if not pot then
        return false
    end
    local candidate = nil
    for _, unit in ipairs(self.selectedUnits) do
        if unit.orderCrewOilPot then
            if unit.state ~= "Operating oil" then
                candidate = unit
                break
            elseif not candidate then
                candidate = unit
            end
        end
    end
    if candidate then
        return candidate:orderCrewOilPot(pot) == true
    end
    return false
end

---enters click-to-patrol command mode
function Commander:beginPatrolMode()
    self:clearDigDrag()
    self.commandMode = "patrol"
end

---clears active dig-moat drag coordinates
function Commander:clearDigDrag()
    self.digDragActive = false
    self.digDragStartGX = nil
    self.digDragStartGY = nil
    self.digDragEndGX = nil
    self.digDragEndGY = nil
end

---enters click-or-drag dig-moat / fill-moat / undermine command mode for selected Diggers
function Commander:beginDigMode()
    self:clearDigDrag()
    self.isDown = false
    self.commandMode = "dig_moat"
end

---returns living selected Diggers capable of moat and sapping orders
---@return table[] diggers
function Commander:getSelectedDiggers()
    local diggers = {}
    for _, unit in ipairs(self.selectedUnits or {}) do
        if Factions.isAlive(unit) and unit.orderDigMoat then
            diggers[#diggers + 1] = unit
        end
    end
    return diggers
end

local function getFortAlertText(key, fallback)
    local lc = package.loaded["objects.Controllers.LanguageController"]
    local alerts = lc and lc.lines and lc.lines.fortifications and lc.lines.fortifications.alerts
    local val = alerts and alerts[key]
    if type(val) == "string" and val ~= "" then
        return val
    end
    return fallback
end

---shows a non-fatal warning message via the warning tooltip when loaded
---@param message string
function Commander:showCommandWarning(message)
    self.lastWarning = message
    local tooltip = package.loaded["states.ui.warning_tooltip"]
    if tooltip and tooltip.ShowTooltip then
        tooltip:ShowTooltip(message)
    end
end

---returns true if an unfilled living Moat sits at (gx, gy)
---@param gx integer
---@param gy integer
---@return boolean
function Commander:isUnfilledMoatAt(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    if _G.DefenseController and _G.DefenseController.getMoatAt then
        local m = _G.DefenseController:getMoatAt(tx, ty)
        if m and not m.toBeDeleted and not m.filled then
            return true
        end
    end
    if _G.state and _G.state.object and _G.objectFromClassAtGlobal then
        local m = _G.objectFromClassAtGlobal(tx, ty, "Moat")
        if m and not m.toBeDeleted and not m.filled then
            return true
        end
    end
    return false
end

---finds a living non-moat, non-attachment parent Structure at (gx, gy)
---@param gx integer
---@param gy integer
---@return table|nil
function Commander:findStructureAtTile(gx, gy)
    if not _G.state or not _G.state.object or not _G.allObjectsFromSubclassAtGlobal then
        return nil
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return nil
    end
    local Structure = require("objects.Structure")
    local structs = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
    for i = 1, #structs do
        local s = structs[i]
        if s and not s.toBeDeleted then
            local parent = s.parent or s
            if parent and parent["_ref"] and _G.state.dereferenceObject then
                parent = _G.state:dereferenceObject(parent)
            end
            if parent and not parent.toBeDeleted and parent.class
                and not parent.class.IS_WALL_ATTACHMENT and parent.class.name ~= "Moat" then
                return parent
            end
        end
    end
    return nil
end

---returns true if (gx, gy) lies inside the Keep's protected moat buffer
---@param gx integer
---@param gy integer
---@return boolean
function Commander:isKeepProtectedForMoat(gx, gy)
    local state = _G.state
    if not state then
        return false
    end
    local kx = state.keepX or 0
    local ky = state.keepY or 0
    if kx == 0 and ky == 0 then
        return false
    end
    local kw, kh = 7, 7
    local keepStruct = self:findStructureAtTile(kx, ky)
    if keepStruct and keepStruct.class then
        kw = keepStruct.class.WIDTH or kw
        kh = keepStruct.class.LENGTH or kh
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    return tx >= kx - 1 and tx <= kx + kw and ty >= ky - 1 and ty <= ky + kh
end

---returns true if (gx, gy) is clear flat ground suitable for digging a moat
---@param gx integer
---@param gy integer
---@return boolean
function Commander:canDigMoatTile(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    if not self:isInBounds(tx, ty) then
        return false
    end
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return false
    end
    local map = _G.state and _G.state.map
    if not map then
        return false
    end
    if self:isKeepProtectedForMoat(tx, ty) then
        return false
    end
    if self:isUnfilledMoatAt(tx, ty) then
        return false
    end
    if self:findStructureAtTile(tx, ty) then
        return false
    end
    if map.terrainGrid and map.terrainGridSynced and map.canBuildFootprint then
        local ok = map:canBuildFootprint(tx, ty, 1, 1, false)
        if not ok then
            return false
        end
    end
    if map.isWaterAt and map:isWaterAt(tx, ty) then
        return false
    end
    if map:getWalkable(tx, ty) ~= 0 then
        return false
    end
    if map.getWalkingHeight and (map:getWalkingHeight(tx, ty) or 0) > 0 then
        return false
    end
    if map.getOverpassHeight and (map:getOverpassHeight(tx, ty) or 0) > 0 then
        return false
    end
    if map.heightmap and _G.getLocalCoordinatesFromGlobal then
        local cx, cy, lx, ly = _G.getLocalCoordinatesFromGlobal(tx, ty)
        local h = map.heightmap[cx] and map.heightmap[cx][cy] and map.heightmap[cx][cy][lx]
            and (map.heightmap[cx][cy][lx][ly] or 0) or 0
        local offsets = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for i = 1, 4 do
            local nx, ny = tx + offsets[i][1], ty + offsets[i][2]
            if not _G.isGlobalCoordInsideMap or _G.isGlobalCoordInsideMap(nx, ny) then
                local ncx, ncy, nlx, nly = _G.getLocalCoordinatesFromGlobal(nx, ny)
                local nh = map.heightmap[ncx] and map.heightmap[ncx][ncy] and map.heightmap[ncx][ncy][nlx]
                    and (map.heightmap[ncx][ncy][nlx][nly] or 0) or 0
                if nh < h then
                    return false
                end
            end
        end
    end
    return true
end

---traces a Bresenham tile line between two global tile coordinates
---@param x1 integer
---@param y1 integer
---@param x2 integer
---@param y2 integer
---@return table[] tiles
function Commander:getDigLineTiles(x1, y1, x2, y2)
    local raw = bresenham.line(math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2))
    local tiles = {}
    for i = 1, #raw do
        tiles[i] = { gx = raw[i][1], gy = raw[i][2] }
    end
    return tiles
end

---classifies a dig-mode click or drag line into undermine, fill_moat, or dig_moat
---@param startGX integer
---@param startGY integer
---@param endGX integer
---@param endGY integer
---@return table plan
function Commander:classifyDigLine(startGX, startGY, endGX, endGY)
    local sx, sy = math.floor(startGX), math.floor(startGY)
    local ex, ey = math.floor(endGX), math.floor(endGY)
    local allTiles = self:getDigLineTiles(sx, sy, ex, ey)
    if #allTiles == 1 then
        local struct = self:findStructureAtTile(sx, sy)
        if struct then
            return { mode = "undermine", structure = struct, tiles = allTiles, allTiles = allTiles }
        end
    end
    local fillTiles = {}
    local digTiles = {}
    for i = 1, #allTiles do
        local t = allTiles[i]
        if self:isUnfilledMoatAt(t.gx, t.gy) then
            fillTiles[#fillTiles + 1] = t
        elseif self:canDigMoatTile(t.gx, t.gy) then
            digTiles[#digTiles + 1] = t
        end
    end
    if self:isUnfilledMoatAt(sx, sy) or (#fillTiles > 0 and #digTiles == 0) then
        return { mode = "fill_moat", tiles = fillTiles, allTiles = allTiles }
    end
    return { mode = "dig_moat", tiles = digTiles, allTiles = allTiles }
end

---executes a dig-mode click or drag line across selected Diggers without altering selection
---@param startGX integer
---@param startGY integer
---@param endGX integer
---@param endGY integer
---@return boolean ordered, string|nil result
function Commander:issueDigAction(startGX, startGY, endGX, endGY)
    self.commandMode = nil
    self:clearDigDrag()
    self:pruneDeadUnits()
    local diggers = self:getSelectedDiggers()
    if #diggers == 0 then
        return false, "no_diggers"
    end
    local plan = self:classifyDigLine(startGX, startGY, endGX, endGY)
    if plan.mode == "undermine" then
        local anyOrdered = false
        local firstErr = nil
        for i = 1, #diggers do
            local ok, err = diggers[i]:orderUndermine(plan.structure)
            if ok then
                anyOrdered = true
            elseif not firstErr then
                firstErr = err
            end
        end
        if not anyOrdered then
            if firstErr == "blocked_by_moat" then
                self:showCommandWarning(getFortAlertText("sapBlockedByMoat", "Moat blocks undermining - fill it first."))
            elseif firstErr == "unsappable_fortification" then
                self:showCommandWarning(getFortAlertText("unsappableTarget", "Cannot undermine this fortification."))
            end
            return false, firstErr
        end
        return true, "undermine"
    end
    if #plan.tiles == 0 then
        return false, "no_valid_tiles"
    end
    local buckets = {}
    for i = 1, #diggers do
        buckets[i] = {}
    end
    for idx = 1, #plan.tiles do
        local dIdx = ((idx - 1) % #diggers) + 1
        buckets[dIdx][#buckets[dIdx] + 1] = plan.tiles[idx]
    end
    local anyOrdered = false
    for i = 1, #diggers do
        if #buckets[i] > 0 then
            local ok
            if plan.mode == "fill_moat" then
                ok = diggers[i]:orderFillMoat(buckets[i])
            else
                ok = diggers[i]:orderDigMoat(buckets[i])
            end
            if ok then
                anyOrdered = true
            end
        end
    end
    return anyOrdered, plan.mode
end

---issues a patrol order to all selected units
---@param gx integer
---@param gy integer
function Commander:issuePatrol(gx, gy)
    self.commandMode = nil
    self:clearWaypoints()
    self:pruneDeadUnits()
    if #self.selectedUnits == 0 then
        return
    end
    local positions = self:floodfill(gx, gy, #self.selectedUnits)
    for idx, unit in ipairs(self.selectedUnits) do
        if not positions[idx] then
            break
        end
        if unit.patrol then
            unit:patrol(positions[idx][1], positions[idx][2])
        end
    end
end

---clears waypoints from memory
function Commander:clearWaypoints()
    for _, v in ipairs(self.waypointFloats) do
        v:remove()
    end
    self.waypointFloats = {}
end

---returns true if the position is within map bounds
---@param gx integer The global X tile position
---@param gy integer The global Y tile position
---@return boolean isInBounds
function Commander:isInBounds(gx, gy)
    if (gx < 0 or gy < 0
            or gx > _G.chunkWidth * _G.chunksWide
            or gy > _G.chunkHeight * _G.chunksHigh) then
        return false
    end
    return true
end

---resolves whether a click on (gx, gy) targets layer 1 (gatehouse arch overpass) or layer 0
---@param gx integer
---@param gy integer
---@return integer layer 0 or 1
function Commander:resolveClickTargetLayer(gx, gy)
    local map = _G.state and _G.state.map
    if not map or not map.getOverpassHeight then
        return 0
    end
    if map:getOverpassHeight(gx, gy) <= 0 then
        return 0
    end
    local hasClimber = false
    local hasElevatedClimber = false
    for _, unit in ipairs(self.selectedUnits or {}) do
        if Factions.isAlive(unit) and unit.canClimb and unit:canClimb() then
            hasClimber = true
            local wh = unit.getWalkingHeight and unit:getWalkingHeight() or 0
            if wh >= 24 then
                hasElevatedClimber = true
            end
        end
    end
    if not hasClimber then
        return 0
    end
    if map:getWalkable(gx, gy) == 1 then
        return 1
    end
    if hasElevatedClimber then
        return 1
    end
    return 0
end

---generates a list of positions from the center of X,Y with layer- and elevation-aware floodfill
---@param x integer The global X tile position
---@param y integer The global Y tile position
---@param unitCount integer Determines how large the floodfill should be
---@param targetLayer integer|nil Optional starting layer (0 or 1)
---@return table<integer, integer>[] positions List of positions ({ x, y } for layer 0, { x, y, 1 } for layer 1)
function Commander:floodfill(x, y, unitCount, targetLayer)
    local stack = queue:new()
    local visited = { [0] = {}, [1] = {} }
    local positions = {}
    local map = _G.state and _G.state.map
    if not map then
        return positions
    end
    local startLayer = targetLayer or 0
    local maxStep = 28

    local function isWalkableOnLayer(tx, ty, layer)
        if not self:isInBounds(tx, ty) then
            return false
        end
        if map.isLayerWalkable then
            return map:isLayerWalkable(tx, ty, layer)
        end
        return map:getWalkable(tx, ty) == 0
    end

    local function effectiveHeight(tx, ty, layer)
        if map.getEffectiveWalkingHeight then
            return map:getEffectiveWalkingHeight(tx, ty, layer)
        end
        if map.getWalkingHeight then
            return map:getWalkingHeight(tx, ty)
        end
        return 0
    end

    local function markVisited(tx, ty, layer)
        local layerMap = visited[layer]
        if not layerMap[tx] then
            layerMap[tx] = {}
        end
        layerMap[tx][ty] = true
    end

    local function isVisited(tx, ty, layer)
        local layerMap = visited[layer]
        return layerMap and layerMap[tx] and layerMap[tx][ty] == true
    end

    local function makePos(tx, ty, layer)
        if layer == 1 then
            return { tx, ty, 1 }
        end
        return { tx, ty }
    end

    if not isWalkableOnLayer(x, y, startLayer) or unitCount <= 0 then
        return positions
    end

    local baseH = effectiveHeight(x, y, startLayer)
    local stayElevated = baseH >= 24
    local stayGround = baseH == 0
    local hasOverpass = map.getOverpassHeight ~= nil
    local offsets = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

    stack:push({ x, y, startLayer })
    markVisited(x, y, startLayer)
    positions[1] = makePos(x, y, startLayer)
    unitCount = unitCount - 1

    while (not stack:isEmpty()) and unitCount > 0 do
        local p = stack:pop()
        if not p then return positions end
        local cx, cy, cl = p[1], p[2], p[3]
        local ch = effectiveHeight(cx, cy, cl)
        for i = 1, 4 do
            local nx, ny = cx + offsets[i][1], cy + offsets[i][2]
            local maxLayer = (hasOverpass and not stayGround) and 1 or 0
            for nl = 0, maxLayer do
                if not isVisited(nx, ny, nl) and isWalkableOnLayer(nx, ny, nl) then
                    local nh = effectiveHeight(nx, ny, nl)
                    local heightOk = math.abs(ch - nh) <= maxStep
                    if stayElevated then
                        heightOk = heightOk and nh >= 24
                    elseif stayGround then
                        heightOk = heightOk and nh == 0
                    end
                    if heightOk then
                        stack:push({ nx, ny, nl })
                        markVisited(nx, ny, nl)
                        positions[#positions + 1] = makePos(nx, ny, nl)
                        unitCount = unitCount - 1
                        if unitCount == 0 then
                            return positions
                        end
                    end
                end
            end
        end
    end
    return positions
end

---handles mousepresses
---@return boolean consumed whether the mouse press should be propagated to other controllers
function Commander:mousepressed(x, y, button)
    if button == 1 and not _G.BuildController.active and not _G.DestructionController.active and not _G.BrushController.active then
        if self.commandMode then
            local gx, gy = _G.getTerrainTileOnMouse(x, y)
            self._consumeLeftRelease = true
            self.isDown = false
            if self.commandMode == "attack_move" then
                self:issueAttackMove(gx, gy)
                return true
            elseif self.commandMode == "patrol" then
                self:issuePatrol(gx, gy)
                return true
            elseif self.commandMode == "assign_oil_pot" then
                self:issueAssignOilPot(gx, gy)
                return true
            elseif self.commandMode == "dig_moat" then
                self.digDragActive = true
                self.digDragStartGX, self.digDragStartGY = gx, gy
                self.digDragEndGX, self.digDragEndGY = gx, gy
                return true
            end
            self.commandMode = nil
            return true
        end
        self.initialMX, self.initialMY = x, y
        self.initialPressGX, self.initialPressGY = _G.getTerrainTileOnMouse(x, y)
        self.isDown = true
        return true
    elseif button == 2 and self.commandMode then
        self.commandMode = nil
        self:clearDigDrag()
        self._consumeRightRelease = true
        return true
    end
    return false
end

---handles mousereleases
---@return boolean consumed whether the mouse release should be propagated to other controllers
function Commander:mousereleased(x, y, button)
    if button == 1 then
        if self.digDragActive then
            local endGX, endGY = _G.getTerrainTileOnMouse(x, y)
            self._consumeLeftRelease = false
            self.isDown = false
            self:issueDigAction(self.digDragStartGX, self.digDragStartGY, endGX, endGY)
            return true
        end
        if self._consumeLeftRelease then
            self._consumeLeftRelease = false
            self.isDown = false
            return true
        end
        if self.isDown then self.isDown = false else return false end
        local finalPressGX, finalPressGY = _G.getTerrainTileOnMouse(x, y)
        self:selectUnitsInArea(self.initialPressGX, self.initialPressGY, finalPressGX, finalPressGY)
        return true
    elseif button == 2 then
        if self._consumeRightRelease then
            self._consumeRightRelease = false
            return true
        end
        if #self.selectedUnits <= 0 then
            return false
        end
        self.commandMode = nil
        self:clearDigDrag()
        self:clearWaypoints()
        self:pruneDeadUnits()
        if #self.selectedUnits == 0 then
            return false
        end
        local pressGX, pressGY = _G.getTerrainTileOnMouse(x, y)
        local enemy = self:findHostileAtTile(pressGX, pressGY)
        if enemy then
            local blockedByMoatWarned = false
            for _, unit in ipairs(self.selectedUnits) do
                if unit.orderUndermine and unit.canUndermine and unit:canUndermine(enemy) then
                    local ok, err = unit:orderUndermine(enemy)
                    if not ok and err == "blocked_by_moat" and not blockedByMoatWarned then
                        blockedByMoatWarned = true
                        self:showCommandWarning(getFortAlertText("sapBlockedByMoat", "Moat blocks undermining - fill it first."))
                    end
                elseif unit.attackTarget then
                    unit:attackTarget(enemy)
                end
            end
            return true
        end
        if self:isUnfilledMoatAt(pressGX, pressGY) then
            local diggers = self:getSelectedDiggers()
            if #diggers > 0 then
                local orderedFill = false
                local tileList = { { gx = math.floor(pressGX), gy = math.floor(pressGY) } }
                for i = 1, #diggers do
                    if diggers[i]:orderFillMoat(tileList) then
                        orderedFill = true
                    end
                end
                if orderedFill then
                    return true
                end
            end
        end
        local oilPot = self:findFriendlyOilPotAtTile(pressGX, pressGY)
        if oilPot then
            local candidate = nil
            for _, unit in ipairs(self.selectedUnits) do
                if unit.orderCrewOilPot then
                    if unit.state ~= "Operating oil" then
                        candidate = unit
                        break
                    elseif not candidate then
                        candidate = unit
                    end
                end
            end
            if candidate and candidate:orderCrewOilPot(oilPot) then
                return true
            end
        end
        local climbableWall = self:findClimbableWallAtTile(pressGX, pressGY)
        if climbableWall then
            local orderedWallAction = false
            for _, unit in ipairs(self.selectedUnits) do
                if unit.hasLadder and unit.orderPlaceLadder then
                    if unit:orderPlaceLadder(climbableWall) then
                        orderedWallAction = true
                    end
                elseif unit.orderDockWall and unit.isCrewed and unit:isCrewed() then
                    if unit:orderDockWall(climbableWall) then
                        orderedWallAction = true
                    end
                end
            end
            if orderedWallAction then
                return true
            end
        end
        local targetLayer = self:resolveClickTargetLayer(pressGX, pressGY)
        local positions = self:floodfill(pressGX, pressGY, #self.selectedUnits, targetLayer)
        local newSelectedUnitsOrder = {}
        local pendingMoves = {}
        for idx, unit in ipairs(self.selectedUnits) do
            if not positions[idx] then break end
            local posLayer = positions[idx][3] or 0
            local wpFloat = WaypointFloat:new(positions[idx][1], positions[idx][2], posLayer)
            self.waypointFloats[#self.waypointFloats + 1] = wpFloat
            newSelectedUnitsOrder[#newSelectedUnitsOrder + 1] = unit
            pendingMoves[#pendingMoves + 1] = {
                unit = unit,
                gx = positions[idx][1],
                gy = positions[idx][2],
                layer = posLayer,
                waypointFloat = wpFloat,
            }
        end
        local totalUnits = #pendingMoves
        local settledUnits = {}
        local readyUnits = {}
        local function makeOnWaypointReady(moveUnit)
            return function(ready)
                if settledUnits[moveUnit] then
                    return
                end
                settledUnits[moveUnit] = true
                if ready ~= false then
                    readyUnits[moveUnit] = true
                end
                totalUnits = totalUnits - 1
                if totalUnits <= 0 then
                    for _, v in ipairs(newSelectedUnitsOrder) do
                        if readyUnits[v] and Factions.isAlive(v)
                            and v.state ~= "Attacking"
                            and v.state ~= "Attack moving"
                            and v.state ~= "Patrolling" then
                            v.state = "Going to waypoint"
                        end
                    end
                end
            end
        end
        for _, move in ipairs(pendingMoves) do
            move.unit:gotoUserWaypoint(
                move.gx, move.gy, move.waypointFloat, makeOnWaypointReady(move.unit), move.layer
            )
        end
    end
    return false
end

---selects units in a rectangle area
---@param x1 integer Global position
---@param y1 integer Global position
---@param x2 integer Global position
---@param y2 integer Global position
function Commander:selectUnitsInArea(x1, y1, x2, y2)
    self.selectedUnits = {}
    self.selectedUnitsByType = {}
    local Soldier = require("objects.Units.Soldier")
    local tileStartX, tileStartY, tileEndX, tileEndY = x1, y1, x2, y2

    local firstRow = math.min(tileStartX + tileStartY, tileEndX + tileEndY)
    local lastRow = math.max(tileStartX + tileStartY, tileEndX + tileEndY)

    local firstColumn = math.min(tileStartX - tileStartY, tileEndX - tileEndY)
    local lastColumn = math.max(tileStartX - tileStartY, tileEndX - tileEndY)

    for row = firstRow, lastRow do
        local shift = bit.band(bit.bxor(row, firstColumn), 1)
        for column = firstColumn + shift, lastColumn, 2 do
            local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
            local units = _G.allObjectsFromSubclassAtGlobal(xx, yy, Soldier)
            for _, unit in ipairs(units) do
                if unit.faction == Factions.PLAYER and Factions.isAlive(unit) then
                    self.selectedUnits[#self.selectedUnits + 1] = unit
                    if not self.selectedUnitsByType[unit.class.name] then
                        self.selectedUnitsByType[unit.class.name] = { unit }
                    else
                        table.insert(self.selectedUnitsByType[unit.class.name], unit)
                    end
                end
            end
        end
    end
    if next(self.selectedUnitsByType) == nil then
        _G.bus.emit(Events.OnUnitsDeselected)
    else
        _G.bus.emit(Events.OnUnitsSelected, self.selectedUnitsByType)
    end
end

local HEALTHBARS = {
    REGULAR = {
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (1).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (2).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (3).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (4).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (5).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (6).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (7).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (8).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (9).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (10).png"),
        love.graphics.newImage("assets/ui/healthbars/regular/healthbar_regular (11).png")
    }
}

---draws selection rectangle in absolute position
function Commander:drawMouse()
    if self.isDown and love and love.graphics and love.graphics.rectangle then
        love.graphics.rectangle("line", self.initialMX, self.initialMY, love.mouse.getX() - self.initialMX, love.mouse.getY() - self.initialMY)
    end
end

---draws a single healthbar above a world coordinate
---@param gx number
---@param gy number
---@param health number
---@param maxHealth number
---@param elevationLayer number|nil
function Commander:drawHealthbar(gx, gy, health, maxHealth, elevationLayer)
    local tileGX, tileGY = math.floor(gx), math.floor(gy)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(tileGX, tileGY)
    local walkingHeight = 0
    local map = _G.state.map
    if map.getEffectiveWalkingHeight then
        walkingHeight = map:getEffectiveWalkingHeight(tileGX, tileGY, elevationLayer or 0)
    elseif map.walkingHeightmap and map.walkingHeightmap[tileGX] then
        walkingHeight = map.walkingHeightmap[tileGX][tileGY] or 0
    end
    local elevationOffsetY = (map.heightmap[cx][cy][x][y] or 0) * 2 - walkingHeight
    local fx = _G.IsoToScreenX(gx, gy) - _G.state.viewXview - ((_G.IsoToScreenX(gx, gy)) - _G.state.viewXview) * (1 - _G.state.scaleX)
    local fy = _G.IsoToScreenY(gx, gy) - _G.state.viewYview - ((_G.IsoToScreenY(gx, gy)) - _G.state.viewYview) * (1 - _G.state.scaleX)
    local safeMax = (maxHealth and maxHealth > 0) and maxHealth or 100
    local ratio = health / safeMax
    local barIndex = math.max(1, math.min(#HEALTHBARS.REGULAR, math.ceil(ratio * #HEALTHBARS.REGULAR)))

    love.graphics.draw(
        HEALTHBARS.REGULAR[barIndex],
        fx,
        fy + (-elevationOffsetY - 50) * _G.state.scaleX,
        0, _G.state.scaleX
    )
end

---draws a diamond preview tile for dig/fill/undermine line feedback
---@param gx integer
---@param gy integer
---@param r number
---@param g number
---@param b number
---@param a number
function Commander:drawDigPreviewTile(gx, gy, r, g, b, a)
    if not love or not love.graphics or not love.graphics.polygon or not _G.state or not _G.state.map then
        return
    end
    local cx, cy, lx, ly = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local hm = _G.state.map.heightmap
    local elev = (hm and hm[cx] and hm[cx][cy] and hm[cx][cy][lx] and (hm[cx][cy][lx][ly] or 0) or 0) * 2
    local scale = _G.state.scaleX or 1
    local sx = _G.IsoToScreenX(gx, gy)
    local sy = _G.IsoToScreenY(gx, gy)
    local fx = sx - _G.state.viewXview - (sx - _G.state.viewXview) * (1 - scale)
    local fy = sy - _G.state.viewYview - (sy - _G.state.viewYview) * (1 - scale) - elev * scale
    local hw, hh = 16 * scale, 8 * scale
    local verts = {
        fx, fy - hh,
        fx + hw, fy,
        fx, fy + hh,
        fx - hw, fy,
    }
    love.graphics.setColor(r, g, b, a)
    love.graphics.polygon("fill", verts)
    love.graphics.setColor(r, g, b, math.min(1, a + 0.35))
    love.graphics.polygon("line", verts)
end

---draws the active dig-moat Bresenham line preview
function Commander:drawDigPreview()
    if self.commandMode ~= "dig_moat" or not love or not love.graphics or not love.graphics.setColor then
        return
    end
    local sx, sy, ex, ey
    if self.digDragActive and self.digDragStartGX ~= nil and self.digDragStartGY ~= nil then
        sx, sy = self.digDragStartGX, self.digDragStartGY
        if love.mouse and love.mouse.getPosition and _G.getTerrainTileOnMouse then
            local mx, my = love.mouse.getPosition()
            ex, ey = _G.getTerrainTileOnMouse(mx, my)
        else
            ex, ey = self.digDragEndGX or sx, self.digDragEndGY or sy
        end
    elseif love.mouse and love.mouse.getPosition and _G.getTerrainTileOnMouse then
        local mx, my = love.mouse.getPosition()
        sx, sy = _G.getTerrainTileOnMouse(mx, my)
        ex, ey = sx, sy
    else
        return
    end
    if sx == nil or sy == nil or ex == nil or ey == nil then
        return
    end
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local plan = self:classifyDigLine(sx, sy, ex, ey)
    if plan.mode == "undermine" and plan.structure then
        local diggers = self:getSelectedDiggers()
        local valid = false
        if #diggers > 0 and diggers[1]:canUndermine(plan.structure) then
            local ax = diggers[1]:findApproachTileForSap(plan.structure)
            valid = ax ~= nil
        end
        local w = (plan.structure.class and plan.structure.class.WIDTH) or 1
        local l = (plan.structure.class and plan.structure.class.LENGTH) or 1
        for dx = 0, w - 1 do
            for dy = 0, l - 1 do
                if valid then
                    self:drawDigPreviewTile(plan.structure.gx + dx, plan.structure.gy + dy, 0.95, 0.72, 0.18, 0.45)
                else
                    self:drawDigPreviewTile(plan.structure.gx + dx, plan.structure.gy + dy, 0.95, 0.25, 0.2, 0.45)
                end
            end
        end
    else
        local validLookup = {}
        for i = 1, #plan.tiles do
            local t = plan.tiles[i]
            validLookup[t.gx .. "," .. t.gy] = true
        end
        for i = 1, #plan.allTiles do
            local t = plan.allTiles[i]
            if validLookup[t.gx .. "," .. t.gy] then
                if plan.mode == "fill_moat" then
                    self:drawDigPreviewTile(t.gx, t.gy, 0.95, 0.72, 0.18, 0.45)
                else
                    self:drawDigPreviewTile(t.gx, t.gy, 0.15, 0.85, 0.95, 0.45)
                end
            else
                self:drawDigPreviewTile(t.gx, t.gy, 0.95, 0.25, 0.2, 0.3)
            end
        end
    end
    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

---draws the healthbars in relative position
function Commander:draw()
    for struct in pairs(self.damagedStructures) do
        if struct.toBeDeleted or not struct.health or struct.health <= 0
            or not struct.maxHealth or struct.health >= struct.maxHealth then
            self.damagedStructures[struct] = nil
        else
            local w = (struct.class and struct.class.WIDTH) or 1
            local l = (struct.class and struct.class.LENGTH) or 1
            local centerGX = struct.gx + (w - 1) * 0.5
            local centerGY = struct.gy + (l - 1) * 0.5
            self:drawHealthbar(centerGX, centerGY, struct.health, struct.maxHealth)
        end
    end
    if self.commandMode == "dig_moat" then
        self:drawDigPreview()
    end
    if #self.selectedUnits == 0 then
        return
    end
    for _, v in ipairs(self.waypointFloats) do
        v:draw()
    end
    for _, unit in ipairs(self.selectedUnits) do
        if Factions.isAlive(unit) then
            self:drawHealthbar(unit.gx, unit.gy, unit.health, unit.maxHealth, unit.elevationLayer)
        end
    end
end

---@type Commander
local commander = Commander:new()
_G.bus.on(Events.OnStructureDamaged, function(target, _, _, health, maxHealth)
    if target and not target.toBeDeleted and health and maxHealth and health > 0 and health < maxHealth then
        commander.damagedStructures[target] = true
    elseif target then
        commander.damagedStructures[target] = nil
    end
end)
return commander
