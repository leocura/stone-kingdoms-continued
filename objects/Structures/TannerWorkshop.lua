local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local NotEnoughWorkersFloat = require("objects.Floats.NotEnoughWorkersFloat")

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuadList({ "tanner", "tanner_interior" }) ~= nil
local tiles, quadArray, tilesExt, quadArrayExt
local structOffY = -52
if useQuaternius then
    local qReg = envQuads.getRegistry()
    tiles, quadArray = _G.indexBuildingQuads("tanner_interior", true, 2, qReg)
    tilesExt, quadArrayExt = _G.indexBuildingQuads("tanner", true, 2, qReg)
    structOffY = envQuads.getStructureOffsetY("tanner", 4)
else
    tiles, quadArray = _G.indexBuildingQuads("tanner_workshop (18)")
    tilesExt, quadArrayExt = _G.indexBuildingQuads("tanner_workshop (9)")
end

local ANIM_TANNING_1 = "Tanning_1"
local ANIM_TANNING_2 = "Tanning_2"
local ANIM_TANNING_3 = "Tanning_3"

local an = {
    [ANIM_TANNING_1] = _G.indexQuads("anim_tanner_1", 25),
    [ANIM_TANNING_2] = _G.indexQuads("anim_tanner_2", 26),
    [ANIM_TANNING_3] = _G.indexQuads("anim_tanner_3", 25),
}

local tannerFx = {
    ["cut"] = {
        _G.fx["tan_cut4"],
        _G.fx["tan_cut5"],
        _G.fx["tan_cut6"],
    },
    ["lilcut"] = {
        _G.fx["tan_lilcut7"],
        _G.fx["tan_lilcut8"],
        _G.fx["tan_lilcut9"],
    },
    ["dnbrush"] = {
        _G.fx["tan_dnbrush1"],
        _G.fx["tan_dnbrush2"],
        _G.fx["tan_dnbrush3"],
    },
    ["upbrush"] = {
        _G.fx["tan_upbrush1"],
        _G.fx["tan_upbrush2"],
        _G.fx["tan_upbrush3"],
    },
}

local LeatherCrafting = _G.class("LeatherCrafting", Structure)
function LeatherCrafting:initialize(gx, gy, parent)
    self.parent = parent
    Structure.initialize(self, gx, gy, "Leather crafting")
    self.tile = tileQuads["empty"]
    self.animated = false
    self.craftingCycle = 0
    self.animation = anim.newAnimation(an[ANIM_TANNING_1], 0.11, self:craftCallback_1(), ANIM_TANNING_1)
    self.animation:pause()
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.offsetX = -51
    self.offsetY = -77

    self:registerAsActiveEntity()
end

function LeatherCrafting:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.animation = self.animation:serialize()
    data.animated = self.animated
    data.craftingCycle = self.craftingCycle
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function LeatherCrafting.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.parent.leatherCrafting = obj
    local anData = data.animation
    local callback
    if anData.animationIdentifier == ANIM_TANNING_1 then
        callback = obj:craftCallback_1()
    elseif anData.animationIdentifier == ANIM_TANNING_2 then
        callback = obj:craftCallback_2()
    elseif anData.animationIdentifier == ANIM_TANNING_3 then
        callback = obj:craftCallback_3()
    end
    obj.animation = _G.anim.newAnimation(an[anData.animationIdentifier], 1, callback, anData.animationIdentifier)
    obj.animation:deserialize(anData)
    if obj.parent.restoreExitPoint then
        obj:findWorkerExitPointAndSendToArmoury()
    end

    return obj
end

function LeatherCrafting:craftCallback_1()
    return function()
        self.craftingCycle = self.craftingCycle + 1
        self.animation = anim.newAnimation(an[ANIM_TANNING_2], 0.11, self:craftCallback_2(), ANIM_TANNING_2)
    end
end

