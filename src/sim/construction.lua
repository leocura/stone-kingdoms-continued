-- ConstructionSystem: pure data-driven structure placement & attachment-first demolition
-- over 100% FFI ECS components. Driven strictly by declarative predicates in src/data/prefabs.lua
-- with zero hardcoded building-name if/elseif chains and zero imperative nav undo logic.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Prefabs = require("src.data.prefabs")
local Kinematics = require("src.sim.kinematics")
local Variants = require("src.data.variants")
local VisualFlags = require("src.core.visual_flags")
local Config = require("src.terrain.TerrainConfig")

local band, bor = bit.band, bit.bor
local floor, abs, max, min, sqrt = math.floor, math.abs, math.max, math.min, math.sqrt

local FX_ONE = FfiDefs.FX_ONE
local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX
local BIT_WATER = Config.BIT_WATER
local BIT_CLIFF_WALL = Config.BIT_CLIFF_WALL
local BIT_WALKABLE_SLOPE = Config.BIT_WALKABLE_SLOPE

local Construction = {}
Construction.__index = Construction

Construction.EDGE_MARGIN = 2
Construction.MAX_FOOTPRINT_SPAN = 12
Construction.MAX_ELEV_DIFF = 0.05

local function makeDefaultEconomy()
    return {
        canAfford = function() return true end,
        spend = function() return true end,
        refund = function() end,
    }
end

local function isDepositWalkable(kindId)
    local slug = Prefabs.DEPOSIT_REGISTRY:slug(kindId)
    local def = slug and Prefabs.DEPOSIT_DEFS[slug]
    return def == nil or def.walkable == true
end

local function rectContainsTile(ax, ay, aw, ah, gx, gy)
    return gx >= ax and gy >= ay and gx < ax + aw and gy < ay + ah
end

local function rectsEdgeAdjacent(ax, ay, aw, ah, bx, by, bw, bh)
    local touchX = (ax + aw == bx) or (bx + bw == ax)
    local touchY = (ay + ah == by) or (by + bh == ay)
    local overlapX = (ax < bx + bw) and (ax + aw > bx)
    local overlapY = (ay < by + bh) and (ay + ah > by)
    return (touchX and overlapY) or (touchY and overlapX)
end

local function rectsDistance(ax, ay, aw, ah, bx, by, bw, bh)
    local cxA = ax + aw * 0.5
    local cyA = ay + ah * 0.5
    local cxB = bx + bw * 0.5
    local cyB = by + bh * 0.5
    local dx = cxA - cxB
    local dy = cyA - cyB
    return sqrt(dx * dx + dy * dy)
end

local function buildAllowedSet(placement)
    if not placement or not placement.allowedObstacles then
        return nil
    end
    local set = {}
    local list = placement.allowedObstacles
    for i = 1, #list do
        local resolved = Prefabs.resolveSlug(list[i])
        set[resolved] = true
    end
    return set
end

local function resolvePrefab(prefabOrId)
    if type(prefabOrId) == "number" then
        return Prefabs.getById(prefabOrId)
    elseif type(prefabOrId) == "string" then
        return Prefabs.getBySlug(prefabOrId)
    end
    return nil
end

local function resolveStructureVisual(quads, def)
    if not quads or not def or not def.visual then
        return 0, 0
    end
    local v = def.visual
    local flags = 0
    if def.w >= 2 and def.w == def.h then
        flags = bor(flags, VisualFlags.MULTI_STRIP)
    end
    if def.isMoat or def.isTrap or (def.height or 0) == 0 then
        flags = bor(flags, VisualFlags.DECAL)
    end
    if v.quaterniusKey then
        local qid = quads:getQuaterniusQuadId(v.quaterniusKey)
        if qid and qid ~= 0 then
            return qid, bor(flags, VisualFlags.QUATERNIUS)
        end
    end
    if v.quaterniusVariants and v.quaterniusVariants[1] then
        local qid = quads:getQuaterniusQuadId(v.quaterniusVariants[1])
        if qid and qid ~= 0 then
            return qid, bor(flags, VisualFlags.QUATERNIUS)
        end
    end
    local lkey = v.legacyQuad or (v.legacyBuildQuads and v.legacyBuildQuads[1])
    if lkey then
        local qid = quads:getLegacyQuadId(lkey)
        if qid and qid ~= 0 then
            return qid, flags
        end
    end
    return 0, flags
