local tileQuads = require("objects.object_quads")
local RenderUtils = require("objects.Controllers.RenderUtils")
local Structure = require("objects.Structure")
local nodeFfi = require("libraries.jumper.core.node_ffi")

local bit = _G.bit or require("bit")

local MOAT_TILE_ASSET = "assets/tiles/generated/moat_trench_tile.png"
local PITCH_TILE_ASSET = "assets/tiles/generated/pitch_ditch_tile.png"
local FIRE_LOOP_ASSETS = {
    "assets/tiles/generated/building_fire_loop_1.png",
    "assets/tiles/generated/building_fire_loop_2.png",
}

local MAX_OIL_DROP_VFX = 32

local OIL_DROP_QUADS = nil
local function getOilDropQuads()
    if OIL_DROP_QUADS then
        return OIL_DROP_QUADS
    end
    if not _G.indexQuads or not _G.objectAtlas then
        return nil
    end
    OIL_DROP_QUADS = {
        oil_drop_type_1 = _G.indexQuads("oil_drop_type_1", 16),
        oil_drop_type_2 = _G.indexQuads("oil_drop_type_2", 16),
    }
    return OIL_DROP_QUADS
end

local FIRE_LOOP_QUADS = nil
local function getFireLoopQuads()
    if FIRE_LOOP_QUADS then
        return FIRE_LOOP_QUADS
    end
    if not _G.indexQuads or not _G.objectAtlas then
        return nil
    end
    FIRE_LOOP_QUADS = _G.indexQuads("anim_boiled_oil_fire", 16)
    return FIRE_LOOP_QUADS
end

local getImage = RenderUtils.loadImageSafe
local worldToScreen = RenderUtils.worldToScreen

local function coordKey(gx, gy)
    return gx .. "," .. gy
end

local DefenseController = _G.class("DefenseController")
DefenseController.static.MOAT_TILE_ASSET = MOAT_TILE_ASSET
DefenseController.static.PITCH_TILE_ASSET = PITCH_TILE_ASSET
DefenseController.static.FIRE_LOOP_ASSETS = FIRE_LOOP_ASSETS

function DefenseController:initialize()
    self.moats = {}
    self.pitchDitches = {}
    self.boilingOilPots = {}
    self.killingPits = {}
    self.gatehouses = {}
    self.drawbridges = {}
    self.siegeLadders = {}
    self.dockedSiegeTowers = {}
    self.oilDropVfx = {}
    self.clock = 0
    self.fireHookRegistered = false
    self:registerFireHook()
end

function DefenseController:registerFireHook()
    if self.fireHookRegistered then
        return
    end
    local arrowCtrl = _G.ArrowController
    if not arrowCtrl or not arrowCtrl.registerFireImpactHook then
        return
    end
    self.fireHookRegistered = true
    local controller = self
    arrowCtrl:registerFireImpactHook(function(impactGX, impactGY, proj)
        controller:handleFireImpact(impactGX, impactGY, proj)
    end)
end

function DefenseController:registerMoat(moat)
    if moat and moat.gx ~= nil and moat.gy ~= nil then
        self.moats[coordKey(moat.gx, moat.gy)] = moat
    end
end

function DefenseController:unregisterMoat(moat)
    if moat and moat.gx ~= nil and moat.gy ~= nil then
        local k = coordKey(moat.gx, moat.gy)
        if self.moats[k] == moat then
            self.moats[k] = nil
        end
    end
end

function DefenseController:getMoatAt(gx, gy)
    local m = self.moats[coordKey(math.floor(gx), math.floor(gy))]
    if m and not m.toBeDeleted and (m.health or 1) > 0 then
        return m
    end
    return nil
end

function DefenseController:registerPitchDitch(ditch)
    if ditch and ditch.gx ~= nil and ditch.gy ~= nil then
        self.pitchDitches[coordKey(ditch.gx, ditch.gy)] = ditch
    end
    self:registerFireHook()
end

function DefenseController:unregisterPitchDitch(ditch)
    if ditch and ditch.gx ~= nil and ditch.gy ~= nil then
        local k = coordKey(ditch.gx, ditch.gy)
        if self.pitchDitches[k] == ditch then
            self.pitchDitches[k] = nil
        end
    end
