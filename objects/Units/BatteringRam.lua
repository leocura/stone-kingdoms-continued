local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.BatteringRam")

local BatteringRam = _G.class("BatteringRam", SiegeEngine)

BatteringRam.static.ATTACK_SOUNDS = {
    _G.fx["ramhit_01"],
    _G.fx["ramhit_02"],
    _G.fx["ramhit_03"],
}
BatteringRam.static.ANIMATIONS = an
BatteringRam.static.WALK_ANIM = "body_ram_move"
BatteringRam.static.IDLE_ANIM = "body_ram_idle_stand"
BatteringRam.static.ATTACK_ANIMS = { "body_ram_anim" }
BatteringRam.static.DIE_ANIM = "body_ram_destroyed"

function BatteringRam:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "BatteringRam", faction, options)
    self.offsetY = -22
    self.offsetX = -18
end

function BatteringRam:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_ram_move", 0.1, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function BatteringRam:load(data)
    SiegeEngine.load(self, data)
end

function BatteringRam:serialize()
    return SiegeEngine.serialize(self)
end

return BatteringRam
