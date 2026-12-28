local freebuildFrames = require("states.ui.freebuild.frames")
local frames, scale = freebuildFrames[1], freebuildFrames[2]
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local config = require("config_file")
local LanguageController = require("objects.Controllers.LanguageController")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local SID = LanguageController.lines

local DEFAULT_FREEBUILD_STRINGS = {
    raidersPeaceful = "Rival Raiders: Peaceful",
    raidersFormat = "Raiders: %s",
    raidersRotating = "All Lords (Rotating)",
    intensityFormat = "Intensity: %s",
    intensityLight = "Light",
    intensityStandard = "Standard",
    intensityRelentless = "Relentless",
}

local LORD_MODES = {
    "peaceful",
    "baron_rickard",
    "lady_seraphina",
    "duke_aldric",
    "lord_malcor",
    "rotating",
}

local INTENSITY_MODES = {
    "light",
    "standard",
    "relentless",
}

local function getFreebuildStrings()
    local lines = LanguageController.lines
    local fb = lines and lines.ui and lines.ui.freebuild
    if type(fb) ~= "table" then
        return DEFAULT_FREEBUILD_STRINGS
    end
    local resolved = {}
    for k, fallback in pairs(DEFAULT_FREEBUILD_STRINGS) do
        local v = fb[k]
        resolved[k] = (type(v) == "string" and v ~= "") and v or fallback
    end
    return resolved
end

local function formatLordLabel(lordMode)
    local strings = getFreebuildStrings()
    if lordMode == "peaceful" then
        return strings.raidersPeaceful
    elseif lordMode == "rotating" then
        return string.format(strings.raidersFormat, strings.raidersRotating)
    end
    local profile = AILordProfiles.getProfile(lordMode)
    local lordName = (profile and profile.name) or tostring(lordMode)
    return string.format(strings.raidersFormat, lordName)
end

local function formatIntensityLabel(intensity)
    local strings = getFreebuildStrings()
    local nameKey = "intensityStandard"
    if intensity == "light" then
        nameKey = "intensityLight"
    elseif intensity == "relentless" then
        nameKey = "intensityRelentless"
    end
    return string.format(strings.intensityFormat, strings[nameKey])
end

local windowTitleText = loveframes.Create("text")
windowTitleText:SetState(states.STATE_FREE_BUILD_WINDOW)
windowTitleText:SetFont(loveframes.font_vera_bold_large)
windowTitleText:SetShadow(true)
windowTitleText:SetPos(frames["frTitle"].x, frames["frTitle"].y)
windowTitleText:SetShadowColor(0.35, 0.3, 0.26, 1)
local SaveManager = require("objects.Controllers.SaveManager")
local selectedMap = SaveManager.defaultMap.name
local chunksWide, chunksHigh = 8, 8
local selectedLordMode = "peaceful"
local selectedIntensity = "standard"

local raidLordButton = loveframes.Create("button")
raidLordButton:SetState(states.STATE_FREE_BUILD_WINDOW)
raidLordButton:SetPos(frames["frRaidLord"].x, frames["frRaidLord"].y)
raidLordButton:SetSize(frames["frRaidLord"].width, frames["frRaidLord"].height)
raidLordButton:SetSkin("StoneKingdoms")

local raidIntensityButton = loveframes.Create("button")
raidIntensityButton:SetState(states.STATE_FREE_BUILD_WINDOW)
raidIntensityButton:SetPos(frames["frRaidIntensity"].x, frames["frRaidIntensity"].y)
raidIntensityButton:SetSize(frames["frRaidIntensity"].width, frames["frRaidIntensity"].height)
raidIntensityButton:SetSkin("StoneKingdoms")

local controller = {
    frames = frames,
    scale = scale,
    LORD_MODES = LORD_MODES,
    INTENSITY_MODES = INTENSITY_MODES,
    raidLordButton = raidLordButton,
    raidIntensityButton = raidIntensityButton,
}
setmetatable(controller, { __index = frames })

