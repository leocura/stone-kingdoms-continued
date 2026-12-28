local anim = require("libraries.anim8")
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local base = require("states.ui.base")
local keybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")
local w, h = base.w, base.h
local Events = require "objects.Enums.Events"

local ACTION_BAR_USER_SCALE_W = 60
local ACTION_BAR_USER_SCALE_H = 20

if ACTION_BAR_USER_SCALE_W > 100 or ACTION_BAR_USER_SCALE_W < 5 then
    error("Action bar scale must be between 5 and 100")
end

local ActionBar = _G.class("ActionBar")
ActionBar.static.actionBarImage = love.graphics.newImage("assets/ui/action_bar.png")
ActionBar.static.actionBarRowImage = love.graphics.newImage("assets/action_bar_entire_row.png")
ActionBar.static.actionBarCutoffImage = love.graphics.newImage("assets/ui/action_bar_cutoff.png")
ActionBar.static.actionBarGranaryImage = love.graphics.newImage("assets/ui/action_bar_granary.png")
ActionBar.static.actionBarStockpileImage = love.graphics.newImage("assets/ui/action_bar_stockpile.png")
ActionBar.static.actionBarMarketImageMain = love.graphics.newImage("assets/ui/action_bar_market_main.png")
ActionBar.static.actionBarMarketImage = love.graphics.newImage("assets/ui/action_bar_market.png")
ActionBar.static.actionBarArmouryImage = love.graphics.newImage("assets/ui/action_bar_armoury.png")
ActionBar.static.actionBarUnitDetailsImage = love.graphics.newImage("assets/ui/action_bar_unit_details.png")
ActionBar.static.actionBarKeepTaxImage = love.graphics.newImage("assets/ui/action_bar_keep_tax_main.png")
ActionBar.static.actionBarBarracksImage = love.graphics.newImage("assets/ui/action_bar_barracks.png")
ActionBar.static.actionBarHouseImage = love.graphics.newImage("assets/ui/action_bar_house.png")
ActionBar.static.actionBarHouseMaxLevelImage = ActionBar.static.actionBarArmouryImage
ActionBar.static.actionBarUnits = love.graphics.newImage("assets/ui/action_bar_units.png")
ActionBar.static.actionBarAnimation = love.graphics.newImage('assets/action_bar_animation.png')
ActionBar.static.actionBarAnimationGrid = anim.newGrid(765, 118, ActionBar.actionBarAnimation:getWidth(), ActionBar.actionBarAnimation:getHeight())

