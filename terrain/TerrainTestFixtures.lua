-- Deterministic 3-way, 4-way, and saddle biome junction test fixtures (Phase 3 QA).
-- Reusable by automated specs and optional visual inspection scenes.

local Config = require("terrain.TerrainConfig")
local TerrainGrid = require("terrain.TerrainGrid")

local TerrainTestFixtures = {}

local ID = Config.BIOME_ID

-- List of canonical 3-way, 4-way, and saddle 2x2 corner patterns:
--   { name, tl, tr, bl, br, kind }
TerrainTestFixtures.JUNCTION_PATTERNS = {
    -- 2-way saddles (must separate cleanly through (0.5, 0.5) with zero X-pinching)
    {
        name = "saddle_organic_6", kind = "saddle_6",
        tl = ID.dirt, tr = ID.grass, bl = ID.grass, br = ID.dirt,
    },
    {
        name = "saddle_organic_9", kind = "saddle_9",
        tl = ID.grass, tr = ID.dirt, bl = ID.dirt, br = ID.grass,
    },
    {
        name = "saddle_arch_6", kind = "saddle_6",
        tl = ID.grass, tr = ID.courtyard, bl = ID.courtyard, br = ID.grass,
    },
    {
        name = "saddle_arch_9", kind = "saddle_9",
        tl = ID.cobble, tr = ID.grass, bl = ID.grass, br = ID.cobble,
    },

    -- 3-way junctions (covering organic and architectural transitions)
    {
        name = "tri_water_sand_grass", kind = "3way",
        tl = ID.water, tr = ID.sand, bl = ID.grass, br = ID.grass,
    },
    {
        name = "tri_mud_dirt_grass", kind = "3way",
        tl = ID.mud, tr = ID.dirt, bl = ID.grass, br = ID.mud,
    },
    {
        name = "tri_dirt_grass_cobble", kind = "3way",
        tl = ID.dirt, tr = ID.grass, bl = ID.cobble, br = ID.cobble,
    },
    {
        name = "tri_grass_cobble_courtyard", kind = "3way",
        tl = ID.grass, tr = ID.cobble, bl = ID.courtyard, br = ID.courtyard,
    },
    {
        name = "tri_water_dirt_courtyard", kind = "3way",
        tl = ID.water, tr = ID.dirt, bl = ID.courtyard, br = ID.water,
    },

    -- 4-way junctions (monotone & opposite-corner saddle stress tests)
    {
        name = "quad_water_sand_dirt_grass", kind = "4way",
        tl = ID.water, tr = ID.sand, bl = ID.dirt, br = ID.grass,
    },
    {
        name = "quad_mud_dirt_grass_courtyard", kind = "4way",
        tl = ID.mud, tr = ID.dirt, bl = ID.grass, br = ID.courtyard,
    },
    {
        name = "quad_sand_dirt_grass_cobble", kind = "4way",
        tl = ID.sand, tr = ID.dirt, bl = ID.grass, br = ID.cobble,
    },
    {
        name = "quad_mixed_saddle_water_court", kind = "4way_saddle",
        tl = ID.water, tr = ID.courtyard, bl = ID.grass, br = ID.sand,
    },
    {
        name = "quad_split_mud_dirt_cobble_court", kind = "4way",
        tl = ID.mud, tr = ID.cobble, bl = ID.dirt, br = ID.courtyard,
    },
    {
        name = "quad_mixed_saddle_mud_cobble", kind = "4way_saddle",
        tl = ID.mud, tr = ID.cobble, bl = ID.courtyard, br = ID.dirt,
    },
}

-- Builds a 64x64 TerrainGrid laying out every junction pattern with generous padding.
-- Returns grid, placements (list of { name, kind, cx, cy, tl, tr, bl, br }).
function TerrainTestFixtures.buildJunctionTestMap(mapW, mapH)
    local w = mapW or 64
    local h = mapH or 64
    local grid = TerrainGrid:new(w, h)
    local placements = {}

    local stride = 8
    local cols = math.max(1, math.floor((w - 8) / stride))
    for i, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
        local idx = i - 1
        local col = idx % cols
        local row = math.floor(idx / cols)
        local cx = 4 + col * stride
        local cy = 4 + row * stride
        if cx + 3 < w and cy + 3 < h then
            -- Stamp 2x2 quadrants so Dual-Grid corner (cx+1, cy+1) holds the exact junction
            for dy = -1, 0 do
                for dx = -1, 0 do
                    grid:setBiomeId(cx + dx, cy + dy, pat.tl)
                    grid:setBiomeId(cx + 1 + dx + 1, cy + dy, pat.tr)
                    grid:setBiomeId(cx + dx, cy + 1 + dy + 1, pat.bl)
                    grid:setBiomeId(cx + 1 + dx + 1, cy + 1 + dy + 1, pat.br)
                end
            end
            grid:setBiomeId(cx, cy, pat.tl)
            grid:setBiomeId(cx + 1, cy, pat.tr)
            grid:setBiomeId(cx, cy + 1, pat.bl)
            grid:setBiomeId(cx + 1, cy + 1, pat.br)
            placements[#placements + 1] = {
                name = pat.name,
                kind = pat.kind,
                cx = cx,
                cy = cy,
                tl = pat.tl,
                tr = pat.tr,
                bl = pat.bl,
                br = pat.br,
            }
        end
    end
    grid:recomputeAll()
    grid:clearAllDirty()
    return grid, placements
