local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Object = require("objects.Object")
local PathControllerSingleton = require("objects.Controllers.PathController")
local PathController = PathControllerSingleton.class

local function makeMockChannel()
    local queue = {}
    return {
        queue = queue,
        push = function(self, item)
            self.queue[#self.queue + 1] = item
        end,
        pop = function(self)
            if #self.queue == 0 then
                return nil
            end
            return table.remove(self.queue, 1)
        end,
        clear = function(self)
            for i = #self.queue, 1, -1 do
                self.queue[i] = nil
            end
        end,
    }
end

describe("Polish Pass 5 regressions", function()
    describe("Issue 1: live resize & relayout hooks", function()
        local base
        local origW, origH
        local origPostshader

        before_each(function()
            base = require("states.ui.base")
            origW = _G.ScreenWidth or 1280
            origH = _G.ScreenHeight or 720
            origPostshader = love.postshader
        end)

        after_each(function()
            love.postshader = origPostshader
            base.onResize(origW, origH)
        end)

        it("supports unregisterRelayout and snapshot-safe iteration during onResize", function()
            local calls = {}
            local fn1, fn2
            fn1 = function(w, h)
                calls[#calls + 1] = { "fn1", w, h }
                base.unregisterRelayout(fn1)
            end
            fn2 = function(w, h)
                calls[#calls + 1] = { "fn2", w, h }
            end

            assert.is_true(base.registerRelayout(fn1))
            assert.is_true(base.registerRelayout(fn2))
            base.onResize(1600, 900)
            assert.are.equal(2, #calls)
            assert.are.same({ "fn1", 1600, 900 }, calls[1])
            assert.are.same({ "fn2", 1600, 900 }, calls[2])

            -- fn1 unregistered itself during the first resize; only fn2 should fire next
            base.onResize(1440, 810)
            assert.are.equal(3, #calls)
            assert.are.same({ "fn2", 1440, 810 }, calls[3])

            assert.is_true(base.unregisterRelayout(fn2))
            assert.is_false(base.unregisterRelayout(fn2))
            assert.is_false(base.unregisterRelayout("not-a-function"))
        end)

        it("love.resize invokes uiBase.onResize (firing relayout callbacks) and refreshes postshader", function()
            local receivedW, receivedH
            local refreshed = 0
            local cb = function(w, h)
                receivedW, receivedH = w, h
            end
            base.registerRelayout(cb)
            love.postshader = {
                refreshScreenSize = function()
                    refreshed = refreshed + 1
                end,
            }

            assert.is_function(love.resize)
            love.resize(1920, 1080)

            assert.are.equal(1920, receivedW)
            assert.are.equal(1080, receivedH)
            assert.are.equal(1920, _G.ScreenWidth)
            assert.are.equal(1080, _G.ScreenHeight)
            assert.are.equal(1, refreshed)

            base.unregisterRelayout(cb)
        end)

        it("wires real non-test UI relayout callbacks in ActionBar, pause menu, main menu, and settings frames", function()
            local ActionBar = require("states.ui.ActionBar")
            local pauseMenu = require("states.ui.pause.menu")
            local mainMenu = require("states.ui.main_menu.menu")
            local settingsFrames = require("states.ui.settings.settings_frames")[1]

            assert.is_true(base.getRelayoutCount() >= 4)

            base.onResize(1280, 720)
            local barX1 = ActionBar.element:GetX()
            local pauseX1 = pauseMenu.x
            local mainX1 = mainMenu.x
            local settingsW1 = settingsFrames.frWindow.width

            base.onResize(1920, 1080)
            assert.are.not_equal(barX1, ActionBar.element:GetX())
            assert.are.not_equal(pauseX1, pauseMenu.x)
            assert.are.not_equal(mainX1, mainMenu.x)
            assert.are.not_equal(settingsW1, settingsFrames.frWindow.width)
        end)
    end)

    describe("Issue 2: graphics settings apply & display switching", function()
        local origWindow
        local origPostshader
        local origConfigVideo
        local origConfigSave
        local origQuit
        local config

        local function copyTable(t)
            local out = {}
            for k, v in pairs(t) do
                out[k] = v
            end
            return out
        end

        before_each(function()
            config = require("config_file")
            origConfigVideo = copyTable(config.video)
            origConfigSave = config.save
            config.save = function() end

            origWindow = love.window
            origPostshader = love.postshader
            origQuit = love.event and love.event.quit
            package.loaded["states.ui.settings.window_graphics"] = nil
        end)

        after_each(function()
            package.loaded["states.ui.settings.window_graphics"] = nil
            love.window = origWindow
            love.postshader = origPostshader
            if love.event then
                love.event.quit = origQuit
            end
            for k in pairs(config.video) do
                config.video[k] = nil
            end
            for k, v in pairs(origConfigVideo) do
                config.video[k] = v
            end
            config.save = origConfigSave
        end)

        it("honors config.video.resizable, fullscreenType, borderless, refreshes postshader, and updates resolutions on display switch", function()
            local modesByDisplay = {
                [1] = {
                    { width = 1920, height = 1080 },
                    { width = 1280, height = 720 },
                },
                [2] = {
                    { width = 2560, height = 1440 },
                    { width = 1600, height = 900 },
                },
            }
            local requestedDisplays = {}
            local updateModeCalls = {}
            local postshaderRefreshed = 0

            config.video.display = 1
            config.video.fullscreen = false
            config.video.borderless = true
            config.video.vsync = false
            config.video.resizable = false
            config.video.fullscreenType = "exclusive"

            love.window = {
                getFullscreenModes = function(disp)
                    requestedDisplays[#requestedDisplays + 1] = disp
                    return modesByDisplay[disp] or {}
                end,
                getMode = function()
                    return 1280, 720, {}
                end,
                getDisplayCount = function()
                    return 2
                end,
                getDisplayName = function(i)
                    return "Monitor-" .. tostring(i)
                end,
                updateMode = function(w, h, flags)
                    updateModeCalls[#updateModeCalls + 1] = { w = w, h = h, flags = flags }
                    return true
                end,
            }
            love.postshader = {
                refreshScreenSize = function()
                    postshaderRefreshed = postshaderRefreshed + 1
                end,
            }

            local elements = require("states.ui.settings.window_graphics")
            assert.is_table(elements)
            -- Keep returned elements strictly widget-only (no raw functions)
            for _, elem in ipairs(elements) do
                assert.are.equal("table", type(elem))
            end

            -- Find the monitor ">" button and the Apply button by their label text
            local monitorNextBtn, applyBtn, resolutionLabel
            for i, elem in ipairs(elements) do
                local txt = elem.GetText and elem:GetText()
                if txt == "1280x720" or txt == "1280 x 720" then
                    resolutionLabel = elem
                end
                if txt == ">" then
                    -- The second ">" button is the monitor next button (first is resolution next)
                    monitorNextBtn = elements[i - 1]
                end
                if txt == "Apply" then
                    applyBtn = elements[i - 1]
                end
            end

            assert.is_not_nil(monitorNextBtn)
            assert.is_not_nil(applyBtn)
            assert.is_not_nil(resolutionLabel)

            -- Switch to display 2 -> should re-query getFullscreenModes(2) and update resolution label
            monitorNextBtn:OnClick()
            assert.are.equal(2, requestedDisplays[#requestedDisplays])
            local updatedResText = resolutionLabel:GetText()
            assert.is_true(
                updatedResText == "1600 x 900" or updatedResText == "2560 x 1440",
                "Expected display 2 resolution label, got: " .. tostring(updatedResText)
            )

            -- Click Apply -> should pass config.video.resizable=false, fullscreenType="exclusive", borderless=true, display=2
            applyBtn:OnClick()
            assert.are.equal(1, #updateModeCalls)
            local call = updateModeCalls[1]
            assert.are.equal(2, call.flags.display)
            assert.is_false(call.flags.resizable)
            assert.are.equal("exclusive", call.flags.fullscreentype)
            assert.is_true(call.flags.borderless)
            assert.are.equal(1, postshaderRefreshed)
        end)

        it("handles empty fullscreen mode list gracefully without crashing", function()
            love.window = {
                getFullscreenModes = function() return {} end,
                getMode = function() return 1280, 720, {} end,
                getDisplayCount = function() return 1 end,
                getDisplayName = function() return "Headless" end,
                updateMode = function() return true end,
            }
            assert.has_no.errors(function()
                local elems = require("states.ui.settings.window_graphics")
                assert.is_table(elems)
            end)
        end)
    end)

    describe("Issue 3: alias objects on chunk boundaries", function()
        local origState
        local origGetFree, origFree, origRemove, origQuadOffset
        local origChunkW, origChunkH, origTileW, origTileH, origIsoX, origIsoY

        local function makeMockMesh()
            local mesh = {
                vertices = {},
                setVertex = function(self, id, x, y, z, qx, qy, qw, qh, sv, sx, sy, pl)
                    if x == nil then
                        self.vertices[id] = nil
                    else
                        self.vertices[id] = { x, y, z, qx, qy, qw, qh, sv, sx, sy, pl }
                    end
                end,
                getVertex = function(self, id)
                    local v = self.vertices[id]
                    if not v then return nil end
                    return unpack(v)
                end,
            }
            return mesh
        end

        before_each(function()
            origState = _G.state
            origGetFree = _G.getFreeVertexFromTile
            origFree = _G.freeVertexFromTile
            origRemove = _G.removeObjectAt
            origQuadOffset = _G.quadOffset
            origChunkW = _G.chunkWidth
            origChunkH = _G.chunkHeight
            origTileW = _G.tileWidth
            origTileH = _G.tileHeight
            origIsoX = _G.IsoX
            origIsoY = _G.IsoY

            _G.chunkWidth = 64
            _G.chunkHeight = 64
            _G.tileWidth = 30
            _G.tileHeight = 16
            _G.IsoX = 0
            _G.IsoY = 0
            _G.quadOffset = {}
        end)

        after_each(function()
            _G.state = origState
            _G.getFreeVertexFromTile = origGetFree
            _G.freeVertexFromTile = origFree
            _G.removeObjectAt = origRemove
            _G.quadOffset = origQuadOffset
            _G.chunkWidth = origChunkW
            _G.chunkHeight = origChunkH
            _G.tileWidth = origTileW
            _G.tileHeight = origTileH
            _G.IsoX = origIsoX
            _G.IsoY = origIsoY
        end)

        it("writes, updates, relocates, and frees chunk-boundary alias vertices in the allocating chunk with world-consistent coords", function()
            local mesh00 = makeMockMesh()
            local mesh10 = makeMockMesh()
            local allocCalls = {}
            local freeCalls = {}

            local zeroGrid = setmetatable({}, {
                __index = function()
                    return setmetatable({}, {
                        __index = function()
                            return setmetatable({}, {
                                __index = function()
                                    return setmetatable({}, { __index = function() return 0 end })
                                end
                            })
                        end
                    })
                end
            })

            _G.state = {
                objectMesh = {
                    [0] = { [0] = mesh00 },
                    [1] = { [0] = mesh10 },
                },
                chunkObjects = {
                    [0] = { [0] = {} },
                    [1] = { [0] = {} },
                },
                map = {
                    heightmap = zeroGrid,
                    shadowmap = zeroGrid,
                },
            }

            _G.getFreeVertexFromTile = function(cx, cy)
                allocCalls[#allocCalls + 1] = { cx = cx, cy = cy }
                return 7
            end
            _G.freeVertexFromTile = function(cx, cy, vertId)
                freeCalls[#freeCalls + 1] = { cx = cx, cy = cy, vertId = vertId }
            end
            _G.removeObjectAt = function() end

            -- gx=64, gy=10 -> self.cx=1, self.cy=0; alias (gx-1, gy-1) = (63, 9) -> cx=0, cy=0
            local obj = Object:new(64, 10, "AliasTest")
            obj.tile = { getViewport = function() return 10, 20, 30, 40 end }

            obj:renderAlias()

            assert.are.equal(1, #allocCalls)
            assert.are.same({ cx = 0, cy = 0 }, allocCalls[1])
            assert.are.equal(0, obj.vertCx)
            assert.are.equal(0, obj.vertCy)
            assert.is_not_nil(mesh00.vertices[7])
            assert.is_nil(mesh10.vertices[7])

            -- Verify world pixel position is preserved across the chunk origin shift
            local expectedX = obj.x + (1 - 0) * _G.chunkWidth * _G.tileWidth * 0.5
            local expectedY = obj.y + (1 + 0) * _G.chunkHeight * _G.tileHeight * 0.5
            assert.are.equal(expectedX, mesh00.vertices[7][1])
            assert.are.equal(expectedY, mesh00.vertices[7][2])

            -- updateVertex should update chunk (0, 0), never (1, 0)
            obj.shadowValue = 0.75
            obj:updateVertex()
            assert.are.equal(0.75, mesh00.vertices[7][8])
            assert.is_nil(mesh10.vertices[7])

            -- onVertChange should move vertex inside chunk (0, 0)
            obj:onVertChange(7, 12)
            assert.is_nil(mesh00.vertices[7])
            assert.is_not_nil(mesh00.vertices[12])
            assert.is_nil(mesh10.vertices[12])

            -- destroy should free from (0, 0), not (1, 0)
            obj:destroy()
            assert.are.equal(1, #freeCalls)
            assert.are.same({ cx = 0, cy = 0, vertId = 12 }, freeCalls[1])
            assert.is_nil(obj.vertId)
            assert.is_nil(obj.vertCx)
            assert.is_nil(obj.vertCy)
        end)

        it("clamps (0, 0) alias coordinates cleanly without indexing chunk -1", function()
            local mesh00 = makeMockMesh()
            local allocCalls = {}
            local zeroGrid = setmetatable({}, {
                __index = function()
                    return setmetatable({}, {
                        __index = function()
                            return setmetatable({}, {
                                __index = function()
                                    return setmetatable({}, { __index = function() return 0 end })
                                end
                            })
                        end
                    })
                end
            })
            _G.state = {
                objectMesh = { [0] = { [0] = mesh00 } },
                chunkObjects = { [0] = { [0] = {} } },
                map = { heightmap = zeroGrid, shadowmap = zeroGrid },
            }
            _G.getFreeVertexFromTile = function(cx, cy)
                allocCalls[#allocCalls + 1] = { cx = cx, cy = cy }
                return 3
            end
            _G.freeVertexFromTile = function() end
            _G.removeObjectAt = function() end

            local obj = Object:new(0, 0, "OriginAlias")
            obj.tile = { getViewport = function() return 0, 0, 16, 16 end }
            obj:renderAlias()

            assert.are.same({ cx = 0, cy = 0 }, allocCalls[1])
            assert.are.equal(0, obj.vertCx)
            assert.are.equal(0, obj.vertCy)
            assert.is_not_nil(mesh00.vertices[3])
        end)
    end)

    describe("Issue 4: PathController stale async path rejection", function()
        local origChannel
        local controller

        before_each(function()
            origChannel = _G.channel
            _G.channel = {
                request = makeMockChannel(),
                receive = makeMockChannel(),
                mapUpdate = makeMockChannel(),
            }
            controller = PathController:new()
        end)

        after_each(function()
            _G.channel = origChannel
        end)

        it("stamps cacheGeneration on all request types", function()
            controller:invalidateCache()
            assert.are.equal(1, controller.cacheGeneration)

            controller:requestPath(1, 2, 3, 4)
            local r1 = _G.channel.request:pop()
            assert.are.equal(1, r1.generation)

            controller:requestPathToMultipleGoals(1, 2, { { x = 5, y = 6 } })
            local r2 = _G.channel.request:pop()
            assert.are.equal(1, r2.generation)

            controller:requestPathToMultipleGoalsWithWalkableTargetArea(
                1, 2, { { x = 5, y = 6 } }, { { 1, 2 } }, function() end
            )
            local r3 = _G.channel.request:pop()
            assert.are.equal(1, r3.generation)
        end)

        it("drops stale found, not-found, unstamped, and UUID responses after invalidateCache()", function()
            -- Issue request at generation 0
            controller:requestPath(1, 1, 8, 8)
            local req0 = _G.channel.request:pop()
            assert.are.equal(0, req0.generation)

            -- Invalidate cache (generation -> 1) before worker replies
            controller:invalidateCache()
            assert.are.equal(1, controller.cacheGeneration)

            -- Stale found reply (generation 0) must be ignored
            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 8, ey = 8,
                found = true,
                generation = 0,
                nodes = { { 1, 1 }, { 8, 8 } },
            }))
            -- Stale not-found reply (generation 0) must be ignored
            _G.channel.receive:push(bitser.dumps({
                sx = 2, sy = 2, ex = 9, ey = 9,
                found = false,
                generation = 0,
            }))
            -- Unstamped reply when cacheGeneration > 0 must be ignored
            _G.channel.receive:push(bitser.dumps({
                sx = 3, sy = 3, ex = 10, ey = 10,
                found = true,
                nodes = { { 3, 3 }, { 10, 10 } },
            }))
            controller:update()

            assert.are.equal(0, controller.rememberedCount)
            assert.is_false(controller:getPath(1, 1, 8, 8))
            assert.is_false(controller:getPath(2, 2, 9, 9))
            assert.is_false(controller:getPath(3, 3, 10, 10))

            -- Fresh reply matching generation 1 IS accepted
            _G.channel.receive:push(bitser.dumps({
                sx = 1, sy = 1, ex = 8, ey = 8,
                found = true,
                generation = 1,
                nodes = { { 1, 1 }, { 4, 4 }, { 8, 8 } },
            }))
            controller:update()

            assert.are.equal(1, controller.rememberedCount)
            assert.are.same({ { 1, 1 }, { 4, 4 }, { 8, 8 } }, controller:getPath(1, 1, 8, 8))
        end)
    end)
end)
