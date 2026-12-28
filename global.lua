---@diagnostic disable: duplicate-set-field
local config = require("config_file")

math.randomseed(os.time())
math.random()
math.random()
math.random()
_G.OPTIONS = {
    MASTER_VOLUME = config.sound.master / 100,
    SFX_VOLUME = config.sound.effects / 100,
    SPEECH_VOLUME = config.sound.speech / 100,
    MUSIC_VOLUME = config.sound.music / 100
}

_G.version = "0.6.1"
_G.classes = {}
_G.anim = require("libraries.anim8")
_G.class = require("libraries.middleclass").class
_G.inspect = require("libraries.inspect")
_G.PROF_CAPTURE = false
_G.prof = require("libraries.jprof")
if _G.PROF_CAPTURE then
    _G.prof.connect()
end
_G.bus = require("libraries.eventbus")
-- Whether the game is currently paused
_G.paused = false
_G.MAX_FPS = 120
_G.CURRENT_PLAYLIST_INDEX = 0
_G.CURRENT_MUSIC = nil
_G.CURRENT_MUSIC_MOOD = nil
_G.speedModifier = 1
_G.quadOffset = {}
_G.quadAtlas = {}
_G.quadMeta = {}
_G.soldiers = 0
_G.USE_NEW_TERRAIN_RENDERER = (config.video == nil) or (config.video.useNewTerrainRenderer ~= false)

local sentryDsn = os.getenv("STONE_KINGDOMS_SENTRY_DSN") or (config.general and config.general.sentryDsn)
if type(sentryDsn) == "string" and #sentryDsn > 0 then
    local raven = require "libraries.raven"
    _G.rvn = raven.new {
        sender = require("libraries.raven.senders.luasocket").new {
            dsn = sentryDsn,
        },
    }
else
    _G.rvn = nil
end

function _G.reverse(t)
    local n = #t
    local i = 1
    while i < n do
        t[i], t[n] = t[n], t[i]
        i = i + 1
        n = n - 1
    end
    return t
end

function _G.getClassByName(className)
    return _G.classes[className]
end

function _G.getQuadAtlasTag(quad)
    if quad and _G.quadAtlas then
        return _G.quadAtlas[quad] or "legacy"
    end
    return "legacy"
end

function _G.getAtlasImageForQuad(quad)
    if _G.getQuadAtlasTag(quad) == "quaternius" then
        return _G.quaterniusAtlas or _G.objectAtlas
    end
    return _G.objectAtlas
end

function _G.getChunkMesh(cx, cy, atlasTag)
    if not _G.state then
        return nil
    end
    local meshTable = (atlasTag == "quaternius") and _G.state.quaterniusMesh or _G.state.objectMesh
    return meshTable and meshTable[cx] and meshTable[cx][cy] or nil
end

local function resolveBuildingQuad(quadString, quadSource)
    if type(quadSource) == "table" then
        if quadSource[quadString] then
            return quadSource[quadString]
        end
        if type(quadSource.quads) == "table" and quadSource.quads[quadString] then
            return quadSource.quads[quadString]
        end
    end
    if type(quadString) == "table" or type(quadString) == "userdata" then
        return quadString
    end
    local tileQuads = require("objects.object_quads")
    if tileQuads and tileQuads[quadString] then
        return tileQuads[quadString]
    end
    local okQ, qRegistry = pcall(require, "objects.quaternius_quads")
    if okQ and type(qRegistry) == "table" and type(qRegistry.quads) == "table" and qRegistry.quads[quadString] then
        return qRegistry.quads[quadString]
    end
    return nil
end

local function tagStripQuad(stripQuad, atlasTag, sourceMeta, stripIndex, stripWidth, stripHeight)
    if atlasTag == "legacy" then
        return
    end
    _G.quadAtlas[stripQuad] = atlasTag
    if sourceMeta then
        local info = {}
        for k, v in pairs(sourceMeta) do
            info[k] = v
        end
        info.atlas = atlasTag
        info.isStrip = true
        info.parentKey = sourceMeta.key
        info.stripIndex = stripIndex
        info.width = stripWidth
        info.height = stripHeight
        _G.quadMeta[stripQuad] = info
    end
end

