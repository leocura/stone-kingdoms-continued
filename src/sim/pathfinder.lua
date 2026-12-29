-- Pure-FFI Two-Layer Jump Point Search (JPS) PathfindingSystem.
-- Runs deterministically on the main thread with a fixed per-tick expansion budget,
-- binary min-heap, FFI LRU PathCache checked BEFORE search, can_climb & faction
-- auto-gate profile filtering, and multi-goal building-entry search (zero NavCell mutation).

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local PathPoolMod = require("src.sim.path_pool")

local band = bit.band
local bor = bit.bor
local abs = math.abs
local floor = math.floor
local max = math.max
local min = math.min

local ACCESS_CLIMB_BRIDGE = FfiDefs.ACCESS_CLIMB_BRIDGE
local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY
local ACCESS_OVERPASS = FfiDefs.ACCESS_OVERPASS
local NULL_HANDLE = PathPoolMod.NULL_HANDLE

local COST_ORTHO = 100
local COST_DIAG = 141
local MAX_GROUND_STEP = 16
local MAX_CLIMB_STEP = 24
local MAX_BRIDGE_STEP = 64

local DIRS_DX = ffi.new("int8_t[8]", { 1, -1, 0, 0, 1, 1, -1, -1 })
local DIRS_DY = ffi.new("int8_t[8]", { 0, 0, 1, -1, 1, -1, 1, -1 })

local Pathfinder = {}
Pathfinder.__index = Pathfinder

Pathfinder.DEFAULT_MAX_EXPANSIONS_PER_SEARCH = 16384
Pathfinder.DEFAULT_MAX_EXPANSIONS_PER_TICK = 4096
Pathfinder.DEFAULT_QUEUE_CAP = 512
Pathfinder.GOAL_ANY_LAYER = 0xFF

-- Preallocated FFI request queue struct
local alreadyDefined = pcall(ffi.typeof, "SK_PathRequest")
if not alreadyDefined then
    ffi.cdef[[
        typedef struct {
            uint32_t eid;
            uint16_t start_gx;
            uint16_t start_gy;
            uint16_t goal_gx;
            uint16_t goal_gy;
            uint8_t start_layer;
            uint8_t goal_layer;
            uint8_t can_climb;
            uint8_t faction_mask;
        } SK_PathRequest;
    ]]
end

local function makeProfile(canClimb, factionMask)
    local p = canClimb and 1 or 0
    if band(factionMask, ACCESS_AUTO_GATE_PLAYER) ~= 0 then
        p = bor(p, 2)
    end
    if band(factionMask, ACCESS_AUTO_GATE_ENEMY) ~= 0 then
        p = bor(p, 4)
    end
    return p
end

local function bboxOctile(x, y, minX, minY, maxX, maxY)
    local dx = 0
    if x < minX then
        dx = minX - x
    elseif x > maxX then
        dx = x - maxX
    end
    local dy = 0
    if y < minY then
        dy = minY - y
    elseif y > maxY then
        dy = y - maxY
    end
    if dx > dy then
        return COST_ORTHO * dx + (COST_DIAG - COST_ORTHO) * dy
    end
    return COST_ORTHO * dy + (COST_DIAG - COST_ORTHO) * dx
end

local function heapPush(self, node, f, g)
    local sz = self.heapSize + 1
    if sz >= self.heapCap then
        return false
    end
    local hNode = self.heapNode
    local hF = self.heapF
    local hG = self.heapG
    self.heapSize = sz
    local i = sz
    while i > 1 do
        local p = floor(i * 0.5)
        local pf = hF[p]
        if pf < f or (pf == f and hG[p] >= g) then
            break
        end
        hNode[i] = hNode[p]
        hF[i] = pf
        hG[i] = hG[p]
        i = p
    end
    hNode[i] = node
    hF[i] = f
    hG[i] = g
    return true
end

