-- Pure declarative animation catalog for all 20 legacy unit & siege animation modules.
-- Zero _G access and zero love.graphics dependency at require() time.

local Registry = require("src.core.registry")

local Animations = {}

Animations.DIRECTIONS = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }
Animations.DIR_REGISTRY = Registry.new("direction", Animations.DIRECTIONS, { startId = 0 })

local PEASANT_DIR_MAP = {
    east = { "ne", "sw" },
    north = { "n", "s" },
    south = { "e", "w" },
    west = { "se", "nw" },
    northeast = { "n", "s" },
    northwest = { "se", "nw" },
    southeast = { "ne", "sw" },
    southwest = { "e", "w" },
}

local function makeIndexRange(prefix, startIdx, endIdx, reverse)
    local out = {}
    for i = startIdx, endIdx do
        out[#out + 1] = prefix .. " (" .. tostring(i) .. ")"
    end
    if reverse then
        for i = #out, 1, -1 do
            out[#out + 1] = out[i]
        end
    end
    if #out == 1 then
        out[2] = out[1]
    end
    return out
end

local function makePeasantAlternatingIdle(prefix, pair, count)
    local out = {}
    for i = 1, count do
        out[#out + 1] = prefix .. "_" .. pair[1] .. " (" .. tostring(i) .. ")"
        out[#out + 1] = prefix .. "_" .. pair[2] .. " (" .. tostring(i) .. ")"
    end
    for i = #out, 1, -1 do
        out[#out + 1] = out[i]
    end
    return out
end

local function buildDirectionalSet(dirAnims, extras, idleFrom)
    local clips = {}
    for clipBase, cfg in pairs(dirAnims) do
        local startIdx = cfg.startIdx or 1
        local endIdx = cfg.endIdx
        local sourceBase = cfg.source or clipBase
        local reverse = cfg.reverse == true
        for i = 1, #Animations.DIRECTIONS do
            local d = Animations.DIRECTIONS[i]
            clips[clipBase .. "_" .. d] = makeIndexRange(sourceBase .. "_" .. d, startIdx, endIdx, reverse)
        end
    end
    if idleFrom then
        for i = 1, #Animations.DIRECTIONS do
            local d = Animations.DIRECTIONS[i]
            if idleFrom.static then
                local frames = makeIndexRange(idleFrom.source, 1, idleFrom.endIdx, false)
                clips[idleFrom.target .. "_" .. d] = frames
            else
                local qKey = idleFrom.source .. "_" .. d .. " (" .. tostring(idleFrom.frame or 1) .. ")"
                clips[idleFrom.target .. "_" .. d] = { qKey, qKey }
            end
        end
    end
    if extras then
        for k, v in pairs(extras) do
            clips[k] = v
        end
    end
    return clips
end

local UNIT_ANIM_DEFS = {
    Archer = {
        directional = {
            body_archer_attack_1 = { endIdx = 24, source = "body_archer_shoot_middle" },
            body_archer_attack_2 = { endIdx = 12, source = "body_archer_shoot_high" },
            body_archer_idle_stand = { startIdx = 16, endIdx = 16, source = "body_archer_walk" },
            body_archer_walk = { endIdx = 16 },
            body_archer_walk_sword = { endIdx = 16, source = "body_archer_run" },
        },
        idleFrom = { target = "body_archer_idle", source = "body_archer_idle_1", endIdx = 16, static = true },
        extras = {
            body_archer_die = makeIndexRange("body_archer_die_arrow", 1, 24),
        },
    },
    Ballista = {
        directional = {
            body_ballista_rotate = { endIdx = 5 },
            body_ballista_load = { endIdx = 8 },
            body_ballista_fire = { endIdx = 8 },
            body_ballista_engineers = { endIdx = 21 },
            body_ballista_destroyed = { endIdx = 1 },
        },
        idleFrom = { target = "body_ballista_idle_stand", source = "body_ballista_load", frame = 1 },
        extras = {
            body_ballista_die = { "body_ballista_destroyed_s (1)", "body_ballista_destroyed_s (1)" },
        },
    },
    BatteringRam = {
        directional = {
            body_ram_move = { endIdx = 8 },
            body_ram_anim = { endIdx = 16 },
            body_ram_body = { endIdx = 1 },
            body_ram_wheels = { endIdx = 1 },
        },
        idleFrom = { target = "body_ram_idle_stand", source = "body_ram_body", frame = 1 },
        extras = {
            body_ram_destroyed = { "body_ram_destroyed", "body_ram_destroyed (1)" },
        },
    },
    Catapult = {
        directional = {
            body_catapult_move = { endIdx = 16 },
            body_catapult_move_engineers = { endIdx = 16 },
            body_catapult_fire = { endIdx = 28 },
            body_catapult_fire_engineers = { endIdx = 28 },
            body_catapult_destroyed = { endIdx = 1 },
        },
        idleFrom = { target = "body_catapult_idle_stand", source = "body_catapult_move", frame = 1 },
        extras = {
            body_catapult_die = { "body_catapult_destroyed_s (1)", "body_catapult_destroyed_s (1)" },
        },
    },
    Crossbowman = {
        directional = {
            body_crossbowman_attack_1 = { endIdx = 16, source = "body_crossbowman_shoot_middle" },
            body_crossbowman_attack_2 = { endIdx = 16, source = "body_crossbowman_melee" },
            body_crossbowman_idle_stand = { startIdx = 16, endIdx = 16, source = "body_crossbowman_walk" },
            body_crossbowman_walk = { endIdx = 16 },
            body_crossbowman_walk_sword = { endIdx = 16, source = "body_crossbowman_walk" },
        },
        idleFrom = { target = "body_crossbowman_idle", source = "body_crossbowman_idle_1", endIdx = 16, static = true },
        extras = {
            body_crossbowman_die = makeIndexRange("body_crossbowman_die_arrow", 1, 24),
        },
    },
    Digger = {
        directional = {
            body_tunnelor_attack = { endIdx = 12 },
            body_tunnelor_dig = { endIdx = 16 },
            body_tunnelor_idle_stand = { startIdx = 16, endIdx = 16, source = "body_tunnelor_walk" },
            body_tunnelor_walk = { endIdx = 16 },
            body_tunnelor_run = { endIdx = 16 },
        },
        extras = {
            body_tunnelor_die = makeIndexRange("body_tunnelor_die_sword", 1, 24),
        },
    },
    Engineer = {
        directional = {
            body_siege_engineer_dig = { endIdx = 16 },
            body_siege_engineer_carry_pitch = { endIdx = 16, source = "body_siege_engineer_walk_pitch" },
            body_siege_engineer_idle_stand = { startIdx = 16, endIdx = 16, source = "body_siege_engineer_walk" },
            body_siege_engineer_walk = { endIdx = 16 },
            body_archer_walk_pitch = { endIdx = 16, source = "body_siege_engineer_walk_pitch" },
            body_siege_engineer_run = { endIdx = 16 },
            body_siege_engineer_throw_pitch = { endIdx = 9 },
        },
        extras = {
            body_siege_engineer_die = makeIndexRange("body_siege_engineer_die_sword", 1, 24),
        },
    },
    Knight = {
        directional = {
            body_knight_walk = { endIdx = 16 },
            body_knight_run = { endIdx = 16 },
            body_knight_idle = { endIdx = 9 },
            body_knight_idle_stand = { startIdx = 9, endIdx = 9, source = "body_knight_idle" },
            body_knight_top_attack = { endIdx = 16 },
            body_knight_top_attack_2 = { endIdx = 12 },
            body_knight_top_misc = { endIdx = 9 },
            body_knight_top_run = { endIdx = 16 },
            body_knight_top_sheath = { endIdx = 12 },
            body_knight_top_walk = { endIdx = 16 },
        },
        extras = {
            body_knight_die = makeIndexRange("body_knight_die", 1, 24),
            body_knight_die_2 = makeIndexRange("body_knight_die_2", 1, 24),
            body_knight_top_die_1 = makeIndexRange("body_knight_top_die_1", 1, 24),
            body_knight_top_die_2 = makeIndexRange("body_knight_top_die_2", 1, 24),
        },
    },
    Ladderman = {
        directional = {
            body_ladder_bearer_break = { endIdx = 8 },
            body_ladder_bearer_idle_stand = { startIdx = 16, endIdx = 16, source = "body_ladder_bearer_walk" },
            body_ladder_bearer_walk = { endIdx = 16 },
        },
        extras = {
            body_ladder_bearer_die = makeIndexRange("body_ladder_bearer_die", 1, 24),
        },
    },
    Lord = {
        directional = {
            body_lord_attack_1 = { endIdx = 16 },
            body_lord_attack_2 = { endIdx = 20 },
            body_lord_idle = { endIdx = 24 },
            body_lord_idle_stand = { startIdx = 16, endIdx = 16, source = "body_lord_walk" },
            body_lord_walk = { endIdx = 16 },
            body_lord_walk_sword = { endIdx = 16 },
        },
        extras = {
            body_lord_die = makeIndexRange("body_lord_die", 1, 28),
        },
    },
    Maceman = {
        directional = {
            body_maceman_attack_1 = { endIdx = 12 },
            body_maceman_attack_2 = { endIdx = 12 },
            body_maceman_climb = { endIdx = 12 },
            body_maceman_dig = { endIdx = 16 },
            body_maceman_idle_stand = { startIdx = 16, endIdx = 16, source = "body_maceman_walk" },
            body_maceman_walk = { endIdx = 16 },
            body_maceman_run = { endIdx = 16 },
            body_maceman_stun = { endIdx = 14 },
        },
        extras = {
            body_maceman_die = makeIndexRange("body_maceman_die_sword", 1, 24),
        },
    },
    Mangonel = {
        directional = {
            body_mangonel_load = { endIdx = 20 },
            body_mangonel_fire = { endIdx = 10 },
            body_mangonel_loadfire_engineers = { endIdx = 30 },
            body_mangonel_destroyed = { endIdx = 1 },
        },
        idleFrom = { target = "body_mangonel_idle_stand", source = "body_mangonel_load", frame = 1 },
        extras = {
            body_mangonel_die = { "body_mangonel_destroyed_s (1)", "body_mangonel_destroyed_s (1)" },
        },
    },
    Monk = {
        directional = {
            body_fighting_monk_attack = { endIdx = 16 },
            body_fighting_monk_idle_stand = { startIdx = 16, endIdx = 16, source = "body_fighting_monk_walk" },
            body_fighting_monk_walk = { endIdx = 16 },
            body_fighting_monk_run = { endIdx = 16 },
        },
        extras = {
            body_fighting_monk_die = makeIndexRange("body_fighting_monk_die_sword", 1, 24),
        },
    },
    Pikeman = {
        directional = {
            pikemen_attack_1 = { endIdx = 8, source = "pikemen_attack_medium" },
            pikemen_attack_2 = { endIdx = 8, source = "pikemen_attack_high" },
            pikemen_idle_stand = { startIdx = 16, endIdx = 16, source = "pikemen_walk" },
            pikemen_walk = { endIdx = 16 },
            pikemen_walk_sword = { endIdx = 16, source = "pikemen_walk" },
        },
        extras = {
            pikemen_die = makeIndexRange("pikemen_die_sword", 1, 24),
        },
    },
    PortableShield = {
        directional = {
            body_shield_walk = { endIdx = 16 },
            body_shield_unmanned = { endIdx = 1 },
        },
        extras = {
            body_shield_destroyed = { "body_shield_destroyed", "body_shield_destroyed" },
        },
    },
    SiegeTower = {
        directional = {
            body_tower_bottom_move = { endIdx = 8 },
            body_tower_top = { endIdx = 1 },
            body_tower_top_door = { endIdx = 1 },
        },
        idleFrom = { target = "body_tower_idle_stand", source = "body_tower_bottom_move", frame = 1 },
        extras = {
            body_tower_misc = makeIndexRange("body_tower_misc", 1, 4),
            body_tower_top_destroyed = { "body_tower_top_destroyed (1)", "body_tower_top_destroyed (1)" },
        },
    },
    Spearman = {
        directional = {
            spearman_attack_1 = { endIdx = 12, source = "spearman_attack_normal" },
            spearman_attack_2 = { endIdx = 12, source = "spearman_attack_high" },
            spearman_idle_stand = { startIdx = 16, endIdx = 16, source = "spearman_walk" },
            spearman_walk = { endIdx = 16 },
            spearman_walk_sword = { endIdx = 16, source = "spearman_running" },
        },
        extras = {
            spearman_die = makeIndexRange("spearman_die_sword", 1, 24),
        },
    },
    Swordsman = {
        directional = {
            body_swordsman_attack_1 = { endIdx = 12 },
            body_swordsman_attack_2 = { endIdx = 12 },
            body_swordsman_idle = { endIdx = 4 },
            body_swordsman_idle_stand = { startIdx = 16, endIdx = 16, source = "body_swordsman_walk" },
            body_swordsman_walk = { endIdx = 16 },
            body_swordsman_walk_sword = { endIdx = 16, source = "body_swordsman_walk" },
        },
        extras = {
            body_swordsman_die = makeIndexRange("body_swordsman_die_sword", 1, 24),
        },
    },
    Trebuchet = {
        directional = {
            body_trebuchet_bottom = { endIdx = 1 },
            body_trebuchet_loadfire = { endIdx = 35 },
            body_trebuchet_loadfire_engineers = { endIdx = 35 },
            body_trebuchet_destroyed = { endIdx = 1 },
        },
        idleFrom = { target = "body_trebuchet_idle_stand", source = "body_trebuchet_loadfire", frame = 1 },
        extras = {
            body_trebuchet_die = { "body_trebuchet_destroyed_s (1)", "body_trebuchet_destroyed_s (1)" },
        },
    },
}

local function buildPeasantClips()
    local clips = {
        fr_walking_east = makeIndexRange("body_peasant_walk_e", 1, 16),
        fr_walking_north = makeIndexRange("body_peasant_walk_n", 1, 16),
        fr_walking_northeast = makeIndexRange("body_peasant_walk_ne", 1, 16),
        fr_walking_northwest = makeIndexRange("body_peasant_walk_nw", 1, 16),
        fr_walking_south = makeIndexRange("body_peasant_walk_s", 1, 16),
        fr_walking_southeast = makeIndexRange("body_peasant_walk_se", 1, 16),
        fr_walking_southwest = makeIndexRange("body_peasant_walk_sw", 1, 16),
        fr_walking_west = makeIndexRange("body_peasant_walk_w", 1, 16),
        fr_bowing_north = makeIndexRange("body_peasant_bow_n", 1, 6, true),
        fr_idle_east_2 = makeIndexRange("body_peasant_walk_e", 10, 11),
        fr_idle_north_2 = makeIndexRange("body_peasant_walk_n", 10, 11),
        fr_idle_northeast_2 = makeIndexRange("body_peasant_walk_ne", 10, 11),
        fr_idle_northwest_2 = makeIndexRange("body_peasant_walk_nw", 10, 11),
        fr_idle_south_2 = makeIndexRange("body_peasant_walk_s", 10, 11),
        fr_idle_southeast_2 = makeIndexRange("body_peasant_walk_se", 10, 11),
        fr_idle_southwest_2 = makeIndexRange("body_peasant_walk_sw", 10, 11),
        fr_idle_west_2 = makeIndexRange("body_peasant_walk_w", 10, 11),
    }
    for dirName, pair in pairs(PEASANT_DIR_MAP) do
        clips["fr_idling_" .. dirName .. "_1"] = makePeasantAlternatingIdle("body_peasant_idle", pair, 6)
        clips["fr_idling_" .. dirName .. "_2"] = makePeasantAlternatingIdle("body_peasant_idle_2", pair, 14)
        clips["fr_idling_" .. dirName .. "_3"] = makePeasantAlternatingIdle("body_peasant_idle_3", pair, 5)
    end
    return clips
end

Animations.UNIT_SET_NAMES = {
    "Archer", "Ballista", "BatteringRam", "Catapult", "Crossbowman",
    "Digger", "Engineer", "Knight", "Ladderman", "Lord",
    "Maceman", "Mangonel", "Monk", "Peasant", "Pikeman",
    "PortableShield", "SiegeTower", "Spearman", "Swordsman", "Trebuchet",
}
Animations.SET_REGISTRY = Registry.new("animation_set", Animations.UNIT_SET_NAMES, { startId = 1 })

local cachedSets = {}

---Returns the table of clipName -> ordered array of quad key strings for a unit animation set.
---@param setName string
---@return table|nil
function Animations.getSet(setName)
    local cached = cachedSets[setName]
    if cached ~= nil then
        return cached
    end
    local clips
    if setName == "Peasant" then
        clips = buildPeasantClips()
    else
        local def = UNIT_ANIM_DEFS[setName]
        if not def then
            return nil
        end
        clips = buildDirectionalSet(def.directional, def.extras, def.idleFrom)
    end
    cachedSets[setName] = clips
    return clips
end

---Returns ordered quad key strings for a specific animation clip.
---@param setName string
---@param clipName string
---@return string[]|nil
function Animations.getClipKeys(setName, clipName)
    local set = Animations.getSet(setName)
    return set and set[clipName] or nil
end

---Resolves a clip's frame keys through a caller-provided resolver (e.g., quads:getLoveQuad).
---@param setName string
---@param clipName string
---@param resolver fun(key: string): any
---@return any[]|nil
function Animations.resolveClip(setName, clipName, resolver)
    local keys = Animations.getClipKeys(setName, clipName)
    if not keys then
        return nil
    end
    local out = {}
    for i = 1, #keys do
        out[i] = resolver(keys[i])
    end
    return out
end

---Returns the list of all declared clip names in deterministic sorted order for a unit set.
---@param setName string
---@return string[]
function Animations.listClipNames(setName)
    local set = Animations.getSet(setName)
    if not set then
        return {}
    end
    local names = {}
    for k in pairs(set) do
        names[#names + 1] = k
    end
    table.sort(names)
    return names
end

return Animations
