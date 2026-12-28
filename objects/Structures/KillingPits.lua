local StructureStats = require("objects.Combat.StructureStats")
local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local Factions = require("objects.Enums.Factions")

local ANIM_TRAP = "killing_pits"
local an = {
    [ANIM_TRAP] = _G.indexQuads("anim_killing_pits", 32),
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

local KillingPits = _G.class("KillingPits", Structure)
KillingPits.static.WIDTH = 1
KillingPits.static.LENGTH = 1
KillingPits.static.HEIGHT = 0
KillingPits.static.DESTRUCTIBLE = true
KillingPits.static.ANIMATIONS = an
KillingPits.static.DEFAULT_DAMAGE = 70
KillingPits.static.TRIGGER_RADIUS = 0.75

function KillingPits:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "KillingPits")
    self.health = StructureStats.getHealth("KillingPits", 50)
    self.maxHealth = self.health
    self.tile = an[ANIM_TRAP][1] or tileQuads["empty"]
    self.offsetX = 0
    self.offsetY = -4
    self.animated = false
    self.animation = anim.newAnimation(an[ANIM_TRAP], 0.05, function()
        self.animated = false
    end, ANIM_TRAP)
    self.damage = KillingPits.static.DEFAULT_DAMAGE
    self.usesLeft = 1
    self.triggered = false
    self.triggerRadius = KillingPits.static.TRIGGER_RADIUS

    if _G.state and _G.state.map then
        _G.state.map:setWalkable(self.gx, self.gy, 0)
    end
    local dc = getDefenseController()
    if dc and dc.registerKillingPit then
        dc:registerKillingPit(self)
    end
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
    Structure.render(self)
end

function KillingPits:trigger(unit)
    if self.toBeDeleted or (self.usesLeft or 0) <= 0 then
        return false
    end
    if unit and not unit.isDead and not unit.toBeDeleted and unit.takeDamage then
        unit:takeDamage(self.damage or KillingPits.static.DEFAULT_DAMAGE, self)
    end
    self.triggered = true
    self.usesLeft = math.max(0, (self.usesLeft or 1) - 1)
    self.animated = true
    self.animation = anim.newAnimation(an[ANIM_TRAP], 0.05, function()
        self.animated = false
        self.tile = an[ANIM_TRAP][#an[ANIM_TRAP]] or self.tile
    end, ANIM_TRAP)
    if _G.playSfx and _G.fx and _G.fx["pit_scoop1"] then
        _G.playSfx(self, _G.fx["pit_scoop1"])
    end
    return true
end

function KillingPits:update(_)
    if self.toBeDeleted or (self.usesLeft or 0) <= 0 then
        return
    end
    local combatants = _G.state and _G.state.combatants
    if not combatants then
        return
    end
    local r = self.triggerRadius or KillingPits.static.TRIGGER_RADIUS
    local r2 = r * r
    local map = _G.state and _G.state.map
    for _, unit in ipairs(combatants) do
        if unit and not unit.toBeDeleted and not unit.isDead and Factions.isHostile(self, unit) then
            local dx = (unit.gx or 0) - self.gx
            local dy = (unit.gy or 0) - self.gy
            if dx * dx + dy * dy <= r2 then
                local tx, ty
                if unit.getTileCoords then
                    tx, ty = unit:getTileCoords()
                else
                    tx, ty = math.floor(unit.gx), math.floor(unit.gy)
                end
                local wh = (map and map.getWalkingHeight)
                    and map:getWalkingHeight(tx, ty) or 0
                if wh <= 0 then
                    self:trigger(unit)
                    return
                end
            end
        end
    end
end

function KillingPits:destroy()
    self.animated = false
    self.animation = nil
    local dc = getDefenseController()
    if dc and dc.unregisterKillingPit then
        dc:unregisterKillingPit(self)
    end
    Structure.destroy(self)
end

function KillingPits:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.damage = self.damage or KillingPits.static.DEFAULT_DAMAGE
    data.usesLeft = self.usesLeft ~= nil and self.usesLeft or 1
    data.triggered = self.triggered == true
    data.triggerRadius = self.triggerRadius or KillingPits.static.TRIGGER_RADIUS
    return data
end

function KillingPits:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.offsetX = data.offsetX or 0
    self.offsetY = data.offsetY or -4
    self.damage = data.damage or KillingPits.static.DEFAULT_DAMAGE
    self.usesLeft = data.usesLeft ~= nil and data.usesLeft or 1
    self.triggered = data.triggered == true
    self.triggerRadius = data.triggerRadius or KillingPits.static.TRIGGER_RADIUS
    self.animated = false
    if self.triggered then
        self.tile = an[ANIM_TRAP][#an[ANIM_TRAP]] or tileQuads["empty"]
    else
        self.tile = an[ANIM_TRAP][1] or tileQuads["empty"]
    end
    self.animation = anim.newAnimation(an[ANIM_TRAP], 0.05, function()
        self.animated = false
    end, ANIM_TRAP)
    if _G.state and _G.state.map then
        _G.state.map:setWalkable(self.gx, self.gy, 0)
    end
    local dc = getDefenseController()
    if dc and dc.registerKillingPit then
        dc:registerKillingPit(self)
    end
    if _G.registerAnimatedEntity then
        _G.registerAnimatedEntity(self)
    end
    Structure.render(self)
end

function KillingPits.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return KillingPits
