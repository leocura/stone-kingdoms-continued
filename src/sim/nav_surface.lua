-- DerivedNavSystem: pure dirty-tile two-layer navigation cache over authoritative ECS components.
-- Zero imperative revert/undo hooks: re-evaluates SK_NavCell from TerrainChunkView + surviving
-- Structure / Fortification / WallAttachment / Flora / Deposit entities on each dirty tile.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Config = require("src.terrain.TerrainConfig")
local Prefabs = require("src.data.prefabs")

local band = bit.band
local bor = bit.bor
local floor = math.floor
local abs = math.abs
local max = math.max
local min = math.min

local ACCESS_WALKABLE = FfiDefs.ACCESS_WALKABLE
local ACCESS_CLIMB_BRIDGE = FfiDefs.ACCESS_CLIMB_BRIDGE
local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY
local ACCESS_OVERPASS = FfiDefs.ACCESS_OVERPASS
local ACCESS_MOAT = FfiDefs.ACCESS_MOAT
local ACCESS_WATER = FfiDefs.ACCESS_WATER
local ACCESS_BLOCKED_TEMP = FfiDefs.ACCESS_BLOCKED_TEMP

local BIT_WATER = Config.BIT_WATER
local BIT_CLIFF_WALL = Config.BIT_CLIFF_WALL
local CLIFF_HEIGHT_PX = Config.CLIFF_HEIGHT_PX

local NavSurface = {}
NavSurface.__index = NavSurface

-- Fortification gate modes & flags shared with Phase 7 FortificationSystem
NavSurface.GATE_MODE_AUTO = 0
NavSurface.GATE_MODE_LOCKED_OPEN = 1
NavSurface.GATE_MODE_LOCKED_CLOSED = 2

NavSurface.FORT_FLAG_CLIMB_BRIDGE = FfiDefs.FORT_FLAG_CLIMB_BRIDGE
NavSurface.FORT_FLAG_NON_BLOCKING = FfiDefs.FORT_FLAG_NON_BLOCKING

-- Height step thresholds (exact alignment with prefabs.lua: Wood stairs=18, Stone stairs=24, Wood wall=36, Stone wall=48)
NavSurface.MAX_GROUND_STEP = 16
NavSurface.MAX_CLIMB_STEP = 24
NavSurface.MAX_BRIDGE_STEP = 64

-- Maximum multi-tile structure footprint span in prefabs.lua (Cathedral = 13x13 => span 12)
NavSurface.MAX_FOOTPRINT_SPAN = 12

-- Cache prefab IDs once at module load for branch-fast checks without string lookups
local LADDER_PREFAB_ID = Prefabs.REGISTRY:requireId("SiegeLadder")
local SHRUB_SPECIES_ID = Prefabs.FLORA_REGISTRY:requireId("Shrub")

local function gateTileRole(def, fort, lx, ly, w, h)
    local isEast, isMin
    local d = fort ~= nil and fort.inner_dir or 0
    if d == FfiDefs.INNER_DIR_EAST_MIN then
        isEast, isMin = true, true
    elseif d == FfiDefs.INNER_DIR_EAST_MAX then
        isEast, isMin = true, false
    elseif d == FfiDefs.INNER_DIR_SOUTH_MIN then
        isEast, isMin = false, true
    elseif d == FfiDefs.INNER_DIR_SOUTH_MAX then
        isEast, isMin = false, false
    elseif def.gateDir == "east" then
        isEast, isMin = true, true
    elseif def.gateDir == "south" then
        isEast, isMin = false, true
    else
        isEast, isMin = true, true
    end
    if isEast then
        local mid = floor(h * 0.5)
        local half = (h >= 5) and 1 or 0
        if ly >= mid - half and ly <= mid + half then
            if lx >= 1 and lx <= w - 2 then
                return "interior_arch"
            end
            return "road_end"
        end
        if (isMin and lx == 0) or (not isMin and lx == w - 1) then
            return "inner_flank_end"
        end
        return "flank"
    else
        local mid = floor(w * 0.5)
        local half = (w >= 5) and 1 or 0
        if lx >= mid - half and lx <= mid + half then
            if ly >= 1 and ly <= h - 2 then
                return "interior_arch"
            end
            return "road_end"
        end
        if (isMin and ly == 0) or (not isMin and ly == h - 1) then
            return "inner_flank_end"
        end
        return "flank"
    end
end

NavSurface.gateTileRole = gateTileRole

