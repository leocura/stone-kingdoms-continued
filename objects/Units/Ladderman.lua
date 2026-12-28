local Soldier = require("objects.Units.Soldier")
local StatusEffects = require("objects.Combat.StatusEffects")
local SiegeLadder = require("objects.Structures.SiegeLadder")
local an = require("objects.Animations.Ladderman")

local PLACE_DURATION = 0.5

local Ladderman = _G.class("Ladderman", Soldier)

Ladderman.static.SELECTED_SOUNDS = {
    _G.fx["Spearman_Selected_1"], _G.fx["Spearman_Selected_2"], _G.fx["Spearman_Selected_3"],
}
Ladderman.static.MOVE_SOUNDS = {
    _G.fx["Spearman_Move_1"], _G.fx["Spearman_Move_2"], _G.fx["Spearman_Move_3"],
}
Ladderman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Spearman_Move_Inaccessible"]
Ladderman.static.LADDER_SOUNDS = { _G.fx["ladder_01"], _G.fx["ladder_02"], _G.fx["ladder_03"] }
Ladderman.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Ladderman.static.DEATH_SOUNDS = {
    _G.fx["swdth_06"], _G.fx["swdth_07"],
    _G.fx["ladderbreak_01"], _G.fx["ladderbreak_02"],
}
Ladderman.static.ANIMATIONS = an
Ladderman.static.WALK_ANIM = "body_ladder_bearer_walk"
Ladderman.static.IDLE_ANIM = "body_ladder_bearer_idle_stand"
Ladderman.static.ATTACK_ANIMS = {}
Ladderman.static.DIE_ANIM = "body_ladder_bearer_die"
Ladderman.static.PLACE_DURATION = PLACE_DURATION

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

function Ladderman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Ladderman", faction)
    self.count = 1
    self.offsetY = -60
    self.offsetX = -50
    self.animated = true
    self.hasLadder = true
    self.ladderTargetWall = nil
    self.ladderTargetWallCoords = nil
    self.ladderPlaceTile = nil
    self.placeTimer = 0
    self.isPlacingLadder = false
end

function Ladderman:clearLadderOrder()
    self.ladderTargetWall = nil
    self.ladderTargetWallCoords = nil
    self.ladderPlaceTile = nil
    self.placeTimer = 0
    self.isPlacingLadder = false
end

function Ladderman:playPlaceAnimation()
    local placeAnim = self:getDirectionalAnimation(an, "body_ladder_bearer_break", 0.06, nil, self.moveDir, false)
    if placeAnim then
        self.animation = placeAnim
    end
end

function Ladderman:resolveLadderTargetWall()
    if SiegeLadder.static.isClimbableWall(self.ladderTargetWall) then
        return resolveParent(self.ladderTargetWall)
    end
    if self.ladderTargetWallCoords then
        local found = SiegeLadder.static.findClimbableWallAt(
            self.ladderTargetWallCoords.gx, self.ladderTargetWallCoords.gy
        )
        if found then
            self.ladderTargetWall = found
            return found
        end
    end
    return nil
end

function Ladderman:startPlacingAnimation(wall)
    self:clearPath()
    self.pathState = "none"
    self.isPlacingLadder = true
    self.placeTimer = 0
    if wall then
        self:faceTarget(wall)
    end
    self:playPlaceAnimation()
    self.state = "Placing ladder"
end

function Ladderman:orderPlaceLadder(wall)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    if not self.hasLadder then
        return false, "no_ladder"
    end
    wall = resolveParent(wall)
    if not SiegeLadder.static.isClimbableWall(wall) then
        return false, "invalid_wall"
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

    self.ladderTargetWall = wall
    self.ladderTargetWallCoords = { gx = wall.gx, gy = wall.gy }
    self.ladderPlaceTile = { gx = px, gy = py }
    self.placeTimer = 0
    self.isPlacingLadder = false

    local tx, ty = self:getTileCoords()
    if tx == px and ty == py and (self.elevationLayer or 0) == 0 then
        self:startPlacingAnimation(wall)
        return true, nil
    end
    self:requestPath(px, py, nil, 0)
    self.state = "Placing ladder"
    return true, nil
end

function Ladderman:completePlaceLadder()
    if not self.hasLadder then
        self:clearLadderOrder()
        self.state = "Idle"
        self:setIdleAnimation()
        return nil
    end
    local wall = self:resolveLadderTargetWall()
    if not wall then
        self:clearLadderOrder()
        self.state = "Idle"
        self:setIdleAnimation()
        return nil
    end
    local tx, ty = self:getTileCoords()
    local px = (self.ladderPlaceTile and self.ladderPlaceTile.gx) or tx
    local py = (self.ladderPlaceTile and self.ladderPlaceTile.gy) or ty
    if not SiegeLadder.static.canPlaceAt(px, py, wall) then
        local ok = self:orderPlaceLadder(wall)
        if not ok then
            self:clearLadderOrder()
            self.state = "Idle"
            self:setIdleAnimation()
        end
        return nil
    end
    local ladder = SiegeLadder.static.place(px, py, wall, self.faction)
    if ladder then
        self.hasLadder = false
        self:clearLadderOrder()
        self.state = "Idle"
        self:setIdleAnimation()
        return ladder
    end
    self:clearLadderOrder()
    self.state = "Idle"
    self:setIdleAnimation()
    return nil
