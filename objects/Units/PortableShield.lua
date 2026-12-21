local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.PortableShield")

local PortableShield = _G.class("PortableShield", SiegeEngine)

PortableShield.static.PALETTE_CLASS = "Shield"
PortableShield.static.ATTACK_SOUNDS = {}
PortableShield.static.ANIMATIONS = an
PortableShield.static.WALK_ANIM = "body_shield_walk"
PortableShield.static.IDLE_ANIM = "body_shield_walk"
PortableShield.static.UNMANNED_ANIM = "body_shield_unmanned"
PortableShield.static.ATTACK_ANIMS = {}
PortableShield.static.DIE_ANIM = "body_shield_destroyed"

function PortableShield:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "PortableShield", faction, options)
    self.offsetY = -14
    self.offsetX = -10
    self.canAttack = false
    self.shieldCover = true
end

function PortableShield:dirSubUpdate()
    local key = self:isCrewed() and "body_shield_walk" or "body_shield_unmanned"
    local unitAnim = self:getDirectionalAnimation(an, key, 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function PortableShield:load(data)
    SiegeEngine.load(self, data)
    self.canAttack = false
    self.shieldCover = true
end

function PortableShield:serialize()
    return SiegeEngine.serialize(self)
end

return PortableShield
