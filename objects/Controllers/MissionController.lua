local MissionController = _G.class('MissionController')
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local TimeController = require("objects.Controllers.TimeController")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local bitser = require("libraries.bitser")

local ECONOMIC_CAMPAIGN_PATH = "CampaignData.bin"
local MILITARY_CAMPAIGN_PATH = "MilitaryCampaignData.bin"

MissionController.static.ECONOMIC_CAMPAIGN_PATH = ECONOMIC_CAMPAIGN_PATH
MissionController.static.MILITARY_CAMPAIGN_PATH = MILITARY_CAMPAIGN_PATH

local missionNumber
local mission
local goldFromTax = 0
local goldFromTrade = 0
local saved = false

local function createDefaultBattleStats()
    return {
        raidersSlain = 0,
        troopsLost = 0,
        structuresLost = 0,
        wallsBreached = 0,
        wavesSpawned = 0,
        elapsedSeconds = 0,
        continuedSandbox = false,
    }
end

local function copyBattleStats(stats)
    local out = createDefaultBattleStats()
    if type(stats) ~= "table" then
        return out
    end
    out.raidersSlain = tonumber(stats.raidersSlain) or 0
    out.troopsLost = tonumber(stats.troopsLost) or 0
    out.structuresLost = tonumber(stats.structuresLost) or 0
    out.wallsBreached = tonumber(stats.wallsBreached) or 0
    out.wavesSpawned = tonumber(stats.wavesSpawned) or 0
    out.elapsedSeconds = tonumber(stats.elapsedSeconds) or 0
    out.continuedSandbox = stats.continuedSandbox == true
    return out
end

local function getGoalCurrentValue(mc, value)
    local rType = value and value.resourceType
    if rType == "tier" then
        return (_G.state and _G.state.tier) or 1
    elseif rType == "gold" then
        return (_G.state and _G.state.gold) or 0
    elseif rType == "goldTax" then
        mc.goldFromTax = goldFromTax
        return mc.goldFromTax or 0
    elseif rType == "goldTrade" then
        mc.goldFromTrade = goldFromTrade
        return mc.goldFromTrade or 0
    elseif rType == "buildings" then
        if _G.BuildingManager and _G.BuildingManager.count then
            return _G.BuildingManager:count(value.taskResource) or 0
        end
        return 0
    else
        local bucket = _G.state and rType and _G.state[rType]
        if type(bucket) == "table" then
            return bucket[value.taskResource] or 0
        end
        return 0
    end
end

local function sortGoalKeys(goals)
    local keys = {}
    for k in pairs(goals) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        local sa, sb = tostring(a), tostring(b)
        local pa, na = sa:match("^(.-)(%d+)$")
        local pb, nb = sb:match("^(.-)(%d+)$")
        if pa and pb and pa == pb then
            local ia, ib = tonumber(na), tonumber(nb)
            if ia ~= ib then
                return ia < ib
            end
        end
        return sa < sb
    end)
    return keys
end
local function copyGoals(goals)
    local out = {}
    if type(goals) ~= "table" then
        return out
    end
    for k, v in pairs(goals) do
        if type(v) == "table" then
            local entry = {}
            for ek, ev in pairs(v) do
                if type(ev) ~= "function" and type(ev) ~= "userdata" then
                    entry[ek] = ev
                end
            end
            out[k] = entry
        elseif type(v) ~= "function" and type(v) ~= "userdata" then
            out[k] = v
        end
    end
    return out
end

local function copyWeaponTable(tbl)
    local out = {}
    if type(tbl) ~= "table" then
        return out
    end
    for k, v in pairs(tbl) do
        if type(v) == "number" and v == v then
            out[k] = v
        end
    end
    return out
end

local function hasPositiveWeapons(tbl)
    if type(tbl) ~= "table" then
        return false
    end
    for _, v in pairs(tbl) do
        if type(v) == "number" and v > 0 then
            return true
        end
    end
    return false
end

