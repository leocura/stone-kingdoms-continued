-- Phase 4 unified application shell: 100% FFI ECS world + Dual-Grid SDF terrain +
-- DerivedSpatialSystem + DerivedNavSystem + ConstructionSystem + WorldSpriteRenderer +
-- Custom UI Toolkit + LIFO UIInputStack + Diegetic ActionBar + Build/Wall/Demolish Tools.
-- Zero _G mutations.

local Clock = require("src.core.clock")
local Save = require("src.core.save")
local KeybindManager = require("src.core.keybinds")
local AudioManager = require("src.core.audio_manager")
local World = require("src.ecs.world")
local Quads = require("src.assets.quads")
local Locale = require("src.assets.locale")
local Prefabs = require("src.data.prefabs")
local Variants = require("src.data.variants")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local DualGridRenderer = require("src.terrain.DualGridRenderer")
local TerrainDebugOverlay = require("src.terrain.TerrainDebugOverlay")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local PathPool = require("src.sim.path_pool")
local Pathfinder = require("src.sim.pathfinder")
local Kinematics = require("src.sim.kinematics")
local MapGen = require("src.sim.mapgen")
local Storage = require("src.sim.storage")
local Ledger = require("src.sim.ledger")
local Civic = require("src.sim.civic")
local TradeLevies = require("src.sim.trade_levies")
local Jobs = require("src.sim.jobs")
local Production = require("src.sim.production")
local ExtractionFarming = require("src.sim.extraction_farming")
local Fortifications = require("src.sim.fortifications")
local Combat = require("src.sim.combat")
local SiegeUnits = require("src.sim.siege_units")
local SiegeAI = require("src.sim.siege_ai")
local MissionSystem = require("src.sim.missions")
local Ambience = require("src.sim.ambience")
local Construction = require("src.sim.construction")
local Camera = require("src.render.camera")
local WorldSpriteRenderer = require("src.render.world_renderer")
local PostShader = require("shaders.postshader")
local Theme = require("src.ui.theme")
local Widgets = require("src.ui.widgets")
local UIInputStack = require("src.ui.input_stack")
local ActionBar = require("src.ui.action_bar")
local EconomyPanels = require("src.ui.panels.economy_panels")
local ProductionPanels = require("src.ui.panels.production_panels")
local MilitaryPanels = require("src.ui.panels.military_panels")
local LedgerOverlay = require("src.ui.overlays.ledger_overlay")
local SiegeHudOverlay = require("src.ui.overlays.siege_hud_overlay")
local BattleSummaryOverlay = require("src.ui.overlays.battle_summary_overlay")
local MainMenu = require("src.ui.screens.main_menu")
local FreebuildModal = require("src.ui.screens.freebuild_modal")
local CampaignModal = require("src.ui.screens.campaign_modal")
local LoadSaveModal = require("src.ui.screens.load_save_modal")
local PauseModal = require("src.ui.screens.pause_modal")
local SettingsModal = require("src.ui.screens.settings_modal")
local BuildTool = require("src.ui.tools.build_tool")
local WallDragTool = require("src.ui.tools.wall_tool")
local DemolishTool = require("src.ui.tools.demolish_tool")
local CommanderTool = require("src.ui.tools.commander_tool")

local App = {}
local placeNearSpawn
App.__index = App

App.DEFAULT_CHUNKS_W = 8
App.DEFAULT_CHUNKS_H = 8
App.DEFAULT_PRESET = "fernhaven"
App.DEFAULT_SEED = 1337
App.MAX_FPS = 120
App.DESTROY_CURSOR_PATH = "assets/ui/cursor_destroy.png"
App.NORMAL_CURSOR_PATH = "assets/ui/cursor.png"

local function getScreenDimensions()
    if love and love.graphics and love.graphics.getDimensions then
        return love.graphics.getDimensions()
    end
    return 1280, 720
end

local function makeDefaultConfig()
    return {
        general = { autosaveInterval = -1, autosaveCrashBackup = true },
        video = {
            resolutionWidth = 0,
            resolutionHeight = 0,
            vsync = true,
            fullscreen = false,
            borderless = false,
            resizable = true,
            display = 1,
            fullscreenType = "desktop",
        },
        sound = { master = 100, effects = 100, speech = 100, music = 100 },
        camera = {
            holdRightButtonToPan = true,
            moveMouseToEdgesToPan = true,
            panCameraWithWASD = true,
            panCameraWithArrowKeys = true,
        },
        interface = {
            language = "ENG",
            uiScale = 1.0,
            showTooltips = true,
        },
        hotkeys = {},
    }
end

local function loadCursor(path, hx, hy)
    if not (love and love.image and love.mouse and love.mouse.newCursor and love.filesystem and love.filesystem.getInfo) then
        return nil
    end
    if not love.filesystem.getInfo(path) then
        return nil
    end
    local okImg, imgData = pcall(love.image.newImageData, path)
    if not okImg or not imgData then
        return nil
    end
    local okCur, cur = pcall(love.mouse.newCursor, imgData, hx or 2, hy or 2)
    if imgData.release then pcall(imgData.release, imgData) end
    return okCur and cur or nil
end

