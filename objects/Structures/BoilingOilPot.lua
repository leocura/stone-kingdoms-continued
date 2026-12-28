local StructureStats = require("objects.Combat.StructureStats")
local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local Factions = require("objects.Enums.Factions")

local ANIM_POT = "pot"
local ANIM_FILL = "fill"
local ANIM_FIRE = "fire"
local ANIM_LADDER = "ladder"

local an = {
    [ANIM_POT] = _G.indexQuads("anim_boiled_oil_pot", 61),
    [ANIM_FILL] = _G.indexQuads("anim_boiled_oil_fill", 32),
    [ANIM_FIRE] = _G.indexQuads("anim_boiled_oil_fire", 16),
    [ANIM_LADDER] = _G.indexQuads("anim_boiled_oil_ladder", 29),
}

local OIL_TANK_QUAD = tileQuads["pitch_tank"]
local OIL_DUMP_SFX = { "oildump_1", "oildump_2", "oildump_3", "oildump_4" }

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

local function isAliveEngineer(eng)
    return eng and not eng.isDead and not eng.toBeDeleted and eng.state ~= "Dying"
        and (not eng.class or eng.class.name == "Engineer")
end

local BoilingOilPot = _G.class("BoilingOilPot", Structure)
BoilingOilPot.static.WIDTH = 1
BoilingOilPot.static.LENGTH = 1
BoilingOilPot.static.HEIGHT = 8
BoilingOilPot.static.DESTRUCTIBLE = true
BoilingOilPot.static.IS_WALL_ATTACHMENT = true
BoilingOilPot.static.ANIMATIONS = an
BoilingOilPot.static.TANK_QUAD = OIL_TANK_QUAD
BoilingOilPot.static.DEFAULT_COOLDOWN = 6.0
BoilingOilPot.static.DEFAULT_DAMAGE = 55
BoilingOilPot.static.DEFAULT_POUR_RANGE = 3.5
BoilingOilPot.static.DEFAULT_AOE_RADIUS = 2.0
BoilingOilPot.static.DEFAULT_CHARGES = 10

function BoilingOilPot:initialize(gx, gy, faction)
    Structure.initialize(self, gx, gy, "BoilingOilPot")
    self.faction = faction ~= nil and faction or (self.faction ~= nil and self.faction or Factions.PLAYER)
    self.health = StructureStats.getHealth("BoilingOilPot", 120)
    self.maxHealth = self.health
    self.tile = an[ANIM_POT][1] or OIL_TANK_QUAD
    self.offsetX = -12
    self.offsetY = -36
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_POT], 0.1, nil, ANIM_POT)
    self.assignedEngineer = nil
    self.cooldown = BoilingOilPot.static.DEFAULT_COOLDOWN
    self.cooldownTimer = 0
    self.damage = BoilingOilPot.static.DEFAULT_DAMAGE
    self.pourRange = BoilingOilPot.static.DEFAULT_POUR_RANGE
    self.aoeRadius = BoilingOilPot.static.DEFAULT_AOE_RADIUS
    self.oilCharges = BoilingOilPot.static.DEFAULT_CHARGES
    self.unlimitedOil = false
    self.tankQuad = OIL_TANK_QUAD
    self.pouring = false

    local dc = getDefenseController()
    if dc and dc.registerBoilingOilPot then
        dc:registerBoilingOilPot(self)
    end
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
    Structure.render(self)
end

function BoilingOilPot:pruneEngineer()
    if self.assignedEngineer and not isAliveEngineer(self.assignedEngineer) then
        if self.assignedEngineer.assignedOilPot == self then
            self.assignedEngineer.assignedOilPot = nil
        end
        self.assignedEngineer = nil
    end
end

function BoilingOilPot:isCrewed()
    self:pruneEngineer()
    return self.assignedEngineer ~= nil
end

function BoilingOilPot:assignEngineer(engineer)
    if not isAliveEngineer(engineer) then
        return false, "invalid_engineer"
    end
    if engineer.faction and self.faction and engineer.faction ~= self.faction then
        return false, "hostile_engineer"
    end
    if self.assignedEngineer and self.assignedEngineer ~= engineer then
        self:releaseEngineer()
    end
    self.assignedEngineer = engineer
    engineer.assignedOilPot = self
    return true
end

function BoilingOilPot:getMountedElevation()
    local map = _G.state and _G.state.map
    if not map then
        return 0
    end
    local wh = map.getWalkingHeight and (map:getWalkingHeight(self.gx, self.gy) or 0) or 0
    local oh = map.getOverpassHeight and (map:getOverpassHeight(self.gx, self.gy) or 0) or 0
    return math.max(wh, oh)
end

