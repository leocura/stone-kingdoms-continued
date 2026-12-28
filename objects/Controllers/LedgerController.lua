local VariantRegistry = require("objects.Economy.VariantRegistry")

local LedgerController = _G.class("LedgerController")

local function isFinitePositive(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

local FLOAT_EPSILON = 1e-9

local VALID_CONSUME_STRATEGIES = {
    highest_spoilage = true,
    lowest_value = true,
    highest_morale = true,
}

local function isFiniteNonNegative(n)
    return type(n) == "number" and n == n and n >= 0 and n ~= math.huge
end

local function cleanBalance(n)
    if n <= FLOAT_EPSILON then
        return nil
    end
    return n
end

local function normalizeEntries(entries)
    if type(entries) ~= "table" then
        return nil, "invalid_entries"
    end
    local aggregated = {}
    local order = {}
    local count = 0
    local hasNumericKeys = false
    local hasStringKeys = false

    for k in pairs(entries) do
        if type(k) == "number" then
            hasNumericKeys = true
        elseif type(k) == "string" then
            hasStringKeys = true
        else
            return nil, "invalid_entry"
        end
    end
    if hasNumericKeys and hasStringKeys then
        return nil, "mixed_entries"
    end

    -- Support either array of { variant = id, amount = n } or map { [id] = n }
    if hasNumericKeys then
        for i = 1, #entries do
            local entry = entries[i]
            if type(entry) ~= "table" or type(entry.variant) ~= "string" then
                return nil, "invalid_entry"
            end
            if not VariantRegistry.hasVariant(entry.variant) then
                return nil, "unknown_variant"
            end
            if not isFinitePositive(entry.amount) then
                return nil, "invalid_amount"
            end
            if not aggregated[entry.variant] then
                order[#order + 1] = entry.variant
                aggregated[entry.variant] = 0
            end
            local nextSum = aggregated[entry.variant] + entry.amount
            if not isFinitePositive(nextSum) then
                return nil, "amount_overflow"
            end
            aggregated[entry.variant] = nextSum
            count = count + 1
        end
    else
        for variantId, amount in pairs(entries) do
            if type(variantId) ~= "string" or not VariantRegistry.hasVariant(variantId) then
                return nil, "unknown_variant"
            end
            if not isFinitePositive(amount) then
                return nil, "invalid_amount"
            end
            order[#order + 1] = variantId
            aggregated[variantId] = amount
            count = count + 1
        end
    end

    if count == 0 then
        return nil, "empty_entries"
    end
    return aggregated, nil, order
end

function LedgerController:initialize()
    self.balances = {}
    self.capacities = {}
    self.totalDeposited = {}
    self.totalWithdrawn = {}
    self.totalSpoiled = {}
    self._balanceListeners = {}
    self._spoilagePhysicalAccum = {}
end

function LedgerController:registerBalanceListener(fn)
    if type(fn) == "function" then
        self._balanceListeners[#self._balanceListeners + 1] = fn
    end
end

function LedgerController:unregisterBalanceListener(fn)
    if type(self._balanceListeners) ~= "table" then
        return false
    end
    for i = #self._balanceListeners, 1, -1 do
        if self._balanceListeners[i] == fn then
            table.remove(self._balanceListeners, i)
            return true
        end
    end
    return false
end

function LedgerController:notifyBalanceChange(category, variantId, delta, reason)
    if type(self._balanceListeners) ~= "table" then
        return
    end
    for _, fn in ipairs(self._balanceListeners) do
        pcall(fn, category, variantId, delta, reason)
    end
end

---Recalculates ledger category capacities from physical Stockpile and Granary counts.
function LedgerController:recalculateCapacities(stockpileList, granaryList)
    local spList = stockpileList or (_G.stockpile and _G.stockpile.list) or {}
    local grList = granaryList or (_G.foodpile and _G.foodpile.list) or {}
    local spCap = #spList * 4 * 36
    local grCap = #grList * 4 * 64
    self:setCategoryCapacity("grain", spCap)
    self:setCategoryCapacity("flour", spCap)
    self:setCategoryCapacity("ale", spCap)
    self:setCategoryCapacity("timber", spCap)
    self:setCategoryCapacity("stone", spCap)
    self:setCategoryCapacity("bread", grCap)
    self:setCategoryCapacity("meat", grCap)
    self:setCategoryCapacity("apples", grCap)
    self:setCategoryCapacity("cheese", grCap)
end

---Shrinks physical granary/stockpile visuals to stay synced when ledger goods spoil.
function LedgerController:syncPhysicalSpoilage(spoiledMap)
    if type(spoiledMap) ~= "table" then
        return 0
    end
    local totalRemoved = 0
    for variantId, spoiledAmt in pairs(spoiledMap) do
        local def = VariantRegistry.getVariant(variantId)
        if def and def.physicalResource and type(spoiledAmt) == "number" and spoiledAmt > 0 then
            local key = def.physicalResource
            local acc = (self._spoilagePhysicalAccum[key] or 0) + spoiledAmt
            local whole = math.floor(acc + FLOAT_EPSILON)
            local taken = 0
            if whole > 0 then
                local isFood = def.category == "bread" or def.category == "meat"
                    or def.category == "apples" or def.category == "cheese"
                    or key == "bread" or key == "meat" or key == "apples" or key == "cheese"
                if isFood then
                    if _G.foodpile and _G.foodpile.take and _G.state and _G.state.food then
                        local avail = math.max(0, _G.state.food[key] or 0)
                        local toTake = math.min(whole, avail)
                        if toTake > 0 and _G.foodpile:take(key, toTake) then
                            taken = toTake
                        end
                    end
                elseif _G.stockpile and _G.stockpile.take and _G.state and _G.state.resources then
                    local avail = math.max(0, _G.state.resources[key] or 0)
                    local toTake = math.min(whole, avail)
                    if toTake > 0 and _G.stockpile:take(key, toTake) then
                        taken = toTake
                    end
                end
            end
            self._spoilagePhysicalAccum[key] = math.max(0, acc - taken)
            totalRemoved = totalRemoved + taken
        end
    end
    return totalRemoved
end

function LedgerController:clear()
    self:initialize()
end

---@param variantId string
---@return number
function LedgerController:getBalance(variantId)
    if type(variantId) ~= "string" then
        return 0
    end
    return self.balances[variantId] or 0
end

---@param category string
---@return number
function LedgerController:getCategoryTotal(category)
    local total = 0
    local list = VariantRegistry.getVariantsByCategory(category)
    for _, def in ipairs(list) do
        total = total + (self.balances[def.id] or 0)
    end
    return total
end

---@param category string
---@return table<string, number>
function LedgerController:getCategoryBreakdown(category)
    local breakdown = {}
    local list = VariantRegistry.getVariantsByCategory(category)
    for _, def in ipairs(list) do
        local qty = self.balances[def.id] or 0
        if qty > 0 then
            breakdown[def.id] = qty
        end
    end
    return breakdown
end

---@param category string
---@param limit number|nil nil removes the capacity cap
---@return boolean, string?
function LedgerController:setCategoryCapacity(category, limit)
    if type(category) ~= "string" or category == "" then
        return false, "invalid_category"
    end
    if limit == nil then
        self.capacities[category] = nil
        return true
    end
    if not isFiniteNonNegative(limit) then
        return false, "invalid_capacity"
    end
    self.capacities[category] = limit
    return true
end

---@param category string
---@return number|nil
function LedgerController:getCategoryCapacity(category)
    return self.capacities[category]
end

---@param category string
---@return number
function LedgerController:getRemainingCapacity(category)
    local cap = self.capacities[category]
    if cap == nil then
        return math.huge
    end
    local remaining = cap - self:getCategoryTotal(category)
    if remaining < 0 then
        return 0
    end
    return remaining
end

---Atomically validates and deposits a single variant quantity.
---@param variantId string
---@param amount number
---@return boolean, string?
function LedgerController:deposit(variantId, amount)
    if type(variantId) ~= "string" or not VariantRegistry.hasVariant(variantId) then
        return false, "unknown_variant"
    end
    if not isFinitePositive(amount) then
        return false, "invalid_amount"
    end
    local nextBalance = (self.balances[variantId] or 0) + amount
    if not isFinitePositive(nextBalance) then
        return false, "amount_overflow"
    end
    local category = VariantRegistry.getCategory(variantId)
    local cap = self.capacities[category]
    if cap ~= nil and (self:getCategoryTotal(category) + amount) > (cap + FLOAT_EPSILON) then
        return false, "capacity_exceeded"
    end

    self.balances[variantId] = nextBalance
    self.totalDeposited[variantId] = (self.totalDeposited[variantId] or 0) + amount
    self:notifyBalanceChange(category, variantId, amount, "deposit")
    return true
end

---Atomically validates and withdraws a single variant quantity.
---@param variantId string
---@param amount number
---@return boolean, string?
function LedgerController:withdraw(variantId, amount)
    if type(variantId) ~= "string" or not VariantRegistry.hasVariant(variantId) then
        return false, "unknown_variant"
    end
    if not isFinitePositive(amount) then
        return false, "invalid_amount"
    end
    local current = self.balances[variantId] or 0
    if current < amount then
        return false, "insufficient_balance"
    end

    self.balances[variantId] = cleanBalance(current - amount)
    self.totalWithdrawn[variantId] = (self.totalWithdrawn[variantId] or 0) + amount
    self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, -amount, "withdraw")
    return true
end

---Atomically deposits multiple variants. All entries and category caps are validated before mutation.
---@param entries table
---@return boolean, string?
function LedgerController:depositBatch(entries)
    local aggregated, err, order = normalizeEntries(entries)
    if not aggregated then
        return false, err
    end

    -- Pre-validate aggregate category capacities
    local categoryDeltas = {}
    for _, variantId in ipairs(order) do
        local cat = VariantRegistry.getCategory(variantId)
        categoryDeltas[cat] = (categoryDeltas[cat] or 0) + aggregated[variantId]
    end
    for _, variantId in ipairs(order) do
        local nextBal = (self.balances[variantId] or 0) + aggregated[variantId]
        if not isFinitePositive(nextBal) then
            return false, "amount_overflow"
        end
    end
    for cat, delta in pairs(categoryDeltas) do
        local cap = self.capacities[cat]
        if cap ~= nil and (self:getCategoryTotal(cat) + delta) > (cap + FLOAT_EPSILON) then
            return false, "capacity_exceeded"
        end
    end

    -- Commit
    for _, variantId in ipairs(order) do
        local amount = aggregated[variantId]
        self.balances[variantId] = (self.balances[variantId] or 0) + amount
        self.totalDeposited[variantId] = (self.totalDeposited[variantId] or 0) + amount
        self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, amount, "deposit_batch")
    end
    return true
end

---Atomically withdraws multiple variants. All balances are validated before mutation.
---@param entries table
---@return boolean, string?
function LedgerController:withdrawBatch(entries, reason)
    local aggregated, err, order = normalizeEntries(entries)
    if not aggregated then
        return false, err
    end

    -- Pre-validate balances
    for _, variantId in ipairs(order) do
        if (self.balances[variantId] or 0) < aggregated[variantId] then
            return false, "insufficient_balance"
        end
    end

    local notifyReason = reason or "withdraw_batch"
    -- Commit
    for _, variantId in ipairs(order) do
        local amount = aggregated[variantId]
        self.balances[variantId] = cleanBalance((self.balances[variantId] or 0) - amount)
        self.totalWithdrawn[variantId] = (self.totalWithdrawn[variantId] or 0) + amount
        self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, -amount, notifyReason)
    end
    return true
end

---Atomically converts input variants into output variants (e.g., grain -> flour -> bread).
---Validates all input balances and net output category capacities before mutating any state.
---@param inputs table
---@param outputs table
---@return boolean, string?
function LedgerController:convert(inputs, outputs)
    local inAgg, inErr, inOrder = normalizeEntries(inputs)
    if not inAgg then
        return false, inErr
    end
    local outAgg, outErr, outOrder = normalizeEntries(outputs)
    if not outAgg then
        return false, outErr
    end

    -- Validate all input balances
    local categoryNetDelta = {}
    for _, variantId in ipairs(inOrder) do
        local qty = inAgg[variantId]
        if (self.balances[variantId] or 0) < qty then
            return false, "insufficient_balance"
        end
        local cat = VariantRegistry.getCategory(variantId)
        categoryNetDelta[cat] = (categoryNetDelta[cat] or 0) - qty
    end

    -- Validate net output category capacities
    for _, variantId in ipairs(outOrder) do
        local qty = outAgg[variantId]
        local cat = VariantRegistry.getCategory(variantId)
        categoryNetDelta[cat] = (categoryNetDelta[cat] or 0) + qty
    end
    for _, variantId in ipairs(outOrder) do
        local nextBal = (self.balances[variantId] or 0) + outAgg[variantId]
        if not isFinitePositive(nextBal) then
            return false, "amount_overflow"
        end
    end
    for cat, netDelta in pairs(categoryNetDelta) do
        local cap = self.capacities[cat]
        if cap ~= nil and netDelta > 0 and (self:getCategoryTotal(cat) + netDelta) > (cap + FLOAT_EPSILON) then
            return false, "capacity_exceeded"
        end
    end

    -- Commit deductions then additions
    for _, variantId in ipairs(inOrder) do
        local qty = inAgg[variantId]
        self.balances[variantId] = cleanBalance((self.balances[variantId] or 0) - qty)
        self.totalWithdrawn[variantId] = (self.totalWithdrawn[variantId] or 0) + qty
        self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, -qty, "convert_in")
    end
    for _, variantId in ipairs(outOrder) do
        local qty = outAgg[variantId]
        self.balances[variantId] = (self.balances[variantId] or 0) + qty
        self.totalDeposited[variantId] = (self.totalDeposited[variantId] or 0) + qty
        self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, qty, "convert_out")
    end
    return true
