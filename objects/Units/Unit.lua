local Object = require('objects.Object')
local TerrainGrounding = require("terrain.TerrainGrounding")
local Factions = require("objects.Enums.Factions")

local footstepFx = { _G.fx["footstep_grass_1"], _G.fx["footstep_grass_2"], _G.fx["footstep_grass_3"],
    _G.fx["footstep_grass_4"], _G.fx["footstep_grass_5"] }

---@class Unit
---@field parent Object
local Unit = _G.class('Unit', Object)
function Unit:initialize(gx, gy, type)
    Object.initialize(self, gx, gy, type)
    self.endx = 0
    self.endy = 0
    self.lastI, self.lastO = self.i, self.o
    self.fx = self.gx * 1000 + 500
    self.fy = self.gy * 1000 + 500
    self.previousFx, self.previousFy = self.fx, self.fy
    self.previousCx = nil
    self.previousCy = nil
    self.hasMoveDir = false
    self.waypointX = nil
    self.waypointY = nil
    self.elevationLayer = 0
    self.waypointLayer = 0
    self.startLayer = 0
    self.endLayer = 0
    self.straightWalkSpeed = 2400 * 1
    self.diagonalWalkSpeed = 1500 * 1
    self.unitOffsetX = 30
    self.unitOffsetY = 57
    self.originalx = self.gx
    self.originaly = self.gy
    self.nd = {}
    self.path = 0
    self.pallete = 0
    self.pathState = "none"
    self.waitingForPathMaxTime = 30
    self.moveDir = "none"
    self.previousDir = "none"
    self.animated = true
    self.setNoPathOnNextUpdate = false
    self.needNewVertAsap = false
    self.locationsCx = {}
    self.locationsCy = {}
    self.locationsI = {}
    self.locationsO = {}
    self.unstuckTimer = 0
    self.waitingForPathTimer = 0
    self.debugColor = { love.math.random(), love.math.random(), love.math.random(), 0.6 }
    self.lrcx, self.lrcy, self.lrx, self.lry = 0, 0, 0, 0
    _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    table.insert(self.locationsCx, self.cx)
    table.insert(self.locationsCy, self.cy)
    table.insert(self.locationsI, self.i)
    table.insert(self.locationsO, self.o)
    self:registerAsActiveEntity()
    self:calculatePosition()
end

function Unit:die()
    if self.toBeDeleted then return end
    self.toBeDeleted = true
    if _G.state and type(_G.state.population) == "number" then
        _G.state.population = math.max(0, _G.state.population - 1)
    end
    _G.freeVertexFromTile(self.cx, self.cy, self.previousVertId)
    self.animation = nil
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    self.vertId = nil
    self.previousVertId = nil
    _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
end

function Unit:getTileCoords()
    return math.floor(self.gx), math.floor(self.gy)
end

function Unit:canClimb()
    return false
end

function Unit:getPathProfile(endLayer)
    local faction = self.faction
    if faction == nil then
        faction = Factions.NEUTRAL
    end
    return {
        faction = faction,
        canClimb = self.canClimb and self:canClimb() or false,
        startLayer = self.elevationLayer or 0,
        endLayer = endLayer or 0,
    }
end

function Unit:getWalkingHeight()
    if self.canClimb and not self:canClimb() then
        return 0
    end
    local map = _G.state and _G.state.map
    if not map then
        return 0
    end
    local tx, ty = math.floor(self.gx), math.floor(self.gy)
    if map.getEffectiveWalkingHeight then
        return map:getEffectiveWalkingHeight(tx, ty, self.elevationLayer or 0)
    end
    if map.getWalkingHeight then
        return map:getWalkingHeight(tx, ty)
    end
    return 0
end

local function isMapLayerWalkable(map, gx, gy, layer)
    if not map then
        return false
    end
    if map.isLayerWalkable then
        return map:isLayerWalkable(gx, gy, layer)
    end
    return map:getWalkable(gx, gy) == 0
end

