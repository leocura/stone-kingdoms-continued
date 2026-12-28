-- Side-effect-free dual-atlas quad, offset, and metadata loader.
-- Loads Stronghold legacy atlas (8192x16384) and Quaternius atlas (1024x4096) in an isolated
-- environment without mutating _G or requiring love.graphics for pure metadata queries.

local Registry = require("src.core.registry")

local Quads = {}
Quads.__index = Quads

Quads.LEGACY_ATLAS_PATH = "assets/tiles/stronghold_assets_packed_v12-hd.png"
Quads.LEGACY_ATLAS_W = 8192
Quads.LEGACY_ATLAS_H = 16384
Quads.QUATERNIUS_ATLAS_PATH = "assets/tiles/quaternius_atlas.png"
Quads.QUATERNIUS_ATLAS_W = 1024
Quads.QUATERNIUS_ATLAS_H = 4096

local function readSourceFile(candidates)
    for i = 1, #candidates do
        local path = candidates[i]
        if love and love.filesystem and love.filesystem.getInfo then
            local info = love.filesystem.getInfo(path)
            if info and info.type == "file" then
                local content, err = love.filesystem.read("string", path)
                if not content then
                    error(string.format("Quads: failed reading '%s': %s", path, tostring(err)), 2)
                end
                return content, path
            end
        else
            local f = io.open(path, "rb")
            if f then
                local content = f:read("*a")
                f:close()
                return content, path
            end
        end
    end
    error(string.format("Quads: none of the candidate files exist: %s", table.concat(candidates, ", ")), 2)
end

local function compileSandboxed(source, chunkName, env)
    local chunk, err = loadstring(source, chunkName)
    if not chunk then
        error(string.format("Quads: compile error in '%s': %s", chunkName, tostring(err)), 2)
    end
    setfenv(chunk, env)
    return chunk
end