local function isDepositWalkable(kindId)
    local slug = Prefabs.DEPOSIT_REGISTRY:slug(kindId)
    local def = slug and Prefabs.DEPOSIT_DEFS[slug]
    return def == nil or def.walkable == true
end

local function evaluateTile(self, gx, gy, spatial, posPool, structPool, fpPool, fortPool, attachPool, floraPool, depositPool)
    local view = self.terrainView
    local ww = self.worldW
    local tidx = gy * ww + gx
    local cell = self.cells[tidx]

    local baseElev = view:getElevation(gx, gy)
    local baseElevPx = floor(baseElev * CLIFF_HEIGHT_PX + 0.5)
    if baseElevPx < 0 then
        baseElevPx = 0
    elseif baseElevPx > 65535 then
        baseElevPx = 65535
    end

    local fpBits = view.footprint[tidx]
    local hasWater = band(fpBits, BIT_WATER) ~= 0
    local hasCliff = band(fpBits, BIT_CLIFF_WALL) ~= 0

    local hasMoat = false
    local hasLoweredDrawbridge = false
    local hasRaisedDrawbridge = false
    local hasGroundBlock = false
    local hasRampart = false
    local maxRampartH = 0
    local hasClimbBridge = false
    local climbBridgeH = 0
    local hasGate = false
    local gateRole = nil
    local gateArchWalkable = false
    local gateArchAutoFlags = 0
    local gateArchH = baseElevPx
    local gateOverpassH = 0
    local gateFlankH = baseElevPx
    local gateEntryH = baseElevPx

    local world = self.world
    local headEid = spatial.headEid
    local xStart = max(0, gx - NavSurface.MAX_FOOTPRINT_SPAN)
    local yStart = max(0, gy - NavSurface.MAX_FOOTPRINT_SPAN)

    for ay = yStart, gy do
        local rowOff = ay * ww
        for ax = xStart, gx do
            local cur = headEid[rowOff + ax]
            local guard = 0
            while cur ~= 0 and guard < 65536 do
                guard = guard + 1
                local pos = posPool:get(cur)
                if not pos then
                    break
                end
                local nxt = pos.next_in_tile
                if world:alive(cur) and pos.gx == ax and pos.gy == ay then
                    local st = structPool:get(cur)
                    local fp = fpPool:get(cur)
                    local fw = fp ~= nil and fp.w or 1
                    local fh = fp ~= nil and fp.h or 1
                    if st ~= nil then
                        local def = Prefabs.getById(st.prefab_id)
                        if def ~= nil then
                            if fp == nil then
                                fw = def.w or 1
                                fh = def.h or 1
                            end
                            if gx < ax + fw and gy < ay + fh then
                                local fort = fortPool:get(cur)
                                if fort ~= nil and band(fort.flags, NavSurface.FORT_FLAG_CLIMB_BRIDGE) ~= 0 then
                                    hasClimbBridge = true
                                    local bh = fort.walk_height > 0 and fort.walk_height or 24
                                    if bh > climbBridgeH then climbBridgeH = bh end
                                end
                                if def.isMoat then
                                    hasMoat = true
                                elseif def.isDrawbridge then
                                    local mode = fort ~= nil and fort.gate_mode or NavSurface.GATE_MODE_AUTO
                                    local isOpen = (fort == nil) or (fort.gate_open ~= 0)
                                    local owner = fort ~= nil and fort.owner_faction or st.faction
                                    if mode == NavSurface.GATE_MODE_LOCKED_OPEN or isOpen then
                                        hasLoweredDrawbridge = true
                                        if mode == NavSurface.GATE_MODE_AUTO
                                            and fort ~= nil
                                            and fort.linked_eid ~= 0
                                            and band(fort.flags, FfiDefs.FORT_FLAG_CAPTURED) == 0 then
                                            if owner >= 2 then
                                                gateArchAutoFlags = bor(gateArchAutoFlags, ACCESS_AUTO_GATE_ENEMY)
                                            else
                                                gateArchAutoFlags = bor(gateArchAutoFlags, ACCESS_AUTO_GATE_PLAYER)
                                            end
                                        end
                                    else
                                        hasRaisedDrawbridge = true
                                    end
                                elseif def.isGate then
                                    hasGate = true
                                    local overH = (fort ~= nil and fort.overpass_height > 0)
                                        and fort.overpass_height
                                        or (def.overpassHeight or def.walkHeight or 48)
                                    local flankWalk = (fort ~= nil and fort.walk_height > 0)
                                        and fort.walk_height
                                        or (def.walkHeight or overH)
                                    local flankEntry = (fort ~= nil and fort.entry_height > 0)
                                        and fort.entry_height
                                        or (def.entryHeight or floor(flankWalk * 0.5))
                                    local role = gateTileRole(def, fort, gx - ax, gy - ay, fw, fh)
                                    gateRole = role
                                    if role == "interior_arch" then
                                        local h1 = baseElevPx + overH
                                        if h1 > gateOverpassH then
                                            gateOverpassH = h1
                                        end
                                        local mode = fort ~= nil and fort.gate_mode or NavSurface.GATE_MODE_AUTO
                                        local isOpen = fort ~= nil and fort.gate_open ~= 0
                                        local owner = fort ~= nil and fort.owner_faction or st.faction
                                        local captured = fort ~= nil and band(fort.flags, FfiDefs.FORT_FLAG_CAPTURED) ~= 0
                                        if captured or mode == NavSurface.GATE_MODE_LOCKED_OPEN then
                                            gateArchWalkable = true
                                            gateArchAutoFlags = 0
                                        elseif mode == NavSurface.GATE_MODE_LOCKED_CLOSED then
                                            -- Locked closed blocks layer 0 for everyone; layer 1 overpass stays open.
                                            gateArchWalkable = false
                                            gateArchAutoFlags = 0
                                        else
                                            -- Smart auto gate: open allows friendly passage while closed blocks enemies;
                                            -- owners retain ACCESS_AUTO_GATE_* so retreating troops path smoothly.
                                            if isOpen then
                                                gateArchWalkable = false
                                            end
                                            if owner >= 2 then
                                                gateArchAutoFlags = bor(gateArchAutoFlags, ACCESS_AUTO_GATE_ENEMY)
                                            else
                                                gateArchAutoFlags = bor(gateArchAutoFlags, ACCESS_AUTO_GATE_PLAYER)
                                            end
                                        end
                                        gateArchH = baseElevPx
                                    elseif role == "road_end" then
                                        gateArchH = baseElevPx
                                    elseif role == "inner_flank_end" then
                                        if baseElevPx + flankEntry > gateEntryH then
                                            gateEntryH = baseElevPx + flankEntry
                                        end
                                    else
                                        if baseElevPx + flankWalk > gateFlankH then
                                            gateFlankH = baseElevPx + flankWalk
                                        end
                                    end
                                elseif def.isRampart then
                                    hasRampart = true
                                    local wh = (fort ~= nil and fort.walk_height > 0)
                                        and fort.walk_height
                                        or (def.walkHeight or 0)
                                    local h0 = baseElevPx + wh
                                    if h0 > maxRampartH then
                                        maxRampartH = h0
                                    end
                                elseif def.isTrap or def.isWallAttachment or def.slug == "Crenellation" or def.slug == "Campfire" then
                                    if def.slug == "SiegeLadder" then
                                        local att = attachPool:get(cur)
                                        if att == nil or att.active ~= 0 then
                                            hasClimbBridge = true
                                            local bh = (att ~= nil and att.charges > 0 and att.charges <= 36) and att.charges or 24
                                            if bh > climbBridgeH then climbBridgeH = bh end
                                        end
                                    end
                                elseif def.slug == "SmallPond" or def.slug == "LargePond" then
                                    hasGroundBlock = true
                                elseif (def.height or 0) > 0 and not (fort ~= nil and band(fort.flags, NavSurface.FORT_FLAG_NON_BLOCKING) ~= 0) then
                                    hasGroundBlock = true
                                end
                            end
                        end
                    else
                        -- Non-structure footprint entities (e.g. multi-tile rock boulders, climb-bridge siege towers, ladders)
                        if gx < ax + fw and gy < ay + fh then
                            local att = attachPool:get(cur)
                            if att ~= nil and att.active ~= 0 and att.kind == LADDER_PREFAB_ID then
                                hasClimbBridge = true
                                local bh = (att.charges > 0 and att.charges <= 36) and att.charges or 24
                                if bh > climbBridgeH then climbBridgeH = bh end
                            end
                            local fort = fortPool:get(cur)
                            if fort ~= nil and band(fort.flags, NavSurface.FORT_FLAG_CLIMB_BRIDGE) ~= 0 then
                                hasClimbBridge = true
                                local bh = fort.walk_height > 0 and fort.walk_height or 24
                                if bh > climbBridgeH then climbBridgeH = bh end
                            end
                            local fl = floraPool:get(cur)
                            if fl ~= nil and fl.species ~= SHRUB_SPECIES_ID and fl.stage ~= 0 then
                                hasGroundBlock = true
                            end
                            local dep = depositPool:get(cur)
                            if dep ~= nil and not isDepositWalkable(dep.kind) then
                                hasGroundBlock = true
                            end
                        end
                    end
                end
                cur = nxt
            end
        end
    end

    -- Resolve authoritative entity stack into 2-layer SK_NavCell (purely derived, zero undo state).
    local walkable0, height0
    local access = 0
    local overpassH1 = 0

    if hasGate then
        if gateRole == "interior_arch" then
            overpassH1 = gateOverpassH > 65535 and 65535 or gateOverpassH
            access = bor(access, ACCESS_OVERPASS)
            height0 = gateArchH
            if gateArchWalkable then
                walkable0 = 1
                access = bor(access, ACCESS_WALKABLE)
            elseif gateArchAutoFlags ~= 0 then
                walkable0 = 0
                access = bor(access, gateArchAutoFlags)
            else
                walkable0 = 0
            end
        elseif gateRole == "road_end" then
            walkable0 = 1
            access = bor(access, ACCESS_WALKABLE)
            height0 = gateArchH
        elseif gateRole == "inner_flank_end" then
            walkable0 = 1
            access = bor(access, ACCESS_WALKABLE)
            height0 = gateEntryH > 65535 and 65535 or gateEntryH
        else
            walkable0 = 1
            access = bor(access, ACCESS_WALKABLE)
            height0 = gateFlankH > 65535 and 65535 or gateFlankH
        end
    elseif hasRampart then
        walkable0 = 1
        access = bor(access, ACCESS_WALKABLE)
        height0 = maxRampartH > 65535 and 65535 or maxRampartH
    elseif hasLoweredDrawbridge then
        -- Lowered drawbridge overrides underlying moat/water entities cleanly.
        height0 = baseElevPx
        if gateArchAutoFlags ~= 0 then
            -- Auto lowered drawbridge allows owner traffic while blocking enemies from pathing through.
            walkable0 = 0
            access = bor(access, gateArchAutoFlags)
        else
            walkable0 = 1
            access = bor(access, ACCESS_WALKABLE)
        end
    elseif hasMoat or hasRaisedDrawbridge then
        walkable0 = 0
        access = bor(access, ACCESS_MOAT)
        height0 = baseElevPx
    elseif hasWater then
        walkable0 = 0
        access = bor(access, ACCESS_WATER)
        height0 = 0
    elseif hasCliff or hasGroundBlock then
        walkable0 = 0
        height0 = baseElevPx
    else
        walkable0 = 1
        access = bor(access, ACCESS_WALKABLE)
        height0 = baseElevPx
    end

    if hasClimbBridge then
        access = bor(access, ACCESS_CLIMB_BRIDGE)
        if not hasRampart and not hasGate and climbBridgeH > 0 then
            local bh = baseElevPx + climbBridgeH
            if bh > height0 then
                height0 = bh > 65535 and 65535 or bh
            end
        end
    end

    local changed = (cell.walkable0 ~= walkable0)
        or (cell.access_flags ~= access)
        or (cell.height0 ~= height0)
        or (cell.overpass_height1 ~= overpassH1)

    if changed then
        cell.walkable0 = walkable0
        cell.access_flags = access
        cell.height0 = height0
        cell.overpass_height1 = overpassH1
        self.version = self.version + 1
    end
    return changed
