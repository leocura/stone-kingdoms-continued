local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {
    die = _G.indexQuads("body_lady_die", 24),
}
AmbientCivilian.buildDirectional(an, "body_lady_idle", 24, "idle")
AmbientCivilian.buildDirectional(an, "body_lady_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_lady_run", 16, "run")

local TownLady = _G.class("TownLady", AmbientCivilian)
TownLady.static.ANIMATIONS = an
TownLady.static.PALETTE_CLASS = "Lady"

function TownLady:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownLady")
end

return TownLady