local function heapPop(self)
    local sz = self.heapSize
    if sz <= 0 then
        return -1
    end
    local hNode = self.heapNode
    local hF = self.heapF
    local hG = self.heapG
    local top = hNode[1]
    if sz == 1 then
        self.heapSize = 0
        return top
    end
    local lastN = hNode[sz]
    local lastF = hF[sz]
    local lastG = hG[sz]
    sz = sz - 1
    self.heapSize = sz
    local i = 1
    while true do
        local left = i * 2
        if left > sz then
            break
        end
        local best = left
        local bestF = hF[left]
        local bestG = hG[left]
        local right = left + 1
        if right <= sz then
            local rf = hF[right]
            local rg = hG[right]
            if rf < bestF or (rf == bestF and rg > bestG) then
                best = right
                bestF = rf
                bestG = rg
            end
        end
        if lastF < bestF or (lastF == bestF and lastG >= bestG) then
            break
        end
        hNode[i] = hNode[best]
        hF[i] = bestF
        hG[i] = bestG
        i = best
    end
    hNode[i] = lastN
    hF[i] = lastF
    hG[i] = lastG
    return top
end

local function cellSpecial(cell)
    local af = cell.access_flags
    return band(af, bor(ACCESS_OVERPASS, ACCESS_CLIMB_BRIDGE, ACCESS_AUTO_GATE_PLAYER, ACCESS_AUTO_GATE_ENEMY)) ~= 0
end

local function fastCanStepSameLayer(cells, ww, wh, fx, fy, tx, ty, layer, canClimb, factionMask, nav)
    if tx < 0 or ty < 0 or tx >= ww or ty >= wh then
        return false
    end
    local fc = cells[fy * ww + fx]
    local tc = cells[ty * ww + tx]
    local taf = tc.access_flags
    if band(taf, 0x80) ~= 0 then
        return false
    end
    local th
    if layer == 1 then
        if not canClimb or band(taf, ACCESS_OVERPASS) == 0 then
            return false
        end
        th = tc.overpass_height1
    else
        if tc.walkable0 == 0 and (factionMask == 0 or band(taf, factionMask) == 0) then
            return false
        end
        th = tc.height0
    end
    local fh = (layer == 1) and fc.overpass_height1 or fc.height0
    local dh = abs(th - fh)
    if dh > 0 then
        if not canClimb then
            if dh > MAX_GROUND_STEP then return false end
        elseif dh > MAX_CLIMB_STEP then
            local bridge = band(fc.access_flags, ACCESS_CLIMB_BRIDGE) ~= 0 or band(taf, ACCESS_CLIMB_BRIDGE) ~= 0
            if not bridge or dh > MAX_BRIDGE_STEP then return false end
        end
    end
    if tx ~= fx and ty ~= fy then
        if not nav:canStep(fx, fy, layer, tx, fy, layer, canClimb, factionMask) then
            return false
        end
        if not nav:canStep(fx, fy, layer, fx, ty, layer, canClimb, factionMask) then
            return false
        end
    end
    return true
end

