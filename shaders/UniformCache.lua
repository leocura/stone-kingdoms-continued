-- Per-shader uniform presence cache, dirty-value deduplication, reusable vector buffers,
-- and log-once error reporting (eliminates per-frame closures, vector table churn, and silent pcalls).

local unpackFn = _G.unpack or table.unpack

local UniformCache = {}
UniformCache.__index = UniformCache

local function defaultLogger(msg)
    print(msg)
end

function UniformCache.new(shader, label, logger)
    return setmetatable({
        shader = shader,
        label = label or "shader",
        logger = logger or defaultLogger,
        hasCache = {},
        lastScalar = {},
        vec2Bufs = {},
        lastVec2X = {},
        lastVec2Y = {},
        vec3Bufs = {},
        lastVec3X = {},
        lastVec3Y = {},
        lastVec3Z = {},
        lastArrays = {},
        loggedErrors = {},
        sendCount = 0,
        skipCount = 0,
        errorCount = 0,
    }, UniformCache)
end

function UniformCache:getShader()
    return self.shader
end

function UniformCache:hasUniform(name)
    local cached = self.hasCache[name]
    if cached ~= nil then
        return cached
    end
    local sh = self.shader
    if not sh or not sh.send then
        self.hasCache[name] = false
        return false
    end
    local exists = true
    if sh.hasUniform then
        local ok, res = pcall(sh.hasUniform, sh, name)
        exists = ok and (res == true) or false
    end
    self.hasCache[name] = exists
    return exists
end

function UniformCache:_reportError(name, err)
    self.errorCount = self.errorCount + 1
    if not self.loggedErrors[name] then
        self.loggedErrors[name] = true
        self.logger(string.format(
            "[UniformCache] Failed to send uniform '%s' on %s: %s",
            tostring(name), tostring(self.label), tostring(err)
        ))
    end
end

function UniformCache:_rawSend(name, value)
    local ok, err = pcall(self.shader.send, self.shader, name, value)
    if ok then
        self.sendCount = self.sendCount + 1
        return true
    end
    self:_reportError(name, err)
    return false
end

function UniformCache:send(name, value)
    if value == nil or not self:hasUniform(name) then
        return false
    end
    self.lastScalar[name] = value
    return self:_rawSend(name, value)
end

function UniformCache:sendIfChanged(name, value)
    if value == nil or not self:hasUniform(name) then
        return false
    end
    -- Tables are mutable; always send unless callers use sendVec2IfChanged/sendVec3IfChanged/sendArrayIfChanged
    if type(value) ~= "table" and self.lastScalar[name] == value then
        self.skipCount = self.skipCount + 1
        return false
    end
    if self:_rawSend(name, value) then
        if type(value) ~= "table" then
            self.lastScalar[name] = value
        end
        return true
    end
    return false
end

function UniformCache:sendVec2IfChanged(name, x, y)
    if x == nil or y == nil or not self:hasUniform(name) then
        return false
    end
    if self.lastVec2X[name] == x and self.lastVec2Y[name] == y then
        self.skipCount = self.skipCount + 1
        return false
    end
    local buf = self.vec2Bufs[name]
    if not buf then
        buf = { x, y }
        self.vec2Bufs[name] = buf
    else
        buf[1] = x
        buf[2] = y
    end
    if self:_rawSend(name, buf) then
        self.lastVec2X[name] = x
        self.lastVec2Y[name] = y
        return true
    end
    return false
end

function UniformCache:sendVec3IfChanged(name, x, y, z)
    if x == nil or y == nil or z == nil or not self:hasUniform(name) then
        return false
    end
    if self.lastVec3X[name] == x and self.lastVec3Y[name] == y and self.lastVec3Z[name] == z then
        self.skipCount = self.skipCount + 1
        return false
    end
    local buf = self.vec3Bufs[name]
    if not buf then
        buf = { x, y, z }
        self.vec3Bufs[name] = buf
    else
        buf[1] = x
        buf[2] = y
        buf[3] = z
    end
    if self:_rawSend(name, buf) then
        self.lastVec3X[name] = x
        self.lastVec3Y[name] = y
        self.lastVec3Z[name] = z
        return true
    end
    return false
end

function UniformCache:sendArrayIfChanged(name, arr)
    if type(arr) ~= "table" or #arr == 0 or not self:hasUniform(name) then
        return false
    end
    local n = #arr
    local prev = self.lastArrays[name]
    if prev and #prev == n then
        local same = true
        for i = 1, n do
            if prev[i] ~= arr[i] then
                same = false
                break
            end
        end
        if same then
            self.skipCount = self.skipCount + 1
            return false
        end
    end
    local ok, err = pcall(self.shader.send, self.shader, name, unpackFn(arr, 1, n))
    if ok then
        self.sendCount = self.sendCount + 1
        if not prev then
            prev = {}
            self.lastArrays[name] = prev
        end
        for i = 1, n do
            prev[i] = arr[i]
        end
        for i = n + 1, #prev do
            prev[i] = nil
        end
        return true
    end
    self:_reportError(name, err)
    return false
end

function UniformCache:invalidate()
    self.lastScalar = {}
    self.lastVec2X = {}
    self.lastVec2Y = {}
    self.lastVec3X = {}
    self.lastVec3Y = {}
    self.lastVec3Z = {}
    self.lastArrays = {}
end

function UniformCache:getStats()
    return {
        sends = self.sendCount,
        skips = self.skipCount,
        errors = self.errorCount,
    }
end

return UniformCache
