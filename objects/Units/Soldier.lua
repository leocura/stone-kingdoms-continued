local Unit = require("objects.Units.Unit")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local StatusEffects = require("objects.Combat.StatusEffects")

local Soldier = _G.class("Soldier", Unit)

Soldier.static.MOVE_SOUNDS = {}
Soldier.static.MOVE_INACCESSIBLE_SOUND = nil
Soldier.static.ATTACK_SOUNDS = {}
Soldier.static.HIT_SOUNDS = {}
Soldier.static.DEATH_SOUNDS = {}
Soldier.static.ANIMATIONS = nil
Soldier.static.WALK_ANIM = nil
Soldier.static.IDLE_ANIM = nil
Soldier.static.ATTACK_ANIMS = {}
Soldier.static.DIE_ANIM = nil

local VALID_STANCES = {
    stand_ground = true,
    defensive = true,
    aggressive = true,
}

local SCAN_INTERVAL = 0.3
local REPATH_INTERVAL = 0.5
local AGGRESSIVE_MIN_RANGE = 15
local UNREACHABLE_TARGET_TTL = 3.0
local MAX_MELEE_HEIGHT_DIFF = 28

local function getGameTime()
    return (_G.state and _G.state.gameTime) or 0
end

local function isStructureTarget(target)
    return target ~= nil and target.class ~= nil
        and target.class.WIDTH ~= nil and target.class.LENGTH ~= nil
end

local function directionFromDelta(dx, dy)
    local angle = math.atan2(dy, dx)
    if angle < 0 then
        angle = angle + 2 * math.pi
    end
    angle = math.floor(angle * (180 / math.pi) + 0.5)
    if angle < 0 then
        angle = angle + 360
    end
    if angle >= 157 and angle <= 203 then
        return "west"
    elseif angle > 113 and angle < 157 then
        return "southwest"
    elseif angle > 203 and angle < 247 then
        return "northwest"
    elseif angle >= 247 and angle <= 293 then
        return "north"
    elseif angle >= 67 and angle <= 113 then
        return "south"
    elseif angle >= 337 or angle <= 23 then
        return "east"
    elseif angle > 23 and angle < 67 then
        return "southeast"
    else
        return "northeast"
    end
end

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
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

local animKeyCache = {}
local validSoundScratch = {}
local siegeEngineChecked = false
local cachedSiegeEngine = nil

local function getSiegeEngineClass()
    if not siegeEngineChecked then
        siegeEngineChecked = true
        local ok, mod = pcall(require, "objects.Units.SiegeEngine")
        if ok then
            cachedSiegeEngine = mod
        end
    end
    return cachedSiegeEngine
end

local function getDirectionalAnimKey(animation, direction)
    local byDir = animKeyCache[animation]
    if not byDir then
        byDir = {}
        animKeyCache[animation] = byDir
    end
    local cached = byDir[direction]
    if cached then
        return cached
    end
    local suffix = DIRECTION_SUFFIX[direction]
    if not suffix then
        error("Invalid animation direction!")
    end
    cached = animation .. suffix
    byDir[direction] = cached
    return cached
end

local function playSoundList(obj, sounds, disallowMultiple)
    if not sounds or #sounds == 0 or not _G.playSfx then
        return
    end
    local validCount = 0
    for i = 1, #sounds do
        local sfx = sounds[i]
        if sfx then
            validCount = validCount + 1
            validSoundScratch[validCount] = sfx
        end
    end
    if validCount == 0 then
        return
    end
    local chosen = validSoundScratch[math.random(1, validCount)]
    for i = 1, validCount do
        validSoundScratch[i] = nil
    end
    _G.playSfx(obj, chosen, disallowMultiple)
end

function Soldier:canClimb()
    return true
end

function Soldier:applyStats(stats, data)
    self.stats = stats
    self.maxHealth = (data and data.maxHealth) or stats.maxHealth
    if data and data.health ~= nil then
        self.health = data.health
    else
        self.health = self.maxHealth
    end
    self.armor = (data and data.armor ~= nil) and data.armor or stats.armor
    self.meleeDamage = stats.meleeDamage
    self.rangedDamage = stats.rangedDamage
    self.attackRange = stats.attackRange
    self.aggroRange = stats.aggroRange
    self.attackCooldown = stats.attackCooldown
    self.isRanged = stats.isRanged
    local speed = stats.moveSpeed or 1
    self.straightWalkSpeed = 2400 * speed
    self.diagonalWalkSpeed = 1500 * speed
end

function Soldier:applyFactionPalette(faction)
    local palette = Factions.getDefaultPalette(faction)
    local paletteClass = (self.class and self.class.PALETTE_CLASS) or self.class.name
    local override = self.class and self.class.PALETTE_CLASS or nil
    if _G.colortables and _G.colortables[paletteClass] and _G.colortables[paletteClass][tostring(palette)] then
        return self:usePallete(palette, override)
    end
    self.pallete = 0
    return false
end

