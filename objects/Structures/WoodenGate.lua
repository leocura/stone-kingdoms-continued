local StructureStats = require("objects.Combat.StructureStats")
local _, _, _, _ = ...
local tileQuads = require("objects.object_quads")
local tilesEast, quadArrayEast = _G.indexBuildingQuads("wooden_gate (1)")
local tilesSouth, quadArraySouth = _G.indexBuildingQuads("wooden_gate (2)")

local Structure = require("objects.Structure")
local Object = require("objects.Object")
local GatehouseBehavior = require("objects.Combat.GatehouseBehavior")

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

local WoodenGateAlias = _G.class("WoodenGateAlias", Structure)
WoodenGateAlias.static.IS_ALIAS = true
function WoodenGateAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    self.parent = parent
    Structure.initialize(self, gx, gy)
    self.tile = tile
    self.offsetX = offsetX or 0
    self.offsetY = offsetY
    self:render()
end

function WoodenGateAlias:serialize()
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

function WoodenGateAlias.static:deserialize(data)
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

local function resolveGateInnerSide(gx, gy, width, length, orientation, options)
    if options and (options.innerSide == "min" or options.innerSide == "max") then
        return options.innerSide
    end
    local state = _G.state
    local keepX = state and state.keepX or 0
    local keepY = state and state.keepY or 0
    if keepX == 0 and keepY == 0 then
        return "min"
    end
    if orientation == "east" then
        return math.abs(keepX - gx) <= math.abs(keepX - (gx + width - 1)) and "min" or "max"
    end
    return math.abs(keepY - gy) <= math.abs(keepY - (gy + length - 1)) and "min" or "max"
end

local WoodenGate = _G.class("WoodenGate", Structure)
WoodenGate.static.WIDTH = 3
WoodenGate.static.LENGTH = 3
WoodenGate.static.HEIGHT = 17
WoodenGate.static.DESTRUCTIBLE = true
WoodenGate.static.WALKABLE_HEIGHT = 36
WoodenGate.static.ENTRY_HEIGHT = 18
function WoodenGate:initialize(gx, gy, orientation, options)
    Structure.initialize(self, gx, gy)
    self.health = StructureStats.getHealth("WoodenGate", 100)
    self.maxHealth = self.health
    self.isOpen = true
    GatehouseBehavior.initFields(self, options)
    local arr, tiles
    if orientation == "east" then
        arr, tiles = quadArrayEast, tilesEast
    else
        arr, tiles = quadArraySouth, tilesSouth
    end
    self.orientation = orientation
    self.innerSide = resolveGateInnerSide(
        self.gx, self.gy, WoodenGate.static.WIDTH, WoodenGate.static.LENGTH, orientation, options
    )
    self.tile = arr[tiles + 1]
    self.offsetX = 0
    local _, _, _, sh = self.tile:getViewport()
    self.offsetY = -sh + 32 + 16

    self:applyGateState()

    for tile = 1, tiles do
        local wg = WoodenGateAlias:new(arr[tile], self.gx, self.gy + (tiles - tile + 1), self,
            self.offsetY - 0 - 8 * (tiles - tile + 1))
        wg.tileKey = tile
    end

    for tile = 1, tiles do
        local wg = WoodenGateAlias:new(arr[tiles + 1 + tile], self.gx + tile, self.gy, self,
            self.offsetY - 0 - 8 * tile, 16)
        wg.tileKey = tiles + 1 + tile
    end



    for tile = 1, tiles do
        if not _G.objectFromClassAtGlobal(self.gx + tile - 1, self.gy + 2, WoodenGateAlias) then
            local wg = WoodenGateAlias:new(arr[tile], self.gx + tile - 1, self.gy + 2, self,
                self.offsetY - 8 - 8 * tile)
            wg.tileKey = tile
        end
    end

    for tile = 1, tiles do
        if not _G.objectFromClassAtGlobal(self.gx + 2, self.gy - tile + 2, WoodenGateAlias) then
            local wg = WoodenGateAlias:new(arr[tiles + 1 + tile], self.gx + 2, self.gy - tile + 2, self,
                self.offsetY - 8 - 8 * (tiles - tile + 1), 16)
            wg.tileKey = tiles + 1 + tile
        end
    end
    local wg = WoodenGateAlias:new(arr[tiles + 1], self.gx + 2, self.gy + 2, self,
        self.offsetY - 32)
    wg.tileKey = tiles + 1

    self:applyBuildingHeightMap(nil, true)
    self:applyVisualState()
    local dc = getDefenseController()
    if dc and dc.registerGatehouse then
        dc:registerGatehouse(self)
    end
end

