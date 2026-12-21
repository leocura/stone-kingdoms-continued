local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_tower_bottom_move"] = { ["end"] = 8 },
    ["body_tower_top"] = { ["end"] = 1 },
    ["body_tower_top_door"] = { ["end"] = 1 },
}
local directions = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }
local cardinalDirections = { "n", "e", "s", "w" }

local animations = {}
for name, cfg in pairs(directionalAnimations) do
    local endIndex = cfg["end"]
    for _, d in ipairs(directions) do
        local key = name .. "_" .. d
        animations[key] = _G.indexQuads(key, endIndex, 1)
        if endIndex == 1 then
            animations[key][2] = animations[key][1]
        end
    end
end

for _, d in ipairs(cardinalDirections) do
    local key = "body_tower_top_door_open_" .. d
    animations[key] = {
        tileQuads[key .. " (1)"],
        tileQuads[key .. " (1)"],
    }
end

for _, d in ipairs(directions) do
    local firstFrame = tileQuads["body_tower_bottom_move_" .. d .. " (1)"]
    animations["body_tower_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_tower_misc"] = _G.indexQuads("body_tower_misc", 4, 1)
animations["body_tower_top_destroyed"] = {
    tileQuads["body_tower_top_destroyed (1)"],
    tileQuads["body_tower_top_destroyed (1)"],
}

return animations
