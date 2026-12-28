local Drawbridge = require("objects.Structures.Drawbridge")
local DrawbridgeEast = _G.class("DrawbridgeEast", Drawbridge)
DrawbridgeEast.static.WIDTH = 3
DrawbridgeEast.static.LENGTH = 3
DrawbridgeEast.static.HEIGHT = 2
DrawbridgeEast.static.ALIAS_NAME = "DrawbridgeAlias"
DrawbridgeEast.static.DESTRUCTIBLE = true

function DrawbridgeEast:initialize(gx, gy, underlyingMoatCoords)
    Drawbridge.initialize(self, gx, gy, "east", underlyingMoatCoords)
end

return DrawbridgeEast