local function createWorldStack(chunksW, chunksH, quads, faction, seed, biome, audio)
    local fac = faction or 1
    local world = World.new({ chunksW = chunksW, chunksH = chunksH })
    local terrainView = TerrainChunkView.new(world)
    local spatial = Spatial.new(world)
    local navSurface = NavSurface.new(world, terrainView)
    local wpCap = (world.worldW * world.worldH > 65536) and 262144 or 65536
    local pathPool = PathPool.new(wpCap)
    local pathfinder = Pathfinder.new(navSurface, pathPool)
    local kinematics = Kinematics.new({ navSurface = navSurface, pathPool = pathPool, spatial = spatial })
    local storage = Storage.new(world)
    local ledger = Ledger.new(world, storage, { faction = fac })
    local civic = Civic.new(world, storage, ledger, {
        faction = fac,
        spatial = spatial,
        quads = quads,
        terrainView = terrainView,
        seed = seed or App.DEFAULT_SEED,
        biome = biome or "river_valley",
    })
    local tradeLevies = TradeLevies.new(world, storage, civic, {
        faction = fac,
        requireMarket = true,
        autoLevies = false,
    })
    civic.onMonthAdvance = function(f)
        tradeLevies:onMonthAdvance(f)
    end
    local jobs = Jobs.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        pathfinder = pathfinder,
        pathPool = pathPool,
        kinematics = kinematics,
        quads = quads,
        storage = storage,
        faction = fac,
    })
    local production = Production.new(world, jobs, storage, { faction = fac })
    local extraction = ExtractionFarming.new(world, jobs, storage, {
        spatial = spatial,
        navSurface = navSurface,
        terrainView = terrainView,
        quads = quads,
        faction = fac,
        seed = (seed or App.DEFAULT_SEED) + 101,
    })
    local construction = Construction.new(world, terrainView, spatial, navSurface, {
        quads = quads,
        faction = fac,
        economy = storage:makeConstructionEconomy(fac, civic:makeTreasury(fac)),
        audio = audio,
    })
    local fortifications = Fortifications.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        terrainView = terrainView,
        pathPool = pathPool,
        audio = audio,
    })
    local combat = Combat.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        terrainView = terrainView,
        pathfinder = pathfinder,
        pathPool = pathPool,
        kinematics = kinematics,
        fortifications = fortifications,
        audio = audio,
    })
    fortifications:setDamageHandler(function(tid, dmg, aid, opts)
        return combat:applyDamage(tid, dmg, aid, opts)
    end)
    local siegeUnits = SiegeUnits.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        terrainView = terrainView,
        pathfinder = pathfinder,
        pathPool = pathPool,
        kinematics = kinematics,
        storage = storage,
        civic = civic,
        combat = combat,
        fortifications = fortifications,
        quads = quads,
    })
    local siegeAI = SiegeAI.new(world, {
        spatial = spatial,
        navSurface = navSurface,
        pathfinder = pathfinder,
        pathPool = pathPool,
        kinematics = kinematics,
        fortifications = fortifications,
        combat = combat,
        siegeUnits = siegeUnits,
        civic = civic,
        seed = seed or App.DEFAULT_SEED,
    })
    local missions = MissionSystem.new(world, {
        ledger = ledger,
        civic = civic,
        combat = combat,
        siegeAI = siegeAI,
        faction = fac,
    })
    tradeLevies:setLockedTradeCheck(function(def)
        return missions:isTradeLocked(def)
    end)
    siegeAI:setUseBreachHandler(true)
    fortifications:setBreachHandler(function(_eid, breachedFac, gx, gy)
        if breachedFac == fac and siegeAI.enabled and siegeAI:getActiveEnemyCount() > 0 then
            siegeAI:notifyBreach(gx, gy)
        end
    end)
    construction:setLockedCheck(function(prefabSlug)
        return missions:isBuildingLocked(prefabSlug)
    end)
    local ambienceRef = { ref = nil }
    world:addSystem("jobs", function(_w, dt, tick)
        jobs:step(dt, tick, fac)
    end, 15)
    world:addSystem("civic_economy", function(_w, dt, tick)
        civic:step(dt, tick, fac)
        tradeLevies:step(dt, tick, fac)
    end, 20)
    world:addSystem("production", function(_w, dt, tick)
        production:step(dt, tick, fac)
    end, 25)
    world:addSystem("extraction_farming", function(_w, dt, tick)
        extraction:step(dt, tick, fac)
    end, 30)
    world:addSystem("fortifications", function(_w, dt, tick)
        fortifications:step(dt, tick)
    end, 32)
    world:addSystem("siege_units", function(_w, dt, tick)
        siegeUnits:step(dt, tick)
    end, 34)
    world:addSystem("pathfinding", function(w)
        pathfinder:processQueue(w)
    end, 40)
    world:addSystem("kinematics", function(w, dt)
        kinematics:step(w, dt)
    end, 45)
    world:addSystem("combat", function(_w, dt, tick)
        combat:step(dt, tick)
    end, 50)
    world:addSystem("siege_ai", function(_w, dt, tick)
        siegeAI:step(dt, tick)
    end, 55)
    world:addSystem("missions", function(_w, dt, tick)
        missions:step(dt, tick)
    end, 60)
    world:addSystem("nav_and_birds", function(w, dt)
        if w.dirtyTileCount > 0 then
            navSurface:sync(spatial)
        end
        if ambienceRef.ref then
            ambienceRef.ref:updateBirds(dt)
        end
    end, 65)
    return {
        world = world,
        terrainView = terrainView,
        spatial = spatial,
        navSurface = navSurface,
        pathPool = pathPool,
        pathfinder = pathfinder,
        kinematics = kinematics,
        construction = construction,
        fortifications = fortifications,
        combat = combat,
        siegeUnits = siegeUnits,
        siegeAI = siegeAI,
        missions = missions,
        ambienceRef = ambienceRef,
        storage = storage,
        ledger = ledger,
        civic = civic,
        tradeLevies = tradeLevies,
        jobs = jobs,
        production = production,
        extraction = extraction,
    }
end

---@param opts? table { chunksW, chunksH, preset, seed, headless, usePostGrade, quads, config, startInGame, locale }
---@return table
function App.new(opts)
    local options = opts or {}
    local headless = options.headless == true
    local chunksW = options.chunksW or App.DEFAULT_CHUNKS_W
    local chunksH = options.chunksH or App.DEFAULT_CHUNKS_H
    local screenW, screenH = getScreenDimensions()

    local config = options.config
    if not config then
        if not headless then
            local okCfg, loadedCfg = pcall(require, "config_file")
            config = (okCfg and type(loadedCfg) == "table") and loadedCfg or makeDefaultConfig()
        else
            config = makeDefaultConfig()
        end
    end
    if type(config.interface) ~= "table" then
        config.interface = makeDefaultConfig().interface
    end
    if type(config.camera) ~= "table" then
        config.camera = makeDefaultConfig().camera
    end
    if type(config.sound) ~= "table" then
        config.sound = makeDefaultConfig().sound
    end
    if type(config.video) ~= "table" then
        config.video = makeDefaultConfig().video
    end

    local quads = options.quads or Quads.getDefault()
    local audio = AudioManager.new({ headless = headless, config = config })
    local stack = createWorldStack(chunksW, chunksH, quads, 1, options.seed, options.biome, audio)
    local world = stack.world
    local clock = Clock.new({ hz = Clock.SIM_HZ, speed = 1 })
    local keybinds = KeybindManager.new(config)
    local locale = options.locale
    if not locale and not headless then
        local okLoc, inst = pcall(Locale.new, { lang = config.interface.language or "ENG" })
        if okLoc then locale = inst end
    end

    local dualGrid = DualGridRenderer.new({ headless = headless })
    local spriteRenderer = WorldSpriteRenderer.new({
        quads = quads,
        headless = headless,
        chunksW = chunksW,
        chunksH = chunksH,
    })
    local camera = Camera.new({
        worldW = world.worldW,
        worldH = world.worldH,
        screenW = screenW,
        screenH = screenH,
        scale = 0.75,
        enableEdgePan = config.camera.moveMouseToEdgesToPan ~= false,
        enableRightDrag = config.camera.holdRightButtonToPan ~= false,
        enableWASDPan = config.camera.panCameraWithWASD ~= false,
        enableArrowPan = config.camera.panCameraWithArrowKeys ~= false,
    })
    local debugOverlay = TerrainDebugOverlay.new({ headless = headless })
    local theme = Theme.new({ headless = headless, uiScale = config.interface.uiScale or 1.0 })
    theme:computeScale(screenW, screenH)
    local widgets = Widgets.new(theme, { headless = headless })
    widgets.showTooltips = config.interface.showTooltips ~= false
    local inputStack = UIInputStack.new()

    local startInGame = options.startInGame
    if startInGame == nil then
        startInGame = headless
    end

    local self = setmetatable({
        headless = headless,
        usePostGrade = options.usePostGrade == true and not headless,
        startInGame = startInGame,
        inGame = false,
        config = config,
        audio = audio,
        keybinds = keybinds,
        locale = locale,
        world = world,
        clock = clock,
        quads = quads,
        terrainView = stack.terrainView,
        spatial = stack.spatial,
        navSurface = stack.navSurface,
        pathPool = stack.pathPool,
        pathfinder = stack.pathfinder,
        kinematics = stack.kinematics,
        storage = stack.storage,
        ledger = stack.ledger,
        civic = stack.civic,
        tradeLevies = stack.tradeLevies,
        jobs = stack.jobs,
        production = stack.production,
        extraction = stack.extraction,
        fortifications = stack.fortifications,
        combat = stack.combat,
        siegeUnits = stack.siegeUnits,
        siegeAI = stack.siegeAI,
        missions = stack.missions,
        ambienceRef = stack.ambienceRef,
        ambience = Ambience.new({
            world = world,
            dualGrid = dualGrid,
            civic = stack.civic,
            spatial = stack.spatial,
            quads = quads,
            faction = 1,
            seed = options.seed or App.DEFAULT_SEED,
        }),
        siegeHud = nil,
        construction = stack.construction,
        commander = nil,
        dualGrid = dualGrid,
        spriteRenderer = spriteRenderer,
        camera = camera,
        debugOverlay = debugOverlay,
        theme = theme,
        widgets = widgets,
        inputStack = inputStack,
        actionBar = nil,
        activeTool = nil,
        selectedEntity = 0,
        activeMissionSlug = nil,
        activeModals = {}, -- id -> modal object (render order matches inputStack)
        mainMenu = nil,
        mapMeta = nil,
        currentPreset = options.preset or App.DEFAULT_PRESET,
        currentSeed = options.seed or App.DEFAULT_SEED,
        currentBiome = options.biome,
        raidsEnabled = false,
        rivalLordSlug = "baron_rickard",
        season = "Spring",
        loaded = false,
        cursor = nil,
        destroyCursor = nil,
        fpsSmooth = 0,
        _stepFn = nil,
        _gold = 1000,
        _popularity = 50,
    }, App)

    self:_initCommander()
    self:_initActionBar()
    self:_initPhase8Bindings()
    return self
