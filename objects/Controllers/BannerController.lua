local Factions = require("objects.Enums.Factions")
local AILordProfiles = require("objects.Controllers.AILordProfiles")

local FLAG_FRAME_COUNT = 32
local FLAG_FPS = 10

local BANNER_RULES = {
    SaxonHall = { flagType = "flag_type_1", offsetX = 18, offsetY = -126, scale = 1.0 },
    WoodenKeep = { flagType = "flag_type_1", offsetX = 18, offsetY = -134, scale = 1.0 },
    Keep = { flagType = "flag_type_1", offsetX = 18, offsetY = -146, scale = 1.0 },
    Fortress = { flagType = "flag_type_2", offsetX = 24, offsetY = -170, scale = 1.0 },
    Stronghold = { flagType = "flag_type_2", offsetX = 24, offsetY = -178, scale = 1.0 },
    Barracks = { flagType = "flag_type_3", offsetX = 12, offsetY = -88, scale = 1.0 },
    StoneBarracks = { flagType = "flag_type_3", offsetX = 12, offsetY = -98, scale = 1.0 },
    DefenseTower = { flagType = "flag_type_4", offsetX = 10, offsetY = -112, scale = 1.0 },
    PerimeterTower = { flagType = "flag_type_4", offsetX = 10, offsetY = -102, scale = 1.0 },
    RoundTower = { flagType = "flag_type_2", offsetX = 10, offsetY = -126, scale = 0.85 },
    SquareTower = { flagType = "flag_type_2", offsetX = 10, offsetY = -126, scale = 0.85 },
    WoodenTower = { flagType = "anim_flag_small", offsetX = 6, offsetY = -68, scale = 1.0 },
    WoodenDefenseTower = { flagType = "anim_flag_small", offsetX = 6, offsetY = -84, scale = 1.0 },
    WoodenPerimeterTower = { flagType = "anim_flag_small", offsetX = 6, offsetY = -74, scale = 1.0 },
}

local FLAG_QUADS = nil
local function getFlagQuads()
    if FLAG_QUADS then
        return FLAG_QUADS
    end
    if not _G.indexQuads then
        return nil
    end
    FLAG_QUADS = {
        flag_type_1 = _G.indexQuads("flag_type_1", 32),
        flag_type_2 = _G.indexQuads("flag_type_2", 32),
        flag_type_3 = _G.indexQuads("flag_type_3", 32),
        flag_type_4 = _G.indexQuads("flag_type_4", 32),
        anim_flag_small = _G.indexQuads("anim_flag_small", 32),
    }
    return FLAG_QUADS
end

local BANNER_SHADER_SRC = [[
extern vec4 tintColor;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    vec4 px = Texel(tex, uv);
    if (px.a < 0.1) {
        discard;
    }
    float blueDominance = px.b - max(px.r, px.g);
    if (blueDominance > 0.08) {
        float lum = max(px.b, 0.25);
        return vec4(tintColor.rgb * lum, px.a * tintColor.a) * color;
    }
    return px * color;
}
]]

local bannerShader = nil
local bannerShaderAttempted = false
local function getBannerShader()
    if bannerShaderAttempted then
        return bannerShader
    end
    bannerShaderAttempted = true
    if _G.testMode or not love or not love.graphics or not love.graphics.newShader then
        return nil
    end
    local ok, compiled = pcall(love.graphics.newShader, BANNER_SHADER_SRC)
    if ok and compiled then
        bannerShader = compiled
    end
    return bannerShader
end

local function worldToScreen(gx, gy)
    local tileGX, tileGY = math.floor(gx + 0.5), math.floor(gy + 0.5)
    local elevationOffsetY = 0
    if _G.state and _G.state.map and _G.state.map.heightmap then
        local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(tileGX, tileGY)
        if _G.state.map.heightmap[cx] and _G.state.map.heightmap[cx][cy] and _G.state.map.heightmap[cx][cy][x] then
            elevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2
        end
    end
    local sx = _G.IsoToScreenX(gx, gy)
    local sy = _G.IsoToScreenY(gx, gy)
    local scale = (_G.state and _G.state.scaleX) or 1
    local vx = (_G.state and _G.state.viewXview) or 0
    local vy = (_G.state and _G.state.viewYview) or 0
    local fx = sx - vx - (sx - vx) * (1 - scale)
    local fy = sy - vy - (sy - vy) * (1 - scale) - elevationOffsetY * scale
    return fx, fy, scale
end

local BannerController = _G.class("BannerController")
BannerController.static.BANNER_RULES = BANNER_RULES
BannerController.static.FLAG_FRAME_COUNT = FLAG_FRAME_COUNT

function BannerController:initialize()
    self.structures = {}
    self.cachedStructures = nil
    self.cacheDirty = true
    self.clock = 0
end

function BannerController:clear()
    self.structures = {}
    self.cachedStructures = nil
    self.cacheDirty = true
    self.clock = 0
end

function BannerController:invalidateCache()
    self.cacheDirty = true
end

function BannerController:registerStructure(structure)
    if not structure or not structure.class then
        return false
    end
    if not BANNER_RULES[structure.class.name] then
        return false
    end
    self.structures[structure] = true
    self.cacheDirty = true
    return true
end

