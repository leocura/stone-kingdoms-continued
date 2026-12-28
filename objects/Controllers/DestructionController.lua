local Structure = require("objects.Structure")
local ActionBar = require("states.ui.ActionBar")
local tileQuads = require("objects.object_quads")
local RenderUtils = require("objects.Controllers.RenderUtils")
local Events = require("objects.Enums.Events")

local FIRE_LOOP_ASSETS = {
    "assets/tiles/generated/building_fire_loop_1.png",
    "assets/tiles/generated/building_fire_loop_2.png",
}

local MAX_VFX_OVERLAYS = 128

local DESTROYED_TOWER_QUADS = {
    WoodenDefenseTower = "large_wooden_tower_destroyed",
    WoodenPerimeterTower = "medium_wooden_tower_destroyed",
    WoodenTower = "wood_tower_destroyed",
    PerimeterTower = "stone_lookout_tower_destroyed",
    DefenseTower = "wood_and_stone_lookout_destroyed",
    RoundTower = "stone_lookout_tower_destroyed",
    SquareTower = "stone_lookout_tower_destroyed",
}

local DAMAGE_QUAD_FAMILIES = {
    smoke_loop = _G.indexQuads("smoke_30_loop", 16),
    smoke_puff = _G.indexQuads("smoke_30_puff", 16),
    diagonal_walls_damaged = _G.indexQuads("diagonal_walls_damaged", 28),
    tile_land3_destroyed_wall = _G.indexQuads("tile_land3_destroyed_wall", 9),
    stone_rubble = _G.indexQuads("stone_rubble_", 9),
    stone_rubble_1 = _G.indexQuads("stone_rubble_1", 16),
    stone_rubble_3 = _G.indexQuads("stone_rubble_3", 16),
    ruins_1x1 = _G.indexQuads("ruins_1x1", 28),
    ruins_2x2 = _G.indexQuads("ruins_2x2", 6),
    ruins_3x3 = _G.indexQuads("ruins_3x3", 3),
    rock_chips = _G.indexQuads("rock_chips", 16),
    wood_chips = _G.indexQuads("wood_chips", 16),
    tile_destroyed_stone = _G.indexQuads("tile_destroyed_stone", 32),
    fire_loop = _G.indexQuads("anim_boiled_oil_fire", 16),
}

local fireImages = nil
local function getFireImages()
    if not fireImages then
        fireImages = {}
        for i, path in ipairs(FIRE_LOOP_ASSETS) do
            local img = RenderUtils.loadImageSafe(path)
            if img then
                fireImages[i] = img
            end
        end
    end
    return fireImages
end

local function isStoneClassName(name)
    if not name then
        return false
    end
    if string.find(name, "Wooden") or string.find(name, "Wood") then
        return false
    end
    return string.find(name, "Stone") ~= nil
        or string.find(name, "Keep") ~= nil
        or string.find(name, "Fortress") ~= nil
        or string.find(name, "Stronghold") ~= nil
        or string.find(name, "Quarry") ~= nil
        or string.find(name, "PerimeterTower") ~= nil
        or string.find(name, "DefenseTower") ~= nil
        or string.find(name, "RoundTower") ~= nil
        or string.find(name, "SquareTower") ~= nil
        or string.find(name, "Church") ~= nil
        or string.find(name, "Cathedral") ~= nil
        or string.find(name, "Chapel") ~= nil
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
    local fx = sx - _G.state.viewXview - (sx - _G.state.viewXview) * (1 - _G.state.scaleX)
    local fy = sy - _G.state.viewYview
        - (sy - _G.state.viewYview) * (1 - _G.state.scaleX)
        - elevationOffsetY * _G.state.scaleX
    return fx, fy
end

local DestructionController = _G.class("Destruction Controller")
DestructionController.static.FIRE_LOOP_ASSETS = FIRE_LOOP_ASSETS
DestructionController.static.DESTROYED_TOWER_QUADS = DESTROYED_TOWER_QUADS
DestructionController.static.DAMAGE_QUAD_FAMILIES = DAMAGE_QUAD_FAMILIES

