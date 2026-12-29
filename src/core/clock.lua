-- Fixed-timestep deterministic simulation clock (30 Hz canonical tick rate).
-- Ensures 1x and 10x speeds run identical discrete fixed-dt simulation ticks.

local Clock = {}
Clock.__index = Clock

Clock.SIM_HZ = 30
Clock.SIM_DT = 1 / 30
Clock.DEFAULT_MAX_FRAME_DT = 0.1
Clock.DEFAULT_MAX_SUB_TICKS = 32
Clock.MIN_SPEED = 0
Clock.MAX_SPEED = 10

local ACCUM_EPS = 1e-9

local function clamp(x, lo, hi)
    if x < lo then
        return lo
    end
    if x > hi then
        return hi
    end
    return x
end

---@param opts? table Optional { hz, maxFrameDt, maxSubTicks, speed, paused, tick }
---@return table
function Clock.new(opts)
    local options = opts or {}
    local hz = options.hz or Clock.SIM_HZ
    if type(hz) ~= "number" or hz ~= hz or hz <= 0 then
        error("Clock.new: hz must be a positive number", 2)
    end
    local speed = options.speed
    if type(speed) ~= "number" or speed ~= speed then
        speed = 1
    end
    local tick = options.tick
    if type(tick) ~= "number" or tick ~= tick then
        tick = 0
    end
    local self = {
        hz = hz,
        dt = 1 / hz,
        maxFrameDt = options.maxFrameDt or Clock.DEFAULT_MAX_FRAME_DT,
        maxSubTicks = options.maxSubTicks or Clock.DEFAULT_MAX_SUB_TICKS,
        speed = clamp(speed, Clock.MIN_SPEED, Clock.MAX_SPEED),
        paused = options.paused == true,
        tick = math.max(0, math.floor(tick)),
        accumulator = 0,
        alpha = 0,
    }
    return setmetatable(self, Clock)
end

function Clock:setSpeed(multiplier)
    if type(multiplier) ~= "number" or multiplier ~= multiplier then
        return self.speed
    end
    self.speed = clamp(multiplier, Clock.MIN_SPEED, Clock.MAX_SPEED)
    return self.speed
end

function Clock:getSpeed()
    return self.speed
end

function Clock:setPaused(paused)
    self.paused = paused == true
    return self.paused
end

function Clock:isPaused()
    return self.paused
end

function Clock:getTick()
    return self.tick
end

function Clock:setTick(tick)
    self.tick = math.max(0, math.floor(tick or 0))
    self.accumulator = 0
    self.alpha = 0
end

function Clock:getSimTime()
    return self.tick * self.dt
end

function Clock:getFixedDt()
    return self.dt
end

function Clock:getAlpha()
    return self.alpha
end

function Clock:reset(startTick)
    self.tick = math.max(0, math.floor(startTick or 0))
    self.accumulator = 0
    self.alpha = 0
end

---Advances the accumulator by frameDt (scaled by speed, 0 when paused) and invokes stepFn(fixedDt, tick).
---@param frameDt number Raw elapsed frame time in seconds.
---@param stepFn? fun(dt: number, tick: integer) Fixed-step simulation callback.
---@return integer stepsExecuted, number interpolationAlpha
function Clock:advance(frameDt, stepFn)
    if self.paused or self.speed <= 0 then
        return 0, self.alpha
    end
    local raw = tonumber(frameDt) or 0
    if raw <= 0 or raw ~= raw then
        return 0, self.alpha
    end
    local clamped = clamp(raw, 0, self.maxFrameDt)
    self.accumulator = self.accumulator + clamped * self.speed

    local steps = 0
    local stepDt = self.dt
    local maxSteps = self.maxSubTicks
    while (self.accumulator + ACCUM_EPS) >= stepDt and steps < maxSteps do
        self.accumulator = self.accumulator - stepDt
        if self.accumulator < 0 then
            self.accumulator = 0
        end
        self.tick = self.tick + 1
        steps = steps + 1
        if stepFn then
            stepFn(stepDt, self.tick)
        end
    end

    if steps == maxSteps and self.accumulator > stepDt then
        self.accumulator = self.accumulator % stepDt
    end

    self.alpha = clamp(self.accumulator / stepDt, 0, 1)
    return steps, self.alpha
end

---Runs an exact integer number of deterministic fixed ticks (ideal for headless tests and lockstep replays).
---@param numTicks integer
---@param stepFn? fun(dt: number, tick: integer)
---@return integer ticksExecuted
function Clock:stepExact(numTicks, stepFn)
    local count = math.max(0, math.floor(numTicks or 0))
    local stepDt = self.dt
    for _ = 1, count do
        self.tick = self.tick + 1
        if stepFn then
            stepFn(stepDt, self.tick)
        end
    end
    self.accumulator = 0
    self.alpha = 0
    return count
end

return Clock
