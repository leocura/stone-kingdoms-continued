local actionBar = require("states.ui.ActionBar")
local DefaultRationController = require("objects.Controllers.RationController")
local Events = require "objects.Enums.Events"
local GameContext = require("objects.GameContext")
local SchemaDeserialize = require("objects.SchemaDeserialize")

local function clamp(x, min, max)
    return x < min and min or (x > max and max or x)
end

local PopularityController = _G.class("PopularityController")
PopularityController.static.POPULARITY_INTERVAL = 3
PopularityController.static.LEVY_PENALTY_INTERVAL = 30

function PopularityController:bindContext(ctx)
    self.ctx = ctx
    local taxCtrl = self:getTaxController()
    if taxCtrl and taxCtrl.moodFactor ~= nil then
        self.moodTaxFactor = taxCtrl.moodFactor
    end
    local rationCtrl = self:getRationController()
    if rationCtrl then
        local foodFactor = rationCtrl.moodFoodFactor
        if foodFactor == nil then
            foodFactor = rationCtrl.moodFactor
        end
        if foodFactor ~= nil then
            self.moodFoodFactor = foodFactor
        end
    end
    return self
end

function PopularityController:getState()
    return GameContext.resolveState(self)
end

function PopularityController:getTaxController()
    return GameContext.resolveService(self, "TaxController")
end

function PopularityController:getRationController()
    local rationCtrl = GameContext.resolveService(self, "RationController")
    if rationCtrl ~= nil then
        return rationCtrl
    end
    if self.ctx and not self.ctx.fallbackToGlobals then
        return nil
    end
    return DefaultRationController
end

function PopularityController:getAleController()
    return GameContext.resolveService(self, "AleController")
end

function PopularityController:getReligionController()
    return GameContext.resolveService(self, "ReligionController")
end

function PopularityController:getBuildingManager()
    return GameContext.resolveService(self, "BuildingManager")
end

function PopularityController:initialize(ctx)
    if ctx ~= nil then
        self.ctx = ctx
    end
    self.timer = self.class.POPULARITY_INTERVAL
    self.levyPenaltyTimer = self.class.LEVY_PENALTY_INTERVAL
    local rationCtrl = self:getRationController()
    local taxCtrl = self:getTaxController()
    self.moodFoodFactor = rationCtrl and (rationCtrl.moodFoodFactor or rationCtrl.moodFactor) or 0
    self.moodTaxFactor = taxCtrl and taxCtrl.moodFactor or 0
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

local POPULARITY_SCHEMA = {
    moodFoodFactor = { type = "number", min = -24, max = 24, default = 0 },
    moodTaxFactor = { type = "number", min = -24, max = 24, default = 0 },
    fearFactor = { type = "number", min = -5, max = 5, default = 0 },
}

function PopularityController:deserialize(data)
    if type(data) ~= "table" then
        self:initialize()
        return
    end
    SchemaDeserialize.apply(self, data, POPULARITY_SCHEMA)
    self.levyPenaltyTimer = self.class.LEVY_PENALTY_INTERVAL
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
    local buildingManager = self:getBuildingManager()
    local state = self:getState()
    if not buildingManager or not state then
        return self.fearFactor or 0
    end
    local positiveCount = buildingManager:getCountOfPositiveBuildings()
    local negativeCount = buildingManager.getCountOfNegativeBuildings and
        buildingManager:getCountOfNegativeBuildings() or 0
    local net = positiveCount - negativeCount
    if net > 0 then
        local popPenalty = math.max(0, math.ceil((state.population or 0) / 16) - 1)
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
    if self:getBuildingManager() and self:getState() then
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
    local rationCtrl = self:getRationController()
    local aleCtrl = self:getAleController()
    local rationProd = (rationCtrl and rationCtrl.getVariantProductivityBonus)
        and rationCtrl:getVariantProductivityBonus() or 0
    local tierProd = (rationCtrl and rationCtrl.getTierProductivityDelta)
        and rationCtrl:getTierProductivityDelta() or 0
    local aleProd = (aleCtrl and aleCtrl.getVariantProductivityBonus)
        and aleCtrl:getVariantProductivityBonus() or 0
    return clamp(base + rationProd + tierProd + aleProd, 0.5, 1.75)
