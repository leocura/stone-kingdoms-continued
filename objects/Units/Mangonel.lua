local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.Mangonel")

local Mangonel = _G.class("Mangonel", SiegeEngine)

Mangonel.static.ATTACK_SOUNDS = { _G.fx["ma_fire1"], _G.fx["ma_fire2"], _G.fx["ma_fire3"] }
Mangonel.static.LOAD_SOUNDS = { _G.fx["ma_load1"], _G.fx["ma_load2"], _G.fx["ma_load3"] }
Mangonel.static.ANIMATIONS = an
Mangonel.static.WALK_ANIM = nil
Mangonel.static.IDLE_ANIM = "body_mangonel_idle_stand"
Mangonel.static.ATTACK_ANIMS = { "body_mangonel_fire" }
Mangonel.static.DIE_ANIM = "body_mangonel_die"
Mangonel.static.PROJECTILE_TYPE = "boulder_small"

function Mangonel:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "Mangonel", faction, options)
    self.offsetY = -20
    self.offsetX = -16
end

function Mangonel:load(data)
    SiegeEngine.load(self, data)
end

function Mangonel:serialize()
    return SiegeEngine.serialize(self)
end

return Mangonel
