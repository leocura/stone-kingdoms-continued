local GameContext = _G.class("GameContext")

local function requireModule(path)
    return function()
        return require(path)
    end
end

local function requireNewInstance(path)
    return function()
        return require(path):new()
    end
end

local function methodCall(methodName)
    return function(instance)
        if type(instance) == "table" and type(instance[methodName]) == "function" then
            instance[methodName](instance)
        end
    end
end

local function loadBuildController(_, objectsModule, objectAtlas)
    local objectTable = objectsModule and objectsModule.object
        or (package.loaded["objects.objects"] and package.loaded["objects.objects"].object)
    local atlas = objectAtlas or _G.objectAtlas
    return love.filesystem.load("objects/Controllers/BuildController.lua")(objectTable, atlas)
end

local function resolveBiome(state, load)
    if type(load) == "table" and load.biome then
        return load.biome
    end
    if type(state) == "table" then
        return state.biome or (state.map and state.map.biome) or "grasslands"
    end
    return "grasslands"
end

-- Authoritative ordered controller manifest shared by game and test bootstrap paths.
-- Dependencies appear strictly before dependents (e.g. TaxController/RationController/
-- AleController/ReligionController precede PopularityController).
-- Session teardown (`resetSession`) runs in reverse order so dependents reset before dependencies.
GameContext.static.CONTROLLER_MANIFEST = {
    {
        key = "SaveManager",
        globalKey = "SaveManager",
        modulePath = "objects.Controllers.SaveManager",
        mode = "both",
        load = requireModule("objects.Controllers.SaveManager"),
    },
    {
        key = "KeybindManager",
        globalKey = "KeybindManager",
        modulePath = "objects.Controllers.KeybindManager",
        mode = "both",
        load = requireModule("objects.Controllers.KeybindManager"),
    },
    {
        key = "stockpile",
        globalKey = "stockpile",
        modulePath = "objects.Controllers.StockpileController",
        mode = "both",
        load = requireModule("objects.Controllers.StockpileController"),
        reset = methodCall("initialize"),
        saveKey = "stockpileController",
        savePhase = "preObjects",
    },
    {
        key = "foodpile",
        globalKey = "foodpile",
        modulePath = "objects.Controllers.FoodController",
        mode = "both",
        load = requireModule("objects.Controllers.FoodController"),
        reset = methodCall("initialize"),
        saveKey = "foodController",
        savePhase = "preObjects",
    },
    {
        key = "weaponpile",
        globalKey = "weaponpile",
        modulePath = "objects.Controllers.WeaponController",
        mode = "both",
        load = requireModule("objects.Controllers.WeaponController"),
        reset = methodCall("initialize"),
        saveKey = "weaponController",
        savePhase = "preObjects",
        deserializeOptional = true,
    },
    {
        key = "BrushController",
        globalKey = "BrushController",
        modulePath = "objects.Controllers.BrushController",
        mode = "both",
        load = requireModule("objects.Controllers.BrushController"),
        reset = methodCall("initialize"),
    },
    {
        key = "DestructionController",
        globalKey = "DestructionController",
        modulePath = "objects.Controllers.DestructionController",
        mode = "both",
        load = requireNewInstance("objects.Controllers.DestructionController"),
        reset = methodCall("initialize"),
    },
    {
        key = "SleepController",
        globalKey = "SleepController",
        modulePath = "objects.Controllers.SleepController",
        mode = "both",
        load = requireNewInstance("objects.Controllers.SleepController"),
        reset = methodCall("disable"),
        saveKey = "sleepController",
        savePhase = "postObjects",
        deserializeOptional = true,
    },
    {
        key = "RationController",
        globalKey = "RationController",
        modulePath = "objects.Controllers.RationController",
        mode = "both",
        load = requireModule("objects.Controllers.RationController"),
        reset = methodCall("initialize"),
        saveKey = "rationController",
        savePhase = "preObjects",
    },
    {
        key = "AleController",
        globalKey = "AleController",
        modulePath = "objects.Controllers.AleController",
        mode = "both",
        load = requireModule("objects.Controllers.AleController"),
        reset = methodCall("initialize"),
        saveKey = "aleController",
        savePhase = "postObjects",
    },
    {
        key = "LedgerController",
        globalKey = "LedgerController",
        modulePath = "objects.Controllers.LedgerController",
        mode = "both",
        load = requireModule("objects.Controllers.LedgerController"),
        reset = methodCall("initialize"),
        saveKey = "ledgerController",
        savePhase = "postObjects",
        onPostDeserialize = function(instance)
            if instance and instance.recalculateCapacities then
                instance:recalculateCapacities()
            end
        end,
    },
    {
        key = "LedgerOverlay",
        globalKey = "LedgerOverlay",
        modulePath = "states.ui.ledger.ledger_overlay",
        mode = "game",
        load = requireModule("states.ui.ledger.ledger_overlay"),
        reset = function(instance)
            if instance and instance.setVisible then
                instance.setVisible(false)
            end
        end,
    },
    {
        key = "SiegeHudOverlay",
        globalKey = "SiegeHudOverlay",
        modulePath = "states.ui.siege.siege_hud_overlay",
        mode = "game",
        load = requireModule("states.ui.siege.siege_hud_overlay"),
        postInit = function(instance)
            if instance and instance.reset then
                instance.reset()
            end
        end,
        reset = function(instance)
            if instance and instance.reset then
                instance.reset()
            end
        end,
    },
    {
        key = "BattleSummaryOverlay",
        globalKey = "BattleSummaryOverlay",
        modulePath = "states.ui.siege.battle_summary_overlay",
        mode = "game",
        load = requireModule("states.ui.siege.battle_summary_overlay"),
        postInit = function(instance)
            if instance and instance.reset then
                instance.reset()
            end
            if instance and instance.subscribe then
                instance.subscribe()
            end
        end,
        reset = function(instance)
            if instance and instance.reset then
                instance.reset()
            end
            if instance and instance.unsubscribe then
                instance.unsubscribe()
            end
        end,
        savePhase = "postObjects",
        onPostDeserialize = function(instance, state)
            if instance then
                if instance.reset then
                    instance.reset()
                end
                if state and not state.newGame and instance.subscribe then
                    instance.subscribe()
                end
            end
        end,
    },
    {
        key = "ReligionController",
        globalKey = "ReligionController",
        modulePath = "objects.Controllers.ReligionController",
        mode = "both",
        load = requireModule("objects.Controllers.ReligionController"),
        reset = methodCall("initialize"),
        saveKey = "religionController",
        savePhase = "preObjects",
    },
    {
        key = "HerdController",
        globalKey = "HerdController",
        modulePath = "objects.Controllers.HerdController",
        mode = "both",
        load = requireModule("objects.Controllers.HerdController"),
        reset = methodCall("initialize"),
        saveKey = "herdController",
        savePhase = "preObjects",
    },
    {
        key = "TaxController",
        globalKey = "TaxController",
        modulePath = "objects.Controllers.TaxController",
        mode = "both",
        load = requireModule("objects.Controllers.TaxController"),
        reset = methodCall("initialize"),
        saveKey = "taxController",
        savePhase = "preObjects",
    },
    {
        key = "TimeController",
        globalKey = "TimeController",
        modulePath = "objects.Controllers.TimeController",
        mode = "both",
        load = requireModule("objects.Controllers.TimeController"),
        reset = methodCall("initialize"),
        saveKey = "timeController",
        savePhase = "preObjects",
    },
    {
        key = "WaveController",
        globalKey = "WaveController",
        modulePath = "objects.Controllers.WaveController",
        mode = "both",
        load = requireModule("objects.Controllers.WaveController"),
        reset = methodCall("initialize"),
        saveKey = "waveController",
        savePhase = "postObjects",
    },
    {
        key = "MissionController",
        globalKey = "MissionController",
        modulePath = "objects.Controllers.MissionController",
        mode = "both",
        load = requireModule("objects.Controllers.MissionController"),
        reset = methodCall("initialize"),
        saveKey = "missionController",
        savePhase = "postObjects",
        deserializeOptional = true,
        onPostDeserialize = function(instance, state)
            if state and not state.newGame and instance and instance.youWin == true then
                instance.battleStats = instance.battleStats or {}
                instance.battleStats.continuedSandbox = true
            end
        end,
    },
    {
        key = "PopularityController",
        globalKey = "PopularityController",
        modulePath = "objects.Controllers.PopularityController",
        mode = "both",
        dependsOn = { "TaxController", "RationController", "AleController", "ReligionController" },
        load = requireModule("objects.Controllers.PopularityController"),
        reset = methodCall("initialize"),
        saveKey = "popularityController",
        savePhase = "preObjects",
    },
    {
        key = "ScribeController",
        globalKey = "ScribeController",
        modulePath = "objects.Controllers.ScribeController",
        mode = "both",
        load = requireModule("objects.Controllers.ScribeController"),
        reset = function(instance)
            if instance.clear then
                instance:clear()
            end
            if instance.initialize then
                instance:initialize()
            end
        end,
    },
    {
        key = "BuildController",
        globalKey = "BuildController",
        modulePath = "objects.Controllers.BuildController",
        mode = "both",
        load = loadBuildController,
        reset = methodCall("initialize"),
        saveKey = "buildController",
        savePhase = "preObjects",
    },
    {
        key = "WallController",
        globalKey = "WallController",
        modulePath = "objects.Controllers.WallController",
        mode = "both",
        load = requireModule("objects.Controllers.WallController"),
        reset = methodCall("clear"),
    },
    {
        key = "HighlightView",
        globalKey = "HighlightView",
        modulePath = "objects.Controllers.HighlightView",
        mode = "both",
        load = requireModule("objects.Controllers.HighlightView"),
        reset = methodCall("clear"),
    },
    {
        key = "JobController",
        globalKey = "JobController",
        modulePath = "objects.Controllers.JobController",
        mode = "both",
        load = requireModule("objects.Controllers.JobController"),
        reset = methodCall("initialize"),
        saveKey = "jobController",
        savePhase = "preObjects",
    },
    {
        key = "BuildingManager",
        globalKey = "BuildingManager",
        modulePath = "objects.Controllers.BuildingManager",
        mode = "both",
        load = requireModule("objects.Controllers.BuildingManager"),
        reset = methodCall("initialize"),
        saveKey = "buildingManager",
        savePhase = "preObjects",
    },
    {
        key = "Commander",
        globalKey = "Commander",
        modulePath = "objects.Controllers.Commander",
        mode = "both",
        load = requireModule("objects.Controllers.Commander"),
        reset = methodCall("initialize"),
    },
    {
        key = "ArrowController",
        globalKey = "ArrowController",
        modulePath = "objects.Controllers.ArrowController",
        mode = "game",
        load = requireModule("objects.Controllers.ArrowController"),
        reset = methodCall("clear"),
    },
    {
        key = "DefenseController",
        globalKey = "DefenseController",
        modulePath = "objects.Controllers.DefenseController",
        mode = "game",
        load = requireModule("objects.Controllers.DefenseController"),
        postInit = function(instance)
            if instance and instance.registerFireHook then
                instance:registerFireHook()
            end
        end,
        reset = methodCall("clear"),
    },
    {
        key = "BannerController",
        globalKey = "BannerController",
        modulePath = "objects.Controllers.BannerController",
        mode = "game",
        load = requireModule("objects.Controllers.BannerController"),
        reset = methodCall("clear"),
    },
    {
        key = "DiplomacyController",
        globalKey = "DiplomacyController",
        modulePath = "objects.Controllers.DiplomacyController",
        mode = "game",
        load = requireModule("objects.Controllers.DiplomacyController"),
        postInit = function(instance)
            if instance and instance.subscribe then
                instance:subscribe()
            end
        end,
        reset = methodCall("clear"),
        saveKey = "diplomacyController",
        savePhase = "postObjects",
        onPostDeserialize = function(instance, state)
            if state and state.newGame and instance and instance.subscribe then
                instance:subscribe()
            end
        end,
    },
    {
        key = "AmbienceController",
        globalKey = "AmbienceController",
        modulePath = "objects.Controllers.AmbienceController",
        mode = "game",
        load = requireModule("objects.Controllers.AmbienceController"),
        postInit = function(instance)
            if instance and instance.subscribe then
                instance:subscribe()
            end
        end,
        reset = methodCall("clear"),
        saveKey = "ambienceController",
        savePhase = "postObjects",
    },
    {
        key = "DebugView",
        globalKey = "DebugView",
        modulePath = "objects.Controllers.DebugView",
        mode = "both",
        load = requireModule("objects.Controllers.DebugView"),
        reset = methodCall("initialize"),
    },
    {
        key = "finder",
        globalKey = "finder",
        modulePath = "objects.Controllers.PathController",
        mode = "both",
        load = requireModule("objects.Controllers.PathController"),
        reset = methodCall("invalidateCache"),
    },
}

