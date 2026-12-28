local Factions = require("objects.Enums.Factions")

local AILordProfiles = {}

local PROFILES = {
    baron_rickard = {
        id = "baron_rickard",
        name = "Baron Rickard",
        title = "The Iron Wolf",
        faction = Factions.ENEMY,
        palette = 3,
        color = { 0.82, 0.16, 0.18, 1 },
        accentColor = { 0.22, 0.18, 0.18, 1 },
        crest = "wolf",
        portrait = "assets/ui/lords/lord_baron_rickard.png",
        personality = "aggressive",
        waveTemplate = {
            spawnEdge = "north",
            units = {
                { type = "Spearman", count = 4 },
                { type = "Archer", count = 3 },
                { type = "BatteringRam", count = 1 },
            },
        },
        escalationUnits = {
            { type = "Ladderman", count = 1, minWave = 2, maxCount = 2 },
        },
        lines = {
            raid = {
                "Your timber walls will kindle my campfires!",
                "Sound the horns! Leave not a single stone standing!",
                "The Wolf comes hungry for your granaries!",
            },
            breach = {
                "Your gate breaks! Pour through the gap, men!",
                "A fine crack in your precious fortress!",
            },
            taunt = {
                "Still cowering behind wooden fences?",
                "Send out your knights, if you have any left!",
            },
            victory = {
                "Your keep belongs to the Iron Wolf now!",
            },
            defeat = {
                "Impossible! Retreat, men — the Wolf will return!",
            },
        },
    },
    lady_seraphina = {
        id = "lady_seraphina",
        name = "Lady Seraphina",
        title = "The Viper",
        faction = Factions.ENEMY,
        palette = 6,
        color = { 0.56, 0.20, 0.62, 1 },
        accentColor = { 0.90, 0.78, 0.36, 1 },
        crest = "serpent",
        portrait = "assets/ui/lords/lord_lady_seraphina.png",
        personality = "skirmisher",
        waveTemplate = {
            spawnEdge = "east",
            units = {
                { type = "Crossbowman", count = 4 },
                { type = "Archer", count = 3 },
                { type = "PortableShield", count = 1 },
            },
        },
        escalationUnits = {
            { type = "Ladderman", count = 2, minWave = 2, maxCount = 2 },
        },
        lines = {
            raid = {
                "A swift strike before your archers even draw.",
                "My bolts find every gap in your armor.",
                "Let us test how fast your walls fall to discipline.",
            },
            breach = {
                "A clean opening. Finish them swiftly.",
                "Your mason's work was disappointingly fragile.",
            },
            taunt = {
                "Predictable fortifications, my lord.",
                "Patience always outlasts brute stubbornness.",
            },
            victory = {
                "Checkmate. Your kingdom was never truly yours.",
            },
            defeat = {
                "You fought cleverly. I concede this day.",
            },
        },
    },
    duke_aldric = {
        id = "duke_aldric",
        name = "Duke Aldric",
        title = "The Boar",
        faction = Factions.ENEMY,
        palette = 5,
        color = { 0.78, 0.58, 0.14, 1 },
        accentColor = { 0.32, 0.22, 0.12, 1 },
        crest = "boar",
        portrait = "assets/ui/lords/lord_duke_aldric.png",
        personality = "besieger",
        waveTemplate = {
            spawnEdge = "west",
            units = {
                { type = "Maceman", count = 3 },
                { type = "Swordsman", count = 2 },
                { type = "Catapult", count = 1 },
            },
        },
        escalationUnits = {
            { type = "SiegeTower", count = 1, minWave = 2, isSiege = true },
        },
        lines = {
            raid = {
                "Feast tonight inside that stone hall of yours!",
                "Forward, lads! Smash everything in the way!",
                "My catapults will rattle the soup right out of your bowls!",
            },
            breach = {
                "Ha! Down comes the wall like rotten timber!",
                "Charge through, boys! Plunder the stockpiles!",
            },
            taunt = {
                "Do you even feed those peasants?",
                "Bring out the ale when we break your gate!",
            },
            victory = {
                "A grand banquet awaits in your fallen keep!",
            },
            defeat = {
                "Blasted stubborn garrison! Back to the camp!",
            },
        },
    },
    lord_malcor = {
        id = "lord_malcor",
        name = "Lord Malcor",
        title = "The Crow",
        faction = Factions.ENEMY,
        palette = 7,
        color = { 0.28, 0.30, 0.36, 1 },
        accentColor = { 0.72, 0.74, 0.78, 1 },
        crest = "crow",
        portrait = "assets/ui/lords/lord_lord_malcor.png",
        personality = "ruthless",
        waveTemplate = {
            spawnEdge = "south",
            units = {
                { type = "Pikeman", count = 3 },
                { type = "Crossbowman", count = 2 },
                { type = "Trebuchet", count = 1 },
            },
        },
        escalationUnits = {
            { type = "Digger", count = 1, minWave = 2, maxCount = 2 },
        },
        lines = {
            raid = {
                "The crows gather above your doomed battlements.",
                "Every stone you laid only delays the inevitable.",
                "No mercy. No truce. Only ash.",
            },
            breach = {
                "The stronghold bleeds. Press the assault.",
                "Watch your defenses crumble to silence.",
            },
            taunt = {
                "Your prayers will not stop iron and stone.",
                "How long can frightened peasants hold a wall?",
            },
            victory = {
                "Nothing remains but crows and ruins.",
            },
            defeat = {
                "Darkness remembers its debts...",
            },
        },
    },
}

local PROFILE_ORDER = {
    "baron_rickard",
    "lady_seraphina",
    "duke_aldric",
    "lord_malcor",
}

local DEFAULT_PROFILE_ID = "baron_rickard"

function AILordProfiles.getProfile(id)
    if id and PROFILES[id] then
        return PROFILES[id]
    end
    return nil
end

function AILordProfiles.getDefaultProfile()
    return PROFILES[DEFAULT_PROFILE_ID]
end

function AILordProfiles.getAllProfiles()
    local list = {}
    for _, id in ipairs(PROFILE_ORDER) do
        list[#list + 1] = PROFILES[id]
    end
    return list
end

function AILordProfiles.getLine(profileId, eventKind, index)
    local profile = AILordProfiles.getProfile(profileId) or AILordProfiles.getDefaultProfile()
    local pool = profile and profile.lines and profile.lines[eventKind]
    if not pool or #pool == 0 then
        return nil
    end
    if index then
        local wrapped = ((index - 1) % #pool) + 1
        return pool[wrapped]
    end
    return pool[math.random(1, #pool)]
end

return AILordProfiles
