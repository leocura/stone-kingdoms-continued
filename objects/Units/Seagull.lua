local tileQuads = require("objects.object_quads")
local anim = require("libraries.anim8")

local SHADOW_QUADS = {}

local function angleToDirIndex(angle)
    -- 16 directions, clockwise starting from North
    local norm = (angle % (math.pi * 2))
    local idx = math.floor((norm / (math.pi * 2)) * 16 + 0.5) % 16 + 1
    return idx
end

local Seagull = _G.class("Seagull")
Seagull.static.FLY_ANIMS = {}
Seagull.static.SHADOW_QUADS = SHADOW_QUADS

for i = 1, 16 do
    Seagull.static.FLY_ANIMS[i] = _G.indexQuads("body_seagull_" .. i, 8)
    SHADOW_QUADS[i] = tileQuads["body_seagull_shadow_" .. i .. " (1)"] or tileQuads["body_seagull_shadow_" .. i]
end

function Seagull:initialize(x, y, radius, speed, altitude)
    self.centerX = x or 0
    self.centerY = y or 0
    self.radius = radius or 180
    self.speed = speed or 0.35
    self.altitude = altitude or 90
    self.angle = math.random() * math.pi * 2
    self.x = self.centerX + math.cos(self.angle) * self.radius
    self.y = self.centerY + math.sin(self.angle) * self.radius * 0.55
    self.dirIndex = angleToDirIndex(self.angle + math.pi * 0.5)
    self.animation = anim.newAnimation(Seagull.static.FLY_ANIMS[self.dirIndex], 0.1, nil, "fly_" .. self.dirIndex)
end

function Seagull:update(dt)
    local delta = dt or 0
    self.angle = (self.angle + self.speed * delta) % (math.pi * 2)
    self.x = self.centerX + math.cos(self.angle) * self.radius
    self.y = self.centerY + math.sin(self.angle) * self.radius * 0.55
    local nextDir = angleToDirIndex(self.angle + math.pi * 0.5)
    if nextDir ~= self.dirIndex then
        self.dirIndex = nextDir
        self.animation = anim.newAnimation(Seagull.static.FLY_ANIMS[nextDir], 0.1, nil, "fly_" .. nextDir)
    end
    if self.animation then
        self.animation:update(delta)
    end
end

function Seagull:draw()
    if not love or not love.graphics or not _G.objectAtlas then
        return
    end
    local shadowQuad = SHADOW_QUADS[self.dirIndex]
    if shadowQuad then
        love.graphics.setColor(0, 0, 0, 0.25)
        love.graphics.draw(_G.objectAtlas, shadowQuad, self.x, self.y)
    end
    love.graphics.setColor(1, 1, 1, 1)
    if self.animation then
        self.animation:draw(_G.objectAtlas, self.x, self.y - self.altitude)
    end
end

function Seagull:serialize()
    return {
        centerX = self.centerX,
        centerY = self.centerY,
        radius = self.radius,
        speed = self.speed,
        altitude = self.altitude,
        angle = self.angle,
    }
end

function Seagull.static:deserialize(data)
    local obj = Seagull:new(data.centerX, data.centerY, data.radius, data.speed, data.altitude)
    obj.angle = data.angle or obj.angle
    obj:update(0)
    return obj
end

return Seagull
