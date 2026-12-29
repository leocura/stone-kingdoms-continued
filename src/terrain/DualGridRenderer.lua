-- Runtime orchestrator for the Dual-Grid + SDF terrain pipeline reading SK_TerrainChunk ECS data.
-- Zero _G mutations, zero middleclass inheritance.

local Config = require("src.terrain.TerrainConfig")
local ControlMap = require("src.terrain.ControlMap")
local DualGridMesh = require("src.terrain.DualGridMesh")
local ShadowLightmap = require("src.terrain.ShadowLightmap")
local UniformCache = require("shaders.UniformCache")
local sdfManifest = require("assets.tiles.sdf_atlas_manifest")
local arrayManifest = require("assets.tiles.terrain_array_manifest")

local DualGridRenderer = {}
DualGridRenderer.__index = DualGridRenderer
DualGridRenderer.CONFIG = Config
DualGridRenderer.ARRAY_MANIFEST = arrayManifest

---@param opts? table Optional { headless = boolean }
---@return table
function DualGridRenderer.new(opts)
    local options = opts or {}
    return setmetatable({
        headless = options.headless == true,
        controlMap = nil,
        chunkMesh = nil,
        shadowLightmap = nil,
        sdfAtlas = nil,
        terrainArray = nil,
        shader = nil,
        uniformCache = nil,
        debugView = 0,
        warpAmpOrganic = 0.14,
        warpAmpArch = 0.02,
        blendSoftness = 0.08,
        heightContrast = 0.45,
        uvScale = 0.25,
        enableHexTiling = true,
        hexScale = 1.15,
        macroStrength = 0.06,
        macroPeriodTiles = 18.0,
        allowRotationLUT = Config.getAllowRotationLUT(),
        enableTerracing = true,
        enableWater = true,
        waterHeight = Config.WATER_HEIGHT,
        enableDepthWrite = true,
        enableShadowLightmap = true,
        elapsedTime = 0.0,
        mapW = 0,
        mapH = 0,
        biomeTint = { 1.0, 1.0, 1.0 },
        saturation = 1.0,
        seasonTint = { 1.0, 1.0, 1.0 },
        snowAmount = 0.0,
        droughtAmount = 0.0,
        shadowTint = { 0.58, 0.66, 0.80 },
    }, DualGridRenderer)
end

function DualGridRenderer:loadSdfAtlas()
    if self.sdfAtlas or self.headless then
        return self.sdfAtlas
    end
    if not love or not love.image or not love.graphics then
        return nil
    end
    local rawData = love.filesystem.newFileData(sdfManifest.rawPath)
    if not rawData then
        return nil
    end
    local okId, imgData = pcall(
        love.image.newImageData,
        sdfManifest.atlasSize,
        sdfManifest.atlasSize,
        sdfManifest.format,
        rawData
    )
    if rawData.release then
        pcall(rawData.release, rawData)
    end
    if not okId or not imgData then
        return nil
    end
    local okImg, img = pcall(love.graphics.newImage, imgData)
    if imgData.release then
        pcall(imgData.release, imgData)
    end
    if not okImg or not img then
        return nil
    end
    if img.setFilter then img:setFilter("linear", "linear") end
    if img.setWrap then img:setWrap("clamp", "clamp") end
    self.sdfAtlas = img
    return img
end

function DualGridRenderer:loadTerrainArray()
    if self.terrainArray or self.headless then
        return self.terrainArray
    end
    if not love or not love.graphics or not love.graphics.newArrayImage then
        return nil
    end
    local slices = {}
    for i = 1, #arrayManifest.layers do
        slices[i] = arrayManifest.layers[i].path
    end
    if #slices == 0 then
        return nil
    end
    local okArr, arr = pcall(love.graphics.newArrayImage, slices, { mipmaps = arrayManifest.mipmaps ~= false })
    if not okArr or not arr then
        return nil
    end
    if arr.setFilter then arr:setFilter("linear", "linear") end
    if arr.setWrap then arr:setWrap("repeat", "repeat") end
    self.terrainArray = arr
    return arr
end