-- Strict no-corner-cutting forced-neighbor test (Harabor & Grastien JPS).
-- Coming from (x - dx, y - dy) onto (x, y): orthogonal rays must stop when a side wall
-- just ended behind (x, y) so paths can turn cleanly around corners without corner cutting.
local function hasUniformForcedNeighbor(cells, ww, wh, x, y, dx, dy, layer, h, canClimb, factionMask, nav)
    if dx ~= 0 and dy == 0 then
        local prevX = x - dx
        if not fastCanStepSameLayer(cells, ww, wh, prevX, y, prevX, y - 1, layer, canClimb, factionMask, nav)
            and fastCanStepSameLayer(cells, ww, wh, x, y, x, y - 1, layer, canClimb, factionMask, nav) then
            return true
        end
        if not fastCanStepSameLayer(cells, ww, wh, prevX, y, prevX, y + 1, layer, canClimb, factionMask, nav)
            and fastCanStepSameLayer(cells, ww, wh, x, y, x, y + 1, layer, canClimb, factionMask, nav) then
            return true
        end
        return false
    elseif dx == 0 and dy ~= 0 then
        local prevY = y - dy
        if not fastCanStepSameLayer(cells, ww, wh, x, prevY, x - 1, prevY, layer, canClimb, factionMask, nav)
            and fastCanStepSameLayer(cells, ww, wh, x, y, x - 1, y, layer, canClimb, factionMask, nav) then
            return true
        end
        if not fastCanStepSameLayer(cells, ww, wh, x, prevY, x + 1, prevY, layer, canClimb, factionMask, nav)
            and fastCanStepSameLayer(cells, ww, wh, x, y, x + 1, y, layer, canClimb, factionMask, nav) then
            return true
        end
        return false
    end
    -- Diagonal forced neighbors (Harabor & Grastien): blocked orthogonal flank behind (x, y)
    -- with open forward-side neighbor, plus special/height-change adjacency on diagonal legs.
    local c1 = (x + dx >= 0 and x + dx < ww) and cells[y * ww + x + dx] or nil
    local c2 = (y + dy >= 0 and y + dy < wh) and cells[(y + dy) * ww + x] or nil
    if c1 ~= nil and (cellSpecial(c1) or ((layer == 1 and c1.overpass_height1 or c1.height0) ~= h)) then
        return true
    end
    if c2 ~= nil and (cellSpecial(c2) or ((layer == 1 and c2.overpass_height1 or c2.height0) ~= h)) then
        return true
    end
    local prevX = x - dx
    local prevY = y - dy
    if not fastCanStepSameLayer(cells, ww, wh, prevX, y, prevX, prevY, layer, canClimb, factionMask, nav)
        and fastCanStepSameLayer(cells, ww, wh, x, y, prevX, y + dy, layer, canClimb, factionMask, nav) then
        return true
    end
    if not fastCanStepSameLayer(cells, ww, wh, x, prevY, prevX, prevY, layer, canClimb, factionMask, nav)
        and fastCanStepSameLayer(cells, ww, wh, x, y, x + dx, prevY, layer, canClimb, factionMask, nav) then
        return true
    end
    return false
end

local function isAdjacentToLayerOrSpecial(cells, ww, wh, x, y, layer, baseH, canClimb)
    local x0 = x > 0 and x - 1 or 0
    local x1 = x + 1 < ww and x + 1 or ww - 1
    local y0 = y > 0 and y - 1 or 0
    local y1 = y + 1 < wh and y + 1 or wh - 1
    for ny = y0, y1 do
        local rowOff = ny * ww
        for nx = x0, x1 do
            local nc = cells[rowOff + nx]
            if cellSpecial(nc) then
                return true
            end
            if canClimb and layer == 0 and band(nc.access_flags, ACCESS_OVERPASS) ~= 0 then
                return true
            end
            local nh = (layer == 1) and nc.overpass_height1 or nc.height0
            if nh ~= baseH then
                return true
            end
        end
    end
    return false
end

-- Non-allocating cardinal probe used by diagonal JPS rays to detect turning points toward goals,
-- forced neighbors, or special/height transitions along orthogonal sub-rays.
local function hasCardinalJumpPoint(self, cells, sx, sy, dx, dy, layer, canClimb, factionMask, stamp, stepLimit)
    local ww = self.worldW
    local wh = self.worldH
    local layerOff = layer * self.totalTiles
    local goalStamp = self.goalStamp
    local nav = self.nav
    local x, y = sx, sy
    local prevH = (layer == 1) and cells[sy * ww + sx].overpass_height1 or cells[sy * ww + sx].height0
    local steps = 0

    while steps < stepLimit do
        local nx = x + dx
        local ny = y + dy
        if not fastCanStepSameLayer(cells, ww, wh, x, y, nx, ny, layer, canClimb, factionMask, nav) then
            return false
        end
        x = nx
        y = ny
        steps = steps + 1

        local tidx = y * ww + x
        local node = layerOff + tidx
        if goalStamp[node] == stamp then
            return true
        end
        local curCell = cells[tidx]
        local curH = (layer == 1) and curCell.overpass_height1 or curCell.height0
        if curH ~= prevH or cellSpecial(curCell) then
            return true
        end
        if isAdjacentToLayerOrSpecial(cells, ww, wh, x, y, layer, curH, canClimb) then
            return true
        end
        if hasUniformForcedNeighbor(cells, ww, wh, x, y, dx, dy, layer, curH, canClimb, factionMask, nav) then
            return true
        end
        prevH = curH
    end
    return true
