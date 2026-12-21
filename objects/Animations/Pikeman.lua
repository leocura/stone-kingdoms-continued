local indexQuads = _G.indexQuads
local tq = require("objects.object_quads")

local directionalAnimations = {
    ["pikemen_attack_1"] = { ["end"] = 8, ["indexQuadsName"] = "pikemen_attack_medium" },
    ["pikemen_attack_2"] = { ["end"] = 8, ["indexQuadsName"] = "pikemen_attack_high" },
    ["pikemen_idle_stand"] = { ["end"] = 16, ["start"] = 16, ["indexQuadsName"] = "pikemen_walk" },
    ["pikemen_walk"] = { ["end"] = 16 },
    ["pikemen_walk_sword"] = { ["end"] = 16, ["indexQuadsName"] = "pikemen_walk" },
}
local directions = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }

local function multiplyDirections(directionalAnimations, directions)
    local animations = {}
    for d_a, f in pairs(directionalAnimations) do
        local endIndex = f["end"]
        local startIndex = f["start"] or 1
        local indexQuadsKey = f["indexQuadsName"] or d_a
        for k, d in ipairs(directions) do
            -- build animations for every direction
            local animationName = indexQuadsKey .. "_" .. d
            local animationKey = d_a .. "_" .. d

            animations[animationKey] = _G.indexQuads(animationName, endIndex, startIndex)
            if startIndex == endIndex then
                -- ensures that single animation frames don't get stuck
                -- animations don't play if they exist as 1 frame. Therefore, doubling the same frame
                -- allows the single-frame animation to play
                animations[animationKey][2] = animations[animationKey][1]
            end
        end
    end
    return animations
end

local animations = multiplyDirections(directionalAnimations, directions)

local idleFrames = _G.indexQuads("pikemen_idle", 26)
for _, d in ipairs(directions) do
    animations["pikemen_idle_" .. d] = idleFrames
end

-- insert additional animations
animations["pikemen_die"] = _G.indexQuads("pikemen_die_sword", 24)
return animations
