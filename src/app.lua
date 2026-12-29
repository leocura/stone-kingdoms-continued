-- Phase 2 unified application shell: 100% FFI ECS world + Dual-Grid SDF terrain +
-- DerivedSpatialSystem + ProceduralMapGen + Camera + WorldSpriteRenderer + minimal status HUD.
-- Zero _G mutations.

local Clock = require("src.core.clock")
local World = require("src.ecs.world")
local Quads = require("src.assets.quads")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local DualGridRenderer = require("src.terrain.DualGridRenderer")
local TerrainDebugOverlay = require("src.terrain.TerrainDebugOverlay")
local Spatial = require("src.sim.spatial")
local MapGen = require("src.sim.mapgen")
local Camera = require("src.render.camera")
local WorldSpriteRenderer = require("src.render.world_renderer")
local PostShader = require("shaders.postshader")

local App = {}
App.__index = App

App.DEFAULT_CHUNKS_W = 8
App.DEFAULT_CHUNKS_H = 8
App.DEFAULT_PRESET = "fernhaven"
App.DEFAULT_SEED = 1337
App.MAX_FPS = 120

local function getScreenDimensions()
    if love and love.graphics and love.graphics.getDimensions then
        return love.graphics.getDimensions()
    end
    return 1280, 720
end

---@param opts? table { chunksW, chunksH, preset, seed, headless, usePostGrade, quads }
---@return table
function App.new(opts)
    local options = opts or {}
    local headless = options.headless == true
    local chunksW = options.chunksW or App.DEFAULT_CHUNKS_W
    local chunksH = options.chunksH or App.DEFAULT_CHUNKS_H
    local screenW, screenH = getScreenDimensions()

    local world = World.new({ chunksW = chunksW, chunksH = chunksH })
    local clock = Clock.new({ hz = Clock.SIM_HZ, speed = 1 })
    local quads = options.quads or Quads.getDefault()
    local terrainView = TerrainChunkView.new(world)
    local spatial = Spatial.new(world)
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
    })
    local debugOverlay = TerrainDebugOverlay.new({ headless = headless })

    return setmetatable({
        headless = headless,
        usePostGrade = options.usePostGrade == true and not headless,
        world = world,
        clock = clock,
        quads = quads,
        terrainView = terrainView,
        spatial = spatial,
        dualGrid = dualGrid,
        spriteRenderer = spriteRenderer,
        camera = camera,
        debugOverlay = debugOverlay,
        mapMeta = nil,
        currentPreset = options.preset or App.DEFAULT_PRESET,
        currentSeed = options.seed or App.DEFAULT_SEED,
        season = "Spring",
        loaded = false,
        cursorImg = nil,
        cursor = nil,
        fpsSmooth = 0,
        _stepFn = nil,
    }, App)
end

function App:generateWorld(preset, seed)
    local nextPreset = preset or self.currentPreset
    local nextSeed = seed or self.currentSeed
    self.currentPreset = nextPreset
    self.currentSeed = nextSeed

    self.mapMeta = MapGen.generate(self.world, self.terrainView, {
        preset = nextPreset,
        seed = nextSeed,
        quads = self.quads,
        clearWorld = true,
    })
    self.spatial:rebuildAll()
    self.dualGrid:clear()
    self.dualGrid:ensureResources(self.terrainView, self.camera.isoX, self.camera.isoY)
    self.spriteRenderer:allocateChunks(self.world.chunksW, self.world.chunksH)
    self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial)
    self.world:clearDirtyTiles()
    self.world:clearDirtyChunks()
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

    if not self.headless and love and love.image and love.mouse and love.filesystem.getInfo("assets/ui/cursor.png") then
        local okImg, imgData = pcall(love.image.newImageData, "assets/ui/cursor.png")
        if okImg and imgData and love.mouse.newCursor then
            local okCur, cur = pcall(love.mouse.newCursor, imgData, 2, 2)
            if okCur and cur then
                self.cursor = cur
                pcall(love.mouse.setCursor, cur)
            end
            if imgData.release then pcall(imgData.release, imgData) end
        end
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

    self.camera:update(delta, input)
    self.clock:advance(delta, self._stepFn)
    self.spatial:sync()

    if self.world.dirtyChunkCount > 0 then
        self.spriteRenderer:syncDirty(self.world, self.terrainView, self.spatial)
        self.world:clearDirtyTiles()
        self.world:clearDirtyChunks()
    end

    self.dualGrid:update(delta)
    self.spriteRenderer:update(delta)
end

function App:draw()
    if self.headless or not self.loaded or not love or not love.graphics then
        return 0
    end

    local usePost = self.usePostGrade or self.camera.scale >= 2.1 or self.clock:isPaused()
    local postActive = false
    if usePost then
        postActive = PostShader.setBuffer("render", self.dualGrid:getDepthClearValue())
    end

    local sw, sh = self.camera.screenW, self.camera.screenH
    local scale = self.camera.scale
    local viewBounds = self.camera:getViewBounds(160, 220)

    love.graphics.push()
    love.graphics.translate(math.floor(sw * 0.5), math.floor(sh * 0.5))
    love.graphics.scale(scale, scale)
    love.graphics.translate(-self.camera.viewX, -self.camera.viewY)

    local terrainDraws = self.dualGrid:draw(self.terrainView, viewBounds, self.camera.isoX, self.camera.isoY)
    local spriteDraws = self.spriteRenderer:draw(self.terrainView, self.dualGrid, self.camera)
    self.debugOverlay:draw(self.terrainView, self.camera)

    love.graphics.pop()

    if postActive then
        if self.clock:isPaused() then
            PostShader.addTiltshift(12)
        elseif self.camera.scale >= 2.1 then
            PostShader.addTiltshift(4)
        end
        if self.usePostGrade then
            PostShader.applyPostGrade(self.season, self.dualGrid.snowAmount)
        else
            PostShader.draw()
        end
    end

    self:drawStatusHud()
    return terrainDraws + spriteDraws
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
    love.graphics.rectangle("fill", 10, 10, 440, 74, 4, 4)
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
    love.graphics.setColor(0.82, 0.85, 0.90, 0.95)
    love.graphics.print(string.format(
        "WASD/Arrows/RDrag: Pan | Wheel: Zoom | F5: Fernhaven | F6: Grasslands | R: Seed | F7: View %d | F8: Grid",
        self.dualGrid.debugView
    ), 18, 56)
    love.graphics.pop()
end

function App:keypressed(key, _scancode, isRepeat)
    if isRepeat then
        return
    end
    if key == "escape" then
        if love and love.event and love.event.quit then
            love.event.quit(0)
        end
    elseif key == "space" then
        self.clock:setPaused(not self.clock:isPaused())
    elseif key == "f5" then
        self:generateWorld("fernhaven", self.currentSeed)
    elseif key == "f6" then
        self:generateWorld("grasslands", self.currentSeed)
    elseif key == "r" then
        self:generateWorld(self.currentPreset, self.currentSeed + 97)
    elseif key == "f7" then
        self.dualGrid:setDebugView((self.dualGrid.debugView + 1) % 9)
    elseif key == "f8" then
        self.debugOverlay:toggle()
    end
end

function App:wheelmoved(_x, y)
    self.camera:zoom(y)
end

function App:resize(width, height)
    self.camera:setScreenSize(width, height)
    PostShader.refreshScreenSize()
end

function App:quit()
    self.dualGrid:clear()
    self.spriteRenderer:destroy()
    PostShader.release()
    self.cursor = nil
end

return App
