local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.Trebuchet")

local Trebuchet = _G.class("Trebuchet", SiegeEngine)

Trebuchet.static.ATTACK_SOUNDS = { _G.fx["tr_fire1"], _G.fx["tr_fire2"], _G.fx["tr_fire3"] }
Trebuchet.static.LOAD_SOUNDS = { _G.fx["tr_load1"], _G.fx["tr_load2"] }
Trebuchet.static.ANIMATIONS = an
Trebuchet.static.WALK_ANIM = nil
Trebuchet.static.IDLE_ANIM = "body_trebuchet_idle_stand"
Trebuchet.static.ATTACK_ANIMS = { "body_trebuchet_loadfire" }
Trebuchet.static.DIE_ANIM = "body_trebuchet_die"
Trebuchet.static.PROJECTILE_TYPE = "boulder"

function Trebuchet:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "Trebuchet", faction, options)
    self.offsetY = -28
    self.offsetX = -20
end

function Trebuchet:load(data)
    SiegeEngine.load(self, data)
end

function Trebuchet:serialize()
    return SiegeEngine.serialize(self)
end

return Trebuchet
