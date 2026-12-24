local b = require("busted")
local describe, it = b.describe, b.it
local assert = b.assert

describe("Remaining roadmap issues regression suite", function()
    describe("COR-07: DeerHerds bounded walkability search", function()
        it("terminates without hanging when a herd is stranded on unwalkable terrain", function()
            local DeerHerds = require("objects.Herds.DeerHerds")
            local origState = _G.state
            local calls = 0
            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 128 end,
                    getMapHeightInTiles = function() return 128 end,
                    getWalkable = function()
                        calls = calls + 1
                        return 1
                    end,
                },
            }

            local herd = { gx = 64, gy = 64, waitTimer = 25, migrating = false }
            local ok = DeerHerds:moveHerd(herd, 20)

            _G.state = origState

            assert.is_false(ok)
            assert.are.equal(64, herd.gx)
            assert.are.equal(64, herd.gy)
            assert.is_false(herd.migrating)
            assert.are.equal(0, herd.waitTimer)
            assert.is_true(calls <= 20)
        end)

        it("moves herd when a walkable tile is available within bounds", function()
            local DeerHerds = require("objects.Herds.DeerHerds")
            local origState = _G.state
            _G.state = {
                map = {
                    getMapWidthInTiles = function() return 128 end,
                    getMapHeightInTiles = function() return 128 end,
                    getWalkable = function() return 0 end,
                },
            }

            local herd = { gx = 64, gy = 64, waitTimer = 25, migrating = false }
            local ok = DeerHerds:moveHerd(herd, 10)

            _G.state = origState

            assert.is_true(ok)
            assert.is_true(herd.migrating)
            assert.is_true(herd.gx >= 0 and herd.gx < 128)
            assert.is_true(herd.gy >= 0 and herd.gy < 128)
        end)
    end)

    describe("COR-04: Blur shaders GLSL loop typing", function()
        it("uses explicit float(i) comparison with constant loop bound in blurh.glsl and blurv.glsl", function()
            for _, path in ipairs({ "shaders/blurh.glsl", "shaders/blurv.glsl" }) do
                local src = love.filesystem.read(path)
                assert.is_string(src, "expected to read " .. path)
                assert.is_nil(src:match("i%s*<=%s*steps"), path .. " must not compare int i <= float steps")
                assert.is_truthy(src:match("float%(i%)"), path .. " must explicitly cast float(i)")
                assert.is_truthy(src:match("MAX_BLUR_STEPS"), path .. " must use a constant MAX_BLUR_STEPS loop bound")
                if love.graphics and love.graphics.newShader then
                    local ok, shaderOrErr = pcall(love.graphics.newShader, path)
                    assert.is_true(ok, path .. " failed to compile: " .. tostring(shaderOrErr))
                end
            end
        end)
    end)

    describe("SEC-04: SaveManager:copy raw-byte copy", function()
        it("copies save payload bytes without bitser deserialization and preserves compression flag", function()
            local SaveManager = require("objects.Controllers.SaveManager")
            local bitser = require("libraries.bitser")
            local origSaveDir = _G.SAVEGAME_DIR
            local origSavefiles = SaveManager.savefiles

            local testDir = "saves_sec04_test"
            love.filesystem.createDirectory(testDir)
            _G.SAVEGAME_DIR = testDir

            local srcName = "sec04_src"
            local dstName = "sec04_dst"
            local rawPayload = "RAW_FFI_BINARY_PAYLOAD_\0\1\2\3_UNTOUCHED"
            local srcBin = string.format("%s/%s.bin", testDir, srcName)
            local dstBin = string.format("%s/%s.bin", testDir, dstName)
            local dstMeta = string.format("%s/%s_metadata.bin", testDir, dstName)

            assert.is_truthy(love.filesystem.write(srcBin, rawPayload))
            SaveManager.savefiles = {
                {
                    name = srcName,
                    compressed = true,
                    dateCreated = "2026-12-23 00:00:00",
                    dateModified = "2026-12-23 00:00:00",
                    isMap = false,
                },
            }

            local origLoadLoveFile = bitser.loadLoveFile
            local loadCalled = false
            bitser.loadLoveFile = function(...)
                loadCalled = true
                return origLoadLoveFile(...)
            end

            local ok, copyErr = SaveManager:copy(srcName, dstName)

            bitser.loadLoveFile = origLoadLoveFile

            local copiedBytes = love.filesystem.read(dstBin)
            local metaExists = love.filesystem.getInfo(dstMeta) ~= nil

            -- Cleanup
            love.filesystem.remove(srcBin)
            love.filesystem.remove(dstBin)
            love.filesystem.remove(dstMeta)
            love.filesystem.remove(testDir)
            _G.SAVEGAME_DIR = origSaveDir
            SaveManager.savefiles = origSavefiles

            assert.is_true(ok, tostring(copyErr))
            assert.is_false(loadCalled, "SaveManager:copy must not round-trip save payload through bitser.loadLoveFile")
            assert.are.equal(rawPayload, copiedBytes)
            assert.is_true(metaExists)
        end)
    end)

    describe("SEC-06: Raven HTTPS sender TLS verification", function()
        it("enables verify_ssl by default and forwards cafile", function()
            local luasocketSender = require("libraries.raven.senders.luasocket")
            local capturedUrl, capturedOpts
            local sender, err = luasocketSender.new({
                dsn = "https://publickey@sentry.example.com/42",
                cafile = "/etc/ssl/certs/ca-certificates.crt",
                factory = function(url, opts)
                    capturedUrl = url
                    capturedOpts = opts
                    return 200, "ok"
                end,
            })

            assert.is_nil(err)
            assert.is_truthy(sender)
            assert.is_true(sender.verify_ssl)
            assert.are.equal("/etc/ssl/certs/ca-certificates.crt", sender.cafile)

            local sent = sender:send('{"event":"test"}')
            assert.is_true(sent)
            assert.is_string(capturedUrl)
            assert.is_true(capturedOpts.verify_ssl)
            assert.are.equal("peer", capturedOpts.verify)
            assert.are.equal("/etc/ssl/certs/ca-certificates.crt", capturedOpts.cafile)
        end)

        it("allows explicit verify_ssl = false override when configured", function()
            local luasocketSender = require("libraries.raven.senders.luasocket")
            local capturedOpts
            local sender, err = luasocketSender.new({
                dsn = "https://publickey@sentry.example.com/42",
                verify_ssl = false,
                factory = function(_, opts)
                    capturedOpts = opts
                    return 200, "ok"
                end,
            })

            assert.is_nil(err)
            assert.is_false(sender.verify_ssl)
            assert.is_true(sender:send('{"event":"test"}'))
            assert.is_false(capturedOpts.verify_ssl)
            assert.are.equal("none", capturedOpts.verify)
        end)
    end)

    describe("OPS-04: Local crash log writer in ErrorHandler", function()
        it("writes a timestamped local crash log when Sentry is disabled", function()
            local ErrorHandler = require("objects.Controllers.ErrorHandler")
            local testDir = "crashes_ops04_test"
            local logPath, err = ErrorHandler.writeCrashLog("simulated crash", "stack traceback:\n\ttest.lua:1", {
                dir = testDir,
                fileTimestamp = "2026-12-23_08-00-00",
                sentryEnabled = false,
            })

            assert.is_nil(err)
            assert.are.equal(testDir .. "/crash_2026-12-23_08-00-00.log", logPath)
            local content = love.filesystem.read(logPath)

            -- Cleanup
            love.filesystem.remove(logPath)
            love.filesystem.remove(testDir)

            assert.is_string(content)
            assert.is_truthy(content:find("simulated crash", 1, true))
            assert.is_truthy(content:find("Sentry Enabled: false", 1, true))
            assert.is_truthy(content:find("Traceback:", 1, true))
        end)
    end)

    describe("TST-02: Idempotent pathfinding thread teardown", function()
        it("makes State:cleanupPathfindingThreads idempotent", function()
            local State = require("objects.State")
            local waited1, waited2 = 0, 0
            local fakeState = {
                thread = {
                    isRunning = function() return true end,
                    wait = function() waited1 = waited1 + 1 end,
                },
                thread2 = {
                    isRunning = function() return true end,
                    wait = function() waited2 = waited2 + 1 end,
                },
            }

            State.cleanupPathfindingThreads(fakeState)
            State.cleanupPathfindingThreads(fakeState)

            assert.are.equal(1, waited1)
            assert.are.equal(1, waited2)
            assert.is_nil(fakeState.thread)
            assert.is_nil(fakeState.thread2)
        end)

        it("clears Pathfinder._toClear immediately after getPath to prevent FFI UAF across reallocs", function()
            local ffi = require("ffi")
            pcall(ffi.cdef, [[
                void *calloc(size_t nitems, size_t size);
                void free(void *ptr);
                typedef struct node {
                    short _x, _y, _clearance;
                    float _h, _g, _f;
                    unsigned char walkable;
                    unsigned char walkingHeight;
                    bool _opened, _closed, init;
                    struct node *_parent;
                } node;
            ]])
            local Grid = require("libraries.jumper.grid")
            local Pathfinder = require("libraries.jumper.pathfinder")

            local origW, origH = _G.MAP_W, _G.MAP_H
            local origMap, origNodes = _G.collisionMap, _G.nodes
            local ok, err = pcall(function()
                _G.MAP_W = 32
                _G.MAP_H = 32
                for _ = 1, 10 do
                    _G.collisionMap = {}
                    for x = 0, _G.MAP_W - 1 do
                        _G.collisionMap[x] = {}
                        for y = 0, _G.MAP_H - 1 do
                            _G.collisionMap[x][y] = 0
                        end
                    end
                    local grid = Grid(_G.collisionMap)
                    local finder = Pathfinder(grid, "JPS", 0)
                    local path = finder:getPath(1, 1, 20, 20)
                    assert.is_truthy(path)
                    assert.is_nil(next(finder._toClear))
                    for x = 0, _G.MAP_W - 1 do
                        ffi.C.free(_G.nodes[x])
                    end
                    ffi.C.free(_G.nodes)
                    _G.nodes = nil
                end
            end)
            _G.MAP_W, _G.MAP_H = origW, origH
            _G.collisionMap, _G.nodes = origMap, origNodes
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("MNT-03 / OPS-01 / OPS-02 / OPS-03: Repo hygiene and licensing checks", function()
        it("confirms removed obsolete/GPL/unused files are absent and docs exist", function()
            local removedPaths = {
                "libraries/lua-star.lua",
                "csk.yaml",
                ".gitlab-ci.yml",
                "libraries/love/love_0.10.2ppa1_amd64.deb",
            }
            for _, path in ipairs(removedPaths) do
                assert.is_nil(love.filesystem.getInfo(path), path .. " should be removed")
            end

            local requiredDocs = {
                "ATTRIBUTION.md",
                "libraries/HTTPS_PROVENANCE.md",
                "docs/GIT_LFS_EVALUATION.md",
            }
            for _, path in ipairs(requiredDocs) do
                assert.is_truthy(love.filesystem.getInfo(path), path .. " should exist")
            end
        end)
    end)
end)
