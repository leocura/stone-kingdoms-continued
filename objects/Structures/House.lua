local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local Events = require("objects.Enums.Events")

local qHouseKeys = { "house_1", "house_2" }
local useQuaternius = envQuads.getQuadList(qHouseKeys) ~= nil
local tiles, quadArray
local quadArrays
local structOffYs
if useQuaternius then
    quadArrays = {}
    structOffYs = {}
    local qReg = envQuads.getRegistry()
    for i = 1, #qHouseKeys do
        local t, qa = _G.indexBuildingQuads(qHouseKeys[i], true, 2, qReg)
        tiles = t
        quadArrays[i] = qa
        structOffYs[i] = envQuads.getStructureOffsetY(qHouseKeys[i], 4)
    end
    quadArray = quadArrays[1]
else
    tiles, quadArray = _G.indexBuildingQuads("housing (1)", true)
end
local HouseAlias = _G.class("HouseAlias", Structure)
HouseAlias.static.IS_ALIAS = true
function HouseAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function HouseAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.variant = self.variant
    data.baseOffsetY = self.baseOffsetY
    data.additionalOffsetY = self.additionalOffsetY
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function HouseAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    if data.tileKey then
        local arr = (useQuaternius and quadArrays[data.variant or 1]) or quadArray
        obj.variant = data.variant or 1
        obj.tile = arr[data.tileKey]
        obj.tileKey = data.tileKey
        if useQuaternius then
            local sOffY = structOffYs[obj.variant]
            if data.tileKey <= tiles then
                obj.baseOffsetY = -sOffY + 8 * (tiles - data.tileKey + 1)
            elseif data.tileKey > tiles + 1 then
                obj.baseOffsetY = -sOffY + 8 * (data.tileKey - (tiles + 1))
            end
            obj.offsetY = (obj.additionalOffsetY or 0) - obj.baseOffsetY
        end
        obj:render()
    end
    return obj
end

local House = _G.class("House", Structure)

House.static.WIDTH = 4
House.static.LENGTH = 4
House.static.HEIGHT = 17
House.static.ALIAS_NAME = "HouseAlias"
House.static.DESTRUCTIBLE = true
House.static.NAMEINDEX = "hovel"

function House:initialize(gx, gy, variant)
    Structure.initialize(self, gx, gy, "House")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.variant = (useQuaternius and ((variant == 1 or variant == 2) and variant or (((gx * 3 + gy * 7) % 2) + 1))) or 1
    local arr = (useQuaternius and quadArrays[self.variant]) or quadArray
    self.tile = arr[tiles + 1]
    self.offsetX = 0
    self.offsetY = useQuaternius and structOffYs[self.variant] or -39
    for tile = 1, tiles do
        local hsl = HouseAlias:new(arr[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
        hsl.variant = self.variant
    end
    for tile = 1, tiles do
        local hsl = HouseAlias:new(arr[tiles + 1 + tile], self.gx + tile, self.gy, self, -self.offsetY + 8 * tile,
            16)
        hsl.tileKey = tiles + 1 + tile
        hsl.variant = self.variant
    end

    for xx = 1, 3 do
        for yy = 1, 3 do
            HouseAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, self.offsetX, self.offsetY)
        end
    end

    self:applyBuildingHeightMap()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:updatePopulationCount()
    Structure.render(self)
end

function House:destroy()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:updatePopulationCount()
    Structure.destroy(self)
end

function House:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.variant = (useQuaternius and ((data.variant == 1 or data.variant == 2) and data.variant or 1)) or 1
    local arr = (useQuaternius and quadArrays[self.variant]) or quadArray
    if useQuaternius then
        self.offsetY = structOffYs[self.variant]
    end
    self.tile = arr[tiles + 1]
    Structure.render(self)
end

function House:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.tier = self.tier
    data.variant = self.variant
    return data
end

function House.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function House:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("house")
    _G.bus.emit(Events.UpgradeHouse, 1, self)
end

return House
