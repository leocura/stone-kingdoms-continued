-- TODO: load variables from user settings / options
local strongholdOstEnabled = true
local extendedSoundtrackEnabled = true

-- Track paths are declared as plain data at require time so no audio streams
-- or file descriptors are opened until a track is actually played.
local music = {
    ["menu"] = {},
    ["peaceful"] = {},
    ["combat"] = {},
}

local sourceCache = {}

-- Stronghold OST
if strongholdOstEnabled then
    table.insert(music["menu"], "sounds/music/stronghold_ost/01 The Chant.mp3")

    table.insert(music["peaceful"], "sounds/music/stronghold_ost/02 Appy Times.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/03 Castle Jam.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/08 Matt's Jig.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/10 Sad Times.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/12 Stained Glass.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/13 The Maiden.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/14 Under an Old Tree.mp3")
    table.insert(music["peaceful"], "sounds/music/stronghold_ost/15 Two Mandolins.mp3")

    table.insert(music["combat"], "sounds/music/stronghold_ost/04 Dark Time.mp3")
    table.insert(music["combat"], "sounds/music/stronghold_ost/05 Exploration.mp3")
    table.insert(music["combat"], "sounds/music/stronghold_ost/06 Honour Medley.mp3")
    table.insert(music["combat"], "sounds/music/stronghold_ost/11 Stix & Stones Medley.mp3")
end

-- Extended Soundtrack
if extendedSoundtrackEnabled then
    -- Alexander Nakarada
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/alexander_nakarada/Bonfire.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/alexander_nakarada/Horsemen Approach.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/alexander_nakarada/Tavern Loop One.mp3")

    -- Kevin MacLeod
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Achaidh Cheide.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Angevin B.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Folk Round.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Midnight Tale.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Painting Room.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Pippin the Hunchback.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Skye Cuillin.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Suonatore di Liuto.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Teller of the Tales.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/The Britons.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/The Pyre.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/kevin_macleod/Village Consort.mp3")

    table.insert(music["combat"], "sounds/music/extended_soundtrack/kevin_macleod/Lord of the Land.mp3")

    -- Random Mind
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/random_mind/The_Bards_Tale.mp3")
    table.insert(music["peaceful"], "sounds/music/extended_soundtrack/random_mind/The_Old_Tower_Inn.mp3")
end

--- Lazily opens and caches a streaming love.audio Source for a track path or
--- returns an already-opened Source unchanged.
function music.resolveSource(entry)
    if entry == nil then
        return nil
    end
    if type(entry) ~= "string" then
        return entry
    end
    local cached = sourceCache[entry]
    if cached ~= nil then
        return cached
    end
    if not love or not love.audio or not love.audio.newSource then
        return nil
    end
    local ok, src = pcall(love.audio.newSource, entry, "stream")
    if not ok or not src then
        return nil
    end
    sourceCache[entry] = src
    return src
end

function music.getLoadedCount()
    local count = 0
    for _ in pairs(sourceCache) do
        count = count + 1
    end
    return count
end

function music.clearCache()
    for path, src in pairs(sourceCache) do
        if src and src.release then
            pcall(src.release, src)
        end
        sourceCache[path] = nil
    end
end

return music
