local bit = _G.bit or require("bit")
local manifest = require("assets.tiles.terrain_v2_manifest")

local TerrainRenderer = _G.class("TerrainRenderer")

-- Tile type constants (passed to shaders/terrain.glsl in TileMeta.x)
local TILE_TYPE_LAND = 0
local TILE_TYPE_WATER = 1
local TILE_TYPE_CLIFF = 2
local TILE_TYPE_SLOPE = 3
local TILE_TYPE_FOAM = 4
local TILE_TYPE_TRANSITION = 5

-- Face skew constants (passed in TileMeta.y)
local SKEW_NONE = 0
local SKEW_LEFT = -1
local SKEW_RIGHT = 1

-- Pure cliff height threshold: >= 4 height units (= 8 px vertical drop)
local CLIFF_DROP_THRESHOLD = 4

local WATER_BIOMES = {
    sea_deep = true,
    sea_walkable = true,
    sea_beach = true,
}

local DIRT_SLOPE_BIOMES = {
    dirt = true,
    beach = true,
    mountain_grass_b = true,
    land_stones_1_white_rock = true,
}

-- Priority-ordered land biome blending (higher priority paints feathered edge over lower priority)
local BIOME_PRIORITY = {
    dirt = 1,
    beach = 2,
    scarce_grass = 3,
    yellow_grass = 4,
    orange_grass = 5,
    pitch_grass = 6,
    abundant_grass = 7,
    land_stones_1_white_rock = 8,
    mountain_grass_b = 9,
}

local QUAD_VERTS = {
    { 0, 0, 0, 0, 1.0, 1.0, 1.0, 1.0 },
    { 1, 0, 1, 0, 1.0, 1.0, 1.0, 1.0 },
    { 0, 1, 0, 1, 1.0, 1.0, 1.0, 1.0 },
    { 1, 1, 1, 1, 1.0, 1.0, 1.0, 1.0 },
}

local INSTANCE_FORMAT = {
    { "InstancePosition", "float", 3 },
    { "UVOffset", "float", 2 },
    { "ImageDim", "float", 2 },
    { "QuadDim", "float", 2 },
    { "ImageShade", "float", 1 },
    { "MaskUVOffset", "float", 2 },
    { "TileMeta", "float", 3 },
}

TerrainRenderer.TILE_TYPE_LAND = TILE_TYPE_LAND
TerrainRenderer.TILE_TYPE_WATER = TILE_TYPE_WATER
TerrainRenderer.TILE_TYPE_CLIFF = TILE_TYPE_CLIFF
TerrainRenderer.TILE_TYPE_SLOPE = TILE_TYPE_SLOPE
TerrainRenderer.TILE_TYPE_FOAM = TILE_TYPE_FOAM
TerrainRenderer.TILE_TYPE_TRANSITION = TILE_TYPE_TRANSITION
TerrainRenderer.CLIFF_DROP_THRESHOLD = CLIFF_DROP_THRESHOLD

--- Pure cliff predicate (no setWalkable side effects).
--- Drops of >= 4 height units (= 8 px) render as rock cliffs; 1..3 render as soft slopes.
---@param delta number
---@return boolean
function TerrainRenderer.isCliffDrop(delta)
    return (delta or 0) >= CLIFF_DROP_THRESHOLD
end

--- Unified Z-depth formula matching Object:inferZ() and Unit:inferZ().
---@param gx integer
---@param gy integer
---@param elevation number|nil
---@return number
function TerrainRenderer.inferZ(gx, gy, elevation)
    return (gx * 0.5 + gy + ((elevation or 0) / 90)) / 3081
end

--- Deterministic global tile hash (zero chunk-repeating noise).
---@param gx integer
---@param gy integer
---@return integer non-negative integer hash
function TerrainRenderer.tileHash(gx, gy)
    local h = bit.bxor(gx * 73856093, gy * 19349663)
    if h < 0 then
        h = -h
    end
    return h
end

--- Returns numeric priority for land biome transition layering (0 for non-land / unknown).
---@param biome string|nil
---@return integer
function TerrainRenderer.getBiomePriority(biome)
    return (biome and BIOME_PRIORITY[biome]) or 0
end

