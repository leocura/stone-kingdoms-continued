local anim = require("libraries.anim8")

local FLY_ANIMS = {}
for i = 1, 16 do
    FLY_ANIMS[i] = _G.indexQuads("crow_fly_" .. i, 12)
end
local IDLE_ANIM = _G.indexQuads("crow_fly_idle", 16)

local function angleToDirIndex(angle)
    local norm = (angle % (math.pi * 2))
    return math.floor((norm / (math.pi * 2)) * 16 + 0.5) % 16 + 1
end

local Crow = _G.class("Crow")
Crow.static.FLY_ANIMS = FLY_ANIMS
Crow.static.IDLE_ANIM = IDLE_ANIM

function Crow:initialize(x, y, radius, speed, altitude)
    self.centerX = x or 0
    self.centerY = y or 0
    self.radius = radius or 140
    self.speed = speed or 0.42
    self.altitude = altitude or 70
    self.angle = math.random() * math.pi * 2
    self.perched = false
    self.perchTimer = 0
    self.x = self.centerX + math.cos(self.angle) * self.radius
    self.y = self.centerY + math.sin(self.angle) * self.radius * 0.55
    self.dirIndex = angleToDirIndex(self.angle + math.pi * 0.5)
    self.animation = anim.newAnimation(FLY_ANIMS[self.dirIndex], 0.09, nil, "fly_" .. self.dirIndex)
end

function Crow:setPerched(perched, duration)
    self.perched = perched == true
    if self.perched then
        self.perchTimer = duration or 3.0
        self.animation = anim.newAnimation(IDLE_ANIM, 0.14, nil, "idle")
    else
        self.perchTimer = 0
        self.animation = anim.newAnimation(FLY_ANIMS[self.dirIndex], 0.09, nil, "fly_" .. self.dirIndex)
    end
end

function Crow:update(dt)
    local delta = dt or 0
    if self.perched then
        self.perchTimer = self.perchTimer - delta
        if self.perchTimer <= 0 then
            self:setPerched(false)
        end
    else
        self.angle = (self.angle + self.speed * delta) % (math.pi * 2)
        self.x = self.centerX + math.cos(self.angle) * self.radius
        self.y = self.centerY + math.sin(self.angle) * self.radius * 0.55
        local nextDir = angleToDirIndex(self.angle + math.pi * 0.5)
        if nextDir ~= self.dirIndex then
            self.dirIndex = nextDir
            self.animation = anim.newAnimation(FLY_ANIMS[nextDir], 0.09, nil, "fly_" .. nextDir)
        end
    end
    if self.animation then
        self.animation:update(delta)
    end
end

function Crow:draw()
    if not love or not love.graphics or not _G.objectAtlas or not self.animation then
        return
    end
    love.graphics.setColor(1, 1, 1, 1)
    local yOffset = self.perched and 0 or self.altitude
    self.animation:draw(_G.objectAtlas, self.x, self.y - yOffset)
end

function Crow:serialize()
    return {
        centerX = self.centerX,
        centerY = self.centerY,
        radius = self.radius,
        speed = self.speed,
        altitude = self.altitude,
        angle = self.angle,
        perched = self.perched,
        perchTimer = self.perchTimer,
    }
end

function Crow.static:deserialize(data)
    local obj = Crow:new(data.centerX, data.centerY, data.radius, data.speed, data.altitude)
    obj.angle = data.angle or obj.angle
    if data.perched then
        obj:setPerched(true, data.perchTimer)
    end
    obj:update(0)
    return obj
end

return Crow
