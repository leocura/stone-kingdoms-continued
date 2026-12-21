local el, setBuildingsTooltips = ...

local states = require("states.ui.states")
local ActionBarButton = require("states.ui.ActionBarButton")
local ActionBar = require("states.ui.ActionBar")
local Events = require("objects.Enums.Events")
local SID = require("objects.Controllers.LanguageController").lines

local function makeBuildButton(iconPath, slot, buildingId)
    local btn = ActionBarButton:new(require("objects.Controllers.RenderUtils").loadImageSafe(iconPath),
        states.STATE_INGAME_CONSTRUCTION, slot, false, nil)
    btn:setOnClick(function()
        _G.BuildController:set(buildingId, function()
            btn:unselect()
        end)
        ActionBar:selectButton(btn)
    end)
    return btn
end

local statueNordicButton = makeBuildButton("assets/ui/decor/statue_nordic_ab.png", 1, "StatueNordic")
local statueButton = makeBuildButton("assets/ui/decor/statue_ab.png", 2, "Statue")
local shrineButton = makeBuildButton("assets/ui/decor/shrine_ab.png", 3, "Shrine")
local wellButton = makeBuildButton("assets/ui/decor/well_ab.png", 4, "Well")

local function entry(btn, id, key, fallbackName, fallbackDesc, tier)
    local loc = SID.buildings and SID.buildings[key]
    return {
        button = btn,
        id = id,
        name = (loc and loc.name) or fallbackName,
        description = (loc and loc.description) or fallbackDesc,
        tier = tier,
    }
end

local buildings = {
    entry(statueNordicButton, "StatueNordic", "statueNordic", "Nordic Statue",
        "A carved northern monument (+1 Good Factor).", 2),
    entry(statueButton, "Statue", "statue", "Statue", "A fine stone statue (+1 Good Factor).", 2),
    entry(shrineButton, "Shrine", "shrine", "Shrine", "A peaceful roadside shrine (+1 Good Factor).", 1),
    entry(wellButton, "Well", "well", "Village Well", "A stone village well (+1 Good Factor).", 1),
}

local function displayTooltips()
    if ActionBar:getCurrentGroup() ~= "goodBuildings" then
        return
    end
    setBuildingsTooltips(buildings)
end

_G.bus.on(Events.OnResourceStore, displayTooltips)
_G.bus.on(Events.OnResourceTake, displayTooltips)
_G.bus.on(Events.OnGoldChanged, displayTooltips)
_G.bus.on(Events.OnTierUpgraded, displayTooltips)

local createBackButton = require("states.ui.construction.back_button_factory")
local createDestroyButton = require("states.ui.construction.destroy_button_factory")

local backButton = createBackButton()
backButton:setOnClick(function()
    ActionBar:showGroup("house", _G.fx["metpush13"])
end)

el.buttons.goodBuildingsButton:setOnClick(function()
    ActionBar:showGroup("goodBuildings", _G.fx["metpush13"])
    displayTooltips()
end)

ActionBar:registerGroup("goodBuildings", {
    statueNordicButton, statueButton, shrineButton, wellButton,
    backButton, createDestroyButton()
}, displayTooltips)