end

---Priority for attachment-first demolition, purely derived from declarative prefab flags.
function Construction.demolishPriority(def)
    if not def then return 0 end
    if def.isWallAttachment then return 3 end
    if def.keepsHost then return 2 end
    if def.isMoat then return 0 end
    return 1
end

---@param world table FFI ECS World
---@param terrainView table TerrainChunkView
---@param spatial table DerivedSpatialSystem
---@param navSurface? table Optional DerivedNavSystem
---@param opts? table { quads, faction, economy, requireStarterFlow }
---@return table
function Construction.new(world, terrainView, spatial, navSurface, opts)
    if not world then error("Construction.new requires World", 2) end
    if not terrainView then error("Construction.new requires TerrainChunkView", 2) end
    if not spatial then error("Construction.new requires Spatial", 2) end
    local options = opts or {}
    return setmetatable({
        world = world,
        terrainView = terrainView,
        spatial = spatial,
        navSurface = navSurface,
        quads = options.quads,
        faction = options.faction or 1,
        economy = options.economy or makeDefaultEconomy(),
        requireStarterFlow = options.requireStarterFlow == true,
        audio = options.audio,
        onPlaced = options.onPlaced,
        onDemolished = options.onDemolished,
        lockedCheck = options.lockedCheck,
    }, Construction)
end

function Construction:setLockedCheck(fn)
    self.lockedCheck = fn
end

function Construction:setEconomy(economy)
    self.economy = economy or makeDefaultEconomy()
end

function Construction:setNavSurface(navSurface)
    self.navSurface = navSurface
end

function Construction:syncDerivedCaches()
    self.spatial:sync()
    if self.navSurface then
        self.navSurface:sync(self.spatial)
    end
end

local function findStructuresByPredicate(self, predFn)
    local world = self.world
    local structPool = world.pools.Structure
    local posPool = world.pools.Position
    local fpPool = world.pools.Footprint
    local out = {}
    for i = 0, structPool.count - 1 do
        local eid = structPool.denseToEid[i]
        if world:alive(eid) then
            local st = structPool.data[i]
            local def = Prefabs.getById(st.prefab_id)
            local pos = posPool:get(eid)
            local fp = fpPool:get(eid)
            if def and pos then
                local fw = fp ~= nil and fp.w or def.w or 1
                local fh = fp ~= nil and fp.h or def.h or 1
                if predFn(eid, st, def, pos.gx, pos.gy, fw, fh) then
                    out[#out + 1] = {
                        eid = eid,
                        st = st,
                        def = def,
                        gx = pos.gx,
                        gy = pos.gy,
                        w = fw,
                        h = fh,
                    }
                end
            end
        end
    end
    return out
end

---Determines current starter-building stage ("keep" -> "stockpile" -> "granary" -> "free").
function Construction:getStarterStage(faction)
    local fac = faction or self.faction
    local hasKeep = false
    local hasStockpile = false
    local hasGranary = false
    findStructuresByPredicate(self, function(_eid, st, def)
        if st.faction == fac then
            if def.keepTier and def.keepTier > 0 then
                hasKeep = true
            elseif def.storageKind == "stockpile" then
                hasStockpile = true
            elseif def.storageKind == "granary" then
                hasGranary = true
            end
        end
        return false
    end)
    if not hasKeep then return "keep" end
    if not hasStockpile then return "stockpile" end
    if not hasGranary then return "granary" end
    return "free"
end