function BannerController:unregisterStructure(structure)
    if structure then
        self.structures[structure] = nil
        self.cacheDirty = true
    end
end

function BannerController:getBannerTintColor(structure)
    if structure and structure.bannerColor then
        return {
            structure.bannerColor[1] or 1,
            structure.bannerColor[2] or 1,
            structure.bannerColor[3] or 1,
            structure.bannerColor[4] or 1,
        }
    end
    if structure and structure.lordProfileId then
        local profile = AILordProfiles.getProfile(structure.lordProfileId)
        if profile and profile.color then
            return { profile.color[1], profile.color[2], profile.color[3], profile.color[4] or 1 }
        end
    end
    local faction = (structure and structure.faction ~= nil) and structure.faction or Factions.PLAYER
    if faction == Factions.ENEMY and _G.DiplomacyController and _G.DiplomacyController.getActiveLord then
        local active = _G.DiplomacyController:getActiveLord()
        if active and active.color then
            return { active.color[1], active.color[2], active.color[3], active.color[4] or 1 }
        end
    end
    return Factions.getColor(faction)
end

function BannerController:getFrameIndex(structure)
    local seed = (structure and (structure.id or ((structure.gx or 0) * 7 + (structure.gy or 0) * 13))) or 0
    return (math.floor(self.clock * FLAG_FPS + seed) % FLAG_FRAME_COUNT) + 1
end

function BannerController:collectBannerStructures()
    local seen = {}
    local list = {}
    for struct in pairs(self.structures) do
        if struct and not struct.toBeDeleted and (struct.health or 1) > 0 and struct.class then
            if BANNER_RULES[struct.class.name] and not seen[struct] then
                seen[struct] = true
                list[#list + 1] = struct
            end
        end
    end
    if _G.BuildingManager and _G.BuildingManager.getPlayerBuildings then
        for className in pairs(BANNER_RULES) do
            if not _G.BuildingManager.buildings or _G.BuildingManager.buildings[className] then
                local buildings = _G.BuildingManager:getPlayerBuildings(className)
                if buildings then
                    for _, struct in ipairs(buildings) do
                        if struct and not struct.toBeDeleted and (struct.health or 1) > 0 and not seen[struct] then
                            seen[struct] = true
                            list[#list + 1] = struct
                        end
                    end
                end
            end
        end
    end
    return list
end

function BannerController:getActiveBanners()
    local banners = {}
    local quads = getFlagQuads()
    local structures = self:collectBannerStructures()
    for _, struct in ipairs(structures) do
        local rule = BANNER_RULES[struct.class.name]
        local frames = quads and quads[rule.flagType]
        local frameIdx = self:getFrameIndex(struct)
        banners[#banners + 1] = {
            structure = struct,
            className = struct.class.name,
            flagType = rule.flagType,
            frameIndex = frameIdx,
            quad = frames and frames[frameIdx] or nil,
            tintColor = self:getBannerTintColor(struct),
            faction = struct.faction ~= nil and struct.faction or Factions.PLAYER,
            gx = struct.gx,
            gy = struct.gy,
        }
    end
    return banners
end

function BannerController:update(dt)
    local delta = dt or 0
    if delta > 0 then
        self.clock = self.clock + delta
    end
    for struct in pairs(self.structures) do
        if not struct or struct.toBeDeleted or (struct.health or 1) <= 0 then
            self.structures[struct] = nil
            self.cacheDirty = true
        end
    end
end

function BannerController:draw()
    if _G.testMode or not _G.state or not love or not love.graphics then
        return
    end
    local atlas = _G.objectAtlas
    local quads = getFlagQuads()
    if not atlas or not quads then
        return
    end
    if self.cacheDirty or not self.cachedStructures then
        self.cachedStructures = self:collectBannerStructures()
        self.cacheDirty = false
    end
    local structures = self.cachedStructures
    if #structures == 0 then
        return
    end

    local shader = getBannerShader()
    local prevShader = love.graphics.getShader()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    if shader then
        love.graphics.setShader(shader)
    end

    for i = 1, #structures do
        local struct = structures[i]
        if struct and not struct.toBeDeleted and (struct.health or 1) > 0 and struct.class then
            local rule = BANNER_RULES[struct.class.name]
            local frames = rule and quads[rule.flagType]
            local quad = frames and frames[self:getFrameIndex(struct)]
            if quad and rule then
                local w = struct.class.WIDTH or 1
                local l = struct.class.LENGTH or 1
                local fx, fy, scale = worldToScreen(struct.gx + (w - 1) * 0.5, struct.gy + (l - 1) * 0.5)
                local drawScale = scale * (rule.scale or 1)
                local _, _, qw, qh = quad:getViewport()
                local tint = self:getBannerTintColor(struct)
                if shader then
                    shader:send("tintColor", tint)
                    love.graphics.setColor(1, 1, 1, 1)
                else
                    love.graphics.setColor(tint[1], tint[2], tint[3], tint[4] or 1)
                end
                love.graphics.draw(
                    atlas,
                    quad,
                    fx + (rule.offsetX - qw * 0.5) * scale,
                    fy + (rule.offsetY - qh) * scale,
                    0,
                    drawScale,
                    drawScale
                )
            end
        end
    end

    love.graphics.setShader(prevShader)
    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

return BannerController:new()
