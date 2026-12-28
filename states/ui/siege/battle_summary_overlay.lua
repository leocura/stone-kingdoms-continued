local Events = require("objects.Enums.Events")
local EVENT = require("objects.Enums.KeyEvents")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local MissionController = require("objects.Controllers.MissionController")
local RenderUtils = require("objects.Controllers.RenderUtils")

local BattleSummaryOverlay = {}

BattleSummaryOverlay.MODAL_WIDTH = 620
BattleSummaryOverlay.MODAL_HEIGHT = 470
BattleSummaryOverlay.BANNER_MAX_W = 560
BattleSummaryOverlay.BANNER_MAX_H = 110
BattleSummaryOverlay.LORD_STRIP_HEIGHT = 76
BattleSummaryOverlay.PORTRAIT_SIZE = 64
BattleSummaryOverlay.VICTORY_BANNER_PATH = "assets/ui/banners/victory_banner.png"
BattleSummaryOverlay.DEFEAT_BANNER_PATH = "assets/ui/banners/defeat_banner.png"

BattleSummaryOverlay.visible = false
BattleSummaryOverlay.summary = nil
BattleSummaryOverlay.subscribed = false
BattleSummaryOverlay.eventHandles = {}
BattleSummaryOverlay.hitboxes = {}
BattleSummaryOverlay.modalBounds = nil
BattleSummaryOverlay.lastLayout = nil

local DEFAULT_STRINGS = {
    victoryTitle = "VICTORY!",
    defeatTitle = "DEFEAT",
    victoryObjectivesSubtitle = "All realm objectives achieved.",
    victoryWavesSubtitle = "Every enemy assault has been broken!",
    victoryDefaultSubtitle = "Your realm stands triumphant.",
    defeatLordDiedSubtitle = "Your Lord has fallen in battle.",
    defeatTimeLimitSubtitle = "Time expired before objectives were met.",
    defeatDefaultSubtitle = "Your stronghold has fallen.",
    wavesClearedLabel = "Waves Cleared",
    raidersSlainLabel = "Raiders Slain",
    troopsLostLabel = "Troops Lost",
    structuresLostLabel = "Structures Lost",
    wallsBreachedLabel = "Walls Breached",
    treasuryGoldLabel = "Treasury Gold",
    popularityLabel = "Popularity",
    timeElapsedLabel = "Time Elapsed",
    nextMissionButton = "Next Mission",
    keepPlayingButton = "Keep Playing",
    retryButton = "Retry Mission",
    loadSaveButton = "Load Save",
    mainMenuButton = "Main Menu",
}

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
    local summary = lines and lines.ui and lines.ui.summary
    if type(summary) ~= "table" then
        return DEFAULT_STRINGS
    end
    local resolved = {}
    for k, fallback in pairs(DEFAULT_STRINGS) do
        local v = summary[k]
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

local function formatMMSS(seconds)
    local secs = math.max(0, math.floor(tonumber(seconds) or 0))
    local mins = math.floor(secs / 60)
    local rem = secs % 60
    return string.format("%02d:%02d", mins, rem)
end

local function copyRaidConfig(cfg)
    if type(cfg) ~= "table" then
        return nil
    end
    return {
        enabled = cfg.enabled == true,
        lordMode = cfg.lordMode,
        intensity = cfg.intensity,
    }
end

local function getReadableHeraldicColor(profile)
    if not profile or type(profile.color) ~= "table" then
        return { 0.92, 0.78, 0.42, 1 }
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
    return { r, g, b, 1 }
end

local function loadMissionModuleSafe(missionName)
    if type(missionName) ~= "string" or missionName == "" then
        return nil
    end
    local modName = "saves.Missions." .. missionName
    if type(package.loaded[modName]) == "table" then
        return package.loaded[modName]
    end
    if MissionController.isValidMissionName and MissionController.isValidMissionName(missionName) then
        local ok, mod = pcall(require, modName)
        if ok and type(mod) == "table" then
            return mod
        end
    end
    return nil
end

