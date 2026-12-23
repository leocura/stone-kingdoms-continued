local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert
local before_each, after_each = b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Map = require("objects.Map")
local MissionController = require("objects.Controllers.MissionController")
local BuildController = require("objects.Controllers.BuildController")
local JobController = require("objects.Controllers.JobController")
local ArrowController = require("objects.Controllers.ArrowController")
local Unit = require("objects.Units.Unit")
local State = require("objects.State")
local TerrainBake = require("terrain.TerrainBake")
local console = require("libraries.console")

local function readFile(path)
    local f = assert(io.open(path, "r"), "Could not open " .. path)
    local content = f:read("*a")
    f:close()
    return content
end

describe("ARC-03, PRF-05, SEC-03 & SEC-07 hardening", function()
    describe("ARC-03: lazy GPU and audio resource allocation", function()
        it("does not eagerly load 144 arrow images at require time in ArrowController", function()
            ArrowController:resetArrowImagesCache()
            assert.is_false(ArrowController:areArrowImagesLoaded())

            local origNewImage = love.graphics.newImage
            local loadedCount = 0
            love.graphics.newImage = function(path)
                loadedCount = loadedCount + 1
                return { path = path }
            end

            local okInit = ArrowController:initResources()
            local firstLoadCount = loadedCount
            local okInitAgain = ArrowController:initResources()

            love.graphics.newImage = origNewImage
            ArrowController:resetArrowImagesCache()

            assert.is_true(okInit)
            assert.is_true(okInitAgain)
            assert.are.equal(144, firstLoadCount)
            assert.are.equal(144, loadedCount)
        end)

        it("lazy-loads postshader canvases only on first use and skips allocation on early resize", function()
            local prevLoaded = package.loaded["shaders.postshader"]
            local prevPostshader = love.postshader
            local origNewCanvas = love.graphics.newCanvas
            local origNewShader = love.graphics.newShader
            local origSetCanvas = love.graphics.setCanvas
            local origGetCanvas = love.graphics.getCanvas
            local origGetBg = love.graphics.getBackgroundColor
            local origClear = love.graphics.clear

            local canvasCalls = 0
            local shaderCalls = 0
            local activeCanvas = nil

            love.graphics.newCanvas = function()
                canvasCalls = canvasCalls + 1
                return { id = canvasCalls, release = function() end }
            end
            love.graphics.newShader = function(p)
                shaderCalls = shaderCalls + 1
                return {
                    path = p,
                    hasUniform = function() return false end,
                    send = function() end,
                }
            end
            love.graphics.setCanvas = function(c)
                activeCanvas = c
            end
            love.graphics.getCanvas = function()
                return activeCanvas
            end
            love.graphics.getBackgroundColor = function()
                return 0, 0, 0, 1
            end
            love.graphics.clear = function() end

            package.loaded["shaders.postshader"] = nil
            local ok, err = pcall(function()
                require("shaders.postshader")
                assert.is_false(love.postshader.isInitialized())
                assert.are.equal(0, canvasCalls)
                assert.are.equal(0, shaderCalls)

                -- Resize before first use should not eagerly allocate canvases
                love.postshader.refreshScreenSize()
                assert.are.equal(0, canvasCalls)
                assert.is_false(love.postshader.isInitialized())

                -- First setBuffer lazily allocates the 3 canvases (still 0 tiltshift shaders)
                love.postshader.setBuffer("render", 1.0)
                assert.is_true(love.postshader.isInitialized())
                assert.are.equal(3, canvasCalls)
                assert.are.equal(0, shaderCalls)

                -- Clean up via release()
                love.postshader.release()
                assert.is_false(love.postshader.isInitialized())
            end)

            love.graphics.newCanvas = origNewCanvas
            love.graphics.newShader = origNewShader
            love.graphics.setCanvas = origSetCanvas
            love.graphics.getCanvas = origGetCanvas
            love.graphics.getBackgroundColor = origGetBg
            love.graphics.clear = origClear
            package.loaded["shaders.postshader"] = prevLoaded
            love.postshader = prevPostshader

            assert.is_true(ok, tostring(err))
        end)

        it("stores music tracks as plain paths and opens streams lazily on resolveSource", function()
            local prevMusic = package.loaded["sounds.music"]
            local origAudio = love.audio
            local sourceCalls = 0

            love.audio = {
                newSource = function(path, mode)
                    sourceCalls = sourceCalls + 1
                    return { path = path, mode = mode, release = function() end }
                end,
            }

            package.loaded["sounds.music"] = nil
            local ok, err = pcall(function()
                local music = require("sounds.music")
                assert.are.equal(0, sourceCalls)
                assert.are.equal(0, music.getLoadedCount())
                assert.is_true(#music.menu >= 1)
                assert.is_true(#music.peaceful >= 10)
                assert.is_true(#music.combat >= 1)
                assert.are.equal("string", type(music.menu[1]))

                local src1 = music.resolveSource(music.menu[1])
                local src2 = music.resolveSource(music.menu[1])
                assert.is_not_nil(src1)
                assert.are.equal(src1, src2)
                assert.are.equal("stream", src1.mode)
                assert.are.equal(1, sourceCalls)
                assert.are.equal(1, music.getLoadedCount())

                music.clearCache()
                assert.are.equal(0, music.getLoadedCount())
            end)

            love.audio = origAudio
            package.loaded["sounds.music"] = prevMusic
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("PRF-05: hot-path allocation and inner-loop pcall elimination", function()
        it("reuses Unit location tables in-place across tile and chunk crossings", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local u = Unit:new(10, 10, "Peasant")
                local cxTbl = u.locationsCx
                local cyTbl = u.locationsCy
                local iTbl = u.locationsI
                local oTbl = u.locationsO

                -- Move across a tile boundary within the same chunk
                u.fx = 12 * 1000
                u.fy = 11 * 1000
                u:updatePosition()

                assert.are.equal(cxTbl, u.locationsCx)
                assert.are.equal(cyTbl, u.locationsCy)
                assert.are.equal(iTbl, u.locationsI)
                assert.are.equal(oTbl, u.locationsO)
                assert.are.equal(1, #u.locationsCx)

                -- Move across a chunk boundary
                u.fx = (_G.chunkWidth + 3) * 1000
                u.fy = (_G.chunkHeight + 4) * 1000
                u:updatePosition()

                assert.are.equal(cxTbl, u.locationsCx)
                assert.are.equal(cyTbl, u.locationsCy)
                assert.are.equal(iTbl, u.locationsI)
                assert.are.equal(oTbl, u.locationsO)
                assert.are.equal(1, #u.locationsCx)
                assert.are.equal(1, u.locationsCx[1])
                assert.are.equal(1, u.locationsCy[1])
                assert.are.equal(3, u.locationsI[1])
                assert.are.equal(4, u.locationsO[1])

                u:destroy()
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)

        it("removes per-tile RNG/newQuad allocations in terrain.lua and inner-loop pcalls in TerrainRenderer/TerrainBake", function()
            local terrainSrc = readFile("terrain/terrain.lua")
            assert.is_truthy(terrainSrc:find("getSeededTileRng", 1, true))
            assert.is_nil(terrainSrc:find("hillChevronIronLeft%s*=%s*love%.graphics%.newQuad", 1))
            assert.is_nil(terrainSrc:find("hillChevronNormalLeft%s*=%s*love%.graphics%.newQuad", 1))
            assert.is_nil(terrainSrc:find("hillChevronSunnySideLeft%s*=%s*love%.graphics%.newQuad", 1))

            local trSrc = readFile("terrain/TerrainRenderer.lua")
            assert.is_nil(trSrc:find("pcall%(_G%.getWaterAt", 1))

            local tbSrc = readFile("terrain/TerrainBake.lua")
            assert.is_nil(tbSrc:find("pcall%(_G%.getWaterAt", 1))

            -- Verify TerrainBake water detection works both with map:isWaterAt and without it
            local bake = TerrainBake:new()
            local mockMap = {
                heightmap = {},
                terrain = {},
                isWaterAt = function(_, gx, gy)
                    return gx == 2 and gy == 2
                end,
            }
            bake:bakeFull(mockMap, 4, 4)
            assert.are.equal(1, bake.waterMask[2 * 4 + 2])
            assert.are.equal(0, bake.waterMask[0])
        end)
    end)

    describe("SEC-03: bitser tag handler guards and guarded CampaignData.bin load", function()
        local tempFiles = {}
        local function registerTemp(name)
            tempFiles[#tempFiles + 1] = name
            return name
        end

        after_each(function()
            bitser.allowFFI(false)
            bitser.setFFITypeValidator(nil)
            for i = #tempFiles, 1, -1 do
                if love and love.filesystem and love.filesystem.remove then
                    love.filesystem.remove(tempFiles[i])
                end
                tempFiles[i] = nil
            end
        end)

        it("rejects unknown class and non-string class names in tag 242 without nil-call crash", function()
            -- Tag 242 (instance), small string len 4 ("Nope"), array len 0 (27), hash len 0 (27)
            local unknownClassStream = string.char(242, 192 + 4) .. "Nope" .. string.char(27, 27)
            local ok1, err1 = pcall(bitser.loads, unknownClassStream)
            assert.is_false(ok1)
            assert.is_truthy(tostring(err1):find("unknown class", 1, true))

            -- Tag 242 with small int 1 (28) instead of string class name
            local badNameStream = string.char(242, 28, 27, 27)
            local ok2, err2 = pcall(bitser.loads, badNameStream)
            assert.is_false(ok2)
            assert.is_truthy(tostring(err2):find("invalid class name", 1, true))
        end)

        it("rejects nil and NaN table keys in tag 240", function()
            -- Tag 240 (table), array len 0 (27), hash len 1 (28), key = nil (247), val = 1 (28)
            local nilKeyStream = string.char(240, 27, 28, 247, 28)
            local ok1, err1 = pcall(bitser.loads, nilKeyStream)
            assert.is_false(ok1)
            assert.is_truthy(tostring(err1):find("invalid table key", 1, true))

            -- Tag 240 (table), array len 0 (27), hash len 1 (28), key = double NaN (246 + 8 bytes), val = 1 (28)
            local nanBytes = string.char(0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xF8, 0x7F)
            local nanKeyStream = string.char(240, 27, 28, 246) .. nanBytes .. string.char(28)
            local ok2, err2 = pcall(bitser.loads, nanKeyStream)
            assert.is_false(ok2)
            assert.is_truthy(tostring(err2):find("invalid table key", 1, true))
        end)

        it("rejects out-of-bounds and non-integer references in small refs and tag 243", function()
            -- Small reference index 5 when seen is empty (128 + 4 = 132)
            local ok1, err1 = pcall(bitser.loads, string.char(132))
            assert.is_false(ok1)
            assert.is_truthy(tostring(err1):find("invalid reference", 1, true))

            -- Tag 243 with negative offset (-1 => small int byte 26)
            local ok2, err2 = pcall(bitser.loads, string.char(243, 26))
            assert.is_false(ok2)
            assert.is_truthy(tostring(err2):find("invalid reference", 1, true))

            -- Tag 243 with string instead of number
            local ok3, err3 = pcall(bitser.loads, string.char(243, 192 + 1) .. "a")
            assert.is_false(ok3)
            assert.is_truthy(tostring(err3):find("invalid reference", 1, true))

            -- Tag 243 with out-of-bounds offset 50 (small int byte 77)
            local ok4, err4 = pcall(bitser.loads, string.char(243, 77))
            assert.is_false(ok4)
            assert.is_truthy(tostring(err4):find("invalid reference", 1, true))
        end)

        it("rejects nil resource keys in tag 241 and malformed FFI tags 251/252", function()
            -- Tag 241 (long resource) with nil key (247)
            local ok1, err1 = pcall(bitser.loads, string.char(241, 247))
            assert.is_false(ok1)
            assert.is_truthy(tostring(err1):find("invalid resource key", 1, true))

            bitser.allowFFI(true)
            -- Tag 251 with non-string ctypeName (small int 1 = 28)
            local ok2, err2 = pcall(bitser.loads, string.char(251, 28))
            assert.is_false(ok2)
            assert.is_truthy(tostring(err2):find("invalid FFI ctype", 1, true))

            -- Tag 252 with non-cdata ctype (small int 1 = 28), len 4 (31)
            local ok3, err3 = pcall(bitser.loads, string.char(252, 28, 31))
            assert.is_false(ok3)
            assert.is_truthy(tostring(err3):find("malformed serialized data", 1, true))
        end)

        it("safely loads valid CampaignData.bin and falls back to empty table on corrupt or malformed data", function()
            local validFile = registerTemp("__sec03_campaign_valid.bin")
            bitser.dumpLoveFile(validFile, {
                currentMission = "mission1",
                missionsCompleted = { [2] = true, [3] = false, badKey = true, [4] = "not_bool" },
            }, true)
            local loaded = MissionController:loadCampaignData(validFile)
            assert.is_true(loaded[2])
            assert.is_false(loaded[3])
            assert.is_nil(loaded.badKey)
            assert.is_nil(loaded[4])

            -- Corrupt raw bytes
            local corruptFile = registerTemp("__sec03_campaign_corrupt.bin")
            assert.is_true(love.filesystem.write(corruptFile, "\255\254\253\0\1"))
            local resCorrupt = MissionController:loadCampaignData(corruptFile)
            assert.are.same({}, resCorrupt)

            -- Non-table serialized payload
            local scalarFile = registerTemp("__sec03_campaign_scalar.bin")
            bitser.dumpLoveFile(scalarFile, "not_a_table", true)
            local resScalar = MissionController:loadCampaignData(scalarFile)
            assert.are.same({}, resScalar)

            -- Missing missionsCompleted table
            local badSchemaFile = registerTemp("__sec03_campaign_badschema.bin")
            bitser.dumpLoveFile(badSchemaFile, { currentMission = "mission1", missionsCompleted = 42 }, true)
            local resBadSchema = MissionController:loadCampaignData(badSchemaFile)
            assert.are.same({}, resBadSchema)
        end)
    end)

    describe("SEC-07: ffi localization, lurker/jprof gating, and debug helper guards", function()
        local origDebugMode

        before_each(function()
            origDebugMode = _G.debugMode
        end)

        after_each(function()
            _G.debugMode = origDebugMode
        end)

        it("does not expose ffi globally while keeping Map FFI allocation working", function()
            assert.is_nil(_G.ffi)
            local map = Map:new()
            assert.is_not_nil(map.collisionMap)
            assert.is_not_nil(map.walkingHeightmap)
        end)

        it("gates prof.connect in global.lua and lazy-loads lurker in main.lua", function()
            local globalSrc = readFile("global.lua")
            assert.is_nil(globalSrc:find("_G%.ffi%s*=", 1))
            assert.is_truthy(globalSrc:find("if%s+_G%.PROF_CAPTURE%s+then%s+_G%.prof%.connect%(%)", 1))

            local mainSrc = readFile("main.lua")
            assert.is_nil(mainSrc:find("local%s+lurker%s*=%s*require", 1))

            local prevLurker = package.loaded["lurker"]
            package.loaded["lurker"] = nil
            _G.debugMode = false
            local lurker = require("lurker")
            assert.is_nil(lurker.state)
            package.loaded["lurker"] = prevLurker
        end)

        it("blocks cheat and debugger console commands outside debugMode", function()
            local origFree = BuildController.freeBuildings
            local origUnlim = JobController.unlimitedWorkers
            BuildController.freeBuildings = false
            JobController.unlimitedWorkers = false

            _G.debugMode = false
            console.COMMANDS.freeBuildings()
            console.COMMANDS.unlimitedWorkers()
            assert.is_false(BuildController.freeBuildings)
            assert.is_false(JobController.unlimitedWorkers)

            _G.debugMode = true
            console.COMMANDS.freeBuildings()
            console.COMMANDS.unlimitedWorkers()
            assert.is_true(BuildController.freeBuildings)
            assert.is_true(JobController.unlimitedWorkers)

            BuildController.freeBuildings = origFree
            JobController.unlimitedWorkers = origUnlim
        end)
    end)
end)