--- Computes priority-ordered 4-bit cardinal + inner-corner transition overlays for a land tile.
--- Bits: N=1, E=2, S=4, W=8.
---@param centerBiome string
---@param cardinals table { N=biome, E=biome, S=biome, W=biome }
---@param diagonals table|nil { NE=biome, SE=biome, SW=biome, NW=biome }
---@return table[] overlays sorted ascending by neighbor biome priority
function TerrainRenderer.computeTransitionOverlays(centerBiome, cardinals, diagonals)
    local centerPrio = BIOME_PRIORITY[centerBiome] or 0
    if centerPrio <= 0 then
        return {}
    end

    local byBiome = {}
    local biomeList = {}
    local function ensureEntry(b)
        local entry = byBiome[b]
        if not entry then
            entry = { biome = b, priority = BIOME_PRIORITY[b], cardinalMask = 0, corners = {} }
            byBiome[b] = entry
            biomeList[#biomeList + 1] = entry
        end
        return entry
    end

    if cardinals then
        local bits = { N = 1, E = 2, S = 4, W = 8 }
        for dir, bitVal in pairs(bits) do
            local nb = cardinals[dir]
            local nbPrio = nb and BIOME_PRIORITY[nb] or 0
            if nbPrio > centerPrio then
                local entry = ensureEntry(nb)
                entry.cardinalMask = bit.bor(entry.cardinalMask, bitVal)
            end
        end
    end

    if diagonals then
        local cornerDeps = {
            { key = "NE", b1 = 1, b2 = 2 },
            { key = "SE", b1 = 4, b2 = 2 },
            { key = "SW", b1 = 4, b2 = 8 },
            { key = "NW", b1 = 1, b2 = 8 },
        }
        for _, dep in ipairs(cornerDeps) do
            local nb = diagonals[dep.key]
            local nbPrio = nb and BIOME_PRIORITY[nb] or 0
            if nbPrio > centerPrio then
                local entry = ensureEntry(nb)
                local hasAdj = bit.band(entry.cardinalMask, dep.b1) ~= 0
                    or bit.band(entry.cardinalMask, dep.b2) ~= 0
                if not hasAdj then
                    entry.corners[#entry.corners + 1] = dep.key
                end
            end
        end
    end

    table.sort(biomeList, function(a, b)
        return a.priority < b.priority
    end)
    return biomeList
end

--- Computes 4-bit shoreline foam bitmask (N=1, E=2, S=4, W=8) for a water tile bordering dry land.
---@param cardinalIsDryLand table { N=bool, E=bool, S=bool, W=bool }
---@return integer 0..15
function TerrainRenderer.computeShorelineMask(cardinalIsDryLand)
    if not cardinalIsDryLand then
        return 0
    end
    local mask = 0
    if cardinalIsDryLand.N then mask = bit.bor(mask, 1) end
    if cardinalIsDryLand.E then mask = bit.bor(mask, 2) end
    if cardinalIsDryLand.S then mask = bit.bor(mask, 4) end
    if cardinalIsDryLand.W then mask = bit.bor(mask, 8) end
    return mask
end

local function pickVariant(list, hash)
    if not list or #list == 0 then
        return nil
    end
    return list[(hash % #list) + 1]
end

local function safeGetHeight(map, gx, gy)
    if not _G.isGlobalCoordInsideMap or not _G.isGlobalCoordInsideMap(gx, gy) then
        return 0
    end
    local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local hm = map.heightmap
    if hm and hm[cx] and hm[cx][cy] and hm[cx][cy][i] then
        return hm[cx][cy][i][o] or 0
    end
    return 0
end

local function safeGetBiome(map, gx, gy)
    if not _G.isGlobalCoordInsideMap or not _G.isGlobalCoordInsideMap(gx, gy) then
        return nil
    end
    local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local t = map.terrain
    if t and t[cx] and t[cx][cy] and t[cx][cy][i] then
        return t[cx][cy][i][o]
    end
    return nil
end

local function safeIsWater(map, gx, gy)
    if _G.getWaterAt then
        local ok, res = pcall(_G.getWaterAt, gx, gy)
        if ok and res then
            return true
        end
    end
    local biome = safeGetBiome(map, gx, gy)
    return biome ~= nil and WATER_BIOMES[biome] == true
end

function TerrainRenderer:initialize()
    self.atlas = nil
    self.shader = nil
    self.chunkMeshes = {}
    self.chunkQuadMeshes = {}
    self.chunkCounts = {}
    self.chunkInstances = {}
    self.dirtyChunks = {}
    self.elapsedTime = 0
    self.uniforms = {
        u_time = 0,
        u_shadowTint = { 0.76, 0.80, 0.92 },
        u_biomeTint = { 1.00, 1.00, 0.98 },
        u_saturation = 1.00,
        u_seasonTint = { 1.00, 1.00, 1.00 },
        u_snowAmount = 0.0,
        u_droughtAmount = 0.0,
    }
end

function TerrainRenderer:ensureResources()
    if self.atlas and self.shader then
        return true
    end
    if not love or not love.graphics then
        return false
    end
    if not self.atlas then
        local okImg, img = pcall(love.graphics.newImage, manifest.atlasPath)
        if not okImg or not img then
            return false
        end
        if img.setFilter then
            img:setFilter("nearest", "nearest")
        end
        if img.setWrap then
            img:setWrap("clampzero", "clampzero")
        end
        self.atlas = img
    end
    if not self.shader then
        local okSh, sh = pcall(love.graphics.newShader, "shaders/terrain.glsl")
        if not okSh or not sh then
            return false
        end
        self.shader = sh
    end
    return true
end

function TerrainRenderer:markChunkDirty(cx, cy)
    if cx == nil or cy == nil then
        return
    end
    if not self.dirtyChunks[cx] then
        self.dirtyChunks[cx] = {}
    end
    self.dirtyChunks[cx][cy] = true
end

function TerrainRenderer:markAllDirty()
    local cw = _G.chunksWide or 0
    local ch = _G.chunksHigh or 0
    for cx = 0, cw - 1 do
        for cy = 0, ch - 1 do
            self:markChunkDirty(cx, cy)
        end
    end
end

function TerrainRenderer:isChunkDirty(cx, cy)
    return self.dirtyChunks[cx] ~= nil and self.dirtyChunks[cx][cy] == true
end

function TerrainRenderer:clear()
    self.chunkMeshes = {}
    self.chunkQuadMeshes = {}
    self.chunkCounts = {}
    self.chunkInstances = {}
    self.dirtyChunks = {}
    self.elapsedTime = 0
end

function TerrainRenderer:setUniforms(params)
    if type(params) ~= "table" then
        return
    end
    for k, v in pairs(params) do
        if self.uniforms[k] ~= nil then
            self.uniforms[k] = v
        end
    end
end

function TerrainRenderer:getUniforms()
    return self.uniforms
end

function TerrainRenderer:update(dt)
    self.elapsedTime = self.elapsedTime + (dt or 0)
    self.uniforms.u_time = self.elapsedTime
end

local function computeTileShadow(map, cx, cy, i, o, gx, gy, h)
    local elevationValue = 75 * h / (40 + h)
    local shadowValue = (map.shadowmap[cx] and map.shadowmap[cx][cy] and map.shadowmap[cx][cy][i]
        and map.shadowmap[cx][cy][i][o]) or 0
    local tileHeight = (map.buildingheightmap[cx] and map.buildingheightmap[cx][cy]
        and map.buildingheightmap[cx][cy][i] and map.buildingheightmap[cx][cy][i][o]) or 0
    local isInShadow = shadowValue > h or shadowValue > elevationValue
    local clampedShadow = math.min(math.max((shadowValue - elevationValue) / 40, 0), 0.6)

    if _G.isGlobalCoordInsideMap and _G.isGlobalCoordInsideMap(gx - 1, gy + 1) then
        local prevCx, prevCy, prevI, prevO = _G.getLocalCoordinatesFromGlobal(gx - 1, gy + 1)
        local prevHeight = (map.heightmap[prevCx] and map.heightmap[prevCx][prevCy]
            and map.heightmap[prevCx][prevCy][prevI] and map.heightmap[prevCx][prevCy][prevI][prevO]) or 0
        local prevShadow = (map.shadowmap[prevCx] and map.shadowmap[prevCx][prevCy]
            and map.shadowmap[prevCx][prevCy][prevI] and map.shadowmap[prevCx][prevCy][prevI][prevO]) or 0
        local prevBhm = map.buildingheightmap[prevCx] and map.buildingheightmap[prevCx][prevCy]
        local prevTileHeight = (prevBhm and prevBhm[prevI] and prevBhm[prevI][prevO]) or 0
        local prevInShadow = prevShadow > prevHeight
        if prevHeight <= h and prevTileHeight <= tileHeight and not prevInShadow and clampedShadow > elevationValue then
            isInShadow = false
        end
    end
    if tileHeight > 0 then
        isInShadow = true
    end

    if isInShadow then
        return math.min(0.9, math.max(0.45, 1.0 - clampedShadow))
    end
    if h > 0 then
        return math.min(1.05, 0.94 + math.min(h / 50, 0.11))
    end
    return 1.0
end

local function emitInstance(instances, x, y, z, rect, quadW, quadH, shade, maskRect, tileType, faceSkew, slopeFlag)
    if not rect then
        return
    end
    local maskX = maskRect and maskRect.x or -1
    local maskY = maskRect and maskRect.y or -1
    instances[#instances + 1] = {
        x, y, z,
        rect.x, rect.y,
        rect.w, rect.h,
        quadW or rect.w, quadH or rect.h,
        shade,
        maskX, maskY,
        tileType, faceSkew, slopeFlag,
    }
end

--- Builds the CPU instance list for a chunk (pure data construction, testable headlessly).
---@param cx integer
---@param cy integer
---@param stateOverride table|nil
---@return table instances
function TerrainRenderer:buildChunkInstances(cx, cy, stateOverride)
    local st = stateOverride or _G.state
    if not st or not st.map then
        return {}
    end
    local map = st.map
    local chunkWidth = _G.chunkWidth or 64
    local chunkHeight = _G.chunkHeight or 64
    local tileWidth = _G.tileWidth or 32
    local tileHeight = _G.tileHeight or 16
    local isoX = _G.IsoX or 0
    local isoY = _G.IsoY or 0
    local noneBiome = _G.terrainBiome and _G.terrainBiome.none or "none"

    local instances = {}
    local chunkTerrain = map.terrain and map.terrain[cx] and map.terrain[cx][cy]
    if not chunkTerrain then
        return instances
    end

    for o = 0, chunkHeight - 1 do
        for i = 0, chunkWidth - 1 do
            local biome = chunkTerrain[i] and chunkTerrain[i][o]
            if biome and biome ~= noneBiome then
                local gx = chunkWidth * cx + i
                local gy = chunkWidth * cy + o
                local h = (map.heightmap[cx] and map.heightmap[cx][cy]
                    and map.heightmap[cx][cy][i] and map.heightmap[cx][cy][i][o]) or 0
                local tileX = isoX + (i - o) * tileWidth * 0.5
                local tileY = isoY + (i + o) * tileHeight * 0.5
                local topY = tileY - h * 2
                local zBase = TerrainRenderer.inferZ(gx, gy, h)
                local hash = TerrainRenderer.tileHash(gx, gy)
                local terrainShadow = computeTileShadow(map, cx, cy, i, o, gx, gy, h)
                local isWater = safeIsWater(map, gx, gy)

                -- 1. Base ground or water diamond (true 32x16, no 1.06666x stretch)
                local baseRect
                local tileType = TILE_TYPE_LAND
                if isWater then
                    tileType = TILE_TYPE_WATER
                    local waterList = manifest.water[biome] or manifest.water.sea_deep
                    baseRect = pickVariant(waterList, hash)
                else
                    local groundList = manifest.ground[biome] or manifest.ground.abundant_grass
                    baseRect = pickVariant(groundList, hash)
                end

                emitInstance(
                    instances,
                    tileX, topY, zBase,
                    baseRect, 32, 16,
                    terrainShadow,
                    nil,
                    tileType, SKEW_NONE, 0
                )

                -- 1b. Priority-ordered biome transition overlays (land) or shoreline foam (water)
                if isWater then
                    local function isDryLand(nx, ny)
                        local nb = safeGetBiome(map, nx, ny)
                        if not nb or nb == noneBiome then
                            return false
                        end
                        if math.abs(h - safeGetHeight(map, nx, ny)) >= CLIFF_DROP_THRESHOLD then
                            return false
                        end
                        return not safeIsWater(map, nx, ny)
                    end
                    local shoreMask = TerrainRenderer.computeShorelineMask({
                        N = isDryLand(gx, gy - 1),
                        E = isDryLand(gx + 1, gy),
                        S = isDryLand(gx, gy + 1),
                        W = isDryLand(gx - 1, gy),
                    })
                    if shoreMask > 0 and manifest.water and manifest.water.foam then
                        local foamRect = manifest.water.foam[shoreMask]
                        emitInstance(
                            instances,
                            tileX, topY, zBase + 0.00002,
                            foamRect, 32, 16,
                            terrainShadow,
                            nil,
                            TILE_TYPE_FOAM, SKEW_NONE, 0
                        )
                    end
                elseif BIOME_PRIORITY[biome] then
                    local function sameLevelLandBiome(nx, ny)
                        local nb = safeGetBiome(map, nx, ny)
                        if not nb or not BIOME_PRIORITY[nb] then
                            return nil
                        end
                        local nh = safeGetHeight(map, nx, ny)
                        if math.abs(h - nh) >= CLIFF_DROP_THRESHOLD then
                            return nil
                        end
                        return nb
                    end
                    local overlays = TerrainRenderer.computeTransitionOverlays(
                        biome,
                        {
                            N = sameLevelLandBiome(gx, gy - 1),
                            E = sameLevelLandBiome(gx + 1, gy),
                            S = sameLevelLandBiome(gx, gy + 1),
                            W = sameLevelLandBiome(gx - 1, gy),
                        },
                        {
                            NE = sameLevelLandBiome(gx + 1, gy - 1),
                            SE = sameLevelLandBiome(gx + 1, gy + 1),
                            SW = sameLevelLandBiome(gx - 1, gy + 1),
                            NW = sameLevelLandBiome(gx - 1, gy - 1),
                        }
                    )
                    local layerIdx = 0
                    for _, ov in ipairs(overlays) do
                        local ovRect = pickVariant(manifest.ground[ov.biome], hash)
                        if ovRect then
                            if ov.cardinalMask > 0 then
                                layerIdx = layerIdx + 1
                                local maskRect = manifest.transitions.cardinal[ov.cardinalMask]
                                emitInstance(
                                    instances,
                                    tileX, topY, zBase + 0.00001 * layerIdx,
                                    ovRect, 32, 16,
                                    terrainShadow,
                                    maskRect,
                                    TILE_TYPE_TRANSITION, SKEW_NONE, 0
                                )
                            end
                            for _, corner in ipairs(ov.corners) do
                                layerIdx = layerIdx + 1
                                local cornerMask = manifest.transitions.corners[corner]
                                emitInstance(
                                    instances,
                                    tileX, topY, zBase + 0.00001 * layerIdx,
                                    ovRect, 32, 16,
                                    terrainShadow,
                                    cornerMask,
                                    TILE_TYPE_TRANSITION, SKEW_NONE, 0
                                )
                            end
                        end
                    end
                end

                -- 2. Forward-facing elevation drops toward camera:
                --    Left-facing (southwest):  deltaL = h - height(gx, gy + 1)
                --    Right-facing (southeast): deltaR = h - height(gx + 1, gy)
                local hLeftNeighbor = safeGetHeight(map, gx, gy + 1)
                local hRightNeighbor = safeGetHeight(map, gx + 1, gy)
                local deltaL = h - hLeftNeighbor
                local deltaR = h - hRightNeighbor

                local isIron = (not isWater) and _G.objectFromClassAtGlobal
                    and _G.objectFromClassAtGlobal(gx, gy, "Iron") or false
                local cliffZ = zBase - 0.0001
                local useDirtSlope = DIRT_SLOPE_BIOMES[biome] == true

                -- Left face (cool shadow-side lighting: 0.72..0.82 * terrainShadow)
                if deltaL > 0 then
                    local sliceH = deltaL * 2
                    local leftShade = (0.72 + ((hash % 11) / 100)) * terrainShadow
                    if isWater then
                        -- Elevated water fix: suppress grass/hill risers;
                        -- emit submerged rock bank only if dry neighbor is lower
                        if not safeIsWater(map, gx, gy + 1) then
                            local bankRect = pickVariant(manifest.cliffs.submergedLeft, hash)
                            emitInstance(
                                instances,
                                tileX, topY + 8, cliffZ,
                                bankRect, 16, sliceH,
                                leftShade,
                                nil,
                                TILE_TYPE_CLIFF, SKEW_LEFT, 1
                            )
                        end
                    elseif TerrainRenderer.isCliffDrop(deltaL) then
                        local strataRect = isIron and manifest.cliffs.leftIron
                            or pickVariant(manifest.cliffs.left, hash)
                        emitInstance(
                            instances,
                            tileX, topY + 8, cliffZ,
                            strataRect, 16, sliceH,
                            leftShade,
                            nil,
                            TILE_TYPE_CLIFF, SKEW_LEFT, 1
                        )
                        -- Lip cap at top edge (16x8)
                        local lipRect = pickVariant(manifest.cliffs.lipLeft, hash)
                        emitInstance(
                            instances,
                            tileX, topY + 8, zBase - 0.00005,
                            lipRect, 16, math.min(8, sliceH),
                            leftShade * 1.04,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_LEFT, 1
                        )
                        -- Base talus skirt anchoring into lower ground (16x8)
                        local baseTalus = pickVariant(manifest.cliffs.baseLeft, hash)
                        emitInstance(
                            instances,
                            tileX, topY + 8 + math.max(0, sliceH - 8), zBase - 0.00006,
                            baseTalus, 16, math.min(8, sliceH),
                            leftShade * 0.96,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_LEFT, 1
                        )
                    else
                        -- Soft grass/earth slope skirt for gentle drops (1..3 units)
                        local slopeList = useDirtSlope and manifest.slopes.dirtLeft or manifest.slopes.grassLeft
                        local slopeRect = pickVariant(slopeList, hash)
                        emitInstance(
                            instances,
                            tileX, topY + 8, cliffZ,
                            slopeRect, 16, sliceH,
                            leftShade * 1.08,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_LEFT, 1
                        )
                    end
                end

                -- Right face (warm sun-side lighting: 0.95..1.05 * terrainShadow)
                if deltaR > 0 then
                    local sliceH = deltaR * 2
                    local rightShade = (0.95 + (((hash + 7) % 11) / 100)) * terrainShadow
                    if isWater then
                        if not safeIsWater(map, gx + 1, gy) then
                            local bankRect = pickVariant(manifest.cliffs.submergedRight, hash)
                            emitInstance(
                                instances,
                                tileX + 16, topY + 8, cliffZ,
                                bankRect, 16, sliceH,
                                rightShade,
                                nil,
                                TILE_TYPE_CLIFF, SKEW_RIGHT, 1
                            )
                        end
                    elseif TerrainRenderer.isCliffDrop(deltaR) then
                        local strataRect = isIron and manifest.cliffs.rightIron
                            or pickVariant(manifest.cliffs.right, hash)
                        emitInstance(
                            instances,
                            tileX + 16, topY + 8, cliffZ,
                            strataRect, 16, sliceH,
                            rightShade,
                            nil,
                            TILE_TYPE_CLIFF, SKEW_RIGHT, 1
                        )
                        local lipRect = pickVariant(manifest.cliffs.lipRight, hash)
                        emitInstance(
                            instances,
                            tileX + 16, topY + 8, zBase - 0.00005,
                            lipRect, 16, math.min(8, sliceH),
                            rightShade * 1.02,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_RIGHT, 1
                        )
                        local baseTalus = pickVariant(manifest.cliffs.baseRight, hash)
                        emitInstance(
                            instances,
                            tileX + 16, topY + 8 + math.max(0, sliceH - 8), zBase - 0.00006,
                            baseTalus, 16, math.min(8, sliceH),
                            rightShade * 0.96,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_RIGHT, 1
                        )
                    else
                        local slopeList = useDirtSlope and manifest.slopes.dirtRight or manifest.slopes.grassRight
                        local slopeRect = pickVariant(slopeList, hash)
                        emitInstance(
                            instances,
                            tileX + 16, topY + 8, cliffZ,
                            slopeRect, 16, sliceH,
                            rightShade,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_RIGHT, 1
                        )
                    end
                end

                -- 3. Outer corner seam (deltaL >= 4 and deltaR >= 4): 6 x sliceH ridge highlight down center crease
                if (not isWater) and TerrainRenderer.isCliffDrop(deltaL) and TerrainRenderer.isCliffDrop(deltaR) then
                    local cornerH = math.min(deltaL, deltaR) * 2
                    local cornerRect = pickVariant(manifest.cliffs.corner, hash)
                    emitInstance(
                        instances,
                        tileX + 13, topY + 16, zBase - 0.00004,
                        cornerRect, 6, cornerH,
                        terrainShadow * 1.02,
                        nil,
                        TILE_TYPE_CLIFF, SKEW_NONE, 1
                    )
                end
            end
        end
    end

    return instances
end

function TerrainRenderer:rebuildChunk(cx, cy)
    if self.dirtyChunks[cx] then
        self.dirtyChunks[cx][cy] = nil
    end

    local instances = self:buildChunkInstances(cx, cy)
    if not self.chunkInstances[cx] then
        self.chunkInstances[cx] = {}
        self.chunkCounts[cx] = {}
        self.chunkMeshes[cx] = {}
        self.chunkQuadMeshes[cx] = {}
    end
    self.chunkInstances[cx][cy] = instances
    self.chunkCounts[cx][cy] = #instances

    if #instances == 0 then
        self.chunkMeshes[cx][cy] = nil
        return 0
    end

    if _G.testMode or not self:ensureResources() then
        return #instances
    end

    local instMesh = love.graphics.newMesh(INSTANCE_FORMAT, instances, nil, "static")
    local quadMesh = self.chunkQuadMeshes[cx][cy]
    if not quadMesh then
        quadMesh = love.graphics.newMesh(QUAD_VERTS, "strip", "static")
        quadMesh:setTexture(self.atlas)
        self.chunkQuadMeshes[cx][cy] = quadMesh
    end

    quadMesh:attachAttribute("InstancePosition", instMesh, "perinstance")
    quadMesh:attachAttribute("UVOffset", instMesh, "perinstance")
    quadMesh:attachAttribute("ImageDim", instMesh, "perinstance")
    quadMesh:attachAttribute("QuadDim", instMesh, "perinstance")
    quadMesh:attachAttribute("ImageShade", instMesh, "perinstance")
    quadMesh:attachAttribute("MaskUVOffset", instMesh, "perinstance")
    quadMesh:attachAttribute("TileMeta", instMesh, "perinstance")

    self.chunkMeshes[cx][cy] = instMesh
    return #instances
end

function TerrainRenderer:sendShaderUniforms()
    if not self.shader or not self.shader.send then
        return
    end
    local hasUniform = self.shader.hasUniform
    for name, val in pairs(self.uniforms) do
        if (not hasUniform) or self.shader:hasUniform(name) then
            pcall(self.shader.send, self.shader, name, val)
        end
    end
end

function TerrainRenderer:draw()
    if _G.testMode or not _G.state or not self:ensureResources() then
        return
    end

    local chunkWidth = _G.chunkWidth or 64
    local chunkHeight = _G.chunkHeight or 64
    local tileWidth = _G.tileWidth or 32
    local tileHeight = _G.tileHeight or 16
    local scaleX = _G.state.scaleX or 1
    local viewX = _G.state.viewXview or 0
    local viewY = _G.state.viewYview or 0

    local tileStartX = (_G.state.topLeftChunkX or 0) - 1
    local tileStartY = _G.state.topLeftChunkY or 0
    local tileEndX = (_G.state.bottomRightChunkX or 0) + 1
    local tileEndY = _G.state.bottomRightChunkY or 0

    local firstRow = math.min(tileStartX + tileStartY, tileEndX + tileEndY)
    local lastRow = math.max(tileStartX + tileStartY, tileEndX + tileEndY)
    local firstColumn = math.min(tileStartX - tileStartY, tileEndX - tileEndY)
    local lastColumn = math.max(tileStartX - tileStartY, tileEndX - tileEndY)

    love.graphics.setDepthMode("greater", true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(self.shader)
    self:sendShaderUniforms()

    for row = firstRow, lastRow do
        local shift = bit.band(bit.bxor(row, firstColumn), 1)
        for column = firstColumn + shift, lastColumn, 2 do
            local xx = bit.rshift(row + column, 1)
            local yy = bit.rshift(row - column, 1)
            if _G.isChunkCoordinateInsideMap and _G.isChunkCoordinateInsideMap(xx, yy) then
                if self:isChunkDirty(xx, yy) then
                    self:rebuildChunk(xx, yy)
                end
                local count = self.chunkCounts[xx] and self.chunkCounts[xx][yy] or 0
                local quadMesh = self.chunkQuadMeshes[xx] and self.chunkQuadMeshes[xx][yy]
                if count > 0 and quadMesh then
                    local drawX = math.floor(-viewX * scaleX
                        + (xx * scaleX - yy * scaleX) * chunkWidth * tileWidth * 0.5 + 0.5)
                    local drawY = math.floor(-viewY * scaleX
                        + (xx * scaleX + yy * scaleX) * chunkHeight * tileHeight * 0.5 + 0.5)
                    love.graphics.drawInstanced(quadMesh, count, drawX, drawY, 0, scaleX, scaleX)
                end
            end
        end
    end

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode()
end

return TerrainRenderer:new()