end

-- Jumps along direction (dx, dy) from (sx, sy) on `layer` over strictly uniform flat terrain.
-- Stops immediately upon goals, forced neighbors, special/ramp/overpass/gate adjacencies, or obstacles.
local function jumpSameLayer(self, cells, sx, sy, dx, dy, layer, canClimb, factionMask, stamp, stepLimit)
    local ww = self.worldW
    local wh = self.worldH
    local total = self.totalTiles
    local layerOff = layer * total
    local goalStamp = self.goalStamp
    local nav = self.nav
    local x, y = sx, sy
    local prevH = (layer == 1) and cells[sy * ww + sx].overpass_height1 or cells[sy * ww + sx].height0
    local steps = 0
    local stepCost = (dx ~= 0 and dy ~= 0) and COST_DIAG or COST_ORTHO
    local costAcc = 0

    while steps < stepLimit do
        local nx = x + dx
        local ny = y + dy
        if not fastCanStepSameLayer(cells, ww, wh, x, y, nx, ny, layer, canClimb, factionMask, nav) then
            return -1, 0
        end
        x = nx
        y = ny
        steps = steps + 1
        costAcc = costAcc + stepCost

        local tidx = y * ww + x
        local node = layerOff + tidx
        if goalStamp[node] == stamp then
            return node, costAcc
        end

        local curCell = cells[tidx]
        local curH = (layer == 1) and curCell.overpass_height1 or curCell.height0
        if curH ~= prevH or cellSpecial(curCell) then
            return node, costAcc
        end

        -- Never jump past a tile adjacent to a ramp/stairs/gate/overpass/climb bridge.
        if isAdjacentToLayerOrSpecial(cells, ww, wh, x, y, layer, curH, canClimb) then
            return node, costAcc
        end

        if hasUniformForcedNeighbor(cells, ww, wh, x, y, dx, dy, layer, curH, canClimb, factionMask, nav) then
            return node, costAcc
        end

        -- For diagonal jumps, stop if either cardinal sub-ray reaches a goal, forced neighbor, or special cell.
        if dx ~= 0 and dy ~= 0 then
            if hasCardinalJumpPoint(self, cells, x, y, dx, 0, layer, canClimb, factionMask, stamp, stepLimit)
                or hasCardinalJumpPoint(self, cells, x, y, 0, dy, layer, canClimb, factionMask, stamp, stepLimit) then
                return node, costAcc
            end
        end

        prevH = curH
    end
    -- Reached jump cap cleanly; return intermediate waypoint so search stays exact and bounded.
    return layerOff + y * ww + x, costAcc
end

local function reconstructIntoBuffer(self, goalNode, startNode)
    local ww = self.worldW
    local total = self.totalTiles
    local parent = self.parent
    local rev = self.revNodes
    local len = 0
    local cur = goalNode
    local maxLen = self.maxPathLen
    while cur >= 0 and len < maxLen do
        rev[len] = cur
        len = len + 1
        if cur == startNode then
            break
        end
        cur = parent[cur]
    end
    if len == 0 or rev[len - 1] ~= startNode then
        return 0
    end
    local out = self.wpScratch
    for i = 0, len - 1 do
        local n = rev[len - 1 - i]
        local layer = 0
        local rem = n
        if rem >= total then
            layer = 1
            rem = rem - total
        end
        local gy = floor(rem / ww)
        local gx = rem - gy * ww
        local wp = out[i]
        wp.gx = gx
        wp.gy = gy
        wp.layer = layer
        wp.pad = 0
    end
    return len
end

local function bumpStamp(self)
    local s = self.searchStamp + 1
    if s > 0x7FFFFFFF then
        ffi.fill(self.seenStamp, self.numNodes * 4, 0)
        ffi.fill(self.closedStamp, self.numNodes * 4, 0)
        ffi.fill(self.goalStamp, self.numNodes * 4, 0)
        s = 1
    end
    self.searchStamp = s
    return s
end

