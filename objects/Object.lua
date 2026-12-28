---@class Object
---@field parent Object|nil
---@field class {name: string, WIDTH: integer, HEIGHT: integer, LENGTH: integer, DESTRUCTIBLE: boolean, HOVERTEXT: string, unserializable: boolean}
---@field cx integer chunk x position
---@field cy integer chunk y position
---@field i integer local to chunk x position
---@field o integer local to chunk y position
---@field id integer unique identifier of the instance
---@field static table static class table
---@field tile userdata the tile quad if the object is a static building
---@field offsetY number Y offset of the sprite
---@field offsetX number X offset of the sprite
---@field deserialize fun(object:table, data:table)
local Object = _G.class("Object")
local TerrainGrounding = require("terrain.TerrainGrounding")

local function getMountElevationOffset(self)
    if self.class and self.class.IS_WALL_ATTACHMENT and _G.state and _G.state.map then
        local map = _G.state.map
        local wh = map.getWalkingHeight and (map:getWalkingHeight(self.gx, self.gy) or 0) or 0
        local oh = map.getOverpassHeight and (map:getOverpassHeight(self.gx, self.gy) or 0) or 0
        return math.max(wh, oh)
    end
    return 0
end

function Object:initialize(gx, gy, type)
    local cw = _G.chunkWidth
    local ch = _G.chunkHeight or cw
    self.i = gx % cw
    self.o = gy % ch
    self.cx = math.floor(gx / cw)
    self.cy = math.floor(gy / ch)
    self.x = _G.IsoX + (self.i - self.o) * _G.tileWidth * 0.5
    self.y = _G.IsoY + (self.i + self.o) * _G.tileHeight * 0.5
    self.gx = gx
    self.gy = gy
    self.type = type
    self.toBeDeleted = false
    self:calculateShadowValue()
end

function Object:registerAsActiveEntity()
    table.insert(_G.state.activeEntities, self)
end

function Object:isVisibleOnScreen()
    local cw, ch = _G.chunkWidth, _G.chunkHeight
    local tw, th = _G.tileWidth, _G.tileHeight
    if not
        (self.x + (self.cx - self.cy) * cw * tw * 0.5 < _G.TopLeftX or self.x + (self.cx - self.cy) *
            cw * tw * 0.5 > _G.BottomRightX or
            self.y + (self.cx + self.cy) * ch * th * 0.5 <
            _G.TopLeftY or self.y + (self.cx + self.cy) * ch * th * 0.5 > _G.BottomRightY) then
        return true
    end
    return false
end

function Object:update()
end

function Object:render()
    if self.toBeDeleted then return end
    if self.vertId then
        return self:updateVertex()
    end
    if self.tile and _G.state then
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(self.tile) or "legacy"
        local targetMesh = _G.getChunkMesh and _G.getChunkMesh(self.cx, self.cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[self.cx] and _G.state.objectMesh[self.cx][self.cy])
        if not targetMesh then
            if atlasTag == "legacy" and _G.state.objectMesh then
                error("Object has no instance mesh " ..
                    tostring(self) .. "\n coordinates: " .. tostring(self.gx) .. ", " .. tostring(self.gy))
            end
            return
        end
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.tile] then
            offsetX, offsetY = _G.quadOffset[self.tile][1] or 0, _G.quadOffset[self.tile][2] or 0
        end
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        local mountElevation = getMountElevationOffset(self)
        local x, y = self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - elevationOffsetY - mountElevation
        local qx, qy, qw, qh = self.tile:getViewport()

        local newVert = _G.getFreeVertexFromTile(self.cx, self.cy, self, atlasTag)
        if newVert ~= false then
            self.vertId = newVert
            self.vertCx, self.vertCy = self.cx, self.cy
            self.vertAtlas = atlasTag
            self.lastI, self.lastO = self.i, self.o
        else
            if not _G.testMode then
                print("Object did not receive Vertex for rendering, it should be of highest priority:" ..
                    tostring(self) .. "\n coordinates: " .. tostring(self.gx) .. ", " .. tostring(self.gy))
            end
            return
        end
        self.instancemesh = targetMesh

        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, self.lScale or 1)
    end