end

---Atomically consumes `amount` units across variants in `category` according to `strategy`.
---Strategies: "highest_spoilage" (default), "lowest_value", "highest_morale".
---@param category string
---@param amount number
---@param strategy? string
---@return boolean, table|string, table?
function LedgerController:consumeCategory(category, amount, strategy)
    if type(category) ~= "string" or category == "" then
        return false, "invalid_category"
    end
    if not isFinitePositive(amount) then
        return false, "invalid_amount"
    end

    local candidates = {}
    local totalAvailable = 0
    for _, def in ipairs(VariantRegistry.getVariantsByCategory(category)) do
        local qty = self.balances[def.id] or 0
        if qty > 0 then
            candidates[#candidates + 1] = {
                id = def.id,
                qty = qty,
                spoilageRate = def.spoilageRate or 0,
                baseValue = def.baseValue or 0,
                morale = def.morale or 0,
            }
            totalAvailable = totalAvailable + qty
        end
    end

    if totalAvailable < amount then
        return false, "insufficient_balance"
    end

    local mode = strategy or "highest_spoilage"
    if not VALID_CONSUME_STRATEGIES[mode] then
        return false, "invalid_strategy"
    end
    table.sort(candidates, function(a, b)
        if mode == "lowest_value" then
            if a.baseValue ~= b.baseValue then
                return a.baseValue < b.baseValue
            end
        elseif mode == "highest_morale" then
            if a.morale ~= b.morale then
                return a.morale > b.morale
            end
        else
            if a.spoilageRate ~= b.spoilageRate then
                return a.spoilageRate > b.spoilageRate
            end
        end
        return a.id < b.id
    end)

    local remaining = amount
    local consumed = {}
    for _, item in ipairs(candidates) do
        if remaining <= 0 then
            break
        end
        local take = math.min(item.qty, remaining)
        if take > 0 then
            consumed[item.id] = take
            remaining = remaining - take
        end
    end

    local ok, err = self:withdrawBatch(consumed, "consume")
    if not ok then
        return false, err
    end
    return true, consumed, VariantRegistry.aggregateModifiers(consumed)
