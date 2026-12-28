local StructureStats = require("objects.Combat.StructureStats")
local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local PITCH_TILE_ASSET = "assets/tiles/generated/pitch_ditch_tile.png"
local DEFAULT_BURN_DURATION = 12.0
local DEFAULT_DPS = 24
local BURN_TICK_INTERVAL = 0.5
local SPREAD_DELAY = 0.25
local DAMAGE_RADIUS = 0.9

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

local PitchDitch = _G.class("PitchDitch", Structure)
PitchDitch.static.WIDTH = 1
PitchDitch.static.LENGTH = 1
PitchDitch.static.HEIGHT = 0
PitchDitch.static.DESTRUCTIBLE = true
PitchDitch.static.FRIENDLY_FIRE = true
PitchDitch.static.WARNING_TEXT = "Warning: Ignited pitch burns ALL ground units, including friendlies!"
PitchDitch.static.TILE_ASSET = PITCH_TILE_ASSET
PitchDitch.static.DEFAULT_BURN_DURATION = DEFAULT_BURN_DURATION
PitchDitch.static.DEFAULT_DPS = DEFAULT_DPS

function PitchDitch:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "PitchDitch")
    self.health = StructureStats.getHealth("PitchDitch", 50)
    self.maxHealth = self.health
    self.tile = tileQuads["empty"]
    self.tileAsset = PITCH_TILE_ASSET
    self.ignited = false
    self.spent = false
    self.burnDuration = DEFAULT_BURN_DURATION
    self.burnTimer = 0
    self.dps = DEFAULT_DPS
    self.burnTickAccum = 0
    self.spreadPending = false
    self.spreadTimer = 0
    if _G.state and _G.state.map then
        _G.state.map:setWalkable(self.gx, self.gy, 0)
    end
    local dc = getDefenseController()
    if dc and dc.registerPitchDitch then
        dc:registerPitchDitch(self)
    end
    Structure.render(self)
end

function PitchDitch:ignite(duration, source)
    if self.ignited or self.spent or self.toBeDeleted then
        return false
    end
    self.ignited = true
    self.burnTimer = duration or self.burnDuration or DEFAULT_BURN_DURATION
    self.burnTickAccum = 0
    self.spreadPending = true
    self.spreadTimer = SPREAD_DELAY
    self.ignitedBy = source
    if _G.playSfx and _G.fx and _G.fx["ignite_pitch"] then
        _G.playSfx(self, _G.fx["ignite_pitch"])
    end
    return true
end

function PitchDitch:extinguish(markSpent)
    if not self.ignited then
        if markSpent then
            self.spent = true
        end
        return false
    end
    self.ignited = false
    self.burnTimer = 0
    self.spreadPending = false
    self.spreadTimer = 0
    self.burnTickAccum = 0
    self.ignitedBy = nil
    if markSpent then
        self.spent = true
    end
    if _G.playSfx and _G.fx and _G.fx["fireout1"] then
        _G.playSfx(self, _G.fx["fireout1"])
    end
    return true
end

function PitchDitch:spreadFire()
    local dc = getDefenseController()
    if not dc or not dc.getPitchDitchAt then
        return 0
    end
    local count = 0
    for dx = -1, 1 do
        for dy = -1, 1 do
            if not (dx == 0 and dy == 0) then
                local neighbor = dc:getPitchDitchAt(self.gx + dx, self.gy + dy)
                if neighbor and not neighbor.ignited and not neighbor.spent then
                    if neighbor:ignite(neighbor.burnDuration, self.ignitedBy) then
                        count = count + 1
                    end
                end
            end
        end
    end
    return count
end

