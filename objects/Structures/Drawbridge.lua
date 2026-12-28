local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local Factions = require("objects.Enums.Factions")
local nodeFfi = require("libraries.jumper.core.node_ffi")
local GatehouseBehavior = require("objects.Combat.GatehouseBehavior")

local function copyCoords(coords)
    local out = {}
    if type(coords) == "table" then
        for _, entry in ipairs(coords) do
            if type(entry) == "table" and entry[1] ~= nil and entry[2] ~= nil then
                out[#out + 1] = { math.floor(entry[1]), math.floor(entry[2]) }
            end
        end
    end
    return out
end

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

function Drawbridge:initialize(gx, gy, orientation, underlyingMoatCoords)
    Structure.initialize(self, gx, gy, "Drawbridge")
    self.orientation = (orientation == "south") and "south" or "east"
    self.health = 150
    self.maxHealth = 150
    self.isLowered = true
    self.bridgeMode = "auto"
    self.autoCloseTimer = 0
    self.underlyingMoatCoords = copyCoords(underlyingMoatCoords)
    self._moatsRestored = false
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

function Drawbridge:getPassageAccessFlags()
    local linked = self:getLinkedGatehouse()
    if linked and linked.capturedByFaction == Factions.ENEMY then
        return nodeFfi.ACCESS_ALL
    end
    if self.bridgeMode == "locked_open" or self.bridgeMode == "locked_closed" then
        return nodeFfi.ACCESS_ALL
    end
    return nodeFfi.ACCESS_AUTO_GATE_PLAYER
end

function Drawbridge:getLinkedGatehouse()
    return GatehouseBehavior.findLinkedGatehouse(self)
end

function Drawbridge:getBridgeMode()
    return self.bridgeMode or "auto"
end

function Drawbridge:getStatusBadge()
    return GatehouseBehavior.getStatusBadge(self)
end

function Drawbridge:applyBridgeState()
    if not (_G.state and _G.state.map) then
        return
    end
    local walkableFlag = self.isLowered and 0 or 1
    local accessFlags = self:getPassageAccessFlags()
    for _, tile in ipairs(self:getPassageTiles()) do
        _G.state.map:setWalkable(tile[1], tile[2], walkableFlag)
        _G.state.map:setWalkingHeight(tile[1], tile[2], 0)
        if _G.state.map.setTileAccess then
            _G.state.map:setTileAccess(tile[1], tile[2], accessFlags)
        end
    end
    self._appliedLoweredState = self.isLowered == true
    self._appliedAccessFlags = accessFlags
    self:updateTileVisual()
end

function Drawbridge:setLoweredInternal(lowered, accessFlags, playSound)
    local wasLowered = self.isLowered == true
    local targetLowered = lowered == true
    if wasLowered and not targetLowered then
        GatehouseBehavior.nudgeUnitsFromPassage(self)
    end
    self.isLowered = targetLowered
    local desiredAccess = accessFlags
    if desiredAccess == nil then
        desiredAccess = self:getPassageAccessFlags()
    end
    local needsMapSync = (wasLowered ~= targetLowered)
        or self._appliedLoweredState ~= targetLowered
        or self._appliedAccessFlags ~= desiredAccess
    if _G.state and _G.state.map and needsMapSync then
        local walkableFlag = targetLowered and 0 or 1
        for _, tile in ipairs(self:getPassageTiles()) do
            _G.state.map:setWalkable(tile[1], tile[2], walkableFlag)
            _G.state.map:setWalkingHeight(tile[1], tile[2], 0)
            if _G.state.map.setTileAccess then
                _G.state.map:setTileAccess(tile[1], tile[2], desiredAccess)
            end
        end
        self._appliedLoweredState = targetLowered
        self._appliedAccessFlags = desiredAccess
    end
    if wasLowered ~= targetLowered then
        self:updateTileVisual()
        if playSound and _G.playSfx and _G.fx then
            local sfx = self.isLowered and _G.fx["drawbridge_lowered"] or _G.fx["drawbridge_raised"]
            if sfx then
                _G.playSfx(self, sfx)
            end
        end
    end
    return self.isLowered
end

function Drawbridge:setLowered(lowered)
    return self:setLoweredInternal(lowered, nil, true)
end

function Drawbridge:syncWithGatehouse(gate)
    if self.toBeDeleted or (self.health or 0) <= 0 then
        return
    end
    local linked = gate or self:getLinkedGatehouse()
    if linked and self:getLinkedGatehouse() ~= linked then
        return
    end
    if linked and linked.capturedByFaction == Factions.ENEMY then
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, true)
        return
    end
    if self.bridgeMode == "locked_open" then
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, false)
    elseif self.bridgeMode == "locked_closed" then
        self:setLoweredInternal(false, nodeFfi.ACCESS_ALL, false)
    elseif linked and linked.gateMode == "auto" and not linked.isOpen then
        self.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
        self:setLoweredInternal(false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
    end
end

function Drawbridge:setBridgeMode(mode)
    if not GatehouseBehavior.VALID_MODES[mode] then
        return false, "invalid_mode"
    end
    self.bridgeMode = mode
    if mode ~= "auto" then
        self.autoCloseTimer = 0
    end
    local linked = self:getLinkedGatehouse()
    if linked and linked.capturedByFaction == Factions.ENEMY then
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, false)
    elseif mode == "locked_open" then
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, true)
    elseif mode == "locked_closed" then
        self:setLoweredInternal(false, nodeFfi.ACCESS_ALL, true)
    else
        local minDist = GatehouseBehavior.minHostileDistanceToTiles(
            self, self:getPassageTiles(), GatehouseBehavior.AUTO_CLEAR_RADIUS + 1
        )
        local gateSlammed = linked and linked.gateMode == "auto" and not linked.isOpen
        if minDist <= GatehouseBehavior.AUTO_SLAM_RADIUS or gateSlammed then
            self.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            self:setLoweredInternal(false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        else
            self.autoCloseTimer = 0
            self:setLoweredInternal(true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        end
    end
    return true, self.bridgeMode
end

function Drawbridge:update(dt)
    if self.toBeDeleted or (self.health or 0) <= 0 then
        return
    end
    local delta = dt or 0
    local linked = self:getLinkedGatehouse()
    if linked and linked.capturedByFaction == Factions.ENEMY then
        self.autoCloseTimer = 0
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, true)
        return
    end
    if self.bridgeMode == "locked_open" then
        self.autoCloseTimer = 0
        self:setLoweredInternal(true, nodeFfi.ACCESS_ALL, false)
    elseif self.bridgeMode == "locked_closed" then
        self.autoCloseTimer = 0
        self:setLoweredInternal(false, nodeFfi.ACCESS_ALL, false)
    else
        local minDist = GatehouseBehavior.minHostileDistanceToTiles(
            self, self:getPassageTiles(), GatehouseBehavior.AUTO_CLEAR_RADIUS + 1
        )
        local gateSlammed = linked and linked.gateMode == "auto" and not linked.isOpen
        if minDist <= GatehouseBehavior.AUTO_SLAM_RADIUS or gateSlammed then
            self.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            self:setLoweredInternal(false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
        elseif not self.isLowered then
            if minDist <= GatehouseBehavior.AUTO_CLEAR_RADIUS then
                self.autoCloseTimer = GatehouseBehavior.AUTO_OPEN_DELAY
            else
                self.autoCloseTimer = math.max(0, (self.autoCloseTimer or 0) - delta)
                if self.autoCloseTimer <= 0 then
                    self:setLoweredInternal(true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
                else
                    self:setLoweredInternal(false, nodeFfi.ACCESS_AUTO_GATE_PLAYER, false)
                end
            end
        else
            self.autoCloseTimer = 0
            self:setLoweredInternal(true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, false)
        end
    end
end

function Drawbridge:toggle()
    if self.isLowered then
        self.bridgeMode = "locked_closed"
        self.autoCloseTimer = 0
        return self:setLoweredInternal(false, nodeFfi.ACCESS_ALL, true)
    end
    self.bridgeMode = "auto"
    self.autoCloseTimer = 0
    return self:setLoweredInternal(true, nodeFfi.ACCESS_AUTO_GATE_PLAYER, true)
end

function Drawbridge:onClick()
    return GatehouseBehavior.openUI(self)
end

function Drawbridge:onDestroyedInWorld()
    if self._moatsRestored then
        return 0
    end
    self._moatsRestored = true
    local coords = self.underlyingMoatCoords
    if not coords or #coords == 0 or not _G.state or not _G.state.map then
        return 0
    end
    local Moat = require("objects.Structures.Moat")
    local dc = getDefenseController()
    local restored = 0
    for _, coord in ipairs(coords) do
        local tx, ty = coord[1], coord[2]
        if tx and ty and (not _G.isGlobalCoordInsideMap or _G.isGlobalCoordInsideMap(tx, ty)) then
            local alreadyMoat = (dc and dc.getMoatAt and dc:getMoatAt(tx, ty))
                or (_G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(tx, ty, "Moat"))
            if not alreadyMoat then
                Moat:new(tx, ty)
                restored = restored + 1
            end
        end
    end
    return restored
end

function Drawbridge:destroy()
    local dc = getDefenseController()
    if dc and dc.unregisterDrawbridge then
        dc:unregisterDrawbridge(self)
    end
    if _G.state and _G.state.map then
        for _, tile in ipairs(self:getPassageTiles()) do
            _G.state.map:setWalkable(tile[1], tile[2], 0)
            if _G.state.map.setTileAccess then
                _G.state.map:setTileAccess(tile[1], tile[2], 0)
            end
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
    data.bridgeMode = self.bridgeMode or "auto"
    data.autoCloseTimer = self.autoCloseTimer or 0
    data.underlyingMoatCoords = copyCoords(self.underlyingMoatCoords)
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function Drawbridge:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.orientation = (data.orientation == "south") and "south" or "east"
    if data.bridgeMode and GatehouseBehavior.VALID_MODES[data.bridgeMode] then
        self.bridgeMode = data.bridgeMode
    elseif data.isLowered == false then
        self.bridgeMode = "locked_closed"
    else
        self.bridgeMode = "auto"
    end
    self.autoCloseTimer = tonumber(data.autoCloseTimer) or 0
    self.underlyingMoatCoords = copyCoords(data.underlyingMoatCoords)
    self._moatsRestored = false
    if self.bridgeMode == "locked_open" then
        self.isLowered = true
    elseif self.bridgeMode == "locked_closed" then
        self.isLowered = false
    elseif data.isLowered == nil then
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
