---@enum Faction
local Factions = {
    NEUTRAL = 0,
    PLAYER = 1,
    ENEMY = 2,
}

local DEFAULT_PALETTES = {
    [Factions.NEUTRAL] = 1,
    [Factions.PLAYER] = 2,
    [Factions.ENEMY] = 3,
}

function Factions.getDefaultPalette(faction)
    return DEFAULT_PALETTES[faction] or 1
end

function Factions.isAlive(unit)
    if not unit then
        return false
    end
    if unit.toBeDeleted or unit.isDead or unit.state == "Dying" then
        return false
    end
    return (unit.health or 0) > 0
end

function Factions.isHostile(unitA, unitB)
    if not Factions.isAlive(unitA) or not Factions.isAlive(unitB) then
        return false
    end
    local factionA = unitA.faction
    local factionB = unitB.faction
    if not factionA or not factionB then
        return false
    end
    if factionA == Factions.NEUTRAL or factionB == Factions.NEUTRAL then
        return false
    end
    return factionA ~= factionB
end

return Factions
