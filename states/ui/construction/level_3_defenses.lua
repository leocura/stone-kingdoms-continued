local el, setBuildingsTooltips = ...

local states = require("states.ui.states")
local ActionBarButton = require("states.ui.ActionBarButton")
local ActionBar = require("states.ui.ActionBar")
local Events = require("objects.Enums.Events")
local SID = require("objects.Controllers.LanguageController").lines

local RenderUtils = require("objects.Controllers.RenderUtils")
local moatButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/moat_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 1, false, nil)
moatButton:setOnClick(function()
    _G.BuildController:set("Moat", function()
        moatButton:unselect()
    end)
    ActionBar:selectButton(moatButton)
end)

local drawbridgeEastButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/drawbridge_east_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 2, false, nil)
drawbridgeEastButton:setOnClick(function()
    _G.BuildController:set("DrawbridgeEast", function()
        drawbridgeEastButton:unselect()
    end)
    ActionBar:selectButton(drawbridgeEastButton)
end)

local drawbridgeSouthButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/drawbridge_south_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 3, false, nil)
drawbridgeSouthButton:setOnClick(function()
    _G.BuildController:set("DrawbridgeSouth", function()
        drawbridgeSouthButton:unselect()
    end)
    ActionBar:selectButton(drawbridgeSouthButton)
end)

local pitchDitchButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/pitch_ditch_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 4, false, nil)
pitchDitchButton:setOnClick(function()
    _G.BuildController:set("PitchDitch", function()
        pitchDitchButton:unselect()
    end)
    ActionBar:selectButton(pitchDitchButton)
end)

local boilingOilButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/boiling_oil_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 5, false, nil)
boilingOilButton:setOnClick(function()
    _G.BuildController:set("BoilingOilPot", function()
        boilingOilButton:unselect()
    end)
    ActionBar:selectButton(boilingOilButton)
end)

local killingPitsButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/defenses/killing_pits_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 6, false, nil)
killingPitsButton:setOnClick(function()
    _G.BuildController:set("KillingPits", function()
        killingPitsButton:unselect()
    end)
    ActionBar:selectButton(killingPitsButton)
end)

local defenseBuildings = {
    {
        button = moatButton,
        id = "Moat",
        name = (SID.buildings.moat and SID.buildings.moat.name) or "Moat Trench",
        description = (SID.buildings.moat and SID.buildings.moat.description)
            or "A deep trench that blocks enemy movement.",
        tier = 2,
    },
    {
        button = drawbridgeEastButton,
        id = "DrawbridgeEast",
        name = (SID.buildings.drawbridgeEast and SID.buildings.drawbridgeEast.name) or "Drawbridge (East)",
        description = (SID.buildings.drawbridgeEast and SID.buildings.drawbridgeEast.description)
            or "A toggleable wooden bridge crossing moats.",
        tier = 2,
    },
    {
        button = drawbridgeSouthButton,
        id = "DrawbridgeSouth",
        name = (SID.buildings.drawbridgeSouth and SID.buildings.drawbridgeSouth.name) or "Drawbridge (South)",
        description = (SID.buildings.drawbridgeSouth and SID.buildings.drawbridgeSouth.description)
            or "A toggleable wooden bridge crossing moats.",
        tier = 2,
    },
    {
        button = pitchDitchButton,
        id = "PitchDitch",
        name = (SID.buildings.pitchDitch and SID.buildings.pitchDitch.name) or "Pitch Ditch",
        description = ((SID.buildings.pitchDitch and SID.buildings.pitchDitch.description)
            or "Flammable pitch trap ignited by flaming arrows or boiling oil.")
            .. " Warning: Fire harms ALL units, including friendlies!",
        tier = 3,
    },
    {
        button = boilingOilButton,
        id = "BoilingOilPot",
        name = (SID.buildings.boilingOilPot and SID.buildings.boilingOilPot.name) or "Boiling Oil Pot",
        description = (SID.buildings.boilingOilPot and SID.buildings.boilingOilPot.description)
            or "Manned by an Engineer to pour scalding oil on attackers below.",
        tier = 3,
    },
    {
        button = killingPitsButton,
        id = "KillingPits",
        name = (SID.buildings.killingPits and SID.buildings.killingPits.name) or "Killing Pits",
        description = (SID.buildings.killingPits and SID.buildings.killingPits.description)
            or "Concealed spike trap that pierces hostile ground units.",
        tier = 2,
    },
}

local function displayTooltips()
    if ActionBar:getCurrentGroup() ~= "defenses" then
        return
    end
    setBuildingsTooltips(defenseBuildings)
end

_G.bus.on(Events.OnResourceStore, displayTooltips)
_G.bus.on(Events.OnResourceTake, displayTooltips)
_G.bus.on(Events.OnGoldChanged, displayTooltips)
_G.bus.on(Events.OnTierUpgraded, displayTooltips)

el.buttons.defensesButton:setOnClick(function()
    ActionBar:showGroup("defenses", _G.fx["metpush15"])
    displayTooltips()
end)

local defensesBackButton = ActionBarButton:new(RenderUtils.loadImageSafe("assets/ui/back_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 12)
defensesBackButton:setOnClick(function()
    ActionBar:showGroup("castle", _G.fx["metpush15"])
    if not _G.BuildController.start then
        _G.BuildController:disable()
        if _G.BuildController.onBuildCallback then
            _G.BuildController.onBuildCallback()
            _G.BuildController.onBuildCallback = nil
            ActionBar:unselectAll()
        end
    end
end)

local createDestroyButton = require("states.ui.construction.destroy_button_factory")
ActionBar:registerGroup("defenses", {
    moatButton, drawbridgeEastButton, drawbridgeSouthButton, pitchDitchButton,
    boilingOilButton, killingPitsButton, defensesBackButton, createDestroyButton()
})