local function makeMockGraphics(outDescriptors, outKeys, atlasTag)
    return {
        newQuad = function(x, y, w, h, sw, sh)
            local desc = {
                x = x,
                y = y,
                w = w,
                h = h,
                sw = sw,
                sh = sh,
                atlas = atlasTag,
            }
            outDescriptors[#outDescriptors + 1] = desc
            if outKeys then
                outKeys[desc] = true
            end
            return desc
        end,
    }
end

local function sortKeys(map)
    local keys = {}
    for k in pairs(map) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

---Loads legacy and Quaternius quad descriptors, offsets, and Quaternius metadata into a clean instance.
---@param opts? table Optional { loadLegacyOffsets = bool (default true), buildLoveQuads = bool (default false) }
---@return table
function Quads.load(opts)
    local options = opts or {}
    local loadOffsets = options.loadLegacyOffsets ~= false

    local legacyRects = {}
    local legacyOffsets = {}
    local legacyDescToKey = {}
    local legacyDescList = {}

    local legacySource, legacyPath = readSourceFile({
        "src/assets/raw/object_quads.lua",
        "objects/object_quads.lua",
    })

    local fakeLegacyG = {
        objectAtlas = {
            getDimensions = function()
                return Quads.LEGACY_ATLAS_W, Quads.LEGACY_ATLAS_H
            end,
        },
    }
    local legacyEnv = {
        _G = fakeLegacyG,
        love = { graphics = makeMockGraphics(legacyDescList, nil, "legacy") },
        pairs = pairs,
        ipairs = ipairs,
        type = type,
        tonumber = tonumber,
        tostring = tostring,
        math = math,
        table = table,
        string = string,
    }
    local legacyChunk = compileSandboxed(legacySource, "@" .. legacyPath, legacyEnv)
    local rawLegacyQuads = legacyChunk()
    for key, desc in pairs(rawLegacyQuads) do
        legacyRects[key] = desc
        legacyDescToKey[desc] = key
    end

    if loadOffsets then
        local offsetSource, offsetPath = readSourceFile({
            "src/assets/raw/quad_offset.lua",
            "objects/quad_offset.lua",
        })
        local fakeOffsetMap = {}
        local fakeOffsetG = {
            testMode = false,
            quadOffset = fakeOffsetMap,
        }
        local offsetEnv = {
            _G = fakeOffsetG,
            require = function(modName)
                if modName == "objects.object_quads" or modName == "src.assets.raw.object_quads" then
                    return rawLegacyQuads
                end
                error("Quads: unexpected require inside quad_offset: " .. tostring(modName))
            end,
            pairs = pairs,
            ipairs = ipairs,
            type = type,
        }
        local offsetChunk = compileSandboxed(offsetSource, "@" .. offsetPath, offsetEnv)
        offsetChunk()
        for desc, offset in pairs(fakeOffsetMap) do
            local key = legacyDescToKey[desc]
            if key ~= nil and type(offset) == "table" then
                legacyOffsets[key] = { offset[1] or 0, offset[2] or 0 }
            end
        end
    end

    local quatRects = {}
    local quatMeta = {}
    local quatOffsets = {}
    local quatDescList = {}

    local quatSource, quatPath = readSourceFile({
        "src/assets/raw/quaternius_quads.lua",
        "objects/quaternius_quads.lua",
    })
    local fakeQuatG = {
        quadAtlas = {},
        quadMeta = {},
        quadOffset = {},
    }
    local quatEnv = {
        _G = fakeQuatG,
        love = { graphics = makeMockGraphics(quatDescList, nil, "quaternius") },
        pairs = pairs,
        ipairs = ipairs,
        type = type,
        tonumber = tonumber,
        tostring = tostring,
        math = math,
        table = table,
        string = string,
    }
    local quatChunk = compileSandboxed(quatSource, "@" .. quatPath, quatEnv)
    local rawQuat = quatChunk()
    for key, desc in pairs(rawQuat.quads or {}) do
        quatRects[key] = desc
        local m = rawQuat.meta and rawQuat.meta[desc]
        if m then
            quatMeta[key] = m
        end
        local off = rawQuat.offsets and rawQuat.offsets[desc]
        if off then
            quatOffsets[key] = { off[1] or 0, off[2] or 0 }
        end
    end

    -- Build deterministic uint16_t registries (IDs 1..N; 0 reserved for empty/none)
    local legacyKeys = sortKeys(legacyRects)
    local quatKeys = sortKeys(quatRects)
    local legacyRegistry = Registry.new("legacy_quads", legacyKeys, { startId = 1 })
    local quatRegistry = Registry.new("quaternius_quads", quatKeys, { startId = 1 })

    local instance = setmetatable({
        legacyRects = legacyRects,
        legacyOffsets = legacyOffsets,
        legacyRegistry = legacyRegistry,
        quaterniusRects = quatRects,
        quaterniusMeta = quatMeta,
        quaterniusOffsets = quatOffsets,
        quaterniusRegistry = quatRegistry,
        _legacyLoveQuads = {},
        _quatLoveQuads = {},
        _legacyCount = #legacyKeys,
        _quatCount = #quatKeys,
    }, Quads)

    return instance
end

function Quads:getLegacyCount()
    return self._legacyCount
end

function Quads:getQuaterniusCount()
    return self._quatCount
end

function Quads:getLegacyRect(key)
    return self.legacyRects[key]
end

function Quads:getLegacyOffset(key)
    return self.legacyOffsets[key]
end

function Quads:getQuaterniusRect(key)
    return self.quaterniusRects[key]
end

function Quads:getQuaterniusMeta(key)
    return self.quaterniusMeta[key]
end

function Quads:getQuaterniusOffset(key)
    return self.quaterniusOffsets[key]
end

function Quads:getQuaterniusQuadId(key)
    return self.quaterniusRegistry:id(key)
end

function Quads:getLegacyQuadId(key)
    return self.legacyRegistry:id(key)
end

function Quads:getLoveQuad(key, atlasTag)
    if not (love and love.graphics and love.graphics.newQuad) then
        return nil
    end
    local isQuat = (atlasTag == "quaternius") or (atlasTag == nil and self.quaterniusRects[key] ~= nil)
    if isQuat then
        local cached = self._quatLoveQuads[key]
        if cached then
            return cached
        end
        local r = self.quaterniusRects[key]
        if not r then
            return nil
        end
        local q = love.graphics.newQuad(r.x, r.y, r.w, r.h, r.sw, r.sh)
        self._quatLoveQuads[key] = q
        return q
    else
        local cached = self._legacyLoveQuads[key]
        if cached then
            return cached
        end
        local r = self.legacyRects[key]
        if not r then
            return nil
        end
        local q = love.graphics.newQuad(r.x, r.y, r.w, r.h, r.sw, r.sh)
        self._legacyLoveQuads[key] = q
        return q
    end
end

function Quads:getTreeSpeciesKeys(species, variantKeys, deadKey)
    local stumpKey = "tree_" .. species .. "_stump"
    if not self.quaterniusRects[stumpKey] or not self.quaterniusRects[deadKey] then
        return nil
    end
    local variants = {}
    for i = 1, #variantKeys do
        local k = variantKeys[i]
        if not self.quaterniusRects[k] then
            return nil
        end
        variants[i] = k
    end
    local falling = {}
    for i = 1, 7 do
        local k = "tree_" .. species .. "_fall_" .. i
        if not self.quaterniusRects[k] then
            return nil
        end
        falling[i] = k
    end
    local chop = {}
    for i = 1, 3 do
        local k = "tree_" .. species .. "_chop_" .. i
        if not self.quaterniusRects[k] then
            return nil
        end
        chop[i] = k
    end
    return {
        stump = stumpKey,
        dead = deadKey,
        variants = variants,
        falling = falling,
        chop = chop,
    }
end

---Computes exact screen offsets for an N x N Quaternius building sprite.
---@param key string
---@param nTiles integer
---@return number|nil centerOffY, number|nil previewOffX, number|nil previewOffY
function Quads:getBuildingOffsets(key, nTiles)
    local meta = self.quaterniusMeta[key]
    if not (meta and meta.structureOffset) then
        return nil
    end
    local structOffY = meta.structureOffset[2] or 0
    local centerOffY = structOffY - 16 * (nTiles - 1)
    local previewOffX = 16 * (nTiles - 1)
    local previewOffY = -structOffY
    return centerOffY, previewOffX, previewOffY
end

function Quads.getLeftStripOffsetY(centerOffY, nTiles, tileIndex)
    return centerOffY + 8 * (nTiles - tileIndex)
end

function Quads.getRightStripOffsetY(centerOffY, tileIndex)
    return centerOffY + 8 * tileIndex
end

function Quads:getStructureOffsetY(key, nTiles)
    local _, previewOffX, previewOffY = self:getBuildingOffsets(key, nTiles)
    if not previewOffY then
        return nil
    end
    return -previewOffY, previewOffX, previewOffY
end

function Quads:getPropOffsets(key, nTiles)
    local meta = self.quaterniusMeta[key]
    if not (meta and meta.quadOffset) then
        return nil
    end
    local qox = meta.quadOffset[1] or 0
    local qoy = meta.quadOffset[2] or 0
    return -qox, -qoy - 8 * (nTiles - 1)
end

---Convenience cached singleton loader (lazy; does nothing on require()).
local defaultInstance = nil
function Quads.getDefault(opts)
    if not defaultInstance then
        defaultInstance = Quads.load(opts)
    end
    return defaultInstance
end

function Quads.resetDefault()
    defaultInstance = nil
end

return Quads
