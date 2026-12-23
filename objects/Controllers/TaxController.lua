local actionBar = require("states.ui.ActionBar")
local TaxController = _G.class("TaxController")
local Events = require "objects.Enums.Events"
local SID = require("objects.Controllers.LanguageController").lines
local SchemaDeserialize = require("objects.SchemaDeserialize")
local goldAfterTax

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
    local elements = require("states.ui.keep.keep_tax")
    if elements and elements.SetTax then
        elements.SetTax(self.taxOption)
    end
end

function TaxController:setTaxLevel(level)
    self.taxLevel = self.class.TAX_LEVELS[level]
    self.taxText = taxMapping[level]
end

function TaxController:getTaxLevel()
    return self.taxLevel
end

-- Returns how much gold will be taken/given at next month
function TaxController:getNextTaxSize()
    return math.round(_G.state.population * self.taxLevel, 0)
end

-- Returns progress to next tax handout
function TaxController:getTaxProgress()
    return math.round((self.timer * 100) / self.class.TAX_INTERVAL, 2)
end

function TaxController:getMoodFactor()
    return self.moodFactor
end

function TaxController:getWorkers()
    return _G.state.population - _G.campfire.peasants
end

function TaxController:update()
    local goldBeforeTax = _G.state.gold
    local elements = require("states.ui.keep.keep_tax")
    self.timer = self.timer + _G.dt
    if _G.state.gold < (math.round(math.max(0, self:getWorkers()) * self.goldFactor, 0) * -1) then
        _G.TaxController:setTaxLevel(TAXES.NoTaxes)
        elements.SetTax(4)
    end
    if self.timer >= self.class.TAX_INTERVAL then
        if self.goldFactor ~= 0 then
            _G.state.gold = _G.state.gold + math.round((_G.TaxController:getWorkers()) * self.goldFactor, 0)
        end
        self.timer = 0
        elements.tax:SetText({ {
            color = { 0, 0, 0, 1 }
        }, self.taxText })
        elements.population:SetText({ {
            color = { 0, 0, 0, 1 }
        }, _G.state.population })
        elements.gold:SetText({ {
            color = { 0, 0, 0, 1 }
        }, math.round((_G.TaxController:getWorkers()) * self.goldFactor, 0) })
        if _G.TaxController.autoTax then
            if _G.state.popularity >= 66 then
                _G.TaxController:setTaxLevel(TAXES.DownrightCruelTaxes)
                elements.SetTax(10)
            end
            if _G.state.popularity >= 62 and _G.state.popularity < 66 then
                _G.TaxController:setTaxLevel(TAXES.ExtortionateTaxes)
                elements.SetTax(9)
            end
            if _G.state.popularity >= 58 and _G.state.popularity < 62 then
                _G.TaxController:setTaxLevel(TAXES.MeanTaxes)
                elements.SetTax(8)
            end
            if _G.state.popularity >= 56 and _G.state.popularity < 58 then
                _G.TaxController:setTaxLevel(TAXES.HighTaxes)
                elements.SetTax(7)
            end
            if _G.state.popularity >= 54 and _G.state.popularity < 56 then
                _G.TaxController:setTaxLevel(TAXES.AverageTaxes)
                elements.SetTax(6)
            end
            if _G.state.popularity >= 52 and _G.state.popularity < 54 then
                _G.TaxController:setTaxLevel(TAXES.LowTaxes)
                elements.SetTax(5)
            end
            if _G.state.popularity < 52 then
                _G.TaxController:setTaxLevel(TAXES.NoTaxes)
                elements.SetTax(4)
            end
        end
        goldAfterTax = _G.state.gold
        if goldBeforeTax ~= goldAfterTax then
            _G.bus.emit(Events.OnTaxCollected, self.moodFactor, self.goldFactor,
                math.round((_G.TaxController:getWorkers()) * self.goldFactor, 0))
            _G.bus.emit(Events.OnGoldChanged, goldBeforeTax, _G.state.gold)
            actionBar:updateGoldCount()
        end
    end
end

return TaxController:new()
