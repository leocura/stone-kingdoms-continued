--                    BARRACKS UI

local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local scale = actionBar.element.scalex
local WEAPON = require("objects.Enums.Weapon")
local Stable = nil
local function getStable()
    if not Stable then
        Stable = require("objects.Structures.Stable")
    end
    return Stable
end
local SID = require("objects.Controllers.LanguageController").lines

local group = {}

local previouslyRecruitedType = nil

local UNIT_COSTS = {
    Archer = {
        gold = 12,
        weapons = { WEAPON.bow },
    },
    Spearman = {
        gold = 8,
        weapons = { WEAPON.spear },
    },
    Maceman = {
        gold = 20,
        weapons = { WEAPON.mace, WEAPON.leatherArmor },
    },
    Crossbowman = {
        gold = 20,
        weapons = { WEAPON.crossbow, WEAPON.leatherArmor },
    },
    Pikeman = {
        gold = 20,
        weapons = { WEAPON.pike, WEAPON.shield },
    },
    Swordsman = {
        gold = 40,
        weapons = { WEAPON.sword, WEAPON.shield },
    },
    Knight = {
        gold = 40,
        weapons = { WEAPON.sword, WEAPON.shield },
        requiresHorse = true,
    },
}
group.UNIT_COSTS = UNIT_COSTS

local ActionBarButton = require("states.ui.ActionBarButton")
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_BARRACKS, 12)
backButton:setOnClick(function(self)
    actionBar:switchMode()
end)
actionBar:registerGroup("barracks", { backButton })

local function hasAvailablePeasants()
    return _G.JobController.unlimitedWorkers or _G.campfire.peasants > 0
end

local archerIconAvailable = love.graphics.newImage("assets/ui/barracks/archerIconAvailable.png")
local archerIconNotAvailable = love.graphics.newImage("assets/ui/barracks/archerIconNotAvailable.png")
local spearmanIconAvailable = love.graphics.newImage("assets/ui/barracks/spearmanIconAvailable.png")
local spearmanIconNotAvailable = love.graphics.newImage("assets/ui/barracks/spearmanIconNotAvailable.png")
local macemanIconAvailable = love.graphics.newImage("assets/ui/barracks/macemanIconAvailable.png")
local macemanIconNotAvailable = love.graphics.newImage("assets/ui/barracks/macemanIconNotAvailable.png")
local crossbowmanIconAvailable = love.graphics.newImage("assets/ui/barracks/crossbowmanIconAvailable.png")
local crossbowmanIconNotAvailable = love.graphics.newImage("assets/ui/barracks/crossbowmanIconNotAvailable.png")
local pikemanIconAvailable = love.graphics.newImage("assets/ui/barracks/pikemanIconAvailable.png")
local pikemanIconNotAvailable = love.graphics.newImage("assets/ui/barracks/pikemanIconNotAvailable.png")
local swordsmanIconAvailable = love.graphics.newImage("assets/ui/barracks/swordsmanIconAvailable.png")
local swordsmanIconNotAvailable = love.graphics.newImage("assets/ui/barracks/swordsmanIconNotAvailable.png")
local knightIconAvailable = love.graphics.newImage("assets/ui/barracks/knightIconAvailable.png")
local knightIconNotAvailable = love.graphics.newImage("assets/ui/barracks/knightIconNotAvailable.png")
local bowIconNormal = love.graphics.newImage("assets/ui/barracks/bowIconNormal.png")
local bowIconAvailable = love.graphics.newImage("assets/ui/barracks/bowIconAvailable.png")
local spearIconNormal = love.graphics.newImage("assets/ui/barracks/spearIconNormal.png")
local spearIconAvailable = love.graphics.newImage("assets/ui/barracks/spearIconAvailable.png")
local maceIconNormal = love.graphics.newImage("assets/ui/barracks/maceIconNormal.png")
local maceIconAvailable = love.graphics.newImage("assets/ui/barracks/maceIconAvailable.png")
local crossbowIconNormal = love.graphics.newImage("assets/ui/barracks/crossbowIconNormal.png")
local crossbowIconAvailable = love.graphics.newImage("assets/ui/barracks/crossbowIconAvailable.png")
local pikeIconNormal = love.graphics.newImage("assets/ui/barracks/pikeIconNormal.png")
local pikeIconAvailable = love.graphics.newImage("assets/ui/barracks/pikeIconAvailable.png")
local leatherIconNormal = love.graphics.newImage("assets/ui/barracks/leatherIconNormal.png")
local leatherIconAvailable = love.graphics.newImage("assets/ui/barracks/leatherIconAvailable.png")
local swordIconNormal = love.graphics.newImage("assets/ui/barracks/swordIconNormal.png")
local swordIconAvailable = love.graphics.newImage("assets/ui/barracks/swordIconAvailable.png")
local armorIconNormal = love.graphics.newImage("assets/ui/barracks/armorIconNormal.png")
local armorIconAvailable = love.graphics.newImage("assets/ui/barracks/armorIconAvailable.png")
local horseIconNormal = love.graphics.newImage("assets/ui/barracks/horseIconNormal.png")
local horseIconAvailable = love.graphics.newImage("assets/ui/barracks/horseIconAvailable.png")
local goldIconNormal = love.graphics.newImage("assets/ui/barracks/goldIcon.png")
local hoverIconNormal = love.graphics.newImage("assets/ui/barracks/hoverIcon.png")

