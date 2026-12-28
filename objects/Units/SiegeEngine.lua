local Soldier = require("objects.Units.Soldier")
local Structure = require("objects.Structure")
local Factions = require("objects.Enums.Factions")
local UnitStats = require("objects.Combat.UnitStats")
local StatusEffects = require("objects.Combat.StatusEffects")
local anim = require("libraries.anim8")

local SiegeEngine = _G.class("SiegeEngine", Soldier)

SiegeEngine.static.IS_SIEGE = true
SiegeEngine.static.MOVE_SOUNDS = {
    _G.fx["siegeroll1"],
    _G.fx["siegeroll2"],
    _G.fx["siegeroll3"],
    _G.fx["siegeroll4"],
}
SiegeEngine.static.DEATH_SOUNDS = {
    _G.fx["siegedie_1"],
    _G.fx["siegedie_2"],
    _G.fx["siegedie_3"],
}
SiegeEngine.static.CAMP_QUADS = {
    brazier = _G.indexQuads("body_brazier", 8, 1),
    tent = _G.indexQuads("body_tent", 3, 1),
}
SiegeEngine.static.SIEGE_ENGINE_TYPES = {
    "Catapult",
    "Trebuchet",
    "Ballista",
    "Mangonel",
    "BatteringRam",
    "SiegeTower",
    "PortableShield",
}

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function isAvailableEngineer(unit)
    if not unit or not unit.class or unit.class.name ~= "Engineer" then
        return false
    end
    if unit.faction ~= Factions.PLAYER then
        return false
    end
    if not Factions.isAlive(unit) then
        return false
    end
    if unit.assignedSiegeEngine and Factions.isAlive(unit.assignedSiegeEngine) then
        return false
    end
    if unit.state == "Operating siege" then
        return false
    end
    return true
end