function DualGridRenderer:ensureResources(terrainView, isoX, isoY)
    if not terrainView then
        return false
    end
    if self.mapW ~= terrainView.mapW or self.mapH ~= terrainView.mapH then
        self:clear()
        self.mapW = terrainView.mapW
        self.mapH = terrainView.mapH
        self.controlMap = ControlMap.new(self.mapW, self.mapH, { headless = self.headless })
        self.chunkMesh = DualGridMesh.new(self.mapW, self.mapH, { headless = self.headless })
        self.shadowLightmap = ShadowLightmap.new(self.mapW, self.mapH, { headless = self.headless })
        self.controlMap:uploadFull(terrainView, false)
        terrainView:markAllChunksDirty()
        self.chunkMesh:rebuildDirtyFromView(terrainView, isoX or 0, isoY or 0)
        terrainView:clearAllDirty()
    end
    if not self.headless and love and love.graphics then
        self:loadSdfAtlas()
        self:loadTerrainArray()
        if not self.shader then
            local okSh, sh = pcall(love.graphics.newShader, "shaders/dual_grid_terrain.glsl")
            if okSh and sh then
                self.shader = sh
                self.uniformCache = UniformCache.new(sh, "DualGridRenderer")
            end
        end
    end
    return true
end

function DualGridRenderer:getUniformCache()
    local sh = self.shader
    if not sh then
        return nil
    end
    if not self.uniformCache or self.uniformCache:getShader() ~= sh then
        self.uniformCache = UniformCache.new(sh, "DualGridRenderer")
    end
    return self.uniformCache
end

function DualGridRenderer:setDebugView(mode)
    self.debugView = math.floor(tonumber(mode) or 0) % 9
    return self.debugView
end

function DualGridRenderer:setTerracingEnabled(enabled)
    self.enableTerracing = enabled ~= false
    return self.enableTerracing
end

function DualGridRenderer:setHexTilingEnabled(enabled)
    self.enableHexTiling = enabled ~= false
    return self.enableHexTiling
end

function DualGridRenderer:setWaterEnabled(enabled)
    self.enableWater = enabled ~= false
    return self.enableWater
end

function DualGridRenderer:setDepthWriteEnabled(enabled)
    self.enableDepthWrite = enabled ~= false
    return self.enableDepthWrite
end

function DualGridRenderer:setShadowLightmapEnabled(enabled)
    self.enableShadowLightmap = enabled ~= false
    return self.enableShadowLightmap
end

function DualGridRenderer:getShadowLightmap()
    return self.shadowLightmap
end

function DualGridRenderer:getShadowLightmapTexture()
    return self.shadowLightmap and self.shadowLightmap:getTexture() or nil
end

function DualGridRenderer:update(dt)
    self.elapsedTime = self.elapsedTime + (dt or 0.0)
end

function DualGridRenderer:setAtmosphereUniforms(u)
    if type(u) ~= "table" then
        return false
    end
    if type(u.u_biomeTint) == "table" then
        self.biomeTint[1] = u.u_biomeTint[1] or 1.0
        self.biomeTint[2] = u.u_biomeTint[2] or 1.0
        self.biomeTint[3] = u.u_biomeTint[3] or 1.0
    end
    if u.u_saturation ~= nil then
        self.saturation = u.u_saturation
    end
    if type(u.u_seasonTint) == "table" then
        self.seasonTint[1] = u.u_seasonTint[1] or 1.0
        self.seasonTint[2] = u.u_seasonTint[2] or 1.0
        self.seasonTint[3] = u.u_seasonTint[3] or 1.0
    end
    if u.u_snowAmount ~= nil then
        self.snowAmount = u.u_snowAmount
    end
    if u.u_droughtAmount ~= nil then
        self.droughtAmount = u.u_droughtAmount
    end
    if type(u.u_shadowTint) == "table" then
        self.shadowTint[1] = u.u_shadowTint[1] or 0.58
        self.shadowTint[2] = u.u_shadowTint[2] or 0.66
        self.shadowTint[3] = u.u_shadowTint[3] or 0.80
    end
    return true
end

