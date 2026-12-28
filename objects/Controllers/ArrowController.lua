local Factions = require("objects.Enums.Factions")
local Structure = require("objects.Structure")
local RenderUtils = require("objects.Controllers.RenderUtils")

local images = nil

local function loadArrowImages()
    if images ~= nil then
        return images
    end
    if not love or not love.graphics or not love.graphics.newImage then
        return nil
    end
    local loaded = {}
    for group = 1, 16 do
        loaded[group] = {}
        for count = 1, 9 do
            local filename = string.format("assets/projectiles/arrows/arrows_%d (%d).png", group, count)
            loaded[group][count] = love.graphics.newImage(filename)
        end
    end
    images = loaded
    return images
end

local missileQuads = nil

local function loadMissileQuads()
    if missileQuads then
        return missileQuads
    end
    if not _G.indexQuads or not _G.objectAtlas then
        return nil
    end
    missileQuads = {
        arrow = {
            _G.indexQuads("body_missile_arrow_1", 9),
            _G.indexQuads("body_missile_arrow_2", 9),
            _G.indexQuads("body_missile_arrow_3", 9),
            _G.indexQuads("body_missile_arrow_4", 9),
            _G.indexQuads("body_missile_arrow_5", 9),
            _G.indexQuads("body_missile_arrow_6", 9),
            _G.indexQuads("body_missile_arrow_7", 9),
            _G.indexQuads("body_missile_arrow_8", 9),
            _G.indexQuads("body_missile_arrow_9", 9),
            _G.indexQuads("body_missile_arrow_10", 9),
            _G.indexQuads("body_missile_arrow_11", 9),
            _G.indexQuads("body_missile_arrow_12", 9),
            _G.indexQuads("body_missile_arrow_13", 9),
            _G.indexQuads("body_missile_arrow_14", 9),
            _G.indexQuads("body_missile_arrow_15", 9),
            _G.indexQuads("body_missile_arrow_16", 9),
        },
        ballista_bolt = {
            _G.indexQuads("body_missile_2_arrow_1", 9),
            _G.indexQuads("body_missile_2_arrow_2", 9),
            _G.indexQuads("body_missile_2_arrow_3", 9),
            _G.indexQuads("body_missile_2_arrow_4", 9),
            _G.indexQuads("body_missile_2_arrow_5", 9),
            _G.indexQuads("body_missile_2_arrow_6", 9),
            _G.indexQuads("body_missile_2_arrow_7", 9),
            _G.indexQuads("body_missile_2_arrow_8", 9),
            _G.indexQuads("body_missile_2_arrow_9", 9),
            _G.indexQuads("body_missile_2_arrow_10", 9),
            _G.indexQuads("body_missile_2_arrow_11", 9),
            _G.indexQuads("body_missile_2_arrow_12", 9),
            _G.indexQuads("body_missile_2_arrow_13", 9),
            _G.indexQuads("body_missile_2_arrow_14", 9),
            _G.indexQuads("body_missile_2_arrow_15", 9),
            _G.indexQuads("body_missile_2_arrow_16", 9),
        },
        fire_arrow = {
            _G.indexQuads("body_missile_fire_arrow_1", 9),
            _G.indexQuads("body_missile_fire_arrow_2", 9),
            _G.indexQuads("body_missile_fire_arrow_3", 9),
            _G.indexQuads("body_missile_fire_arrow_4", 9),
            _G.indexQuads("body_missile_fire_arrow_5", 9),
            _G.indexQuads("body_missile_fire_arrow_6", 9),
            _G.indexQuads("body_missile_fire_arrow_7", 9),
            _G.indexQuads("body_missile_fire_arrow_8", 9),
            _G.indexQuads("body_missile_fire_arrow_9", 9),
            _G.indexQuads("body_missile_fire_arrow_10", 9),
            _G.indexQuads("body_missile_fire_arrow_11", 9),
            _G.indexQuads("body_missile_fire_arrow_12", 9),
            _G.indexQuads("body_missile_fire_arrow_13", 9),
            _G.indexQuads("body_missile_fire_arrow_14", 9),
            _G.indexQuads("body_missile_fire_arrow_15", 9),
            _G.indexQuads("body_missile_fire_arrow_16", 9),
        },
        stone_big = _G.indexQuads("body_missile_stone_big", 8),
        stone_medium = _G.indexQuads("body_missile_stone_medium", 8),
        stone_small = _G.indexQuads("body_missile_stone_small", 8),
        stone_shadow = _G.indexQuads("body_missile_stone_shadow", 16),
        cow_flying = _G.indexQuads("body_missile_cow_flying", 12),
        cow_landing = _G.indexQuads("body_missile_cow_landing", 5),
        cow_shadow = _G.indexQuads("body_missile_cow_shadow", 7),
    }
    return missileQuads
end

