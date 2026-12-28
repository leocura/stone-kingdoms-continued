local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local NotEnoughWorkersFloat = require("objects.Floats.NotEnoughWorkersFloat")
local LanguageController = require("objects.Controllers.LanguageController")

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuadList({ "brewery", "brewery_interior" }) ~= nil
local tilesExt, quadArrayExt, tiles, quadArray
local structOffY = 64 - 131
if useQuaternius then
    local qReg = envQuads.getRegistry()
    tilesExt, quadArrayExt = _G.indexBuildingQuads("brewery", true, 2, qReg)
    tiles, quadArray = _G.indexBuildingQuads("brewery_interior", true, 2, qReg)
    structOffY = envQuads.getStructureOffsetY("brewery", 4)
else
    tilesExt, quadArrayExt = _G.indexBuildingQuads("beer_workshop (9)")
    tiles, quadArray = _G.indexBuildingQuads("beer_workshop (18)")
end

local ANIM_BREWING_BEER = "Brewing_Beer"
local ANIM_BREWING_BEER_PART2 = "Brewing_Beer_Part2"
local ANIM_BEER_STACK = "Beer_Stack"

local an = {
    [ANIM_BREWING_BEER] = _G.indexQuads("anim_brewer", 1),
    [ANIM_BREWING_BEER_PART2] = _G.indexQuads("anim_brewer", 48, 1),
    [ANIM_BEER_STACK] = _G.indexQuads("anim_brewer", 1)
}

local breweryFx = {
    ["Stir"] = { _G.fx["stir1"],
        _G.fx["stir2"],
        _G.fx["stir3"],
        _G.fx["stir4"],
        _G.fx["stir5"],
        _G.fx["stir6"] }
}

local BreweryCooking = _G.class("BreweryCooking", Structure)
function BreweryCooking:initialize(gx, gy, parent)
    self.parent = parent
    Structure.initialize(self, gx, gy, "Brewery cooking")
    self.tile = tileQuads["empty"]
    self.animated = false
    self.brewingCycle = 0
    self.animation = anim.newAnimation(an[ANIM_BREWING_BEER], 0.11, self:brewCallback_1(), ANIM_BREWING_BEER)
    self.animation:pause()
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.offsetX = -51
    self.offsetY = -77

    self:registerAsActiveEntity()
end

function BreweryCooking:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.animation = self.animation:serialize()
    data.animated = self.animated
    data.brewingCycle = self.brewingCycle
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function BreweryCooking.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    obj.parent.cookingObj = obj
    local callback
    local anData = data.animation
    if anData.animationIdentifier == ANIM_BREWING_BEER then
        callback = obj:brewCallback_1()
    elseif anData.animationIdentifier == ANIM_BREWING_BEER_PART2 then
        callback = obj:brewCallback_2()
    end
    obj.animation = _G.anim.newAnimation(an[anData.animationIdentifier], 1, callback, anData.animationIdentifier)
    obj.animation:deserialize(anData)
    if obj.parent.restoreExitPoint then
        obj:findWorkerExitPointAndSendToStockpile()
    end

    return obj
end

function BreweryCooking:brewCallback_1()
    return function()
        self.brewingCycle = self.brewingCycle + 1
        self.animation = anim.newAnimation(
            an[ANIM_BREWING_BEER_PART2], 0.11, self:brewCallback_2(), ANIM_BREWING_BEER_PART2)
    end
end

function BreweryCooking:brewCallback_2()
    return function()
        self.animation = anim.newAnimation(an[ANIM_BREWING_BEER], 0.11, self:brewCallback_1(), ANIM_BREWING_BEER)

        if self.brewingCycle == 6 then
            self:findWorkerExitPointAndSendToStockpile()
            self.brewingCycle = 0
            self:deactivate()
        end
    end
end

function BreweryCooking:findWorkerExitPointAndSendToStockpile()
    self.parent:findExitPointTo("Stockpile", function(found, path)
        if found then
            self.parent:sendToStockpile()
        else
            print("No path found to stockpile!")
        end
    end)
end

function BreweryCooking:animate()
    if useQuaternius then
        return envQuads.advanceProductionTimer(self, _G.dt, true)
    end
    Structure.animateProduction(self, _G.dt, true)
    if self.animation.status == "playing" and (self.animation.animationIdentifier == ANIM_BREWING_BEER
            or self.animation.animationIdentifier == ANIM_BREWING_BEER_PART2) and self.animation.position == 1 then
        _G.playSfx(self, breweryFx["Stir"])
    end
end

function BreweryCooking:activate()
    self.animated = true
    self.animation:gotoFrame(1)
    self.animation:resume()
    self:animate()
end

function BreweryCooking:deactivate()
    self.animation:pause()
    self.tile = tileQuads["empty"]
    if self.instancemesh then
        _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
        self.instancemesh = nil
    end
    self.animated = false
end

local BreweryAlias = _G.class("BreweryAlias", Structure)
BreweryAlias.static.IS_ALIAS = true
function BreweryAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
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

function BreweryAlias:serialize()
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

function BreweryAlias.static:deserialize(data)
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

local Brewery = _G.class("Brewery", Structure)

Brewery.static.WIDTH = 4
Brewery.static.LENGTH = 4
Brewery.static.HEIGHT = 17
Brewery.static.ALIAS_NAME = "BreweryAlias"
Brewery.static.DESTRUCTIBLE = true
Brewery.static.VALID_PRESERVE_MODES = { ale = true, spiced_ale = true }
Brewery.static.HOVERTEXT = (LanguageController.lines and LanguageController.lines.objects
    and LanguageController.lines.objects.hoverText and LanguageController.lines.objects.hoverText.brewery)
    or "Click to choose standard or spiced ale"

