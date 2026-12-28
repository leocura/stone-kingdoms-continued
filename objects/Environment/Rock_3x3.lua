local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local qRockKeys = { "env_rock_3x3_1", "env_rock_3x3_2" }
local useQuaternius = envQuads.getQuadList(qRockKeys) ~= nil

local Rock_3x3Alias = _G.class("Rock_3x3Alias", Structure)
Rock_3x3Alias.static.IS_ALIAS = true
Rock_3x3Alias.static.unserializable = true
function Rock_3x3Alias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.baseOffsetY = offsetY or 0
    self.additionalOffsetY = 0
    self.offsetX = offsetX or 0
    self.offsetY = self.additionalOffsetY - self.baseOffsetY
    Structure.render(self)
end

local Rock_3x3 = _G.class("Rock_3x3", Structure)
Rock_3x3.static.WIDTH = 3
Rock_3x3.static.LENGTH = 3
Rock_3x3.static.HEIGHT = 15
function Rock_3x3:initialize(gx, gy, type, rockVariation)
    type = type or "Rock_3x3"
    Structure.initialize(self, gx, gy, type)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 100
    self.tile = tileQuads["empty"]
    self.offsetX = 0
    self.offsetY = 0
    self:applyBuildingHeightMap(true)
    if useQuaternius then
        local idx = (rockVariation and qRockKeys[rockVariation]) and rockVariation or love.math.random(1, #qRockKeys)
        self.rockVariation = idx
        local qKey = qRockKeys[idx]
        self.tileKey = qKey
        local tiles, quadArray = _G.indexBuildingQuads(qKey, true, 2)
        local centerOffY = envQuads.getBuildingOffsets(qKey, 3)
        for tile = 1, tiles do
            Rock_3x3Alias:new(quadArray[tile], self.gx + tile - 1, self.gy + tiles, self,
                -envQuads.getLeftStripOffsetY(centerOffY, 3, tile))
        end
        Rock_3x3Alias:new(quadArray[tiles + 1], self.gx + tiles, self.gy + tiles, self, -centerOffY)
        for tile = 1, tiles do
            Rock_3x3Alias:new(quadArray[tiles + 1 + tile], self.gx + tiles, self.gy + (tiles - tile), self,
                -envQuads.getRightStripOffsetY(centerOffY, tile), 16)
        end
    else
        local rv = rockVariation or (16 + love.math.random(1, 16))
        self.rockVariation = rv
        local tiles, quadArray = _G.indexBuildingQuads("rocks_3x3tile (" .. rv .. ")", false, 3)
        local _, _, _, centerTileOffsetY = quadArray[tiles + 1]:getViewport()
        for tile = 1, tiles do
            Rock_3x3Alias:new(quadArray[tile], self.gx + tile - 1, self.gy + tiles, self,
                centerTileOffsetY - 16 - 32 + 8 * tile)
        end
        Rock_3x3Alias:new(quadArray[tiles + 1], self.gx + tiles, self.gy + tiles, self, centerTileOffsetY - 16)
        for tile = 1, tiles do
            Rock_3x3Alias:new(quadArray[tiles + 1 + tile], self.gx + tiles, self.gy + (tiles - tile), self,
                centerTileOffsetY - 16 - 32 + 8 * (tiles - tile) + 8, 16)
        end
    end
    Structure.render(self)
end

function Rock_3x3:serialize()
    local data = {}
    local objectData = Object.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.offsetY = self.offsetY
    data.health = self.health
    data.rockVariation = self.rockVariation
    return data
end

function Rock_3x3.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type, data.rockVariation)
    Object.deserialize(obj, data)
    return obj
end

return Rock_3x3
