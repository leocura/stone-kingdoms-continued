local TimeController = _G.class("TimeController")
local SID = require("objects.Controllers.LanguageController").lines
local SeasonCalendar = require("objects.Economy.SeasonCalendar")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local EconomyText = require("objects.Economy.EconomyText")
local SchemaDeserialize = require("objects.SchemaDeserialize")
TimeController.static.TIME_MONTHS = {
    SID.months.jan,
    SID.months.feb,
    SID.months.mar,
    SID.months.apr,
    SID.months.may,
    SID.months.jun,
    SID.months.jul,
    SID.months.aug,
    SID.months.sep,
    SID.months.oct,
    SID.months.nov,
    SID.months.dec,
}
TimeController.static.TIME_INTERVAL = 30
local LEVY_VARIANTS = { "rye", "rye_bread", "small_ale" }
function TimeController:initialize()
    self.timer = 0
    self.currentMonth = self.class.TIME_MONTHS[1]
    self.month = 1
    self.year = 1000
    self.activeShock = "none"
end

function TimeController:serialize()
    local data = {}

    data.timer = self.timer
    data.currentMonth = self.currentMonth
    data.month = self.month
    data.year = self.year
    data.activeShock = self.activeShock or "none"

    return data
end

local TIME_SCHEMA = {
    timer = { type = "number", min = 0, default = 0 },
    month = { type = "integer", coerceNumber = true, wrapMin = 1, wrapMax = 12, default = 1 },
    year = { type = "integer", min = 0, default = 1000 },
}

function TimeController:deserialize(data)
    if type(data) ~= "table" then
        self:initialize()
        return
    end
    SchemaDeserialize.apply(self, data, TIME_SCHEMA)
    self.currentMonth = self.class.TIME_MONTHS[self.month] or self.class.TIME_MONTHS[1]
    if type(data.activeShock) == "string"
        and SeasonCalendar.getShockDefinition(data.activeShock)
        and SeasonCalendar.isShockValidForSeason(data.activeShock, self:getSeason()) then
        self.activeShock = data.activeShock
    else
        self.activeShock = "none"
    end
end

function TimeController:getSeason()
    return SeasonCalendar.getSeasonForMonth(self.month)
end

function TimeController:getSeasonYieldMultiplier()
    return SeasonCalendar.getYieldMultiplier(self.month, self.activeShock)
end

function TimeController:getSeasonSpoilageMultiplier()
    return SeasonCalendar.getSpoilageMultiplier(self.month, self.activeShock)
end

function TimeController:setSeasonalShock(shockId)
    local resolved = shockId or "none"
    if not SeasonCalendar.getShockDefinition(resolved) then
        return false, "unknown_shock"
    end
    local season = self:getSeason()
    if resolved ~= "none" and not SeasonCalendar.isShockValidForSeason(resolved, season) then
        return false, "shock_season_mismatch"
    end
    local prevShock = self.activeShock or "none"
    self.activeShock = resolved
    if prevShock ~= resolved and _G.bus and _G.bus.emit then
        local Events = require("objects.Enums.Events")
        _G.bus.emit(Events.OnWeatherShock, resolved, season)
    end
    return true
end

function TimeController:clearSeasonalShock()
    local prevShock = self.activeShock or "none"
    self.activeShock = "none"
    if prevShock ~= "none" and _G.bus and _G.bus.emit then
        local Events = require("objects.Enums.Events")
        _G.bus.emit(Events.OnWeatherShock, "none", self:getSeason())
    end
end

function TimeController:setMonth(month)
    self.month = month
end

function TimeController:setCurrentMonth(month)
    self.currentMonth = self.class.TIME_MONTHS[month]
end

function TimeController:setCurrentYear(year)
    self.year = year
end

function TimeController:getCurrentMonth()
    return self.currentMonth
end

function TimeController:getCurrentYear()
    return self.year
end