end

---Applies deterministic spoilage across all perishable variants in the ledger.
---@param elapsedFraction number|nil defaults to 1.0 (one spoilage cycle, e.g. one month)
---@param spoilageMultiplier number|nil seasonal/environmental multiplier (defaults to 1.0)
---@return table<string, number>, number map of { [variantId] = lostAmount }, totalLost
function LedgerController:applySpoilage(elapsedFraction, spoilageMultiplier)
    local fraction = elapsedFraction ~= nil and elapsedFraction or 1.0
    local mult = spoilageMultiplier ~= nil and spoilageMultiplier or 1.0
    if not isFinitePositive(fraction) or not isFinitePositive(mult) then
        return {}, 0
    end

    local losses = {}
    local totalLost = 0
    local toUpdate = {}
    for variantId, qty in pairs(self.balances) do
        local def = VariantRegistry.getVariant(variantId)
        local rate = def and def.spoilageRate or 0
        if qty > 0 and rate > 0 then
            local effectiveRate = rate * fraction * mult
            if effectiveRate > 1.0 then
                effectiveRate = 1.0
            end
            local lost = qty * effectiveRate
            if lost > FLOAT_EPSILON then
                if lost >= qty then
                    lost = qty
                end
                toUpdate[variantId] = lost
            end
        end
    end

    for variantId, lost in pairs(toUpdate) do
        local current = self.balances[variantId] or 0
        self.balances[variantId] = cleanBalance(current - lost)
        self.totalSpoiled[variantId] = (self.totalSpoiled[variantId] or 0) + lost
        losses[variantId] = lost
        totalLost = totalLost + lost
        self:notifyBalanceChange(VariantRegistry.getCategory(variantId), variantId, -lost, "spoilage")
    end
    return losses, totalLost
