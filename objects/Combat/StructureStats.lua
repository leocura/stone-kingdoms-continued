-- Centralized combat & economy metadata for fortifications and structures.
-- Mirrors objects/Combat/UnitStats.lua so wall/gate/tower tiers are data-driven.

local StructureStats = {
    WoodenWall = {
        health = 100,
        armor = 1,
        tier = "wood",
        refundable = true,
    },
    WoodenGate = {
        health = 150,
        armor = 1,
        tier = "wood",
        refundable = true,
    },
    WoodenGateBig = {
        health = 200,
        armor = 2,
        tier = "wood",
        refundable = true,
    },
    WoodenTower = {
        health = 200,
        armor = 2,
        tier = "wood",
        refundable = true,
    },
    WoodenPerimeterTower = {
        health = 250,
        armor = 2,
        tier = "wood",
        refundable = true,
    },
    WoodenDefenseTower = {
        health = 300,
        armor = 3,
        tier = "wood",
        refundable = true,
    },
    StoneWall = {
        health = 400,
        armor = 4,
        tier = "stone",
        refundable = true,
    },
    PerimeterTower = {
        health = 500,
        armor = 5,
        tier = "stone",
        refundable = true,
    },
    StoneGate = {
        health = 600,
        armor = 5,
        tier = "stone",
        refundable = true,
    },
    StoneGateBig = {
        health = 700,
        armor = 6,
        tier = "stone",
        refundable = true,
    },
    DefenseTower = {
        health = 700,
        armor = 6,
        tier = "stone",
        refundable = true,
    },
    SquareTower = {
        health = 750,
        armor = 6,
        tier = "stone",
        refundable = true,
    },
    RoundTower = {
        health = 800,
        armor = 7,
        tier = "stone",
        refundable = true,
    },
    PitchDitch = {
        health = 50,
        armor = 0,
        tier = "trap",
        refundable = true,
        friendlyFire = true,
    },
    KillingPits = {
        health = 50,
        armor = 0,
        tier = "trap",
        refundable = true,
        friendlyFire = false,
    },
    BoilingOilPot = {
        health = 120,
        armor = 2,
        tier = "defense",
        refundable = true,
        friendlyFire = false,
    },
}

---Returns the stat entry table for a structure class name, or nil if absent.
---@param name string
---@return table|nil
function StructureStats.get(name)
    if type(name) ~= "string" then
        return nil
    end
    local entry = StructureStats[name]
    if type(entry) == "table" then
        return entry
    end
    return nil
end

---Returns the configured max health for a structure, falling back to defaultHealth.
---@param name string
---@param defaultHealth? number
---@return number
function StructureStats.getHealth(name, defaultHealth)
    local entry = StructureStats.get(name)
    if entry and type(entry.health) == "number" then
        return entry.health
    end
    return defaultHealth or 100
end

---Returns whether demolishing the given structure is refundable (unless placed for free).
---@param name string
---@return boolean
function StructureStats.isRefundable(name)
    local entry = StructureStats.get(name)
    if entry and entry.refundable == false then
        return false
    end
    return true
end

return StructureStats
