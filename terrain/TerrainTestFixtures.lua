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

-- Exact Lua mirror of shaders/dual_grid_terrain.glsl height-based blend math.
-- readSdfRG(mask, fx, fy) -> r, g in [0, 1].
-- heightsById: table mapping biomeId -> height proxy in [0, 1].
-- Returns: dominantBiomeId, weightsById, accumHeight
function TerrainTestFixtures.evaluateBlend(pat, fx, fy, readSdfRG, opts)
    local o = opts or {}
    local warp = o.warp or 0.0
    local warpOrg = o.warpAmpOrganic or 0.14
    local warpArch = o.warpAmpArch or 0.02
    local s = o.blendSoftness or 0.08
    local contrast = o.heightContrast or 0.45
    local aa = o.aa or 0.01
    local heights = o.heightsById or {}

    local corners = { pat.tl, pat.tr, pat.bl, pat.br }
    local seen = {}
    local unique = {}
    for _, id in ipairs(corners) do
        if not seen[id] then
            seen[id] = true
            unique[#unique + 1] = id
        end
    end
    table.sort(unique)

    local baseId = unique[1]
    local weights = { [baseId] = 1.0 }
    local accumH = heights[baseId] or 0.5

    for k = 2, #unique do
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
        local edgeEnv = smoothstep(0.0, 0.18, d) * smoothstep(1.0, 0.82, d)
        local dWarped = d + warp * amp * edgeEnv

        local hCur = heights[curId] or 0.5
        local field = (dWarped - 0.5) * 2.0 + (hCur - accumH) * contrast
        local w = smoothstep(-s - aa, s + aa, field)

        -- Scale existing weights by (1 - w), add w for current biome
        for id, prevW in pairs(weights) do
            weights[id] = prevW * (1.0 - w)
        end
        weights[curId] = (weights[curId] or 0.0) + w
        accumH = accumH + (hCur - accumH) * w
    end

    local bestId = baseId
    local bestW = -1.0
    for id, w in pairs(weights) do
        if w > bestW then
            bestW = w
            bestId = id
        end
    end
    return bestId, weights, accumH
end

return TerrainTestFixtures