end

---@param category string
---@return table
function LedgerController:getCategoryModifiers(category)
    return VariantRegistry.aggregateModifiers(self:getCategoryBreakdown(category))
end

---@return table
function LedgerController:getAllModifiers()
    return VariantRegistry.aggregateModifiers(self.balances)
end

---@return table
function LedgerController:serialize()
    local balancesCopy = {}
    for k, v in pairs(self.balances) do
        if VariantRegistry.hasVariant(k) and isFinitePositive(v) then
            balancesCopy[k] = v
        end
    end
    local capacitiesCopy = {}
    for k, v in pairs(self.capacities) do
        if type(k) == "string" and isFiniteNonNegative(v) then
            capacitiesCopy[k] = v
        end
    end
    local depositedCopy = {}
    for k, v in pairs(self.totalDeposited) do
        if VariantRegistry.hasVariant(k) and isFinitePositive(v) then
            depositedCopy[k] = v
        end
    end
    local withdrawnCopy = {}
    for k, v in pairs(self.totalWithdrawn) do
        if VariantRegistry.hasVariant(k) and isFinitePositive(v) then
            withdrawnCopy[k] = v
        end
    end
    local spoiledCopy = {}
    for k, v in pairs(self.totalSpoiled or {}) do
        if VariantRegistry.hasVariant(k) and isFinitePositive(v) then
            spoiledCopy[k] = v
        end
    end
    return {
        version = 1,
        balances = balancesCopy,
        capacities = capacitiesCopy,
        totalDeposited = depositedCopy,
        totalWithdrawn = withdrawnCopy,
        totalSpoiled = spoiledCopy,
    }