function Unit:setNextWaypoint()
    if not self.path then return end
    self.waypointX = self.nd[self.count][1] + 0.5
    self.waypointY = self.nd[self.count][2] + 0.5
    self.waypointLayer = self.nd[self.count][3] or 0
    self.moveDir = "none"
end

function Unit:debugDrawPath()
    if not self.waypointX then return end
    local prevX, prevY = self.gx, self.gy
    for idx, v in pairs(self.nd) do
        if not v then break end
        if not v[1] then break end
        if not v[2] then break end
        local nextX, nextY = v[1], v[2]
        if idx == self.count - 1 then
            prevX, prevY = self.gx, self.gy
        end
        if idx >= self.count - 1 then
            local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(prevX, prevY)
            local prevElevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2
            cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(nextX, nextY)
            local nextElevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2
            love.graphics.setColor(self.debugColor)
            love.graphics.setLineWidth(3)
            love.graphics.circle("fill", _G.IsoToScreenX(prevX, prevY) - ((_G.IsoToScreenX(prevX, prevY))) *
                (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX - _G.state.viewXview * _G.state.scaleX,
                _G.IsoToScreenY(prevX, prevY) - ((_G.IsoToScreenY(prevX, prevY))) *
                (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - prevElevationOffsetY * _G.state.scaleX - _G.state.viewYview * _G.state.scaleX, 5 * _G.state.scaleX)
            love.graphics.circle("fill", _G.IsoToScreenX(nextX, nextY) - ((_G.IsoToScreenX(nextX, nextY))) *
                (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX - _G.state.viewXview * _G.state.scaleX,
                _G.IsoToScreenY(nextX, nextY) - ((_G.IsoToScreenY(nextX, nextY))) *
                (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - nextElevationOffsetY * _G.state.scaleX - _G.state.viewYview * _G.state.scaleX, 6 * _G.state.scaleX)
            love.graphics.line(
                _G.IsoToScreenX(prevX, prevY) - ((_G.IsoToScreenX(prevX, prevY))) *
                (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX - _G.state.viewXview * _G.state.scaleX,
                _G.IsoToScreenY(prevX, prevY) - ((_G.IsoToScreenY(prevX, prevY))) *
                (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - prevElevationOffsetY * _G.state.scaleX - _G.state.viewYview * _G.state.scaleX,
                _G.IsoToScreenX(nextX, nextY) - ((_G.IsoToScreenX(nextX, nextY))) *
                (1 - _G.state.scaleX) + (_G.tileWidth / 2) * _G.state.scaleX - _G.state.viewXview * _G.state.scaleX,
                _G.IsoToScreenY(nextX, nextY) - ((_G.IsoToScreenY(nextX, nextY))) *
                (1 - _G.state.scaleX) + _G.tileHeight * _G.state.scaleX - nextElevationOffsetY * _G.state.scaleX - _G.state.viewYview * _G.state.scaleX
            )
        end
        prevX, prevY = nextX, nextY
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function Unit:isPositionAt(px, py)
    if self.gx - 0.5 == px and self.gy - 0.5 == py then
        return true
    end
    return false
end

function Unit:animate()
    if self.moveDir ~= "none" and self.animation and (self.animation.position == 2 or self.animation.position == 10) then
        _G.playSfx(self, footstepFx)
    end
    if self.pathState == "Waiting for path" then
        self.waitingForPathTimer = self.waitingForPathTimer + (_G.dt or 0)
        if self.waitingForPathTimer > (self.waitingForPathMaxTime or 30) then
            if self.noPathCallback then
                self.noPathCallback()
                self.noPathCallback = nil
            else
                self.pathState = "none"
                self.waitingForPathTimer = 0
                self.state = (string.gsub(self.state, "Going", "Go"))
            end
        end
    else
        self.waitingForPathTimer = 0
    end
    if self == nil or self.animation == nil then
        return -- nothing to animatedAlias
    end
    local updated = self.animation:update(_G.dt)
    if self == nil or self.animation == nil then
        return -- animation may have been deleted on callback
    end
    if not self.vertId then
        self.needNewVertAsap = true
    end
    local changedTiles = self.i ~= self.lastI or self.o ~= self.lastO or self.needNewVertAsap
    updated = updated or changedTiles
    local movedFxFy = (self.previousFx ~= self.fx or self.previousFy ~= self.fy)
    self.previousFx, self.previousFy = self.fx, self.fy
    updated = updated or (movedFxFy and Object.isVisibleOnScreen(self))
    local walkHeight = Unit.getWalkingHeight(self)
    if self.instancemesh and self.animation and updated and self.vertId then
        self.lastUpdated = 0
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.animation:getQuad()] then
            offsetX, offsetY = _G.quadOffset[self.animation:getQuad()][1] or 0,
                _G.quadOffset[self.animation:getQuad()][2] or 0
        end
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - walkHeight)

        local elevationOffsetY = 0
        if _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] then
            elevationOffsetY = _G.state.map.heightmap[self.cx][self.cy][self.i][self.o]
        end
        y = y - TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        if (not quad) then
            return
        end
        local qx, qy, qw, qh = quad:getViewport()
        local shadowValue = _G.state.map.shadowmap[self.cx][self.cy][self.i][self.o] or 0
        local isInShadow = shadowValue > elevationOffsetY
        if isInShadow then
            shadowValue = math.min((shadowValue - elevationOffsetY) / 40, 0.6) / 1.25
        else
            shadowValue = 0
        end
        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, 1 - shadowValue / 1.5, 1, 1, self.pallete or 0)
        return
    end
    if not self.instancemesh and _G.state.objectMesh then
        self:updatePosition()
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.animation:getQuad()] then
            offsetX, offsetY = _G.quadOffset[self.animation:getQuad()][1] or 0,
                _G.quadOffset[self.animation:getQuad()][2] or 0
        end
        local instancemesh = _G.state.objectMesh[self.cx][self.cy]
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - walkHeight)

        local elevationOffsetY = 0
        if _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] then
            elevationOffsetY = _G.state.map.heightmap[self.cx][self.cy][self.i][self.o]
        end
        y = y - TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        if not quad then
            return
        end
        local qx, qy, qw, qh = quad:getViewport()
        if self.vertId then
            _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
            self.vertId = nil
        end
        local newVert = _G.getFreeVertexFromTile(self.cx, self.cy, self)
        if newVert then
            self.needNewVertAsap = false
            self.vertId = newVert
            self.instancemesh = instancemesh
            local shadowValue = _G.state.map.shadowmap[self.cx][self.cy][self.i][self.o] or 0
            local isInShadow = shadowValue > elevationOffsetY
            if isInShadow then
                shadowValue = math.min((shadowValue - elevationOffsetY) / 40, 0.6) / 1.25
            else
                shadowValue = 0
            end
            self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, 1 - shadowValue / 1.5, 1, 1, self.pallete or 0)
            self.hasAnimation = true
        else
            self.needNewVertAsap = true
        end
    end
