local VariantRegistry = require("objects.Economy.VariantRegistry")
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")

local FeudalLevyController = {}

local MAX_FULFILLED_HISTORY = 20
FeudalLevyController.MAX_FULFILLED_HISTORY = MAX_FULFILLED_HISTORY

local levies = {}
local nextId = 1
local overduePenalty = 0

local function pruneFulfilledHistory()
    local fulfilledCount = 0
    for i = 1, #levies do
        if levies[i].status == "fulfilled" then
            fulfilledCount = fulfilledCount + 1
        end
    end
    if fulfilledCount <= MAX_FULFILLED_HISTORY then
        return
    end
    local toDrop = fulfilledCount - MAX_FULFILLED_HISTORY
    local kept = {}
    for i = 1, #levies do
        local entry = levies[i]
        if entry.status == "fulfilled" and toDrop > 0 then
            toDrop = toDrop - 1
        else
            kept[#kept + 1] = entry
        end
    end
    levies = kept
end

local function isFinitePositive(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

local function isFiniteNonNegative(n)
    return type(n) == "number" and n == n and n >= 0 and n ~= math.huge
end

local VALID_STATUSES = {
    pending = true,
    fulfilled = true,
    overdue = true,
}

function FeudalLevyController.reset()
    levies = {}
    nextId = 1
    overduePenalty = 0
end

---Schedules a feudal levy / royal obligation payable in gold or a ledger variant.
---@param spec table { label, gold, variantId, amount, monthsDue, penalty }
---@return table|nil, string?
function FeudalLevyController.scheduleLevy(spec)
    if type(spec) ~= "table" then
        return nil, "invalid_spec"
    end
    local gold = spec.gold ~= nil and spec.gold or 0
    local variantId = spec.variantId
    local amount = spec.amount ~= nil and spec.amount or 0
    local monthsDue = spec.monthsDue ~= nil and spec.monthsDue or 3
    local penalty = spec.penalty ~= nil and spec.penalty or 2
    if not isFiniteNonNegative(gold) or not isFiniteNonNegative(amount) or (gold == 0 and amount == 0) then
        return nil, "invalid_obligation"
    end
    if not isFiniteNonNegative(penalty) then
        return nil, "invalid_penalty"
    end
    if variantId == nil and amount > 0 then
        return nil, "invalid_variant_obligation"
    end
    if variantId ~= nil then
        if not VariantRegistry.hasVariant(variantId) or not isFinitePositive(amount) then
            return nil, "invalid_variant_obligation"
        end
    end
    if not isFinitePositive(monthsDue) then
        return nil, "invalid_due"
    end

    local levy = {
        id = nextId,
        label = type(spec.label) == "string" and spec.label ~= "" and spec.label
            or EconomyText.format("levies.defaultLabel", "Royal Levy #%d", nextId),
        gold = gold,
        variantId = variantId,
        amount = amount,
        monthsRemaining = math.floor(monthsDue),
        penalty = penalty,
        status = "pending", -- "pending" | "fulfilled" | "overdue"
    }
    nextId = nextId + 1
    levies[#levies + 1] = levy
    pruneFulfilledHistory()
    return levy
end

---@return table[]
function FeudalLevyController.getActiveLevies()
    local result = {}
    for _, l in ipairs(levies) do
        if l.status == "pending" or l.status == "overdue" then
            result[#result + 1] = {
                id = l.id,
                label = l.label,
                gold = l.gold,
                variantId = l.variantId,
                amount = l.amount,
                monthsRemaining = l.monthsRemaining,
                penalty = l.penalty,
                status = l.status,
            }
        end
    end
    return result
end

---@return number
function FeudalLevyController.getOverduePenalty()
    return overduePenalty
end

---Atomically fulfills a levy by ID (validates gold and ledger balance before mutating).
---@param levyId number
---@param state? table optional state override with `gold`
---@param ledger? table optional LedgerController override
---@param opts? table optional EconomySync options
---@return boolean, string?
function FeudalLevyController.fulfillLevy(levyId, state, ledger, opts)
    local targetState = state or _G.state
    local targetLedger = ledger or _G.LedgerController
    if not targetState then
        return false, "missing_context"
    end

    local found = nil
    for _, l in ipairs(levies) do
        if l.id == levyId then
            found = l
            break
        end
    end
    if not found then
        return false, "unknown_levy"
    end
    if found.status == "fulfilled" then
        return false, "already_fulfilled"
    end

    local currentGold = targetState.gold or 0
    if found.gold > 0 and currentGold < found.gold then
        return false, "insufficient_gold"
    end
    if found.variantId and found.amount > 0 then
        if not targetLedger then
            return false, "missing_context"
        end
        if targetLedger:getBalance(found.variantId) < found.amount then
            return false, "insufficient_balance"
        end
    end

    -- Commit
    if found.variantId and found.amount > 0 then
        local ok, err = targetLedger:withdraw(found.variantId, found.amount)
        if not ok then
            return false, err
        end
        EconomySync.applyLevyWithdrawPhysical(found.variantId, found.amount, targetState, opts)
    end
    if found.gold > 0 then
        targetState.gold = currentGold - found.gold
    end
    if found.status == "overdue" then
        overduePenalty = math.max(0, overduePenalty - (found.penalty or 0))
    end
    found.status = "fulfilled"
    pruneFulfilledHistory()
    EconomySync.refreshActionBarSafe(targetState)
    return true
end

---Advances all active levies by one month, marking newly expired levies as overdue.
---@return table[] newly overdue levies
function FeudalLevyController.tickMonth()
    local newlyOverdue = {}
    for _, l in ipairs(levies) do
        if l.status == "pending" then
            l.monthsRemaining = l.monthsRemaining - 1
            if l.monthsRemaining <= 0 then
                l.monthsRemaining = 0
                l.status = "overdue"
                overduePenalty = overduePenalty + (l.penalty or 0)
                newlyOverdue[#newlyOverdue + 1] = l
            end
        end
    end
    return newlyOverdue
end

---@return table
function FeudalLevyController.serialize()
    local copy = {}
    for i, l in ipairs(levies) do
        copy[i] = {
            id = l.id,
            label = l.label,
            gold = l.gold,
            variantId = l.variantId,
            amount = l.amount,
            monthsRemaining = l.monthsRemaining,
            penalty = l.penalty,
            status = l.status,
        }
    end
    return {
        version = 1,
        nextId = nextId,
        overduePenalty = overduePenalty,
        levies = copy,
    }
end

---@param data table|nil
function FeudalLevyController.deserialize(data)
    FeudalLevyController.reset()
    if type(data) ~= "table" then
        return
    end
    local maxSeenId = 0
    local computedPenalty = 0
    if type(data.levies) == "table" then
        for _, l in ipairs(data.levies) do
            if type(l) == "table" and isFinitePositive(l.id) then
                local lid = math.floor(l.id)
                local status = VALID_STATUSES[l.status] and l.status or "pending"
                local pen = isFiniteNonNegative(l.penalty) and l.penalty or 2
                local entry = {
                    id = lid,
                    label = type(l.label) == "string" and l.label
                        or EconomyText.format("levies.defaultLabel", "Royal Levy #%d", lid),
                    gold = isFiniteNonNegative(l.gold) and l.gold or 0,
                    variantId = (type(l.variantId) == "string" and VariantRegistry.hasVariant(l.variantId))
                        and l.variantId or nil,
                    amount = isFiniteNonNegative(l.amount) and l.amount or 0,
                    monthsRemaining = isFiniteNonNegative(l.monthsRemaining)
                        and math.floor(l.monthsRemaining) or 0,
                    penalty = pen,
                    status = status,
                }
                levies[#levies + 1] = entry
                if lid > maxSeenId then
                    maxSeenId = lid
                end
                if status == "overdue" then
                    computedPenalty = computedPenalty + pen
                end
            end
        end
    end
    local savedNext = isFinitePositive(data.nextId) and math.floor(data.nextId) or 1
    nextId = math.max(savedNext, maxSeenId + 1)
    overduePenalty = computedPenalty
    pruneFulfilledHistory()
end

FeudalLevyController.reset()

return FeudalLevyController
