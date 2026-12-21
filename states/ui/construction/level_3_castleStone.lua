local el, setBuildingsTooltips = ...

local states = require("states.ui.states")
local ActionBarButton = require("states.ui.ActionBarButton")
local ActionBar = require("states.ui.ActionBar")
local Events = require("objects.Enums.Events")
local SID = require("objects.Controllers.LanguageController").lines

local stoneWallButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_wall_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 1, false, nil)
stoneWallButton:setOnClick(
    function(self)
        ActionBar:selectButton(stoneWallButton)
        _G.BuildController:set(
            "StoneWall", function()
                stoneWallButton:unselect()
            end)
    end)
stoneWallButton:setOnUnselect(function()
    local WallController = require("objects.Controllers.WallController")
    WallController.clicked = false
end)

local stoneStairsButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_stairs_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 2, false, nil)
stoneStairsButton:setOnClick(
    function(self)
        ActionBar:selectButton(stoneStairsButton)
        _G.BuildController:set(
            "StoneStairs", function()
                stoneStairsButton:unselect()
            end)
    end)
stoneStairsButton:setOnUnselect(function()
    local WallController = require("objects.Controllers.WallController")
    WallController.clicked = false
end)

local stoneBattlementsButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_battlements_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 3, false, nil)
stoneBattlementsButton:setOnClick(
    function(self)
        ActionBar:selectButton(stoneBattlementsButton)
        _G.BuildController:set(
            "Crenellation", function()
                stoneBattlementsButton:unselect()
            end)
    end)
stoneBattlementsButton:setOnUnselect(function()
    local WallController = require("objects.Controllers.WallController")
    WallController.clicked = false
end)

local perimeterTowerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/perimeter_tower_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 4, false, nil)
perimeterTowerButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "PerimeterTower", function()
                perimeterTowerButton:unselect()
            end)
        ActionBar:selectButton(perimeterTowerButton)
    end)

local defenseTowerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/defense_tower_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 5, false, nil)
defenseTowerButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "DefenseTower", function()
                defenseTowerButton:unselect()
            end)
        ActionBar:selectButton(defenseTowerButton)
    end)
local squareTowerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/square_tower_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 6, false, nil)
squareTowerButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "SquareTower", function()
                squareTowerButton:unselect()
            end)
        ActionBar:selectButton(squareTowerButton)
    end)
local roundTowerButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/round_tower_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 7, false, nil)
roundTowerButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "RoundTower", function()
                roundTowerButton:unselect()
            end)
        ActionBar:selectButton(roundTowerButton)
    end)

local stoneGatesButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_gate_east_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 8, false, nil)
stoneGatesButton:setTooltip(
    (SID.buildings.stoneGates and SID.buildings.stoneGates.name) or "Stone Gates",
    (SID.buildings.stoneGates and SID.buildings.stoneGates.description) or "Small and large stone gatehouses"
)

local stoneGateEastButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_gate_east_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 1, false, nil)
stoneGateEastButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "StoneGateEast", function()
                stoneGateEastButton:unselect()
            end)
        ActionBar:selectButton(stoneGateEastButton)
    end)

local stoneGateSouthButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_gate_south_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 2, false, nil)
stoneGateSouthButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "StoneGateSouth", function()
                stoneGateSouthButton:unselect()
            end)
        ActionBar:selectButton(stoneGateSouthButton)
    end)

local stoneGateEastBigButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_gate_big_east_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 3, false, nil)
stoneGateEastBigButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "StoneGateBigEast", function()
                stoneGateEastBigButton:unselect()
            end)
        ActionBar:selectButton(stoneGateEastBigButton)
    end)

local stoneGateSouthBigButton = ActionBarButton:new(love.graphics.newImage("assets/ui/fortifications/stone/stone_gate_big_south_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 4, false, nil)
stoneGateSouthBigButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "StoneGateBigSouth", function()
                stoneGateSouthBigButton:unselect()
            end)
        ActionBar:selectButton(stoneGateSouthBigButton)
    end)