end

---@param world table FFI ECS World
---@param terrainView table TerrainChunkView
---@return table
function NavSurface.new(world, terrainView)
    if not world then
        error("NavSurface.new requires a World instance", 2)
    end
    if not terrainView then
        error("NavSurface.new requires a TerrainChunkView instance", 2)
    end
    local totalTiles = world.worldW * world.worldH
    local cells = ffi.new("SK_NavCell[?]", totalTiles)
    local self = setmetatable({
        world = world,
        terrainView = terrainView,
        worldW = world.worldW,
        worldH = world.worldH,
        totalTiles = totalTiles,
        cells = cells,
        cellsU8 = ffi.cast("uint8_t*", cells),
        cellsU16 = ffi.cast("uint16_t*", cells),
        version = 1,
        rebuiltTiles = 0,
    }, NavSurface)
    return self
end

function NavSurface:inBounds(gx, gy)
    return gx >= 0 and gy >= 0 and gx < self.worldW and gy < self.worldH
end

function NavSurface:getCell(gx, gy)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return nil
    end
    return self.cells[gy * self.worldW + gx]
end

function NavSurface:getHeight(gx, gy, layer)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return 0
    end
    local c = self.cells[gy * self.worldW + gx]
    if layer == 1 then
        return c.overpass_height1
    end
    return c.height0
