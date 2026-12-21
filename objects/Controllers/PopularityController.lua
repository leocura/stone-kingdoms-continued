local actionBar = require("states.ui.ActionBar")
local RationController = require("objects.Controllers.RationController")
local Events = require "objects.Enums.Events"

local function clamp(x, min, max)
    return x < min and min or (x > max and max or x)
end

local PopularityController = _G.class("PopularityController")
PopularityController.static.POPULARITY_INTERVAL = 3
function PopularityController:initialize()
    self.timer = self.class.POPULARITY_INTERVAL
    self.moodFoodFactor = RationController.moodFactor
    self.moodTaxFactor = _G.TaxController.moodFactor
    self.speedPopModifier = 2
    self.previousSpeedPopModifier = 2
    self.fearFactor = 0
    self.effects = {
        tax = 0,
        rations = 0,
        positiveBuildings = 0,
        fearFactor = 0,
        ale = 0,
        religion = 0
    }
end

function PopularityController:serialize()
    local data = {}

    data.moodFoodFactor = self.moodFoodFactor
    data.moodTaxFactor = self.moodTaxFactor
    data.fearFactor = self.fearFactor

    return data
end

function PopularityController:deserialize(data)
    for k, v in pairs(data) do
        self[k] = v
    end
    self.fearFactor = data.fearFactor or 0
    self.effects = {
        tax = 0,
        rations = 0,
        positiveBuildings = self.fearFactor,
        fearFactor = self.fearFactor,
        ale = 0,
        religion = 0
    }
    self.timer = self.class.POPULARITY_INTERVAL
end

function PopularityController:calculateFearFactor()
    if not _G.BuildingManager or not _G.state then
        return self.fearFactor or 0
    end
    local positiveCount = _G.BuildingManager:getCountOfPositiveBuildings()
    local negativeCount = _G.BuildingManager.getCountOfNegativeBuildings and
        _G.BuildingManager:getCountOfNegativeBuildings() or 0
    local net = positiveCount - negativeCount
    if net > 0 then
        local popPenalty = math.max(0, math.ceil((_G.state.population or 0) / 16) - 1)
        return clamp(math.max(0, net - popPenalty), 0, 5)
    elseif net < 0 then
        return clamp(net, -5, 0)
    end
    return 0
end

function PopularityController:calculatePositiveBuildingPopularity()
    return self:calculateFearFactor()
end

function PopularityController:getFearFactor()
    if _G.BuildingManager and _G.state then
        self.fearFactor = self:calculateFearFactor()
    end
    return self.fearFactor or 0
end

function PopularityController:getProductivityMultiplier()
    local fear = self:getFearFactor()
    local base = 1.0
    if fear > 0 then
        base = 1.0 - (0.05 * fear)
    elseif fear < 0 then
        base = 1.0 - (0.10 * fear)
    end
    local rationProd = RationController.getVariantProductivityBonus
        and RationController:getVariantProductivityBonus() or 0
    local tierProd = RationController.getTierProductivityDelta
        and RationController:getTierProductivityDelta() or 0
    local aleProd = (_G.AleController and _G.AleController.getVariantProductivityBonus)
        and _G.AleController:getVariantProductivityBonus() or 0
    return clamp(base + rationProd + tierProd + aleProd, 0.5, 1.75)
end

function PopularityController:getCombatStrengthMultiplier()
    local fear = self:getFearFactor()
    local garrisonMult = RationController.getGarrisonMoraleMultiplier
        and RationController:getGarrisonMoraleMultiplier() or 1.0
    return (1.0 + (0.05 * fear)) * garrisonMult
end

function PopularityController:update()
    local popularityOldValue = _G.state.popularity
    if not _G.campfireFloatPop then return end
    self.timer = self.timer + _G.dt
    if self.timer >= self.class.POPULARITY_INTERVAL then
        local tax = _G.TaxController:getMoodFactor()
        local rations = RationController:getMoodLevel()
        local _, ale = _G.AleController:getAleCoverageStats()
        local _, religion = _G.ReligionController:getCoverageStats()
        local fearFactor = math.floor(self:calculateFearFactor())
        self.fearFactor = fearFactor
        local FeudalLevyController = require("objects.Economy.FeudalLevyController")
        local levyPenalty = FeudalLevyController.getOverduePenalty()
        local rate = tax + rations + fearFactor + ale + religion - levyPenalty
        self.effects["levyPenalty"] = -levyPenalty
        self.effects["tax"] = tax
        self.effects["rations"] = rations
        self.effects["positiveBuildings"] = fearFactor
        self.effects["fearFactor"] = fearFactor
        self.effects["ale"] = ale
        self.effects["religion"] = religion
        _G.state.popularity = clamp(_G.state.popularity + rate, 0, 100)
        if popularityOldValue ~= _G.state.popularity then
            _G.bus.emit(Events.OnPopulationChange, popularityOldValue, _G.state.popularity)
        end
        actionBar:updatePopularityCount()
        self.timer = 0
        local x = _G.state.popularity
        if _G.state.popularity >= 50 then
            self.speedPopModifier = ((100 - x) / 25) * ((100 - x) / 25) * ((100 - x) / 25) * 0.08 + 0.09
        else
            self.speedPopModifier = ((x) / 50) * ((x) / 10) * 0.08 + 0.1
        end
        if self.previousSpeedPopModifier ~= self.speedPopModifier then
            _G.campfireFloatPop:updateSpeed(self.speedPopModifier)
        end
        self.previousSpeedPopModifier = self.speedPopModifier
    end
end

return PopularityController:new()