function BoilingOilPot:canHitUnit(unit)
    if not unit then
        return false
    end
    local unitH = 0
    if unit.getWalkingHeight then
        unitH = unit:getWalkingHeight() or 0
    else
        local map = _G.state and _G.state.map
        if map and map.getWalkingHeight then
            unitH = map:getWalkingHeight(math.floor(unit.gx or 0), math.floor(unit.gy or 0)) or 0
        end
    end
    local potH = self:getMountedElevation()
    local maxHitH = math.max(0, potH - 12)
    return unitH <= maxHitH and unitH < 36
end

function BoilingOilPot:releaseEngineer()
    local eng = self.assignedEngineer
    if eng then
        eng.assignedOilPot = nil
        if eng.targetOilPot == self then
            eng.targetOilPot = nil
        end
        if eng.state == "Operating oil" then
            eng.targetOilPotCoords = nil
            eng.state = "Idle"
            if eng.setIdleAnimation then
                eng:setIdleAnimation()
            end
        end
    end
    self.assignedEngineer = nil
end

function BoilingOilPot:refill(amount)
    self.oilCharges = (self.oilCharges or 0) + (amount or BoilingOilPot.static.DEFAULT_CHARGES)
    return self.oilCharges
end

function BoilingOilPot:findNearestHostileInRange()
    local combatants = _G.state and _G.state.combatants
    if not combatants then
        return nil
    end
    local r = self.pourRange or BoilingOilPot.static.DEFAULT_POUR_RANGE
    local r2 = r * r
    local best, bestD2 = nil, r2 + 0.001
    for _, unit in ipairs(combatants) do
        if unit and not unit.toBeDeleted and not unit.isDead and Factions.isHostile(self, unit) then
            local dx = (unit.gx or 0) - self.gx
            local dy = (unit.gy or 0) - self.gy
            local d2 = dx * dx + dy * dy
            if d2 <= r2 and self:canHitUnit(unit) and d2 < bestD2 then
                best = unit
                bestD2 = d2
            end
        end
    end
    return best
end