function ActionBar:initialize()
    local element = loveframes.Create("image")
    element:SetState(states.STATE_INGAME_CONSTRUCTION)
    element:SetImage(ActionBar.actionBarImage)
    element:SetOffsetX(element:GetImageWidth() / 2)
    local scale_1 = (w.percent[ACTION_BAR_USER_SCALE_W]) / ActionBar.actionBarImage:getWidth()
    local scale_2 = (h.percent[ACTION_BAR_USER_SCALE_H]) / ActionBar.actionBarImage:getHeight()
    local scale = math.min(scale_1, scale_2)
    local rowBackground = loveframes.Create("image")
    rowBackground:SetState(states.STATE_INGAME_CONSTRUCTION)
    rowBackground:SetImage(ActionBar.actionBarRowImage)
    rowBackground:SetScale(scale, scale)
    rowBackground.visible = false
    rowBackground.disableHover = true
    self.rowBackground = rowBackground
    element:SetScale(scale, scale)
    element:SetPos(w.percent[50], h.percent[100] - element:GetImageHeight() * element:GetScaleY())
    local frPopularity = {
        x = element:GetX() - element:GetOffsetX() * scale + 1039 * scale,
        y = element:GetY() - element:GetOffsetY() * scale + 110 * scale,
        width = (1053 - 1020) * scale,
        height = (163 - 145) * scale
    }
    local frGold = {
        x = element:GetX() - element:GetOffsetX() * scale + 1018 * scale,
        y = element:GetY() - element:GetOffsetY() * scale + 133 * scale,
        width = (1053 - 1020) * scale,
        height = (163 - 145) * scale
    }
    local frPopulation = {
        x = element:GetX() - element:GetOffsetX() * scale + 1021 * scale,
        y = element:GetY() - element:GetOffsetY() * scale + 149 * scale,
        width = (1053 - 1020) * scale,
        height = (163 - 145) * scale
    }
    local popularityText = loveframes.Create("text")
    self.popularityText = popularityText
    popularityText:SetState(states.STATE_INGAME_CONSTRUCTION)
    popularityText:SetFont(loveframes.slanted_big_green)
    popularityText:SetPos(frPopularity.x, frPopularity.y)
    popularityText:SetText("")
    local goldText = loveframes.Create("text")
    self.goldText = goldText
    goldText:SetState(states.STATE_INGAME_CONSTRUCTION)
    goldText:SetFont(loveframes.slanted_xsmall_green)
    goldText:SetPos(frGold.x, frGold.y)
    goldText:SetText("")
    local populationText = loveframes.Create("text")
    self.populationText = populationText
    populationText:SetState(states.STATE_INGAME_CONSTRUCTION)
    populationText:SetFont(loveframes.slanted_small_green)
    populationText:SetPos(frPopulation.x, frPopulation.y)
    populationText:SetText("")
    self.element = element
    self.groups = {}
    self.currentGroup = "main"
    self.hasSelectedButton = false
    self.callback = {}
    self.buttonsToAnimate = {}
    self.lastButtonsToAnimate = {}

    self.secondAnimation = anim.newAnimation(ActionBar.actionBarAnimationGrid("4-15", 1), 0.025, function(an)
        an:pause()
        if loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION then
            self.element:SetImage(ActionBar.actionBarImage)
        end
        if self.lastCommand and self.lastCommand ~= "ignoreCommands" then
            local command = self.lastCommand
            self.lastCommand = nil
            self:showGroup(command)
        end
    end)
    self.secondAnimation:pause()
    self.firstAnimation = anim.newAnimation(ActionBar.actionBarAnimationGrid("1-3", 1), 0.025, function(an)
        an:pause()
        self:startButtonAnimation()
        self.animation = self.secondAnimation
        self.animation:gotoFrame(1)
        self.animation:resume()
    end)
    self.firstAnimation:pause()
    self.animation = self.firstAnimation
    self._relayoutFn = function()
        self:relayout()
    end
    if base and base.registerRelayout then
        base.registerRelayout(self._relayoutFn)
    end
end

function ActionBar:relayout()
    if not self.element then
        return
    end
    local scale_1 = (w.percent[ACTION_BAR_USER_SCALE_W]) / ActionBar.actionBarImage:getWidth()
    local scale_2 = (h.percent[ACTION_BAR_USER_SCALE_H]) / ActionBar.actionBarImage:getHeight()
    local scale = math.min(scale_1, scale_2)
    self.element:SetScale(scale, scale)
    self.element:SetPos(w.percent[50], h.percent[100] - self.element:GetImageHeight() * self.element:GetScaleY())
    if self.rowBackground then
        self.rowBackground:SetScale(scale, scale)
    end
    local baseX = self.element:GetX() - self.element:GetOffsetX() * scale
    local baseY = self.element:GetY() - self.element:GetOffsetY() * scale
    if self.popularityText then
        self.popularityText:SetPos(baseX + 1039 * scale, baseY + 110 * scale)
    end
    if self.goldText then
        self.goldText:SetPos(baseX + 1018 * scale, baseY + 133 * scale)
    end
    if self.populationText then
        self.populationText:SetPos(baseX + 1021 * scale, baseY + 149 * scale)
    end
end

function ActionBar:setChosenWheatFarm(farm)
    self.chosenWheatFarm = farm
    local farmUI = package.loaded["states.ui.farms.wheat_farm_ui"]
    if type(farmUI) == "table" and type(farmUI.setFarm) == "function" then
        farmUI.setFarm(farm)
    end
