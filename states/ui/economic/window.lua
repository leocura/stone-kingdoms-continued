local economicFrames = require("states.ui.economic.frames")
local frames, scale = economicFrames[1], economicFrames[2]
local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local config = require("config_file")
local Events = require("objects.Enums.Events")
local LanguageController = require("objects.Controllers.LanguageController")
local MissionController = require("objects.Controllers.MissionController")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local RenderUtils = require("objects.Controllers.RenderUtils")
local SaveManager = require("objects.Controllers.SaveManager")
local MissionListButton = require("states.ui.economic.MissionListButton")

local DEFAULT_CAMPAIGN_STRINGS = {
    economicTab = "Economic",
    militaryTab = "Military",
    adversaryLabel = "Adversary:",
    coalitionTitle = "The Four Rival Lords (Coalition Siege)",
    wavesFormat = "%d Waves",
    noTimeLimit = "No Time Limit",
    timeLimitYears = "Time Limit: %d Years",
    surviveWavesGoal = "Repel all %d enemy waves and protect your Lord",
}

local function getCampaignStrings()
    local lines = LanguageController.lines
    local campaign = lines and lines.ui and lines.ui.campaign
    if type(campaign) ~= "table" then
        return DEFAULT_CAMPAIGN_STRINGS
    end
    local resolved = {}
    for k, fallback in pairs(DEFAULT_CAMPAIGN_STRINGS) do
        local v = campaign[k]
        resolved[k] = (type(v) == "string" and v ~= "") and v or fallback
    end
    return resolved
end

local function getMissionController()
    if _G.MissionController and _G.MissionController.getUnlockedMissions then
        return _G.MissionController
    end
    return MissionController
end

local function sortGoalKeys(goals)
    local keys = {}
    for k in pairs(goals) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        local sa, sb = tostring(a), tostring(b)
        local pa, na = sa:match("^(.-)(%d+)$")
        local pb, nb = sb:match("^(.-)(%d+)$")
        if pa and pb and pa == pb then
            local ia, ib = tonumber(na), tonumber(nb)
            if ia ~= ib then
                return ia < ib
            end
        end
        return sa < sb
    end)
    return keys
end

local function formatGoalBullet(goal)
    if type(goal) ~= "table" then
        return nil
    end
    local label = tostring(goal.taskText or ""):gsub("[%s:]+$", "")
    local rType = goal.resourceType
    local target = goal.taskValue
    if rType == "tier" then
        if label:match("%(Tier%)$") then
            return "• " .. label:gsub("%(Tier%)$", "(Tier " .. tostring(target or 1) .. ")")
        end
        if label == "" then
            label = "Castle Tier"
        end
        return "• " .. label .. " (Tier " .. tostring(target or 1) .. ")"
    elseif rType == "buildings" then
        local buildingName = tostring(goal.taskResource or "Structure")
        local qty = tonumber(target) or 1
        if qty > 1 then
            return "• Build " .. tostring(qty) .. "x " .. buildingName
        end
        return "• Build " .. buildingName
    end
    if label == "" then
        label = tostring(goal.taskResource or "Objective")
    end
    if target ~= nil then
        return "• " .. label .. ": " .. tostring(target)
    end
    return "• " .. label
end

