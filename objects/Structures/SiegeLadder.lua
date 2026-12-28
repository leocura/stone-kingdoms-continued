local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local TerrainGrounding = require("terrain.TerrainGrounding")
local Factions = require("objects.Enums.Factions")
local nodeFfi = require("libraries.jumper.core.node_ffi")

local bit = _G.bit or require("bit")

local CLIMBABLE_WALL_CLASSES = {
    StoneWall = 24,
    WalkableWoodenWall = 18,
}

local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

local ORIENTATION_OFFSETS = {
    east = { -26, -54 },
    west = { -38, -54 },
    south = { -32, -52 },
    north = { -32, -60 },
}

local LADDER_QUAD = tileQuads["anim_boiled_oil_ladder (1)"]
local PLACE_SFX = { "ladder_01", "ladder_02", "ladder_03" }
local BREAK_SFX = { "ladderbreak_01", "ladderbreak_02" }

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

local function resolveParent(obj)
    local target = obj and obj.parent or obj
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    return target
end

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function resolveOrientation(fromGX, fromGY, wallGX, wallGY)
    local dx = (wallGX or fromGX) - fromGX
    local dy = (wallGY or fromGY) - fromGY
    if math.abs(dx) >= math.abs(dy) then
        return dx >= 0 and "east" or "west"
    end
    return dy >= 0 and "south" or "north"
end

