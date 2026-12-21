local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {
    idle = _G.indexQuads("body_girl_idle", 16),
}
AmbientCivilian.buildDirectional(an, "body_girl_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_girl_run", 16, "run")
AmbientCivilian.buildDirectional(an, "body_girl_throw_rocks", 48, "throw_rocks")

local TownGirl = _G.class("TownGirl", AmbientCivilian)
TownGirl.static.ANIMATIONS = an
TownGirl.static.PALETTE_CLASS = "Girl"

function TownGirl:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownGirl")
end

return TownGirl