-- Session-scoped non-controller subsystems torn down on State:destroy() and
-- persisted/restored alongside State serialization.
GameContext.static.SESSION_SUBSYSTEM_HOOKS = {
    {
        name = "TerrainPipeline",
        reset = function()
            local ok, TerrainPipeline = pcall(require, "terrain.TerrainPipeline")
            if ok and TerrainPipeline and TerrainPipeline.clear then
                TerrainPipeline:clear()
            end
        end,
    },
    {
        name = "EconomyVariants",
        reset = function()
            local VariantRegistry = require("objects.Economy.VariantRegistry")
            local PreservationChains = require("objects.Economy.PreservationChains")
            local ExtendedChains = require("objects.Economy.ExtendedChains")
            VariantRegistry.reset(true)
            PreservationChains.registerEnabledVariants()
            ExtendedChains.registerEnabledVariants()
        end,
    },
    {
        name = "FiefTradeNetwork",
        reset = function()
            require("objects.Economy.FiefTradeNetwork").reset()
        end,
        serialize = function(data)
            data.fiefTradeNetwork = require("objects.Economy.FiefTradeNetwork").serialize()
        end,
        deserialize = function(load, state)
            local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
            if state and not state.newGame then
                FiefTradeNetwork.deserialize(load.fiefTradeNetwork)
            else
                FiefTradeNetwork.reset()
            end
        end,
    },
    {
        name = "FeudalLevyController",
        reset = function()
            require("objects.Economy.FeudalLevyController").reset()
        end,
        serialize = function(data)
            data.feudalLevies = require("objects.Economy.FeudalLevyController").serialize()
        end,
        deserialize = function(load, state)
            local FeudalLevyController = require("objects.Economy.FeudalLevyController")
            if state and not state.newGame then
                FeudalLevyController.deserialize(load.feudalLevies)
            else
                FeudalLevyController.reset()
            end
        end,
    },
    {
        name = "AgronomySystem",
        reset = function(state)
            require("objects.Economy.AgronomySystem").reset(resolveBiome(state))
        end,
        serialize = function(data)
            data.agronomySystem = require("objects.Economy.AgronomySystem").serialize()
        end,
        deserialize = function(load, state)
            local AgronomySystem = require("objects.Economy.AgronomySystem")
            if state and not state.newGame then
                AgronomySystem.deserialize(load.agronomySystem)
            else
                AgronomySystem.reset(resolveBiome(state, load))
            end
        end,
    },
}