end

function ActionBar:setChosenPreserveWorkshop(workshop)
    self.chosenPreserveWorkshop = workshop
    local workshopUI = package.loaded["states.ui.workshops.preserve_workshop_ui"]
    if type(workshopUI) == "table" and type(workshopUI.setWorkshop) == "function" then
        workshopUI.setWorkshop(workshop)
    end
end

function ActionBar:setChosenGatehouse(structure)
    self.chosenGatehouse = structure
    local gateUI = package.loaded["states.ui.fortifications.gatehouse_ui"]
    if type(gateUI) == "table" and type(gateUI.setStructure) == "function" then
        gateUI.setStructure(structure)
    end
end

function ActionBar:switchMode(mode)
    self:unselectAll()
    if mode ~= "wheat_farm" then
        self.chosenWheatFarm = nil
        local farmUI = package.loaded["states.ui.farms.wheat_farm_ui"]
        if type(farmUI) == "table" then
            farmUI.currentFarm = nil
        end
    end
    if mode ~= "preserve_workshop" then
        self.chosenPreserveWorkshop = nil
        local workshopUI = package.loaded["states.ui.workshops.preserve_workshop_ui"]
        if type(workshopUI) == "table" then
            workshopUI.currentWorkshop = nil
        end
    end
    if mode ~= "gatehouse" then
        self.chosenGatehouse = nil
        local gateUI = package.loaded["states.ui.fortifications.gatehouse_ui"]
        if type(gateUI) == "table" then
            gateUI.currentStructure = nil
        end
    end
    if not _G.BuildController.start then
        _G.BuildController:disable()
    end
    local buildingHover = require("states.ui.building_tooltip")
    _G.DestructionController.active = false
    if mode == "granary" then
        loveframes.SetState(states.STATE_GRANARY)
        self.popularityText:SetState(states.STATE_GRANARY)
        self.populationText:SetState(states.STATE_GRANARY)
        self.goldText:SetState(states.STATE_GRANARY)
        self.element:SetState(states.STATE_GRANARY)
        self.element:SetImage(ActionBar.actionBarGranaryImage)
        buildingHover:SetState(states.STATE_GRANARY)
        self:showGroup(mode)
    elseif mode == "stockpile" then
        loveframes.SetState(states.STATE_STOCKPILE)
        self.popularityText:SetState(states.STATE_STOCKPILE)
        self.populationText:SetState(states.STATE_STOCKPILE)
        self.goldText:SetState(states.STATE_STOCKPILE)
        self.element:SetState(states.STATE_STOCKPILE)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_STOCKPILE)
        self:showGroup(mode)
    elseif mode == "house" or mode == "max_house" then
        loveframes.SetState(states.STATE_HOUSE)
        self.popularityText:SetState(states.STATE_HOUSE)
        self.populationText:SetState(states.STATE_HOUSE)
        self.goldText:SetState(states.STATE_HOUSE)
        self.element:SetState(states.STATE_HOUSE)
        if mode == "house" then
            self.element:SetImage(ActionBar.actionBarHouseImage)
        else
            self.element:SetImage(ActionBar.actionBarHouseMaxLevelImage)
        end
        buildingHover:SetState(states.STATE_HOUSE)
        self:showGroup(mode)
    elseif mode == "market" then
        loveframes.SetState(states.STATE_MARKET_MAIN)
        self.popularityText:SetState(states.STATE_MARKET_MAIN)
        self.populationText:SetState(states.STATE_MARKET_MAIN)
        self.goldText:SetState(states.STATE_MARKET_MAIN)
        self.element:SetState(states.STATE_MARKET_MAIN)
        self.element:SetImage(ActionBar.actionBarMarketImageMain)
        buildingHover:SetState(states.STATE_MARKET_MAIN)
        self:showGroup(mode)
    elseif mode == "market_trade" then
        loveframes.SetState(states.STATE_MARKET)
        self.popularityText:SetState(states.STATE_MARKET)
        self.populationText:SetState(states.STATE_MARKET)
        self.goldText:SetState(states.STATE_MARKET)
        self.element:SetState(states.STATE_MARKET)
        self.element:SetImage(ActionBar.actionBarMarketImage)
        buildingHover:SetState(states.STATE_MARKET)
        self:showGroup(mode)
    elseif mode == "market_fiefs" then
        loveframes.SetState(states.STATE_MARKET_FIEFS)
        self.popularityText:SetState(states.STATE_MARKET_FIEFS)
        self.populationText:SetState(states.STATE_MARKET_FIEFS)
        self.goldText:SetState(states.STATE_MARKET_FIEFS)
        self.element:SetState(states.STATE_MARKET_FIEFS)
        self.element:SetImage(ActionBar.actionBarMarketImage)
        buildingHover:SetState(states.STATE_MARKET_FIEFS)
        self:showGroup(mode)
        local okFief, fiefUI = pcall(require, "states.ui.market.market_fief_trade")
        if okFief and type(fiefUI) == "table" and type(fiefUI.refreshUI) == "function" then
            fiefUI.refreshUI()
        end
    elseif mode == "keep_tax" then
        loveframes.SetState(states.STATE_KEEP_TAX)
        self.popularityText:SetState(states.STATE_KEEP_TAX)
        self.populationText:SetState(states.STATE_KEEP_TAX)
        self.goldText:SetState(states.STATE_KEEP_TAX)
        self.element:SetState(states.STATE_KEEP_TAX)
        self.element:SetImage(ActionBar.actionBarKeepTaxImage)
        buildingHover:SetState(states.STATE_KEEP_TAX)
        self:showGroup(mode)
        local keepTax = package.loaded["states.ui.keep.keep_tax"]
        if type(keepTax) == "table" and type(keepTax.refreshLeviesButton) == "function" then
            keepTax.refreshLeviesButton()
        end
    elseif mode == "armoury" then
        loveframes.SetState(states.STATE_ARMOURY)
        self.popularityText:SetState(states.STATE_ARMOURY)
        self.populationText:SetState(states.STATE_ARMOURY)
        self.goldText:SetState(states.STATE_ARMOURY)
        self.element:SetState(states.STATE_ARMOURY)
        self.element:SetImage(ActionBar.actionBarArmouryImage)
        buildingHover:SetState(states.STATE_ARMOURY)
        self:showGroup(mode)
    elseif mode == "unit_details" then
        loveframes.SetState(states.STATE_UNIT_DETAILS)
        self.popularityText:SetState(states.STATE_UNIT_DETAILS)
        self.populationText:SetState(states.STATE_UNIT_DETAILS)
        self.goldText:SetState(states.STATE_UNIT_DETAILS)
        self.element:SetState(states.STATE_UNIT_DETAILS)
        self.element:SetImage(ActionBar.actionBarUnitDetailsImage)
        buildingHover:SetState(states.STATE_UNIT_DETAILS)
        self:showGroup(mode)
    elseif mode == "barracks" then
        loveframes.SetState(states.STATE_BARRACKS)
        self.popularityText:SetState(states.STATE_BARRACKS)
        self.populationText:SetState(states.STATE_BARRACKS)
        self.goldText:SetState(states.STATE_BARRACKS)
        self.element:SetState(states.STATE_BARRACKS)
        self.element:SetImage(ActionBar.actionBarBarracksImage)
        buildingHover:SetState(states.STATE_BARRACKS)
        self:showGroup(mode)
    elseif mode == "guilds" then
        loveframes.SetState(states.STATE_GUILDS)
        self.popularityText:SetState(states.STATE_GUILDS)
        self.populationText:SetState(states.STATE_GUILDS)
        self.goldText:SetState(states.STATE_GUILDS)
        self.element:SetState(states.STATE_GUILDS)
        self.element:SetImage(ActionBar.actionBarArmouryImage)
        buildingHover:SetState(states.STATE_GUILDS)
        self:showGroup(mode)
    elseif mode == "unitsUI" then
        loveframes.SetState(states.STATE_UNITS)
        self.popularityText:SetState(states.STATE_UNITS)
        self.populationText:SetState(states.STATE_UNITS)
        self.goldText:SetState(states.STATE_UNITS)
        self.element:SetState(states.STATE_UNITS)
        self.element:SetImage(ActionBar.actionBarUnits)
        buildingHover:SetState(states.STATE_UNITS)
        self:showGroup(mode)
    elseif mode == "inn" then
        loveframes.SetState(states.STATE_INN)
        self.popularityText:SetState(states.STATE_INN)
        self.populationText:SetState(states.STATE_INN)
        self.goldText:SetState(states.STATE_INN)
        self.element:SetState(states.STATE_INN)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_INN)
        self:showGroup(mode)
    elseif mode == "religion" then
        loveframes.SetState(states.STATE_RELIGION)
        self.popularityText:SetState(states.STATE_RELIGION)
        self.populationText:SetState(states.STATE_RELIGION)
        self.goldText:SetState(states.STATE_RELIGION)
        self.element:SetState(states.STATE_RELIGION)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_RELIGION)
        self:showGroup(mode)
    elseif mode == "wheat_farm" then
        local okFarm, farmUI = pcall(require, "states.ui.farms.wheat_farm_ui")
        loveframes.SetState(states.STATE_WHEAT_FARM)
        self.popularityText:SetState(states.STATE_WHEAT_FARM)
        self.populationText:SetState(states.STATE_WHEAT_FARM)
        self.goldText:SetState(states.STATE_WHEAT_FARM)
        self.element:SetState(states.STATE_WHEAT_FARM)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_WHEAT_FARM)
        self:showGroup(mode)
        if okFarm and type(farmUI) == "table" and type(farmUI.refreshUI) == "function" then
            farmUI.refreshUI(self.chosenWheatFarm)
        end
    elseif mode == "preserve_workshop" then
        local okWs, workshopUI = pcall(require, "states.ui.workshops.preserve_workshop_ui")
        loveframes.SetState(states.STATE_PRESERVE_WORKSHOP)
        self.popularityText:SetState(states.STATE_PRESERVE_WORKSHOP)
        self.populationText:SetState(states.STATE_PRESERVE_WORKSHOP)
        self.goldText:SetState(states.STATE_PRESERVE_WORKSHOP)
        self.element:SetState(states.STATE_PRESERVE_WORKSHOP)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_PRESERVE_WORKSHOP)
        self:showGroup(mode)
        if okWs and type(workshopUI) == "table" and type(workshopUI.refreshUI) == "function" then
            workshopUI.refreshUI(self.chosenPreserveWorkshop)
        end
    elseif mode == "gatehouse" then
        local okGate, gateUI = pcall(require, "states.ui.fortifications.gatehouse_ui")
        loveframes.SetState(states.STATE_GATEHOUSE)
        self.popularityText:SetState(states.STATE_GATEHOUSE)
        self.populationText:SetState(states.STATE_GATEHOUSE)
        self.goldText:SetState(states.STATE_GATEHOUSE)
        self.element:SetState(states.STATE_GATEHOUSE)
        self.element:SetImage(ActionBar.actionBarStockpileImage)
        buildingHover:SetState(states.STATE_GATEHOUSE)
        self:showGroup(mode)
        if okGate and type(gateUI) == "table" and type(gateUI.refreshUI) == "function" then
            gateUI.refreshUI(self.chosenGatehouse)
        end
    else
        loveframes.SetState(states.STATE_INGAME_CONSTRUCTION)
        self.popularityText:SetState(states.STATE_INGAME_CONSTRUCTION)
        self.populationText:SetState(states.STATE_INGAME_CONSTRUCTION)
        self.goldText:SetState(states.STATE_INGAME_CONSTRUCTION)
        self.element:SetState(states.STATE_INGAME_CONSTRUCTION)
        self.element:SetImage(ActionBar.actionBarImage)
        buildingHover:SetState(states.STATE_INGAME_CONSTRUCTION)
        if _G.BuildController.start then
            self:showGroup("start", nil, true)
        else
            self:showGroup("main", nil)
        end
    end