end

function Unit:requestPath(xx, yy, noPathCallback, targetLayer)
    if type(xx) ~= "number" then
        error("Wrong type for request path xx: " .. tostring(xx))
    end
    if type(yy) ~= "number" then
        error("Wrong type for request path yy: " .. tostring(yy))
    end
    local map = _G.state and _G.state.map
    local startLayer = self.elevationLayer or 0
    local endLayer = targetLayer or 0
    self.noPathCallback = noPathCallback
    self.startx, self.starty = math.floor(self.gx), math.floor(self.gy)
    self.startLayer = startLayer
    self.endLayer = endLayer
    if self.startx == xx and self.starty == yy and startLayer == endLayer then
        self.pathState = "Found"
        self.endx = xx
        self.endy = yy
        self.waypointX = self.startx
        self.waypointY = self.starty
        self.waypointLayer = endLayer
        self.fx = self.waypointX * 1000
        self.fy = self.waypointY * 1000
        self.moveDir = "north"
        return true
    end
    if not isMapLayerWalkable(map, self.startx, self.starty, startLayer) then
        for x = -1, 1 do
            for y = -1, 1 do
                if x ~= 0 or y ~= 0 then
                    local newgx, newgy = self.startx + x, self.starty + y
                    if isMapLayerWalkable(map, newgx, newgy, startLayer) then
                        self.fx, self.fy = newgx * 1000, newgy * 1000
                        self:updatePosition()
                        self.startx, self.starty = math.floor(self.gx), math.floor(self.gy)
                        goto foundWalkable
                    end
                end
            end
        end
    end
    ::foundWalkable::
    self.hasMoveDir = false
    self.endx = xx
    self.endy = yy
    local profile = self.getPathProfile and self:getPathProfile(endLayer) or nil
    if profile then
        profile.startLayer = startLayer
        profile.endLayer = endLayer
    end
    self.pathProfile = profile
    if not isMapLayerWalkable(map, xx, yy, endLayer) then
        self.setNoPathOnNextUpdate = true
        self.pathState = "Waiting for path"
        return false
    else
        _G.finder:requestPath(self.startx, self.starty, xx, yy, profile)
        self.pathState = "Waiting for path"
        return true
    end