function DualGridRenderer:getUniforms()
    return {
        u_biomeTint = { self.biomeTint[1], self.biomeTint[2], self.biomeTint[3] },
        u_saturation = self.saturation,
        u_seasonTint = { self.seasonTint[1], self.seasonTint[2], self.seasonTint[3] },
        u_snowAmount = self.snowAmount,
        u_droughtAmount = self.droughtAmount,
        u_shadowTint = { self.shadowTint[1], self.shadowTint[2], self.shadowTint[3] },
        u_time = self.elapsedTime,
    }
end

function DualGridRenderer:syncDirty(terrainView, isoX, isoY)
    if not self:ensureResources(terrainView, isoX, isoY) then
        return 0, 0
    end
    local rebuilt = self.chunkMesh:rebuildDirtyFromView(terrainView, isoX or 0, isoY or 0)
    local uploaded, ms = self.controlMap:uploadDirtyChunks(terrainView, true)
    return math.max(rebuilt, uploaded), ms
end

function DualGridRenderer:sendUniforms(terrainView, cmTex, lmTex)
    local uc = self:getUniformCache()
    if not uc then
        return false
    end
    uc:sendIfChanged("u_controlMap", cmTex)
    uc:sendIfChanged("u_sdfAtlas", self.sdfAtlas)
    uc:sendVec2IfChanged("u_mapSize", self.mapW, self.mapH)
    uc:sendIfChanged("u_debugView", self.debugView)
    if self.terrainArray then
        uc:sendIfChanged("u_terrainArray", self.terrainArray)
        uc:sendIfChanged("u_useArrayTex", 1)
    else
        uc:sendIfChanged("u_useArrayTex", 0)
    end
    uc:sendIfChanged("u_warpAmpOrganic", self.warpAmpOrganic)
    uc:sendIfChanged("u_warpAmpArch", self.warpAmpArch)
    uc:sendIfChanged("u_blendSoftness", self.blendSoftness)
    uc:sendIfChanged("u_heightContrast", self.heightContrast)
    uc:sendIfChanged("u_uvScale", self.uvScale)
    uc:sendIfChanged("u_enableHexTiling", self.enableHexTiling and 1 or 0)
    uc:sendIfChanged("u_hexScale", self.hexScale)
    uc:sendIfChanged("u_macroStrength", self.macroStrength)
    uc:sendIfChanged("u_macroPeriodTiles", self.macroPeriodTiles)
    local minElev, maxElev = 0.0, 0.0
    if terrainView and terrainView.getElevationRange then
        minElev, maxElev = terrainView:getElevationRange()
    end
    uc:sendIfChanged("u_enableTerracing", self.enableTerracing and 1 or 0)
    uc:sendIfChanged("u_minElevation", minElev)
    uc:sendIfChanged("u_maxElevation", maxElev)
    uc:sendIfChanged("u_elevNormMin", Config.ELEVATION_NORM_MIN)
    uc:sendIfChanged("u_elevNormMax", Config.ELEVATION_NORM_MAX)
    uc:sendIfChanged("u_wCliff", Config.W_CLIFF)
    uc:sendIfChanged("u_wRamp", Config.W_RAMP)
    uc:sendIfChanged("u_tauFlat", Config.TAU_FLAT)
    uc:sendIfChanged("u_tauWalk", Config.TAU_WALK)
    uc:sendIfChanged("u_cliffLipHeight", Config.CLIFF_LIP_HEIGHT)
    uc:sendIfChanged("u_cliffAoHeight", Config.CLIFF_AO_HEIGHT)
    local sunDir = Config.SUN_DIR
    uc:sendVec3IfChanged("u_sunDir", sunDir[1], sunDir[2], sunDir[3])
    uc:sendIfChanged("u_enableWater", self.enableWater and 1 or 0)
    uc:sendIfChanged("u_waterHeight", self.waterHeight)
    uc:sendIfChanged("u_time", self.elapsedTime)
    local shallow = Config.WATER_SHALLOW_COLOR
    local deep = Config.WATER_DEEP_COLOR
    local foam = Config.WATER_FOAM_COLOR
    uc:sendVec3IfChanged("u_waterShallowColor", shallow[1], shallow[2], shallow[3])
    uc:sendVec3IfChanged("u_waterDeepColor", deep[1], deep[2], deep[3])
    uc:sendVec3IfChanged("u_waterFoamColor", foam[1], foam[2], foam[3])
    uc:sendIfChanged("u_waterFoamWidth", Config.WATER_FOAM_WIDTH)
    uc:sendIfChanged("u_waterAbsorption", Config.WATER_ABSORPTION)
    uc:sendIfChanged("u_enableDepthWrite", self.enableDepthWrite and 1 or 0)
    uc:sendIfChanged("u_isoDepthElevWeight", Config.ISO_DEPTH_ELEV_WEIGHT)
    if lmTex then
        uc:sendIfChanged("u_shadowLightmap", lmTex)
        uc:sendIfChanged("u_useShadowLightmap", 1)
    else
        uc:sendIfChanged("u_useShadowLightmap", 0)
    end
    uc:sendVec3IfChanged("u_biomeTint", self.biomeTint[1], self.biomeTint[2], self.biomeTint[3])
    uc:sendIfChanged("u_saturation", self.saturation)
    uc:sendVec3IfChanged("u_seasonTint", self.seasonTint[1], self.seasonTint[2], self.seasonTint[3])
    uc:sendIfChanged("u_snowAmount", self.snowAmount)
    uc:sendIfChanged("u_droughtAmount", self.droughtAmount)
    uc:sendVec3IfChanged("u_shadowTint", self.shadowTint[1], self.shadowTint[2], self.shadowTint[3])
    local lut = self.allowRotationLUT
    if lut and #lut == 8 then
        uc:sendArrayIfChanged("u_allowRotation", lut)
    end
    return true