function Brewery:initialize(gx, gy)
    _G.JobController:add("Brewer", self)
    Structure.initialize(self, gx, gy, "Brewery")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 400
    self.tile = quadArray[tiles + 1]
    self.working = false
    self.unloading = false
    self.offsetX = 0
    self.offsetY = structOffY
    self.freeSpots = 1
    self.worker = nil
    self.preserveMode = "ale"
    self.cookingObj = BreweryCooking:new(self.gx + 3, self.gy + 2, self)

    for xx = -2, 5 do
        for yy = -2, 5 do
            _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.dirt, _G.terrainBiome.abundantGrass)
        end
    end
    for xx = -1, 4 do
        for yy = -1, 4 do
            _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.scarceGrass)
        end
    end

    for tile = 1, tiles do
        local bkr = BreweryAlias:new(
            quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self, -self.offsetY + 8 * (tiles - tile + 1))
        bkr.tileKey = tile
    end
    for tile = 1, tiles do
        local bkr = BreweryAlias:new(
            quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, -self.offsetY + 8 * tile, 16)
        bkr.tileKey = tiles + 1 + tile
    end

    BreweryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 3, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 3, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 2, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 2, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 1, self, self.offsetX, self.offsetY)
    BreweryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 1, self, self.offsetX, self.offsetY)

    self.float = NotEnoughWorkersFloat:new(self.gx + self.class.WIDTH - 1, self.gy + self.class.LENGTH - 1, 7, -112)
    self:exitHover(true)
    self:applyBuildingHeightMap()
end

function Brewery:destroy()
    self.float:destroy()
    Structure.destroy(self.cookingObj)
    self.cookingObj.toBeDeleted = true

    Structure.destroy(self)
    _G.JobController:remove("Brewer", self)
    if self.worker then
        self.worker:quitJob()
    end
end

function Brewery:onClick()
    local ActionBar = require("states.ui.ActionBar")
    if ActionBar.setChosenPreserveWorkshop then
        ActionBar:setChosenPreserveWorkshop(self)
    end
    ActionBar:switchMode("preserve_workshop")
end

function Brewery:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    if data.worker then
        self.worker = _G.state:dereferenceObject(data.worker)
        self.worker.workplace = self
    end
    self.preserveMode = (data.preserveMode == "spiced_ale") and "spiced_ale" or "ale"
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function Brewery:getPreserveMode()
    return self.preserveMode or "ale"
end

function Brewery:setPreserveMode(mode)
    if not Brewery.static.VALID_PRESERVE_MODES[mode] then
        return false, "invalid_preserve_mode"
    end
    self.preserveMode = mode
    return true
end

function Brewery:togglePreserveMode()
    if self.preserveMode == "spiced_ale" then
        self.preserveMode = "ale"
    else
        self.preserveMode = "spiced_ale"
    end
    return self.preserveMode
end

function Brewery:serialize()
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
    data.preserveMode = self.preserveMode or "ale"
    if self.worker then
        data.worker = _G.state:serializeObject(self.worker)
    end
    return data
end

function Brewery.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

function Brewery:leave(sleepInsteadOfLeaving)
    if self.worker then
        _G.JobController:add("Brewer", self)
        if sleepInsteadOfLeaving then
            self.worker:quitJob()
        else
            self.worker:leaveVillage()
        end
        self.worker = nil
        self.freeSpots = 1
        self.float:activate(sleepInsteadOfLeaving)
        self.cookingObj:deactivate()
        return true
    end
end

function Brewery:join(worker)
    if self.health == -1 then
        _G.JobController:remove("Brewer", self)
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

function Brewery:enterHover(induced)
    self.hover = true

    for tile = 1, tiles do
        local alias = _G.objectFromClassAtGlobal(self.gx, self.gy + (tiles - tile + 1), BreweryAlias)
        if not alias then return end
        alias.tile = quadArray[tile]
        alias.tileKey = tile
        alias:render()
    end

    for tile = 1, tiles do
        local alias = _G.objectFromClassAtGlobal(self.gx + tile, self.gy, BreweryAlias)
        if not alias then return end
        alias.tile = quadArray[tiles + 1 + tile]
        alias.tileKey = tiles + 1 + tile
        alias:render()
    end

    self.tile = quadArray[tiles + 1]
    self:render()
end

function Brewery:exitHover(induced)
    if induced or not self.cookingObj.animated then
        self.hover = false
    else
        return
    end

    for tile = 1, tilesExt do
        local alias = _G.objectFromClassAtGlobal(self.gx, self.gy + (tilesExt - tile + 1), BreweryAlias)
        if alias then
            alias.tile = quadArrayExt[tile]
            alias.tileKey = tile
            alias:render()
        end
    end

    for tile = 1, tilesExt do
        local alias = _G.objectFromClassAtGlobal(self.gx + tile, self.gy, BreweryAlias)
        if alias then
            alias.tile = quadArrayExt[tilesExt + 1 + tile]
            alias.tileKey = tilesExt + 1 + tile
            alias:render()
        end
    end

    self.tile = quadArrayExt[tilesExt + 1]
    self:render()
end

function Brewery:work(worker)
    if self.worker.state == "Going to workplace with hops" then
        self.worker.state = "Working"
        self.working = true
        worker.tile = tileQuads["empty"]
        worker.animated = false
        worker.gx = self.gx + 1
        worker.gy = self.gy + 2
        worker:jobUpdate()
        self.cookingObj:activate()
        self:enterHover(true)
    else
        self.worker.state = "Working"

        if not self.working and self.worker.state == "Working" then
            self.worker.state = "Go to stockpile for hops"
        end
    end
end

function Brewery:sendToStockpile()
    self:respawnWorker(self.worker, "Go to stockpile")
    self.working = false
    self.cookingObj:deactivate()
    self:exitHover(true)
end

return Brewery
