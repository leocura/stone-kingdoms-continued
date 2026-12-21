local Unit = require("objects.Units.Unit")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")

local an = require("objects.Animations.Lord")

local Lord = _G.class("Lord", Unit)

function Lord:initialize(gx, gy, faction)
    Unit.initialize(self, gx, gy, "Lord")
    self.faction = faction ~= nil and faction or Factions.PLAYER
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
    local palette = Factions.getDefaultPalette(self.faction)
    if _G.colortables and _G.colortables[self.class.name] and _G.colortables[self.class.name][tostring(palette)] then
        self:usePallete(palette)
    end
    self.state = "Going to keep"
    self.count = 1
    self.offsetY = -5 - 8
    self.offsetX = -8
    self.animated = true
    self.pathState = "No path"
    self.swordOut = false
    if _G.state and _G.state.combatants then
        table.insert(_G.state.combatants, self)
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
    self.isDead = (self.health <= 0 or self.state == "Dying")
    if self.isDead then
        self:finishDeath()
        return
    end
    if _G.state and _G.state.combatants then
        table.insert(_G.state.combatants, self)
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
    self.attackTimer = self.attackCooldown or 0.9
    return true
end

function Lord:finishDeath()
    if self.toBeDeleted then
        return
    end
    if _G.state and _G.state.combatants then
        for i = #_G.state.combatants, 1, -1 do
            if _G.state.combatants[i] == self then
                table.remove(_G.state.combatants, i)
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

function Lord:getDirectionalAnimation(animation, durations, onLoop, direction)
    --TODO: hardcode animations indexes so we don't concatenate strings in game
    if direction == "none" then
        direction = getRandomDirection()
    end
    if direction == "west" then
        return anim.newAnimation(an[animation .. "_w"], durations, onLoop, animation .. "_w")
    elseif direction == "southwest" then
        return anim.newAnimation(an[animation .. "_sw"], durations, onLoop, animation .. "_sw")
    elseif direction == "northwest" then
        return anim.newAnimation(an[animation .. "_nw"], durations, onLoop, animation .. "_nw")
    elseif direction == "north" then
        return anim.newAnimation(an[animation .. "_n"], durations, onLoop, animation .. "_n")
    elseif direction == "south" then
        return anim.newAnimation(an[animation .. "_s"], durations, onLoop, animation .. "_s")
    elseif direction == "east" then
        return anim.newAnimation(an[animation .. "_e"], durations, onLoop, animation .. "_e")
    elseif direction == "southeast" then
        return anim.newAnimation(an[animation .. "_se"], durations, onLoop, animation .. "_se")
    elseif direction == "northeast" then
        return anim.newAnimation(an[animation .. "_ne"], durations, onLoop, animation .. "_ne")
    end
    error("Invalid animation direction!")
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

    -- TODO: this below two lines prevent lord from going behind buildings
    targetX = targetX + math.random(spreadRadius, spreadRadius * 2)
    targetY = targetY + math.random(spreadRadius, spreadRadius * 2)

    if _G.state.map:getWalkable(targetX, targetY) == 1 then return -1, -1 end

    return targetX, targetY
end

local tasks = { "Wander", "Wander", "Wander", "Wander", "Wander", "Wander", "Wander", "Wander", "Going to keep" }
function Lord:chooseNewTask()
    self.pathState = "No path"
    self.swordOut = math.random(4) == 1
    local chosenTask = tasks[math.random(#tasks)]
    if self.previousTask == "Going to keep" then chosenTask = "Wander" end
    self.previousTask = chosenTask

    if chosenTask == "Wander" then
        -- TODO: this should really only choose the keep, and the lord should choose a location withion a large radius, perhaps 10
        -- since there are no soldiers, for now this walks to a random building to produce the 'wandering' effect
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
            targetX, targetY = self:getRandomWaypoint(10, _G.BuildingManager:getRandomBuilding())
        until (targetX ~= -1)
        self:clearPath()
        self:requestPath(targetX, targetY)
        self.state = "Wander"
    elseif chosenTask == "Going to keep" then
        -- TODO: go to keep's door and idle there for a few seconds
        -- (if using a keep-tower with a roof, stand on top)
        self:clearPath()
        self:requestPath(_G.spawnPointX, _G.spawnPointY)
        self.state = "Wander"
    elseif chosenTask == "Find recruit" then
        -- TODO: add "Giving orders" task where the lord will go to a newly recruited soldier and idle in front of them for a couple seconds
        -- he does this once for every soldier when they are recruited and then never again
        -- therefore, this task is only relevant so long as there are soldiers remaining on the map that have not yet been 'ordered'
    elseif chosenTask == "Visit fortification" then
        -- TODO: add "Visit fortification" task where the lord goes and stands on top of a random tower/gatehouse for a couple seconds
    end
end

function Lord:update(dt)
    dt = dt or _G.dt or 0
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
        self:requestPath(targetX, targetY)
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
    data.health = self.health
    data.maxHealth = self.maxHealth
    data.armor = self.armor
    if self.animation then
        data.animation = self.animation:serialize()
    end
    return data
end

return Lord
