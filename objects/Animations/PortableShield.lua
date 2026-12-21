local tileQuads = require("objects.object_quads")

local directionalAnimations = {
    ["body_shield_walk"] = { ["end"] = 16 },
    ["body_shield_unmanned"] = { ["end"] = 1 },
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

animations["body_shield_destroyed"] = {
    tileQuads["body_shield_destroyed"],
    tileQuads["body_shield_destroyed"],
}

return animations