function WoodenGate:getPassageTiles()
    local tilesList = {}
    for x = 0, WoodenGate.static.WIDTH - 1 do
        for y = 0, WoodenGate.static.LENGTH - 1 do
            if (self.orientation == "east" and y == 1) or (self.orientation ~= "east" and x == 1) then
                tilesList[#tilesList + 1] = { self.gx + x, self.gy + y }
            end
        end
    end
    return tilesList
end

function WoodenGate:getArchOverpassTiles()
    local tilesList = {}
    if self.orientation == "east" then
        for x = 1, WoodenGate.static.WIDTH - 2 do
            tilesList[#tilesList + 1] = { self.gx + x, self.gy + 1 }
        end
    else
        for y = 1, WoodenGate.static.LENGTH - 2 do
            tilesList[#tilesList + 1] = { self.gx + 1, self.gy + y }
        end
    end
    return tilesList
end

function WoodenGate:getClosedOverlayQuad()
    if self.orientation == "east" then
        return tileQuads["wood_door_east"], -61
    end
    return tileQuads["wood_door_south"], -59
end

function WoodenGate:applyVisualState()
    self.shadowValue = 1.0
    self.overlayVisible = not self.isOpen
    local closedQuad, closedOffsetY = self:getClosedOverlayQuad()
    local overlayQuad = self.isOpen and tileQuads["empty"] or closedQuad
    if not self.doorOverlay or self.doorOverlay.toBeDeleted then
        self.doorOverlay = WoodenGateAlias:new(overlayQuad, self.gx + 1, self.gy + 1, self, closedOffsetY, 0)
        self.doorOverlay.isDoorOverlay = true
    else
        self.doorOverlay.tile = overlayQuad
        self.doorOverlay.offsetY = closedOffsetY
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

function WoodenGate:destroy()
    local dc = getDefenseController()
    if dc and dc.unregisterGatehouse then
        dc:unregisterGatehouse(self)
    end
    if _G.state and _G.state.map and _G.state.map.setTileAccess then
        for _, tile in ipairs(self:getPassageTiles()) do
            _G.state.map:setTileAccess(tile[1], tile[2], 0)
        end
    end
    if self.doorOverlay and not self.doorOverlay.toBeDeleted then
        self.doorOverlay:destroy()
        self.doorOverlay = nil
    end
    Structure.destroy(self)
end

function WoodenGate:applyGateState()
    local passageWalkable = self.isOpen and 0 or 1
    local passageAccess = GatehouseBehavior.getPassageAccessFlags(self)
    local innerSide = self.innerSide == "max" and "max" or "min"
    local stairX = innerSide == "max" and (WoodenGate.static.WIDTH - 1) or 0
    local stairY = innerSide == "max" and (WoodenGate.static.LENGTH - 1) or 0
    local map = _G.state.map
    for x = 0, WoodenGate.static.WIDTH - 1 do
        for y = 0, WoodenGate.static.LENGTH - 1 do
            local tx, ty = self.gx + x, self.gy + y
            if self.orientation == "east" then
                if y == 1 then
                    map:setWalkable(tx, ty, passageWalkable)
                    map:setWalkingHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, passageAccess)
                    end
                    local isArch = x >= 1 and x <= WoodenGate.static.WIDTH - 2
                    map:setOverpassHeight(tx, ty, isArch and WoodenGate.static.WALKABLE_HEIGHT or 0)
                elseif x == stairX and (y == 0 or y == 2) then
                    map:setWalkable(tx, ty, 0)
                    map:setWalkingHeight(tx, ty, WoodenGate.static.ENTRY_HEIGHT)
                    map:setOverpassHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, 0)
                    end
                else
                    map:setWalkable(tx, ty, 0)
                    map:setWalkingHeight(tx, ty, WoodenGate.static.WALKABLE_HEIGHT)
                    map:setOverpassHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, 0)
                    end
                end
            else
                if x == 1 then
                    map:setWalkable(tx, ty, passageWalkable)
                    map:setWalkingHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, passageAccess)
                    end
                    local isArch = y >= 1 and y <= WoodenGate.static.LENGTH - 2
                    map:setOverpassHeight(tx, ty, isArch and WoodenGate.static.WALKABLE_HEIGHT or 0)
                elseif y == stairY and (x == 0 or x == 2) then
                    map:setWalkable(tx, ty, 0)
                    map:setWalkingHeight(tx, ty, WoodenGate.static.ENTRY_HEIGHT)
                    map:setOverpassHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, 0)
                    end
                else
                    map:setWalkable(tx, ty, 0)
                    map:setWalkingHeight(tx, ty, WoodenGate.static.WALKABLE_HEIGHT)
                    map:setOverpassHeight(tx, ty, 0)
                    if map.setTileAccess then
                        map:setTileAccess(tx, ty, 0)
                    end
                end
            end
        end
    end
    self:applyVisualState()
end

function WoodenGate:toggleGate()
    return GatehouseBehavior.toggleGate(self)
end

function WoodenGate:setGateMode(mode)
    return GatehouseBehavior.setGateMode(self, mode)
end

function WoodenGate:getGateMode()
    return self.gateMode or "auto"
end

function WoodenGate:blocksEnemyGroundTraffic()
    return GatehouseBehavior.blocksEnemyGroundTraffic(self)
end

function WoodenGate:getLinkedDrawbridge()
    return GatehouseBehavior.findLinkedDrawbridge(self)
end

function WoodenGate:getStatusBadge()
    return GatehouseBehavior.getStatusBadge(self)
end

function WoodenGate:update(dt)
    GatehouseBehavior.updateGate(self, dt)
end

function WoodenGate:onClick()
    return GatehouseBehavior.openUI(self)
end

function WoodenGate:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    GatehouseBehavior.loadFields(self, data)
    self.innerSide = (data.innerSide == "max") and "max" or "min"
    local arr, tiles
    if self.orientation == "east" then
        arr, tiles = quadArrayEast, tilesEast
    else
        arr, tiles = quadArraySouth, tilesSouth
    end
    self.tile = arr[tiles + 1]
    self:applyGateState()
    local dc = getDefenseController()
    if dc and dc.registerGatehouse then
        dc:registerGatehouse(self)
    end
    self:render()
end

function WoodenGate:serialize()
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
    data.innerSide = self.innerSide or "min"
    GatehouseBehavior.serializeFields(self, data)
    return data
end

function WoodenGate.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return WoodenGate