---@param navSurface table DerivedNavSystem
---@param pathPool table PathPool slab arena
---@param opts? table { cache, maxCacheEntries, maxCacheLen, maxExpansionsPerSearch, maxExpansionsPerTick, queueCap, maxJumpSteps }
---@return table
function Pathfinder.new(navSurface, pathPool, opts)
    if not navSurface or not pathPool then
        error("Pathfinder.new requires navSurface and pathPool", 2)
    end
    local options = opts or {}
    local ww = navSurface.worldW
    local wh = navSurface.worldH
    local totalTiles = ww * wh
    local numNodes = totalTiles * 2
    local heapCap = max(4096, min(65536, totalTiles))
    local maxPathLen = PathPoolMod.MAX_PATH_LEN
    local queueCap = options.queueCap or Pathfinder.DEFAULT_QUEUE_CAP
    local cache = options.cache or PathPoolMod.PathCache.new({
        maxEntries = options.maxCacheEntries or 512,
        maxPathLen = options.maxCacheLen or 64,
    })

    return setmetatable({
        nav = navSurface,
        pathPool = pathPool,
        cache = cache,
        worldW = ww,
        worldH = wh,
        totalTiles = totalTiles,
        numNodes = numNodes,
        gCost = ffi.new("uint32_t[?]", numNodes),
        parent = ffi.new("int32_t[?]", numNodes),
        seenStamp = ffi.new("uint32_t[?]", numNodes),
        closedStamp = ffi.new("uint32_t[?]", numNodes),
        goalStamp = ffi.new("uint32_t[?]", numNodes),
        heapNode = ffi.new("uint32_t[?]", heapCap),
        heapF = ffi.new("uint32_t[?]", heapCap),
        heapG = ffi.new("uint32_t[?]", heapCap),
        heapCap = heapCap,
        heapSize = 0,
        searchStamp = 0,
        maxPathLen = maxPathLen,
        revNodes = ffi.new("int32_t[?]", maxPathLen),
        wpScratch = ffi.new("SK_Waypoint[?]", maxPathLen),
        maxExpansionsPerSearch = options.maxExpansionsPerSearch or Pathfinder.DEFAULT_MAX_EXPANSIONS_PER_SEARCH,
        maxExpansionsPerTick = options.maxExpansionsPerTick or Pathfinder.DEFAULT_MAX_EXPANSIONS_PER_TICK,
        maxJumpSteps = options.maxJumpSteps or 64,
        queue = ffi.new("SK_PathRequest[?]", queueCap),
        queueCap = queueCap,
        queueHead = 0,
        queueTail = 0,
        queueCount = 0,
        lastExpansions = 0,
        totalExpansions = 0,
        searchesRun = 0,
        cacheHits = 0,
    }, Pathfinder)
end