local PROJECTILE_TYPES = {
    arrow = {
        name = "arrow",
        speed = 20.0,
        gravity = 1.0,
        lowArcModifier = 13,
        highArcModifier = 20,
        renderer = "arrow_images",
        pivotX = 27,
        pivotY = 27,
        scale = 1.0,
        extraScale = 0.2,
        shadowScale = 1.0,
        damage = 0,
        splashRadius = 0,
        structureDamageMultiplier = 1.0,
        fire = false,
        poison = false,
        knockback = 0,
        forceHighArc = false,
        preferLowArc = false,
    },
    crossbow_bolt = {
        name = "crossbow_bolt",
        speed = 26.0,
        gravity = 0.85,
        lowArcModifier = 16,
        highArcModifier = 22,
        renderer = "atlas_directional",
        spriteKey = "arrow",
        shadowKey = "arrow",
        pivotX = 27,
        pivotY = 27,
        scale = 1.0,
        extraScale = 0.15,
        shadowScale = 1.0,
        damage = 0,
        splashRadius = 0,
        structureDamageMultiplier = 1.0,
        fire = false,
        poison = false,
        knockback = 0,
        forceHighArc = false,
        preferLowArc = true,
    },
    flaming_arrow = {
        name = "flaming_arrow",
        speed = 19.0,
        gravity = 1.0,
        lowArcModifier = 13,
        highArcModifier = 20,
        renderer = "atlas_directional",
        spriteKey = "fire_arrow",
        shadowKey = "arrow",
        pivotX = 27,
        pivotY = 27,
        scale = 1.0,
        extraScale = 0.2,
        shadowScale = 1.0,
        damage = 0,
        splashRadius = 0,
        structureDamageMultiplier = 1.25,
        fire = true,
        poison = false,
        knockback = 0,
        forceHighArc = false,
        preferLowArc = false,
    },
    ballista_bolt = {
        name = "ballista_bolt",
        speed = 28.0,
        gravity = 0.7,
        lowArcModifier = 18,
        highArcModifier = 24,
        renderer = "atlas_directional",
        spriteKey = "ballista_bolt",
        shadowKey = "ballista_bolt",
        pivotX = 50,
        pivotY = 50,
        scale = 0.9,
        extraScale = 0,
        shadowScale = 0.85,
        damage = 45,
        splashRadius = 0.6,
        structureDamageMultiplier = 1.5,
        fire = false,
        poison = false,
        knockback = 1.0,
        forceHighArc = false,
        preferLowArc = true,
    },
    boulder = {
        name = "boulder",
        speed = 22.0,
        gravity = 1.0,
        lowArcModifier = 14,
        highArcModifier = 18,
        renderer = "atlas_spin",
        spriteKey = "stone_big",
        shadowKey = "stone_shadow",
        pivotX = 28,
        pivotY = 28,
        shadowPivotX = 25,
        shadowPivotY = 25,
        scale = 1.0,
        extraScale = 0,
        shadowScale = 1.0,
        spinSpeed = 12,
        damage = 60,
        splashRadius = 2.0,
        structureDamageMultiplier = 3.0,
        fire = false,
        poison = false,
        knockback = 2.0,
        forceHighArc = true,
        preferLowArc = false,
    },
    boulder_medium = {
        name = "boulder_medium",
        speed = 22.0,
        gravity = 1.0,
        lowArcModifier = 14,
        highArcModifier = 18,
        renderer = "atlas_spin",
        spriteKey = "stone_medium",
        shadowKey = "stone_shadow",
        pivotX = 28,
        pivotY = 28,
        shadowPivotX = 25,
        shadowPivotY = 25,
        scale = 1.0,
        extraScale = 0,
        shadowScale = 0.85,
        spinSpeed = 14,
        damage = 40,
        splashRadius = 1.5,
        structureDamageMultiplier = 2.2,
        fire = false,
        poison = false,
        knockback = 1.5,
        forceHighArc = true,
        preferLowArc = false,
    },
    boulder_small = {
        name = "boulder_small",
        speed = 23.0,
        gravity = 1.0,
        lowArcModifier = 14,
        highArcModifier = 19,
        renderer = "atlas_spin",
        spriteKey = "stone_small",
        shadowKey = "stone_shadow",
        pivotX = 28,
        pivotY = 28,
        shadowPivotX = 25,
        shadowPivotY = 25,
        scale = 1.0,
        extraScale = 0,
        shadowScale = 0.65,
        spinSpeed = 16,
        damage = 25,
        splashRadius = 1.0,
        structureDamageMultiplier = 1.5,
        fire = false,
        poison = false,
        knockback = 1.0,
        forceHighArc = true,
        preferLowArc = false,
    },
    diseased_cow = {
        name = "diseased_cow",
        speed = 21.0,
        gravity = 1.0,
        lowArcModifier = 13,
        highArcModifier = 17,
        renderer = "atlas_spin",
        spriteKey = "cow_flying",
        landingKey = "cow_landing",
        shadowKey = "cow_shadow",
        pivotX = 50,
        pivotY = 50,
        shadowPivotX = 50,
        shadowPivotY = 50,
        scale = 0.85,
        extraScale = 0,
        shadowScale = 0.85,
        spinSpeed = 8,
        damage = 30,
        splashRadius = 2.5,
        structureDamageMultiplier = 0.5,
        fire = false,
        poison = true,
        poisonDuration = 10,
        poisonDps = 4,
        knockback = 1.0,
        forceHighArc = true,
        preferLowArc = false,
    },
}

local ArrowController = _G.class("ArrowController")
ArrowController.static.PROJECTILE_TYPES = PROJECTILE_TYPES

function ArrowController:initialize()
    self.PROJECTILE_TYPES = PROJECTILE_TYPES
    self.fireImpactHooks = {}
    self.poisonImpactHooks = {}
    self.landingEffects = {}
end

local ARROW_CONSTANT = 490
local CRENELLATION_DAMAGE_MULTIPLIER = 0.6
local MAX_LANDING_EFFECTS = 32

function ArrowController:getProjectileConfig(projectileType)
    return PROJECTILE_TYPES[projectileType or "arrow"] or PROJECTILE_TYPES.arrow
end

function ArrowController:getMissileQuads()
    return loadMissileQuads()
end

