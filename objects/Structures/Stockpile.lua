local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")
local StoragePileMixin = require("objects.Mixins.StoragePileMixin")
local actionBar = require("states.ui.ActionBar")
local SID = require("objects.Controllers.LanguageController").lines

local useQuaternius = envQuads.getQuad("stockpile") ~= nil
local tiles, quadArray
local structOffY = -12
if useQuaternius then
    tiles, quadArray = _G.indexBuildingQuads("stockpile", true, 2, envQuads.getRegistry())
    structOffY = envQuads.getStructureOffsetY("stockpile", 5)
else
    tiles, quadArray = _G.indexBuildingQuads("stockpile")
    local lastQuad = quadArray[#quadArray]
    local vx, vy, vw, vh = lastQuad:getViewport()
    -- fix rendering issue
    local newQuad = love.graphics.newQuad(vx, vy, vw - 2, vh, _G.imageW, _G.imageH)
    quadArray[#quadArray] = newQuad
end

local useQuaterniusPiles = envQuads.getQuad("wood_stockpile_1") ~= nil
local quadMap = {
    ["wood"] = {},
    ["hop"] = {},
    ["stone"] = {},
    ["iron"] = {},
    ["tar"] = {},
    ["flour"] = {},
    ["ale"] = {},
    ["wheat"] = {}
}

if useQuaterniusPiles then
    for i = 1, 48 do
        quadMap["wood"][i] = envQuads.getQuad("wood_stockpile_" .. tostring(i))
        quadMap["stone"][i] = envQuads.getQuad("stone_stockpile_" .. tostring(i))
        quadMap["iron"][i] = envQuads.getQuad("iron_stockpile_" .. tostring(i))
    end
    for i = 1, 32 do
        quadMap["wheat"][i] = envQuads.getQuad("wheat_stockpile_" .. tostring(i))
        quadMap["flour"][i] = envQuads.getQuad("flour_stockpile_" .. tostring(i))
    end
    for i = 1, 16 do
        quadMap["tar"][i] = envQuads.getQuad("pitch_stockpile_" .. tostring(i))
        quadMap["ale"][i] = envQuads.getQuad("kegs_stockpile_" .. tostring(i))
        quadMap["hop"][i] = envQuads.getQuad("hops_stockpile_" .. tostring(i))
    end
else
    for i = 1, 48 do
        quadMap["wood"][#quadMap["wood"] + 1] = tileQuads["wood_stockpile (" .. tostring(i) .. ")"]
        quadMap["stone"][#quadMap["stone"] + 1] = tileQuads["stone_stockpile (" .. tostring(i) .. ")"]
        quadMap["iron"][#quadMap["iron"] + 1] = tileQuads["iron_stockpile (" .. tostring(i) .. ")"]
    end

    for i = 1, 32 do
        quadMap["wheat"][#quadMap["wheat"] + 1] = tileQuads["wheat_stockpile (" .. tostring(i) .. ")"]
        quadMap["flour"][#quadMap["flour"] + 1] = tileQuads["flour_stockpile (" .. tostring(i) .. ")"]
    end

    for i = 1, 16 do
        quadMap["tar"][#quadMap["tar"] + 1] = tileQuads["pitch_stockpile (" .. tostring(i) .. ")"]
        quadMap["ale"][#quadMap["ale"] + 1] = tileQuads["kegs_stockpile (" .. tostring(i) .. ")"]
        quadMap["hop"][#quadMap["hop"] + 1] = tileQuads["hops_stockpile (" .. tostring(i) .. ")"]
    end
end

local pileOffsetY = useQuaterniusPiles and {
    ["wood"] = -10,
    ["stone"] = -10,
    ["wheat"] = -10,
    ["iron"] = -10,
    ["flour"] = -10,
    ["tar"] = -10,
    ["ale"] = -10,
    ["hop"] = -10,
} or {
    ["wood"] = { -2, -2, -2, -4, -4,
        -4, -4, -5, -5, -5,
        -5, -7, -7, -7, -7,
        -10, -10, -10, -10, -11,
        -11, -11, -11, -13, -13,
        -13, -13, -15, -15, -15,
        -15, -17, -17, -17, -17,
        -20, -20, -20, -20, -21,
        -21, -21, -21, -23, -23,
        -23, -23, -25
    },
    ["stone"] = { -9 + 3, -9 + 3, -9 + 3, -9 + 3, -9 + 3,
        -9 + 3, -9 + 3, -9 + 3, -9 + 3, -18 + 3,
        -18 + 3, -18 + 3, -18 + 3, -18 + 3, -18 + 3,
        -18 + 3, -18 + 3, -18 + 3, -26 + 3, -26 + 3,
        -26 + 3, -26 + 3, -26 + 3, -26 + 3, -26 + 3,
        -26 + 3, -26 + 3, -35 + 3, -35 + 3, -35 + 3,
        -35 + 3, -35 + 3, -35 + 3, -35 + 3, -35 + 3,
        -35 + 3, -43 + 3, -43 + 3, -43 + 3, -43 + 3,
        -43 + 3, -43 + 3, -43 + 3, -43 + 3, -47 + 3,
        -47 + 3, -47 + 3, -47 + 3
    },
    ["wheat"] = { -14 + 4, -14 + 4, -14 + 4, -14 + 4, -17 + 3,
        -17 + 3, -17 + 3, -19 + 3, -19 + 3, -19 + 3,
        -19 + 3, -19 + 3, -19 + 3, -19 + 3, -19 + 3,
        -19 + 3, -28 + 3, -28 + 3, -28 + 3, -28 + 3,
        -31 + 3, -31 + 3, -31 + 3, -31 + 3, -31 + 3,
        -31 + 3, -31 + 3, -31 + 3, -33 + 3, -33 + 3,
        -35 + 3, -35 + 3
    },
    ["iron"] = { -5 + 2, -5 + 2, -5 + 2, -5 + 2, -5 + 2,
        -5 + 2, -5 + 2, -5 + 2, -5 + 2, -5 + 2,
        -5 + 2, -5 + 2, -10 + 2, -10 + 2, -10 + 2,
        -10 + 2, -10 + 2, -10 + 2, -10 + 2, -10 + 2,
        -10 + 2, -10 + 2, -10 + 2, -10 + 2, -15 + 2,
        -15 + 2, -15 + 2, -15 + 2, -15 + 2, -15 + 2,
        -15 + 2, -15 + 2, -15 + 2, -15 + 2, -15 + 2,
        -15 + 2, -19 + 2, -19 + 2, -19 + 2, -19 + 2,
        -19 + 2, -19 + 2, -19 + 2, -19 + 2, -19 + 2,
        -19 + 2, -19 + 2, -19 + 2
    },
    ["flour"] = { -2, -2, -2, -2, -2,
        -2, -2, -3, -3, -3,
        -3, -3, -3, -3, -6,
        -6, -6, -6, -6, -6,
        -6, -6, -9, -13, -13,
        -13, -13, -13, -13, -13,
        -14, -15
    },
    ["tar"] = { -12 + 4, -12 + 4, -12 + 4, -12 + 4, -12 + 4,
        -12 + 4, -12 + 4, -12 + 4, -12 + 4, -17 + 4,
        -17 + 4, -17 + 4, -17 + 4, -19 + 4, -22 + 4,
        -29 + 4
    },
    ["ale"] = { -16 + 4, -16 + 4, -16 + 4, -16 + 4, -16 + 4,
        -16 + 4, -16 + 4, -16 + 4, -16 + 4, -20 + 4,
        -20 + 4, -20 + 4, -20 + 4, -21 + 4, -30 + 4,
        -30 + 4
    },
    ["hop"] = { -11 + 4, -11 + 4, -11 + 4, -11 + 4, -11 + 4,
        -11 + 4, -11 + 4, -11 + 4, -11 + 4, -14 + 4,
        -14 + 4, -14 + 4, -14 + 4, -14 + 4, -20 + 4,
        -20 + 4
    }
}

local maxQuantity = {
    ["wood"] = 48,
    ["stone"] = 48,
    ["wheat"] = 32,
    ["iron"] = 48,
    ["flour"] = 32,
    ["hop"] = 16,
    ["tar"] = 16,
    ["ale"] = 16
}

local StockpileAlias = _G.class("StockpileAlias", Structure)
StockpileAlias.static.IS_ALIAS = true
function StockpileAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    self.parent = parent
    Structure.initialize(self, gx, gy, "Stockpile alias")
    self.tile = tile
    self.baseOffsetY = offsetY or 0
    self.additionalOffsetY = 0
    self.offsetX = offsetX or 0
    self.offsetY = self.additionalOffsetY - self.baseOffsetY
    Structure.render(self)
end

function StockpileAlias:render()
    Structure.render(self)
end

function StockpileAlias:serialize()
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
    return data
end

function StockpileAlias.static:deserialize(data)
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
    return obj
end

local Stockpile = _G.class("Stockpile", Structure)
Stockpile:include(StoragePileMixin)

Stockpile.static.WIDTH = 5
Stockpile.static.LENGTH = 5
Stockpile.static.HEIGHT = 12
Stockpile.static.DESTRUCTIBLE = false
Stockpile.static.HOVERTEXT = SID.objects.hoverText.stockpile
Stockpile.static.STORAGE_PILE_CONFIG = {
    pileField = "stockpile",
    globalController = function()
        return _G.stockpile
    end,
    globalItemsKey = "resources",
    stateCountKey = "resources",
    stateNotFullKey = "notFullStockpiles",
    maxQuantity = maxQuantity,
    quadMap = quadMap,
    offsetY = pileOffsetY,
    requireGlobalList = true,
    registerGlobalOnLoad = true,
    onUpdateVisual = function()
        if actionBar and actionBar.updateStockpileResourcesCount then
            actionBar:updateStockpileResourcesCount()
        end
    end
}

function Stockpile:initialize(gx, gy, type)
    type = type or "Stockpile"
    Structure.initialize(self, gx, gy, type)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    _G.state.map:setWalkable(self.gx + 1, self.gy, 1)
    _G.state.map:setWalkable(self.gx + 1, self.gy + 1, 1)
    _G.state.map:setWalkable(self.gx, self.gy + 1, 1)

    _G.state.map:setWalkable(self.gx + 3, self.gy, 1)
    _G.state.map:setWalkable(self.gx + 3 + 1, self.gy, 1)
    _G.state.map:setWalkable(self.gx + 3 + 1, self.gy + 1, 1)
    _G.state.map:setWalkable(self.gx + 3, self.gy + 1, 1)

    _G.state.map:setWalkable(self.gx + 3, self.gy + 3, 1)
    _G.state.map:setWalkable(self.gx + 3 + 1, self.gy + 3, 1)
    _G.state.map:setWalkable(self.gx + 3 + 1, self.gy + 3 + 1, 1)
    _G.state.map:setWalkable(self.gx + 3, self.gy + 3 + 1, 1)

    _G.state.map:setWalkable(self.gx, self.gy + 3, 1)
    _G.state.map:setWalkable(self.gx + 1, self.gy + 3, 1)
    _G.state.map:setWalkable(self.gx + 1, self.gy + 3 + 1, 1)
    _G.state.map:setWalkable(self.gx, self.gy + 3 + 1, 1)
    self.health = 1000
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY

    self.aliases = {
        StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 4 - 1, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 4 - 1, self.gy + 4, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 1, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 3, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 3, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 1, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 2, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 2, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 3, self.gy + 2, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 2, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 3, self),
        StockpileAlias:new(tileQuads["empty"], self.gx + 2, self.gy + 4, self),
    }
    for tile = 1, tiles do
        local stp = StockpileAlias:new(
            quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self, -self.offsetY + 8 * (tiles - tile + 1), nil)
        stp.tileKey = tile
        self.aliases[#self.aliases + 1] = stp
    end

    for tile = 1, tiles do
        local stp = StockpileAlias:new(
            quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, -self.offsetY + 8 * tile, 16)
        stp.tileKey = tiles + 1 + tile
        self.aliases[#self.aliases + 1] = stp
    end

    for xx = -1, 5 do
        for yy = -1, 5 do
            if xx ~= -1 and yy ~= -1 and xx ~= 5 and yy ~= 5 then
                local ccx, ccy, xxx, yyy = _G.getLocalCoordinatesFromGlobal(self.gx + xx, self.gy + yy)
                _G.state.map.buildingheightmap[ccx][ccy][xxx][yyy] = self.class.static.HEIGHT
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.none)
            else
                _G.terrainSetTileAt(self.gx + xx, self.gy + yy, _G.terrainBiome.dirt)
            end
        end
    end
    for tileX = 0, tiles do
        for tileY = 0, tiles do
            _G.state.map:setHeight(self.gx + tileX, self.gy + tileY, 10)
        end
    end

    self:initStoragePiles(4)
    if useQuaterniusPiles then
        self.stockpile[1].id = StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, 0, 0)
        self.stockpile[2].id = StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 4, self, 0, 0)
        self.stockpile[3].id = StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 1, self, 0, 0)
        self.stockpile[4].id = StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 4, self, 0, 0)
    else
        self.stockpile[1].id = StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 1, self, 32 - 4, -16)
        self.stockpile[2].id = StockpileAlias:new(tileQuads["empty"], self.gx + 1, self.gy + 4, self, 32 - 4, -16)
        self.stockpile[3].id = StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 1, self, 32 - 4, -16)
        self.stockpile[4].id = StockpileAlias:new(tileQuads["empty"], self.gx + 4, self.gy + 4, self, 32 - 4, -16)
    end
    self:registerNode()

    _G.stockpile.list[(#_G.stockpile.list or 0) + 1] = self
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
    Structure.render(self)
end

function Stockpile:destroy()
    if _G.stockpile and type(_G.stockpile.list) == "table" then
        for i = #_G.stockpile.list, 1, -1 do
            if _G.stockpile.list[i] == self then
                table.remove(_G.stockpile.list, i)
            end
        end
    end
    if _G.stockpile and type(_G.stockpile.nodeList) == "table" then
        local nodeGX, nodeGY = self.gx + 2, self.gy + 2
        for i = #_G.stockpile.nodeList, 1, -1 do
            local node = _G.stockpile.nodeList[i]
            if node and node.gx == nodeGX and node.gy == nodeGY then
                table.remove(_G.stockpile.nodeList, i)
            end
        end
    end
    Structure.destroy(self)
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
end

function Stockpile:registerNode()
    local nodeGX, nodeGY = self.gx + 2, self.gy + 2
    for _, node in ipairs(_G.stockpile.nodeList) do
        if node.gx == nodeGX and node.gy == nodeGY then
            return false
        end
    end
    table.insert(_G.stockpile.nodeList, {
        gx = nodeGX,
        gy = nodeGY
    })
    return true
end

function Stockpile:onClick()
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:switchMode("stockpile")
end

function Stockpile:updateStockpile(index)
    self:updateStoragePile(index)
end

function Stockpile:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self:registerNode()
    self.health = data.health
    self.offsetX = data.offsetX
    self.offsetY = useQuaternius and structOffY or data.offsetY

    _G.stockpile.list[(#_G.stockpile.list or 0) + 1] = self

    self:deserializeStoragePiles(data.stPileRaw)
    data.stPileRaw = nil

    self.aliases = {}
    for i, v in ipairs(data.aliases) do
        self.aliases[i] = _G.state:dereferenceObject(v)
        self.aliases[i].parent = self
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
    for idx = 1, #self.stockpile do
        self:updateStockpile(idx)
    end
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
end

function Stockpile:serialize()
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
    data.aliases = {}
    for i, v in ipairs(self.aliases) do
        data.aliases[i] = _G.state:serializeObject(v)
    end
    return data
end

function Stockpile.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return Stockpile