end

function ActionBar:animate()
    if self.lastCommand and self.lastCommand ~= "ignoreCommands" then
        -- update faster when we have an extra command
        self.animation:update(love.timer.getDelta())
    end
    self.animation:update(love.timer.getDelta())
    for _, btn in ipairs(self.buttonsToAnimate) do
        btn:update()
    end
    for _, btn in ipairs(self.lastButtonsToAnimate) do
        btn:update()
    end
end

function ActionBar:draw()
    local actionBarFrames = require("states.ui.action_bar_frames")
    if self.animation.status ~= "paused" then
        local scale = self.element.scalex
        self.animation:draw(ActionBar.actionBarAnimation, actionBarFrames.frFull.x + 228 * scale,
            actionBarFrames.frFull.y + 109 * scale, 0,
            scale,
            scale)
    end
    if self.currentGroup == "main" and loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION
        and love and love.graphics and love.graphics.circle and love.graphics.setColor and love.graphics.setLineWidth then
        local okLevy, FeudalLevyController = pcall(require, "objects.Economy.FeudalLevyController")
        if okLevy and FeudalLevyController and FeudalLevyController.getActiveLevies then
            local activeLevies = FeudalLevyController.getActiveLevies()
            local count = #activeLevies
            if count > 0 and actionBarFrames.frAction_9 then
                local slot9 = actionBarFrames.frAction_9
                local scale = self.element.scalex
                local radius = math.max(7, math.floor(9 * scale))
                local cx = slot9.x + slot9.width - radius - 2 * scale
                local cy = slot9.y + radius + 2 * scale
                local overdue = FeudalLevyController.getOverduePenalty and FeudalLevyController.getOverduePenalty() > 0
                love.graphics.push("all")
                if overdue then
                    love.graphics.setColor(0.75, 0.14, 0.14, 0.96)
                else
                    love.graphics.setColor(0.62, 0.18, 0.14, 0.96)
                end
                love.graphics.circle("fill", cx, cy, radius)
                love.graphics.setColor(0.94, 0.78, 0.36, 1)
                love.graphics.setLineWidth(1.5)
                love.graphics.circle("line", cx, cy, radius)
                local countStr = tostring(count)
                love.graphics.setColor(0.99, 0.96, 0.86, 1)
                if loveframes.basicfontsmall and love.graphics.setFont then
                    love.graphics.setFont(loveframes.basicfontsmall)
                    local fw = loveframes.basicfontsmall:getWidth(countStr)
                    local fh = loveframes.basicfontsmall:getHeight()
                    love.graphics.print(countStr, math.floor(cx - fw * 0.5), math.floor(cy - fh * 0.5))
                elseif love.graphics.printf then
                    love.graphics.printf(countStr, cx - radius, cy - 6, radius * 2, "center")
                end
                love.graphics.pop()
            end
        end
    end