local frArcherButton = {
    x = framesActionBar.frFull.x + 349 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = archerIconNotAvailable:getWidth() * scale,
    height = archerIconNotAvailable:getHeight() * scale
}
local frSpearmanButton = {
    x = framesActionBar.frFull.x + 416 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = spearmanIconNotAvailable:getWidth() * scale,
    height = spearmanIconNotAvailable:getHeight() * scale
}
local frMacemanButton = {
    x = framesActionBar.frFull.x + 504 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = macemanIconNotAvailable:getWidth() * scale,
    height = macemanIconNotAvailable:getHeight() * scale
}
local frCrossbowmanButton = {
    x = framesActionBar.frFull.x + 588 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = crossbowmanIconNotAvailable:getWidth() * scale,
    height = crossbowmanIconNotAvailable:getHeight() * scale
}
local frPikemanButton = {
    x = framesActionBar.frFull.x + 660 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = pikemanIconNotAvailable:getWidth() * scale,
    height = pikemanIconNotAvailable:getHeight() * scale
}
local frSwordsmanButton = {
    x = framesActionBar.frFull.x + 732 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = swordsmanIconNotAvailable:getWidth() * scale,
    height = swordsmanIconNotAvailable:getHeight() * scale
}
local frKnightButton = {
    x = framesActionBar.frFull.x + 806 * scale,
    y = framesActionBar.frFull.y + 31 * scale,
    width = knightIconNotAvailable:getWidth() * scale,
    height = knightIconNotAvailable:getHeight() * scale
}

local frBowButton = {
    x = framesActionBar.frFull.x + 344 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = bowIconNormal:getWidth() * scale,
    height = bowIconNormal:getHeight() * scale
}
local frSpearButton = {
    x = framesActionBar.frFull.x + 404 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = spearIconNormal:getWidth() * scale,
    height = spearIconNormal:getHeight() * scale
}
local frSwordButton = {
    x = framesActionBar.frFull.x + 463 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = swordIconNormal:getWidth() * scale,
    height = swordIconNormal:getHeight() * scale
}
local frCrossbowButton = {
    x = framesActionBar.frFull.x + 525 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = crossbowIconNormal:getWidth() * scale,
    height = crossbowIconNormal:getHeight() * scale
}
local frPikeButton = {
    x = framesActionBar.frFull.x + 582 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = pikeIconNormal:getWidth() * scale,
    height = pikeIconNormal:getHeight() * scale
}
local frMaceButton = {
    x = framesActionBar.frFull.x + 642 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = maceIconNormal:getWidth() * scale,
    height = maceIconNormal:getHeight() * scale
}
local frLeatherButton = {
    x = framesActionBar.frFull.x + 704 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = leatherIconNormal:getWidth() * scale,
    height = leatherIconNormal:getHeight() * scale
}
local frArmorButton = {
    x = framesActionBar.frFull.x + 762 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = armorIconNormal:getWidth() * scale,
    height = armorIconNormal:getHeight() * scale
}
local frHorseButton = {
    x = framesActionBar.frFull.x + 821 * scale,
    y = framesActionBar.frFull.y + 144 * scale,
    width = horseIconNormal:getWidth() * scale,
    height = horseIconNormal:getHeight() * scale
}

