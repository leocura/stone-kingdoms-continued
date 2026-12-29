-- CommanderTool: unit box/click selection, layer-aware rampart floodfill formations,
-- context right-click commands (attack, climbable wall ladder/tower, oil pot crew, dig/sap),
-- and sub-modes ("assign_oil", "dig_moat" Bresenham click/drag preserving selection).
-- Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Config = require("src.terrain.TerrainConfig")
local Construction = require("src.sim.construction")
local Fortifications = require("src.sim.fortifications")
local Kinematics = require("src.sim.kinematics")
local SiegeUnits = require("src.sim.siege_units")
local PathPoolMod = require("src.sim.path_pool")

local band = bit.band
local floor, abs, max, min = math.floor, math.abs, math.max, math.min

local FX_ONE = FfiDefs.FX_ONE
local CLIFF_PX = Config.CLIFF_HEIGHT_PX
local ACCESS_OVERPASS = FfiDefs.ACCESS_OVERPASS
local ACCESS_AUTO_GATE_PLAYER = FfiDefs.ACCESS_AUTO_GATE_PLAYER
local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY
local JOB_FLAG_HAS_LADDER = FfiDefs.JOB_FLAG_HAS_LADDER
local NULL_HANDLE = PathPoolMod.NULL_HANDLE

local OIL_PREFAB_ID = Prefabs.REGISTRY:requireId("BoilingOilPot")
local MOAT_PREFAB_ID = Prefabs.REGISTRY:requireId("Moat")
local ENGINEER_TYPE_ID = Units.REGISTRY:requireId("Engineer")
local LADDERMAN_TYPE_ID = Units.REGISTRY:requireId("Ladderman")
local DIGGER_TYPE_ID = Units.REGISTRY:requireId("Digger")
local SIEGE_TOWER_TYPE_ID = Units.REGISTRY:requireId("SiegeTower")

local CommanderTool = {}
CommanderTool.__index = CommanderTool

local function factionAccessMask(fac)
    return (fac >= 2) and ACCESS_AUTO_GATE_ENEMY or ACCESS_AUTO_GATE_PLAYER
end

local function drawIsoTile(camera, terrainView, gx, gy, fill, stroke)
    local elev = terrainView and (terrainView:getElevation(gx, gy) * CLIFF_PX) or 0
    local x0, y0 = camera:isoToScreen(gx, gy, 0)
    local x1, y1 = camera:isoToScreen(gx + 1, gy, 0)
    local x2, y2 = camera:isoToScreen(gx + 1, gy + 1, 0)
    local x3, y3 = camera:isoToScreen(gx, gy + 1, 0)
    y0, y1, y2, y3 = y0 - elev, y1 - elev, y2 - elev, y3 - elev
    love.graphics.setColor(fill[1], fill[2], fill[3], fill[4])
    love.graphics.polygon("fill", x0, y0, x1, y1, x2, y2, x3, y3)
    love.graphics.setColor(stroke[1], stroke[2], stroke[3], stroke[4])
    love.graphics.polygon("line", x0, y0, x1, y1, x2, y2, x3, y3)
end

---@param opts table { world, spatial, navSurface, terrainView, pathfinder, kinematics, construction, siegeUnits, camera, faction?, onSelectionChanged?, onWarning? }
---@return table
function CommanderTool.new(opts)
    return setmetatable({
        id = "commander_tool",
        kind = "commander_tool",
        world = opts.world,
        spatial = opts.spatial,
        navSurface = opts.navSurface,
        terrainView = opts.terrainView,
        pathfinder = opts.pathfinder,
        kinematics = opts.kinematics,
        construction = opts.construction,
        siegeUnits = opts.siegeUnits,
        camera = opts.camera,
        faction = opts.faction or 1,
        audio = opts.audio,
        selectedUnits = {},
        commandMode = nil, -- nil | "assign_oil" | "dig_moat"
        dragging = false,
        dragStartSX = 0, dragStartSY = 0,
        dragCurSX = 0, dragCurSY = 0,
        dragStartGx = -1, dragStartGy = -1,
        dragCurGx = -1, dragCurGy = -1,
        onSelectionChanged = opts.onSelectionChanged,
        onWarning = opts.onWarning,
        lastWarning = nil,
    }, CommanderTool)
