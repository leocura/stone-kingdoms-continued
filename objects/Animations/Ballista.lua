local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_ballista_rotate"] = { ["end"] = 5 },
    ["body_ballista_load"] = { ["end"] = 8 },
    ["body_ballista_fire"] = { ["end"] = 8 },
    ["body_ballista_engineers"] = { ["end"] = 21 },
    ["body_ballista_destroyed"] = { ["end"] = 1 },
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
    local firstFrame = tileQuads["body_ballista_load_" .. d .. " (1)"]
    animations["body_ballista_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_ballista_die"] = {
    tileQuads["body_ballista_destroyed_s (1)"],
    tileQuads["body_ballista_destroyed_s (1)"],
}

return animations