local function syncRaidControls()
    raidLordButton:SetText(formatLordLabel(selectedLordMode))
    raidIntensityButton:SetText(formatIntensityLabel(selectedIntensity))
    local enabled = selectedLordMode ~= "peaceful"
    raidIntensityButton:SetEnabled(enabled)
    raidIntensityButton:SetClickable(enabled)
end

local function indexOf(list, value)
    for i, item in ipairs(list) do
        if item == value then
            return i
        end
    end
    return nil
end

function controller.setRaidLord(lordMode)
    if indexOf(LORD_MODES, lordMode) then
        selectedLordMode = lordMode
    else
        selectedLordMode = "peaceful"
    end
    syncRaidControls()
    return selectedLordMode
end

function controller.setRaidIntensity(intensity)
    if indexOf(INTENSITY_MODES, intensity) then
        selectedIntensity = intensity
    else
        selectedIntensity = "standard"
    end
    syncRaidControls()
    return selectedIntensity
end

function controller.cycleRaidLord()
    local idx = indexOf(LORD_MODES, selectedLordMode) or 1
    local nextIdx = (idx % #LORD_MODES) + 1
    return controller.setRaidLord(LORD_MODES[nextIdx])
end

function controller.cycleRaidIntensity()
    if selectedLordMode == "peaceful" then
        return selectedIntensity
    end
    local idx = indexOf(INTENSITY_MODES, selectedIntensity) or 2
    local nextIdx = (idx % #INTENSITY_MODES) + 1
    return controller.setRaidIntensity(INTENSITY_MODES[nextIdx])
end

function controller.getRaidConfig()
    return {
        enabled = selectedLordMode ~= "peaceful",
        lordMode = selectedLordMode,
        intensity = selectedIntensity,
    }
end

function controller.buildStateRaidConfig()
    if selectedLordMode == "peaceful" then
        return nil
    end
    return {
        enabled = true,
        lordMode = selectedLordMode,
        intensity = selectedIntensity,
    }
end

function controller.resetRaidSelection()
    selectedLordMode = "peaceful"
    selectedIntensity = "standard"
    syncRaidControls()
end

raidLordButton.OnClick = function()
    controller.cycleRaidLord()
end

raidIntensityButton.OnClick = function(self)
    if not self:GetEnabled() or selectedLordMode == "peaceful" then
        return
    end
    controller.cycleRaidIntensity()
end

syncRaidControls()

local frStartButton = frames["frStart"]
local buttonStart = loveframes.Create("button")
buttonStart:SetState(states.STATE_FREE_BUILD_WINDOW)
buttonStart:SetPos(frStartButton.x, frStartButton.y)
buttonStart:SetSize(frStartButton.width * scale, math.min(53, 53 * scale))
buttonStart:SetText(LanguageController.lines.ui.global.start)
buttonStart:SetSkin("StoneKingdoms")
buttonStart.OnClick = function()
    _G.playSpeech("General_Loading")
    _G.loaded = false
    if _G.state then _G.state:destroy() end
    local State = require("objects.State")
    _G.state = State:new()
    if _G.state then
        _G.state.initialized = false
        _G.state.freebuildRaidConfig = controller.buildStateRaidConfig()
    end
    loveframes.SetState()
    local Gamestate = require("libraries.gamestate")
    local game = require("states.game")
    Gamestate.switch(game, selectedMap, chunksWide, chunksHigh)
end
buttonStart:SetVisible(false)
controller.buttonStart = buttonStart


local titleText = loveframes.Create("text")
titleText:SetState(states.STATE_FREE_BUILD_WINDOW)
titleText:SetFont(loveframes.font_times_new_normal_large_48)
titleText:SetPos(frames["frTitle"].x, frames["frTitle"].y)

local descriptionText = loveframes.Create("text")
descriptionText:SetState(states.STATE_FREE_BUILD_WINDOW)
descriptionText:SetFont(loveframes.basicfontmedium)
descriptionText:SetPos(frames["frDescription"].x, frames["frDescription"].y)
descriptionText:SetMaxWidth(frames["frDescription"].width)

local previewImageElement = loveframes.Create("image")
previewImageElement:SetState(states.STATE_FREE_BUILD_WINDOW)
previewImageElement:SetImage()
previewImageElement:SetPos(frames["frMapPreview"].x, frames["frMapPreview"].y)


local MapListItem = require("states.ui.freebuild.MapListButton")
local mapList = {}
controller.mapList = mapList
local callback = function(element)
    for _, item in ipairs(mapList) do
        if element ~= item then
            item:unselect()
        else
            selectedMap = element.mapData.id
            chunksWide, chunksHigh = element.mapData.w, element.mapData.h
        end
    end
end
local function buildMapEntry(fallback)
    local meta = SaveManager:getMapMetadata(fallback.id)
    local previewPath = (meta and meta.preview) or fallback.previewPath
    local previewImage = nil
    if previewPath and love.filesystem.getInfo(previewPath) then
        previewImage = require("objects.Controllers.RenderUtils").loadImageSafe(previewPath)
    end
    return {
        name = (meta and meta.displayName) or fallback.name,
        description = (meta and meta.description) or fallback.description,
        preview = previewImage,
        id = fallback.id,
        w = (meta and meta.w) or fallback.w,
        h = (meta and meta.h) or fallback.h,
    }
end

mapList[#mapList + 1] =
    MapListItem:new(
        #mapList + 1,
        callback,
        states.STATE_FREE_BUILD_WINDOW,
        frames.frListItem_1,
        buildMapEntry({
            name = SID.freebuild.fernhaven.name,
            description = SID.freebuild.fernhaven.description,
            previewPath = "saves/fernhaven_preview.png",
            id = "map_Fernhaven",
            w = 8,
            h = 8,
        }),
        buttonStart,
        titleText,
        descriptionText,
        previewImageElement
    )
mapList[#mapList + 1] = MapListItem:new(
    #mapList + 1,
    callback,
    states.STATE_FREE_BUILD_WINDOW,
    frames.frListItem_2,
    buildMapEntry({
        name = SID.freebuild.grasslands.name,
        description = SID.freebuild.grasslands.description,
        previewPath = "saves/grasslands_preview.png",
        id = "map_Grasslands",
        w = 2,
        h = 2,
    }),
    buttonStart,
    titleText,
    descriptionText,
    previewImageElement
)


local closeWindowButtonImage = love.graphics.newImage("assets/ui/close_window_normal.png")
local closeWindowButtonImageHover = love.graphics.newImage("assets/ui/close_window_hover.png")
local closeWindowButtonImageDown = love.graphics.newImage("assets/ui/close_window_down.png")

local frCloseButton = {
    x = frames["frWindow"].x + 957 * scale,
    y = frames["frWindow"].y + 34 * scale,
    width = closeWindowButtonImage:getWidth() * scale,
    height = closeWindowButtonImage:getHeight() * scale
}
local closeWindowButton = loveframes.Create("image")
closeWindowButton:SetState(states.STATE_FREE_BUILD_WINDOW)
closeWindowButton:SetImage(closeWindowButtonImage)
closeWindowButton:SetScaleX(frCloseButton.width / closeWindowButton:GetImageWidth())
closeWindowButton:SetScaleY(closeWindowButton:GetScaleX())
closeWindowButton:SetPos(frCloseButton.x, frCloseButton.y)
closeWindowButton.OnMouseEnter = function(self)
    self:SetImage(closeWindowButtonImageHover)
end
closeWindowButton.OnMouseDown = function(self)
    self:SetImage(closeWindowButtonImageDown)
end
closeWindowButton.OnClick = function(self)
    local Gamestate = require("libraries.gamestate")
    config:save()
    if Gamestate.current() == require("states.start_menu") then
        loveframes.SetState(states.STATE_MAIN_MENU)
    elseif Gamestate.current() == require("states.game") then
        loveframes.SetState(states.STATE_PAUSE_MENU)
    end
end
closeWindowButton.OnMouseExit = function(self)
    self:SetImage(closeWindowButtonImage)
end

return controller
