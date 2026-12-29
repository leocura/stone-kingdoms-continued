-- WorldSpriteRenderer: strict render-side separation over pure FFI ECS components.
-- Owns per-chunk dynamic GPU instance Meshes for BOTH Stronghold legacy & Quaternius atlases,
-- colortable VolumeImage palettes, sprite_grounding cast shadows, ShadowLightmap tinting,
-- renderer-side 16px isometric strip emission (zero gameplay *Alias entities), and cutaway swaps.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local VisualFlags = require("src.core.visual_flags")
local Quads = require("src.assets.quads")
local ColorTables = require("src.assets.colortables")
local Animations = require("src.assets.animations")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Kinematics = require("src.sim.kinematics")
local Storage = require("src.sim.storage")
local Config = require("src.terrain.TerrainConfig")
local TerrainGrounding = require("src.terrain.TerrainGrounding")
local UniformCache = require("shaders.UniformCache")

local band = bit.band
local floor, max, min, atan2 = math.floor, math.max, math.min, math.atan2

local CHUNK_SIZE = FfiDefs.CHUNK_SIZE
local HALF_TW = Config.HALF_TILE_WIDTH
local HALF_TH = Config.HALF_TILE_HEIGHT
local FX_INV = 1.0 / FfiDefs.FX_ONE

local QUAD_UNIT_VERTS = {
    { 0, 0, 0, 0, 1.0, 1.0, 1.0, 1.0 },
    { 1, 0, 1, 0, 1.0, 1.0, 1.0, 1.0 },
    { 0, 1, 0, 1, 1.0, 1.0, 1.0, 1.0 },
    { 1, 1, 1, 1, 1.0, 1.0, 1.0, 1.0 },
}

local INSTANCE_FORMAT = {
    { "InstancePosition", "float", 3 },
    { "UVOffset",         "float", 2 },
    { "ImageDim",         "float", 2 },
    { "ImageShade",       "float", 1 },
    { "Scale",            "float", 2 },
    { "Pallete",          "float", 1 },
}

local FLORA_STAGE_SCALES = {
    [0] = 1.0,  -- stump
    [1] = 0.54, -- very small
    [2] = 0.70, -- small
    [3] = 0.86, -- medium
    [4] = 1.0,  -- large
    [5] = 1.0,  -- dead
}

local WorldSpriteRenderer = {}
WorldSpriteRenderer.__index = WorldSpriteRenderer
WorldSpriteRenderer.FLAGS = VisualFlags
WorldSpriteRenderer.UNIT_OFFSET_X = -30
WorldSpriteRenderer.UNIT_OFFSET_Y = -57

local UNIT_ANIM_SET_MAP = {
    Peasant = "Peasant",
    Woodcutter = "Woodcutter",
    OrchardFarmer = "Farmer",
    WheatFarmer = "Farmer",
    HopsFarmer = "Farmer",
    DairyFarmer = "Farmer",
    Baker = "Baker",
    Brewer = "Brewer",
    Miller = "Miller",
    Miner = "IronMiner",
    Stonemason = "Stonemason",
    Hunter = "Hunter",
    Blacksmith = "Blacksmith",
    Armorer = "Blacksmith",
    Fletcher = "Fletcher",
    Poleturner = "Fletcher",
    Tanner = "Fletcher",
    Innkeeper = "Innkeeper",
    PitchDigger = "PitchDigger",
    OxHandler = "OxHandler",
    Healer = "Healer",
    Archer = "Archer",
    Crossbowman = "Crossbowman",
    Spearman = "Spearman",
    Pikeman = "Pikeman",
    Maceman = "Maceman",
    Swordsman = "Swordsman",
    Knight = "Knight",
    Monk = "Monk",
    Engineer = "Engineer",
    Ladderman = "Ladderman",
    Lord = "Lord",
    Catapult = "Catapult",
    Trebuchet = "Trebuchet",
    Ballista = "Ballista",
    Mangonel = "Mangonel",
    BatteringRam = "BatteringRam",
    SiegeTower = "SiegeTower",
    Cow = "Cow",
    Ox = "Ox",
    Deer = "Deer",
    Rabbit = "Rabbit",
    Dog = "Dog",
    Bear = "Bear",
    Wolf = "Wolf",
    Chicken = "Chicken",
}

local function buildPaletteSliceIndex()
    local sliceMap = {}
    local idx = 0
    local slugs = ColorTables.REGISTRY:slugs()
    for i = 1, #slugs do
        local group = slugs[i]
        local count = ColorTables.getCount(group)
        for pIdx = 1, count do
            idx = idx + 1
            sliceMap[group .. ":" .. tostring(pIdx)] = idx
        end
    end
    return sliceMap
end

---@param opts? table { quads, headless, recordInstances, chunksW, chunksH }
---@return table
function WorldSpriteRenderer.new(opts)
    local options = opts or {}
    local self = setmetatable({
        headless = options.headless == true,
        recordInstances = options.recordInstances == true or options.headless == true,
        quads = options.quads or Quads.getDefault(),
        chunksW = 0,
        chunksH = 0,
        legacyAtlas = nil,
        quaterniusAtlas = nil,
        colortableVolume = nil,
        paletteSliceIndex = buildPaletteSliceIndex(), -- "GroupName:idx" -> 1-based shader palette index
        cloudTex = nil,
        mainShader = nil,
        mainUniformCache = nil,
        shadowShader = nil,
        shadowUniformCache = nil,
        legacyBatches = {},
        legacyMeshes = {},
        legacyCounts = {},
        legacyCaps = {},
        quatBatches = {},
        quatMeshes = {},
        quatCounts = {},
        quatCaps = {},
        recordedLegacy = {},
        recordedQuat = {},
        dirtyChunks = {},
        elapsedTime = 0.0,
        snowAmount = 0.0,
        shadowTint = { 0.58, 0.66, 0.80 },
        _rowScratch = {},
        _legacyRows = {},
        _quatRows = {},
    }, WorldSpriteRenderer)

    if options.chunksW and options.chunksH then
        self:allocateChunks(options.chunksW, options.chunksH)
    end
    return self
end

function WorldSpriteRenderer:allocateChunks(chunksW, chunksH)
    self:releaseChunkMeshes()
    self.chunksW = chunksW
    self.chunksH = chunksH
    local total = chunksW * chunksH
    for cidx = 0, total - 1 do
        self.legacyCounts[cidx] = 0
        self.quatCounts[cidx] = 0
        self.legacyCaps[cidx] = 0
        self.quatCaps[cidx] = 0
        self.dirtyChunks[cidx] = true
    end
end

