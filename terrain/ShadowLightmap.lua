-- Phase 6: 1-Pass Heightmap Shadow Raymarch Lightmap (16-24 steps, < 0.2 ms target).
-- Generates a world-space lightmap texture (1.0 = sunlit, SHADOW_MIN_LIGHT = plateau shadow)
-- shared by DualGridRenderer and legacy sprite shaders for unified dynamic foot-position tinting.

local Config = require("terrain.TerrainConfig")

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local ShadowLightmap = _G.class("ShadowLightmap")

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function ShadowLightmap:initialize(mapW, mapH)
    self.mapW = 0
    self.mapH = 0
    self.canvas = nil
    self.shader = nil
    self.steps = Config.SHADOW_RAYMARCH_STEPS
    self.maxDist = Config.SHADOW_MAX_DIST
    self.softness = Config.SHADOW_SOFTNESS
    self.minLight = Config.SHADOW_MIN_LIGHT
    self.sunDir = { Config.SUN_DIR[1], Config.SUN_DIR[2], Config.SUN_DIR[3] }
    self._lastElevVersion = -1
    self._dirty = true
    self._lastUpdateMs = 0.0
    if mapW and mapH and mapW > 0 and mapH > 0 then
        self:allocate(mapW, mapH)
    end
end

function ShadowLightmap:allocate(mapW, mapH)
    self:clear()
    self.mapW = max(1, floor(mapW))
    self.mapH = max(1, floor(mapH))
    self._dirty = true
    self._lastElevVersion = -1
    if not _G.testMode and love and love.graphics and love.graphics.newCanvas then
        -- Match map dimensions up to 512x512 so 1-pass raymarch stays well under 0.2 ms
        local lw = min(512, max(16, self.mapW))
        local lh = min(512, max(16, self.mapH))
        local okC, canvas = pcall(love.graphics.newCanvas, lw, lh, { format = "rgba8" })
        if okC and canvas then
            if canvas.setFilter then
                canvas:setFilter("linear", "linear")
            end
            if canvas.setWrap then
                canvas:setWrap("clamp", "clamp")
            end
            self.canvas = canvas
        end
        local okSh, sh = pcall(love.graphics.newShader, "shaders/shadow_raymarch.glsl")
        if okSh and sh then
            self.shader = sh
        end
    end
    return self
end

function ShadowLightmap:setSunDirection(sx, sy, sz)
    local len = sqrt(sx * sx + sy * sy + sz * sz)
    if len <= 1e-6 then
        return false
    end
    local nx, ny, nz = sx / len, sy / len, sz / len
    if nx ~= self.sunDir[1] or ny ~= self.sunDir[2] or nz ~= self.sunDir[3] then
        self.sunDir[1], self.sunDir[2], self.sunDir[3] = nx, ny, nz
        self._dirty = true
        return true
    end
    return false
end

function ShadowLightmap:setSteps(steps)
    local s = clamp(floor(steps or Config.SHADOW_RAYMARCH_STEPS), 16, 24)
    if s ~= self.steps then
        self.steps = s
        self._dirty = true
    end
    return self.steps
end

function ShadowLightmap:markDirty()
    self._dirty = true
end

function ShadowLightmap:getTexture()
    return self.canvas
end

function ShadowLightmap:getLastUpdateMs()
    return self._lastUpdateMs
end

local function trySend(sh, name, value)
    if sh.hasUniform and sh:hasUniform(name) then
        sh:send(name, value)
    elseif not sh.hasUniform then
        pcall(sh.send, sh, name, value)
    end
end