---Evaluates every declarative placement predicate in src/data/prefabs.lua without mutating state.
---@param prefabOrId string|integer
---@param gx integer
---@param gy integer
---@param opts? table { faction, ignoreCost, allowUnbuildable }
---@return boolean ok, string|nil reason, table|nil ctx
function Construction:canPlace(prefabOrId, gx, gy, opts)
    local def = resolvePrefab(prefabOrId)
    if not def then
        return false, "Unknown building prefab"
    end
    local options = opts or {}
    if not def.buildable and not options.allowUnbuildable then
        return false, def.slug .. " is not directly buildable"
    end
    if self.lockedCheck and not options.allowUnbuildable and self.lockedCheck(def.slug) then
        return false, def.slug .. " is locked in this mission"
    end
    if type(gx) ~= "number" or type(gy) ~= "number" then
        return false, "Invalid tile coordinates"
    end
    local tx = floor(gx)
    local ty = floor(gy)
    local w = def.w or 1
    local h = def.h or 1
    local faction = options.faction or self.faction
    local placement = def.placement or {}

    -- Optional starter Keep -> Stockpile -> Granary flow gating
    if self.requireStarterFlow and not options.skipStarterFlow then
        local stage = self:getStarterStage(faction)
        if stage == "keep" and not (def.keepTier and def.keepTier > 0) then
            return false, "Place your Keep first"
        elseif stage == "stockpile" and def.storageKind ~= "stockpile" and not (def.keepTier and def.keepTier > 0) then
            return false, "Place your Stockpile next"
        elseif stage == "granary" and def.storageKind ~= "granary" and def.storageKind ~= "stockpile" and not (def.keepTier and def.keepTier > 0) then
            return false, "Place your Granary next"
        end
    end

    -- World bounds & optional edge margin (account for extended farm placementW/placementH)
    local pw = def.placementW or w
    local ph = def.placementH or h
    local margin = placement.edgeMargin and Construction.EDGE_MARGIN or 0
    if tx < margin or ty < margin or tx + pw > self.world.worldW - margin or ty + ph > self.world.worldH - margin then
        return false, placement.edgeMargin and "Too close to map edge" or "Out of map bounds"
    end

    -- Ensure derived spatial cache is current before querying overlaps
    self.spatial:sync()

    -- Keep tier upgrade check
    local upgradeKeepEid = 0
    if def.keepTier and def.keepTier > 0 then
        local keeps = findStructuresByPredicate(self, function(_eid, st, d)
            return st.faction == faction and d.keepTier ~= nil and d.keepTier > 0
        end)
        if #keeps > 0 then
            local existing = keeps[1]
            if def.keepTier <= (existing.def.keepTier or 0) then
                return false, "A keep of equal or higher tier already stands"
            end
            upgradeKeepEid = existing.eid
        end
    end

    -- requireBuilding predicate
    if placement.requireBuilding then
        local reqSlug = Prefabs.resolveSlug(placement.requireBuilding)
        local matches = findStructuresByPredicate(self, function(_eid, st, d)
            return st.faction == faction and d.slug == reqSlug
        end)
        if #matches == 0 then
            return false, "Requires " .. reqSlug
        end
    end

    -- requireNearBuilding predicate
    if placement.requireNearBuilding then
        local req = placement.requireNearBuilding
        local reqSlug = Prefabs.resolveSlug(req.prefab)
        local maxDist = req.radius or 25
        local foundNear = false
        findStructuresByPredicate(self, function(_eid, st, d, sx, sy, sw, sh)
            if not foundNear and st.faction == faction and d.slug == reqSlug then
                if rectsDistance(tx, ty, w, h, sx, sy, sw, sh) <= maxDist then
                    foundNear = true
                end
            end
            return false
        end)
        if not foundNear then
            return false, string.format("Must be within %d tiles of %s", maxDist, reqSlug)
        end
    end

    -- requireAdjacentIfExists predicate
    if placement.requireAdjacentIfExists then
        local adjSlug = Prefabs.resolveSlug(placement.requireAdjacentIfExists)
        local existing = findStructuresByPredicate(self, function(_eid, st, d)
            return st.faction == faction and d.slug == adjSlug
        end)
        if #existing > 0 then
            local touches = false
            for i = 1, #existing do
                local ex = existing[i]
                if rectsEdgeAdjacent(tx, ty, w, h, ex.gx, ex.gy, ex.w, ex.h) then
                    touches = true
                    break
                end
            end
            if not touches then
                return false, "Must be placed adjacent to existing " .. adjSlug
            end
        end
    end

    -- Terrain flatness / water / cliff check (skipped only when overlaying an existing host)
    local isOverlay = def.keepsHost == true
    local view = self.terrainView
    if not isOverlay then
        local baseElev = view:getElevation(tx, ty)
        for ay = ty, ty + h - 1 do
            for ax = tx, tx + w - 1 do
                local fpBits = view.footprint[ay * view.mapW + ax]
                if band(fpBits, BIT_WATER) ~= 0 then
                    return false, "Cannot build on water"
                end
                if band(fpBits, BIT_CLIFF_WALL) ~= 0 then
                    return false, "Cannot build on cliffs"
                end
                if band(fpBits, BIT_WALKABLE_SLOPE) ~= 0 then
                    return false, "Ground must be flat"
                end
                if abs(view:getElevation(ax, ay) - baseElev) > Construction.MAX_ELEV_DIFF then
                    return false, "Ground must be level"
                end
            end
        end
    end

    -- Deposit footprint requirement (exact w x h footprint)
    if placement.requireDeposit then
        local req = placement.requireDeposit
        local reqKindId = Prefabs.DEPOSIT_REGISTRY:requireId(req.kind)
        local depositPool = self.world.pools.Deposit
        local posPool = self.world.pools.Position
        local headEid = self.spatial.headEid
        local ww = self.world.worldW
        local matchedTiles = 0

        for ay = ty, ty + h - 1 do
            local rowOff = ay * ww
            for ax = tx, tx + w - 1 do
                local cur = headEid[rowOff + ax]
                local tileHas = false
                local guard = 0
                while cur ~= 0 and guard < 65536 do
                    guard = guard + 1
                    local pos = posPool:get(cur)
                    if not pos then break end
                    local nxt = pos.next_in_tile
                    if self.world:alive(cur) and pos.gx == ax and pos.gy == ay then
                        local dep = depositPool:get(cur)
                        if dep ~= nil and dep.kind == reqKindId then
                            tileHas = true
                            break
                        end
                    end
                    cur = nxt
                end
                if tileHas then
                    matchedTiles = matchedTiles + 1
                end
            end
        end

        local area = w * h
        if req.minTiles and matchedTiles < req.minTiles then
            return false, string.format("Requires %d+ %s deposit tile(s)", req.minTiles, req.kind)
        end
        if req.minCoverage and (matchedTiles / area) < (req.minCoverage - 1e-9) then
            return false, string.format("Requires %d%% %s deposit coverage", floor(req.minCoverage * 100 + 0.5), req.kind)
        end
    end

    -- Overlap / allowedObstacles / requireMinHeight / skipObstacleCheck
    local allowedSet = buildAllowedSet(placement)
    local world = self.world
    local headEid = self.spatial.headEid
    local posPool = world.pools.Position
    local structPool = world.pools.Structure
    local fpPool = world.pools.Footprint
    local fortPool = world.pools.Fortification
    local depositPool = world.pools.Deposit
    local ww = world.worldW

    local xScan0 = max(0, tx - Construction.MAX_FOOTPRINT_SPAN)
    local yScan0 = max(0, ty - Construction.MAX_FOOTPRINT_SPAN)
    local xScan1 = tx + w - 1
    local yScan1 = ty + h - 1

    local replaceMap = {}
    local hostEid = 0
    local hostPriority = -1
    local tileHasAllowedHost = isOverlay and {} or nil

    for ay = yScan0, yScan1 do
        local rowOff = ay * ww
        for ax = xScan0, xScan1 do
            local cur = headEid[rowOff + ax]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local pos = posPool:get(cur)
                if not pos then break end
                local nxt = pos.next_in_tile
                if world:alive(cur) and pos.gx == ax and pos.gy == ay then
                    local st = structPool:get(cur)
                    local fp = fpPool:get(cur)
                    local fw = fp ~= nil and fp.w or 1
                    local fh = fp ~= nil and fp.h or 1
                    if st ~= nil then
                        local edef = Prefabs.getById(st.prefab_id)
                        if edef ~= nil then
                            if fp == nil then
                                fw = edef.w or 1
                                fh = edef.h or 1
                            end
                            local overlaps = (ax < tx + w and ax + fw > tx and ay < ty + h and ay + fh > ty)
                            if overlaps and cur ~= upgradeKeepEid then
                                if allowedSet then
                                    if st.prefab_id == def.id then
                                        return false, "Already built here"
                                    end
                                    if allowedSet[edef.slug] then
                                        if isOverlay then
                                            local fort = fortPool:get(cur)
                                            local walkH = (fort ~= nil and fort.walk_height > 0)
                                                and fort.walk_height
                                                or (edef.walkHeight or 0)
                                            if placement.requireMinHeight and walkH < placement.requireMinHeight then
                                                return false, string.format("Host wall height must be >= %d", placement.requireMinHeight)
                                            end
                                            for py = max(ty, ay), min(ty + h - 1, ay + fh - 1) do
                                                for px = max(tx, ax), min(tx + w - 1, ax + fw - 1) do
                                                    tileHasAllowedHost[(py - ty) * w + (px - tx)] = true
                                                end
                                            end
                                            local pr = Construction.demolishPriority(edef)
                                            if pr > hostPriority then
                                                hostPriority = pr
                                                hostEid = cur
                                            end
                                        else
                                            replaceMap[cur] = true
                                        end
                                    else
                                        -- Allow stacking an attachment/overlay? Reject if same priority or incompatible.
                                        if not isOverlay then
                                            return false, "Blocked by " .. edef.slug
                                        end
                                        if edef.isWallAttachment and def.isWallAttachment then
                                            return false, "Tile already has an attachment"
                                        end
                                    end
                                elseif not placement.skipObstacleCheck then
                                    return false, "Blocked by " .. edef.slug
                                end
                            end
                        end
                    else
                        local dep = depositPool:get(cur)
                        if dep ~= nil and not isDepositWalkable(dep.kind) and not placement.skipObstacleCheck and not isOverlay then
                            local overlaps = (ax < tx + w and ax + fw > tx and ay < ty + h and ay + fh > ty)
                            if overlaps then
                                return false, "Blocked by rock formation"
                            end
                        end
                    end
                end
                cur = nxt
            end
        end
    end

    if isOverlay and allowedSet then
        for ly = 0, h - 1 do
            for lx = 0, w - 1 do
                if not tileHasAllowedHost[ly * w + lx] then
                    return false, "Must be placed on valid supporting structure"
                end
            end
        end
    end

    -- Cost affordability check
    if not options.ignoreCost and self.economy and self.economy.canAfford then
        if not self.economy.canAfford(def.cost, def) then
            return false, "Insufficient resources"
        end
    end

    local replaceEids = {}
    for eid in pairs(replaceMap) do
        replaceEids[#replaceEids + 1] = eid
    end
    table.sort(replaceEids)

    return true, nil, {
        def = def,
        gx = tx,
        gy = ty,
        w = w,
        h = h,
        faction = faction,
        isOverlay = isOverlay,
        hostEid = hostEid,
        upgradeKeepEid = upgradeKeepEid,
        replaceEids = replaceEids,
    }
end

local function destroyAttachmentsOf(self, hostEid, removedOut)
    local world = self.world
    local attPool = world.pools.WallAttachment
    local structPool = world.pools.Structure
    local posPool = world.pools.Position
    local fpPool = world.pools.Footprint
    local toDestroy = {}

    for i = 0, attPool.count - 1 do
        local eid = attPool.denseToEid[i]
        if world:alive(eid) and attPool.data[i].host_eid == hostEid then
            toDestroy[eid] = true
        end
    end
    for i = 0, structPool.count - 1 do
        local eid = structPool.denseToEid[i]
        if world:alive(eid) and structPool.data[i].parent_eid == hostEid then
            toDestroy[eid] = true
        end
    end

    for eid in pairs(toDestroy) do
        local pos = posPool:get(eid)
        local fp = fpPool:get(eid)
        if pos then
            local fw = fp ~= nil and fp.w or 1
            local fh = fp ~= nil and fp.h or 1
            world:markRectDirty(pos.gx, pos.gy, fw, fh)
        end
        self.spatial:unlinkEntity(eid)
        world:destroy(eid)
        if removedOut then
            removedOut[#removedOut + 1] = eid
        end
    end
end

local function destroyStructureEntity(self, eid)
    local world = self.world
    if not world:alive(eid) then
        return {}
    end
    local removed = {}
    destroyAttachmentsOf(self, eid, removed)
    local pos = world.pools.Position:get(eid)
    local fp = world.pools.Footprint:get(eid)
    local st = world.pools.Structure:get(eid)
    if pos then
        local def = st and Prefabs.getById(st.prefab_id) or nil
        local fw = fp ~= nil and fp.w or (def and def.w or 1)
        local fh = fp ~= nil and fp.h or (def and def.h or 1)
        world:markRectDirty(pos.gx, pos.gy, fw, fh)
    end
    self.spatial:unlinkEntity(eid)
    world:destroy(eid)
    removed[#removed + 1] = eid
    return removed
end

local function clearFloraInFootprint(self, tx, ty, w, h)
    local world = self.world
    local headEid = self.spatial.headEid
    local posPool = world.pools.Position
    local floraPool = world.pools.Flora
    local ww = world.worldW
    local toClear = {}

    for ay = ty, ty + h - 1 do
        local rowOff = ay * ww
        for ax = tx, tx + w - 1 do
            local cur = headEid[rowOff + ax]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local pos = posPool:get(cur)
                if not pos then break end
                local nxt = pos.next_in_tile
                if world:alive(cur) and pos.gx == ax and pos.gy == ay and floraPool:has(cur) then
                    toClear[#toClear + 1] = cur
                end
                cur = nxt
            end
        end
    end

    for i = 1, #toClear do
        local eid = toClear[i]
        self.spatial:unlinkEntity(eid)
        world:destroy(eid)
    end
end

---Places a structure or attachment entity into the ECS world.
---@param prefabOrId string|integer
---@param gx integer
---@param gy integer
---@param opts? table { faction, ignoreCost, allowUnbuildable, skipStarterFlow }
---@return integer eid, string|nil err, table|nil ctx
function Construction:place(prefabOrId, gx, gy, opts)
    local ok, reason, ctx = self:canPlace(prefabOrId, gx, gy, opts)
    if not ok then
        return 0, reason, nil
    end
    local options = opts or {}
    local def = ctx.def
    local tx, ty = ctx.gx, ctx.gy
    local w, h = ctx.w, ctx.h

    if not options.ignoreCost and self.economy and self.economy.spend then
        if self.economy.spend(def.cost, def) == false then
            return 0, "Insufficient resources", nil
        end
    end

    if not ctx.isOverlay then
        clearFloraInFootprint(self, tx, ty, w, h)
        for i = 1, #ctx.replaceEids do
            destroyStructureEntity(self, ctx.replaceEids[i])
        end
        if ctx.upgradeKeepEid ~= 0 then
            destroyStructureEntity(self, ctx.upgradeKeepEid)
        end
    end

    local world = self.world
    local eid = world:create()
    local elev = self.terrainView:getElevation(tx, ty)
    local elevPx = floor(elev * CLIFF_HEIGHT_PX + 0.5)

    local pos = world:add("Position", eid)
    pos.gx = tx
    pos.gy = ty
    pos.fx = tx * FX_ONE + 512
    pos.fy = ty * FX_ONE + 512
    pos.elev_px = elevPx
    pos.layer = 0
    pos.dir = 0
    pos.next_in_tile = 0

    local fp = world:add("Footprint", eid)
    fp.w = w
    fp.h = h
    fp.kind = def.categoryId
    fp.material = def.materialId

    local st = world:add("Structure", eid)
    st.prefab_id = def.id
    st.faction = ctx.faction
    st.flags = 0
    st.last_blessed_tick = 0
    st.parent_eid = ctx.hostEid
    st.variant_id = 0
    st.sleeping = 0
    st.tier = def.keepTier or 0
    st.pad = 0

    local hp = world:add("Health", eid)
    hp.hp = def.hp or 100
    hp.max_hp = def.hp or 100
    hp.armor = def.armor or 0
    hp.faction = ctx.faction
    hp.damage_state = 0

    local vis = world:add("Visual", eid)
    local qid, vflags = resolveStructureVisual(self.quads, def)
    vis.quad_id = qid
    vis.anim_id = (def.slug == "Campfire") and Kinematics.ANIM_CAMPFIRE or 0
    vis.frame = 0
    vis.timer_ticks = 0
    vis.palette = 0
    vis.flags = vflags

    if def.isRampart or def.isGate or def.isDrawbridge or def.isMoat or def.isTrap then
        local fort = world:add("Fortification", eid)
        fort.prefab_id = def.id
        fort.walk_height = def.walkHeight or 0
        fort.entry_height = def.entryHeight or 0
        fort.overpass_height = def.overpassHeight or 0
        fort.gate_mode = 0
        fort.gate_open = (def.isDrawbridge or def.isGate) and 1 or 0
        local innerDir = 0
        if def.isGate then
            local isEast = (def.gateDir ~= "south")
            local keeps = findStructuresByPredicate(self, function(_e, s, d)
                return s.faction == ctx.faction and d.keepTier ~= nil and d.keepTier > 0
            end)
            if #keeps > 0 then
                local kp = keeps[1]
                local kcx = kp.gx + kp.w * 0.5
                local kcy = kp.gy + kp.h * 0.5
                if isEast then
                    innerDir = (kcx <= tx + w * 0.5) and FfiDefs.INNER_DIR_EAST_MIN or FfiDefs.INNER_DIR_EAST_MAX
                else
                    innerDir = (kcy <= ty + h * 0.5) and FfiDefs.INNER_DIR_SOUTH_MIN or FfiDefs.INNER_DIR_SOUTH_MAX
                end
            else
                innerDir = isEast and FfiDefs.INNER_DIR_EAST_MIN or FfiDefs.INNER_DIR_SOUTH_MIN
            end
        elseif def.gateDir == "east" then
            innerDir = FfiDefs.INNER_DIR_EAST_MIN
        elseif def.gateDir == "south" then
            innerDir = FfiDefs.INNER_DIR_SOUTH_MIN
        end
        fort.inner_dir = innerDir
        fort.owner_faction = ctx.faction
        fort.capture_ticks = 0
        fort.cooldown_ticks = 0
        fort.charges = (def.params and def.params.charges) or 0
        fort.flags = 0
        fort.linked_eid = def.isDrawbridge and 0 or ctx.hostEid
    end

    if def.isWallAttachment then
        local att = world:add("WallAttachment", eid)
        att.host_eid = ctx.hostEid
        att.kind = def.id
        att.charges = (def.params and def.params.charges) or 0
        att.timer_ticks = 0
        att.push_ticks = 0
        att.active = 1
        att.flags = 0
        att.host_gx = tx
        att.host_gy = ty
    end

    if def.storageKind then
        local pad = world:add("StoragePad", eid)
        pad.pad_kind = Variants.PAD_KIND_REGISTRY:requireId(def.storageKind)
        pad.slot_cap = FfiDefs.STORAGE_PAD_MAX_SLOTS
        pad.flags = 0
    end

    self.spatial:linkEntity(eid)
    world:markRectDirty(tx, ty, w, h)
    self:syncDerivedCaches()
    if self.audio then
        local cue = (def.material == "stone") and "stckstone1" or "woodhit_01"
        self.audio:playFx(cue)
    end
    if self.onPlaced then
        self.onPlaced(eid, def, tx, ty, ctx.faction)
    end
    return eid, nil, ctx
end

---Pure Bresenham integer line generator for WallDragTool previews and line placement.
function Construction.previewLine(x0, y0, x1, y1)
    local ix0, iy0 = floor(x0), floor(y0)
    local ix1, iy1 = floor(x1), floor(y1)
    local pts = {}
    local dx = abs(ix1 - ix0)
    local dy = abs(iy1 - iy0)
    local sx = ix0 < ix1 and 1 or -1
    local sy = iy0 < iy1 and 1 or -1
    local err = dx - dy
    local cx, cy = ix0, iy0
    local guard = 0
    while guard < 4096 do
        guard = guard + 1
        pts[#pts + 1] = { gx = cx, gy = cy }
        if cx == ix1 and cy == iy1 then
            break
        end
        local e2 = err * 2
        if e2 > -dy then
            err = err - dy
            cx = cx + sx
        end
        if e2 < dx then
            err = err + dx
            cy = cy + sy
        end
    end
    return pts
end

---Places linear draggable prefabs along a Bresenham line from (x0,y0) to (x1,y1).
function Construction:placeLine(prefabOrId, x0, y0, x1, y1, opts)
    local pts = Construction.previewLine(x0, y0, x1, y1)
    local placed = {}
    local failed = {}
    for i = 1, #pts do
        local p = pts[i]
        local eid, err = self:place(prefabOrId, p.gx, p.gy, opts)
        if eid ~= 0 then
            placed[#placed + 1] = { eid = eid, gx = p.gx, gy = p.gy }
        else
            failed[#failed + 1] = { gx = p.gx, gy = p.gy, reason = err }
        end
    end
    return {
        placed = placed,
        failed = failed,
        count = #placed,
        points = pts,
    }
end

---Finds the highest-priority structure/attachment covering (gx, gy) (attachment-first).
---@param gx integer
---@param gy integer
---@return integer eid, table|nil def, integer gx, integer gy, integer w, integer h
function Construction:getEntityAt(gx, gy)
    local tx, ty = floor(gx), floor(gy)
    if tx < 0 or ty < 0 or tx >= self.world.worldW or ty >= self.world.worldH then
        return 0, nil, 0, 0, 0, 0
    end
    self.spatial:sync()

    local world = self.world
    local headEid = self.spatial.headEid
    local posPool = world.pools.Position
    local structPool = world.pools.Structure
    local fpPool = world.pools.Footprint
    local ww = world.worldW

    local bestEid = 0
    local bestDef = nil
    local bestPr = -1
    local bestX, bestY, bestW, bestH = 0, 0, 0, 0

    local x0 = max(0, tx - Construction.MAX_FOOTPRINT_SPAN)
    local y0 = max(0, ty - Construction.MAX_FOOTPRINT_SPAN)
    for ay = y0, ty do
        local rowOff = ay * ww
        for ax = x0, tx do
            local cur = headEid[rowOff + ax]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local pos = posPool:get(cur)
                if not pos then break end
                local nxt = pos.next_in_tile
                if world:alive(cur) and pos.gx == ax and pos.gy == ay then
                    local st = structPool:get(cur)
                    if st ~= nil then
                        local def = Prefabs.getById(st.prefab_id)
                        if def ~= nil then
                            local fp = fpPool:get(cur)
                            local fw = fp ~= nil and fp.w or def.w or 1
                            local fh = fp ~= nil and fp.h or def.h or 1
                            if rectContainsTile(ax, ay, fw, fh, tx, ty) then
                                local pr = Construction.demolishPriority(def)
                                if pr > bestPr or (pr == bestPr and cur > bestEid) then
                                    bestPr = pr
                                    bestEid = cur
                                    bestDef = def
                                    bestX, bestY, bestW, bestH = ax, ay, fw, fh
                                end
                            end
                        end
                    end
                end
                cur = nxt
            end
        end
    end

    return bestEid, bestDef, bestX, bestY, bestW, bestH
end

---Demolishes the topmost structure/attachment at (gx, gy), leaving hosts/moats intact.
---@param gx integer
---@param gy integer
---@param opts? table { force, skipRefund }
---@return boolean ok, string|nil err, table|nil info
function Construction:demolishAt(gx, gy, opts)
    local options = opts or {}
    local eid, def, ax, ay, fw, fh = self:getEntityAt(gx, gy)
    if eid == 0 or not def then
        return false, "Nothing to demolish here", nil
    end
    if not def.destructible and not options.force then
        return false, def.slug .. " cannot be demolished", nil
    end
    local cascaded = destroyStructureEntity(self, eid)
    if not options.skipRefund and def.refundable and self.economy and self.economy.refund then
        self.economy.refund(def.cost, def, ax, ay)
    end
    self:syncDerivedCaches()
    return true, nil, {
        eid = eid,
        def = def,
        gx = ax,
        gy = ay,
        w = fw,
        h = fh,
        cascaded = cascaded,
    }
end

return Construction
