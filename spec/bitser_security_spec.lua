local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert
local after_each = b.after_each

local bitser = require("libraries.bitser")

describe("bitser security hardening (SEC-01 & SEC-02)", function()
    local origMaxDecomp = bitser.getMaxDecompressedSize()
    local origMaxComp = bitser.getMaxCompressedSize()
    local tempFiles = {}

    local function registerTemp(name)
        tempFiles[#tempFiles + 1] = name
        return name
    end

    after_each(function()
        bitser.includeMetatables(false)
        bitser.setMetatableValidator(nil)
        bitser.setMaxDecompressedSize(origMaxDecomp)
        bitser.setMaxCompressedSize(origMaxComp)
        for i = #tempFiles, 1, -1 do
            if love and love.filesystem and love.filesystem.remove then
                love.filesystem.remove(tempFiles[i])
            end
            tempFiles[i] = nil
        end
    end)

    describe("SEC-01: metatable deserialization hardening", function()
        it("defaults includeMetatables to false", function()
            assert.is_false(bitser.isIncludingMetatables())
        end)

        it("strips arbitrary metatables on round-trip by default", function()
            local mt = { __index = { hijacked = true }, tag = "evil" }
            local payload = {
                victim = setmetatable({ x = 42 }, mt),
                after = "intact",
            }
            local decoded = bitser.loads(bitser.dumps(payload))
            assert.is_nil(getmetatable(decoded.victim))
            assert.are.equal(42, decoded.victim.x)
            assert.is_nil(decoded.victim.hijacked)
            assert.are.equal("intact", decoded.after)
        end)

        it("drains tag 253 metatable payloads without desyncing stream framing or seen refs", function()
            local sharedStr = "shared_string_reference_value"
            local sharedTbl = { marker = 777 }
            local nestedMt = { __tostring = "fake_method", nested = { label = sharedStr } }
            local outerMt = setmetatable({ __index = { pwn = true }, ref = sharedStr }, nestedMt)

            bitser.includeMetatables(true)
            local raw = bitser.dumps({
                first = sharedStr,
                victim = setmetatable({ a = 1, b = sharedTbl }, outerMt),
                after = sharedStr,
                afterTbl = sharedTbl,
                tail = { ok = true, n = 999 },
            })
            bitser.includeMetatables(false)

            local decoded = bitser.loads(raw)
            assert.is_nil(getmetatable(decoded.victim))
            assert.is_nil(decoded.victim.pwn)
            assert.are.equal(1, decoded.victim.a)
            assert.are.equal(777, decoded.victim.b.marker)
            assert.are.equal(sharedStr, decoded.first)
            assert.are.equal(sharedStr, decoded.after)
            assert.are.equal(decoded.victim.b, decoded.afterTbl)
            assert.is_true(decoded.tail.ok)
            assert.are.equal(999, decoded.tail.n)
        end)

        it("supports explicit allowlisting via setMetatableValidator", function()
            local allowedMt = { safeKind = "vec2" }
            local evilMt = { safeKind = "evil" }

            bitser.includeMetatables(true)
            local raw = bitser.dumps({
                good = setmetatable({ x = 3, y = 4 }, allowedMt),
                bad = setmetatable({ x = 9 }, evilMt),
                sentinel = "ok",
            })
            bitser.includeMetatables(false)

            bitser.setMetatableValidator(function(mt)
                return type(mt) == "table" and mt.safeKind == "vec2"
            end)

            local decoded = bitser.loads(raw)
            assert.is_not_nil(getmetatable(decoded.good))
            assert.are.equal("vec2", getmetatable(decoded.good).safeKind)
            assert.is_nil(getmetatable(decoded.bad))
            assert.are.equal("ok", decoded.sentinel)

            -- When includeMetatables is true + validator, disallowed metatables error
            bitser.includeMetatables(true)
            local ok, err = pcall(bitser.loads, raw)
            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("disallowed metatable", 1, true))
        end)

        it("preserves registered class deserialization when includeMetatables is false", function()
            local DummyClass = { name = "BitserSecTestDummyClass" }
            DummyClass.__index = DummyClass
            bitser.registerClass("BitserSecTestDummyClass", DummyClass, nil, function(inst, cls)
                return setmetatable(inst, cls)
            end)
            local inst = setmetatable({ hp = 50 }, DummyClass)
            local ok, decoded = pcall(function()
                return bitser.loads(bitser.dumps(inst))
            end)
            bitser.unregisterClass("BitserSecTestDummyClass")
            assert.is_true(ok)
            assert.are.equal(50, decoded.hp)
            assert.are.equal(DummyClass, getmetatable(decoded))
        end)

        it("rejects deeply nested table bombs before overflowing the Lua stack", function()
            local depth = 150
            -- Build raw bitser stream of 150 nested 1-element array tables:
            -- tag 240 (table), 28 (small int 1 = array len), ...
            local parts = {}
            for i = 1, depth do
                parts[i] = string.char(240, 28)
            end
            parts[depth + 1] = string.char(27) -- leaf small int 0
            for i = 1, depth do
                parts[depth + 1 + i] = string.char(27) -- hash len 0
            end
            local ok, err = pcall(bitser.loads, table.concat(parts))
            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("maximum nesting depth", 1, true))
        end)
    end)

    describe("SEC-02: LZ4 decompression bomb pre-check", function()
        it("parses LÖVE LZ4 4-byte little-endian uncompressed size header", function()
            local raw = string.rep("stone_kingdoms_", 500)
            local compressed = love.data.compress("string", "lz4", raw)
            local declared, err = bitser.inspectLZ4UncompressedSize(compressed)
            assert.is_nil(err)
            assert.are.equal(#raw, declared)
        end)

        it("rejects LZ4 decompression bombs BEFORE calling love.data.decompress", function()
            local fname = registerTemp("__sec02_lz4_bomb.bin")
            -- Craft a 16-byte file claiming 300 MiB uncompressed (0x12C00000 in LE)
            local bombHeader = string.char(0x00, 0x00, 0xC0, 0x12) .. string.rep("\0", 12)
            assert.is_true(love.filesystem.write(fname, bombHeader))

            local decompressCalls = 0
            local origDecompress = love.data.decompress
            love.data.decompress = function(...)
                decompressCalls = decompressCalls + 1
                return origDecompress(...)
            end

            local ok, err = pcall(bitser.loadLoveFile, fname, true)
            love.data.decompress = origDecompress

            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("exceeds maximum allowed size", 1, true))
            assert.are.equal(0, decompressCalls)
        end)

        it("rejects truncated and zero-length LZ4 payloads before decompressing", function()
            local truncFile = registerTemp("__sec02_lz4_trunc.bin")
            assert.is_true(love.filesystem.write(truncFile, "\1\2"))

            local zeroFile = registerTemp("__sec02_lz4_zero.bin")
            assert.is_true(love.filesystem.write(zeroFile, "\0\0\0\0\1\2"))

            local decompressCalls = 0
            local origDecompress = love.data.decompress
            love.data.decompress = function(...)
                decompressCalls = decompressCalls + 1
                return origDecompress(...)
            end

            local ok1, err1 = pcall(bitser.loadLoveFile, truncFile, true)
            local ok2, err2 = pcall(bitser.loadLoveFile, zeroFile, true)
            love.data.decompress = origDecompress

            assert.is_false(ok1)
            assert.is_truthy(tostring(err1):find("truncated LZ4 header", 1, true))
            assert.is_false(ok2)
            assert.is_truthy(tostring(err2):find("empty LZ4 payload", 1, true))
            assert.are.equal(0, decompressCalls)
        end)

        it("enforces MAX_COMPRESSED_SIZE before decompressing", function()
            local fname = registerTemp("__sec02_lz4_bigcomp.bin")
            bitser.setMaxCompressedSize(32)
            local bytes = {}
            for i = 1, 200 do
                bytes[i] = string.char((i * 73 + 19) % 256)
            end
            local raw = table.concat(bytes)
            local compressed = love.data.compress("string", "lz4", raw)
            assert.is_true(#compressed > 32)
            assert.is_true(love.filesystem.write(fname, compressed))

            local decompressCalls = 0
            local origDecompress = love.data.decompress
            love.data.decompress = function(...)
                decompressCalls = decompressCalls + 1
                return origDecompress(...)
            end

            local ok, err = pcall(bitser.loadLoveFile, fname, true)
            love.data.decompress = origDecompress

            assert.is_false(ok)
            assert.is_truthy(tostring(err):find("compressed data exceeds maximum allowed size", 1, true))
            assert.are.equal(0, decompressCalls)
        end)

        it("round-trips legitimate compressed and uncompressed Love files", function()
            local compFile = registerTemp("__sec02_valid_comp.bin")
            local rawFile = registerTemp("__sec02_valid_raw.bin")
            local data = { gold = 1234, castle = "Fernhaven", units = { 1, 2, 3 } }

            bitser.dumpLoveFile(compFile, data, false)
            local loadedComp = bitser.loadLoveFile(compFile, true)
            assert.are.same(data, loadedComp)

            bitser.dumpLoveFile(rawFile, data, true)
            local loadedRaw = bitser.loadLoveFile(rawFile, false)
            assert.are.same(data, loadedRaw)
        end)
    end)
end)
