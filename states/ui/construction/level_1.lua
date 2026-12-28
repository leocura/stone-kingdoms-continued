local states = require("states.ui.states")
local ab = require("states.ui.action_bar_frames")
local ActionBarButton = require("states.ui.ActionBarButton")
local ActionBar = require("states.ui.ActionBar")
local SID = require("objects.Controllers.LanguageController").lines
local EconomyText = require("objects.Economy.EconomyText")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")

local castleButton = ActionBarButton:new(love.graphics.newImage("assets/ui/castle_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 1)
castleButton:setTooltip(SID.groups.castle.name, SID.groups.castle.description)

local hammerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/hammer_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 2)
hammerButton:setTooltip(SID.groups.industry.name, SID.groups.industry.description)

local appleButton = ActionBarButton:new(love.graphics.newImage("assets/ui/apple_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 3)
appleButton:setTooltip(SID.groups.apple.name, SID.groups.apple.description)

local houseButton = ActionBarButton:new(love.graphics.newImage("assets/ui/house_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 4)
houseButton:setTooltip(SID.groups.house.name, SID.groups.house.description)

local shieldButton = ActionBarButton:new(love.graphics.newImage("assets/ui/shield_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 5)
shieldButton:setTooltip(SID.groups.shield.name, SID.groups.shield.description)

local sickleButton = ActionBarButton:new(love.graphics.newImage("assets/ui/sickle_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 6)
sickleButton:setTooltip(SID.groups.sickle.name, SID.groups.sickle.description)

local ledgerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/goods/scalesIcon.png"),
    states.STATE_INGAME_CONSTRUCTION, 9)
local function refreshLedgerButtonTooltip()
    local activeLevies = FeudalLevyController.getActiveLevies()
    local title = EconomyText.get("ledger.title", "Economic Ledger")
    local body
    if #activeLevies > 0 then
        body = EconomyText.format(
            "ledger.buttonActiveLeviesTooltip",
            "Economic Ledger (L) — %d active levy(ies)",
            #activeLevies
        )
    else
        body = EconomyText.get("ledger.buttonTooltip", "Economic Ledger (L)")
    end
    ledgerButton:setTooltip(title, body)
end
refreshLedgerButtonTooltip()
ledgerButton:setOnClick(function()
    local LedgerOverlay = require("states.ui.ledger.ledger_overlay")
    LedgerOverlay.toggle()
    refreshLedgerButtonTooltip()
end)
local origLedgerEnter = ledgerButton.background.OnMouseEnter
ledgerButton.background.OnMouseEnter = function(element)
    refreshLedgerButtonTooltip()
    if origLedgerEnter then
        origLedgerEnter(element)
    end
end
ActionBar.ledgerButton = ledgerButton

local sleepButton = ActionBarButton:new(love.graphics.newImage("assets/ui/sleepButton.png"),
    states.STATE_INGAME_CONSTRUCTION, 10)
sleepButton:setTooltip("Sleep", "Enter sleep mode. Click on a building to halt production.")
sleepButton:setOnClick(function(self)
    ActionBar:unselectAll()
    local enabled = _G.SleepController:toggle()
    if enabled then
        sleepButton:setTooltip("Exit Sleep Mode", "Exit sleep mode.")
        ActionBar:selectButton(sleepButton)
    end
end)

sleepButton:setOnUnselect(function(self)
    sleepButton:setTooltip("Sleep", "Exit sleep mode.")
    _G.SleepController:disable()
end)


local createDestroyButton = require("states.ui.construction.destroy_button_factory")
ActionBar:registerGroup("main",
    { castleButton, hammerButton, appleButton, houseButton, shieldButton, sickleButton, ledgerButton, sleepButton, createDestroyButton() })

ActionBar:showGroup("main")
local elements = {
    buttons = {
        castleButton = castleButton,
        hammerButton = hammerButton,
        appleButton = appleButton,
        houseButton = houseButton,
        shieldButton = shieldButton,
        sickleButton = sickleButton,
        ledgerButton = ledgerButton
    },
    refreshLedgerButtonTooltip = refreshLedgerButtonTooltip,
    parentScale = ab.frFull.scale
}

---@param buildingIndex string
---@param buildingDescription string
---@return table|string
local function getCostAndType(buildId, buildingDescription)
    local buildings = require("objects.buildings")
    if buildId == "Stronghold" then
        return "Not supported yet"
    end
    local c = buildings[buildId].cost
    local costtype = ""
    local fullText = { buildingDescription, "\n" }
    local affordable = true
    local first = true
    if c then
        for type, quantity in pairs(c) do
            if (type == "gold" and quantity > _G.state.gold) or (type ~= "gold" and quantity > _G.state.resources[type]) then
                affordable = false
            else
                affordable = true
            end
            if not first then
                fullText[#fullText + 1] = "\n"
            end
            first = false
            if type == "gold" then
                costtype = " • " .. quantity .. " (" .. _G.state.gold .. ") " .. (SID[type] or type)
            else
                costtype = " • " ..
                    quantity .. " (" .. _G.state.resources[type] .. ") " .. (SID[type] or type)
            end
            if not affordable then
                fullText[#fullText + 1] = { color = { 1, 0, 0, 1 } }
                fullText[#fullText + 1] = costtype
            else
                fullText[#fullText + 1] = { color = { 0.67 + 0.1, 1, 0.57 + 0.1, 1 } }
                fullText[#fullText + 1] = costtype
            end
        end
        return fullText
    end
    return ""
end

---@class Building
---@field button ActionBarButton
---@field id string|nil
---@field name string
---@field description string
---@field tier number
---@field desription string
---@param buildings table<number, Building>
local function setBuildingsTooltips(buildings)
    for _, building in ipairs(buildings) do
        local tooltipText = getCostAndType(building.id or building.name, building.description)
        building.button:setTooltip(building.name, tooltipText)
        if building.tier <= _G.state.tier then
            building.button:enable()
        else
            building.button:disable()
            building.button:setTooltip(SID.tips.upgradeKeep)
        end
    end
end

---@param buttonList table<string, ActionBarButton>
local function disableUnavailableButtons(buttonList)
    local lockedList = _G.MissionController:getLockedBuildings()

    if lockedList ~= nil then
        for _, value in ipairs(lockedList) do
            local button = buttonList[value]
            if button then
                button:disable(SID.tips.notAvailableInMission)
            end
        end
    end
end

package.loaded["states.ui.construction.level_2_castle"] = love.filesystem.load(
    "states/ui/construction/level_2_castle.lua")(elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
package.loaded["states.ui.construction.level_2_farms"] = love.filesystem.load("states/ui/construction/level_2_farms.lua")(
    elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
package.loaded["states.ui.construction.level_2_resource"] = love.filesystem.load(
    "states/ui/construction/level_2_resource.lua")(elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
package.loaded["states.ui.construction.level_2_house"] = love.filesystem.load("states/ui/construction/level_2_house.lua")(
    elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
package.loaded["states.ui.construction.level_2_sickle"] = love.filesystem.load(
    "states/ui/construction/level_2_sickle.lua")(elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
package.loaded["states.ui.construction.level_2_shield"] = love.filesystem.load(
    "states/ui/construction/level_2_shield.lua")(elements, setBuildingsTooltips, disableUnavailableButtons, sleepButton)