end

function App:_initPhase8Bindings()
    if self.ambienceRef then
        self.ambienceRef.ref = self.ambience
    end
    if self.ambience then
        self.ambience.world = self.world
        self.ambience.spatial = self.spatial
        self.ambience.civic = self.civic
        self.ambience.dualGrid = self.dualGrid
        self.ambience.quads = self.quads
    end
    if self.missions then
        self.missions.onStatusChange = function(status, _reason, tel)
            if status == "victory" or status == "defeat" then
                self.clock:setPaused(true)
                self:openBattleSummaryOverlay(tel)
            end
        end
    end
    self.siegeHud = SiegeHudOverlay.new({
        siegeAI = self.siegeAI,
        missions = self.missions,
        onSnapToRaid = function()
            self:snapCameraToRaid()
        end,
        onOfferTribute = function(lordSlug, cost)
            return self.siegeAI:offerTribute(lordSlug, cost)
        end,
        onOpenSummary = function()
            self:openBattleSummaryOverlay(self.missions:getTelemetry())
        end,
        onNotify = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.2)
            end
        end,
    })
    if self.construction then
        self.construction.onPlaced = function(_eid, def, tx, ty, fac)
            self:_onStarterBuildingPlaced(def, tx, ty, fac)
        end
    end
end

function App:_depositStarterTables(resTbl, foodTbl, wepTbl)
    local function depositSorted(tbl)
        if not tbl then return end
        local keys = {}
        for k, q in pairs(tbl) do
            if q and q > 0 then keys[#keys + 1] = k end
        end
        table.sort(keys)
        for i = 1, #keys do
            local k = keys[i]
            local v = Variants.PHYSICAL_TO_DEFAULT_VARIANT[k]
            if v then self.storage:depositVariant(1, v, tbl[k], { skipFlow = true }) end
        end
    end
    depositSorted(resTbl)
    depositSorted(foodTbl)
    depositSorted(wepTbl)
end

function App:_onStarterBuildingPlaced(def, tx, ty, fac)
    if not self.construction or not self.construction.requireStarterFlow then
        return
    end
    if not def then return end
    local pending = self._pendingStarter
    if def.keepTier and def.keepTier > 0 then
        -- Spawn Campfire beside Keep + starting peasants & Lord
        local _, cpx, cpy = placeNearSpawn(self.construction, "Campfire", tx + (def.w or 7) + 1, ty + 2, 16)
        local startPop = (pending and pending.startPopulation) or 5
        for i = 1, startPop do
            self.civic:spawnPeasant(fac or 1, cpx + ((i - 1) % 3) - 1, cpy + math.floor((i - 1) / 3))
        end
        if (not pending or pending.spawnLord ~= false) and self.siegeUnits then
            self.siegeUnits:spawnUnit("Lord", fac or 1, tx + 2, ty + (def.h or 7) + 1)
        end
        if self.actionBar then
            self.actionBar:showWarning("Place your Stockpile next.", 3.0)
        end
        self:selectBuildTool("Stockpile")
    elseif def.storageKind == "stockpile" then
        if pending and not pending.depositedRes then
            self:_depositStarterTables(pending.startResources, nil, pending.startWeapon)
            pending.depositedRes = true
        end
        if self.construction:getStarterStage(fac or 1) == "granary" then
            if self.actionBar then
                self.actionBar:showWarning("Place your Granary next.", 3.0)
            end
            self:selectBuildTool("Granary")
        end
    elseif def.storageKind == "granary" then
        if pending and not pending.depositedFood then
            self:_depositStarterTables(nil, pending.startFood, nil)
            pending.depositedFood = true
        end
        if self.construction:getStarterStage(fac or 1) == "free" then
            self:clearActiveTool()
            if self.actionBar then
                self.actionBar:showWarning("Your castle estate is ready!", 2.5)
            end
        end
    end
end

function App:snapCameraToRaid()
    if not self.siegeAI then
        return false
    end
    local gx, gy = self.siegeAI:getSnapTarget()
    if gx == nil or gy == nil then
        if self.actionBar then
            self.actionBar:showWarning("No active or upcoming raid.", 1.8)
        end
        return false
    end
    self.camera:centerOnTile(gx, gy, self.terrainView:getElevation(gx, gy))
    return true
end

function App:restartSession()
    if self.activeMissionSlug and self.activeMissionSlug ~= "freebuild_endless" then
        local MissionsData = require("src.data.missions")
        self:startCampaignMission(self.activeMissionSlug, MissionsData.getBySlug(self.activeMissionSlug))
    else
        self:startFreebuild({
            preset = self.currentPreset,
            seed = self.currentSeed,
            biome = self.currentBiome,
            chunks = self.world.chunksW,
            raidsEnabled = self.raidsEnabled,
            lordSlug = self.rivalLordSlug,
        })
    end
end

function App:openBattleSummaryOverlay(telemetry)
    if self.activeModals["battle_summary_overlay"] then
        self.activeModals["battle_summary_overlay"]:setTelemetry(telemetry or self.missions:getTelemetry())
        return
    end
    local tel = telemetry or self.missions:getTelemetry()
    local overlay = BattleSummaryOverlay.new({
        telemetry = tel,
        onContinueSandbox = function()
            self:popModal("battle_summary_overlay")
            self.missions:continueInSandbox()
            self.raidsEnabled = false
            self:_syncSiegeHudLayer()
            self.clock:setPaused(false)
            if self.actionBar then
                self.actionBar:showWarning("Continuing in sandbox mode!", 2.5)
            end
        end,
        onRestart = function()
            self:popModal("battle_summary_overlay")
            self:restartSession()
        end,
        onMainMenu = function()
            self:popModal("battle_summary_overlay")
            self:openMainMenu()
        end,
        onClose = function()
            self:popModal("battle_summary_overlay")
        end,
    })
    self:pushModal(overlay)
end

function App:_syncSiegeHudLayer()
    if not self.inGame or not self.siegeHud or not self.siegeHud:isVisible() then
        self.inputStack:remove("siege_hud")
        return
    end
    if not self.inputStack:has("siege_hud") then
        local layers = self.inputStack.layers
        local insertIdx = #layers + 1
        for i = 1, #layers do
            if layers[i].modal then
                insertIdx = i
                break
            end
        end
        table.insert(layers, insertIdx, self.siegeHud:toInputLayer(self.widgets))
    end
end

function App:_initCommander()
    self.commander = CommanderTool.new({
        world = self.world,
        spatial = self.spatial,
        navSurface = self.navSurface,
        terrainView = self.terrainView,
        pathfinder = self.pathfinder,
        kinematics = self.kinematics,
        construction = self.construction,
        siegeUnits = self.siegeUnits,
        camera = self.camera,
        faction = 1,
        audio = self.audio,
        onSelectionChanged = function(sel)
            if not self.actionBar then return end
            if #sel > 0 then
                self.selectedEntity = 0
                self.actionBar:setMode("units_control")
            elseif self.actionBar.mode == "units_control" then
                self.actionBar:setMode("build")
            end
        end,
        onWarning = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.5)
            end
        end,
    })
