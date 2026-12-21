local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {}
AmbientCivilian.buildDirectional(an, "body_peasant_idle", 8, "idle")
AmbientCivilian.buildDirectional(an, "body_peasant_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_man_burning_run", 24, "burning_run")
AmbientCivilian.buildDirectional(an, "body_man_burning_dying", 15, "burning_dying")

local TownMan = _G.class("TownMan", AmbientCivilian)
TownMan.static.ANIMATIONS = an
TownMan.static.PALETTE_CLASS = "Peasant"

function TownMan:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownMan")
end

return TownMan
