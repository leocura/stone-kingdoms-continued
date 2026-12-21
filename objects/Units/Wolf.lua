local Unit = require("objects.Units.Unit")
local Object = require("objects.Object")
local anim = require("libraries.anim8")

local COMPASS = { "n", "ne", "e", "se", "s", "sw", "w", "nw" }
local DIR_MAP = {
    north = "n",
    northeast = "ne",
    east = "e",
    southeast = "se",
    south = "s",
    southwest = "sw",
    west = "w",
    northwest = "nw",
}

local an = {
    die_arrow = _G.indexQuads("body_wolf_die_arrow", 24),
    die_sword = _G.indexQuads("body_wolf_die_sword", 8),
}

for _, d in ipairs(COMPASS) do
    an["idle_" .. d] = _G.indexQuads("body_wolf_idle_" .. d, 13)
    an["walk_" .. d] = _G.indexQuads("body_wolf_walk_" .. d, 16)
    an["run_" .. d] = _G.indexQuads("body_wolf_run_" .. d, 16)
    an["sneak_" .. d] = _G.indexQuads("body_wolf_sneak_" .. d, 16)
    an["howl_" .. d] = _G.indexQuads("body_wolf_howl_" .. d, 8)
    an["pee_" .. d] = _G.indexQuads("body_wolf_pee_" .. d, 3)
    an["attack_" .. d] = _G.indexQuads("body_wolf_attack_" .. d, 28)
end

local Wolf = _G.class("Wolf", Unit)
Wolf.static.ANIMATIONS = an
Wolf.static.WANDER_RADIUS = 10
Wolf.static.IDLE_DURATION = 4.0

function Wolf:initialize(gx, gy)
    Unit.initialize(self, gx, gy, "Wolf")
    self.anchorGX = gx
    self.anchorGY = gy
    self.offsetX = -10
    self.offsetY = -14
    self.health = 45
    self.maxHealth = 45
    self.state = "Idle"
    self.behaviorTimer = 1.5 + math.random() * 3.0
    self.facing = "s"
    self.straightWalkSpeed = math.max(1, math.floor(self.straightWalkSpeed * 0.9))
    self.diagonalWalkSpeed = math.max(1, math.floor(self.diagonalWalkSpeed * 0.9))
    self.animation = anim.newAnimation(an["idle_s"], 0.12, nil, "idle_s")
end

function Wolf:getFacingSuffix()
    return DIR_MAP[self.moveDir] or self.facing or "s"
end

function Wolf:setAnim(key, speed, onLoop)
    local frames = an[key]
    if not frames then
        return
    end
    self.animation = anim.newAnimation(frames, speed or 0.12, onLoop, key)
end

function Wolf:pickWanderTarget()
    local map = _G.state and _G.state.map
    if not map then
        return nil, nil
    end
    local r = self.class.WANDER_RADIUS
    for _ = 1, 8 do
        local tx = self.anchorGX + math.random(-r, r)
        local ty = self.anchorGY + math.random(-r, r)
        if map:isWalkable(tx, ty) then
            return tx, ty
        end
    end
    return nil, nil
end

function Wolf:update()
    if self.dead or self.toBeDeleted then
        return
    end
    if self.pathState == "Waiting for path" then
        self:pathfind()
    elseif self.pathState == "No path" then
        self.state = "Idle"
        self.behaviorTimer = 2.0
    elseif self.state == "Wander" then
        if self.moveDir == "none" then
            self.state = "Idle"
            self.behaviorTimer = 2.0 + math.random() * 3.0
            local roll = math.random(1, 5)
            local key = (roll == 1 and "howl_" or "idle_") .. self:getFacingSuffix()
            self:setAnim(key, roll == 1 and 0.18 or 0.12)
        else
            local suffix = self:getFacingSuffix()
            self.facing = suffix
            local targetKey = "walk_" .. suffix
            if not self.animation or self.animation.animationIdentifier ~= targetKey then
                self:setAnim(targetKey, 0.09)
            end
        end
    else
        self.behaviorTimer = (self.behaviorTimer or 0) - (_G.dt or 0.016)
        if self.behaviorTimer <= 0 then
            local tx, ty = self:pickWanderTarget()
            if tx and ty then
                self:clearPath()
                self:requestPath(tx, ty)
                self.state = "Wander"
            else
                self.behaviorTimer = 2.5
                local key = "howl_" .. self:getFacingSuffix()
                self:setAnim(key, 0.18)
            end
        end
    end
end

function Wolf:animate()
    self:update()
    Unit.animate(self)
end

function Wolf:die(cause)
    self.dead = true
    self.toBeDeleted = true
    local key = cause == "arrow" and "die_arrow" or "die_sword"
    self:setAnim(key, 0.12, "pauseAtEnd")
    _G.freeVertexFromTile(self.cx, self.cy, self.previousVertId)
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
end

function Wolf:serialize()
    local data = Unit.serialize(self)
    data.anchorGX = self.anchorGX
    data.anchorGY = self.anchorGY
    data.state = self.state
    data.facing = self.facing
    data.behaviorTimer = self.behaviorTimer
    data.health = self.health
    data.maxHealth = self.maxHealth
    return data
end

function Wolf.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Unit.load(obj, data)
    obj.anchorGX = data.anchorGX or obj.gx
    obj.anchorGY = data.anchorGY or obj.gy
    obj.state = data.state or "Idle"
    obj.facing = data.facing or "s"
    obj.behaviorTimer = data.behaviorTimer or 2.0
    obj.health = data.health or 45
    obj.maxHealth = data.maxHealth or 45
    obj:setAnim("idle_" .. obj.facing, 0.12)
    return obj
end

return Wolf