-- Executes the 1-pass GPU shadow raymarch whenever terrain elevation or sun direction changed.
-- Returns updated (bool), elapsedMs (number).
function ShadowLightmap:update(terrainGrid, controlMapTex, force)
    if not terrainGrid then
        return false, 0.0
    end
    local elevVer = terrainGrid.getElevationVersion and terrainGrid:getElevationVersion() or 0
    if not force and not self._dirty and elevVer == self._lastElevVersion then
        return false, 0.0
    end
    self._lastElevVersion = elevVer
    self._dirty = false

    if _G.testMode or not love or not love.graphics or not self.canvas or not self.shader or not controlMapTex then
        return false, 0.0
    end

    local t0 = (love.timer and love.timer.getTime) and love.timer.getTime() or 0.0
    local prevCanvas = love.graphics.getCanvas()
    local prevShader = love.graphics.getShader()
    local prevDepthMode, prevDepthWrite = love.graphics.getDepthMode()

    love.graphics.setCanvas(self.canvas)
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setDepthMode()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(self.shader)

    local sh = self.shader
    trySend(sh, "u_controlMap", controlMapTex)
    trySend(sh, "u_mapSize", { self.mapW, self.mapH })
    trySend(sh, "u_lightmapSize", { self.canvas:getWidth(), self.canvas:getHeight() })
    trySend(sh, "u_elevNormMin", Config.ELEVATION_NORM_MIN)
    trySend(sh, "u_elevNormMax", Config.ELEVATION_NORM_MAX)
    trySend(sh, "u_sunDir", self.sunDir)
    trySend(sh, "u_shadowSteps", self.steps)
    trySend(sh, "u_shadowMaxDist", self.maxDist)
    trySend(sh, "u_shadowSoftness", self.softness)
    trySend(sh, "u_shadowMinLight", self.minLight)

    love.graphics.setBlendMode("replace")
    love.graphics.rectangle("fill", 0, 0, self.canvas:getWidth(), self.canvas:getHeight())

    love.graphics.pop()
    love.graphics.setShader(prevShader)
    love.graphics.setCanvas(prevCanvas)
    if prevDepthMode then
        love.graphics.setDepthMode(prevDepthMode, prevDepthWrite)
    end

    local t1 = (love.timer and love.timer.getTime) and love.timer.getTime() or t0
    self._lastUpdateMs = (t1 - t0) * 1000.0
    return true, self._lastUpdateMs
end

-- Exact CPU parity mirror of shaders/shadow_raymarch.glsl for unit tests & headless foot-position tinting.
function ShadowLightmap:computeCpuShadow(terrainGrid, wx, wy)
    if not terrainGrid or terrainGrid.mapW <= 0 or terrainGrid.mapH <= 0 then
        return 1.0
    end
    local sx, sy, sz = self.sunDir[1], self.sunDir[2], self.sunDir[3]
    local horizLen = sqrt(sx * sx + sy * sy)
    if horizLen < 1e-4 or sz <= 0.01 then
        return 1.0
    end

    local startH = terrainGrid.sample_height and terrainGrid:sample_height(wx, wy)
        or terrainGrid:sample_height_and_grad(wx, wy)
    local stepDirX = sx / horizLen
    local stepDirY = sy / horizLen
    local slopePerTile = sz / horizLen
    local steps = clamp(floor(self.steps), 16, 24)
    local stepDist = max(0.2, self.maxDist / steps)
    local softScale = max(0.02, self.softness)
    local mapW, mapH = terrainGrid.mapW, terrainGrid.mapH
    local shadow = 1.0

    for i = 1, steps do
        local dist = i * stepDist
        local sampleX = wx + stepDirX * dist
        local sampleY = wy + stepDirY * dist
        if sampleX < 0.0 or sampleY < 0.0 or sampleX > mapW or sampleY > mapH then
            break
        end
        local rayH = startH + dist * slopePerTile
        local occH = terrainGrid.sample_height and terrainGrid:sample_height(sampleX, sampleY)
            or terrainGrid:sample_height_and_grad(sampleX, sampleY)
        local diff = occH - rayH
        if diff > 0.02 then
            local penumbra = clamp(1.0 - diff / (softScale * max(1.0, dist * 0.45)), 0.0, 1.0)
            if penumbra < shadow then
                shadow = penumbra
            end
            if shadow <= 0.001 then
                shadow = 0.0
                break
            end
        end
    end

    local minL = clamp(self.minLight, 0.0, 1.0)
    return minL + (1.0 - minL) * shadow
end

function ShadowLightmap:clear()
    if self.canvas and self.canvas.release then
        pcall(self.canvas.release, self.canvas)
    end
    if self.shader and self.shader.release then
        pcall(self.shader.release, self.shader)
    end
    self.canvas = nil
    self.shader = nil
    self.mapW = 0
    self.mapH = 0
    self._dirty = true
    self._lastElevVersion = -1
end

return ShadowLightmap
