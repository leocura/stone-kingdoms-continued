local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {
    idle = _G.indexQuads("body_boy_idle", 16),
}
AmbientCivilian.buildDirectional(an, "body_boy_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_boy_run", 16, "run")
AmbientCivilian.buildDirectional(an, "body_boy_throw_rocks", 48, "throw_rocks")

local TownBoy = _G.class("TownBoy", AmbientCivilian)
TownBoy.static.ANIMATIONS = an
TownBoy.static.PALETTE_CLASS = "Boy"

function TownBoy:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownBoy")
end

return TownBoy