end

function App:_initActionBar()
    self.actionBar = ActionBar.new({
        onSelectBuild = function(prefabSlug)
            if prefabSlug == nil then
                self:clearActiveTool()
            else
                self:selectBuildTool(prefabSlug)
            end
        end,
        onSelectDemolish = function()
            self:selectDemolishTool()
        end,
        onPauseMenu = function()
            self:openPauseModal()
        end,
        onTogglePause = function()
            self.clock:setPaused(not self.clock:isPaused())
        end,
        onSetSpeed = function(spd)
            self.clock:setPaused(false)
            self.clock:setSpeed(spd)
        end,
        getStats = function()
            local ks = self.civic:ensureState(1)
            local popInfo = self.civic:getPopulationBreakdown(1)
            local stInfo = self.civic:scanStructures(1)
            return {
                popularity = math.floor(tonumber(ks.popularity_fp) / 100 + 0.5),
                gold = tonumber(ks.gold),
                population = popInfo.total,
                maxPopulation = stInfo.housingCap,
                speed = self.clock:getSpeed(),
                paused = self.clock:isPaused(),
            }
        end,
    })
    EconomyPanels.registerAll(self.actionBar, {
        ledger = self.ledger,
        storage = self.storage,
        civic = self.civic,
        tradeLevies = self.tradeLevies,
        faction = 1,
        onOpenLedger = function() self:toggleLedgerOverlay() end,
        onNotify = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.2)
            end
        end,
    })
    ProductionPanels.registerAll(self.actionBar, {
        world = self.world,
        jobs = self.jobs,
        production = self.production,
        civic = self.civic,
        getSelectedEntity = function() return self.selectedEntity end,
        faction = 1,
        onNotify = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.2)
            end
        end,
    })
    MilitaryPanels.registerAll(self.actionBar, {
        world = self.world,
        fortifications = self.fortifications,
        siegeUnits = self.siegeUnits,
        commander = self.commander,
        getSelectedEntity = function() return self.selectedEntity end,
        onNotify = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.2)
            end
        end,
    })
end

function App:openLedgerOverlay()
    if self.activeModals["ledger_overlay"] then
        return
    end
    local overlay = LedgerOverlay.new({
        ledger = self.ledger,
        civic = self.civic,
        tradeLevies = self.tradeLevies,
        faction = 1,
        getTick = function() return self.clock:getTick() end,
        onNotify = function(msg)
            if self.actionBar and msg then
                self.actionBar:showWarning(msg, 2.2)
            end
        end,
        onClose = function()
            self:popModal("ledger_overlay")
        end,
    })
    self:pushModal(overlay)
end

function App:toggleLedgerOverlay()
    if self.activeModals["ledger_overlay"] then
        self:popModal("ledger_overlay")
    else
        self:openLedgerOverlay()
    end
end

function App:_syncCursor()
    if self.headless or not (love and love.mouse and love.mouse.setCursor) then
        return
    end
    local wantDestroy = self.activeTool ~= nil and self.activeTool.kind == "demolish_tool"
    local cur = wantDestroy and (self.destroyCursor or self.cursor) or self.cursor
    if cur then
        pcall(love.mouse.setCursor, cur)
    end
end

function App:_rebuildBaseInputStack()
    self.inputStack:clear()
    self.activeModals = {}
    self.activeTool = nil

    -- 1. Bottommost: camera zoom/wheel
    self.inputStack:push({
        id = "camera",
        kind = "camera",
        modal = false,
        cancelPop = false,
        onWheelMoved = function(_x, y)
            self.camera:zoom(y)
            return true
        end,
    })

    -- 2. Clickable world structures (overridden by active_tool and action_bar)
    self.inputStack:push({
        id = "world_selection",
        kind = "world_selection",
        modal = false,
        cancelPop = false,
        onMousePressed = function(x, y, button)
            if button ~= 1 then return false end
            local gx, gy = self.camera:screenPixelToGrid(x, y)
            local eid, def = self.construction:getEntityAt(math.floor(gx), math.floor(gy))
            if eid ~= 0 and def then
                if self.commander then self.commander:clearSelection() end
                self.selectedEntity = eid
                local mode = MilitaryPanels.MODE_BY_PREFAB[def.slug]
                    or ProductionPanels.MODE_BY_PREFAB[def.slug]
                    or EconomyPanels.MODE_BY_PREFAB[def.slug]
                if mode and self.actionBar:hasPanel(mode) then
                    self.actionBar:setMode(mode)
                end
                return true
            end
            if self.selectedEntity ~= 0 then
                self.selectedEntity = 0
                self.actionBar:setMode("build")
            end
            return false
        end,
        onCancel = function()
            if self.selectedEntity ~= 0 then
                self.selectedEntity = 0
                self.actionBar:setMode("build")
                return false
            end
            if self.actionBar.mode ~= "build" then
                self.actionBar:setMode("build")
                return false
            end
            self:openPauseModal()
            return false
        end,
    })

    -- 3. Commander unit selection & right-click orders (above world_selection, below active_tool & action_bar)
    if self.inGame and self.commander then
        self.inputStack:push(self.commander:toInputLayer())
    end

    -- 4. Diegetic ActionBar HUD (captures pointer inside bar; lets Escape fall through to active_tool)
    if self.inGame then
        self.inputStack:push(self.actionBar:toInputLayer(self.widgets))
        self:_syncSiegeHudLayer()
    end
    self:_syncCursor()
end

function App:_insertToolLayer(layer)
    self.inputStack:remove("active_tool")
    -- Keep active_tool strictly BELOW action_bar so ActionBar clicks always win over world placement.
    local layers = self.inputStack.layers
    local insertIdx = #layers + 1
    for i = 1, #layers do
        if layers[i].id == "action_bar" or layers[i].modal then
            insertIdx = i
            break
        end
    end
    table.insert(layers, insertIdx, layer)
end

function App:clearActiveTool()
    self.activeTool = nil
    self.inputStack:remove("active_tool")
    self.actionBar:setActiveToolState(nil, false)
    self:_syncCursor()
end

function App:selectBuildTool(prefabSlug)
    local def = Prefabs.getBySlug(prefabSlug)
    if not def then
        self.actionBar:showWarning("Unknown structure: " .. tostring(prefabSlug), 2.5)
        return nil
    end
    if self.activeTool and self.activeTool.prefabSlug == def.slug then
        self:clearActiveTool()
        return nil
    end
    local toolOpts = {
        construction = self.construction,
        camera = self.camera,
        terrainView = self.terrainView,
        spriteRenderer = self.spriteRenderer,
        prefabSlug = def.slug,
        onPlaced = function()
            self.actionBar:showWarning("Placed " .. def.slug, 1.2)
        end,
        onError = function(reason)
            self.actionBar:showWarning(reason, 2.5)
        end,
        onCancel = function()
            self:clearActiveTool()
        end,
    }
    local tool = def.linearDraggable and WallDragTool.new(toolOpts) or BuildTool.new(toolOpts)
    self.activeTool = tool
    self.actionBar:setActiveToolState(def.slug, false)
    self:_insertToolLayer(tool:toInputLayer())
    self:_syncCursor()
    return tool
end