end

function Unit:requestPathToStructure(structure, noPathCallback)
    -- this assumes the building is a rectangle
    local endNodes = structure:getEntryPoints()
    self:requestPathToMultipleGoals(endNodes, noPathCallback)
end

function Unit:requestPathToMultipleGoals(goals, noPathCallback)
    self.noPathCallback = noPathCallback
    if not next(goals) then
        self.setNoPathOnNextUpdate = true
        self.pathState = "Waiting for path"
        return false
    end
    local map = _G.state and _G.state.map
    local startLayer = self.elevationLayer or 0
    self.startx, self.starty = math.floor(self.gx), math.floor(self.gy)
    self.startLayer = startLayer
    self.endLayer = 0
    if not isMapLayerWalkable(map, self.startx, self.starty, startLayer) then
        for x = -1, 1 do
            for y = -1, 1 do
                if x ~= 0 or y ~= 0 then
                    local newgx, newgy = self.startx + x, self.starty + y
                    if isMapLayerWalkable(map, newgx, newgy, startLayer) then
                        self.fx, self.fy = newgx * 1000, newgy * 1000
                        self:updatePosition()
                        self.startx, self.starty = math.floor(self.gx), math.floor(self.gy)
                        goto foundWalkable
                    end
                end
            end
        end
    end
    ::foundWalkable::
    self.hasMoveDir = false
    self.endx = goals[1].x
    self.endy = goals[1].y
    local profile = self.getPathProfile and self:getPathProfile(0) or nil
    if profile then
        profile.startLayer = startLayer
        profile.endLayer = 0
    end
    self.pathProfile = profile
    _G.finder:requestPathToMultipleGoals(self.startx, self.starty, goals, profile)
    self.pathState = "Waiting for path"
    return true
end

function Unit:reachedWaypoint()
    return self.fx * 0.001 == self.waypointX and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none"
end

