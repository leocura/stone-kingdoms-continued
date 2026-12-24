local actionBar = require("states.ui.ActionBar")
local TaxController = _G.class("TaxController")
local Events = require "objects.Enums.Events"
local SID = require("objects.Controllers.LanguageController").lines
local SchemaDeserialize = require("objects.SchemaDeserialize")

local TAXES = require("objects.Enums.Taxes")

local taxMapping = {
    [TAXES.GenerousBribe] = SID.taxes.generousBribe,
    [TAXES.LargeBribe] = SID.taxes.largeBribe,
    [TAXES.SmallBribe] = SID.taxes.smallBribe,
    [TAXES.NoTaxes] = SID.taxes.no,
    [TAXES.LowTaxes] = SID.taxes.low,
    [TAXES.AverageTaxes] = SID.taxes.avg,
    [TAXES.HighTaxes] = SID.taxes.high,
    [TAXES.MeanTaxes] = SID.taxes.mean,
    [TAXES.ExtortionateTaxes] = SID.taxes.extra,
    [TAXES.DownrightCruelTaxes] = SID.taxes.downrightCruel,
}

local TAX_OPTION_INDEX = {
    [TAXES.GenerousBribe] = 1,
    [TAXES.LargeBribe] = 2,
    [TAXES.SmallBribe] = 3,
    [TAXES.NoTaxes] = 4,
    [TAXES.LowTaxes] = 5,
    [TAXES.AverageTaxes] = 6,
    [TAXES.HighTaxes] = 7,
    [TAXES.MeanTaxes] = 8,
    [TAXES.ExtortionateTaxes] = 9,
    [TAXES.DownrightCruelTaxes] = 10,
}

TaxController.static.TAX_LEVELS = {
    [TAXES.GenerousBribe] = -1.0,
    [TAXES.LargeBribe] = -0.8,
    [TAXES.SmallBribe] = -0.6,
    [TAXES.NoTaxes] = 0,
    [TAXES.LowTaxes] = 0.6,
    [TAXES.AverageTaxes] = 0.8,
    [TAXES.HighTaxes] = 1.0,
    [TAXES.MeanTaxes] = 1.2,
    [TAXES.ExtortionateTaxes] = 1.4,
    [TAXES.DownrightCruelTaxes] = 1.6
}
TaxController.static.TAX_MOOD_LEVELS = {
    [TAXES.GenerousBribe] = 7,
    [TAXES.LargeBribe] = 5,
    [TAXES.SmallBribe] = 3,
    [TAXES.NoTaxes] = 0,
    [TAXES.LowTaxes] = -2,
    [TAXES.AverageTaxes] = -4,
    [TAXES.HighTaxes] = -6,
    [TAXES.MeanTaxes] = -8,
    [TAXES.ExtortionateTaxes] = -12,
    [TAXES.DownrightCruelTaxes] = -16,
}
TaxController.static.TAX_INTERVAL = 30
function TaxController:initialize()
    self.taxLevel = self.class.TAX_LEVELS.NoTaxes
    self.timer = 0
    self.taxText = SID.taxes.no
    self.goldFactor = 0
    self.moodFactor = 0
    self.taxOption = 4
    self.autoTax = false
end

function TaxController:serialize()
    local data = {}

    data.taxLevel = self.taxLevel
    data.timer = self.timer
    data.taxText = self.taxText
    data.goldFactor = self.goldFactor
    data.moodFactor = self.moodFactor
    data.taxOption = self.taxOption
    data.autoTax = self.autoTax

    return data
end

local TAX_SCHEMA = {
    taxLevel = { type = "number", min = -1.0, max = 1.6, default = 0 },
    timer = { type = "number", min = 0, default = 0 },
    taxText = { type = "string", default = SID.taxes.no },
    goldFactor = { type = "number", min = -1.0, max = 1.6, default = 0 },
    moodFactor = { type = "number", min = -24, max = 24, default = 0 },
    taxOption = { type = "integer", min = 1, max = 10, default = 4 },
    autoTax = { type = "boolean", default = false },
}