local function claimRecruitSpot(soldier, recruitLocation)
    if type(recruitLocation) ~= "table" or type(recruitLocation.getNextFreeSpot) ~= "function" then
        return nil, nil
    end
    local spotGX, spotGY = recruitLocation:getNextFreeSpot(soldier)
    if not spotGX and type(recruitLocation.reclaimStaleSpots) == "function" then
        recruitLocation:reclaimStaleSpots()
        spotGX, spotGY = recruitLocation:getNextFreeSpot(soldier)
    end
    if type(spotGX) == "number" and type(spotGY) == "number" then
        return spotGX, spotGY
    end
    return nil, nil
end

local function copyGridPoint(pt)
    if type(pt) == "table" and type(pt.gx) == "number" and type(pt.gy) == "number" then
        return { gx = pt.gx, gy = pt.gy }
    end
    return nil
end

local function sanitizeNonNegativeNumber(v)
    if type(v) == "number" and v >= 0 and v == v then
        return v
    end
    return 0
end

function Soldier:initialize(gx, gy, type, faction)
    Unit.initialize(self, gx, gy, type)
    self.faction = faction ~= nil and faction or Factions.PLAYER
    self:applyStats(UnitStats.get(self.class.name))
    self.stance = "defensive"
    self.target = nil
    self.manualTarget = false
    self.attackTimer = 0
    self.scanTimer = 0
    self.chaseRepathTimer = 0
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.unreachableTargets = {}
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self.homeGX = gx
    self.homeGY = gy
    self.isDead = false
    self.waitingForPathMaxTime = 60
    self.pathFoundCallback = nil
    if _G.state then
        if _G.state.registerCombatant then
            _G.state:registerCombatant(self)
        elseif _G.state.combatants then
            table.insert(_G.state.combatants, self)
        end
    end

    self:applyFactionPalette(self.faction)

    if self.faction == Factions.PLAYER and _G.selectedRecruitLocation then
        local recruitLoc = _G.selectedRecruitLocation
        local barracksType = recruitLoc.class and recruitLoc.class.name or nil
        local targetState = nil
        if barracksType == "Barracks" or barracksType == "StoneBarracks" or barracksType == "Cathedral" then
            targetState = "Going to barracks"
        elseif barracksType == "EngineersGuild" or barracksType == "TunnelersGuild" then
            targetState = "Going to guild"
        end

        if targetState then
            local spotGX, spotGY = claimRecruitSpot(self, recruitLoc)
            if spotGX then
                self.state = targetState
                self.homeGX = spotGX
                self.homeGY = spotGY
                self:requestPath(spotGX, spotGY)
            else
                self.state = "Idle"
                self.pathState = "none"
            end
        else
            self.state = "Idle"
            self.pathState = "none"
        end
    else
        self.state = "Idle"
        self.pathState = "none"
    end
end

function Soldier:getDirectionalAnimation(an, animation, durations, onLoop, direction, randomStart)
    if not an then
        return nil
    end
    if direction == "none" or not direction then
        direction = "west"
    end
    local key = getDirectionalAnimKey(animation, direction)
    if not an[key] then
        return nil
    end
    local unitAnim = anim.newAnimation(an[key], durations, onLoop, key)
    if randomStart ~= false and #unitAnim.frames >= 10 then
        unitAnim:gotoFrame(math.random(10))
    end
    return unitAnim
end

function Soldier:dirSubUpdate()
    if self.class.ANIMATIONS and self.class.WALK_ANIM then
        local unitAnim = self:getDirectionalAnimation(
            self.class.ANIMATIONS, self.class.WALK_ANIM, 0.08, nil, self.moveDir
        )
        if unitAnim then
            self.animation = unitAnim
        end
    end
end

function Soldier:setIdleAnimation()
    if self.isDead or self.state == "Dying" then
        return
    end
    if self.class.ANIMATIONS and self.class.IDLE_ANIM then
        local idleAnim = self:getDirectionalAnimation(
            self.class.ANIMATIONS, self.class.IDLE_ANIM, 0.2, nil, self.moveDir, false
        )
        if idleAnim then
            self.animation = idleAnim
            return
        end
    end
    if self.animation then
        self.animation:pause()
    end
end

