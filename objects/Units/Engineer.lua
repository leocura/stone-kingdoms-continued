local Soldier = require("objects.Units.Soldier")
local StatusEffects = require("objects.Combat.StatusEffects")
local an = require("objects.Animations.Engineer")

local Engineer = _G.class("Engineer", Soldier)

Engineer.static.SELECTED_SOUNDS = {
    _G.fx["Crossbowman_Selected_1"], _G.fx["Crossbowman_Selected_2"], _G.fx["Archer_Selected_1"],
}
Engineer.static.MOVE_SOUNDS = {
    _G.fx["Crossbowman_Move_1"], _G.fx["Crossbowman_Move_2"], _G.fx["Crossbowman_Move_3"],
}
Engineer.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Crossbowman_Move_Inaccessible"]
Engineer.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Engineer.static.DEATH_SOUNDS = { _G.fx["swdth_04"], _G.fx["swdth_05"] }
Engineer.static.ANIMATIONS = an
Engineer.static.WALK_ANIM = "body_siege_engineer_walk"
Engineer.static.IDLE_ANIM = "body_siege_engineer_idle_stand"
Engineer.static.ATTACK_ANIMS = {}
Engineer.static.DIE_ANIM = "body_siege_engineer_die"

local function resolveOilPotTargetLayer(pot)
    local map = _G.state and _G.state.map
    if map and map.getOverpassHeight and map:getOverpassHeight(pot.gx, pot.gy) > 0 then
        return 1
    end
    return 0
end

local function isValidOilPotFor(engineer, pot)
    if not pot or pot.toBeDeleted or (pot.health or 1) <= 0 then
        return false
    end
    if pot.class and pot.class.name ~= "BoilingOilPot" then
        return false
    end
    if pot.faction and engineer.faction and pot.faction ~= engineer.faction then
        return false
    end
    return true
end

function Engineer:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Engineer", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
    self.assignedOilPot = nil
    self.targetOilPot = nil
    self.targetOilPotCoords = nil
end

function Engineer:leaveOilPot()
    local assigned = self.assignedOilPot
    self.assignedOilPot = nil
    self.targetOilPot = nil
    self.targetOilPotCoords = nil
    if assigned and assigned.assignedEngineer == self and assigned.releaseEngineer then
        assigned:releaseEngineer()
    end
end

function Engineer:orderCrewOilPot(pot)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    if not isValidOilPotFor(self, pot) then
        return false
    end
    if self.assignedOilPot and self.assignedOilPot ~= pot then
        self.assignedOilPot:releaseEngineer()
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
    self.targetOilPot = pot
    self.targetOilPotCoords = { gx = pot.gx, gy = pot.gy }

    local targetLayer = resolveOilPotTargetLayer(pot)
    local tx, ty = self:getTileCoords()
    if tx == pot.gx and ty == pot.gy and (self.elevationLayer or 0) == targetLayer then
        local ok = pot:assignEngineer(self)
        if ok then
            self.targetOilPot = nil
            self:clearPath()
            self.pathState = "none"
            self.state = "Operating oil"
            self:setIdleAnimation()
            return true
        end
        self.targetOilPot = nil
        self.targetOilPotCoords = nil
        return false
    end

    self:requestPath(pot.gx, pot.gy, nil, targetLayer)
    self.state = "Going to oil pot"
    return true
end

function Engineer:stop()
    self:leaveOilPot()
    return Soldier.stop(self)
end

function Engineer:gotoUserWaypoint(gx, gy, waypointFloat, callback, targetLayer)
    self:leaveOilPot()
    return Soldier.gotoUserWaypoint(self, gx, gy, waypointFloat, callback, targetLayer)
end

function Engineer:attackTarget(target)
    self:leaveOilPot()
    return Soldier.attackTarget(self, target)
end

function Engineer:attackMove(gx, gy)
    self:leaveOilPot()
    return Soldier.attackMove(self, gx, gy)
end

function Engineer:patrol(gx, gy)
    self:leaveOilPot()
    return Soldier.patrol(self, gx, gy)
end

function Engineer:die(killer)
    self:leaveOilPot()
    return Soldier.die(self, killer)
end

