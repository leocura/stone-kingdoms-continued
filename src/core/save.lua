-- SKV2 Binary FFI Save/Load System:
-- Serializes the authoritative ECS entity directory and dense FFI C-struct pool byte slices
-- with LZ4 block compression, CRC32 validation, zero-mutation error rejection, and atomic
-- .tmp/.bak commit via love.filesystem. Pure derived caches are never serialized and are
-- rebuilt/marked dirty on load. Zero _G mutations.

local ffi = require("ffi")
local bit = require("bit")

local band = bit.band
local bxor = bit.bxor
local rshift = bit.rshift

local Save = {}

Save.MAGIC = "SKV2"
Save.SCHEMA_VERSION = 2
Save.COMPRESSION_NONE = 0
Save.COMPRESSION_LZ4 = 1
Save.SAVES_DIR = "saves"
Save.EXTENSION = ".skv2"
Save.MAX_NAME_LEN = 64

local HEADER_SIZE = 52

local alreadyDefined = pcall(ffi.typeof, "SK_SaveHeader")
if not alreadyDefined then
    ffi.cdef[[
        typedef struct {
            char magic[4];
            uint32_t schema_version;
            uint32_t tick;
            uint32_t seed;
            uint16_t chunks_w;
            uint16_t chunks_h;
            uint32_t max_entities;
            uint32_t alive_count;
            uint32_t free_top;
            uint16_t pool_count;
            uint16_t compression;
            uint32_t meta_len;
            uint32_t uncompressed_len;
            uint32_t compressed_len;
            uint32_t payload_crc32;
        } SK_SaveHeader;
    ]]
end

-- Table-driven CRC32 (IEEE 802.3 polynomial 0xEDB88320).
local CRC32_TABLE = ffi.new("uint32_t[256]")
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if band(c, 1) ~= 0 then
            c = bxor(rshift(c, 1), 0xEDB88320)
        else
            c = rshift(c, 1)
        end
    end
    CRC32_TABLE[i] = c
end

local function u32(v)
    if v < 0 then
        return v + 4294967296
    end
    return v
end

local function computeCrc32(bytes)
    local len = #bytes
    if len == 0 then
        return 0
    end
    local ptr = ffi.cast("const uint8_t*", bytes)
    local crc = 0xFFFFFFFF
    local tbl = CRC32_TABLE
    for i = 0, len - 1 do
        crc = bxor(rshift(crc, 8), tbl[band(bxor(crc, ptr[i]), 0xFF)])
    end
    return u32(bxor(crc, 0xFFFFFFFF))
end

local function packU16LE(n)
    local buf = ffi.new("uint16_t[1]", band(n, 0xFFFF))
    return ffi.string(buf, 2)
end

local function packU32LE(n)
    local buf = ffi.new("uint32_t[1]", n)
    return ffi.string(buf, 4)
end

local function readU16LE(ptr, offset)
    local out = ffi.new("uint16_t[1]")
    ffi.copy(out, ptr + offset, 2)
    return tonumber(out[0])
end

local function readU32LE(ptr, offset)
    local out = ffi.new("uint32_t[1]")
    ffi.copy(out, ptr + offset, 4)
    return u32(tonumber(out[0]))
end

local function sanitizeMetaValue(val)
    local s = tostring(val)
    s = s:gsub("\\", "\\\\")
    s = s:gsub("\n", "\\n")
    s = s:gsub("\r", "\\r")
    return s
end

local UNESCAPE_MAP = { r = "\r", n = "\n", ["\\"] = "\\" }
local function unescapeMetaValue(val)
    return (val:gsub("\\(.)", function(ch)
        return UNESCAPE_MAP[ch] or ("\\" .. ch)
    end))
end