function LeatherCrafting:craftCallback_2()
    return function()
        self.craftingCycle = self.craftingCycle + 1
        self.animation = anim.newAnimation(an[ANIM_TANNING_3], 0.11, self:craftCallback_3(), ANIM_TANNING_3)
    end
end

function LeatherCrafting:craftCallback_3()
    return function()
        self:findWorkerExitPointAndSendToArmoury()
        self.craftingCycle = 0
        self:deactivate()
    end
end

function LeatherCrafting:findWorkerExitPointAndSendToArmoury()
    self.parent:findExitPointTo("Armoury", function(found)
        if found then
            self.parent:sendToArmoury()
        end
    end)
end

function LeatherCrafting:animate()
    if useQuaternius then
        return envQuads.advanceProductionTimer(self, _G.dt, true)
    end
    local prevPosition = self.animation.position
    Structure.animateProduction(self, _G.dt, true)
    local newPosition = self.animation.position
    if self.animation.status == "playing" and prevPosition ~= newPosition then
        if self.animation.animationIdentifier == ANIM_TANNING_1 then
            if (newPosition == 8 or (prevPosition < 8 and newPosition > 8)) then
                _G.playSfx(self, tannerFx["cut"])
            elseif (newPosition == 18 or (prevPosition < 18 and newPosition > 18)) then
                _G.playSfx(self, tannerFx["lilcut"])
            end
        elseif self.animation.animationIdentifier == ANIM_TANNING_2 then
            if (newPosition == 8 or (prevPosition < 8 and newPosition > 8)) then
                _G.playSfx(self, tannerFx["dnbrush"])
            elseif (newPosition == 18 or (prevPosition < 18 and newPosition > 18)) then
                _G.playSfx(self, tannerFx["upbrush"])
            end
        end
    end
end

function LeatherCrafting:activate()
    self.animated = true
    self.craftingCycle = 0
    self.animation = anim.newAnimation(an[ANIM_TANNING_1], 0.11, self:craftCallback_1(), ANIM_TANNING_1)
    self:animate()
end

function LeatherCrafting:deactivate()
    self.animation:pause()
    self.tile = tileQuads["empty"]
    if self.instancemesh then
        _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
        self.instancemesh = nil
    end
    self.animated = false
    self.craftingCycle = 0
end

local TannerWorkshopAlias = _G.class("TannerWorkshopAlias", Structure)
TannerWorkshopAlias.static.IS_ALIAS = true
function TannerWorkshopAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function TannerWorkshopAlias:serialize()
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

function TannerWorkshopAlias.static:deserialize(data)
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

local TannerWorkshop = _G.class("TannerWorkshop", Structure)

TannerWorkshop.static.WIDTH = 4
TannerWorkshop.static.LENGTH = 4
TannerWorkshop.static.HEIGHT = 17
TannerWorkshop.static.DESTRUCTIBLE = true
TannerWorkshop.static.NAMEINDEX = "tanner"

function TannerWorkshop:initialize(gx, gy)
    _G.JobController:add("Tanner", self)
    Structure.initialize(self, gx, gy, "TannerWorkshop")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.tile = quadArray[tiles + 1]
    self.working = false
    self.unloading = false
    self.offsetX = 0
    self.offsetY = structOffY
    self.freeSpots = 1
    self.worker = nil
    self.leatherCrafting = LeatherCrafting:new(self.gx + 3, self.gy + 2, self)
    for tile = 1, tiles do
        local hsl = TannerWorkshopAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = TannerWorkshopAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, 16)
        hsl.tileKey = tiles + 1 + tile
    end
    for xx = 0, TannerWorkshop.static.WIDTH - 1 do
        for yy = 0, TannerWorkshop.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                TannerWorkshopAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end
    self.float = NotEnoughWorkersFloat:new(self.gx + self.class.WIDTH - 1, self.gy + self.class.LENGTH - 1, 7, -112)
    self:applyBuildingHeightMap()
end

