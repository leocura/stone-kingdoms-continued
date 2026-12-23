local Events = require "objects.Enums.Events"
local Resources = require "objects.Enums.Resources"
local StockpileController = _G.class("StockpileController")

local stockpileFx = {
    ["wood"] = { _G.fx["plank1"], _G.fx["plank2"], _G.fx["plank3"] },
    ['hop'] = { _G.fx["stckhops1"] },
    ["stone"] = { _G.fx["stckstone1"] },
    ["iron"] = { _G.fx["stckiron2"] },
    ["tar"] = { _G.fx["stckpitch2"] },
    ["flour"] = { _G.fx["stckfood1"] },
    ["ale"] = { _G.fx["stckale1"] },
    ["wheat"] = { _G.fx["stckwheat1"] }
}

function StockpileController:initialize()
    self.list = {}
    self.resources = {
        ["wood"] = {},
        ['hop'] = {},
        ["stone"] = {},
        ["iron"] = {},
        ["tar"] = {},
        ["flour"] = {},
        ["ale"] = {},
        ["wheat"] = {}
    }
    self.nodeList = {}
end

---Stores one or more units of a resource in available stockpiles.
---@param resource string name of the resource.
---@param amount? number amount of resource to store (defaults to 1).
---@return boolean true if all units were stored (or amount <= 0); false if storage filled before completing.
function StockpileController:store(resource, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    for _ = 1, amount do
        local stored = false
        if _G.state.notFullStockpiles[resource] < 1 then
            for _, v in ipairs(self.list) do
                if v:store(resource) then
                    if stockpileFx[resource] then
                        _G.playSfx(v, stockpileFx[resource], true)
                    end
                    _G.bus.emit(Events.OnResourceStore, Resources[resource])
                    stored = true
                    break
                end
            end
        else
            local pile = self.resources[resource][#self.resources[resource]]
            if pile and pile.id.parent:store(resource) then
                if stockpileFx[resource] then
                    _G.playSfx(pile.id, stockpileFx[resource], true)
                end
                _G.bus.emit(Events.OnResourceStore, Resources[resource])
                stored = true
            end
        end
        if not stored then
            return false
        end
    end
    return true
end

---Atomically takes one or more units of a resource from stockpiles.
---@param resource string name of the resource.
---@param amount? number amount of resource to take (defaults to 1).
---@return boolean true if all units were taken (or amount <= 0); false with no side effects if insufficient stock.
function StockpileController:take(resource, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    if (_G.state.resources[resource] or 0) < amount then
        return false
    end
    local resTable = self.resources[resource]
    if not resTable or next(resTable) == nil then
        return false
    end
    local pileAvailable = 0
    local hasQuantities = false
    for idx = 1, #resTable do
        local pile = resTable[idx]
        if pile and type(pile.quantity) == "number" then
            hasQuantities = true
            pileAvailable = pileAvailable + pile.quantity
        end
    end
    if hasQuantities and pileAvailable < amount then
        return false
    end
    for _ = 1, amount do
        if not resTable or next(resTable) == nil then
            return false
        end
        resTable[#resTable].id.parent:take(resource, resTable[#resTable])
        _G.bus.emit(Events.OnResourceTake, Resources[resource])
    end
    return true
end

function StockpileController:serialize()
    local data = {
        dummy = true
    }
    return data
end

function StockpileController:deserialize(_)
end

return StockpileController:new()