local function encodeMeta(meta)
    if type(meta) ~= "table" then
        return ""
    end
    local keys = {}
    for k in pairs(meta) do
        if type(k) == "string" and k:match("^[%w_]+$") then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    local lines = {}
    for i = 1, #keys do
        local k = keys[i]
        local v = meta[k]
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then
            lines[#lines + 1] = k .. "=" .. sanitizeMetaValue(v)
        end
    end
    if #lines == 0 then
        return ""
    end
    return table.concat(lines, "\n")
end

local function decodeMeta(str)
    local meta = {}
    if type(str) ~= "string" or #str == 0 then
        return meta
    end
    for line in (str .. "\n"):gmatch("([^\n]*)\n") do
        if #line > 0 then
            local eq = line:find("=", 1, true)
            if eq and eq > 1 then
                local k = line:sub(1, eq - 1)
                local rawV = line:sub(eq + 1)
                meta[k] = unescapeMetaValue(rawV)
            end
        end
    end
    return meta
end

local function validateSlotName(slotName)
    if type(slotName) ~= "string" or #slotName == 0 or #slotName > Save.MAX_NAME_LEN then
        return false, "invalid save slot name"
    end
    if slotName:find("..", 1, true) or slotName:find("/", 1, true) or slotName:find("\\", 1, true) or slotName:find("%z") then
        return false, "save slot name contains forbidden path characters"
    end
    if not slotName:match("^[%w_%-%s%.]+$") then
        return false, "save slot name contains unsupported characters"
    end
    return true, nil
end

local function slotToPath(slotName)
    return Save.SAVES_DIR .. "/" .. slotName .. Save.EXTENSION
end

local function compressPayload(payload, useLz4)
    if useLz4 and love and love.data and love.data.compress then
        local ok, compressed = pcall(love.data.compress, "string", "lz4", payload)
        if ok and type(compressed) == "string" then
            return compressed, Save.COMPRESSION_LZ4
        end
    end
    return payload, Save.COMPRESSION_NONE
end

local function decompressPayload(compressed, compression, expectedLen)
    if compression == Save.COMPRESSION_NONE then
        if #compressed ~= expectedLen then
            return nil, string.format("uncompressed payload length mismatch (got %d, expected %d)", #compressed, expectedLen)
        end
        return compressed, nil
    elseif compression == Save.COMPRESSION_LZ4 then
        if not (love and love.data and love.data.decompress) then
            return nil, "love.data.decompress is unavailable for LZ4 payload"
        end
        local ok, raw = pcall(love.data.decompress, "string", "lz4", compressed)
        if not ok or type(raw) ~= "string" then
            return nil, "LZ4 decompression failed: " .. tostring(raw)
        end
        if #raw ~= expectedLen then
            return nil, string.format("decompressed payload length mismatch (got %d, expected %d)", #raw, expectedLen)
        end
        return raw, nil
    end
    return nil, string.format("unsupported compression mode: %s", tostring(compression))
end

local function parseHeader(bytes)
    if type(bytes) ~= "string" or #bytes < HEADER_SIZE then
        return nil, "truncated SKV2 header"
    end
    local hdr = ffi.new("SK_SaveHeader")
    ffi.copy(hdr, bytes, HEADER_SIZE)
    local magic = ffi.string(hdr.magic, 4)
    if magic ~= Save.MAGIC then
        return nil, string.format("invalid SKV2 magic '%s'", magic)
    end
    local version = u32(tonumber(hdr.schema_version))
    if version ~= Save.SCHEMA_VERSION then
        return nil, string.format("unsupported SKV2 schema version %d (expected %d)", version, Save.SCHEMA_VERSION)
    end
    return {
        magic = magic,
        schemaVersion = version,
        tick = u32(tonumber(hdr.tick)),
        seed = u32(tonumber(hdr.seed)),
        chunksW = tonumber(hdr.chunks_w),
        chunksH = tonumber(hdr.chunks_h),
        maxEntities = u32(tonumber(hdr.max_entities)),
        aliveCount = u32(tonumber(hdr.alive_count)),
        freeTop = u32(tonumber(hdr.free_top)),
        poolCount = tonumber(hdr.pool_count),
        compression = tonumber(hdr.compression),
        metaLen = u32(tonumber(hdr.meta_len)),
        uncompressedLen = u32(tonumber(hdr.uncompressed_len)),
        compressedLen = u32(tonumber(hdr.compressed_len)),
        payloadCrc32 = u32(tonumber(hdr.payload_crc32)),
    }, nil
end

---Encodes an ECS World into an SKV2 binary string (header + metadata + LZ4 FFI payload).
---@param world table FFI ECS World
---@param opts? table { tick, seed, meta, compression }
---@return string blob, table headerInfo
function Save.encode(world, opts)
    if not world then
        error("Save.encode requires a World instance", 2)
    end
    local options = opts or {}
    local tick = math.max(0, math.floor(tonumber(options.tick) or 0))
    local seed = math.max(0, math.floor(tonumber(options.seed) or 0))
    local useLz4 = options.compression ~= Save.COMPRESSION_NONE and options.compress ~= false

    local dir = world:exportDirectory()
    local poolList = world.poolList
    local parts = { dir.genFlags, dir.freeList }

    for i = 1, #poolList do
        local pool = poolList[i]
        local count, elemSize, eidsBytes, dataBytes = pool:exportBytes()
        local name = pool.name
        parts[#parts + 1] = packU16LE(#name)
        parts[#parts + 1] = name
        parts[#parts + 1] = packU32LE(elemSize)
        parts[#parts + 1] = packU32LE(count)
        if count > 0 then
            parts[#parts + 1] = eidsBytes
            parts[#parts + 1] = dataBytes
        end
    end

    local rawPayload = table.concat(parts)
    local crc = computeCrc32(rawPayload)
    local compressed, compMode = compressPayload(rawPayload, useLz4)

    local metaTable = {}
    if type(options.meta) == "table" then
        for k, v in pairs(options.meta) do
            metaTable[k] = v
        end
    end
    metaTable.tick = tick
    metaTable.seed = seed
    metaTable.worldW = world.worldW
    metaTable.worldH = world.worldH
    metaTable.aliveCount = dir.aliveCount
    if not metaTable.savedAt and os and os.date then
        metaTable.savedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    end
    local metaBytes = encodeMeta(metaTable)

    local hdr = ffi.new("SK_SaveHeader")
    ffi.copy(hdr.magic, Save.MAGIC, 4)
    hdr.schema_version = Save.SCHEMA_VERSION
    hdr.tick = tick
    hdr.seed = seed
    hdr.chunks_w = world.chunksW
    hdr.chunks_h = world.chunksH
    hdr.max_entities = dir.maxEntities
    hdr.alive_count = dir.aliveCount
    hdr.free_top = dir.freeTop
    hdr.pool_count = #poolList
    hdr.compression = compMode
    hdr.meta_len = #metaBytes
    hdr.uncompressed_len = #rawPayload
    hdr.compressed_len = #compressed
    hdr.payload_crc32 = crc

    local blob = ffi.string(hdr, HEADER_SIZE) .. metaBytes .. compressed
    return blob, {
        schemaVersion = Save.SCHEMA_VERSION,
        tick = tick,
        seed = seed,
        chunksW = world.chunksW,
        chunksH = world.chunksH,
        maxEntities = dir.maxEntities,
        aliveCount = dir.aliveCount,
        poolCount = #poolList,
        compression = compMode,
        metaLen = #metaBytes,
        uncompressedLen = #rawPayload,
        compressedLen = #compressed,
        payloadCrc32 = crc,
        totalBytes = #blob,
    }
end

---Decodes and fully validates an SKV2 binary string without mutating any World.
---@param bytes string
---@return table|nil decoded, string|nil err
function Save.decode(bytes)
    local header, herr = parseHeader(bytes)
    if not header then
        return nil, herr
    end

    local expectedTotal = HEADER_SIZE + header.metaLen + header.compressedLen
    if #bytes ~= expectedTotal then
        return nil, string.format("SKV2 size mismatch (got %d bytes, expected %d)", #bytes, expectedTotal)
    end
    if header.chunksW == 0 or header.chunksH == 0 or header.maxEntities == 0 then
        return nil, "SKV2 header contains zero world dimensions or maxEntities"
    end
    if header.aliveCount > header.maxEntities or header.freeTop > header.maxEntities then
        return nil, "SKV2 entity directory counts exceed maxEntities"
    end
    if header.aliveCount + header.freeTop ~= header.maxEntities then
        return nil, "SKV2 entity directory invariant violated (aliveCount + freeTop ~= maxEntities)"
    end

    local metaStart = HEADER_SIZE + 1
    local metaStr = header.metaLen > 0 and bytes:sub(metaStart, metaStart + header.metaLen - 1) or ""
    local payloadStart = metaStart + header.metaLen
    local compressed = header.compressedLen > 0 and bytes:sub(payloadStart, payloadStart + header.compressedLen - 1) or ""

    local rawPayload, derr = decompressPayload(compressed, header.compression, header.uncompressedLen)
    if not rawPayload then
        return nil, derr
    end

    local actualCrc = computeCrc32(rawPayload)
    if actualCrc ~= header.payloadCrc32 then
        return nil, string.format("SKV2 CRC32 mismatch (got 0x%08X, expected 0x%08X)", actualCrc, header.payloadCrc32)
    end

    local ptr = ffi.cast("const uint8_t*", rawPayload)
    local totalLen = #rawPayload
    local dirBytes = header.maxEntities * 4
    if totalLen < dirBytes * 2 then
        return nil, "SKV2 payload truncated inside entity directory"
    end

    local genFlags = ffi.string(ptr, dirBytes)
    local freeList = ffi.string(ptr + dirBytes, dirBytes)
    local offset = dirBytes * 2

    local pools = {}
    local seenNames = {}
    for i = 1, header.poolCount do
        if offset + 2 > totalLen then
            return nil, string.format("SKV2 payload truncated reading pool %d name length", i)
        end
        local nameLen = readU16LE(ptr, offset)
        offset = offset + 2
        if nameLen == 0 or offset + nameLen + 8 > totalLen then
            return nil, string.format("SKV2 payload truncated reading pool %d header", i)
        end
        local name = ffi.string(ptr + offset, nameLen)
        offset = offset + nameLen
        if seenNames[name] then
            return nil, string.format("SKV2 duplicate pool descriptor '%s'", name)
        end
        seenNames[name] = true

        local elemSize = readU32LE(ptr, offset)
        offset = offset + 4
        local count = readU32LE(ptr, offset)
        offset = offset + 4

        local eidBytesLen = count * 4
        local dataBytesLen = count * elemSize
        if elemSize == 0 or offset + eidBytesLen + dataBytesLen > totalLen then
            return nil, string.format("SKV2 payload truncated reading pool '%s' bytes", name)
        end

        local eidsBytes = eidBytesLen > 0 and ffi.string(ptr + offset, eidBytesLen) or ""
        offset = offset + eidBytesLen
        local dataBytes = dataBytesLen > 0 and ffi.string(ptr + offset, dataBytesLen) or ""
        offset = offset + dataBytesLen

        pools[i] = {
            name = name,
            elemSize = elemSize,
            count = count,
            eidsBytes = eidsBytes,
            dataBytes = dataBytes,
        }
    end

    if offset ~= totalLen then
        return nil, string.format("SKV2 payload has %d trailing bytes", totalLen - offset)
    end

    return {
        header = header,
        meta = decodeMeta(metaStr),
        directory = {
            maxEntities = header.maxEntities,
            aliveCount = header.aliveCount,
            freeTop = header.freeTop,
            genFlags = genFlags,
            freeList = freeList,
        },
        pools = pools,
    }, nil
end

---Applies a previously decoded & validated SKV2 snapshot to a World and marks/rebuilds derived caches.
---@param decoded table Output of Save.decode()
---@param world table Target FFI ECS World
---@param ctx? table Optional { clock, terrainView, spatial, navSurface, pathPool, pathfinder, spriteRenderer, dualGrid }
---@return boolean ok, string|nil err
function Save.applyToWorld(decoded, world, ctx)
    if type(decoded) ~= "table" or type(decoded.header) ~= "table" or not world then
        return false, "Save.applyToWorld requires decoded snapshot and World"
    end
    local h = decoded.header
    if world.maxEntities ~= h.maxEntities then
        return false, string.format("maxEntities mismatch (save=%d, world=%d)", h.maxEntities, world.maxEntities)
    end
    if world.chunksW ~= h.chunksW or world.chunksH ~= h.chunksH then
        return false, string.format("chunk dimensions mismatch (save=%dx%d, world=%dx%d)",
            h.chunksW, h.chunksH, world.chunksW, world.chunksH)
    end

    -- Pre-validate every pool before mutating any state in world.
    local poolRecords = decoded.pools
    local targetPools = {}
    for i = 1, #poolRecords do
        local rec = poolRecords[i]
        local pool = world:getPool(rec.name)
        if not pool then
            return false, string.format("save references unknown pool '%s'", rec.name)
        end
        if pool.elemSize ~= rec.elemSize then
            return false, string.format("pool '%s' elemSize mismatch (save=%d, world=%d)",
                rec.name, rec.elemSize, pool.elemSize)
        end
        if rec.count > pool.capacity then
            return false, string.format("pool '%s' count %d exceeds capacity %d",
                rec.name, rec.count, pool.capacity)
        end
        targetPools[i] = pool
    end

    -- Commit authoritative state atomically.
    local present = {}
    world:importDirectory(decoded.directory)
    for i = 1, #poolRecords do
        local rec = poolRecords[i]
        present[rec.name] = true
        targetPools[i]:importBytes(rec.count, rec.eidsBytes, rec.dataBytes)
    end
    for i = 1, #world.poolList do
        local pool = world.poolList[i]
        if not present[pool.name] then
            pool:clear()
        end
    end

    world:markAllDirty()

    if ctx then
        if ctx.clock and ctx.clock.setTick then
            ctx.clock:setTick(h.tick)
        end
        if ctx.terrainView then
            if ctx.terrainView.syncChunkIndex then ctx.terrainView:syncChunkIndex() end
            if ctx.terrainView.recomputeAll then ctx.terrainView:recomputeAll() end
            if ctx.terrainView.markAllChunksDirty then ctx.terrainView:markAllChunksDirty() end
        end
        if ctx.spatial and ctx.spatial.rebuildAll then
            ctx.spatial:rebuildAll()
        end
        if ctx.navSurface and ctx.navSurface.rebuildAll then
            ctx.navSurface:rebuildAll(ctx.spatial)
        end
        if ctx.pathPool and ctx.pathPool.clear then
            ctx.pathPool:clear()
        end
        if ctx.pathfinder and ctx.pathfinder.clear then
            ctx.pathfinder:clear()
        end
        if ctx.dualGrid and ctx.dualGrid.markAllDirty then
            ctx.dualGrid:markAllDirty()
        end
        if ctx.spriteRenderer and ctx.spriteRenderer.markAllDirty then
            ctx.spriteRenderer:markAllDirty()
        end
        if ctx.storage and ctx.storage.bumpVersion then
            ctx.storage:bumpVersion()
        end
        if ctx.ledger and ctx.ledger.rebuild then
            ctx.ledger:rebuild()
        end
        if ctx.civic and ctx.civic.resetCache then
            ctx.civic:resetCache()
        end
    end

    return true, nil
end

local function tryAtomicRename(relSrc, relDst)
    if not (love and love.filesystem and love.filesystem.getSaveDirectory and love.filesystem.getRealDirectory and os and os.rename) then
        return false
    end
    local saveDir = love.filesystem.getSaveDirectory()
    local realSrc = love.filesystem.getRealDirectory(relSrc)
    if not saveDir or not realSrc or realSrc ~= saveDir then
        return false
    end
    local absSrc = saveDir .. "/" .. relSrc
    local absDst = saveDir .. "/" .. relDst
    local ok = os.rename(absSrc, absDst)
    return ok == true
end

---Writes an SKV2 snapshot to saves/<slotName>.skv2 using atomic .tmp/.bak swap.
---@param world table
---@param slotName string
---@param opts? table { tick, seed, meta, compression }
---@return boolean ok, table|string infoOrErr
function Save.save(world, slotName, opts)
    local valid, verr = validateSlotName(slotName)
    if not valid then
        return false, verr
    end
    if not (love and love.filesystem) then
        return false, "love.filesystem unavailable"
    end

    love.filesystem.createDirectory(Save.SAVES_DIR)
    local targetPath = slotToPath(slotName)
    local tmpPath = targetPath .. ".tmp"
    local bakPath = targetPath .. ".bak"

    local blob, info = Save.encode(world, opts)
    local wrote, werr = love.filesystem.write(tmpPath, blob)
    if not wrote then
        return false, "failed to write temp save: " .. tostring(werr)
    end
    local tmpInfo = love.filesystem.getInfo(tmpPath)
    if not tmpInfo or tmpInfo.size ~= #blob then
        pcall(love.filesystem.remove, tmpPath)
        return false, "temp save size verification failed"
    end

    local hadExisting = love.filesystem.getInfo(targetPath) ~= nil
    local oldBytes = nil
    if hadExisting then
        local renamedBak = tryAtomicRename(targetPath, bakPath)
        if not renamedBak then
            oldBytes = love.filesystem.read(targetPath)
            if oldBytes then
                love.filesystem.write(bakPath, oldBytes)
            end
        end
    end

    local committed = tryAtomicRename(tmpPath, targetPath)
    if not committed then
        local okWrite, cwerr = love.filesystem.write(targetPath, blob)
        if not okWrite then
            if hadExisting then
                if not tryAtomicRename(bakPath, targetPath) and oldBytes then
                    love.filesystem.write(targetPath, oldBytes)
                end
            end
            pcall(love.filesystem.remove, tmpPath)
            return false, "failed to commit save file: " .. tostring(cwerr)
        end
        pcall(love.filesystem.remove, tmpPath)
    end

    info.path = targetPath
    info.slot = slotName
    return true, info
end

---Reads and fully decodes saves/<slotName>.skv2 without mutating any World.
---@param slotName string
---@return table|nil decoded, string|nil err, string|nil targetPath
function Save.readDecoded(slotName)
    local valid, verr = validateSlotName(slotName)
    if not valid then
        return nil, verr
    end
    if not (love and love.filesystem) then
        return nil, "love.filesystem unavailable"
    end

    local targetPath = slotToPath(slotName)
    local bytes, rerr = love.filesystem.read(targetPath)
    if not bytes then
        return nil, "failed to read save: " .. tostring(rerr)
    end

    local decoded, derr = Save.decode(bytes)
    if not decoded then
        return nil, derr
    end
    return decoded, nil, targetPath
end

---Reads and validates saves/<slotName>.skv2 and applies it to world.
---@param world table
---@param slotName string
---@param ctx? table Optional derived-cache rebuild context passed to Save.applyToWorld()
---@return boolean ok, table|string resultOrErr
function Save.load(world, slotName, ctx)
    local decoded, derr, targetPath = Save.readDecoded(slotName)
    if not decoded then
        return false, derr
    end

    local applied, aerr = Save.applyToWorld(decoded, world, ctx)
    if not applied then
        return false, aerr
    end

    return true, {
        header = decoded.header,
        meta = decoded.meta,
        path = targetPath,
        slot = slotName,
    }
end

---Reads only the SKV2 header and metadata block without decompressing the world payload.
---@param slotName string
---@return table|nil entry, string|nil err
function Save.readMetadata(slotName)
    local valid, verr = validateSlotName(slotName)
    if not valid then
        return nil, verr
    end
    if not (love and love.filesystem) then
        return nil, "love.filesystem unavailable"
    end

    local targetPath = slotToPath(slotName)
    local hdrBytes, rerr = love.filesystem.read(targetPath, HEADER_SIZE)
    if not hdrBytes then
        return nil, "failed to read save header: " .. tostring(rerr)
    end
    local header, herr = parseHeader(hdrBytes)
    if not header then
        return nil, herr
    end

    local meta = {}
    if header.metaLen > 0 then
        local headAndMeta = love.filesystem.read(targetPath, HEADER_SIZE + header.metaLen)
        if not headAndMeta or #headAndMeta < HEADER_SIZE + header.metaLen then
            return nil, "truncated SKV2 metadata"
        end
        meta = decodeMeta(headAndMeta:sub(HEADER_SIZE + 1, HEADER_SIZE + header.metaLen))
    end

    local fInfo = love.filesystem.getInfo(targetPath)
    return {
        slot = slotName,
        path = targetPath,
        size = fInfo and fInfo.size or (HEADER_SIZE + header.metaLen + header.compressedLen),
        modtime = fInfo and fInfo.modtime or 0,
        header = header,
        meta = meta,
    }, nil
end

---Lists all valid SKV2 save files in saves/ ordered deterministically by slot name.
---@return table[] entries
function Save.listSaves()
    if not (love and love.filesystem and love.filesystem.getDirectoryItems) then
        return {}
    end
    local items = love.filesystem.getDirectoryItems(Save.SAVES_DIR)
    table.sort(items)
    local entries = {}
    local extLen = #Save.EXTENSION
    for i = 1, #items do
        local fname = items[i]
        if #fname > extLen and fname:sub(-extLen) == Save.EXTENSION then
            local slot = fname:sub(1, #fname - extLen)
            local entry = Save.readMetadata(slot)
            if entry then
                entries[#entries + 1] = entry
            end
        end
    end
    return entries
end

---Deletes a save slot and its backup file if present.
---@param slotName string
---@return boolean ok, string|nil err
function Save.delete(slotName)
    local valid, verr = validateSlotName(slotName)
    if not valid then
        return false, verr
    end
    if not (love and love.filesystem) then
        return false, "love.filesystem unavailable"
    end
    local targetPath = slotToPath(slotName)
    local removed = love.filesystem.remove(targetPath)
    pcall(love.filesystem.remove, targetPath .. ".bak")
    pcall(love.filesystem.remove, targetPath .. ".tmp")
    return removed == true, removed and nil or "save file not found"
end

Save.HEADER_SIZE = HEADER_SIZE
Save.computeCrc32 = computeCrc32

return Save