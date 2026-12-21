local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_catapult_move"] = { ["end"] = 16 },
    ["body_catapult_move_engineers"] = { ["end"] = 16 },
    ["body_catapult_fire"] = { ["end"] = 28 },
    ["body_catapult_fire_engineers"] = { ["end"] = 28 },
    ["body_catapult_destroyed"] = { ["end"] = 1 },
}
local directions = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }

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

for _, d in ipairs(directions) do
    local firstFrame = tileQuads["body_catapult_move_" .. d .. " (1)"]
    animations["body_catapult_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_catapult_die"] = {
    tileQuads["body_catapult_destroyed_s (1)"],
    tileQuads["body_catapult_destroyed_s (1)"],
}

return animations
