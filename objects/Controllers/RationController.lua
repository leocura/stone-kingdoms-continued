local FOOD = require("objects.Enums.Food")
local SchemaDeserialize = require("objects.SchemaDeserialize")

local colorRed = {200 / 255, 90 / 255, 90 / 255, 1}
local colorWhite = {1, 1, 1, 1}
local colorGreen = {130 / 255, 220 / 255, 123 / 255, 1}

local foodRations = require("states.ui.granary.food_rations")
local moodImage, moodText = unpack(foodRations)
local syncTierUI = type(foodRations) == "table" and foodRations.syncTierUI or nil
local RationController = _G.class("RationController")

local counter = 100
local integerToFoodType = {}
local gameFoodsCount = 0
local curFood = 1
for _, v in pairs(FOOD) do
    gameFoodsCount = gameFoodsCount + 1
    integerToFoodType[gameFoodsCount] = v
end
table.sort(integerToFoodType)

RationController.static.RATION_LEVELS = {
    NoRations = 0,
    SmallRations = 0.5,
    NormalRations = 1,
    ExtraRations = 1.5,
    LargeRations = 2
}
RationController.static.MOOD_LEVELS = {
    NoRations = -8,
    SmallRations = -4,
    NormalRations = 0,
    ExtraRations = 4,
    LargeRations = 8
}
RationController.static.FOOD_DIVERSITY = {
    0, 0, 1, 3, 5
}
RationController.static.RATION_INTERVAL = 30
RationController.static.RECENT_FOOD_WINDOW = gameFoodsCount
RationController.static.RATION_TIERS = {
    "commoners",
    "garrison",
    "elite",
}
RationController.static.TIER_MORALE_MULTIPLIERS = {
    NoRations = 0.75,
    SmallRations = 0.90,
    NormalRations = 1.00,
    ExtraRations = 1.08,
    LargeRations = 1.15,
}
RationController.static.TIER_PRODUCTIVITY_DELTAS = {
    NoRations = -0.15,
    SmallRations = -0.05,
    NormalRations = 0.00,
    ExtraRations = 0.05,
    LargeRations = 0.10,
}
RationController.static.TIER_POLITICS_DELTAS = {
    NoRations = -2,
    SmallRations = -1,
    NormalRations = 0,
    ExtraRations = 1,
    LargeRations = 2,
}

local VALID_TIERS = {
    commoners = true,
    garrison = true,
    elite = true,
}
local VALID_FOODS = {}
for _, v in pairs(FOOD) do
    VALID_FOODS[v] = true
end

local function levelKeyFromValue(val)
    for k, v in pairs(RationController.RATION_LEVELS) do
        if v == val then
            return k
        end
    end
    return "NormalRations"
end

function RationController:initialize()
    curFood = 1
    self.rationLevel = self.class.RATION_LEVELS.NormalRations
    self.timer = 0
    self.moodFoodFactor = self.class.MOOD_LEVELS.NormalRations
    self.granaries = {}
    self.previousConsumedFoods = 1
    self.consumedFoodsMood = 0
    self.recentConsumedFoods = {}
    self.recentVariantMorale = 0
    self.recentVariantProductivity = 0
    self.recentVariantEntries = {}
    self.tiers = {
        commoners = "NormalRations",
        garrison = "NormalRations",
        elite = "NormalRations",
    }
    self._lastMoodLevel = nil
    self:updateUI(true)
end

function RationController:serialize()
    local data = {}

    data.rationLevel = self.rationLevel
    data.timer = self.timer
    data.moodFoodFactor = self.moodFoodFactor
    data.previousConsumedFoods = self.previousConsumedFoods
    data.consumedFoodsMood = self.consumedFoodsMood
    local recent = {}
    for i, foodType in ipairs(self.recentConsumedFoods or {}) do
        recent[i] = foodType
    end
    data.recentConsumedFoods = recent
    data.recentVariantMorale = self.recentVariantMorale or 0
    data.recentVariantProductivity = self.recentVariantProductivity or 0
    local variantEntries = {}
    for i, entry in ipairs(self.recentVariantEntries or {}) do
        variantEntries[i] = {
            morale = entry.morale or 0,
            productivity = entry.productivity or 0,
        }
    end
    data.recentVariantEntries = variantEntries
    local tiersCopy = {}
    for _, tier in ipairs(self.class.RATION_TIERS) do
        local levelKey = self.tiers and self.tiers[tier] or "NormalRations"
        tiersCopy[tier] = self.class.RATION_LEVELS[levelKey] ~= nil and levelKey or "NormalRations"
    end
    data.tiers = tiersCopy
    return data
end

