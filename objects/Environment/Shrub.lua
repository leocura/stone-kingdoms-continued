local Object = require("objects.Object")
local quadOffset = require('objects.quad_offset')
local envQuads = require("objects.Environment.env_quads")
local frShrub_1 = _G.indexQuads("tree_shrub1", 25, nil, true)
local frShrub_2 = _G.indexQuads("tree_shrub2", 25, nil, true)
local qTall = envQuads.getQuadList({ "env_shrub_tall_1", "env_shrub_tall_2", "env_shrub_tall_3" })
local qShort = envQuads.getQuadList({ "env_shrub_short_1", "env_shrub_short_2", "env_shrub_short_3" })
local useQuaternius = (qTall ~= nil) and (qShort ~= nil)

local function getQuadOffset(quad)
    return quadOffset[quad] or (_G.quadOffset and _G.quadOffset[quad])
end

local Shrub = _G.class('Shrub', Object)
function Shrub:initialize(gx, gy, type)
    Object.initialize(self, gx, gy, type)
    self.health = 1
    if not type then
        if love.math.random(0, 1) == 0 then
            type = "Tall shrub"
        else
            type = "Short shrub"
        end
    end
    self.type = type
    if type == "Tall shrub" then
        if useQuaternius then
            self.variant = math.random(1, #qTall)
            self.animation = _G.anim.newAnimation({ qTall[self.variant] }, 0.1)
            self.offsetX = 0
            self.offsetY = 0
            self.pallete = 0
        else
            self.animation = _G.anim.newAnimation(frShrub_1, 0.1)
            self.offsetX = -32
            self.offsetY = -57
            self:usePallete(math.random(1, 10))
        end
    elseif type == "Short shrub" then
        if useQuaternius then
            self.variant = math.random(1, #qShort)
            self.animation = _G.anim.newAnimation({ qShort[self.variant] }, 0.1)
            self.offsetX = 0
            self.offsetY = 0
            self.pallete = 0
        else
            self.animation = _G.anim.newAnimation(frShrub_2, 0.1)
            self.offsetX = -11
            self.offsetY = -32
            self:usePallete(math.random(11, 20))
        end
    end
    self.baseOffsetX = self.offsetX or 0
    self.chop = false
    self.animated = true
    self.marked = false
    self.tile = nil
    self.active = false
    self.updateTimer = 0
    self.chunkKey = false
    if _G.state.chunkObjects[self.cx][self.cy] == nil then
        _G.state.chunkObjects[self.cx][self.cy] = {}
    end
    _G.state.chunkObjects[self.cx][self.cy][self] = self
    _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    _G.state.map.buildingheightmap[self.cx][self.cy][self.i - 1][self.o] = 13.5
end

function Shrub:animate()
    if not self.animation then
        return
    end
    local updated = false
    if _G.state.scaleX > 0.6 then
        updated = self.animation:update(_G.dt)
    end
    if self.instancemesh and updated then
        self.lastUpdated = 0
        local currentQuad = self.animation:getQuad()
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(currentQuad) or "legacy"
        local prevAtlas = self.vertAtlas or "legacy"
        if prevAtlas ~= atlasTag then
            local cx, cy = self.vertCx or self.cx, self.vertCy or self.cy
            local targetMesh = _G.getChunkMesh and _G.getChunkMesh(cx, cy, atlasTag)
            if not targetMesh then
                return
            end
            _G.freeVertexFromTile(cx, cy, self.vertId, prevAtlas)
            local newVert = _G.getFreeVertexFromTile(cx, cy, self, atlasTag)
            if not newVert then
                self.vertId = nil
                self.vertAtlas = nil
                self.instancemesh = nil
                return
            end
            self.vertId = newVert
            self.vertCx, self.vertCy = cx, cy
            self.vertAtlas = atlasTag
            self.instancemesh = targetMesh
        end
        local offsetX, offsetY = 0, 0
        local qOff = getQuadOffset(currentQuad)
        if qOff then
            offsetX, offsetY = qOff[1] or 0, qOff[2] or 0
        end
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - _G.state.map.walkingHeightmap[self.gx][self.gy])
        local qx, qy, qw, qh = quad:getViewport()
        local elevationOffsetY = 0
        if _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] then
            elevationOffsetY = _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] * 2
        end
        y = y - elevationOffsetY
        local pallete = (atlasTag == "quaternius") and 0 or self.pallete
        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, 1, 1, 1, pallete)
        return
    end
    if not self.instancemesh and _G.state then
        local currentQuad = self.animation:getQuad()
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(currentQuad) or "legacy"
        local instancemesh = _G.getChunkMesh and _G.getChunkMesh(self.cx, self.cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[self.cx] and _G.state.objectMesh[self.cx][self.cy])
        if not instancemesh then
            return
        end
        local offsetX, offsetY = 0, 0
        local qOff = getQuadOffset(currentQuad)
        if qOff then
            offsetX, offsetY = qOff[1] or 0, qOff[2] or 0
        end
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - _G.state.map.walkingHeightmap[self.gx][self.gy])
        local qx, qy, qw, qh = quad:getViewport()
        local elevationOffsetY = 0
        if _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] then
            elevationOffsetY = _G.state.map.heightmap[self.cx][self.cy][self.i][self.o] * 2
        end
        y = y - elevationOffsetY
        local pallete = (atlasTag == "quaternius") and 0 or self.pallete
        self.vertId = _G.getFreeVertexFromTile(self.cx, self.cy, self, atlasTag)
        if not self.vertId then
            self.toBeRemoved = true
            return
        end
        self.vertCx, self.vertCy = self.cx, self.cy
        self.vertAtlas = atlasTag
        self.instancemesh = instancemesh
        self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, 1, 1, 1, pallete)
    end
end

function Shrub:cut()
    if self.health > 0 then
        self.offsetX = (self.baseOffsetX or 0) + 4
        self.offsetTimer = 0
        self.health = self.health - 1
    elseif self.health <= 0 then
        self:destroy()
    end
end

function Shrub:serialize()
    local data = {}
    local objectData = Object.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.gx = self.gx
    data.gy = self.gy
    data.health = self.health
    data.chop = self.chop
    data.animated = self.animated
    data.marked = self.marked
    data.tile = self.tile
    data.active = self.active
    data.updateTimer = self.updateTimer
    data.chunkKey = self.chunkKey
    data.variant = self.variant
    return data
end

function Shrub.static:deserialize(data)
    local obj = self:new(data.gx, data.gy, data.type)
    Object.deserialize(obj, data)
    if useQuaternius then
        obj.offsetX = 0
        obj.offsetY = 0
        obj.baseOffsetX = 0
        obj.pallete = 0
        local list = (obj.type == "Short shrub") and qShort or qTall
        if data.variant and list[data.variant] then
            obj.variant = data.variant
            obj.animation = _G.anim.newAnimation({ list[obj.variant] }, 0.1)
        end
    end
    return obj
end

return Shrub