function MissionController:initialize()
    self.locked = false
    self.name = ""            --name or id of the mission
    self.missionName = nil
    self.missionNumber = nil
    missionNumber = nil
    mission = nil
    self.saved = false
    self._startWeaponsApplied = false
    self._pendingStartWeapons = nil
    self.description = ""     -- description of the mission
    self.goals = {}           -- goals of the mission
    self.lockedBuildings = {} --turns off designated buildings

    self.lockedTradeFood = {} --turns off designated resources from market/trading
    self.lockedTradeResources = {}
    self.lockedTradeWeapons = {}

    self.lockedProductionWeapons = {} --turns off designated weapons from production f.e crossbows
    self.timeLimit = 1                -- if 0 there is no limit
    self.NoTimeLimit = false
    self.startDate = TimeController:setCurrentDate(1, 1000)
    self.goalsList = ""
    self.startPopularity = 50
    goldFromTax = 0
    goldFromTrade = 0
    self.goldFromTax = 0
    self.goldFromTrade = 0
    self.startGold = 1000
    self.youWin = false
    self.youLose = false
    self.failReason = nil
    self.winOnAllWavesCleared = false
    self.waves = nil
    self.startPopulation = 0
    self.battleStats = createDefaultBattleStats()
    saved = false
    self.startResources = {
        [RESOURCES.wood] = 0,
        [RESOURCES.hop] = 0,
        [RESOURCES.stone] = 0,
        [RESOURCES.iron] = 0,
        [RESOURCES.tar] = 0,
        [RESOURCES.flour] = 0,
        [RESOURCES.ale] = 0,
        [RESOURCES.wheat] = 0,
    }
    self.startFood = {
        [FOOD.meat] = 0,
        [FOOD.apples] = 0,
        [FOOD.bread] = 0,
        [FOOD.cheese] = 0
    }
    self.startWeapon = {
        [WEAPON.bow] = 0,
        [WEAPON.crossbow] = 0,
        [WEAPON.spear] = 0,
        [WEAPON.pike] = 0,
        [WEAPON.mace] = 0,
        [WEAPON.sword] = 0,
        [WEAPON.leatherArmor] = 0,
        [WEAPON.shield] = 0
    }
    self.startAnimals = {
        -- type and count of the animals
        -- spawn using designated XY or using areas placed in the editor or map/text file

    }
    self.startBuildings = {
        -- type and coords of the designated buildings to be placed on the map
        -- spawn using designated XY or using areas placed in the editor or map/text file
    }
end

local ALLOWED_MISSIONS = {
    mission1 = true,
    mission2 = true,
    mission3 = true,
    mission4 = true,
    mission5 = true,
    military1 = true,
    military2 = true,
    military3 = true,
    military4 = true,
    military5 = true,
    mission_raid_test = true,
}

function MissionController.parseMissionId(name)
    if type(name) ~= "string" then
        return "custom", nil, nil, 0
    end
    local ecoIdx = name:match("^mission(%d+)$")
    if ecoIdx then
        local idx = tonumber(ecoIdx)
        if idx and idx >= 1 and idx <= 5 then
            return "economic", idx, ECONOMIC_CAMPAIGN_PATH, 5
        end
    end
    local milIdx = name:match("^military(%d+)$")
    if milIdx then
        local idx = tonumber(milIdx)
        if idx and idx >= 1 and idx <= 5 then
            return "military", idx, MILITARY_CAMPAIGN_PATH, 5
        end
    end
    return "custom", nil, nil, 0
end

