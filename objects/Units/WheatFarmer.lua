local Worker = require("objects.Units.Worker")
local ProductionChains = require("objects.Economy.ProductionChains")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local CropFarmerMixin = require("objects.Mixins.CropFarmerMixin")

local animations = CropFarmerMixin.buildAnimations({
    cropLabel = "Wheat",
    cropPrefix = "wheat",
    hasScythe = true
})

local WheatFarmer = _G.class("WheatFarmer", Worker)
WheatFarmer:include(CropFarmerMixin)

WheatFarmer.static.CROP_FARMER_CONFIG = {
    jobName = "WheatFarmer",
    cropField = "wheat",
    cropLabel = "Wheat",
    pickupState = "Going to pick up wheat",
    goPickupState = "Go to pick up wheat",
    carryCapacity = 3,
    hasScythe = true,
    animations = animations,
    onDropOff = function(self)
        local storedCount = 0
        for i = 1, 3 do
            if self.wheat >= i and _G.stockpile:store("wheat") then
                storedCount = storedCount + 1
            end
        end
        if storedCount > 0 and _G.LedgerController then
            local cropVariant = self.workplace and self.workplace.getCropVariant
                and self.workplace:getCropVariant() or "rye"
            local plotId = self.workplace and self.workplace.getPlotId
                and self.workplace:getPlotId() or "default"
            local agronomyMult = AgronomySystem.recordHarvest(plotId, cropVariant)
            local seasonMult = (_G.TimeController and _G.TimeController.getSeasonYieldMultiplier)
                and _G.TimeController:getSeasonYieldMultiplier() or 1.0
            local effectiveCount = math.max(1, math.floor(storedCount * agronomyMult * seasonMult + 0.5))
            ProductionChains.recordHarvest(cropVariant, effectiveCount)
        end
        self.wheat = 0
    end
}

function WheatFarmer:initialize(gx, gy, type)
    self:initCropFarmer(gx, gy, type)
end

return WheatFarmer
