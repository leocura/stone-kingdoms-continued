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

local function loadBuildController(_, objectsModule, objectAtlas)
    local objectTable = objectsModule and objectsModule.object
        or (package.loaded["objects.objects"] and package.loaded["objects.objects"].object)
    local atlas = objectAtlas or _G.objectAtlas
    return love.filesystem.load("objects/Controllers/BuildController.lua")(objectTable, atlas)
end

-- Authoritative ordered controller manifest shared by game and test bootstrap paths.
-- Dependencies appear strictly before dependents (e.g. TaxController/RationController/
-- AleController/ReligionController precede PopularityController).
GameContext.static.CONTROLLER_MANIFEST = {
    {
        key = "SaveManager",
        globalKey = "SaveManager",
        mode = "both",
        load = requireModule("objects.Controllers.SaveManager"),
    },
    {
        key = "KeybindManager",
        globalKey = "KeybindManager",
        mode = "both",
        load = requireModule("objects.Controllers.KeybindManager"),
    },
    {
        key = "stockpile",
        globalKey = "stockpile",
        mode = "both",
        load = requireModule("objects.Controllers.StockpileController"),
    },
    {
        key = "foodpile",
        globalKey = "foodpile",
        mode = "both",
        load = requireModule("objects.Controllers.FoodController"),
    },
    {
        key = "weaponpile",
        globalKey = "weaponpile",
        mode = "both",
        load = requireModule("objects.Controllers.WeaponController"),
    },
    {
        key = "BrushController",
        globalKey = "BrushController",
        mode = "both",
        load = requireModule("objects.Controllers.BrushController"),
    },
    {
        key = "DestructionController",
        globalKey = "DestructionController",
        mode = "both",
        load = requireNewInstance("objects.Controllers.DestructionController"),
    },
    {
        key = "SleepController",
        globalKey = "SleepController",
        mode = "both",
        load = requireNewInstance("objects.Controllers.SleepController"),
    },
    {
        key = "RationController",
        globalKey = "RationController",
        mode = "both",
        load = requireModule("objects.Controllers.RationController"),
    },
    {
        key = "AleController",
        globalKey = "AleController",
        mode = "both",
        load = requireModule("objects.Controllers.AleController"),
    },
    {
        key = "LedgerController",
        globalKey = "LedgerController",
        mode = "both",
        load = requireModule("objects.Controllers.LedgerController"),
    },
    {
        key = "LedgerOverlay",
        globalKey = "LedgerOverlay",
        mode = "game",
        load = requireModule("states.ui.ledger.ledger_overlay"),
    },
    {
        key = "SiegeHudOverlay",
        globalKey = "SiegeHudOverlay",
        mode = "game",
        load = requireModule("states.ui.siege.siege_hud_overlay"),
        postInit = function(instance)
            if instance and instance.reset then
                instance.reset()
            end
        end,
    },
    {
        key = "BattleSummaryOverlay",
        globalKey = "BattleSummaryOverlay",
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
    },
    {
        key = "ReligionController",
        globalKey = "ReligionController",
        mode = "both",
        load = requireModule("objects.Controllers.ReligionController"),
    },
    {
        key = "HerdController",
        globalKey = "HerdController",
        mode = "both",
        load = requireModule("objects.Controllers.HerdController"),
    },
    {
        key = "TaxController",
        globalKey = "TaxController",
        mode = "both",
        load = requireModule("objects.Controllers.TaxController"),
    },
    {
        key = "TimeController",
        globalKey = "TimeController",
        mode = "both",
        load = requireModule("objects.Controllers.TimeController"),
    },
    {
        key = "WaveController",
        globalKey = "WaveController",
        mode = "both",
        load = requireModule("objects.Controllers.WaveController"),
    },
    {
        key = "MissionController",
        globalKey = "MissionController",
        mode = "both",
        load = requireModule("objects.Controllers.MissionController"),
    },
    {
        key = "PopularityController",
        globalKey = "PopularityController",
        mode = "both",
        dependsOn = { "TaxController", "RationController", "AleController", "ReligionController" },
        load = requireModule("objects.Controllers.PopularityController"),
    },
    {
        key = "ScribeController",
        globalKey = "ScribeController",
        mode = "both",
        load = requireModule("objects.Controllers.ScribeController"),
    },
    {
        key = "BuildController",
        globalKey = "BuildController",
        mode = "both",
        load = loadBuildController,
    },
    {
        key = "JobController",
        globalKey = "JobController",
        mode = "both",
        load = requireModule("objects.Controllers.JobController"),
    },
    {
        key = "BuildingManager",
        globalKey = "BuildingManager",
        mode = "both",
        load = requireModule("objects.Controllers.BuildingManager"),
    },
    {
        key = "Commander",
        globalKey = "Commander",
        mode = "both",
        load = requireModule("objects.Controllers.Commander"),
    },
    {
        key = "ArrowController",
        globalKey = "ArrowController",
        mode = "game",
        load = requireModule("objects.Controllers.ArrowController"),
    },
    {
        key = "DefenseController",
        globalKey = "DefenseController",
        mode = "game",
        load = requireModule("objects.Controllers.DefenseController"),
        postInit = function(instance)
            if instance and instance.registerFireHook then
                instance:registerFireHook()
            end
        end,
    },
    {
        key = "BannerController",
        globalKey = "BannerController",
        mode = "game",
        load = requireModule("objects.Controllers.BannerController"),
    },
    {
        key = "DiplomacyController",
        globalKey = "DiplomacyController",
        mode = "game",
        load = requireModule("objects.Controllers.DiplomacyController"),
        postInit = function(instance)
            if instance and instance.subscribe then
                instance:subscribe()
            end
        end,
    },
    {
        key = "AmbienceController",
        globalKey = "AmbienceController",
        mode = "game",
        load = requireModule("objects.Controllers.AmbienceController"),
        postInit = function(instance)
            if instance and instance.subscribe then
                instance:subscribe()
            end
        end,
    },
    {
        key = "DebugView",
        globalKey = "DebugView",
        mode = "both",
        load = requireModule("objects.Controllers.DebugView"),
    },
    {
        key = "finder",
        globalKey = "finder",
        mode = "both",
        load = requireModule("objects.Controllers.PathController"),
    },
}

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

