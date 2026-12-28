local SiegeEngine = require("objects.Units.SiegeEngine")
local StatusEffects = require("objects.Combat.StatusEffects")
local SiegeLadder = require("objects.Structures.SiegeLadder")
local nodeFfi = require("libraries.jumper.core.node_ffi")
local an = require("objects.Animations.SiegeTower")

local bit = _G.bit or require("bit")

local SiegeTower = _G.class("SiegeTower", SiegeEngine)

SiegeTower.static.ATTACK_SOUNDS = { _G.fx["woodhit_01"], _G.fx["ramhit_01"] }
SiegeTower.static.ANIMATIONS = an
SiegeTower.static.WALK_ANIM = "body_tower_bottom_move"
SiegeTower.static.IDLE_ANIM = "body_tower_idle_stand"
SiegeTower.static.ATTACK_ANIMS = { "body_tower_top_door" }
SiegeTower.static.DIE_ANIM = "body_tower_top_destroyed"

local CARDINAL_MAP = {
    n = "n", north = "n", ne = "n", northeast = "n",
    e = "e", east = "e", se = "e", southeast = "e",
    s = "s", south = "s", sw = "s", southwest = "s",
    w = "w", west = "w", nw = "w", northwest = "w",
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

local function resolveParent(obj)
    local target = obj and obj.parent or obj
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    return target
end

local function copyCoord(pt)
    if type(pt) == "table" and type(pt.gx) == "number" and type(pt.gy) == "number" then
        return { gx = math.floor(pt.gx), gy = math.floor(pt.gy) }
    end
    return nil
end

local function applyBridgeTile(gx, gy, bridgeHeight)
    local map = _G.state and _G.state.map
    if not map then
        return
    end
    map:setWalkable(gx, gy, 0)
    map:setWalkingHeight(gx, gy, bridgeHeight or SiegeLadder.static.BRIDGE_HEIGHT_STONE)
    if map.setTileAccess then
        local cur = map.getTileAccess and (map:getTileAccess(gx, gy) or 0) or 0
        map:setTileAccess(gx, gy, bit.bor(cur, nodeFfi.ACCESS_CLIMB_BRIDGE))
    end
end

function SiegeTower:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "SiegeTower", faction, options)
    self.offsetY = -36
    self.offsetX = -18
    self.bridgeDeployed = false
    self.bridgeQuadKey = nil
    self.docked = false
    self.dockGX = nil
    self.dockGY = nil
    self.dockedWall = nil
    self.dockedWallGX = nil
    self.dockedWallGY = nil
    self.dockedWallCoords = nil
    self.dockedWallClassName = nil
    self.bridgeHeight = nil
    self.dockTargetWall = nil
    self.dockTargetWallCoords = nil
    self.dockPlaceTile = nil
end

function SiegeTower:clearDockTarget()
    self.dockTargetWall = nil
    self.dockTargetWallCoords = nil
    self.dockPlaceTile = nil
end

function SiegeTower:resolveDockTargetWall()
    if SiegeLadder.static.isClimbableWall(self.dockTargetWall) then
        return resolveParent(self.dockTargetWall)
    end
    if self.dockTargetWallCoords then
        local found = SiegeLadder.static.findClimbableWallAt(
            self.dockTargetWallCoords.gx, self.dockTargetWallCoords.gy
        )
        if found then
            self.dockTargetWall = found
            return found
        end
    end
    return nil
end

function SiegeTower:deployBridge()
    self.bridgeDeployed = true
    local card = CARDINAL_MAP[self.moveDir or "south"] or "s"
    self.bridgeQuadKey = "body_tower_top_door_open_" .. card
    if _G.playSfx and _G.fx and _G.fx["ladder_04"] then
        _G.playSfx(self, _G.fx["ladder_04"])
    end
    return self.bridgeQuadKey
end

function SiegeTower:retractBridge()
    self.bridgeDeployed = false
    self.bridgeQuadKey = nil
end

function SiegeTower:dockToWall(wall)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    if not self:isCrewed() then
        return false, "uncrewed"
    end
    wall = resolveParent(wall)
    local bridgeHeight = SiegeLadder.static.getBridgeHeightForWall(wall)
    if not bridgeHeight then
        return false, "invalid_wall"
    end
    local tx, ty = self:getTileCoords()
    if self.docked and self.dockGX == tx and self.dockGY == ty
        and self.dockedWallGX == wall.gx and self.dockedWallGY == wall.gy then
        return true, nil
    end
    local ok, reason = SiegeLadder.static.canPlaceAt(tx, ty, wall)
    if not ok then
        return false, reason
    end
    if self.docked then
        self:undock()
    end

    self:faceTarget(wall)
    self:clearPath()
    self.pathState = "none"
    self.target = nil
    self.manualTarget = false
    self:clearDockTarget()

    self:deployBridge()
    self.docked = true
    self.dockGX = tx
    self.dockGY = ty
    self.dockedWall = wall
    self.dockedWallGX = wall.gx
    self.dockedWallGY = wall.gy
    self.dockedWallCoords = { gx = wall.gx, gy = wall.gy }
    self.dockedWallClassName = wall.class and wall.class.name or "StoneWall"
    self.bridgeHeight = bridgeHeight
    self.state = "Docked"

    applyBridgeTile(tx, ty, bridgeHeight)
    local dc = getDefenseController()
    if dc and dc.registerDockedSiegeTower then
        dc:registerDockedSiegeTower(self)
    end
    return true, nil
