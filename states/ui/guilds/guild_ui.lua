local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local SiegeEngine = nil
local function getSiegeEngine()
    if not SiegeEngine then
        SiegeEngine = require("objects.Units.SiegeEngine")
    end
    return SiegeEngine
end
local UnitStats = require("objects.Combat.UnitStats")
local scale = actionBar.element.scalex

local group = {}
local ladButtonEnable = false
local engButtonEnable = false
local tunButtonEnable = false
local siegeButtons = {}

local SIEGE_ENTRIES = {
    { key = "Catapult", name = "Catapult", icon = "assets/ui/siege/siege_catapult_ab.png" },
    { key = "Trebuchet", name = "Trebuchet", icon = "assets/ui/siege/siege_trebuchet_ab.png" },
    { key = "Ballista", name = "Ballista", icon = "assets/ui/siege/siege_ballista_ab.png" },
    { key = "Mangonel", name = "Mangonel", icon = "assets/ui/siege/siege_mangonel_ab.png" },
    { key = "BatteringRam", name = "Battering Ram", icon = "assets/ui/siege/siege_ram_ab.png" },
    { key = "SiegeTower", name = "Siege Tower", icon = "assets/ui/siege/siege_tower_ab.png" },
    { key = "PortableShield", name = "Portable Shield", icon = "assets/ui/siege/siege_shield_ab.png" },
}

local SIEGE_COSTS = {}
for _, entry in ipairs(SIEGE_ENTRIES) do
    local st = UnitStats.get(entry.key)
    SIEGE_COSTS[entry.key] = {
        gold = st.goldCost or 0,
        wood = st.woodCost or 0,
        engineers = st.crewRequired or 1,
    }
end
group.SIEGE_COSTS = SIEGE_COSTS

local ActionBarButton = require("states.ui.ActionBarButton")
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_GUILDS, 12)
backButton:setOnClick(function(self)
    actionBar:switchMode()
end)
actionBar:registerGroup("guilds", { backButton })

local ladIcon = love.graphics.newImage("assets/ui/guilds/lad_icon.png")
local engIcon = love.graphics.newImage("assets/ui/guilds/eng_icon.png")
local tunIcon = love.graphics.newImage("assets/ui/guilds/tun_icon.png")
local ladIconHover = love.graphics.newImage("assets/ui/guilds/lad_icon_hover.png")
local engIconHover = love.graphics.newImage("assets/ui/guilds/eng_icon_hover.png")
local tunIconHover = love.graphics.newImage("assets/ui/guilds/tun_icon_hover.png")
local ladIconDisable = love.graphics.newImage("assets/ui/guilds/lad_icon_disable.png")
local engIconDisable = love.graphics.newImage("assets/ui/guilds/eng_icon_disable.png")
local tunIconDisable = love.graphics.newImage("assets/ui/guilds/tun_icon_disable.png")

local currentCost = loveframes.Create("text")
currentCost:SetState(states.STATE_GUILDS)
currentCost:SetPos(framesActionBar.frFull.x + 620 * scale, framesActionBar.frFull.y + 42 * scale)

local currentName = loveframes.Create("text")
currentName:SetState(states.STATE_GUILDS)
currentName:SetPos(framesActionBar.frFull.x + 620 * scale, framesActionBar.frFull.y + 18 * scale)

local function setTooltip(name, costText)
    currentName:SetText({ { color = { 0.99, 0.96, 0.78, 1 } }, name or "" })
    currentCost:SetText({ { color = { 0.99, 0.96, 0.78, 1 } }, costText or "" })
end

local frLadButton = {
    x = framesActionBar.frFull.x + 310 * scale,
    y = framesActionBar.frFull.y + 14 * scale,
    width = ladIcon:getWidth() * scale * 0.72,
    height = ladIcon:getHeight() * scale * 0.72
}
local frEngButton = {
    x = framesActionBar.frFull.x + 410 * scale,
    y = framesActionBar.frFull.y + 18 * scale,
    width = engIcon:getWidth() * scale * 0.72,
    height = engIcon:getHeight() * scale * 0.72
}
local frTunButton = {
    x = framesActionBar.frFull.x + 510 * scale,
    y = framesActionBar.frFull.y + 12 * scale,
    width = tunIcon:getWidth() * scale * 0.72,
    height = tunIcon:getHeight() * scale * 0.72
}

local ladIconButton = loveframes.Create("image")
ladIconButton:SetState(states.STATE_GUILDS)
ladIconButton:SetImage(ladIcon)
ladIconButton:SetScaleX(frLadButton.width / ladIconButton:GetImageWidth())
ladIconButton:SetScaleY(ladIconButton:GetScaleX())
ladIconButton:SetPos(frLadButton.x, frLadButton.y)

ladIconButton.OnMouseEnter = function(self)
    if ladButtonEnable then
        ladIconButton:SetImage(ladIconHover)
        setTooltip("Ladderman", "12 gold")
    end
end

ladIconButton.OnClick = function(self)
    _G.JobController:makeSoldier("Ladderman")
end

ladIconButton.OnMouseExit = function(self)
    if ladButtonEnable then
        ladIconButton:SetImage(ladIcon)
        setTooltip("", "")
    end
end