function Soldier:playAttackAnimation()
    local attackAnims = self.class.ATTACK_ANIMS
    if not self.class.ANIMATIONS or not attackAnims or #attackAnims == 0 then
        return
    end
    local chosen = attackAnims[math.random(1, #attackAnims)]
    local attackAnim = self:getDirectionalAnimation(self.class.ANIMATIONS, chosen, 0.06, function()
        self:setIdleAnimation()
    end, self.moveDir, false)
    if attackAnim then
        self.animation = attackAnim
    end
end

function Soldier:faceTarget(target)
    if not target then
        return
    end
    local dx = target.gx - self.gx
    local dy = target.gy - self.gy
    if dx == 0 and dy == 0 then
        return
    end
    self.moveDir = directionFromDelta(dx, dy)
    self.previousDir = self.moveDir
end

function Soldier:distanceTo(target)
    if not target then
        return math.huge
    end
    if target.class and target.class.WIDTH and target.class.LENGTH then
        local tx = math.max(target.gx, math.min(self.gx, target.gx + target.class.WIDTH - 1))
        local ty = math.max(target.gy, math.min(self.gy, target.gy + target.class.LENGTH - 1))
        return distanceBetween(self.gx, self.gy, tx, ty)
    end
    return distanceBetween(self.gx, self.gy, target.gx, target.gy)
end

function Soldier:isValidTarget(target)
    if target and target.class and target.class.DESTRUCTIBLE == false then
        return false
    end
    return Factions.isHostile(self, target)
end

function Soldier:getElevationRangeBonus(target)
    if not self.isRanged then
        return 0
    end
    local myH = self.getWalkingHeight and self:getWalkingHeight() or 0
    if target then
        local targetH = 0
        if target.getWalkingHeight then
            targetH = target:getWalkingHeight() or 0
        elseif isStructureTarget(target) then
            local map = _G.state and _G.state.map
            if map and map.getWalkingHeight then
                targetH = map:getWalkingHeight(math.floor(target.gx), math.floor(target.gy)) or 0
            end
        end
        local deltaH = myH - targetH
        return math.max(-2, math.min(6, math.floor(deltaH / 12)))
    end
    return math.min(6, math.floor(myH / 12))
end

function Soldier:getEffectiveAttackRange(target)
    local base = self.attackRange or 0
    if not self.isRanged then
        return base
    end
    return math.max(1, base + self:getElevationRangeBonus(target))
end

function Soldier:getEffectiveAggroRange()
    local base = self.aggroRange or 0
    if not self.isRanged then
        return base
    end
    return base + self:getElevationRangeBonus(nil)
end

function Soldier:canMeleeReach(target)
    if not target then
        return false
    end
    if isStructureTarget(target) then
        return true
    end
    local myH = self.getWalkingHeight and self:getWalkingHeight() or 0
    local targetH = target.getWalkingHeight and target:getWalkingHeight() or 0
    return math.abs(myH - targetH) <= MAX_MELEE_HEIGHT_DIFF
end

function Soldier:markTargetUnreachable(target, duration)
    if not target then
        return
    end
    self.unreachableTargets = self.unreachableTargets or {}
    self.unreachableTargets[target] = getGameTime() + (duration or UNREACHABLE_TARGET_TTL)
    self.scanTimer = SCAN_INTERVAL
end

function Soldier:isTargetUnreachable(target)
    if not target or not self.unreachableTargets then
        return false
    end
    local expiry = self.unreachableTargets[target]
    if not expiry then
        return false
    end
    if getGameTime() >= expiry then
        self.unreachableTargets[target] = nil
        return false
    end
    return true
end

function Soldier:getScanRadius()
    if self.stance == "stand_ground" then
        return self:getEffectiveAttackRange(nil)
    elseif self.stance == "aggressive" then
        return math.max(self:getEffectiveAggroRange(), AGGRESSIVE_MIN_RANGE)
    end
    return self:getEffectiveAggroRange()
end

function Soldier:findNearestHostile(radius)
    local state = _G.state
    local combatants = state and state.combatants
    local candidates = combatants or (state and state.activeEntities)
    if not candidates then
        return nil
    end
    local now = getGameTime()
    if self.unreachableTargets and next(self.unreachableTargets) then
        for t, expiry in pairs(self.unreachableTargets) do
            if now >= expiry or not Factions.isAlive(t) then
                self.unreachableTargets[t] = nil
            end
        end
    end
    local maxRadius = radius or self:getScanRadius()
    local isStandGround = self.stance == "stand_ground"
    local isDefensiveIdle = self.stance == "defensive" and self.state == "Idle"
    local anchorX, anchorY = self.gx, self.gy
    if isDefensiveIdle and self.homeGX ~= nil and self.homeGY ~= nil then
        anchorX, anchorY = self.homeGX, self.homeGY
    end
    local searchX, searchY = self.gx, self.gy
    local searchRadius = maxRadius
    if isStandGround then
        searchRadius = radius or self:getEffectiveAttackRange(nil)
    elseif isDefensiveIdle then
        searchX, searchY = anchorX, anchorY
    end

    local best = nil
    local bestDist = math.huge
    local function consider(obj)
        if obj ~= self and Factions.isHostile(self, obj)
            and not (self.unreachableTargets and self.unreachableTargets[obj] and now < self.unreachableTargets[obj]) then
            local distFromSelf = self:distanceTo(obj)
            local withinRange
            if isStandGround then
                withinRange = distFromSelf <= self:getEffectiveAttackRange(obj)
            elseif isDefensiveIdle then
                withinRange = distanceBetween(anchorX, anchorY, obj.gx, obj.gy) <= maxRadius
            else
                withinRange = distFromSelf <= maxRadius
            end
            if withinRange and distFromSelf < bestDist then
                best = obj
                bestDist = distFromSelf
            end
        end
    end

    local spatialIndex = combatants and state.combatSpatialIndex
    if spatialIndex then
        if spatialIndex.count ~= #combatants then
            spatialIndex:rebuild(combatants)
        end
        spatialIndex:queryRadius(searchX, searchY, searchRadius + 1, consider)
        return best
    end

    for i = 1, #candidates do
        consider(candidates[i])
    end
    return best
end

function Soldier:scanForTargets()
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return nil
    end
    return self:findNearestHostile(self:getScanRadius())
end

function Soldier:setStance(stance)
    if not VALID_STANCES[stance] then
        return false
    end
    self.stance = stance
    if stance == "stand_ground" and self.target and not self.manualTarget then
        if self:distanceTo(self.target) > self:getEffectiveAttackRange(self.target) then
            self.target = nil
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            self:setIdleAnimation()
        end
    end
    return true
end

function Soldier:attackTarget(target)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    if target and target.parent then
        target = target.parent
        if target["_ref"] and _G.state and _G.state.dereferenceObject then
            target = _G.state:dereferenceObject(target)
        end
    end
    if not self:isValidTarget(target) then
        return false
    end
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self:releasePathFoundCallback()
    self.target = target
    self.manualTarget = true
    self.chaseRepathTimer = 0
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.state = "Attacking"
    return true
end

function Soldier:releasePathFoundCallback()
    local cb = self.pathFoundCallback
    self.pathFoundCallback = nil
    if type(cb) == "function" then
        cb(false)
    end
end

function Soldier:stop()
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.target = nil
    self.manualTarget = false
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self:releasePathFoundCallback()
    self:clearPath()
    self.pathState = "none"
    self.state = "Idle"
    self.homeGX = math.floor(self.gx)
    self.homeGY = math.floor(self.gy)
    self:setIdleAnimation()
end

function Soldier:attackMove(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.target = nil
    self.manualTarget = false
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self:releasePathFoundCallback()
    self.attackMoveDestination = { gx = gx, gy = gy }
    self.homeGX = gx
    self.homeGY = gy
    self:requestPath(gx, gy)
    self.state = "Attack moving"
    return true
end

function Soldier:patrol(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.target = nil
    self.manualTarget = false
    self.attackMoveDestination = nil
    self:releasePathFoundCallback()
    self.patrolOrigin = { gx = math.floor(self.gx), gy = math.floor(self.gy) }
    self.patrolDestination = { gx = gx, gy = gy }
    self.patrolReturning = false
    self:requestPath(gx, gy)
    self.state = "Patrolling"
    return true
end

function Soldier:findAdjacentWalkableTile(target)
    local tx = math.floor(target.gx)
    local ty = math.floor(target.gy)
    local map = _G.state and _G.state.map
    if not map then
        return nil, nil, nil
    end
    local isStruct = isStructureTarget(target)
    local targetH = (not isStruct and target.getWalkingHeight) and (target:getWalkingHeight() or 0) or nil
    local canClimb = self.canClimb and self:canClimb() or false
    local bestX, bestY, bestLayer = nil, nil, 0
    local bestDist = math.huge
    local minX, maxX = tx - 1, tx + 1
    local minY, maxY = ty - 1, ty + 1
    if isStruct then
        maxX = tx + target.class.WIDTH
        maxY = ty + target.class.LENGTH
    end
    local maxLayer = map.getOverpassHeight and 1 or 0
    for nx = minX, maxX do
        for ny = minY, maxY do
            local insideBuilding = isStruct and
                nx >= tx and nx < tx + target.class.WIDTH and ny >= ty and ny < ty + target.class.LENGTH
            local sameTile = (not isStruct) and nx == tx and ny == ty
            if not insideBuilding and not sameTile then
                for layer = 0, maxLayer do
                    local walkable = map.isLayerWalkable
                        and map:isLayerWalkable(nx, ny, layer)
                        or (layer == 0 and map:getWalkable(nx, ny) == 0)
                    if walkable then
                        local candH = map.getEffectiveWalkingHeight
                            and map:getEffectiveWalkingHeight(nx, ny, layer)
                            or ((map.getWalkingHeight and map:getWalkingHeight(nx, ny)) or 0)
                        local climbOk = (candH == 0 and layer == 0) or canClimb
                        local heightOk = (targetH == nil) or (math.abs(candH - targetH) <= MAX_MELEE_HEIGHT_DIFF)
                        if climbOk and heightOk then
                            local d = distanceBetween(self.gx, self.gy, nx, ny)
                            if d < bestDist then
                                bestDist = d
                                bestX, bestY, bestLayer = nx, ny, layer
                            end
                        end
                    end
                end
            end
        end
    end
    if bestX == nil then
        return nil, nil, nil
    end
    return bestX, bestY, bestLayer
end

function Soldier:getEffectiveDamage(baseDamage)
    local dmg = baseDamage or 0
    if self.faction == Factions.PLAYER and _G.PopularityController and _G.PopularityController.getCombatStrengthMultiplier then
        dmg = dmg * _G.PopularityController:getCombatStrengthMultiplier()
    end
    return dmg
end

function Soldier:performMeleeAttack(target)
    if not self:isValidTarget(target) then
        return false
    end
    self:faceTarget(target)
    self:playAttackAnimation()
    playSoundList(self, self.class.ATTACK_SOUNDS)
    target:takeDamage(self:getEffectiveDamage(self.meleeDamage), self)
    self.attackTimer = self.attackCooldown
    return true
end

function Soldier:performRangedAttack(target)
    if not self:isValidTarget(target) then
        return false
    end
    self:faceTarget(target)
    self:playAttackAnimation()
    playSoundList(self, self.class.ATTACK_SOUNDS)
    local damage = self:getEffectiveDamage(self.rangedDamage)
    local hitSounds = self.class.HIT_SOUNDS
    local attacker = self
    if _G.ArrowController then
        local tx, ty
        if isStructureTarget(target) then
            tx = math.floor(math.max(target.gx, math.min(self.gx, target.gx + target.class.WIDTH - 1)) + 0.5)
            ty = math.floor(math.max(target.gy, math.min(self.gy, target.gy + target.class.LENGTH - 1)) + 0.5)
        elseif target.getTileCoords then
            tx, ty = target:getTileCoords()
        else
            tx = math.floor(target.gx)
            ty = math.floor(target.gy)
        end
        local originHeight = self.getWalkingHeight and self:getWalkingHeight() or 0
        local targetHeight = 0
        if target.getWalkingHeight then
            targetHeight = target:getWalkingHeight() or 0
        elseif isStructureTarget(target) and _G.state and _G.state.map and _G.state.map.getWalkingHeight then
            targetHeight = _G.state.map:getWalkingHeight(tx, ty) or 0
        end
        local targetLayer = target.elevationLayer or 0
        local onHit = function()
            if Factions.isAlive(target) then
                local finalDamage = damage
                if _G.ArrowController and _G.ArrowController.modifyDamageForTile then
                    finalDamage = _G.ArrowController:modifyDamageForTile(damage, tx, ty, originHeight, targetHeight)
                end
                if target.faction and not target.isSiege then
                    local SiegeEngine = getSiegeEngineClass()
                    if SiegeEngine and SiegeEngine.static and SiegeEngine.static.getRangedProtectionAt then
                        local mult = SiegeEngine.static.getRangedProtectionAt(target.gx, target.gy, target.faction)
                        if mult < 1 then
                            finalDamage = math.max(1, math.floor(finalDamage * mult + 0.5))
                        end
                    end
                end
                target:takeDamage(finalDamage, attacker)
                playSoundList(target, hitSounds)
            end
        end
        local projectileType = self.projectileType or (self.class and self.class.PROJECTILE_TYPE) or "arrow"
        if _G.ArrowController.shootProjectile then
            _G.ArrowController:shootProjectile(projectileType, self, tx, ty, {
                originHeight = originHeight,
                targetHeight = targetHeight,
                targetLayer = targetLayer,
                onHit = onHit,
            })
        elseif _G.ArrowController.shootArrow then
            _G.ArrowController:shootArrow(self, tx, ty, onHit)
        end
    end
    self.attackTimer = self.attackCooldown
    return true
end

function Soldier:takeDamage(amount, attacker)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return 0
    end
    local raw = amount or 0
    local damage = math.max(1, raw - (self.armor or 0))
    self.health = math.max(0, self.health - damage)
    if self.health <= 0 then
        self:die(attacker)
        return damage
    end
    if attacker and not self.target and self.state == "Idle" and self:isValidTarget(attacker)
        and not self:isTargetUnreachable(attacker) then
        local dist = self:distanceTo(attacker)
        local effRange = self:getEffectiveAttackRange(attacker)
        local canReach = self:canMeleeReach(attacker)
        if self.stance == "stand_ground" then
            if dist <= effRange and (self.isRanged or canReach) then
                self.target = attacker
                self.manualTarget = false
                self.state = "Attacking"
            end
        elseif self.isRanged or canReach or (self.canClimb and self:canClimb()) then
            self.target = attacker
            self.manualTarget = false
            self.chaseRepathTimer = 0
            self.state = "Attacking"
        end
    end
    return damage
end

function Soldier:finishDeath()
    if self.toBeDeleted then
        return
    end
    if _G.state and _G.state.unregisterCombatant then
        _G.state:unregisterCombatant(self)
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

function Soldier:die(killer)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false
    end
    self.isDead = true
    self.health = 0
    self.state = "Dying"
    self:clearPath()
    self.pathState = "none"
    self.target = nil
    self.manualTarget = false
    self.attackMoveDestination = nil
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self:releasePathFoundCallback()
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    if self.faction == Factions.PLAYER and _G.soldiers then
        _G.soldiers = math.max(0, _G.soldiers - 1)
    end
    if _G.Commander and _G.Commander.removeUnit then
        _G.Commander:removeUnit(self)
    end
    if _G.selectedUnit == self then
        _G.selectedUnit = nil
    end
    if _G.bus then
        _G.bus.emit(Events.OnUnitKilled, self, killer)
    end
    playSoundList(self, self.class.DEATH_SOUNDS)
    local dieAnimKey = self.class.DIE_ANIM
    if self.class.ANIMATIONS and dieAnimKey and self.class.ANIMATIONS[dieAnimKey] then
        self.animation = anim.newAnimation(self.class.ANIMATIONS[dieAnimKey], 0.06, function()
            self:finishDeath()
        end, dieAnimKey)
    else
        self:finishDeath()
    end
    return true
end

function Soldier:gotoUserWaypoint(gx, gy, waypointFloat, callback, targetLayer)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        if callback then callback() end
        return
    end
    self:releasePathFoundCallback()
    self.target = nil
    self.manualTarget = false
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self.homeGX = gx
    self.homeGY = gy
    local pathfindable = self:requestPath(gx, gy, nil, targetLayer)
    if self.animation then
        self.animation:pause()
    end
    if not pathfindable then
        print("Soldier: can't go there my lord")
        local inaccessible = self.class.MOVE_INACCESSIBLE_SOUND
        if inaccessible and inaccessible.isPlaying and not inaccessible:isPlaying() then
            _G.playSfx(self, inaccessible, true, 1)
        end
        if callback then callback() end
        return
    end
    if callback then self.pathFoundCallback = callback end
    if #self.class.MOVE_SOUNDS > 0 then
        local randomNumber = math.random(1, #self.class.MOVE_SOUNDS)
        local isPlaying = false
        for _, sfx in pairs(self.class.MOVE_SOUNDS) do
            if sfx and sfx.isPlaying and sfx:isPlaying() then
                isPlaying = true
                break
            end
        end
        if not isPlaying then
            _G.playSfx(self, self.class.MOVE_SOUNDS[randomNumber], true, 1)
        end
    end
    self.waypointFloat = waypointFloat
    self.state = "Waiting to go to waypoint"
end

function Soldier:onClick()
    if self.faction ~= Factions.PLAYER then
        return
    end
    _G.selectedUnit = self
    if self.class.SELECTED_SOUNDS and #self.class.SELECTED_SOUNDS > 0 then
        local randomNumber = math.random(1, #self.class.SELECTED_SOUNDS)
        _G.playSfx(self, self.class.SELECTED_SOUNDS[randomNumber], true, 1)
    end
end

function Soldier:resumeAfterCombat()
    self.target = nil
    self.manualTarget = false
    if self.attackMoveDestination then
        self:requestPath(self.attackMoveDestination.gx, self.attackMoveDestination.gy)
        self.state = "Attack moving"
    elseif self.patrolDestination and self.patrolOrigin then
        local dest = self.patrolReturning and self.patrolOrigin or self.patrolDestination
        self:requestPath(dest.gx, dest.gy)
        self.state = "Patrolling"
    elseif self.stance == "defensive" and self.homeGX ~= nil and self.homeGY ~= nil and
        distanceBetween(self.gx, self.gy, self.homeGX, self.homeGY) > 1.5 then
        self:requestPath(math.floor(self.homeGX), math.floor(self.homeGY))
        self.state = "Returning home"
    else
        self:clearPath()
        self.pathState = "none"
        self.state = "Idle"
        self:setIdleAnimation()
    end
end

function Soldier:updateAttacking(dt)
    if not self:isValidTarget(self.target) then
        self:resumeAfterCombat()
        return
    end
    local dist = self:distanceTo(self.target)
    local effRange = self:getEffectiveAttackRange(self.target)
    local effAggro = self:getEffectiveAggroRange()
    local meleeReachable = self:canMeleeReach(self.target)
    if self.stance == "defensive" and not self.manualTarget and self.homeGX ~= nil and self.homeGY ~= nil then
        local anchorDist = distanceBetween(self.homeGX, self.homeGY, self.target.gx, self.target.gy)
        if anchorDist > effAggro * 1.5 and dist > effRange then
            self:resumeAfterCombat()
            return
        end
    end

    if self.isRanged then
        if dist <= 1.5 and meleeReachable then
            self:clearPath()
            self.pathState = "none"
            if self.attackTimer <= 0 then
                self:performMeleeAttack(self.target)
            end
            return
        elseif dist <= effRange then
            self:clearPath()
            self.pathState = "none"
            self:faceTarget(self.target)
            if self.attackTimer <= 0 then
                self:performRangedAttack(self.target)
            end
            return
        end
    else
        if dist <= self.attackRange and meleeReachable then
            self:clearPath()
            self.pathState = "none"
            if self.attackTimer <= 0 then
                self:performMeleeAttack(self.target)
            end
            return
        end
    end

    if self.stance == "stand_ground" and not self.manualTarget then
        self.target = nil
        self:clearPath()
        self.pathState = "none"
        self.state = "Idle"
        self:setIdleAnimation()
        return
    end

    if not self.isRanged and not meleeReachable and self.pathState == "No path" then
        self:markTargetUnreachable(self.target)
        self:resumeAfterCombat()
        return
    end

    self.chaseRepathTimer = math.max(0, (self.chaseRepathTimer or 0) - dt)
    if self.pathState == "Waiting for path" then
        self:pathfind()
    else
        local targetGX = math.floor(self.target.gx)
        local targetGY = math.floor(self.target.gy)
        local targetMoved = targetGX ~= self.lastChaseTargetGX or targetGY ~= self.lastChaseTargetGY
        local needsRepath = (self.pathState == "none" or not self.pathState)
            or (self.pathState == "No path" and self.chaseRepathTimer <= 0)
            or (targetMoved and self.chaseRepathTimer <= 0)
        if needsRepath then
            local tx, ty, tLayer = self:findAdjacentWalkableTile(self.target)
            if tx and ty then
                self.lastChaseTargetGX = targetGX
                self.lastChaseTargetGY = targetGY
                self:requestPath(tx, ty, nil, tLayer)
                self.chaseRepathTimer = REPATH_INTERVAL
            elseif not self.isRanged and not meleeReachable then
                self:markTargetUnreachable(self.target)
                self:resumeAfterCombat()
                return
            elseif self.pathState ~= "Found" then
                self.pathState = "No path"
                self.chaseRepathTimer = REPATH_INTERVAL
            end
        end
    end
    if self.pathState == "Found" then
        self:updateDirection()
        self:move()
        if self.fx * 0.001 == self.waypointX and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none" then
            if self:reachedPathEnd() then
                self:clearPath()
                self.pathState = "none"
            else
                self:setNextWaypoint()
                self.count = self.count + 1
            end
        end
    end
end

function Soldier:update(dt)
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
    if self.waypointFloat and not self.waypointFloat.active then
        self.waypointFloat = nil
    end

    if self.state == "Attacking" then
        self:updateAttacking(dt)
        return
    end

    local canScan = self.state == "Idle" or self.state == "Attack moving"
        or self.state == "Patrolling" or self.state == "Returning home"
    if not self.target and canScan then
        self.scanTimer = (self.scanTimer or 0) + dt
        if self.scanTimer >= SCAN_INTERVAL then
            self.scanTimer = 0
            local enemy = self:scanForTargets()
            if enemy then
                self.target = enemy
                self.manualTarget = false
                self.chaseRepathTimer = 0
                self.lastChaseTargetGX = nil
                self.lastChaseTargetGY = nil
                self.state = "Attacking"
                return
            end
        end
    end

    if self.pathState == "Waiting for path" then
        self:pathfind()
    elseif self.state == "Waiting to go to waypoint" and self.pathState == "No path" then
        if self.waypointFloat and self.waypointFloat.active then
            self.waypointFloat:remove()
        end
        self.waypointFloat = nil
        self:clearPath()
        self.pathState = "none"
        self.state = "Idle"
        self:setIdleAnimation()
        self:releasePathFoundCallback()
    elseif self.state == "Waiting to go to waypoint" and self.pathState == "Found" then
        if type(self.pathFoundCallback) == "function" then
            local cb = self.pathFoundCallback
            self.pathFoundCallback = true
            cb(true)
        elseif self.pathFoundCallback ~= true then
            self.state = "Going to waypoint"
        end
    elseif self.state == "Going to barracks" or self.state == "Going to guild" or
        self.state == "Going to waypoint" or self.state == "Attack moving" or
        self.state == "Patrolling" or self.state == "Returning home" then
        if (self.state == "Attack moving" or self.state == "Patrolling" or self.state == "Returning home")
            and self.pathState == "No path" then
            self:clearPath()
            self.pathState = "none"
            self.attackMoveDestination = nil
            self.patrolOrigin = nil
            self.patrolDestination = nil
            self.patrolReturning = false
            self.state = "Idle"
            self:setIdleAnimation()
        elseif self.pathState == "Found" then
            self:updateDirection()
            self:move()
        end
    elseif self.state == "Go to barracks" then
        local spotGX, spotGY = claimRecruitSpot(self, _G.selectedRecruitLocation)
        if spotGX then
            self.homeGX, self.homeGY = spotGX, spotGY
            self:requestPath(spotGX, spotGY)
            self.state = "Going to barracks"
        else
            self.state = "Idle"
            self.pathState = "none"
            self:setIdleAnimation()
        end
    elseif self.state == "Go to guild" then
        local spotGX, spotGY = claimRecruitSpot(self, _G.selectedRecruitLocation)
        if spotGX then
            self.homeGX, self.homeGY = spotGX, spotGY
            self:requestPath(spotGX, spotGY)
            self.state = "Going to guild"
        else
            self.state = "Idle"
            self.pathState = "none"
            self:setIdleAnimation()
        end
    end

    local finishedCurrentWaypoint = self.fx * 0.001 == self.waypointX
        and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none"
    if finishedCurrentWaypoint then
        local finishedEntirePath = self:reachedPathEnd()
        if finishedEntirePath then
            self:clearPath()
            if self.state == "Going to barracks" or self.state == "Going to guild" then
                self.moveDir = "south"
                self:dirSubUpdate()
                Unit.animate(self) -- render one time to orient itself south
                self.homeGX, self.homeGY = math.floor(self.gx), math.floor(self.gy)
            elseif self.state == "Going to waypoint" then
                if self.waypointFloat and self.waypointFloat.active then
                    self.waypointFloat:remove()
                    self.waypointFloat = nil
                end
            elseif self.state == "Attack moving" then
                self.attackMoveDestination = nil
            elseif self.state == "Patrolling" then
                if self.patrolOrigin and self.patrolDestination then
                    self.patrolReturning = not self.patrolReturning
                    local nextDest = self.patrolReturning and self.patrolOrigin or self.patrolDestination
                    self:requestPath(nextDest.gx, nextDest.gy)
                    return
                end
            end
            if self.animation then
                self.animation:pause()
            end
            self.state = "Idle"
            return
        else
            self:setNextWaypoint()
        end
        self.count = self.count + 1
    end
end

function Soldier:animate(dt)
    self:update(dt)
    Unit.animate(self)
end

function Soldier:serialize()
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
    data.stance = self.stance
    data.homeGX = self.homeGX
    data.homeGY = self.homeGY
    data.attackTimer = sanitizeNonNegativeNumber(self.attackTimer)
    data.scanTimer = sanitizeNonNegativeNumber(self.scanTimer)
    data.chaseRepathTimer = sanitizeNonNegativeNumber(self.chaseRepathTimer)
    data.patrolOrigin = copyGridPoint(self.patrolOrigin)
    data.patrolDestination = copyGridPoint(self.patrolDestination)
    data.patrolReturning = self.patrolReturning == true
    data.attackMoveDestination = copyGridPoint(self.attackMoveDestination)
    StatusEffects.serialize(self, data)
    if self.animation then
        data.animation = self.animation:serialize()
    end
    return data
end

function Soldier:load(data)
    Object.deserialize(self, data)
    Unit.load(self, data)
    self.faction = data.faction ~= nil and data.faction or Factions.PLAYER
    self:applyStats(UnitStats.get(self.class.name), data)
    self.stance = (data.stance and VALID_STANCES[data.stance]) and data.stance or "defensive"
    self.homeGX = data.homeGX ~= nil and data.homeGX or self.gx
    self.homeGY = data.homeGY ~= nil and data.homeGY or self.gy
    StatusEffects.deserialize(self, data)
    self.target = nil
    self.manualTarget = false
    self.attackTimer = sanitizeNonNegativeNumber(data.attackTimer)
    self.scanTimer = sanitizeNonNegativeNumber(data.scanTimer)
    self.chaseRepathTimer = sanitizeNonNegativeNumber(data.chaseRepathTimer)
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.unreachableTargets = {}
    self.waypointFloat = nil
    self.patrolOrigin = copyGridPoint(data.patrolOrigin)
    self.patrolDestination = copyGridPoint(data.patrolDestination)
    self.patrolReturning = data.patrolReturning == true
    self.attackMoveDestination = copyGridPoint(data.attackMoveDestination)
    self.pathFoundCallback = nil
    self.isDead = (self.health <= 0 or self.state == "Dying")
    if self.isDead then
        self:finishDeath()
        return
    end
    local resetFromTransientState = false
    if self.state == "Patrolling" then
        if self.patrolOrigin and self.patrolDestination then
            local nextDest = self.patrolReturning and self.patrolOrigin or self.patrolDestination
            self:requestPath(nextDest.gx, nextDest.gy)
        else
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            resetFromTransientState = true
        end
    elseif self.state == "Attack moving" then
        if self.attackMoveDestination then
            self:requestPath(self.attackMoveDestination.gx, self.attackMoveDestination.gy)
        else
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            resetFromTransientState = true
        end
    elseif self.state == "Returning home" then
        if type(self.homeGX) == "number" and type(self.homeGY) == "number"
            and (math.floor(self.homeGX) ~= math.floor(self.gx)
                or math.floor(self.homeGY) ~= math.floor(self.gy)) then
            self:requestPath(self.homeGX, self.homeGY)
        else
            self:clearPath()
            self.pathState = "none"
            self.state = "Idle"
            resetFromTransientState = true
        end
    end
    if _G.state then
        if _G.state.registerCombatant then
            _G.state:registerCombatant(self)
        elseif _G.state.combatants then
            table.insert(_G.state.combatants, self)
        end
    end
    if not data.palleteNumber then
        self:applyFactionPalette(self.faction)
    end
    local anData = data.animation
    if anData and self.class.ANIMATIONS and self.class.ANIMATIONS[anData.animationIdentifier] then
        self.animation = anim.newAnimation(
            self.class.ANIMATIONS[anData.animationIdentifier], 0.05, nil, anData.animationIdentifier
        )
        self.animation:deserialize(anData)
    end
    if resetFromTransientState then
        self:setIdleAnimation()
    end
end

return Soldier