function Engineer:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if self.state == "Operating oil" then
        if not self.assignedOilPot and self.targetOilPotCoords and _G.objectFromClassAtGlobal then
            local found = _G.objectFromClassAtGlobal(
                self.targetOilPotCoords.gx, self.targetOilPotCoords.gy, "BoilingOilPot"
            )
            if isValidOilPotFor(self, found) and found.assignedEngineer == nil then
                found:assignEngineer(self)
            end
        end
        if not isValidOilPotFor(self, self.assignedOilPot)
            or self.assignedOilPot.assignedEngineer ~= self then
            self.assignedOilPot = nil
            self.targetOilPot = nil
            self.targetOilPotCoords = nil
            self.state = "Idle"
            self:setIdleAnimation()
        else
            Soldier.update(self, dt)
            return
        end
    elseif self.state == "Going to oil pot" then
        StatusEffects.tick(self, dt)
        if self.isDead or self.state == "Dying" or self.toBeDeleted then
            return
        end
        if self.attackTimer and self.attackTimer > 0 then
            self.attackTimer = math.max(0, self.attackTimer - dt)
        end
        if not self.targetOilPot and self.targetOilPotCoords and _G.objectFromClassAtGlobal then
            local found = _G.objectFromClassAtGlobal(
                self.targetOilPotCoords.gx, self.targetOilPotCoords.gy, "BoilingOilPot"
            )
            if isValidOilPotFor(self, found) then
                self:orderCrewOilPot(found)
                return
            end
        end
        local pot = self.targetOilPot
        if not isValidOilPotFor(self, pot) then
            self:leaveOilPot()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        end
        local targetLayer = resolveOilPotTargetLayer(pot)
        local tx, ty = self:getTileCoords()
        if tx == pot.gx and ty == pot.gy and (self.elevationLayer or 0) == targetLayer then
            self:clearPath()
            self.pathState = "none"
            if pot:assignEngineer(self) then
                self.targetOilPot = nil
                self.state = "Operating oil"
                self:setIdleAnimation()
            else
                self:leaveOilPot()
                self.state = "Idle"
                self:setIdleAnimation()
            end
            return
        end
        if self.pathState == "Waiting for path" then
            self:pathfind()
        elseif self.pathState == "No path" then
            self:leaveOilPot()
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
            return
        elseif self.pathState == "Found" then
            self:updateDirection()
            self:move()
            local finishedCurrentWaypoint = self.fx * 0.001 == self.waypointX
                and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none"
            if finishedCurrentWaypoint then
                if self:reachedPathEnd() then
                    self:clearPath()
                    self.pathState = "none"
                    if pot:assignEngineer(self) then
                        self.targetOilPot = nil
                        self.state = "Operating oil"
                        self:setIdleAnimation()
                    else
                        self:leaveOilPot()
                        self.state = "Idle"
                        self:setIdleAnimation()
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

function Engineer:load(data)
    Soldier.load(self, data)
    self.assignedOilPot = nil
    self.targetOilPot = nil
    self.targetOilPotCoords = nil
    if type(data.targetOilPotCoords) == "table"
        and type(data.targetOilPotCoords.gx) == "number"
        and type(data.targetOilPotCoords.gy) == "number" then
        self.targetOilPotCoords = {
            gx = data.targetOilPotCoords.gx,
            gy = data.targetOilPotCoords.gy,
        }
    end
    if self.isDead or self.toBeDeleted then
        return
    end
    local pot = nil
    if data.assignedOilPot and _G.state and _G.state.dereferenceObject and _G.state.rawObjectIds then
        local ok, deref = pcall(_G.state.dereferenceObject, _G.state, data.assignedOilPot)
        if ok and isValidOilPotFor(self, deref) then
            pot = deref
        end
    end
    if not pot and self.targetOilPotCoords and _G.objectFromClassAtGlobal then
        local found = _G.objectFromClassAtGlobal(
            self.targetOilPotCoords.gx, self.targetOilPotCoords.gy, "BoilingOilPot"
        )
        if isValidOilPotFor(self, found) then
            pot = found
        end
    end
    if self.state == "Operating oil" then
        if pot then
            pot:assignEngineer(self)
            self.targetOilPotCoords = { gx = pot.gx, gy = pot.gy }
        end
    elseif self.state == "Going to oil pot" then
        if pot then
            self:orderCrewOilPot(pot)
        elseif not self.targetOilPotCoords then
            self.state = "Idle"
            self:clearPath()
            self.pathState = "none"
        end
    end
end

function Engineer:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_siege_engineer_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Engineer:serialize()
    local data = Soldier.serialize(self)
    if self.targetOilPotCoords then
        data.targetOilPotCoords = {
            gx = self.targetOilPotCoords.gx,
            gy = self.targetOilPotCoords.gy,
        }
    elseif self.assignedOilPot and not self.assignedOilPot.toBeDeleted then
        data.targetOilPotCoords = {
            gx = self.assignedOilPot.gx,
            gy = self.assignedOilPot.gy,
        }
    end
    return data
end

return Engineer
