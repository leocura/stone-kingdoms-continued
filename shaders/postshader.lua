--[[
The MIT License (MIT)

Copyright (c) 2014 Marcus Ihde

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]
-- Edited to only include tiltshift (lazy GPU resource initialization)
local UniformCache = require("shaders.UniformCache")
local TerrainPipeline = require("terrain.TerrainPipeline")

_G.LOVE_POSTSHADER_BUFFER_RENDER = nil
_G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH = nil
_G.LOVE_POSTSHADER_BUFFER_BACK = nil
_G.LOVE_POSTSHADER_LAST_BUFFER = nil

_G.LOVE_POSTSHADER_BLURV = nil
_G.LOVE_POSTSHADER_BLURH = nil
_G.LOVE_POSTSHADER_TILT_SHIFT = nil

local blurVCache = nil
local blurHCache = nil
local tiltShiftCache = nil

local LOVE_POSTSHADER_POST_GRADE = nil
local LOVE_POSTSHADER_POST_GRADE_CACHE = nil
local LOVE_POSTSHADER_LUTS = nil

local renderTargetSpec = { nil, depth = true }

local SEASONAL_LUT_PATHS = {
    Winter = "assets/tiles/terrain_v2_lut_winter.png",
    Spring = "assets/tiles/terrain_v2_lut_spring.png",
    Summer = "assets/tiles/terrain_v2_lut_summer.png",
    Autumn = "assets/tiles/terrain_v2_lut_autumn.png",
}

local function safeRelease(resource)
    if resource and type(resource) ~= "boolean" and resource.release then
        resource:release()
    end
end

local function getCanvasPixelDimensions(canvas)
    if canvas and canvas.getPixelDimensions then
        return canvas:getPixelDimensions()
    end
    if canvas and canvas.getDimensions then
        return canvas:getDimensions()
    end
    if love and love.graphics and love.graphics.getPixelDimensions then
        return love.graphics.getPixelDimensions()
    end
    return love.graphics.getWidth(), love.graphics.getHeight()
end

local function ensureBuffers()
    if _G.LOVE_POSTSHADER_BUFFER_RENDER and _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH and _G.LOVE_POSTSHADER_BUFFER_BACK then
        return true
    end
    if not love or not love.graphics or not love.graphics.newCanvas then
        return false
    end
    if not _G.LOVE_POSTSHADER_BUFFER_RENDER then
        _G.LOVE_POSTSHADER_BUFFER_RENDER = love.graphics.newCanvas()
    end
    if not _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH then
        _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH = love.graphics.newCanvas()
    end
    if not _G.LOVE_POSTSHADER_BUFFER_BACK then
        _G.LOVE_POSTSHADER_BUFFER_BACK = love.graphics.newCanvas()
    end
    return true
end

local function ensureTiltshiftShaders()
    if _G.LOVE_POSTSHADER_BLURV and _G.LOVE_POSTSHADER_BLURH and _G.LOVE_POSTSHADER_TILT_SHIFT then
        return true
    end
    if not love or not love.graphics or not love.graphics.newShader then
        return false
    end
    if not _G.LOVE_POSTSHADER_BLURV then
        _G.LOVE_POSTSHADER_BLURV = love.graphics.newShader("shaders/blurv.glsl")
        blurVCache = UniformCache.new(_G.LOVE_POSTSHADER_BLURV, "postshader.blurv")
    end
    if not _G.LOVE_POSTSHADER_BLURH then
        _G.LOVE_POSTSHADER_BLURH = love.graphics.newShader("shaders/blurh.glsl")
        blurHCache = UniformCache.new(_G.LOVE_POSTSHADER_BLURH, "postshader.blurh")
    end
    if not _G.LOVE_POSTSHADER_TILT_SHIFT then
        _G.LOVE_POSTSHADER_TILT_SHIFT = love.graphics.newShader("shaders/tiltshift.glsl")
        tiltShiftCache = UniformCache.new(_G.LOVE_POSTSHADER_TILT_SHIFT, "postshader.tiltshift")
    end
    return true
end

love.postshader = {}

love.postshader.init = function()
    local okBuf = ensureBuffers()
    local okSh = ensureTiltshiftShaders()
    return okBuf and okSh
end

love.postshader.isInitialized = function()
    return _G.LOVE_POSTSHADER_BUFFER_RENDER ~= nil
        and _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH ~= nil
        and _G.LOVE_POSTSHADER_BUFFER_BACK ~= nil
end

love.postshader.release = function()
    safeRelease(_G.LOVE_POSTSHADER_BUFFER_RENDER)
    safeRelease(_G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH)
    safeRelease(_G.LOVE_POSTSHADER_BUFFER_BACK)
    safeRelease(_G.LOVE_POSTSHADER_BLURV)
    safeRelease(_G.LOVE_POSTSHADER_BLURH)
    safeRelease(_G.LOVE_POSTSHADER_TILT_SHIFT)
    safeRelease(LOVE_POSTSHADER_POST_GRADE)
    if type(LOVE_POSTSHADER_LUTS) == "table" then
        for _, img in pairs(LOVE_POSTSHADER_LUTS) do
            safeRelease(img)
        end
    end

    _G.LOVE_POSTSHADER_BUFFER_RENDER = nil
    _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH = nil
    _G.LOVE_POSTSHADER_BUFFER_BACK = nil
    _G.LOVE_POSTSHADER_LAST_BUFFER = nil
    renderTargetSpec[1] = nil

    _G.LOVE_POSTSHADER_BLURV = nil
    _G.LOVE_POSTSHADER_BLURH = nil
    _G.LOVE_POSTSHADER_TILT_SHIFT = nil
    blurVCache = nil
    blurHCache = nil
    tiltShiftCache = nil

    LOVE_POSTSHADER_POST_GRADE = nil
    LOVE_POSTSHADER_POST_GRADE_CACHE = nil
    LOVE_POSTSHADER_LUTS = nil
end

love.postshader.setBuffer = function(path, depthClear)
    if not ensureBuffers() then
        return
    end
    if path == "back" then
        love.graphics.setCanvas(_G.LOVE_POSTSHADER_BUFFER_BACK)
    else
        renderTargetSpec[1] = _G.LOVE_POSTSHADER_BUFFER_RENDER
        love.graphics.setCanvas(renderTargetSpec)
    end
    local clearDepth = depthClear
    if clearDepth == nil then
        if TerrainPipeline and TerrainPipeline.getDepthClearValue then
            clearDepth = TerrainPipeline:getDepthClearValue(_G.state)
        else
            clearDepth = 1.0
        end
    end
    local r, g, b, a = love.graphics.getBackgroundColor()
    love.graphics.clear(r, g, b, a, false, clearDepth)
    _G.LOVE_POSTSHADER_LAST_BUFFER = love.graphics.getCanvas()
end

local function resetDepthMode()
    if love and love.graphics and love.graphics.setDepthMode then
        love.graphics.setDepthMode()
    end
end

love.postshader.addTiltshift = function(steps)
    if not ensureBuffers() or not ensureTiltshiftShaders() then
        return
    end
    _G.LOVE_POSTSHADER_LAST_BUFFER = love.graphics.getCanvas()

    resetDepthMode()
    love.graphics.setCanvas(_G.LOVE_POSTSHADER_BUFFER_BACK)
    love.graphics.setBlendMode("alpha")

    -- Blur Shader (reuses cached vec2 buffers and skips unchanged uniforms)
    local w, h = getCanvasPixelDimensions(_G.LOVE_POSTSHADER_BUFFER_RENDER)
    blurVCache:sendVec2IfChanged("screen", w, h)
    blurHCache:sendVec2IfChanged("screen", w, h)
    blurVCache:sendIfChanged("steps", steps)
    blurHCache:sendIfChanged("steps", steps)

    love.graphics.setShader(_G.LOVE_POSTSHADER_BLURV)
    love.graphics.draw(_G.LOVE_POSTSHADER_BUFFER_RENDER)

    love.graphics.setCanvas(_G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH)
    love.graphics.setShader(_G.LOVE_POSTSHADER_BLURH)
    love.graphics.draw(_G.LOVE_POSTSHADER_BUFFER_BACK)

    love.graphics.setCanvas(_G.LOVE_POSTSHADER_BUFFER_BACK)
    tiltShiftCache:sendIfChanged("imgBuffer", _G.LOVE_POSTSHADER_BUFFER_RENDER)
    love.graphics.setShader(_G.LOVE_POSTSHADER_TILT_SHIFT)
    love.graphics.draw(_G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH)

    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas(_G.LOVE_POSTSHADER_LAST_BUFFER)
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(_G.LOVE_POSTSHADER_BUFFER_BACK)
end

love.postshader.draw = function()
    if _G.LOVE_POSTSHADER_LAST_BUFFER then
        resetDepthMode()
        love.graphics.setBackgroundColor(26 / 255, 26 / 255, 26 / 255, 1)
        love.graphics.setBlendMode("alpha")
        love.graphics.setCanvas()
        love.graphics.setShader()
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(_G.LOVE_POSTSHADER_LAST_BUFFER)
    end
end


local function ensurePostGradeResources()
    if LOVE_POSTSHADER_POST_GRADE == nil then
        local okSh, sh = pcall(love.graphics.newShader, "shaders/post_grade.glsl")
        LOVE_POSTSHADER_POST_GRADE = okSh and sh or false
        if LOVE_POSTSHADER_POST_GRADE then
            LOVE_POSTSHADER_POST_GRADE_CACHE = UniformCache.new(LOVE_POSTSHADER_POST_GRADE, "postshader.post_grade")
        end
    end
    if LOVE_POSTSHADER_LUTS == nil then
        LOVE_POSTSHADER_LUTS = {}
        for season, path in pairs(SEASONAL_LUT_PATHS) do
            local okImg, img = pcall(love.graphics.newImage, path)
            if okImg and img then
                if img.setFilter then img:setFilter("linear", "linear") end
                if img.setWrap then img:setWrap("clamp", "clamp") end
                LOVE_POSTSHADER_LUTS[season] = img
            end
        end
    end
end

love.postshader.applyPostGrade = function(seasonName, snowAmount)
    if not _G.LOVE_POSTSHADER_LAST_BUFFER then
        return
    end
    ensurePostGradeResources()
    resetDepthMode()
    love.graphics.setBackgroundColor(26 / 255, 26 / 255, 26 / 255, 1)
    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas()
    love.graphics.setColor(1, 1, 1, 1)
    if LOVE_POSTSHADER_POST_GRADE and LOVE_POSTSHADER_POST_GRADE_CACHE then
        local sh = LOVE_POSTSHADER_POST_GRADE
        local uc = LOVE_POSTSHADER_POST_GRADE_CACHE
        local lut = LOVE_POSTSHADER_LUTS and LOVE_POSTSHADER_LUTS[seasonName or "Spring"]
        local snow = tonumber(snowAmount) or 0.0
        uc:sendIfChanged("u_hasLut", lut and 1.0 or 0.0)
        if lut then
            uc:sendIfChanged("u_lutTex", lut)
        end
        uc:sendIfChanged("u_lutStrength", 0.55)
        uc:sendIfChanged("u_exposure", 1.04)
        uc:sendIfChanged("u_hazeStrength", 0.03)
        uc:sendVec3IfChanged(
            "u_hazeColor",
            0.74 + 0.14 * snow,
            0.79 + 0.12 * snow,
            0.86 + 0.10 * snow
        )
        love.graphics.setShader(sh)
        love.graphics.draw(_G.LOVE_POSTSHADER_LAST_BUFFER)
        love.graphics.setShader()
    else
        love.graphics.setShader()
        love.graphics.draw(_G.LOVE_POSTSHADER_LAST_BUFFER)
    end
end

love.postshader.refreshScreenSize = function()
    if not _G.LOVE_POSTSHADER_BUFFER_RENDER
        and not _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH
        and not _G.LOVE_POSTSHADER_BUFFER_BACK then
        return
    end
    if _G.LOVE_POSTSHADER_BUFFER_RENDER and _G.LOVE_POSTSHADER_BUFFER_RENDER.release then
        _G.LOVE_POSTSHADER_BUFFER_RENDER:release()
    end
    if _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH and _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH.release then
        _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH:release()
    end
    if _G.LOVE_POSTSHADER_BUFFER_BACK and _G.LOVE_POSTSHADER_BUFFER_BACK.release then
        _G.LOVE_POSTSHADER_BUFFER_BACK:release()
    end
    _G.LOVE_POSTSHADER_BUFFER_RENDER = love.graphics.newCanvas()
    _G.LOVE_POSTSHADER_BUFFER_BACK_SWITCH = love.graphics.newCanvas()
    _G.LOVE_POSTSHADER_BUFFER_BACK = love.graphics.newCanvas()
    renderTargetSpec[1] = _G.LOVE_POSTSHADER_BUFFER_RENDER
    _G.LOVE_POSTSHADER_LAST_BUFFER = nil
    if blurVCache then blurVCache:invalidate() end
    if blurHCache then blurHCache:invalidate() end
    if tiltShiftCache then tiltShiftCache:invalidate() end
    if LOVE_POSTSHADER_POST_GRADE_CACHE then LOVE_POSTSHADER_POST_GRADE_CACHE:invalidate() end
end