local function resolveMapLocation(missionName, missionDef, st)
    local mapId = (missionDef and missionDef.map) or (st and st.mapId)
    if type(mapId) ~= "string" or mapId == "" then
        local rawName = st and st.map and st.map.name
        if type(rawName) == "string" and rawName ~= "" then
            if rawName:match("^map_") then
                mapId = rawName
            elseif rawName:lower():find("grasslands", 1, true)
                or (_G.chunksWide == 2 and _G.chunksHigh == 2) then
                mapId = "map_Grasslands"
            else
                mapId = "map_Fernhaven"
            end
        elseif _G.chunksWide == 2 and _G.chunksHigh == 2 then
            mapId = "map_Grasslands"
        else
            mapId = "map_Fernhaven"
        end
    end

    local chunksWide = (missionDef and missionDef.chunksWide) or _G.chunksWide
    local chunksHigh = (missionDef and missionDef.chunksHigh) or _G.chunksHigh
    if not chunksWide or not chunksHigh then
        local okSm, SaveManager = pcall(require, "objects.Controllers.SaveManager")
        if okSm and SaveManager and SaveManager.getMapMetadata then
            local meta = SaveManager:getMapMetadata(mapId)
            if meta then
                chunksWide = chunksWide or meta.w
                chunksHigh = chunksHigh or meta.h
            end
        end
    end
    if not chunksWide or not chunksHigh then
        if mapId == "map_Grasslands" then
            chunksWide = chunksWide or 2
            chunksHigh = chunksHigh or 2
        else
            chunksWide = chunksWide or 8
            chunksHigh = chunksHigh or 8
        end
    end

    local _ = missionName
    return mapId, chunksWide, chunksHigh
end

local function resolveSubtitle(outcome, reason, strings)
    if outcome == "victory" then
        if reason == "waves_cleared" then
            return strings.victoryWavesSubtitle
        elseif reason == "objectives_complete" then
            return strings.victoryObjectivesSubtitle
        end
        return strings.victoryDefaultSubtitle
    end
    if reason == "lord_died" then
        return strings.defeatLordDiedSubtitle
    elseif reason == "time_limit" then
        return strings.defeatTimeLimitSubtitle
    end
    return strings.defeatDefaultSubtitle
end

