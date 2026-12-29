-- Lightweight post-processing pipeline (tilt-shift + ACES filmic seasonal LUT grading).
-- Module-local GPU resources only; zero _G mutations and zero legacy TerrainPipeline dependencies.

local UniformCache = require("shaders.UniformCache")

local PostShader = {}

local bufferRender = nil
local bufferBackSwitch = nil
local bufferBack = nil
local lastBuffer = nil

local blurV = nil
local blurH = nil
local tiltShift = nil
local postGrade = nil

local blurVCache = nil
local blurHCache = nil
local tiltShiftCache = nil
local postGradeCache = nil
local seasonalLuts = nil

local renderTargetSpec = { nil, depth = true }

local SEASONAL_LUT_PATHS = {
    Winter = "assets/tiles/terrain_v2_lut_winter.png",
    Spring = "assets/tiles/terrain_v2_lut_spring.png",
    Summer = "assets/tiles/terrain_v2_lut_summer.png",
    Autumn = "assets/tiles/terrain_v2_lut_autumn.png",
}

local function safeRelease(resource)
    if resource and type(resource) ~= "boolean" and resource.release then
        pcall(resource.release, resource)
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
    if bufferRender and bufferBackSwitch and bufferBack then
        return true
    end
    if not love or not love.graphics or not love.graphics.newCanvas then
        return false
    end
    if not bufferRender then
        bufferRender = love.graphics.newCanvas()
    end
    if not bufferBackSwitch then
        bufferBackSwitch = love.graphics.newCanvas()
    end
    if not bufferBack then
        bufferBack = love.graphics.newCanvas()
    end
    return true
end

local function ensureTiltshiftShaders()
    if blurV and blurH and tiltShift then
        return true
    end
    if not love or not love.graphics or not love.graphics.newShader then
        return false
    end
    if not blurV then
        blurV = love.graphics.newShader("shaders/blurv.glsl")
        blurVCache = UniformCache.new(blurV, "postshader.blurv")
    end
    if not blurH then
        blurH = love.graphics.newShader("shaders/blurh.glsl")
        blurHCache = UniformCache.new(blurH, "postshader.blurh")
    end
    if not tiltShift then
        tiltShift = love.graphics.newShader("shaders/tiltshift.glsl")
        tiltShiftCache = UniformCache.new(tiltShift, "postshader.tiltshift")
    end
    return true
end

local function ensurePostGradeResources()
    if postGrade == nil then
        local okSh, sh = pcall(love.graphics.newShader, "shaders/post_grade.glsl")
        postGrade = okSh and sh or false
        if postGrade then
            postGradeCache = UniformCache.new(postGrade, "postshader.post_grade")
        end
    end
    if seasonalLuts == nil then
        seasonalLuts = {}
        for season, path in pairs(SEASONAL_LUT_PATHS) do
            local okImg, img = pcall(love.graphics.newImage, path)
            if okImg and img then
                if img.setFilter then img:setFilter("linear", "linear") end
                if img.setWrap then img:setWrap("clamp", "clamp") end
                seasonalLuts[season] = img
            end
        end
    end
end

local function resetDepthMode()
    if love and love.graphics and love.graphics.setDepthMode then
        love.graphics.setDepthMode()
    end
end

function PostShader.init()
    local okBuf = ensureBuffers()
    local okSh = ensureTiltshiftShaders()
    return okBuf and okSh
end

function PostShader.isInitialized()
    return bufferRender ~= nil and bufferBackSwitch ~= nil and bufferBack ~= nil
end

function PostShader.setBuffer(path, depthClear)
    if not ensureBuffers() then
        return false
    end
    if path == "back" then
        love.graphics.setCanvas(bufferBack)
    else
        renderTargetSpec[1] = bufferRender
        love.graphics.setCanvas(renderTargetSpec)
    end
    local clearDepth = depthClear ~= nil and depthClear or 1.0
    local r, g, b, a = love.graphics.getBackgroundColor()
    love.graphics.clear(r, g, b, a, false, clearDepth)
    lastBuffer = love.graphics.getCanvas()
    return true