end

function ActionBar:updatePopularityCount()
    if _G.state.popularity == nil then
        return
    end

    if _G.state.popularity >= 50 then
        self.popularityText:SetFont(loveframes.slanted_big_green)
    else
        self.popularityText:SetFont(loveframes.slanted_big_red)
    end
    local effects = _G.PopularityController.effects
    local neutral, bad, good = { color = { 0.305 + 0.5, 0.29 + 0.5, 0.125 + 0.5, 1 } }, { color = { 0.79, 0, 0, 1 } }, { color = { 0, 0.89, 0, 1 } }
    local taxColor, rationColor, fearColor, totalColor, aleColor, religionColor
    if effects.tax < 0 then
        taxColor = bad
    elseif effects.tax == 0 then
        taxColor = neutral
    elseif effects.tax > 0 then
        taxColor = good
    end
    if effects.rations < 0 then
        rationColor = bad
    elseif effects.rations == 0 then
        rationColor = neutral
    elseif effects.rations > 0 then
        rationColor = good
    end
    local fearFactor = effects.fearFactor ~= nil and effects.fearFactor or (effects.positiveBuildings or 0)
    if fearFactor < 0 then
        fearColor = bad
    elseif fearFactor == 0 then
        fearColor = neutral
    elseif fearFactor > 0 then
        fearColor = good
    end
    if effects.ale == 0 then
        aleColor = neutral
    elseif effects.ale > 0 then
        aleColor = good
    end
    if effects.religion == 0 then
        religionColor = neutral
    elseif effects.religion > 0 then
        religionColor = good
    end
    local total = effects.tax + effects.rations + fearFactor + effects.ale + effects.religion
    if total < 0 then
        totalColor = bad
    elseif total == 0 then
        totalColor = neutral
    elseif total > 0 then
        totalColor = good
        total = "+" .. tostring(total)
    end
    local tooltip = {
        taxColor, ("\tTaxes: %d\n"):format(effects.tax),
        rationColor, ("\tRations: %d\n"):format(effects.rations),
        aleColor, ("\tAle: %d\n"):format(effects.ale),
        religionColor, ("\tReligion: %d\n"):format(effects.religion),
        fearColor, ("\tFear factor: %d\n"):format(fearFactor),
        totalColor, ("\n\tTotal: %s"):format(tostring(total)),
    }

    self.popularityText:setTooltip("Popularity", tooltip)

    self.popularityText:SetText(_G.state.popularity)