end

function NavSurface:isWalkable(gx, gy, layer, factionAccessMask)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return false
    end
    local c = self.cells[gy * self.worldW + gx]
    local af = c.access_flags
    if band(af, ACCESS_BLOCKED_TEMP) ~= 0 then
        return false
    end
    if layer == 1 then
        return band(af, ACCESS_OVERPASS) ~= 0
    end
    if c.walkable0 ~= 0 then
        return true
    end
    return factionAccessMask ~= nil and factionAccessMask ~= 0 and band(af, factionAccessMask) ~= 0
end

-- Zero-boxing scalar accessors over contiguous 6-byte SK_NavCell array:
--   offset 0: walkable0 (u8), offset 1: access_flags (u8),
--   offset 2: height0 (u16),  offset 4: overpass_height1 (u16)
local function canStepSingle(u8, u16, fIdx, fl, tIdx, tl, canClimb, factionMask)
    local f6 = fIdx * 6
    local t6 = tIdx * 6
    local fromAf = u8[f6 + 1]
    local toAf = u8[t6 + 1]
    if band(toAf, ACCESS_BLOCKED_TEMP) ~= 0 then
        return false
    end

    local t3 = tIdx * 3
    local toH
    if tl == 1 then
        if not canClimb or band(toAf, ACCESS_OVERPASS) == 0 then
            return false
        end
        toH = u16[t3 + 2]
    else
        if u8[t6] == 0 then
            if not factionMask or factionMask == 0 or band(toAf, factionMask) == 0 then
                return false
            end
        end
        toH = u16[t3 + 1]
    end

    local f3 = fIdx * 3
    local fromH = (fl == 1) and u16[f3 + 2] or u16[f3 + 1]
    local dh = abs(toH - fromH)
    if dh > 0 then
        if not canClimb then
            if dh > NavSurface.MAX_GROUND_STEP then
                return false
            end
        elseif dh > NavSurface.MAX_CLIMB_STEP then
            local hasBridge = band(fromAf, ACCESS_CLIMB_BRIDGE) ~= 0
                or band(toAf, ACCESS_CLIMB_BRIDGE) ~= 0
            if not hasBridge or dh > NavSurface.MAX_BRIDGE_STEP then
                return false
            end
        end
    end
    return true, toH
