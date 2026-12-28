-- Pure declarative manifest of all 49 colortable palette directories.
-- Provides deterministic integer palette-group IDs and lazy ImageData loading with zero _G writes.

local Registry = require("src.core.registry")

local ColorTables = {}

local ENTRIES = {
    { slug = "Archer", count = 10 },
    { slug = "Armourer", count = 10 },
    { slug = "Baker", count = 10 },
    { slug = "BatteringRam", count = 10 },
    { slug = "BirchTree", count = 10 },
    { slug = "Blacksmith", count = 10 },
    { slug = "Boy", count = 10 },
    { slug = "Brewer", count = 10 },
    { slug = "Catapult", count = 10 },
    { slug = "ChestnutTree", count = 10 },
    { slug = "Chicken", count = 10 },
    { slug = "Crossbowman", count = 10 },
    { slug = "Engineer", count = 10 },
    { slug = "Farmer", count = 10 },
    { slug = "Fletcher", count = 10 },
    { slug = "Girl", count = 10 },
    { slug = "Healer", count = 10 },
    { slug = "Hunter", count = 10 },
    { slug = "Innkeeper", count = 10 },
    { slug = "Ladderman", count = 10 },
    { slug = "Lady", count = 10 },
    { slug = "Lord", count = 10 },
    { slug = "Maceman", count = 10 },
    { slug = "Mangonel", count = 10 },
    { slug = "Miller", count = 10 },
    { slug = "Miner", count = 10 },
    { slug = "Monk", count = 10 },
    { slug = "Mother", count = 10 },
    { slug = "OakTree", count = 10 },
    { slug = "OrchardTree", count = 10 },
    { slug = "Peasant", count = 10 },
    { slug = "Pikeman", count = 10 },
    { slug = "PineTree", count = 10 },
    { slug = "Pitcher", count = 10 },
    { slug = "Poleturner", count = 10 },
    { slug = "Priest", count = 10 },
    { slug = "Rabbit", count = 10 },
    { slug = "Shield", count = 10 },
    { slug = "Shrub", count = 20 },
    { slug = "SiegeTower", count = 10 },
    { slug = "Spearman", count = 10 },
    { slug = "Stonemason", count = 10 },
    { slug = "Swordsman", count = 10 },
    { slug = "Tanner", count = 10 },
    { slug = "Tent", count = 10 },
    { slug = "Trader", count = 10 },
    { slug = "Trebuchet", count = 10 },
    { slug = "Tunnelor", count = 10 },
    { slug = "Woodcutter", count = 10 },
}

local slugs = {}
local counts = {}
for i = 1, #ENTRIES do
    local entry = ENTRIES[i]
    slugs[i] = entry.slug
    counts[entry.slug] = entry.count
end

ColorTables.REGISTRY = Registry.new("colortable", slugs, { startId = 1 })
ColorTables.COUNTS = counts

function ColorTables.getCount(groupName)
    return counts[groupName] or 0
end

function ColorTables.getPalettePath(groupName, index)
    local count = counts[groupName]
    if not count then
        return nil
    end
    local idx = math.floor(index or 1)
    if idx < 1 then
        idx = 1
    elseif idx > count then
        idx = ((idx - 1) % count) + 1
    end
    return "colortables/" .. groupName .. "/ColorTable" .. tostring(idx) .. ".png"
end

function ColorTables.getPalettePaths(groupName)
    local count = counts[groupName]
    if not count then
        return nil
    end
    local out = {}
    for i = 1, count do
        out[i] = "colortables/" .. groupName .. "/ColorTable" .. tostring(i) .. ".png"
    end
    return out
end

function ColorTables.loadPaletteImageData(groupName, index)
    if not (love and love.image and love.image.newImageData) then
        return nil
    end
    local path = ColorTables.getPalettePath(groupName, index)
    if not path then
        return nil
    end
    local ok, data = pcall(love.image.newImageData, path)
    if not ok then
        return nil
    end
    return data
end

return ColorTables
