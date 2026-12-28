local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local StoragePileMixin = require("objects.Mixins.StoragePileMixin")

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuadList({ "armoury", "armoury_interior" }) ~= nil
local tiles, quadArray, tilesExt, quadArrayExt
local structOffY = -45 * 2 + 6
if useQuaternius then
    local qReg = envQuads.getRegistry()
    tiles, quadArray = _G.indexBuildingQuads("armoury_interior", true, 2, qReg)
    tilesExt, quadArrayExt = _G.indexBuildingQuads("armoury", true, 2, qReg)
    structOffY = envQuads.getStructureOffsetY("armoury", 4)
else
    tiles, quadArray = _G.indexBuildingQuads("armory (1)")
    tilesExt, quadArrayExt = _G.indexBuildingQuads("armory (2)")
end

local WEAPON = require("objects.Enums.Weapon")
local quadMap = {}
for _, v in pairs(WEAPON) do
    quadMap[v] = {}
end

local armouryFx = {
    ["weapons"] = { _G.fx["stckweap2"] },
}

local useQuaterniusWeapons = envQuads.getQuad("sword_goods_1") ~= nil
if useQuaterniusWeapons then
    for i = 1, 16 do
        quadMap[WEAPON.bow][i] = envQuads.getQuad("bow_goods_" .. tostring(i))
        quadMap[WEAPON.crossbow][i] = envQuads.getQuad("crossbow_goods_" .. tostring(i))
        quadMap[WEAPON.spear][i] = envQuads.getQuad("spear_goods_" .. tostring(i))
        quadMap[WEAPON.pike][i] = envQuads.getQuad("pike_goods_" .. tostring(i))
        quadMap[WEAPON.mace][i] = envQuads.getQuad("mace_goods_" .. tostring(i))
        quadMap[WEAPON.sword][i] = envQuads.getQuad("sword_goods_" .. tostring(i))
        quadMap[WEAPON.leatherArmor][i] = envQuads.getQuad("leather_goods_" .. tostring(i))
        quadMap[WEAPON.shield][i] = envQuads.getQuad("shield_goods_" .. tostring(i))
    end