end

function ActionBar:updateGoldCount()
    if _G.state.gold >= 10 then
        self.goldText:SetFont(loveframes.slanted_xsmall_green)
    else
        self.goldText:SetFont(loveframes.slanted_xsmall_red)
    end
    -- Poor man's right align
    local roundGold = math.floor(_G.state.gold)
    if roundGold >= 1000 then
        self.goldText:SetText(roundGold)
    elseif roundGold >= 100 then
        self.goldText:SetText(" " .. roundGold)
    elseif roundGold >= 10 then
        self.goldText:SetText("  " .. roundGold)
    elseif roundGold >= 0 then
        self.goldText:SetText("   " .. roundGold)
    else
        self.goldText:SetText(tostring(roundGold))
    end
end

function ActionBar:unlockTier(level)
    _G.state.tier = level
    _G.bus.emit(Events.OnTierUpgraded, level)
end

function ActionBar:updatePopulationCount()
    if _G.debugMode and not self._debugPopulationListenerRegistered then
        self._debugPopulationListenerRegistered = true
        _G.bus.on(Events.OnPopulationChange, print)
    end
    if _G.state.population == _G.state.maxPopulation then
        self.populationText:SetFont(loveframes.slanted_small_red)
    else
        self.populationText:SetFont(loveframes.slanted_small_green)
    end
    self.populationText:SetText(_G.state.population .. "/" .. _G.state.maxPopulation)