function BoilingOilPot:pour(targetGX, targetGY, options)
    options = options or {}
    if not options.force and not self:isCrewed() then
        return false, "uncrewed"
    end
    if (self.cooldownTimer or 0) > 0 then
        return false, "cooldown"
    end
    if not self.unlimitedOil and (self.oilCharges or 0) <= 0 then
        return false, "empty"
    end

    targetGX = targetGX ~= nil and targetGX or self.gx
    targetGY = targetGY ~= nil and targetGY or self.gy
    local dx = targetGX - self.gx
    local dy = targetGY - self.gy
    local maxRange = self.pourRange or BoilingOilPot.static.DEFAULT_POUR_RANGE
    if (dx * dx + dy * dy) > (maxRange * maxRange) then
        return false, "out_of_range"
    end

    local r = self.aoeRadius or BoilingOilPot.static.DEFAULT_AOE_RADIUS
    local r2 = r * r
    local baseDmg = self.damage or BoilingOilPot.static.DEFAULT_DAMAGE
    local hits = 0

    local combatants = _G.state and _G.state.combatants
    if combatants then
        local snapshot = {}
        for i = 1, #combatants do
            snapshot[i] = combatants[i]
        end
        for i = 1, #snapshot do
            local unit = snapshot[i]
            if unit and not unit.toBeDeleted and not unit.isDead and unit.takeDamage
                and Factions.isHostile(self, unit) then
                local udx = (unit.gx or 0) - targetGX
                local udy = (unit.gy or 0) - targetGY
                local d2 = udx * udx + udy * udy
                if d2 <= r2 and self:canHitUnit(unit) then
                    local dist = math.sqrt(d2)
                    local falloff = 1 - 0.5 * (dist / math.max(r, 0.001))
                    local dmg = math.max(1, math.floor(baseDmg * falloff + 0.5))
                    unit:takeDamage(dmg, self)
                    hits = hits + 1
                end
            end
        end
    end

    local ignited = 0
    local dc = getDefenseController()
    if dc then
        if dc.handleFireImpact then
            ignited = dc:handleFireImpact(targetGX, targetGY, self, math.ceil(r))
        end
        if dc.spawnOilDropVfx then
            dc:spawnOilDropVfx(self.gx, self.gy, targetGX, targetGY, 1)
            dc:spawnOilDropVfx(self.gx, self.gy, targetGX + 0.3, targetGY - 0.2, 2)
        end
    end

    if _G.playSfx and _G.fx then
        local dumpKey = OIL_DUMP_SFX[math.random(1, #OIL_DUMP_SFX)]
        if _G.fx[dumpKey] then
            _G.playSfx(self, _G.fx[dumpKey])
        end
        if _G.fx["ignite_oil"] then
            _G.playSfx(self, _G.fx["ignite_oil"])
        end
    end

    self.cooldownTimer = self.cooldown or BoilingOilPot.static.DEFAULT_COOLDOWN
    if not self.unlimitedOil then
        self.oilCharges = math.max(0, (self.oilCharges or 0) - 1)
    end
    self.pouring = true
    self.animation = anim.newAnimation(an[ANIM_POT], 0.06, function()
        self.pouring = false
        self.animation = anim.newAnimation(an[ANIM_FILL], 0.1, nil, ANIM_FILL)
    end, ANIM_POT)

    return true, { hits = hits, ignited = ignited }
end

function BoilingOilPot:update(dt)
    local delta = dt or _G.dt or 0
    if delta <= 0 or self.toBeDeleted then
        return
    end
    self:pruneEngineer()
    if (self.cooldownTimer or 0) > 0 then
        self.cooldownTimer = math.max(0, self.cooldownTimer - delta)
    end
    if self:isCrewed() and (self.cooldownTimer or 0) <= 0
        and (self.unlimitedOil or (self.oilCharges or 0) > 0) then
        local target = self:findNearestHostileInRange()
        if target then
            self:pour(target.gx, target.gy)
        end
    end
end

function BoilingOilPot:destroy()
    self:releaseEngineer()
    self.animated = false
    self.animation = nil
    local dc = getDefenseController()
    if dc and dc.unregisterBoilingOilPot then
        dc:unregisterBoilingOilPot(self)
    end
    Structure.destroy(self)
end

function BoilingOilPot:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.faction = self.faction ~= nil and self.faction or Factions.PLAYER
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.cooldown = self.cooldown or BoilingOilPot.static.DEFAULT_COOLDOWN
    data.cooldownTimer = self.cooldownTimer or 0
    data.damage = self.damage or BoilingOilPot.static.DEFAULT_DAMAGE
    data.pourRange = self.pourRange or BoilingOilPot.static.DEFAULT_POUR_RANGE
    data.aoeRadius = self.aoeRadius or BoilingOilPot.static.DEFAULT_AOE_RADIUS
    data.oilCharges = self.oilCharges ~= nil and self.oilCharges or BoilingOilPot.static.DEFAULT_CHARGES
    data.unlimitedOil = self.unlimitedOil == true
    data.pouring = self.pouring == true
    if self.assignedEngineer and _G.state and _G.state.serializeObject then
        data.assignedEngineer = _G.state:serializeObject(self.assignedEngineer)
    end
    if self.animation then
        data.animation = self.animation:serialize()
    end
    return data
end

function BoilingOilPot:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    if _G.state and _G.state.object and _G.isObjectAt and _G.addObjectAt
        and not _G.isObjectAt(self.cx, self.cy, self.i, self.o, self) then
        _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    end
    self.faction = data.faction ~= nil and data.faction or (self.faction ~= nil and self.faction or Factions.PLAYER)
    self.maxHealth = data.maxHealth or StructureStats.getHealth("BoilingOilPot", 120)
    self.tile = an[ANIM_POT][1] or OIL_TANK_QUAD
    self.tankQuad = OIL_TANK_QUAD
    self.offsetX = data.offsetX or -12
    self.offsetY = data.offsetY or -36
    self.animated = true
    self.assignedEngineer = nil
    if data.assignedEngineer and _G.state and _G.state.dereferenceObject and _G.state.rawObjectIds then
        local ok, eng = pcall(_G.state.dereferenceObject, _G.state, data.assignedEngineer)
        if ok and isAliveEngineer(eng)
            and (not eng.faction or not self.faction or eng.faction == self.faction) then
            self.assignedEngineer = eng
            eng.assignedOilPot = self
            if eng.state == "Going to oil pot" then
                eng.state = "Operating oil"
                eng.targetOilPot = nil
            end
        end
    end
    self.cooldown = data.cooldown or BoilingOilPot.static.DEFAULT_COOLDOWN
    self.cooldownTimer = data.cooldownTimer or 0
    self.damage = data.damage or BoilingOilPot.static.DEFAULT_DAMAGE
    self.pourRange = data.pourRange or BoilingOilPot.static.DEFAULT_POUR_RANGE
    self.aoeRadius = data.aoeRadius or BoilingOilPot.static.DEFAULT_AOE_RADIUS
    self.oilCharges = data.oilCharges ~= nil and data.oilCharges or BoilingOilPot.static.DEFAULT_CHARGES
    self.unlimitedOil = data.unlimitedOil == true
    self.pouring = data.pouring == true
    if data.animation and an[data.animation.animationIdentifier] then
        local animId = data.animation.animationIdentifier
        self.animation = anim.newAnimation(an[animId], 0.1, nil, animId)
        self.animation:deserialize(data.animation)
    else
        self.animation = anim.newAnimation(an[ANIM_POT], 0.1, nil, ANIM_POT)
    end
    local dc = getDefenseController()
    if dc and dc.registerBoilingOilPot then
        dc:registerBoilingOilPot(self)
    end
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
    Structure.render(self)
end

function BoilingOilPot.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return BoilingOilPot
