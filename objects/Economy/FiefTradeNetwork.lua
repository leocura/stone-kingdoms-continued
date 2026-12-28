local VariantRegistry = require("objects.Economy.VariantRegistry")
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")

local FiefTradeNetwork = {}

local DEFAULT_FIEFS = {
    {
        id = "vale_do_trigo",
        name = "Vale do Trigo",
        specialty = "grain",
        demand = { "ale", "stone" },
        stock = {
            rye = 60,
            barley = 45,
            fine_wheat = 25,
            small_ale = 5,
        },
        priceModifier = 1.0,
    },
    {
        id = "abadia_dourada",
        name = "Abadia Dourada",
        specialty = "ale",
        demand = { "grain", "bread" },
        stock = {
            strong_ale = 30,
            small_ale = 40,
            white_bread = 20,
            rye = 10,
        },
        priceModifier = 1.05,
    },
    {
        id = "porto_cinza",
        name = "Porto Cinza",
        specialty = "stone",
        demand = { "timber", "bread", "ale" },
        stock = {
            fieldstone = 50,
            ashlar_stone = 25,
            oak_timber = 30,
            pine_timber = 40,
        },
        priceModifier = 1.1,
    },
}

local fiefs = {}
local fiefOrder = {}
local tradeHistory = {}
local maxHistory = 32

