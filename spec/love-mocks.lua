-- Headless LÖVE API mocks for running pure ECS, terrain, mapgen, and renderer specs without GPU/window.

local font = {
    getAscent = function() return 10 end,
    getBaseline = function() return 10 end,
    getDPIScale = function() return 1 end,
    getDescent = function() return 10 end,
    getFilter = function() return "linear", "linear" end,
    getHeight = function() return 16 end,
    getKerning = function() return 0 end,
    getLineHeight = function() return 16 end,
    getWidth = function() return 100 end,
    getWrap = function() return 100, { "" } end,
    hasGlyphs = function() return true end,
    setFallbacks = function() end,
    setFilter = function() end,
    setLineHeight = function() end,
    getDimensions = function() return 100, 16 end,
    setWrap = function() end,
}

local function makeMockImage(w, h)
    return {
        getDimensions = function() return w or 64, h or 64 end,
        getPixelDimensions = function() return w or 64, h or 64 end,
        getWidth = function() return w or 64 end,
        getHeight = function() return h or 64 end,
        setFilter = function() end,
        setWrap = function() end,
        replacePixels = function() end,
        release = function() end,
    }
end

local function makeMockMesh()
    return {
        _texture = nil,
        _verts = nil,
        attachAttribute = function() end,
        detachAttribute = function() end,
        flush = function() end,
        getDrawMode = function() return "triangles" end,
        getDrawRange = function() return 1, 0 end,
        getTexture = function(self) return self._texture end,
        getVertex = function() return 0, 0 end,
        getVertexAttribute = function() return 0, 0 end,
        getVertexCount = function(self) return self._verts and #self._verts or 0 end,
        getVertexFormat = function() return {} end,
        getVertices = function(self) return self._verts or {} end,
        hasVertexColors = function() return false end,
        isAttributeEnabled = function() return true end,
        setAttributeEnabled = function() end,
        setDrawMode = function() end,
        setDrawRange = function() end,
        setTexture = function(self, tex) self._texture = tex end,
        setVertex = function() end,
        setVertexAttribute = function() end,
        setVertexColors = function() end,
        setVertexMap = function() end,
        setVertices = function(self, verts) self._verts = verts end,
        release = function() end,
    }
end

local QuadMt = {
    __eq = function(a, b)
        if #a ~= #b then
            return false
        end
        for i = 1, #a do
            if b[i] ~= a[i] then
                return false
            end
        end
        return true
    end,
    __tostring = function(self)
        local buffer = {}
        for i = 1, #self do
            buffer[i] = tostring(self[i])
        end
        return "quad: {" .. table.concat(buffer, ",") .. "}"
    end,
    getViewport = function(self)
        return self[1], self[2], self[3], self[4]
    end,
    getTextureDimensions = function(self)
        return self[5], self[6]
    end,
}
QuadMt.__index = QuadMt

local currentDepthMode, currentDepthWrite = "always", false
local currentCanvas = nil
local currentShader = nil

love.graphics = {
    clear = function() end,
    draw = function() end,
    drawInstanced = function() end,
    flushBatch = function() end,
    newQuad = function(...)
        return setmetatable({ ... }, QuadMt)
    end,
    newImage = function(filename)
        if type(filename) == "table" then
            return makeMockImage(filename.getWidth and filename:getWidth() or 64, filename.getHeight and filename:getHeight() or 64)
        end
        if type(filename) == "string" then
            if not love.filesystem.getInfo(filename) then
                error("trying to load missing image: " .. tostring(filename))
            end
        end
        return makeMockImage(64, 64)
    end,
    newArrayImage = function(_slices)
        return makeMockImage(256, 256)
    end,
    newVolumeImage = function()
        return makeMockImage(100, 100)
    end,
    newCanvas = function(w, h)
        return makeMockImage(w or 1280, h or 720)
    end,
    newShader = function()
        return {
            hasUniform = function() return true end,
            send = function() end,
            release = function() end,
        }
    end,
    newText = function()
        return { getWidth = function() return 100 end }
    end,
    newFont = function() return font end,
    newImageFont = function() return font end,
    setDefaultFilter = function() end,
    setCanvas = function(c) currentCanvas = c end,
    getCanvas = function() return currentCanvas end,
    setShader = function(s) currentShader = s end,
    getShader = function() return currentShader end,
    setDepthMode = function(mode, write)
        if mode == nil then
            currentDepthMode, currentDepthWrite = "always", false
        else
            currentDepthMode, currentDepthWrite = mode, write == true
        end
    end,
    getDepthMode = function() return currentDepthMode, currentDepthWrite end,
    setBlendMode = function() end,
    setColor = function() end,
    getBackgroundColor = function() return 0.1, 0.1, 0.1, 1.0 end,
    setBackgroundColor = function() end,
    reset = function() end,
    origin = function() end,
    push = function() end,
    pop = function() end,
    translate = function() end,
    scale = function() end,
    polygon = function() end,
    rectangle = function() end,
    isActive = function() return false end,
    newMesh = makeMockMesh,
    print = function() end,
    printf = function() end,
    getHeight = function() return 720 end,
    getWidth = function() return 1280 end,
    getDimensions = function() return 1280, 720 end,
    getPixelDimensions = function() return 1280, 720 end,
}

love.window = {
    getMode = function()
        return 1280, 720, {
            fullscreen = false,
            fullscreentype = "desktop",
            vsync = true,
            msaa = 1,
            resizable = true,
            borderless = false,
            centered = true,
            display = 1,
            srgb = false,
        }
    end,
    setFullscreen = function() end,
    getFullscreenModes = function()
        return { { width = 1280, height = 720 } }
    end,
}

love.audio = {
    setPosition = function() end,
    setVolume = function() end,
    getVolume = function() return 1 end,
    newSource = function()
        return {
            setVolumeLimits = function() end,
            getVolumeLimits = function() return 0, 1 end,
            play = function() end,
            setRelative = function() end,
            setPosition = function() end,
            setPitch = function() end,
            setVolume = function() end,
        }
    end,
}

love.mouse = love.mouse or {}
love.mouse.newCursor = function() return {} end
love.mouse.setCursor = function() end
love.mouse.isDown = function() return false end
love.mouse.getPosition = function() return 0, 0 end

love.keyboard = love.keyboard or {}
love.keyboard.isDown = function() return false end