function SiegeEngine.static.findAvailableEngineers(count)
    local required = math.max(0, count or 1)
    local found = {}
    local combatants = _G.state and _G.state.combatants
    if not combatants or required == 0 then
        return found
    end
    for _, unit in ipairs(combatants) do
        if isAvailableEngineer(unit) then
            found[#found + 1] = unit
            if #found >= required then
                break
            end
        end
    end
    return found
end

function SiegeEngine.static.getBuildCost(engineType)
    local stats = UnitStats.get(engineType)
    if not stats or not stats.isSiege then
        return nil
    end
    return {
        gold = stats.goldCost or 0,
        wood = stats.woodCost or 0,
        engineers = stats.crewRequired or 1,
    }
end

function SiegeEngine.static.canBuild(engineType, options)
    options = options or {}
    local cost = SiegeEngine.static.getBuildCost(engineType)
    if not cost then
        return false, "invalid_engine_type"
    end
    if (_G.state and _G.state.gold or 0) < cost.gold then
        return false, "insufficient_gold"
    end
    local woodAvailable = (_G.state and _G.state.resources and _G.state.resources.wood) or 0
    if woodAvailable < cost.wood then
        return false, "insufficient_wood"
    end
    local unlimited = _G.JobController and _G.JobController.unlimitedWorkers
    if not unlimited then
        local candidates = options.engineers or SiegeEngine.static.findAvailableEngineers(cost.engineers)
        local validCount = 0
        for _, eng in ipairs(candidates) do
            if isAvailableEngineer(eng) then
                validCount = validCount + 1
            end
        end
        if validCount < cost.engineers then
            return false, "insufficient_engineers"
        end
    end
    return true, nil
end

---Atomically validates gold, wood, and Engineer crew before constructing and crewing a siege engine.
---@param engineType string
---@param gx number
---@param gy number
---@param options table|nil
---@return table|nil engine, string|nil err
function SiegeEngine.static.buildFromGuild(engineType, gx, gy, options)
    options = options or {}
    local ok, cls = pcall(require, "objects.Units." .. tostring(engineType))
    if not ok or not cls or not cls.static or not cls.static.IS_SIEGE then
        return nil, "invalid_engine_type"
    end
    local cost = SiegeEngine.static.getBuildCost(engineType)
    if not cost then
        return nil, "invalid_engine_type"
    end

    -- Atomic check phase: verify every requirement before mutating any state.
    if (_G.state and _G.state.gold or 0) < cost.gold then
        return nil, "insufficient_gold"
    end
    local woodAvailable = (_G.state and _G.state.resources and _G.state.resources.wood) or 0
    if woodAvailable < cost.wood then
        return nil, "insufficient_wood"
    end
    local unlimited = _G.JobController and _G.JobController.unlimitedWorkers
    local engineersToAssign = {}
    if not unlimited then
        local source = options.engineers or SiegeEngine.static.findAvailableEngineers(cost.engineers)
        for _, eng in ipairs(source) do
            if isAvailableEngineer(eng) then
                engineersToAssign[#engineersToAssign + 1] = eng
                if #engineersToAssign >= cost.engineers then
                    break
                end
            end
        end
        if #engineersToAssign < cost.engineers then
            return nil, "insufficient_engineers"
        end
    end

    -- Verify wood deduction can succeed via stockpile when woodCost > 0.
    if cost.wood > 0 and _G.stockpile and _G.stockpile.take then
        if not _G.stockpile:take("wood", cost.wood) then
            return nil, "insufficient_wood"
        end
    end

    if cost.gold > 0 then
        _G.state.gold = _G.state.gold - cost.gold
        if _G.ActionBar and _G.ActionBar.updateGoldCount then
            _G.ActionBar:updateGoldCount()
        end
    end

    local engine = cls:new(gx, gy, Factions.PLAYER, {
        preCrewed = unlimited == true,
    })
    if not unlimited then
        for _, eng in ipairs(engineersToAssign) do
            engine:assignEngineer(eng)
        end
    end
    return engine, nil
end

---Returns ranged damage multiplier from any nearby crewed friendly PortableShield.
---@param gx number
---@param gy number
---@param faction number
---@return number multiplier
function SiegeEngine.static.getRangedProtectionAt(gx, gy, faction)
    local combatants = _G.state and _G.state.combatants
    if not combatants then
        return 1
    end
    local best = 1
    for _, unit in ipairs(combatants) do
        if unit and unit.isSiege and unit.shieldCover and unit.faction == faction
            and Factions.isAlive(unit) and unit.isCrewed and unit:isCrewed() then
            local radius = unit.shieldRadius or 2.0
            if distanceBetween(gx, gy, unit.gx, unit.gy) <= radius then
                local mult = 1 - (unit.rangedDamageReduction or 0.5)
                if mult < best then
                    best = mult
                end
            end
        end
    end
    return best
end

function SiegeEngine:canClimb()
    return false
end

function SiegeEngine:applyFactionPalette(faction)
    local palette = Factions.getDefaultPalette(faction)
    local key = tostring(palette)
    local paletteClass = self.class.PALETTE_CLASS or self.class.name
    if _G.colortables and _G.colortables[paletteClass] and _G.colortables[paletteClass][key] then
        self:usePallete(palette, self.class.PALETTE_CLASS)
    end
end

function SiegeEngine:applySiegeStats(stats, data)
    self.isSiege = true
    self.isMobile = stats.isMobile ~= false
    self.canAttack = stats.canAttack ~= false
    self.structureDamageMultiplier = (data and data.structureDamageMultiplier)
        or stats.structureDamageMultiplier or 1.0
    self.crewRequired = (data and data.crewRequired) or stats.crewRequired or 1
    self.projectileType = (data and data.projectileType) or stats.projectileType or self.class.PROJECTILE_TYPE
    self.shieldCover = stats.shieldCover == true or (data and data.shieldCover == true)
    self.rangedDamageReduction = (data and data.rangedDamageReduction) or stats.rangedDamageReduction or 0
    self.shieldRadius = (data and data.shieldRadius) or stats.shieldRadius or 0
    if not self.isMobile then
        self.straightWalkSpeed = 0
        self.diagonalWalkSpeed = 0
    end
end

function SiegeEngine:initialize(gx, gy, type, faction, options)
    options = options or {}
    local savedRecruitLocation = _G.selectedRecruitLocation
    _G.selectedRecruitLocation = nil
    Soldier.initialize(self, gx, gy, type, faction)
    _G.selectedRecruitLocation = savedRecruitLocation

    self:applySiegeStats(UnitStats.get(self.class.name))
    self.crew = {}
    self.crewCount = 0
    self.isPreCrewed = options.preCrewed == true
    if self.isPreCrewed then
        self.crewCount = self.crewRequired
    end
    self.bridgeDeployed = false
    self.moveDir = options.moveDir or "south"
    self.previousDir = self.moveDir
    self.count = 1
    self.animated = true
    self:setIdleAnimation()
end

function SiegeEngine:pruneCrew()
    local alive = {}
    if self.crew then
        for _, eng in ipairs(self.crew) do
            if eng and Factions.isAlive(eng) and eng.assignedSiegeEngine == self then
                alive[#alive + 1] = eng
            end
        end
    end
    self.crew = alive
    if self.isPreCrewed then
        self.crewCount = math.max(self.crewRequired, #self.crew)
    else
        self.crewCount = #self.crew
    end
    return self.crewCount
end

function SiegeEngine:getCrewCount()
    return self:pruneCrew()
end

function SiegeEngine:isCrewed()
    if self.isPreCrewed then
        return true
    end
    return self:pruneCrew() >= (self.crewRequired or 1)
end

function SiegeEngine:assignEngineer(engineer)
    if not engineer or not engineer.class or engineer.class.name ~= "Engineer" then
        return false, "not_an_engineer"
    end
    if not Factions.isAlive(engineer) then
        return false, "engineer_not_alive"
    end
    if self.faction ~= nil and engineer.faction ~= nil and engineer.faction ~= self.faction then
        return false, "wrong_faction"
    end
    self:pruneCrew()
    for _, existing in ipairs(self.crew) do
        if existing == engineer then
            return true, nil
        end
    end
    if not self.isPreCrewed and #self.crew >= (self.crewRequired or 1) then
        return false, "crew_full"
    end
    if engineer.assignedSiegeEngine and engineer.assignedSiegeEngine ~= self then
        return false, "engineer_busy"
    end
    self.crew[#self.crew + 1] = engineer
    engineer.assignedSiegeEngine = self
    engineer.state = "Operating siege"
    if engineer.clearPath then
        engineer:clearPath()
    end
    engineer.pathState = "none"
    self.crewCount = self.isPreCrewed and math.max(self.crewRequired, #self.crew) or #self.crew
    self:setIdleAnimation()
    return true, nil
end

function SiegeEngine:releaseCrew()
    if self.crew then
        for _, eng in ipairs(self.crew) do
            if eng and eng.assignedSiegeEngine == self then
                eng.assignedSiegeEngine = nil
                if Factions.isAlive(eng) then
                    eng.state = "Idle"
                end
            end
        end
    end
    self.crew = {}
    if not self.isPreCrewed then
        self.crewCount = 0
    end
    if not self.isDead and self.state ~= "Dying" then
        self:setIdleAnimation()
    end
end

function SiegeEngine:setIdleAnimation()
    if self.isDead or self.state == "Dying" then
        return
    end
    local idleKey = self.class.IDLE_ANIM
    if not self:isCrewed() and self.class.UNMANNED_ANIM then
        idleKey = self.class.UNMANNED_ANIM
    end
    if self.class.ANIMATIONS and idleKey then
        local idleAnim = self:getDirectionalAnimation(self.class.ANIMATIONS, idleKey, 0.2, nil, self.moveDir, false)
        if idleAnim then
            self.animation = idleAnim
            return
        end
    end
    if self.animation then
        self.animation:pause()
    end
end

function SiegeEngine:getEffectiveStructureDamage(baseDamage)
    local dmg = self:getEffectiveDamage(baseDamage)
    return math.max(1, math.floor(dmg * (self.structureDamageMultiplier or 1.0) + 0.5))
end

local function isStructureTarget(target)
    if not target or not target.class then
        return false
    end
    if target.class.DESTRUCTIBLE and (target.class.WIDTH or target.class.LENGTH) then
        return true
    end
    return target.isInstanceOf and target:isInstanceOf(Structure)
end

function SiegeEngine:performMeleeAttack(target)
    if not self.canAttack or not self:isCrewed() then
        return false
    end
    if not self:isValidTarget(target) then
        return false
    end
    self:faceTarget(target)
    self:playAttackAnimation()
    if self.class.ATTACK_SOUNDS and #self.class.ATTACK_SOUNDS > 0 and _G.playSfx then
        local sfx = self.class.ATTACK_SOUNDS[math.random(1, #self.class.ATTACK_SOUNDS)]
        if sfx then
            _G.playSfx(self, sfx)
        end
    end
    local dmg
    if isStructureTarget(target) then
        dmg = self:getEffectiveStructureDamage(self.meleeDamage)
    else
        dmg = self:getEffectiveDamage(self.meleeDamage)
    end
    target:takeDamage(dmg, self)
    self.attackTimer = self.attackCooldown
    return true
end

function SiegeEngine:performRangedAttack(target)
    if not self.canAttack or not self:isCrewed() then
        return false
    end
    if not self:isValidTarget(target) then
        return false
    end
    self:faceTarget(target)
    self:playAttackAnimation()
    if self.class.ATTACK_SOUNDS and #self.class.ATTACK_SOUNDS > 0 and _G.playSfx then
        local sfx = self.class.ATTACK_SOUNDS[math.random(1, #self.class.ATTACK_SOUNDS)]
        if sfx then
            _G.playSfx(self, sfx)
        end
    end
    local baseDamage = self:getEffectiveDamage(self.rangedDamage)
    local attacker = self
    local projectileType = self.projectileType or self.class.PROJECTILE_TYPE or "boulder"
    if _G.ArrowController then
        local tx, ty
        if target.class and target.class.WIDTH and target.class.LENGTH then
            tx = math.floor(math.max(target.gx, math.min(self.gx, target.gx + target.class.WIDTH - 1)) + 0.5)
            ty = math.floor(math.max(target.gy, math.min(self.gy, target.gy + target.class.LENGTH - 1)) + 0.5)
        else
            tx = math.floor(target.gx + 0.5)
            ty = math.floor(target.gy + 0.5)
        end
        local onHit = function(proj)
            if not Factions.isAlive(target) then
                return
            end
            if proj and proj.hitTargets then
                for _, entry in ipairs(proj.hitTargets) do
                    if entry.target == target then
                        return
                    end
                end
            end
            local dmg = isStructureTarget(target)
                and attacker:getEffectiveStructureDamage(attacker.rangedDamage)
                or baseDamage
            if _G.ArrowController and _G.ArrowController.modifyDamageForTile then
                dmg = _G.ArrowController:modifyDamageForTile(dmg, tx, ty)
            end
            target:takeDamage(dmg, attacker)
        end
        if _G.ArrowController.shootProjectile then
            _G.ArrowController:shootProjectile(projectileType, self, tx, ty, {
                damage = baseDamage,
                structureDamageMultiplier = self.structureDamageMultiplier,
                faction = self.faction,
                attacker = self,
                onHit = onHit,
            })
        elseif _G.ArrowController.shootArrow then
            _G.ArrowController:shootArrow(self, tx, ty, onHit)
        end
    end
    self.attackTimer = self.attackCooldown
    return true
end

function SiegeEngine:attackTarget(target)
    if not self.canAttack or not self:isCrewed() then
        return false
    end
    return Soldier.attackTarget(self, target)
end

function SiegeEngine:updateAttacking(dt)
    if not self.canAttack or not self:isCrewed() then
        self:clearPath()
        self.pathState = "none"
        self.target = nil
        self.state = "Idle"
        self:setIdleAnimation()
        return
    end
    if not self.isMobile then
        if not self:isValidTarget(self.target) then
            self:resumeAfterCombat()
            return
        end
        local dist = self:distanceTo(self.target)
        if dist <= self.attackRange then
            self:faceTarget(self.target)
            if self.attackTimer <= 0 then
                if self.isRanged then
                    self:performRangedAttack(self.target)
                else
                    self:performMeleeAttack(self.target)
                end
            end
        end
        return
    end
    Soldier.updateAttacking(self, dt)
end

function SiegeEngine:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    if not self:isCrewed() then
        StatusEffects.tick(self, dt)
        if self.isDead or self.state == "Dying" or self.toBeDeleted then
            return
        end
        if self.attackTimer and self.attackTimer > 0 then
            self.attackTimer = math.max(0, self.attackTimer - dt)
        end
        return
    end
    if not self.canAttack and self.state == "Attacking" then
        self.target = nil
        self.state = "Idle"
    end
    Soldier.update(self, dt)
end

function SiegeEngine:die(killer)
    self:releaseCrew()
    return Soldier.die(self, killer)
end

function SiegeEngine:finishDeath()
    self:releaseCrew()
    Soldier.finishDeath(self)
end

function SiegeEngine:serialize()
    local data = Soldier.serialize(self)
    data.isSiege = true
    data.isMobile = self.isMobile
    data.canAttack = self.canAttack
    data.crewCount = self.crewCount
    data.crewRequired = self.crewRequired
    data.isPreCrewed = self.isPreCrewed
    data.structureDamageMultiplier = self.structureDamageMultiplier
    data.projectileType = self.projectileType
    data.bridgeDeployed = self.bridgeDeployed
    data.shieldCover = self.shieldCover
    data.rangedDamageReduction = self.rangedDamageReduction
    data.shieldRadius = self.shieldRadius
    data.crew = {}
    if self.crew and _G.state and _G.state.serializeObject then
        for _, eng in ipairs(self.crew) do
            if eng and Factions.isAlive(eng) then
                data.crew[#data.crew + 1] = _G.state:serializeObject(eng)
            end
        end
    end
    return data
end

function SiegeEngine:load(data)
    Soldier.load(self, data)
    self:applySiegeStats(UnitStats.get(self.class.name), data)
    self.isPreCrewed = data.isPreCrewed == true
    self.bridgeDeployed = data.bridgeDeployed == true
    self.crew = {}
    if data.crew and _G.state and _G.state.rawObjectIds and _G.state.dereferenceObject then
        for _, ref in ipairs(data.crew) do
            local eng = _G.state:dereferenceObject(ref)
            if eng and Factions.isAlive(eng) then
                eng.assignedSiegeEngine = self
                self.crew[#self.crew + 1] = eng
            end
        end
    end
    if self.isPreCrewed then
        self.crewCount = math.max(self.crewRequired, #self.crew)
    elseif data.crewCount ~= nil then
        self.crewCount = math.max(#self.crew, data.crewCount)
    else
        self.crewCount = #self.crew
    end
    if not data.palleteNumber then
        self:applyFactionPalette(self.faction)
    end
end

function SiegeEngine:setCustomDieAnimation(dieKey)
    if self.class.ANIMATIONS and dieKey and self.class.ANIMATIONS[dieKey] then
        self.animation = anim.newAnimation(self.class.ANIMATIONS[dieKey], 0.06, function()
            self:finishDeath()
        end, dieKey)
    end
end

return SiegeEngine