end

---Safely restores ledger state; defaults cleanly to empty ledger for legacy saves (data == nil).
---@param data table|nil
function LedgerController:deserialize(data)
    self:initialize()
    if type(data) ~= "table" then
        return
    end
    if type(data.balances) == "table" then
        for k, v in pairs(data.balances) do
            if type(k) == "string" and VariantRegistry.hasVariant(k) and isFinitePositive(v) then
                self.balances[k] = v
            end
        end
    end
    if type(data.capacities) == "table" then
        for k, v in pairs(data.capacities) do
            if type(k) == "string" and k ~= "" and isFiniteNonNegative(v) then
                self.capacities[k] = v
            end
        end
    end
    if type(data.totalDeposited) == "table" then
        for k, v in pairs(data.totalDeposited) do
            if type(k) == "string" and VariantRegistry.hasVariant(k) and isFinitePositive(v) then
                self.totalDeposited[k] = v
            end
        end
    end
    if type(data.totalWithdrawn) == "table" then
        for k, v in pairs(data.totalWithdrawn) do
            if type(k) == "string" and VariantRegistry.hasVariant(k) and isFinitePositive(v) then
                self.totalWithdrawn[k] = v
            end
        end
    end
    if type(data.totalSpoiled) == "table" then
        for k, v in pairs(data.totalSpoiled) do
            if type(k) == "string" and VariantRegistry.hasVariant(k) and isFinitePositive(v) then
                self.totalSpoiled[k] = v
            end
        end
    end
end

return LedgerController:new()