local buildings = {
    {
        button = stoneWallButton,
        id = "StoneWall",
        name = (SID.buildings.stoneWall and SID.buildings.stoneWall.name) or "Stone Wall",
        description = (SID.buildings.stoneWall and SID.buildings.stoneWall.description) or "A sturdy walkable stone rampart wall.",
        tier = 3
    },
    {
        button = stoneStairsButton,
        id = "StoneStairs",
        name = (SID.buildings.stoneStairs and SID.buildings.stoneStairs.name) or "Stone Stairs",
        description = (SID.buildings.stoneStairs and SID.buildings.stoneStairs.description) or "Connects ground level to stone ramparts.",
        tier = 3
    },
    {
        button = stoneBattlementsButton,
        id = "Crenellation",
        name = (SID.buildings.crenellation and SID.buildings.crenellation.name) or "Crenellations",
        description = (SID.buildings.crenellation and SID.buildings.crenellation.description) or "Upgrades an existing stone wall with battlements.",
        tier = 3
    },
    { button = perimeterTowerButton,    id = "PerimeterTower",    name = SID.buildings.perimeterTower.name,    description = SID.buildings.perimeterTower.description,    tier = 3 },
    { button = defenseTowerButton,      id = "DefenseTower",      name = SID.buildings.defenseTower.name,      description = SID.buildings.defenseTower.description,      tier = 3 },
    { button = squareTowerButton,       id = "SquareTower",       name = SID.buildings.squareTower.name,       description = SID.buildings.squareTower.description,       tier = 4 },
    { button = roundTowerButton,        id = "RoundTower",        name = SID.buildings.roundTower.name,        description = SID.buildings.roundTower.description,        tier = 4 }
}

local gateBuildings = {
    { button = stoneGateEastButton,     id = "StoneGateEast",     name = SID.buildings.stoneGateEast.name,     description = SID.buildings.stoneGateEast.description,     tier = 3 },
    { button = stoneGateSouthButton,    id = "StoneGateSouth",    name = SID.buildings.stoneGateSouth.name,    description = SID.buildings.stoneGateSouth.description,    tier = 3 },
    { button = stoneGateEastBigButton,  id = "StoneGateBigEast",  name = SID.buildings.stoneGateEastBig.name,  description = SID.buildings.stoneGateEastBig.description,  tier = 4 },
    { button = stoneGateSouthBigButton, id = "StoneGateBigSouth", name = SID.buildings.stoneGateSouthBig.name, description = SID.buildings.stoneGateSouthBig.description, tier = 4 }
}

local function displayTooltips()
    local currentGroup = ActionBar:getCurrentGroup()
    if currentGroup == "stoneBuildings" then
        setBuildingsTooltips(buildings)
    elseif currentGroup == "stoneGates" then
        setBuildingsTooltips(gateBuildings)
    end
end

_G.bus.on(Events.OnResourceStore, displayTooltips)
_G.bus.on(Events.OnResourceTake, displayTooltips)
_G.bus.on(Events.OnGoldChanged, displayTooltips)
_G.bus.on(Events.OnTierUpgraded, displayTooltips)

el.buttons.stoneBuildings:setOnClick(function(self)
    ActionBar:showGroup("stoneBuildings", _G.fx["metpush15"])
    displayTooltips()
end)

stoneGatesButton:setOnClick(function(self)
    ActionBar:showGroup("stoneGates", _G.fx["metpush15"])
    displayTooltips()
end)

local gatesBackButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"),
    states.STATE_INGAME_CONSTRUCTION, 12)
gatesBackButton:setOnClick(function(self)
    ActionBar:showGroup("stoneBuildings", _G.fx["metpush15"])
    if not _G.BuildController.start then
        _G.BuildController:disable()
        if _G.BuildController.onBuildCallback then
            _G.BuildController.onBuildCallback()
            _G.BuildController.onBuildCallback = nil
            ActionBar:unselectAll()
        end
    end
    displayTooltips()
end)

local createBackButton = require("states.ui.construction.back_button_factory")
local createDestroyButton = require("states.ui.construction.destroy_button_factory")
ActionBar:registerGroup("stoneBuildings",
    { stoneWallButton, stoneStairsButton, stoneBattlementsButton, perimeterTowerButton, defenseTowerButton,
        squareTowerButton, roundTowerButton, stoneGatesButton, createBackButton(), createDestroyButton() })
ActionBar:registerGroup("stoneGates",
    { stoneGateEastButton, stoneGateSouthButton, stoneGateEastBigButton, stoneGateSouthBigButton,
        gatesBackButton, createDestroyButton() })