local function collectRivalLords(mission)
    local lords = {}
    local seen = {}
    local function addLord(id)
        if type(id) == "string" and id ~= "" and not seen[id] then
            seen[id] = true
            lords[#lords + 1] = id
        end
    end
    if type(mission.rivalLords) == "table" then
        for _, id in ipairs(mission.rivalLords) do
            addLord(id)
        end
    end
    if type(mission.waves) == "table" then
        for _, wave in ipairs(mission.waves) do
            if type(wave) == "table" then
                addLord(wave.lordId)
            end
        end
    end
    addLord(mission.lordId)
    return lords
end

local function buildMissionEntry(mission, missionId)
    local strings = getCampaignStrings()
    local mapId = mission.map or "map_Fernhaven"
    local meta = SaveManager:getMapMetadata(mapId)
    local waveCount = type(mission.waves) == "table" and #mission.waves or 0
    local timeLimit = tonumber(mission.timeLimit) or 0
    local rivalLords = collectRivalLords(mission)
    local primaryLordId = mission.lordId or rivalLords[1]
    local track = (type(missionId) == "string" and missionId:match("^military")) and "military" or "economic"

    local goalLines = {}
    if waveCount > 0 or mission.winOnAllWavesCleared == true then
        local surviveText = strings.surviveWavesGoal
        if surviveText:find("%%d") then
            surviveText = string.format(surviveText, waveCount)
        end
        goalLines[#goalLines + 1] = "• " .. surviveText
    end
    if type(mission.goals) == "table" then
        for _, key in ipairs(sortGoalKeys(mission.goals)) do
            local bullet = formatGoalBullet(mission.goals[key])
            if bullet then
                goalLines[#goalLines + 1] = bullet
            end
        end
    end

    return {
        missionId = missionId,
        track = track,
        name = mission.name or (meta and meta.mapName) or mapId,
        description = mission.description or (meta and meta.description) or "",
        map = mapId,
        chunksWide = mission.chunksWide or (meta and meta.w) or 8,
        chunksHigh = mission.chunksHigh or (meta and meta.h) or 8,
        waveCount = waveCount,
        timeLimit = timeLimit,
        primaryLordId = primaryLordId,
        rivalLords = rivalLords,
        goalLines = goalLines,
        goalSummary = table.concat(goalLines, "\n"),
    }
end

local function getReadableHeraldicTextColor(profile)
    if not profile or type(profile.color) ~= "table" then
        return { 0.92, 0.76, 0.34 }
    end
    local r = profile.color[1] or 0.8
    local g = profile.color[2] or 0.7
    local b = profile.color[3] or 0.4
    local luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if luma < 0.42 then
        local boost = 0.58 - luma
        r = math.min(1, r + boost)
        g = math.min(1, g + boost)
        b = math.min(1, b + boost)
    end
    return { r, g, b }
end

local strings = getCampaignStrings()

local windowTitleText = loveframes.Create("text")
windowTitleText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
windowTitleText:SetFont(loveframes.font_vera_bold_large)
windowTitleText:SetShadow(true)
windowTitleText:SetPos(frames["frTitle"].x, frames["frTitle"].y)
windowTitleText:SetShadowColor(0.35, 0.3, 0.26, 1)

-- Create tab buttons BEFORE buttonStart so buttonStart remains the last button
-- in loveframes.base.children for legacy widget discovery compatibility.
local tabEconomicButton = loveframes.Create("button")
tabEconomicButton:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
tabEconomicButton:SetPos(frames["frTabEconomic"].x, frames["frTabEconomic"].y)
tabEconomicButton:SetSize(frames["frTabEconomic"].width, frames["frTabEconomic"].height)
tabEconomicButton:SetText(strings.economicTab)
tabEconomicButton:SetSkin("StoneKingdoms")

local tabMilitaryButton = loveframes.Create("button")
tabMilitaryButton:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
tabMilitaryButton:SetPos(frames["frTabMilitary"].x, frames["frTabMilitary"].y)
tabMilitaryButton:SetSize(frames["frTabMilitary"].width, frames["frTabMilitary"].height)
tabMilitaryButton:SetText(strings.militaryTab)
tabMilitaryButton:SetSkin("StoneKingdoms")

local frStartButton = frames["frStart"]
local buttonStart = loveframes.Create("button")
buttonStart:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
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
    _G.state.missionNr = buttonStart.missionNumber
    _G.state.initialized = false
    loveframes.SetState()
    local Gamestate = require("libraries.gamestate")
    local game = require("states.game")
    local mapId = buttonStart.mapId or "map_Fernhaven"
    local chunksWide = buttonStart.chunksWide or 8
    local chunksHigh = buttonStart.chunksHigh or 8
    Gamestate.switch(game, mapId, chunksWide, chunksHigh)
end
buttonStart:SetVisible(false)

local titleText = loveframes.Create("text")
titleText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
titleText:SetFont(loveframes.font_times_new_normal_large_48)
titleText:SetPos(frames["frTitle"].x, frames["frTitle"].y)

local descriptionText = loveframes.Create("text")
descriptionText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
descriptionText:SetFont(loveframes.basicfontmedium)
descriptionText:SetPos(frames["frDescription"].x, frames["frDescription"].y)
descriptionText:SetMaxWidth(frames["frDescription"].width)

local campaignMapElement = nil
if love.filesystem.getInfo("assets/ui/campaign_map.png") then
    local campaignMapImage = RenderUtils.loadImageSafe("assets/ui/campaign_map.png")
    if campaignMapImage then
        campaignMapElement = loveframes.Create("image")
        campaignMapElement:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
        campaignMapElement:SetImage(campaignMapImage)
        local frDesc = frames["frDescription"]
        if frDesc then
            local mapY = frDesc.y + frDesc.height + 16 * scale
            local maxW = frDesc.width
            local maxH = (frames["frStart"].y - 16 * scale) - mapY
            local mapScale = math.min(maxW / campaignMapImage:getWidth(), maxH / campaignMapImage:getHeight())
            if mapScale > 0 then
                campaignMapElement:SetScale(mapScale, mapScale)
                campaignMapElement:SetPos(frDesc.x + (maxW - campaignMapImage:getWidth() * mapScale) / 2, mapY)
            end
        end
    end
end

local frDossier = frames["frDossier"]
local dossierPanel = loveframes.Create("panel")
dossierPanel:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
dossierPanel:SetPos(frDossier.x, frDossier.y)
dossierPanel:SetSize(frDossier.width, frDossier.height)
dossierPanel.disablehover = true
dossierPanel.heraldicColor = { 0.72, 0.56, 0.30, 1 }
dossierPanel.portraitBoxes = {}
dossierPanel.Draw = function(self)
    if not love or not love.graphics or not love.graphics.rectangle then
        return
    end
    local x, y, w, h = self:GetX(), self:GetY(), self:GetWidth(), self:GetHeight()
    local border = self.heraldicColor or { 0.72, 0.56, 0.30, 1 }
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevLW = love.graphics.getLineWidth and love.graphics.getLineWidth() or 1

    love.graphics.setColor(0.09, 0.08, 0.07, 0.88)
    love.graphics.rectangle("fill", x, y, w, h, 4, 4)

    love.graphics.setColor(border[1], border[2], border[3], 0.95)
    if love.graphics.setLineWidth then
        love.graphics.setLineWidth(2)
    end
    love.graphics.rectangle("line", x, y, w, h, 4, 4)

    love.graphics.setColor(0.84, 0.72, 0.44, 0.35)
    if love.graphics.setLineWidth then
        love.graphics.setLineWidth(1)
    end
    love.graphics.rectangle("line", x + 3, y + 3, w - 6, h - 6, 3, 3)

    if self.portraitBoxes then
        for _, box in ipairs(self.portraitBoxes) do
            local bc = box.color or border
            love.graphics.setColor(0.05, 0.04, 0.04, 0.92)
            love.graphics.rectangle("fill", box.x - 2, box.y - 2, box.w + 4, box.h + 4, 2, 2)
            love.graphics.setColor(bc[1], bc[2], bc[3], 0.95)
            love.graphics.rectangle("line", box.x - 2, box.y - 2, box.w + 4, box.h + 4, 2, 2)
        end
    end

    if love.graphics.setLineWidth then
        love.graphics.setLineWidth(prevLW)
    end
    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

local portraitBaseX = frDossier.x + 14 * scale
local portraitBaseY = frDossier.y + 16 * scale
local singlePortraitSize = 96 * scale
local gridPortraitSize = 46 * scale
local gridPortraitGap = 4 * scale

local dossierSinglePortrait = loveframes.Create("image")
dossierSinglePortrait:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
dossierSinglePortrait:SetPos(portraitBaseX, portraitBaseY)
dossierSinglePortrait.disablehover = true

local dossierGridPortraits = {}
for idx = 1, 4 do
    local col = (idx - 1) % 2
    local row = math.floor((idx - 1) / 2)
    local img = loveframes.Create("image")
    img:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
    img:SetPos(
        portraitBaseX + col * (gridPortraitSize + gridPortraitGap),
        portraitBaseY + row * (gridPortraitSize + gridPortraitGap)
    )
    img.disablehover = true
    dossierGridPortraits[idx] = img
end

local dossierTextX = frDossier.x + (14 + 96 + 18) * scale
local dossierTextW = math.max(120, frDossier.width - 142 * scale)

local dossierAdversaryText = loveframes.Create("text")
dossierAdversaryText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
dossierAdversaryText:SetFont(loveframes.font_vera_bold_medium)
dossierAdversaryText:SetShadow(true)
dossierAdversaryText:SetShadowColor(0.08, 0.06, 0.05, 0.9)
dossierAdversaryText:SetDefaultColor(0.95, 0.88, 0.72, 1)
dossierAdversaryText:SetPos(dossierTextX, frDossier.y + 14 * scale)
dossierAdversaryText.disablehover = true

local dossierAssaultText = loveframes.Create("text")
dossierAssaultText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
dossierAssaultText:SetFont(loveframes.basicfontmedium)
dossierAssaultText:SetShadow(true)
dossierAssaultText:SetShadowColor(0.08, 0.06, 0.05, 0.9)
dossierAssaultText:SetDefaultColor(0.88, 0.83, 0.72, 1)
dossierAssaultText:SetPos(dossierTextX, frDossier.y + 46 * scale)
dossierAssaultText.disablehover = true

local dossierObjectivesText = loveframes.Create("text")
dossierObjectivesText:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
dossierObjectivesText:SetFont(loveframes.basicfontmedium)
dossierObjectivesText:SetShadow(true)
dossierObjectivesText:SetShadowColor(0.08, 0.06, 0.05, 0.9)
dossierObjectivesText:SetDefaultColor(0.92, 0.89, 0.82, 1)
dossierObjectivesText:SetPos(dossierTextX, frDossier.y + 78 * scale)
dossierObjectivesText:SetMaxWidth(dossierTextW)
dossierObjectivesText.disablehover = true

local controller = {
    frames = frames,
    scale = scale,
    activeTrack = "economic",
    economicItems = {},
    militaryItems = {},
    tabEconomicButton = tabEconomicButton,
    tabMilitaryButton = tabMilitaryButton,
    buttonStart = buttonStart,
    titleText = titleText,
    descriptionText = descriptionText,
    campaignMapElement = campaignMapElement,
    buildMissionEntry = buildMissionEntry,
    dossier = {
        panel = dossierPanel,
        singlePortrait = dossierSinglePortrait,
        gridPortraits = dossierGridPortraits,
        adversaryText = dossierAdversaryText,
        assaultText = dossierAssaultText,
        objectivesText = dossierObjectivesText,
        current = nil,
    },
}
setmetatable(controller, { __index = frames })

local function applyPortraitToElement(element, portraitPath, targetSize)
    if not element or not portraitPath then
        return false
    end
    local img = RenderUtils.loadImageSafe(portraitPath)
    if not img then
        return false
    end
    element:SetImage(img)
    element:SetScale(targetSize / math.max(1, img:getWidth()), targetSize / math.max(1, img:getHeight()))
    element.portraitPath = portraitPath
    return true
end

local function setDossierVisible(visible)
    local show = visible == true
    dossierPanel:SetVisible(show)
    dossierAdversaryText:SetVisible(show)
    dossierAssaultText:SetVisible(show)
    dossierObjectivesText:SetVisible(show)
    if not show then
        dossierSinglePortrait:SetVisible(false)
        for idx = 1, 4 do
            dossierGridPortraits[idx]:SetVisible(false)
        end
    end
end

local function updateDossier(entry)
    if not entry then
        controller.dossier.current = nil
        setDossierVisible(false)
        return
    end

    local campaignStrings = getCampaignStrings()
    local lords = entry.rivalLords or {}
    local isCoalition = #lords > 1
    local primaryProfile = (entry.primaryLordId and AILordProfiles.getProfile(entry.primaryLordId))
        or (lords[1] and AILordProfiles.getProfile(lords[1]))
        or AILordProfiles.getDefaultProfile()

    local adversaryDisplay
    local heraldicBorderColor
    local heraldicTextColor
    if isCoalition then
        adversaryDisplay = campaignStrings.coalitionTitle
        heraldicBorderColor = { 0.84, 0.66, 0.26, 1 }
        heraldicTextColor = { 0.94, 0.78, 0.36 }
    else
        adversaryDisplay = primaryProfile.name .. " — " .. primaryProfile.title
        heraldicBorderColor = primaryProfile.color or { 0.82, 0.22, 0.22, 1 }
        heraldicTextColor = getReadableHeraldicTextColor(primaryProfile)
    end

    local wavesText = string.format(campaignStrings.wavesFormat, entry.waveCount or 0)
    local timeText = (entry.timeLimit and entry.timeLimit > 0)
        and string.format(campaignStrings.timeLimitYears, entry.timeLimit)
        or campaignStrings.noTimeLimit
    local assaultDisplay = wavesText .. " • " .. timeText
    local objectivesHeader = "Victory Objectives:"
    local objectivesDisplay = (entry.goalSummary and entry.goalSummary ~= "")
        and (objectivesHeader .. "\n" .. entry.goalSummary)
        or objectivesHeader

    dossierPanel.heraldicColor = heraldicBorderColor
    dossierPanel.portraitBoxes = {}
    dossierPanel:SetVisible(true)

    if isCoalition then
        dossierSinglePortrait:SetVisible(false)
        dossierSinglePortrait.portraitPath = nil
        for idx = 1, 4 do
            local lordId = lords[idx]
            local prof = lordId and AILordProfiles.getProfile(lordId)
            local gridElem = dossierGridPortraits[idx]
            if prof and applyPortraitToElement(gridElem, prof.portrait, gridPortraitSize) then
                gridElem:SetVisible(true)
                local col = (idx - 1) % 2
                local row = math.floor((idx - 1) / 2)
                dossierPanel.portraitBoxes[#dossierPanel.portraitBoxes + 1] = {
                    x = portraitBaseX + col * (gridPortraitSize + gridPortraitGap),
                    y = portraitBaseY + row * (gridPortraitSize + gridPortraitGap),
                    w = gridPortraitSize,
                    h = gridPortraitSize,
                    color = prof.color,
                }
            else
                gridElem:SetVisible(false)
                gridElem.portraitPath = nil
            end
        end
    else
        for idx = 1, 4 do
            dossierGridPortraits[idx]:SetVisible(false)
            dossierGridPortraits[idx].portraitPath = nil
        end
        if primaryProfile and applyPortraitToElement(dossierSinglePortrait, primaryProfile.portrait, singlePortraitSize) then
            dossierSinglePortrait:SetVisible(true)
            dossierPanel.portraitBoxes[1] = {
                x = portraitBaseX,
                y = portraitBaseY,
                w = singlePortraitSize,
                h = singlePortraitSize,
                color = heraldicBorderColor,
            }
        else
            dossierSinglePortrait:SetVisible(false)
            dossierSinglePortrait.portraitPath = nil
        end
    end

    dossierAdversaryText:SetText({
        { color = { 0.85, 0.78, 0.62 } },
        campaignStrings.adversaryLabel .. " ",
        { color = heraldicTextColor },
        adversaryDisplay,
    })
    dossierAdversaryText:SetVisible(true)

    dossierAssaultText:SetText(assaultDisplay)
    dossierAssaultText:SetVisible(true)

    dossierObjectivesText:SetText(objectivesDisplay)
    dossierObjectivesText:SetVisible(true)

    controller.dossier.current = {
        missionId = entry.missionId,
        adversary = adversaryDisplay,
        assaultStrength = assaultDisplay,
        objectives = objectivesDisplay,
        isCoalition = isCoalition,
        rivalLords = lords,
        portraitCount = isCoalition and math.min(4, #lords) or 1,
    }
end

local function onMissionSelected(element)
    for _, item in ipairs(controller.economicItems) do
        if element ~= item then item:unselect() end
    end
    for _, item in ipairs(controller.militaryItems) do
        if element ~= item then item:unselect() end
    end
    if controller.activeTrack == "military" and element and element.missionData then
        updateDossier(element.missionData)
    else
        controller.dossier.current = nil
        setDossierVisible(false)
    end
end

local mcInitial = getMissionController()
local economicUnlocked = mcInitial:getUnlockedMissions("economic")
local militaryUnlocked = mcInitial:getUnlockedMissions("military")

-- Create military items BEFORE economic items so economicItems[2].background
-- remains the last frListItem_2-aligned image in loveframes.base.children.
for idx = 1, 5 do
    local missionId = "military" .. idx
    local missionData = require("saves.Missions." .. missionId)
    controller.militaryItems[idx] = MissionListButton:new(
        idx,
        missionId,
        onMissionSelected,
        states.STATE_ECONOMIC_MISSION_PICKER,
        frames["frListItem_" .. idx],
        buildMissionEntry(missionData, missionId),
        buttonStart,
        titleText,
        descriptionText,
        militaryUnlocked[idx] == true
    )
end

for idx = 1, 5 do
    local missionId = "mission" .. idx
    local missionData = require("saves.Missions." .. missionId)
    controller.economicItems[idx] = MissionListButton:new(
        idx,
        missionId,
        onMissionSelected,
        states.STATE_ECONOMIC_MISSION_PICKER,
        frames["frListItem_" .. idx],
        buildMissionEntry(missionData, missionId),
        buttonStart,
        titleText,
        descriptionText,
        economicUnlocked[idx] == true
    )
end

local function selectHighestUnlocked(items)
    local chosen = items[1]
    for idx = #items, 1, -1 do
        if items[idx].unlocked == true then
            chosen = items[idx]
            break
        end
    end
    if chosen then
        chosen:onClick()
        return chosen
    end
    buttonStart:SetVisible(false)
    return nil
end

function controller.setTrack(track)
    local resolved = (track == "military") and "military" or "economic"
    controller.activeTrack = resolved
    tabEconomicButton.checked = (resolved == "economic")
    tabMilitaryButton.checked = (resolved == "military")

    for _, item in ipairs(controller.economicItems) do
        if resolved == "economic" then
            item:show()
        else
            item:hide()
        end
    end
    for _, item in ipairs(controller.militaryItems) do
        if resolved == "military" then
            item:show()
        else
            item:hide()
        end
    end

    if campaignMapElement then
        campaignMapElement:SetVisible(resolved == "economic")
    end

    local activeItems = (resolved == "military") and controller.militaryItems or controller.economicItems
    local chosen = selectHighestUnlocked(activeItems)
    if resolved == "military" and chosen then
        updateDossier(chosen.missionData)
    else
        controller.dossier.current = nil
        setDossierVisible(false)
    end
    return resolved
end

function controller.getSelectedMission()
    local items = (controller.activeTrack == "military") and controller.militaryItems or controller.economicItems
    for _, item in ipairs(items) do
        if item.selected then
            return item.missionData, item.missionNumber
        end
    end
    return nil, nil
end

function controller.refreshUnlocks()
    local mc = getMissionController()
    local eco = mc:getUnlockedMissions("economic")
    local mil = mc:getUnlockedMissions("military")
    for idx = 1, 5 do
        if controller.economicItems[idx] then
            controller.economicItems[idx]:setUnlocked(eco[idx] == true)
        end
        if controller.militaryItems[idx] then
            controller.militaryItems[idx]:setUnlocked(mil[idx] == true)
        end
    end
    controller.setTrack(controller.activeTrack)
end

tabEconomicButton.OnClick = function()
    controller.setTrack("economic")
end

tabMilitaryButton.OnClick = function()
    controller.setTrack("military")
end

_G.bus.on(Events.OnMissionCompleted, function(name)
    if type(name) ~= "string" then
        return
    end
    local track, idx, _, maxMissions = MissionController.parseMissionId(name)
    if idx and idx < maxMissions then
        if track == "economic" and controller.economicItems[idx + 1] then
            controller.economicItems[idx + 1]:setUnlocked(true)
        elseif track == "military" and controller.militaryItems[idx + 1] then
            controller.militaryItems[idx + 1]:setUnlocked(true)
        end
    end
end)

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
closeWindowButton:SetState(states.STATE_ECONOMIC_MISSION_PICKER)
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
closeWindowButton.OnClick = function()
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

controller.setTrack("economic")

return controller
