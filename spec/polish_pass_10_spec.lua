local b = require("busted")
local describe, it, assert, before_each, after_each = b.describe, b.it, b.assert, b.before_each, b.after_each

local Orchard = require("objects.Structures.Orchard")
local ControlMap = require("terrain.ControlMap")
local DualGridRenderer = require("terrain.DualGridRenderer")
local TerrainGrid = require("terrain.TerrainGrid")
local misc = require("misc")

describe("Polish Pass 10: Final Sweep (Orchard, Shaders/Terrain, Pause Menu, Misc & Mocks)", function()
    describe("Orchard deserialize tree parents & winter growing-season gating", function()
        local savedState, savedTimeController

        before_each(function()
            savedState = _G.state
            savedTimeController = _G.TimeController
        end)

        after_each(function()
            _G.state = savedState
            _G.TimeController = savedTimeController
        end)

        it("Orchard.static:deserialize sets tree1..tree8 parent to the orchard instance, not the Orchard class", function()
            local trees = {}
            for i = 1, 8 do
                trees["t" .. i] = { id = "t" .. i, parent = nil }
            end
            local worker = { id = "w1", workplace = nil }
            local byId = { w1 = worker }
            for k, v in pairs(trees) do
                byId[k] = v
            end

            _G.state = {
                dereferenceObject = function(_, ref)
                    return byId[ref._ref]
                end,
                objectMesh = nil,
                map = {
                    heightmap = { [0] = { [0] = { [5] = { [5] = 0 } } } },
                    shadowmap = { [0] = { [0] = { [5] = { [5] = 0 } } } },
                },
                object = { [0] = { [0] = { [5] = { [5] = {} } } } },
            }

            local data = {
                gx = 5,
                gy = 5,
                cx = 0,
                cy = 0,
                i = 5,
                o = 5,
                type = "Orchard",
                id = 999,
                health = 100,
                maxHealth = 100,
                appleWorker = { _ref = "w1" },
            }
            for i = 1, 8 do
                data["tree" .. i] = { _ref = "t" .. i }
            end

            local Structure = require("objects.Structure")
            local origRender = Structure.render
            local origLoad = Structure.load
            Structure.render = function() end
            Structure.load = function() end
            local ok, obj = pcall(function()
                return Orchard:deserialize(data)
            end)
            Structure.render = origRender
            Structure.load = origLoad
            assert.is_true(ok, tostring(obj))

            assert.are.equal(obj, worker.workplace)
            for i = 1, 8 do
                local t = obj["tree" .. i]
                assert.is_truthy(t)
                assert.are.equal(obj, t.parent)
                assert.are_not.equal(Orchard, t.parent)
            end
        end)

        it("Orchard:work pauses new harvest cycles in Winter and resumes in Spring", function()
            local orchard = Orchard:allocate()
            orchard.gx, orchard.gy = 10, 10
            orchard.state = 0
            for i = 1, 8 do
                orchard["tree" .. i] = { animFull = "full_" .. i, animRaw = "raw_" .. i, animation = "raw_" .. i }
            end
            local requestedX, requestedY
            local worker = {
                state = "Going to workplace",
                clearPath = function() end,
                requestPath = function(_, x, y)
                    requestedX, requestedY = x, y
                end,
            }
            orchard.appleWorker = worker

            -- Winter: must not bloom or advance state
            _G.TimeController = { getSeason = function() return "Winter" end }
            orchard:work(worker)
            assert.are.equal(0, orchard.state)
            assert.are.equal("Waiting for growing season", worker.state)
            assert.are.equal("raw_1", orchard.tree1.animation)
            assert.is_nil(requestedX)

            -- Spring: blooms all trees and advances to state 1
            _G.TimeController = { getSeason = function() return "Spring" end }
            orchard:work(worker)
            assert.are.equal(1, orchard.state)
            assert.are.equal("Going to apple tree", worker.state)
            assert.are.equal("full_1", orchard.tree1.animation)
            assert.are.equal("full_8", orchard.tree8.animation)
            assert.are.equal(11, requestedX)
            assert.are.equal(17, requestedY)
        end)
    end)

    describe("Postshader depth-mode reset & GLSL ES blur portability", function()
        it("resets love.graphics.setDepthMode() in addTiltshift, draw, and applyPostGrade", function()
            require("shaders.postshader")
            local origSetDepthMode = love.graphics.setDepthMode
            local origNewCanvas = love.graphics.newCanvas
            local origNewShader = love.graphics.newShader
            local origNewImage = love.graphics.newImage
            local origSetCanvas = love.graphics.setCanvas
            local origGetCanvas = love.graphics.getCanvas
            local origSetShader = love.graphics.setShader
            local origDraw = love.graphics.draw
            local origClear = love.graphics.clear
            local origGetBg = love.graphics.getBackgroundColor
            local origSetBg = love.graphics.setBackgroundColor
            local origSetBlend = love.graphics.setBlendMode
            local origSetColor = love.graphics.setColor

            local depthResets = 0
            love.graphics.setDepthMode = function(mode, write)
                if mode == nil and write == nil then
                    depthResets = depthResets + 1
                end
            end

            local fakeCanvas = {
                getPixelDimensions = function() return 800, 600 end,
                release = function() end,
            }
            local fakeShader = {
                send = function() end,
                hasUniform = function() return true end,
                release = function() end,
            }
            local fakeImage = {
                setFilter = function() end,
                setWrap = function() end,
                release = function() end,
            }

            love.graphics.newCanvas = function() return fakeCanvas end
            love.graphics.newShader = function() return fakeShader end
            love.graphics.newImage = function() return fakeImage end
            love.graphics.setCanvas = function() end
            love.graphics.getCanvas = function() return fakeCanvas end
            love.graphics.setShader = function() end
            love.graphics.draw = function() end
            love.graphics.clear = function() end
            love.graphics.getBackgroundColor = function() return 0, 0, 0, 1 end
            love.graphics.setBackgroundColor = function() end
            love.graphics.setBlendMode = function() end
            love.graphics.setColor = function() end

            local ok, err = pcall(function()
                love.postshader.release()
                love.postshader.setBuffer("render", 1.0)
                love.postshader.addTiltshift(2)
                assert.are.equal(1, depthResets)
                love.postshader.draw()
                assert.are.equal(2, depthResets)
                love.postshader.applyPostGrade("Spring", 0.0)
                assert.are.equal(3, depthResets)
                love.postshader.release()
            end)

            love.graphics.setDepthMode = origSetDepthMode
            love.graphics.newCanvas = origNewCanvas
            love.graphics.newShader = origNewShader
            love.graphics.newImage = origNewImage
            love.graphics.setCanvas = origSetCanvas
            love.graphics.getCanvas = origGetCanvas
            love.graphics.setShader = origSetShader
            love.graphics.draw = origDraw
            love.graphics.clear = origClear
            love.graphics.getBackgroundColor = origGetBg
            love.graphics.setBackgroundColor = origSetBg
            love.graphics.setBlendMode = origSetBlend
            love.graphics.setColor = origSetColor

            assert.is_true(ok, tostring(err))
        end)

        it("blurh.glsl and blurv.glsl avoid inline uniform initializers and non-constant loop bounds", function()
            for _, path in ipairs({ "shaders/blurh.glsl", "shaders/blurv.glsl" }) do
                local f = assert(io.open(path, "r"))
                local src = f:read("*a")
                f:close()
                assert.is_nil(src:match("extern%s+[^;\n]+="), path .. " should not have inline uniform initializers")
                assert.is_nil(src:match("float%(i%)%s*<=%s*steps"), path .. " should not use non-constant loop bound")
                assert.is_truthy(src:match("const%s+int%s+MAX_BLUR_STEPS"), path .. " should define MAX_BLUR_STEPS")
                assert.is_truthy(src:match("break;"), path .. " should break cleanly on clampedSteps")
            end
        end)
    end)

    describe("ControlMap FFI pointer fallback & upload error tracking", function()
        it("falls back to setPixel when getFFIPointer returns nil and records replacePixels errors", function()
            local grid = TerrainGrid:new(32, 32)
            local cm = ControlMap:new(32, 32)
            local setPixelCount = 0
            local failUpload = true
            local fakeStaging = {
                getFFIPointer = function() return nil end,
                setPixel = function() setPixelCount = setPixelCount + 1 end,
            }
            cm.getStagingForSize = function() return fakeStaging end
            cm.texture = {
                replacePixels = function()
                    if failUpload then
                        error("simulated GPU upload failure")
                    end
                end
            }

            local okPack = cm:packChunk(grid, 0, 0)
            assert.is_true(okPack)
            assert.are.equal(32 * 32, setPixelCount)
            assert.is_truthy(cm.lastUploadError)
            assert.is_truthy(cm.lastUploadError:match("simulated GPU upload failure"))

            failUpload = false
            cm:packChunk(grid, 0, 0)
            assert.is_nil(cm.lastUploadError)
        end)
    end)

    describe("DualGridRenderer resource cleanup", function()
        it("releases rawData FileData in loadSdfAtlas and releases shader in clear", function()
            local renderer = DualGridRenderer
            local shaderReleased = false
            renderer.shader = {
                release = function() shaderReleased = true end
            }
            renderer:clear()
            assert.is_true(shaderReleased)
            assert.is_nil(renderer.shader)

            local savedTestMode = _G.testMode
            local origNewFileData = love.filesystem.newFileData
            local origNewImageData = love.image.newImageData
            local origNewImage = love.graphics.newImage

            local rawReleased = false
            local imgDataReleased = false
            _G.testMode = false
            love.filesystem.newFileData = function()
                return { release = function() rawReleased = true end }
            end
            love.image.newImageData = function()
                return { release = function() imgDataReleased = true end }
            end
            love.graphics.newImage = function()
                return { setFilter = function() end, setWrap = function() end, release = function() end }
            end

            local ok, err = pcall(function()
                local img = renderer:loadSdfAtlas()
                assert.is_truthy(img)
                assert.is_true(rawReleased)
                assert.is_true(imgDataReleased)
            end)

            _G.testMode = savedTestMode
            love.filesystem.newFileData = origNewFileData
            love.image.newImageData = origNewImageData
            love.graphics.newImage = origNewImage

            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("Pause menu exit confirmation reset", function()
        it("loveframes.TogglePause cancels pending exit confirmation", function()
            local loveframes = require("libraries.loveframes")
            local frMenu = require("states.ui.pause.menu")
            local savedPaused = _G.paused
            local savedState = loveframes.GetState()

            _G.paused = true
            local exited = frMenu.requestExit()
            assert.is_false(exited)
            assert.is_true(frMenu.exitConfirmPending)

            -- Unpausing via TogglePause must reset exitConfirmPending
            loveframes.TogglePause()
            assert.is_false(frMenu.exitConfirmPending)

            _G.paused = savedPaused
            loveframes.SetState(savedState)
        end)
    end)

    describe("misc.lua deduplication, globals & nil guards, and love-mocks dimensions", function()
        it("deduplicates removeFromProjectilesArray and guards nil returns in update/draw", function()
            assert.are.equal(_G.arrayRemove, _G.removeFromProjectilesArray)
            assert.is_function(_G.ScreenToIsoX)
            assert.is_function(_G.ScreenToIsoY)

            local savedState = _G.state
            local savedGetTile = _G.getTerrainTileOnMouse
            local savedTime = _G.TimeController
            local savedMission = _G.MissionController
            local savedPaused = _G.paused

            _G.paused = true
            _G.state = { viewXview = 0, viewYview = 0, scaleX = 1 }
            _G.getTerrainTileOnMouse = function() return nil, nil end
            _G.TimeController = nil
            _G.MissionController = nil

            local ok, err = pcall(function()
                misc.update(0.016)
                misc.draw()
            end)

            _G.state = savedState
            _G.getTerrainTileOnMouse = savedGetTile
            _G.TimeController = savedTime
            _G.MissionController = savedMission
            _G.paused = savedPaused

            assert.is_true(ok, tostring(err))
        end)

        it("spec/love-mocks.lua returns 1920x1080 matching getDimensions", function()
            local f = assert(io.open("spec/love-mocks.lua", "r"))
            local src = f:read("*a")
            f:close()
            assert.is_truthy(src:match("getHeight = function%(%) return 1080 end"))
            assert.is_truthy(src:match("getWidth = function%(%) return 1920 end"))
        end)
    end)
end)
