local actionBar = require("states.ui.ActionBar")
local SchemaDeserialize = require("objects.SchemaDeserialize")

local ALE_SCHEMA = {
    servedAleMorale = { type = "number", default = 0 },
    servedAleProductivity = { type = "number", default = 0 },
}

local COVERED_POPULATION_PER_INN = 30
local UPDATE_PERIOD = 1

local AleController = _G.class("AleController")
function AleController:initialize()
    self.registeredInns = {}
    self.updateTimer = UPDATE_PERIOD
    self.servedAleMorale = 0
    self.servedAleProductivity = 0
end

function AleController:serialize()
    return {
        servedAleMorale = self.servedAleMorale or 0,
        servedAleProductivity = self.servedAleProductivity or 0,
    }
end

function AleController:deserialize(data)
    SchemaDeserialize.apply(self, type(data) == "table" and data or {}, ALE_SCHEMA)
end

function AleController:recordServedAleModifiers(mods)
    if type(mods) ~= "table" then
        return
    end
    self.servedAleMorale = mods.weightedMorale or 0
    self.servedAleProductivity = mods.weightedProductivity or 0
end

function AleController:getVariantMoodBonus()
    if self:getActiveInnCount() <= 0 then
        return 0
    end
    local raw = self.servedAleMorale or 0
    if raw <= 0 then
        return 0
    end
    return math.floor(raw + 0.5)
end

function AleController:getVariantProductivityBonus()
    if self:getActiveInnCount() <= 0 then
        return 0
    end
    return self.servedAleProductivity or 0
end

function AleController:registerInn(inn)
    self.registeredInns[inn] = inn
end

function AleController:removeInn(inn)
    self.registeredInns[inn] = nil
end

function AleController:update()
    if self.updateTimer >= UPDATE_PERIOD then
        self.updateTimer = 0
        local coverage, bonus = self:getAleCoverageStats()
        actionBar:updateAleCoverage(coverage, bonus)
    else
        self.updateTimer = self.updateTimer + _G.dt
    end
end

function AleController:getActiveInnCount()
    local activeInns = 0
    for _, registeredInn in pairs(self.registeredInns) do
        if registeredInn and registeredInn.partyObj and registeredInn.partyObj.animated then
            activeInns = activeInns + 1
        end
    end
    return activeInns
end

function AleController:getCoverage()
    local population = _G.state and _G.state.population or 0
    if population <= 0 then
        return 0
    end
    return math.min(1.0, self:getActiveInnCount() * COVERED_POPULATION_PER_INN / population) * 100
end

function AleController:getAleCoverageStats()
    local coverage = self:getCoverage()
    local bonus = 0
    if coverage >= 100 then
        bonus = 4
    elseif coverage >= 75 then
        bonus = 3
    elseif coverage >= 50 then
        bonus = 2
    elseif coverage >= 25 then
        bonus = 1
    end
    if bonus > 0 then
        bonus = bonus + self:getVariantMoodBonus()
    end
    return coverage, bonus
end

return AleController:new()
