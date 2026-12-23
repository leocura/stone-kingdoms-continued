local folder = "sounds/speech/" .. string.lower(_G.currentLang or "eng") .. "/"
local sourceCache = {}

local function getSoundSource(fileName)
    local filePath = folder .. fileName
    if not love.filesystem.getInfo(filePath) then
        filePath = "sounds/speech/eng/" .. fileName
    end
    return love.audio.newSource(filePath, "static")
end

local speechFiles = {
    ["Food_Warning1"] = "Food_Warning1.ogg",
    ["Food_Warning2"] = "Food_Warning2.ogg",
    ["Food_Warning3"] = "Food_Warning3.ogg",
    ["Food_Warning4"] = "Food_Warning4.ogg",
    ["Food_Warning5"] = "Food_Warning5.ogg",
    ["Food_None"] = "Food_None.ogg",
    ["Food_Half"] = "Food_Half.ogg",
    ["Food_Normal"] = "Food_Normal.ogg",
    ["Food_Extra"] = "Food_Extra.ogg",
    ["Food_Double"] = "Food_Double.ogg",
    ["Pop_Emigrate"] = "Pop_Emigrate.ogg",
    ["Pop_Immigrate"] = "Pop_Immigrate.ogg",
    ["Resource_Need6"] = "Resource_Need6.ogg",
    ["Resource_Need7"] = "Resource_Need7.ogg",
    ["Resource_Need_Gold_1"] = "Resource_Need_Gold_1.ogg",
    ["Resource_Need_Gold_2"] = "Resource_Need_Gold_2.ogg",
    ["Resource_Need_Gold_3"] = "Resource_Need_Gold_3.ogg",
    ["Resource_Need_Gold_4"] = "Resource_Need_Gold_4.ogg",
    ["Resource_Need_Gold_5"] = "Resource_Need_Gold_5.ogg",
    ["Resource_Need_Iron_1"] = "Resource_Need_Iron_1.ogg",
    ["Resource_Need_Iron_2"] = "Resource_Need_Iron_2.ogg",
    ["Resource_Need_Iron_3"] = "Resource_Need_Iron_3.ogg",
    ["Resource_Need_Iron_4"] = "Resource_Need_Iron_4.ogg",
    ["Resource_Need_Iron_5"] = "Resource_Need_Iron_5.ogg",
    ["Resource_Need_Pitch_1"] = "Resource_Need_Pitch_1.ogg",
    ["Resource_Need_Pitch_2"] = "Resource_Need_Pitch_2.ogg",
    ["Resource_Need_Pitch_3"] = "Resource_Need_Pitch_3.ogg",
    ["Resource_Need_Pitch_4"] = "Resource_Need_Pitch_4.ogg",
    ["Resource_Need_Pitch_5"] = "Resource_Need_Pitch_5.ogg",
    ["Resource_Need_Stone_1"] = "Resource_Need_Stone_1.ogg",
    ["Resource_Need_Stone_2"] = "Resource_Need_Stone_2.ogg",
    ["Resource_Need_Stone_3"] = "Resource_Need_Stone_3.ogg",
    ["Resource_Need_Stone_4"] = "Resource_Need_Stone_4.ogg",
    ["Resource_Need_Stone_5"] = "Resource_Need_Stone_5.ogg",
    ["Resource_Need_Wood_1"] = "Resource_Need_Wood_1.ogg",
    ["Resource_Need_Wood_2"] = "Resource_Need_Wood_2.ogg",
    ["Resource_Need_Wood_3"] = "Resource_Need_Wood_3.ogg",
    ["Resource_Need_Wood_4"] = "Resource_Need_Wood_4.ogg",
    ["Resource_Need_Wood_5"] = "Resource_Need_Wood_5.ogg",
    ["Resource_Need_Wood_And_Stone"] = "Resource_Need_Wood_And_Stone.ogg",
    ["Taxes_Rate1"] = "Taxes_Rate1.ogg",
    ["Taxes_Rate2"] = "Taxes_Rate2.ogg",
    ["Taxes_Rate3"] = "Taxes_Rate3.ogg",
    ["Taxes_Rate4"] = "Taxes_Rate4.ogg",
    ["Taxes_Rate5"] = "Taxes_Rate5.ogg",
    ["Taxes_Rate6"] = "Taxes_Rate6.ogg",
    ["Taxes_Rate7"] = "Taxes_Rate7.ogg",
    ["Taxes_Rate8"] = "Taxes_Rate8.ogg",
    ["adjacent_armory"] = "adjacent_armory.ogg",
    ["adjacent_barracks"] = "adjacent_barracks.ogg",
    ["adjacent_granary"] = "adjacent_granary.ogg",
    ["adjacent_stockpile"] = "adjacent_stockpile.ogg",
    ["adjacent_to_stone_wall"] = "adjacent_to_stone_wall.ogg",
    ["adjacent_to_wooden_wall"] = "adjacent_to_wooden_wall.ogg",
    ["apple_farms_need_valley_floor"] = "apple_farms_need_valley_floor.ogg",
    ["armory_full"] = "armory_full.ogg",
    ["cannot_place_1"] = "cannot_place_1.ogg",
    ["cannot_place_2"] = "cannot_place_2.ogg",
    ["cattle_farms_cannot_be_placed_on_mountain"] = "cattle_farms_cannot_be_placed_on_mountain.ogg",
    ["farms_valley_floor"] = "farms_valley_floor.ogg",
    ["granary_full"] = "granary_full.ogg",
    ["hop_farms_need_valley_floor"] = "hop_farms_need_valley_floor.ogg",
    ["iron_mine_needs_iron_ore"] = "iron_mine_needs_iron_ore.ogg",
    ["not_enough_workers"] = "not_enough_workers.ogg",
    ["not_enough_goods"] = "not_enough_goods.ogg",
    ["weapons_needed"] = "weapons_needed.ogg",
    ["recruits_needed"] = "recruits_needed.ogg",
    ["pitch_needs_oil"] = "pitch_needs_oil.ogg",
    ["place_a_keep"] = "place_a_keep.ogg",
    ["place_granary"] = "place_granary.ogg",
    ["stockpile_full"] = "stockpile_full.ogg",
    ["too_close_to_enemy"] = "too_close_to_enemy.ogg",
    ["too_close_to_enemy_repair"] = "too_close_to_enemy_repair.ogg",
    ["wheat_farms_valley_floor"] = "wheat_farms_valley_floor.ogg",
    ["General_Saving"] = "General_Saving.ogg",
    ["General_Startgame"] = "General_Startgame.ogg",
    ["General_Loading"] = "General_Loading.ogg",
    ["Archer_Ready"] = "Archer_Selected_2.ogg",
    ["Spearman_Ready"] = "Spearman_Selected_1.ogg",
    ["Maceman_Ready"] = "Maceman_Selected_2.ogg",
    ["Crossbowman_Ready"] = "Crossbowman_Selected_1.ogg",
    ["Pikeman_Ready"] = "Pikeman_Selected_1.ogg",
    ["Swordsman_Ready"] = "Swordsman_Selected_2.ogg",
    ["Knight_Ready"] = "Swordsman_Selected_2.ogg",
}

local speech = {}

function speech.resolveSource(key)
    if key == nil then
        return nil
    end
    local cached = sourceCache[key]
    if cached ~= nil then
        return cached or nil
    end
    local fileName = speechFiles[key]
    if not fileName then
        return nil
    end
    if not love or not love.audio or not love.audio.newSource then
        return nil
    end
    local ok, src = pcall(getSoundSource, fileName)
    if not ok or not src then
        sourceCache[key] = false
        return nil
    end
    sourceCache[key] = src
    return src
end

function speech.getLoadedCount()
    local count = 0
    for _, v in pairs(sourceCache) do
        if v then
            count = count + 1
        end
    end
    return count
end

function speech.clearCache()
    for k, src in pairs(sourceCache) do
        if src and type(src) ~= 'boolean' and src.release then
            pcall(src.release, src)
        end
        sourceCache[k] = nil
    end
end

setmetatable(speech, {
    __index = function(_, key)
        return speech.resolveSource(key)
    end,
})

return speech
