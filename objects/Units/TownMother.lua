local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {
    idle = _G.indexQuads("body_mother_idle_1", 16),
    idle_2 = _G.indexQuads("body_mother_idle_2", 16),
}
AmbientCivilian.buildDirectional(an, "body_mother_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_mother_run", 16, "run")

local TownMother = _G.class("TownMother", AmbientCivilian)
TownMother.static.ANIMATIONS = an
TownMother.static.PALETTE_CLASS = "Mother"

function TownMother:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownMother")
end

return TownMother
