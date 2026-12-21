local AmbientCivilian = require("objects.Units.AmbientCivilian")

local an = {}
AmbientCivilian.buildDirectional(an, "body_trader_walk", 16, "walk")
AmbientCivilian.buildDirectional(an, "body_trader_run", 16, "run")

local TownTrader = _G.class("TownTrader", AmbientCivilian)
TownTrader.static.ANIMATIONS = an
TownTrader.static.PALETTE_CLASS = "Trader"

function TownTrader:initialize(gx, gy)
    AmbientCivilian.initialize(self, gx, gy, "TownTrader")
end

return TownTrader