end

function Ladderman:attackTarget(target)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    local resolved = resolveParent(target)
    if self.hasLadder and SiegeLadder.static.isClimbableWall(resolved) then
        if not self:isValidTarget(resolved) then
            return false
        end
        local ok = self:orderPlaceLadder(resolved)
        return ok == true
    end
    self:clearLadderOrder()
    return Soldier.attackTarget(self, target)
end

function Ladderman:stop()
    self:clearLadderOrder()
    return Soldier.stop(self)
end

function Ladderman:gotoUserWaypoint(gx, gy, waypointFloat, callback, targetLayer)
    self:clearLadderOrder()
    return Soldier.gotoUserWaypoint(self, gx, gy, waypointFloat, callback, targetLayer)
end

function Ladderman:attackMove(gx, gy)
    self:clearLadderOrder()
    return Soldier.attackMove(self, gx, gy)
end

function Ladderman:patrol(gx, gy)
    self:clearLadderOrder()
    return Soldier.patrol(self, gx, gy)
end

function Ladderman:die(killer)
    self:clearLadderOrder()
    return Soldier.die(self, killer)
end

function Ladderman:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if self.state == "Placing ladder" then
        StatusEffects.tick(self, dt)
        if self.isDead or self.state == "Dying" or self.toBeDeleted then
            return
        end
        if self.attackTimer and self.attackTimer > 0 then
            self.attackTimer = math.max(0, self.attackTimer - dt)
        end
        if not self.hasLadder then
            self:clearLadderOrder()
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        local wall = self:resolveLadderTargetWall()
        if not wall then
            self:clearLadderOrder()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        if self.isPlacingLadder then
            self.placeTimer = (self.placeTimer or 0) + dt
            if self.placeTimer >= (Ladderman.static.PLACE_DURATION or PLACE_DURATION) then
                self:completePlaceLadder()
            end
            return
        end
        local tx, ty = self:getTileCoords()
        if self.ladderPlaceTile and tx == self.ladderPlaceTile.gx and ty == self.ladderPlaceTile.gy
            and (self.elevationLayer or 0) == 0 then
            if SiegeLadder.static.canPlaceAt(tx, ty, wall) then
                self:startPlacingAnimation(wall)
            else
                local ok = self:orderPlaceLadder(wall)
                if not ok then
                    self:clearLadderOrder()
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
            self:clearLadderOrder()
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
                    local curX, curY = self:getTileCoords()
                    if SiegeLadder.static.canPlaceAt(curX, curY, wall) then
                        self.ladderPlaceTile = { gx = curX, gy = curY }
                        self:startPlacingAnimation(wall)
                    else
                        local ok = self:orderPlaceLadder(wall)
                        if not ok then
                            self:clearLadderOrder()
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
    return Soldier.update(self, dt)
end

function Ladderman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_ladder_bearer_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Ladderman:serialize()
    local data = Soldier.serialize(self)
    data.hasLadder = self.hasLadder ~= false
    data.ladderTargetWallCoords = copyCoord(self.ladderTargetWallCoords)
    data.ladderPlaceTile = copyCoord(self.ladderPlaceTile)
    data.placeTimer = self.placeTimer or 0
    data.isPlacingLadder = self.isPlacingLadder == true
    return data
end

function Ladderman:load(data)
    Soldier.load(self, data)
    self.hasLadder = data.hasLadder ~= false
    self.ladderTargetWall = nil
    self.ladderTargetWallCoords = copyCoord(data.ladderTargetWallCoords)
    self.ladderPlaceTile = copyCoord(data.ladderPlaceTile)
    self.placeTimer = (type(data.placeTimer) == "number" and data.placeTimer >= 0) and data.placeTimer or 0
    self.isPlacingLadder = data.isPlacingLadder == true
    if self.isDead or self.toBeDeleted then
        return
    end
    if self.state == "Placing ladder" then
        if not self.hasLadder or not self.ladderTargetWallCoords then
            self:clearLadderOrder()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        local wall = self:resolveLadderTargetWall()
        if not wall then
            self:clearLadderOrder()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        if self.isPlacingLadder then
            self:faceTarget(wall)
            self:playPlaceAnimation()
        elseif self.pathState ~= "Found" and self.pathState ~= "Waiting for path" then
            local ok = self:orderPlaceLadder(wall)
            if not ok then
                self:clearLadderOrder()
                self:clearPath()
                self.pathState = "none"
                self.state = "Idle"
                self:setIdleAnimation()
            end
        end
    end
end

return Ladderman