function App:selectDemolishTool()
    if self.activeTool and self.activeTool.kind == "demolish_tool" then
        self:clearActiveTool()
        return nil
    end
    local tool = DemolishTool.new({
        construction = self.construction,
        camera = self.camera,
        terrainView = self.terrainView,
        onDemolished = function(info)
            if info and info.def then
                self.actionBar:showWarning("Demolished " .. info.def.slug, 1.4)
            end
        end,
        onError = function(reason)
            self.actionBar:showWarning(reason, 2.2)
        end,
        onCancel = function()
            self:clearActiveTool()
        end,
    })
    self.activeTool = tool
    self.actionBar:setActiveToolState(nil, true)
    self:_insertToolLayer(tool:toInputLayer())
    self:_syncCursor()
    return tool
end

function App:pushModal(modalObj)
    self.activeModals[modalObj.id] = modalObj
    self.inputStack:push(modalObj:toInputLayer(self.widgets))
    self.widgets:clearFocus()
end

function App:popModal(id)
    local popped = self.inputStack:pop(id)
    if popped then
        self.activeModals[popped.id] = nil
    end
    self.widgets:clearFocus()
    return popped
end

function App:openMainMenu()
    self.inGame = false
    self.clock:setPaused(true)
    self:_rebuildBaseInputStack()
    local menu = MainMenu.new({
        onFreebuild = function() self:openFreebuildModal() end,
        onCampaign = function() self:openCampaignModal() end,
        onLoadGame = function() self:openLoadSaveModal("load") end,
        onSettings = function() self:openSettingsModal() end,
        onQuit = function()
            if love and love.event and love.event.quit then
                love.event.quit(0)
            end
        end,
    })
    self.mainMenu = menu
    self:pushModal(menu)
end

function App:openFreebuildModal()
    local modal = FreebuildModal.new({
        preset = self.currentPreset,
        seed = self.currentSeed,
        biome = self.currentBiome or "river_valley",
        chunks = self.world.chunksW,
        raidsEnabled = self.raidsEnabled,
        lordSlug = self.rivalLordSlug,
        onStart = function(cfg)
            self:startFreebuild(cfg)
        end,
        onClose = function()
            self:popModal("freebuild_modal")
        end,
    })
    self:pushModal(modal)
end

function App:openCampaignModal()
    local modal = CampaignModal.new({
        locale = self.locale,
        onLaunch = function(slug, def)
            self:startCampaignMission(slug, def)
        end,
        onClose = function()
            self:popModal("campaign_modal")
        end,
    })
    self:pushModal(modal)
end

function App:openLoadSaveModal(mode)
    local modal = LoadSaveModal.new({
        mode = mode,
        defaultSlot = self.activeMissionSlug or (self.currentPreset .. "_" .. tostring(self.currentSeed)),
        onSave = function(slotName)
            local ok, infoOrErr = self:saveToSlot(slotName)
            local m = self.activeModals["load_save_modal"]
            if m then
                if ok then
                    m:setStatus("Saved to '" .. tostring(slotName) .. "'.", false)
                    m:refresh()
                else
                    m:setStatus("Save failed: " .. tostring(infoOrErr), true)
                end
            end
        end,
        onLoad = function(slotName)
            local ok, err = self:loadFromSlot(slotName)
            if ok then
                self:popModal("load_save_modal")
                self:popModal("pause_modal")
                self:popModal("main_menu")
                self.inGame = true
                self:_rebuildBaseInputStack()
                local ended = self.missions and (self.missions.status == "victory" or self.missions.status == "defeat")
                self.clock:setPaused(ended == true)
                self.actionBar:showWarning("Loaded '" .. tostring(slotName) .. "'.", 2.0)
            else
                local m = self.activeModals["load_save_modal"]
                if m then
                    m:setStatus("Load failed: " .. tostring(err), true)
                end
            end
        end,
        onClose = function()
            self:popModal("load_save_modal")
        end,
    })
    self:pushModal(modal)
end

function App:openPauseModal()
    if self.activeModals["pause_modal"] then
        self:popModal("pause_modal")
        return
    end
    local prevPaused = self.clock:isPaused()
    self.clock:setPaused(true)
    local modal = PauseModal.new({
        onResume = function()
            self:popModal("pause_modal")
            self.clock:setPaused(prevPaused)
        end,
        onSave = function() self:openLoadSaveModal("save") end,
        onLoad = function() self:openLoadSaveModal("load") end,
        onSettings = function() self:openSettingsModal() end,
        onRestart = function()
            self:popModal("pause_modal")
            self:restartSession()
        end,
        onMainMenu = function()
            self:openMainMenu()
        end,
        onQuit = function()
            if love and love.event and love.event.quit then
                love.event.quit(0)
            end
        end,
    })
    self:pushModal(modal)
end

function App:openSettingsModal()
    local modal = SettingsModal.new({
        config = self.config,
        keybinds = self.keybinds,
        onApplyAudio = function(snd)
            local master = math.max(0, math.min(100, snd.master or 100)) / 100
            if love and love.audio and love.audio.setVolume then
                pcall(love.audio.setVolume, master)
            end
        end,
        onApplyInterface = function(iface, cam)
            self.theme:setUserScale(iface.uiScale or 1.0)
            self.theme:computeScale(self.camera.screenW, self.camera.screenH)
            self.widgets.showTooltips = iface.showTooltips ~= false
            self.camera.enableEdgePan = cam.moveMouseToEdgesToPan ~= false
            self.camera.enableRightDrag = cam.holdRightButtonToPan ~= false
            self.camera.enableWASDPan = cam.panCameraWithWASD ~= false
            self.camera.enableArrowPan = cam.panCameraWithArrowKeys ~= false
            if self.locale and iface.language then
                self.locale:loadLanguage(iface.language)
            end
        end,
        onClose = function()
            self:popModal("settings_modal")
        end,
    })
    self:pushModal(modal)
end

function App:_reallocateWorld(chunksW, chunksH)
    if self.world.chunksW == chunksW and self.world.chunksH == chunksH then
        return
    end
    local stack = createWorldStack(chunksW, chunksH, self.quads, 1, self.currentSeed, self.currentBiome, self.audio)
    self.world = stack.world
    self.terrainView = stack.terrainView
    self.spatial = stack.spatial
    self.navSurface = stack.navSurface
    self.pathPool = stack.pathPool
    self.pathfinder = stack.pathfinder
    self.kinematics = stack.kinematics
    self.construction = stack.construction
    self.storage = stack.storage
    self.ledger = stack.ledger
    self.civic = stack.civic
    self.tradeLevies = stack.tradeLevies
    self.jobs = stack.jobs
    self.production = stack.production
    self.extraction = stack.extraction
    self.fortifications = stack.fortifications
    self.combat = stack.combat
    self.siegeUnits = stack.siegeUnits
    self.siegeAI = stack.siegeAI
    self.missions = stack.missions
    self.ambienceRef = stack.ambienceRef
    self:_initCommander()
    self:_initActionBar()
    self:_initPhase8Bindings()
    self.spriteRenderer:allocateChunks(chunksW, chunksH)
    self.camera:setWorldSize(self.world.worldW, self.world.worldH)
end

placeNearSpawn = function(construction, prefabSlug, anchorGx, anchorGy, maxRadius)
    for r = 0, (maxRadius or 18) do
        for dy = -r, r do
            for dx = -r, r do
                if r == 0 or math.abs(dx) == r or math.abs(dy) == r then
                    local gx, gy = anchorGx + dx, anchorGy + dy
                    local eid = construction:place(prefabSlug, gx, gy, {
                        ignoreCost = true,
                        allowUnbuildable = true,
                        skipStarterFlow = true,
                    })
                    if eid ~= 0 then
                        return eid, gx, gy
                    end
                end
            end
        end
    end
    return 0, anchorGx, anchorGy