local frGoldIcon = {
    x = framesActionBar.frFull.x + 358 * scale,
    y = framesActionBar.frFull.y + 16 * scale,
    width = goldIconNormal:getWidth() * scale,
    height = goldIconNormal:getHeight() * scale
}

local bowIconButton = loveframes.Create("image")
bowIconButton:SetState(states.STATE_BARRACKS)
bowIconButton:SetImage(bowIconNormal)
bowIconButton:SetScaleX(frBowButton.width / bowIconButton:GetImageWidth())
bowIconButton:SetScaleY(bowIconButton:GetScaleX())
bowIconButton:SetPos(frBowButton.x, frBowButton.y)

local spearIconButton = loveframes.Create("image")
spearIconButton:SetState(states.STATE_BARRACKS)
spearIconButton:SetImage(spearIconNormal)
spearIconButton:SetScaleX(frSpearButton.width / spearIconButton:GetImageWidth())
spearIconButton:SetScaleY(spearIconButton:GetScaleX())
spearIconButton:SetPos(frSpearButton.x, frSpearButton.y)

local maceIconButton = loveframes.Create("image")
maceIconButton:SetState(states.STATE_BARRACKS)
maceIconButton:SetImage(maceIconNormal)
maceIconButton:SetScaleX(frMaceButton.width / maceIconButton:GetImageWidth())
maceIconButton:SetScaleY(maceIconButton:GetScaleX())
maceIconButton:SetPos(frMaceButton.x, frMaceButton.y)

local leatherIconButton = loveframes.Create("image")
leatherIconButton:SetState(states.STATE_BARRACKS)
leatherIconButton:SetImage(leatherIconNormal)
leatherIconButton:SetScaleX(frLeatherButton.width / leatherIconButton:GetImageWidth())
leatherIconButton:SetScaleY(leatherIconButton:GetScaleX())
leatherIconButton:SetPos(frLeatherButton.x, frLeatherButton.y)

local crossbowIconButton = loveframes.Create("image")
crossbowIconButton:SetState(states.STATE_BARRACKS)
crossbowIconButton:SetImage(crossbowIconNormal)
crossbowIconButton:SetScaleX(frCrossbowButton.width / crossbowIconButton:GetImageWidth())
crossbowIconButton:SetScaleY(crossbowIconButton:GetScaleX())
crossbowIconButton:SetPos(frCrossbowButton.x, frCrossbowButton.y)

local pikeIconButton = loveframes.Create("image")
pikeIconButton:SetState(states.STATE_BARRACKS)
pikeIconButton:SetImage(pikeIconNormal)
pikeIconButton:SetScaleX(frPikeButton.width / pikeIconButton:GetImageWidth())
pikeIconButton:SetScaleY(pikeIconButton:GetScaleX())
pikeIconButton:SetPos(frPikeButton.x, frPikeButton.y)

local armorIconButton = loveframes.Create("image")
armorIconButton:SetState(states.STATE_BARRACKS)
armorIconButton:SetImage(armorIconNormal)
armorIconButton:SetScaleX(frArmorButton.width / armorIconButton:GetImageWidth())
armorIconButton:SetScaleY(armorIconButton:GetScaleX())
armorIconButton:SetPos(frArmorButton.x, frArmorButton.y)

local swordIconButton = loveframes.Create("image")
swordIconButton:SetState(states.STATE_BARRACKS)
swordIconButton:SetImage(swordIconNormal)
swordIconButton:SetScaleX(frSwordButton.width / swordIconButton:GetImageWidth())
swordIconButton:SetScaleY(swordIconButton:GetScaleX())
swordIconButton:SetPos(frSwordButton.x, frSwordButton.y)

