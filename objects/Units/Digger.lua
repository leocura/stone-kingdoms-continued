local Soldier = require("objects.Units.Soldier")
local StatusEffects = require("objects.Combat.StatusEffects")
local Structure = require("objects.Structure")
local bresenham = require("libraries.bresenham")
local an = require("objects.Animations.Digger")

local MOAT_WORK_DURATION = 2.5
local SAP_DURATION = 6.0
local SAP_DAMAGE = 550

local SAPPABLE_CLASSES = {
    StoneWall = true,
    WalkableWoodenWall = true,
    WoodenWall = true,
    StoneStairs = true,
    WoodenStairs = true,
    WoodenTower = true,
    WoodenPerimeterTower = true,
    PerimeterTower = true,
}

local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

local DIAGONAL_OFFSETS = {
    { -1, -1 },
    { 1, -1 },
    { 1, 1 },
    { -1, 1 },
}

local MOAT_DIG_SFX = { "moatdig1", "moatdig2", "moatdig3", "moatdig4" }
local TUNNEL_SFX = { "tunnel1", "tunnel2", "tunnel3", "tunnel4" }

local Digger = _G.class("Digger", Soldier)

Digger.static.SELECTED_SOUNDS = {
    _G.fx["Maceman_Selected_1"], _G.fx["Maceman_Selected_2"], _G.fx["Maceman_Selected_3"],
}
Digger.static.MOVE_SOUNDS = {
    _G.fx["Maceman_Move_1"], _G.fx["Maceman_Move_2"], _G.fx["Maceman_Move_3"],
}
Digger.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Maceman_Move_Inaccessible"]
Digger.static.TUNNEL_SOUNDS = {
    _G.fx["tunnel1"], _G.fx["tunnel2"], _G.fx["tunnel3"], _G.fx["tunnel4"],
}
Digger.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Digger.static.DEATH_SOUNDS = { _G.fx["swdth_08"], _G.fx["swdth_09"] }
Digger.static.ANIMATIONS = an
Digger.static.PALETTE_CLASS = "Tunnelor"
Digger.static.WALK_ANIM = "body_tunnelor_walk"
Digger.static.IDLE_ANIM = "body_tunnelor_idle_stand"
Digger.static.ATTACK_ANIMS = { "body_tunnelor_attack" }
Digger.static.DIE_ANIM = "body_tunnelor_die"
Digger.static.MOAT_WORK_DURATION = MOAT_WORK_DURATION
Digger.static.SAP_DURATION = SAP_DURATION
Digger.static.SAP_DAMAGE = SAP_DAMAGE
Digger.static.SAPPABLE_CLASSES = SAPPABLE_CLASSES

local function resolveParent(obj)
    local target = obj and obj.parent or obj
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    return target
end

