local Structure = require("objects.Structure")
local Object = require("objects.Object")
local tileQuads = require("objects.object_quads")
local RallySpotMixin = require("objects.Mixins.RallySpotMixin")
local SID = require("objects.Controllers.LanguageController").lines

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuad("tunnelers_guild") ~= nil
local tiles, quadArray
local structOffY = -59
if useQuaternius then
    tiles, quadArray = _G.indexBuildingQuads("tunnelers_guild", true, 2, envQuads.getRegistry())
    structOffY = envQuads.getStructureOffsetY("tunnelers_guild", 5)
else
    tiles, quadArray = _G.indexBuildingQuads("siege_building (2)", true)
end
local TunnelersGuildAlias = _G.class("TunnelersGuildAlias", Structure)
TunnelersGuildAlias.static.IS_ALIAS = true
function TunnelersGuildAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function TunnelersGuildAlias:serialize()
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

function TunnelersGuildAlias.static:deserialize(data)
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

local TunnelersGuild = _G.class("TunnelersGuild", Structure)
TunnelersGuild:include(RallySpotMixin)

TunnelersGuild.static.WIDTH = 5
TunnelersGuild.static.LENGTH = 5
TunnelersGuild.static.HEIGHT = 17
TunnelersGuild.static.DESTRUCTIBLE = true
TunnelersGuild.static.HOVERTEXT = SID.objects.hoverText.tunnelersGuild
TunnelersGuild.static.RALLY_SPOT_CONFIG = {
    field = "freeSpots",
    minX = 1,
    maxX = 9,
    minY = 5,
    maxY = 9
}

function TunnelersGuild:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "TunnelersGuild")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY
    for tile = 1, tiles do
        local hsl = TunnelersGuildAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = TunnelersGuildAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, 16)
        hsl.tileKey = tiles + 1 + tile
    end
    for xx = 0, TunnelersGuild.static.WIDTH - 1 do
        for yy = 0, TunnelersGuild.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                TunnelersGuildAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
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

function TunnelersGuild:anyFreeSpots()
    return self:hasFreeRallySpot()
end

function TunnelersGuild:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("guilds")
    _G.selectedRecruitLocation = self
end

function TunnelersGuild:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self:loadRallySpots(data.freeSpots)
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function TunnelersGuild:serialize()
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

function TunnelersGuild.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function TunnelersGuild:destroy()
    Structure.destroy(self)
end

return TunnelersGuild
