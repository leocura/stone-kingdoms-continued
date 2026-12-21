local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_mangonel_load"] = { ["end"] = 20 },
    ["body_mangonel_fire"] = { ["end"] = 10 },
    ["body_mangonel_loadfire_engineers"] = { ["end"] = 30 },
    ["body_mangonel_destroyed"] = { ["end"] = 1 },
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
    local firstFrame = tileQuads["body_mangonel_load_" .. d .. " (1)"]
    animations["body_mangonel_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_mangonel_die"] = {
    tileQuads["body_mangonel_destroyed_s (1)"],
    tileQuads["body_mangonel_destroyed_s (1)"],
}

return animations