local function distanceBetween(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function playSfxFromList(self, keys)
    if _G.playSfx and _G.fx and keys and #keys > 0 then
        local key = keys[math.random(1, #keys)]
        if _G.fx[key] then
            _G.playSfx(self, _G.fx[key])
        end
    end
end

local function playDigSfx(self)
    playSfxFromList(self, MOAT_DIG_SFX)
end

local function playTunnelSfx(self)
    playSfxFromList(self, TUNNEL_SFX)
end

local function getDefenseController()
    if _G.DefenseController then
        return _G.DefenseController
    end
    local ok, dc = pcall(require, "objects.Controllers.DefenseController")
    if ok then
        _G.DefenseController = dc
        return dc
    end
    return nil
end

local function isUnfilledMoatAt(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    local dc = getDefenseController()
    if dc and dc.getMoatAt then
        local m = dc:getMoatAt(tx, ty)
        if m and not m.toBeDeleted and not m.filled then
            return true, m
        end
    end
    if _G.objectFromClassAtGlobal then
        local m = _G.objectFromClassAtGlobal(tx, ty, "Moat")
        if m and not m.toBeDeleted and not m.filled then
            return true, m
        end
    end
    return false, nil
end

local function isValidWalkableGroundTile(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return false
    end
    local map = _G.state and _G.state.map
    if not map then
        return false
    end
    if map.isWaterAt and map:isWaterAt(tx, ty) then
        return false
    end
    if isUnfilledMoatAt(tx, ty) then
        return false
    end
    if map:getWalkable(tx, ty) ~= 0 then
        return false
    end
    if map.getWalkingHeight and (map:getWalkingHeight(tx, ty) or 0) > 0 then
        return false
    end
    if map.getOverpassHeight and (map:getOverpassHeight(tx, ty) or 0) > 0 then
        return false
    end
    return true
end

local function normalizeTileList(tiles)
    local out = {}
    if type(tiles) ~= "table" then
        return out
    end
    for i = 1, #tiles do
        local t = tiles[i]
        if type(t) == "table" then
            local gx = t.gx
            local gy = t.gy
            if gx == nil then
                gx = t[1]
            end
            if gy == nil then
                gy = t[2]
            end
            if type(gx) == "number" and type(gy) == "number" then
                out[#out + 1] = { gx = math.floor(gx), gy = math.floor(gy) }
            end
        end
    end
    return out
end

local function copyTask(task)
    if type(task) ~= "table" then
        return nil
    end
    if type(task.kind) ~= "string" or type(task.gx) ~= "number" or type(task.gy) ~= "number" then
        return nil
    end
    local copy = {
        kind = task.kind,
        gx = math.floor(task.gx),
        gy = math.floor(task.gy),
    }
    if type(task.approachGX) == "number" and type(task.approachGY) == "number" then
        copy.approachGX = math.floor(task.approachGX)
        copy.approachGY = math.floor(task.approachGY)
    end
    if type(task.targetClassName) == "string" then
        copy.targetClassName = task.targetClassName
    end
    if task.isWorking == true then
        copy.isWorking = true
    end
    return copy
end

local function findSappableAt(gx, gy, preferredClassName)
    if not _G.allObjectsFromSubclassAtGlobal then
        return nil
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(tx, ty) then
        return nil
    end
    local fallback = nil
    local structs = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
    for i = 1, #structs do
        local s = resolveParent(structs[i])
        if s and not s.toBeDeleted and (s.health or 0) > 0 and s.class then
            local cname = s.class.name
            if preferredClassName and cname == preferredClassName then
                return s
            end
            if not fallback and SAPPABLE_CLASSES[cname] then
                fallback = s
            end
        end
    end
    return fallback
end

local function getStructureFootprint(structure)
    local sx = math.floor(structure.gx or 0)
    local sy = math.floor(structure.gy or 0)
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    return sx, sy, w, l
end

local function isMoatOnApproachLine(fromGX, fromGY, toGX, toGY, sx, sy, w, l)
    local blocked = false
    bresenham.los(math.floor(fromGX), math.floor(fromGY), math.floor(toGX), math.floor(toGY), function(x, y)
        if x >= sx and x < sx + w and y >= sy and y < sy + l then
            return false
        end
        if isUnfilledMoatAt(x, y) then
            blocked = true
            return false
        end
        return true
    end)
    return blocked
end

function Digger:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Digger", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
    self.diggerQueue = {}
    self.currentTask = nil
    self.workTimer = 0
    self.currentSapTarget = nil
end

function Digger:clearDiggerOrders()
    self.diggerQueue = {}
    self.currentTask = nil
    self.workTimer = 0
    self.currentSapTarget = nil
end

function Digger:playDigAnimation()
    local digAnim = self:getDirectionalAnimation(an, "body_tunnelor_dig", 0.08, nil, self.moveDir)
    if digAnim then
        self.animation = digAnim
    end
end

function Digger:canUndermine(structure)
    structure = resolveParent(structure)
    if not structure or structure.toBeDeleted or (structure.health or 0) <= 0 or not structure.class then
        return false, "invalid_target"
    end
    local className = structure.class.name
    if not className or not SAPPABLE_CLASSES[className] then
        return false, "unsappable_fortification"
    end
    return true, nil
end

function Digger:findApproachTileForSap(structure)
    structure = resolveParent(structure)
    if not structure or structure.toBeDeleted or (structure.health or 0) <= 0 then
        return nil, nil, "invalid_target"
    end
    local sx, sy, w, l = getStructureFootprint(structure)
    local dtx, dty = self:getTileCoords()

    local candidates = {}
    local seen = {}
    local function addCandidate(cx, cy)
        local key = cx .. "," .. cy
        if seen[key] then
            return
        end
        seen[key] = true
        candidates[#candidates + 1] = { cx, cy }
    end

    for dy = 0, l - 1 do
        addCandidate(sx - 1, sy + dy)
        addCandidate(sx + w, sy + dy)
    end
    for dx = 0, w - 1 do
        addCandidate(sx + dx, sy - 1)
        addCandidate(sx + dx, sy + l)
    end

    local nearestFX = math.max(sx, math.min(dtx, sx + w - 1))
    local nearestFY = math.max(sy, math.min(dty, sy + l - 1))
    if isMoatOnApproachLine(dtx, dty, nearestFX, nearestFY, sx, sy, w, l) then
        return nil, nil, "blocked_by_moat"
    end

    local sawMoat = false
    local bestX, bestY = nil, nil
    local bestDist = math.huge
    local fallbackX, fallbackY = nil, nil
    local fallbackDist = math.huge

    for i = 1, #candidates do
        local nx, ny = candidates[i][1], candidates[i][2]
        if isUnfilledMoatAt(nx, ny) then
            sawMoat = true
        elseif isValidWalkableGroundTile(nx, ny) then
            local d = distanceBetween(dtx, dty, nx, ny)
            if not isMoatOnApproachLine(dtx, dty, nx, ny, sx, sy, w, l) then
                if d < bestDist then
                    bestDist = d
                    bestX, bestY = nx, ny
                end
            elseif d < fallbackDist then
                fallbackDist = d
                fallbackX, fallbackY = nx, ny
            end
        end
    end

    if bestX ~= nil then
        return bestX, bestY, nil
    end
    if sawMoat or fallbackX ~= nil then
        return nil, nil, "blocked_by_moat"
    end
    return nil, nil, "no_valid_tile"
end

function Digger:findAdjacentTileForMoatWork(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    local dtx, dty = self:getTileCoords()
    local bestX, bestY = nil, nil
    local bestDist = math.huge
    for i = 1, #CARDINAL_OFFSETS do
        local nx, ny = tx + CARDINAL_OFFSETS[i][1], ty + CARDINAL_OFFSETS[i][2]
        if isValidWalkableGroundTile(nx, ny) then
            local d = distanceBetween(dtx, dty, nx, ny)
            if d < bestDist then
                bestDist = d
                bestX, bestY = nx, ny
            end
        end
    end
    if bestX ~= nil then
        return bestX, bestY
    end
    for i = 1, #DIAGONAL_OFFSETS do
        local nx, ny = tx + DIAGONAL_OFFSETS[i][1], ty + DIAGONAL_OFFSETS[i][2]
        if isValidWalkableGroundTile(nx, ny) then
            local d = distanceBetween(dtx, dty, nx, ny)
            if d < bestDist then
                bestDist = d
                bestX, bestY = nx, ny
            end
        end
    end
    return nil, nil
end

function Digger:resolveSapTarget()
    if self.currentSapTarget and not self.currentSapTarget.toBeDeleted
        and (self.currentSapTarget.health or 0) > 0 then
        local ok = self:canUndermine(self.currentSapTarget)
        if ok then
            return resolveParent(self.currentSapTarget)
        end
    end
    local task = self.currentTask
    if task and task.kind == "undermine" then
        local found = findSappableAt(task.gx, task.gy, task.targetClassName)
        if found and self:canUndermine(found) then
            self.currentSapTarget = found
            return found
        end
    end
    return nil
end

function Digger:cancelActiveCombatOrders()
    if self.waypointFloat and self.waypointFloat.active then
        self.waypointFloat:remove()
        self.waypointFloat = nil
    end
    self.target = nil
    self.manualTarget = false
    self.lastChaseTargetGX = nil
    self.lastChaseTargetGY = nil
    self.patrolOrigin = nil
    self.patrolDestination = nil
    self.patrolReturning = false
    self.attackMoveDestination = nil
    self.pathFoundCallback = nil
end

function Digger:startWorkingCurrentTask()
    local task = self.currentTask
    if not task then
        return false
    end
    self:clearPath()
    self.pathState = "none"
    task.isWorking = true
    self.workTimer = 0
    local faceTargetObj = { gx = task.gx, gy = task.gy }
    if task.kind == "undermine" then
        local target = self:resolveSapTarget()
        if not target then
            return false
        end
        faceTargetObj = target
        self.state = "Undermining"
        playTunnelSfx(self)
    elseif task.kind == "fill_moat" then
        self.state = "Filling moat"
    else
        self.state = "Digging moat"
    end
    self:faceTarget(faceTargetObj)
    self:playDigAnimation()
    return true
end

function Digger:advanceDiggerQueue()
    self.currentTask = nil
    self.workTimer = 0
    self.currentSapTarget = nil
    local dtx, dty = self:getTileCoords()

    while self.diggerQueue and #self.diggerQueue > 0 do
        local task = table.remove(self.diggerQueue, 1)
        if task.kind == "dig_moat" then
            if (not _G.isGlobalCoordInsideMap or _G.isGlobalCoordInsideMap(task.gx, task.gy))
                and not isUnfilledMoatAt(task.gx, task.gy) then
                local ax, ay = self:findAdjacentTileForMoatWork(task.gx, task.gy)
                if ax and ay then
                    task.approachGX = ax
                    task.approachGY = ay
                    task.isWorking = false
                    self.currentTask = task
                    if dtx == ax and dty == ay and (self.elevationLayer or 0) == 0 then
                        self:startWorkingCurrentTask()
                    else
                        self:requestPath(ax, ay, nil, 0)
                        self.state = "Digging moat"
                    end
                    return true
                end
            end
        elseif task.kind == "fill_moat" then
            if isUnfilledMoatAt(task.gx, task.gy) then
                local ax, ay = self:findAdjacentTileForMoatWork(task.gx, task.gy)
                if ax and ay then
                    task.approachGX = ax
                    task.approachGY = ay
                    task.isWorking = false
                    self.currentTask = task
                    if dtx == ax and dty == ay and (self.elevationLayer or 0) == 0 then
                        self:startWorkingCurrentTask()
                    else
                        self:requestPath(ax, ay, nil, 0)
                        self.state = "Filling moat"
                    end
                    return true
                end
            end
        elseif task.kind == "undermine" then
            local target = findSappableAt(task.gx, task.gy, task.targetClassName)
            if target and self:canUndermine(target) then
                local ax, ay = self:findApproachTileForSap(target)
                if ax and ay then
                    task.approachGX = ax
                    task.approachGY = ay
                    task.isWorking = false
                    self.currentTask = task
                    self.currentSapTarget = target
                    if dtx == ax and dty == ay and (self.elevationLayer or 0) == 0 then
                        self:startWorkingCurrentTask()
                    else
                        self:requestPath(ax, ay, nil, 0)
                        self.state = "Undermining"
                    end
                    return true
                end
            end
        end
    end

    self:clearPath()
    self.pathState = "none"
    self.state = "Idle"
    self:setIdleAnimation()
    return false
end

function Digger:completeCurrentTask()
    local task = self.currentTask
    if not task then
        return self:advanceDiggerQueue()
    end
    if task.kind == "dig_moat" then
        self:digMoat(task.gx, task.gy)
        local dtx, dty = self:getTileCoords()
        if dtx == task.gx and dty == task.gy and task.approachGX and task.approachGY then
            self.fx = task.approachGX * 1000 + 500
            self.fy = task.approachGY * 1000 + 500
            self.elevationLayer = 0
            self:updatePosition()
            if self.calculatePosition then
                self:calculatePosition()
            end
        end
    elseif task.kind == "fill_moat" then
        self:fillMoat(task.gx, task.gy)
    elseif task.kind == "undermine" then
        local target = self:resolveSapTarget()
        if target then
            target:takeDamage(Digger.static.SAP_DAMAGE, self)
        end
    end
    return self:advanceDiggerQueue()
end

function Digger:orderDigMoat(tiles, append)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    local normalized = normalizeTileList(tiles)
    local valid = {}
    for i = 1, #normalized do
        local t = normalized[i]
        if (not _G.isGlobalCoordInsideMap or _G.isGlobalCoordInsideMap(t.gx, t.gy))
            and not isUnfilledMoatAt(t.gx, t.gy) then
            valid[#valid + 1] = { kind = "dig_moat", gx = t.gx, gy = t.gy }
        end
    end
    if #valid == 0 then
        return false, "no_valid_tiles"
    end
    self:cancelActiveCombatOrders()
    if not append then
        self:clearDiggerOrders()
    end
    self.diggerQueue = self.diggerQueue or {}
    for i = 1, #valid do
        self.diggerQueue[#self.diggerQueue + 1] = valid[i]
    end
    if not self.currentTask then
        if not self:advanceDiggerQueue() then
            return false, "no_valid_tiles"
        end
    end
    return true, nil
end

function Digger:orderFillMoat(tiles, append)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    local normalized = normalizeTileList(tiles)
    local valid = {}
    for i = 1, #normalized do
        local t = normalized[i]
        if isUnfilledMoatAt(t.gx, t.gy) then
            valid[#valid + 1] = { kind = "fill_moat", gx = t.gx, gy = t.gy }
        end
    end
    if #valid == 0 then
        return false, "no_valid_tiles"
    end
    self:cancelActiveCombatOrders()
    if not append then
        self:clearDiggerOrders()
    end
    self.diggerQueue = self.diggerQueue or {}
    for i = 1, #valid do
        self.diggerQueue[#self.diggerQueue + 1] = valid[i]
    end
    if not self.currentTask then
        if not self:advanceDiggerQueue() then
            return false, "no_valid_tiles"
        end
    end
    return true, nil
end

function Digger:orderUndermine(structure)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "unit_not_alive"
    end
    structure = resolveParent(structure)
    local canSap, err = self:canUndermine(structure)
    if not canSap then
        return false, err
    end
    local ax, ay, appErr = self:findApproachTileForSap(structure)
    if not ax or not ay then
        return false, appErr
    end
    self:cancelActiveCombatOrders()
    self:clearDiggerOrders()
    local task = {
        kind = "undermine",
        gx = math.floor(structure.gx),
        gy = math.floor(structure.gy),
        approachGX = ax,
        approachGY = ay,
        targetClassName = structure.class and structure.class.name or nil,
        isWorking = false,
    }
    self.currentTask = task
    self.currentSapTarget = structure
    self.workTimer = 0
    local dtx, dty = self:getTileCoords()
    if dtx == ax and dty == ay and (self.elevationLayer or 0) == 0 then
        self:startWorkingCurrentTask()
    else
        self:requestPath(ax, ay, nil, 0)
        self.state = "Undermining"
    end
    return true, nil
end

function Digger:stop()
    self:clearDiggerOrders()
    return Soldier.stop(self)
end

function Digger:gotoUserWaypoint(gx, gy, waypointFloat, callback, targetLayer)
    self:clearDiggerOrders()
    return Soldier.gotoUserWaypoint(self, gx, gy, waypointFloat, callback, targetLayer)
end

function Digger:attackTarget(target)
    self:clearDiggerOrders()
    return Soldier.attackTarget(self, target)
end

function Digger:attackMove(gx, gy)
    self:clearDiggerOrders()
    return Soldier.attackMove(self, gx, gy)
end

function Digger:patrol(gx, gy)
    self:clearDiggerOrders()
    return Soldier.patrol(self, gx, gy)
end

function Digger:die(killer)
    self:clearDiggerOrders()
    return Soldier.die(self, killer)
end

local function isAdjacentWorkTile(dtx, dty, gx, gy)
    if dtx == gx and dty == gy then
        return false
    end
    local dx = math.abs(dtx - gx)
    local dy = math.abs(dty - gy)
    return dx <= 1 and dy <= 1 and isValidWalkableGroundTile(dtx, dty)
end

function Digger:update(dt)
    dt = dt or _G.dt or 0
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return
    end
    local task = self.currentTask
    if task and (self.state == "Digging moat" or self.state == "Filling moat" or self.state == "Undermining") then
        StatusEffects.tick(self, dt)
        if self.isDead or self.state == "Dying" or self.toBeDeleted then
            return
        end
        if self.attackTimer and self.attackTimer > 0 then
            self.attackTimer = math.max(0, self.attackTimer - dt)
        end
        if task.kind == "undermine" then
            if not self:resolveSapTarget() then
                self:advanceDiggerQueue()
                return
            end
        elseif task.kind == "fill_moat" and not isUnfilledMoatAt(task.gx, task.gy) then
            self:advanceDiggerQueue()
            return
        elseif task.kind == "dig_moat" and isUnfilledMoatAt(task.gx, task.gy) then
            self:advanceDiggerQueue()
            return
        end

        if task.isWorking then
            self.workTimer = (self.workTimer or 0) + dt
            local duration = (task.kind == "undermine") and Digger.static.SAP_DURATION or Digger.static.MOAT_WORK_DURATION
            if self.workTimer >= duration then
                self:completeCurrentTask()
            end
            return
        end

        local dtx, dty = self:getTileCoords()
        local isMoatTask = (task.kind == "dig_moat" or task.kind == "fill_moat")
        if (self.elevationLayer or 0) == 0 and (
            (task.approachGX ~= nil and task.approachGY ~= nil and dtx == task.approachGX and dty == task.approachGY)
            or (isMoatTask and isAdjacentWorkTile(dtx, dty, task.gx, task.gy))
        ) then
            if isMoatTask then
                task.approachGX = dtx
                task.approachGY = dty
            end
            if not self:startWorkingCurrentTask() then
                self:advanceDiggerQueue()
            end
            return
        end

        if isMoatTask and (task.approachGX == nil or task.approachGY == nil
            or not isValidWalkableGroundTile(task.approachGX, task.approachGY)) then
            local ax, ay = self:findAdjacentTileForMoatWork(task.gx, task.gy)
            if ax and ay then
                task.approachGX = ax
                task.approachGY = ay
                self:requestPath(ax, ay, nil, 0)
            else
                self:advanceDiggerQueue()
                return
            end
        end

        if self.pathState == "Waiting for path" then
            self:pathfind()
        elseif self.pathState == "No path" then
            self:advanceDiggerQueue()
        elseif self.pathState == "Found" then
            self:updateDirection()
            self:move()
            local finishedCurrentWaypoint = self.fx * 0.001 == self.waypointX
                and self.fy * 0.001 == self.waypointY and self.moveDir ~= "none"
            if finishedCurrentWaypoint then
                if self:reachedPathEnd() then
                    if not self:startWorkingCurrentTask() then
                        self:advanceDiggerQueue()
                    end
                else
                    self:setNextWaypoint()
                    self.count = self.count + 1
                end
            end
        end
        return
    end
    return Soldier.update(self, dt)
end

function Digger:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_tunnelor_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Digger:digMoat(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return nil, "dead"
    end
    gx, gy = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(gx, gy) then
        return nil, "out_of_bounds"
    end
    local existing = _G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(gx, gy, "Moat")
    if existing then
        return existing, "already_moat"
    end
    local Moat = require("objects.Structures.Moat")
    local moat = Moat:new(gx, gy)
    playDigSfx(self)
    return moat
end

function Digger:fillMoat(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "dead"
    end
    gx, gy = math.floor(gx), math.floor(gy)
    local moat = _G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(gx, gy, "Moat")
    if not moat then
        return false, "no_moat"
    end
    moat:fill()
    if _G.DestructionController and _G.DestructionController.destroyAtLocation then
        _G.DestructionController:destroyAtLocation(gx, gy, true, false, true)
    end
    playDigSfx(self)
    return true
end

function Digger:serialize()
    local data = Soldier.serialize(self)
    local q = {}
    if self.diggerQueue then
        for i = 1, #self.diggerQueue do
            local copy = copyTask(self.diggerQueue[i])
            if copy then
                q[#q + 1] = copy
            end
        end
    end
    data.diggerQueue = q
    data.currentTask = copyTask(self.currentTask)
    data.workTimer = self.workTimer or 0
    return data
end

function Digger:load(data)
    Soldier.load(self, data)
    self.diggerQueue = {}
    if type(data.diggerQueue) == "table" then
        for i = 1, #data.diggerQueue do
            local copy = copyTask(data.diggerQueue[i])
            if copy then
                self.diggerQueue[#self.diggerQueue + 1] = copy
            end
        end
    end
    self.currentTask = copyTask(data.currentTask)
    self.workTimer = (type(data.workTimer) == "number" and data.workTimer >= 0) and data.workTimer or 0
    self.currentSapTarget = nil
    if self.isDead or self.toBeDeleted then
        return
    end
    if self.currentTask then
        local task = self.currentTask
        local faceObj = { gx = task.gx, gy = task.gy }
        if task.kind == "undermine" then
            local target = self:resolveSapTarget()
            if not target then
                self:advanceDiggerQueue()
                return
            end
            faceObj = target
            self.state = "Undermining"
        elseif task.kind == "fill_moat" then
            if not isUnfilledMoatAt(task.gx, task.gy) then
                self:advanceDiggerQueue()
                return
            end
            self.state = "Filling moat"
        else
            if isUnfilledMoatAt(task.gx, task.gy) then
                self:advanceDiggerQueue()
                return
            end
            self.state = "Digging moat"
        end
        if task.isWorking then
            self:faceTarget(faceObj)
            self:playDigAnimation()
        elseif task.approachGX ~= nil and task.approachGY ~= nil then
            if self.pathState ~= "Found" and self.pathState ~= "Waiting for path" then
                self:requestPath(task.approachGX, task.approachGY, nil, 0)
            end
        else
            table.insert(self.diggerQueue, 1, task)
            self:advanceDiggerQueue()
        end
    end
end

return Digger