function Unit:reachedPathEnd()
    if self.startx == self.endx and self.starty == self.endy and (self.startLayer or 0) == (self.endLayer or 0) then
        return true
    end
    if not self.path then
        self.pathState = "none"
        self.waitingForPathTimer = 0
        self.state = (string.gsub(self.state, "Going", "Go"))
        return
    end
    if self.nd[1] == nil then
        if self.gx == self.nd[0][1] + 0.5 and self.gy == self.nd[0][2] + 0.5 then
            if self.chosenOne then
                print("reached path end 1", self.state)
            end
            return true
        end
    else
        local lastNode = self.nd[#self.nd]
        if self.gx == lastNode[1] + 0.5 and self.gy == lastNode[2] + 0.5 then
            if self.chosenOne then
                print("reached path end 2", self.state)
            end
            return true
        end
    end
    return false
end

function Unit:pathfind()
    if self.setNoPathOnNextUpdate or self.pathState == "No path" then
        self.setNoPathOnNextUpdate = false
        self.pathState = "No path"
        if self.noPathCallback then
            local cb = self.noPathCallback
            self.noPathCallback = nil
            cb()
        end
        return
    end
    if not self.startx or not self.starty or not self.endx or not self.endy then
        print(self.startx, self.starty, self.endx, self.endy)
        error("Trying to pathfind with wrong coordinates")
    end
    if self.endx >= _G.chunksWide * _G.chunkWidth or self.endy >= _G.chunksHigh * _G.chunkHeight or self.endx < 0 or
        self.endy < 0 then
        self.pathState = "No path"
        if self.noPathCallback then
            local cb = self.noPathCallback
            self.noPathCallback = nil
            cb()
        end
        return
    end
    local profile = self.pathProfile
    if not profile and self.getPathProfile then
        profile = self:getPathProfile(self.endLayer or 0)
        profile.startLayer = self.startLayer or self.elevationLayer or 0
        self.pathProfile = profile
    end
    self.path = _G.finder:getPath(self.startx, self.starty, self.endx, self.endy, profile)
    if self.path then
        if type(self.path) == "table" then
            self.nd = {}
            local first = true -- skip the first node, because it's our position
            local count = 0
            for _, node in ipairs(self.path) do
                if not first then
                    self.nd[count] = node
                    count = count + 1
                else
                    if node[1] == self.gx and node[2] == self.gy then
                        self.nd[-1] = node
                    else
                        self.nd[count] = node
                    end
                    first = false
                end
            end
            self.count = 1
            if not self.nd[0] then
                self.pathState = "No path"
                if self.noPathCallback then
                    local cb = self.noPathCallback
                    self.noPathCallback = nil
                    cb()
                end
                return false
            end
            self.waypointX = self.nd[0][1] + 0.5
            self.waypointY = self.nd[0][2] + 0.5
            self.waypointLayer = self.nd[0][3] or 0
            local map = _G.state and _G.state.map
            if self.waypointLayer == 1 and map and map.getOverpassHeight
                and math.floor(self.gx) == self.nd[0][1] and math.floor(self.gy) == self.nd[0][2]
                and map:getOverpassHeight(self.nd[0][1], self.nd[0][2]) > 0 then
                self.elevationLayer = 1
            end
            self.moveDir = "none"
            self.pathState = "Found"
            return true
        elseif self.path == 2 then
            -- The end point that the unit reached was unwalkable,
            -- so he was shifted to the nearest walkable position
            -- reset pathfinder with new position
            if self.startx ~= math.floor(self.gx) or self.starty ~= math.floor(self.gy) then
                self.startx = math.floor(self.gx)
                self.starty = math.floor(self.gy)
                self:requestPath(self.endx, self.endy, self.noPathCallback, self.endLayer)
                return
            end
            self.pathState = "No path"
            if self.noPathCallback then
                self.noPathCallback()
                self.noPathCallback = nil
            end
        end
    end
end

function Unit:calculatePosition()
    self.x = _G.IsoX + ((self.fx * 0.001) % _G.chunkWidth - (self.fy * 0.001) % _G.chunkWidth) * _G.tileWidth * 0.5 -
        self.unitOffsetX
    self.y = _G.IsoY + ((self.fx * 0.001) % _G.chunkWidth + (self.fy * 0.001) % _G.chunkWidth) * _G.tileHeight * 0.5 -
        self.unitOffsetY
    self.lastX, self.lastY = self.x, self.y
end

function Unit:updateDirection()
    local wx = self.waypointX
    local wy = self.waypointY
    if not wx or not wy then return end
    local angle = math.atan2(wy - (self.fy * 0.001), wx - (self.fx * 0.001))
    if angle < 0 then
        angle = angle + 2 * math.pi
    end
    angle = angle * (180 / math.pi)
    angle = math.round(angle)

    if angle < 0 then
        angle = 360 + angle
    end
    if (angle >= 135 + 22 and angle <= 225 - 22) then -- direction is west
        self.moveDir = "west"
        if self.previousDir ~= "west" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle > 135 - 22 and angle < 135 + 22) then -- direction is southwest
        self.moveDir = "southwest"
        if self.previousDir ~= "southwest" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle > 225 - 22 and angle < 225 + 22) then -- direction is northwest
        self.moveDir = "northwest"
        if self.previousDir ~= "northwest" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle >= 225 + 22 and angle <= 315 - 22) then -- direction is north
        self.moveDir = "north"
        if self.previousDir ~= "north" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle >= 45 + 22 and angle <= 135 - 22) then -- direction is south
        self.moveDir = "south"
        if self.previousDir ~= "south" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif ((angle >= 315 + 22 and angle <= 359) or (angle >= 0 and angle <= 45 - 22)) then -- direction is east
        self.moveDir = "east"
        if self.previousDir ~= "east" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle > 45 - 22 and angle < 45 + 22) then -- direction is southeast
        self.moveDir = "southeast"
        if self.previousDir ~= "southeast" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    elseif (angle > 315 - 22 and angle < 315 + 22) then -- direction is northeast
        self.moveDir = "northeast"
        if self.previousDir ~= "northeast" then
            self:updatePosition()
            self:dirSubUpdate()
        end
    end
    self.previousDir = self.moveDir