function MissionController.isValidMissionName(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    if not name:match("^[%w_]+$") then
        return false
    end
    if ALLOWED_MISSIONS[name] then
        return true
    end
    if package.loaded["saves.Missions." .. name] ~= nil then
        return true
    end
    if love and love.filesystem and love.filesystem.getInfo then
        local info = love.filesystem.getInfo("saves/Missions/" .. name .. ".lua")
        if info and info.type == "file" then
            return true
        end
    end
    return false
end

function MissionController:setMissionState(name)
    name = name or "mission1"
    if not MissionController.isValidMissionName(name) then
        error("Invalid mission name: " .. tostring(name))
    end
    self.missionName = name
    mission = require("saves.Missions." .. name)
    local _, parsedIdx = MissionController.parseMissionId(name)
    missionNumber = parsedIdx or tonumber(name:gsub("%D", ""))
    self.missionNumber = missionNumber
    if missionNumber then
        print("Mission number: " .. missionNumber)
    else
        print("Mission: " .. name)
    end
    _G.state.gold = mission.startGold
    self.goals = copyGoals(mission.goals or {})
    self.startDate = mission.startDate.year
    TimeController:setCurrentDate(mission.startDate.month, mission.startDate.year)
    if mission.timeLimit and mission.timeLimit > 0 then
        self.timeLimit = mission.startDate.year + mission.timeLimit
        self.NoTimeLimit = false
    else
        self.timeLimit = 0
        self.NoTimeLimit = true
    end
    self.startResources = mission.startResources or {}
    self.startFood = mission.startFood or {}
    self.startWeapon = copyWeaponTable(mission.startWeapon or {})
    self.startPopularity = mission.startPopularity ~= nil and mission.startPopularity or 50
    self.startPopulation = mission.startPopulation ~= nil and mission.startPopulation or 0
    self.startAnimals = mission.startAnimals or {}
    self.startBuildings = mission.startBuildings or {}
    self.lockedTradeResources = mission.lockedTradeResources or {}
    self.lockedTradeFood = mission.lockedTradeFood or {}
    self.lockedTradeWeapons = mission.lockedTradeWeapons or {}
    self.lockedProductionWeapons = mission.lockedProductionWeapons or mission.lockedWeapons or {}
    self.lockedBuildings = mission.lockedBuildings or {}
    self._pendingStartWeapons = copyWeaponTable(self.startWeapon)
    self._startWeaponsApplied = not hasPositiveWeapons(self._pendingStartWeapons)
    if _G.state then
        _G.state.popularity = self.startPopularity
    end
    if not self._startWeaponsApplied and _G.weaponpile and _G.weaponpile.list and #_G.weaponpile.list > 0 then
        self:setWeapons()
    end
    goldFromTax = 0
    goldFromTrade = 0
    self.goldFromTax = 0
    self.goldFromTrade = 0
    self.youWin = false
    self.youLose = false
    self.failReason = nil
    self.winOnAllWavesCleared = mission.winOnAllWavesCleared == true
    self.waves = mission.waves
    self.battleStats = createDefaultBattleStats()
    if _G.WaveController and _G.WaveController.setWaves then
        _G.WaveController:setWaves(mission.waves or {})
    end
    self.saved = false
    saved = false
end

function MissionController:fail(reason)
    if self.youWin or self.youLose then
        return false
    end
    self.youLose = true
    self.failReason = reason or "failed"
    if self.failReason == "lord_died" then
        self.goalsList = "DEFEATED! Your Lord has fallen."
    else
        self.goalsList = "DEFEATED!"
    end
    if _G.WaveController and _G.WaveController.stop then
        _G.WaveController:stop()
    end
    return true
end

function MissionController:win()
    if self.youLose or self.youWin then
        return false
    end
    self.youWin = true
    return true
end

function MissionController:setGoods()
    for key, value in pairs(self.startResources) do
        for _ = 1, value do
            _G.stockpile:store(key)
        end
    end
end

function MissionController:setFood()
    for key, value in pairs(self.startFood) do
        for _ = 1, value do
            _G.foodpile:store(key)
        end
    end
end

function MissionController:setWeapons()
    if self._startWeaponsApplied then
        return false
    end
    if self._pendingStartWeapons == nil then
        self._pendingStartWeapons = copyWeaponTable(self.startWeapon)
    end
    if not hasPositiveWeapons(self._pendingStartWeapons) then
        self._startWeaponsApplied = true
        return false
    end
    if not _G.weaponpile or not _G.weaponpile.store then
        return false
    end
    if _G.weaponpile.list ~= nil and #_G.weaponpile.list == 0 then
        return false
    end
    local storedAny = false
    local remainingTotal = 0
    for key, value in pairs(self._pendingStartWeapons) do
        if type(value) == "number" and value > 0 then
            local storedForKey = 0
            for _ = 1, math.floor(value) do
                if _G.weaponpile:store(key) then
                    storedForKey = storedForKey + 1
                    storedAny = true
                else
                    break
                end
            end
            local leftover = math.max(0, math.floor(value) - storedForKey)
            self._pendingStartWeapons[key] = leftover
            remainingTotal = remainingTotal + leftover
        end
    end
    if remainingTotal == 0 then
        self._startWeaponsApplied = true
    end
    return storedAny
end

function MissionController:getLockedProductionWeapons()
    return self.lockedProductionWeapons
end

function MissionController:getLockedTradeResources()
    return self.lockedTradeResources
end

function MissionController:getLockedTradeFood()
    return self.lockedTradeFood
end

function MissionController:getLockedTradeWeapons()
    return self.lockedTradeWeapons
end

function MissionController:getLockedBuildings()
    return self.lockedBuildings
end

function MissionController:getUnlockedMissions(track)
    local savePath = (track == "military") and MILITARY_CAMPAIGN_PATH or ECONOMIC_CAMPAIGN_PATH
    local loaded = self:loadCampaignData(savePath)
    local unlocked = { true, false, false, false, false }
    for i = 1, 5 do
        if loaded[i] == true then
            unlocked[i] = true
        end
    end
    return unlocked
end

function MissionController:getStructuredGoals()
    local out = {}
    if type(self.goals) ~= "table" then
        return out
    end
    local keys = sortGoalKeys(self.goals)
    for _, key in ipairs(keys) do
        local value = self.goals[key]
        if type(value) == "table" then
            local current = getGoalCurrentValue(self, value)
            local target = value.taskValue
            local done
            if self.youWin then
                done = (value.taskDone == true) or (type(target) == "number" and current >= target)
            elseif type(target) == "number" then
                done = current >= target
            else
                done = value.taskDone == true
            end
            out[#out + 1] = {
                key = key,
                resourceType = value.resourceType,
                taskResource = value.taskResource,
                label = value.taskText,
                current = current,
                target = target,
                done = done == true,
            }
        end
    end
    return out
end

function MissionController:subscribe()
    if self._telemetrySubscribed or not _G.bus or not _G.bus.on then
        return
    end
    local selfRef = self
    local onUnitKilled = _G.bus.on(Events.OnUnitKilled, function(victim, _killer)
        selfRef.battleStats = selfRef.battleStats or createDefaultBattleStats()
        if victim and victim.faction == Factions.ENEMY then
            selfRef.battleStats.raidersSlain = (selfRef.battleStats.raidersSlain or 0) + 1
        elseif victim and victim.faction == Factions.PLAYER then
            selfRef.battleStats.troopsLost = (selfRef.battleStats.troopsLost or 0) + 1
        end
    end)
    local onBuildingDestroyed = _G.bus.on(Events.OnBuildingDestroyed, function(_structure, noRefund)
        if noRefund == true then
            selfRef.battleStats = selfRef.battleStats or createDefaultBattleStats()
            selfRef.battleStats.structuresLost = (selfRef.battleStats.structuresLost or 0) + 1
        end
    end)
    local onWallBreached = _G.bus.on(Events.OnWallBreached, function(_structure)
        selfRef.battleStats = selfRef.battleStats or createDefaultBattleStats()
        selfRef.battleStats.wallsBreached = (selfRef.battleStats.wallsBreached or 0) + 1
    end)
    local onWaveSpawned = _G.bus.on(Events.OnWaveSpawned, function()
        selfRef.battleStats = selfRef.battleStats or createDefaultBattleStats()
        selfRef.battleStats.wavesSpawned = (selfRef.battleStats.wavesSpawned or 0) + 1
    end)
    self._eventHandles = {
        { Events.OnUnitKilled, onUnitKilled },
        { Events.OnBuildingDestroyed, onBuildingDestroyed },
        { Events.OnWallBreached, onWallBreached },
        { Events.OnWaveSpawned, onWaveSpawned },
    }
    self._telemetrySubscribed = true
end

function MissionController:unsubscribe()
    if not self._telemetrySubscribed then
        return
    end
    if _G.bus and _G.bus.off and self._eventHandles then
        for _, entry in ipairs(self._eventHandles) do
            if entry[2] then
                _G.bus.off(entry[1], entry[2])
            end
        end
    end
    self._eventHandles = {}
    self._telemetrySubscribed = false
end

_G.bus.on(Events.OnMarketSell, function(_, _, goldBeforeTrade, goldAfterTrade)
    goldFromTrade = goldFromTrade + ((goldAfterTrade or 0) - (goldBeforeTrade or 0))
end)

_G.bus.on(Events.OnTaxCollected, function(_, _, taxAmount)
    goldFromTax = goldFromTax + (taxAmount or 0)
end)

function MissionController:Display()
    if not self._startWeaponsApplied and _G.weaponpile and _G.weaponpile.list and #_G.weaponpile.list > 0 then
        self:setWeapons()
    end
    if not _G.state.missionNr and not self.missionName and not self.youLose and not self.winOnAllWavesCleared then return end
    if self.youLose then
        if self.failReason == "lord_died" then
            self.goalsList = "DEFEATED! Your Lord has fallen."
        else
            self.goalsList = "DEFEATED!"
        end
        return
    end
    if self.youWin == false then
        self.battleStats = self.battleStats or createDefaultBattleStats()
        self.battleStats.elapsedSeconds = (_G.WaveController and _G.WaveController.missionElapsed)
            or (_G.state and _G.state.gameTime) or 0
        self.goalsList = "Tasks: "
        for key, value in pairs(self.goals) do
            if value["resourceType"] ~= "buildings" and value["resourceType"] ~= "gold"
                and value["resourceType"] ~= "goldTax" and value["resourceType"] ~= "goldTrade"
                and value["resourceType"] ~= "tier" then
                local bucket = _G.state and _G.state[value["resourceType"]]
                local currentAmount = (bucket and bucket[value["taskResource"]]) or 0
                if key and currentAmount >= value["taskValue"] then
                    value["taskDone"] = true
                else
                    value["taskDone"] = false
                end
                if value["taskDone"] == false then
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] ..
                        currentAmount .. " / " .. value["taskValue"]
                else
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] .. "Done"
                end
            end
            if value["resourceType"] == "tier" then
                local currentTier = (_G.state and _G.state.tier) or 1
                local targetTier = value["taskValue"] or 1
                value["taskDone"] = currentTier >= targetTier
                if value["taskDone"] == false then
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] ..
                        tostring(currentTier) .. " / " .. tostring(targetTier)
                else
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] .. "Done"
                end
            end
            if value["resourceType"] == "gold" then
                local currentGold = (_G.state and _G.state.gold) or 0
                if currentGold >= value["taskValue"] then
                    value["taskDone"] = true
                else
                    value["taskDone"] = false
                end
                if value["taskDone"] == false then
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] ..
                        currentGold .. " / " .. value["taskValue"]
                else
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] .. "Done"
                end
            end
            if value["resourceType"] == "goldTax" then
                self.goldFromTax = goldFromTax
                if self.goldFromTax >= value["taskValue"] then
                    value["taskDone"] = true
                else
                    value["taskDone"] = false
                end
                if value["taskDone"] == false then
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] ..
                        self.goldFromTax .. " / " .. value["taskValue"]
                else
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] .. "Done"
                end
            end
            if value["resourceType"] == "goldTrade" then
                self.goldFromTrade = goldFromTrade
                if self.goldFromTrade >= value["taskValue"] then
                    value["taskDone"] = true
                else
                    value["taskDone"] = false
                end
                if value["taskDone"] == false then
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] ..
                        self.goldFromTrade .. " / " .. value["taskValue"]
                else
                    self.goalsList = self.goalsList
                        .. "\n" ..
                        value["taskText"] .. "Done"
                end
            end
            if value["resourceType"] == "buildings" then
                if _G.BuildingManager:count(value["taskResource"]) ~= nil then
                    if _G.BuildingManager:count(value["taskResource"]) >= value["taskValue"] then
                        value["taskDone"] = true
                        self.goalsList = self.goalsList ..
                            "\n" ..
                            "Build: " ..
                            value["taskResource"] ..
                            ":" .. "Done"
                    else
                        value["taskDone"] = false
                        self.goalsList = self.goalsList ..
                            "\n" ..
                            "Build: " ..
                            value["taskResource"] ..
                            ": " ..
                            tostring(_G.BuildingManager:count(value["taskResource"])) .. " / " .. value["taskValue"]
                    end
                end
            end
        end
        if (self.timeLimit) > 0 and self.NoTimeLimit == false then
            self.goalsList = self.goalsList .. "\n" ..
                "Time Left : " .. tostring(self.timeLimit - TimeController:getCurrentYear()) .. " years"
        end

        local goalsMet = false
        if next(self.goals) ~= nil then
            goalsMet = true
            for _, value in pairs(self.goals) do
                if value["taskDone"] == false then
                    goalsMet = false
                    break
                end
            end
        end
        if self.winOnAllWavesCleared then
            local allCleared = _G.WaveController and _G.WaveController.allWavesCleared
                and _G.WaveController:allWavesCleared() or false
            if next(self.goals) ~= nil then
                self.youWin = goalsMet and allCleared
            else
                self.youWin = allCleared
            end
        else
            self.youWin = goalsMet
        end
    end

    if self.youWin then
        self.goalsList = "VICTORY!" .. "\n" ..
            "keep playing or get back" .. "\n" .. "to the menu to play" .. "\n" .. "the next mission"

        if not (self.saved or saved) then
            local _, idx, savePath, maxMissions = MissionController.parseMissionId(self.missionName)
            if savePath ~= nil and idx ~= nil then
                local completed = self:loadCampaignData(savePath)
                for i = 1, maxMissions do
                    if completed[i] == nil then
                        completed[i] = false
                    end
                end
                completed[1] = true
                if idx < maxMissions then
                    completed[idx + 1] = true
                end
                local campaignData = {
                    currentMission = self.missionName,
                    missionsCompleted = completed,
                }
                local okSave, saveErr = pcall(bitser.dumpLoveFile, savePath, campaignData, true)
                if okSave then
                    print("Campaign data saved successfully.")
                else
                    print("Warning: failed to save campaign data: " .. tostring(saveErr))
                end
            end
            self.saved = true
            saved = true
            _G.bus.emit(Events.OnMissionCompleted, self.missionName)
        end
    elseif self.timeLimit - TimeController:getCurrentYear() <= 0 and self.NoTimeLimit == false then
        self:fail("time_limit")
        _G.bus.emit(Events.OnMissionFailed, "time_limit")
    end
