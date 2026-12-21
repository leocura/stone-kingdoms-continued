local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_trebuchet_bottom"] = { ["end"] = 1 },
    ["body_trebuchet_loadfire"] = { ["end"] = 35 },
    ["body_trebuchet_loadfire_engineers"] = { ["end"] = 35 },
    ["body_trebuchet_destroyed"] = { ["end"] = 1 },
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
    local firstFrame = tileQuads["body_trebuchet_loadfire_" .. d .. " (1)"]
    animations["body_trebuchet_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_trebuchet_die"] = {
    tileQuads["body_trebuchet_destroyed_s (1)"],
    tileQuads["body_trebuchet_destroyed_s (1)"],
}

return animations