end

function Object:onVertChange(oldVert, newVert)
    local cx, cy = self.vertCx or self.cx, self.vertCy or self.cy
    self.previousVertId = oldVert
    self.vertId = newVert
    local instancemesh = self.instancemesh
        or (_G.getChunkMesh and _G.getChunkMesh(cx, cy, self.vertAtlas))
        or _G.state.objectMesh[cx][cy]
    local x, y, z, qx, qy, qw, qh, sv, sx, sy, pl = instancemesh:getVertex(oldVert)
    instancemesh:setVertex(newVert, x, y, z, qx, qy, qw, qh, sv, sx, sy, pl)
    instancemesh:setVertex(oldVert)
end

function Object:inferZ()
    local map = _G.state and _G.state.map
    if TerrainGrounding.isDualGridActive(map) then
        return TerrainGrounding.computeInstanceZ(map, self.gx, self.gy, nil)
    end
    local elevationOffsetY = 0
    if map and map.heightmap[self.cx][self.cy][self.i][self.o] then
        elevationOffsetY = map.heightmap[self.cx][self.cy][self.i][self.o]
    end
    return (math.round(self.gx) * 0.5 + math.round(self.gy) + (((elevationOffsetY + 1) / 90))) / 3081
end

local function adjustVertexCoordsForChunk(self, x, y, targetCx, targetCy)
    local dcx = self.cx - targetCx
    local dcy = self.cy - targetCy
    if dcx == 0 and dcy == 0 then
        return x, y
    end
    local cw = _G.chunkWidth
    local ch = _G.chunkHeight or cw
    local tw = _G.tileWidth
    local th = _G.tileHeight
    return x + (dcx - dcy) * cw * tw * 0.5, y + (dcx + dcy) * ch * th * 0.5
end

function Object:renderAlias()
    if self.toBeDeleted then return end
    if self.vertId then
        return self:updateVertex()
    end
    if self.tile and _G.state then
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(self.tile) or "legacy"
        local aliasGx = math.max(0, self.gx - 1)
        local aliasGy = math.max(0, self.gy - 1)
        local cx, cy = _G.getLocalCoordinatesFromGlobal(aliasGx, aliasGy)
        local targetMesh = _G.getChunkMesh and _G.getChunkMesh(cx, cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[cx] and _G.state.objectMesh[cx][cy])
        if not targetMesh then
            return
        end
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.tile] then
            offsetX, offsetY = _G.quadOffset[self.tile][1] or 0, _G.quadOffset[self.tile][2] or 0
        end
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        local x, y = self.x + (self.offsetX or 0) + offsetX, self.y + (self.offsetY or 0) + offsetY - elevationOffsetY
        local qx, qy, qw, qh = self.tile:getViewport()
        local newVert = _G.getFreeVertexFromTile(cx, cy, self, atlasTag)
        if newVert ~= false then
            self.vertId = newVert
            self.vertCx, self.vertCy = cx, cy
            self.vertAtlas = atlasTag
            self.lastI, self.lastO = self.i, self.o
        else
            if not _G.testMode then
                print("Object did not receive Vertex for rendering, it should be of highest priority")
            end
            return
        end
        x, y = adjustVertexCoordsForChunk(self, x, y, cx, cy)
        self.instancemesh = targetMesh
        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, self.lScale or 1)
    end
end

function Object:usePallete(number, classNameOverride)
    if number == nil then
        return false
    end
    local classname = classNameOverride
        or (self.class and self.class.PALETTE_CLASS)
        or (self.class and self.class.name)
    number = tostring(number)
    local classTable = classname and _G.colortables and _G.colortables[classname]
    local imageData = classTable and classTable[number]
    local ctableIdx = imageData and _G.ctables and _G.ctables[imageData]
    if ctableIdx ~= nil then
        self.pallete = ctableIdx + 1
        self.palleteNumber = number
        self.palleteOverride = classNameOverride
        return true
    end
    self.pallete = 0
    self.palleteNumber = nil
    self.palleteOverride = nil
    return false