else
    for i = 1, 16 do
        quadMap[WEAPON.bow][#quadMap[WEAPON.bow] + 1] = tileQuads["bow_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.crossbow][#quadMap[WEAPON.crossbow] + 1] = tileQuads["crossbow_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.spear][#quadMap[WEAPON.spear] + 1] = tileQuads["spear_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.pike][#quadMap[WEAPON.pike] + 1] = tileQuads["pike_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.mace][#quadMap[WEAPON.mace] + 1] = tileQuads["mace_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.sword][#quadMap[WEAPON.sword] + 1] = tileQuads["sword_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.leatherArmor][#quadMap[WEAPON.leatherArmor] + 1] =
            tileQuads["leather_goods (" .. tostring(i) .. ")"]
        quadMap[WEAPON.shield][#quadMap[WEAPON.shield] + 1] = tileQuads["shield_goods (" .. tostring(i) .. ")"]
    end
end

local goodsOffsetY = useQuaterniusWeapons and {
    [WEAPON.bow] = -8,
    [WEAPON.crossbow] = -8,
    [WEAPON.spear] = -8,
    [WEAPON.pike] = -8,
    [WEAPON.mace] = -8,
    [WEAPON.sword] = -8,
    [WEAPON.leatherArmor] = -8,
    [WEAPON.shield] = -8,
} or {
    [WEAPON.bow] = -58 - 11,
    [WEAPON.crossbow] = -54 - 11,
    [WEAPON.spear] = -83,
    [WEAPON.pike] = -79 - 11,
    [WEAPON.mace] = -67 - 11,
    [WEAPON.sword] = -66 - 11,
    [WEAPON.leatherArmor] = -52 - 11,
    [WEAPON.shield] = -48 - 11,
}

local maxQuantity = {
    [WEAPON.bow] = 16,
    [WEAPON.crossbow] = 16,
    [WEAPON.spear] = 16,
    [WEAPON.pike] = 16,
    [WEAPON.mace] = 16,
    [WEAPON.sword] = 16,
    [WEAPON.leatherArmor] = 16,
    [WEAPON.shield] = 16,
}

local ArmouryAlias = _G.class("ArmouryAlias", Structure)
ArmouryAlias.static.IS_ALIAS = true
function ArmouryAlias:initialize(tile, gx, gy, parent, offsetY, offsetX, serializeParent)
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
    self:render()
end

function ArmouryAlias:serialize()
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

function ArmouryAlias.static:deserialize(data)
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

local Armoury = _G.class("Armoury", Structure)
Armoury:include(StoragePileMixin)

Armoury.static.WIDTH = 4
Armoury.static.LENGTH = 4
Armoury.static.HEIGHT = 18
Armoury.static.ALIAS_NAME = "ArmouryAlias"
Armoury.static.DESTRUCTIBLE = true
Armoury.static.STORAGE_PILE_CONFIG = {
    pileField = "weaponpile",
    globalController = function()
        return _G.weaponpile
    end,
    globalItemsKey = "weapons",
    stateCountKey = "weapons",
    stateNotFullKey = "notFullArmoury",
    maxQuantity = maxQuantity,
    quadMap = quadMap,
    offsetY = goodsOffsetY,
    requireGlobalList = false,
    registerGlobalOnLoad = false,
    onStore = function(self)
        _G.playSfx(self, armouryFx["weapons"])
    end,
    onUpdateVisual = function(self, _, induced)
        if not induced then
            self:enterHover(true)
        end
    end
}

function Armoury:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Armoury")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 200
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY
    for tile = 1, tiles do
        local hsl = ArmouryAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = ArmouryAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self,
            -self.offsetY + 8 * tile, 16)
        hsl.tileKey = tiles + 1 + tile
    end

    self:initStoragePiles(4)
    if useQuaterniusWeapons then
        self.weaponpile[1].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, 0, 0, true)
        self.weaponpile[2].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 1, self, 0, 0, true)
        self.weaponpile[3].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 3, self, 0, 0, true)
        self.weaponpile[4].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 3, self, 0, 0, true)
    else
        self.weaponpile[1].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, 0, -8 - 6, true)
        self.weaponpile[2].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 1, self, 3, -8 - 6 - 3, true)
        self.weaponpile[3].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 3, self, 0, -8 - 6, true)
        self.weaponpile[4].id = ArmouryAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 3, self, 3, -8 - 6 - 3, true)
    end

    table.insert(_G.weaponpile.nodeList, {
        gx = self.gx + 4,
        gy = self.gy + 4
    })
    table.insert(_G.weaponpile.nodeList, {
        gx = self.gx - 1,
        gy = self.gy + 4
    })
    table.insert(_G.weaponpile.nodeList, {
        gx = self.gx + 4,
        gy = self.gy - 1
    })
    table.insert(_G.weaponpile.nodeList, {
        gx = self.gx - 1,
        gy = self.gy - 1
    })

    _G.weaponpile.list[(#_G.weaponpile.list or 0) + 1] = self

    for xx = 0, Armoury.static.WIDTH - 1 do
        for yy = 0, Armoury.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                ArmouryAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end

    self:applyBuildingHeightMap()
end

function Armoury:destroy()
    _G.arrayRemove(_G.weaponpile.nodeList, function(_, i)
        local pile = _G.weaponpile.nodeList[i]
        return not (pile.gx == self.gx + 4 and pile.gy == self.gy + 4)
            and not (pile.gx == self.gx - 1 and pile.gy == self.gy + 4)
            and not (pile.gx == self.gx + 4 and pile.gy == self.gy - 1)
            and not (pile.gx == self.gx - 1 and pile.gy == self.gy - 1)
    end)
    _G.arrayRemove(_G.weaponpile.list, function(_, i)
        local armoury = _G.weaponpile.list[i]
        return armoury ~= self
    end)
    for i = 1, #self.weaponpile do
        local pile = self.weaponpile[i]
        if pile.type then
            _G.state.weapons[pile.type] = _G.state.weapons[pile.type] - pile.quantity
            if pile.quantity < maxQuantity[pile.type] then
                _G.state.notFullArmoury[pile.type] = _G.state.notFullArmoury[pile.type] - 1
            end
            if pile.quantity > 0 then
                self:removePileFromGlobalList(pile, pile.type)
            end
        end
    end
    Structure.destroy(self)
end

function Armoury:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("armoury")
end

function Armoury:hideWeaponPiles()
    self:hideStoragePiles()
end

function Armoury:showWeaponPiles()
    self:showStoragePiles()
end

function Armoury:updateWeaponPile(index, induced)
    self:updateStoragePile(index, induced)
end

function Armoury:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    self:applyBuildingHeightMap()
end

function Armoury:serialize()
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

function Armoury.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj:deserializeStoragePiles(data.stPileRaw)
    for idx, pile in ipairs(obj.weaponpile) do
        if pile.quantity > 0 then
            obj:updateWeaponPile(idx)
        end
    end
    if useQuaternius then
        obj.offsetY = structOffY
    end
    obj.tile = quadArray[tiles + 1]
    Structure.render(obj)
    return obj
end

function Armoury:enterHover(induced)
    local armories = _G.BuildingManager:getPlayerBuildings(Armoury)
    for _, v in pairs(armories) do
        if not induced then
            v.hover = true
        end
        for tile = 1, tiles do
            local alias = _G.objectFromClassAtGlobal(v.gx, v.gy + (tiles - tile + 1), ArmouryAlias)
            if not alias then return end
            alias.tile = quadArray[tile]
            alias.tileKey = tile
            alias:render()
        end

        for tile = 1, tiles do
            local alias = _G.objectFromClassAtGlobal(v.gx + tile, v.gy, ArmouryAlias)
            if not alias then return end
            alias.tile = quadArray[tiles + 1 + tile]
            alias.tileKey = tiles + 1 + tile
            alias:render()
        end
        v.tile = quadArray[tiles + 1]
        v:render()
        v:showWeaponPiles()
    end
end

function Armoury:exitHover(induced)
    local armories = _G.BuildingManager:getPlayerBuildings(Armoury)
    for _, v in pairs(armories) do
        if induced then
            if v.hover then return end
        end
        v.hover = false
        for tile = 1, tilesExt do
            local alias = _G.objectFromClassAtGlobal(v.gx, v.gy + (tilesExt - tile + 1), ArmouryAlias)
            if alias then
                alias.tile = quadArrayExt[tile]
                alias.tileKey = tile
                alias:render()
            end
        end

        for tile = 1, tilesExt do
            local alias = _G.objectFromClassAtGlobal(v.gx + tile, v.gy, ArmouryAlias)
            if alias then
                alias.tile = quadArrayExt[tilesExt + 1 + tile]
                alias.tileKey = tilesExt + 1 + tile
                alias:render()
            end
        end
        v.tile = quadArrayExt[tilesExt + 1]
        v:render()
        v:hideWeaponPiles()
    end
end

return Armoury
