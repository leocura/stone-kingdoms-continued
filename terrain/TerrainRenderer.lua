-- DEPRECATED FALLBACK BACKEND (Pass C9 TerrainV2, depthMode='greater', depthClear=0.0).
-- Managed via terrain/TerrainPipeline.lua; slated for retirement once Dual-Grid reaches parity.
local bit = _G.bit or require("bit")
local manifest = require("assets.tiles.terrain_v2_manifest")
local TerrainBake = require("terrain.TerrainBake")
local UniformCache = require("shaders.UniformCache")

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

-- Gameplay walkability / water-bank cliff threshold: >= 8 height units (matches terrain.lua heightCuttoff = 8).
local CLIFF_DROP_THRESHOLD = 8
-- Pass C8 3-tier visual cliff split threshold:
--   0..7   : Rolling Hills (smooth grass/snow diamonds with dynamic diagonal split)
--   8..23  : Steep Rocky Mountainsides (connected split-diamond triangles + elevation-projected Voronoi rock)
--   >= 24  : Sheer Plateau Cliffs (corner-matched vertical rock walls + tapered end-cap wedges)
local VISUAL_CLIFF_THRESHOLD = 24

local WATER_BIOMES = {
    sea_deep = true,
    sea_walkable = true,
    sea_beach = true,
}