local function resolveLordProfileAndQuote(outcome, missionDef, freebuildRaidConfig, mc, wc, dc)
    local hasWaves = (wc ~= nil)
        and ((tonumber(wc.totalWaves) or 0) > 0
            or (tonumber(wc.spawnedWavesCount) or 0) > 0
            or wc.endlessConfig ~= nil)
    local hasMissionWaves = (mc ~= nil and type(mc.waves) == "table" and #mc.waves > 0)
        or (missionDef ~= nil and type(missionDef.waves) == "table" and #missionDef.waves > 0)
    local hasFreebuildRaids = (freebuildRaidConfig ~= nil and freebuildRaidConfig.enabled == true)

    if not hasWaves and not hasMissionWaves and not hasFreebuildRaids then
        return nil, nil
    end

    local lordId = nil
    if wc and type(wc.lastSpawnedInfo) == "table" and wc.lastSpawnedInfo.lordId then
        lordId = wc.lastSpawnedInfo.lordId
    elseif wc and type(wc.approachingInfo) == "table" and wc.approachingInfo.lordId then
        lordId = wc.approachingInfo.lordId
    elseif missionDef and missionDef.lordId then
        lordId = missionDef.lordId
    elseif wc and type(wc.waves) == "table" and wc.waves[1] and wc.waves[1].lordId then
        lordId = wc.waves[1].lordId
    elseif freebuildRaidConfig and freebuildRaidConfig.lordMode and freebuildRaidConfig.lordMode ~= "rotating" then
        lordId = freebuildRaidConfig.lordMode
    elseif dc and dc.getActiveLord then
        local active = dc:getActiveLord()
        lordId = active and active.id
    end

    local profile = (lordId and AILordProfiles.getProfile(lordId)) or AILordProfiles.getDefaultProfile()
    if not profile then
        return nil, nil
    end
    local lineKind = (outcome == "victory") and "defeat" or "victory"
    local quote = AILordProfiles.getLine(profile.id, lineKind, 1)
    return {
        id = profile.id,
        name = profile.name,
        title = profile.title,
        portrait = profile.portrait,
        color = profile.color and {
            profile.color[1] or 0.8,
            profile.color[2] or 0.2,
            profile.color[3] or 0.2,
            profile.color[4] or 1,
        } or { 0.8, 0.2, 0.2, 1 },
        textColor = getReadableHeraldicColor(profile),
    }, quote
end

---Resets visible modal state and cached hitboxes without touching subscriptions.
function BattleSummaryOverlay.reset()
    BattleSummaryOverlay.visible = false
    BattleSummaryOverlay.summary = nil
    BattleSummaryOverlay.hitboxes = {}
    BattleSummaryOverlay.modalBounds = nil
    BattleSummaryOverlay.lastLayout = nil
end

---Returns whether the Battle Summary modal is currently visible.
---@return boolean
function BattleSummaryOverlay.isVisible()
    return BattleSummaryOverlay.visible == true
end

---Returns the current immutable battle summary snapshot, if any.
---@return table|nil
function BattleSummaryOverlay.getSummary()
    return BattleSummaryOverlay.summary
end

---Builds an immutable battle summary snapshot from current mission, wave, and state telemetry.
---@param outcome string "victory"|"defeat"
---@param reason? string
---@param missionNameArg? string
---@param opts? table
---@return table
function BattleSummaryOverlay.buildSummarySnapshot(outcome, reason, missionNameArg, opts)
    local mc = (opts and opts.missionController) or _G.MissionController
    local wc = (opts and opts.waveController) or _G.WaveController
    local dc = (opts and opts.diplomacyController) or _G.DiplomacyController
    local st = (opts and opts.state) or _G.state
    local strings = getStrings()

    local resolvedOutcome = (outcome == "defeat") and "defeat" or "victory"
    local missionName = missionNameArg or (mc and mc.missionName) or (st and st.missionNr) or nil
    local track, missionIndex, _, maxMissions = MissionController.parseMissionId(missionName)
    local nextMissionName = nil
    if missionIndex ~= nil and maxMissions ~= nil and missionIndex >= 1 and missionIndex < maxMissions then
        local prefix = (track == "military") and "military" or "mission"
        nextMissionName = prefix .. tostring(missionIndex + 1)
    end

    local missionDef = loadMissionModuleSafe(missionName)
    local mapId, chunksWide, chunksHigh = resolveMapLocation(missionName, missionDef, st)
    local freebuildRaidConfig = copyRaidConfig(st and st.freebuildRaidConfig)

    local resolvedReason = reason
    if not resolvedReason then
        if resolvedOutcome == "victory" then
            local hasGoals = mc and type(mc.goals) == "table" and next(mc.goals) ~= nil
            if mc and mc.winOnAllWavesCleared and not hasGoals then
                resolvedReason = "waves_cleared"
            else
                resolvedReason = "objectives_complete"
            end
        else
            resolvedReason = (mc and mc.failReason) or "failed"
        end
    end

    local hudStatus = (wc and wc.getHudStatus and wc:getHudStatus()) or {}
    local bs = (mc and mc.battleStats) or {}
    local isEndless = (hudStatus.isEndless == true) or (wc ~= nil and wc.endlessConfig ~= nil)
    local totalWaves = tonumber(hudStatus.totalWaves) or (wc and tonumber(wc.totalWaves)) or 0
    local spawnedWaves = math.max(
        tonumber(hudStatus.spawnedWavesCount) or (wc and tonumber(wc.spawnedWavesCount)) or 0,
        tonumber(bs.wavesSpawned) or 0
    )
    local activeRaiders = tonumber(hudStatus.activeRaiderCount) or 0
    local wavesCleared = math.max(0, spawnedWaves - ((activeRaiders > 0) and 1 or 0))
    if resolvedOutcome == "victory" and totalWaves > 0 and activeRaiders == 0
        and (tonumber(hudStatus.pendingWavesCount) or 0) == 0 then
        wavesCleared = math.max(wavesCleared, totalWaves)
    end

    local elapsedSeconds = tonumber(bs.elapsedSeconds) or 0
    if wc and tonumber(wc.missionElapsed) and wc.missionElapsed > elapsedSeconds then
        elapsedSeconds = wc.missionElapsed
    end
    if elapsedSeconds <= 0 and st and tonumber(st.gameTime) then
        elapsedSeconds = st.gameTime
    end

    local lordProfile, closingQuote = resolveLordProfileAndQuote(
        resolvedOutcome,
        missionDef,
        freebuildRaidConfig,
        mc,
        wc,
        dc
    )

    local title = (resolvedOutcome == "victory") and strings.victoryTitle or strings.defeatTitle
    local subtitle = resolveSubtitle(resolvedOutcome, resolvedReason, strings)

    return {
        outcome = resolvedOutcome,
        reason = resolvedReason,
        title = title,
        subtitle = subtitle,
        missionName = missionName,
        missionTitle = (missionDef and missionDef.name) or nil,
        track = track,
        missionIndex = missionIndex,
        nextMissionName = nextMissionName,
        mapId = mapId,
        chunksWide = chunksWide,
        chunksHigh = chunksHigh,
        freebuildRaidConfig = freebuildRaidConfig,
        lordProfile = lordProfile,
        closingQuote = closingQuote,
        stats = {
            wavesCleared = wavesCleared,
            totalWaves = totalWaves,
            isEndless = isEndless,
            raidersSlain = tonumber(bs.raidersSlain) or 0,
            troopsLost = tonumber(bs.troopsLost) or 0,
            structuresLost = tonumber(bs.structuresLost) or 0,
            wallsBreached = tonumber(bs.wallsBreached) or 0,
            treasuryGold = math.floor((st and tonumber(st.gold)) or 0),
            popularity = math.floor((st and tonumber(st.popularity)) or 50),
            elapsedSeconds = elapsedSeconds,
        },
    }
end

local function openSummary(outcome, reason, missionNameArg, opts)
    if _G.LedgerOverlay and _G.LedgerOverlay.setVisible then
        _G.LedgerOverlay.setVisible(false)
    end
    BattleSummaryOverlay.summary = BattleSummaryOverlay.buildSummarySnapshot(
        outcome,
        reason,
        missionNameArg,
        opts
    )
    BattleSummaryOverlay.visible = true
    _G.paused = true
    BattleSummaryOverlay.refreshLayout()
    return BattleSummaryOverlay.summary
end

---Subscribes to OnMissionCompleted and OnMissionFailed on the global event bus.
function BattleSummaryOverlay.subscribe()
    if BattleSummaryOverlay.subscribed or not _G.bus or not _G.bus.on then
        return
    end
    local onWin = _G.bus.on(Events.OnMissionCompleted, function(missionName)
        local mc = _G.MissionController
        if mc and mc.battleStats and mc.battleStats.continuedSandbox == true then
            return
        end
        if BattleSummaryOverlay.visible
            and BattleSummaryOverlay.summary
            and BattleSummaryOverlay.summary.outcome == "victory" then
            return
        end
        local hasGoals = mc and type(mc.goals) == "table" and next(mc.goals) ~= nil
        local winReason = (mc and mc.winOnAllWavesCleared and not hasGoals)
            and "waves_cleared"
            or "objectives_complete"
        openSummary("victory", winReason, missionName)
    end)

    local onFail = _G.bus.on(Events.OnMissionFailed, function(reason)
        local mc = _G.MissionController
        if mc and mc.youWin == true then
            return
        end
        if BattleSummaryOverlay.visible
            and BattleSummaryOverlay.summary
            and BattleSummaryOverlay.summary.outcome == "defeat" then
            return
        end
        openSummary("defeat", reason)
    end)

    BattleSummaryOverlay.eventHandles = {
        { Events.OnMissionCompleted, onWin },
        { Events.OnMissionFailed, onFail },
    }
    BattleSummaryOverlay.subscribed = true
end

---Unsubscribes BattleSummaryOverlay listeners from the global event bus.
function BattleSummaryOverlay.unsubscribe()
    if not BattleSummaryOverlay.subscribed then
        return
    end
    if _G.bus and _G.bus.off then
        for _, entry in ipairs(BattleSummaryOverlay.eventHandles) do
            if entry[2] then
                _G.bus.off(entry[1], entry[2])
            end
        end
    end
    BattleSummaryOverlay.eventHandles = {}
    BattleSummaryOverlay.subscribed = false
end

local function buildActionDescriptors(summary, strings)
    local list = {}
    if summary.outcome == "victory" then
        if summary.nextMissionName ~= nil then
            list[#list + 1] = {
                id = "next_mission",
                label = strings.nextMissionButton,
                style = "primary",
            }
        end
        list[#list + 1] = {
            id = "keep_playing",
            label = strings.keepPlayingButton,
            style = "secondary",
        }
    end
    list[#list + 1] = {
        id = "retry",
        label = strings.retryButton,
        style = (summary.outcome == "defeat") and "primary" or "neutral",
    }
    list[#list + 1] = {
        id = "load_save",
        label = strings.loadSaveButton,
        style = "neutral",
    }
    list[#list + 1] = {
        id = "main_menu",
        label = strings.mainMenuButton,
        style = "neutral",
    }
    return list
end

local function buildStatRows(summary, strings)
    local stats = summary.stats or {}
    local wavesVal
    if stats.isEndless then
        wavesVal = tostring(stats.wavesCleared or 0)
    else
        wavesVal = string.format("%d / %d", stats.wavesCleared or 0, stats.totalWaves or 0)
    end
    return {
        { label = strings.wavesClearedLabel, value = wavesVal },
        { label = strings.raidersSlainLabel, value = tostring(stats.raidersSlain or 0) },
        { label = strings.troopsLostLabel, value = tostring(stats.troopsLost or 0) },
        { label = strings.structuresLostLabel, value = tostring(stats.structuresLost or 0) },
        { label = strings.wallsBreachedLabel, value = tostring(stats.wallsBreached or 0) },
        { label = strings.treasuryGoldLabel, value = tostring(stats.treasuryGold or 0) },
        { label = strings.popularityLabel, value = tostring(stats.popularity or 50) .. "%" },
        { label = strings.timeElapsedLabel, value = formatMMSS(stats.elapsedSeconds or 0) },
    }
end

---Computes deterministic modal coordinates, stat cells, and button hitboxes without calling love.graphics.
---@param screenW? number
---@param screenH? number
---@param summaryOverride? table
---@param visibleOverride? boolean
---@return table
function BattleSummaryOverlay.computeLayout(screenW, screenH, summaryOverride, visibleOverride)
    local sw = tonumber(screenW) or 1280
    local sh = tonumber(screenH) or 720
    local summary = summaryOverride or BattleSummaryOverlay.summary
    local isVisible = (visibleOverride ~= nil) and (visibleOverride == true) or (BattleSummaryOverlay.visible == true)

    if not isVisible or type(summary) ~= "table" then
        return {
            visible = false,
            screenW = sw,
            screenH = sh,
            backdropRect = nil,
            modalBounds = nil,
            bannerRect = nil,
            bannerDrawRect = nil,
            titlePos = nil,
            subtitlePos = nil,
            lordStripRect = nil,
            portraitRect = nil,
            lordNamePos = nil,
            quoteRect = nil,
            gridRect = nil,
            statCells = {},
            dividerY = nil,
            buttons = {},
            buttonsById = {},
            hitboxes = {},
            summary = summary,
        }
    end

    local strings = getStrings()
    local modalW = BattleSummaryOverlay.MODAL_WIDTH
    local modalH = BattleSummaryOverlay.MODAL_HEIGHT
    local x = math.floor((sw - modalW) * 0.5)
    local y = math.floor((sh - modalH) * 0.5)
    local padX = 30
    local innerW = modalW - padX * 2

    local bannerRect = {
        x = x + padX,
        y = y + 14,
        w = BattleSummaryOverlay.BANNER_MAX_W,
        h = BattleSummaryOverlay.BANNER_MAX_H,
    }
    local bannerPath = (summary.outcome == "victory")
        and BattleSummaryOverlay.VICTORY_BANNER_PATH
        or BattleSummaryOverlay.DEFEAT_BANNER_PATH
    local bannerImg = RenderUtils.loadImageSafe(bannerPath)
    local rawW = bannerImg and bannerImg:getWidth() or 512
    local rawH = bannerImg and bannerImg:getHeight() or 160
    local bannerScale = math.min(bannerRect.w / math.max(1, rawW), bannerRect.h / math.max(1, rawH))
    local drawW = rawW * bannerScale
    local drawH = rawH * bannerScale
    local bannerDrawRect = {
        x = bannerRect.x + math.floor((bannerRect.w - drawW) * 0.5),
        y = bannerRect.y + math.floor((bannerRect.h - drawH) * 0.5),
        w = drawW,
        h = drawH,
        scale = bannerScale,
        imagePath = bannerPath,
    }
    local titlePos = { x = bannerRect.x, y = bannerDrawRect.y + math.floor(drawH * 0.24), w = bannerRect.w }
    local subtitlePos = { x = bannerRect.x, y = bannerDrawRect.y + math.floor(drawH * 0.55), w = bannerRect.w }

    local cy = bannerRect.y + bannerRect.h + 8
    local lordStripRect = nil
    local portraitRect = nil
    local lordNamePos = nil
    local quoteRect = nil

    if summary.lordProfile ~= nil then
        local stripH = BattleSummaryOverlay.LORD_STRIP_HEIGHT
        local pSize = BattleSummaryOverlay.PORTRAIT_SIZE
        lordStripRect = { x = x + padX, y = cy, w = innerW, h = stripH }
        portraitRect = {
            x = lordStripRect.x + 8,
            y = lordStripRect.y + math.floor((stripH - pSize) * 0.5),
            w = pSize,
            h = pSize,
        }
        local textX = portraitRect.x + pSize + 14
        local textW = (lordStripRect.x + lordStripRect.w - 10) - textX
        lordNamePos = { x = textX, y = lordStripRect.y + 10, w = textW }
        quoteRect = { x = textX, y = lordStripRect.y + 32, w = textW, h = stripH - 36 }
        cy = cy + stripH + 12
    else
        cy = cy + 16
    end

    local statItems = buildStatRows(summary, strings)
    local colGap = 12
    local rowGap = 6
    local cellW = math.floor((innerW - colGap) * 0.5)
    local cellH = 34
    local gridStartY = cy
    local statCells = {}
    for idx, item in ipairs(statItems) do
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        statCells[#statCells + 1] = {
            x = x + padX + col * (cellW + colGap),
            y = gridStartY + row * (cellH + rowGap),
            w = cellW,
            h = cellH,
            label = item.label,
            value = item.value,
        }
    end
    local numRows = math.ceil(#statItems / 2)
    local gridH = numRows * cellH + math.max(0, numRows - 1) * rowGap
    local gridRect = { x = x + padX, y = gridStartY, w = innerW, h = gridH }

    local dividerY = y + modalH - 72
    local descriptors = buildActionDescriptors(summary, strings)
    local gap = 8
    local btnH = 38
    local btnY = y + modalH - 56
    local btnW = math.min(156, math.floor((innerW - gap * math.max(0, #descriptors - 1)) / math.max(1, #descriptors)))
    local totalRowW = #descriptors * btnW + math.max(0, #descriptors - 1) * gap
    local startX = x + math.floor((modalW - totalRowW) * 0.5)

    local buttons = {}
    local buttonsById = {}
    local hitboxes = {}
    for idx, desc in ipairs(descriptors) do
        local bx = startX + (idx - 1) * (btnW + gap)
        local btn = {
            id = desc.id,
            label = desc.label,
            style = desc.style,
            x = bx,
            y = btnY,
            w = btnW,
            h = btnH,
        }
        buttons[#buttons + 1] = btn
        buttonsById[desc.id] = btn
        hitboxes[#hitboxes + 1] = {
            x = bx,
            y = btnY,
            w = btnW,
            h = btnH,
            action = { type = "button", id = desc.id },
        }
    end

    return {
        visible = true,
        screenW = sw,
        screenH = sh,
        backdropRect = { x = 0, y = 0, w = sw, h = sh },
        modalBounds = { x = x, y = y, w = modalW, h = modalH },
        bannerRect = bannerRect,
        bannerDrawRect = bannerDrawRect,
        titlePos = titlePos,
        subtitlePos = subtitlePos,
        lordStripRect = lordStripRect,
        portraitRect = portraitRect,
        lordNamePos = lordNamePos,
        quoteRect = quoteRect,
        gridRect = gridRect,
        statCells = statCells,
        dividerY = dividerY,
        buttons = buttons,
        buttonsById = buttonsById,
        hitboxes = hitboxes,
        summary = summary,
    }
end

---Computes and caches modal bounds and interactive hitboxes.
---@param screenW? number
---@param screenH? number
---@return table
function BattleSummaryOverlay.refreshLayout(screenW, screenH)
    local sw = screenW or (love and love.graphics and love.graphics.getWidth and love.graphics.getWidth()) or 1280
    local sh = screenH or (love and love.graphics and love.graphics.getHeight and love.graphics.getHeight()) or 720
    local layout = BattleSummaryOverlay.computeLayout(sw, sh)
    BattleSummaryOverlay.lastLayout = layout
    BattleSummaryOverlay.modalBounds = layout.modalBounds
    BattleSummaryOverlay.hitboxes = layout.hitboxes
    return layout
end

local function switchToMissionOrSkirmish(missionName, mapId, chunksWide, chunksHigh, raidConfig, opts)
    local w = tonumber(chunksWide) or 8
    local h = tonumber(chunksHigh) or 8
    BattleSummaryOverlay.reset()
    _G.loaded = false
    _G.paused = false
    if _G.playSpeech then
        _G.playSpeech("General_Loading")
    end
    if _G.state and _G.state.destroy then
        _G.state:destroy()
    end

    _G.chunksWide = w
    _G.chunksHigh = h
    local StateClass = (opts and opts.stateClass) or require("objects.State")
    _G.state = StateClass:new()
    if _G.state then
        _G.state.missionNr = missionName
        _G.state.initialized = false
        _G.state.freebuildRaidConfig = copyRaidConfig(raidConfig)
    end

    local loveframes = (opts and opts.loveframes) or require("libraries.loveframes")
    if loveframes and loveframes.SetState then
        loveframes.SetState()
    end

    local Gamestate = (opts and opts.gamestate) or require("libraries.gamestate")
    local gameState = (opts and opts.gameState) or require("states.game")
    if Gamestate and Gamestate.switch then
        Gamestate.switch(gameState, mapId or "map_Fernhaven", w, h)
    end
end

---Executes a Battle Summary modal action ("next_mission", "keep_playing", "retry", "load_save", "main_menu").
---@param actionId string
---@param opts? table
---@return boolean
function BattleSummaryOverlay.triggerAction(actionId, opts)
    local summary = BattleSummaryOverlay.summary
    if type(summary) ~= "table" then
        return false
    end

    if actionId == "next_mission" then
        if summary.outcome ~= "victory" or not summary.nextMissionName then
            return false
        end
        local nextMission = summary.nextMissionName
        local nextDef = loadMissionModuleSafe(nextMission)
        local mapId, chunksW, chunksH = resolveMapLocation(nextMission, nextDef, nil)
        switchToMissionOrSkirmish(nextMission, mapId, chunksW, chunksH, nil, opts)
        return true
    elseif actionId == "keep_playing" then
        if summary.outcome ~= "victory" then
            return false
        end
        local mc = (opts and opts.missionController) or _G.MissionController
        if mc then
            mc.battleStats = mc.battleStats or {}
            mc.battleStats.continuedSandbox = true
        end
        BattleSummaryOverlay.visible = false
        BattleSummaryOverlay.hitboxes = {}
        BattleSummaryOverlay.modalBounds = nil
        BattleSummaryOverlay.lastLayout = nil
        local ac = (opts and opts.ambienceController) or _G.AmbienceController
        if ac and ac.dismissEndBanner then
            ac:dismissEndBanner()
        end
        _G.paused = false
        return true
    elseif actionId == "retry" then
        switchToMissionOrSkirmish(
            summary.missionName,
            summary.mapId,
            summary.chunksWide,
            summary.chunksHigh,
            summary.freebuildRaidConfig,
            opts
        )
        return true
    elseif actionId == "load_save" then
        BattleSummaryOverlay.visible = false
        BattleSummaryOverlay.hitboxes = {}
        BattleSummaryOverlay.modalBounds = nil
        BattleSummaryOverlay.lastLayout = nil
        local ac = (opts and opts.ambienceController) or _G.AmbienceController
        if ac and ac.dismissEndBanner then
            ac:dismissEndBanner()
        end
        _G.paused = true
        local loveframes = (opts and opts.loveframes) or require("libraries.loveframes")
        local states = (opts and opts.states) or require("states.ui.states")
        local SaveManager = (opts and opts.saveManager) or require("objects.Controllers.SaveManager")
        if loveframes and loveframes.SetState and states and states.STATE_MAIN_MENU_LOAD_SAVE then
            loveframes.SetState(states.STATE_MAIN_MENU_LOAD_SAVE)
        end
        if SaveManager and SaveManager.updateInterface then
            SaveManager:updateInterface(true)
        end
        return true
    elseif actionId == "main_menu" then
        BattleSummaryOverlay.reset()
        _G.paused = false
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        local Gamestate = (opts and opts.gamestate) or require("libraries.gamestate")
        local menuState = (opts and opts.menuState) or require("states.start_menu")
        if Gamestate and Gamestate.switch then
            Gamestate.switch(menuState)
        end
        return true
    end

    return false
end

---Handles mouse clicks while the Battle Summary modal is visible, consuming all input.
---@param x number
---@param y number
---@param button number
---@param opts? table
---@return boolean
function BattleSummaryOverlay.mousepressed(x, y, button, opts)
    if not BattleSummaryOverlay.isVisible() then
        return false
    end
    if not BattleSummaryOverlay.modalBounds then
        BattleSummaryOverlay.refreshLayout()
    end
    if button == 1 then
        for _, hb in ipairs(BattleSummaryOverlay.hitboxes) do
            if pointInRect(x, y, hb) and hb.action and hb.action.id then
                BattleSummaryOverlay.triggerAction(hb.action.id, opts)
                return true
            end
        end
    end
    return true
end

---Handles keypresses while the Battle Summary modal is visible.
---@param key string
---@param event? string
---@param opts? table
---@return boolean
function BattleSummaryOverlay.keypressed(key, event, opts)
    if not BattleSummaryOverlay.isVisible() then
        return false
    end
    if event == EVENT.Escape or key == "escape" then
        local summary = BattleSummaryOverlay.summary
        if summary and summary.outcome == "victory" then
            BattleSummaryOverlay.triggerAction("keep_playing", opts)
        end
        return true
    end
    return true
end

local function drawButton(btn)
    if btn.style == "primary" then
        love.graphics.setColor(0.32, 0.23, 0.10, 0.96)
    elseif btn.style == "secondary" then
        love.graphics.setColor(0.16, 0.26, 0.18, 0.95)
    else
        love.graphics.setColor(0.18, 0.15, 0.12, 0.95)
    end
    love.graphics.rectangle("fill", btn.x, btn.y, btn.w, btn.h, 5, 5)

    if btn.style == "primary" then
        love.graphics.setColor(0.92, 0.76, 0.36, 0.98)
    elseif btn.style == "secondary" then
        love.graphics.setColor(0.46, 0.78, 0.46, 0.92)
    else
        love.graphics.setColor(0.68, 0.56, 0.34, 0.85)
    end
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", btn.x, btn.y, btn.w, btn.h, 5, 5)

    local font = love.graphics.getFont and love.graphics.getFont() or nil
    local fontH = (font and font.getHeight) and font:getHeight() or 14
    love.graphics.setColor(0.98, 0.94, 0.84, 1)
    love.graphics.printf(btn.label, btn.x + 2, btn.y + math.floor((btn.h - fontH) * 0.5), btn.w - 4, "center")
end

---Draws the Battle Summary modal overlay in active LÖVE sessions.
function BattleSummaryOverlay.draw()
    if _G.testMode or not BattleSummaryOverlay.isVisible() or not love or not love.graphics then
        return
    end
    local layout = BattleSummaryOverlay.refreshLayout()
    if not layout.visible or not layout.summary then
        return
    end

    local summary = layout.summary
    local mb = layout.modalBounds
    local br = layout.bannerDrawRect
    local isVictory = summary.outcome == "victory"

    love.graphics.push("all")
    love.graphics.setColor(0.03, 0.03, 0.03, 0.68)
    love.graphics.rectangle("fill", 0, 0, layout.screenW, layout.screenH)

    love.graphics.setColor(0.09, 0.08, 0.06, 0.96)
    love.graphics.rectangle("fill", mb.x, mb.y, mb.w, mb.h, 8, 8)
    if isVictory then
        love.graphics.setColor(0.84, 0.68, 0.32, 0.98)
    else
        love.graphics.setColor(0.76, 0.24, 0.24, 0.98)
    end
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", mb.x, mb.y, mb.w, mb.h, 8, 8)
    love.graphics.setColor(0.78, 0.66, 0.40, 0.35)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", mb.x + 4, mb.y + 4, mb.w - 8, mb.h - 8, 6, 6)

    local bannerImg = br and RenderUtils.loadImageSafe(br.imagePath) or nil
    if bannerImg and br then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(bannerImg, br.x, br.y, 0, br.scale, br.scale)
    elseif layout.bannerRect then
        local fb = layout.bannerRect
        if isVictory then
            love.graphics.setColor(0.14, 0.26, 0.48, 0.95)
        else
            love.graphics.setColor(0.38, 0.12, 0.14, 0.95)
        end
        love.graphics.rectangle("fill", fb.x, fb.y, fb.w, fb.h, 6, 6)
    end

    if layout.titlePos then
        love.graphics.setColor(0.98, 0.90, 0.64, 1)
        love.graphics.printf(summary.title, layout.titlePos.x, layout.titlePos.y, layout.titlePos.w, "center")
    end
    if layout.subtitlePos then
        love.graphics.setColor(0.96, 0.93, 0.88, 1)
        love.graphics.printf(summary.subtitle, layout.subtitlePos.x, layout.subtitlePos.y, layout.subtitlePos.w, "center")
    end

    if layout.lordStripRect and summary.lordProfile then
        local sr = layout.lordStripRect
        local pr = layout.portraitRect
        local prof = summary.lordProfile
        local lc = prof.color or { 0.8, 0.2, 0.2, 1 }

        love.graphics.setColor(0.13, 0.11, 0.09, 0.92)
        love.graphics.rectangle("fill", sr.x, sr.y, sr.w, sr.h, 5, 5)
        love.graphics.setColor(lc[1], lc[2], lc[3], 0.85)
        love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", sr.x, sr.y, sr.w, sr.h, 5, 5)

        if pr then
            local pImg = RenderUtils.loadImageSafe(prof.portrait)
            if pImg then
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(
                    pImg,
                    pr.x,
                    pr.y,
                    0,
                    pr.w / math.max(1, pImg:getWidth()),
                    pr.h / math.max(1, pImg:getHeight())
                )
            else
                love.graphics.setColor(lc[1] * 0.6, lc[2] * 0.6, lc[3] * 0.6, 0.95)
                love.graphics.rectangle("fill", pr.x, pr.y, pr.w, pr.h, 4, 4)
            end
            love.graphics.setColor(lc[1], lc[2], lc[3], 0.98)
            love.graphics.setLineWidth(1.5)
            love.graphics.rectangle("line", pr.x, pr.y, pr.w, pr.h, 4, 4)
        end

        if layout.lordNamePos then
            local tc = prof.textColor or { 0.96, 0.88, 0.66, 1 }
            love.graphics.setColor(tc[1], tc[2], tc[3], 1)
            love.graphics.printf(
                prof.name .. " — " .. (prof.title or ""),
                layout.lordNamePos.x,
                layout.lordNamePos.y,
                layout.lordNamePos.w,
                "left"
            )
        end
        if layout.quoteRect and summary.closingQuote then
            love.graphics.setColor(0.92, 0.89, 0.82, 0.95)
            love.graphics.printf(
                "\"" .. summary.closingQuote .. "\"",
                layout.quoteRect.x,
                layout.quoteRect.y,
                layout.quoteRect.w,
                "left"
            )
        end
    end

    for _, cell in ipairs(layout.statCells) do
        love.graphics.setColor(0.14, 0.12, 0.10, 0.88)
        love.graphics.rectangle("fill", cell.x, cell.y, cell.w, cell.h, 4, 4)
        love.graphics.setColor(0.56, 0.46, 0.28, 0.55)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", cell.x, cell.y, cell.w, cell.h, 4, 4)

        love.graphics.setColor(0.84, 0.78, 0.64, 1)
        love.graphics.printf(cell.label, cell.x + 10, cell.y + 9, cell.w - 86, "left")
        love.graphics.setColor(0.98, 0.94, 0.82, 1)
        love.graphics.printf(cell.value, cell.x + 10, cell.y + 9, cell.w - 20, "right")
    end

    if layout.dividerY then
        love.graphics.setColor(0.76, 0.62, 0.36, 0.38)
        love.graphics.setLineWidth(1)
        love.graphics.line(mb.x + 24, layout.dividerY, mb.x + mb.w - 24, layout.dividerY)
    end

    for _, btn in ipairs(layout.buttons) do
        drawButton(btn)
    end
    love.graphics.pop()
end

return BattleSummaryOverlay