end

function ActionBar:activateButton(position)
    if self.groups[self.currentGroup] then
        local button = self.groups[self.currentGroup][position]
        if button and not button.disabled then
            button:press()
        end
    end
end

function ActionBar:keypressed(key, _scancode)
    local event = keybindManager:getEventForKeypress(key)
    if event == EVENT.ActionBar1 then
        self:activateButton(1)
    elseif event == EVENT.ActionBar2 then
        self:activateButton(2)
    elseif event == EVENT.ActionBar3 then
        self:activateButton(3)
    elseif event == EVENT.ActionBar4 then
        self:activateButton(4)
    elseif event == EVENT.ActionBar5 then
        self:activateButton(5)
    elseif event == EVENT.ActionBar6 then
        self:activateButton(6)
    elseif event == EVENT.ActionBar7 then
        self:activateButton(7)
    elseif event == EVENT.ActionBar8 then
        self:activateButton(8)
    elseif event == EVENT.ActionBar9 then
        self:activateButton(9)
    elseif event == EVENT.ActionBar10 then
        self:activateButton(10)
    elseif event == EVENT.ActionBar11 then
        self:activateButton(11)
    elseif event == EVENT.ActionBar12 then
        self:activateButton(12)
    end
end

function ActionBar:unselectAll()
    for _, group in pairs(self.groups) do
        for _, el in pairs(group) do
            el:unselect()
        end
    end
    self.hasSelectedButton = false
