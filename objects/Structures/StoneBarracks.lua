local Structure = require("objects.Structure")
local Object = require("objects.Object")
local tileQuads = require("objects.object_quads")
local RallySpotMixin = require("objects.Mixins.RallySpotMixin")
local SID = require("objects.Controllers.LanguageController").lines

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuad("stone_barracks") ~= nil
local tiles, quadArray
local structOffY = -80
if useQuaternius then
    tiles, quadArray = _G.indexBuildingQuads("stone_barracks", true, 2, envQuads.getRegistry())
    structOffY = envQuads.getStructureOffsetY("stone_barracks", 5)
else
    tiles, quadArray = _G.indexBuildingQuads("barracks (2)", true)
end
local StoneBarracksAlias = _G.class("StoneBarracksAlias", Structure)
StoneBarracksAlias.static.IS_ALIAS = true
function StoneBarracksAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function StoneBarracksAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.baseOffsetY = self.baseOffsetY
    data.additionalOffsetY = self.additionalOffsetY
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function StoneBarracksAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    if data.tileKey then
        obj.tile = quadArray[data.tileKey]
        obj.tileKey = data.tileKey
        if useQuaternius then
            if data.tileKey <= tiles then
                obj.baseOffsetY = -structOffY + 8 * (tiles - data.tileKey + 1)
            elseif data.tileKey > tiles + 1 then
                obj.baseOffsetY = -structOffY + 8 * (data.tileKey - (tiles + 1))
            end
            obj.offsetY = (obj.additionalOffsetY or 0) - obj.baseOffsetY
        end
        obj:render()
    end
    return obj
end

local function isBarracksSpotExcluded(xx, yy)
    return (xx < 5 and yy < 5)
        or (xx == 7 and yy == 2)
        or (xx == 2 and yy == 7)
        or (xx == 7 and yy == 7)
end

local StoneBarracks = _G.class("StoneBarracks", Structure)
StoneBarracks:include(RallySpotMixin)

StoneBarracks.static.WIDTH = 5
StoneBarracks.static.LENGTH = 5
StoneBarracks.static.HEIGHT = 17
StoneBarracks.static.DESTRUCTIBLE = true
StoneBarracks.static.HOVERTEXT = SID.objects.hoverText.stoneBarracks
StoneBarracks.static.RALLY_SPOT_CONFIG = {
    field = "freeSpots",
    minX = 0,
    maxX = 9,
    minY = 0,
    maxY = 9,
    isExcluded = isBarracksSpotExcluded,
    terrainOnInit = "scarceGrass"
}

function StoneBarracks:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "StoneBarracks")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY
    for tile = 1, tiles do
        local hsl = StoneBarracksAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = StoneBarracksAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, 16)
        hsl.tileKey = tiles + 1 + tile
    end
    for xx = 0, StoneBarracks.static.WIDTH - 1 do
        for yy = 0, StoneBarracks.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                StoneBarracksAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end
    for xx = -1, 10 do
        for yy = -1, 10 do
            _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.scarceGrass)
        end
    end
    self:initRallySpots()
    self:applyBuildingHeightMap()
end

function StoneBarracks:anyFreeSpots()
    return self:hasFreeRallySpot()
end

function StoneBarracks:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("barracks")
    _G.selectedRecruitLocation = self
end

function StoneBarracks:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self:loadRallySpots(data.freeSpots)
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function StoneBarracks:serialize()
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
    data.freeSpots = self:serializeRallySpots()
    return data
end

function StoneBarracks.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function StoneBarracks:destroy()
    _G.DestructionController:destroyAtLocation(self.gx + 7, self.gy + 7, false, true)
    _G.DestructionController:destroyAtLocation(self.gx + 2, self.gy + 7, false, true)
    _G.DestructionController:destroyAtLocation(self.gx + 7, self.gy + 2, false, true)

    Structure.destroy(self)
end

return StoneBarracks