end

function App:setupStarterEstate(opts)
    local cfg = opts or {}
    local meta = self.mapMeta
    local sx = (meta and meta.spawnGx) or math.floor(self.world.worldW * 0.5)
    local sy = (meta and meta.spawnGy) or math.floor(self.world.worldH * 0.5)

    local ks = self.civic:ensureState(1, {
        gold = cfg.startGold or 1000,
        popularity = cfg.startPopularity or 50,
        month = cfg.startDate and cfg.startDate.month or 3,
        year = cfg.startDate and cfg.startDate.year or 1000,
        biome = self.currentBiome or (meta and meta.biome) or "river_valley",
        seed = self.currentSeed,
    })
    ks.gold = math.floor(cfg.startGold or 1000)
    self.civic:setPopularityImmediate(1, cfg.startPopularity or 50)
    self.tradeLevies:ensureFiefs(1)

    local startRes = cfg.startResources or { wood = 120, stone = 40, wheat = 0, iron = 0, flour = 0, hop = 0, tar = 0, ale = 0 }
    local startFood = cfg.startFood or { apples = 15, bread = 30, cheese = 0, meat = 0 }
    local startWep = cfg.startWeapon or {}
    local startPop = cfg.startPopulation
    if startPop == nil then startPop = 5 end
    local cpx, cpy = sx + 1, sy + 5

    if cfg.spawnPrebuilt == false then
        self._pendingStarter = {
            startResources = startRes,
            startFood = startFood,
            startWeapon = startWep,
            startPopulation = startPop,
            spawnLord = cfg.spawnLord,
            depositedRes = false,
            depositedFood = false,
        }
    else
        self._pendingStarter = nil
        placeNearSpawn(self.construction, "WoodenKeep", sx - 3, sy - 3, 20)
        local _, acpx, acpy = placeNearSpawn(self.construction, "Campfire", sx + 1, sy + 5, 20)
        cpx, cpy = acpx, acpy
        placeNearSpawn(self.construction, "Stockpile", sx + 5, sy - 2, 20)
        placeNearSpawn(self.construction, "Granary", sx + 5, sy + 4, 20)
        placeNearSpawn(self.construction, "Armoury", sx - 8, sy + 2, 20)
        self:_depositStarterTables(startRes, startFood, startWep)
        for i = 1, startPop do
            self.civic:spawnPeasant(1, cpx + ((i - 1) % 3) - 1, cpy + math.floor((i - 1) / 3))
        end
        if cfg.spawnLord ~= false and self.siegeUnits then
            self.siegeUnits:spawnUnit("Lord", 1, sx, sy + 2)
        end
    end
    self.jobs:ensureWorkplaces(1)
    self.extraction:seedHerds(sx, sy)
    self.extraction:spawnAmbientPopulation(cpx, cpy, 4)
    if self.ambience then
        self.ambience:snapToCurrent()
        self.ambience:seedBirds(sx, sy, 4)
    end
    self.ledger:rebuild()
    self.civic:recomputeFactors(1)
    self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial)
    self.world:clearDirtyTiles()
    self.world:clearDirtyChunks()
end

function App:startFreebuild(cfg)
    local opts = cfg or {}
    local chunks = opts.chunks or self.world.chunksW
    self:_reallocateWorld(chunks, chunks)
    self.currentBiome = opts.biome
    self.raidsEnabled = opts.raidsEnabled == true
    self.rivalLordSlug = opts.lordSlug or "baron_rickard"
    self.activeMissionSlug = nil
    self._gold = 1000
    self._popularity = 50
    self.inGame = true
    self:generateWorld(opts.preset or self.currentPreset, opts.seed or self.currentSeed)
    local useStarterFlow = opts.requireStarterFlow
    if useStarterFlow == nil then
        useStarterFlow = (not self.headless) and (opts.prebuiltEstate ~= true)
    end
    self.construction.requireStarterFlow = useStarterFlow
    self:setupStarterEstate({
        startGold = 1000,
        startPopularity = 50,
        startPopulation = 5,
        spawnPrebuilt = not useStarterFlow,
    })
    if self.missions then
        self.missions:startFreebuildEndless(self.rivalLordSlug, self.raidsEnabled, { seed = self.currentSeed })
    end
    self:_rebuildBaseInputStack()
    if useStarterFlow then
        self:selectBuildTool("WoodenKeep")
        if self.actionBar then
            self.actionBar:showWarning("Place your Wooden Keep to found your castle.", 3.5)
        end
    end
    if self.audio then
        self.audio:setPlaylist("peaceful")
    end
    self.clock:setPaused(false)
end

function App:startCampaignMission(slug, def)
    local mDef = def
    if not mDef then
        local MissionsData = require("src.data.missions")
        mDef = MissionsData.getBySlug(slug)
    end
    self.currentBiome = (mDef and mDef.biome) or nil
    if mDef and mDef.chunksWide and mDef.chunksHigh then
        self:_reallocateWorld(mDef.chunksWide, mDef.chunksHigh)
    end
    self.activeMissionSlug = slug
    self.raidsEnabled = slug:sub(1, 8) == "military" or slug == "mission_raid_test"
    self.rivalLordSlug = (mDef and mDef.lordId) or "baron_rickard"
    self._gold = (mDef and mDef.startGold) or 1000
    self._popularity = (mDef and mDef.startPopularity) or 50
    self.inGame = true
    self:generateWorld(self.raidsEnabled and "fernhaven" or "grasslands", self.currentSeed)
    self:setupStarterEstate(mDef or { startGold = 1000, startPopularity = 50, startPopulation = 5 })
    if self.missions then
        self.missions:startMission(slug, { seed = self.currentSeed })
    end
    self:_rebuildBaseInputStack()
    self.clock:setPaused(false)
    self.actionBar:showWarning("Started " .. tostring(slug), 2.5)
end

function App:saveToSlot(slotName)
    local meta = {
        preset = self.currentPreset,
        biome = self.currentBiome or (self.mapMeta and self.mapMeta.biome) or "",
        raidsEnabled = self.raidsEnabled and "1" or "0",
        rivalLordSlug = self.rivalLordSlug or "",
    }
    if self.extraction and self.extraction.exportMeta then
        for k, v in pairs(self.extraction:exportMeta()) do
            meta[k] = v
        end
    end
    if self.missions then
        for k, v in pairs(self.missions:exportMeta()) do
            meta[k] = v
        end
    else
        meta.mission = self.activeMissionSlug or ""
    end
    if self.siegeAI then
        for k, v in pairs(self.siegeAI:exportMeta()) do
            meta[k] = v
        end
    end
    return Save.save(self.world, slotName, {
        tick = self.clock:getTick(),
        seed = self.currentSeed,
        meta = meta,
    })
end

