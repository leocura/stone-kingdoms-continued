local bitser = require("libraries.bitser")
local Map = require("objects.Map")
local SaveManager = require("objects.Controllers.SaveManager")
local RESOURCES = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")

local function buildDefaultCounts(enumTable)
    local out = {}
    for _, v in pairs(enumTable) do
        out[v] = 0
    end
    return out
end

local function mergeCountDefaults(enumTable, saved)
    local out = buildDefaultCounts(enumTable)
    if type(saved) == "table" then
        for k, v in pairs(saved) do
            if type(v) == "number" and v == v then
                out[k] = v
            elseif out[k] == nil and v ~= nil then
                out[k] = v
            end
        end
    end
    return out
end
local warningTooltip = require("states.ui.warning_tooltip")
local TileKeeper = require("objects.Controllers.TileKeeper")
local CompactArray = require("libraries.compact_array")
local CombatSpatialIndex = require("objects.CombatSpatialIndex")

---@class State
---@field new fun():State
---@field map Map
---@overload fun():State
local State = _G.class("State")
function State:initialize()
    if _G.state and _G.state ~= self then
        _G.state:cleanupPathfindingThreads()
    end
    self:cleanupPathfindingThreads()
    self.tier = 1
    self.map = Map:new()
    love.thread.getChannel("pathfindingReady1"):clear()
    love.thread.getChannel("pathfindingReady2"):clear()
    self.thread = love.thread.newThread("libraries/pathfinding_thread.lua")
    self.thread:start("1", self.map:getMapWidthInTiles())
    self.thread2 = love.thread.newThread("libraries/pathfinding_thread.lua")
    self.thread2:start("2", self.map:getMapHeightInTiles())
    self.initialized = false
    self.savename = SaveManager:getNextFreeName()
    self.newGame = true
    self.objectBatch = newAutotable(2)
    self.quaterniusBatch = newAutotable(2)
    self.serializedObjectIds = {}
    self.projectiles = {}
    self.deserializedObjectIds = {}
    self.topLeftChunkX = 0
    self.topLeftChunkY = 0
    self.bottomRightChunkX = 0
    self.bottomRightChunkY = 0
    self.object = newAutotable(4)
    self.objectMesh = newAutotable(2)
    self.quaterniusMesh = newAutotable(2)
    self.objectMeshVertIdMap = newAutotable(3)
    self.verticesPerTile = 6
    self.chunkObjects = newAutotable(3)
    self.scaleX = 0.7
    self.viewXview = -100
    self.viewYview = 2000
    self.popularity = 50
    self.gold = 1000
    self.population = 0
    self.maxPopulation = 5
    self.activeEntities = {}
    self.combatants = {}
    self.combatSpatialIndex = CombatSpatialIndex:new(16)
    self.lazyReferences = {}
    self.postitiveBuildings = 0
    self.gameTime = 0 --Represents how long a game running in game time (not real time)
    self.missionNr = nil
    self.mapId = nil
    self.freebuildRaidConfig = nil
    self.resources = buildDefaultCounts(RESOURCES)
    self.food = buildDefaultCounts(FOOD)
    self.notFullStockpiles = buildDefaultCounts(RESOURCES)
    self.notFullFoods = buildDefaultCounts(FOOD)
    self.notFullArmoury = buildDefaultCounts(WEAPON)
    self.weapons = buildDefaultCounts(WEAPON)
    self.wheatSeasonCounter = 0
    self.wheatGrowingSeason = false
    self.hopsSeasonCounter = 0
    self.hopsGrowingSeason = false
    self.keepX = 0
    self.keepY = 0

    self.vertexKeeper = {}
    self.quaterniusVertexKeeper = {}
    self.tileKeeper = {}
    self.cliffKeeper = {}
    for i = 0, _G.chunksWide - 1 do
        self.vertexKeeper[i] = {}
        self.quaterniusVertexKeeper[i] = {}
        self.tileKeeper[i] = {}
        self.cliffKeeper[i] = {}
        for o = 0, _G.chunksHigh - 1 do
            self.vertexKeeper[i][o] = CompactArray:new(i, o)
            self.quaterniusVertexKeeper[i][o] = CompactArray:new(i, o, "quaterniusMesh")
            self.tileKeeper[i][o] = TileKeeper:new(i, o, self.vertexKeeper[i][o])
            self.cliffKeeper[i][o] = TileKeeper:new(i, o, self.vertexKeeper[i][o])
        end
    end

    self:allocateMeshes()
    local Terrain = require("terrain.terrain")
    self.Terrain = Terrain:new(self)
    function _G.getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
        return self.Terrain:getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
    end

    function _G.terrainSetTileAt(gx, gy, biome, from, force)
        return self.Terrain:terrainSetTileAt(gx, gy, biome, from, force)
    end

    if _G.DiplomacyController and _G.DiplomacyController.subscribe then
        _G.DiplomacyController:subscribe()
    end

    self:updateKeepUpgradeButton()
