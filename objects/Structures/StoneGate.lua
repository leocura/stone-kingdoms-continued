local StructureStats = require("objects.Combat.StructureStats")
local _, _, _, _ = ...
local tileQuads = require("objects.object_quads")
local tilesEast, quadArrayEast = _G.indexBuildingQuads("small_stone_gate (1)")
local tilesSouth, quadArraySouth = _G.indexBuildingQuads("small_stone_gate (2)")
local portcullisEast = _G.indexQuads("body_gate_west", 6)
local portcullisSouth = _G.indexQuads("body_gate_north", 6)

local Structure = require("objects.Structure")
local Object = require("objects.Object")

local StoneGateAlias = _G.class("StoneGateAlias", Structure)
StoneGateAlias.static.IS_ALIAS = true
function StoneGateAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    self.parent = parent
    Structure.initialize(self, gx, gy)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY
    self:render()
end

function StoneGateAlias:serialize()
    if self.isDoorOverlay then
        return {}
    end
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function StoneGateAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    local arr
    if obj.parent.orientation == "east" then
        arr = quadArrayEast
    else
        arr = quadArraySouth
    end
    if data.tileKey then
        obj.tile = arr[data.tileKey]
        obj.tileKey = data.tileKey
        obj:render()
    end
    return obj
end

local StoneGate = _G.class("StoneGate", Structure)
StoneGate.static.WIDTH = 5
StoneGate.static.LENGTH = 5
StoneGate.static.HEIGHT = 17
StoneGate.static.DESTRUCTIBLE = true
StoneGate.static.WALKABLE_HEIGHT = 48
StoneGate.static.ENTRY_HEIGHT = 24
function StoneGate:initialize(gx, gy, orientation)
    Structure.initialize(self, gx, gy)
    self.health = StructureStats.getHealth("StoneGate", 100)
    self.maxHealth = self.health
    self.isOpen = true
    local arr, tiles
    if orientation == "east" then
        arr, tiles = quadArrayEast, tilesEast
    else
        arr, tiles = quadArraySouth, tilesSouth
    end
    self.orientation = orientation
    self.tile = arr[tiles + 1]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -sh + 80

    self:applyGateState()

    for tile = 1, tiles do
        local wg = StoneGateAlias:new(arr[tile], self.gx, self.gy + (tiles - tile + 1), self,
            self.offsetY - 8 * (tiles - tile + 1))
        wg.tileKey = tile
    end

    for tile = 1, tiles do
        local wg = StoneGateAlias:new(arr[tiles + 1 + tile], self.gx + tile, self.gy, self,
            self.offsetY - 8 * tile, 16)
        wg.tileKey = tiles + 1 + tile
    end

    local wg = StoneGateAlias:new(arr[tiles + 1], self.gx + 2, self.gy + 2, self,
        self.offsetY - 32)
    wg.tileKey = tiles + 1

    for xx = 0, StoneGate.static.WIDTH - 1 do
        for yy = 0, StoneGate.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                StoneGateAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self:applyBuildingHeightMap(nil, true)
    self:applyVisualState()
end

function StoneGate:getPassageTiles()
    local tilesList = {}
    for x = 0, StoneGate.static.WIDTH - 1 do
        for y = 0, StoneGate.static.LENGTH - 1 do
            if (self.orientation == "east" and y == 2) or (self.orientation ~= "east" and x == 2) then
                tilesList[#tilesList + 1] = { self.gx + x, self.gy + y }
            end
        end
    end
    return tilesList
end

function StoneGate:getClosedOverlayQuad()
    if self.orientation == "east" then
        return portcullisEast[6]
    end
    return portcullisSouth[6]
end

function StoneGate:applyVisualState()
    self.shadowValue = 1.0
    self.overlayVisible = not self.isOpen
    local overlayQuad = self.isOpen and tileQuads["empty"] or self:getClosedOverlayQuad()
    local overlayOffsetY = -71
    if not self.doorOverlay or self.doorOverlay.toBeDeleted then
        self.doorOverlay = StoneGateAlias:new(overlayQuad, self.gx + 2, self.gy + 2, self, overlayOffsetY, 0)
        self.doorOverlay.isDoorOverlay = true
    else
        self.doorOverlay.tile = overlayQuad
        self.doorOverlay.offsetY = overlayOffsetY
        self.doorOverlay.shadowValue = 1.0
        local ov = self.doorOverlay
        if ov.tile and ((ov.vertId and ov.instancemesh) or (not ov.vertId and _G.state.objectMesh)) then
            ov:render()
        end
    end
    if self.tile and ((self.vertId and self.instancemesh) or (not self.vertId and _G.state.objectMesh)) then
        self:render()
    end
end

function StoneGate:destroy()
    if self.doorOverlay and not self.doorOverlay.toBeDeleted then
        self.doorOverlay:destroy()
        self.doorOverlay = nil
    end
    Structure.destroy(self)
end

function StoneGate:applyGateState()
    local passageWalkable = self.isOpen and 0 or 1
    for x = 0, StoneGate.static.WIDTH - 1 do
        for y = 0, StoneGate.static.LENGTH - 1 do
            local tx, ty = self.gx + x, self.gy + y
            if self.orientation == "east" then
                if y == 2 then
                    _G.state.map:setWalkable(tx, ty, passageWalkable)
                    _G.state.map:setWalkingHeight(tx, ty, 0)
                elseif x == 0 and (y == 1 or y == 3) then
                    _G.state.map:setWalkable(tx, ty, 0)
                    _G.state.map:setWalkingHeight(tx, ty, StoneGate.static.ENTRY_HEIGHT)
                else
                    _G.state.map:setWalkable(tx, ty, 0)
                    _G.state.map:setWalkingHeight(tx, ty, StoneGate.static.WALKABLE_HEIGHT)
                end
            else
                if x == 2 then
                    _G.state.map:setWalkable(tx, ty, passageWalkable)
                    _G.state.map:setWalkingHeight(tx, ty, 0)
                elseif y == 0 and (x == 1 or x == 3) then
                    _G.state.map:setWalkable(tx, ty, 0)
                    _G.state.map:setWalkingHeight(tx, ty, StoneGate.static.ENTRY_HEIGHT)
                else
                    _G.state.map:setWalkable(tx, ty, 0)
                    _G.state.map:setWalkingHeight(tx, ty, StoneGate.static.WALKABLE_HEIGHT)
                end
            end
        end
    end
    self:applyVisualState()
end

function StoneGate:toggleGate()
    self.isOpen = not self.isOpen
    local passageWalkable = self.isOpen and 0 or 1
    for _, tile in ipairs(self:getPassageTiles()) do
        _G.state.map:setWalkable(tile[1], tile[2], passageWalkable)
    end
    self:applyVisualState()
    if _G.playSfx and _G.fx then
        local sfx = self.isOpen and _G.fx["portlift1"] or _G.fx["portdrop1"]
        if sfx then
            _G.playSfx(self, sfx)
        end
    end
    return self.isOpen
end

function StoneGate:onClick()
    self:toggleGate()
end

function StoneGate:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.isOpen = data.isOpen
    if self.isOpen == nil then
        self.isOpen = true
    end
    local arr, tiles
    if self.orientation == "east" then
        arr, tiles = quadArrayEast, tilesEast
    else
        arr, tiles = quadArraySouth, tilesSouth
    end
    self.tile = arr[tiles + 1]
    self:applyGateState()
    self:render()
end

function StoneGate:serialize()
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
    data.orientation = self.orientation
    data.isOpen = self.isOpen
    return data
end

function StoneGate.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return StoneGate