end

function Unit:inferZ()
    local map = _G.state and _G.state.map
    if TerrainGrounding.isDualGridActive(map) then
        return TerrainGrounding.computeInstanceZ(map, self.gx, self.gy, nil)
    end
    -- memoize later if possible
    local elevationOffsetY = 0
    if map and map.heightmap[self.cx][self.cy][self.i][self.o] then
        elevationOffsetY = map.heightmap[self.cx][self.cy][self.i][self.o] * 2
    end
    -- (i + o + (elevation / 90)) / 138
    return (math.round(self.gx) * 0.5 + math.round(self.gy) + (((elevationOffsetY + 1) / 90))) / 3081
    -- return (self.i * 0.5 + self.o + ((elevationOffsetY / 90) + 1)) / 74
end

local function resetSingleLocation(self, cx, cy, xx, yy)
    local lcx = self.locationsCx
    local lcy = self.locationsCy
    local li = self.locationsI
    local lo = self.locationsO
    if not lcx then
        lcx, lcy, li, lo = {}, {}, {}, {}
        self.locationsCx, self.locationsCy, self.locationsI, self.locationsO = lcx, lcy, li, lo
    else
        for idx = 2, #lcx do
            lcx[idx] = nil
            lcy[idx] = nil
            li[idx] = nil
            lo[idx] = nil
        end
    end
    lcx[1], lcy[1], li[1], lo[1] = cx, cy, xx, yy
end