end

function State:registerCombatant(unit)
    if not unit then
        return
    end
    self.combatants = self.combatants or {}
    table.insert(self.combatants, unit)
    if self.combatSpatialIndex then
        self.combatSpatialIndex:insert(unit)
    end
end

function State:unregisterCombatant(unit)
    if not unit then
        return
    end
    if self.combatSpatialIndex then
        self.combatSpatialIndex:remove(unit)
    end
    if self.combatants then
        for i = #self.combatants, 1, -1 do
            if self.combatants[i] == unit then
                table.remove(self.combatants, i)
            end
        end
    end
end

function State:updateCombatantPosition(unit)
    if unit and self.combatSpatialIndex and self.combatSpatialIndex:contains(unit) then
        self.combatSpatialIndex:update(unit)
    end
end

function State:cleanupPathfindingThreads()
    if not self.thread and not self.thread2 then
        return
    end
    local thread1, thread2 = self.thread, self.thread2
    self.thread = nil
    self.thread2 = nil
    if _G.channel and _G.channel.mapUpdate then
        _G.channel.mapUpdate:clear()
        _G.channel.mapUpdate:push("final")
    end
    if _G.channel2 and _G.channel2.mapUpdate then
        _G.channel2.mapUpdate:clear()
        _G.channel2.mapUpdate:push("final")
    end
    if _G.channel and _G.channel.request then
        _G.channel.request:clear()
        if _G.channel.receive then
            _G.channel.receive:clear()
        end
        -- send two messages to make sure both threads get a stop message
        _G.channel.request:push({ stop = true })
        _G.channel.request:push({ stop = true })
    end
    if thread1 and thread1:isRunning() then
        thread1:wait()
    end
    if _G.channel and _G.channel.request then
        _G.channel.request:push({ stop = true })
    end
    if thread2 and thread2:isRunning() then
        thread2:wait()
    end
    if _G.channel and _G.channel.request then
        _G.channel.request:clear()
    end
    if _G.channel and _G.channel.receive then
        _G.channel.receive:clear()
    end
    love.thread.getChannel("pathfindingReady1"):clear()
    love.thread.getChannel("pathfindingReady2"):clear()
end

---@private
function State:updateKeepUpgradeButton()
    _G.updateKeepUpgradeButton(self.tier)
end