function WorldSpriteRenderer:markChunkDirty(cx, cy)
    if cx >= 0 and cy >= 0 and cx < self.chunksW and cy < self.chunksH then
        self.dirtyChunks[cy * self.chunksW + cx] = true
    end
end

function WorldSpriteRenderer:markAllDirty()
    for cidx = 0, self.chunksW * self.chunksH - 1 do
        self.dirtyChunks[cidx] = true
    end
end

function WorldSpriteRenderer:getPaletteSlice(groupName, index)
    return self.paletteSliceIndex[groupName .. ":" .. tostring(index or 1)] or 0
end

function WorldSpriteRenderer:ensureGpuResources()
    if self.headless or not love or not love.graphics then
        return false
    end

    if not self.legacyAtlas and love.filesystem.getInfo(Quads.LEGACY_ATLAS_PATH) then
        local ok, img = pcall(love.graphics.newImage, Quads.LEGACY_ATLAS_PATH)
        if ok and img then
            if img.setFilter then img:setFilter("nearest", "nearest") end
            if img.setWrap then img:setWrap("clampzero") end
            self.legacyAtlas = img
        end
    end

    if not self.quaterniusAtlas and love.filesystem.getInfo(Quads.QUATERNIUS_ATLAS_PATH) then
        local ok, img = pcall(love.graphics.newImage, Quads.QUATERNIUS_ATLAS_PATH)
        if ok and img then
            if img.setFilter then img:setFilter("nearest", "nearest") end
            if img.setWrap then img:setWrap("clampzero") end
            self.quaterniusAtlas = img
        end
    end

    if not self.cloudTex and love.filesystem.getInfo("assets/tiles/terrain_v2_macro_cloud.png") then
        local ok, img = pcall(love.graphics.newImage, "assets/tiles/terrain_v2_macro_cloud.png")
        if ok and img then
            if img.setFilter then img:setFilter("linear", "linear") end
            if img.setWrap then img:setWrap("repeat", "repeat") end
            self.cloudTex = img
        end
    end

    if not self.colortableVolume and love.graphics.newVolumeImage then
        local slices = {}
        local sliceMap = {}
        local slugs = ColorTables.REGISTRY:slugs()
        for i = 1, #slugs do
            local group = slugs[i]
            local count = ColorTables.getCount(group)
            for pIdx = 1, count do
                local data = ColorTables.loadPaletteImageData(group, pIdx)
                if data then
                    slices[#slices + 1] = data
                    sliceMap[group .. ":" .. tostring(pIdx)] = #slices -- 1-based for shader (0 = untinted)
                end
            end
        end
        if #slices > 0 then
            local ok, vol = pcall(love.graphics.newVolumeImage, slices)
            if ok and vol then
                self.colortableVolume = vol
                self.paletteSliceIndex = sliceMap
            end
            for i = 1, #slices do
                if slices[i] and slices[i].release then
                    pcall(slices[i].release, slices[i])
                end
            end
        end
    end

    if not self.mainShader then
        local ok, sh = pcall(love.graphics.newShader, "shaders/main.glsl")
        if ok and sh then
            self.mainShader = sh
            self.mainUniformCache = UniformCache.new(sh, "WorldSpriteRenderer.main")
            if self.colortableVolume then
                self.mainUniformCache:sendIfChanged("colortables", self.colortableVolume)
            end
        end
    end

    if not self.shadowShader then
        local ok, sh = pcall(love.graphics.newShader, "shaders/sprite_grounding.glsl")
        if ok and sh then
            self.shadowShader = sh
            self.shadowUniformCache = UniformCache.new(sh, "WorldSpriteRenderer.shadow")
        end
    end

    return self.mainShader ~= nil
end

local function attachChunkBatch(atlas, capacity)
    local batch = love.graphics.newMesh(QUAD_UNIT_VERTS, "strip", "static")
    local instMesh = love.graphics.newMesh(INSTANCE_FORMAT, capacity, nil, "dynamic")
    if atlas and batch.setTexture then
        batch:setTexture(atlas)
    end
    batch:attachAttribute("InstancePosition", instMesh, "perinstance")
    batch:attachAttribute("UVOffset", instMesh, "perinstance")
    batch:attachAttribute("ImageDim", instMesh, "perinstance")
    batch:attachAttribute("ImageShade", instMesh, "perinstance")
    batch:attachAttribute("Scale", instMesh, "perinstance")
    batch:attachAttribute("Pallete", instMesh, "perinstance")
    return batch, instMesh
end

local function uploadRows(self, batches, meshes, counts, caps, cidx, rows, rowCount, atlas)
    counts[cidx] = rowCount
    if rowCount == 0 then
        return
    end
    if self.headless or not love or not love.graphics or not love.graphics.newMesh or not atlas then
        return
    end
    local cap = caps[cidx] or 0
    if not meshes[cidx] or rowCount > cap then
        local nextCap = max(rowCount, max(64, floor(cap * 1.5)))
        if meshes[cidx] and meshes[cidx].release then pcall(meshes[cidx].release, meshes[cidx]) end
        if batches[cidx] and batches[cidx].release then pcall(batches[cidx].release, batches[cidx]) end
        local batch, instMesh = attachChunkBatch(atlas, nextCap)
        batches[cidx] = batch
        meshes[cidx] = instMesh
        caps[cidx] = nextCap
    end
    -- Trim unused tail references only if reusing an oversized table via setVertices(rows, 1, rowCount)
    meshes[cidx]:setVertices(rows, 1, rowCount)
end

local function pushInstance(rows, count, x, y, z, qx, qy, qw, qh, shade, sx, sy, palette)
    local idx = count + 1
    local row = rows[idx]
    if not row then
        row = { x, y, z, qx, qy, qw, qh, shade, sx, sy, palette }
        rows[idx] = row
    else
        row[1], row[2], row[3] = x, y, z
        row[4], row[5], row[6], row[7] = qx, qy, qw, qh
        row[8] = shade
        row[9], row[10] = sx, sy
        row[11] = palette
    end
    return idx
end

local function resolveAnimatedUnitKey(quads, baseKey, udef, animId, frame, dirIdx)
    local dirName = Animations.DIRECTIONS[(dirIdx % 8) + 1] or "s"
    if udef then
        local setName = UNIT_ANIM_SET_MAP[udef.slug] or udef.slug
        local set = Animations.getSet(setName)
        if set then
            local prefix
            if animId == Kinematics.ANIM_ATTACK then
                prefix = "attack"
            elseif animId == Kinematics.ANIM_WORK then
                prefix = "work"
            elseif animId == Kinematics.ANIM_CARRY then
                prefix = "carry"
            elseif animId == Kinematics.ANIM_DIE then
                prefix = "die"
            elseif animId == Kinematics.ANIM_WALK then
                prefix = "walk"
            else
                prefix = "idle"
            end
            local clip = set[prefix .. "_" .. dirName]
                or set["walk_" .. dirName]
                or set["idle_" .. dirName]
                or set[prefix]
            if clip and #clip > 0 then
                local k = clip[(frame % #clip) + 1]
                if k and quads:getLegacyRect(k) then
                    return k
                end
            end
        end
    end
    -- Fallback: substitute direction and frame on legacy quad key (e.g. "body_archer_walk_s (1)")
    if baseKey then
        local stem = baseKey:match("^(.-)_%a+ %(%d+%)$")
        if stem then
            local fIdx = (frame % 8) + 1
            local cand = stem .. "_" .. dirName .. " (" .. tostring(fIdx) .. ")"
            if quads:getLegacyRect(cand) then
                return cand
            end
            local cand1 = stem .. "_" .. dirName .. " (1)"
            if quads:getLegacyRect(cand1) then
                return cand1
            end
        else
            local prefix2 = baseKey:match("^(.-) %(%d+%)$")
            if prefix2 then
                local fIdx = (frame % 8) + 1
                local cand = prefix2 .. " (" .. tostring(fIdx) .. ")"
                if quads:getLegacyRect(cand) then
                    return cand
                end
            end
        end
    end
    return baseKey
end

local function resolveEntityQuad(self, vis, st, pos, u)
    local isQuat = band(vis.flags, VisualFlags.QUATERNIUS) ~= 0
    local quads = self.quads

    -- Cutaway/interior quad swap driven purely by SK_Visual.flags + Prefabs catalog
    if band(vis.flags, VisualFlags.INTERIOR) ~= 0 and st ~= nil then
        local def = Prefabs.getById(st.prefab_id)
        local intKey = def and def.visual and def.visual.interiorKey
        if intKey then
            if quads:getQuaterniusRect(intKey) then
                return intKey, quads:getQuaterniusRect(intKey), quads:getQuaterniusOffset(intKey), true
            elseif quads:getLegacyRect(intKey) then
                return intKey, quads:getLegacyRect(intKey), quads:getLegacyOffset(intKey), false
            end
        end
    end

    if isQuat then
        local key = quads.quaterniusRegistry:slug(vis.quad_id)
        if not key then return nil end
        return key, quads:getQuaterniusRect(key), quads:getQuaterniusOffset(key), true
    else
        local key = quads.legacyRegistry:slug(vis.quad_id)
        if not key then return nil end
        if vis.anim_id == Kinematics.ANIM_CAMPFIRE then
            local fIdx = (vis.frame % 19) + 1
            local cfKey = "campfire (" .. tostring(fIdx) .. ")"
            if quads:getLegacyRect(cfKey) then
                key = cfKey
            end
        elseif vis.anim_id == Kinematics.ANIM_OIL_FIRE then
            local fIdx = (vis.frame % 16) + 1
            local ofKey = "anim_boiled_oil_fire (" .. tostring(fIdx) .. ")"
            if quads:getLegacyRect(ofKey) then
                key = ofKey
            end
        elseif u ~= nil and (vis.anim_id > 0 or (pos ~= nil and pos.dir ~= 4)) then
            local udef = Units.getById(u.unit_type_id)
            local dirIdx = pos ~= nil and pos.dir or 4
            local animId = vis.anim_id > 0 and vis.anim_id or Kinematics.ANIM_IDLE
            key = resolveAnimatedUnitKey(quads, key, udef, animId, vis.frame, dirIdx)
        end
        return key, quads:getLegacyRect(key), quads:getLegacyOffset(key), false
    end
end

local function resolvePaletteIndex(self, vis, u, flora, isQuat)
    if isQuat then
        return 0
    end
    if u ~= nil then
        local udef = Units.getById(u.unit_type_id)
        if udef ~= nil then
            if not udef.colortable then
                return 0
            end
            local variant = vis.palette
            if variant <= 0 then
                variant = (u.faction > 0) and u.faction or 1
            end
            return self:getPaletteSlice(udef.colortable, variant)
        end
    end
    if flora ~= nil then
        local fdef = Prefabs.getFloraById(flora.species_id)
        if fdef ~= nil then
            if not fdef.colortable then
                return 0
            end
            if vis.palette > 0 then
                return self:getPaletteSlice(fdef.colortable, vis.palette)
            end
            return 0
        end
    end
    return vis.palette
end

local function emitEntity(self, cx, cy, eid, pos, vis, pools, terrainView, legacyRows, lCount, quatRows, qCount, alpha)
    if band(vis.flags, VisualFlags.HIDDEN) ~= 0 or vis.quad_id == 0 then
        return lCount, qCount
    end
    local st = pools.Structure:get(eid)
    local u = pools.Unit ~= nil and pools.Unit:get(eid) or nil
    local key, rect, offset, isQuat = resolveEntityQuad(self, vis, st, pos, u)
    if not rect then
        return lCount, qCount
    end

    local gx, gy = pos.gx, pos.gy
    local mot = pools.Motion ~= nil and pools.Motion:get(eid) or nil
    local useFx, useFy = pos.fx, pos.fy
    if mot ~= nil and alpha ~= nil and alpha < 1.0 then
        useFx, useFy = Kinematics.getInterpolatedPos(pos, mot, alpha)
    end
    local subX = useFx * FX_INV - gx - 0.5
    local subY = useFy * FX_INV - gy - 0.5
    -- Keep static centered items exact on (0, 0) sub-tile offset
    if subX > -0.002 and subX < 0.002 then subX = 0 end
    if subY > -0.002 and subY < 0.002 then subY = 0 end

    local localI = gx - cx * CHUNK_SIZE + subX
    local localO = gy - cy * CHUNK_SIZE + subY
    local baseX = (localI - localO) * HALF_TW
    local baseY = (localI + localO) * HALF_TH

    local elevH = terrainView:sampleHeight(gx + subX + 0.5, gy + subY + 0.5)
    local elevPx = elevH * Config.CLIFF_HEIGHT_PX
    local flora = pools.Flora:get(eid)
    local palette = resolvePaletteIndex(self, vis, u, flora, isQuat)
    local flipX = band(vis.flags, VisualFlags.FLIP_X) ~= 0
    local shade = 1.0
    if st ~= nil then
        local ws = pools.Workshop ~= nil and pools.Workshop:get(eid) or nil
        if st.sleeping ~= 0 or (ws ~= nil and ws.sleeping ~= 0) then
            shade = 0.55
        elseif ws ~= nil and band(ws.flags, FfiDefs.WORKSHOP_FLAG_FALLOW) ~= 0 then
            shade = 0.80
        end
    end

    local scale = 1.0
    if isQuat and flora ~= nil then
        scale = FLORA_STAGE_SCALES[flora.stage] or 1.0
    end
    local sx = flipX and -scale or scale
    local sy = scale

    -- Renderer-side 16px isometric footprint strip emission for NxN structures (zero gameplay *Alias entities)
    local fp = pools.Footprint:get(eid)
    if band(vis.flags, VisualFlags.MULTI_STRIP) ~= 0 and fp ~= nil and fp.w >= 2 and fp.w == fp.h then
        local n = fp.w
        local def = st ~= nil and Prefabs.getById(st.prefab_id) or nil
        local structOffY
        if isQuat then
            local meta = self.quads:getQuaterniusMeta(key)
            if meta and meta.structureOffset then
                structOffY = meta.structureOffset[2] or 0
            else
                structOffY = -(rect.h - 16 * n)
            end
        else
            if def and def.visual and def.visual.previewOffsetY and def.visual.previewOffsetY ~= 0 then
                structOffY = -def.visual.previewOffsetY
            elseif offset and offset[2] and offset[2] ~= 0 then
                structOffY = offset[2]
            else
                structOffY = -(rect.h - 16 * n)
            end
        end
        local midCount = n - 1
        local totalStrips = 2 * n - 1
        local qx, qy, qw, qh = rect.x, rect.y, rect.w, rect.h
        local qRight = qx + qw
        local rows = isQuat and quatRows or legacyRows
        local cnt = isQuat and qCount or lCount
        local trimTail = isQuat and 2 or 8
        local instY = baseY + structOffY - elevPx

        for s = 1, totalStrips do
            local stripX, stripW, tileGx, tileGy, instX
            if s <= midCount then
                stripX = qx + 16 * (s - 1)
                stripW = 16
                tileGx = gx + (s - 1)
                tileGy = gy + (n - 1)
                instX = baseX - 16 * (n - s)
            elseif s == midCount + 1 then
                stripX = qx + 16 * midCount
                stripW = 32
                tileGx = gx + (n - 1)
                tileGy = gy + (n - 1)
                instX = baseX
            else
                local rightIdx = s - (midCount + 1)
                stripX = qx + 16 * (midCount + 1 + rightIdx)
                stripW = (s == totalStrips) and max(1, min(16, qRight - stripX - trimTail)) or 16
                tileGx = gx + (n - 1)
                tileGy = gy + (n - 1 - rightIdx)
                instX = baseX + 16 + 16 * rightIdx
            end
            -- Clamp strip strictly inside source quad rect to prevent atlas bleeding
            if stripX < qRight then
                local clampedW = min(stripW, qRight - stripX)
                if clampedW > 0 then
                    local z = TerrainGrounding.computeInstanceZ(terrainView, tileGx, tileGy, elevH)
                    cnt = pushInstance(rows, cnt, instX, instY, z, stripX, qy, clampedW, qh, shade, 1.0, 1.0, palette)
                end
            end
        end

        if isQuat then
            return lCount, cnt
        end
        return cnt, qCount
    end

    local isDecal = band(vis.flags, VisualFlags.DECAL) ~= 0
    local qox = offset and offset[1] or 0
    local qoy = offset and offset[2] or 0
    local unitElevPx = 0
    if u ~= nil then
        qox = qox + WorldSpriteRenderer.UNIT_OFFSET_X
        qoy = qoy + WorldSpriteRenderer.UNIT_OFFSET_Y
        unitElevPx = pos.elev_px or 0
    elseif st ~= nil and not isQuat and not isDecal then
        local def = Prefabs.getById(st.prefab_id)
        if def and def.visual then
            if def.visual.previewOffsetX and def.visual.previewOffsetX ~= 0 then
                qox = qox - def.visual.previewOffsetX
            end
            if def.visual.previewOffsetY and def.visual.previewOffsetY ~= 0 then
                qoy = qoy - def.visual.previewOffsetY
            elseif qoy == 0 and rect.h > 16 then
                local n = (fp ~= nil and fp.w > 0) and fp.w or (def.w or 1)
                qoy = -(rect.h - 16 * n)
            end
        end
    end
    if isQuat and scale ~= 1.0 then
        qox = 16 - scale * (16 - qox)
        qoy = 8 - scale * (8 - qoy)
    end
    local x = baseX + qox
    local y = baseY + qoy - elevPx - unitElevPx
    local z = TerrainGrounding.computeInstanceZ(terrainView, gx + subX, gy + subY, elevH)
    local zUnit = 1.0 / max(1, terrainView.mapW + terrainView.mapH)
    if isDecal then
        -- Ground decals (deposits, moats, pitch ditches, crop tiles) sort flat beneath vertical entities
        z = z - 2.0 * zUnit
    elseif unitElevPx > 0 then
        -- Elevated rampart/wall defenders sort cleanly above the wall surface
        z = z + (1.0 + unitElevPx / 64.0) * zUnit
    end
    if isQuat then
        qCount = pushInstance(quatRows, qCount, x, y, z, rect.x, rect.y, rect.w, rect.h, shade, sx, sy, 0)
    else
        lCount = pushInstance(legacyRows, lCount, x, y, z, rect.x, rect.y, rect.w, rect.h, shade, sx, sy, palette)
    end
    return lCount, qCount
end

local function cloneRows(rows, count)
    local out = {}
    for i = 1, count do
        local r = rows[i]
        out[i] = { r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[11] }
    end
    return out
end

local function emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
    local piles = Storage.getVisualPilesForPad(world, eid)
    if #piles == 0 then
        return lCount
    end
    local quads = self.quads
    local gx, gy = pos.gx, pos.gy
    local fp = world.pools.Footprint:get(eid)
    local fw = (fp ~= nil and fp.w > 0) and fp.w or 4
    local fh = (fp ~= nil and fp.h > 0) and fp.h or 4
    local elevH = terrainView:sampleHeight(gx + 0.5, gy + 0.5)
    local elevPx = elevH * Config.CLIFF_HEIGHT_PX
    local zUnit = 1.0 / max(1, terrainView.mapW + terrainView.mapH)
    -- Compute front-most corner Z of the Stockpile/Granary pad so piles never depth-cull below the pad floor
    local padFrontZ = TerrainGrounding.computeInstanceZ(terrainView, gx + fw - 1, gy + fh - 1, elevH)
    for i = 1, #piles do
        local p = piles[i]
        local rect = quads:getLegacyRect(p.quadName)
        if rect then
            local offset = quads:getLegacyOffset(p.quadName)
            local tx = gx + p.ox
            local ty = gy + p.oy
            local localI = tx - cx * CHUNK_SIZE
            local localO = ty - cy * CHUNK_SIZE
            local x = (localI - localO) * HALF_TW + (offset and offset[1] or 0)
            local y = (localI + localO) * HALF_TH + (offset and offset[2] or -(rect.h - 16)) - elevPx
            local tileZ = TerrainGrounding.computeInstanceZ(terrainView, tx, ty, elevH)
            local z = max(tileZ, padFrontZ) + (0.5 + i * 0.02) * zUnit
            lCount = pushInstance(legacyRows, lCount, x, y, z, rect.x, rect.y, rect.w, rect.h, 1.0, 1.0, 1.0, 0)
        end
    end
    return lCount
end

---Rebuilds dynamic GPU instance buffers for a single chunk (cx, cy).
function WorldSpriteRenderer:rebuildChunk(cx, cy, world, terrainView, spatial, alpha)
    local cidx = cy * self.chunksW + cx
    local visPool = world:getPool("Visual")
    local padPool = world:getPool("StoragePad")
    local pools = {
        Structure = world:getPool("Structure"),
        Flora = world:getPool("Flora"),
        Footprint = world:getPool("Footprint"),
        Workshop = world:getPool("Workshop"),
        Unit = world:getPool("Unit"),
        Motion = world:getPool("Motion"),
    }
    local legacyRows = self._legacyRows
    local quatRows = self._quatRows
    local lCount, qCount = 0, 0

    if spatial then
        spatial:forEachInChunk(cx, cy, function(eid, pos)
            local vis = visPool:get(eid)
            if vis ~= nil then
                lCount, qCount = emitEntity(self, cx, cy, eid, pos, vis, pools, terrainView, legacyRows, lCount, quatRows, qCount, alpha)
            end
            if padPool ~= nil and padPool:has(eid) then
                lCount = emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
            end
        end)
    else
        local posPool = world:getPool("Position")
        local x0 = cx * CHUNK_SIZE
        local y0 = cy * CHUNK_SIZE
        local x1 = x0 + CHUNK_SIZE - 1
        local y1 = y0 + CHUNK_SIZE - 1
        for i = 0, visPool.count - 1 do
            local eid = visPool.denseToEid[i]
            local pos = posPool:get(eid)
            if pos ~= nil and pos.gx >= x0 and pos.gx <= x1 and pos.gy >= y0 and pos.gy <= y1 then
                lCount, qCount = emitEntity(self, cx, cy, eid, pos, visPool.data[i], pools, terrainView, legacyRows, lCount, quatRows, qCount, alpha)
                if padPool ~= nil and padPool:has(eid) then
                    lCount = emitStoragePiles(self, world, cx, cy, eid, pos, terrainView, legacyRows, lCount)
                end
            end
        end
    end

    uploadRows(self, self.legacyBatches, self.legacyMeshes, self.legacyCounts, self.legacyCaps,
        cidx, legacyRows, lCount, self.legacyAtlas)
    uploadRows(self, self.quatBatches, self.quatMeshes, self.quatCounts, self.quatCaps,
        cidx, quatRows, qCount, self.quaterniusAtlas)

    if self.recordInstances then
        self.recordedLegacy[cidx] = cloneRows(legacyRows, lCount)
        self.recordedQuat[cidx] = cloneRows(quatRows, qCount)
    end
    self.dirtyChunks[cidx] = false
    return lCount, qCount
end

function WorldSpriteRenderer:syncDirty(world, terrainView, spatial, alpha)
    if self.chunksW ~= world.chunksW or self.chunksH ~= world.chunksH then
        self:allocateChunks(world.chunksW, world.chunksH)
    end
    self:ensureGpuResources()

    world:forEachDirtyChunk(function(cx, cy)
        self.dirtyChunks[cy * self.chunksW + cx] = true
    end)

    local rebuilt = 0
    for cy = 0, self.chunksH - 1 do
        local row = cy * self.chunksW
        for cx = 0, self.chunksW - 1 do
            if self.dirtyChunks[row + cx] then
                self:rebuildChunk(cx, cy, world, terrainView, spatial, alpha)
                rebuilt = rebuilt + 1
            end
        end
    end
    return rebuilt
end

function WorldSpriteRenderer:update(dt)
    self.elapsedTime = self.elapsedTime + (dt or 0.0)
end

function WorldSpriteRenderer:getChunkStats()
    local legacyTotal, quatTotal = 0, 0
    for cidx = 0, self.chunksW * self.chunksH - 1 do
        legacyTotal = legacyTotal + (self.legacyCounts[cidx] or 0)
        quatTotal = quatTotal + (self.quatCounts[cidx] or 0)
    end
    return {
        chunksW = self.chunksW,
        chunksH = self.chunksH,
        legacyInstances = legacyTotal,
        quaterniusInstances = quatTotal,
        totalInstances = legacyTotal + quatTotal,
    }
end

function WorldSpriteRenderer:getRecordedInstances(cx, cy)
    local cidx = cy * self.chunksW + cx
    return self.recordedLegacy[cidx] or {}, self.recordedQuat[cidx] or {}
end

---Draws visible sprite chunks in world camera space (shadows -> baked contact AO -> opaque pass).
---@param terrainView table
---@param dualGridRenderer table|nil
---@param camera table
---@return integer drawCalls
function WorldSpriteRenderer:draw(terrainView, dualGridRenderer, camera)
    if self.headless or not love or not love.graphics or not love.graphics.drawInstanced then
        return 0
    end
    if not self:ensureGpuResources() then
        return 0
    end

    local cw, ch = self.chunksW, self.chunksH
    local cx0, cy0, cx1, cy1 = camera:getVisibleChunkRange(CHUNK_SIZE, cw, ch, 1)
    local isoX, isoY = camera.isoX or 0, camera.isoY or 0
    local mapW, mapH = terrainView.mapW, terrainView.mapH
    if dualGridRenderer then
        if dualGridRenderer.snowAmount ~= nil then
            self.snowAmount = dualGridRenderer.snowAmount
        end
        if dualGridRenderer.shadowTint then
            self.shadowTint[1] = dualGridRenderer.shadowTint[1] or self.shadowTint[1]
            self.shadowTint[2] = dualGridRenderer.shadowTint[2] or self.shadowTint[2]
            self.shadowTint[3] = dualGridRenderer.shadowTint[3] or self.shadowTint[3]
        end
    end
    local lmTex = dualGridRenderer and dualGridRenderer:getShadowLightmapTexture() or nil
    local drawCalls = 0

    -- Pass 1: Dynamic cast shadows for legacy sprites (sprite_grounding.glsl, depth write off)
    if self.shadowShader and self.shadowUniformCache and self.legacyAtlas then
        local guc = self.shadowUniformCache
        love.graphics.setDepthMode(Config.DEPTH_MODE, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(self.shadowShader)
        guc:sendVec3IfChanged("u_shadowTint", self.shadowTint[1], self.shadowTint[2], self.shadowTint[3])
        guc:sendIfChanged("u_shadowAlpha", 0.24)
        guc:sendVec2IfChanged("u_sunSkew", Config.SPRITE_SHADOW_SKEW[1], Config.SPRITE_SHADOW_SKEW[2])
        guc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then guc:sendIfChanged("u_shadowLightmap", lmTex) end
        guc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        guc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        guc:sendVec2IfChanged("u_tileSize", Config.TILE_WIDTH, Config.TILE_HEIGHT)
        guc:sendIfChanged("u_shadowDepthBias", Config.SHADOW_DEPTH_BIAS)
        for cy = cy0, cy1 do
            for cx = cx0, cx1 do
                local cidx = cy * cw + cx
                local cnt = self.legacyCounts[cidx] or 0
                local batch = self.legacyBatches[cidx]
                if cnt > 0 and batch then
                    local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                    local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                    guc:sendVec2IfChanged("u_chunkOrigin", ox, oy)
                    love.graphics.drawInstanced(batch, cnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    -- Pass 2: Soft baked ground-contact shadow pass for Quaternius sprites (0 < alpha < 1, depth write off)
    local muc = self.mainUniformCache
    if muc and self.quaterniusAtlas then
        love.graphics.setDepthMode(Config.DEPTH_MODE, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(self.mainShader)
        muc:sendIfChanged("u_alphaMode", 1)
        muc:sendIfChanged("u_billboardDepthBias", -Config.SHADOW_DEPTH_BIAS)
        for cy = cy0, cy1 do
            for cx = cx0, cx1 do
                local cidx = cy * cw + cx
                local cnt = self.quatCounts[cidx] or 0
                local batch = self.quatBatches[cidx]
                if cnt > 0 and batch then
                    local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                    local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                    muc:sendVec2IfChanged("u_chunkOrigin", ox, oy)
                    love.graphics.drawInstanced(batch, cnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    -- Pass 3: Opaque sprite pass (legacy + Quaternius, depth test lequal, depth write true)
    love.graphics.setDepthMode(Config.DEPTH_MODE, true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(self.mainShader)
    if muc then
        muc:sendIfChanged("u_alphaMode", 0)
        muc:sendIfChanged("u_snowAmount", self.snowAmount)
        muc:sendVec3IfChanged(
            "u_groundFootTint",
            0.42 + 0.44 * self.snowAmount,
            0.48 + 0.42 * self.snowAmount,
            0.34 + 0.61 * self.snowAmount
        )
        muc:sendIfChanged("u_time", self.elapsedTime)
        muc:sendIfChanged("u_hasCloud", self.cloudTex and 1.0 or 0.0)
        if self.cloudTex then muc:sendIfChanged("u_cloudTex", self.cloudTex) end
        muc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then muc:sendIfChanged("u_shadowLightmap", lmTex) end
        muc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        muc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        muc:sendVec2IfChanged("u_tileSize", Config.TILE_WIDTH, Config.TILE_HEIGHT)
        muc:sendIfChanged("u_billboardDepthBias", Config.BILLBOARD_DEPTH_BIAS)
    end
    for cy = cy0, cy1 do
        for cx = cx0, cx1 do
            local cidx = cy * cw + cx
            local lCnt = self.legacyCounts[cidx] or 0
            local qCnt = self.quatCounts[cidx] or 0
            if lCnt > 0 or qCnt > 0 then
                local ox = isoX + (cx - cy) * CHUNK_SIZE * HALF_TW
                local oy = isoY + (cx + cy) * CHUNK_SIZE * HALF_TH
                if muc then muc:sendVec2IfChanged("u_chunkOrigin", ox, oy) end
                if lCnt > 0 and self.legacyBatches[cidx] then
                    love.graphics.drawInstanced(self.legacyBatches[cidx], lCnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
                if qCnt > 0 and self.quatBatches[cidx] then
                    love.graphics.drawInstanced(self.quatBatches[cidx], qCnt, ox, oy, 0, 1, 1)
                    drawCalls = drawCalls + 1
                end
            end
        end
    end

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode()
    return drawCalls
end

function WorldSpriteRenderer:releaseChunkMeshes()
    for _, m in pairs(self.legacyMeshes) do
        if m and m.release then pcall(m.release, m) end
    end
    for _, b in pairs(self.legacyBatches) do
        if b and b.release then pcall(b.release, b) end
    end
    for _, m in pairs(self.quatMeshes) do
        if m and m.release then pcall(m.release, m) end
    end
    for _, b in pairs(self.quatBatches) do
        if b and b.release then pcall(b.release, b) end
    end
    self.legacyMeshes = {}
    self.legacyBatches = {}
    self.quatMeshes = {}
    self.quatBatches = {}
    self.legacyCounts = {}
    self.quatCounts = {}
    self.legacyCaps = {}
    self.quatCaps = {}
    self.recordedLegacy = {}
    self.recordedQuat = {}
end

function WorldSpriteRenderer:destroy()
    self:releaseChunkMeshes()
    if self.legacyAtlas and self.legacyAtlas.release then pcall(self.legacyAtlas.release, self.legacyAtlas) end
    if self.quaterniusAtlas and self.quaterniusAtlas.release then pcall(self.quaterniusAtlas.release, self.quaterniusAtlas) end
    if self.colortableVolume and self.colortableVolume.release then pcall(self.colortableVolume.release, self.colortableVolume) end
    if self.cloudTex and self.cloudTex.release then pcall(self.cloudTex.release, self.cloudTex) end
    if self.mainShader and self.mainShader.release then pcall(self.mainShader.release, self.mainShader) end
    if self.shadowShader and self.shadowShader.release then pcall(self.shadowShader.release, self.shadowShader) end
    self.legacyAtlas = nil
    self.quaterniusAtlas = nil
    self.colortableVolume = nil
    self.cloudTex = nil
    self.mainShader = nil
    self.mainUniformCache = nil
    self.shadowShader = nil
    self.shadowUniformCache = nil
end


local function projectTileToScreen(camera, gx, gy, elevH)
    local wx, wy = camera:isoToScreen(gx, gy, elevH or 0)
    return camera:worldToScreenPixel(wx, wy)
end

---Draws dynamic world overlays in screen space: projectiles, healthbars, fire/damage,
---boiling oil pours, and spinning windmill sails.
---@param world table FFI ECS World
---@param terrainView table
---@param camera table
---@param opts? table { selectedUnits, fortifications }
---@return integer drawnCount
function WorldSpriteRenderer:drawOverlays(world, terrainView, camera, opts)
    if self.headless or not love or not love.graphics then
        return 0
    end
    local options = opts or {}
    local drawn = 0
    local lg = love.graphics
    local scale = camera.scale or 1.0
    local tNow = self.elapsedTime or 0

    -- 1. Spinning Windmill sails & fire/damage overlays on damaged structures and ignited PitchDitch
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local hpPool = world.pools.Health
    local fortPool = world.pools.Fortification
    if stPool ~= nil and posPool ~= nil then
        for i = 0, stPool.count - 1 do
            local eid = stPool.denseToEid[i]
            if world:alive(eid) then
                local pos = posPool:get(eid)
                if pos ~= nil then
                    local def = Prefabs.getById(stPool.data[i].prefab_id)
                    local elevH = terrainView and terrainView:getElevation(pos.gx, pos.gy) or 0
                    local sx, sy = projectTileToScreen(camera, pos.gx + 0.5, pos.gy + 0.5, elevH)
                    -- Spinning windmill sails
                    if def and def.slug == "Windmill" and self.legacyAtlas then
                        local fIdx = (floor(tNow * 10) % 16) + 1
                        local sailQuad = self.quads:getLoveQuad("anim_windmill_fan (" .. tostring(fIdx) .. ")")
                        if sailQuad then
                            lg.setColor(1, 1, 1, 1)
                            lg.draw(self.legacyAtlas, sailQuad, sx - 20 * scale, sy - 165 * scale, 0, scale, scale)
                            drawn = drawn + 1
                        end
                    end
                    -- Ignited PitchDitch / BoilingOilPot fire overlay
                    local fort = fortPool ~= nil and fortPool:get(eid) or nil
                    local isBurning = fort ~= nil and band(fort.flags, FfiDefs.FORT_FLAG_IGNITED) ~= 0
                    local hp = hpPool ~= nil and hpPool:get(eid) or nil
                    local isDamagedFire = hp ~= nil and hp.max_hp > 0 and hp.hp > 0 and hp.hp < hp.max_hp * 0.5
                    if (isBurning or isDamagedFire) and self.legacyAtlas then
                        local fIdx = (floor(tNow * 12) % 16) + 1
                        local fKey = isBurning and ("anim_boiled_oil_fire (" .. tostring(fIdx) .. ")")
                            or ("anim_inn_fire (" .. tostring((fIdx % 8) + 1) .. ")")
                        local fq = self.quads:getLoveQuad(fKey)
                        if fq then
                            lg.setColor(1, 1, 1, 0.92)
                            lg.draw(self.legacyAtlas, fq, sx - 25 * scale, sy - 28 * scale, 0, scale, scale)
                            drawn = drawn + 1
                        end
                    end
                    -- Structure healthbar when damaged
                    if hp ~= nil and hp.max_hp > 0 and hp.hp > 0 and hp.hp < hp.max_hp then
                        local ratio = max(0, min(1, hp.hp / hp.max_hp))
                        local bw = max(24, 34 * scale)
                        local bh = max(4, 5 * scale)
                        local bx = sx - bw * 0.5
                        local by = sy - 58 * scale
                        lg.setColor(0.08, 0.06, 0.05, 0.85)
                        lg.rectangle("fill", bx - 1, by - 1, bw + 2, bh + 2)
                        lg.setColor(ratio > 0.5 and 0.25 or 0.88, ratio > 0.25 and 0.78 or 0.22, 0.18, 0.95)
                        lg.rectangle("fill", bx, by, bw * ratio, bh)
                        drawn = drawn + 1
                    end
                end
            end
        end
    end

    -- 2. Boiling oil pour visual bursts tracked by Fortifications
    local forts = options.fortifications
    if forts and forts.recentOilPours then
        for i = #forts.recentOilPours, 1, -1 do
            local p = forts.recentOilPours[i]
            local age = tNow - (p.time or tNow)
            if age > 1.2 then
                table.remove(forts.recentOilPours, i)
            else
                local elevH = terrainView and terrainView:getElevation(p.gx, p.gy) or 0
                local sx, sy = projectTileToScreen(camera, p.gx + 0.5, p.gy + 0.5, elevH)
                local alpha = max(0, 1.0 - age / 1.2)
                lg.setColor(0.95, 0.42, 0.08, alpha * 0.85)
                lg.circle("fill", sx, sy, (10 + age * 18) * scale)
                lg.setColor(0.12, 0.08, 0.05, alpha * 0.75)
                lg.circle("line", sx, sy, (12 + age * 20) * scale)
                drawn = drawn + 1
            end
        end
    end

    -- 3. Unit healthbars (damaged or selected)
    local unitPool = world.pools.Unit
    local selectedSet = options.selectedSet
    if unitPool ~= nil and posPool ~= nil and hpPool ~= nil then
        for i = 0, unitPool.count - 1 do
            local eid = unitPool.denseToEid[i]
            if world:alive(eid) then
                local hp = hpPool:get(eid)
                local isSel = selectedSet ~= nil and selectedSet[eid] == true
                if hp ~= nil and hp.max_hp > 0 and hp.hp > 0 and (hp.hp < hp.max_hp or isSel) then
                    local pos = posPool:get(eid)
                    if pos ~= nil then
                        local tx = pos.fx * FX_INV
                        local ty = pos.fy * FX_INV
                        local elevH = terrainView and terrainView:sampleHeight(tx, ty) or 0
                        local sx, sy = projectTileToScreen(camera, tx, ty, elevH)
                        sy = sy - (pos.elev_px or 0) * scale
                        local ratio = max(0, min(1, hp.hp / hp.max_hp))
                        local bw = max(18, 22 * scale)
                        local bh = max(3, 4 * scale)
                        local bx = sx - bw * 0.5
                        local by = sy - 44 * scale
                        lg.setColor(0.08, 0.06, 0.05, 0.85)
                        lg.rectangle("fill", bx - 1, by - 1, bw + 2, bh + 2)
                        lg.setColor(ratio > 0.5 and 0.22 or 0.90, ratio > 0.25 and 0.82 or 0.20, 0.18, 0.95)
                        lg.rectangle("fill", bx, by, bw * ratio, bh)
                        drawn = drawn + 1
                    end
                end
            end
        end
    end

    -- 4. Active SK_Projectile arrows, bolts, fire arrows, and boulders
    local projPool = world.pools.Projectile
    if projPool ~= nil then
        for i = 0, projPool.count - 1 do
            local peid = projPool.denseToEid[i]
            if world:alive(peid) then
                local p = projPool.data[i]
                local tx = p.fx * FX_INV
                local ty = p.fy * FX_INV
                local elevH = terrainView and terrainView:sampleHeight(tx, ty) or 0
                local gxScr, gyScr = projectTileToScreen(camera, tx, ty, elevH)
                local pz = max(0, p.fz * FX_INV) * 16 * scale
                local pyScr = gyScr - pz
                -- Ground shadow
                lg.setColor(0, 0, 0, 0.30)
                lg.ellipse("fill", gxScr, gyScr, 4 * scale, 2 * scale)
                -- Velocity vector in isometric screen space for orientation
                local vIsoX = (p.vfx - p.vfy) * HALF_TW
                local vIsoY = (p.vfx + p.vfy) * HALF_TH - p.vfz * 16
                local angle = atan2(vIsoY, vIsoX)
                local isFire = band(p.flags, FfiDefs.PROJ_FLAG_FIRE) ~= 0
                local isRock = (p.kind == 3 or p.kind == 4) -- boulder / cow / siege stone
                if isRock then
                    local rockQuad = self.legacyAtlas and self.quads:getLoveQuad("body_missile_stone_big (1)") or nil
                    if rockQuad then
                        lg.setColor(1, 1, 1, 1)
                        lg.draw(self.legacyAtlas, rockQuad, gxScr, pyScr, angle, scale, scale, 9, 9)
                    else
                        lg.setColor(0.55, 0.53, 0.50, 1)
                        lg.circle("fill", gxScr, pyScr, 5 * scale)
                    end
                else
                    local len = 10 * scale
                    local dx = math.cos(angle) * len
                    local dy = math.sin(angle) * len
                    lg.setLineWidth(max(1.5, 2.0 * scale))
                    if isFire then
                        lg.setColor(1.0, 0.52, 0.12, 0.95)
                        lg.line(gxScr - dx, pyScr - dy, gxScr + dx, pyScr + dy)
                        lg.setColor(1.0, 0.85, 0.25, 0.95)
                        lg.circle("fill", gxScr + dx, pyScr + dy, 3 * scale)
                    else
                        lg.setColor(0.88, 0.82, 0.68, 0.95)
                        lg.line(gxScr - dx, pyScr - dy, gxScr + dx, pyScr + dy)
                    end
                    lg.setLineWidth(1)
                end
                drawn = drawn + 1
            end
        end
    end

    lg.setColor(1, 1, 1, 1)
    return drawn
end

---Draws a translucent tinted building sprite ghost for BuildTool preview.
function WorldSpriteRenderer:drawBuildingGhost(def, gx, gy, terrainView, camera, valid)
    if self.headless or not love or not love.graphics or not def or not def.visual then
        return false
    end
    self:ensureGpuResources()
    local quads = self.quads
    local atlas, loveQuad, rect, isQuat
    local qKey = def.visual.quaterniusKey
    if qKey and self.quaterniusAtlas and quads:getQuaterniusRect(qKey) then
        atlas = self.quaterniusAtlas
        rect = quads:getQuaterniusRect(qKey)
        loveQuad = quads:getLoveQuad(qKey, true)
        isQuat = true
    else
        local lKey = def.visual.legacyQuad
        if lKey and self.legacyAtlas and quads:getLegacyRect(lKey) then
            atlas = self.legacyAtlas
            rect = quads:getLegacyRect(lKey)
            loveQuad = quads:getLoveQuad(lKey, false)
            isQuat = false
        end
    end
    if not atlas or not loveQuad or not rect then
        return false
    end
    local elevH = terrainView and terrainView:getElevation(gx, gy) or 0
    local sx, sy = projectTileToScreen(camera, gx, gy, elevH)
    local scale = camera.scale or 1.0
    local n = def.w or 1
    local offX, offY
    if isQuat then
        local meta = quads:getQuaterniusMeta(qKey)
        offX = -16 * (n - 1)
        offY = (meta and meta.structureOffset and meta.structureOffset[2]) or -(rect.h - 16 * n)
    else
        offX = -(def.visual.previewOffsetX or (16 * (n - 1)))
        offY = -(def.visual.previewOffsetY or max(0, rect.h - 16 * n))
    end
    local lg = love.graphics
    if valid then
        lg.setColor(0.55, 1.0, 0.58, 0.68)
    else
        lg.setColor(1.0, 0.35, 0.30, 0.65)
    end
    lg.draw(atlas, loveQuad, sx + offX * scale, sy + offY * scale, 0, scale, scale)
    lg.setColor(1, 1, 1, 1)
    return true
end


---Draws a translucent tinted building sprite ghost in world camera space (for BuildTool:drawWorld).
function WorldSpriteRenderer:drawBuildingGhostWorld(def, gx, gy, terrainView, camera, valid)
    if self.headless or not love or not love.graphics or not def or not def.visual then
        return false
    end
    self:ensureGpuResources()
    local quads = self.quads
    local atlas, loveQuad, rect, isQuat
    local qKey = def.visual.quaterniusKey
    if qKey and self.quaterniusAtlas and quads:getQuaterniusRect(qKey) then
        atlas = self.quaterniusAtlas
        rect = quads:getQuaterniusRect(qKey)
        loveQuad = quads:getLoveQuad(qKey, true)
        isQuat = true
    else
        local lKey = def.visual.legacyQuad
        if lKey and self.legacyAtlas and quads:getLegacyRect(lKey) then
            atlas = self.legacyAtlas
            rect = quads:getLegacyRect(lKey)
            loveQuad = quads:getLoveQuad(lKey, false)
            isQuat = false
        end
    end
    if not atlas or not loveQuad or not rect then
        return false
    end
    local elevH = terrainView and terrainView:getElevation(gx, gy) or 0
    local wx, wy = camera:isoToScreen(gx, gy, elevH)
    local n = def.w or 1
    local offX, offY
    if isQuat then
        local meta = quads:getQuaterniusMeta(qKey)
        offX = -16 * (n - 1)
        offY = (meta and meta.structureOffset and meta.structureOffset[2]) or -(rect.h - 16 * n)
    else
        offX = -(def.visual.previewOffsetX or (16 * (n - 1)))
        offY = -(def.visual.previewOffsetY or max(0, rect.h - 16 * n))
    end
    local lg = love.graphics
    if valid then
        lg.setColor(0.58, 1.0, 0.62, 0.72)
    else
        lg.setColor(1.0, 0.35, 0.30, 0.68)
    end
    lg.draw(atlas, loveQuad, wx + offX, wy + offY)
    lg.setColor(1, 1, 1, 1)
    return true
end

return WorldSpriteRenderer