end

---Returns whether a unit with profile (canClimb, factionMask) can step from (fx,fy,fl) to adjacent (tx,ty,tl).
---@param fx integer
---@param fy integer
---@param fl integer Source layer (0 or 1)
---@param tx integer
---@param ty integer
---@param tl integer Target layer (0 or 1)
---@param canClimb boolean
---@param factionMask integer ACCESS_AUTO_GATE_PLAYER / ACCESS_AUTO_GATE_ENEMY / 0
---@return boolean
function NavSurface:canStep(fx, fy, fl, tx, ty, tl, canClimb, factionMask)
    local ww, wh = self.worldW, self.worldH
    if fx < 0 or fy < 0 or fx >= ww or fy >= wh then return false end
    if tx < 0 or ty < 0 or tx >= ww or ty >= wh then return false end

    local u8 = self.cellsU8
    local u16 = self.cellsU16
    local fIdx = fy * ww + fx
    local tIdx = ty * ww + tx
    local ok, toH = canStepSingle(u8, u16, fIdx, fl, tIdx, tl, canClimb, factionMask)
    if not ok then
        return false
    end

    -- Prevent diagonal corner-cutting through blocking tiles/walls/locked gates.
    if tx ~= fx and ty ~= fy then
        local idxX = fy * ww + tx
        local idxY = ty * ww + fx
        local okX = canStepSingle(u8, u16, fIdx, fl, idxX, fl, canClimb, factionMask)
        local okY = canStepSingle(u8, u16, fIdx, fl, idxY, fl, canClimb, factionMask)
        if not okX or not okY then
            -- On overpass transitions, also allow crossing if both orthogonal neighbors hold the target layer.
            if fl ~= tl then
                local maxStep = canClimb and NavSurface.MAX_CLIMB_STEP or NavSurface.MAX_GROUND_STEP
                local x6, y6 = idxX * 6, idxY * 6
                local x3, y3 = idxX * 3, idxY * 3
                local xAf, yAf = u8[x6 + 1], u8[y6 + 1]
                local xH = (tl == 1) and u16[x3 + 2] or u16[x3 + 1]
                local yH = (tl == 1) and u16[y3 + 2] or u16[y3 + 1]
                local xOk = band(xAf, ACCESS_BLOCKED_TEMP) == 0
                    and ((tl == 1 and band(xAf, ACCESS_OVERPASS) ~= 0)
                        or (tl == 0 and (u8[x6] ~= 0 or (factionMask and factionMask ~= 0 and band(xAf, factionMask) ~= 0))))
                    and abs(xH - toH) <= maxStep
                local yOk = band(yAf, ACCESS_BLOCKED_TEMP) == 0
                    and ((tl == 1 and band(yAf, ACCESS_OVERPASS) ~= 0)
                        or (tl == 0 and (u8[y6] ~= 0 or (factionMask and factionMask ~= 0 and band(yAf, factionMask) ~= 0))))
                    and abs(yH - toH) <= maxStep
                if not xOk or not yOk then
                    return false
                end
            else
                return false
            end
        end
    end

    return true
