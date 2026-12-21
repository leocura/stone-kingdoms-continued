local VariantRegistry = require("objects.Economy.VariantRegistry")

local FeudalLevyController = {}

local levies = {}
local nextId = 1
local overduePenalty = 0

local function isFinitePositive(n)
    return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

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
    local gold = spec.gold or 0
    local variantId = spec.variantId
    local amount = spec.amount or 0
    local monthsDue = spec.monthsDue or 3
    if gold < 0 or amount < 0 or (gold == 0 and amount == 0) then
        return nil, "invalid_obligation"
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
        label = type(spec.label) == "string" and spec.label ~= "" and spec.label or ("Royal Levy #" .. nextId),
        gold = gold,
        variantId = variantId,
        amount = amount,
        monthsRemaining = math.floor(monthsDue),
        penalty = type(spec.penalty) == "number" and spec.penalty or 2,
        status = "pending", -- "pending" | "fulfilled" | "overdue"
    }
    nextId = nextId + 1
    levies[#levies + 1] = levy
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
---@return boolean, string?
function FeudalLevyController.fulfillLevy(levyId, state, ledger)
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
    end
    if found.gold > 0 then
        targetState.gold = currentGold - found.gold
    end
    if found.status == "overdue" then
        overduePenalty = math.max(0, overduePenalty - (found.penalty or 0))
    end
    found.status = "fulfilled"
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
    if type(data.nextId) == "number" and data.nextId >= 1 then
        nextId = math.floor(data.nextId)
    end
    if type(data.overduePenalty) == "number" and data.overduePenalty >= 0 then
        overduePenalty = data.overduePenalty
    end
    if type(data.levies) == "table" then
        for _, l in ipairs(data.levies) do
            if type(l) == "table" and type(l.id) == "number" then
                levies[#levies + 1] = {
                    id = l.id,
                    label = type(l.label) == "string" and l.label or ("Royal Levy #" .. l.id),
                    gold = type(l.gold) == "number" and l.gold or 0,
                    variantId = l.variantId,
                    amount = type(l.amount) == "number" and l.amount or 0,
                    monthsRemaining = type(l.monthsRemaining) == "number" and l.monthsRemaining or 0,
                    penalty = type(l.penalty) == "number" and l.penalty or 2,
                    status = l.status or "pending",
                }
            end
        end
    end
end

FeudalLevyController.reset()

return FeudalLevyController
