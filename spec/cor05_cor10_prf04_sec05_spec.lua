local busted = require("busted")
local describe, it, setup, teardown = busted.describe, busted.it, busted.setup, busted.teardown
local assert = require("luassert")

local State = require("objects.State")
local Quarry = require("objects.Structures.Quarry")
local ControlMap = require("terrain.ControlMap")
local TerrainGrid = require("terrain.TerrainGrid")
local SmokeLoop = require("objects.Floats.SmokeLoop")
local MissionController = require("objects.Controllers.MissionController")
local WaveController = require("objects.Controllers.WaveController")
local LanguageController = require("objects.Controllers.LanguageController")
local Structure = require("objects.Structure")

describe("COR-05: Quarry animation, destroy footprint, and stack deserialization", function()
    local prevState

    setup(function()
        prevState = _G.state
        _G.state = State:new()
        _G.state:allocateMeshes()
    end)

    teardown(function()
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = prevState
    end)

    it("keeps QuarryPuller part 1 and part 2 animations distinct and deserializes part 2", function()
        local quarry = Quarry:new(20, 20)
        local puller = quarry.puller
        assert.is_not_nil(puller)
        assert.are.equal("puller_part1", puller.animation.animationIdentifier)
        assert.are.equal(19, #puller.animation.frames)

        -- Trigger callback 1 -> switches to puller_part2
        puller:pullerCallback_1()()
        assert.are.equal("puller_part2", puller.animation.animationIdentifier)
        assert.are.equal(42, #puller.animation.frames)

        -- Serialize & deserialize while in puller_part2
        local QuarryPuller = _G.getClassByName("QuarryPuller")
        local serialized = puller:serialize()
        local origDeref = _G.state.dereferenceObject
        _G.state.dereferenceObject = function(_, ref)
            if ref and ref.id == serialized.parent.id then
                return quarry
            end
            return origDeref(_G.state, ref)
        end
        local restored = QuarryPuller:deserialize(serialized)
        _G.state.dereferenceObject = origDeref

        assert.are.equal("puller_part2", restored.animation.animationIdentifier)
        assert.are.equal(42, #restored.animation.frames)
        assert.is_function(restored.animation.onLoop)

        -- Running restored onLoop (pullerCallback_2) returns to puller_part1 paused at frame 1
        restored.animation.onLoop()
        assert.are.equal("puller_part1", restored.animation.animationIdentifier)
        assert.are.equal("paused", restored.animation.status)

        quarry:destroy()
    end)

    it("removes all QuarryAlias objects across the full 6x6 (0..5) footprint on destroy", function()
        local gx, gy = 30, 30
        local quarry = Quarry:new(gx, gy)

        -- Confirm row 5 / col 5 aliases exist before destroy
        local edgeAliasesBefore = 0
        for xx = 0, 5 do
            if _G.objectFromClassAtGlobal(gx + xx, gy + 5, "QuarryAlias") then
                edgeAliasesBefore = edgeAliasesBefore + 1
            end
        end
        for yy = 0, 5 do
            if _G.objectFromClassAtGlobal(gx + 5, gy + yy, "QuarryAlias") then
                edgeAliasesBefore = edgeAliasesBefore + 1
            end
        end
        assert.is_true(edgeAliasesBefore > 0)

        quarry:destroy()

        for xx = 0, 5 do
            for yy = 0, 5 do
                assert.is_false(
                    _G.objectFromClassAtGlobal(gx + xx, gy + yy, "QuarryAlias"),
                    string.format("expected QuarryAlias removed at (%d, %d)", gx + xx, gy + yy)
                )
            end
        end
    end)

    it("preserves QuarryStack offsets on deserialize including legacy payloads without offset fields", function()
        local quarry = Quarry:new(40, 40)
        local stack = quarry.stack
        assert.are.equal(-5, stack.offsetX)
        assert.are.equal(-33, stack.offsetY)

        local QuarryStack = _G.getClassByName("QuarryStack")
        local data = stack:serialize()
        local origDeref = _G.state.dereferenceObject
        _G.state.dereferenceObject = function(_, ref)
            if ref and ref.id == data.parent.id then
                return quarry
            end
            return origDeref(_G.state, ref)
        end
        local restored = QuarryStack:deserialize(data)
        assert.are.equal(-5, restored.offsetX)
        assert.are.equal(-33, restored.offsetY)

        -- Legacy save payload lacking offsetX/offsetY must still restore (-5, -33)
        data.offsetX = nil
        data.offsetY = nil
        local restoredLegacy = QuarryStack:deserialize(data)
        _G.state.dereferenceObject = origDeref

        assert.are.equal(-5, restoredLegacy.offsetX)
        assert.are.equal(-33, restoredLegacy.offsetY)

        quarry:destroy()
    end)
end)

describe("PRF-04: ControlMap edge-chunk sub-region uploads and 1-based non-FFI fallback", function()
    it("uses 1-based array indexing for non-FFI rawBuffer and matches FFI texel values", function()
        local grid = TerrainGrid:new(16, 16)
        grid:setBiomeId(3, 5, 7)
        grid:setElevation(3, 5, 12.5)
        grid:setSlopeRadius(3, 5, 42)
        grid:setTileFlags(3, 5, 1)

        local cmFfi = ControlMap:new(16, 16)
        local cmLua = ControlMap:new(16, 16, { forceLuaTable = true })

        assert.are.equal(1, cmLua.rawBase)
        assert.is_nil(cmLua.rawBuffer[0])
        assert.are.equal(16 * 16 * 4, #cmLua.rawBuffer)

        cmFfi:packChunk(grid, 0, 0)
        cmLua:packChunk(grid, 0, 0)

        local r1, g1, b1, a1 = cmFfi:getTexel(3, 5)
        local r2, g2, b2, a2 = cmLua:getTexel(3, 5)
        assert.are.equal(r1, r2)
        assert.are.equal(g1, g2)
        assert.are.equal(b1, b2)
        assert.are.equal(a1, a2)
        assert.is_true(r2 > 0 and b2 > 0 and a2 > 0)

        cmFfi:clear()
        cmLua:clear()
    end)

    it("uploads edge chunks via exact-sized sub-region replacePixels instead of full imageData", function()
        local grid = TerrainGrid:new(50, 50)
        grid:setBiomeId(40, 40, 5)
        grid:setElevation(40, 40, 6.0)

        local cm = ControlMap:new(50, 50, { forceLuaTable = true })
        local uploads = {}
        local released = {}
        local mockFullImageData = { name = "full_image_data" }
        local function makeMockStaging(w, h)
            local pixels = {}
            return {
                w = w,
                h = h,
                setPixel = function(_, px, py, pr, pg, pb, pa)
                    pixels[py * w + px] = { pr, pg, pb, pa }
                end,
                release = function()
                    released[#released + 1] = w .. "x" .. h
                end,
                pixels = pixels,
            }
        end

        cm.imageData = mockFullImageData
        cm.chunkStaging = makeMockStaging(32, 32)
        cm.edgeStaging["18x32"] = makeMockStaging(18, 32)
        cm.edgeStaging["32x18"] = makeMockStaging(32, 18)
        cm.edgeStaging["18x18"] = makeMockStaging(18, 18)
        cm.texture = {
            replacePixels = function(_, data, slice, mipmap, x, y)
                uploads[#uploads + 1] = {
                    data = data,
                    slice = slice,
                    mipmap = mipmap,
                    x = x,
                    y = y,
                }
            end,
        }

        -- Pack right edge (18x32), bottom edge (32x18), and corner (18x18)
        local ok1, x1, y1, w1, h1 = cm:packChunk(grid, 1, 0)
        local ok2, x2, y2, w2, h2 = cm:packChunk(grid, 0, 1)
        local ok3, x3, y3, w3, h3 = cm:packChunk(grid, 1, 1)

        assert.is_true(ok1 and ok2 and ok3)
        assert.are.same({ 32, 0, 18, 32 }, { x1, y1, w1, h1 })
        assert.are.same({ 0, 32, 32, 18 }, { x2, y2, w2, h2 })
        assert.are.same({ 32, 32, 18, 18 }, { x3, y3, w3, h3 })

        assert.are.equal(3, #uploads)
        for _, u in ipairs(uploads) do
            assert.are_not.equal(mockFullImageData, u.data)
            assert.are.equal(1, u.slice)
            assert.are.equal(1, u.mipmap)
        end
        assert.are.same({ 18, 32, 32, 0 }, { uploads[1].data.w, uploads[1].data.h, uploads[1].x, uploads[1].y })
        assert.are.same({ 32, 18, 0, 32 }, { uploads[2].data.w, uploads[2].data.h, uploads[2].x, uploads[2].y })
        assert.are.same({ 18, 18, 32, 32 }, { uploads[3].data.w, uploads[3].data.h, uploads[3].x, uploads[3].y })

        -- Corner pixel (40,40) corresponds to local (8,8) in corner staging 18x18
        assert.is_not_nil(cm.edgeStaging["18x18"].pixels[8 * 18 + 8])

        cm:clear()
        assert.are.equal(4, #released) -- 32x32 + 3 edge staging buffers
    end)
end)

describe("COR-10: Startup, config, and minor runtime defects", function()
    it("forwards dt in SmokeLoop:animate instead of calling love.timer.getDelta()", function()
        local prevAnimate = Structure.animate
        local receivedDt = nil
        Structure.animate = function(_, dt)
            receivedDt = dt
        end

        local fakeSmoke = { animated = true }
        SmokeLoop.animate(fakeSmoke, 0)
        assert.are.equal(0, receivedDt)

        SmokeLoop.animate(fakeSmoke, 0.25)
        assert.are.equal(0.25, receivedDt)

        Structure.animate = prevAnimate
    end)

    it("uses 0..1 color range in states/splash_screen.lua", function()
        local src = love.filesystem.read("states/splash_screen.lua")
        assert.is_truthy(src:find("love.graphics.setColor%(1, 1, 1, skAlpha%)"))
        assert.is_nil(src:find("setColor%(255,"))
    end)

    it("validates sound.master and fixes sound config typos in config_file.lua", function()
        local src = love.filesystem.read("config_file.lua")
        assert.is_nil(src:find("soud%."))
        assert.is_nil(src:find("betweeen"))
        assert.is_truthy(src:find('validateVolume%("master"%)'))
    end)

    it("does not recurse love.event.quit inside love.quit and guards zero-elapsed FPS in main.lua", function()
        local src = love.filesystem.read("main.lua")
        local quitBlock = src:match("function love%.quit%(%)(.-)end")
        assert.is_not_nil(quitBlock)
        assert.is_nil(quitBlock:find("love%.event%.quit"))
        assert.is_truthy(src:find("if frameElapsed > 0 then"))
    end)

    it("handles map_fernhaven case-insensitively in states/game.lua and objects/State.lua", function()
        local gameSrc = love.filesystem.read("states/game.lua")
        local stateSrc = love.filesystem.read("objects/State.lua")
        assert.is_truthy(gameSrc:find('lowerSave == "map_fernhaven"'))
        assert.is_truthy(stateSrc:find('string%.lower%(self%.savename%) == "map_fernhaven"'))
    end)

    it("parses flags after --test without mutating _G.arg mid-iteration in conf.lua", function()
        local prevArg = _G.arg
        local prevTestMode = _G.testMode
        local prevDebugMode = _G.debugMode
        local prevLang = _G.currentLang

        local confChunk = assert(love.filesystem.load("conf.lua"))
        confChunk()
        _G.arg = { "--test", "--debug", "--por", "--resolution", "bad", "0" }
        _G.debugMode = false
        local t = { window = {}, modules = {} }
        love.conf(t)

        assert.is_true(_G.testMode)
        assert.is_true(_G.debugMode)
        assert.are.equal("POR", _G.currentLang)
        assert.are.same({ "--debug", "--por", "--resolution", "bad", "0" }, _G.arg)
        assert.are.equal("number", type(t.window.width))
        assert.are.equal("number", type(t.window.height))

        _G.arg = prevArg
        _G.testMode = prevTestMode
        _G.debugMode = prevDebugMode
        _G.currentLang = prevLang
    end)
end)

describe("SEC-05: Strict allowlist validation for dynamic require and locale paths", function()
    it("rejects traversal and unknown mission names in MissionController", function()
        assert.is_true(MissionController.isValidMissionName("mission1"))
        assert.is_true(MissionController.isValidMissionName("mission_raid_test"))
        assert.is_false(MissionController.isValidMissionName("../conf"))
        assert.is_false(MissionController.isValidMissionName("mission1.evil"))
        assert.is_false(MissionController.isValidMissionName("foo/bar"))
        assert.is_false(MissionController.isValidMissionName(""))
        assert.is_false(MissionController.isValidMissionName(nil))
        assert.is_false(MissionController.isValidMissionName("nonexistent_mission_xyz"))

        assert.has_error(function()
            MissionController:setMissionState("../../conf")
        end)
        assert.has_error(function()
            MissionController:setMissionState("mission1.sub")
        end)
    end)

    it("rejects traversal and arbitrary module names in WaveController", function()
        assert.is_true(WaveController.isValidUnitType("Archer"))
        assert.is_true(WaveController.isValidUnitType("Swordsman"))
        assert.is_true(WaveController.isValidUnitType("Catapult"))
        assert.is_false(WaveController.isValidUnitType("..Controllers.SaveManager"))
        assert.is_false(WaveController.isValidUnitType("../../main"))
        assert.is_false(WaveController.isValidUnitType("Archer/evil"))
        assert.is_false(WaveController.isValidUnitType(""))
        assert.is_false(WaveController.isValidUnitType(123))
        assert.is_false(WaveController.isValidUnitType("NonExistentUnitXYZ"))
    end)

    it("rejects path traversal and invalid locale codes in LanguageController without touching filesystem", function()
        assert.is_true(LanguageController.isValidLangCode("ENG"))
        assert.is_true(LanguageController.isValidLangCode("DEU"))
        assert.is_true(LanguageController.isValidLangCode("pol"))
        assert.is_false(LanguageController.isValidLangCode("../source/strings"))
        assert.is_false(LanguageController.isValidLangCode("source/strings"))
        assert.is_false(LanguageController.isValidLangCode("../../conf"))
        assert.is_false(LanguageController.isValidLangCode("deu.yaml"))
        assert.is_false(LanguageController.isValidLangCode(""))
        assert.is_false(LanguageController.isValidLangCode(nil))

        local lc = LanguageController:new()
        local probedPaths = {}
        local origGetInfo = love.filesystem.getInfo
        love.filesystem.getInfo = function(p)
            probedPaths[#probedPaths + 1] = p
            return origGetInfo(p)
        end

        assert.is_nil(lc:ensureLocaleLoaded("../source/strings"))
        assert.is_nil(lc:ensureLocaleLoaded("../../conf"))
        assert.are.equal(0, #probedPaths)

        -- Unsafe localeFolder is also rejected
        lc.localeFolder = "../locale"
        assert.is_nil(lc:ensureLocaleLoaded("DEU"))
        assert.are.equal(0, #probedPaths)

        love.filesystem.getInfo = origGetInfo
    end)
end)