function GameContext:initialize(opts)
    opts = opts or {}
    self.services = {}
    self.state = opts.state
    self.objects = opts.objects
    self.mirrorGlobals = (opts.mirrorGlobals == nil) and true or (opts.mirrorGlobals == true)
    self.fallbackToGlobals = (opts.fallbackToGlobals == nil) and true or (opts.fallbackToGlobals == true)
    self.mirroredKeys = {}
    self.globalKeys = {}
    self.bootstrapOrder = {}

    if opts.state ~= nil and self.mirrorGlobals then
        _G.state = opts.state
        self.mirroredKeys["state"] = true
    end

    if type(opts.services) == "table" then
        for key, service in pairs(opts.services) do
            self:register(key, service)
        end
    end
end

function GameContext:register(key, service, globalKey)
    assert(type(key) == "string" and #key > 0, "GameContext:register requires a non-empty string key")
    self.services[key] = service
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
    self.state = state
    if self.mirrorGlobals then
        _G.state = state
        self.mirroredKeys["state"] = true
    end
    return state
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
    return _G.IsoX, _G.IsoY
end

function GameContext:getTileDimensions()
    return _G.tileWidth, _G.tileHeight
end

function GameContext:getChunkDimensions()
    return _G.chunkWidth, _G.chunkHeight
end

function GameContext:getMapDimensionsInChunks()
    return _G.chunksWide, _G.chunksHigh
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
    local manifest = opts.manifest or GameContext.static.CONTROLLER_MANIFEST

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
            self:register(entry.key, instance, entry.globalKey)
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

function GameContext:reset(opts)
    opts = opts or {}
    for _, service in pairs(self.services) do
        if type(service) == "table" then
            if opts.resetServices and type(service.reset) == "function" then
                service:reset()
            end
            if service.ctx == self then
                service.ctx = nil
            end
        end
    end
    self.services = {}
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