local RATION_SCHEMA = {
    rationLevel = { type = "number", min = 0, max = 2, default = RationController.RATION_LEVELS.NormalRations },
    timer = { type = "number", min = 0, default = 0 },
    moodFoodFactor = { type = "number", min = -8, max = 8, default = RationController.MOOD_LEVELS.NormalRations },
    previousConsumedFoods = { type = "integer", min = 0, default = 0 },
    consumedFoodsMood = { type = "number", min = -10, max = 10, default = 0 },
    recentVariantMorale = { type = "number", min = -20, max = 20, default = 0 },
    recentVariantProductivity = { type = "number", min = -1, max = 1, default = 0 },
}

function RationController:deserialize(data)
    if type(data) ~= "table" then
        self:initialize()
        return
    end
    SchemaDeserialize.apply(self, data, RATION_SCHEMA)
    local cleanRecent = {}
    if type(data.recentConsumedFoods) == "table" then
        for _, foodType in ipairs(data.recentConsumedFoods) do
            if type(foodType) == "string" and VALID_FOODS[foodType] then
                cleanRecent[#cleanRecent + 1] = foodType
            end
        end
    end
    self.recentConsumedFoods = cleanRecent
    local cleanEntries = {}
    if type(data.recentVariantEntries) == "table" then
        for _, entry in ipairs(data.recentVariantEntries) do
            if type(entry) == "table" then
                cleanEntries[#cleanEntries + 1] = {
                    morale = SchemaDeserialize.isFiniteNumber(entry.morale) and entry.morale or 0,
                    productivity = SchemaDeserialize.isFiniteNumber(entry.productivity) and entry.productivity or 0,
                }
            end
        end
    end
    self.recentVariantEntries = cleanEntries
    local fallbackKey = levelKeyFromValue(self.rationLevel)
    local restoredTiers = {}
    for _, tier in ipairs(self.class.RATION_TIERS) do
        local raw = type(data.tiers) == "table" and data.tiers[tier] or nil
        if type(raw) == "string" and self.class.RATION_LEVELS[raw] ~= nil then
            restoredTiers[tier] = raw
        elseif tier == "commoners" then
            restoredTiers[tier] = fallbackKey
        else
            restoredTiers[tier] = "NormalRations"
        end
    end
    self.tiers = restoredTiers
    local commonerKey = self.tiers.commoners
    if commonerKey and self.class.RATION_LEVELS[commonerKey] ~= nil then
        self.rationLevel = self.class.RATION_LEVELS[commonerKey]
        self.moodFoodFactor = self.class.MOOD_LEVELS[commonerKey]
    end
    self._lastMoodLevel = nil
    self:updateUI(true)
end

function RationController:setTierRationLevel(tier, level)
    if not VALID_TIERS[tier] then
        return false, "invalid_tier"
    end
    if self.class.RATION_LEVELS[level] == nil then
        return false, "invalid_level"
    end
    if type(self.tiers) ~= "table" then
        self.tiers = {
            commoners = "NormalRations",
            garrison = "NormalRations",
            elite = "NormalRations",
        }
    end
    self.tiers[tier] = level
    if tier == "commoners" then
        self:setRationLevel(level)
    else
        self:updateUI()
    end
    if type(syncTierUI) == "function" then
        syncTierUI(self)
    end
    return true
end

function RationController:getTierRationLevel(tier)
    if not VALID_TIERS[tier] then
        return nil
    end
    if type(self.tiers) ~= "table" then
        return tier == "commoners" and levelKeyFromValue(self.rationLevel) or "NormalRations"
    end
    return self.tiers[tier] or "NormalRations"
end

function RationController:getAllTiers()
    local copy = {}
    for _, tier in ipairs(self.class.RATION_TIERS) do
        copy[tier] = self:getTierRationLevel(tier)
    end
    return copy
end

function RationController:getGarrisonMoraleMultiplier()
    if self:getTierRationLevel("commoners") == "NoRations" then
        return 1.0
    end
    local level = self:getTierRationLevel("garrison")
    return self.class.TIER_MORALE_MULTIPLIERS[level] or 1.0
end

function RationController:getElitePoliticalBonus()
    if self:getTierRationLevel("commoners") == "NoRations" then
        return 0
    end
    local level = self:getTierRationLevel("elite")
    return self.class.TIER_POLITICS_DELTAS[level] or 0
end

function RationController:getTierProductivityDelta()
    local commonerLevel = self:getTierRationLevel("commoners")
    local eliteLevel = self:getTierRationLevel("elite")
    local cDelta = self.class.TIER_PRODUCTIVITY_DELTAS[commonerLevel] or 0
    local eDelta = (self.class.TIER_PRODUCTIVITY_DELTAS[eliteLevel] or 0) * 0.5
    return cDelta + eDelta
end

function RationController:getEffectiveConsumptionMultiplier()
    local commonerKey = self:getTierRationLevel("commoners")
    local garrisonKey = self:getTierRationLevel("garrison")
    local eliteKey = self:getTierRationLevel("elite")
    local commonerLevel = self.class.RATION_LEVELS[commonerKey]
    if commonerLevel == nil then
        commonerLevel = self.rationLevel or 1
    end
    local garrisonLevel = self.class.RATION_LEVELS[garrisonKey]
    if garrisonLevel == nil then
        garrisonLevel = 1
    end
    local eliteLevel = self.class.RATION_LEVELS[eliteKey]
    if eliteLevel == nil then
        eliteLevel = 1
    end
    local effective = commonerLevel + (garrisonLevel - 1) * 0.20 + (eliteLevel - 1) * 0.10
    if effective < 0 then
        return 0
    end
    return effective
end

local FOOD_TO_LEDGER_CATEGORY = {
    [FOOD.bread] = "bread",
    [FOOD.meat] = "meat",
    [FOOD.apples] = "apples",
    [FOOD.cheese] = "cheese",
}

function RationController:recordConsumedFoodVariant(foodType, amount)
    local qty = amount or 1
    local category = FOOD_TO_LEDGER_CATEGORY[foodType]
    if not category or not _G.LedgerController then
        return nil
    end
    if _G.LedgerController:getCategoryTotal(category) < qty then
        return nil
    end
    local ok, consumed, mods = _G.LedgerController:consumeCategory(category, qty, "highest_spoilage")
    if not ok or not mods then
        return nil
    end
    if type(self.recentVariantEntries) ~= "table" then
        self.recentVariantEntries = {}
    end
    table.insert(self.recentVariantEntries, {
        morale = mods.weightedMorale or 0,
        productivity = mods.weightedProductivity or 0,
    })
    local windowSize = self.class.RECENT_FOOD_WINDOW or gameFoodsCount
    while #self.recentVariantEntries > windowSize do
        table.remove(self.recentVariantEntries, 1)
    end
    local moraleSum = 0
    local prodSum = 0
    for _, entry in ipairs(self.recentVariantEntries) do
        moraleSum = moraleSum + (entry.morale or 0)
        prodSum = prodSum + (entry.productivity or 0)
    end
    local n = #self.recentVariantEntries
    self.recentVariantMorale = n > 0 and (moraleSum / n) or 0
    self.recentVariantProductivity = n > 0 and (prodSum / n) or 0
    return consumed, mods
end

function RationController:getVariantMoodBonus()
    if (self.previousConsumedFoods == 0 and (_G.state and _G.state.population or 0) > 0)
        or self.rationLevel == self.class.RATION_LEVELS.NoRations then
        return 0
    end
    local raw = self.recentVariantMorale or 0
    if raw >= 0 then
        return math.floor(raw + 0.5)
    end
    return math.ceil(raw - 0.5)
end

function RationController:getVariantProductivityBonus()
    if (self.previousConsumedFoods == 0 and (_G.state and _G.state.population or 0) > 0)
        or self.rationLevel == self.class.RATION_LEVELS.NoRations then
        return 0
    end
    return self.recentVariantProductivity or 0
end

function RationController:getConsumedFoodVarietyCount()
    local seen = {}
    local count = 0
    for _, foodType in ipairs(self.recentConsumedFoods or {}) do
        if foodType and not seen[foodType] then
            seen[foodType] = true
            count = count + 1
        end
    end
    return count
end

function RationController:setRationLevel(level)
    if type(level) ~= "string" or self.class.RATION_LEVELS[level] == nil then
        return false, "invalid_level"
    end
    self.rationLevel = self.class.RATION_LEVELS[level]
    self.moodFoodFactor = self.class.MOOD_LEVELS[level]
    if type(self.tiers) ~= "table" then
        self.tiers = { commoners = level, garrison = "NormalRations", elite = "NormalRations" }
    else
        self.tiers.commoners = level
    end
    if level == "NoRations" then
        self.recentConsumedFoods = {}
        self.consumedFoodsMood = 0
        self.previousConsumedFoods = 0
        self.recentVariantEntries = {}
        self.recentVariantMorale = 0
        self.recentVariantProductivity = 0
    end
    self:updateUI()
    if _G.ScribeController then
        if level == "NoRations" and _G.ScribeController.triggerUnhappyEvent then
            _G.ScribeController:triggerUnhappyEvent()
        elseif level == "LargeRations" and _G.ScribeController.triggerHappyEvent then
            _G.ScribeController:triggerHappyEvent()
        end
    end
    return true
end

function RationController:getRationLevel()
    return self.rationLevel
end

function RationController:getMoodLevel()
    local pop = (_G.state and _G.state.population) or 0
    if (self.previousConsumedFoods == 0 and pop > 0)
        or self.rationLevel == self.class.RATION_LEVELS.NoRations then
        return self.class.MOOD_LEVELS.NoRations + self:getElitePoliticalBonus()
    end
    return self.moodFoodFactor + self.consumedFoodsMood
        + self:getVariantMoodBonus() + self:getElitePoliticalBonus()
end

-- Returns how much food will be taken at next ration handout
function RationController:getNextRationSize()
    return math.round(_G.state.population * self:getEffectiveConsumptionMultiplier(), 0)
end

-- Returns progress to next ration handout
function RationController:getRationProgress()
    local pct = ((self.timer or 0) * 100) / counter
    if pct < 0 then
        pct = 0
    elseif pct > 100 then
        pct = 100
    end
    return math.floor(pct * 100 + 0.5) / 100
end

function RationController:updateUI(force)
    if type(syncTierUI) == "function" then
        syncTierUI(self)
    end
    local moodLevel = self:getMoodLevel()
    if not force and self._lastMoodLevel == moodLevel then
        return
    end
    self._lastMoodLevel = moodLevel
    if moodLevel == 0 then
        moodImage:SetNeutralMood()
        moodText:SetText({{
            color = colorWhite
        }, moodLevel})
    elseif moodLevel > 0 then
        moodImage:SetPositiveMood()
        moodText:SetText({{
            color = colorGreen
        }, moodLevel})
    elseif moodLevel < 0 then
        moodImage:SetNegativeMood()
        moodText:SetText({{
            color = colorRed
        }, moodLevel})
    end
end

function RationController:setGranaryToFadeOut(granary)
    self.granaries[granary] = 3
end

function RationController:update()
    local ateFood = false
    local eatenFoodType = nil

    --Scaling with population (Temporary solution for balancing.)
    local multiplier
    if _G.state.population <= 5 then
        multiplier = 1.2
    elseif _G.state.population >= 20 then
        multiplier = 0.95
    else
        multiplier = 1.05
    end
    -- Count the timer to deltatime multiplied by population, scaling multiplier, and effective tier ration level.
    local consumptionMultiplier = self:getEffectiveConsumptionMultiplier()
    self.timer = (self.timer + (_G.dt * _G.state.population * multiplier) * consumptionMultiplier)
    -- If the timer reaches 100, initiate eating of 1 food.
    if self.timer >= counter then
        local loopTime = 1
        -- Ration loop, checks if food is available and then eats it. Otherwise break and no food available.
        while ateFood == false do
            local foodType = integerToFoodType[curFood]
            if (_G.state.food[foodType] or 0) > 0 and _G.foodpile:take(foodType, 1) then
                ateFood = true
                eatenFoodType = foodType
            else
                -- No food found, check next food.
                curFood = curFood + 1
                if curFood >= gameFoodsCount + 1 then
                    curFood = 1
                end
            end
            -- If there has been more than the amount of foods in the game loops,
            -- exit the loop since there is no food available.
            if loopTime > gameFoodsCount then
                break
            end
            loopTime = loopTime + 1
        end
        curFood = curFood + 1
        if curFood >= gameFoodsCount + 1 then
            curFood = 1
        end

        if ateFood and eatenFoodType then
            if type(self.recentConsumedFoods) ~= "table" then
                self.recentConsumedFoods = {}
            end
            table.insert(self.recentConsumedFoods, eatenFoodType)
            local windowSize = self.class.RECENT_FOOD_WINDOW or gameFoodsCount
            while #self.recentConsumedFoods > windowSize do
                table.remove(self.recentConsumedFoods, 1)
            end
            self:recordConsumedFoodVariant(eatenFoodType, 1)
            local uniqueCount = self:getConsumedFoodVarietyCount()
            local diversityIndex = math.min(uniqueCount + 1, #self.class.FOOD_DIVERSITY)
            self.consumedFoodsMood = self.class.FOOD_DIVERSITY[diversityIndex] or 0
            self.previousConsumedFoods = uniqueCount
        else
            self.recentConsumedFoods = {}
            self.consumedFoodsMood = 0
            self.previousConsumedFoods = 0
            self.recentVariantEntries = {}
            self.recentVariantMorale = 0
            self.recentVariantProductivity = 0
        end

        self.timer = self.timer % counter
    end

    for granary, timeLeft in pairs(self.granaries) do
        self.granaries[granary] = timeLeft - (_G.dt or 0)
        if self.granaries[granary] <= 0 then
            granary:exitHover(true)
            self.granaries[granary] = nil
        end
    end
    local moodLevel = self:getMoodLevel()
    if moodLevel ~= self._lastMoodLevel then
        self:updateUI()
    end
end

return RationController:new()