end

function SiegeTower:undock()
    local wasDocked = self.docked or self.bridgeDeployed or self.dockGX ~= nil
    if not wasDocked then
        return false
    end
    local dx, dy = self.dockGX, self.dockGY
    self.docked = false
    self.dockGX = nil
    self.dockGY = nil
    self.dockedWall = nil
    self.dockedWallGX = nil
    self.dockedWallGY = nil
    self.dockedWallCoords = nil
    self.dockedWallClassName = nil
    self.bridgeHeight = nil
    self:retractBridge()

    local dc = getDefenseController()
    if dc and dc.unregisterDockedSiegeTower then
        dc:unregisterDockedSiegeTower(self)
    end
    if dx ~= nil and dy ~= nil and dc and dc.restoreGroundBridgeTile then
        dc:restoreGroundBridgeTile(dx, dy)
    end
    if self.state == "Docked" and not self.isDead and self.state ~= "Dying" then
        self.state = "Idle"
        self:setIdleAnimation()
    end
    return true
end

function SiegeTower:orderDockWall(wall)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    if not self:isCrewed() then
        return false, "uncrewed"
    end
    wall = resolveParent(wall)
    if not SiegeLadder.static.isClimbableWall(wall) then
        return false, "invalid_wall"
    end
    if self.docked and self.dockedWallGX == wall.gx and self.dockedWallGY == wall.gy then
        return true, nil
    end
    if self.docked then
        self:undock()
    end
    local px, py = SiegeLadder.static.findValidTileForWall(wall, self.gx, self.gy)
    if not px or not py then
        return false, "no_valid_tile"
    end
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.target = nil
    self.manualTarget = false
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self.pathFoundCallback = nil

    self.dockTargetWall = wall
    self.dockTargetWallCoords = { gx = wall.gx, gy = wall.gy }
    self.dockPlaceTile = { gx = px, gy = py }

    local tx, ty = self:getTileCoords()
    if tx == px and ty == py then
        local ok, err = self:dockToWall(wall)
        return ok, err
    end
    self:requestPath(px, py, nil, 0)
    self.state = "Docking"
    return true, nil
end

function SiegeTower:performMeleeAttack(target)
    if not self:isCrewed() then
        return false
    end
    local resolved = resolveParent(target)
    if SiegeLadder.static.isClimbableWall(resolved) then
        if self.docked and self.dockedWallGX == resolved.gx and self.dockedWallGY == resolved.gy then
            return true
        end
        local tx, ty = self:getTileCoords()
        if math.abs(tx - resolved.gx) + math.abs(ty - resolved.gy) == 1 then
            return self:dockToWall(resolved) == true
        end
        return self:orderDockWall(resolved) == true
    end
    return false
end

function SiegeTower:attackTarget(target)
    if not self:isCrewed() then
        return false
    end
    local resolved = resolveParent(target)
    if SiegeLadder.static.isClimbableWall(resolved) then
        local ok = self:orderDockWall(resolved)
        return ok == true
    end
    return false
end

function SiegeTower:gotoUserWaypoint(gx, gy, waypointFloat, callback, targetLayer)
    self:clearDockTarget()
    self:undock()
    return SiegeEngine.gotoUserWaypoint(self, gx, gy, waypointFloat, callback, targetLayer)
end

function SiegeTower:attackMove(gx, gy)
    self:clearDockTarget()
    self:undock()
    return SiegeEngine.attackMove(self, gx, gy)
end

function SiegeTower:patrol(gx, gy)
    self:clearDockTarget()
    self:undock()
    return SiegeEngine.patrol(self, gx, gy)
end

function SiegeTower:stop()
    self:clearDockTarget()
    if self.docked then
        self:clearPath()
        self.pathState = "none"
        self.state = "Docked"
        return
    end
    return SiegeEngine.stop(self)
end

function SiegeTower:die(killer)
    self:clearDockTarget()
    self:undock()
    return SiegeEngine.die(self, killer)
end

function SiegeTower:finishDeath()
    self:clearDockTarget()
    self:undock()
    SiegeEngine.finishDeath(self)
end