function TannerWorkshop:destroy()
    self.float:destroy()
    Structure.destroy(self.leatherCrafting)
    self.leatherCrafting.toBeDeleted = true

    _G.JobController:remove("Tanner", self)
    Structure.destroy(self)
    if self.worker then
        self.worker:quitJob()
    end
end

function TannerWorkshop:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    if data.worker then
        self.worker = _G.state:dereferenceObject(data.worker)
        self.worker.workplace = self
    end
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function TannerWorkshop:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.working = self.working
    data.unloading = self.unloading
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.freeSpots = self.freeSpots
    if self.worker then
        data.worker = _G.state:serializeObject(self.worker)
    end
    return data
end

function TannerWorkshop.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function TannerWorkshop:onClick()
    -- empty, just needed to trigger the inside view
end

function TannerWorkshop:enterHover()
    self.hover = true
    for tile = 1, tiles do
        local alias = _G.objectFromClassAtGlobal(self.gx, self.gy + (tiles - tile + 1), TannerWorkshopAlias)
        if not alias then return end
        alias.tile = quadArray[tile]
        alias.tileKey = tile
        alias:render()
    end

    for tile = 1, tiles do
        local alias = _G.objectFromClassAtGlobal(self.gx + tile, self.gy, TannerWorkshopAlias)
        if not alias then return end
        alias.tile = quadArray[tiles + 1 + tile]
        alias.tileKey = tiles + 1 + tile
        alias:render()
    end
    self.tile = quadArray[tiles + 1]
    self:render()
end

function TannerWorkshop:exitHover(induced)
    if induced or not self.leatherCrafting.animated then
        self.hover = false
    else
        return
    end
    for tile = 1, tilesExt do
        local alias = _G.objectFromClassAtGlobal(self.gx, self.gy + (tilesExt - tile + 1), TannerWorkshopAlias)
        if alias then
            alias.tile = quadArrayExt[tile]
            alias.tileKey = tile
            alias:render()
        end
    end

    for tile = 1, tilesExt do
        local alias = _G.objectFromClassAtGlobal(self.gx + tile, self.gy, TannerWorkshopAlias)
        if alias then
            alias.tile = quadArrayExt[tilesExt + 1 + tile]
            alias.tileKey = tilesExt + 1 + tile
            alias:render()
        end
    end
    self.tile = quadArrayExt[tilesExt + 1]
    self:render()
end

function TannerWorkshop:leave(sleepInsteadOfLeaving)
    if self.worker then
        _G.JobController:add("Tanner", self)
        if sleepInsteadOfLeaving then
            self.worker:quitJob()
        else
            self.worker:leaveVillage()
        end
        self.worker = nil
        self.freeSpots = 1
        self.float:activate(sleepInsteadOfLeaving)
        self.leatherCrafting:deactivate()
        return true
    end
end

function TannerWorkshop:join(worker)
    if self.health == -1 then
        _G.JobController:remove("Tanner", self)
        worker:quitJob()
        return
    end
    if self.freeSpots == 1 then
        self.worker = worker
        self.worker.workplace = self
        self.freeSpots = self.freeSpots - 1
    end
    if self.freeSpots == 0 then
        self.float:deactivate()
    end
end

function TannerWorkshop:work(worker)
    if self.worker.state == "Going to workplace with HIDE" then
        self.worker.state = "Working"
        self.working = true
        worker.tile = tileQuads["empty"]
        worker.animated = false
        worker.gx = self.gx + 1
        worker.gy = self.gy + 2
        worker:jobUpdate()
        self.leatherCrafting:activate()
    else
        self.worker.state = "Working"
        if not self.working and self.worker.state == "Working" then
            self.worker.state = "Go to dairy farm"
        end
    end
    if self.worker.state == "Working" then
        self:enterHover()
    end
end

function TannerWorkshop:sendToArmoury()
    self:respawnWorker(self.worker, "Go to armoury")
    self.working = false
    self.leatherCrafting:deactivate()
    self:exitHover(true)
end

return TannerWorkshop