end

local function smoothstep(edge0, edge1, x)
    local denom = edge1 - edge0
    if denom <= 1e-6 then return x >= edge1 and 1.0 or 0.0 end
    local t = (x - edge0) / denom
    if t <= 0.0 then return 0.0 end
    if t >= 1.0 then return 1.0 end
    return t * t * (3.0 - 2.0 * t)
end

-- Exact Lua mirror of shaders/dual_grid_terrain.glsl top-2 biome pruning and height-based blend math.
-- readSdfRG(mask, fx, fy) -> r, g in [0, 1].
-- heightsById: table mapping biomeId -> height proxy in [0, 1].
-- Returns: dominantBiomeId, weightsById, accumHeight
function TerrainTestFixtures.evaluateBlend(pat, fx, fy, readSdfRG, opts)
    local o = opts or {}
    local warp = o.warp or 0.0
    local warpOrg = o.warpAmpOrganic or 0.14
    local warpArch = o.warpAmpArch or 0.02
    local s = math.max(0.005, o.blendSoftness or 0.08)
    local contrast = o.heightContrast or 0.45
    local aa = o.aa or 0.01
    local heights = o.heightsById or {}

    local corners = { pat.tl, pat.tr, pat.bl, pat.br }
    local seen = {}
    local unique = {}
    for i = 1, 4 do
        local id = corners[i]
        if not seen[id] then
            seen[id] = true
            unique[#unique + 1] = id
        end
    end
    table.sort(unique)

    local nUnique = #unique
    local weights = {}
    for i = 1, nUnique do
        weights[unique[i]] = 0.0
    end

    if nUnique == 1 then
        local soloId = unique[1]
        weights[soloId] = 1.0
        return soloId, weights, heights[soloId] or 0.5
    end

    -- Pre-pass: estimate geometric SDF coverage per unique biome to mirror the shader's
    -- top-2 biome pruning (effW < 0.01 skipped) using dense integer arrays.
    local effW = { 1.0, 0.0, 0.0, 0.0 }
    local dWarpedArr = { 1.0, 0.0, 0.0, 0.0 }
    local geomMargin = s + aa + contrast * 0.5

    for k = 2, nUnique do
        local curId = unique[k]
        local mask = 0
        if pat.tl >= curId then mask = mask + 1 end
        if pat.tr >= curId then mask = mask + 2 end
        if pat.bl >= curId then mask = mask + 4 end
        if pat.br >= curId then mask = mask + 8 end

        local rVal, gVal = readSdfRG(mask, fx, fy)
        local isArch = Config.isArchitecturalBiomeId(curId)
        local d = isArch and gVal or rVal
        local amp = isArch and warpArch or warpOrg
        local edgeEnv = smoothstep(0.0, 0.18, d) * (1.0 - smoothstep(0.82, 1.0, d))
        local dWarped = d + warp * amp * edgeEnv
        dWarpedArr[k] = dWarped

        local wGeom = smoothstep(-geomMargin, geomMargin, (dWarped - 0.5) * 2.0)
        for j = 1, k - 1 do
            effW[j] = effW[j] * (1.0 - wGeom)
        end
        effW[k] = wGeom
    end

    -- Select top-2 biomes by geometric weight (skip any biome with effW < 0.01)
    local topA = 1
    local topB = nil
    local bestA = -1.0
    local bestB = -1.0
    for k = 1, nUnique do
        local w = effW[k]
        if w >= 0.01 then
            if w > bestA then
                if bestA >= 0.0 then
                    bestB = bestA
                    topB = topA
                end
                bestA = w
                topA = k
            elseif w > bestB then
                bestB = w
                topB = k
            end
        end
    end

    -- Order the surviving pair ascending by priority index so height-blend direction stays exact
    local lowIdx = topA
    local highIdx = topB
    if highIdx ~= nil and highIdx < lowIdx then
        lowIdx = topB
        highIdx = topA
    end

    local lowId = unique[lowIdx]
    local lowH = heights[lowId] or 0.5

    if highIdx == nil then
        weights[lowId] = 1.0
        return lowId, weights, lowH
    end

    local highId = unique[highIdx]
    local highH = heights[highId] or 0.5
    local dWarped = dWarpedArr[highIdx]
    local field = (dWarped - 0.5) * 2.0 + (highH - lowH) * contrast
    local w = smoothstep(-s - aa, s + aa, field)

    local wLow = 1.0 - w
    local wHigh = w
    weights[lowId] = wLow
    weights[highId] = wHigh
    local accumH = lowH + (highH - lowH) * w
    local bestId = (wHigh > wLow) and highId or lowId
    return bestId, weights, accumH
end

return TerrainTestFixtures