function Unit:updatePosition()
    self.previousCx, self.previousCy = self.cx, self.cy
    self.gx, self.gy = self.fx * 0.001, self.fy * 0.001
    local map = _G.state and _G.state.map
    if map and map.getOverpassHeight then
        local tx, ty = math.floor(self.gx), math.floor(self.gy)
        if map:getOverpassHeight(tx, ty) > 0 then
            if self.pathState == "Found" and self.waypointX and self.waypointY
                and math.floor(self.waypointX) == tx and math.floor(self.waypointY) == ty then
                self.elevationLayer = ((self.waypointLayer or 0) == 1) and 1 or 0
            end
        elseif (self.elevationLayer or 0) ~= 0 then
            self.elevationLayer = 0
        end
    end
    self.cx, self.cy = math.floor(math.floor(self.gx) / _G.chunkWidth), math.floor(math.floor(self.gy) / _G.chunkHeight)
    local xx, yy = math.floor((self.gx) % (_G.chunkWidth)), math.floor((self.gy) % (_G.chunkHeight))
    self.lastI, self.lastO = self.i, self.o
    self.i, self.o = xx, yy
    if self.previousCx ~= self.cx or self.previousCy ~= self.cy then
        if not _G.isObjectAt(self.cx, self.cy, xx, yy, self) then
            _G.addObjectAt(self.cx, self.cy, xx, yy, self)
            local lcx, lcy, li, lo = self.locationsCx, self.locationsCy, self.locationsI, self.locationsO
            for idx = 1, #lcx do
                _G.removeObjectAt(lcx[idx], lcy[idx], li[idx], lo[idx], self)
            end
            resetSingleLocation(self, self.cx, self.cy, xx, yy)
        end
        _G.freeVertexFromTile(self.previousCx, self.previousCy, self.vertId)
        self.vertId = nil
        self.instancemesh = nil
        if self.animation then
            local walkHeight = Unit.getWalkingHeight(self)
            local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(
                self.x + (self.offsetX or 0) + _G.offsetX, self.y + (self.offsetY or 0) + _G.offsetY - walkHeight)
            local qx, qy, qw, qh = quad:getViewport()
            local newVert = _G.getFreeVertexFromTile(self.cx, self.cy, self)
            if newVert then
                self.vertId = newVert
                self.needNewVertAsap = false
                self.instancemesh = _G.state.objectMesh[self.cx][self.cy]
                local vd = self.vertData
                if vd then
                    vd[1], vd[2], vd[3], vd[4], vd[5], vd[6], vd[7] = x, y, qx, qy, qw, qh, 1
                else
                    self.vertData = { x, y, qx, qy, qw, qh, 1 }
                end
                local shadowValue = _G.state.map.shadowmap[self.cx][self.cy][self.i][self.o] or 0
                local elevationOffsetY = _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] or 0
                local isInShadow = shadowValue > elevationOffsetY
                if isInShadow then
                    shadowValue = math.min((shadowValue - elevationOffsetY) / 40, 0.6) / 1.25
                else
                    shadowValue = 0
                end
                self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, 1 - shadowValue / 1.5, 1, 1, self.pallete or 0)
                self.hasAnimation = true
            else
                -- print("didn't receive new vert 3")
                self.needNewVertAsap = true
            end
        else
            self.needNewVertAsap = true
        end
    end
    self.lrcx, self.lrcy, self.lrx, self.lry = self.cx, self.cy, xx, yy
    local newGX, newGY = math.floor(self.gx % _G.chunkWidth), math.floor(self.gy % _G.chunkWidth)
    if self.originalx ~= newGX or self.originaly ~= newGY then
        _G.addObjectAt(self.cx, self.cy, xx, yy, self)
        local lcx, lcy, li, lo = self.locationsCx, self.locationsCy, self.locationsI, self.locationsO
        for idx = 1, #lcx do
            _G.removeObjectAt(lcx[idx], lcy[idx], li[idx], lo[idx], self)
        end
        resetSingleLocation(self, self.cx, self.cy, xx, yy)
        self.originalx = newGX
        self.originaly = newGY
        self:updateDirection()
    end
    if _G.state and _G.state.updateCombatantPosition then
        _G.state:updateCombatantPosition(self)
    end
    self:calculatePosition()
end

function Unit:move()
    if self.pathState ~= "Found" then
        return
    end
    if not (self.waypointX and self.waypointY) then
        return
    end
    if not self.hasMoveDir then
        self:dirSubUpdate()
        self.hasMoveDir = true
    end
    if self.moveDir == "west" then
        self.fx = self.fx - _G.dt * self.straightWalkSpeed
        if self.fx < self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
            self.fy = self.waypointY * 1000
        end
    elseif self.moveDir == "south" then
        self.fy = self.fy + _G.dt * self.straightWalkSpeed
        if self.fy > self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
            self.fx = self.waypointX * 1000
        end
    elseif self.moveDir == "north" then
        self.fy = self.fy - _G.dt * self.straightWalkSpeed
        if self.fy < self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
            self.fx = self.waypointX * 1000
        end
    elseif self.moveDir == "east" then
        self.fx = self.fx + _G.dt * self.straightWalkSpeed
        if self.fx > self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
            self.fy = self.waypointY * 1000
        end
    elseif self.moveDir == "northwest" then
        self.fx = self.fx - _G.dt * self.diagonalWalkSpeed
        self.fy = self.fy - _G.dt * self.diagonalWalkSpeed
        if self.fx < self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
        end
        if self.fy < self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
        end
    elseif self.moveDir == "northeast" then
        self.fx = self.fx + _G.dt * self.diagonalWalkSpeed
        self.fy = self.fy - _G.dt * self.diagonalWalkSpeed
        if self.fx > self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
        end
        if self.fy < self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
        end
    elseif self.moveDir == "southwest" then
        self.fx = self.fx - _G.dt * self.diagonalWalkSpeed
        self.fy = self.fy + _G.dt * self.diagonalWalkSpeed
        if self.fx < self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
        end
        if self.fy > self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
        end
    elseif self.moveDir == "southeast" then
        self.fx = self.fx + _G.dt * self.diagonalWalkSpeed
        self.fy = self.fy + _G.dt * self.diagonalWalkSpeed
        if self.fx > self.waypointX * 1000 then
            self.fx = self.waypointX * 1000
        end
        if self.fy > self.waypointY * 1000 then
            self.fy = self.waypointY * 1000
        end
    else
        self.unstuckTimer = self.unstuckTimer + _G.dt
        if self.unstuckTimer > 10 then
            self.fx = self.waypointX * 1000
            self.fy = self.waypointY * 1000
            self.unstuckTimer = 0
        end
    end
    self:updatePosition()
