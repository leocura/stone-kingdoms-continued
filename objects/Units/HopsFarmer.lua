local Worker = require("objects.Units.Worker")
local CropFarmerMixin = require("objects.Mixins.CropFarmerMixin")

local animations = CropFarmerMixin.buildAnimations({
    cropLabel = "Hops",
    cropPrefix = "hops",
    hasScythe = false
})

local HopsFarmer = _G.class("HopsFarmer", Worker)
HopsFarmer:include(CropFarmerMixin)

HopsFarmer.static.CROP_FARMER_CONFIG = {
    jobName = "HopsFarmer",
    cropField = "hops",
    cropLabel = "Hops",
    pickupState = "Going to pick up hops",
    goPickupState = nil,
    carryCapacity = 8,
    hasScythe = false,
    animations = animations,
    onDropOff = function(self)
        _G.stockpile:store("hop")
        self.hops = 0
    end
}

function HopsFarmer:initialize(gx, gy, type)
    self:initCropFarmer(gx, gy, type)
end

return HopsFarmer
