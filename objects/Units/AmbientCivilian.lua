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

local AmbientCivilian = _G.class("AmbientCivilian", Unit)
AmbientCivilian.static.WANDER_RADIUS = 12

function AmbientCivilian:initialize(gx, gy, className)
    Unit.initialize(self, gx, gy, className or self.class.name)
    self.anchorGX = gx
    self.anchorGY = gy
    self.offsetX = -5
    self.offsetY = -12
    self.state = "Idle"
    self.facing = "s"
    self.behaviorTimer = 1.5 + math.random() * 3.0
    self.straightWalkSpeed = math.max(1, math.floor(self.straightWalkSpeed * 0.7))
    self.diagonalWalkSpeed = math.max(1, math.floor(self.diagonalWalkSpeed * 0.7))
    local palClass = self.class.PALETTE_CLASS
    if palClass and self.usePallete then
        self:usePallete(2, palClass)
    end
    self:playAnim("idle")
end

function AmbientCivilian:getFacingSuffix()
    return DIR_MAP[self.moveDir] or self.facing or "s"
end

function AmbientCivilian:playAnim(kind, speed, onLoop)
    local anims = self.class.ANIMATIONS
    if not anims then
        return
    end
    local suffix = self:getFacingSuffix()
    local key = anims[kind .. "_" .. suffix] and (kind .. "_" .. suffix) or kind
    local frames = anims[key]
    if not frames then
        frames = anims["idle_" .. suffix] or anims.idle or anims["walk_" .. suffix]
        key = anims["idle_" .. suffix] and ("idle_" .. suffix) or (anims.idle and "idle" or ("walk_" .. suffix))
    end
    if not frames then
        return
    end
    if not self.animation or self.animation.animationIdentifier ~= key then
        self.animation = anim.newAnimation(frames, speed or 0.14, onLoop, key)
    end
end

function AmbientCivilian:pickWanderTarget()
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

function AmbientCivilian:setBurning(burning)
    self.burning = burning == true
    if self.burning then
        self:playAnim("burning_run", 0.08)
    else
        self:playAnim("idle", 0.14)
    end
end

function AmbientCivilian:update()
    if self.dead or self.toBeDeleted then
        return
    end
    if self.pathState == "Waiting for path" then
        self:pathfind()
    elseif self.pathState == "No path" then
        self.state = "Idle"
        self.behaviorTimer = 2.5
    elseif self.state == "Wander" then
        if self.moveDir == "none" then
            self.state = "Idle"
            self.behaviorTimer = 2.5 + math.random() * 4.0
            self:playAnim(self.burning and "burning_run" or "idle", 0.14)
        else
            self.facing = self:getFacingSuffix()
            self:playAnim(self.burning and "burning_run" or "walk", 0.11)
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
            end
        end
    end
end

function AmbientCivilian:animate()
    self:update()
    Unit.animate(self)
end

function AmbientCivilian:die()
    -- Ambient civilians do not decrement player village population
    self.dead = true
    self.toBeDeleted = true
    local anims = self.class.ANIMATIONS
    if anims and (anims.die or anims["burning_dying_" .. self:getFacingSuffix()]) then
        self:playAnim(self.burning and "burning_dying" or "die", 0.12, "pauseAtEnd")
    end
    _G.freeVertexFromTile(self.cx, self.cy, self.previousVertId)
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
end

function AmbientCivilian:serialize()
    local data = Unit.serialize(self)
    data.anchorGX = self.anchorGX
    data.anchorGY = self.anchorGY
    data.state = self.state
    data.facing = self.facing
    data.burning = self.burning or false
    data.behaviorTimer = self.behaviorTimer
    return data
end

function AmbientCivilian.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Unit.load(obj, data)
    obj.anchorGX = data.anchorGX or obj.gx
    obj.anchorGY = data.anchorGY or obj.gy
    obj.state = data.state or "Idle"
    obj.facing = data.facing or "s"
    obj.burning = data.burning == true
    obj.behaviorTimer = data.behaviorTimer or 2.0
    local palClass = self.PALETTE_CLASS
    if palClass and obj.usePallete then
        obj:usePallete(2, palClass)
    end
    obj:playAnim(obj.burning and "burning_run" or "idle", 0.14)
    return obj
end

AmbientCivilian.static.buildDirectional = function(dst, prefix, frameCount, outPrefix)
    outPrefix = outPrefix or prefix
    for _, d in ipairs(COMPASS) do
        dst[outPrefix .. "_" .. d] = _G.indexQuads(prefix .. "_" .. d, frameCount)
    end
    return dst
end

return AmbientCivilian
