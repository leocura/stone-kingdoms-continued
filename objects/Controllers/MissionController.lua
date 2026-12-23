local MissionController = _G.class('MissionController')
local FOOD = require("objects.Enums.Food")
local RESOURCES = require("objects.Enums.Resources")
local WEAPON = require("objects.Enums.Weapon")
local TimeController = require("objects.Controllers.TimeController")
local Events = require("objects.Enums.Events")
local bitser = require("libraries.bitser")
local path = "CampaignData.bin"

local missionNumber
local mission
local missionsCompletedLoaded = { false, false, false, false, false }
local goldFromTax = 0
local goldFromTrade = 0
local saved = false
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
    mission_raid_test = true,
}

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
    missionNumber = tonumber(name:gsub("%D", ""))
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
        self.goalsList = "Tasks: "
        for key, value in pairs(self.goals) do
            if value["resourceType"] ~= "buildings" and value["resourceType"] ~= "gold" and value["resourceType"] ~= "goldTax" and value["resourceType"] ~= "goldTrade" then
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
            missionsCompletedLoaded = self:loadCampaignData(path)
            local completedNum = self.missionNumber or missionNumber
            if completedNum then
                missionsCompletedLoaded[completedNum + 1] = true
            end
            local campaignData = {
                currentMission = self.missionName,
                missionsCompleted = missionsCompletedLoaded,
            }
            local okSave, saveErr = pcall(bitser.dumpLoveFile, path, campaignData, true)
            if okSave then
                print("Campaign data saved successfully.")
            else
                print("Warning: failed to save campaign data: " .. tostring(saveErr))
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
    local targetPath = filePath or path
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
end

local instance = MissionController:new()

_G.bus.on(Events.OnMissionFailed, function(reason)
    instance:fail(reason)
end)

return instance
