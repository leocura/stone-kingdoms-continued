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

local FACTION_COLORS = {
    [Factions.NEUTRAL] = { 0.78, 0.74, 0.62, 1 },
    [Factions.PLAYER] = { 0.16, 0.42, 0.88, 1 },
    [Factions.ENEMY] = { 0.82, 0.16, 0.16, 1 },
}

local FACTION_NAMES = {
    [Factions.NEUTRAL] = "Neutral",
    [Factions.PLAYER] = "Player",
    [Factions.ENEMY] = "Enemy",
}

function Factions.getDefaultPalette(faction)
    return DEFAULT_PALETTES[faction] or 1
end

function Factions.getColor(faction)
    local c = FACTION_COLORS[faction] or FACTION_COLORS[Factions.NEUTRAL]
    return { c[1], c[2], c[3], c[4] }
end

function Factions.getName(faction)
    return FACTION_NAMES[faction] or "Unknown"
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