function SiegeTower:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if self.docked then
        local map = _G.state and _G.state.map
        if map and self.dockedWallGX ~= nil and self.dockedWallGY ~= nil
            and map.getWalkingHeight and (map:getWalkingHeight(self.dockedWallGX, self.dockedWallGY) or 0) < 36 then
            self:undock()
        else
            StatusEffects.tick(self, dt)
            if self.isDead or self.state == "Dying" or self.toBeDeleted then
                return
            end
            if self.attackTimer and self.attackTimer > 0 then
                self.attackTimer = math.max(0, self.attackTimer - dt)
            end
            self.state = "Docked"
            return
        end
    end
    if not self:isCrewed() then
        SiegeEngine.update(self, dt)
        return
    end
    if self.state == "Docking" then
        StatusEffects.tick(self, dt)
        if self.isDead or self.state == "Dying" or self.toBeDeleted then
            return
        end
        if self.attackTimer and self.attackTimer > 0 then
            self.attackTimer = math.max(0, self.attackTimer - dt)
        end
        local wall = self:resolveDockTargetWall()
        if not wall then
            self:clearDockTarget()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        local tx, ty = self:getTileCoords()
        if self.dockPlaceTile and tx == self.dockPlaceTile.gx and ty == self.dockPlaceTile.gy then
            local ok = self:dockToWall(wall)
            if not ok then
                local rerouted = self:orderDockWall(wall)
                if not rerouted then
                    self:clearDockTarget()
                    self:clearPath()
                    self.pathState = "none"
                    self.state = "Idle"
                    self:setIdleAnimation()
                end
            end
            return
        end
        if self.pathState == "Waiting for path" then
            self:pathfind()
        elseif self.pathState == "No path" then
            self:clearDockTarget()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
        elseif self.pathState == "Found" then
            self:updateDirection()
            self:move()
            local finishedCurrentWaypoint = self.fx * 0.001 == self.waypointX
                and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none"
            if finishedCurrentWaypoint then
                if self:reachedPathEnd() then
                    local ok = self:dockToWall(wall)
                    if not ok then
                        local rerouted = self:orderDockWall(wall)
                        if not rerouted then
                            self:clearDockTarget()
                            self:clearPath()
                            self.pathState = "none"
                            self.state = "Idle"
                            self:setIdleAnimation()
                        end
                    end
                else
                    self:setNextWaypoint()
                    self.count = self.count + 1
                end
            end
        end
        return
    end
    SiegeEngine.update(self, dt)
end

function SiegeTower:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_tower_bottom_move", 0.12, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function SiegeTower:load(data)
    SiegeEngine.load(self, data)
    self.docked = data.docked == true
    self.dockGX = (type(data.dockGX) == "number") and math.floor(data.dockGX) or nil
    self.dockGY = (type(data.dockGY) == "number") and math.floor(data.dockGY) or nil
    self.dockedWall = nil
    self.dockedWallCoords = copyCoord(data.dockedWallCoords)
    if self.dockedWallCoords then
        self.dockedWallGX = self.dockedWallCoords.gx
        self.dockedWallGY = self.dockedWallCoords.gy
    else
        self.dockedWallGX = nil
        self.dockedWallGY = nil
    end
    self.dockedWallClassName = data.dockedWallClassName
    self.bridgeHeight = data.bridgeHeight
    self.dockTargetWall = nil
    self.dockTargetWallCoords = copyCoord(data.dockTargetWallCoords)
    self.dockPlaceTile = copyCoord(data.dockPlaceTile)

    if self.isDead or self.toBeDeleted then
        self.docked = false
        return
    end
    if self.docked and self.dockGX ~= nil and self.dockGY ~= nil then
        local wall = nil
        if self.dockedWallGX ~= nil and self.dockedWallGY ~= nil then
            wall = SiegeLadder.static.findClimbableWallAt(self.dockedWallGX, self.dockedWallGY)
        end
        self.dockedWall = wall
        self.bridgeHeight = self.bridgeHeight
            or (wall and SiegeLadder.static.getBridgeHeightForWall(wall))
            or SiegeLadder.static.BRIDGE_HEIGHT_STONE
        self.bridgeDeployed = true
        local card = CARDINAL_MAP[self.moveDir or "south"] or "s"
        self.bridgeQuadKey = "body_tower_top_door_open_" .. card
        self.state = "Docked"
        applyBridgeTile(self.dockGX, self.dockGY, self.bridgeHeight)
        local dc = getDefenseController()
        if dc and dc.registerDockedSiegeTower then
            dc:registerDockedSiegeTower(self)
        end
    elseif self.bridgeDeployed then
        local card = CARDINAL_MAP[self.moveDir or "south"] or "s"
        self.bridgeQuadKey = "body_tower_top_door_open_" .. card
    elseif self.state == "Docking" then
        local wall = self:resolveDockTargetWall()
        if wall and self:isCrewed() then
            local ok = self:orderDockWall(wall)
            if not ok then
                self:clearDockTarget()
                self:clearPath()
                self.pathState = "none"
                self.state = "Idle"
                self:setIdleAnimation()
            end
        else
            self:clearDockTarget()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
        end
    end
end

function SiegeTower:serialize()
    local data = SiegeEngine.serialize(self)
    data.docked = self.docked == true
    data.dockGX = self.dockGX
    data.dockGY = self.dockGY
    data.dockedWallCoords = copyCoord(self.dockedWallCoords)
    data.dockedWallClassName = self.dockedWallClassName
    data.bridgeHeight = self.bridgeHeight
    data.dockTargetWallCoords = copyCoord(self.dockTargetWallCoords)
    data.dockPlaceTile = copyCoord(self.dockPlaceTile)
    return data
end

return SiegeTower