local function buildManifestLookup(manifest)
    local byKey = {}
    for _, entry in ipairs(manifest) do
        byKey[entry.key] = entry
    end
    return byKey
end

local function invokeServiceReset(instance, meta, ctx, state)
    if type(instance) ~= "table" then
        return false
    end
    if meta and type(meta.reset) == "function" then
        meta.reset(instance, ctx, state)
        return true
    end
    if type(instance.reset) == "function" then
        instance:reset(state)
        return true
    end
    return false
end

function GameContext.static.getCurrent()
    return _G.gameContext
end

function GameContext.static.setCurrent(ctx)
    _G.gameContext = ctx
    return ctx
end

function GameContext.static.resolveService(instance, key)
    if instance and instance.ctx then
        return instance.ctx:get(key)
    end
    local current = _G.gameContext
    if current then
        return current:get(key)
    end
    return _G[key]
end

function GameContext.static.resolveState(instance)
    if instance and instance.ctx then
        return instance.ctx:getState()
    end
    local current = _G.gameContext
    if current then
        return current:getState()
    end
    return _G.state
end

function GameContext.static.resetFallbackSession(state)
    local manifest = GameContext.static.CONTROLLER_MANIFEST
    for i = #manifest, 1, -1 do
        local entry = manifest[i]
        if entry.reset then
            local instance = (entry.globalKey and _G[entry.globalKey])
                or (entry.modulePath and package.loaded[entry.modulePath])
            if type(instance) == "table" then
                entry.reset(instance, nil, state)
            end
        end
    end
    local hooks = GameContext.static.SESSION_SUBSYSTEM_HOOKS
    for i = #hooks, 1, -1 do
        if hooks[i].reset then
            hooks[i].reset(state, nil)
        end
    end
