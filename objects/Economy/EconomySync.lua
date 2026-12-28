local VariantRegistry = require("objects.Economy.VariantRegistry")

local EconomySync = {}

local PHYSICAL_TO_CATEGORY = {
    wood = "timber",
    stone = "stone",
    wheat = "grain",
    flour = "flour",
    ale = "ale",
    bread = "bread",
    meat = "meat",
    apples = "apples",
    cheese = "cheese",
}

local FOOD_CATEGORIES = {
    bread = true,
    meat = true,
    apples = true,
    cheese = true,
}

EconomySync.PHYSICAL_TO_CATEGORY = PHYSICAL_TO_CATEGORY
EconomySync.FOOD_CATEGORIES = FOOD_CATEGORIES

local function isFinitePositive(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

local function isFiniteNonNegative(n)
    return type(n) == "number" and n == n and n >= 0 and n ~= math.huge
end

---Returns physical store binding metadata for a ledger variant, or nil if unmapped.
---@param variantId string
---@return table?
function EconomySync.getBindingForVariant(variantId)
    if type(variantId) ~= "string" then
        return nil
    end
    local def = VariantRegistry.getVariant(variantId)
    if not def or not def.physicalResource then
        return nil
    end
    local isFood = FOOD_CATEGORIES[def.category] == true
        or FOOD_CATEGORIES[def.physicalResource] == true
    if not isFood and not PHYSICAL_TO_CATEGORY[def.physicalResource] then
        return nil
    end
    return {
        variantId = variantId,
        category = def.category,
        resourceKey = def.physicalResource,
        storeKey = isFood and "foodpile" or "stockpile",
        stateKey = isFood and "food" or "resources",
    }
end

---Returns true only when `targetState` is the live global state with active physical storage
---buildings (`#store.list > 0`), or when explicitly forced via `opts.syncPhysical == true`.
---@param targetState table|nil
---@param binding table|nil
---@param opts table|nil
---@return boolean
function EconomySync.hasLivePhysicalStore(targetState, binding, opts)
    if type(binding) ~= "table" or not binding.storeKey then
        return false
    end
    if type(opts) == "table" and opts.syncPhysical == false then
        return false
    end
    local store = _G[binding.storeKey]
    if type(store) ~= "table" or type(store.store) ~= "function" or type(store.take) ~= "function" then
        return false
    end
    if type(opts) == "table" and opts.syncPhysical == true then
        return true
    end
    return targetState ~= nil
        and targetState == _G.state
        and type(store.list) == "table"
        and #store.list > 0
end

---Safely refreshes ActionBar gold and stockpile counters when operating on the live state.
---@param targetState table|nil
function EconomySync.refreshActionBarSafe(targetState)
    if targetState ~= nil and targetState ~= _G.state then
        return
    end
    local ab = package.loaded["states.ui.ActionBar"]
    if type(ab) ~= "table" then
        return
    end
    if type(ab.updateGoldCount) == "function" and _G.state and type(_G.state.gold) == "number" then
        pcall(ab.updateGoldCount, ab)
    end
    if type(ab.updateStockpileResourcesCount) == "function"
        and _G.state and type(_G.state.resources) == "table" then
        pcall(ab.updateStockpileResourcesCount, ab)
    end
end

---Maps a Classic Market buy into `LedgerController` using the category's default variant.
---No-ops cleanly for non-ledger goods (`iron`, `tar`, `hop`, weapons).
---@param goodKey string
---@param amount number
---@param ledger table|nil
---@return boolean, string?
function EconomySync.syncMarketBuy(goodKey, amount, ledger)
    local category = PHYSICAL_TO_CATEGORY[goodKey]
    if not category then
        return true
    end
    if not isFinitePositive(amount) then
        return false, "invalid_amount"
    end
    local targetLedger = ledger or _G.LedgerController
    if not targetLedger then
        return true
    end
    local defaultVariant = VariantRegistry.getDefaultVariant(category)
    if not defaultVariant then
        return false, "unknown_variant"
    end
    return targetLedger:deposit(defaultVariant, amount)
end

---Consumes sold Classic Market goods from `LedgerController` using `"lowest_value"` priority.
---Caps consumption to available ledger balance so legacy saves never deadlock.
---@param goodKey string
---@param amount number
---@param ledger table|nil
---@return boolean, table|string?, table?
function EconomySync.syncMarketSell(goodKey, amount, ledger)
    local category = PHYSICAL_TO_CATEGORY[goodKey]
    if not category then
        return true
    end
    if not isFinitePositive(amount) then
        return false, "invalid_amount"
    end
    local targetLedger = ledger or _G.LedgerController
    if not targetLedger then
        return true
    end
    local available = targetLedger:getCategoryTotal(category)
    local toConsume = math.min(amount, available)
    if toConsume <= 0 then
        return true
    end
    return targetLedger:consumeCategory(category, toConsume, "lowest_value")
end

---Atomically stores `qty` physical units into `foodpile`/`stockpile` when buying from a fief.
---If physical storage fills before reaching `qty`, rolls back stored units and returns `false, "storage_full"`.
---@param variantId string
---@param qty number
---@param targetState table|nil
---@param opts table|nil
---@return boolean, string?
function EconomySync.applyFiefBuyPhysical(variantId, qty, targetState, opts)
    local binding = EconomySync.getBindingForVariant(variantId)
    if not binding then
        return true
    end
    if not EconomySync.hasLivePhysicalStore(targetState, binding, opts) then
        return true
    end
    if not isFinitePositive(qty) then
        return false, "invalid_amount"
    end
    local count = math.floor(qty)
    if count <= 0 then
        return false, "invalid_amount"
    end

    local store = _G[binding.storeKey]
    local stored = 0
    for _ = 1, count do
        if store:store(binding.resourceKey) then
            stored = stored + 1
        else
            break
        end
    end
    if stored < count then
        if stored > 0 then
            store:take(binding.resourceKey, stored)
        end
        return false, "storage_full"
    end
    return true
end

local function withdrawPhysical(variantId, qty, targetState, opts)
    local binding = EconomySync.getBindingForVariant(variantId)
    if not binding then
        return true, 0
    end
    if not EconomySync.hasLivePhysicalStore(targetState, binding, opts) then
        return true, 0
    end
    if not isFinitePositive(qty) then
        return false, "invalid_amount"
    end
    local count = math.floor(qty)
    if count <= 0 then
        return true, 0
    end

    local store = _G[binding.storeKey]
    local bucket = (_G.state and type(_G.state[binding.stateKey]) == "table" and _G.state[binding.stateKey])
        or (targetState and targetState[binding.stateKey])
    local physicalAvail = (type(bucket) == "table" and tonumber(bucket[binding.resourceKey])) or 0
    local toTake = math.min(count, math.max(0, math.floor(physicalAvail)))
    if toTake <= 0 then
        return true, 0
    end
    if store:take(binding.resourceKey, toTake) then
        return true, toTake
    end
    local taken = 0
    for _ = 1, toTake do
        if store:take(binding.resourceKey, 1) then
            taken = taken + 1
        else
            break
        end
    end
    return true, taken
end

---Removes matching physical stock when selling variants to a neighboring fief.
---@param variantId string
---@param qty number
---@param targetState table|nil
---@param opts table|nil
---@return boolean, number|string?
function EconomySync.applyFiefSellPhysical(variantId, qty, targetState, opts)
    return withdrawPhysical(variantId, qty, targetState, opts)
end

---Removes matching physical stock when fulfilling a Crown levy.
---@param variantId string
---@param qty number
---@param targetState table|nil
---@param opts table|nil
---@return boolean, number|string?
function EconomySync.applyLevyWithdrawPhysical(variantId, qty, targetState, opts)
    return withdrawPhysical(variantId, qty, targetState, opts)
end

---Deducts construction `wood`/`stone` spend from `LedgerController` using `"lowest_value"`.
---@param resourceKey string
---@param amount number
---@param ledger table|nil
---@return boolean, table|string?, table?
function EconomySync.syncConstructionSpend(resourceKey, amount, ledger)
    if resourceKey ~= "wood" and resourceKey ~= "stone" then
        return true
    end
    local category = PHYSICAL_TO_CATEGORY[resourceKey]
    if not category then
        return true
    end
    if not isFiniteNonNegative(amount) then
        return false, "invalid_amount"
    end
    if amount <= 0 then
        return true
    end
    local targetLedger = ledger or _G.LedgerController
    if not targetLedger then
        return true
    end
    local available = targetLedger:getCategoryTotal(category)
    local toConsume = math.min(amount, available)
    if toConsume <= 0 then
        return true
    end
    return targetLedger:consumeCategory(category, toConsume, "lowest_value")
end

return EconomySync