function App:loadFromSlot(slotName)
    local decoded, err = Save.readDecoded(slotName)
    if not decoded then
        return false, err
    end
    local hdr = decoded.header
    if hdr and hdr.chunksW and hdr.chunksH then
        self:_reallocateWorld(hdr.chunksW, hdr.chunksH)
    end
    local applied, aerr = Save.applyToWorld(decoded, self.world, {
        clock = self.clock,
        terrainView = self.terrainView,
        spatial = self.spatial,
        navSurface = self.navSurface,
        pathPool = self.pathPool,
        pathfinder = self.pathfinder,
        dualGrid = self.dualGrid,
        spriteRenderer = self.spriteRenderer,
        storage = self.storage,
        ledger = self.ledger,
        civic = self.civic,
    })
    if not applied then
        return false, aerr
    end

    local meta = decoded.meta or {}
    self.selectedEntity = 0
    if self.commander then self.commander:clearSelection() end
    self:clearActiveTool()
    if self.combat and self.combat.resetCounters then self.combat:resetCounters() end
    if self.jobs and self.jobs.reset then self.jobs:reset() end
    if self.extraction and self.extraction.reset then self.extraction:reset() end
    if self.siegeAI then self.siegeAI:reset() end
    if self.missions then self.missions:reset() end
    if self.ambience then self.ambience:reset() end

    self.currentSeed = (hdr and hdr.seed) or self.currentSeed
    self.currentPreset = (meta.preset and meta.preset ~= "") and meta.preset or self.currentPreset
    self.currentBiome = (meta.biome and meta.biome ~= "") and meta.biome or nil
    self.raidsEnabled = meta.raidsEnabled == "1"
    self.rivalLordSlug = (meta.rivalLordSlug and meta.rivalLordSlug ~= "") and meta.rivalLordSlug or self.rivalLordSlug
    self.activeMissionSlug = (meta.mission and meta.mission ~= "") and meta.mission or nil

    if self.extraction and self.extraction.importMeta then self.extraction:importMeta(meta) end
    if self.siegeAI then self.siegeAI:importMeta(meta) end
    if self.missions then
        self.missions:importMeta(meta)
        if self.siegeAI and self.siegeAI.mode == "scripted" and self.missions.activeDef then
            self.siegeAI:restoreScriptedWaves(self.missions.activeDef)
        end
    end
    if self.ambience then
        self.ambience:adoptBirds()
        self.ambience:snapToCurrent()
    end
    self:_syncSiegeHudLayer()
    self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial)
    self.world:clearDirtyTiles()
    self.world:clearDirtyChunks()
    return true, {
        header = hdr,
        meta = meta,
        slot = slotName,
    }
end

function App:generateWorld(preset, seed)
    local nextPreset = preset or self.currentPreset
    local nextSeed = seed or self.currentSeed
    self.currentPreset = nextPreset
    self.currentSeed = nextSeed

    self.selectedEntity = 0
    if self.commander then self.commander:clearSelection() end
    if self.actionBar then self:clearActiveTool() end
    if self.combat and self.combat.resetCounters then self.combat:resetCounters() end
    if self.jobs and self.jobs.reset then self.jobs:reset() end
    if self.extraction and self.extraction.reset then self.extraction:reset(nextSeed) end
    if self.ambience then self.ambience:reset(nextSeed) end
    if self.siegeAI then self.siegeAI:reset(nextSeed) end
    if self.missions then self.missions:reset() end

    self.mapMeta = MapGen.generate(self.world, self.terrainView, {
        preset = nextPreset,
        seed = nextSeed,
        biome = self.currentBiome,
        quads = self.quads,
        clearWorld = true,
    })
    self.spatial:rebuildAll()
    self.navSurface:rebuildAll(self.spatial)
    self.pathPool:clear()
    self.pathfinder:clear()
    self.dualGrid:clear()
    self.dualGrid:ensureResources(self.terrainView, self.camera.isoX, self.camera.isoY)
    self.spriteRenderer:allocateChunks(self.world.chunksW, self.world.chunksH)
    self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial)
    self.world:clearDirtyTiles()
    self.world:clearDirtyChunks()
    self.civic:resetCache()
    if self.storage and self.storage.bumpVersion then self.storage:bumpVersion() end
    self.ledger:markDirty()
    self.camera:setWorldSize(self.world.worldW, self.world.worldH)
    self.camera:centerOnTile(self.mapMeta.spawnGx, self.mapMeta.spawnGy, 0.0)
    self.clock:reset(0)
end

function App:load()
    if love and love.graphics and love.graphics.setBackgroundColor then
        love.graphics.setBackgroundColor(26 / 255, 26 / 255, 26 / 255, 1)
    end
    self._stepFn = function(fixedDt, tick)
        self.world:step(fixedDt, tick)
    end
    self:generateWorld(self.currentPreset, self.currentSeed)

    if not self.headless then
        self.cursor = loadCursor(App.NORMAL_CURSOR_PATH, 2, 2)
        self.destroyCursor = loadCursor(App.DESTROY_CURSOR_PATH, 10, 10)
        if self.cursor and love and love.mouse and love.mouse.setCursor then
            pcall(love.mouse.setCursor, self.cursor)
        end
    end

    if self.startInGame then
        self.inGame = true
        self:setupStarterEstate({ startGold = 1000, startPopularity = 50, startPopulation = 5 })
        self:_rebuildBaseInputStack()
        self.clock:setPaused(false)
    else
        self:openMainMenu()
    end

    self.loaded = true
end

function App:update(dt, input)
    if not self.loaded then
        return
    end
    local delta = dt or 0
    if delta > 0 then
        local instFps = 1.0 / delta
        self.fpsSmooth = self.fpsSmooth == 0 and instFps or (self.fpsSmooth * 0.9 + instFps * 0.1)
    end

    self.actionBar:update(delta)
    if self.siegeHud then
        self.siegeHud:update(delta)
    end

    if not self.inputStack:hasModal() then
        self.camera:update(delta, input)
    end

    if self.inGame then
        self.clock:advance(delta, self._stepFn)
        if self.ambience then
            self.ambience:update(delta, self.camera.screenW, self.camera.screenH, false)
        end
        self:_syncSiegeHudLayer()
    end
    self.spatial:sync()

    if self.world.dirtyTileCount > 0 then
        self.navSurface:sync(self.spatial)
    end
    -- Mark chunks with actively moving units dirty so sub-tick interpolation renders smoothly
    local motPool = self.world.pools.Motion
    local posPool = self.world.pools.Position
    if motPool ~= nil and posPool ~= nil and motPool.count > 0 then
        for i = 0, motPool.count - 1 do
            if motPool.data[i].state == Kinematics.STATE_MOVING then
                local pos = posPool:get(motPool.denseToEid[i])
                if pos ~= nil then
                    self.world:markChunkDirty(math.floor(pos.gx / 32), math.floor(pos.gy / 32))
                end
            end
        end
    end
    if self.world.dirtyChunkCount > 0 then
        local alpha = (self.clock and self.clock.getAlpha) and self.clock:getAlpha() or 1.0
        self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial, alpha)
        self.world:clearDirtyTiles()
        self.world:clearDirtyChunks()
    end

    if self.audio then
        if self.inGame and self.siegeAI and self.siegeAI:getActiveEnemyCount() > 0 then
            self.audio:setPlaylist("combat")
        elseif self.inGame then
            self.audio:setPlaylist("peaceful")
        else
            self.audio:setPlaylist("menu")
        end
        self.audio:update(delta)
    end

    self.dualGrid:update(delta)
    self.spriteRenderer:update(delta)
end