end

function MissionController:loadCampaignData(filePath)
    local targetPath = filePath or ECONOMIC_CAMPAIGN_PATH
    if love.filesystem.getInfo(targetPath) == nil then
        print("No campaign progress yet!")
        return {}
    end
    local ok, campaignDataLoaded = pcall(bitser.loadLoveFile, targetPath)
    if not ok or type(campaignDataLoaded) ~= "table" then
        print("Warning: ignoring unreadable or malformed campaign data: " .. tostring(campaignDataLoaded))
        return {}
    end
    local rawCompleted = campaignDataLoaded.missionsCompleted
    if type(rawCompleted) ~= "table" then
        print("Warning: ignoring malformed missionsCompleted in campaign data")
        return {}
    end
    local sanitized = {}
    for k, v in pairs(rawCompleted) do
        if type(k) == "number" and k == k and k >= 1 and math.floor(k) == k and type(v) == "boolean" then
            sanitized[k] = v
        end
    end
    return sanitized
end

function MissionController:serialize()
    return {
        name = self.name,
        missionName = self.missionName,
        missionNumber = self.missionNumber or missionNumber,
        startDate = self.startDate,
        timeLimit = self.timeLimit,
        NoTimeLimit = self.NoTimeLimit == true,
        goals = copyGoals(self.goals),
        saved = (self.saved or saved) == true,
        goldFromTax = self.goldFromTax or 0,
        goldFromTrade = self.goldFromTrade or 0,
        youWin = self.youWin == true,
        youLose = self.youLose == true,
        failReason = self.failReason,
        winOnAllWavesCleared = self.winOnAllWavesCleared == true,
        lockedTradeResources = self.lockedTradeResources or {},
        lockedTradeFood = self.lockedTradeFood or {},
        lockedTradeWeapons = self.lockedTradeWeapons or {},
        lockedProductionWeapons = self.lockedProductionWeapons or {},
        lockedBuildings = self.lockedBuildings or {},
        startWeapon = copyWeaponTable(self.startWeapon),
        _pendingStartWeapons = self._pendingStartWeapons and copyWeaponTable(self._pendingStartWeapons) or nil,
        _startWeaponsApplied = self._startWeaponsApplied == true,
        battleStats = copyBattleStats(self.battleStats),
    }