function TaxController:deserialize(data)
    if type(data) ~= "table" then
        self:initialize()
        return
    end
    SchemaDeserialize.apply(self, data, TAX_SCHEMA)
    local savedAutoTax = self.autoTax
    local elements = require("states.ui.keep.keep_tax")
    if elements and elements.SetTax then
        elements.SetTax(self.taxOption)
    end
    self.autoTax = savedAutoTax
end

function TaxController:setTaxLevel(level)
    self.taxLevel = self.class.TAX_LEVELS[level] or 0
    self.taxText = taxMapping[level] or SID.taxes.no
    self.goldFactor = self.taxLevel
    self.moodFactor = self.class.TAX_MOOD_LEVELS[level] or 0
    self.taxOption = TAX_OPTION_INDEX[level] or 4
end

function TaxController:getTaxLevel()
    return self.taxLevel
end

-- Returns how much gold will be taken/given at next month
function TaxController:getNextTaxSize()
    return math.round(self:getWorkers() * self.goldFactor, 0)
end

-- Returns progress to next tax handout
function TaxController:getTaxProgress()
    return math.round((self.timer * 100) / self.class.TAX_INTERVAL, 2)
end

function TaxController:getMoodFactor()
    return self.moodFactor
end

function TaxController:getWorkers()
    local pop = (_G.state and _G.state.population) or 0
    local peasants = (_G.campfire and _G.campfire.peasants) or 0
    return math.max(0, pop - peasants)
end

function TaxController:update()
    local goldBeforeTax = _G.state.gold
    local elements = require("states.ui.keep.keep_tax")
    self.timer = self.timer + _G.dt
    if _G.state.gold < (math.round(math.max(0, self:getWorkers()) * self.goldFactor, 0) * -1) then
        local wasAutoTax = self.autoTax
        self:setTaxLevel(TAXES.NoTaxes)
        if elements and elements.SetTax then
            elements.SetTax(4)
        end
        self.autoTax = wasAutoTax
    end
    if self.timer >= self.class.TAX_INTERVAL then
        local collectedMoodFactor = self.moodFactor
        local collectedGoldFactor = self.goldFactor
        local collectedAmount = 0
        if collectedGoldFactor ~= 0 then
            collectedAmount = math.round(self:getWorkers() * collectedGoldFactor, 0)
            _G.state.gold = _G.state.gold + collectedAmount
        end
        self.timer = 0
        if elements then
            if elements.tax then
                elements.tax:SetText({ {
                    color = { 0, 0, 0, 1 }
                }, self.taxText })
            end
            if elements.population then
                elements.population:SetText({ {
                    color = { 0, 0, 0, 1 }
                }, _G.state.population })
            end
            if elements.gold then
                elements.gold:SetText({ {
                    color = { 0, 0, 0, 1 }
                }, collectedAmount })
            end
        end
        local goldAfterTax = _G.state.gold
        if goldBeforeTax ~= goldAfterTax then
            _G.bus.emit(Events.OnTaxCollected, collectedMoodFactor, collectedGoldFactor, collectedAmount)
            _G.bus.emit(Events.OnGoldChanged, goldBeforeTax, _G.state.gold)
            actionBar:updateGoldCount()
        end
        if self.autoTax then
            local nextLevel, nextOption
            if _G.state.popularity >= 66 then
                nextLevel, nextOption = TAXES.DownrightCruelTaxes, 10
            elseif _G.state.popularity >= 62 then
                nextLevel, nextOption = TAXES.ExtortionateTaxes, 9
            elseif _G.state.popularity >= 58 then
                nextLevel, nextOption = TAXES.MeanTaxes, 8
            elseif _G.state.popularity >= 56 then
                nextLevel, nextOption = TAXES.HighTaxes, 7
            elseif _G.state.popularity >= 54 then
                nextLevel, nextOption = TAXES.AverageTaxes, 6
            elseif _G.state.popularity >= 52 then
                nextLevel, nextOption = TAXES.LowTaxes, 5
            else
                nextLevel, nextOption = TAXES.NoTaxes, 4
            end
            self:setTaxLevel(nextLevel)
            if elements and elements.SetTax then
                elements.SetTax(nextOption)
            end
            self.autoTax = true
        end
    end
end

return TaxController:new()
