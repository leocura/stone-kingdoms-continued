local directionalAnimations = {
    ["body_knight_walk"] = { ["end"] = 16 },
    ["body_knight_run"] = { ["end"] = 16 },
    ["body_knight_idle"] = { ["end"] = 9 },
    ["body_knight_idle_stand"] = { ["end"] = 9, ["start"] = 9, ["indexQuadsName"] = "body_knight_idle" },
    ["body_knight_top_attack"] = { ["end"] = 16 },
    ["body_knight_top_attack_2"] = { ["end"] = 12 },
    ["body_knight_top_misc"] = { ["end"] = 9 },
    ["body_knight_top_run"] = { ["end"] = 16 },
    ["body_knight_top_sheath"] = { ["end"] = 12 },
    ["body_knight_top_walk"] = { ["end"] = 16 },
}
local directions = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }

local function multiplyDirections(dirAnims, dirs)
    local animations = {}
    for d_a, f in pairs(dirAnims) do
        local endIndex = f["end"]
        local startIndex = f["start"] or 1
        local indexQuadsKey = f["indexQuadsName"] or d_a
        for _, d in ipairs(dirs) do
            local animationName = indexQuadsKey .. "_" .. d
            local animationKey = d_a .. "_" .. d

            animations[animationKey] = _G.indexQuads(animationName, endIndex, startIndex)
            if startIndex == endIndex then
                -- ensures single-frame animations advance cleanly
                animations[animationKey][2] = animations[animationKey][1]
            end
        end
    end
    return animations
end

local animations = multiplyDirections(directionalAnimations, directions)

-- non-directional death animations
animations["body_knight_die"] = _G.indexQuads("body_knight_die", 24)
animations["body_knight_die_2"] = _G.indexQuads("body_knight_die_2", 24)
animations["body_knight_top_die_1"] = _G.indexQuads("body_knight_top_die_1", 24)
animations["body_knight_top_die_2"] = _G.indexQuads("body_knight_top_die_2", 24)
return animations