end

function MissionController:deserialize(data)
    if type(data) ~= "table" then
        return
    end
    self.name = data.name or self.name
    if type(data.missionName) == "string" and data.missionName ~= "" then
        self.missionName = data.missionName
    elseif data.missionName == nil then
        self.missionName = nil
    end
    local restoredNumber = tonumber(data.missionNumber)
    if not restoredNumber and type(self.missionName) == "string" then
        restoredNumber = tonumber(self.missionName:gsub("%D", ""))
    end
    self.missionNumber = restoredNumber
    missionNumber = restoredNumber
    self.startDate = data.startDate or self.startDate
    if data.timeLimit ~= nil then
        self.timeLimit = tonumber(data.timeLimit) or 0
    end
    if data.NoTimeLimit ~= nil then
        self.NoTimeLimit = data.NoTimeLimit == true
    end
    if type(data.goals) == "table" then
        self.goals = copyGoals(data.goals)
    end
    if data.saved ~= nil then
        self.saved = data.saved == true
        saved = self.saved
    end
    self.goldFromTax = tonumber(data.goldFromTax) or 0
    self.goldFromTrade = tonumber(data.goldFromTrade) or 0
    goldFromTax = self.goldFromTax
    goldFromTrade = self.goldFromTrade
    self.youWin = data.youWin == true
    self.youLose = data.youLose == true
    self.failReason = data.failReason
    self.winOnAllWavesCleared = data.winOnAllWavesCleared == true
    if type(data.lockedTradeResources) == "table" then
        self.lockedTradeResources = data.lockedTradeResources
    end
    if type(data.lockedTradeFood) == "table" then
        self.lockedTradeFood = data.lockedTradeFood
    end
    if type(data.lockedTradeWeapons) == "table" then
        self.lockedTradeWeapons = data.lockedTradeWeapons
    end
    if type(data.lockedProductionWeapons) == "table" then
        self.lockedProductionWeapons = data.lockedProductionWeapons
    end
    if type(data.lockedBuildings) == "table" then
        self.lockedBuildings = data.lockedBuildings
    end
    if type(data.startWeapon) == "table" then
        self.startWeapon = copyWeaponTable(data.startWeapon)
    end
    if type(data._pendingStartWeapons) == "table" then
        self._pendingStartWeapons = copyWeaponTable(data._pendingStartWeapons)
    else
        self._pendingStartWeapons = nil
    end
    self._startWeaponsApplied = data._startWeaponsApplied == true
    if type(data.battleStats) == "table" then
        self.battleStats = copyBattleStats(data.battleStats)
    else
        self.battleStats = createDefaultBattleStats()
        if data.youWin == true then
            self.battleStats.continuedSandbox = true
        end
    end
end

local instance = MissionController:new()
instance:subscribe()

_G.bus.on(Events.OnMissionFailed, function(reason)
    instance:fail(reason)
end)

return instance