end

function Object:destroy()
    if self.vertId then
        _G.freeVertexFromTile(self.vertCx or self.cx, self.vertCy or self.cy, self.vertId, self.vertAtlas)
        self.vertId = nil
        self.vertCx = nil
        self.vertCy = nil
        self.vertAtlas = nil
        self.instancemesh = nil
    end
    _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
    _G.state.chunkObjects[self.cx][self.cy][self] = nil
    self.toBeDeleted = true
end

function Object:updateVertex()
    if _G.state and self.tile and self.vertId then
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(self.tile) or "legacy"
        local prevAtlas = self.vertAtlas or "legacy"
        local cx, cy = self.vertCx or self.cx, self.vertCy or self.cy
        local targetMesh = _G.getChunkMesh and _G.getChunkMesh(cx, cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[cx] and _G.state.objectMesh[cx][cy])
        if not targetMesh then
            return
        end
        if prevAtlas ~= atlasTag then
            _G.freeVertexFromTile(cx, cy, self.vertId, prevAtlas)
            local newVert = _G.getFreeVertexFromTile(cx, cy, self, atlasTag)
            if newVert == false then
                self.vertId = nil
                self.vertCx = nil
                self.vertCy = nil
                self.vertAtlas = nil
                self.instancemesh = nil
                return
            end
            self.vertId = newVert
            self.vertCx, self.vertCy = cx, cy
            self.vertAtlas = atlasTag
        end
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.tile] then
            offsetX, offsetY = _G.quadOffset[self.tile][1] or 0, _G.quadOffset[self.tile][2] or 0
        end
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        local mountElevation = getMountElevationOffset(self)
        local x, y = self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - elevationOffsetY - mountElevation
        local qx, qy, qw, qh = self.tile:getViewport()
        self.instancemesh = targetMesh
        x, y = adjustVertexCoordsForChunk(self, x, y, cx, cy)
        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, self.lScale or 1)
    end
end

function Object:calculateShadowValue()
    local cx, cy, i, o = self.cx, self.cy, self.i, self.o
    local elevationOffsetY = _G.state.map.heightmap[cx][cy][i][o] or 0
    local elevationValue = 75 * elevationOffsetY / (40 + elevationOffsetY)
    local shadowValue = _G.state.map.shadowmap[cx][cy][i][o] or 0
    local isInShadow = shadowValue > elevationOffsetY or shadowValue > elevationValue
    if isInShadow then
        self.shadowValue = math.min((shadowValue - elevationValue) / 40, 0.6)
        self.shadowValue = math.max(0.8, 1 - self.shadowValue)
    else
        self.shadowValue = 1
    end
end

function Object:shadeFromTerrain()
    self:calculateShadowValue()
    if self.tile then
        self:updateVertex()
    end
end

function Object:serialize()
    local data = {}
    data.id = self.id
    data.i = self.i
    data.o = self.o
    data.cx = self.cx
    data.cy = self.cy
    data.x = self.x
    data.y = self.y
    data.gx = self.gx
    data.gy = self.gy
    data.palleteNumber = self.palleteNumber
    data.palleteOverride = self.palleteOverride
    data.type = self.type
    data.shadowValue = self.shadowValue
    data.toBeDeleted = self.toBeDeleted
    data.className = self.class.name
    if self.class.unserializable then
        return {}
    end
    return data
end

function Object.static.deserialize(self, load)
    for k, v in pairs(load) do
        if k ~= "id" then
            self[k] = v
        end
    end
    if self.palleteNumber then
        self:usePallete(self.palleteNumber, self.palleteOverride)
    end
end

return Object
