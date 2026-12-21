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

local dungeonButton = makeBuildButton("assets/ui/decor/dungeon_ab.png", 1, "Dungeon")
local rackButton = makeBuildButton("assets/ui/decor/rack_ab.png", 2, "Rack")
local stakeButton = makeBuildButton("assets/ui/decor/stake_ab.png", 3, "Stake")
local stocksButton = makeBuildButton("assets/ui/decor/stocks_ab.png", 4, "Stocks")
local duckingStoolButton = makeBuildButton("assets/ui/decor/ducking_stool_ab.png", 5, "DuckingStool")
local choppingBlockButton = makeBuildButton("assets/ui/decor/chopping_block_ab.png", 6, "ChoppingBlock")
local stretchingRackButton = makeBuildButton("assets/ui/decor/stretching_rack_ab.png", 7, "StretchingRack")
local headOnStickButton = makeBuildButton("assets/ui/decor/head_on_stick_ab.png", 8, "HeadOnStick")
local graveyardButton = makeBuildButton("assets/ui/decor/graveyard_ab.png", 9, "Graveyard")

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
    entry(dungeonButton, "Dungeon", "dungeon", "Dungeon", "A grim stone dungeon (-1 Fear Factor).", 2),
    entry(rackButton, "Rack", "rack", "Torture Rack", "A brutal wooden rack (-1 Fear Factor).", 1),
    entry(stakeButton, "Stake", "stake", "Burning Stake", "A blazing stake (-1 Fear Factor).", 1),
    entry(stocksButton, "Stocks", "stocks", "Stocks", "Wooden village stocks (-1 Fear Factor).", 1),
    entry(duckingStoolButton, "DuckingStool", "duckingStool", "Ducking Stool",
        "A punishment stool (-1 Fear Factor).", 1),
    entry(choppingBlockButton, "ChoppingBlock", "choppingBlock", "Chopping Block",
        "An executioner's block (-1 Fear Factor).", 1),
    entry(stretchingRackButton, "StretchingRack", "stretchingRack", "Stretching Rack",
        "A heavy stretching frame (-1 Fear Factor).", 1),
    entry(headOnStickButton, "HeadOnStick", "headOnStick", "Head on a Stick",
        "A grim warning pike (-1 Fear Factor).", 1),
    entry(graveyardButton, "Graveyard", "graveyard", "Graveyard", "A somber burial ground (-1 Fear Factor).", 1),
}

local function displayTooltips()
    if ActionBar:getCurrentGroup() ~= "fearBuildings" then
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

el.buttons.fearBuildingsButton:setOnClick(function()
    ActionBar:showGroup("fearBuildings", _G.fx["metpush13"])
    displayTooltips()
end)

ActionBar:registerGroup("fearBuildings", {
    dungeonButton, rackButton, stakeButton, stocksButton, duckingStoolButton,
    choppingBlockButton, stretchingRackButton, headOnStickButton, graveyardButton,
    backButton, createDestroyButton()
}, displayTooltips)