local engIconButton = loveframes.Create("image")
engIconButton:SetState(states.STATE_GUILDS)
engIconButton:SetImage(engIcon)
engIconButton:SetScaleX(frEngButton.width / engIconButton:GetImageWidth())
engIconButton:SetScaleY(engIconButton:GetScaleX())
engIconButton:SetPos(frEngButton.x, frEngButton.y)

engIconButton.OnMouseEnter = function(self)
    if engButtonEnable then
        engIconButton:SetImage(engIconHover)
        setTooltip("Engineer", "12 gold")
    end
end

engIconButton.OnClick = function(self)
    _G.JobController:makeSoldier("Engineer")
end

engIconButton.OnMouseExit = function(self)
    if engButtonEnable then
        engIconButton:SetImage(engIcon)
        setTooltip("", "")
    end
end

local tunIconButton = loveframes.Create("image")
tunIconButton:SetState(states.STATE_GUILDS)
tunIconButton:SetImage(tunIcon)
tunIconButton:SetScaleX(frTunButton.width / tunIconButton:GetImageWidth())
tunIconButton:SetScaleY(tunIconButton:GetScaleX())
tunIconButton:SetPos(frTunButton.x, frTunButton.y)

tunIconButton.OnMouseEnter = function(self)
    if tunButtonEnable then
        tunIconButton:SetImage(tunIconHover)
        setTooltip("Digger", "12 gold")
    end
end

tunIconButton.OnClick = function(self)
    _G.JobController:makeSoldier("Digger")
end

tunIconButton.OnMouseExit = function(self)
    if tunButtonEnable then
        tunIconButton:SetImage(tunIcon)
        setTooltip("", "")
    end
end

function group.buildSiegeEngine(engineType, options)
    local guild = _G.selectedRecruitLocation
    local gx = (guild and guild.gx or _G.spawnPointX or 10) + 3
    local gy = (guild and guild.gy or _G.spawnPointY or 10) + 6
    if options and options.gx and options.gy then
        gx, gy = options.gx, options.gy
    end
    if not _G.objectAtlas then
        return nil, "atlas_not_loaded"
    end
    return getSiegeEngine().buildFromGuild(engineType, gx, gy, options)
end

local SIEGE_ROW_X = 258
local SIEGE_ROW_Y = 74
local SIEGE_SPACING = 96
local SIEGE_MAX_SIZE = 50

for idx, entry in ipairs(SIEGE_ENTRIES) do
    local iconImg = require("objects.Controllers.RenderUtils").loadImageSafe(entry.icon)
    local btn = loveframes.Create("image")
    btn:SetState(states.STATE_GUILDS)
    btn:SetImage(iconImg)
    local imgW, imgH = iconImg:getWidth(), iconImg:getHeight()
    local fitScale = math.min((SIEGE_MAX_SIZE * scale) / imgW, (SIEGE_MAX_SIZE * scale) / imgH)
    btn:SetScaleX(fitScale)
    btn:SetScaleY(fitScale)
    btn:SetPos(
        framesActionBar.frFull.x + (SIEGE_ROW_X + (idx - 1) * SIEGE_SPACING) * scale,
        framesActionBar.frFull.y + SIEGE_ROW_Y * scale
    )
    local cost = SIEGE_COSTS[entry.key]
    local costText = string.format("%dg %dw %d eng", cost.gold, cost.wood, cost.engineers)
    btn.enabled = false
    btn.entryKey = entry.key
    btn.OnMouseEnter = function()
        if _G.playInterfaceSfx and _G.fx and _G.fx["shieldrollover"] then
            _G.playInterfaceSfx(_G.fx["shieldrollover"], 1, true)
        end
        setTooltip(entry.name, costText)
    end
    btn.OnMouseExit = function()
        setTooltip("", "")
    end
    btn.OnClick = function()
        if btn.enabled then
            if _G.playInterfaceSfx and _G.fx and _G.fx["clickglove"] then
                _G.playInterfaceSfx(_G.fx["clickglove"], 1, true)
            end
            group.buildSiegeEngine(entry.key)
        end
    end
    siegeButtons[#siegeButtons + 1] = btn
end

function group.DisplayButtons()
    if _G.BuildingManager:count("TunnelersGuild") == 0 then
        tunIconButton:SetImage(tunIconDisable)
        tunButtonEnable = false
    elseif tunButtonEnable == false and _G.BuildingManager:count("TunnelersGuild") ~= 0 then
        tunIconButton:SetImage(tunIcon)
        tunButtonEnable = true
    end
    local hasEngineersGuild = _G.BuildingManager:count("EngineersGuild") ~= 0
    if not hasEngineersGuild then
        engIconButton:SetImage(engIconDisable)
        ladIconButton:SetImage(ladIconDisable)
        ladButtonEnable = false
        engButtonEnable = false
    elseif ladButtonEnable == false then
        engIconButton:SetImage(engIcon)
        ladIconButton:SetImage(ladIcon)
        ladButtonEnable = true
        engButtonEnable = true
    end
    for _, btn in ipairs(siegeButtons) do
        local canBuild = hasEngineersGuild and _G.objectAtlas and getSiegeEngine().canBuild(btn.entryKey)
        btn.enabled = canBuild
        if canBuild then
            btn:SetColor(1, 1, 1, 1)
        elseif hasEngineersGuild then
            btn:SetColor(0.55, 0.55, 0.55, 0.8)
        else
            btn:SetColor(0.35, 0.35, 0.35, 0.5)
        end
    end
end

return group
