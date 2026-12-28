local Unit = require("objects.Units.Unit")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local StatusEffects = require("objects.Combat.StatusEffects")

local an = require("objects.Animations.Lord")

local Lord = _G.class("Lord", Unit)

Lord.static.SELECTED_SOUNDS = {
    _G.fx and _G.fx["Swordsman_Selected_1"],
    _G.fx and _G.fx["Swordsman_Selected_2"],
    _G.fx and _G.fx["Swordsman_Selected_3"],
}
Lord.static.MOVE_SOUNDS = {
    _G.fx and _G.fx["Swordsman_Move_1"],
    _G.fx and _G.fx["Swordsman_Move_2"],
    _G.fx and _G.fx["Swordsman_Move_3"],
}
Lord.static.MOVE_INACCESSIBLE_SOUND = _G.fx and _G.fx["Swordsman_Move_Inaccessible"]
Lord.static.ATTACK_SOUNDS = {
    _G.fx and _G.fx["swclang4"],
    _G.fx and _G.fx["swclang5"],
    _G.fx and _G.fx["swhit8"],
    _G.fx and _G.fx["swhit9"],
    _G.fx and _G.fx["swhit11"],
    _G.fx and _G.fx["swhit15"],
}
Lord.static.DEATH_SOUNDS = { _G.fx and _G.fx["lorddie_01"] }