end

function CommanderTool:_warn(msg)
    self.lastWarning = msg
    if self.onWarning then
        self.onWarning(msg)
    end
end

function CommanderTool:pruneSelection()
    local alive = {}
    for i = 1, #self.selectedUnits do
        local eid = self.selectedUnits[i]
        if self.world:alive(eid) and self.world.pools.Combat:has(eid) then
            alive[#alive + 1] = eid
        end
    end
    self.selectedUnits = alive
    return alive
end

function CommanderTool:setSelection(eids)
    self.selectedUnits = {}
    if eids then
        for i = 1, #eids do
            local eid = eids[i]
            if self.world:alive(eid) and self.world.pools.Combat:has(eid) then
                self.selectedUnits[#self.selectedUnits + 1] = eid
            end
        end
    end
    if self.onSelectionChanged then
        self.onSelectionChanged(self.selectedUnits)
    end
end

function CommanderTool:clearSelection()
    self.commandMode = nil
    self.dragging = false
    self.selectedUnits = {}
    if self.onSelectionChanged then
        self.onSelectionChanged(self.selectedUnits)
    end
end

function CommanderTool:getSelectionSummary()
    local sel = self:pruneSelection()
    local counts = {}
    local engineers, diggers, laddermen, siegeTowers = 0, 0, 0, 0
    local stance = nil
    for i = 1, #sel do
        local eid = sel[i]
        local u = self.world.pools.Unit:get(eid)
        local c = self.world.pools.Combat:get(eid)
        if u ~= nil then
            local slug = Units.REGISTRY:slug(u.unit_type_id) or "Unit"
            counts[slug] = (counts[slug] or 0) + 1
            if u.unit_type_id == ENGINEER_TYPE_ID then engineers = engineers + 1
            elseif u.unit_type_id == DIGGER_TYPE_ID then diggers = diggers + 1
            elseif u.unit_type_id == LADDERMAN_TYPE_ID then laddermen = laddermen + 1
            elseif u.unit_type_id == SIEGE_TOWER_TYPE_ID then siegeTowers = siegeTowers + 1
            end
        end
        if c ~= nil and stance == nil then
            stance = c.stance
        end
    end
    return {
        count = #sel,
        counts = counts,
        hasEngineers = engineers > 0,
        hasDiggers = diggers > 0,
        hasLaddermen = laddermen > 0,
        hasSiegeTowers = siegeTowers > 0,
        stance = stance or 2,
    }
end

function CommanderTool:setStance(stanceId)
    local sel = self:pruneSelection()
    for i = 1, #sel do
        local c = self.world.pools.Combat:get(sel[i])
        if c ~= nil then
            c.stance = stanceId
        end
    end
end

function CommanderTool:stopSelected()
    local sel = self:pruneSelection()
    for i = 1, #sel do
        local eid = sel[i]
        if self.siegeUnits then
            self.siegeUnits:cancelOrder(eid)
        end
        local c = self.world.pools.Combat:get(eid)
        if c ~= nil then
            c.target_eid = 0
        end
        local mot = self.world.pools.Motion:get(eid)
        if mot ~= nil then
            if self.kinematics and self.kinematics.pathPool and mot.path_handle ~= NULL_HANDLE then
                self.kinematics.pathPool:free(mot.path_handle)
                mot.path_handle = NULL_HANDLE
            end
            mot.path_len = 0
            mot.path_idx = 0
            mot.state = 0
        end
    end
end

function CommanderTool:beginAssignOilPotMode()
    self.commandMode = "assign_oil"
    self.dragging = false
end

function CommanderTool:beginDigMode()
    self.commandMode = "dig_moat"
    self.dragging = false
end

function CommanderTool:cancelCommandMode()
    if self.commandMode ~= nil then
        self.commandMode = nil
        self.dragging = false
        return true
    end
    return false
end

function CommanderTool:selectUnitsInGridRect(gx0, gy0, gx1, gy1)
    local minX, maxX = min(gx0, gx1), max(gx0, gx1)
    local minY, maxY = min(gy0, gy1), max(gy0, gy1)
    local uPool = self.world.pools.Unit
    local cPool = self.world.pools.Combat
    local pPool = self.world.pools.Position
    local picked = {}
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if self.world:alive(eid) and uPool.data[i].faction == self.faction and cPool:has(eid) then
            local p = pPool:get(eid)
            if p ~= nil then
                local ux = p.fx / FX_ONE
                local uy = p.fy / FX_ONE
                if ux >= minX and ux <= maxX + 1 and uy >= minY and uy <= maxY + 1 then
                    picked[#picked + 1] = eid
                end
            end
        end
    end
    table.sort(picked)
    self:setSelection(picked)
    return picked
end

function CommanderTool:selectUnitsInScreenRect(sx0, sy0, sx1, sy1)
    if not self.camera then
        return {}
    end
    local minX, maxX = min(sx0, sx1), max(sx0, sx1)
    local minY, maxY = min(sy0, sy1), max(sy0, sy1)
    local uPool = self.world.pools.Unit
    local cPool = self.world.pools.Combat
    local pPool = self.world.pools.Position
    local tv = self.terrainView
    local picked = {}
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if self.world:alive(eid) and uPool.data[i].faction == self.faction and cPool:has(eid) then
            local p = pPool:get(eid)
            if p ~= nil then
                local tx = p.fx / FX_ONE
                local ty = p.fy / FX_ONE
                local terrElev = tv and tv:sampleHeight(tx, ty) or 0
                local wx, wy = self.camera:isoToScreen(tx, ty, terrElev)
                wy = wy - (p.elev_px or 0)
                -- Match WorldSpriteRenderer unit visual bounds (UNIT_OFFSET_X = -30, UNIT_OFFSET_Y = -57)
                local bx0, by0 = self.camera:worldToScreenPixel(wx - 16, wy - 48)
                local bx1, by1 = self.camera:worldToScreenPixel(wx + 16, wy + 6)
                local sMinX, sMaxX = min(bx0, bx1), max(bx0, bx1)
                local sMinY, sMaxY = min(by0, by1), max(by0, by1)
                if sMaxX >= minX and sMinX <= maxX and sMaxY >= minY and sMinY <= maxY then
                    picked[#picked + 1] = eid
                end
            end
        end
    end
    table.sort(picked)
    self:setSelection(picked)
    if #picked > 0 and self.audio then
        self.audio:playFx("clickglove")
    end
    return picked
end

---Determines whether clicking (gx, gy) targets layer 1 (gatehouse overpass) or layer 0.
function CommanderTool:resolveClickTargetLayer(gx, gy)
    if not self.navSurface then
        return 0
    end
    local cell = self.navSurface:getCell(gx, gy)
    if cell == nil or band(cell.access_flags, ACCESS_OVERPASS) == 0 then
        return 0
    end
    local fMask = factionAccessMask(self.faction)
    if not self.navSurface:isWalkable(gx, gy, 0, fMask) then
        return 1
    end
    local sel = self:pruneSelection()
    for i = 1, #sel do
        local p = self.world.pools.Position:get(sel[i])
        if p ~= nil and (p.layer == 1 or p.elev_px >= 24) then
            return 1
        end
    end
    return 0
end

---Layer- & elevation-aware BFS floodfill distributing soldiers across connected rampart/overpass tiles.
function CommanderTool:floodfillTargets(gx, gy, targetLayer, count, canClimb)
    local nav = self.navSurface
    local results = {}
    if count <= 0 or not nav or not nav:inBounds(gx, gy) then
        return results
    end
    local fMask = factionAccessMask(self.faction)
    local startLayer = targetLayer or 0
    if not nav:isWalkable(gx, gy, startLayer, fMask) then
        return results
    end
    local startH = nav:getHeight(gx, gy, startLayer)
    local ww, wh = self.world.worldW, self.world.worldH
    local total = ww * wh
    local visited = {}
    local queue = { { gx = gx, gy = gy, layer = startLayer } }
    local head = 1
    visited[startLayer * total + gy * ww + gx] = true

    local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
    while head <= #queue and #results < count do
        local cur = queue[head]
        head = head + 1
        results[#results + 1] = cur
        for d = 1, 8 do
            local nx, ny = cur.gx + dirs[d][1], cur.gy + dirs[d][2]
            if nx >= 0 and ny >= 0 and nx < ww and ny < wh then
                for nl = 0, 1 do
                    local key = nl * total + ny * ww + nx
                    if not visited[key] and (nl == 0 or canClimb) and nav:canStep(cur.gx, cur.gy, cur.layer, nx, ny, nl, canClimb, fMask) then
                        local nh = nav:getHeight(nx, ny, nl)
                        -- Keep rampart formations tightly grouped on the elevated surface (avoid spilling onto ground).
                        if abs(nh - startH) <= 28 then
                            visited[key] = true
                            queue[#queue + 1] = { gx = nx, gy = ny, layer = nl }
                        end
                    end
                end
            end
        end
    end
    return results
end

function CommanderTool:issueMoveOrder(gx, gy, explicitLayer)
    local sel = self:pruneSelection()
    if #sel == 0 then
        return 0
    end
    local tgtLayer = (explicitLayer ~= nil) and explicitLayer or self:resolveClickTargetLayer(gx, gy)
    local climbSlots = self:floodfillTargets(gx, gy, tgtLayer, #sel, true)
    local groundSlots = self:floodfillTargets(gx, gy, 0, #sel, false)
    local moved = 0

    for i = 1, #sel do
        local eid = sel[i]
        if self.siegeUnits then
            self.siegeUnits:cancelOrder(eid)
        end
        local c = self.world.pools.Combat:get(eid)
        if c ~= nil then
            c.target_eid = 0
        end
        local p = self.world.pools.Position:get(eid)
        local canClimb = Fortifications.canUnitClimb(self.world, eid)
        local slot = canClimb and (climbSlots[i] or climbSlots[1]) or (groundSlots[i] or groundSlots[1])
        if slot == nil then
            slot = { gx = gx, gy = gy, layer = canClimb and tgtLayer or 0 }
        end
        if p ~= nil and self.pathfinder and self.kinematics then
            local mot = self.world.pools.Motion:get(eid)
            local queued = self.pathfinder:enqueue(
                eid, p.gx, p.gy, p.layer, slot.gx, slot.gy, slot.layer, canClimb, factionAccessMask(self.faction)
            )
            if queued and mot ~= nil then
                mot.state = Kinematics.STATE_WAITING_PATH
                mot.goal_gx = slot.gx
                mot.goal_gy = slot.gy
                moved = moved + 1
            else
                local handle, plen = self.pathfinder:findPath(p.gx, p.gy, p.layer, slot.gx, slot.gy, slot.layer, {
                    canClimb = canClimb,
                    factionMask = factionAccessMask(self.faction),
                })
                if handle ~= NULL_HANDLE and plen > 0 then
                    self.kinematics:assignPath(self.world, eid, handle, plen, slot.gx, slot.gy)
                    moved = moved + 1
                end
            end
        end
    end
    if moved > 0 and self.audio then
        self.audio:playFx("shieldclick")
    end
    return moved
end

local function findAtTile(self, gx, gy, pred)
    if not self.spatial or not self.spatial.headEid then
        return 0
    end
    if gx < 0 or gy < 0 or gx >= self.world.worldW or gy >= self.world.worldH then
        return 0
    end
    self.spatial:sync()
    local cur = self.spatial.headEid[gy * self.world.worldW + gx]
    local guard = 0
    while cur ~= 0 and guard < 65536 do
        guard = guard + 1
        local p = self.world.pools.Position:get(cur)
        if not p then break end
        local nxt = p.next_in_tile
        if self.world:alive(cur) and p.gx == gx and p.gy == gy and pred(cur) then
            return cur
        end
        cur = nxt
    end
    return 0
end

function CommanderTool:findFriendlyOilPotAt(gx, gy)
    return findAtTile(self, gx, gy, function(eid)
        local att = self.world.pools.WallAttachment:get(eid)
        local st = self.world.pools.Structure:get(eid)
        return att ~= nil and att.kind == OIL_PREFAB_ID and st ~= nil and st.faction == self.faction
    end)
end

function CommanderTool:findMoatAt(gx, gy)
    return findAtTile(self, gx, gy, function(eid)
        local st = self.world.pools.Structure:get(eid)
        return st ~= nil and st.prefab_id == MOAT_PREFAB_ID
    end)
end

function CommanderTool:findHostileUnitAt(gx, gy)
    return findAtTile(self, gx, gy, function(eid)
        local u = self.world.pools.Unit:get(eid)
        return u ~= nil and Fortifications.isHostile(self.faction, u.faction)
    end)
end

function CommanderTool:issueRightClick(gx, gy)
    local sel = self:pruneSelection()
    if #sel == 0 then
        return false
    end
    local oilEid = self:findFriendlyOilPotAt(gx, gy)
    local structEid, structDef = 0, nil
    if self.construction then
        structEid, structDef = self.construction:getEntityAt(gx, gy)
    end
    local hostileUnit = self:findHostileUnitAt(gx, gy)
    local isClimbableWall = (structDef ~= nil and SiegeUnits.CLIMBABLE_WALL_PREFABS[structDef.slug] ~= nil)

    -- 1. Friendly BoilingOilPot -> order Engineers
    if oilEid ~= 0 and self.siegeUnits then
        local assigned = 0
        for i = 1, #sel do
            local u = self.world.pools.Unit:get(sel[i])
            if u ~= nil and u.unit_type_id == ENGINEER_TYPE_ID then
                if self.siegeUnits:orderCrewOilPot(sel[i], oilEid) then
                    assigned = assigned + 1
                end
            end
        end
        if assigned > 0 then
            return true, "crew_oil"
        end
    end

    -- 2. Moat tile -> order Diggers to fill
    local moatEid = self:findMoatAt(gx, gy)
    if moatEid ~= 0 and self.siegeUnits then
        local diggers = {}
        for i = 1, #sel do
            local u = self.world.pools.Unit:get(sel[i])
            if u ~= nil and u.unit_type_id == DIGGER_TYPE_ID then
                diggers[#diggers + 1] = sel[i]
            end
        end
        if #diggers > 0 then
            self.siegeUnits:orderMoatLine(diggers, gx, gy, gx, gy, false)
            return true, "fill_moat"
        end
    end

    -- 3. Climbable wall -> Ladderman places SiegeLadder, SiegeTower docks flush
    if isClimbableWall and self.siegeUnits then
        local orderedSpecial = false
        for i = 1, #sel do
            local eid = sel[i]
            local u = self.world.pools.Unit:get(eid)
            local j = self.world.pools.Job:get(eid)
            if u ~= nil and u.unit_type_id == LADDERMAN_TYPE_ID and j ~= nil and band(j.flags, JOB_FLAG_HAS_LADDER) ~= 0 then
                if self.siegeUnits:orderPlaceLadder(eid, structEid) then
                    orderedSpecial = true
                end
            elseif u ~= nil and u.unit_type_id == SIEGE_TOWER_TYPE_ID then
                if self.siegeUnits:orderDockWall(eid, structEid) then
                    orderedSpecial = true
                end
            end
        end
        if orderedSpecial then
            return true, "scale_wall"
        end
    end

    -- 4. Hostile structure -> Diggers attempt undermine (no melee fallback on moat block)
    if structEid ~= 0 and structDef ~= nil then
        local st = self.world.pools.Structure:get(structEid)
        if st ~= nil and Fortifications.isHostile(self.faction, st.faction) and self.siegeUnits then
            local diggers = {}
            local others = {}
            for i = 1, #sel do
                local u = self.world.pools.Unit:get(sel[i])
                if u ~= nil and u.unit_type_id == DIGGER_TYPE_ID then
                    diggers[#diggers + 1] = sel[i]
                else
                    others[#others + 1] = sel[i]
                end
            end
            if #diggers > 0 then
                for i = 1, #diggers do
                    local ok, err = self.siegeUnits:orderUndermine(diggers[i], structEid)
                    if not ok and err then
                        self:_warn(err == "blocked_by_moat" and "Sapping blocked by moat!" or "Cannot undermine this fortification")
                    end
                end
                for i = 1, #others do
                    local c = self.world.pools.Combat:get(others[i])
                    if c ~= nil then
                        c.target_eid = structEid
                        c.unreachable_ticks = 0
                    end
                end
                return true, "attack_structure"
            end
        end
    end

    -- 5. Hostile unit or hostile structure -> combat target override
    local target = hostileUnit
    if target == 0 and structEid ~= 0 then
        local st = self.world.pools.Structure:get(structEid)
        if st ~= nil and Fortifications.isHostile(self.faction, st.faction) then
            target = structEid
        end
    end
    if target ~= 0 then
        for i = 1, #sel do
            local eid = sel[i]
            if self.siegeUnits then
                self.siegeUnits:cancelOrder(eid)
            end
            local c = self.world.pools.Combat:get(eid)
            if c ~= nil then
                c.target_eid = target
                c.unreachable_ticks = 0
                c.unreachable_eid = 0
            end
        end
        return true, "attack"
    end

    -- 6. Default move with layer-aware rampart floodfill
    self:issueMoveOrder(gx, gy)
    return true, "move"
end

function CommanderTool:finishDigAction(x0, y0, x1, y1)
    local sel = self:pruneSelection()
    local diggers = {}
    for i = 1, #sel do
        local u = self.world.pools.Unit:get(sel[i])
        if u ~= nil and u.unit_type_id == DIGGER_TYPE_ID then
            diggers[#diggers + 1] = sel[i]
        end
    end
    if #diggers == 0 or not self.siegeUnits then
        self:_warn("Select Diggers first")
        return false, "no_diggers"
    end

    -- Single click on a structure attempts undermining
    if x0 == x1 and y0 == y1 and self.construction then
        local sid, sdef = self.construction:getEntityAt(x0, y0)
        if sid ~= 0 and sdef ~= nil and not sdef.isMoat then
            local okAny = false
            local lastErr = nil
            for i = 1, #diggers do
                local ok, err = self.siegeUnits:orderUndermine(diggers[i], sid)
                if ok then okAny = true else lastErr = err end
            end
            if not okAny and lastErr then
                self:_warn(lastErr == "blocked_by_moat" and "Sapping blocked by moat!" or "Cannot undermine this fortification")
            end
            return okAny, lastErr
        end
    end

    local hasMoat = self:findMoatAt(x0, y0) ~= 0
    local isDig = not hasMoat
    self.siegeUnits:orderMoatLine(diggers, x0, y0, x1, y1, isDig)
    return true, isDig and "dig_moat" or "fill_moat"
end

function CommanderTool:onMousePressed(x, y, button)
    local gx, gy = self.camera:screenPixelToGrid(x, y)
    local tx, ty = floor(gx), floor(gy)
    if button == 2 then
        if self.commandMode ~= nil then
            self.commandMode = nil
            self.dragging = false
            return true
        end
        if #self:pruneSelection() > 0 then
            self:issueRightClick(tx, ty)
            return true
        end
        return false
    elseif button == 1 then
        if self.commandMode == "assign_oil" then
            local oilEid = self:findFriendlyOilPotAt(tx, ty)
            if oilEid ~= 0 and self.siegeUnits then
                local sel = self:pruneSelection()
                local assigned = 0
                for i = 1, #sel do
                    if self.siegeUnits:orderCrewOilPot(sel[i], oilEid) then
                        assigned = assigned + 1
                    end
                end
                if assigned > 0 then
                    self.commandMode = nil
                else
                    self:_warn("Select Engineers to crew Boiling Oil Pot")
                end
                return true
            end
            self:_warn("Click a friendly Boiling Oil Pot")
            return true
        elseif self.commandMode == "dig_moat" then
            self.dragging = true
            self.dragStartGx, self.dragStartGy = tx, ty
            self.dragCurGx, self.dragCurGy = tx, ty
            self.dragStartSX, self.dragStartSY = x, y
            self.dragCurSX, self.dragCurSY = x, y
            return true
        else
            self.dragging = true
            self.dragStartSX, self.dragStartSY = x, y
            self.dragCurSX, self.dragCurSY = x, y
            self.dragStartGx, self.dragStartGy = tx, ty
            self.dragCurGx, self.dragCurGy = tx, ty
            return false -- allow world_selection click check if not dragged
        end
    end
    return false
end

function CommanderTool:onMouseMoved(x, y)
    if self.dragging then
        self.dragCurSX, self.dragCurSY = x, y
        local gx, gy = self.camera:screenPixelToGrid(x, y)
        self.dragCurGx, self.dragCurGy = floor(gx), floor(gy)
        return self.commandMode ~= nil
    end
    return false
end

function CommanderTool:onMouseReleased(x, y, button)
    if button ~= 1 or not self.dragging then
        return false
    end
    self.dragging = false
    local gx, gy = self.camera:screenPixelToGrid(x, y)
    local tx, ty = floor(gx), floor(gy)
    if self.commandMode == "dig_moat" then
        self:finishDigAction(self.dragStartGx, self.dragStartGy, tx, ty)
        return true -- preserve Digger selection!
    elseif self.commandMode == nil then
        local dx = abs(x - self.dragStartSX)
        local dy = abs(y - self.dragStartSY)
        if dx >= 6 or dy >= 6 then
            self:selectUnitsInScreenRect(self.dragStartSX, self.dragStartSY, x, y)
            return true
        end
    end
    return false
end

function CommanderTool:drawWorld()
    if not (love and love.graphics) then
        return
    end
    local sel = self:pruneSelection()
    love.graphics.push("all")
    -- Draw crisp selection rings beneath selected units
    for i = 1, #sel do
        local p = self.world.pools.Position:get(sel[i])
        if p ~= nil then
            local wx, wy = self.camera:isoToScreen(p.fx / FX_ONE, p.fy / FX_ONE, p.elev_px / CLIFF_PX)
            love.graphics.setColor(0.24, 0.92, 0.36, 0.9)
            love.graphics.ellipse("line", wx, wy, 12, 6)
        end
    end
    -- Draw Bresenham dig/fill moat preview line
    if self.commandMode == "dig_moat" and self.dragging and self.dragStartGx >= 0 then
        local pts = Construction.previewLine(self.dragStartGx, self.dragStartGy, self.dragCurGx, self.dragCurGy)
        local hasMoat = self:findMoatAt(self.dragStartGx, self.dragStartGy) ~= 0
        local fill = hasMoat and { 0.95, 0.68, 0.16, 0.30 } or { 0.18, 0.78, 0.96, 0.30 }
        local stroke = hasMoat and { 0.98, 0.76, 0.24, 0.95 } or { 0.25, 0.88, 1.0, 0.95 }
        for i = 1, #pts do
            drawIsoTile(self.camera, self.terrainView, pts[i].gx, pts[i].gy, fill, stroke)
        end
    end
    love.graphics.pop()
end

function CommanderTool:drawScreen()
    if not (love and love.graphics) or not self.dragging or self.commandMode ~= nil then
        return
    end
    local x0, y0 = min(self.dragStartSX, self.dragCurSX), min(self.dragStartSY, self.dragCurSY)
    local w, h = abs(self.dragCurSX - self.dragStartSX), abs(self.dragCurSY - self.dragStartSY)
    if w >= 6 or h >= 6 then
        love.graphics.push("all")
        love.graphics.setColor(0.22, 0.85, 0.42, 0.18)
        love.graphics.rectangle("fill", x0, y0, w, h)
        love.graphics.setColor(0.24, 0.92, 0.44, 0.95)
        love.graphics.rectangle("line", x0, y0, w, h)
        love.graphics.pop()
    end
end

function CommanderTool:toInputLayer()
    return {
        id = self.id,
        kind = "commander_tool",
        modal = false,
        cancelPop = false,
        onKeyPressed = function(key)
            if key == "escape" then
                if self:cancelCommandMode() then
                    return true
                end
                if #self:pruneSelection() > 0 then
                    self:clearSelection()
                    return true
                end
            end
            return false -- fall through cleanly to world_selection / PauseModal
        end,
        onMousePressed = function(x, y, button)
            return self:onMousePressed(x, y, button)
        end,
        onMouseMoved = function(x, y)
            return self:onMouseMoved(x, y)
        end,
        onMouseReleased = function(x, y, button)
            return self:onMouseReleased(x, y, button)
        end,
    }
end

return CommanderTool