local function isFinitePositive(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

local function cloneStock(src)
    local copy = {}
    if type(src) == "table" then
        for k, v in pairs(src) do
            if type(k) == "string" and VariantRegistry.hasVariant(k) and isFinitePositive(v) then
                copy[k] = v
            end
        end
    end
    return copy
end

local function isCategoryInList(category, list)
    if type(list) ~= "table" then
        return false
    end
    for _, item in ipairs(list) do
        if item == category then
            return true
        end
    end
    return false
end

---Resets trade network to the built-in off-map fiefs.
function FiefTradeNetwork.reset()
    fiefs = {}
    fiefOrder = {}
    tradeHistory = {}
    for _, def in ipairs(DEFAULT_FIEFS) do
        fiefOrder[#fiefOrder + 1] = def.id
        fiefs[def.id] = {
            id = def.id,
            name = def.name,
            specialty = def.specialty,
            demand = { unpack(def.demand or {}) },
            stock = cloneStock(def.stock),
            priceModifier = def.priceModifier or 1.0,
        }
    end
end

local function copyFiefView(f)
    return {
        id = f.id,
        name = EconomyText.fiefName(f.id),
        specialty = f.specialty,
        demand = { unpack(f.demand or {}) },
        stock = cloneStock(f.stock),
        priceModifier = f.priceModifier,
    }
end

---@return table[]
function FiefTradeNetwork.getAllFiefs()
    local result = {}
    for _, id in ipairs(fiefOrder) do
        local f = fiefs[id]
        if f then
            result[#result + 1] = copyFiefView(f)
        end
    end
    return result
end

---@param fiefId string
---@return table?
function FiefTradeNetwork.getFief(fiefId)
    local f = fiefs[fiefId]
    if not f then
        return nil
    end
    return copyFiefView(f)
end

---Computes the dynamic unit price for buying or selling a variant at a fief.
---@param fiefId string
---@param variantId string
---@param side string "buy" | "sell"
---@return number|nil, string?
function FiefTradeNetwork.getUnitPrice(fiefId, variantId, side)
    local f = fiefs[fiefId]
    if not f then
        return nil, "unknown_fief"
    end
    local def = VariantRegistry.getVariant(variantId)
    if not def then
        return nil, "unknown_variant"
    end
    if side ~= "buy" and side ~= "sell" then
        return nil, "invalid_side"
    end

    local base = math.max(1, def.baseValue or 1)
    local category = def.category
    local supplyStock = f.stock[variantId] or 0

    local mult = f.priceModifier or 1.0
    local isDemanded = isCategoryInList(category, f.demand)
    if side == "buy" then
        if category == f.specialty then
            mult = mult * 0.85
        elseif isDemanded then
            mult = mult * 1.25
        end
        if supplyStock < 10 then
            mult = mult * 1.2
        elseif supplyStock > 40 and not isDemanded then
            mult = mult * 0.9
        end
        return math.max(1, math.floor((base * mult) + 0.5))
    end

    -- sell side (always strictly below buy price when buy > 1 to prevent same-fief arbitrage)
    if isDemanded then
        mult = mult * 1.15
    elseif category == f.specialty then
        mult = mult * 0.70
    else
        mult = mult * 0.85
    end
    local sellPrice = math.max(1, math.floor((base * mult) + 0.5))
    local buyPrice = FiefTradeNetwork.getUnitPrice(fiefId, variantId, "buy")
    if buyPrice and buyPrice > 1 and sellPrice >= buyPrice then
        sellPrice = buyPrice - 1
    end
    return sellPrice
end

---Executes an atomic trade order between the player (gold + ledger + physical storage) and an off-map fief.
---All prerequisites (fief, variant, stock, gold, ledger balance, capacity, physical storage) are validated before mutation.
---@param fiefId string
---@param variantId string
---@param side string "buy" | "sell"
---@param quantity number
---@param state? table optional state override with `gold`
---@param ledger? table optional LedgerController override
---@param opts? table optional EconomySync options
---@return boolean, table|string
function FiefTradeNetwork.executeOrder(fiefId, variantId, side, quantity, state, ledger, opts)
    local targetState = state or _G.state
    local targetLedger = ledger or _G.LedgerController
    if not targetState or not targetLedger then
        return false, "missing_context"
    end
    if not isFinitePositive(quantity) then
        return false, "invalid_amount"
    end
    local qty = math.floor(quantity)
    if qty <= 0 then
        return false, "invalid_amount"
    end

    local f = fiefs[fiefId]
    if not f then
        return false, "unknown_fief"
    end
    if not VariantRegistry.hasVariant(variantId) then
        return false, "unknown_variant"
    end

    local unitPrice, priceErr = FiefTradeNetwork.getUnitPrice(fiefId, variantId, side)
    if not unitPrice then
        return false, priceErr
    end
    local totalPrice = unitPrice * qty
    local currentGold = targetState.gold or 0

    if side == "buy" then
        local fiefStock = f.stock[variantId] or 0
        if fiefStock < qty then
            return false, "insufficient_fief_stock"
        end
        if currentGold < totalPrice then
            return false, "insufficient_gold"
        end
        local cat = VariantRegistry.getCategory(variantId)
        local cap = targetLedger:getCategoryCapacity(cat)
        if cap ~= nil and (targetLedger:getCategoryTotal(cat) + qty) > (cap + 1e-9) then
            return false, "capacity_exceeded"
        end

        local physOk, physErr = EconomySync.applyFiefBuyPhysical(variantId, qty, targetState, opts)
        if not physOk then
            return false, physErr
        end

        local ok, err = targetLedger:deposit(variantId, qty)
        if not ok then
            EconomySync.applyFiefSellPhysical(variantId, qty, targetState, opts)
            return false, err
        end
        targetState.gold = currentGold - totalPrice
        f.stock[variantId] = (fiefStock - qty) > 0 and (fiefStock - qty) or nil
    else
        if targetLedger:getBalance(variantId) < qty then
            return false, "insufficient_balance"
        end
        local ok, err = targetLedger:withdraw(variantId, qty)
        if not ok then
            return false, err
        end
        EconomySync.applyFiefSellPhysical(variantId, qty, targetState, opts)
        targetState.gold = currentGold + totalPrice
        f.stock[variantId] = (f.stock[variantId] or 0) + qty
    end

    local receipt = {
        fiefId = fiefId,
        variantId = variantId,
        side = side,
        quantity = qty,
        unitPrice = unitPrice,
        totalPrice = totalPrice,
    }
    tradeHistory[#tradeHistory + 1] = receipt
    if #tradeHistory > maxHistory then
        table.remove(tradeHistory, 1)
    end
    EconomySync.refreshActionBarSafe(targetState)
    return true, receipt
end

---Slowly restocks depleted goods back toward baseline stock once per month.
function FiefTradeNetwork.tickMonth()
    for _, def in ipairs(DEFAULT_FIEFS) do
        local f = fiefs[def.id]
        if f then
            for variantId, baseQty in pairs(def.stock) do
                local current = f.stock[variantId] or 0
                if current < baseQty then
                    local add = math.min(baseQty - current, math.max(1, math.floor(baseQty * 0.1)))
                    f.stock[variantId] = current + add
                end
            end
        end
    end
end

---@return table[]
function FiefTradeNetwork.getHistory()
    local copy = {}
    for i, item in ipairs(tradeHistory) do
        copy[i] = {
            fiefId = item.fiefId,
            variantId = item.variantId,
            side = item.side,
            quantity = item.quantity,
            unitPrice = item.unitPrice,
            totalPrice = item.totalPrice,
        }
    end
    return copy
end

---@return table
function FiefTradeNetwork.serialize()
    local fiefsCopy = {}
    for _, id in ipairs(fiefOrder) do
        local f = fiefs[id]
        if f then
            fiefsCopy[id] = {
                stock = cloneStock(f.stock),
                priceModifier = f.priceModifier or 1.0,
            }
        end
    end
    return {
        version = 1,
        fiefs = fiefsCopy,
        history = FiefTradeNetwork.getHistory(),
    }
end

---@param data table|nil
function FiefTradeNetwork.deserialize(data)
    FiefTradeNetwork.reset()
    if type(data) ~= "table" then
        return
    end
    if type(data.fiefs) == "table" then
        for id, saved in pairs(data.fiefs) do
            if fiefs[id] and type(saved) == "table" then
                if type(saved.stock) == "table" then
                    fiefs[id].stock = cloneStock(saved.stock)
                end
                if isFinitePositive(saved.priceModifier) then
                    fiefs[id].priceModifier = saved.priceModifier
                end
            end
        end
    end
    if type(data.history) == "table" then
        tradeHistory = {}
        for _, item in ipairs(data.history) do
            if type(item) == "table"
                and type(item.fiefId) == "string"
                and type(item.variantId) == "string"
                and (item.side == "buy" or item.side == "sell")
                and isFinitePositive(item.quantity)
                and isFinitePositive(item.unitPrice)
                and isFinitePositive(item.totalPrice) then
                tradeHistory[#tradeHistory + 1] = {
                    fiefId = item.fiefId,
                    variantId = item.variantId,
                    side = item.side,
                    quantity = item.quantity,
                    unitPrice = item.unitPrice,
                    totalPrice = item.totalPrice,
                }
                if #tradeHistory > maxHistory then
                    table.remove(tradeHistory, 1)
                end
            end
        end
    end
end

FiefTradeNetwork.reset()

return FiefTradeNetwork