function ArrowController:registerFireImpactHook(fn)
    if type(fn) == "function" then
        self.fireImpactHooks[#self.fireImpactHooks + 1] = fn
    end
end

function ArrowController:registerPoisonImpactHook(fn)
    if type(fn) == "function" then
        self.poisonImpactHooks[#self.poisonImpactHooks + 1] = fn
    end
end

function ArrowController:clearImpactHooks()
    self.fireImpactHooks = {}
    self.poisonImpactHooks = {}
end

function ArrowController:clear()
    self.fireImpactHooks = {}
    self.poisonImpactHooks = {}
    self.landingEffects = {}
end

function ArrowController:spawnLandingEffect(landingKey, gx, gy, pivotX, pivotY, scale)
    if not landingKey then
        return
    end
    if #self.landingEffects >= MAX_LANDING_EFFECTS then
        table.remove(self.landingEffects, 1)
    end
    self.landingEffects[#self.landingEffects + 1] = {
        landingKey = landingKey,
        gx = gx,
        gy = gy,
        pivotX = pivotX or 50,
        pivotY = pivotY or 50,
        scale = scale or 1,
        elapsed = 0,
        duration = 0.5,
    }
end

local STONE_COVER_CLASSES = {
    SquareTower = true,
    RoundTower = true,
    DefenseTower = true,
    PerimeterTower = true,
    StoneGate = true,
    StoneGateEast = true,
    StoneGateSouth = true,
    StoneGateBig = true,
    StoneGateBigEast = true,
    StoneGateBigSouth = true,
    StoneGateEastBig = true,
    StoneGateSouthBig = true,
}

local WOOD_COVER_CLASSES = {
    WoodenTower = true,
    WoodenPerimeterTower = true,
    WoodenDefenseTower = true,
    WalkableWoodenWall = true,
    WoodenGate = true,
    WoodenGateEast = true,
    WoodenGateSouth = true,
    WoodenGateBig = true,
    WoodenGateEastBig = true,
    WoodenGateSouthBig = true,
}

local function dereferenceParent(obj)
    local target = obj and obj.parent or obj
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    return target
end

local function isTileInArchOverpass(gate, tx, ty)
    if not gate or not gate.getArchOverpassTiles then
        return false
    end
    local tiles = gate:getArchOverpassTiles()
    for i = 1, #tiles do
        if tiles[i][1] == tx and tiles[i][2] == ty then
            return true
        end
    end
    return false
end

function ArrowController:getRangedDamageMultiplier(gx, gy, attackerHeight, targetHeight)
    local tx, ty = math.floor(gx), math.floor(gy)
    if attackerHeight == nil then
        if _G.objectFromClassAtGlobal then
            local wall = _G.objectFromClassAtGlobal(tx, ty, "StoneWall")
            if wall and wall.crenelated then
                return CRENELLATION_DAMAGE_MULTIPLIER
            end
        end
        return 1
    end
    local aH = attackerHeight or 0
    local tH = targetHeight or 0
    if aH + 12 >= tH then
        return 1.0
    end
    if not _G.allObjectsFromSubclassAtGlobal
        or not _G.isGlobalCoordInsideMap
        or not _G.isGlobalCoordInsideMap(tx, ty) then
        return 1.0
    end
    local bestMult = 1.0
    local structs = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
    for _, obj in ipairs(structs) do
        if not (obj.class and obj.class.IS_WALL_ATTACHMENT) then
            local base = dereferenceParent(obj)
            if base and not base.toBeDeleted and not (base.class and base.class.IS_WALL_ATTACHMENT) then
                local name = base.class and base.class.name
                local mult = 1.0
                if name == "StoneWall" then
                    mult = base.crenelated and 0.55 or 0.80
                elseif name and STONE_COVER_CLASSES[name] then
                    mult = 0.60
                elseif name and WOOD_COVER_CLASSES[name] then
                    mult = 0.75
                end
                if mult < bestMult then
                    bestMult = mult
                end
            end
        end
    end
    if bestMult == 1.0 and _G.state and _G.state.map and _G.state.map.getOverpassHeight
        and _G.state.map:getOverpassHeight(tx, ty) > 0 then
        local offsets = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for i = 1, 4 do
            local nx, ny = tx + offsets[i][1], ty + offsets[i][2]
            if _G.isGlobalCoordInsideMap(nx, ny) then
                local nStructs = _G.allObjectsFromSubclassAtGlobal(nx, ny, Structure)
                for _, obj in ipairs(nStructs) do
                    if not (obj.class and obj.class.IS_WALL_ATTACHMENT) then
                        local base = dereferenceParent(obj)
                        if base and not base.toBeDeleted and not (base.class and base.class.IS_WALL_ATTACHMENT)
                            and isTileInArchOverpass(base, tx, ty) then
                            local name = base.class and base.class.name
                            if name and STONE_COVER_CLASSES[name] and 0.60 < bestMult then
                                bestMult = 0.60
                            elseif name and WOOD_COVER_CLASSES[name] and 0.75 < bestMult then
                                bestMult = 0.75
                            end
                        end
                    end
                end
            end
        end
    end
    return bestMult
end

function ArrowController:modifyDamageForTile(damage, gx, gy, attackerHeight, targetHeight)
    local mult = self:getRangedDamageMultiplier(gx, gy, attackerHeight, targetHeight)
    if mult < 1 then
        return math.max(1, math.floor((damage or 0) * mult + 0.5))
    end
    return damage
end

local function sign(x)
    return x > 0 and 1 or x < 0 and -1 or 0
end

local function distanceFrom(x1, y1, x2, y2)
    return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
end

local function anglerad(x1, y1, x2, y2)
    return math.atan2(y2 - y1, x2 - x1)
end

local function getTerrainHeight(gx, gy)
    if not (_G.state and _G.state.map and _G.state.map.heightmap) then
        return 0
    end
    local map = _G.state.map
    local cx, cy, xx, yy = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if map.heightmap[cx] and map.heightmap[cx][cy] and map.heightmap[cx][cy][xx] then
        return (map.heightmap[cx][cy][xx][yy] or 0) * 2
    end
    return 0
end

local function getTileElevation(gx, gy, layer)
    if not (_G.state and _G.state.map and _G.state.map.heightmap) then
        return 0
    end
    local map = _G.state.map
    local h = getTerrainHeight(gx, gy)
    local wh = 0
    if map.getEffectiveWalkingHeight then
        wh = map:getEffectiveWalkingHeight(gx, gy, layer or 0) or 0
    elseif map.getWalkingHeight then
        wh = map:getWalkingHeight(gx, gy) or 0
    end
    return h + wh
end

local function isHostileFaction(projFaction, targetFaction, friendlyFire)
    if friendlyFire then
        return true
    end
    if projFaction == nil or targetFaction == nil then
        return false
    end
    if projFaction == Factions.NEUTRAL or targetFaction == Factions.NEUTRAL then
        return false
    end
    return projFaction ~= targetFaction
end

local function applyDefaultKnockback(unit, impactGX, impactGY, knockback)
    if not unit or knockback <= 0 or unit.isDead or unit.toBeDeleted then
        return
    end
    local map = _G.state and _G.state.map
    if not map then
        return
    end
    local dx = (unit.gx or impactGX) - impactGX
    local dy = (unit.gy or impactGY) - impactGY
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 0.001 then
        dx, dy = 1, 0
    else
        dx, dy = dx / dist, dy / dist
    end
    local maxW = (map.getMapWidthInTiles and map:getMapWidthInTiles())
        or ((_G.chunksWide or 8) * (_G.chunkWidth or 64))
    local maxH = (map.getMapHeightInTiles and map:getMapHeightInTiles())
        or ((_G.chunksHigh or _G.chunksWide or 8) * (_G.chunkHeight or _G.chunkWidth or 64))
    local curX = math.floor(unit.gx or impactGX)
    local curY = math.floor(unit.gy or impactGY)
    local curHeight = (unit.getWalkingHeight and unit:getWalkingHeight())
        or (map.getWalkingHeight and map:getWalkingHeight(curX, curY))
        or 0
    local canClimb = unit.canClimb and unit:canClimb() == true
    local steps = math.max(1, math.floor(knockback + 0.5))
    for step = steps, 1, -1 do
        local nx = math.floor((unit.gx or impactGX) + dx * step + 0.5)
        local ny = math.floor((unit.gy or impactGY) + dy * step + 0.5)
        if nx >= 0 and ny >= 0 and nx < maxW and ny < maxH
            and (not map.getWalkable or map:getWalkable(nx, ny) == 0) then
            local destHeight = (map.getWalkingHeight and map:getWalkingHeight(nx, ny)) or 0
            local overpassH = (map.getOverpassHeight and map:getOverpassHeight(nx, ny)) or 0
            if (unit.elevationLayer or 0) == 1 and overpassH > 0 then
                destHeight = overpassH
            end
            local climbAllowed = canClimb or destHeight <= 0
            local stepUpAllowed = (destHeight - curHeight) <= 24
            if climbAllowed and stepUpAllowed then
                unit.gx = nx + 0.5
                unit.gy = ny + 0.5
                unit.fx = unit.gx * 1000
                unit.fy = unit.gy * 1000
                if overpassH <= 0 and (unit.elevationLayer or 0) ~= 0 then
                    unit.elevationLayer = 0
                end
                if unit.clearPath then
                    unit:clearPath()
                    unit.pathState = "none"
                end
                if unit.updatePosition and unit.locationsCx then
                    unit:updatePosition()
                elseif _G.state and _G.state.combatSpatialIndex and _G.state.combatSpatialIndex:contains(unit) then
                    _G.state.combatSpatialIndex:update(unit)
                end
                return
            end
        end
    end
end

local Projectile = _G.class("Arrow")

function Projectile:initialize(
    originx, originy, hsp, vsp, direction, lowArc, originh, onhit, config, options, controller
)
    config = config or PROJECTILE_TYPES.arrow
    options = options or {}

    self.controller = controller
    self.config = config
    self.projectileType = config.name or "arrow"
    self.renderer = config.renderer or "arrow_images"
    self.flying = true
    self.hsp = hsp
    self.vsp = vsp
    self.direction = direction
    self.arrowAngle = 0
    self.lowArc = lowArc
    self.gravity = options.gravity or config.gravity or 1.0
    self.lowArcModifier = config.lowArcModifier or 13
    self.highArcModifier = config.highArcModifier or 20
    self.spinSpeed = config.spinSpeed or 0
    self.elapsed = 0

    local startHeight = originh or 0
    self.altitude = 40 + startHeight
    self.fx, self.fy = originx, originy
    self._x, self._y = 0, ARROW_CONSTANT - 40 - startHeight

    self.damage = options.damage ~= nil and options.damage or (config.damage or 0)
    self.splashRadius = options.splashRadius ~= nil and options.splashRadius or (config.splashRadius or 0)
    self.structureDamageMultiplier = options.structureDamageMultiplier ~= nil
        and options.structureDamageMultiplier or (config.structureDamageMultiplier or 1.0)
    self.fire = options.fire ~= nil and options.fire or (config.fire or false)
    self.poison = options.poison ~= nil and options.poison or (config.poison or false)
    self.poisonDuration = options.poisonDuration ~= nil and options.poisonDuration or (config.poisonDuration or 0)
    self.poisonDps = options.poisonDps ~= nil and options.poisonDps or (config.poisonDps or 0)
    self.knockback = options.knockback ~= nil and options.knockback or (config.knockback or 0)
    self.applySplash = options.applySplash ~= false
    self.friendlyFire = options.friendlyFire == true
    self.attacker = options.attacker
    self.faction = options.faction
    self.onFireImpact = options.onFireImpact
    self.onPoisonImpact = options.onPoisonImpact
    self.onKnockback = options.onKnockback
    self.targetLayer = options.targetLayer or 0
    self.targetHeight = options.targetHeight
    self.targetTileGX = options.targetTileGX
    self.targetTileGY = options.targetTileGY
    self.hitTargets = {}

    self.onHit = onhit or function()
    end
    self:registerAsProjectile()
end

function Projectile:registerAsProjectile()
    table.insert(_G.state.projectiles, self)
end

function Projectile:getHorizontalSpriteIndex()
    local val = math.floor((math.deg(self.direction) / 22.5) + 0.5) - 12
    return (val % 16) + 1
end

function Projectile:getVerticalSpriteIndex(reverse)
    -- we have 9 sprites, so that leaves us at about 20 degrees per sprite
    -- vertical angle is from -90 to +90
    local angle = self.arrowAngle
    if type(angle) ~= "number" or angle ~= angle then
        return 5
    end
    local verticalAngle = math.deg(angle)
    if reverse then
        verticalAngle = -verticalAngle / 2
    end
    if verticalAngle > -10 and verticalAngle <= 10 then
        return 5
    end
    local idx
    if verticalAngle < 0 then
        idx = math.ceil(9 - (verticalAngle + 90) / 20)
    else
        idx = math.floor(10 - (verticalAngle + 90) / 20)
    end
    return math.max(1, math.min(9, idx))
end

function Projectile:applyImpactEffects(impactGX, impactGY)
    if self.fire then
        if type(self.onFireImpact) == "function" then
            self.onFireImpact(self, impactGX, impactGY)
        end
        if self.controller and self.controller.fireImpactHooks then
            for _, hook in ipairs(self.controller.fireImpactHooks) do
                hook(impactGX, impactGY, self)
            end
        end
    end

    if self.poison then
        if type(self.onPoisonImpact) == "function" then
            self.onPoisonImpact(self, impactGX, impactGY)
        end
        if self.controller and self.controller.poisonImpactHooks then
            for _, hook in ipairs(self.controller.poisonImpactHooks) do
                hook(impactGX, impactGY, self)
            end
        end
    end

    if self.applySplash and self.splashRadius > 0 and (self.damage > 0 or self.poison or self.knockback > 0) then
        self:applySplashDamage(impactGX, impactGY)
    end

    if self.config and self.config.landingKey and self.controller then
        self.controller:spawnLandingEffect(
            self.config.landingKey, impactGX, impactGY,
            self.config.pivotX, self.config.pivotY, self.config.scale
        )
    end

    if _G.playSfx and _G.fx then
        if self.projectileType == "diseased_cow" then
            local cowFx = {}
            if _G.fx["cowhitsdust"] then cowFx[#cowFx + 1] = _G.fx["cowhitsdust"] end
            if _G.fx["cowsplat_01"] then cowFx[#cowFx + 1] = _G.fx["cowsplat_01"] end
            if #cowFx > 0 then
                _G.playSfx({ x = 0, y = 0, cx = 0, cy = 0 }, cowFx[math.random(1, #cowFx)])
            end
        end
    end
end

function Projectile:applySplashDamage(impactGX, impactGY)
    local r = self.splashRadius
    local r2 = r * r
    local baseDamage = self.damage or 0

    -- Units in splash radius
    local combatants = _G.state and _G.state.combatants
    if combatants then
        local visitedUnits = {}
        local function processUnit(unit)
            if unit and not visitedUnits[unit] and not unit.toBeDeleted and not unit.isDead then
                visitedUnits[unit] = true
                if isHostileFaction(self.faction, unit.faction, self.friendlyFire) then
                    local dx = (unit.gx or 0) - impactGX
                    local dy = (unit.gy or 0) - impactGY
                    local d2 = dx * dx + dy * dy
                    if d2 <= r2 then
                        local dist = math.sqrt(d2)
                        local falloff = 1 - 0.5 * (dist / math.max(r, 0.001))
                        local dealt = 0
                        if baseDamage > 0 and unit.takeDamage then
                            local dmg = math.max(1, math.floor(baseDamage * falloff + 0.5))
                            dealt = unit:takeDamage(dmg, self.attacker) or dmg
                        end
                        if self.poison then
                            unit.poisoned = true
                            unit.poisonTimer = math.max(unit.poisonTimer or 0, self.poisonDuration)
                            unit.poisonDps = math.max(unit.poisonDps or 0, self.poisonDps)
                            unit.poisonSource = self.attacker
                        end
                        if self.knockback > 0 then
                            if type(self.onKnockback) == "function" then
                                self.onKnockback(unit, self, impactGX, impactGY)
                            else
                                applyDefaultKnockback(unit, impactGX, impactGY, self.knockback)
                            end
                        end
                        self.hitTargets[#self.hitTargets + 1] = {
                            target = unit,
                            kind = "unit",
                            damage = dealt,
                            distance = dist,
                        }
                    end
                end
            end
        end
        local spatialIndex = _G.state and _G.state.combatSpatialIndex
        if spatialIndex then
            if spatialIndex.count ~= #combatants then
                spatialIndex:rebuild(combatants)
            end
            spatialIndex:queryRadius(impactGX, impactGY, r + 1, processUnit)
        else
            local snapshot = {}
            for i = 1, #combatants do
                snapshot[i] = combatants[i]
            end
            for i = 1, #snapshot do
                processUnit(snapshot[i])
            end
        end
    end

    -- Destructible structures in splash radius (never refund)
    if baseDamage > 0 and _G.allObjectsFromSubclassAtGlobal then
        local visitedStructures = {}
        local minX = math.floor(impactGX - r)
        local maxX = math.ceil(impactGX + r)
        local minY = math.floor(impactGY - r)
        local maxY = math.ceil(impactGY + r)
        for tx = minX, maxX do
            for ty = minY, maxY do
                local dx = tx - impactGX
                local dy = ty - impactGY
                local d2 = dx * dx + dy * dy
                if d2 <= r2 then
                    local found = _G.allObjectsFromSubclassAtGlobal(tx, ty, Structure)
                    if found then
                        for _, obj in ipairs(found) do
                            local target = dereferenceParent(obj)
                            if target and not visitedStructures[target] and not target.toBeDeleted
                                and target.class and target.class.DESTRUCTIBLE
                                and isHostileFaction(self.faction, target.faction, self.friendlyFire) then
                                visitedStructures[target] = true
                                local dist = math.sqrt(d2)
                                local falloff = 1 - 0.5 * (dist / math.max(r, 0.001))
                                local dmg = math.max(
                                    1, math.floor(baseDamage * self.structureDamageMultiplier * falloff + 0.5)
                                )
                                local dealt = 0
                                if target.takeDamage then
                                    dealt = target:takeDamage(dmg, self.attacker) or 0
                                elseif target.health then
                                    target.health = math.max(0, target.health - dmg)
                                    dealt = dmg
                                    if target.health <= 0 and _G.DestructionController then
                                        _G.DestructionController:destroyAtLocation(
                                            target.gx, target.gy, false, false, true
                                        )
                                    end
                                end
                                self.hitTargets[#self.hitTargets + 1] = {
                                    target = target,
                                    kind = "structure",
                                    damage = dealt,
                                    distance = dist,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
end

function Projectile:update(dt)
    if not self.flying then return end
    dt = dt or _G.dt
    self.elapsed = self.elapsed + dt
    local speedMod = self.lowArc and self.lowArcModifier or self.highArcModifier
    self.vsp = self.vsp + (dt * speedMod * self.gravity)
    local newy = self._y + (self.vsp * dt * speedMod)
    local newx = self._x + (self.hsp * dt * speedMod)
    if self.hsp ~= 0 then
        self.arrowAngle = math.atan2(newy - self._y, newx - self._x)
    end
    self._x = newx
    self._y = newy
    self.altitude = ARROW_CONSTANT - newy

    local tileGX, tileGY = math.floor(self.fx / 10), math.floor(self.fy / 10)
    local elevationOffsetY
    if self.targetHeight ~= nil and tileGX == self.targetTileGX and tileGY == self.targetTileGY then
        elevationOffsetY = getTerrainHeight(tileGX, tileGY) + self.targetHeight
    else
        elevationOffsetY = getTileElevation(tileGX, tileGY, self.targetLayer)
    end
    if self.altitude <= elevationOffsetY then
        self.hsp = 0
        self.flying = false
        self:applyImpactEffects(tileGX, tileGY)
        self:onHit(tileGX, tileGY)
        self.toBeDeleted = true
        return
    end

    self.fx = self.fx + (self.hsp * dt * speedMod * math.cos(self.direction))
    self.fy = self.fy + (self.hsp * dt * speedMod * math.sin(self.direction))
end

function ArrowController:shootProjectile(projectileType, originUnit, targetGX, targetGY, optionsOrOnHit)
    local config = self:getProjectileConfig(projectileType)
    local options = {}
    local onHit = nil
    if type(optionsOrOnHit) == "function" then
        onHit = optionsOrOnHit
    elseif type(optionsOrOnHit) == "table" then
        options = optionsOrOnHit
        onHit = options.onHit
    end
    if options.attacker == nil then
        options.attacker = originUnit
    end
    if options.faction == nil and originUnit then
        options.faction = originUnit.faction
    end

    local x = 0
    local ox, oy = (originUnit.fx / 1000), (originUnit.fy / 1000)
    local distance = distanceFrom(ox * 10, oy * 10, targetGX * 10, targetGY * 10)
    if distance <= 0 then
        return nil, "too_close"
    end
    local angle = anglerad(targetGX * 10, targetGY * 10, ox * 10, oy * 10) - math.pi
    local _x = distance - x
    local originGX, originGY = math.floor(originUnit.gx), math.floor(originUnit.gy)
    local originLayer = options.originLayer
    if originLayer == nil then
        originLayer = originUnit.elevationLayer or 0
    end
    local elevationOffsetY
    if options.originHeight ~= nil then
        elevationOffsetY = getTerrainHeight(originGX, originGY) + options.originHeight
    else
        elevationOffsetY = getTileElevation(originGX, originGY, originLayer)
    end
    local targetTileGX, targetTileGY = math.floor(targetGX), math.floor(targetGY)
    local targetLayer = options.targetLayer or 0
    local targetElevationOffsetY
    if options.targetHeight ~= nil then
        targetElevationOffsetY = getTerrainHeight(targetTileGX, targetTileGY) + options.targetHeight
    else
        targetElevationOffsetY = getTileElevation(targetTileGX, targetTileGY, targetLayer)
    end
    options.targetLayer = targetLayer
    options.targetTileGX = targetTileGX
    options.targetTileGY = targetTileGY
    local _y = elevationOffsetY - targetElevationOffsetY + 40

    local speed = options.speed or config.speed or 20.0
    local _v = speed * sign(_x)
    local _v2 = _v * _v
    local _g = options.gravity or config.gravity or 1.0
    local _a = _v2 * _v2 - _g * (_g * _x * _x - 2 * _y * _v2)
    if _a < 0 then
        return nil, "out_of_range"
    end

    local lowArc = false
    if not config.forceHighArc then
        local bresenham = require("libraries.bresenham")
        local directLOS = bresenham.los(math.floor(ox), math.floor(oy), targetGX, targetGY, function(gx, gy)
            if gx == math.floor(ox) and gy == math.floor(oy) then return true end
            local tileGX, tileGY = math.floor(gx), math.floor(gy)
            local elevationOffsetAtTile = getTileElevation(tileGX, tileGY, 0)
            if elevationOffsetY > targetElevationOffsetY then
                if elevationOffsetY >= elevationOffsetAtTile - 10
                    and elevationOffsetAtTile + 10 >= targetElevationOffsetY then
                    return true
                end
            else
                if targetElevationOffsetY >= elevationOffsetAtTile - 10
                    and elevationOffsetAtTile + 10 >= elevationOffsetY then
                    return true
                end
            end
            return false
        end)
        lowArc = directLOS or false
    end

    local _b
    if lowArc then
        _b = -(_v2 - math.sqrt(_a)) / (_g * _x)
    else
        _b = -(_v2 + math.sqrt(_a)) / (_g * _x)
    end
    local _an = math.atan(_b)
    local _hsp = math.cos(_an) * _v
    local _vsp = math.sin(_an) * _v

    local proj = Projectile:new(
        ox * 10, oy * 10, _hsp, _vsp, angle, lowArc, elevationOffsetY, onHit, config, options, self
    )
    if _G.playSfx and _G.fx and originUnit then
        local launchFx = nil
        local pType = config.name or projectileType
        if pType == "arrow" then
            launchFx = { _G.fx["bowtwang 22k"], _G.fx["arrowswish1 22k"], _G.fx["arrowswish2 22k"] }
        elseif pType == "flaming_arrow" then
            launchFx = {
                _G.fx["flamearrow_01"], _G.fx["flamearrow_02"],
                _G.fx["flamearrow_03"], _G.fx["flamearrow_04"],
            }
        elseif pType == "boulder" then
            launchFx = { _G.fx["tr_fire1"], _G.fx["tr_fire2"], _G.fx["tr_fire3"] }
        elseif pType == "boulder_medium" then
            launchFx = { _G.fx["ca_fire1"], _G.fx["ca_fire2"], _G.fx["ca_fire3"] }
        elseif pType == "boulder_small" then
            launchFx = { _G.fx["ma_fire1"], _G.fx["ma_fire2"], _G.fx["ma_fire3"] }
        elseif pType == "crossbow_bolt" then
            launchFx = { _G.fx["cbow_04"], _G.fx["cbow_05"] }
        end
        if launchFx then
            local valid = {}
            for _, s in ipairs(launchFx) do
                if s then valid[#valid + 1] = s end
            end
            if #valid > 0 then
                _G.playSfx(originUnit, valid[math.random(1, #valid)])
            end
        end
    end
    return proj
end

function ArrowController:shootArrow(originUnit, targetGX, targetGY, onHit)
    return self:shootProjectile("arrow", originUnit, targetGX, targetGY, onHit)
end

local function drawAtlasQuad(atlas, quad, baseX, baseY, scale)
    if not atlas or not quad then
        return
    end
    local qOff = _G.quadOffset and _G.quadOffset[quad]
    local qx = (qOff and qOff[1]) or 0
    local qy = (qOff and qOff[2]) or 0
    love.graphics.draw(atlas, quad, baseX + qx * scale, baseY + qy * scale, 0, scale, scale)
end

local worldToScreenXY = RenderUtils.worldToScreenXY

function ArrowController:update(dt)
    if #self.landingEffects == 0 then
        return
    end
    local delta = dt or _G.dt or 0
    if delta <= 0 then
        return
    end
    for i = #self.landingEffects, 1, -1 do
        local eff = self.landingEffects[i]
        eff.elapsed = eff.elapsed + delta
        if eff.elapsed >= eff.duration then
            table.remove(self.landingEffects, i)
        end
    end
end

function ArrowController:draw()
    local quads = nil
    local atlas = _G.objectAtlas
    local scaleX = _G.state.scaleX

    for _, proj in ipairs(_G.state.projectiles) do
        local gx, gy = proj.fx / 10, proj.fy / 10
        local sx, sy = gx + proj.altitude / 50, gy
        local fx, fy = worldToScreenXY(gx, gy, scaleX)
        local sfx, sfy = worldToScreenXY(sx, sy, scaleX)

        local elevationOffsetY = getTileElevation(math.floor(gx), math.floor(gy), proj.targetLayer)
        local cfg = proj.config or PROJECTILE_TYPES.arrow
        local pivotX = cfg.pivotX or 27
        local pivotY = cfg.pivotY or 27
        local projScale = scaleX * (cfg.scale or 1) + (cfg.extraScale or 0)
        local shadowScale = scaleX * (cfg.shadowScale or 1)

        if proj.renderer == "atlas_directional" and atlas then
            quads = quads or loadMissileQuads()
            local hIdx = proj:getHorizontalSpriteIndex()
            local vIdx = proj:getVerticalSpriteIndex()
            local svIdx = proj:getVerticalSpriteIndex(true)
            local spriteSet = quads and quads[cfg.spriteKey]
            local shadowSet = quads and quads[cfg.shadowKey or cfg.spriteKey]
            local quad = spriteSet and spriteSet[hIdx] and spriteSet[hIdx][vIdx]
            local sQuad = shadowSet and shadowSet[hIdx] and shadowSet[hIdx][svIdx]
            if quad then
                love.graphics.setColor(1, 1, 1, 1)
                drawAtlasQuad(
                    atlas, quad,
                    fx - pivotX * projScale,
                    fy - pivotY * projScale + (-proj.altitude) * scaleX,
                    projScale
                )
                if sQuad then
                    love.graphics.setColor(0, 0, 0, 0.7)
                    drawAtlasQuad(
                        atlas, sQuad,
                        sfx - pivotX * shadowScale,
                        sfy - pivotY * shadowScale + elevationOffsetY * scaleX,
                        shadowScale
                    )
                end
            else
                local arrowImages = loadArrowImages()
                local img = arrowImages and arrowImages[hIdx] and arrowImages[hIdx][vIdx]
                if img then
                    love.graphics.setColor(1, 1, 1, 1)
                    love.graphics.draw(
                        img,
                        fx - 27 * scaleX,
                        fy - 27 * scaleX + (-proj.altitude) * scaleX,
                        nil, scaleX + 0.2
                    )
                end
            end
        elseif proj.renderer == "atlas_spin" and atlas then
            quads = quads or loadMissileQuads()
            local frames = quads and quads[cfg.spriteKey]
            local shadowFrames = quads and quads[cfg.shadowKey]
            if frames and #frames > 0 then
                local fIdx = (math.floor((proj.elapsed or 0) * (proj.spinSpeed or 10)) % #frames) + 1
                local quad = frames[fIdx]
                love.graphics.setColor(1, 1, 1, 1)
                drawAtlasQuad(
                    atlas, quad,
                    fx - pivotX * projScale,
                    fy - pivotY * projScale + (-proj.altitude) * scaleX,
                    projScale
                )
                if shadowFrames and #shadowFrames > 0 then
                    local altNorm = math.max(0, math.min(1, proj.altitude / 220))
                    local sIdx = math.min(#shadowFrames, math.floor(altNorm * (#shadowFrames - 1)) + 1)
                    local sPivotX = cfg.shadowPivotX or pivotX
                    local sPivotY = cfg.shadowPivotY or pivotY
                    love.graphics.setColor(0, 0, 0, 0.6)
                    drawAtlasQuad(
                        atlas, shadowFrames[sIdx],
                        sfx - sPivotX * shadowScale,
                        sfy - sPivotY * shadowScale + elevationOffsetY * scaleX,
                        shadowScale
                    )
                end
            end
        else
            -- Default standalone arrow sprite renderer
            local arrowImages = loadArrowImages()
            local hIdx = proj:getHorizontalSpriteIndex()
            local vIdx = proj:getVerticalSpriteIndex()
            local svIdx = proj:getVerticalSpriteIndex(true)
            local img = arrowImages and arrowImages[hIdx] and arrowImages[hIdx][vIdx]
            local sImg = arrowImages and arrowImages[hIdx] and arrowImages[hIdx][svIdx]
            if img then
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(
                    img,
                    fx - 27 * scaleX,
                    fy - 27 * scaleX + (-proj.altitude) * scaleX,
                    nil, scaleX + 0.2
                )
            end
            if sImg then
                love.graphics.setColor(0, 0, 0, 0.7)
                love.graphics.draw(
                    sImg,
                    sfx - 27 * scaleX,
                    sfy - 27 * scaleX + elevationOffsetY * scaleX,
                    nil, scaleX
                )
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
    end

    -- Draw brief impact/landing overlays (e.g., diseased cow splash)
    if #self.landingEffects > 0 and atlas then
        quads = quads or loadMissileQuads()
        for i = 1, #self.landingEffects do
            local eff = self.landingEffects[i]
            local frames = quads and quads[eff.landingKey]
            if frames and #frames > 0 then
                local idx = math.min(#frames, math.floor((eff.elapsed / math.max(0.01, eff.duration)) * #frames) + 1)
                local fx, fy = worldToScreenXY(eff.gx, eff.gy, scaleX)
                local eScale = scaleX * (eff.scale or 1)
                local elev = getTileElevation(math.floor(eff.gx), math.floor(eff.gy))
                love.graphics.setColor(1, 1, 1, 1)
                drawAtlasQuad(
                    atlas, frames[idx],
                    fx - eff.pivotX * eScale,
                    fy - eff.pivotY * eScale + elev * scaleX,
                    eScale
                )
            end
        end
        love.graphics.setColor(1, 1, 1, 1)
    end
end

function ArrowController:initResources()
    return loadArrowImages() ~= nil
end

function ArrowController:areArrowImagesLoaded()
    return images ~= nil
end

function ArrowController:resetArrowImagesCache()
    images = nil
end

return ArrowController:new()