---Initializes the Destruction Controller by assigning variables. Sets it to not active by default.
function DestructionController:initialize()
    self.active = false
    self.destructionCursorImg = love.image.newImageData("assets/ui/cursor_destroy.png")
    self.destructionCursor = love.mouse.newCursor(self.destructionCursorImg, 1, 1)
    self.cursorImg = love.image.newImageData("assets/ui/cursor.png")
    self.cursor = love.mouse.newCursor(self.cursorImg, 2, 2)
    self.prevGX = 0
    self.prevGY = 0
    self.vfxOverlays = {}
    self.vfxClock = 0
end

---Selects a rubble or destroyed tower quad key for a destroyed structure.
---@param structure table
---@return string quadKey, userdata quad, boolean isDestroyedTower
function DestructionController:selectRubbleVisual(structure)
    local className = structure and structure.class and structure.class.name or ""
    local towerQuadKey = DESTROYED_TOWER_QUADS[className]
    if towerQuadKey and tileQuads[towerQuadKey] then
        return towerQuadKey, tileQuads[towerQuadKey], true
    end
    local w = (structure and structure.class and structure.class.WIDTH) or 1
    local l = (structure and structure.class and structure.class.LENGTH) or 1
    local footprint = math.max(w, l)
    local isStone = isStoneClassName(className)
    if footprint >= 3 then
        local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.ruins_3x3)
        return "ruins_3x3 (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.ruins_3x3[idx], false
    elseif footprint == 2 then
        local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.ruins_2x2)
        return "ruins_2x2 (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.ruins_2x2[idx], false
    elseif isStone and string.find(className, "Wall") then
        local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.tile_land3_destroyed_wall)
        return "tile_land3_destroyed_wall (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.tile_land3_destroyed_wall[idx], false
    elseif isStone then
        local pick = math.random(1, 4)
        if pick == 1 then
            local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.tile_destroyed_stone)
            return "tile_destroyed_stone (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.tile_destroyed_stone[idx], false
        elseif pick == 2 then
            local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.stone_rubble_1)
            return "stone_rubble_1 (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.stone_rubble_1[idx], false
        elseif pick == 3 then
            local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.stone_rubble_3)
            return "stone_rubble_3 (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.stone_rubble_3[idx], false
        else
            local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.stone_rubble)
            return "stone_rubble_ (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.stone_rubble[idx], false
        end
    end
    local idx = math.random(1, #DAMAGE_QUAD_FAMILIES.ruins_1x1)
    return "ruins_1x1 (" .. idx .. ")", DAMAGE_QUAD_FAMILIES.ruins_1x1[idx], false
end

function DestructionController:pushVfxOverlay(entry)
    self.vfxOverlays = self.vfxOverlays or {}
    if #self.vfxOverlays >= MAX_VFX_OVERLAYS then
        table.remove(self.vfxOverlays, 1)
    end
    self.vfxOverlays[#self.vfxOverlays + 1] = entry
end

---Spawns lightweight rubble/tower, chip, and smoke overlays without blocking tiles.
---@param structure table
function DestructionController:spawnDestructionVfx(structure)
    if not structure then
        return
    end
    local w = (structure.class and structure.class.WIDTH) or 1
    local l = (structure.class and structure.class.LENGTH) or 1
    local cx = structure.gx + (w - 1) * 0.5
    local cy = structure.gy + (l - 1) * 0.5
    local className = structure.class and structure.class.name or ""
    local isStone = isStoneClassName(className)

    local rubbleKey, rubbleQuad, isTower = self:selectRubbleVisual(structure)
    self:pushVfxOverlay({
        kind = isTower and "destroyed_tower" or "rubble",
        className = className,
        gx = cx,
        gy = cy,
        quadKey = rubbleKey,
        quad = rubbleQuad,
        age = 0,
        ttl = isTower and 45 or 30,
    })

    local chipFamily = isStone and "rock_chips" or "wood_chips"
    self:pushVfxOverlay({
        kind = "chips",
        className = className,
        gx = cx,
        gy = cy,
        family = chipFamily,
        frames = DAMAGE_QUAD_FAMILIES[chipFamily],
        age = 0,
        ttl = 1.2,
    })

    self:pushVfxOverlay({
        kind = "smoke",
        className = className,
        gx = cx,
        gy = cy,
        family = "smoke_30_puff",
        frames = DAMAGE_QUAD_FAMILIES.smoke_puff,
        age = 0,
        ttl = 6.0,
    })
end

function DestructionController:updateVfx(dt)
    local delta = dt or 0
    if delta <= 0 then
        return
    end
    self.vfxClock = (self.vfxClock or 0) + delta
    if not self.vfxOverlays or #self.vfxOverlays == 0 then
        return
    end
    local alive = {}
    for _, entry in ipairs(self.vfxOverlays) do
        entry.age = (entry.age or 0) + delta
        if entry.age < (entry.ttl or 0) then
            alive[#alive + 1] = entry
        end
    end
    self.vfxOverlays = alive
end

function DestructionController:drawVfx()
    if _G.testMode or not _G.state or not love or not love.graphics then
        return
    end
    local scale = _G.state.scaleX or 1
    local atlas = _G.objectAtlas
    local prevR, prevG, prevB, prevA = love.graphics.getColor()

    if self.vfxOverlays and atlas then
        for _, entry in ipairs(self.vfxOverlays) do
            local fx, fy = worldToScreen(entry.gx, entry.gy)
            local alpha = 1
            local remaining = (entry.ttl or 1) - (entry.age or 0)
            if remaining < 2 then
                alpha = math.max(0, remaining / 2)
            end
            love.graphics.setColor(1, 1, 1, alpha)
            if entry.kind == "rubble" or entry.kind == "destroyed_tower" then
                if entry.quad then
                    local _, _, qw, qh = entry.quad:getViewport()
                    love.graphics.draw(
                        atlas, entry.quad, fx - qw * 0.5 * scale, fy - qh * 0.8 * scale, 0, scale, scale
                    )
                end
            elseif entry.frames and #entry.frames > 0 then
                local idx = (math.floor((entry.age or 0) * 12) % #entry.frames) + 1
                local quad = entry.frames[idx]
                if quad then
                    local _, _, qw, qh = quad:getViewport()
                    local rise = (entry.kind == "smoke") and ((entry.age or 0) * 10 * scale) or 0
                    love.graphics.draw(
                        atlas, quad, fx - qw * 0.5 * scale, fy - qh * scale - rise, 0, scale, scale
                    )
                end
            end
        end
    end

    if _G.Commander and _G.Commander.damagedStructures then
        local flames = getFireImages()
        local clock = self.vfxClock or 0
        for struct in pairs(_G.Commander.damagedStructures) do
            if struct and not struct.toBeDeleted and (struct.health or 0) > 0 and struct.maxHealth then
                local dmgState = struct.getDamageState and struct:getDamageState() or struct.damageState
                if dmgState == "burning" or dmgState == "damaged" then
                    local w = (struct.class and struct.class.WIDTH) or 1
                    local l = (struct.class and struct.class.LENGTH) or 1
                    local fx, fy = worldToScreen(struct.gx + (w - 1) * 0.5, struct.gy + (l - 1) * 0.5)
                    love.graphics.setColor(1, 1, 1, 0.92)
                    if dmgState == "burning" then
                        local nativeFire = DAMAGE_QUAD_FAMILIES.fire_loop
                        if atlas and nativeFire and #nativeFire > 0 then
                            local fQuad = nativeFire[(math.floor(clock * 12) % #nativeFire) + 1]
                            local _, _, fw, fh = fQuad:getViewport()
                            love.graphics.draw(
                                atlas, fQuad, fx - fw * 0.5 * scale, fy - fh * 0.85 * scale, 0, scale, scale
                            )
                        elseif flames and #flames > 0 then
                            local fireImg = flames[(math.floor(clock * 6) % #flames) + 1]
                            local fw, fh = fireImg:getWidth(), fireImg:getHeight()
                            love.graphics.draw(fireImg, fx - fw * 0.5 * scale, fy - fh * 0.85 * scale, 0, scale, scale)
                        end
                        if atlas and #DAMAGE_QUAD_FAMILIES.smoke_loop > 0 then
                            local sIdx = (math.floor(clock * 10) % #DAMAGE_QUAD_FAMILIES.smoke_loop) + 1
                            local sQuad = DAMAGE_QUAD_FAMILIES.smoke_loop[sIdx]
                            local _, _, sw, sh = sQuad:getViewport()
                            love.graphics.draw(
                                atlas, sQuad, fx - sw * 0.5 * scale, fy - (sh + 28) * scale, 0, scale, scale
                            )
                        end
                    elseif dmgState == "damaged" and atlas then
                        local dFrames = isStoneClassName(struct.class and struct.class.name)
                            and DAMAGE_QUAD_FAMILIES.diagonal_walls_damaged
                            or DAMAGE_QUAD_FAMILIES.smoke_puff
                        if dFrames and #dFrames > 0 then
                            local dQuad = dFrames[(math.floor(clock * 6) % #dFrames) + 1]
                            local _, _, dw, dh = dQuad:getViewport()
                            love.graphics.draw(
                                atlas, dQuad, fx - dw * 0.5 * scale, fy - dh * 0.75 * scale, 0, scale, scale
                            )
                        end
                    end
                end
            end
        end
    end

    love.graphics.setColor(prevR, prevG, prevB, prevA)
end

---Toggles between deleting and not deleting.
---@return boolean self.active whether destruction mode is active or not.
function DestructionController:toggle()
    self.active = not self.active
    if (self.active) then
        love.mouse.setCursor(self.destructionCursor)
        _G.BuildController:disable()
        if _G.BuildController.onBuildCallback then
            _G.BuildController.onBuildCallback()
            _G.BuildController.onBuildCallback = nil
        end
    else
        love.mouse.setCursor(self.cursor)
    end
    return self.active
end

---Checks if the player is currently trying to delete something, then tries to delete the object.
function DestructionController:update()
    if self.active and love.mouse.isDown(1) then
        local mx, my = love.mouse.getPosition()
        local gx, gy = _G.getTerrainTileOnMouse(mx, my)
        if self.prevGX ~= gx or self.prevGY ~= gy then
            self:destroyAtLocation(gx, gy)
            self.prevGX, self.prevGY = gx, gy
        end
    else
        self.prevGX, self.prevGY = 0, 0
    end
end

---Disables the Destruction Controller.
function DestructionController:disable()
    self.active = false
    love.mouse.setCursor(self.cursor)
end

---Destroy an object at a given location.
---@param gx number X coordinate of the structure.
---@param gy number Y coordinate of the structure.
---@param force boolean ignores the static class variable DESTRUCTIBLE.
---@param targetAlias boolean doesn't destroy the parent structure, but only the alias at that specific spot.
---@param noRefund boolean skips demolition refund when destroyed in combat.
---@param explicitTarget? table optional explicit structure instance (e.g. from Structure:takeDamage).
function DestructionController:destroyAtLocation(gx, gy, force, targetAlias, noRefund, explicitTarget)
    local structure = nil
    if explicitTarget and not explicitTarget.toBeDeleted then
        structure = targetAlias and explicitTarget or (explicitTarget.parent or explicitTarget)
    else
        local attachment = nil
        if not targetAlias and _G.allObjectsFromSubclassAtGlobal then
            local tileStructs = _G.allObjectsFromSubclassAtGlobal(gx, gy, Structure)
            for _, s in ipairs(tileStructs) do
                if s and not s.toBeDeleted and s.class and s.class.IS_WALL_ATTACHMENT then
                    attachment = s
                    break
                end
            end
        end
        if attachment then
            structure = attachment
        else
            structure = _G.objectFromSubclassAtGlobal(gx, gy, Structure)
            if structure and not targetAlias then
                structure = structure.parent or structure
            end
        end
    end
    if structure then
        -- check if structure is destructible
        if structure.class.DESTRUCTIBLE or force then
            if structure.health then
                structure.health = -1
            end
            local buildings = require("objects.buildings")
            local StructureStats = require("objects.Combat.StructureStats")
            if structure.class.IS_WALL_ATTACHMENT and not targetAlias then
                local canRefund = (not noRefund) and (not structure.isFreePlacement)
                    and StructureStats.isRefundable(structure.class and structure.class.name)
                if canRefund then
                    local buildingDef = structure.class and buildings[structure.class.name]
                    local cost = buildingDef and buildingDef.cost
                    if cost then
                        for t, q in pairs(cost) do
                            local refund = math.floor((q or 0) / 2)
                            if refund > 0 then
                                if t == "gold" then
                                    _G.state.gold = _G.state.gold + refund
                                    ActionBar:updateGoldCount()
                                else
                                    for _ = 1, refund do
                                        _G.stockpile:store(t, 1)
                                    end
                                end
                            end
                        end
                    end
                end
                structure:destroy()
                if _G.BuildingManager then
                    _G.BuildingManager:remove(structure)
                end
                self:spawnDestructionVfx(structure)
                if not force and _G.bus and _G.bus.emit then
                    _G.bus.emit(Events.OnBuildingDestroyed, structure, noRefund == true)
                end
                if _G.playSfx and _G.fx and _G.fx["buildingwreck_01"] then
                    _G.playSfx(structure, _G.fx["buildingwreck_01"])
                end
                return
            end
            if targetAlias then
                local targets = _G.allObjectsFromSubclassAtGlobal(structure.gx, structure.gy, Structure)
                for _, target in ipairs(targets) do
                    if target == structure or target.parent == structure then
                        target:destroy()
                    end
                end
                _G.state.Terrain:terrainSetTileAt(structure.gx, structure.gy, _G.terrainBiome.scarceGrass, nil, true)
                local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(structure.gx, structure.gy)
                _G.state.Terrain:scheduleTerrainUpdate(cx, cy, x, y)
                _G.state.map.buildingheightmap[cx][cy][x][y] = 0
                _G.state.map.shadowmap[cx][cy][x][y] = 0
                _G.state.map:setWalkingHeight(structure.gx, structure.gy, 0)
            else
                local canRefund = (not noRefund) and (not structure.isFreePlacement)
                    and StructureStats.isRefundable(structure.class and structure.class.name)
                if canRefund then
                    local buildingDef = structure.class and buildings[structure.class.name]
                    local cost = buildingDef and buildingDef.cost
                    if cost then
                        for t, q in pairs(cost) do
                            local refund = math.floor((q or 0) / 2)
                            if refund > 0 then
                                if t == "gold" then
                                    _G.state.gold = _G.state.gold + refund
                                    ActionBar:updateGoldCount()
                                else
                                    for _ = 1, refund do
                                        _G.stockpile:store(t, 1)
                                    end
                                end
                            end
                        end
                    end
                end
                local walkableH = (structure.class and structure.class.WALKABLE_HEIGHT) or 0
                if walkableH >= 24 and not structure.class.IS_WALL_ATTACHMENT then
                    local fallenUnits = {}
                    local cascadeAttachments = {}
                    for x = 0, structure.class.WIDTH - 1 do
                        for y = 0, structure.class.LENGTH - 1 do
                            local tx, ty = structure.gx + x, structure.gy + y
                            local tileObjs = _G.allObjectsAtGlobal and _G.allObjectsAtGlobal(tx, ty) or {}
                            for _, obj in ipairs(tileObjs) do
                                if obj and not obj.toBeDeleted then
                                    if obj.class and obj.class.IS_WALL_ATTACHMENT and obj ~= structure then
                                        cascadeAttachments[obj] = true
                                    elseif not fallenUnits[obj] and obj.takeDamage and obj.getWalkingHeight
                                        and (obj.maxHealth or 0) > 0 and not obj.isDead then
                                        if (obj:getWalkingHeight() or 0) >= 24 then
                                            fallenUnits[obj] = true
                                        end
                                    end
                                end
                            end
                        end
                    end
                    for unit in pairs(fallenUnits) do
                        unit.elevationLayer = 0
                        if unit.clearPath then
                            unit:clearPath()
                        end
                        unit.pathState = "none"
                        local fallDmg = math.max(25, math.floor((unit.maxHealth or 50) * 0.45) + 15)
                        unit:takeDamage(fallDmg + (unit.armor or 0), nil)
                    end
                    for att in pairs(cascadeAttachments) do
                        if not att.toBeDeleted then
                            att.health = -1
                            att:destroy()
                            if _G.BuildingManager then
                                _G.BuildingManager:remove(att)
                            end
                        end
                    end
                end
                local destroyedTargets = {}
                for x = 0, structure.class.WIDTH - 1 do
                    for y = 0, structure.class.LENGTH - 1 do
                        -- Set the Terrain under the Structure to scarce grass and remove shadows
                        _G.state.Terrain:terrainSetTileAt(structure.gx + x, structure.gy + y, _G.terrainBiome.scarceGrass, nil, true)
                        local cx, cy, xx, yy = _G.getLocalCoordinatesFromGlobal(structure.gx + x, structure.gy + y)
                        _G.state.map.buildingheightmap[cx][cy][xx][yy] = 0
                        _G.state.map.shadowmap[cx][cy][xx][yy] = 0
                        _G.state.map:setWalkingHeight(structure.gx + x, structure.gy + y, 0)
                        if _G.state.map.setOverpassHeight then
                            _G.state.map:setOverpassHeight(structure.gx + x, structure.gy + y, 0)
                        end
                        if _G.state.map.setTileAccess then
                            _G.state.map:setTileAccess(structure.gx + x, structure.gy + y, 0)
                        end
                        -- Destroy all the Aliases of a Structure (deduplicated)
                        local targets = _G.allObjectsFromSubclassAtGlobal(structure.gx + x, structure.gy + y, Structure)
                        for _, target in ipairs(targets) do
                            if not destroyedTargets[target] and (target == structure or target.parent == structure) then
                                destroyedTargets[target] = true
                                target:destroy()
                            end
                        end
                    end
                end
                _G.BuildingManager:remove(structure)
                for x = 0, structure.class.WIDTH - 1 do
                    for y = 0, structure.class.LENGTH - 1 do
                        self:revertWalkability(structure.gx + x, structure.gy + y)
                    end
                end
                if structure.onDestroyedInWorld then
                    structure:onDestroyedInWorld()
                end
                if walkableH >= 24 and _G.DefenseController and _G.DefenseController.handleWallDestroyed then
                    _G.DefenseController:handleWallDestroyed(structure)
                end

                self:spawnDestructionVfx(structure)

                if not force and _G.bus and _G.bus.emit then
                    _G.bus.emit(Events.OnBuildingDestroyed, structure, noRefund == true)
                end

                if noRefund and _G.bus and _G.bus.emit then
                    local DiplomacyController = require("objects.Controllers.DiplomacyController")
                    local className = structure.class and structure.class.name
                    if className and DiplomacyController.class.static.BREACH_CLASS_NAMES[className] then
                        _G.bus.emit(Events.OnWallBreached, structure)
                    end
                end

                if _G.playSfx and _G.fx then
                    local className = structure.class and structure.class.name or ""
                    local sfxPool = nil
                    if className:find("Tower") then
                        sfxPool = { _G.fx["towersmash_01"], _G.fx["towersmash_02"], _G.fx["towersmash_03"] }
                    elseif className:find("Wall") then
                        sfxPool = {
                            _G.fx["walldrop_01"], _G.fx["walldrop_02"],
                            _G.fx["walldrop_03"], _G.fx["walldrop_04"],
                        }
                    elseif _G.fx["buildingwreck_01"] then
                        sfxPool = { _G.fx["buildingwreck_01"] }
                    end
                    if sfxPool then
                        local valid = {}
                        for _, s in ipairs(sfxPool) do
                            if s then valid[#valid + 1] = s end
                        end
                        if #valid > 0 then
                            _G.playSfx(structure, valid[math.random(1, #valid)])
                        end
                    end
                end
            end
        end
    end
end

-- reverts the terrain to walkable after destruction
---@param gx number X coordinate.
---@param gy number Y coordinate.
function DestructionController:revertWalkability(gx, gy)
    if not _G.state.Terrain:tileShouldBeCliff(gx, gy, true) then
        if _G.shouldTileBeWalkable(gx, gy) and _G.state.map:getWalkable(gx, gy) == 1 then
            _G.state.map:setWalkable(gx, gy, 0)
        end
    end
end

return DestructionController