function PitchDitch:applyBurnDamage(tickDamage)
    local combatants = _G.state and _G.state.combatants
    if not combatants then
        return 0
    end
    local hits = 0
    local r2 = DAMAGE_RADIUS * DAMAGE_RADIUS
    local map = _G.state and _G.state.map
    local snapshot = {}
    for i = 1, #combatants do
        snapshot[i] = combatants[i]
    end
    for i = 1, #snapshot do
        local unit = snapshot[i]
        if unit and not unit.toBeDeleted and not unit.isDead and unit.takeDamage then
            local dx = (unit.gx or 0) - self.gx
            local dy = (unit.gy or 0) - self.gy
            if dx * dx + dy * dy <= r2 then
                local tx, ty
                if unit.getTileCoords then
                    tx, ty = unit:getTileCoords()
                else
                    tx, ty = math.floor(unit.gx), math.floor(unit.gy)
                end
                local wh = (map and map.getWalkingHeight)
                    and map:getWalkingHeight(tx, ty) or 0
                if wh <= 0 then
                    unit:takeDamage(tickDamage, self.ignitedBy or self)
                    hits = hits + 1
                end
            end
        end
    end
    return hits
end

function PitchDitch:update(dt)
    if not self.ignited or self.toBeDeleted then
        return
    end
    local delta = dt or _G.dt or 0
    if delta <= 0 then
        return
    end

    if self.spreadPending then
        self.spreadTimer = self.spreadTimer - delta
        if self.spreadTimer <= 0 then
            self.spreadPending = false
            self:spreadFire()
        end
    end

    self.burnTickAccum = (self.burnTickAccum or 0) + delta
    local tickDamage = math.max(1, math.floor((self.dps or DEFAULT_DPS) * BURN_TICK_INTERVAL + 0.5))
    while self.burnTickAccum >= BURN_TICK_INTERVAL do
        self.burnTickAccum = self.burnTickAccum - BURN_TICK_INTERVAL
        self:applyBurnDamage(tickDamage)
    end

    self.burnTimer = (self.burnTimer or 0) - delta
    if self.burnTimer <= 0 then
        self:extinguish(true)
    end
end

function PitchDitch:destroy()
    local dc = getDefenseController()
    if dc and dc.unregisterPitchDitch then
        dc:unregisterPitchDitch(self)
    end
    Structure.destroy(self)
end

function PitchDitch:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.ignited = self.ignited == true
    data.spent = self.spent == true
    data.burnDuration = self.burnDuration or DEFAULT_BURN_DURATION
    data.burnTimer = self.burnTimer or 0
    data.dps = self.dps or DEFAULT_DPS
    data.burnTickAccum = self.burnTickAccum or 0
    data.spreadPending = self.spreadPending == true
    data.spreadTimer = self.spreadTimer or 0
    if self.ignited and self.ignitedBy ~= nil then
        if type(self.ignitedBy) == "table" and self.ignitedBy.id
            and _G.state and _G.state.serializeObject then
            local ok, ref = pcall(_G.state.serializeObject, _G.state, self.ignitedBy)
            data.ignitedBy = ok and ref or nil
        elseif type(self.ignitedBy) == "string" or type(self.ignitedBy) == "number" then
            data.ignitedBy = self.ignitedBy
        end
    end
    return data
end

function PitchDitch:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.tile = tileQuads["empty"]
    self.tileAsset = PITCH_TILE_ASSET
    self.ignited = data.ignited == true
    self.spent = data.spent == true
    self.burnDuration = data.burnDuration or DEFAULT_BURN_DURATION
    self.burnTimer = data.burnTimer or 0
    self.dps = data.dps or DEFAULT_DPS
    self.burnTickAccum = data.burnTickAccum or 0
    self.spreadPending = data.spreadPending == true
    self.spreadTimer = data.spreadTimer or 0
    self.ignitedBy = nil
    if self.ignited and data.ignitedBy ~= nil then
        if type(data.ignitedBy) == "table" and (data.ignitedBy._ref or data.ignitedBy.id)
            and _G.state and _G.state.dereferenceObject then
            local ok, srcObj = pcall(_G.state.dereferenceObject, _G.state, data.ignitedBy)
            self.ignitedBy = ok and srcObj or nil
        elseif type(data.ignitedBy) == "string" or type(data.ignitedBy) == "number" then
            self.ignitedBy = data.ignitedBy
        end
    end
    if _G.state and _G.state.map and _G.state.map.setWalkable then
        _G.state.map:setWalkable(self.gx, self.gy, 0)
    end
    local dc = getDefenseController()
    if dc and dc.registerPitchDitch then
        dc:registerPitchDitch(self)
    end
    Structure.render(self)
end

function PitchDitch.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return PitchDitch