function State:destroy()
    self:cleanupPathfindingThreads()
    _G.BrushController:initialize()
    _G.BuildController:initialize()
    _G.BuildingManager:initialize()
    _G.Commander:initialize()
    _G.DestructionController:initialize()
    _G.DebugView:initialize()
    local RationController = require("objects.Controllers.RationController")
    RationController:initialize()
    _G.AleController:initialize()
    _G.HerdController:initialize()
    _G.ReligionController:initialize()
    _G.TaxController:initialize()
    _G.TimeController:initialize()
    if _G.WaveController then
        _G.WaveController:initialize()
    end
    local arrowCtrl = _G.ArrowController
    if not arrowCtrl then
        local okAc, modAc = pcall(require, "objects.Controllers.ArrowController")
        arrowCtrl = okAc and modAc or nil
    end
    if arrowCtrl and arrowCtrl.clear then
        arrowCtrl:clear()
    end
    local okWc, WallController = pcall(require, "objects.Controllers.WallController")
    if okWc and WallController and WallController.clear then
        WallController:clear()
    end
    local highlightView = _G.HighlightView
    if not highlightView then
        local okHv, modHv = pcall(require, "objects.Controllers.HighlightView")
        highlightView = okHv and modHv or nil
    end
    if highlightView and highlightView.clear then
        highlightView:clear()
    end
    if _G.DefenseController and _G.DefenseController.clear then
        _G.DefenseController:clear()
    end
    if _G.BannerController and _G.BannerController.clear then
        _G.BannerController:clear()
    end
    if _G.DiplomacyController and _G.DiplomacyController.clear then
        _G.DiplomacyController:clear()
    end
    if _G.AmbienceController and _G.AmbienceController.clear then
        _G.AmbienceController:clear()
    end
    local okTp, TerrainPipeline = pcall(require, "terrain.TerrainPipeline")
    if okTp and TerrainPipeline and TerrainPipeline.clear then
        TerrainPipeline:clear()
    end
    if _G.ScribeController and _G.ScribeController.clear then
        _G.ScribeController:clear()
    end
    if _G.BattleSummaryOverlay then
        if _G.BattleSummaryOverlay.reset then
            _G.BattleSummaryOverlay.reset()
        end
        if _G.BattleSummaryOverlay.unsubscribe then
            _G.BattleSummaryOverlay.unsubscribe()
        end
    end
    self.missionNr = nil
    self.mapId = nil
    self.freebuildRaidConfig = nil
    self.combatants = {}
    if self.combatSpatialIndex and self.combatSpatialIndex.clear then
        self.combatSpatialIndex:clear()
    end
    _G.MissionStart = false
    _G.paused = false
    _G.speedModifier = 1
    if _G.SleepController and _G.SleepController.disable then
        _G.SleepController:disable()
    end
    _G.MissionController:initialize()
    _G.PopularityController:initialize()
    _G.ScribeController:initialize()
    _G.JobController:initialize()
    _G.stockpile:initialize()  --stockpileController
    _G.foodpile:initialize()   -- foodController
    _G.weaponpile:initialize() --WeaponController
    if _G.LedgerController and _G.LedgerController.initialize then
        _G.LedgerController:initialize()
    end
    local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
    local FeudalLevyController = require("objects.Economy.FeudalLevyController")
    local AgronomySystem = require("objects.Economy.AgronomySystem")
    local VariantRegistry = require("objects.Economy.VariantRegistry")
    local PreservationChains = require("objects.Economy.PreservationChains")
    local ExtendedChains = require("objects.Economy.ExtendedChains")
    VariantRegistry.reset(true)
    PreservationChains.registerEnabledVariants()
    ExtendedChains.registerEnabledVariants()
    FiefTradeNetwork.reset()
    FeudalLevyController.reset()
    AgronomySystem.reset(self.biome or (self.map and self.map.biome) or "grasslands")
    if _G.finder and _G.finder.invalidateCache then
        _G.finder:invalidateCache()
    end

    self.vertexKeeper = {}
    self.quaterniusVertexKeeper = {}
    self.tileKeeper = {}
    self.cliffKeeper = {}
    for i = 0, _G.chunksWide - 1 do
        self.vertexKeeper[i] = {}
        self.quaterniusVertexKeeper[i] = {}
        self.tileKeeper[i] = {}
        self.cliffKeeper[i] = {}
        for o = 0, _G.chunksHigh - 1 do
            self.vertexKeeper[i][o] = CompactArray:new(i, o)
            self.quaterniusVertexKeeper[i][o] = CompactArray:new(i, o, "quaterniusMesh")
            self.tileKeeper[i][o] = TileKeeper:new(i, o, self.vertexKeeper[i][o])
            self.cliffKeeper[i][o] = TileKeeper:new(i, o, self.vertexKeeper[i][o])
        end
    end
    collectgarbage()
end

function State:bindQuaterniusAtlas(atlas)
    if not atlas or not self.quaterniusBatch then
        return
    end
    for cx = 0, _G.chunksWide - 1 do
        local col = self.quaterniusBatch[cx]
        if col then
            for cy = 0, _G.chunksHigh - 1 do
                local batch = col[cy]
                if batch and batch.setTexture then
                    batch:setTexture(atlas)
                end
            end
        end
    end
end

function State:allocateMeshes()
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            self:allocateMesh(cx, cy)
        end
    end
end