end

function GameContext:initialize(opts)
    opts = opts or {}
    self.services = {}
    self.serviceMeta = {}
    self.serviceOrder = {}
    self.lifecycleHooks = {}
    self.lifecycleHookIndex = {}
    self.state = nil
    self.objects = opts.objects
    self.mirrorGlobals = (opts.mirrorGlobals == nil) and true or (opts.mirrorGlobals == true)
    self.fallbackToGlobals = (opts.fallbackToGlobals == nil) and true or (opts.fallbackToGlobals == true)
    if opts.includeDefaultSessionHooks ~= nil then
        self.includeDefaultSessionHooks = opts.includeDefaultSessionHooks == true
    else
        self.includeDefaultSessionHooks = self.mirrorGlobals
    end
    self.isoOrigin = opts.isoOrigin
    self.tileDimensions = opts.tileDimensions
    self.chunkDimensions = opts.chunkDimensions
    self.mapDimensionsInChunks = opts.mapDimensionsInChunks
    self.mirroredKeys = {}
    self.globalKeys = {}
    self.bootstrapOrder = {}
    self.manifest = opts.manifest or GameContext.static.CONTROLLER_MANIFEST

    if opts.state ~= nil then
        self:setState(opts.state)
    end

    if type(opts.services) == "table" then
        for key, service in pairs(opts.services) do
            self:register(key, service)
        end
    end