local horseIconButton = loveframes.Create("image")
horseIconButton:SetState(states.STATE_BARRACKS)
horseIconButton:SetImage(horseIconNormal)
horseIconButton:SetScaleX(frHorseButton.width / horseIconButton:GetImageWidth())
horseIconButton:SetScaleY(horseIconButton:GetScaleX())
horseIconButton:SetPos(frHorseButton.x, frHorseButton.y)

local hoverIcon = loveframes.Create("image")
hoverIcon:SetState(states.STATE_BARRACKS)
hoverIcon:SetImage(hoverIconNormal)
hoverIcon:SetScaleX(frBowButton.width / bowIconButton:GetImageWidth())
hoverIcon:SetScaleY(bowIconButton:GetScaleX())
hoverIcon:SetPos(frBowButton.x + 5, frBowButton.y + 5)
hoverIcon:SetVisible(false)

local hoverIcon_2 = loveframes.Create("image")
hoverIcon_2:SetState(states.STATE_BARRACKS)
hoverIcon_2:SetImage(hoverIconNormal)
hoverIcon_2:SetScaleX(frBowButton.width / bowIconButton:GetImageWidth())
hoverIcon_2:SetScaleY(bowIconButton:GetScaleX())
hoverIcon_2:SetPos(frBowButton.x + 5, frBowButton.y + 5)
hoverIcon_2:SetVisible(false)

local hoverIcon_3 = loveframes.Create("image")
hoverIcon_3:SetState(states.STATE_BARRACKS)
hoverIcon_3:SetImage(hoverIconNormal)
hoverIcon_3:SetScaleX(frBowButton.width / bowIconButton:GetImageWidth())
hoverIcon_3:SetScaleY(bowIconButton:GetScaleX())
hoverIcon_3:SetPos(frBowButton.x + 5, frBowButton.y + 5)
hoverIcon_3:SetVisible(false)

local currentStockBow = loveframes.Create("text")
currentStockBow:SetState(states.STATE_BARRACKS)
currentStockBow:SetFont(loveframes.font_times_new_medium)
currentStockBow:SetPos(frBowButton.x + 7, frBowButton.y + 38)
currentStockBow:SetShadow(false)

local currentStockSpear = loveframes.Create("text")
currentStockSpear:SetState(states.STATE_BARRACKS)
currentStockSpear:SetFont(loveframes.font_times_new_medium)
currentStockSpear:SetPos(frSpearButton.x + 7, frSpearButton.y + 38)
currentStockSpear:SetShadow(false)

local currentStockSword = loveframes.Create("text")
currentStockSword:SetState(states.STATE_BARRACKS)
currentStockSword:SetFont(loveframes.font_times_new_medium)
currentStockSword:SetPos(frSwordButton.x + 7, frSwordButton.y + 38)
currentStockSword:SetShadow(false)

local currentStockCrossbow = loveframes.Create("text")
currentStockCrossbow:SetState(states.STATE_BARRACKS)
currentStockCrossbow:SetFont(loveframes.font_times_new_medium)
currentStockCrossbow:SetPos(frCrossbowButton.x + 7, frCrossbowButton.y + 38)
currentStockCrossbow:SetShadow(false)

local currentStockPike = loveframes.Create("text")
currentStockPike:SetState(states.STATE_BARRACKS)
currentStockPike:SetFont(loveframes.font_times_new_medium)
currentStockPike:SetPos(frPikeButton.x + 7, frPikeButton.y + 38)
currentStockPike:SetShadow(false)

local currentStockMace = loveframes.Create("text")
currentStockMace:SetState(states.STATE_BARRACKS)
currentStockMace:SetFont(loveframes.font_times_new_medium)
currentStockMace:SetPos(frMaceButton.x + 7, frMaceButton.y + 38)
currentStockMace:SetShadow(false)