local GRASSY_BIOMES = {
    abundant_grass = true,
    scarce_grass = true,
    yellow_grass = true,
    orange_grass = true,
    pitch_grass = true,
    mountain_grass_b = true,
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

-- Default diamond strip (Left, Top, Bottom, Right) folding along the Top-Bottom diagonal
local DIAMOND_VERTS = {
    { 0.0, 0.5, 0.0, 0.5, 1.0, 1.0, 1.0, 1.0 },
    { 0.5, 0.0, 0.5, 0.0, 1.0, 1.0, 1.0, 1.0 },
    { 0.5, 1.0, 0.5, 1.0, 1.0, 1.0, 1.0, 1.0 },
    { 1.0, 0.5, 1.0, 0.5, 1.0, 1.0, 1.0, 1.0 },
}

-- Alternate diamond strip (Top, Right, Left, Bottom) folding along the Left-Right diagonal (Pass C8a R1)
local DIAMOND_VERTS_ALT = {
    { 0.5, 0.0, 0.5, 0.0, 1.0, 1.0, 1.0, 1.0 },
    { 1.0, 0.5, 1.0, 0.5, 1.0, 1.0, 1.0, 1.0 },
    { 0.0, 0.5, 0.0, 0.5, 1.0, 1.0, 1.0, 1.0 },
    { 0.5, 1.0, 0.5, 1.0, 1.0, 1.0, 1.0, 1.0 },
}

-- Rectangular strip for rock cliff faces, lip caps, base talus, and outer corner ridges
local CLIFF_VERTS = {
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
    { "CornerHeights", "float", 4 },
    { "CornerShades", "float", 4 },
    { "CornerSlopes", "float", 4 },
    { "TileGridPos", "float", 4 },
    { "CliffNormalXY", "float", 4 },
}

TerrainRenderer.TILE_TYPE_LAND = TILE_TYPE_LAND
TerrainRenderer.TILE_TYPE_WATER = TILE_TYPE_WATER
TerrainRenderer.TILE_TYPE_CLIFF = TILE_TYPE_CLIFF
TerrainRenderer.TILE_TYPE_SLOPE = TILE_TYPE_SLOPE
TerrainRenderer.TILE_TYPE_FOAM = TILE_TYPE_FOAM
TerrainRenderer.TILE_TYPE_TRANSITION = TILE_TYPE_TRANSITION
TerrainRenderer.CLIFF_DROP_THRESHOLD = CLIFF_DROP_THRESHOLD
TerrainRenderer.VISUAL_CLIFF_THRESHOLD = VISUAL_CLIFF_THRESHOLD
TerrainRenderer.DEBUG_MODE_MAX = 5
-- Phase 0 deterministic verification bookmarks on saves/map_fernhaven.bin
TerrainRenderer.VERIFICATION_BOOKMARKS = {
    { id = 1, name = "plateau_junction", x = -320, y = 1480, scale = 1.0, note = "Plateau edge + slope" },
    { id = 2, name = "resource_patch", x = -780, y = 1720, scale = 1.25, note = "Valley ore/stone patch" },
    { id = 3, name = "basin_cliff_base", x = 160, y = 1920, scale = 1.0, note = "Dark basin floor + cliff base" },
    { id = 4, name = "pine_snow_slope", x = 440, y = 1360, scale = 1.25, note = "Pines on snow slope" },
}

--- Pure walkability/cliff predicate (no setWalkable side effects).
--- Matches terrain.lua heightCuttoff = 8 for gameplay/walkability and elevated water banks.
---@param delta number
---@return boolean
function TerrainRenderer.isCliffDrop(delta)
    return (delta or 0) >= CLIFF_DROP_THRESHOLD
end

--- Pure visual sheer-cliff predicate (Pass C8 3-tier split).
--- Drops of 8..23 render as connected steep rocky mountainsides; drops >= 24 emit sheer vertical cliff walls.
---@param delta number
---@return boolean
function TerrainRenderer.isSheerCliff(delta)
    return (delta or 0) >= VISUAL_CLIFF_THRESHOLD
end

--- Ridge/valley-preserving dynamic diagonal split predicate (Pass C8a R1).
--- Returns true when the diamond should fold along the Left-Right diagonal instead of Top-Bottom.
---@param hT number
---@param hR number
---@param hB number
---@param hL number
---@return boolean
function TerrainRenderer.shouldUseAltDiagonal(hT, hR, hB, hL)
    return math.abs(hL - hR) < math.abs(hT - hB)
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

local safeGetTileShadow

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

--- Computes the watertight shared corner height (in heightmap units), smooth Gouraud
--- hill lighting, smoothed cast shadow, and normalized 3D slope magnitude at grid vertex (vx, vy)
--- for one of its 4 incident tiles:
---   tileIdx: 1=(vx-1,vy-1), 2=(vx,vy-1), 3=(vx-1,vy), 4=(vx,vy).
--- Uses connected components across non-sheer cardinal edges (|dh| < VISUAL_CLIFF_THRESHOLD for land-land,
--- |dh| < CLIFF_DROP_THRESHOLD when water is adjacent) so adjacent connected tiles share exact corners.
local function computeCornerData(map, vx, vy, tileIdx)
    local h1 = safeGetHeight(map, vx - 1, vy - 1)
    local h2 = safeGetHeight(map, vx, vy - 1)
    local h3 = safeGetHeight(map, vx - 1, vy)
    local h4 = safeGetHeight(map, vx, vy)

    local w1 = safeIsWater(map, vx - 1, vy - 1)
    local w2 = safeIsWater(map, vx, vy - 1)
    local w3 = safeIsWater(map, vx - 1, vy)
    local w4 = safeIsWater(map, vx, vy)

    local t12 = (w1 or w2) and CLIFF_DROP_THRESHOLD or VISUAL_CLIFF_THRESHOLD
    local t24 = (w2 or w4) and CLIFF_DROP_THRESHOLD or VISUAL_CLIFF_THRESHOLD
    local t43 = (w4 or w3) and CLIFF_DROP_THRESHOLD or VISUAL_CLIFF_THRESHOLD
    local t31 = (w3 or w1) and CLIFF_DROP_THRESHOLD or VISUAL_CLIFF_THRESHOLD

    local e12 = math.abs(h1 - h2) < t12
    local e24 = math.abs(h2 - h4) < t24
    local e43 = math.abs(h4 - h3) < t43
    local e31 = math.abs(h3 - h1) < t31

    local m1 = (tileIdx == 1)
    local m2 = (tileIdx == 2)
    local m3 = (tileIdx == 3)
    local m4 = (tileIdx == 4)

    -- Three propagation passes cover all paths (up to length 3) in a 4-cycle with zero allocations
    for _ = 1, 3 do
        if e12 and (m1 or m2) then m1 = true; m2 = true end
        if e24 and (m2 or m4) then m2 = true; m4 = true end
        if e43 and (m4 or m3) then m4 = true; m3 = true end
        if e31 and (m3 or m1) then m3 = true; m1 = true end
    end

    local sum = 0
    local count = 0
    if m1 then sum = sum + h1; count = count + 1 end
    if m2 then sum = sum + h2; count = count + 1 end
    if m3 then sum = sum + h3; count = count + 1 end
    if m4 then sum = sum + h4; count = count + 1 end

    local avgH = count > 0 and (sum / count) or h4

    -- Smooth vertex normal / directional hill light & 3D slope magnitude from the same connected component
    local c1 = m1 and h1 or avgH
    local c2 = m2 and h2 or avgH
    local c3 = m3 and h3 or avgH
    local c4 = m4 and h4 or avgH
    local gxSlope = ((c2 + c4) - (c1 + c3)) * 0.5
    local gySlope = ((c3 + c4) - (c1 + c2)) * 0.5
    local slopeX = (gySlope - gxSlope) * 2.0
    local slopeY = -(gxSlope + gySlope) * 2.0
    local cornerLight = math.max(0.74, math.min(1.16, 1.0 + slopeX * 0.038 + slopeY * 0.018))
    local cornerSlope = math.min(1.0, math.sqrt(gxSlope * gxSlope + gySlope * gySlope) / 14.0)

    local shSum = 0
    if m1 then shSum = shSum + safeGetTileShadow(map, vx - 1, vy - 1) end
    if m2 then shSum = shSum + safeGetTileShadow(map, vx, vy - 1) end
    if m3 then shSum = shSum + safeGetTileShadow(map, vx - 1, vy) end
    if m4 then shSum = shSum + safeGetTileShadow(map, vx, vy) end
    local avgShadow = count > 0 and (shSum / count) or 1.0

    return avgH, cornerLight, avgShadow, cornerSlope
end

TerrainRenderer.computeCornerData = computeCornerData

--- Phase 3: Contour-smoothed horizontal unit normal XY from 8-neighbor Sobel height gradient.
--- Eliminates sawtooth light/dark strobing across alternating left/right sheer cliff faces.
---@param map table
---@param vx integer
---@param vy integer
---@return number nx, number ny
local function computeSmoothedNormalXY(map, vx, vy)
    local hTL = safeGetHeight(map, vx - 1, vy - 1)
    local hTC = safeGetHeight(map, vx, vy - 1)
    local hTR = safeGetHeight(map, vx + 1, vy - 1)
    local hML = safeGetHeight(map, vx - 1, vy)
    local hMR = safeGetHeight(map, vx + 1, vy)
    local hBL = safeGetHeight(map, vx - 1, vy + 1)
    local hBC = safeGetHeight(map, vx, vy + 1)
    local hBR = safeGetHeight(map, vx + 1, vy + 1)

    local dhdx = (hTR + 2 * hMR + hBR) - (hTL + 2 * hML + hBL)
    local dhdy = (hBL + 2 * hBC + hBR) - (hTL + 2 * hTC + hTR)
    -- Map grid gradient into isometric screen-aligned normal XY
    local nx = (dhdy - dhdx)
    local ny = -(dhdx + dhdy)
    local len = math.sqrt(nx * nx + ny * ny)
    if len > 0.0001 then
        return nx / len, ny / len
    end
    return 0.0, 0.0
end

TerrainRenderer.computeSmoothedNormalXY = computeSmoothedNormalXY

--- Blends 8-neighbor contour normal with geometric face normal fallback so 1-tile ridges never collapse to (0,0).
local function computeCliffNormalXY(map, vx, vy, faceSkew)
    local nx, ny = computeSmoothedNormalXY(map, vx, vy)
    local fx, fy = 0.0, 1.0
    if faceSkew == SKEW_LEFT then
        fx, fy = -0.7071, 0.7071
    elseif faceSkew == SKEW_RIGHT then
        fx, fy = 0.7071, 0.7071
    end
    local bx = nx * 0.72 + fx * 0.28
    local by = ny * 0.72 + fy * 0.28
    local len = math.sqrt(bx * bx + by * by)
    if len > 0.0001 then
        return bx / len, by / len
    end
    return fx, fy
end

TerrainRenderer.computeCliffNormalXY = computeCliffNormalXY

--- Computes smooth directional cliff shade from contour-smoothed normal XY aligned to TerrainBake.SUN_SCREEN_DIR.
local function computeCliffCornerShade(nx, ny, terrainShadow)
    local sun = TerrainBake.SUN_SCREEN_DIR or TerrainBake.SUN_DIR
    local ndotl = nx * sun.x + ny * sun.y
    local factor = math.max(0.74, math.min(1.08, 0.92 + ndotl * 0.14))
    return factor * terrainShadow
end

--- Computes smooth neighbor-bleeding resource encoding for land tiles:
--- 0 = none, (0..1] = Iron deposit weight, (1..2] = Stone deposit weight (1 + weight).
local function computeResourceEncoding(gx, gy)
    if not _G.objectFromClassAtGlobal then
        return 0.0
    end
    local ironHits = 0
    local stoneHits = 0
    local centerIron = _G.objectFromClassAtGlobal(gx, gy, "Iron") and true or false
    local centerStone = (not centerIron) and (_G.objectFromClassAtGlobal(gx, gy, "Stone") and true or false)
    if centerIron then ironHits = ironHits + 4 end
    if centerStone then stoneHits = stoneHits + 4 end
    local offsets = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    for idx = 1, 4 do
        local nx = gx + offsets[idx][1]
        local ny = gy + offsets[idx][2]
        if _G.isGlobalCoordInsideMap and _G.isGlobalCoordInsideMap(nx, ny) then
            if _G.objectFromClassAtGlobal(nx, ny, "Iron") then
                ironHits = ironHits + 1
            elseif _G.objectFromClassAtGlobal(nx, ny, "Stone") then
                stoneHits = stoneHits + 1
            end
        end
    end
    if ironHits > 0 and ironHits >= stoneHits then
        return math.min(1.0, ironHits / 5.0)
    elseif stoneHits > 0 then
        return 1.0 + math.min(1.0, stoneHits / 5.0)
    end
    return 0.0
end

--- Computes talus toe weight [0..1] for lower tiles adjacent to sheer cliffs or >= 24 junctions.
local function computeAdjacentTalusWeight(map, gx, gy, h)
    local maxDrop = 0
    local n1 = safeGetHeight(map, gx - 1, gy) - h
    local n2 = safeGetHeight(map, gx, gy - 1) - h
    local n3 = safeGetHeight(map, gx + 1, gy) - h
    local n4 = safeGetHeight(map, gx, gy + 1) - h
    if n1 > maxDrop then maxDrop = n1 end
    if n2 > maxDrop then maxDrop = n2 end
    if n3 > maxDrop then maxDrop = n3 end
    if n4 > maxDrop then maxDrop = n4 end
    if maxDrop >= CLIFF_DROP_THRESHOLD then
        return math.min(1.0, (maxDrop - CLIFF_DROP_THRESHOLD) / (VISUAL_CLIFF_THRESHOLD - CLIFF_DROP_THRESHOLD + 4.0))
    end
    return 0.0
end

function TerrainRenderer:initialize()
    self.atlas = nil
    self.detailAtlas = nil
    self.cloudTex = nil
    self.bake = TerrainBake:new()
    self.bakeReady = false
    self.shader = nil
    self.chunkGroundMeshes = {}
    self.chunkGroundQuadMeshes = {}
    self.chunkGroundCounts = {}
    self.chunkGroundAltMeshes = {}
    self.chunkGroundAltQuadMeshes = {}
    self.chunkGroundAltCounts = {}
    self.chunkOverlayMeshes = {}
    self.chunkOverlayQuadMeshes = {}
    self.chunkOverlayCounts = {}
    self.chunkOverlayAltMeshes = {}
    self.chunkOverlayAltQuadMeshes = {}
    self.chunkOverlayAltCounts = {}
    self.chunkCliffMeshes = {}
    self.chunkCliffQuadMeshes = {}
    self.chunkCliffCounts = {}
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
        u_debugMode = 0,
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
    if not self.detailAtlas and manifest.detailAtlasPath then
        local okDet, detImg = pcall(love.graphics.newImage, manifest.detailAtlasPath)
        if okDet and detImg then
            if detImg.setFilter then
                detImg:setFilter("nearest", "nearest")
            end
            if detImg.setWrap then
                detImg:setWrap("clampzero", "clampzero")
            end
            self.detailAtlas = detImg
        end
    end
    if not self.cloudTex and manifest.macroCloudPath then
        local okCloud, cImg = pcall(love.graphics.newImage, manifest.macroCloudPath)
        if okCloud and cImg then
            if cImg.setFilter then
                cImg:setFilter("linear", "linear")
            end
            if cImg.setWrap then
                cImg:setWrap("repeat", "repeat")
            end
            self.cloudTex = cImg
        end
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
    self.chunkGroundMeshes = {}
    self.chunkGroundQuadMeshes = {}
    self.chunkGroundCounts = {}
    self.chunkGroundAltMeshes = {}
    self.chunkGroundAltQuadMeshes = {}
    self.chunkGroundAltCounts = {}
    self.chunkOverlayMeshes = {}
    self.chunkOverlayQuadMeshes = {}
    self.chunkOverlayCounts = {}
    self.chunkOverlayAltMeshes = {}
    self.chunkOverlayAltQuadMeshes = {}
    self.chunkOverlayAltCounts = {}
    self.chunkCliffMeshes = {}
    self.chunkCliffQuadMeshes = {}
    self.chunkCliffCounts = {}
    self.chunkInstances = {}
    self.dirtyChunks = {}
    self.elapsedTime = 0
    if self.bake and self.bake.clear then
        self.bake:clear()
    end
    self.bakeReady = false
end

function TerrainRenderer:setDebugMode(mode)
    local m = math.floor(tonumber(mode) or 0)
    if m < 0 then m = 0 end
    if m > TerrainRenderer.DEBUG_MODE_MAX then m = 0 end
    self.uniforms.u_debugMode = m
    return m
end

function TerrainRenderer:getDebugMode()
    return self.uniforms.u_debugMode or 0
end

function TerrainRenderer:cycleDebugMode()
    local nextMode = ((self.uniforms.u_debugMode or 0) + 1) % (TerrainRenderer.DEBUG_MODE_MAX + 1)
    self.uniforms.u_debugMode = nextMode
    return nextMode
end

function TerrainRenderer:ensureBake(map)
    local targetMap = map or (_G.state and _G.state.map)
    if not targetMap or not self.bake then
        return false
    end
    if not self.bakeReady then
        self.bakeReady = self.bake:bakeFull(targetMap)
    end
    return self.bakeReady
end

function TerrainRenderer:rebakeRegion(minX, minY, maxX, maxY, map)
    local targetMap = map or (_G.state and _G.state.map)
    if not targetMap or not self.bake then
        return false
    end
    self.bakeReady = self.bake:updateRegion(targetMap, minX, minY, maxX, maxY)
    return self.bakeReady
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
    return 1.0
end

safeGetTileShadow = function(map, gx, gy)
    if not _G.isGlobalCoordInsideMap or not _G.isGlobalCoordInsideMap(gx, gy) then
        return 1.0
    end
    local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(gx, gy)
    local h = (map.heightmap and map.heightmap[cx] and map.heightmap[cx][cy]
        and map.heightmap[cx][cy][i] and map.heightmap[cx][cy][i][o]) or 0
    return computeTileShadow(map, cx, cy, i, o, gx, gy, h)
end

local function emitInstance(
    list, x, y, z, rect, quadW, quadH, shade, maskRect, tileType, faceSkew, steepness,
    c1, c2, c3, c4, s1, s2, s3, s4, sl1, sl2, sl3, sl4,
    gx, gy, crestOrRes, talusMask, nx1, ny1, nx2, ny2
)
    if not rect then
        return
    end
    local maskX = maskRect and maskRect.x or -1
    local maskY = maskRect and maskRect.y or -1
    list[#list + 1] = {
        x, y, z,
        rect.x, rect.y,
        rect.w, rect.h,
        quadW or rect.w, quadH or rect.h,
        shade,
        maskX, maskY,
        tileType, faceSkew, steepness,
        c1 or 0, c2 or 0, c3 or 0, c4 or 0,
        s1 or 0, s2 or 0, s3 or 0, s4 or 0,
        sl1 or 0, sl2 or 0, sl3 or 0, sl4 or 0,
        gx or 0, gy or 0, crestOrRes or 0, talusMask or 0,
        nx1 or 0, ny1 or 0, nx2 or 0, ny2 or 0,
    }
end

--- Builds separated ground-diamond (default + alt diagonal), overlay, and cliff-face instance lists for a chunk.
--- Returns combined list for backwards-compatible inspection, plus separated buckets.
---@param cx integer
---@param cy integer
---@param stateOverride table|nil
---@return table combined, table ground, table cliffs, table overlays, table groundAlt, table overlayAlt
function TerrainRenderer:buildChunkInstances(cx, cy, stateOverride)
    local st = stateOverride or _G.state
    if not st or not st.map then
        return {}, {}, {}, {}, {}, {}
    end
    local map = st.map
    local chunkWidth = _G.chunkWidth or 64
    local chunkHeight = _G.chunkHeight or 64
    local tileWidth = _G.tileWidth or 32
    local tileHeight = _G.tileHeight or 16
    local isoX = _G.IsoX or 0
    local isoY = _G.IsoY or 0
    local noneBiome = _G.terrainBiome and _G.terrainBiome.none or "none"

    local groundInstances = {}
    local groundAltInstances = {}
    local overlayInstances = {}
    local overlayAltInstances = {}
    local cliffInstances = {}
    local chunkTerrain = map.terrain and map.terrain[cx] and map.terrain[cx][cy]
    if not chunkTerrain then
        return {}, groundInstances, cliffInstances, overlayInstances, groundAltInstances, overlayAltInstances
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
                local zBase = TerrainRenderer.inferZ(gx, gy, h)
                local hash = TerrainRenderer.tileHash(gx, gy)
                local terrainShadow = computeTileShadow(map, cx, cy, i, o, gx, gy, h)
                local isWater = safeIsWater(map, gx, gy)

                -- Watertight shared corner heights, Gouraud lighting & 3D slope magnitude (water stays flat)
                local hT, hR, hB, hL
                local sT, sR, sB, sL
                local slT, slR, slB, slL
                local hillLight = 1.0
                local steepness = 0.0
                if isWater then
                    hT, hR, hB, hL = h * 2, h * 2, h * 2, h * 2
                    sT, sR, sB, sL = terrainShadow, terrainShadow, terrainShadow, terrainShadow
                    slT, slR, slB, slL = 0.0, 0.0, 0.0, 0.0
                else
                    local uT, lT, shT, spT = computeCornerData(map, gx, gy, 4)
                    local uR, lR, shR, spR = computeCornerData(map, gx + 1, gy, 3)
                    local uB, lB, shB, spB = computeCornerData(map, gx + 1, gy + 1, 1)
                    local uL, lL, shL, spL = computeCornerData(map, gx, gy + 1, 2)
                    hT, hR, hB, hL = uT * 2, uR * 2, uB * 2, uL * 2
                    sT = shT * lT
                    sR = shR * lR
                    sB = shB * lB
                    sL = shL * lL
                    slT, slR, slB, slL = spT, spR, spB, spL
                    hillLight = (lT + lR + lB + lL) * 0.25
                    local slopeX = (hL - hR) * 0.5
                    local slopeY = (hT - hB) * 0.5
                    steepness = math.min(0.85, (math.abs(slopeX) + math.abs(slopeY)) / 10.0)
                end
                local tileShade = terrainShadow * hillLight

                -- Pass C8a R1: Dynamic diagonal split selection (ridge/valley-preserving)
                local useAltSplit = (not isWater) and TerrainRenderer.shouldUseAltDiagonal(hT, hR, hB, hL)
                local targetGround = useAltSplit and groundAltInstances or groundInstances
                local targetOverlay = useAltSplit and overlayAltInstances or overlayInstances

                -- 1. Base ground or water diamond (continuous smooth vertex-displaced 32x16)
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

                local resFlag = 0
                local tileTalus = 0.0
                local gNx1, gNy1, gNx2, gNy2 = 0.0, 0.0, 0.0, 0.0
                if not isWater then
                    resFlag = computeResourceEncoding(gx, gy)
                    tileTalus = computeAdjacentTalusWeight(map, gx, gy, h)
                    gNx1, gNy1 = computeSmoothedNormalXY(map, gx, gy)
                    gNx2, gNy2 = computeSmoothedNormalXY(map, gx + 1, gy + 1)
                end

                emitInstance(
                    targetGround,
                    tileX, tileY, zBase,
                    baseRect, 32, 16,
                    tileShade,
                    nil,
                    tileType, SKEW_NONE, steepness,
                    hT, hR, hB, hL,
                    sT, sR, sB, sL,
                    slT, slR, slB, slL,
                    gx, gy, resFlag, tileTalus,
                    gNx1, gNy1, gNx2, gNy2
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
                            targetOverlay,
                            tileX, tileY, zBase,
                            foamRect, 32, 16,
                            tileShade,
                            nil,
                            TILE_TYPE_FOAM, SKEW_NONE, 0,
                            hT, hR, hB, hL,
                            sT, sR, sB, sL,
                            0, 0, 0, 0,
                            gx, gy, 0, 0,
                            0, 0, 0, 0
                        )
                    end
                elseif BIOME_PRIORITY[biome] then
                    local function sameLevelLandBiome(nx, ny)
                        local nb = safeGetBiome(map, nx, ny)
                        if not nb or not BIOME_PRIORITY[nb] then
                            return nil
                        end
                        local nh = safeGetHeight(map, nx, ny)
                        if math.abs(h - nh) >= VISUAL_CLIFF_THRESHOLD then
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
                    for _, ov in ipairs(overlays) do
                        local ovRect = pickVariant(manifest.ground[ov.biome], hash)
                        if ovRect then
                            if ov.cardinalMask > 0 then
                                local maskRect = manifest.transitions.cardinal[ov.cardinalMask]
                                emitInstance(
                                    targetOverlay,
                                    tileX, tileY, zBase,
                                    ovRect, 32, 16,
                                    tileShade,
                                    maskRect,
                                    TILE_TYPE_TRANSITION, SKEW_NONE, steepness,
                                    hT, hR, hB, hL,
                                    sT, sR, sB, sL,
                                    slT, slR, slB, slL,
                                    gx, gy, resFlag, tileTalus,
                                    gNx1, gNy1, gNx2, gNy2
                                )
                            end
                            for _, corner in ipairs(ov.corners) do
                                local cornerMask = manifest.transitions.corners[corner]
                                emitInstance(
                                    targetOverlay,
                                    tileX, tileY, zBase,
                                    ovRect, 32, 16,
                                    tileShade,
                                    cornerMask,
                                    TILE_TYPE_TRANSITION, SKEW_NONE, steepness,
                                    hT, hR, hB, hL,
                                    sT, sR, sB, sL,
                                    slT, slR, slB, slL,
                                    gx, gy, resFlag, tileTalus,
                                    gNx1, gNy1, gNx2, gNy2
                                )
                            end
                        end
                    end
                end

                -- 2. Sheer vertical rock cliffs (land: delta >= VISUAL_CLIFF_THRESHOLD; water banks: delta >= 8)
                local hLeftNeighbor = safeGetHeight(map, gx, gy + 1)
                local hRightNeighbor = safeGetHeight(map, gx + 1, gy)
                local deltaL = h - hLeftNeighbor
                local deltaR = h - hRightNeighbor

                local isIron = (not isWater) and _G.objectFromClassAtGlobal
                    and _G.objectFromClassAtGlobal(gx, gy, "Iron") or false
                local cliffZ = zBase - 0.0001

                local hasGrassLip = GRASSY_BIOMES[biome] == true
                local leftBotRight = nil
                local rightBotLeft = nil
                local drewLeftCliff = false
                local drewRightCliff = false

                local emitLeft = isWater and TerrainRenderer.isCliffDrop(deltaL)
                    or ((not isWater) and TerrainRenderer.isSheerCliff(deltaL))
                local emitRight = isWater and TerrainRenderer.isCliffDrop(deltaR)
                    or ((not isWater) and TerrainRenderer.isSheerCliff(deltaR))

                -- Left cliff face (Phase 3: contour-smoothed 8-neighbor corner normals + crest lip + talus skirt)
                if emitLeft then
                    local lNx1, lNy1 = computeCliffNormalXY(map, gx, gy + 1, SKEW_LEFT)
                    local lNx2, lNy2 = computeCliffNormalXY(map, gx + 1, gy + 1, SKEW_LEFT)
                    local ls1 = computeCliffCornerShade(lNx1, lNy1, terrainShadow)
                    local ls2 = computeCliffCornerShade(lNx2, lNy2, terrainShadow)
                    local leftShade = (ls1 + ls2) * 0.5
                    local botLeft = math.min(hL, computeCornerData(map, gx, gy + 1, 4) * 2)
                    local botRight = math.min(hB, computeCornerData(map, gx + 1, gy + 1, 3) * 2)
                    local maxSpanL = math.max(hL - botLeft, hB - botRight)
                    if isWater then
                        if not safeIsWater(map, gx, gy + 1) then
                            local bankRect = pickVariant(manifest.cliffs.submergedLeft, hash)
                            emitInstance(
                                cliffInstances,
                                tileX, tileY + 8, cliffZ,
                                bankRect, 16, deltaL * 2,
                                leftShade,
                                nil,
                                TILE_TYPE_CLIFF, SKEW_LEFT, 1.0,
                                hL, hB, botLeft, botRight,
                                ls1, ls2, ls1 * 0.94, ls2 * 0.94,
                                1, 1, 1, 1,
                                gx, gy, 0.0, 0.35,
                                lNx1, lNy1, lNx2, lNy2
                            )
                        end
                    elseif maxSpanL >= 3.0 then
                        drewLeftCliff = true
                        leftBotRight = botRight
                        local crestW = hasGrassLip and math.min(1.0, maxSpanL / 18.0) or 0.35
                        local strataRect = isIron and manifest.cliffs.leftIron
                            or pickVariant(manifest.cliffs.left, hash)
                        emitInstance(
                            cliffInstances,
                            tileX, tileY + 8, cliffZ,
                            strataRect, 16, deltaL * 2,
                            leftShade,
                            nil,
                            TILE_TYPE_CLIFF, SKEW_LEFT, 1.0,
                            hL, hB, botLeft, botRight,
                            ls1, ls2, ls1 * 0.92, ls2 * 0.92,
                            1, 1, 1, 1,
                            gx, gy, crestW, 0.85,
                            lNx1, lNy1, lNx2, lNy2
                        )
                        -- Beveled crest overhang lip scaled cleanly to cliff height
                        if hasGrassLip and maxSpanL >= 6.0 then
                            local lipH = math.min(6, math.max(2, maxSpanL * 0.32))
                            local lipRect = pickVariant(manifest.cliffs.lipLeft, hash)
                            emitInstance(
                                cliffInstances,
                                tileX, tileY + 8, zBase - 0.00005,
                                lipRect, 16, lipH,
                                leftShade * 1.03,
                                nil,
                                TILE_TYPE_SLOPE, SKEW_LEFT, 0.4,
                                hL, hB, math.max(botLeft, hL - lipH), math.max(botRight, hB - lipH),
                                ls1 * 1.03, ls2 * 1.03, ls1, ls2,
                                0.2, 0.2, 0.4, 0.4,
                                gx, gy, 1.0, 0.0,
                                lNx1, lNy1, lNx2, lNy2
                            )
                        end
                        -- Base talus skirt anchoring into lower ground
                        local talusH = math.min(7, math.max(2, maxSpanL * 0.34))
                        local baseTalus = pickVariant(manifest.cliffs.baseLeft, hash)
                        emitInstance(
                            cliffInstances,
                            tileX, tileY + 8, zBase - 0.00006,
                            baseTalus, 16, talusH,
                            leftShade * 0.94,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_LEFT, 1.0,
                            math.min(hL, botLeft + talusH), math.min(hB, botRight + talusH), botLeft, botRight,
                            ls1 * 0.96, ls2 * 0.96, ls1 * 0.90, ls2 * 0.90,
                            0.65, 0.65, 0.45, 0.45,
                            gx, gy, 0.0, 1.0,
                            lNx1, lNy1, lNx2, lNy2
                        )
                    end
                end

                -- Right cliff face (Phase 3: contour-smoothed 8-neighbor corner normals + crest lip + talus skirt)
                if emitRight then
                    local rNx1, rNy1 = computeCliffNormalXY(map, gx + 1, gy + 1, SKEW_RIGHT)
                    local rNx2, rNy2 = computeCliffNormalXY(map, gx + 1, gy, SKEW_RIGHT)
                    local rs1 = computeCliffCornerShade(rNx1, rNy1, terrainShadow)
                    local rs2 = computeCliffCornerShade(rNx2, rNy2, terrainShadow)
                    local rightShade = (rs1 + rs2) * 0.5
                    local botLeft = math.min(hB, computeCornerData(map, gx + 1, gy + 1, 2) * 2)
                    local botRight = math.min(hR, computeCornerData(map, gx + 1, gy, 4) * 2)
                    local maxSpanR = math.max(hB - botLeft, hR - botRight)
                    if isWater then
                        if not safeIsWater(map, gx + 1, gy) then
                            local bankRect = pickVariant(manifest.cliffs.submergedRight, hash)
                            emitInstance(
                                cliffInstances,
                                tileX + 16, tileY + 8, cliffZ,
                                bankRect, 16, deltaR * 2,
                                rightShade,
                                nil,
                                TILE_TYPE_CLIFF, SKEW_RIGHT, 1.0,
                                hB, hR, botLeft, botRight,
                                rs1, rs2, rs1 * 0.94, rs2 * 0.94,
                                1, 1, 1, 1,
                                gx, gy, 0.0, 0.35,
                                rNx1, rNy1, rNx2, rNy2
                            )
                        end
                    elseif maxSpanR >= 3.0 then
                        drewRightCliff = true
                        rightBotLeft = botLeft
                        local crestW = hasGrassLip and math.min(1.0, maxSpanR / 18.0) or 0.35
                        local strataRect = isIron and manifest.cliffs.rightIron
                            or pickVariant(manifest.cliffs.right, hash)
                        emitInstance(
                            cliffInstances,
                            tileX + 16, tileY + 8, cliffZ,
                            strataRect, 16, deltaR * 2,
                            rightShade,
                            nil,
                            TILE_TYPE_CLIFF, SKEW_RIGHT, 1.0,
                            hB, hR, botLeft, botRight,
                            rs1, rs2, rs1 * 0.92, rs2 * 0.92,
                            1, 1, 1, 1,
                            gx, gy, crestW, 0.85,
                            rNx1, rNy1, rNx2, rNy2
                        )
                        if hasGrassLip and maxSpanR >= 6.0 then
                            local lipH = math.min(6, math.max(2, maxSpanR * 0.32))
                            local lipRect = pickVariant(manifest.cliffs.lipRight, hash)
                            emitInstance(
                                cliffInstances,
                                tileX + 16, tileY + 8, zBase - 0.00005,
                                lipRect, 16, lipH,
                                rightShade * 1.01,
                                nil,
                                TILE_TYPE_SLOPE, SKEW_RIGHT, 0.4,
                                hB, hR, math.max(botLeft, hB - lipH), math.max(botRight, hR - lipH),
                                rs1 * 1.02, rs2 * 1.02, rs1, rs2,
                                0.2, 0.2, 0.4, 0.4,
                                gx, gy, 1.0, 0.0,
                                rNx1, rNy1, rNx2, rNy2
                            )
                        end
                        local talusH = math.min(7, math.max(2, maxSpanR * 0.34))
                        local baseTalus = pickVariant(manifest.cliffs.baseRight, hash)
                        emitInstance(
                            cliffInstances,
                            tileX + 16, tileY + 8, zBase - 0.00006,
                            baseTalus, 16, talusH,
                            rightShade * 0.94,
                            nil,
                            TILE_TYPE_SLOPE, SKEW_RIGHT, 1.0,
                            math.min(hB, botLeft + talusH), math.min(hR, botRight + talusH), botLeft, botRight,
                            rs1 * 0.96, rs2 * 0.96, rs1 * 0.90, rs2 * 0.90,
                            0.65, 0.65, 0.45, 0.45,
                            gx, gy, 0.0, 1.0,
                            rNx1, rNy1, rNx2, rNy2
                        )
                    end
                end

                -- 3. Outer corner seam: weathered rocky bevel matching exact bottom corner span
                if drewLeftCliff and drewRightCliff then
                    local cornerBot = math.max(leftBotRight or 0, rightBotLeft or 0)
                    local cornerH = hB - cornerBot
                    if cornerH >= 4.0 then
                        local cNx, cNy = computeCliffNormalXY(map, gx + 1, gy + 1, SKEW_NONE)
                        local cShade = computeCliffCornerShade(cNx, cNy, terrainShadow)
                        local cornerRect = pickVariant(manifest.cliffs.corner, hash)
                        emitInstance(
                            cliffInstances,
                            tileX + 13, tileY + 16 - hB, zBase - 0.00004,
                            cornerRect, 6, cornerH,
                            cShade,
                            nil,
                            TILE_TYPE_CLIFF, SKEW_NONE, 1.0,
                            hB, hB, cornerBot, cornerBot,
                            cShade, cShade, cShade * 0.92, cShade * 0.92,
                            1, 1, 1, 1,
                            gx, gy, hasGrassLip and 0.65 or 0.25, 0.75,
                            cNx, cNy, cNx, cNy
                        )
                    end
                end
            end
        end
    end

    local combined = {}
    for idx = 1, #groundInstances do
        combined[#combined + 1] = groundInstances[idx]
    end
    for idx = 1, #groundAltInstances do
        combined[#combined + 1] = groundAltInstances[idx]
    end
    for idx = 1, #overlayInstances do
        combined[#combined + 1] = overlayInstances[idx]
    end
    for idx = 1, #overlayAltInstances do
        combined[#combined + 1] = overlayAltInstances[idx]
    end
    for idx = 1, #cliffInstances do
        combined[#combined + 1] = cliffInstances[idx]
    end
    return combined, groundInstances, cliffInstances, overlayInstances, groundAltInstances, overlayAltInstances
end

local function attachAttributes(quadMesh, instMesh)
    quadMesh:attachAttribute("InstancePosition", instMesh, "perinstance")
    quadMesh:attachAttribute("UVOffset", instMesh, "perinstance")
    quadMesh:attachAttribute("ImageDim", instMesh, "perinstance")
    quadMesh:attachAttribute("QuadDim", instMesh, "perinstance")
    quadMesh:attachAttribute("ImageShade", instMesh, "perinstance")
    quadMesh:attachAttribute("MaskUVOffset", instMesh, "perinstance")
    quadMesh:attachAttribute("TileMeta", instMesh, "perinstance")
    quadMesh:attachAttribute("CornerHeights", instMesh, "perinstance")
    quadMesh:attachAttribute("CornerShades", instMesh, "perinstance")
    quadMesh:attachAttribute("CornerSlopes", instMesh, "perinstance")
    quadMesh:attachAttribute("TileGridPos", instMesh, "perinstance")
    quadMesh:attachAttribute("CliffNormalXY", instMesh, "perinstance")
end

local function uploadBucket(atlas, instances, verts, meshTable, quadTable, cx, cy)
    if #instances > 0 then
        local instMesh = love.graphics.newMesh(INSTANCE_FORMAT, instances, nil, "static")
        local quad = quadTable[cx][cy]
        if not quad then
            quad = love.graphics.newMesh(verts, "strip", "static")
            quad:setTexture(atlas)
            quadTable[cx][cy] = quad
        end
        attachAttributes(quad, instMesh)
        meshTable[cx][cy] = instMesh
    else
        meshTable[cx][cy] = nil
    end
end

function TerrainRenderer:rebuildChunk(cx, cy)
    if self.dirtyChunks[cx] then
        self.dirtyChunks[cx][cy] = nil
    end

    local combined, groundInstances, cliffInstances, overlayInstances, groundAltInstances, overlayAltInstances =
        self:buildChunkInstances(cx, cy)
    if not self.chunkInstances[cx] then
        self.chunkInstances[cx] = {}
        self.chunkGroundCounts[cx] = {}
        self.chunkGroundMeshes[cx] = {}
        self.chunkGroundQuadMeshes[cx] = {}
        self.chunkGroundAltCounts[cx] = {}
        self.chunkGroundAltMeshes[cx] = {}
        self.chunkGroundAltQuadMeshes[cx] = {}
        self.chunkOverlayCounts[cx] = {}
        self.chunkOverlayMeshes[cx] = {}
        self.chunkOverlayQuadMeshes[cx] = {}
        self.chunkOverlayAltCounts[cx] = {}
        self.chunkOverlayAltMeshes[cx] = {}
        self.chunkOverlayAltQuadMeshes[cx] = {}
        self.chunkCliffCounts[cx] = {}
        self.chunkCliffMeshes[cx] = {}
        self.chunkCliffQuadMeshes[cx] = {}
    end
    self.chunkInstances[cx][cy] = combined
    self.chunkGroundCounts[cx][cy] = #groundInstances
    self.chunkGroundAltCounts[cx][cy] = #groundAltInstances
    self.chunkOverlayCounts[cx][cy] = #overlayInstances
    self.chunkOverlayAltCounts[cx][cy] = #overlayAltInstances
    self.chunkCliffCounts[cx][cy] = #cliffInstances

    if _G.testMode or not self:ensureResources() then
        return #combined
    end

    uploadBucket(self.atlas, groundInstances, DIAMOND_VERTS,
        self.chunkGroundMeshes, self.chunkGroundQuadMeshes, cx, cy)
    uploadBucket(self.atlas, groundAltInstances, DIAMOND_VERTS_ALT,
        self.chunkGroundAltMeshes, self.chunkGroundAltQuadMeshes, cx, cy)
    uploadBucket(self.atlas, overlayInstances, DIAMOND_VERTS,
        self.chunkOverlayMeshes, self.chunkOverlayQuadMeshes, cx, cy)
    uploadBucket(self.atlas, overlayAltInstances, DIAMOND_VERTS_ALT,
        self.chunkOverlayAltMeshes, self.chunkOverlayAltQuadMeshes, cx, cy)
    uploadBucket(self.atlas, cliffInstances, CLIFF_VERTS,
        self.chunkCliffMeshes, self.chunkCliffQuadMeshes, cx, cy)

    return #combined
end

function TerrainRenderer:getUniformCache()
    local sh = self.shader
    if not sh or not sh.send then
        return nil
    end
    if not self.uniformCache or self.uniformCache:getShader() ~= sh then
        self.uniformCache = UniformCache.new(sh, "TerrainRenderer")
    end
    return self.uniformCache
end

function TerrainRenderer:sendShaderUniforms()
    local uc = self:getUniformCache()
    if not uc then
        return
    end
    for name, val in pairs(self.uniforms) do
        if type(val) == "table" then
            if #val == 2 then
                uc:sendVec2IfChanged(name, val[1], val[2])
            elseif #val == 3 then
                uc:sendVec3IfChanged(name, val[1], val[2], val[3])
            else
                uc:sendIfChanged(name, val)
            end
        else
            uc:sendIfChanged(name, val)
        end
    end
    local bakeTex = self.bake and self.bake:getTexture() or nil
    local bw, bh = 1, 1
    if self.bake then
        bw, bh = self.bake:getDimensions()
    end
    uc:sendVec2IfChanged("u_mapSize", math.max(1, bw), math.max(1, bh))
    uc:sendIfChanged("u_hasBake", bakeTex and 1.0 or 0.0)
    if bakeTex then
        uc:sendIfChanged("u_bakeTex", bakeTex)
    end
    uc:sendIfChanged("u_hasDetail", self.detailAtlas and 1.0 or 0.0)
    if self.detailAtlas then
        uc:sendIfChanged("u_detailAtlas", self.detailAtlas)
    end
    uc:sendIfChanged("u_hasCloud", self.cloudTex and 1.0 or 0.0)
    if self.cloudTex then
        uc:sendIfChanged("u_cloudTex", self.cloudTex)
    end
end

function TerrainRenderer:draw()
    if _G.testMode or not _G.state or not self:ensureResources() then
        return
    end
    self:ensureBake(_G.state.map)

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

    -- Pass C8a #4: Snap camera origin once so adjacent chunks share an exact sub-pixel lattice at all zoom levels
    local baseX = math.floor(-viewX * scaleX + 0.5)
    local baseY = math.floor(-viewY * scaleX + 0.5)
    local halfChunkW = chunkWidth * tileWidth * 0.5 * scaleX
    local halfChunkH = chunkHeight * tileHeight * 0.5 * scaleX

    love.graphics.setDepthMode("greater", true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(self.shader)
    self:sendShaderUniforms()

    local visibleChunks = {}
    for row = firstRow, lastRow do
        local shift = bit.band(bit.bxor(row, firstColumn), 1)
        for column = firstColumn + shift, lastColumn, 2 do
            local xx = bit.rshift(row + column, 1)
            local yy = bit.rshift(row - column, 1)
            if _G.isChunkCoordinateInsideMap and _G.isChunkCoordinateInsideMap(xx, yy) then
                if self:isChunkDirty(xx, yy) then
                    self:rebuildChunk(xx, yy)
                end
                local drawX = baseX + (xx - yy) * halfChunkW
                local drawY = baseY + (xx + yy) * halfChunkH
                visibleChunks[#visibleChunks + 1] = { xx, yy, drawX, drawY }

                local gCount = self.chunkGroundCounts[xx] and self.chunkGroundCounts[xx][yy] or 0
                local gQuad = self.chunkGroundQuadMeshes[xx] and self.chunkGroundQuadMeshes[xx][yy]
                if gCount > 0 and gQuad then
                    love.graphics.drawInstanced(gQuad, gCount, drawX, drawY, 0, scaleX, scaleX)
                end

                local gAltCount = self.chunkGroundAltCounts[xx] and self.chunkGroundAltCounts[xx][yy] or 0
                local gAltQuad = self.chunkGroundAltQuadMeshes[xx] and self.chunkGroundAltQuadMeshes[xx][yy]
                if gAltCount > 0 and gAltQuad then
                    love.graphics.drawInstanced(gAltQuad, gAltCount, drawX, drawY, 0, scaleX, scaleX)
                end

                local cCount = self.chunkCliffCounts[xx] and self.chunkCliffCounts[xx][yy] or 0
                local cQuad = self.chunkCliffQuadMeshes[xx] and self.chunkCliffQuadMeshes[xx][yy]
                if cCount > 0 and cQuad then
                    love.graphics.drawInstanced(cQuad, cCount, drawX, drawY, 0, scaleX, scaleX)
                end
            end
        end
    end

    -- Soft alpha-blended biome transitions & shoreline foam (depth-tested against terrain, no depth write)
    love.graphics.setDepthMode("gequal", false)
    for idx = 1, #visibleChunks do
        local vc = visibleChunks[idx]
        local xx, yy, drawX, drawY = vc[1], vc[2], vc[3], vc[4]
        local oCount = self.chunkOverlayCounts[xx] and self.chunkOverlayCounts[xx][yy] or 0
        local oQuad = self.chunkOverlayQuadMeshes[xx] and self.chunkOverlayQuadMeshes[xx][yy]
        if oCount > 0 and oQuad then
            love.graphics.drawInstanced(oQuad, oCount, drawX, drawY, 0, scaleX, scaleX)
        end

        local oAltCount = self.chunkOverlayAltCounts[xx] and self.chunkOverlayAltCounts[xx][yy] or 0
        local oAltQuad = self.chunkOverlayAltQuadMeshes[xx] and self.chunkOverlayAltQuadMeshes[xx][yy]
        if oAltCount > 0 and oAltQuad then
            love.graphics.drawInstanced(oAltQuad, oAltCount, drawX, drawY, 0, scaleX, scaleX)
        end
    end

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode()
end

function TerrainRenderer:getDepthMode()
    return "greater"
end

function TerrainRenderer:getDepthClearValue()
    return 0.0
end

return TerrainRenderer:new()
