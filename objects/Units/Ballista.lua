local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.Ballista")

local Ballista = _G.class("Ballista", SiegeEngine)

Ballista.static.ATTACK_SOUNDS = {
    _G.fx["ballistalaunch_01"],
    _G.fx["ballistalaunch_02"],
    _G.fx["ballistalaunch_03"],
}
Ballista.static.LOAD_SOUNDS = {
    _G.fx["baliscrank_01"],
    _G.fx["baliscrank_02"],
    _G.fx["baliscrank_03"],
}
Ballista.static.ANIMATIONS = an
Ballista.static.PALETTE_CLASS = "Catapult"
Ballista.static.WALK_ANIM = "body_ballista_rotate"
Ballista.static.IDLE_ANIM = "body_ballista_idle_stand"
Ballista.static.ATTACK_ANIMS = { "body_ballista_fire" }
Ballista.static.DIE_ANIM = "body_ballista_die"
Ballista.static.PROJECTILE_TYPE = "ballista_bolt"

function Ballista:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "Ballista", faction, options)
    self.offsetY = -18
    self.offsetX = -14
end

function Ballista:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_ballista_rotate", 0.12, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Ballista:load(data)
    SiegeEngine.load(self, data)
end

function Ballista:serialize()
    return SiegeEngine.serialize(self)
end

return Ballista