local currentStockLeather = loveframes.Create("text")
currentStockLeather:SetState(states.STATE_BARRACKS)
currentStockLeather:SetFont(loveframes.font_times_new_medium)
currentStockLeather:SetPos(frLeatherButton.x + 7, frLeatherButton.y + 38)
currentStockLeather:SetShadow(false)

local currentStockArmor = loveframes.Create("text")
currentStockArmor:SetState(states.STATE_BARRACKS)
currentStockArmor:SetFont(loveframes.font_times_new_medium)
currentStockArmor:SetPos(frArmorButton.x + 7, frArmorButton.y + 38)
currentStockArmor:SetShadow(false)

local currentStockHorse = loveframes.Create("text")
currentStockHorse:SetState(states.STATE_BARRACKS)
currentStockHorse:SetFont(loveframes.font_times_new_medium)
currentStockHorse:SetPos(frHorseButton.x + 7, frHorseButton.y + 38)
currentStockHorse:SetShadow(false)

local archerIconButton = loveframes.Create("image")
local spearmanIconButton = loveframes.Create("image")
local macemanIconButton = loveframes.Create("image")
local crossbowmanIconButton = loveframes.Create("image")
local pikemanIconButton = loveframes.Create("image")
local swordsmanIconButton = loveframes.Create("image")
local knightIconButton = loveframes.Create("image")
local goldIcon = loveframes.Create("image")
local currentCost = loveframes.Create("text")
local currentStockPeasants = loveframes.Create("text")
local currentName = loveframes.Create("text")

local function makeSoldier(soldierType)
    local ok = _G.JobController:makeSoldier(soldierType)
    if ok == false then
        return false
    end
    if previouslyRecruitedType ~= soldierType then
        _G.playSpeech(soldierType .. "_Ready")
    end
    previouslyRecruitedType = soldierType
    return true
end

local function hasRequiredWeapons(unitType)
    local cost = UNIT_COSTS[unitType]
    if not cost then
        return false
    end
    local needed = {}
    for _, weapon in ipairs(cost.weapons) do
        needed[weapon] = (needed[weapon] or 0) + 1
    end
    for weapon, count in pairs(needed) do
        if (_G.state.weapons[weapon] or 0) < count then
            return false
        end
    end
    return true
end

local function hasRequiredHorse(unitType)
    local cost = UNIT_COSTS[unitType]
    if not cost then
        return false
    end
    if not cost.requiresHorse then
        return true
    end
    if not _G.objectAtlas then
        return false
    end
    return getStable().getTotalHorses() >= 1
end

local function canAffordGold(unitType)
    local cost = UNIT_COSTS[unitType]
    if not cost then
        return false
    end
    return (_G.state.gold or 0) >= cost.gold
end

function group.canRecruit(unitType)
    return hasRequiredWeapons(unitType)
        and hasRequiredHorse(unitType)
        and canAffordGold(unitType)
        and hasAvailablePeasants()
end

function group.tryRecruit(unitType)
    local cost = UNIT_COSTS[unitType]
    if not cost then
        return false
    end
    if not hasRequiredWeapons(unitType) then
        _G.playSpeech("weapons_needed")
        return false
    end
    if not hasRequiredHorse(unitType) then
        return false
    end
    if not hasAvailablePeasants() then
        _G.playSpeech("recruits_needed")
        return false
    end
    if not canAffordGold(unitType) then
        return false
    end
    local taken = {}
    for _, weapon in ipairs(cost.weapons) do
        if _G.weaponpile:take(weapon) == false then
            for i = #taken, 1, -1 do
                _G.weaponpile:store(taken[i])
            end
            _G.playSpeech("weapons_needed")
            return false
        end
        taken[#taken + 1] = weapon
    end
    local horseStable = nil
    if cost.requiresHorse then
        local horseTaken
        require("objects.Units.Knight")
        horseTaken, horseStable = getStable().takeAvailableHorse()
        if not horseTaken then
            for i = #taken, 1, -1 do
                _G.weaponpile:store(taken[i])
            end
            return false
        end
    end
    _G.state.gold = _G.state.gold - cost.gold
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:updateGoldCount()
    if makeSoldier(unitType) == false then
        _G.state.gold = _G.state.gold + cost.gold
        ActionBar:updateGoldCount()
        if horseStable and horseStable.returnHorse then
            horseStable:returnHorse()
        end
        for i = #taken, 1, -1 do
            _G.weaponpile:store(taken[i])
        end
        return false
    end
    return true
end

archerIconButton:SetState(states.STATE_BARRACKS)
archerIconButton:SetImage(archerIconNotAvailable)
archerIconButton:SetScaleX(frArcherButton.width / archerIconButton:GetImageWidth())
archerIconButton:SetScaleY(archerIconButton:GetScaleX())
archerIconButton:SetPos(frArcherButton.x, frArcherButton.y)
archerIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frBowButton.x + 5, frBowButton.y + 6)
    hoverIcon:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Archer.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.archer })
