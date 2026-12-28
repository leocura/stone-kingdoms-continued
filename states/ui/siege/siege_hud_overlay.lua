local AILordProfiles = require("objects.Controllers.AILordProfiles")
local Factions = require("objects.Enums.Factions")

local SiegeHudOverlay = {}
SiegeHudOverlay.PANEL_WIDTH = 310
SiegeHudOverlay.MARGIN_RIGHT = 16
SiegeHudOverlay.ANCHOR_Y = 112
SiegeHudOverlay.HEADER_HEIGHT = 32
SiegeHudOverlay.COLLAPSE_SIZE = 22
SiegeHudOverlay.ARRIVED_BANNER_DURATION = 10.0

SiegeHudOverlay.collapsed = false
SiegeHudOverlay.hitboxes = {}
SiegeHudOverlay.panelBounds = nil
SiegeHudOverlay.collapseHitbox = nil
SiegeHudOverlay.alertSnapHitbox = nil
SiegeHudOverlay.lastLayout = nil

local DEFAULT_STRINGS = {
    defaultTitle = "Siege Watch",
    economicTitle = "Realm Objectives",
    waveProgress = "Wave %d / %d",
    allWavesCleared = "All Waves Cleared",
    endlessWave = "Raider Wave #%d",
    nextAssault = "Next assault: %s (%s)",
    nextAssaultNoDir = "Next assault: %s",
    activeRaiders = "Raiders active: %d",
    scoutsWarning = "Scouts: %s from the %s! (%ds)",
    raidActive = "RAID: %s attacking from the %s!",
    unknownRaiders = "Raiders",
    snapCamera = "Snap Camera (Space)",
    objectivesHeader = "Objectives",
    timeRemaining = "Time Remaining: %d yr",
    victoryStatus = "Victory!",
    defeatStatus = "Defeat!",
    defeatLordDied = "Defeated — Your Lord has fallen",
    defeatTimeLimit = "Defeated — Time limit expired",
}

local DEFAULT_ALERT_COLOR = { 0.82, 0.16, 0.18, 1 }

local function getLanguageLines()
    local lc = package.loaded["objects.Controllers.LanguageController"]
    if not lc then
        local ok, loaded = pcall(require, "objects.Controllers.LanguageController")
        if ok then
            lc = loaded
        end
    end
    return lc and lc.lines or nil
end

local function getStrings()
    local lines = getLanguageLines()
    local siege = lines and lines.ui and lines.ui.siege
    if type(siege) ~= "table" then
        return DEFAULT_STRINGS
    end
    local resolved = {}
    for k, fallback in pairs(DEFAULT_STRINGS) do
        local v = siege[k]
        resolved[k] = (type(v) == "string" and v ~= "") and v or fallback
    end
    return resolved
end

local function pointInRect(px, py, rect)
    if not rect then
        return false
    end
    return px >= rect.x and px <= (rect.x + rect.w) and py >= rect.y and py <= (rect.y + rect.h)
end

local function formatCountdown(seconds)
    local secs = math.max(0, math.ceil(tonumber(seconds) or 0))
    local mins = math.floor(secs / 60)
    local rem = secs % 60
    return string.format("%02d:%02d", mins, rem)
end

local function formatDirectionTitle(dir)
    if type(dir) ~= "string" or dir == "" then
        return nil
    end
    return dir:sub(1, 1):upper() .. dir:sub(2):lower()
end

local function resolveMissionTitle(mc, strings, hasWaves)
    if mc then
        if type(mc.title) == "string" and mc.title ~= "" then
            return mc.title
        end
        if type(mc.name) == "string" and mc.name ~= "" then
            return mc.name
        end
        if type(mc.missionName) == "string" and mc.missionName ~= "" then
            local mName = mc.missionName
            local lines = getLanguageLines()
            if lines and type(lines[mName]) == "table" and type(lines[mName].name) == "string" and lines[mName].name ~= "" then
                return lines[mName].name
            end
            local loadedMission = package.loaded["saves.Missions." .. mName]
            if type(loadedMission) == "table" and type(loadedMission.name) == "string" and loadedMission.name ~= "" then
                return loadedMission.name
            end
            local milIdx = mName:match("^military(%d+)$")
            if milIdx then
                return "Military Mission " .. milIdx
            end
            local ecoIdx = mName:match("^mission(%d+)$")
            if ecoIdx then
                return "Mission " .. ecoIdx
            end
            return mName
        end
    end
    if not hasWaves then
        return strings.economicTitle
    end
    return strings.defaultTitle
