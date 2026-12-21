local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.Catapult")

local Catapult = _G.class("Catapult", SiegeEngine)

Catapult.static.ATTACK_SOUNDS = { _G.fx["ca_fire1"], _G.fx["ca_fire2"], _G.fx["ca_fire3"] }
Catapult.static.LOAD_SOUNDS = { _G.fx["ca_load1"], _G.fx["ca_load2"], _G.fx["ca_load3"] }
Catapult.static.ANIMATIONS = an
Catapult.static.WALK_ANIM = "body_catapult_move"
Catapult.static.IDLE_ANIM = "body_catapult_idle_stand"
Catapult.static.ATTACK_ANIMS = { "body_catapult_fire" }
Catapult.static.DIE_ANIM = "body_catapult_die"
Catapult.static.PROJECTILE_TYPE = "boulder_medium"

function Catapult:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "Catapult", faction, options)
    self.offsetY = -20
    self.offsetX = -16
end

function Catapult:dirSubUpdate()
    local key = self:isCrewed() and "body_catapult_move_engineers" or "body_catapult_move"
    local unitAnim = self:getDirectionalAnimation(an, key, 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Catapult:load(data)
    SiegeEngine.load(self, data)
end

function Catapult:serialize()
    return SiegeEngine.serialize(self)
end

return Catapult