local function playLordSound(obj, pool, disallowMultiple, pitchNum)
    if not pool or not _G.playSfx then
        return false
    end
    local valid = {}
    for _, sfx in ipairs(pool) do
        if sfx then
            valid[#valid + 1] = sfx
        end
    end
    if #valid == 0 then
        return false
    end
    local chosen = valid[math.random(1, #valid)]
    _G.playSfx(obj, chosen, disallowMultiple, pitchNum)
    return true
end

function Lord:onClick()
    if self.faction ~= Factions.PLAYER then
        return
    end
    _G.selectedUnit = self
    playLordSound(self, self.class.SELECTED_SOUNDS, true, 1)
end

function Lord:canClimb()
    return true
end

function Lord:applyFactionPalette(faction)
    local palette = self.lordPalette or Factions.getDefaultPalette(faction)
    if _G.colortables and _G.colortables[self.class.name] and _G.colortables[self.class.name][tostring(palette)] then
        return self:usePallete(palette)
    end
    self.pallete = 0
    return false
end

function Lord:initialize(gx, gy, faction, options)
    Unit.initialize(self, gx, gy, "Lord")
    self.faction = faction ~= nil and faction or Factions.PLAYER
    self.lordProfileId = options and options.lordProfileId or nil
    self.lordPalette = options and options.palette or nil
    local stats = UnitStats.get("Lord")
    self.maxHealth = stats.maxHealth
    self.health = stats.maxHealth
    self.armor = stats.armor
    self.meleeDamage = stats.meleeDamage
    self.attackRange = stats.attackRange
    self.aggroRange = stats.aggroRange
    self.attackCooldown = stats.attackCooldown
    self.attackTimer = 0
    self.target = nil
    self.isDead = false
    self:applyFactionPalette(self.faction)
    self.state = "Going to keep"
    self.count = 1
    self.offsetY = -5 - 8
    self.offsetX = -8
    self.animated = true
    self.pathState = "No path"
    self.swordOut = false
    if _G.state then
        if _G.state.registerCombatant then
            _G.state:registerCombatant(self)
        elseif _G.state.combatants then
            table.insert(_G.state.combatants, self)
        end
    end
end

local function getRandomDirection(notDirection)
    local directions = { "north", "south", "east", "west", "northwest", "northeast", "southwest", "southeast" }
    local find = function(direction) for k, d in ipairs(directions) do if d == direction then return k end end end
    if notDirection ~= nil and notDirection ~= "none" then
        local removeIndex = find(notDirection)
        if removeIndex ~= nil then
            table.remove(directions, removeIndex)
        end
    end
    local index = math.random(#directions)
    return directions[index]
end

function Lord:load(data)
    Object.deserialize(self, data)
    Unit.load(self, data)
    self.faction = data.faction ~= nil and data.faction or Factions.PLAYER
    self.lordProfileId = data.lordProfileId
    self.lordPalette = data.lordPalette
    local stats = UnitStats.get("Lord")
    self.maxHealth = data.maxHealth or stats.maxHealth
    self.health = data.health ~= nil and data.health or self.maxHealth
    self.armor = data.armor ~= nil and data.armor or stats.armor
    self.meleeDamage = stats.meleeDamage
    self.attackRange = stats.attackRange
    self.aggroRange = stats.aggroRange
    self.attackCooldown = stats.attackCooldown
    self.attackTimer = 0
    self.target = nil
    StatusEffects.deserialize(self, data)
    self.isDead = (self.health <= 0 or self.state == "Dying")
    if self.isDead then
        self:finishDeath()
        return
    end
    if not data.palleteNumber then
        self:applyFactionPalette(self.faction)
    end
    if _G.state then
        if _G.state.registerCombatant then
            _G.state:registerCombatant(self)
        elseif _G.state.combatants then
            table.insert(_G.state.combatants, self)
        end
    end
    local anData = data.animation
    if anData and an[anData.animationIdentifier] then
        self.animation = anim.newAnimation(an[anData.animationIdentifier], 0.05, nil, anData.animationIdentifier)
        self.animation:deserialize(anData)
    end
end

function Lord:takeDamage(amount, attacker)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return 0
    end
    local damage = math.max(1, (amount or 0) - (self.armor or 0))
    self.health = math.max(0, self.health - damage)
    if self.health <= 0 then
        self:die(attacker)
    elseif attacker and not self.target and Factions.isHostile(self, attacker) then
        self.target = attacker
    end
    return damage
end

function Lord:findAdjacentHostile()
    local candidates = _G.state and _G.state.combatants
    if not candidates then
        return nil
    end
    local range = self.attackRange or 1.5
    local best = nil
    local bestDist = math.huge
    for _, obj in ipairs(candidates) do
        if obj ~= self and Factions.isHostile(self, obj) then
            local dx = obj.gx - self.gx
            local dy = obj.gy - self.gy
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist <= range and dist < bestDist then
                best = obj
                bestDist = dist
            end
        end
    end
    return best
end

function Lord:performMeleeAttack(target)
    if not Factions.isHostile(self, target) then
        return false
    end
    local dx = target.gx - self.gx
    local dy = target.gy - self.gy
    if dx ~= 0 or dy ~= 0 then
        local angle = math.atan2(dy, dx)
        if angle < 0 then
            angle = angle + 2 * math.pi
        end
        local deg = math.floor(angle * (180 / math.pi) + 0.5)
        if deg >= 157 and deg <= 203 then
            self.moveDir = "west"
        elseif deg > 113 and deg < 157 then
            self.moveDir = "southwest"
        elseif deg > 203 and deg < 247 then
            self.moveDir = "northwest"
        elseif deg >= 247 and deg <= 293 then
            self.moveDir = "north"
        elseif deg >= 67 and deg <= 113 then
            self.moveDir = "south"
        elseif deg >= 337 or deg <= 23 then
            self.moveDir = "east"
        elseif deg > 23 and deg < 67 then
            self.moveDir = "southeast"
        else
            self.moveDir = "northeast"
        end
        self.previousDir = self.moveDir
    end
    self.swordOut = true
    local attackAnim = self:getDirectionalAnimation("body_lord_attack_1", 0.06, function()
        if not self.isDead and self.state ~= "Dying" then
            self:doIdle(0, self.moveDir or "south")
        end
    end, self.moveDir or "south")
    if attackAnim then
        self.animation = attackAnim
    end
    target:takeDamage(self.meleeDamage, self)
    playLordSound(self, self.class.ATTACK_SOUNDS)
    self.attackTimer = self.attackCooldown or 0.9
    return true
end

function Lord:finishDeath()
    if self.toBeDeleted then
        return
    end
    if _G.state then
        if _G.state.unregisterCombatant then
            _G.state:unregisterCombatant(self)
        end
        if _G.state.combatants then
            for i = #_G.state.combatants, 1, -1 do
                if _G.state.combatants[i] == self then
                    table.remove(_G.state.combatants, i)
                end
            end
        end
    end
    if self.faction == Factions.PLAYER then
        Unit.die(self)
    else
        self.toBeDeleted = true
        _G.freeVertexFromTile(self.cx, self.cy, self.previousVertId)
        self.animation = nil
        _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
        _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
    end
end

function Lord:die(killer)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    self.isDead = true
    self.health = 0
    self.state = "Dying"
    self:clearPath()
    self.pathState = "none"
    if _G.bus then
        _G.bus.emit(Events.OnUnitKilled, self, killer)
        _G.bus.emit(Events.OnLordDied, self, killer)
        if self.faction == Factions.PLAYER then
            _G.bus.emit(Events.OnMissionFailed, "lord_died", self, killer)
        end
    end
    if _G.fx and _G.fx["lorddie_01"] and _G.playSfx then
        _G.playSfx(self, _G.fx["lorddie_01"])
    end
    if an["body_lord_die"] then
        self.animation = anim.newAnimation(an["body_lord_die"], 0.06, function()
            self:finishDeath()
        end, "body_lord_die")
    else
        self:finishDeath()
    end
    return true
end

local DIRECTION_SUFFIX = {
    west = "_w",
    southwest = "_sw",
    northwest = "_nw",
    north = "_n",
    south = "_s",
    east = "_e",
    southeast = "_se",
    northeast = "_ne",
}

function Lord:getDirectionalAnimation(animation, durations, onLoop, direction)
    if direction == "none" then
        direction = getRandomDirection()
    end
    local suffix = DIRECTION_SUFFIX[direction]
    if not suffix then
        error("Invalid animation direction!")
    end
    local key = animation .. suffix
    return anim.newAnimation(an[key], durations, onLoop, key)
end

function Lord:dirSubUpdate()
    local walkAnimationName = self.swordOut and "body_lord_walk_sword" or "body_lord_walk"
    local animation = self:getDirectionalAnimation(walkAnimationName, 0.05, nil, self.moveDir)

    if (animation ~= nil) then
        self.animation = animation
    end
end

function Lord:getRandomWaypoint(radius, anchor)
    local targetX = self.gx
    local targetY = self.gy
    local spreadRadius = radius or 5

    if anchor ~= nil then
        targetX = anchor.gx or targetX
        targetY = anchor.gy or targetY
    end

    local dx = math.random(-spreadRadius, spreadRadius)
    local dy = math.random(-spreadRadius, spreadRadius)
    if dx == 0 and dy == 0 then
        dx = 1
    end
    targetX = targetX + dx
    targetY = targetY + dy

    if not _G.state or not _G.state.map or not _G.state.map:isWalkable(targetX, targetY) then
        return -1, -1
    end

    return targetX, targetY
end

local FORTIFICATION_CLASSES = {
    "RoundTower",
    "SquareTower",
    "PerimeterTower",
    "DefenseTower",
    "WoodenTower",
    "WoodenPerimeterTower",
    "WoodenDefenseTower",
    "StoneGate",
    "StoneGateBig",
    "WoodenGate",
    "WoodenGateBig",
}

function Lord:findUnorderedRecruit()
    if not _G.state or not _G.state.combatants then
        return nil
    end
    for _, unit in ipairs(_G.state.combatants) do
        if unit ~= self
            and unit.faction == self.faction
            and not unit.isDead
            and not unit.toBeDeleted
            and not unit.orderedByLord
            and unit.class
            and unit.class.name ~= "Lord"
        then
            return unit
        end
    end
    return nil
end

function Lord:findRandomFortification()
    if not _G.BuildingManager then
        return nil
    end
    local candidates = {}
    for _, className in ipairs(FORTIFICATION_CLASSES) do
        local list = _G.BuildingManager:getPlayerBuildings(className)
        if list then
            for _, b in ipairs(list) do
                candidates[#candidates + 1] = b
            end
        end
    end
    if #candidates == 0 then
        return nil
    end
    return candidates[math.random(1, #candidates)]
end

function Lord:findWalkableTileNear(gx, gy, width, length)
    width = width or 1
    length = length or 1
    if not _G.state or not _G.state.map then
        return -1, -1
    end
    if _G.state.map:isWalkable(gx, gy) then
        return gx, gy
    end
    for xx = -1, width do
        local botY, topY = gy + length, gy - 1
        if _G.state.map:isWalkable(gx + xx, botY) then
            return gx + xx, botY
        end
        if _G.state.map:isWalkable(gx + xx, topY) then
            return gx + xx, topY
        end
    end
    for yy = 0, length - 1 do
        local leftX, rightX = gx - 1, gx + width
        if _G.state.map:isWalkable(leftX, gy + yy) then
            return leftX, gy + yy
        end
        if _G.state.map:isWalkable(rightX, gy + yy) then
            return rightX, gy + yy
        end
    end
    return -1, -1
end

local tasks = {
    "Wander", "Wander", "Wander", "Wander", "Wander",
    "Going to keep",
    "Find recruit", "Find recruit",
    "Visit fortification", "Visit fortification",
}
function Lord:chooseNewTask()
    self.pathState = "No path"
    self.swordOut = math.random(4) == 1
    local chosenTask = tasks[math.random(#tasks)]
    if self.previousTask == "Going to keep" then chosenTask = "Wander" end

    if chosenTask == "Find recruit" then
        local recruit = self:findUnorderedRecruit()
        if recruit then
            local targetX, targetY = self:findWalkableTileNear(recruit.gx, recruit.gy + 1, 1, 1)
            if targetX ~= -1 then
                recruit.orderedByLord = true
                self.previousTask = "Find recruit"
                self:clearPath()
                self:requestPath(targetX, targetY)
                self.state = "Find recruit"
                return
            end
        end
        chosenTask = "Wander"
    elseif chosenTask == "Visit fortification" then
        local fort = self:findRandomFortification()
        if fort then
            local w = (fort.class and fort.class.WIDTH) or 1
            local l = (fort.class and fort.class.LENGTH) or 1
            local targetX, targetY = self:findWalkableTileNear(fort.gx, fort.gy, w, l)
            if targetX ~= -1 then
                self.previousTask = "Visit fortification"
                self:clearPath()
                self:requestPath(targetX, targetY)
                self.state = "Visit fortification"
                return
            end
        end
        chosenTask = "Wander"
    end

    self.previousTask = chosenTask

    if chosenTask == "Wander" then
        local keepAnchor
        if _G.state and _G.state.keepX and _G.state.keepY and (_G.state.keepX ~= 0 or _G.state.keepY ~= 0) then
            keepAnchor = { gx = _G.state.keepX + 3, gy = _G.state.keepY + 8 }
        elseif _G.spawnPointX and _G.spawnPointY then
            keepAnchor = { gx = _G.spawnPointX, gy = _G.spawnPointY }
        else
            keepAnchor = _G.BuildingManager and _G.BuildingManager:getRandomBuilding() or nil
        end
        local targetX, targetY
        local circuitBreaker = 0
        repeat
            circuitBreaker = circuitBreaker + 1
            if circuitBreaker > 20 then
                self:clearPath()
                self.state = "Idle"
                local d = getRandomDirection()
                self:doIdle(0, d)
                return
            end
            targetX, targetY = self:getRandomWaypoint(10, keepAnchor)
        until (targetX ~= -1)
        self:clearPath()
        self:requestPath(targetX, targetY)
        self.state = "Wander"
    elseif chosenTask == "Going to keep" then
        local doorX, doorY = _G.spawnPointX, _G.spawnPointY
        if doorX and doorY then
            local targetX, targetY = self:findWalkableTileNear(doorX, doorY, 1, 1)
            if targetX ~= -1 then
                self:clearPath()
                self:requestPath(targetX, targetY)
                self.state = "Going to keep"
                return
            end
        end
        self:clearPath()
        self.state = "Idle"
        self:doIdle(0, getRandomDirection())
    end
end

function Lord:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    StatusEffects.tick(self, dt)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if self.attackTimer and self.attackTimer > 0 then
        self.attackTimer = math.max(0, self.attackTimer - dt)
    end
    local range = self.attackRange or 1.5
    local combatTarget = nil
    if self.target and Factions.isHostile(self, self.target) then
        local dx = self.target.gx - self.gx
        local dy = self.target.gy - self.gy
        if math.sqrt(dx * dx + dy * dy) <= range then
            combatTarget = self.target
        else
            self.target = nil
        end
    else
        self.target = nil
    end
    if not combatTarget then
        combatTarget = self:findAdjacentHostile()
        if combatTarget then
            self.target = combatTarget
        end
    end
    if combatTarget then
        self:clearPath()
        self.pathState = "none"
        if (self.attackTimer or 0) <= 0 then
            self:performMeleeAttack(combatTarget)
        end
        return
    end
    if self.pathState == "Waiting for path" then
        self:pathfind()
    elseif self.pathState == "No path" then
        local targetX, targetY = self:getRandomWaypoint(5, _G.BuildingManager:getRandomBuilding())
        if targetX and targetY and targetX >= 0 and targetY >= 0 then
            self:requestPath(targetX, targetY)
        else
            self.pathState = "none"
        end
    elseif self.state == "Go to keep" then
        self:clearPath()
        self:requestPath(_G.spawnPointX, _G.spawnPointY)
        self.state = "Wander"
    elseif self.state == "Going to keep" then
        self:updateDirection()
        self:move()
    elseif self.state == "Find recruit" then
        self:updateDirection()
        self:move()
    elseif self.state == "Wander" then
        self:updateDirection()
        self:move()
    elseif self.state == "Visit fortification" then
        self:updateDirection()
        self:move()
    end

    if self:reachedWaypoint() then
        if self:reachedPathEnd() then
            self:clearPath()
            self.state = "Idle"
            self:doIdle(0, getRandomDirection())
            return
        else
            self:setNextWaypoint()
        end
        self.count = self.count + 1
    end
end

function Lord:doIdle(idle_count, direction)
    if self.isDead or self.state == "Dying" then
        return
    end
    local doActionCallback = function()
        -- idle again recursively in a new direction
        local newDirection = getRandomDirection()
        self:doIdle(idle_count + 1, newDirection)
    end

    local r = math.random(5)
    local stopIdling = (r == 1) or idle_count > 4
    if stopIdling then
        -- finish idling
        doActionCallback = function()
            self:chooseNewTask()
        end
    end
    local idle_frame_delay = 0.8
    self.animation = self:getDirectionalAnimation("body_lord_idle_stand", idle_frame_delay, doActionCallback, direction)
end

function Lord:animate(dt)
    self:update(dt)
    Unit.animate(self)
end

function Lord:serialize()
    local data = {}
    local unitData = Unit.serialize(self)
    for k, v in pairs(unitData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.state = self.state
    data.count = self.count
    data.offsetY = self.offsetY
    data.offsetX = self.offsetX
    data.animated = self.animated
    data.faction = self.faction
    data.lordProfileId = self.lordProfileId
    data.lordPalette = self.lordPalette
    data.health = self.health
    data.maxHealth = self.maxHealth
    data.armor = self.armor
    StatusEffects.serialize(self, data)
    if self.animation then
        data.animation = self.animation:serialize()
    end
    return data
end

return Lord