end

function DefenseController:getPitchDitchAt(gx, gy)
    local d = self.pitchDitches[coordKey(math.floor(gx), math.floor(gy))]
    if d and not d.toBeDeleted and (d.health or 1) > 0 then
        return d
    end
    return nil
end

function DefenseController:registerBoilingOilPot(pot)
    if pot then
        self.boilingOilPots[pot] = true
    end
end

function DefenseController:unregisterBoilingOilPot(pot)
    if pot then
        self.boilingOilPots[pot] = nil
    end
end

function DefenseController:registerKillingPit(pit)
    if pit and pit.gx ~= nil and pit.gy ~= nil then
        self.killingPits[coordKey(pit.gx, pit.gy)] = pit
    end
end

function DefenseController:unregisterKillingPit(pit)
    if pit and pit.gx ~= nil and pit.gy ~= nil then
        local k = coordKey(pit.gx, pit.gy)
        if self.killingPits[k] == pit then
            self.killingPits[k] = nil
        end
    end
end

function DefenseController:registerGatehouse(gate)
    if gate then
        self.gatehouses = self.gatehouses or {}
        self.gatehouses[gate] = true
    end
end

function DefenseController:unregisterGatehouse(gate)
    if gate and self.gatehouses then
        self.gatehouses[gate] = nil
    end
end

function DefenseController:registerDrawbridge(bridge)
    if bridge then
        self.drawbridges[bridge] = true
    end
end

function DefenseController:unregisterDrawbridge(bridge)
    if bridge then
        self.drawbridges[bridge] = nil
    end
end

function DefenseController:syncDrawbridgesForGate(gate)
    if not gate or not self.drawbridges then
        return
    end
    for bridge in pairs(self.drawbridges) do
        if bridge and not bridge.toBeDeleted and bridge.syncWithGatehouse then
            bridge:syncWithGatehouse(gate)
        end
    end
end

function DefenseController:registerSiegeLadder(ladder)
    if ladder then
        self.siegeLadders = self.siegeLadders or {}
        self.siegeLadders[ladder] = true
    end
end

function DefenseController:unregisterSiegeLadder(ladder)
    if ladder and self.siegeLadders then
        self.siegeLadders[ladder] = nil
    end
end

function DefenseController:registerDockedSiegeTower(tower)
    if tower then
        self.dockedSiegeTowers = self.dockedSiegeTowers or {}
        self.dockedSiegeTowers[tower] = true
    end
end

function DefenseController:unregisterDockedSiegeTower(tower)
    if tower and self.dockedSiegeTowers then
        self.dockedSiegeTowers[tower] = nil
    end
end

---Returns any active SiegeLadder or docked SiegeTower providing a ground bridge at (gx, gy).
---@param gx number
---@param gy number
---@return table|nil bridge
function DefenseController:getActiveBridgeAt(gx, gy)
    local tx, ty = math.floor(gx), math.floor(gy)
    if self.siegeLadders then
        for ladder in pairs(self.siegeLadders) do
            if ladder and not ladder.toBeDeleted and ladder.isBridgeActive ~= false
                and (ladder.health or 0) > 0 and ladder.gx == tx and ladder.gy == ty then
                return ladder
            end
        end
    end
    if self.dockedSiegeTowers then
        for tower in pairs(self.dockedSiegeTowers) do
            if tower and not tower.toBeDeleted and not tower.isDead and (tower.health or 0) > 0
                and tower.docked and tower.dockGX == tx and tower.dockGY == ty then
                return tower
            end
        end
    end
    return nil
end

---Returns true if an active SiegeLadder or docked SiegeTower occupies (gx, gy).
---@param gx number
---@param gy number
---@return boolean
function DefenseController:hasActiveBridgeAt(gx, gy)
    return self:getActiveBridgeAt(gx, gy) ~= nil
end