end

function NavSurface:rebuildTile(gx, gy, spatial)
    if gx < 0 or gy < 0 or gx >= self.worldW or gy >= self.worldH then
        return false
    end
    local world = self.world
    local changed = evaluateTile(
        self, gx, gy, spatial,
        world.pools.Position,
        world.pools.Structure,
        world.pools.Footprint,
        world.pools.Fortification,
        world.pools.WallAttachment,
        world.pools.Flora,
        world.pools.Deposit
    )
    self.rebuiltTiles = self.rebuiltTiles + 1
    return changed
end

function NavSurface:rebuildRegion(minX, minY, maxX, maxY, spatial)
    local x0 = max(0, floor(minX))
    local y0 = max(0, floor(minY))
    local x1 = min(self.worldW - 1, floor(maxX))
    local y1 = min(self.worldH - 1, floor(maxY))
    local world = self.world
    local posPool = world.pools.Position
    local structPool = world.pools.Structure
    local fpPool = world.pools.Footprint
    local fortPool = world.pools.Fortification
    local attachPool = world.pools.WallAttachment
    local floraPool = world.pools.Flora
    local depositPool = world.pools.Deposit

    local anyChanged = false
    for gy = y0, y1 do
        for gx = x0, x1 do
            if evaluateTile(self, gx, gy, spatial, posPool, structPool, fpPool, fortPool, attachPool, floraPool, depositPool) then
                anyChanged = true
            end
            self.rebuiltTiles = self.rebuiltTiles + 1
        end
    end
    return anyChanged
end

---Rebuilds all navigation cells from TerrainChunkView + spatial entity index.
function NavSurface:rebuildAll(spatial)
    if spatial and spatial.sync then
        spatial:sync()
    end
    self:rebuildRegion(0, 0, self.worldW - 1, self.worldH - 1, spatial)
    return self.version
end

---Incrementally rebuilds only tiles marked dirty on world (does NOT clear world dirty bitsets).
function NavSurface:sync(spatial)
    if self.world.dirtyTileCount == 0 then
        return 0
    end
    if spatial and spatial.sync then
        spatial:sync()
    end
    local world = self.world
    local posPool = world.pools.Position
    local structPool = world.pools.Structure
    local fpPool = world.pools.Footprint
    local fortPool = world.pools.Fortification
    local attachPool = world.pools.WallAttachment
    local floraPool = world.pools.Flora
    local depositPool = world.pools.Deposit
    local count = 0

    world:forEachDirtyTile(function(gx, gy)
        evaluateTile(self, gx, gy, spatial, posPool, structPool, fpPool, fortPool, attachPool, floraPool, depositPool)
        self.rebuiltTiles = self.rebuiltTiles + 1
        count = count + 1
    end)
    return count
end

function NavSurface:getVersion()
    return self.version
end

function NavSurface:memoryBytes()
    return self.totalTiles * ffi.sizeof("SK_NavCell")
end

return NavSurface