end

function GameContext:register(key, service, globalKey, meta)
    assert(type(key) == "string" and #key > 0, "GameContext:register requires a non-empty string key")
    if self.services[key] == nil then
        self.serviceOrder[#self.serviceOrder + 1] = key
    end
    self.services[key] = service
    if meta ~= nil then
        self.serviceMeta[key] = meta
    end
    if type(service) == "table" then
        if type(service.bindContext) == "function" then
            service:bindContext(self)
        else
            service.ctx = self
        end
    end
    if self.mirrorGlobals then
        local gKey = globalKey or key
        _G[gKey] = service
        self.mirroredKeys[gKey] = true
        self.globalKeys[key] = gKey
    end
    return service
end

function GameContext:unregister(key, globalKey)
    local existing = self.services[key]
    self.services[key] = nil
    self.serviceMeta[key] = nil
    for i = #self.serviceOrder, 1, -1 do
        if self.serviceOrder[i] == key then
            table.remove(self.serviceOrder, i)
        end
    end
    if type(existing) == "table" and existing.ctx == self then
        existing.ctx = nil
    end
    if self.mirrorGlobals then
        local gKey = globalKey or self.globalKeys[key] or key
        self.globalKeys[key] = nil
        if self.mirroredKeys[gKey] then
            _G[gKey] = nil
            self.mirroredKeys[gKey] = nil
        end
    end
end

function GameContext:registerLifecycleHook(name, hook)
    assert(type(name) == "string" and #name > 0, "GameContext:registerLifecycleHook requires a non-empty string name")
    assert(type(hook) == "table", "GameContext:registerLifecycleHook requires a hook table")
    local existingIdx = self.lifecycleHookIndex[name]
    local entry = {
        name = name,
        reset = hook.reset,
        serialize = hook.serialize,
        deserialize = hook.deserialize,
    }
    if existingIdx then
        self.lifecycleHooks[existingIdx] = entry
    else
        self.lifecycleHooks[#self.lifecycleHooks + 1] = entry
        self.lifecycleHookIndex[name] = #self.lifecycleHooks
    end
    return entry
end

function GameContext:unregisterLifecycleHook(name)
    local idx = self.lifecycleHookIndex[name]
    if not idx then
        return false
    end
    table.remove(self.lifecycleHooks, idx)
    self.lifecycleHookIndex = {}
    for i, entry in ipairs(self.lifecycleHooks) do
        self.lifecycleHookIndex[entry.name] = i
    end
    return true
end

function GameContext:has(key)
    return self.services[key] ~= nil
end

function GameContext:get(key)
    if self.mirrorGlobals then
        local gKey = self.globalKeys[key] or key
        if self.mirroredKeys[gKey] then
            return _G[gKey]
        end
    end
    local service = self.services[key]
    if service ~= nil then
        return service
    end
    if self.fallbackToGlobals then
        return _G[key]
    end
    return nil
end

function GameContext:require(key)
    local service = self:get(key)
    if service == nil then
        error("GameContext: required service '" .. tostring(key) .. "' is not registered")
    end
    return service
end

function GameContext:getState()
    if self.mirrorGlobals then
        return _G.state
    end
    if self.state ~= nil then
        return self.state
    end
    if self.fallbackToGlobals then
        return _G.state
    end
    return nil
end

function GameContext:setState(state)
    if type(self.state) == "table" and self.state ~= state and self.state.ctx == self then
        self.state.ctx = nil
    end
    self.state = state
    if type(state) == "table" then
        state.ctx = self
    end
    if self.mirrorGlobals then
        _G.state = state
        self.mirroredKeys["state"] = true
    end
    return state
end

function GameContext:getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
    local activeState = self:getState()
    if not activeState or not activeState.Terrain then
        return nil, nil
    end
    return activeState.Terrain:getTerrainTileOnMouse(mx, my, ignoreElevation, ignoreStructureOffset)
end

function GameContext:terrainSetTileAt(gx, gy, biome, from, force)
    local activeState = self:getState()
    if not activeState or not activeState.Terrain then
        return nil
    end
    return activeState.Terrain:terrainSetTileAt(gx, gy, biome, from, force)
end

function GameContext:getObjects()
    if self.objects ~= nil then
        return self.objects
    end
    if self.fallbackToGlobals then
        return package.loaded["objects.objects"]
    end
    return nil
end

function GameContext:setObjects(objectsModule)
    self.objects = objectsModule
    return objectsModule
end

function GameContext:getIsoOrigin()
    if self.isoOrigin then
        return self.isoOrigin[1], self.isoOrigin[2]
    end
    if self.fallbackToGlobals then
        return _G.IsoX, _G.IsoY
    end
    return nil, nil
end

function GameContext:getTileDimensions()
    if self.tileDimensions then
        return self.tileDimensions[1], self.tileDimensions[2]
    end
    if self.fallbackToGlobals then
        return _G.tileWidth, _G.tileHeight
    end
    return nil, nil
end

function GameContext:getChunkDimensions()
    if self.chunkDimensions then
        return self.chunkDimensions[1], self.chunkDimensions[2]
    end
    if self.fallbackToGlobals then
        return _G.chunkWidth, _G.chunkHeight
    end
    return nil, nil
end

function GameContext:getMapDimensionsInChunks()
    if self.mapDimensionsInChunks then
        return self.mapDimensionsInChunks[1], self.mapDimensionsInChunks[2]
    end
    if self.fallbackToGlobals then
        return _G.chunksWide, _G.chunksHigh
    end
    return nil, nil
end

function GameContext:bindAll()
    for _, service in pairs(self.services) do
        if type(service) == "table" then
            if type(service.bindContext) == "function" then
                service:bindContext(self)
            else
                service.ctx = self
            end
        end
    end
end

function GameContext:bootstrapControllers(opts)
    opts = opts or {}
    local mode = opts.mode or "game"
    local objectsModule = opts.objects or self.objects or package.loaded["objects.objects"]
    local objectAtlas = opts.objectAtlas or _G.objectAtlas
    local overrides = opts.overrides or {}
    local manifest = opts.manifest or self.manifest or GameContext.static.CONTROLLER_MANIFEST
    self.manifest = manifest

    if objectsModule ~= nil then
        self.objects = objectsModule
    end

    self.bootstrapOrder = {}
    for _, entry in ipairs(manifest) do
        local includeEntry = (entry.mode == "both") or (entry.mode == mode)
        if includeEntry then
            local instance
            if overrides[entry.key] ~= nil then
                instance = overrides[entry.key]
            else
                instance = entry.load(self, objectsModule, objectAtlas)
            end
            self:register(entry.key, instance, entry.globalKey, entry)
            self.bootstrapOrder[#self.bootstrapOrder + 1] = entry.key
            if entry.postInit and not opts.skipPostInit then
                entry.postInit(instance, self)
            end
        end
    end

    if self.mirrorGlobals or opts.setCurrent then
        GameContext.static.setCurrent(self)
    end
    return self
end

function GameContext:resetSession(state, opts)
    opts = opts or {}
    local targetState = state or self:getState()
    local manifest = self.manifest or GameContext.static.CONTROLLER_MANIFEST
    local manifestByKey = buildManifestLookup(manifest)
    local visited = {}
    local resetOrder = {}

    local function resetRegisteredKey(key)
        if visited[key] then
            return
        end
        visited[key] = true
        local instance = self:get(key)
        local meta = self.serviceMeta[key] or manifestByKey[key]
        if invokeServiceReset(instance, meta, self, targetState) then
            resetOrder[#resetOrder + 1] = key
        end
    end

    -- 1. Tear down bootstrapped services in strict reverse dependency order.
    for i = #self.bootstrapOrder, 1, -1 do
        resetRegisteredKey(self.bootstrapOrder[i])
    end

    -- 2. Tear down any services registered outside bootstrapControllers in reverse registration order.
    for i = #self.serviceOrder, 1, -1 do
        resetRegisteredKey(self.serviceOrder[i])
    end

    -- 3. In Strangler Fig mode, also reset any manifest entry lazily required outside bootstrap
    --    (e.g., game-only controllers loaded directly by a test spec) without forcing new requires.
    if self.mirrorGlobals and opts.includeLoadedManifest ~= false then
        for i = #manifest, 1, -1 do
            local entry = manifest[i]
            if not visited[entry.key] and entry.reset then
                visited[entry.key] = true
                local loaded = (entry.globalKey and _G[entry.globalKey])
                    or (entry.modulePath and package.loaded[entry.modulePath])
                if invokeServiceReset(loaded, entry, self, targetState) then
                    resetOrder[#resetOrder + 1] = entry.key
                end
            end
        end
    end

    -- 4. Run custom lifecycle hooks in reverse registration order.
    for i = #self.lifecycleHooks, 1, -1 do
        local hook = self.lifecycleHooks[i]
        if hook.reset then
            hook.reset(targetState, self)
            resetOrder[#resetOrder + 1] = "hook:" .. hook.name
        end
    end

    -- 5. Run default session subsystem hooks in reverse order when enabled.
    local runDefaultHooks = (opts.includeDefaultSessionHooks ~= nil)
        and (opts.includeDefaultSessionHooks == true)
        or self.includeDefaultSessionHooks
    if runDefaultHooks then
        local defaultHooks = GameContext.static.SESSION_SUBSYSTEM_HOOKS
        for i = #defaultHooks, 1, -1 do
            local hook = defaultHooks[i]
            if hook.reset then
                hook.reset(targetState, self)
                resetOrder[#resetOrder + 1] = "subsystem:" .. hook.name
            end
        end
    end

    return resetOrder
end

function GameContext:serializeServices(data, state)
    local targetState = state or self:getState()
    local manifest = self.manifest or GameContext.static.CONTROLLER_MANIFEST
    local visited = {}

    for _, entry in ipairs(manifest) do
        if entry.saveKey then
            visited[entry.key] = true
            local instance = self:get(entry.key)
            if not instance and self.mirrorGlobals and entry.modulePath then
                instance = package.loaded[entry.modulePath]
            end
            if type(instance) == "table" and type(instance.serialize) == "function" then
                data[entry.saveKey] = instance:serialize()
            end
        end
    end

    for _, key in ipairs(self.serviceOrder) do
        if not visited[key] then
            local meta = self.serviceMeta[key]
            if meta and meta.saveKey then
                local instance = self:get(key)
                if type(instance) == "table" and type(instance.serialize) == "function" then
                    data[meta.saveKey] = instance:serialize()
                end
            end
        end
    end

    for _, hook in ipairs(self.lifecycleHooks) do
        if hook.serialize then
            hook.serialize(data, targetState, self)
        end
    end

    if self.includeDefaultSessionHooks then
        for _, hook in ipairs(GameContext.static.SESSION_SUBSYSTEM_HOOKS) do
            if hook.serialize then
                hook.serialize(data, targetState, self)
            end
        end
    end

    return data
end

function GameContext:deserializeServices(load, phase, state)
    local targetState = state or self:getState()
    local manifest = self.manifest or GameContext.static.CONTROLLER_MANIFEST
    local isNewGame = targetState and targetState.newGame == true
    local visited = {}

    local function applyEntry(entry, instance)
        if type(instance) ~= "table" then
            return
        end
        if not isNewGame and entry.saveKey and type(instance.deserialize) == "function" then
            local payload = load[entry.saveKey]
            if not entry.deserializeOptional or payload ~= nil then
                instance:deserialize(payload)
            end
        end
        if type(entry.onPostDeserialize) == "function" then
            entry.onPostDeserialize(instance, targetState, load, self)
        end
    end

    for _, entry in ipairs(manifest) do
        if entry.savePhase == phase then
            visited[entry.key] = true
            local instance = self:get(entry.key)
            if not instance and self.mirrorGlobals and entry.modulePath then
                instance = package.loaded[entry.modulePath]
            end
            applyEntry(entry, instance)
        end
    end

    for _, key in ipairs(self.serviceOrder) do
        if not visited[key] then
            local meta = self.serviceMeta[key]
            if meta and meta.savePhase == phase then
                applyEntry(meta, self:get(key))
            end
        end
    end

    if phase == "postObjects" then
        for _, hook in ipairs(self.lifecycleHooks) do
            if hook.deserialize then
                hook.deserialize(load, targetState, self)
            end
        end
        if self.includeDefaultSessionHooks then
            for _, hook in ipairs(GameContext.static.SESSION_SUBSYSTEM_HOOKS) do
                if hook.deserialize then
                    hook.deserialize(load, targetState, self)
                end
            end
        end
    end
end

function GameContext:reset(opts)
    opts = opts or {}
    local targetState = self:getState()
    local manifest = self.manifest or GameContext.static.CONTROLLER_MANIFEST
    local manifestByKey = buildManifestLookup(manifest)

    if opts.resetServices then
        local visited = {}
        local function resetKey(key)
            if visited[key] then
                return
            end
            visited[key] = true
            local service = self.services[key]
            local meta = self.serviceMeta[key] or manifestByKey[key]
            invokeServiceReset(service, meta, self, targetState)
        end
        for i = #self.bootstrapOrder, 1, -1 do
            resetKey(self.bootstrapOrder[i])
        end
        for i = #self.serviceOrder, 1, -1 do
            resetKey(self.serviceOrder[i])
        end
    end

    for _, service in pairs(self.services) do
        if type(service) == "table" and service.ctx == self then
            service.ctx = nil
        end
    end
    if type(self.state) == "table" and self.state.ctx == self then
        self.state.ctx = nil
    end

    self.services = {}
    self.serviceMeta = {}
    self.serviceOrder = {}
    self.lifecycleHooks = {}
    self.lifecycleHookIndex = {}
    self.bootstrapOrder = {}
    self.state = nil
    self.objects = nil
    if self.mirrorGlobals and opts.clearGlobals then
        for gKey in pairs(self.mirroredKeys) do
            _G[gKey] = nil
        end
        self.mirroredKeys = {}
        self.globalKeys = {}
        if _G.gameContext == self then
            _G.gameContext = nil
        end
    end
end

return GameContext
