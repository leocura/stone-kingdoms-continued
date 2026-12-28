local Structure = require("objects.Structure")
local Object = require("objects.Object")
local tileQuads = require("objects.object_quads")
local RallySpotMixin = require("objects.Mixins.RallySpotMixin")
local SID = require("objects.Controllers.LanguageController").lines

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuad("engineers_guild") ~= nil
local tiles, quadArray
local structOffY = -59
if useQuaternius then
    tiles, quadArray = _G.indexBuildingQuads("engineers_guild", true, 2, envQuads.getRegistry())
    structOffY = envQuads.getStructureOffsetY("engineers_guild", 5)
else
    tiles, quadArray = _G.indexBuildingQuads("siege_building (1)", true)
end
local EngineersGuildAlias = _G.class("EngineersGuildAlias", Structure)
EngineersGuildAlias.static.IS_ALIAS = true
function EngineersGuildAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function EngineersGuildAlias:serialize()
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

function EngineersGuildAlias.static:deserialize(data)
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

local EngineersGuild = _G.class("EngineersGuild", Structure)
EngineersGuild:include(RallySpotMixin)

EngineersGuild.static.WIDTH = 5
EngineersGuild.static.LENGTH = 5
EngineersGuild.static.HEIGHT = 17
EngineersGuild.static.DESTRUCTIBLE = true
EngineersGuild.static.HOVERTEXT = SID.objects.hoverText.engineersGuild
EngineersGuild.static.RALLY_SPOT_CONFIG = {
    field = "freeSpots",
    minX = 1,
    maxX = 9,
    minY = 5,
    maxY = 9
}

function EngineersGuild:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "EngineersGuild")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY
    for tile = 1, tiles do
        local hsl = EngineersGuildAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = EngineersGuildAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, 16)
        hsl.tileKey = tiles + 1 + tile
    end
    for xx = 0, EngineersGuild.static.WIDTH - 1 do
        for yy = 0, EngineersGuild.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                EngineersGuildAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end
    for xx = 0, 5 do
        for yy = 0, 10 do
            _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.scarceGrass)
        end
    end
    self:initRallySpots()
    self:applyBuildingHeightMap()
end

function EngineersGuild:anyFreeSpots()
    return self:hasFreeRallySpot()
end

function EngineersGuild:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("guilds")
    _G.selectedRecruitLocation = self
end

function EngineersGuild:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self:loadRallySpots(data.freeSpots)
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function EngineersGuild:serialize()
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

function EngineersGuild.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function EngineersGuild:destroy()
    Structure.destroy(self)
end

return EngineersGuild