end

function PopularityController:getCombatStrengthMultiplier()
    local fear = self:getFearFactor()
    local rationCtrl = self:getRationController()
    local garrisonMult = (rationCtrl and rationCtrl.getGarrisonMoraleMultiplier)
        and rationCtrl:getGarrisonMoraleMultiplier() or 1.0
    return (1.0 + (0.05 * fear)) * garrisonMult
end

function PopularityController:update()
    local state = self:getState()
    if not state then return end
    local popularityOldValue = state.popularity
    local campfire = GameContext.resolveService(self, "campfireFloatPop")
    if not campfire then return end
    self.timer = self.timer + _G.dt
    if self.timer >= self.class.POPULARITY_INTERVAL then
        local taxCtrl = self:getTaxController()
        local rationCtrl = self:getRationController()
        local aleCtrl = self:getAleController()
        local religionCtrl = self:getReligionController()
        local tax = taxCtrl and taxCtrl:getMoodFactor() or 0
        local rations = rationCtrl and rationCtrl:getMoodLevel() or 0
        local _, ale = 0, 0
        if aleCtrl then
            _, ale = aleCtrl:getAleCoverageStats()
        end
        local _, religion = 0, 0
        if religionCtrl then
            _, religion = religionCtrl:getCoverageStats()
        end
        local fearFactor = math.floor(self:calculateFearFactor())
        self.fearFactor = fearFactor
        local FeudalLevyController = require("objects.Economy.FeudalLevyController")
        local levyPenalty = FeudalLevyController.getOverduePenalty()
        local appliedLevyPenalty = 0
        local levyInterval = self.class.LEVY_PENALTY_INTERVAL or 30
        if levyPenalty > 0 then
            if self.levyPenaltyTimer == nil then
                self.levyPenaltyTimer = levyInterval
            else
                self.levyPenaltyTimer = self.levyPenaltyTimer + self.class.POPULARITY_INTERVAL
            end
            if self.levyPenaltyTimer >= levyInterval then
                appliedLevyPenalty = levyPenalty
                self.levyPenaltyTimer = self.levyPenaltyTimer - levyInterval
                if self.levyPenaltyTimer >= levyInterval then
                    self.levyPenaltyTimer = 0
                end
            end
        else
            self.levyPenaltyTimer = levyInterval
        end
        local rate = tax + rations + fearFactor + ale + religion - appliedLevyPenalty
        self.effects["levyPenalty"] = -levyPenalty
        self.effects["tax"] = tax
        self.effects["rations"] = rations
        self.effects["positiveBuildings"] = fearFactor
        self.effects["fearFactor"] = fearFactor
        self.effects["ale"] = ale
        self.effects["religion"] = religion
        state.popularity = clamp(state.popularity + rate, 0, 100)
        if popularityOldValue ~= state.popularity then
            _G.bus.emit(Events.OnPopulationChange, popularityOldValue, state.popularity)
        end
        local bar = GameContext.resolveService(self, "ActionBar") or actionBar
        if bar and bar.updatePopularityCount then
            bar:updatePopularityCount()
        end
        self.timer = 0
        local x = state.popularity
        if state.popularity >= 50 then
            self.speedPopModifier = ((100 - x) / 25) * ((100 - x) / 25) * ((100 - x) / 25) * 0.08 + 0.09
        else
            self.speedPopModifier = ((x) / 50) * ((x) / 10) * 0.08 + 0.1
        end
        if self.previousSpeedPopModifier ~= self.speedPopModifier then
            campfire:updateSpeed(self.speedPopModifier)
        end
        self.previousSpeedPopModifier = self.speedPopModifier
    end
end

return PopularityController:new()