end

local function formatGoalDisplayLabel(goal)
    local label = type(goal.label) == "string" and goal.label or ""
    if goal.resourceType == "buildings" and goal.taskResource then
        if label:find(tostring(goal.taskResource), 1, true) then
            local cleaned = label:gsub("[%s:]+$", "")
            if cleaned ~= "" then
                return cleaned
            end
        end
        return "Build " .. tostring(goal.taskResource)
    end
    local cleaned = label:gsub("[%s:]+$", "")
    if cleaned ~= "" then
        return cleaned
    end
    return tostring(goal.taskResource or goal.key or "Objective")
end

local function resolveAlertColor(lordId)
    local profile = lordId and AILordProfiles.getProfile(lordId) or nil
    if profile and type(profile.color) == "table" then
        return {
            profile.color[1] or DEFAULT_ALERT_COLOR[1],
            profile.color[2] or DEFAULT_ALERT_COLOR[2],
            profile.color[3] or DEFAULT_ALERT_COLOR[3],
            profile.color[4] or 1,
        }, profile
    end
    return {
        DEFAULT_ALERT_COLOR[1],
        DEFAULT_ALERT_COLOR[2],
        DEFAULT_ALERT_COLOR[3],
        DEFAULT_ALERT_COLOR[4],
    }, nil
end

local function buildAlertData(hudStatus, missionElapsed, youWin, youLose, strings)
    local approaching = hudStatus and hudStatus.approaching
    if type(approaching) == "table" and (approaching.leadSeconds == nil or approaching.leadSeconds > 0) then
        local color, profile = resolveAlertColor(approaching.lordId)
        local lordName = (profile and profile.name) or strings.unknownRaiders
        local direction = approaching.direction or "north"
        local dirUpper = string.upper(tostring(direction))
        local leadSecs = math.max(0, math.ceil(tonumber(approaching.leadSeconds) or 0))
        return {
            kind = "approaching",
            lordId = approaching.lordId,
            lordName = lordName,
            direction = direction,
            directionUpper = dirUpper,
            leadSeconds = leadSecs,
            anchorGX = approaching.anchorGX,
            anchorGY = approaching.anchorGY,
            color = color,
            text = string.format(strings.scoutsWarning, lordName, dirUpper, leadSecs),
            snapLabel = strings.snapCamera,
        }
    end

    local lastSpawned = hudStatus and hudStatus.lastSpawned
    if type(lastSpawned) == "table" and not youWin and not youLose then
        local age = (tonumber(missionElapsed) or 0) - (tonumber(lastSpawned.spawnedAtElapsed) or 0)
        if age >= 0 and age <= SiegeHudOverlay.ARRIVED_BANNER_DURATION then
            local color, profile = resolveAlertColor(lastSpawned.lordId)
            local lordName = (profile and profile.name) or strings.unknownRaiders
            local direction = lastSpawned.direction or "north"
            local dirUpper = string.upper(tostring(direction))
            return {
                kind = "arrived",
                lordId = lastSpawned.lordId,
                lordName = lordName,
                direction = direction,
                directionUpper = dirUpper,
                ageSeconds = age,
                anchorGX = lastSpawned.anchorGX,
                anchorGY = lastSpawned.anchorGY,
                color = color,
                text = string.format(strings.raidActive, lordName, dirUpper),
                snapLabel = strings.snapCamera,
            }
        end
    end

    return nil
end

---Resets interactive HUD state between sessions or tests.
function SiegeHudOverlay.reset()
    SiegeHudOverlay.collapsed = false
    SiegeHudOverlay.hitboxes = {}
    SiegeHudOverlay.panelBounds = nil
    SiegeHudOverlay.collapseHitbox = nil
    SiegeHudOverlay.alertSnapHitbox = nil
    SiegeHudOverlay.lastLayout = nil
