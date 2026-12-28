local Drawbridge = require("objects.Structures.Drawbridge")
local DrawbridgeSouth = _G.class("DrawbridgeSouth", Drawbridge)
DrawbridgeSouth.static.WIDTH = 3
DrawbridgeSouth.static.LENGTH = 3
DrawbridgeSouth.static.HEIGHT = 2
DrawbridgeSouth.static.ALIAS_NAME = "DrawbridgeAlias"
DrawbridgeSouth.static.DESTRUCTIBLE = true

function DrawbridgeSouth:initialize(gx, gy, underlyingMoatCoords)
    Drawbridge.initialize(self, gx, gy, "south", underlyingMoatCoords)
end

return DrawbridgeSouth