function App:draw()
    if self.headless or not self.loaded or not love or not love.graphics then
        return 0
    end

    local sw, sh = self.camera.screenW, self.camera.screenH
    local drawCalls = 0

    if self.inGame or not self.activeModals["main_menu"] then
        local usePost = self.usePostGrade or self.camera.scale >= 2.1 or (self.inGame and self.clock:isPaused() and not self.inputStack:hasModal())
        local postActive = false
        if usePost then
            postActive = PostShader.setBuffer("render", self.dualGrid:getDepthClearValue())
        end

        local scale = self.camera.scale
        local viewBounds = self.camera:getViewBounds(160, 220)

        love.graphics.push()
        love.graphics.translate(math.floor(sw * 0.5), math.floor(sh * 0.5))
        love.graphics.scale(scale, scale)
        love.graphics.translate(-self.camera.viewX, -self.camera.viewY)

        local terrainDraws = self.dualGrid:draw(self.terrainView, viewBounds, self.camera.isoX, self.camera.isoY)
        local spriteDraws = self.spriteRenderer:draw(self.terrainView, self.dualGrid, self.camera)
        if self.inGame and self.commander then
            self.commander:drawWorld()
        end
        if self.activeTool and self.activeTool.drawWorld then
            self.activeTool:drawWorld(self.theme)
        end
        self.debugOverlay:draw(self.terrainView, self.camera)

        love.graphics.pop()

        if postActive then
            if self.clock:isPaused() then
                PostShader.addTiltshift(12)
            elseif self.camera.scale >= 2.1 then
                PostShader.addTiltshift(4)
            end
            if self.usePostGrade then
                local cal = self.civic and self.civic:getCalendar(1) or nil
                if cal and cal.season then
                    self.season = cal.season
                end
                PostShader.applyPostGrade(self.season, self.dualGrid.snowAmount)
            else
                PostShader.draw()
            end
        end
        local selSet
        if self.commander and self.commander.selected and #self.commander.selected > 0 then
            selSet = {}
            for i = 1, #self.commander.selected do
                selSet[self.commander.selected[i]] = true
            end
        end
        local overlayDraws = self.spriteRenderer:drawOverlays(self.world, self.terrainView, self.camera, {
            selectedSet = selSet,
            fortifications = self.fortifications,
        })
        drawCalls = terrainDraws + spriteDraws + overlayDraws
    end

    -- Draw UI frame (ActionBar + active tool labels + stacked modals)
    local mx, my = self.widgets.mouseX, self.widgets.mouseY
    if love.mouse and love.mouse.getPosition then
        mx, my = love.mouse.getPosition()
    end
    self.widgets:beginFrame(mx, my)

    if self.inGame then
        if self.ambience then
            self.ambience:drawScreen(sw, sh)
        end
        self:drawStatusHud()
        if self.commander then
            self.commander:drawScreen()
        end
        if self.activeTool and self.activeTool.drawScreen then
            self.activeTool:drawScreen(self.widgets, sw, sh)
        end
        self.actionBar:draw(self.widgets, sw, sh)
        if self.siegeHud then
            self.siegeHud:draw(self.widgets, sw, sh)
        end
    end

    local layers = self.inputStack.layers
    for i = 1, #layers do
        local layer = layers[i]
        local modal = self.activeModals[layer.id]
        if modal and modal.draw then
            modal:draw(self.widgets, sw, sh)
        end
    end

    self.widgets:endFrame()
    self.widgets:drawTooltip(sw, sh)

    return drawCalls
end

function App:drawStatusHud()
    if not love or not love.graphics or not love.graphics.print then
        return
    end
    local meta = self.mapMeta
    local cx, cy = self.camera:screenToIso(self.camera.viewX, self.camera.viewY)
    local fps = (love.timer and love.timer.getFPS) and love.timer.getFPS() or math.floor(self.fpsSmooth + 0.5)
    local stats = self.spriteRenderer:getChunkStats()

    love.graphics.push("all")
    love.graphics.setColor(0, 0, 0, 0.52)
    love.graphics.rectangle("fill", 10, 10, 420, 56, 4, 4)
    love.graphics.setColor(0.95, 0.93, 0.88, 1)
    love.graphics.print(string.format(
        "FPS: %d  |  Tick: %d (30 Hz%s)  |  Zoom: %.2fx",
        fps, self.clock:getTick(), self.clock:isPaused() and " PAUSED" or "", self.camera.scale
    ), 18, 16)
    if meta then
        love.graphics.print(string.format(
            "Map: %s (seed %d)  %dx%d  |  Tile: %.0f, %.0f  |  Ents: %d  Sprites: %d",
            meta.preset, meta.seed, meta.worldW, meta.worldH, cx, cy,
            self.world:getAliveCount(), stats.totalInstances
        ), 18, 36)
    end
    love.graphics.pop()
end

function App:mousepressed(x, y, button, istouch, presses)
    return self.inputStack:mousepressed(x, y, button, istouch, presses)
end

function App:mousereleased(x, y, button, istouch, presses)
    return self.inputStack:mousereleased(x, y, button, istouch, presses)
end

function App:mousemoved(x, y, dx, dy, istouch)
    return self.inputStack:mousemoved(x, y, dx, dy, istouch)
end

function App:textinput(text)
    return self.inputStack:textinput(text)
end

function App:keypressed(key, scancode, isRepeat)
    local handled = self.inputStack:keypressed(key, scancode, isRepeat)
    if handled then
        return true
    end
    if isRepeat or not self.inGame then
        return false
    end

    local kb = self.keybinds
    if kb:matches("pause", key) then
        self.clock:setPaused(not self.clock:isPaused())
    elseif kb:matches("speed_1", key) then
        self.clock:setPaused(false); self.clock:setSpeed(1)
    elseif kb:matches("speed_2", key) then
        self.clock:setPaused(false); self.clock:setSpeed(2)
    elseif kb:matches("speed_4", key) then
        self.clock:setPaused(false); self.clock:setSpeed(4)
    elseif kb:matches("speed_10", key) then
        self.clock:setPaused(false); self.clock:setSpeed(10)
    elseif kb:matches("demolish", key) then
        self:selectDemolishTool()
    elseif kb:matches("cat_castle", key) then
        self.actionBar:selectGroup("castle")
    elseif kb:matches("cat_industry", key) then
        self.actionBar:selectGroup("industry")
    elseif kb:matches("cat_farms", key) then
        self.actionBar:selectGroup("farms")
    elseif kb:matches("cat_town", key) then
        self.actionBar:selectGroup("town")
    elseif kb:matches("cat_military", key) then
        self.actionBar:selectGroup("military")
    elseif kb:matches("toggle_ledger", key) then
        self:toggleLedgerOverlay()
    elseif kb:matches("snap_raid", key) then
        self:snapCameraToRaid()
    elseif kb:matches("quick_save", key) then
        local ok, infoOrErr = self:saveToSlot("quicksave")
        self.actionBar:showWarning(ok and "Quicksaved!" or ("Save failed: " .. tostring(infoOrErr)), 2.0)
    elseif kb:matches("quick_load", key) then
        local ok, err = self:loadFromSlot("quicksave")
        self.actionBar:showWarning(ok and "Quickloaded!" or ("Load failed: " .. tostring(err)), 2.0)
    elseif kb:matches("preset_fernhaven", key) then
        self:generateWorld("fernhaven", self.currentSeed)
    elseif kb:matches("preset_grasslands", key) then
        self:generateWorld("grasslands", self.currentSeed)
    elseif kb:matches("new_seed", key) then
        self:generateWorld(self.currentPreset, self.currentSeed + 97)
    elseif kb:matches("toggle_debug_view", key) then
        self.dualGrid:setDebugView((self.dualGrid.debugView + 1) % 9)
    elseif kb:matches("toggle_grid", key) then
        self.debugOverlay:toggle()
    else
        return false
    end
    return true
end

function App:wheelmoved(x, y)
    return self.inputStack:wheelmoved(x, y)
end

function App:resize(width, height)
    self.camera:setScreenSize(width, height)
    self.theme:computeScale(width, height)
    PostShader.refreshScreenSize()
end

function App:quit()
    if self.ambience then self.ambience:clearBirds() end
    self.inputStack:clear()
    self.dualGrid:clear()
    self.spriteRenderer:destroy()
    self.theme:clearCaches()
    PostShader.release()
    self.cursor = nil
    self.destroyCursor = nil
end

return App