end

---Sets the collapsed state of the HUD card.
---@param flag boolean
function SiegeHudOverlay.setCollapsed(flag)
    SiegeHudOverlay.collapsed = flag == true
end

---Returns whether the HUD card is currently collapsed.
---@return boolean
function SiegeHudOverlay.isCollapsed()
    return SiegeHudOverlay.collapsed == true
end

---Builds a pure-data view model from MissionController, WaveController, and TimeController.
---@param opts? table
---@return table
function SiegeHudOverlay.buildViewModel(opts)
    local mc = (opts and opts.missionController) or _G.MissionController
    local wc = (opts and opts.waveController) or _G.WaveController
    local tc = (opts and opts.timeController) or _G.TimeController
    local st = (opts and opts.state) or _G.state
    local strings = getStrings()

    local hudStatus = (wc and wc.getHudStatus and wc:getHudStatus()) or {}
    local totalWaves = tonumber(hudStatus.totalWaves) or 0
    local spawnedWavesCount = tonumber(hudStatus.spawnedWavesCount) or 0
    local pendingWavesCount = tonumber(hudStatus.pendingWavesCount) or 0
    local activeRaiderCount = tonumber(hudStatus.activeRaiderCount) or 0
    local nextWaveEta = hudStatus.nextWaveEta
    local nextWaveDirection = hudStatus.nextWaveDirection
    local nextWaveLordId = hudStatus.nextWaveLordId
    local isEndless = hudStatus.isEndless == true
    local stopped = hudStatus.stopped == true
    local missionElapsed = (wc and wc.missionElapsed) or 0

    local youWin = (mc and mc.youWin == true) or false
    local youLose = (mc and mc.youLose == true) or false
    local failReason = mc and mc.failReason or nil
    local missionName = mc and mc.missionName or nil
    local hasGoals = (mc ~= nil) and type(mc.goals) == "table" and next(mc.goals) ~= nil
    local hasMission = (mc ~= nil)
        and (mc.missionName ~= nil or (st ~= nil and st.missionNr ~= nil) or mc.winOnAllWavesCleared == true or hasGoals)
    local noTimeLimit = (not hasMission) or (mc.NoTimeLimit == true) or ((tonumber(mc.timeLimit) or 0) <= 0)
    local timeLimit = hasMission and (tonumber(mc.timeLimit) or 0) or 0
    local currentYear = (tc and tc.getCurrentYear and tc:getCurrentYear()) or (tc and tc.year) or 1000
    local yearsRemaining = (not noTimeLimit and timeLimit > 0) and math.max(0, timeLimit - currentYear) or nil

    local rawGoals = (mc and mc.getStructuredGoals and mc:getStructuredGoals()) or {}
    local goals = {}
    for _, goal in ipairs(rawGoals) do
        local currentVal = tonumber(goal.current) or 0
        local targetVal = goal.target
        local progressText
        if targetVal ~= nil then
            progressText = string.format("%d / %s", math.floor(currentVal), tostring(targetVal))
        else
            progressText = goal.done and "Done" or ""
        end
        goals[#goals + 1] = {
            key = goal.key,
            resourceType = goal.resourceType,
            taskResource = goal.taskResource,
            rawLabel = goal.label,
            label = formatGoalDisplayLabel(goal),
            current = currentVal,
            target = targetVal,
            progressText = progressText,
            done = goal.done == true,
        }
    end

    local hasWaves = totalWaves > 0 or isEndless or activeRaiderCount > 0
    local title = resolveMissionTitle(mc, strings, hasWaves or hudStatus.approaching ~= nil or hudStatus.lastSpawned ~= nil)

    local waveText = nil
    local allWavesCleared = false
    if isEndless then
        local endlessNum = tonumber(hudStatus.endlessWaveNumber)
            or math.max(1, spawnedWavesCount + ((activeRaiderCount == 0) and 1 or 0))
        waveText = string.format(strings.endlessWave, endlessNum)
    elseif totalWaves > 0 then
        if spawnedWavesCount >= totalWaves and pendingWavesCount == 0 and activeRaiderCount == 0 then
            allWavesCleared = true
            waveText = strings.allWavesCleared
        else
            local currentWave = math.min(totalWaves, spawnedWavesCount + (activeRaiderCount > 0 and 0 or 1))
            waveText = string.format(strings.waveProgress, math.max(1, currentWave), totalWaves)
        end
    end

    local nextAssaultText = nil
    if nextWaveEta ~= nil then
        local countdown = formatCountdown(nextWaveEta)
        local dirLabel = formatDirectionTitle(nextWaveDirection)
        if dirLabel then
            nextAssaultText = string.format(strings.nextAssault, countdown, dirLabel)
        else
            nextAssaultText = string.format(strings.nextAssaultNoDir, countdown)
        end
    end

    local raidersText = string.format(strings.activeRaiders, activeRaiderCount)
    local alert = buildAlertData(hudStatus, missionElapsed, youWin, youLose, strings)

    local statusText = nil
    if youWin then
        statusText = strings.victoryStatus
    elseif youLose then
        if failReason == "lord_died" then
            statusText = strings.defeatLordDied
        elseif failReason == "time_limit" then
            statusText = strings.defeatTimeLimit
        else
            statusText = strings.defeatStatus
        end
    end

    local deadlineText = yearsRemaining ~= nil and string.format(strings.timeRemaining, yearsRemaining) or nil
    local showWaveSection = hasWaves or (alert ~= nil)
    local showObjectivesSection = (#goals > 0) or (deadlineText ~= nil) or (statusText ~= nil)

    return {
        title = title,
        missionName = missionName,
        totalWaves = totalWaves,
        spawnedWavesCount = spawnedWavesCount,
        pendingWavesCount = pendingWavesCount,
        activeRaiderCount = activeRaiderCount,
        allWavesCleared = allWavesCleared,
        nextWaveEta = nextWaveEta,
        nextWaveDirection = nextWaveDirection,
        nextWaveLordId = nextWaveLordId,
        isEndless = isEndless,
        stopped = stopped,
        waveText = waveText,
        nextAssaultText = nextAssaultText,
        raidersText = raidersText,
        alert = alert,
        goals = goals,
        noTimeLimit = noTimeLimit,
        timeLimit = timeLimit,
        yearsRemaining = yearsRemaining,
        deadlineText = deadlineText,
        statusText = statusText,
        youWin = youWin,
        youLose = youLose,
        failReason = failReason,
        showWaveSection = showWaveSection,
        showObjectivesSection = showObjectivesSection,
        objectivesHeader = strings.objectivesHeader,
    }
end

---Determines whether the Siege HUD should be visible for the given view model.
---@param vm table
---@return boolean
function SiegeHudOverlay.shouldDisplay(vm)
    if type(vm) ~= "table" then
        return false
    end
    local hasGoals = vm.goals and #vm.goals > 0
    local hasDeadline = (not vm.noTimeLimit) and ((vm.timeLimit or 0) > 0)
    local hasWaves = (vm.totalWaves or 0) > 0
        or vm.isEndless == true
        or (vm.activeRaiderCount or 0) > 0
        or vm.alert ~= nil
    if hasGoals or hasDeadline or hasWaves or vm.youWin == true or vm.youLose == true then
        return true
    end
    return false
end

---Returns true when the Siege HUD is active for the current simulation state.
---@param opts? table
---@return boolean
function SiegeHudOverlay.isActive(opts)
    local vm = SiegeHudOverlay.buildViewModel(opts)
    return SiegeHudOverlay.shouldDisplay(vm)
end

---Computes deterministic card rects and hitboxes without calling love.graphics.
---@param screenW number
---@param screenH number
---@param vm? table
---@param collapsedOverride? boolean
---@return table
function SiegeHudOverlay.computeLayout(screenW, screenH, vm, collapsedOverride)
    local sw = tonumber(screenW) or 1280
    local sh = tonumber(screenH) or 720
    local resolvedVm = vm or SiegeHudOverlay.buildViewModel()
    local isCollapsed = (collapsedOverride ~= nil) and (collapsedOverride == true) or (SiegeHudOverlay.collapsed == true)

    if not SiegeHudOverlay.shouldDisplay(resolvedVm) then
        return {
            visible = false,
            collapsed = isCollapsed,
            screenW = sw,
            screenH = sh,
            panelBounds = nil,
            headerRect = nil,
            collapseHitbox = nil,
            waveSection = nil,
            alertBannerRect = nil,
            alertSnapHitbox = nil,
            objectivesSection = nil,
            hitboxes = {},
            vm = resolvedVm,
        }
    end

    local panelW = SiegeHudOverlay.PANEL_WIDTH
    local x = math.max(16, sw - panelW - SiegeHudOverlay.MARGIN_RIGHT)
    local y = SiegeHudOverlay.ANCHOR_Y
    local headerH = SiegeHudOverlay.HEADER_HEIGHT
    local btnSize = SiegeHudOverlay.COLLAPSE_SIZE
    local collapseHitbox = {
        x = x + panelW - btnSize - 6,
        y = y + math.floor((headerH - btnSize) * 0.5),
        w = btnSize,
        h = btnSize,
    }
    local hitboxes = {
        {
            x = collapseHitbox.x,
            y = collapseHitbox.y,
            w = collapseHitbox.w,
            h = collapseHitbox.h,
            action = { type = "toggle_collapse" },
        },
    }
    local headerRect = { x = x, y = y, w = panelW, h = headerH }

    if isCollapsed then
        return {
            visible = true,
            collapsed = true,
            screenW = sw,
            screenH = sh,
            panelBounds = { x = x, y = y, w = panelW, h = headerH },
            headerRect = headerRect,
            collapseHitbox = collapseHitbox,
            waveSection = nil,
            alertBannerRect = nil,
            alertSnapHitbox = nil,
            objectivesSection = nil,
            hitboxes = hitboxes,
            vm = resolvedVm,
        }
    end

    local padX = 12
    local innerW = panelW - padX * 2
    local cy = y + headerH + 8

    local waveSection = nil
    if resolvedVm.showWaveSection then
        local waveY = cy
        local pillW = 128
        local pillH = 20
        local raiderPillRect = {
            x = x + panelW - padX - pillW,
            y = cy - 2,
            w = pillW,
            h = pillH,
        }
        local waveLabelPos = resolvedVm.waveText and { x = x + padX, y = cy } or nil
        cy = cy + 22
        local nextAssaultPos = nil
        if resolvedVm.nextAssaultText then
            nextAssaultPos = { x = x + padX, y = cy }
            cy = cy + 18
        end
        waveSection = {
            rect = { x = x + padX, y = waveY, w = innerW, h = cy - waveY },
            waveLabelPos = waveLabelPos,
            raiderPillRect = raiderPillRect,
            nextAssaultPos = nextAssaultPos,
        }
        cy = cy + 6
    end

    local alertBannerRect = nil
    local alertSnapHitbox = nil
    if resolvedVm.alert then
        local bannerX = x + padX
        local bannerY = cy
        local bannerW = innerW
        local bannerH = 66
        local snapBtnH = 22
        local snapBtnW = bannerW - 16
        alertBannerRect = { x = bannerX, y = bannerY, w = bannerW, h = bannerH }
        alertSnapHitbox = {
            x = bannerX + 8,
            y = bannerY + bannerH - snapBtnH - 6,
            w = snapBtnW,
            h = snapBtnH,
        }
        hitboxes[#hitboxes + 1] = {
            x = alertSnapHitbox.x,
            y = alertSnapHitbox.y,
            w = alertSnapHitbox.w,
            h = alertSnapHitbox.h,
            action = { type = "snap_camera" },
        }
        cy = cy + bannerH + 8
    end

    local objectivesSection = nil
    if resolvedVm.showObjectivesSection then
        local objStartY = cy
        local dividerY = nil
        if waveSection or alertBannerRect then
            dividerY = cy
            cy = cy + 6
        end
        local headerPos = nil
        if #resolvedVm.goals > 0 or resolvedVm.deadlineText then
            headerPos = { x = x + padX, y = cy }
            cy = cy + 18
        end
        local goalRows = {}
        for _, goal in ipairs(resolvedVm.goals) do
            goalRows[#goalRows + 1] = {
                rect = { x = x + padX, y = cy, w = innerW, h = 20 },
                goal = goal,
            }
            cy = cy + 20
        end
        local deadlinePos = nil
        if resolvedVm.deadlineText then
            deadlinePos = { x = x + padX, y = cy }
            cy = cy + 20
        end
        local statusPos = nil
        if resolvedVm.statusText then
            statusPos = { x = x + padX, y = cy }
            cy = cy + 20
        end
        objectivesSection = {
            rect = { x = x + padX, y = objStartY, w = innerW, h = cy - objStartY },
            dividerY = dividerY,
            headerPos = headerPos,
            goalRows = goalRows,
            deadlinePos = deadlinePos,
            statusPos = statusPos,
        }
    end

    local bottomPad = 10
    local panelH = math.max(headerH + 14, (cy - y) + bottomPad)
    return {
        visible = true,
        collapsed = false,
        screenW = sw,
        screenH = sh,
        panelBounds = { x = x, y = y, w = panelW, h = panelH },
        headerRect = headerRect,
        collapseHitbox = collapseHitbox,
        waveSection = waveSection,
        alertBannerRect = alertBannerRect,
        alertSnapHitbox = alertSnapHitbox,
        objectivesSection = objectivesSection,
        hitboxes = hitboxes,
        vm = resolvedVm,
    }
end

---Computes and caches the latest layout and interactive hitboxes.
---@param screenW? number
---@param screenH? number
---@param opts? table
---@return table
function SiegeHudOverlay.refreshLayout(screenW, screenH, opts)
    local sw = screenW or (love and love.graphics and love.graphics.getWidth and love.graphics.getWidth()) or 1280
    local sh = screenH or (love and love.graphics and love.graphics.getHeight and love.graphics.getHeight()) or 720
    local vm = SiegeHudOverlay.buildViewModel(opts)
    local layout = SiegeHudOverlay.computeLayout(sw, sh, vm, SiegeHudOverlay.collapsed)
    SiegeHudOverlay.lastLayout = layout
    SiegeHudOverlay.panelBounds = layout.panelBounds
    SiegeHudOverlay.collapseHitbox = layout.collapseHitbox
    SiegeHudOverlay.alertSnapHitbox = layout.alertSnapHitbox
    SiegeHudOverlay.hitboxes = layout.hitboxes
    return layout
end

---Centers the game camera on the highest-priority active or approaching raid target.
---@param opts? table
---@return boolean, number|nil, number|nil
function SiegeHudOverlay.snapCameraToRaid(opts)
    local wc = (opts and opts.waveController) or _G.WaveController
    local targetState = (opts and opts.state) or _G.state
    if not wc or not targetState or not _G.IsoToScreenX or not _G.IsoToScreenY then
        return false
    end

    local status = (wc.getHudStatus and wc:getHudStatus()) or nil
    local approaching = wc.approachingInfo or (status and status.approaching)
    local gx, gy

    if type(approaching) == "table" and approaching.anchorGX ~= nil and approaching.anchorGY ~= nil then
        gx, gy = approaching.anchorGX, approaching.anchorGY
    elseif type(wc.activeRaiders) == "table" then
        for _, raider in ipairs(wc.activeRaiders) do
            if Factions.isAlive(raider) and raider.gx ~= nil and raider.gy ~= nil then
                gx, gy = raider.gx, raider.gy
                break
            end
        end
    end

    if gx == nil or gy == nil then
        local lastSpawned = wc.lastSpawnedInfo or (status and status.lastSpawned)
        if type(lastSpawned) == "table" and lastSpawned.anchorGX ~= nil and lastSpawned.anchorGY ~= nil then
            gx, gy = lastSpawned.anchorGX, lastSpawned.anchorGY
        end
    end

    if gx == nil or gy == nil then
        return false
    end

    targetState.viewXview = _G.IsoToScreenX(gx, gy)
    targetState.viewYview = _G.IsoToScreenY(gx, gy)
    return true, gx, gy
end

---Executes an interactive HUD action (collapse toggle or camera snap).
---@param action table
---@param opts? table
---@return boolean, number|nil, number|nil
function SiegeHudOverlay.handleAction(action, opts)
    if type(action) ~= "table" then
        return false
    end
    if action.type == "toggle_collapse" then
        SiegeHudOverlay.collapsed = not SiegeHudOverlay.collapsed
        local prev = SiegeHudOverlay.lastLayout
        local sw = prev and prev.screenW or nil
        local sh = prev and prev.screenH or nil
        SiegeHudOverlay.refreshLayout(sw, sh, opts)
        return true
    elseif action.type == "snap_camera" then
        return SiegeHudOverlay.snapCameraToRaid(opts)
    end
    return false
end

---Handles mouse clicks against cached overlay hitboxes and consumes clicks inside bounds.
---@param x number
---@param y number
---@param button number
---@param opts? table
---@return boolean
function SiegeHudOverlay.mousepressed(x, y, button, opts)
    if not SiegeHudOverlay.isActive(opts) then
        return false
    end
    if not SiegeHudOverlay.panelBounds then
        SiegeHudOverlay.refreshLayout(nil, nil, opts)
    end
    if button == 1 then
        for _, hb in ipairs(SiegeHudOverlay.hitboxes) do
            if pointInRect(x, y, hb) then
                SiegeHudOverlay.handleAction(hb.action, opts)
                return true
            end
        end
    end
    if pointInRect(x, y, SiegeHudOverlay.panelBounds) then
        return true
    end
    return false
end

local function drawWaveSection(layout)
    local section = layout.waveSection
    if not section then
        return
    end
    local vm = layout.vm
    if section.waveLabelPos and vm.waveText then
        if vm.allWavesCleared then
            love.graphics.setColor(0.56, 0.88, 0.56, 1)
        else
            love.graphics.setColor(0.95, 0.92, 0.84, 1)
        end
        love.graphics.print(vm.waveText, section.waveLabelPos.x, section.waveLabelPos.y)
    end

    local pr = section.raiderPillRect
    if pr then
        local hasActive = (vm.activeRaiderCount or 0) > 0
        if hasActive then
            love.graphics.setColor(0.52, 0.12, 0.14, 0.92)
        else
            love.graphics.setColor(0.16, 0.14, 0.12, 0.84)
        end
        love.graphics.rectangle("fill", pr.x, pr.y, pr.w, pr.h, 4, 4)
        if hasActive then
            love.graphics.setColor(0.92, 0.34, 0.34, 0.95)
        else
            love.graphics.setColor(0.56, 0.48, 0.34, 0.65)
        end
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", pr.x, pr.y, pr.w, pr.h, 4, 4)
        love.graphics.setColor(0.98, 0.94, 0.86, hasActive and 1 or 0.78)
        love.graphics.printf(vm.raidersText, pr.x, pr.y + 3, pr.w, "center")
    end

    if section.nextAssaultPos and vm.nextAssaultText then
        love.graphics.setColor(0.90, 0.82, 0.60, 1)
        love.graphics.print(vm.nextAssaultText, section.nextAssaultPos.x, section.nextAssaultPos.y)
    end
end

local function drawAlertBanner(layout)
    local br = layout.alertBannerRect
    local vm = layout.vm
    if not br or not vm.alert then
        return
    end
    local c = vm.alert.color or DEFAULT_ALERT_COLOR
    love.graphics.setColor(c[1] * 0.38, c[2] * 0.38, c[3] * 0.38, 0.92)
    love.graphics.rectangle("fill", br.x, br.y, br.w, br.h, 5, 5)
    love.graphics.setColor(c[1], c[2], c[3], 0.98)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", br.x, br.y, br.w, br.h, 5, 5)

    love.graphics.setColor(0.99, 0.95, 0.88, 1)
    love.graphics.printf(vm.alert.text, br.x + 8, br.y + 6, br.w - 16, "left")

    local sb = layout.alertSnapHitbox
    if sb then
        love.graphics.setColor(0.22, 0.18, 0.14, 0.95)
        love.graphics.rectangle("fill", sb.x, sb.y, sb.w, sb.h, 4, 4)
        love.graphics.setColor(0.90, 0.76, 0.44, 0.95)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", sb.x, sb.y, sb.w, sb.h, 4, 4)
        love.graphics.setColor(0.98, 0.94, 0.82, 1)
        love.graphics.printf(vm.alert.snapLabel, sb.x, sb.y + 4, sb.w, "center")
    end
end

local function drawObjectivesSection(layout)
    local section = layout.objectivesSection
    if not section then
        return
    end
    local vm = layout.vm
    local bounds = layout.panelBounds

    if section.dividerY then
        love.graphics.setColor(0.76, 0.62, 0.36, 0.35)
        love.graphics.setLineWidth(1)
        love.graphics.line(bounds.x + 12, section.dividerY, bounds.x + bounds.w - 12, section.dividerY)
    end

    if section.headerPos then
        love.graphics.setColor(0.84, 0.72, 0.46, 1)
        love.graphics.print(vm.objectivesHeader, section.headerPos.x, section.headerPos.y)
    end

    for _, row in ipairs(section.goalRows) do
        local goal = row.goal
        local r = row.rect
        local marker = goal.done and "[✓]" or "[ ]"
        if goal.done then
            love.graphics.setColor(0.48, 0.88, 0.48, 1)
        else
            love.graphics.setColor(0.94, 0.90, 0.82, 1)
        end
        love.graphics.print(marker, r.x, r.y + 2)

        love.graphics.setColor(0.94, 0.90, 0.82, goal.done and 0.85 or 1)
        love.graphics.printf(goal.label, r.x + 24, r.y + 2, r.w - 92, "left")

        if goal.done then
            love.graphics.setColor(0.48, 0.88, 0.48, 1)
        else
            love.graphics.setColor(0.92, 0.84, 0.62, 1)
        end
        love.graphics.printf(goal.progressText, r.x + r.w - 68, r.y + 2, 68, "right")
    end

    if section.deadlinePos and vm.deadlineText then
        local urgent = (vm.yearsRemaining or 0) <= 1
        if urgent then
            love.graphics.setColor(0.96, 0.46, 0.42, 1)
        else
            love.graphics.setColor(0.94, 0.82, 0.56, 1)
        end
        love.graphics.print(vm.deadlineText, section.deadlinePos.x, section.deadlinePos.y + 2)
    end

    if section.statusPos and vm.statusText then
        if vm.youWin then
            love.graphics.setColor(0.48, 0.90, 0.48, 1)
        else
            love.graphics.setColor(0.96, 0.42, 0.42, 1)
        end
        love.graphics.print(vm.statusText, section.statusPos.x, section.statusPos.y + 2)
    end
end

---Draws the Tactical Siege & Objective HUD overlay in active LÖVE sessions.
function SiegeHudOverlay.draw()
    if _G.testMode or not love or not love.graphics then
        return
    end
    local layout = SiegeHudOverlay.refreshLayout()
    if not layout.visible then
        return
    end

    local bounds = layout.panelBounds
    local vm = layout.vm
    local cb = layout.collapseHitbox

    love.graphics.push("all")
    love.graphics.setColor(0.08, 0.07, 0.06, 0.86)
    love.graphics.rectangle("fill", bounds.x, bounds.y, bounds.w, bounds.h, 6, 6)
    love.graphics.setColor(0.76, 0.62, 0.36, 0.95)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", bounds.x, bounds.y, bounds.w, bounds.h, 6, 6)

    love.graphics.setColor(0.98, 0.92, 0.74, 1)
    love.graphics.printf(vm.title, bounds.x + 12, bounds.y + 9, bounds.w - 46, "left")

    if cb then
        love.graphics.setColor(0.20, 0.17, 0.14, 0.92)
        love.graphics.rectangle("fill", cb.x, cb.y, cb.w, cb.h, 4, 4)
        love.graphics.setColor(0.76, 0.62, 0.36, 0.90)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", cb.x, cb.y, cb.w, cb.h, 4, 4)
        love.graphics.setColor(0.96, 0.92, 0.80, 1)
        love.graphics.printf(layout.collapsed and "+" or "–", cb.x, cb.y + 3, cb.w, "center")
    end

    if not layout.collapsed then
        drawWaveSection(layout)
        drawAlertBanner(layout)
        drawObjectivesSection(layout)
    end
    love.graphics.pop()
end

return SiegeHudOverlay