function _G.indexBuildingQuads(quadString, trimLast, lastWidthOffset, quadSource)
    trimLast = trimLast or lastWidthOffset or false
    lastWidthOffset = lastWidthOffset or 0
    if trimLast and lastWidthOffset == 0 then
        lastWidthOffset = 8
    end
    -- NOTE: Probably wont work for non-square buildings
    local resultArray = {}
    local quad = resolveBuildingQuad(quadString, quadSource)
    local x, y, w, h = quad:getViewport()
    local texW, texH
    if quad.getTextureDimensions then
        texW, texH = quad:getTextureDimensions()
    end
    if not texW or not texH or texW <= 0 or texH <= 0 then
        texW, texH = _G.imageW, _G.imageH
    end
    local atlasTag = _G.getQuadAtlasTag(quad)
    local sourceMeta = _G.quadMeta and _G.quadMeta[quad]
    local totalTilesWide = math.ceil((w - lastWidthOffset) / _G.tileWidth)
    local middleCount = 0
    for i = 1, totalTilesWide - 1 do
        local stripW = _G.tileWidth / 2
        local stripQuad = love.graphics.newQuad(x + 16 * (i - 1), y, stripW, h, texW, texH)
        tagStripQuad(stripQuad, atlasTag, sourceMeta, #resultArray + 1, stripW, h)
        resultArray[#resultArray + 1] = stripQuad
        middleCount = i
    end
    local centerW = (trimLast and totalTilesWide == 1) and w or _G.tileWidth
    local centerQuad = love.graphics.newQuad(x + 16 * (middleCount), y, centerW, h, texW, texH)
    tagStripQuad(centerQuad, atlasTag, sourceMeta, #resultArray + 1, centerW, h)
    resultArray[#resultArray + 1] = centerQuad
    for i = middleCount + 2, middleCount + totalTilesWide do
        local stripW = _G.tileWidth / 2
        if trimLast and i == middleCount + totalTilesWide then
            stripW = _G.tileWidth / 2 - lastWidthOffset
        end
        local stripQuad = love.graphics.newQuad(x + 16 * (i), y, stripW, h, texW, texH)
        tagStripQuad(stripQuad, atlasTag, sourceMeta, #resultArray + 1, stripW, h)
        resultArray[#resultArray + 1] = stripQuad
    end

    return totalTilesWide - 1, resultArray
end

function _G.indexQuads(string, endIndex, startIndex, reverse)
    local tileQuads = require("objects.object_quads")
    startIndex = startIndex or 1
    local tempArray = {}
    for i = startIndex, endIndex do
        tempArray[#tempArray + 1] = tileQuads[string .. " (" .. tostring(i) .. ")"]
    end
    if reverse then
        for i = endIndex - 1, startIndex, -1 do
            tempArray[#tempArray + 1] = tileQuads[string .. " (" .. tostring(i) .. ")"]
        end
    end
    return tempArray
end

--- Return the first array with the elements of the second array concatenated onto it
function _G.addOther(arrayToExtend, arrayToAdd)
    for i = 1, #arrayToAdd do
        arrayToExtend[#arrayToExtend + 1] = arrayToAdd[i]
    end
    return arrayToExtend
end

function _G.addReverse(tempArray)
    local endAmount = #tempArray
    for i = endAmount, 2, -1 do
        tempArray[#tempArray + 1] = tempArray[i]
    end
    return tempArray
end

--- Repeat the content of a table timesToRepeat times and add it to the same table
--- @param arrayToRepeat table A table representing an array indexed from 1
--- @param timesToRepeat number Number of times the content of the array should be multiplied, and added the same table
--- @return table arrayToRepeat The same table that was passed in but with repeated contents
function _G.addRepeat(arrayToRepeat, timesToRepeat)
    local initalArraySize = #arrayToRepeat
    for _ = 1, timesToRepeat do
        for i = 1, initalArraySize do
            arrayToRepeat[#arrayToRepeat + 1] = arrayToRepeat[i]
        end
    end
    return arrayToRepeat
end

function _G.newAutotable(dim)
    local MT = {}
    for i = 1, dim do
        MT[i] = {
            __index = function(t, k)
                if i < dim then
                    t[k] = setmetatable({}, MT[i + 1])
                    return t[k]
                end
            end
        }
    end

    return setmetatable({}, MT[1])
end

----Tiles
function _G.getFreeVertexFromTile(cx, cy, object, atlasTag)
    if atlasTag == "quaternius" then
        local keeper = _G.state and _G.state.quaterniusVertexKeeper
            and _G.state.quaterniusVertexKeeper[cx] and _G.state.quaterniusVertexKeeper[cx][cy]
        if not keeper then
            return false
        end
        return keeper:allocate(object)
    end
    return _G.state.vertexKeeper[cx][cy]:allocate(object)
end

function _G.getChevronVertexRight(cx, cy, localX, localY)
    return 1 --TODO: not supported yet
end

_G.SAVEGAME_DIR = "saves"
_G.tileWidth = 32
_G.tileHeight = 16
_G.chunkWidth = 64
_G.chunkHeight = 64
-- UI
_G.TOOLTIP_DELAY = 0.1
-- Whether the game has loaded into the map
_G.loaded = false
----Chunks
_G.xchunk = 0
_G.ychunk = 0
_G.chunksWide = 8
_G.chunksHigh = 8
_G.currentChunkX = 0
_G.currentChunkY = 0
_G.CenterX = 0
_G.CenterY = 0
----Offset
_G.IsoX = 0
_G.IsoY = -1400
----View
_G.scrollSpeed = 700
_G.windowWidth, _G.windowHeight = love.window.getMode()
----Mouse
_G.mx = 0
_G.my = 0
_G.LocalX = 0
_G.LocalY = 0
----Version, title and window information
local _
_G.ScreenWidth, _G.ScreenHeight, _ = love.window.getMode()
----Pathfinding data structures
_G.channel = {}
_G.channel.request = love.thread.getChannel("request")
_G.channel.receive = love.thread.getChannel("receive")
_G.channel.mapUpdate = love.thread.getChannel("mapUpdate1")
_G.channel2 = {}
_G.channel2.mapUpdate = love.thread.getChannel("mapUpdate2")
_G.offsetX, _G.offsetY = 0, 0

function _G.string.startsWith(str, start)
    return str:sub(1, #start) == start
end

function _G.string.endsWith(str, ending)
    return ending == "" or str:sub(- #ending) == ending
end

local MAX_CLONED_SOURCES_PER_SFX = 8
local activeClonedSfx = setmetatable({}, { __mode = "k" })
local activeSfxSources = setmetatable({}, { __mode = "k" })
local activeSpeechSources = setmetatable({}, { __mode = "k" })

local function acquireClonedSfxSource(baseSfx)
    local pool = activeClonedSfx[baseSfx]
    if not pool then
        pool = {}
        activeClonedSfx[baseSfx] = pool
    end
    local writeIdx = 1
    local reusable = nil
    for i = 1, #pool do
        local src = pool[i]
        if src then
            local ok, playing = pcall(src.isPlaying, src)
            if ok and playing then
                pool[writeIdx] = src
                writeIdx = writeIdx + 1
            elseif not reusable then
                reusable = src
            end
        end
    end
    for i = writeIdx, #pool do
        pool[i] = nil
    end
    if reusable then
        pool[#pool + 1] = reusable
        return reusable
    end
    if #pool >= MAX_CLONED_SOURCES_PER_SFX then
        return nil
    end
    local cloned = baseSfx:clone()
    pool[#pool + 1] = cloned
    return cloned
end
_G.MAX_CLONED_SOURCES_PER_SFX = MAX_CLONED_SOURCES_PER_SFX
_G.acquireClonedSfxSource = acquireClonedSfxSource

--- Play a sound from the origin of an object.
--- @param obj table
--- @param sfx table
--- @param disallowMultipleSources? boolean Allow multiple effects to play simultaneously
function _G.playSfx(obj, sfx, disallowMultipleSources, pitchNum)
    if not sfx then
        return
    end
    if type(sfx) == "table" and not sfx.getVolumeLimits then
        if #sfx == 0 then
            return
        end
        sfx = sfx[math.random(#sfx)]
    end
    if not sfx or not sfx.getVolumeLimits then
        return
    end
    local _, volumeLimit = sfx:getVolumeLimits()
    if not disallowMultipleSources then
        sfx = acquireClonedSfxSource(sfx)
        if not sfx then
            return
        end
    end
    sfx:setVolume((_G.OPTIONS.SFX_VOLUME * volumeLimit) * _G.OPTIONS.MASTER_VOLUME)
    sfx:setRelative(false)
    sfx:setPosition((obj.x + (obj.cx - obj.cy) * _G.chunkWidth * _G.tileWidth * 0.5) / 100,
        (obj.y + (obj.cx + obj.cy) * _G.chunkHeight * _G.tileHeight * 0.5) / 100, 4.1)
    sfx:setPitch(pitchNum or (1 + love.math.random(-10, 10) / 100))
    activeSfxSources[sfx] = volumeLimit
    sfx:play()
end

--- Play a sound through UI
--- @param sfx table
--- @param pitchNum? number
--- @param disallowMultipleSources? boolean Forbid multiple effect so play simultaneously
function _G.playInterfaceSfx(sfx, pitchNum, disallowMultipleSources)
    if not sfx then
        return
    end
    if type(sfx) == "table" and not sfx.getVolumeLimits then
        if #sfx == 0 then
            return
        end
        sfx = sfx[math.random(#sfx)]
    end
    if not sfx or not sfx.getVolumeLimits then
        return
    end
    local _, volumeLimit = sfx:getVolumeLimits()
    if not disallowMultipleSources then
        sfx = acquireClonedSfxSource(sfx)
        if not sfx then
            return
        end
    end
    sfx:setVolume((_G.OPTIONS.SFX_VOLUME * volumeLimit) * _G.OPTIONS.MASTER_VOLUME)
    sfx:setPitch(pitchNum or (1 + love.math.random(-10, 10) / 100))
    if not sfx:isRelative() then
        sfx:setRelative(true)
    end
    activeSfxSources[sfx] = volumeLimit
    sfx:play()
end

function _G.playSpeech(speech)
    local speechFx = require("sounds.speech")
    local sfx = speechFx[speech]
    if not sfx then
        return false
    end
    local _, volumeLimit = sfx:getVolumeLimits()
    sfx:setVolume((_G.OPTIONS.SPEECH_VOLUME * volumeLimit) * _G.OPTIONS.MASTER_VOLUME)
    activeSpeechSources[sfx] = volumeLimit
    sfx:play()
    return true
end

local function rescaleTrackedSources(tracked, channelVolume, masterVolume)
    local stale = nil
    for src, volumeLimit in pairs(tracked) do
        local ok, playing = pcall(src.isPlaying, src)
        if ok and playing then
            local limit = volumeLimit
            if type(limit) ~= "number" and src.getVolumeLimits then
                local okLim, _, maxLim = pcall(src.getVolumeLimits, src)
                limit = (okLim and type(maxLim) == "number") and maxLim or 1
            end
            if src.setVolume then
                pcall(src.setVolume, src, (channelVolume * (limit or 1)) * masterVolume)
            end
        else
            stale = stale or {}
            stale[#stale + 1] = src
        end
    end
    if stale then
        for i = 1, #stale do
            tracked[stale[i]] = nil
        end
    end
end

function _G.registerActiveSfx(source, volumeLimit)
    if not source then
        return
    end
    if type(volumeLimit) ~= "number" and source.getVolumeLimits then
        local ok, _, maxLim = pcall(source.getVolumeLimits, source)
        volumeLimit = (ok and type(maxLim) == "number") and maxLim or 1
    end
    activeSfxSources[source] = volumeLimit or 1
end

function _G.rescaleActiveAudio(category)
    local opts = _G.OPTIONS or {}
    local master = opts.MASTER_VOLUME or 1
    local updateAll = (category == nil or category == "all" or category == "master")

    if updateAll or category == "music" then
        local musicTarget = (opts.MUSIC_VOLUME or 1) * master
        if _G.CURRENT_MUSIC and _G.CURRENT_MUSIC.isPlaying then
            local ok, playing = pcall(_G.CURRENT_MUSIC.isPlaying, _G.CURRENT_MUSIC)
            if ok and playing and _G.CURRENT_MUSIC.setVolume then
                pcall(_G.CURRENT_MUSIC.setVolume, _G.CURRENT_MUSIC, musicTarget)
            end
        end
        if _G.rescaleMusicPlaylist then
            pcall(_G.rescaleMusicPlaylist, musicTarget)
        end
    end

    if updateAll or category == "sfx" then
        local sfxVol = opts.SFX_VOLUME or 1
        rescaleTrackedSources(activeSfxSources, sfxVol, master)
        for _, pool in pairs(activeClonedSfx) do
            for i = 1, #pool do
                local src = pool[i]
                if src and activeSfxSources[src] == nil then
                    local ok, playing = pcall(src.isPlaying, src)
                    if ok and playing then
                        local limit = 1
                        if src.getVolumeLimits then
                            local okLim, _, maxLim = pcall(src.getVolumeLimits, src)
                            if okLim and type(maxLim) == "number" then
                                limit = maxLim
                            end
                        end
                        activeSfxSources[src] = limit
                        if src.setVolume then
                            pcall(src.setVolume, src, (sfxVol * limit) * master)
                        end
                    end
                end
            end
        end
    end

    if updateAll or category == "speech" then
        local speechVol = opts.SPEECH_VOLUME or 1
        rescaleTrackedSources(activeSpeechSources, speechVol, master)
    end
end

function _G.clampFrameDt(rawDt, maxDt, fallbackDt)
    local cap = maxDt or 0.5
    local fallback = fallbackDt or 0.016
    if type(rawDt) ~= "number" or rawDt ~= rawDt or rawDt < 0 then
        return 0
    end
    if rawDt > cap then
        return fallback
    end
    return rawDt
end

function _G.manualGc(timeBudget, safetynetMegabytes, disableOtherwise)
    local startTime = love.timer.getTime()
    local budget = timeBudget or 0
    while budget > 0 and love.timer.getTime() - startTime < budget do
        collectgarbage("step", 1)
    end
    -- safety net
    local ceiling = safetynetMegabytes or 256
    if collectgarbage("count") / 1024 > ceiling then
        collectgarbage("collect")
    end
    -- Only pause GC when explicitly requested; otherwise keep incremental GC active
    if disableOtherwise then
        collectgarbage("stop")
    else
        collectgarbage("restart")
    end
end

function _G.getTerrainVertex(cx, cy, localX, localY)
    return _G.state.tileKeeper[cx][cy]:getTerrainVert(localX, localY)
end

function _G.freeTerrainVertex(vertId, cx, cy)
    return _G.state.tileKeeper[cx][cy]:free(vertId)
end

function _G.getChevronVertexLeft(cx, cy, localX, localY)
    return _G.state.cliffKeeper[cx][cy]:getTerrainVert(localX, localY)
end

function _G.freeChevronVertexLeft(vertId, cx, cy)
    return _G.state.cliffKeeper[cx][cy]:free(vertId)
end

function _G.freeVertexFromTile(cx, cy, vertId, atlasTag)
    if not vertId then return end
    if atlasTag == "quaternius" then
        local qMesh = _G.state and _G.state.quaterniusMesh
            and _G.state.quaterniusMesh[cx] and _G.state.quaterniusMesh[cx][cy]
        if qMesh then
            qMesh:setVertex(vertId)
        end
        local qKeeper = _G.state and _G.state.quaterniusVertexKeeper
            and _G.state.quaterniusVertexKeeper[cx] and _G.state.quaterniusVertexKeeper[cx][cy]
        if qKeeper then
            qKeeper:free(vertId)
        end
        return
    end
    _G.state.tileKeeper[cx][cy]:free(vertId)
    _G.state.cliffKeeper[cx][cy]:free(vertId)
    _G.state.objectMesh[cx][cy]:setVertex(vertId)
    _G.state.vertexKeeper[cx][cy]:free(vertId)
end

function _G.getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
    local activeState = (_G.gameContext and _G.gameContext:getState()) or _G.state
    if not activeState or not activeState.Terrain then
        return nil, nil
    end
    return activeState.Terrain:getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
end

function _G.terrainSetTileAt(gx, gy, biome, from, force)
    local activeState = (_G.gameContext and _G.gameContext:getState()) or _G.state
    if not activeState or not activeState.Terrain then
        return nil
    end
    return activeState.Terrain:terrainSetTileAt(gx, gy, biome, from, force)
end