end
archerIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frBowButton.x + 5, frBowButton.y + 6)
    hoverIcon:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Archer.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.archer })
end
archerIconButton.OnClick = function(self)
    group.tryRecruit("Archer")
end
archerIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

spearmanIconButton:SetState(states.STATE_BARRACKS)
spearmanIconButton:SetImage(spearmanIconNotAvailable)
spearmanIconButton:SetScaleX(frSpearmanButton.width / spearmanIconButton:GetImageWidth())
spearmanIconButton:SetScaleY(spearmanIconButton:GetScaleX())
spearmanIconButton:SetPos(frSpearmanButton.x, frSpearmanButton.y)
spearmanIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frSpearButton.x + 5, frSpearButton.y + 6)
    hoverIcon:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Spearman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.spearman })
end
spearmanIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frSpearButton.x + 5, frSpearButton.y + 6)
    hoverIcon:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Spearman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.spearman })
end
spearmanIconButton.OnClick = function(self)
    group.tryRecruit("Spearman")
end
spearmanIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

macemanIconButton:SetState(states.STATE_BARRACKS)
macemanIconButton:SetImage(macemanIconNotAvailable)
macemanIconButton:SetScaleX(frMacemanButton.width / macemanIconButton:GetImageWidth())
macemanIconButton:SetScaleY(macemanIconButton:GetScaleX())
macemanIconButton:SetPos(frMacemanButton.x, frMacemanButton.y)
macemanIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frMaceButton.x + 5, frMaceButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frLeatherButton.x, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Maceman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.maceman })
end
macemanIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frMaceButton.x + 5, frMaceButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frLeatherButton.x, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Maceman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.maceman })
end
macemanIconButton.OnClick = function(self)
    group.tryRecruit("Maceman")
end
macemanIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    hoverIcon_2:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

crossbowmanIconButton:SetState(states.STATE_BARRACKS)
crossbowmanIconButton:SetImage(crossbowmanIconNotAvailable)
crossbowmanIconButton:SetScaleX(frCrossbowmanButton.width / crossbowmanIconButton:GetImageWidth())
crossbowmanIconButton:SetScaleY(crossbowmanIconButton:GetScaleX())
crossbowmanIconButton:SetPos(frCrossbowmanButton.x, frCrossbowmanButton.y)
crossbowmanIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frCrossbowButton.x, frCrossbowButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frLeatherButton.x, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Crossbowman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.crossbowman })
end
crossbowmanIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frCrossbowButton.x, frCrossbowButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frLeatherButton.x, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Crossbowman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.crossbowman })
end
crossbowmanIconButton.OnClick = function(self)
    group.tryRecruit("Crossbowman")
end
crossbowmanIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    hoverIcon_2:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

pikemanIconButton:SetState(states.STATE_BARRACKS)
pikemanIconButton:SetImage(pikemanIconNotAvailable)
pikemanIconButton:SetScaleX(frPikemanButton.width / pikemanIconButton:GetImageWidth())
pikemanIconButton:SetScaleY(pikemanIconButton:GetScaleX())
pikemanIconButton:SetPos(frPikemanButton.x, frPikemanButton.y)
pikemanIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frPikeButton.x + 5, frPikeButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Pikeman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.pikeman })
end
pikemanIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frPikeButton.x + 5, frPikeButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Pikeman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.pikeman })
end
pikemanIconButton.OnClick = function(self)
    group.tryRecruit("Pikeman")