end

function Unit:jobUpdate()
    _G.removeObjectAt(self.lrcx, self.lrcy, self.lrx, self.lry, self)
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    self.vertId = nil
    self.instancemesh = nil
    self.animation = nil
end

function Unit:serialize()
    local data = {}
    local objectData = Object.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.startx = self.startx
    data.starty = self.starty
    data.endx = self.endx
    data.endy = self.endy
    data.lastI, data.lastO = self.lastI, self.lastO
    data.fx = self.fx
    data.fy = self.fy
    data.previousFx, data.previousFy = self.previousFx, self.previousFy
    data.previousCx = self.previousCx
    data.previousCy = self.previousCy
    data.hasMoveDir = self.hasMoveDir
    data.waypointX = self.waypointX
    data.waypointY = self.waypointY
    data.elevationLayer = self.elevationLayer or 0
    data.waypointLayer = self.waypointLayer or 0
    data.startLayer = self.startLayer or 0
    data.endLayer = self.endLayer or 0
    data.straightWalkSpeed = self.straightWalkSpeed
    data.diagonalWalkSpeed = self.diagonalWalkSpeed
    data.unitOffsetX = self.unitOffsetX
    data.unitOffsetY = self.unitOffsetY
    data.originalx = self.originalx
    data.originaly = self.originaly
    data.nd = self.nd
    data.path = self.path
    data.pathState = self.pathState
    data.moveDir = self.moveDir
    data.previousDir = self.previousDir
    data.animated = self.animated
    data.needNewVertAsap = self.needNewVertAsap
    data.locationsCx = self.locationsCx
    data.locationsCy = self.locationsCy
    data.locationsI = self.locationsI
    data.locationsO = self.locationsO
    data.lrcx, data.lrcy, data.lrx, data.lry = self.lrcx, self.lrcy, self.lrx, self.lry
    return data
end

function Unit.static:deserialize(data)
    local object = _G.getClassByName(data.className)
    data.needNewVertAsap = true
    local obj = object:allocate()
    Object.deserialize(obj, data)
    if not obj.eatTimer then
        obj.eatTimer = 0
    end
    obj.unstuckTimer = 0
    obj.waitingForPathTimer = 0
    obj.debugColor = { love.math.random(), love.math.random(), love.math.random(), 0.6 }
    obj:load(data)
    return obj
end

function Unit:clearPath()
    self.nd = {}
    self.waypointX, self.waypointY = nil, nil
    self.waypointLayer = 0
    self.previousDir = "none"
    self.moveDir = "none"
    self.count = 1
end

function Unit:load(data)
    self.elevationLayer = (data and data.elevationLayer) or 0
    self.waypointLayer = (data and data.waypointLayer) or 0
    self.startLayer = (data and data.startLayer) or self.elevationLayer
    self.endLayer = (data and data.endLayer) or 0
    table.insert(self.locationsCx, self.cx)
    table.insert(self.locationsCy, self.cy)
    table.insert(self.locationsI, self.i)
    table.insert(self.locationsO, self.o)
    self:calculatePosition()
end

return Unit