---@private
function State:allocateMesh(cx, cy)
    local chunkX = cx
    local chunkY = cy
    local treeverts = {
        { 0, 0, 0, 0, 1.0, 1.0, 1.0, 1.0, 1.0 },
        { 1, 0, 1, 0, 1.0, 1.0, 1.0, 1.0, 1.0 },
        { 0, 1, 0, 1, 1.0, 1.0, 1.0, 1.0, 1.0 },
        { 1, 1, 1, 1, 1.0, 1.0, 1.0, 1.0, 1.0 }
    }
    if self.objectBatch[chunkX][chunkY] == nil then
        self.objectBatch[chunkX][chunkY] = love.graphics.newMesh(treeverts, "strip", "static")
    end
    local instancemesh = love.graphics.newMesh({ { "InstancePosition", "float", 3 }, { "UVOffset", "float", 2 },
            { "ImageDim",         "float", 2 }, { "ImageShade", "float", 1 },
            { "Scale", "float", 2 }, { "Pallete", "float", 1 } },
        _G.chunkWidth * _G.chunkHeight * self.verticesPerTile + 1000, nil, "dynamic")
    self.objectMesh[chunkX][chunkY] = instancemesh
    self.objectBatch[chunkX][chunkY]:setTexture(objectAtlas)
    self.objectBatch[chunkX][chunkY]:attachAttribute("InstancePosition", instancemesh, "perinstance")
    self.objectBatch[chunkX][chunkY]:attachAttribute("UVOffset", instancemesh, "perinstance")
    self.objectBatch[chunkX][chunkY]:attachAttribute("ImageDim", instancemesh, "perinstance")
    self.objectBatch[chunkX][chunkY]:attachAttribute("ImageShade", instancemesh, "perinstance")
    self.objectBatch[chunkX][chunkY]:attachAttribute("Scale", instancemesh, "perinstance")
    self.objectBatch[chunkX][chunkY]:attachAttribute("Pallete", instancemesh, "perinstance")

    local instanceFormat = {
        { "InstancePosition", "float", 3 },
        { "UVOffset",         "float", 2 },
        { "ImageDim",         "float", 2 },
        { "ImageShade",       "float", 1 },
        { "Scale",            "float", 2 },
        { "Pallete",          "float", 1 },
    }
    if self.quaterniusBatch[chunkX][chunkY] == nil then
        self.quaterniusBatch[chunkX][chunkY] = love.graphics.newMesh(treeverts, "strip", "static")
    end
    local qMesh = love.graphics.newMesh(instanceFormat,
        _G.chunkWidth * _G.chunkHeight * 2 + 256, nil, "dynamic")
    self.quaterniusMesh[chunkX][chunkY] = qMesh
    if _G.quaterniusAtlas then
        self.quaterniusBatch[chunkX][chunkY]:setTexture(_G.quaterniusAtlas)
    end
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("InstancePosition", qMesh, "perinstance")
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("UVOffset", qMesh, "perinstance")
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("ImageDim", qMesh, "perinstance")
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("ImageShade", qMesh, "perinstance")
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("Scale", qMesh, "perinstance")
    self.quaterniusBatch[chunkX][chunkY]:attachAttribute("Pallete", qMesh, "perinstance")
end

function State:save()
    return self:serialize()
end

function State:serializeObject(obj)
    if obj and obj._ref then
        -- already serialized
        return obj
    end
    if not self.serializedObjectIds[obj.id] then
        self.serializedObjectIds[obj.id] = obj:serialize()
        if not self.serializedObjectIds[obj.id] then
            error("Serialized object has no data!")
        end
    end

    return {
        _ref = obj.id,
        info = tostring(obj)
    }
end

function State:dereferenceObject(refObj)
    local ref = refObj._ref
    if not ref and refObj.className then
        -- Probably the object itself
        ref = refObj.id
    end
    -- Check if object has been deserialized already
    if self.deserializedObjectIds[ref] then
        return self.deserializedObjectIds[ref]
    end
    -- Find the object and deserialize it
    if self.rawObjectIds[ref] then
        local obj = self.rawObjectIds[ref]
        if obj and obj.className then
            local object = _G.getClassByName(obj.className)
            if object then
                local ret = object:deserialize(obj)
                self.deserializedObjectCount = self.deserializedObjectCount + 1
                self.deserDebug[obj.className] = (self.deserDebug[obj.className] or 0) + 1
                self.deserializedObjectIds[ref] = ret
                return ret
            end
        end
    end
    error("Did you miss to add the Alias in the Object class exclusion list?\n" ..
        "Couldn't dereference object:" .. tostring(self.rawObjectIds[ref]) .. " with ref obj:" ..
        tostring(_G.inspect(refObj)))
