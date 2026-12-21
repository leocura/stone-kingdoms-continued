local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_ram_move"] = { ["end"] = 8 },
    ["body_ram_anim"] = { ["end"] = 16 },
    ["body_ram_body"] = { ["end"] = 1 },
    ["body_ram_wheels"] = { ["end"] = 1 },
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
    local firstFrame = tileQuads["body_ram_body_" .. d .. " (1)"]
    animations["body_ram_idle_stand_" .. d] = { firstFrame, firstFrame }
end

animations["body_ram_destroyed"] = {
    tileQuads["body_ram_destroyed"],
    tileQuads["body_ram_destroyed (1)"],
}

return animations