end
pikemanIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    hoverIcon_2:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

swordsmanIconButton:SetState(states.STATE_BARRACKS)
swordsmanIconButton:SetImage(swordsmanIconNotAvailable)
swordsmanIconButton:SetScaleX(frSwordsmanButton.width / swordsmanIconButton:GetImageWidth())
swordsmanIconButton:SetScaleY(swordsmanIconButton:GetScaleX())
swordsmanIconButton:SetPos(frSwordsmanButton.x, frSwordsmanButton.y)
swordsmanIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frSwordButton.x + 1, frSwordButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Swordsman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.swordsman })
end
swordsmanIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frSwordButton.x + 1, frSwordButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Swordsman.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.swordsman })
end
swordsmanIconButton.OnClick = function(self)
    group.tryRecruit("Swordsman")
end
swordsmanIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    hoverIcon_2:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end

knightIconButton:SetState(states.STATE_BARRACKS)
knightIconButton:SetImage(knightIconNotAvailable)
knightIconButton:SetScaleX(frKnightButton.width / knightIconButton:GetImageWidth())
knightIconButton:SetScaleY(knightIconButton:GetScaleX())
knightIconButton:SetPos(frKnightButton.x, frKnightButton.y)
knightIconButton.OnMouseEnter = function(self)
    hoverIcon:SetPos(frSwordButton.x + 1, frSwordButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    hoverIcon_3:SetPos(frHorseButton.x + 1, frHorseButton.y + 6)
    hoverIcon_3:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Knight.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.knight })
end
knightIconButton.OnMouseDown = function(self)
    hoverIcon:SetPos(frSwordButton.x + 1, frSwordButton.y + 6)
    hoverIcon:SetVisible(true)
    hoverIcon_2:SetPos(frArmorButton.x + 1, frLeatherButton.y + 6)
    hoverIcon_2:SetVisible(true)
    hoverIcon_3:SetPos(frHorseButton.x + 1, frHorseButton.y + 6)
    hoverIcon_3:SetVisible(true)
    goldIcon:SetVisible(true)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, UNIT_COSTS.Knight.gold .. " " .. SID.gold })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.knight })
end
knightIconButton.OnClick = function(self)
    group.tryRecruit("Knight")
end
knightIconButton.OnMouseExit = function(self)
    hoverIcon:SetVisible(false)
    hoverIcon_2:SetVisible(false)
    hoverIcon_3:SetVisible(false)
    goldIcon:SetVisible(false)
    currentCost:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
    currentName:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, "" })
end