end

function DualGridRenderer:draw(terrainView, viewBounds, isoX, isoY)
    if self.headless or not love or not love.graphics then
        return 0
    end
    if not self:ensureResources(terrainView, isoX, isoY) then
        return 0
    end
    self:syncDirty(terrainView, isoX, isoY)
    local sh = self.shader
    local cmTex = self.controlMap and self.controlMap:getTexture()
    if not sh or not self.sdfAtlas or not cmTex then
        return 0
    end
    local lmTex = nil
    if self.enableShadowLightmap and self.shadowLightmap then
        self.shadowLightmap:update(terrainView, cmTex, false)
        lmTex = self.shadowLightmap:getTexture()
    end
    self:sendUniforms(terrainView, cmTex, lmTex)
    local prevDepthMode, prevDepthWrite = nil, nil
    if self.enableDepthWrite and love.graphics.getDepthMode and love.graphics.setDepthMode then
        prevDepthMode, prevDepthWrite = love.graphics.getDepthMode()
        love.graphics.setDepthMode(Config.DEPTH_MODE, true)
    end
    local drawn = self.chunkMesh:draw(sh, viewBounds, isoX or 0, isoY or 0)
    if prevDepthMode ~= nil and love.graphics.setDepthMode then
        love.graphics.setDepthMode(prevDepthMode, prevDepthWrite)
    end
    return drawn
end

function DualGridRenderer:clear()
    if self.controlMap then
        self.controlMap:clear()
        self.controlMap = nil
    end
    if self.chunkMesh then
        self.chunkMesh:clear()
        self.chunkMesh = nil
    end
    if self.shadowLightmap then
        self.shadowLightmap:clear()
        self.shadowLightmap = nil
    end
    if self.sdfAtlas and self.sdfAtlas.release then
        pcall(self.sdfAtlas.release, self.sdfAtlas)
    end
    if self.terrainArray and self.terrainArray.release then
        pcall(self.terrainArray.release, self.terrainArray)
    end
    if self.shader and self.shader.release then
        pcall(self.shader.release, self.shader)
    end
    self.sdfAtlas = nil
    self.terrainArray = nil
    self.shader = nil
    self.uniformCache = nil
    self.mapW = 0
    self.mapH = 0
end

function DualGridRenderer:getDepthMode()
    return Config.DEPTH_MODE
end

function DualGridRenderer:getDepthClearValue()
    return (Config.DEPTH_MODE == "lequal" or Config.DEPTH_MODE == "less") and 1.0 or 0.0
end

return DualGridRenderer