local function runSearch(self, sx, sy, sLayer, minX, minY, maxX, maxY, canClimb, factionMask, maxExpansions)
    local ww = self.worldW
    local wh = self.worldH
    local total = self.totalTiles
    local nav = self.nav
    local cells = nav.cells
    local stamp = self.searchStamp
    local startNode = sLayer * total + sy * ww + sx

    -- Trivial start-equals-goal short circuit
    if self.goalStamp[startNode] == stamp then
        local wp = self.wpScratch[0]
        wp.gx = sx
        wp.gy = sy
        wp.layer = sLayer
        wp.pad = 0
        self.lastExpansions = 0
        return 1
    end

    local seenStamp = self.seenStamp
    local closedStamp = self.closedStamp
    local goalStamp = self.goalStamp
    local gCost = self.gCost
    local parent = self.parent

    self.heapSize = 0
    seenStamp[startNode] = stamp
    gCost[startNode] = 0
    parent[startNode] = -1
    local startH = bboxOctile(sx, sy, minX, minY, maxX, maxY)
    heapPush(self, startNode, startH, 0)

    local expansions = 0
    local jumpCap = self.maxJumpSteps

    while self.heapSize > 0 and expansions < maxExpansions do
        local cur = heapPop(self)
        if closedStamp[cur] ~= stamp then
            closedStamp[cur] = stamp
            expansions = expansions + 1

            if goalStamp[cur] == stamp then
                self.lastExpansions = expansions
                self.totalExpansions = self.totalExpansions + expansions
                return reconstructIntoBuffer(self, cur, startNode)
            end

            local layer = 0
            local rem = cur
            if rem >= total then
                layer = 1
                rem = rem - total
            end
            local cy = floor(rem / ww)
            local cx = rem - cy * ww
            local curG = gCost[cur]
            local curSpecial = cellSpecial(cells[rem]) or isAdjacentToLayerOrSpecial(cells, ww, wh, cx, cy, layer,
                layer == 1 and cells[rem].overpass_height1 or cells[rem].height0, canClimb)

            for d = 0, 7 do
                local dx = DIRS_DX[d]
                local dy = DIRS_DY[d]
                local stepCost = (d >= 4) and COST_DIAG or COST_ORTHO
                local nx = cx + dx
                local ny = cy + dy

                if nx >= 0 and ny >= 0 and nx < ww and ny < wh then
                    -- Same-layer step: use JPS jump on open uniform ground, 1-step near ramps/gates/overpasses.
                    if fastCanStepSameLayer(cells, ww, wh, cx, cy, nx, ny, layer, canClimb, factionMask, nav) then
                        local succNode, moveCost
                        if curSpecial then
                            succNode = layer * total + ny * ww + nx
                            moveCost = stepCost
                        else
                            succNode, moveCost = jumpSameLayer(
                                self, cells, cx, cy, dx, dy, layer, canClimb, factionMask, stamp, jumpCap
                            )
                        end
                        if succNode >= 0 and closedStamp[succNode] ~= stamp then
                            local candG = curG + moveCost
                            if seenStamp[succNode] ~= stamp or candG < gCost[succNode] then
                                seenStamp[succNode] = stamp
                                gCost[succNode] = candG
                                parent[succNode] = cur
                                local sRem = succNode >= total and (succNode - total) or succNode
                                local sy2 = floor(sRem / ww)
                                local sx2 = sRem - sy2 * ww
                                local h = bboxOctile(sx2, sy2, minX, minY, maxX, maxY)
                                heapPush(self, succNode, candG + h, candG)
                            end
                        end
                    end

                    -- Cross-layer transition (layer 0 <-> layer 1 overpass) for climbing units.
                    if canClimb then
                        local otherLayer = (layer == 0) and 1 or 0
                        if nav:canStep(cx, cy, layer, nx, ny, otherLayer, true, factionMask) then
                            local succNode = otherLayer * total + ny * ww + nx
                            if closedStamp[succNode] ~= stamp then
                                local candG = curG + stepCost
                                if seenStamp[succNode] ~= stamp or candG < gCost[succNode] then
                                    seenStamp[succNode] = stamp
                                    gCost[succNode] = candG
                                    parent[succNode] = cur
                                    local h = bboxOctile(nx, ny, minX, minY, maxX, maxY)
                                    heapPush(self, succNode, candG + h, candG)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    self.lastExpansions = expansions
    self.totalExpansions = self.totalExpansions + expansions
    return 0
end

