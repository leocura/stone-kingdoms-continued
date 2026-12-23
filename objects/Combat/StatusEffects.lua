-- Shared combat status effect ticker (poison, future burning/slow).
-- Called from Soldier:update(dt) so status effects such as diseased_cow poison
-- deal damage over time and expire cleanly.

local StatusEffects = {}

local POISON_TICK_INTERVAL = 1.0
StatusEffects.POISON_TICK_INTERVAL = POISON_TICK_INTERVAL

---Advances active status effects on a unit by dt seconds.
---@param unit table
---@param dt number
---@return number totalDamageDealt
function StatusEffects.tick(unit, dt)
    if not unit or unit.isDead or unit.toBeDeleted then
        return 0
    end
    if type(dt) ~= "number" or dt <= 0 then
        return 0
    end

    local totalDealt = 0

    if unit.poisoned and (unit.poisonTimer or 0) > 0 then
        local step = math.min(dt, unit.poisonTimer)
        unit.poisonTimer = math.max(0, unit.poisonTimer - dt)
        unit.poisonTickAccum = (unit.poisonTickAccum or 0) + step

        local dps = unit.poisonDps or 4
        while unit.poisonTickAccum >= POISON_TICK_INTERVAL do
            unit.poisonTickAccum = unit.poisonTickAccum - POISON_TICK_INTERVAL
            if unit.takeDamage and not unit.isDead and not unit.toBeDeleted then
                local dmg = math.max(1, math.floor(dps * POISON_TICK_INTERVAL + 0.5))
                local dealt = unit:takeDamage(dmg, unit.poisonSource)
                totalDealt = totalDealt + (type(dealt) == "number" and dealt or dmg)
            end
        end

        if unit.poisonTimer <= 0 then
            if unit.poisonTickAccum > 0 and unit.takeDamage and not unit.isDead and not unit.toBeDeleted then
                local dmg = math.max(1, math.floor(dps * unit.poisonTickAccum + 0.5))
                if dmg > 0 then
                    local dealt = unit:takeDamage(dmg, unit.poisonSource)
                    totalDealt = totalDealt + (type(dealt) == "number" and dealt or dmg)
                end
            end
            unit.poisoned = false
            unit.poisonTimer = 0
            unit.poisonDps = 0
            unit.poisonTickAccum = 0
            unit.poisonSource = nil
        end
    elseif unit.poisoned and (unit.poisonTimer or 0) <= 0 then
        unit.poisoned = false
        unit.poisonTimer = 0
        unit.poisonDps = 0
        unit.poisonTickAccum = 0
        unit.poisonSource = nil
    end

    return totalDealt
end

---Persists active status-effect fields onto a serialized unit table.
---@param unit table
---@param data table
function StatusEffects.serialize(unit, data)
    if not unit or not data then
        return
    end
    if unit.poisoned and (unit.poisonTimer or 0) > 0 then
        data.poisoned = true
        data.poisonTimer = unit.poisonTimer
        data.poisonDps = unit.poisonDps or 4
        data.poisonTickAccum = unit.poisonTickAccum or 0
        if type(unit.poisonSource) == "table" and unit.poisonSource.id
            and _G.state and _G.state.serializeObject then
            local ok, ref = pcall(_G.state.serializeObject, _G.state, unit.poisonSource)
            data.poisonSource = ok and ref or nil
        elseif type(unit.poisonSource) == "string" or type(unit.poisonSource) == "number" then
            data.poisonSource = unit.poisonSource
        else
            data.poisonSource = nil
        end
    else
        data.poisoned = false
        data.poisonTimer = 0
        data.poisonDps = 0
        data.poisonTickAccum = 0
        data.poisonSource = nil
    end
end

---Restores active status-effect fields from a serialized unit table.
---@param unit table
---@param data table
function StatusEffects.deserialize(unit, data)
    if not unit then
        return
    end
    if data and data.poisoned and type(data.poisonTimer) == "number" and data.poisonTimer > 0 then
        unit.poisoned = true
        unit.poisonTimer = data.poisonTimer
        unit.poisonDps = (type(data.poisonDps) == "number" and data.poisonDps >= 0) and data.poisonDps or 4
        unit.poisonTickAccum = (type(data.poisonTickAccum) == "number" and data.poisonTickAccum >= 0)
            and data.poisonTickAccum or 0
        if type(data.poisonSource) == "table" and (data.poisonSource._ref or data.poisonSource.id)
            and _G.state and _G.state.dereferenceObject then
            local ok, src = pcall(_G.state.dereferenceObject, _G.state, data.poisonSource)
            unit.poisonSource = ok and src or nil
        elseif type(data.poisonSource) == "string" or type(data.poisonSource) == "number" then
            unit.poisonSource = data.poisonSource
        else
            unit.poisonSource = nil
        end
    else
        unit.poisoned = false
        unit.poisonTimer = 0
        unit.poisonDps = 0
        unit.poisonTickAccum = 0
        unit.poisonSource = nil
    end
end

return StatusEffects