local stockDisplayConfig = {
    weaponButtons = {
        {
            weapon = WEAPON.leatherArmor,
            button = leatherIconButton,
            available = leatherIconAvailable,
            normal = leatherIconNormal,
        },
        { weapon = WEAPON.shield, button = armorIconButton, available = armorIconAvailable, normal = armorIconNormal },
        { weapon = WEAPON.sword, button = swordIconButton, available = swordIconAvailable, normal = swordIconNormal },
        { weapon = WEAPON.mace, button = maceIconButton, available = maceIconAvailable, normal = maceIconNormal },
        {
            weapon = WEAPON.crossbow,
            button = crossbowIconButton,
            available = crossbowIconAvailable,
            normal = crossbowIconNormal,
        },
        { weapon = WEAPON.pike, button = pikeIconButton, available = pikeIconAvailable, normal = pikeIconNormal },
        { weapon = WEAPON.bow, button = bowIconButton, available = bowIconAvailable, normal = bowIconNormal },
        { weapon = WEAPON.spear, button = spearIconButton, available = spearIconAvailable, normal = spearIconNormal },
    },
    unitButtons = {
        {
            unit = "Archer",
            button = archerIconButton,
            available = archerIconAvailable,
            unavailable = archerIconNotAvailable,
        },
        {
            unit = "Spearman",
            button = spearmanIconButton,
            available = spearmanIconAvailable,
            unavailable = spearmanIconNotAvailable,
        },
        {
            unit = "Maceman",
            button = macemanIconButton,
            available = macemanIconAvailable,
            unavailable = macemanIconNotAvailable,
        },
        {
            unit = "Crossbowman",
            button = crossbowmanIconButton,
            available = crossbowmanIconAvailable,
            unavailable = crossbowmanIconNotAvailable,
        },
        {
            unit = "Pikeman",
            button = pikemanIconButton,
            available = pikemanIconAvailable,
            unavailable = pikemanIconNotAvailable,
        },
        {
            unit = "Swordsman",
            button = swordsmanIconButton,
            available = swordsmanIconAvailable,
            unavailable = swordsmanIconNotAvailable,
        },
        {
            unit = "Knight",
            button = knightIconButton,
            available = knightIconAvailable,
            unavailable = knightIconNotAvailable,
        },
    },
    weaponLabels = {
        { weapon = WEAPON.bow, label = currentStockBow },
        { weapon = WEAPON.spear, label = currentStockSpear },
        { weapon = WEAPON.sword, label = currentStockSword },
        { weapon = WEAPON.crossbow, label = currentStockCrossbow },
        { weapon = WEAPON.pike, label = currentStockPike },
        { weapon = WEAPON.mace, label = currentStockMace },
        { weapon = WEAPON.leatherArmor, label = currentStockLeather },
        { weapon = WEAPON.shield, label = currentStockArmor },
    },
    horseButton = horseIconButton,
    horseAvailable = horseIconAvailable,
    horseNormal = horseIconNormal,
    horseLabel = currentStockHorse,
    peasantsLabel = currentStockPeasants,
}

function group.DisplayCurrentStock()
    for _, entry in ipairs(stockDisplayConfig.weaponButtons) do
        if _G.state.weapons[entry.weapon] > 0 then
            entry.button:SetImage(entry.available)
        else
            entry.button:SetImage(entry.normal)
        end
    end

    local totalHorses = _G.objectAtlas and getStable().getTotalHorses() or 0
    if totalHorses > 0 then
        stockDisplayConfig.horseButton:SetImage(stockDisplayConfig.horseAvailable)
    else
        stockDisplayConfig.horseButton:SetImage(stockDisplayConfig.horseNormal)
    end

    for _, entry in ipairs(stockDisplayConfig.unitButtons) do
        if group.canRecruit(entry.unit) then
            entry.button:SetImage(entry.available)
        else
            entry.button:SetImage(entry.unavailable)
        end
    end

    stockDisplayConfig.peasantsLabel:SetText({ {
        color = { 0.99, 0.96, 0.78, 1 }
    }, SID.recruitment.availablePeasants .. ": " .. _G.campfire.peasants })
    for _, entry in ipairs(stockDisplayConfig.weaponLabels) do
        entry.label:SetText({ {
            color = { 0, 0, 0, 1 }
        }, _G.state.weapons[entry.weapon] })
    end
    stockDisplayConfig.horseLabel:SetText({ {
        color = { 0, 0, 0, 1 }
    }, totalHorses })
end

currentStockPeasants:SetState(states.STATE_BARRACKS)
currentStockPeasants:SetFont(loveframes.font_times_new_medium)
currentStockPeasants:SetPos(frSwordsmanButton.x, frSwordsmanButton.y - 13)
currentStockPeasants:SetShadow(true)

currentName:SetState(states.STATE_BARRACKS)
currentName:SetFont(loveframes.font_times_new_medium)
currentName:SetPos(frCrossbowmanButton.x, frCrossbowmanButton.y - 13)
currentName:SetShadow(true)

goldIcon:SetState(states.STATE_BARRACKS)
goldIcon:SetPos(frGoldIcon.x, frGoldIcon.y)
goldIcon:SetVisible(false)
goldIcon:SetImage(goldIconNormal)

currentCost:SetState(states.STATE_BARRACKS)
currentCost:SetFont(loveframes.font_times_new_medium)
currentCost:SetPos(frArcherButton.x + 45, frArcherButton.y - 13)
currentCost:SetShadow(true)

return group