---Zeroes walkingHeight and clears ACCESS_CLIMB_BRIDGE on (gx, gy) when no bridge or stairs remain.
---@param gx number
---@param gy number
---@return boolean restored
function DefenseController:restoreGroundBridgeTile(gx, gy)
    local map = _G.state and _G.state.map
    if not map then
        return false
    end
    local tx, ty = math.floor(gx), math.floor(gy)
    if self:hasActiveBridgeAt(tx, ty) then
        return false
    end
    if _G.allObjectsFromSubclassAtGlobal then
        local structs = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
        for i = 1, #structs do
            local s = structs[i]
            if s and not s.toBeDeleted and s.class and not s.class.IS_WALL_ATTACHMENT
                and (s.class.WALKABLE_HEIGHT or 0) > 0 then
                return false
            end
        end
    end
    if map.setWalkingHeight then
        map:setWalkingHeight(tx, ty, 0)
    end
    if map.getTileAccess and map.setTileAccess then
        local cur = map:getTileAccess(tx, ty) or 0
        local cleared = bit.band(cur, bit.bnot(nodeFfi.ACCESS_CLIMB_BRIDGE))
        if cleared ~= cur then
            map:setTileAccess(tx, ty, cleared)
        end
    end
    return true
end

---Destroys ladders and undocks siege towers attached to a collapsed wall footprint.
---@param structure table
function DefenseController:handleWallDestroyed(structure)
    if not structure or structure.gx == nil or structure.gy == nil then
        return
    end
    local sx, sy = structure.gx, structure.gy
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    local maxX, maxY = sx + w - 1, sy + l - 1

    local laddersToDestroy = {}
    if self.siegeLadders then
        for ladder in pairs(self.siegeLadders) do
            if ladder and not ladder.toBeDeleted and ladder.wallGX ~= nil and ladder.wallGY ~= nil
                and ladder.wallGX >= sx and ladder.wallGX <= maxX
                and ladder.wallGY >= sy and ladder.wallGY <= maxY then
                laddersToDestroy[#laddersToDestroy + 1] = ladder
            end
        end
    end
    for i = 1, #laddersToDestroy do
        local ladder = laddersToDestroy[i]
        if not ladder.toBeDeleted then
            ladder.health = -1
            if _G.BuildingManager and _G.BuildingManager.remove then
                _G.BuildingManager:remove(ladder)
            end
            ladder:destroy()
        end
    end

    local towersToUndock = {}
    if self.dockedSiegeTowers then
        for tower in pairs(self.dockedSiegeTowers) do
            if tower and tower.docked and tower.dockedWallGX ~= nil and tower.dockedWallGY ~= nil
                and tower.dockedWallGX >= sx and tower.dockedWallGX <= maxX
                and tower.dockedWallGY >= sy and tower.dockedWallGY <= maxY then
                towersToUndock[#towersToUndock + 1] = tower
            end
        end
    end
    for i = 1, #towersToUndock do
        local tower = towersToUndock[i]
        if tower.undock then
            tower:undock()
        end
    end
end

---Spawns falling oil drop VFX for a pouring boiling oil pot.
---@param originGX number
---@param originGY number
---@param targetGX number
---@param targetGY number
---@param variant? number 1 or 2
function DefenseController:spawnOilDropVfx(originGX, originGY, targetGX, targetGY, variant)
    if #self.oilDropVfx >= MAX_OIL_DROP_VFX then
        table.remove(self.oilDropVfx, 1)
    end
    local family = (variant == 2) and "oil_drop_type_2" or "oil_drop_type_1"
    self.oilDropVfx[#self.oilDropVfx + 1] = {
        family = family,
        originGX = originGX,
        originGY = originGY,
        targetGX = targetGX,
        targetGY = targetGY,
        age = 0,
        duration = 0.75,
    }
end

---Ignites any unignited pitch ditches within radius of a fire impact (e.g. flaming arrow).
---@param impactGX number
---@param impactGY number
---@param source? table
---@param radius? number
---@return number ignitedCount
function DefenseController:handleFireImpact(impactGX, impactGY, source, radius)
    local r = radius or 1
    local count = 0
    local cx, cy = math.floor(impactGX + 0.5), math.floor(impactGY + 0.5)
    for dx = -r, r do
        for dy = -r, r do
            local ditch = self:getPitchDitchAt(cx + dx, cy + dy)
            if ditch and not ditch.ignited and not ditch.spent and ditch.ignite then
                if ditch:ignite(nil, source) then
                    count = count + 1
                end
            end
        end
    end
    return count
end

function DefenseController:update(dt)
    local delta = dt or _G.dt or 0
    if delta <= 0 then
        return
    end
    self.clock = (self.clock or 0) + delta
    self:registerFireHook()

    if self.gatehouses then
        for gate in pairs(self.gatehouses) do
            if not gate or gate.toBeDeleted or (gate.health or 0) <= 0 then
                self.gatehouses[gate] = nil
            elseif gate.update then
                gate:update(delta)
            end
        end
    end

    if self.drawbridges then
        for bridge in pairs(self.drawbridges) do
            if not bridge or bridge.toBeDeleted or (bridge.health or 0) <= 0 then
                self.drawbridges[bridge] = nil
            elseif bridge.update then
                bridge:update(delta)
            end
        end
    end

    for key, ditch in pairs(self.pitchDitches) do
        if not ditch or ditch.toBeDeleted then
            self.pitchDitches[key] = nil
        elseif ditch.update then
            ditch:update(delta)
        end
    end

    for pot in pairs(self.boilingOilPots) do
        if not pot or pot.toBeDeleted then
            self.boilingOilPots[pot] = nil
        elseif pot.update then
            pot:update(delta)
        end
    end

    for key, pit in pairs(self.killingPits) do
        if not pit or pit.toBeDeleted then
            self.killingPits[key] = nil
        elseif pit.update then
            pit:update(delta)
        end
    end

    if self.siegeLadders then
        for ladder in pairs(self.siegeLadders) do
            if not ladder or ladder.toBeDeleted or (ladder.health or 0) <= 0 then
                self.siegeLadders[ladder] = nil
            elseif ladder.update then
                ladder:update(delta)
            end
        end
    end

    if self.dockedSiegeTowers then
        for tower in pairs(self.dockedSiegeTowers) do
            if not tower or tower.toBeDeleted or tower.isDead or (tower.health or 0) <= 0 or not tower.docked then
                self.dockedSiegeTowers[tower] = nil
                if tower and tower.dockGX ~= nil and tower.dockGY ~= nil then
                    local dx, dy = tower.dockGX, tower.dockGY
                    tower.dockGX, tower.dockGY = nil, nil
                    self:restoreGroundBridgeTile(dx, dy)
                end
            end
        end
    end

    if #self.oilDropVfx > 0 then
        local alive = {}
        for _, vfx in ipairs(self.oilDropVfx) do
            vfx.age = vfx.age + delta
            if vfx.age < vfx.duration then
                alive[#alive + 1] = vfx
            end
        end
        self.oilDropVfx = alive
    end
end

function DefenseController:drawGround()
    if _G.testMode or not _G.state or not love or not love.graphics then
        return
    end
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    love.graphics.setColor(1, 1, 1, 1)
    local halfW = (love.graphics.getWidth() * 0.5) + 96
    local halfH = (love.graphics.getHeight() * 0.5) + 96

    local moatImg = getImage(MOAT_TILE_ASSET)
    if moatImg then
        local mw, mh = moatImg:getWidth(), moatImg:getHeight()
        for key, moat in pairs(self.moats) do
            if moat and not moat.toBeDeleted and (moat.health or 1) > 0 then
                local fx, fy, scale = worldToScreen(moat.gx, moat.gy)
                if fx >= -halfW and fx <= halfW and fy >= -halfH and fy <= halfH then
                    local drawScale = (32 / mw) * scale * 1.06
                    love.graphics.draw(moatImg, fx, fy + 8 * scale, 0, drawScale, drawScale, mw * 0.5, mh * 0.5)
                end
            else
                self.moats[key] = nil
            end
        end
    end

    local pitchImg = getImage(PITCH_TILE_ASSET)
    if pitchImg then
        local pw, ph = pitchImg:getWidth(), pitchImg:getHeight()
        for key, ditch in pairs(self.pitchDitches) do
            if ditch and not ditch.toBeDeleted and (ditch.health or 1) > 0 then
                local fx, fy, scale = worldToScreen(ditch.gx, ditch.gy)
                if fx >= -halfW and fx <= halfW and fy >= -halfH and fy <= halfH then
                    local drawScale = (32 / pw) * scale * 1.06
                    if ditch.spent then
                        love.graphics.setColor(0.35, 0.3, 0.28, 0.85)
                    else
                        love.graphics.setColor(1, 1, 1, 1)
                    end
                    love.graphics.draw(pitchImg, fx, fy + 8 * scale, 0, drawScale, drawScale, pw * 0.5, ph * 0.5)
                end
            else
                self.pitchDitches[key] = nil
            end
        end
    end

    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

function DefenseController:drawVfx()
    if _G.testMode or not _G.state or not love or not love.graphics then
        return
    end
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    love.graphics.setColor(1, 1, 1, 1)
    local halfW = (love.graphics.getWidth() * 0.5) + 96
    local halfH = (love.graphics.getHeight() * 0.5) + 96

    local fireQuads = getFireLoopQuads()
    local atlas = _G.objectAtlas
    local useNativeFire = atlas and fireQuads and #fireQuads > 0
    local fireImg1 = not useNativeFire and getImage(FIRE_LOOP_ASSETS[1]) or nil
    local fireImg2 = not useNativeFire and getImage(FIRE_LOOP_ASSETS[2]) or nil
    local fireFrame = (math.floor((self.clock or 0) * 6) % 2 == 0) and fireImg1 or fireImg2
    for key, ditch in pairs(self.pitchDitches) do
        if ditch and not ditch.toBeDeleted and (ditch.health or 1) > 0 then
            if ditch.ignited then
                local fx, fy, scale = worldToScreen(ditch.gx, ditch.gy)
                if fx >= -halfW and fx <= halfW and fy >= -halfH and fy <= halfH then
                    love.graphics.setColor(1, 1, 1, 0.95)
                    if useNativeFire then
                        local fIdx = (math.floor((self.clock or 0) * 12) % #fireQuads) + 1
                        local quad = fireQuads[fIdx]
                        local _, _, qw, qh = quad:getViewport()
                        love.graphics.draw(atlas, quad, fx, fy + 6 * scale, 0, scale, scale, qw * 0.5, qh * 0.85)
                    elseif fireFrame then
                        local fw, fh = fireFrame:getWidth(), fireFrame:getHeight()
                        local fScale = 0.5 * scale
                        love.graphics.draw(fireFrame, fx, fy + 4 * scale, 0, fScale, fScale, fw * 0.5, fh * 0.85)
                    end
                end
            end
        else
            self.pitchDitches[key] = nil
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
    if #self.oilDropVfx > 0 and atlas then
        local dropQuads = getOilDropQuads()
        if dropQuads then
            for _, vfx in ipairs(self.oilDropVfx) do
                local frames = dropQuads[vfx.family]
                if frames and #frames > 0 then
                    local t = math.min(1, vfx.age / math.max(0.01, vfx.duration))
                    local gx = vfx.originGX + (vfx.targetGX - vfx.originGX) * t
                    local gy = vfx.originGY + (vfx.targetGY - vfx.originGY) * t
                    local fx, fy, scale = worldToScreen(gx, gy)
                    local dropLift = (1 - t) * 48 * scale
                    local idx = math.min(#frames, math.floor(t * #frames) + 1)
                    local quad = frames[idx] or tileQuads["empty"]
                    if quad then
                        local _, _, qw, qh = quad:getViewport()
                        love.graphics.draw(
                            atlas,
                            quad,
                            fx - qw * 0.5 * scale,
                            fy - dropLift - qh * 0.5 * scale,
                            0, scale, scale
                        )
                    end
                end
            end
        end
    end

    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

function DefenseController:draw()
    self:drawGround()
    self:drawVfx()
end

function DefenseController:clear()
    self.moats = {}
    self.pitchDitches = {}
    self.boilingOilPots = {}
    self.killingPits = {}
    self.gatehouses = {}
    self.drawbridges = {}
    self.siegeLadders = {}
    self.dockedSiegeTowers = {}
    self.oilDropVfx = {}
    self.clock = 0
    self.fireHookRegistered = false
end

local instance = DefenseController:new()
return instance