end

function ActionBar:selectButton(element)
    for _, el in pairs(self.groups[element.group]) do
        if el ~= element then
            el:unselect()
        end
    end
    element:select()
    self.hasSelectedButton = true
    _G.playInterfaceSfx(_G.fx["woodpush2"], 1)
end

function ActionBar:registerGroup(name, listOfElements, callback)
    if callback and type(callback) ~= "function" then error("expected function as a parameter, not " .. type(callback)) end
    self.groups[name] = {}
    self.callback[name] = callback
    for _, v in ipairs(listOfElements) do
        v.group = name
        self.groups[name][v.position] = v
    end
end

function ActionBar:hideGroup(name)
    if not name or not self.groups[name] then
        return
    end
    for _, el in pairs(self.groups[name]) do
        el:hide()
    end
end

function ActionBar:getCurrentGroup()
    return self.currentGroup
end

function ActionBar:showGroup(name, playSound, skipAnimation)
    if name == self.currentGroup then return end
    local animateConstructionBar = loveframes.GetState() == states.STATE_INGAME_CONSTRUCTION and not skipAnimation
    if self.animation.status ~= "paused" then
        if animateConstructionBar then
            if self.lastCommand == nil then
                self.lastCommand = name
            else
                self.lastCommand = "ignoreCommands"
            end
            return
        end
        self.animation:pause()
        self.lastCommand = nil
    end
    if playSound then
        _G.playInterfaceSfx(playSound, 1)
    end
    if loveframes.GetState() ~= states.STATE_INGAME_CONSTRUCTION then
        self.animation:pause()
        for k, _ in pairs(self.groups) do
            if k ~= name then
                self:hideGroup(k)
            end
        end
    end
    self.currentGroup = name
    if self.callback[name] then
        self.callback[name]()
    end
    if animateConstructionBar then
        self.firstAnimation = anim.newAnimation(ActionBar.actionBarAnimationGrid("1-3", 1), 0.025, function(an)
            an:pause()
            self:startButtonAnimation()
            self.animation = self.secondAnimation
            self.animation:gotoFrame(1)
            self.animation:resume()
            for _, btn in ipairs(self.buttonsToAnimate) do
                btn:scrollDown(self.animation)
            end
        end)
        self.lastButtonsToAnimate = {}
        for _, btn in ipairs(self.buttonsToAnimate) do
            btn:scrollUp(self.firstAnimation)
            self.lastButtonsToAnimate[#self.lastButtonsToAnimate + 1] = btn
        end
    else
        for k, _ in pairs(self.groups) do
            if k ~= name then
                self:hideGroup(k)
            end
        end
    end
    self.buttonsToAnimate = {}
    if name and self.groups[name] then
        for _, el in pairs(self.groups[name]) do
            if animateConstructionBar then
                self.buttonsToAnimate[#self.buttonsToAnimate + 1] = el
            else
                el:show(true)
            end
        end
    end
    self.targetImage = self.actionBarAnim
    if animateConstructionBar then
        self.animation = self.firstAnimation
        self.animation:gotoFrame(1)
        self.animation:resume()
        _G.playInterfaceSfx(_G.fx["action_bar_rotate"])
        self.element:SetImage(ActionBar.actionBarCutoffImage)
    end
end

function ActionBar:startButtonAnimation()
    for _, btn in ipairs(self.buttonsToAnimate) do
        btn:show()
    end
end

function ActionBar:hide()
    self.element.visible = false
end

function ActionBar:show()
    self.element.visible = true
end

return ActionBar:new()
