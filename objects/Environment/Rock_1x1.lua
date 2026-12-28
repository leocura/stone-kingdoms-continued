local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local qRockKeys = { "env_rock_1x1_1", "env_rock_1x1_2", "env_rock_1x1_3" }
local useQuaternius = envQuads.getQuadList(qRockKeys) ~= nil

local Rock = _G.class("Rock", Structure)
function Rock:initialize(gx, gy, type)
    type = type or "Rock"
    Structure.initialize(self, gx, gy, type)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 100
    if useQuaternius then
        self.tileKey = qRockKeys[love.math.random(1, #qRockKeys)]
        self.tile = envQuads.getQuad(self.tileKey)
        self.offsetX = 0
        self.offsetY = 0
    else
        self.tileKey = "mountain_rocks_1tile (" .. love.math.random(1, 16) .. ")"
        self.tile = tileQuads[self.tileKey]
        self.offsetX = 0
        local _, _, _, sh = self.tile:getViewport()
        self.offsetY = -sh + 14
    end
    _G.state.map.buildingheightmap[self.cx][self.cy][self.i][self.o] = 12
    Structure.render(self)
end

function Rock:serialize()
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
    return data
end

function Rock.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    obj.tile = envQuads.getQuad(data.tileKey) or tileQuads[data.tileKey]
    if envQuads.getQuad(data.tileKey) then
        obj.offsetX = 0
        obj.offsetY = 0
    end
    obj:shadeFromTerrain()
    Structure.render(obj)
    _G.addObjectAt(obj.cx, obj.cy, obj.i, obj.o, obj)
    return obj
end

return Rock
