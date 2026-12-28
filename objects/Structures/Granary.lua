local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local StoragePileMixin = require("objects.Mixins.StoragePileMixin")
local SID = require("objects.Controllers.LanguageController").lines

local useQuaternius = envQuads.getQuadList({ "granary", "granary_interior" }) ~= nil
local tiles, quadArray, tilesExt, quadArrayExt
local structOffY = -64 - 14
if useQuaternius then
    local qReg = envQuads.getRegistry()
    tiles, quadArray = _G.indexBuildingQuads("granary_interior", true, 2, qReg)
    tilesExt, quadArrayExt = _G.indexBuildingQuads("granary", true, 2, qReg)
    structOffY = envQuads.getStructureOffsetY("granary", 4)
else
    tiles, quadArray = _G.indexBuildingQuads("granary (1)")
    tilesExt, quadArrayExt = _G.indexBuildingQuads("granary (2)")
end

local FOOD = require("objects.Enums.Food")
local quadMap = {
    [FOOD.apples] = {},
    [FOOD.bread] = {},
    [FOOD.cheese] = {},
    [FOOD.meat] = {}
}

local granaryFx = {
    ["food"] = { _G.fx["stckfood1"] },
}

local useQuaterniusFood = envQuads.getQuad("apple_goods_1") ~= nil
if useQuaterniusFood then
    for i = 1, 8 do
        quadMap[FOOD.apples][i] = envQuads.getQuad("apple_goods_" .. tostring(i))
    end
    for i = 1, 32 do
        quadMap[FOOD.bread][i] = envQuads.getQuad("bread_goods_" .. tostring(i))
    end
    for i = 1, 16 do
        quadMap[FOOD.cheese][i] = envQuads.getQuad("cheese_goods_" .. tostring(i))
        quadMap[FOOD.meat][i] = envQuads.getQuad("meat_goods_" .. tostring(i))
    end
