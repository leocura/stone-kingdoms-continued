local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local DRAWBRIDGE_QUADS = {
    base = _G.indexQuads("drawbridge", 4),
    east = _G.indexQuads("drawbridge_east", 8),
    south = _G.indexQuads("drawbridge_south", 8),
    north = _G.indexQuads("drawbridge_north", 6),
    west = _G.indexQuads("drawbridge_west", 6),
    chain = _G.indexQuads("drawbridge_chain", 4),
    moats = _G.indexQuads("drawbridge_moats", 4),
}

local function getDefenseController()
    if _G.DefenseController then
        return _G.DefenseController
    end
    local ok, dc = pcall(require, "objects.Controllers.DefenseController")
    if ok then
        _G.DefenseController = dc
        return dc
    end
    return nil
end

local DrawbridgeAlias = _G.class("DrawbridgeAlias", Structure)
DrawbridgeAlias.static.IS_ALIAS = true
function DrawbridgeAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    self.parent = parent
    Structure.initialize(self, gx, gy, "DrawbridgeAlias")
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY or 0
    self:render()
end

function DrawbridgeAlias:serialize()
    return {}
end

local Drawbridge = _G.class("Drawbridge", Structure)
Drawbridge.static.WIDTH = 3
Drawbridge.static.LENGTH = 3
Drawbridge.static.HEIGHT = 2
Drawbridge.static.ALIAS_NAME = "DrawbridgeAlias"
Drawbridge.static.DESTRUCTIBLE = true
Drawbridge.static.QUADS = DRAWBRIDGE_QUADS

function Drawbridge:initialize(gx, gy, orientation)
    Structure.initialize(self, gx, gy, "Drawbridge")
    self.orientation = (orientation == "south") and "south" or "east"
    self.health = 150
    self.maxHealth = 150
    self.isLowered = true
    self.offsetX = 16
    self.offsetY = -48
    self:updateTileVisual()
    self:applyBridgeState()

    for xx = 0, Drawbridge.static.WIDTH - 1 do
        for yy = 0, Drawbridge.static.LENGTH - 1 do
            if not (xx == 0 and yy == 0) then
                if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                    DrawbridgeAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
                end
            end
        end
    end

    local dc = getDefenseController()
    if dc and dc.registerDrawbridge then
        dc:registerDrawbridge(self)
    end
    self:render()
end

function Drawbridge:getPassageTiles()
    local tilesList = {}
    for x = 0, Drawbridge.static.WIDTH - 1 do
        for y = 0, Drawbridge.static.LENGTH - 1 do
            tilesList[#tilesList + 1] = { self.gx + x, self.gy + y }
        end
    end
    return tilesList
end

function Drawbridge:updateTileVisual()
    local dirQuads = DRAWBRIDGE_QUADS[self.orientation] or DRAWBRIDGE_QUADS.east
    if self.isLowered then
        self.tile = dirQuads[1] or DRAWBRIDGE_QUADS.base[1]
    else
        self.tile = dirQuads[#dirQuads] or DRAWBRIDGE_QUADS.base[2]
    end
    if self.orientation == "south" then
        self.chainQuad = DRAWBRIDGE_QUADS.chain[2]
        self.moatQuad = DRAWBRIDGE_QUADS.moats[2]
    else
        self.chainQuad = DRAWBRIDGE_QUADS.chain[1]
        self.moatQuad = DRAWBRIDGE_QUADS.moats[1]
    end
    local hasMesh = (self.vertId and self.instancemesh) or (not self.vertId and _G.state and _G.state.objectMesh)
    if self.tile and hasMesh then
        self:render()
    end
end

function Drawbridge:applyBridgeState()
    if not (_G.state and _G.state.map) then
        return
    end
    local walkableFlag = self.isLowered and 0 or 1
    for _, tile in ipairs(self:getPassageTiles()) do
        _G.state.map:setWalkable(tile[1], tile[2], walkableFlag)
        _G.state.map:setWalkingHeight(tile[1], tile[2], 0)
    end
    self:updateTileVisual()
end

function Drawbridge:setLowered(lowered)
    self.isLowered = lowered == true
    self:applyBridgeState()
    if _G.playSfx and _G.fx then
        local sfx = self.isLowered and _G.fx["drawbridge_lowered"] or _G.fx["drawbridge_raised"]
        if sfx then
            _G.playSfx(self, sfx)
        end
    end
    return self.isLowered
end

function Drawbridge:toggle()
    return self:setLowered(not self.isLowered)
end

function Drawbridge:onClick()
    return self:toggle()
end

function Drawbridge:destroy()
    local dc = getDefenseController()
    if dc and dc.unregisterDrawbridge then
        dc:unregisterDrawbridge(self)
    end
    if _G.state and _G.state.map then
        for _, tile in ipairs(self:getPassageTiles()) do
            _G.state.map:setWalkable(tile[1], tile[2], 0)
        end
    end
    Structure.destroy(self)
end

function Drawbridge:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.orientation = self.orientation
    data.isLowered = self.isLowered
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function Drawbridge:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.orientation = (data.orientation == "south") and "south" or "east"
    if data.isLowered == nil then
        self.isLowered = true
    else
        self.isLowered = data.isLowered == true
    end
    self.offsetX = data.offsetX or 16
    self.offsetY = data.offsetY or -48
    self:applyBridgeState()
    local dc = getDefenseController()
    if dc and dc.registerDrawbridge then
        dc:registerDrawbridge(self)
    end
    self:render()
end

function Drawbridge.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return Drawbridge