end

---Is used to dereference where there's a chance of circular dependency
function State:lazyDereferenceObject(refObj, target, targetKey, callback)
    self.lazyReferences[#self.lazyReferences + 1] = { refObj, target, targetKey, callback }
end

---@private
function State:processLazyReferences()
    for _, v in ipairs(self.lazyReferences) do
        local refObj, target, targetKey, callback = v[1], v[2], v[3], v[4]
        target[targetKey] = self:dereferenceObject(refObj)
        if callback then callback(target) end
    end
    self.lazyReferences = {}
end

function State:serializeChunkObjects()
    local chunkData = {}
    for cx = 0, _G.chunksWide - 1 do
        chunkData[cx] = {}
        for cy = 0, _G.chunksHigh - 1 do
            chunkData[cx][cy] = {}
            local data = chunkData[cx][cy]
            if self.chunkObjects[cx][cy] then
                for _, obj in pairs(self.chunkObjects[cx][cy]) do
                    if self.serializedObjectIds[obj.id] then
                        data[#data + 1] = self.serializedObjectIds[obj.id]
                    else
                        data[#data + 1] = obj:serialize()
                        self.serializedObjectIds[obj.id] = data[#data]
                    end
                end
            end
        end
    end
    return chunkData
end

function State:deserializeChunkObjects(loadData)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            local data = loadData[cx] and loadData[cx][cy]
            if data then
                for _, obj in pairs(data) do
                    if obj and obj.className then
                        local new = self:dereferenceObject(obj)
                        self.chunkObjects[new.cx][new.cy][new] = new
                    end
                end
            end
        end
    end
    return self.chunkObjects
end

function State:serializeActiveEntities()
    local data = {}
    for _, obj in ipairs(self.activeEntities) do
        data[#data + 1] = self:serializeObject(obj)
    end
    return data
end

function State:deserializeActiveEntities(data)
    self.activeEntities = {}
    for _, obj in ipairs(data) do
        self.activeEntities[#self.activeEntities + 1] = self:dereferenceObject(obj)
    end
    return self.activeEntities
end

function State:deserializeObjects(data)
    for cx = 0, _G.chunksWide - 1 do
        for cy = 0, _G.chunksHigh - 1 do
            for i = 0, _G.chunkWidth - 1 do
                for o = 0, _G.chunkHeight - 1 do
                    if data[cx][cy][i][o] then
                        for _, obj in pairs(data[cx][cy][i][o]) do
                            if obj and next(obj) then
                                _G.addObjectAt(cx, cy, i, o, self:dereferenceObject(obj))
                            end
                        end
                    end
                end
            end
        end
    end
    return self.object
end

function State:serializeObjects()
    local data = {}
    for cx = 0, _G.chunksWide - 1 do
        data[cx] = {}
        for cy = 0, _G.chunksHigh - 1 do
            data[cx][cy] = {}
            for i = 0, _G.chunkWidth - 1 do
                data[cx][cy][i] = {}
                for o = 0, _G.chunkHeight - 1 do
                    data[cx][cy][i][o] = {}
                    if self.object[cx][cy][i][o] then
                        for _, obj in pairs(self.object[cx][cy][i][o]) do
                            if self.serializedObjectIds[obj.id] then
                                data[cx][cy][i][o][#data[cx][cy][i][o] + 1] = self.serializedObjectIds[obj.id]
                            else
                                local serial = obj:serialize()
                                data[cx][cy][i][o][#data[cx][cy][i][o] + 1] = serial
                                self.serializedObjectIds[obj.id] = serial
                            end
                        end
                    end
                end
            end
        end
    end
    return data
end

function State:shadeBuildings()
    local BuildingManager = require("objects.Controllers.BuildingManager")
    for _, v in pairs(BuildingManager.buildings) do
        for _, sv in pairs(v) do
            sv:shadeWithAliases()
        end
    end
end

function State:serialize()
    local metadata = {
        name = self.savename,
        version = _G.version,
        dateCreated = self.dateCreated or os.date("%Y-%m-%d %X"),
        dateModified = os.date("%Y-%m-%d %X"),
        mapName = self.map.name,
        compressed = true,
        isMap = false,
        w = _G.chunksWide,
        h = _G.chunksHigh
    }
    local data = {}
    self.serializedObjectIds = {}
    data.tier = self.tier
    data.activeEntities = self:serializeActiveEntities()
    data.wheatSeasonCounter = self.wheatSeasonCounter
    data.wheatGrowingSeason = self.wheatGrowingSeason
    data.hopsSeasonCounter = self.hopsSeasonCounter
    data.hopsGrowingSeason = self.hopsGrowingSeason
    data.topLeftChunkX = self.topLeftChunkX
    data.topLeftChunkY = self.topLeftChunkY
    data.bottomRightChunkX = self.bottomRightChunkX
    data.bottomRightChunkY = self.bottomRightChunkY
    data.offsetX, data.offsetY = _G.offsetX, _G.offsetY
    -- if not _G.MAP_EDITOR then
    data.resources = self.resources
    data.food = self.food
    data.weapons = self.weapons
    data.notFullStockpiles = self.notFullStockpiles
    data.notFullFoods = self.notFullFoods
    data.notFullArmoury = self.notFullArmoury
    data.buildController = _G.BuildController:serialize()
    data.stockpileController = _G.stockpile:serialize()
    if not _G.BuildController.start then
        data.spawnPointX, data.spawnPointY = _G.spawnPointX, _G.spawnPointY
        data.campfire = _G.campfire:serialize()
    end
    data.foodController = _G.foodpile:serialize()
    data.weaponController = _G.weaponpile:serialize()
    data.jobController = _G.JobController:serialize()
    data.taxController = _G.TaxController:serialize()
    data.timeController = _G.TimeController:serialize()
    if _G.WaveController then
        data.waveController = _G.WaveController:serialize()
    end
    if _G.DiplomacyController and _G.DiplomacyController.serialize then
        data.diplomacyController = _G.DiplomacyController:serialize()
    end
    if _G.AmbienceController and _G.AmbienceController.serialize then
        data.ambienceController = _G.AmbienceController:serialize()
    end
    if _G.LedgerController and _G.LedgerController.serialize then
        data.ledgerController = _G.LedgerController:serialize()
    end
    if _G.AleController and _G.AleController.serialize then
        data.aleController = _G.AleController:serialize()
    end
    local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
    data.fiefTradeNetwork = FiefTradeNetwork.serialize()
    local FeudalLevyController = require("objects.Economy.FeudalLevyController")
    data.feudalLevies = FeudalLevyController.serialize()
    local AgronomySystem = require("objects.Economy.AgronomySystem")
    data.agronomySystem = AgronomySystem.serialize()
    data.buildingManager = _G.BuildingManager:serialize()
    local RationController = require("objects.Controllers.RationController")
    data.rationController = RationController:serialize()
    data.religionController = _G.ReligionController:serialize()
    data.herdController = _G.HerdController:serialize()
    data.popularityController = _G.PopularityController:serialize()
    data.missionNr = self.missionNr
    data.mapId = self.mapId
    if type(self.freebuildRaidConfig) == "table" then
        data.freebuildRaidConfig = {
            enabled = self.freebuildRaidConfig.enabled == true,
            lordMode = self.freebuildRaidConfig.lordMode,
            intensity = self.freebuildRaidConfig.intensity,
        }
    end
    if _G.MissionController and _G.MissionController.serialize then
        data.missionController = _G.MissionController:serialize()
    end
    if _G.SleepController and _G.SleepController.serialize then
        data.sleepController = _G.SleepController:serialize()
    end
    -- end
    data.verticesPerTile = self.verticesPerTile
    data.chunkObjects = self:serializeChunkObjects()
    data.object = self:serializeObjects()
    data.scaleX = self.scaleX
    data.viewXview = self.viewXview
    data.viewYview = self.viewYview
    data.serializedObjectIds = self.serializedObjectIds
    data.population = self.population
    data.maxPopulation = self.maxPopulation
    data.popularity = self.popularity
    data.gold = self.gold
    data.map = self.map:serialize()
    data.savename = self.savename
    data.postitiveBuildings = self.postitiveBuildings
    data.gameTime = self.gameTime
    return data, metadata
end

function State:load(filename, decompress, preloadedData)
    local load = preloadedData
    if type(load) ~= "table" then
        local target = filename
        if not love.filesystem.getInfo(target) then
            local lower = string.lower(filename)
            if love.filesystem.getInfo(lower) then
                target = lower
            end
        end
        local function isSafeMapGridCtype(ctypeName)
            local baseType, d1, d2 = ctypeName:match("^unsigned%s+(%a+)%s*%[(%d+)%]%[(%d+)%]$")
            if baseType ~= "char" and baseType ~= "short" then
                return false
            end
            local n1, n2 = tonumber(d1), tonumber(d2)
            return n1 ~= nil and n2 ~= nil and n1 >= 1 and n1 <= 4096 and n2 >= 1 and n2 <= 4096
        end
        if bitser.setFFITypeValidator then
            bitser.setFFITypeValidator(isSafeMapGridCtype)
        end
        local okLoad, loaded = pcall(bitser.loadLoveFile, target, decompress)
        if bitser.setFFITypeValidator then
            bitser.setFFITypeValidator(nil)
        end
        if not okLoad then
            error(loaded)
        end
        load = loaded
    end
    if not load then
        error("empty save file data")
    end
    self.savename = load.savename
    if type(self.savename) == "string" and string.lower(self.savename) == "map_fernhaven" then
        self.savename = SaveManager:getNextFreeName()
    end
    self:deserialize(load)
end

function State:deserialize(load)
    self.map:deserialize(load.map)
    self.deserializedObjectCount = 0
    self.deserDebug = {}
    self.deserializedObjectIds = {}
    self.rawObjectIds = load.serializedObjectIds
    self.wheatSeasonCounter = load.wheatSeasonCounter
    self.wheatGrowingSeason = load.wheatGrowingSeason
    self.hopsSeasonCounter = load.hopsSeasonCounter or 0
    self.hopsGrowingSeason = load.hopsGrowingSeason
    self.topLeftChunkX = load.topLeftChunkX
    self.topLeftChunkY = load.topLeftChunkY
    self.bottomRightChunkX = load.bottomRightChunkX
    self.bottomRightChunkY = load.bottomRightChunkY
    self.verticesPerTile = load.verticesPerTile
    self.maxPopulation = load.maxPopulation
    self.population = load.population
    self.tier = load.tier or 1
    self.gameTime = load.gameTime or 0
    if load.activeEntities then
        self:deserializeActiveEntities(load.activeEntities)
    end
    if not self.newGame then
        self.resources = mergeCountDefaults(RESOURCES, load.resources)
        self.food = mergeCountDefaults(FOOD, load.food)
        self.weapons = mergeCountDefaults(WEAPON, load.weapons)
        self.notFullStockpiles = mergeCountDefaults(RESOURCES, load.notFullStockpiles)
        self.notFullFoods = mergeCountDefaults(FOOD, load.notFullFoods)
        self.notFullArmoury = mergeCountDefaults(WEAPON, load.notFullArmoury)
        self.popularity = load.popularity
        self.gold = load.gold
        self.postitiveBuildings = load.postitiveBuildings
        _G.spawnPointX, _G.spawnPointY = load.spawnPointX, load.spawnPointY
        if load.campfire and load.campfire.className then
            local campfireClass = _G.getClassByName(load.campfire.className)
            if campfireClass then
                campfireClass:deserialize(load.campfire)
            else
                print("Campfire is not deserialized")
            end
        end
        _G.JobController:deserialize(load.jobController)
        _G.TaxController:deserialize(load.taxController)
        local RationController = require("objects.Controllers.RationController")
        RationController:deserialize(load.rationController)
        _G.PopularityController:deserialize(load.popularityController)
        _G.BuildController:deserialize(load.buildController)
        _G.BuildingManager:deserialize(load.buildingManager)
        _G.foodpile:deserialize(load.foodController)
        _G.TimeController:deserialize(load.timeController)
        _G.ReligionController:deserialize(load.religionController)
        _G.HerdController:deserialize(load.herdController)
        if load.weaponController then
            _G.weaponpile:deserialize(load.weaponController)
        end
        _G.stockpile:deserialize(load.stockpileController)
        warningTooltip:HideTooltip()
    end
    _G.offsetX, _G.offsetY = load.offsetX or 0, load.offsetY or 0
    self:deserializeChunkObjects(load.chunkObjects)
    self.object = self:deserializeObjects(load.object)
    self:processLazyReferences()
    if not self.newGame and _G.WaveController then
        _G.WaveController:deserialize(load.waveController)
    end
    if _G.DiplomacyController then
        if not self.newGame and _G.DiplomacyController.deserialize then
            _G.DiplomacyController:deserialize(load.diplomacyController)
        elseif _G.DiplomacyController.subscribe then
            _G.DiplomacyController:subscribe()
        end
    end
    if not self.newGame and _G.AmbienceController and _G.AmbienceController.deserialize then
        _G.AmbienceController:deserialize(load.ambienceController)
    end
    if not self.newGame and _G.LedgerController and _G.LedgerController.deserialize then
        _G.LedgerController:deserialize(load.ledgerController)
    end
    if _G.LedgerController and _G.LedgerController.recalculateCapacities then
        _G.LedgerController:recalculateCapacities()
    end
    if not self.newGame and _G.AleController and _G.AleController.deserialize then
        _G.AleController:deserialize(load.aleController)
    end
    self.missionNr = load.missionNr
    if not self.newGame and load.mapId ~= nil then
        self.mapId = load.mapId
    end
    if not self.newGame or (self.freebuildRaidConfig == nil and type(load.freebuildRaidConfig) == "table") then
        if type(load.freebuildRaidConfig) == "table" then
            self.freebuildRaidConfig = {
                enabled = load.freebuildRaidConfig.enabled == true,
                lordMode = load.freebuildRaidConfig.lordMode,
                intensity = load.freebuildRaidConfig.intensity,
            }
        elseif not self.newGame then
            self.freebuildRaidConfig = nil
        end
    end
    if not self.newGame and _G.MissionController and _G.MissionController.deserialize and load.missionController then
        _G.MissionController:deserialize(load.missionController)
    end
    if not self.newGame and _G.MissionController and _G.MissionController.youWin == true then
        _G.MissionController.battleStats = _G.MissionController.battleStats or {}
        _G.MissionController.battleStats.continuedSandbox = true
    end
    if _G.BattleSummaryOverlay then
        if _G.BattleSummaryOverlay.reset then
            _G.BattleSummaryOverlay.reset()
        end
        if not self.newGame and _G.BattleSummaryOverlay.subscribe then
            _G.BattleSummaryOverlay.subscribe()
        end
    end
    if not self.newGame and _G.SleepController and _G.SleepController.deserialize and load.sleepController then
        _G.SleepController:deserialize(load.sleepController)
    end
    local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
    local FeudalLevyController = require("objects.Economy.FeudalLevyController")
    local AgronomySystem = require("objects.Economy.AgronomySystem")
    if not self.newGame then
        FiefTradeNetwork.deserialize(load.fiefTradeNetwork)
        FeudalLevyController.deserialize(load.feudalLevies)
        AgronomySystem.deserialize(load.agronomySystem)
    else
        FiefTradeNetwork.reset()
        FeudalLevyController.reset()
        AgronomySystem.reset(load.biome or (self.map and self.map.biome) or "grasslands")
    end
    self.scaleX = load.scaleX
    self.viewXview = load.viewXview
    self.viewYview = load.viewYview
    self.map:forceRefresh()
    collectgarbage()
    _G.channel.mapUpdate:push("final")
    _G.channel2.mapUpdate:push("final")
    if _G.finder and _G.finder.invalidateCache then
        _G.finder:invalidateCache()
    end
    self:updateKeepUpgradeButton()
end

local console = require("libraries.console")
console.addCommand("addGold", function()
    if not _G.debugMode then
        print("Debug mode is disabled. Launch with --debug to use 'addGold'.")
        return
    end
    _G.state.gold = _G.state.gold + 10000
    local ActionBar = require("states.ui.ActionBar")
    ActionBar:updateGoldCount()
end, "Add 10000 gold.")

return State