local function playRandomSfx(obj, keys)
    if not _G.playSfx or not _G.fx or not keys or #keys == 0 then
        return
    end
    local valid = {}
    for i = 1, #keys do
        local sfx = _G.fx[keys[i]]
        if sfx then
            valid[#valid + 1] = sfx
        end
    end
    if #valid > 0 then
        _G.playSfx(obj, valid[math.random(1, #valid)])
    end
end

local SiegeLadder = _G.class("SiegeLadder", Structure)
SiegeLadder.static.WIDTH = 1
SiegeLadder.static.LENGTH = 1
SiegeLadder.static.HEIGHT = 10
SiegeLadder.static.DESTRUCTIBLE = true
SiegeLadder.static.IS_WALL_ATTACHMENT = true
SiegeLadder.static.GROUND_MOUNTED = true
SiegeLadder.static.BRIDGE_HEIGHT_STONE = 24
SiegeLadder.static.BRIDGE_HEIGHT_WOOD = 18
SiegeLadder.static.DEFAULT_HEALTH = 80
SiegeLadder.static.PUSH_OFF_DURATION = 1.5
SiegeLadder.static.KNOCK_DOWN_DAMAGE = 20
SiegeLadder.static.PUSH_OFF_RADIUS = 1.5
SiegeLadder.static.CLIMBABLE_WALL_CLASSES = CLIMBABLE_WALL_CLASSES
SiegeLadder.static.LADDER_QUAD = LADDER_QUAD

---Returns the climbing step height for a living climbable wall, or nil if invalid.
---@param wall table|nil
---@return number|nil bridgeHeight
function SiegeLadder.static.getBridgeHeightForWall(wall)
    wall = resolveParent(wall)
    if not wall or wall.toBeDeleted or (wall.health or 0) <= 0 or not wall.class then
        return nil
    end
    return CLIMBABLE_WALL_CLASSES[wall.class.name]
end

---Returns true if the target is a living StoneWall or WalkableWoodenWall.
---@param wall table|nil
---@return boolean
function SiegeLadder.static.isClimbableWall(wall)
    return SiegeLadder.static.getBridgeHeightForWall(wall) ~= nil
end

---Finds a living climbable wall at global coordinates (gx, gy).
---@param gx number
---@param gy number
---@return table|nil wall
function SiegeLadder.static.findClimbableWallAt(gx, gy)
    if not _G.allObjectsFromSubclassAtGlobal then
        return nil
    end
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(gx, gy) then
        return nil
    end
    local structs = _G.allObjectsFromSubclassAtGlobal(math.floor(gx), math.floor(gy), Structure)
    for i = 1, #structs do
        local s = resolveParent(structs[i])
        if SiegeLadder.static.isClimbableWall(s) then
            return s
        end
    end
    return nil
end

---Validates whether a ladder or siege tower ramp may sit at ground tile (gx, gy) against wall.
---@param gx number
---@param gy number
---@param wall table|nil
---@return boolean ok, string|nil reason
function SiegeLadder.static.canPlaceAt(gx, gy, wall)
    wall = resolveParent(wall)
    local bridgeHeight = SiegeLadder.static.getBridgeHeightForWall(wall)
    if not bridgeHeight then
        return false, "invalid_wall"
    end
    if type(gx) ~= "number" or type(gy) ~= "number" then
        return false, "invalid_coords"
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return false, "out_of_bounds"
    end
    local dist = math.abs(tx - wall.gx) + math.abs(ty - wall.gy)
    if dist ~= 1 then
        return false, "not_adjacent"
    end
    local map = _G.state and _G.state.map
    if not map then
        return false, "no_map"
    end
    if map.isWaterAt and map:isWaterAt(tx, ty) then
        return false, "blocked_by_water"
    end
    local dc = getDefenseController()
    if dc and dc.getMoatAt and dc:getMoatAt(tx, ty) then
        return false, "blocked_by_moat"
    end
    if _G.objectFromClassAtGlobal then
        local moat = _G.objectFromClassAtGlobal(tx, ty, "Moat")
        if moat and not moat.toBeDeleted and not moat.filled then
            return false, "blocked_by_moat"
        end
    end
    if dc and dc.hasActiveBridgeAt and dc:hasActiveBridgeAt(tx, ty) then
        return false, "bridge_exists"
    end
    if _G.allObjectsFromSubclassAtGlobal then
        local structs = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
        for i = 1, #structs do
            local s = structs[i]
            if s and not s.toBeDeleted then
                local cname = s.class and s.class.name
                if cname ~= "Moat" or not s.filled then
                    return false, "blocked_by_structure"
                end
            end
        end
    end
    if map:getWalkable(tx, ty) ~= 0 then
        return false, "unwalkable"
    end
    if map.getWalkingHeight and (map:getWalkingHeight(tx, ty) or 0) > 0 then
        return false, "elevated_tile"
    end
    if map.getOverpassHeight and (map:getOverpassHeight(tx, ty) or 0) > 0 then
        return false, "overpass_tile"
    end
    return true, nil
end

---Finds the nearest valid cardinal ground tile adjacent to wall from (fromGX, fromGY).
---@param wall table|nil
---@param fromGX number|nil
---@param fromGY number|nil
---@return number|nil gx, number|nil gy
function SiegeLadder.static.findValidTileForWall(wall, fromGX, fromGY)
    wall = resolveParent(wall)
    if not SiegeLadder.static.isClimbableWall(wall) then
        return nil, nil
    end
    local refX = fromGX or wall.gx
    local refY = fromGY or wall.gy
    local bestX, bestY = nil, nil
    local bestDist = math.huge
    for i = 1, #CARDINAL_OFFSETS do
        local nx = wall.gx + CARDINAL_OFFSETS[i][1]
        local ny = wall.gy + CARDINAL_OFFSETS[i][2]
        if SiegeLadder.static.canPlaceAt(nx, ny, wall) then
            local d = distanceBetween(refX, refY, nx, ny)
            if d < bestDist then
                bestDist = d
                bestX, bestY = nx, ny
            end
        end
    end
    return bestX, bestY
end

---Validates and spawns a SiegeLadder at (gx, gy) leaning against wall.
---@param gx number
---@param gy number
---@param wall table
---@param faction number|nil
---@return table|nil ladder, string|nil err
function SiegeLadder.static.place(gx, gy, wall, faction)
    local ok, reason = SiegeLadder.static.canPlaceAt(gx, gy, wall)
    if not ok then
        return nil, reason
    end
    local ladder = SiegeLadder:new(gx, gy, wall, faction)
    if ladder.toBeDeleted then
        return nil, ladder.placementError or "placement_failed"
    end
    return ladder, nil
end

function SiegeLadder:initialize(gx, gy, wall, faction)
    local hasWall = wall ~= nil
    if hasWall then
        wall = resolveParent(wall)
        local ok, reason = SiegeLadder.static.canPlaceAt(gx, gy, wall)
        if not ok then
            self.placementError = reason
            self.isBridgeActive = false
            self.toBeDeleted = true
            return
        end
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    Structure.initialize(self, tx, ty, "SiegeLadder")
    self.faction = faction ~= nil and faction or Factions.ENEMY
    self.health = SiegeLadder.static.DEFAULT_HEALTH
    self.maxHealth = self.health
    self.pushOffProgress = 0
    self.pushOffDuration = SiegeLadder.static.PUSH_OFF_DURATION
    self.knockDownDamage = SiegeLadder.static.KNOCK_DOWN_DAMAGE
    self.pushingDefenderCount = 0
    if hasWall then
        self.wallGX = wall.gx
        self.wallGY = wall.gy
        self.wallClassName = wall.class and wall.class.name or "StoneWall"
        self.bridgeHeight = SiegeLadder.static.getBridgeHeightForWall(wall)
        self.orientation = resolveOrientation(tx, ty, wall.gx, wall.gy)
        self.isBridgeActive = true
        self:applyOrientation()
        self:applyBridgeTile()
        local dc = getDefenseController()
        if dc and dc.registerSiegeLadder then
            dc:registerSiegeLadder(self)
        end
        playRandomSfx(self, PLACE_SFX)
    else
        self.wallGX = nil
        self.wallGY = nil
        self.wallClassName = nil
        self.bridgeHeight = SiegeLadder.static.BRIDGE_HEIGHT_STONE
        self.orientation = "north"
        self.isBridgeActive = false
        self:applyOrientation()
    end
    self:render()
end

function SiegeLadder:applyOrientation()
    self.orientation = self.orientation or resolveOrientation(self.gx, self.gy, self.wallGX, self.wallGY)
    local off = ORIENTATION_OFFSETS[self.orientation] or ORIENTATION_OFFSETS.north
    self.tile = LADDER_QUAD
    self.offsetX = off[1]
    self.offsetY = off[2]
end

function SiegeLadder:applyBridgeTile()
    local map = _G.state and _G.state.map
    if not map then
        return
    end
    map:setWalkable(self.gx, self.gy, 0)
    map:setWalkingHeight(self.gx, self.gy, self.bridgeHeight or SiegeLadder.static.BRIDGE_HEIGHT_STONE)
    if map.setTileAccess then
        local cur = map.getTileAccess and (map:getTileAccess(self.gx, self.gy) or 0) or 0
        map:setTileAccess(self.gx, self.gy, bit.bor(cur, nodeFfi.ACCESS_CLIMB_BRIDGE))
    end
end

function SiegeLadder:render()
    if self.toBeDeleted then
        return
    end
    if self.vertId then
        return self:updateVertex()
    end
    if self.tile and _G.state then
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(self.tile) or "legacy"
        local targetMesh = _G.getChunkMesh and _G.getChunkMesh(self.cx, self.cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[self.cx] and _G.state.objectMesh[self.cx][self.cy])
        if not targetMesh then
            return
        end
        local offsetX, offsetY = 0, 0
        if _G.quadOffset and _G.quadOffset[self.tile] then
            offsetX, offsetY = _G.quadOffset[self.tile][1] or 0, _G.quadOffset[self.tile][2] or 0
        end
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        local x = self.x + (self.offsetX or 0) + offsetX
        local y = self.y + (self.offsetY or 0) + offsetY - elevationOffsetY
        local qx, qy, qw, qh = self.tile:getViewport()
        local newVert = _G.getFreeVertexFromTile(self.cx, self.cy, self, atlasTag)
        if newVert ~= false then
            self.vertId = newVert
            self.vertCx, self.vertCy = self.cx, self.cy
            self.vertAtlas = atlasTag
            self.lastI, self.lastO = self.i, self.o
            self.instancemesh = targetMesh
            self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, self.lScale or 1)
        end
    end
end

function SiegeLadder:updateVertex()
    if not _G.state or not self.tile or not self.vertId then
        return
    end
    local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(self.tile) or "legacy"
    local cx, cy = self.vertCx or self.cx, self.vertCy or self.cy
    local targetMesh = _G.getChunkMesh and _G.getChunkMesh(cx, cy, atlasTag)
        or (_G.state.objectMesh and _G.state.objectMesh[cx] and _G.state.objectMesh[cx][cy])
    if not targetMesh then
        return
    end
    local offsetX, offsetY = 0, 0
    if _G.quadOffset and _G.quadOffset[self.tile] then
        offsetX, offsetY = _G.quadOffset[self.tile][1] or 0, _G.quadOffset[self.tile][2] or 0
    end
    local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
    local x = self.x + (self.offsetX or 0) + offsetX
    local y = self.y + (self.offsetY or 0) + offsetY - elevationOffsetY
    local qx, qy, qw, qh = self.tile:getViewport()
    self.instancemesh = targetMesh
    self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, self.lScale or 1)
end

function SiegeLadder:countPushingDefenders()
    local combatants = _G.state and _G.state.combatants
    if not combatants or self.wallGX == nil or self.wallGY == nil then
        return 0
    end
    local count = 0
    local radius = SiegeLadder.static.PUSH_OFF_RADIUS
    for i = 1, #combatants do
        local u = combatants[i]
        if u and not u.toBeDeleted and not u.isDead and u.state ~= "Dying" and (u.health or 0) > 0
            and u.canClimb and u:canClimb() and Factions.isHostile(self, u) then
            local wh = u.getWalkingHeight and (u:getWalkingHeight() or 0) or 0
            if wh >= 36 then
                local ux, uy
                if u.getTileCoords then
                    ux, uy = u:getTileCoords()
                else
                    ux, uy = math.floor(u.gx or 0), math.floor(u.gy or 0)
                end
                if distanceBetween(ux, uy, self.wallGX, self.wallGY) <= radius then
                    count = count + 1
                end
            end
        end
    end
    return count
end

function SiegeLadder:pushOff()
    if self.toBeDeleted then
        return false
    end
    playRandomSfx(self, BREAK_SFX)

    local knockDmg = self.knockDownDamage or SiegeLadder.static.KNOCK_DOWN_DAMAGE
    local hitUnits = {}
    local function knockUnit(u)
        if not u or hitUnits[u] or u.toBeDeleted or u.isDead or u.state == "Dying" then
            return
        end
        if not u.takeDamage or not u.canClimb or not u:canClimb() or (u.maxHealth or 0) <= 0 then
            return
        end
        local ux, uy
        if u.getTileCoords then
            ux, uy = u:getTileCoords()
        else
            ux, uy = math.floor(u.gx or 0), math.floor(u.gy or 0)
        end
        if ux ~= self.gx or uy ~= self.gy then
            return
        end
        hitUnits[u] = true
        u.elevationLayer = 0
        if u.clearPath then
            u:clearPath()
        end
        u.pathState = "none"
        u:takeDamage(knockDmg + (u.armor or 0), nil)
    end

    if _G.allObjectsAtGlobal then
        local tileObjs = _G.allObjectsAtGlobal(self.gx, self.gy)
        for i = 1, #tileObjs do
            knockUnit(tileObjs[i])
        end
    end
    local combatants = _G.state and _G.state.combatants
    if combatants then
        local snapshot = {}
        for i = 1, #combatants do
            snapshot[i] = combatants[i]
        end
        for i = 1, #snapshot do
            knockUnit(snapshot[i])
        end
    end

    self.health = 0
    if _G.BuildingManager and _G.BuildingManager.remove then
        _G.BuildingManager:remove(self)
    end
    self:destroy()
    return true
end

function SiegeLadder:update(dt)
    local delta = dt or _G.dt or 0
    if delta <= 0 or self.toBeDeleted or (self.health or 0) <= 0 then
        return
    end
    local map = _G.state and _G.state.map
    if map and self.wallGX ~= nil and self.wallGY ~= nil
        and map.getWalkingHeight and (map:getWalkingHeight(self.wallGX, self.wallGY) or 0) < 36 then
        self.health = 0
        self:destroy()
        return
    end

    local defenders = self:countPushingDefenders()
    self.pushingDefenderCount = defenders
    if defenders > 0 then
        local rate = 1 + (defenders - 1) * 0.5
        local duration = self.pushOffDuration or SiegeLadder.static.PUSH_OFF_DURATION
        self.pushOffProgress = math.min(1.0, (self.pushOffProgress or 0) + (delta / duration) * rate)
        if self.pushOffProgress >= 1.0 then
            self:pushOff()
        end
    else
        self.pushOffProgress = math.max(0, (self.pushOffProgress or 0) - delta * 0.5)
    end
end

function SiegeLadder:destroy()
    if self._destroying then
        return
    end
    self._destroying = true
    self.isBridgeActive = false
    local gx, gy = self.gx, self.gy
    local dc = getDefenseController()
    if dc and dc.unregisterSiegeLadder then
        dc:unregisterSiegeLadder(self)
    end
    Structure.destroy(self)
    if dc and dc.restoreGroundBridgeTile and gx ~= nil and gy ~= nil then
        dc:restoreGroundBridgeTile(gx, gy)
    end
end

function SiegeLadder:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.faction = self.faction ~= nil and self.faction or Factions.ENEMY
    data.wallGX = self.wallGX
    data.wallGY = self.wallGY
    data.wallClassName = self.wallClassName
    data.bridgeHeight = self.bridgeHeight
    data.orientation = self.orientation
    data.pushOffProgress = self.pushOffProgress or 0
    data.pushOffDuration = self.pushOffDuration or SiegeLadder.static.PUSH_OFF_DURATION
    data.knockDownDamage = self.knockDownDamage or SiegeLadder.static.KNOCK_DOWN_DAMAGE
    data.isBridgeActive = self.isBridgeActive == true
    return data
end

function SiegeLadder:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    if _G.state and _G.state.object and _G.isObjectAt and _G.addObjectAt
        and not _G.isObjectAt(self.cx, self.cy, self.i, self.o, self) then
        _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    end
    self.faction = data.faction ~= nil and data.faction or Factions.ENEMY
    self.health = data.health ~= nil and data.health or SiegeLadder.static.DEFAULT_HEALTH
    self.maxHealth = data.maxHealth or SiegeLadder.static.DEFAULT_HEALTH
    self.wallGX = data.wallGX
    self.wallGY = data.wallGY
    self.wallClassName = data.wallClassName or (self.wallGX ~= nil and "StoneWall" or nil)
    self.bridgeHeight = data.bridgeHeight or SiegeLadder.static.BRIDGE_HEIGHT_STONE
    self.orientation = data.orientation or resolveOrientation(self.gx, self.gy, self.wallGX, self.wallGY)
    self.pushOffProgress = data.pushOffProgress or 0
    self.pushOffDuration = data.pushOffDuration or SiegeLadder.static.PUSH_OFF_DURATION
    self.knockDownDamage = data.knockDownDamage or SiegeLadder.static.KNOCK_DOWN_DAMAGE
    self.pushingDefenderCount = 0
    self.isBridgeActive = (data.isBridgeActive ~= false) and (self.wallGX ~= nil and self.wallGY ~= nil)
    self:applyOrientation()
    if self.isBridgeActive then
        self:applyBridgeTile()
    end
    if self.wallGX ~= nil and self.wallGY ~= nil then
        local dc = getDefenseController()
        if dc and dc.registerSiegeLadder then
            dc:registerSiegeLadder(self)
        end
    end
    self:render()
end

function SiegeLadder.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return SiegeLadder