---Single-goal two-layer JPS search. Checks LRU PathCache BEFORE running JPS.
---@param sx integer
---@param sy integer
---@param sLayer integer 0 or 1
---@param gx integer
---@param gy integer
---@param gLayer? integer 0, 1, or Pathfinder.GOAL_ANY_LAYER (default 0)
---@param opts? table { canClimb = bool, factionMask = uint8, maxExpansions = int }
---@return integer handle, integer pathLen, boolean fromCache
function Pathfinder:findPath(sx, sy, sLayer, gx, gy, gLayer, opts)
    local options = opts or {}
    local sl = sLayer or 0
    local gl = gLayer ~= nil and gLayer or 0
    local canClimb = options.canClimb ~= false
    local factionMask = options.factionMask or 0
    local ww = self.worldW
    local wh = self.worldH

    if sx < 0 or sy < 0 or sx >= ww or sy >= wh or gx < 0 or gy < 0 or gx >= ww or gy >= wh then
        return NULL_HANDLE, 0, false
    end

    local navVer = self.nav.version
    local profile = makeProfile(canClimb, factionMask)

    -- Always check cache BEFORE searching.
    local cacheIdx = self.cache:lookup(sx, sy, sl, gx, gy, gl, profile, navVer)
    if cacheIdx ~= nil then
        local handle, len = self.cache:copyToPool(cacheIdx, self.pathPool)
        self.cacheHits = self.cacheHits + 1
        self.lastExpansions = 0
        return handle, len, true
    end

    local total = self.totalTiles
    local stamp = bumpStamp(self)
    local goalStamp = self.goalStamp
    local hasReachableGoal = false
    if gl == Pathfinder.GOAL_ANY_LAYER then
        if self.nav:isWalkable(gx, gy, 0, factionMask) then
            goalStamp[gy * ww + gx] = stamp
            hasReachableGoal = true
        end
        if canClimb and self.nav:isWalkable(gx, gy, 1, factionMask) then
            goalStamp[total + gy * ww + gx] = stamp
            hasReachableGoal = true
        end
    else
        if (gl == 0 or canClimb) and self.nav:isWalkable(gx, gy, gl, factionMask) then
            goalStamp[gl * total + gy * ww + gx] = stamp
            hasReachableGoal = true
        end
    end

    if not hasReachableGoal then
        self.lastExpansions = 0
        return NULL_HANDLE, 0, false
    end

    self.searchesRun = self.searchesRun + 1
    local maxExp = options.maxExpansions or self.maxExpansionsPerSearch
    local len = runSearch(self, sx, sy, sl, gx, gy, gx, gy, canClimb, factionMask, maxExp)
    if len <= 0 then
        return NULL_HANDLE, 0, false
    end

    self.cache:insert(sx, sy, sl, gx, gy, gl, profile, navVer, self.wpScratch, len)
    local handle = self.pathPool:allocCopy(self.wpScratch, len)
    return handle, len, false
end

---Multi-goal search (e.g. all perimeter entry tiles of a building) without mutating NavCell walkability.
---@param sx integer
---@param sy integer
---@param sLayer integer
---@param goals table[] Array of { gx = int, gy = int, layer = int|nil }
---@param opts? table { canClimb = bool, factionMask = uint8, maxExpansions = int }
---@return integer handle, integer pathLen, integer goalGx, integer goalGy, integer goalLayer
function Pathfinder:findPathToGoals(sx, sy, sLayer, goals, opts)
    local options = opts or {}
    local sl = sLayer or 0
    local canClimb = options.canClimb ~= false
    local factionMask = options.factionMask or 0
    local ww = self.worldW
    local wh = self.worldH
    local total = self.totalTiles

    if sx < 0 or sy < 0 or sx >= ww or sy >= wh or not goals or #goals == 0 then
        return NULL_HANDLE, 0, -1, -1, 0
    end

    local stamp = bumpStamp(self)
    local goalStamp = self.goalStamp
    local minX, minY, maxX, maxY = ww, wh, -1, -1
    local validGoals = 0

    for i = 1, #goals do
        local g = goals[i]
        local gx = g.gx or g[1]
        local gy = g.gy or g[2]
        local gl = g.layer ~= nil and g.layer or 0
        if gx and gy and gx >= 0 and gy >= 0 and gx < ww and gy < wh then
            if gl == Pathfinder.GOAL_ANY_LAYER then
                if self.nav:isWalkable(gx, gy, 0, factionMask) then
                    goalStamp[gy * ww + gx] = stamp
                    validGoals = validGoals + 1
                    if gx < minX then minX = gx end
                    if gx > maxX then maxX = gx end
                    if gy < minY then minY = gy end
                    if gy > maxY then maxY = gy end
                end
                if canClimb and self.nav:isWalkable(gx, gy, 1, factionMask) then
                    goalStamp[total + gy * ww + gx] = stamp
                    validGoals = validGoals + 1
                    if gx < minX then minX = gx end
                    if gx > maxX then maxX = gx end
                    if gy < minY then minY = gy end
                    if gy > maxY then maxY = gy end
                end
            elseif (gl == 0 or canClimb) and self.nav:isWalkable(gx, gy, gl, factionMask) then
                goalStamp[gl * total + gy * ww + gx] = stamp
                validGoals = validGoals + 1
                if gx < minX then minX = gx end
                if gx > maxX then maxX = gx end
                if gy < minY then minY = gy end
                if gy > maxY then maxY = gy end
            end
        end
    end

    if validGoals == 0 then
        self.lastExpansions = 0
        return NULL_HANDLE, 0, -1, -1, 0
    end

    self.searchesRun = self.searchesRun + 1
    local maxExp = options.maxExpansions or self.maxExpansionsPerSearch
    local len = runSearch(self, sx, sy, sl, minX, minY, maxX, maxY, canClimb, factionMask, maxExp)
    if len <= 0 then
        return NULL_HANDLE, 0, -1, -1, 0
    end

    local last = self.wpScratch[len - 1]
    local handle = self.pathPool:allocCopy(self.wpScratch, len)
    return handle, len, tonumber(last.gx), tonumber(last.gy), tonumber(last.layer)