end

function PostShader.addTiltshift(steps)
    if not ensureBuffers() or not ensureTiltshiftShaders() then
        return
    end
    lastBuffer = love.graphics.getCanvas()
    resetDepthMode()
    love.graphics.setCanvas(bufferBack)
    love.graphics.setBlendMode("alpha")

    local w, h = getCanvasPixelDimensions(bufferRender)
    blurVCache:sendVec2IfChanged("screen", w, h)
    blurHCache:sendVec2IfChanged("screen", w, h)
    blurVCache:sendIfChanged("steps", steps)
    blurHCache:sendIfChanged("steps", steps)

    love.graphics.setShader(blurV)
    love.graphics.draw(bufferRender)

    love.graphics.setCanvas(bufferBackSwitch)
    love.graphics.setShader(blurH)
    love.graphics.draw(bufferBack)

    love.graphics.setCanvas(bufferBack)
    tiltShiftCache:sendIfChanged("imgBuffer", bufferRender)
    love.graphics.setShader(tiltShift)
    love.graphics.draw(bufferBackSwitch)

    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas(lastBuffer)
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(bufferBack)
end

function PostShader.draw()
    if not lastBuffer then
        return
    end
    resetDepthMode()
    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas()
    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(lastBuffer)
end

function PostShader.applyPostGrade(seasonName, snowAmount)
    if not lastBuffer then
        return
    end
    ensurePostGradeResources()
    resetDepthMode()
    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas()
    love.graphics.setColor(1, 1, 1, 1)
    if postGrade and postGradeCache then
        local lut = seasonalLuts and seasonalLuts[seasonName or "Spring"]
        local snow = tonumber(snowAmount) or 0.0
        postGradeCache:sendIfChanged("u_hasLut", lut and 1.0 or 0.0)
        if lut then
            postGradeCache:sendIfChanged("u_lutTex", lut)
        end
        postGradeCache:sendIfChanged("u_lutStrength", 0.55)
        postGradeCache:sendIfChanged("u_exposure", 1.04)
        postGradeCache:sendIfChanged("u_hazeStrength", 0.03)
        postGradeCache:sendVec3IfChanged(
            "u_hazeColor",
            0.74 + 0.14 * snow,
            0.79 + 0.12 * snow,
            0.86 + 0.10 * snow
        )
        love.graphics.setShader(postGrade)
        love.graphics.draw(lastBuffer)
        love.graphics.setShader()
    else
        love.graphics.setShader()
        love.graphics.draw(lastBuffer)
    end
end

function PostShader.refreshScreenSize()
    if not bufferRender and not bufferBackSwitch and not bufferBack then
        return
    end
    safeRelease(bufferRender)
    safeRelease(bufferBackSwitch)
    safeRelease(bufferBack)
    bufferRender = love.graphics.newCanvas()
    bufferBackSwitch = love.graphics.newCanvas()
    bufferBack = love.graphics.newCanvas()
    renderTargetSpec[1] = bufferRender
    lastBuffer = nil
    if blurVCache then blurVCache:invalidate() end
    if blurHCache then blurHCache:invalidate() end
    if tiltShiftCache then tiltShiftCache:invalidate() end
    if postGradeCache then postGradeCache:invalidate() end
end

function PostShader.release()
    safeRelease(bufferRender)
    safeRelease(bufferBackSwitch)
    safeRelease(bufferBack)
    safeRelease(blurV)
    safeRelease(blurH)
    safeRelease(tiltShift)
    safeRelease(postGrade)
    if type(seasonalLuts) == "table" then
        for _, img in pairs(seasonalLuts) do
            safeRelease(img)
        end
    end
    bufferRender = nil
    bufferBackSwitch = nil
    bufferBack = nil
    lastBuffer = nil
    renderTargetSpec[1] = nil
    blurV = nil
    blurH = nil
    tiltShift = nil
    postGrade = nil
    blurVCache = nil
    blurHCache = nil
    tiltShiftCache = nil
    postGradeCache = nil
    seasonalLuts = nil
end

return PostShader
