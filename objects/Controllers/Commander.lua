local anim = require("libraries.anim8")
local queue = require("libraries.queue")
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
function WaypointFloat:initialize(gx, gy)
    self.animation = anim.newAnimation(waypointQuads, 0.05)
    self.gx, self.gy = gx, gy
    self.active = true
end

function WaypointFloat:draw()
    if not self.active or not self.animation then return false end
    self.animation:update(_G.dt or 0)
    local gx, gy = self.gx, self.gy
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local elevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2 - _G.state.map.walkingHeightmap[self.gx][self.gy]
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

---enters click-to-patrol command mode
function Commander:beginPatrolMode()
    self.commandMode = "patrol"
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

---generates a list of positions from the center of X,Y with floodfill
---@param x integer The global X tile position
---@param y integer The global Y tile position
---@param unitCount integer Determines how large the floodfill should be
---@return table<integer, integer>[] positions List of positions
function Commander:floodfill(x, y, unitCount)
    local stack = queue:new()
    local visited = newAutotable(2)
    local positions = {}
    if self:isInBounds(x, y) and _G.state.map:getWalkable(x, y) == 0 then
        stack:push({ x, y })
        visited[x][y] = true
        positions = { { x, y } }
        unitCount = unitCount - 1
    end
    while (not stack:isEmpty()) and unitCount > 0 do
        local p = stack:pop()
        if not p then return positions end
        x, y = p[1], p[2]
        if self:isInBounds(x + 1, y) and not visited[x + 1][y] and _G.state.map:getWalkable(x + 1, y) == 0 then
            stack:push({ x + 1, y })
            visited[x + 1][y] = true
            positions[#positions + 1] = { x + 1, y }
            unitCount = unitCount - 1
            if unitCount == 0 then return positions end
        end
        if self:isInBounds(x - 1, y) and not visited[x - 1][y] and _G.state.map:getWalkable(x - 1, y) == 0 then
            stack:push({ x - 1, y })
            visited[x - 1][y] = true
            positions[#positions + 1] = { x - 1, y }
            unitCount = unitCount - 1
            if unitCount == 0 then return positions end
        end
        if self:isInBounds(x, y + 1) and not visited[x][y + 1] and _G.state.map:getWalkable(x, y + 1) == 0 then
            stack:push({ x, y + 1 })
            visited[x][y + 1] = true
            positions[#positions + 1] = { x, y + 1 }
            unitCount = unitCount - 1
            if unitCount == 0 then return positions end
        end
        if self:isInBounds(x, y - 1) and not visited[x][y - 1] and _G.state.map:getWalkable(x, y - 1) == 0 then
            stack:push({ x, y - 1 })
            visited[x][y - 1] = true
            positions[#positions + 1] = { x, y - 1 }
            unitCount = unitCount - 1
            if unitCount == 0 then return positions end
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
            if self.commandMode == "attack_move" then
                self:issueAttackMove(gx, gy)
                return true
            elseif self.commandMode == "patrol" then
                self:issuePatrol(gx, gy)
                return true
            end
        end
        self.initialMX, self.initialMY = x, y
        self.initialPressGX, self.initialPressGY = _G.getTerrainTileOnMouse(x, y)
        self.isDown = true
        return true
    elseif button == 2 and self.commandMode then
        self.commandMode = nil
    end
    return false
end

---handles mousereleases
---@return boolean consumed whether the mouse release should be propagated to other controllers
function Commander:mousereleased(x, y, button)
    if button == 1 then
        if self.isDown then self.isDown = false else return false end
        local finalPressGX, finalPressGY = _G.getTerrainTileOnMouse(x, y)
        self:selectUnitsInArea(self.initialPressGX, self.initialPressGY, finalPressGX, finalPressGY)
        return true
    elseif button == 2 and #self.selectedUnits > 0 then
        self.commandMode = nil
        self:clearWaypoints()
        self:pruneDeadUnits()
        if #self.selectedUnits == 0 then
            return false
        end
        local pressGX, pressGY = _G.getTerrainTileOnMouse(x, y)
        local enemy = self:findHostileAtTile(pressGX, pressGY)
        if enemy then
            for _, unit in ipairs(self.selectedUnits) do
                if unit.attackTarget then
                    unit:attackTarget(enemy)
                end
            end
            return true
        end
        local positions = self:floodfill(pressGX, pressGY, #self.selectedUnits)
        local newSelectedUnitsOrder = {}
        local pendingMoves = {}
        for idx, unit in ipairs(self.selectedUnits) do
            if not positions[idx] then break end
            local wpFloat = WaypointFloat:new(positions[idx][1], positions[idx][2])
            self.waypointFloats[#self.waypointFloats + 1] = wpFloat
            newSelectedUnitsOrder[#newSelectedUnitsOrder + 1] = unit
            pendingMoves[#pendingMoves + 1] = {
                unit = unit,
                gx = positions[idx][1],
                gy = positions[idx][2],
                waypointFloat = wpFloat,
            }
        end
        local totalUnits = #pendingMoves
        local function onWaypointReady()
            totalUnits = totalUnits - 1
            if totalUnits == 0 then
                for _, v in ipairs(newSelectedUnitsOrder) do
                    if Factions.isAlive(v) then
                        v.state = "Going to waypoint"
                    end
                end
            end
        end
        for _, move in ipairs(pendingMoves) do
            move.unit:gotoUserWaypoint(move.gx, move.gy, move.waypointFloat, onWaypointReady)
        end
        self.selectedUnits = newSelectedUnitsOrder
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
function Commander:drawHealthbar(gx, gy, health, maxHealth)
    local tileGX, tileGY = math.floor(gx + 0.5), math.floor(gy + 0.5)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(tileGX, tileGY)
    local walkingHeight = 0
    if _G.state.map.walkingHeightmap and _G.state.map.walkingHeightmap[tileGX] then
        walkingHeight = _G.state.map.walkingHeightmap[tileGX][tileGY] or 0
    end
    local elevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2 - walkingHeight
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
    if #self.selectedUnits == 0 then
        return
    end
    for _, v in ipairs(self.waypointFloats) do
        v:draw()
    end
    for _, unit in ipairs(self.selectedUnits) do
        if Factions.isAlive(unit) then
            self:drawHealthbar(unit.gx, unit.gy, unit.health, unit.maxHealth)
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