else
    for i = 1, 8 do
        quadMap[FOOD.apples][#quadMap[FOOD.apples] + 1] = tileQuads["apple_goods (" .. tostring(i) .. ")"]
    end

    for i = 1, 32 do
        quadMap[FOOD.bread][#quadMap[FOOD.bread] + 1] = tileQuads["bread_goods (" .. tostring(i) .. ")"]
    end

    for i = 1, 16 do
        quadMap[FOOD.cheese][#quadMap[FOOD.cheese] + 1] = tileQuads["cheese_goods (" .. tostring(i) .. ")"]
        quadMap[FOOD.meat][#quadMap[FOOD.meat] + 1] = tileQuads["meat_goods (" .. tostring(i) .. ")"]
    end
end

local pileOffsetY = useQuaterniusFood and {
    [FOOD.apples] = 0,
    [FOOD.bread] = 0,
    [FOOD.cheese] = 0,
    [FOOD.meat] = 0,
} or {
    [FOOD.apples] = { 0, -1, -7, -11, -11, -16, -22, -23 },
    [FOOD.bread] = {
        0, -3, -7, -10, -14, -14, -14, -14, -14, -14, -14, -14,
        -18 + 4, -18 + 4, -18 + 4, -18 + 4, -21 + 4, -24 + 4, -28 + 4, -31 + 4,
        -31 + 4, -31 + 4, -31 + 4, -31 + 4, -31 + 4, -31 + 4, -31 + 4, -31 + 4,
        -31 + 4, -31 + 4, -31 + 4, -31 + 4
    },
    [FOOD.cheese] = { 0, -3, -6, -12, -12, -12, -18, -18, -18, -24, -24, -24, -30, -30, -30, -33 },
    [FOOD.meat] = {
        -51, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62,
        7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62, 7 - 62
    }
}

local maxQuantity = {
    [FOOD.apples] = 8,
    [FOOD.bread] = 32,
    [FOOD.cheese] = 16,
    [FOOD.meat] = 16
}

local GranaryAlias = _G.class("GranaryAlias", Structure)
GranaryAlias.static.IS_ALIAS = true
function GranaryAlias:initialize(tile, gx, gy, parent, offsetY, offsetX, serializeParent)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    self.serializeParent = not (serializeParent)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.baseOffsetY = offsetY or 0
    self.additionalOffsetY = 0
    self.offsetX = offsetX or 0
    self.offsetY = self.additionalOffsetY - self.baseOffsetY
    Structure.render(self)
end

function GranaryAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    if self.serializeParent then
        data.parent = _G.state:serializeObject(self.parent)
    end
    data.serializeParent = self.serializeParent
    data.tileKey = self.tileKey
    data.baseOffsetY = self.baseOffsetY
    data.additionalOffsetY = self.additionalOffsetY
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function GranaryAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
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
    if obj.serializeParent then
        obj.parent = _G.state:dereferenceObject(data.parent)
    end
    return obj
end

local Granary = _G.class("Granary", Structure)
Granary:include(StoragePileMixin)

Granary.static.WIDTH = 4
Granary.static.LENGTH = 4
Granary.static.HEIGHT = 17
Granary.static.DESTRUCTIBLE = false
Granary.static.HOVERTEXT = SID.objects.hoverText.granary
Granary.static.STORAGE_PILE_CONFIG = {
    pileField = "foodpile",
    globalController = function()
        return _G.foodpile
    end,
    globalItemsKey = "food",
    stateCountKey = "food",
    stateNotFullKey = "notFullFoods",
    maxQuantity = maxQuantity,
    quadMap = quadMap,
    offsetY = pileOffsetY,
    requireGlobalList = false,
    registerGlobalOnLoad = false,
    onStore = function(self)
        _G.playSfx(self, granaryFx["food"], true)
    end,
    onUpdateVisual = function(self, _, induced)
        if not induced then
            self:enterHover(true)
        end
    end
}

function Granary:initialize(gx, gy, type)
    type = type or "Granary"
    Structure.initialize(self, gx, gy, type)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 1000
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY
    _G.state.granaryX, _G.state.granaryY = gx, gy

    self:initStoragePiles(9)

    for xx = -1, 4 do
        for yy = -1, 4 do
            _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.dirt)
        end
    end

    self:applyBuildingHeightMap()

    for tile = 1, tiles do
        local gra = GranaryAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        gra.tileKey = tile
    end

    for tile = 1, tiles do
        local gra = GranaryAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, useQuaternius and 16 or 14)
        gra.tileKey = tiles + 1 + tile
    end

    local foodBaseOffY = useQuaterniusFood and 0 or (32 - 4)
    self.foodpile[1].id = GranaryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, foodBaseOffY, 0, true)
    self.foodpile[2].id = GranaryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 1, self, foodBaseOffY, 0, true)
    self.foodpile[3].id = GranaryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 1, self, foodBaseOffY, 0, true)
    self.foodpile[4].id = GranaryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 2, self, foodBaseOffY, 0, true)
    self.foodpile[5].id = GranaryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 2, self, foodBaseOffY, 0, true)
    self.foodpile[6].id = GranaryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 2, self, foodBaseOffY, 0, true)
    self.foodpile[7].id = GranaryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 3, self, foodBaseOffY, 0, true)
    self.foodpile[8].id = GranaryAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 3, self, foodBaseOffY, 0, true)
    self.foodpile[9].id = GranaryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 3, self, foodBaseOffY, 0, true)
    table.insert(_G.foodpile.nodeList, {
        gx = self.gx + 4,
        gy = self.gy + 4
    })
    table.insert(_G.foodpile.nodeList, {
        gx = self.gx - 1,
        gy = self.gy + 4
    })
    table.insert(_G.foodpile.nodeList, {
        gx = self.gx + 4,
        gy = self.gy - 1
    })
    table.insert(_G.foodpile.nodeList, {
        gx = self.gx - 1,
        gy = self.gy - 1
    })

    _G.foodpile.list[(#_G.foodpile.list or 0) + 1] = self
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
    Structure.render(self)
end

function Granary:destroy()
    _G.arrayRemove(_G.foodpile.nodeList, function(_, i)
        local pile = _G.foodpile.nodeList[i]
        return not (pile.gx == self.gx + 4 and pile.gy == self.gy + 4)
            and not (pile.gx == self.gx - 1 and pile.gy == self.gy + 4)
            and not (pile.gx == self.gx + 4 and pile.gy == self.gy - 1)
            and not (pile.gx == self.gx - 1 and pile.gy == self.gy - 1)
    end)
    if _G.foodpile and type(_G.foodpile.list) == "table" then
        for i = #_G.foodpile.list, 1, -1 do
            if _G.foodpile.list[i] == self then
                table.remove(_G.foodpile.list, i)
            end
        end
    end
    Structure.destroy(self)
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
end

function Granary:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("granary")
end

function Granary:hideFoodpiles()
    self:hideStoragePiles()
end

function Granary:showFoodpiles()
    self:showStoragePiles()
end

function Granary:updateFoodpile(index, induced)
    self:updateStoragePile(index, induced)
end

function Granary:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.stPileRaw = self:serializeStoragePiles()
    data.health = self.health
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    return data
end

function Granary.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj:deserializeStoragePiles(data.stPileRaw)
    for idx, pile in ipairs(obj.foodpile) do
        if pile.quantity > 0 then
            obj:updateFoodpile(idx)
        end
    end
    if useQuaternius then
        obj.offsetY = structOffY
    end
    obj.tile = quadArray[tiles + 1]
    Structure.render(obj)
    return obj
end

function Granary:enterHover(induced)
    local granaries = _G.BuildingManager:getPlayerBuildings(Granary)
    for _, v in pairs(granaries) do
        if not induced then
            v.hover = true
        else
            local RationController = require("objects.Controllers.RationController")
            RationController:setGranaryToFadeOut(v)
        end
        for tile = 1, tiles do
            local alias = _G.objectFromClassAtGlobal(v.gx, v.gy + (tiles - tile + 1), GranaryAlias)
            if not alias then return end
            alias.tile = quadArray[tile]
            alias.tileKey = tile
            alias:render()
        end

        for tile = 1, tiles do
            local alias = _G.objectFromClassAtGlobal(v.gx + tile, v.gy, GranaryAlias)
            if not alias then return end
            alias.tile = quadArray[tiles + 1 + tile]
            alias.tileKey = tiles + 1 + tile
            alias:render()
        end
        v.tile = quadArray[tiles + 1]
        v:render()
        v:showFoodpiles()
    end
end

function Granary:exitHover(induced)
    local granaries = _G.BuildingManager:getPlayerBuildings(Granary)
    for _, v in pairs(granaries) do
        if induced then
            if v.hover then return end
        end
        v.hover = false
        for tile = 1, tilesExt do
            local alias = _G.objectFromClassAtGlobal(v.gx, v.gy + (tilesExt - tile + 1), GranaryAlias)
            if alias then
                alias.tile = quadArrayExt[tile]
                alias.tileKey = tile
                alias:render()
            end
        end

        for tile = 1, tilesExt do
            local alias = _G.objectFromClassAtGlobal(v.gx + tile, v.gy, GranaryAlias)
            if alias then
                alias.tile = quadArrayExt[tilesExt + 1 + tile]
                alias.tileKey = tilesExt + 1 + tile
                alias:render()
            end
        end
        v.tile = quadArrayExt[tilesExt + 1]
        v:render()
        v:hideFoodpiles()
    end
end

return Granary
