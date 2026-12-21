local el, setBuildingsTooltips = ...

local states = require('states.ui.states')
local ActionBarButton = require('states.ui.ActionBarButton')
local ActionBar = require('states.ui.ActionBar')
local SID = require("objects.Controllers.LanguageController").lines
local tileQuads = require("objects.object_quads")

local function createQuadIcon(quadName, fallbackPath)
    local quad = tileQuads[quadName]
    if _G.objectAtlas and quad and love.graphics.newCanvas then
        local _, _, qw, qh = quad:getViewport()
        local size = math.max(qw, qh)
        local canvas = love.graphics.newCanvas(size, size)
        local prevCanvas = love.graphics.getCanvas()
        love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.draw(_G.objectAtlas, quad, math.floor((size - qw) / 2), math.floor((size - qh) / 2))
        love.graphics.setCanvas(prevCanvas)
        return canvas, true
    end
    if fallbackPath then
        return love.graphics.newImage(fallbackPath), false
    end
    return nil, false
end

local maypoleButton = ActionBarButton:new(love.graphics.newImage("assets/ui/maypole_ab.png"), states.STATE_INGAME_CONSTRUCTION, 1, false, nil)
maypoleButton:disable()
maypoleButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "Maypole", function()
                maypoleButton:unselect()
            end
        )
        ActionBar:selectButton(maypoleButton)
    end
)

local smallPondButton = ActionBarButton:new(love.graphics.newImage("assets/ui/small_pond_ab.png"), states.STATE_INGAME_CONSTRUCTION, 2, false, nil)
smallPondButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "SmallPond", function()
                smallPondButton:unselect()
            end
        )
        ActionBar:selectButton(smallPondButton)
    end
)

local largePondButton = ActionBarButton:new(love.graphics.newImage("assets/ui/large_pond_ab.png"), states.STATE_INGAME_CONSTRUCTION, 3, false, nil)
largePondButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "LargePond", function()
                largePondButton:unselect()
            end
        )
        ActionBar:selectButton(largePondButton)
    end
)

local smallGardenButton = ActionBarButton:new(love.graphics.newImage("assets/ui/small_garden_ab.png"), states.STATE_INGAME_CONSTRUCTION, 4, false, nil)
smallGardenButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "SmallGarden", function()
                smallGardenButton:unselect()
            end
        )
        ActionBar:selectButton(smallGardenButton)
    end
)

local mediumGardenButton = ActionBarButton:new(love.graphics.newImage("assets/ui/medium_garden_ab.png"), states.STATE_INGAME_CONSTRUCTION, 5, false, nil)
mediumGardenButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "MediumGarden", function()
                mediumGardenButton:unselect()
            end
        )
        ActionBar:selectButton(mediumGardenButton)
    end
)

local largeGardenButton = ActionBarButton:new(love.graphics.newImage("assets/ui/large_garden_ab.png"), states.STATE_INGAME_CONSTRUCTION, 6, false, nil)
largeGardenButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "LargeGarden", function()
                largeGardenButton:unselect()
            end
        )
        ActionBar:selectButton(largeGardenButton)
    end
)

local gallowsIcon, gallowsIconReady = createQuadIcon("anim_gallows (1)", "assets/ui/maypole_ab.png")
local gallowsButton = ActionBarButton:new(gallowsIcon, states.STATE_INGAME_CONSTRUCTION, 7, false, nil)
gallowsButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "Gallows", function()
                gallowsButton:unselect()
            end
        )
        ActionBar:selectButton(gallowsButton)
    end
)

local gibbetIcon, gibbetIconReady = createQuadIcon("anim_gibbet (1)", "assets/ui/maypole_ab.png")
local gibbetButton = ActionBarButton:new(gibbetIcon, states.STATE_INGAME_CONSTRUCTION, 8, false, nil)
gibbetButton:setOnClick(
    function(self)
        _G.BuildController:set(
            "Gibbet", function()
                gibbetButton:unselect()
            end
        )
        ActionBar:selectButton(gibbetButton)
    end
)

local buildings = {
    { button = maypoleButton,      id = "Maypole",      name = SID.buildings.maypole.name,      description = SID.buildings.maypole.description,      tier = 4 },
    { button = smallPondButton,    id = "SmallPond",    name = SID.buildings.smallPond.name,    description = SID.buildings.smallPond.description,    tier = 4 },
    { button = largePondButton,    id = "LargePond",    name = SID.buildings.largePond.name,    description = SID.buildings.largePond.description,    tier = 4 },
    { button = smallGardenButton,  id = "SmallGarden",  name = SID.buildings.smallGarden.name,  description = SID.buildings.smallGarden.description,  tier = 4 },
    { button = mediumGardenButton, id = "MediumGarden", name = SID.buildings.mediumGarden.name, description = SID.buildings.mediumGarden.description, tier = 4 },
    { button = largeGardenButton,  id = "LargeGarden",  name = SID.buildings.largeGarden.name,  description = SID.buildings.largeGarden.description,  tier = 4 },
    { button = gallowsButton,      id = "Gallows",      name = SID.buildings.gallows.name,      description = SID.buildings.gallows.description,      tier = 1 },
    { button = gibbetButton,       id = "Gibbet",       name = SID.buildings.gibbet.name,       description = SID.buildings.gibbet.description,       tier = 1 }
}

local function refreshFearIcons()
    if not gallowsIconReady then
        local icon, ready = createQuadIcon("anim_gallows (1)")
        if ready then
            gallowsButton:setImage(icon)
            gallowsIconReady = true
        end
    end
    if not gibbetIconReady then
        local icon, ready = createQuadIcon("anim_gibbet (1)")
        if ready then
            gibbetButton:setImage(icon)
            gibbetIconReady = true
        end
    end
end

local function displayTooltips()
    if ActionBar:getCurrentGroup() ~= "positiveBuildings" then return end

    refreshFearIcons()
    setBuildingsTooltips(buildings)
end

local Events = require("objects.Enums.Events")
_G.bus.on(Events.OnResourceStore, displayTooltips)
_G.bus.on(Events.OnResourceTake, displayTooltips)
_G.bus.on(Events.OnGoldChanged, displayTooltips)
_G.bus.on(Events.OnTierUpgraded, displayTooltips)

local createBackButton = require("states.ui.construction.back_button_factory")
local createDestroyButton = require("states.ui.construction.destroy_button_factory")
ActionBar:registerGroup("positiveBuildings", { maypoleButton, smallPondButton, largePondButton, smallGardenButton, mediumGardenButton, largeGardenButton, gallowsButton, gibbetButton, createBackButton(), createDestroyButton() },
    displayTooltips)
