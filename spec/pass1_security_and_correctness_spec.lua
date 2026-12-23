local b = require 'busted'
local assert = require 'luassert'
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local SaveManager = require("objects.Controllers.SaveManager")
local Object = require("objects.Object")
local TileKeeper = require("objects.Controllers.TileKeeper")
local HunterHut = require("objects.Structures.HunterHut")

describe("Pass 1 security and critical correctness", function()
    describe("bitser FFI hardening and size caps", function()
        it("rejects FFI ctype tag 251 by default", function()
            local payload = string.char(251, 195) .. "int"
            local ok, err = pcall(bitser.loads, payload)
            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("FFI", 1, true))
        end)

        it("rejects FFI cdata tag 252 by default", function()
            local payload = string.char(252, 251, 195) .. "int" .. string.char(31, 0, 0, 0, 0)
            local ok, err = pcall(bitser.loads, payload)
            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("FFI", 1, true))
        end)

        it("rejects malformed oversized table and string lengths cleanly", function()
            -- Tag 240 (table) followed by int32 length = 10000000 (little-endian)
            local hugeTable = string.char(240, 245, 0x80, 0x96, 0x98, 0x00)
            local ok1 = pcall(bitser.loads, hugeTable)
            assert.is_false(ok1)

            -- Tag 244 (long string) followed by int32 length = 100000000 (little-endian)
            local hugeString = string.char(244, 245, 0x00, 0xe1, 0xf5, 0x05)
            local ok2 = pcall(bitser.loads, hugeString)
            assert.is_false(ok2)
        end)

        it("round-trips normal Lua tables without regressions", function()
            local input = { a = 1, b = "hello", nested = { true, false, 3.5 } }
            local decoded = bitser.loads(bitser.dumps(input))
            assert.are.same(input, decoded)
        end)
    end)

    describe("SaveManager hardening", function()
        local origSavefiles, origMaps, origDefaultMap, origChunkSize
        local origLoadLoveFile, origDumpLoveFile, origGetDirItems

        before_each(function()
            origSavefiles = SaveManager.savefiles
            origMaps = SaveManager.maps
            origDefaultMap = SaveManager.defaultMap
            origChunkSize = SaveManager.savefileChunkSize
            origLoadLoveFile = bitser.loadLoveFile
            origDumpLoveFile = bitser.dumpLoveFile
            origGetDirItems = love.filesystem.getDirectoryItems

            SaveManager.savefiles = {}
            SaveManager.maps = {}
            SaveManager.defaultMap = {}
            SaveManager.savefileChunkSize = {}
        end)

        after_each(function()
            SaveManager.savefiles = origSavefiles
            SaveManager.maps = origMaps
            SaveManager.defaultMap = origDefaultMap
            SaveManager.savefileChunkSize = origChunkSize
            bitser.loadLoveFile = origLoadLoveFile
            bitser.dumpLoveFile = origDumpLoveFile
            love.filesystem.getDirectoryItems = origGetDirItems
        end)

        it("sanitizes save names and rejects traversal or control characters", function()
            assert.are.equal("mysave", SaveManager:sanitizeSaveName("MySave"))
            assert.are.equal("custom save 1", SaveManager:sanitizeSaveName("  Custom Save 1  "))

            assert.is_nil(SaveManager:sanitizeSaveName("../escape"))
            assert.is_nil(SaveManager:sanitizeSaveName("sub/file"))
            assert.is_nil(SaveManager:sanitizeSaveName("sub\\file"))
            assert.is_nil(SaveManager:sanitizeSaveName("bad\0name"))
            assert.is_nil(SaveManager:sanitizeSaveName("bad\nname"))
            assert.is_nil(SaveManager:sanitizeSaveName("."))
            assert.is_nil(SaveManager:sanitizeSaveName("   "))
            assert.is_nil(SaveManager:sanitizeSaveName(nil))
        end)

        it("respects compressed == false in SaveManager:copy via raw-byte copy", function()
            SaveManager.savefiles = {
                {
                    name = "uncompressed_save",
                    compressed = false,
                    dateCreated = "2026-01-01 00:00:00",
                    dateModified = "2026-01-01 00:00:00",
                }
            }
            local origRead = love.filesystem.read
            local origWrite = love.filesystem.write
            local readPath = nil
            local writtenPath, writtenBytes = nil, nil
            local loadCalled = false
            local dumpCalls = {}

            love.filesystem.read = function(fname)
                readPath = fname
                return "RAW_UNCOMPRESSED_BYTES"
            end
            love.filesystem.write = function(fname, data)
                writtenPath = fname
                writtenBytes = data
                return true
            end
            bitser.loadLoveFile = function()
                loadCalled = true
                return { dummy = true }
            end
            bitser.dumpLoveFile = function(fname, data, nocompress)
                dumpCalls[#dumpCalls + 1] = { fname = fname, data = data, nocompress = nocompress }
            end

            local ok, err = pcall(function()
                local copyOk, copyErr = SaveManager:copy("uncompressed_save", "CopiedSave")
                assert.is_true(copyOk, tostring(copyErr))
            end)
            love.filesystem.read = origRead
            love.filesystem.write = origWrite
            assert.is_true(ok, tostring(err))

            assert.is_false(loadCalled)
            assert.are.equal(_G.SAVEGAME_DIR .. "/uncompressed_save.bin", readPath)
            assert.are.equal(_G.SAVEGAME_DIR .. "/copiedsave.bin", writtenPath)
            assert.are.equal("RAW_UNCOMPRESSED_BYTES", writtenBytes)
            assert.are.equal(1, #dumpCalls)
            assert.are.equal(_G.SAVEGAME_DIR .. "/copiedsave_metadata.bin", dumpCalls[1].fname)
            assert.is_false(dumpCalls[1].data.compressed)
        end)

        it("skips corrupt metadata files without crashing in getSaveFiles", function()
            love.filesystem.getDirectoryItems = function()
                return { "corrupt_metadata.bin", "good_metadata.bin" }
            end
            bitser.loadLoveFile = function(fname)
                if fname:find("corrupt_metadata.bin", 1, true) then
                    error("malformed serialized data")
                end
                return {
                    name = "good",
                    dateModified = "2026-01-02 12:00:00",
                    w = 8,
                    h = 8,
                }
            end

            local ok = pcall(function()
                SaveManager:getSaveFiles()
            end)
            assert.is_true(ok)
            assert.are.equal(1, #SaveManager.savefiles)
            assert.are.equal("good", SaveManager.savefiles[1].name)
        end)
    end)

    describe("11-float instanced mesh vertex preservation", function()
        local origObjectMesh

        before_each(function()
            origObjectMesh = _G.state.objectMesh
        end)

        after_each(function()
            _G.state.objectMesh = origObjectMesh
        end)

        local function makeMockMesh()
            local verts = {
                [5] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }
            }
            local cleared = {}
            return {
                verts = verts,
                cleared = cleared,
                getVertex = function(_, idx)
                    return unpack(verts[idx])
                end,
                setVertex = function(_, idx, ...)
                    local args = { ... }
                    if #args == 0 then
                        verts[idx] = nil
                        cleared[idx] = true
                    else
                        verts[idx] = args
                    end
                end,
            }
        end

        it("preserves all 11 floats in Object:onVertChange", function()
            local mesh = makeMockMesh()
            _G.state.objectMesh = { [0] = { [0] = mesh } }
            local mockObj = { cx = 0, cy = 0, vertId = 5 }

            Object.onVertChange(mockObj, 5, 2)

            assert.are.equal(2, mockObj.vertId)
            assert.are.equal(5, mockObj.previousVertId)
            assert.are.same({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, mesh.verts[2])
            assert.is_true(mesh.cleared[5])
        end)

        it("preserves all 11 floats in TileKeeper:onVertChange", function()
            local mesh = makeMockMesh()
            _G.state.objectMesh = { [0] = { [0] = mesh } }
            local keeper = TileKeeper:new(0, 0, {})
            keeper.vertToData[5] = { 3, 4 }
            keeper.tileVertices[3][4] = 5

            keeper:onVertChange(5, 2)

            assert.are.same({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }, mesh.verts[2])
            assert.is_true(mesh.cleared[5])
            assert.are.equal(2, keeper.tileVertices[3][4])
            assert.is_nil(keeper.vertToData[5])
            assert.are.same({ 3, 4 }, keeper.vertToData[2])
        end)
    end)

    describe("HunterHutCrafting and HunterHut deserialization", function()
        it("sets CUT_FRAMETIME and STAB_FRAMETIME properly on deserialize", function()
            local anim = require("libraries.anim8")
            local HunterHutCrafting = _G.getClassByName("HunterHutCrafting")
            assert.is_not_nil(HunterHutCrafting)

            local capturedFrameTimes = {}
            local origNewAnimation = anim.newAnimation
            anim.newAnimation = function(frames, durations, onLoop, identifier)
                capturedFrameTimes[identifier] = durations
                return origNewAnimation(frames, durations, onLoop, identifier)
            end

            local baseData = {
                gx = 10,
                gy = 10,
                cx = 0,
                cy = 0,
                i = 10,
                o = 10,
                x = 0,
                y = 0,
                type = "Animation",
                className = "HunterHutCrafting",
                numberOfCuts = 2,
                animated = true,
                offsetX = -35,
                offsetY = -44,
            }

            local ok, err = pcall(function()
                local cutData = {}
                for k, v in pairs(baseData) do cutData[k] = v end
                cutData.animation = {
                    animationIdentifier = "Hunter_Cut",
                    position = 1,
                    timer = 0,
                    status = "playing",
                    flippedH = false,
                    flippedV = false,
                }
                HunterHutCrafting:deserialize(cutData)

                local stabData = {}
                for k, v in pairs(baseData) do stabData[k] = v end
                stabData.animation = {
                    animationIdentifier = "Hunter_Stab",
                    position = 1,
                    timer = 0,
                    status = "playing",
                    flippedH = false,
                    flippedV = false,
                }
                HunterHutCrafting:deserialize(stabData)
            end)
            anim.newAnimation = origNewAnimation

            assert.is_true(ok, tostring(err))
            assert.are.equal(0.17, capturedFrameTimes["Hunter_Cut"])
            assert.are.equal(0.05, capturedFrameTimes["Hunter_Stab"])
        end)

        it("calls self.craftingObj on HunterHut:load when restoreExitPoint is true", function()
            local called = false
            local fakeCrafting = {
                findWorkerExitPointAndSendToFoodpile = function()
                    called = true
                end
            }
            local origDeref = _G.state.dereferenceObject
            _G.state.dereferenceObject = function()
                return fakeCrafting
            end

            local ok, err = pcall(function()
                local hut = HunterHut:allocate()
                hut:load({
                    gx = 10,
                    gy = 10,
                    cx = 0,
                    cy = 0,
                    i = 10,
                    o = 10,
                    x = 0,
                    y = 0,
                    type = "Hunter hut",
                    className = "HunterHut",
                    health = 400,
                    offsetX = 0,
                    offsetY = -37,
                    restoreExitPoint = true,
                    craftingObj = { _ref = 1 },
                })
            end)
            _G.state.dereferenceObject = origDeref

            assert.is_true(ok, tostring(err))
            assert.is_true(called)
        end)
    end)
end)