end

---Enqueues a deterministic FIFO pathfinding request into the fixed FFI request queue.
function Pathfinder:enqueue(eid, sx, sy, sLayer, gx, gy, gLayer, canClimb, factionMask)
    if self.queueCount >= self.queueCap then
        return false
    end
    local req = self.queue[self.queueTail]
    req.eid = eid
    req.start_gx = sx
    req.start_gy = sy
    req.goal_gx = gx
    req.goal_gy = gy
    req.start_layer = sLayer or 0
    req.goal_layer = gLayer ~= nil and gLayer or 0
    req.can_climb = (canClimb ~= false) and 1 or 0
    req.faction_mask = factionMask or 0
    self.queueTail = (self.queueTail + 1) % self.queueCap
    self.queueCount = self.queueCount + 1
    return true
end

---Processes queued path requests deterministically up to maxExpansionsPerTick.
---Applies resulting handles directly to alive entities' SK_Motion components.
---@param world table FFI ECS World
---@param maxBudget? integer Expansion budget override for this tick.
---@return integer processed, integer expansionsUsed
function Pathfinder:processQueue(world, maxBudget)
    local budget = maxBudget or self.maxExpansionsPerTick
    local used = 0
    local processed = 0
    local motionPool = world:getPool("Motion")
    local pathPool = self.pathPool

    while self.queueCount > 0 and used < budget do
        local req = self.queue[self.queueHead]
        local eid = req.eid
        local sx, sy, sl = req.start_gx, req.start_gy, req.start_layer
        local gx, gy, gl = req.goal_gx, req.goal_gy, req.goal_layer
        local canClimb = req.can_climb ~= 0
        local factionMask = req.faction_mask
        self.queueHead = (self.queueHead + 1) % self.queueCap
        self.queueCount = self.queueCount - 1

        if world:alive(eid) then
            local mot = motionPool and motionPool:get(eid) or nil
            if mot ~= nil then
                local remain = budget - used
                local handle, len = self:findPath(sx, sy, sl, gx, gy, gl, {
                    canClimb = canClimb,
                    factionMask = factionMask,
                    maxExpansions = min(self.maxExpansionsPerSearch, remain),
                })
                used = used + self.lastExpansions
                if mot.path_handle ~= NULL_HANDLE then
                    pathPool:free(mot.path_handle)
                end
                mot.path_handle = handle
                mot.path_len = len
                mot.path_idx = (len > 1) and 1 or 0
                mot.goal_gx = gx
                mot.goal_gy = gy
                if handle ~= NULL_HANDLE and len > 1 then
                    mot.state = 2 -- MOVING
                elseif handle ~= NULL_HANDLE and len == 1 then
                    mot.state = 3 -- ARRIVED
                else
                    mot.state = 4 -- BLOCKED
                end
                processed = processed + 1
            end
        end
    end
    return processed, used
end

function Pathfinder:getQueueCount()
    return self.queueCount
end

function Pathfinder:clear()
    self.queueHead = 0
    self.queueTail = 0
    self.queueCount = 0
    self.heapSize = 0
    if self.cache and self.cache.clear then
        self.cache:clear()
    end
end

function Pathfinder:memoryBytes()
    return self.numNodes * 20
        + self.heapCap * 12
        + self.queueCap * ffi.sizeof("SK_PathRequest")
        + self.cache:memoryBytes()
end

return Pathfinder