function TimeController:setCurrentDate(month, year)
    local rawMonth = tonumber(month)
    if not SchemaDeserialize.isFiniteNumber(rawMonth) then
        rawMonth = 1
    end
    local normalizedMonth = ((math.floor(rawMonth) - 1) % 12) + 1
    self:setMonth(normalizedMonth)
    self:setCurrentMonth(normalizedMonth)
    self:setCurrentYear(year)
    return self.year
end

function TimeController:maybeScheduleLevy()
    if self.month ~= 6 and self.month ~= 12 then
        return nil
    end
    if #FeudalLevyController.getActiveLevies() > 0 then
        return nil
    end
    local year = self.year or 1000
    local elapsedYears = math.max(0, year - 1000)
    local halfYearIndex = (elapsedYears * 2) + (self.month == 12 and 2 or 1)
    local variantId = LEVY_VARIANTS[((halfYearIndex - 1) % #LEVY_VARIANTS) + 1]
    return FeudalLevyController.scheduleLevy({
        label = EconomyText.format("levies.scheduledLabel", "Royal Levy (Year %d)", year),
        gold = math.min(200, 20 + elapsedYears * 15),
        variantId = variantId,
        amount = math.min(30, 5 + elapsedYears * 3),
        monthsDue = 4,
        penalty = 2,
    })
end

function TimeController:update()
    self.timer = self.timer + _G.dt
    if self.timer >= self.class.TIME_INTERVAL then
        local prevSeason = self:getSeason()
        local prevShock = self.activeShock or "none"
        self:setMonth(self.month + 1)
        self:setCurrentMonth(self.month)
        if self.month > 12 then
            self:setCurrentMonth(1)
            self:setMonth(1)
            self:setCurrentYear(self.year + 1)
        end

        local newSeason = self:getSeason()
        if self.activeShock and self.activeShock ~= "none"
            and not SeasonCalendar.isShockValidForSeason(self.activeShock, newSeason) then
            self.activeShock = "none"
        end
        local Events = require("objects.Enums.Events")
        if newSeason ~= prevSeason and _G.bus and _G.bus.emit then
            _G.bus.emit(Events.OnSeasonChanged, newSeason, self.month, self.year)
        end
        if (self.activeShock or "none") ~= prevShock and _G.bus and _G.bus.emit then
            _G.bus.emit(Events.OnWeatherShock, self.activeShock or "none", newSeason)
        end

        if _G.LedgerController and _G.LedgerController.applySpoilage then
            local spoiled = _G.LedgerController:applySpoilage(1.0, self:getSeasonSpoilageMultiplier())
            if _G.LedgerController.syncPhysicalSpoilage then
                _G.LedgerController:syncPhysicalSpoilage(spoiled)
            end
        end
        FiefTradeNetwork.tickMonth()
        FeudalLevyController.tickMonth()
        self:maybeScheduleLevy()

        if _G.BuildingManager and _G.BuildingManager.getPlayerBuildings then
            local wheatFarms = _G.BuildingManager.buildings and _G.BuildingManager.buildings["WheatFarm"]
                and _G.BuildingManager:getPlayerBuildings("WheatFarm") or nil
            if not wheatFarms and not _G.BuildingManager.buildings then
                wheatFarms = _G.BuildingManager:getPlayerBuildings("WheatFarm")
            end
            if type(wheatFarms) == "table" then
                for _, farm in ipairs(wheatFarms) do
                    if farm and (farm.isFallow or farm.wheatWorker == nil) and farm.getPlotId then
                        AgronomySystem.restPlot(farm:getPlotId())
                    end
                end
            end
        end

        -- Dispatch in-game time changed event
        _G.bus.emit(Events.OnInGameTimeChanged, self.year, self.month)

        -- Preserve overshoot across monthly ticks
        self.timer = math.max(0, self.timer - self.class.TIME_INTERVAL)
    end
end

return TimeController:new()
