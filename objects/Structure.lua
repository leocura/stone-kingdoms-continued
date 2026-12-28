local Object = require("objects.Object")
local TerrainGrounding = require("terrain.TerrainGrounding")
local ReligionController = require("objects.Controllers.ReligionController")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")

local HIT_SFX_THROTTLE = 0.4
local STORAGE_WARNING_THROTTLE = 10
local fallbackStorageWarningTimes = {}

local function getStorageWarningNow()
    if _G.state and _G.state.gameTime ~= nil then
        return _G.state.gameTime
    end
    if love and love.timer and love.timer.getTime then
        return love.timer.getTime()
    end
    return os.clock()
end

local function getStorageWarningTimes()
    if _G.state then
        if not _G.state._storageWarningTimes then
            _G.state._storageWarningTimes = {}
        end
        return _G.state._storageWarningTimes
    end
    return fallbackStorageWarningTimes
end

local function getStructureMountElevation(map, gx, gy)
    if not map then
        return 0
    end
    local wh = 0
    if map.getWalkingHeight then
        wh = map:getWalkingHeight(gx, gy) or 0
    elseif map.walkingHeightmap and map.walkingHeightmap[gx] then
        wh = map.walkingHeightmap[gx][gy] or 0
    end
    local oh = map.getOverpassHeight and (map:getOverpassHeight(gx, gy) or 0) or 0
    return math.max(wh, oh)
end

local function getStructureHitSfxKey(target)
    local name = target.class and target.class.name or ""
    if string.find(name, "Stone") or string.find(name, "Keep")
        or string.find(name, "Fortress") or string.find(name, "Stronghold")
        or string.find(name, "Quarry") or (string.find(name, "Tower") and not string.find(name, "Wooden")) then
        return "mason_chip1"
    end
    return "woodhit_01"
end

---@class Structure : Object
---@field animation table
---@field animated boolean
---@field onClick function onClick function, if declared will enable hovertext tooltip
---@field tile userdata
local Structure = _G.class("Structure", Object)
Structure.static.DAMAGE_FIRE_THRESHOLD = 0.5
Structure.static.DAMAGE_CRACK_THRESHOLD = 0.75

function Structure:initialize(gx, gy, type)
    Object.initialize(self, gx, gy, type)
    self.sleeping = false
    self.restoreExitPoint = false
    self.faction = self.faction ~= nil and self.faction or Factions.PLAYER
    self.health = self.health or 100
    self.maxHealth = self.maxHealth or self.health
    self.damageState = "intact"
    self.isBurning = false
    self.lastHitSfxTime = -math.huge
    _G.addObjectAt(self.cx, self.cy, self.i, self.o, self)
    self.lastBlessed = -ReligionController.class.static.BLESSING_DURATION - 1
end

---@return string damageState "intact"|"damaged"|"burning"|"destroyed"
function Structure:getDamageState()
    local hp = self.health or 0
    local maxHp = self.maxHealth or hp
    if hp <= 0 then
        return "destroyed"
    end
    if maxHp <= 0 then
        return "intact"
    end
    local ratio = hp / maxHp
    if ratio < Structure.static.DAMAGE_FIRE_THRESHOLD then
        return "burning"
    elseif ratio < Structure.static.DAMAGE_CRACK_THRESHOLD then
        return "damaged"
    end
    return "intact"
end

---@return string damageState
function Structure:updateDamageState()
    local state = self:getDamageState()
    self.damageState = state
    self.isBurning = (state == "burning")
    return state
end

---@param amount number
---@param attacker table|nil
---@return number damageDealt
function Structure:takeDamage(amount, attacker)
    local target = self.parent or self
    if target and target["_ref"] and _G.state and _G.state.dereferenceObject then
        target = _G.state:dereferenceObject(target)
    end
    if not target or not target.class or not target.class.DESTRUCTIBLE then
        return 0
    end
    if target.toBeDeleted or (target.health or 0) <= 0 then
        return 0
    end
    if not target.maxHealth or target.maxHealth < target.health then
        target.maxHealth = target.health
    end
    local damage = math.max(0, amount or 0)
    if damage <= 0 then
        return 0
    end
    target.health = math.max(0, target.health - damage)
    if target.updateDamageState then
        target:updateDamageState()
    end
    if _G.bus then
        _G.bus.emit(Events.OnStructureDamaged, target, damage, attacker, target.health, target.maxHealth)
    end
    local now = (_G.state and _G.state.gameTime) or 0
    if now - (target.lastHitSfxTime or -math.huge) >= HIT_SFX_THROTTLE then
        target.lastHitSfxTime = now
        local sfxKey = getStructureHitSfxKey(target)
        if _G.playSfx and _G.fx and _G.fx[sfxKey] then
            _G.playSfx(target, _G.fx[sfxKey])
        end
    end
    if target.health <= 0 and _G.DestructionController then
        _G.DestructionController:destroyAtLocation(target.gx, target.gy, false, false, true, target)
    end
    return damage
end

---@param self Object|Structure
function Structure:destroy()
    Object.destroy(self)
end

function Structure:getAverageShadowValue()
    local parent = self.parent
    local gx, gy
    local width = self.class.WIDTH
    local length = self.class.LENGTH
    if parent then
        if parent["_ref"] then
            parent = _G.state:dereferenceObject(parent)
        end
        gx, gy = parent.gx, parent.gy
        width, length = parent.class.WIDTH, parent.class.LENGTH
    else
        gx, gy = self.gx, self.gy
    end
    if width and length then
        local totalShadow = 0
        local count = 0
        for x = 0, width do
            for y = 0, length do
                local cx, cy, i, o = _G.getLocalCoordinatesFromGlobal(gx + x, gy + y)
                count = count + 1
                totalShadow = totalShadow + (_G.state.map.shadowmap[cx][cy][i][o] or 0)
            end
        end
        return totalShadow / count
    end
    return 0
end

function Structure:calculateShadowValue()
    local cx, cy, i, o
    local parent = self.parent
    if parent and parent["_ref"] then
        parent = _G.state:dereferenceObject(parent)
    end
    local thisTileheight = self.class.HEIGHT or (parent and parent.class.HEIGHT) or 0
    if parent then
        cx, cy, i, o = parent.cx, parent.cy, parent.i, parent.o
    else
        cx, cy, i, o = self.cx, self.cy, self.i, self.o
    end
    local elevationOffsetY = _G.state.map.heightmap[cx][cy][i][o] or 0
    local elevationValue = 75 * elevationOffsetY / (40 + elevationOffsetY)
    local shadowValue = self:getAverageShadowValue()

    if shadowValue < thisTileheight * 0.8 + elevationValue then
        self.shadowValue = 1
    else
        shadowValue = math.min((shadowValue - elevationValue - thisTileheight) / 40, 0.6)
        self.shadowValue = math.min(0.825, 1 - shadowValue)
    end
end

function Structure:shadeFromTerrainSingleTile()
    Object.calculateShadowValue(self)
    if self.tile then
        self:render()
    elseif self.animation then
        self:animate(_G.dt, true)
    end
end

function Structure:shadeFromTerrain()
    self:calculateShadowValue()
    if self.tile then
        self:render()
    elseif self.animation then
        self:animate(_G.dt, true)
    end
end

function Structure:animateProduction(dt, forceUpdate)
    local mult = 1.0
    if _G.PopularityController and _G.PopularityController.getProductivityMultiplier then
        mult = _G.PopularityController:getProductivityMultiplier()
    end
    return Structure.animate(self, (dt or _G.dt) * mult, forceUpdate)
end

function Structure:animate(dt, forceUpdate)
    dt = dt or _G.dt
    if not self.animation or not self.animated then
        return
    end
    local updated = self.animation:update(dt) or forceUpdate
    -- animation might have called a callback and deleted itself
    if not self.animation or not self.animated then
        return
    end
    if not self.instancemesh and _G.state then
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.animation:getQuad()] then
            offsetX, offsetY = _G.quadOffset[self.animation:getQuad()][1] or 0,
                _G.quadOffset[self.animation:getQuad()][2] or 0
        end
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - getStructureMountElevation(_G.state.map, self.gx, self.gy))
        if not quad then return end
        local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(quad) or "legacy"
        local targetMesh = _G.getChunkMesh and _G.getChunkMesh(self.cx, self.cy, atlasTag)
            or (_G.state.objectMesh and _G.state.objectMesh[self.cx] and _G.state.objectMesh[self.cx][self.cy])
        if not targetMesh then return end
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        y = y - elevationOffsetY
        local qx, qy, qw, qh = quad:getViewport()
        local newVert = _G.getFreeVertexFromTile(self.cx, self.cy, self, atlasTag)
        if newVert then
            self.vertId = newVert
            self.vertCx, self.vertCy = self.cx, self.cy
            self.vertAtlas = atlasTag
            self.instancemesh = targetMesh
            self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, nil, nil, self.pallete)
        end
        return
    end
    if self.instancemesh and updated then
        local offsetX, offsetY = 0, 0
        if _G.quadOffset[self.animation:getQuad()] then
            offsetX, offsetY = _G.quadOffset[self.animation:getQuad()][1] or 0,
                _G.quadOffset[self.animation:getQuad()][2] or 0
        end
        local quad, x, y, _, _, _, _, _, _, _ = self.animation:getFrameInfo(self.x + (self.offsetX or 0) + offsetX,
            self.y + (self.offsetY or 0) + offsetY - getStructureMountElevation(_G.state.map, self.gx, self.gy))
        local elevationOffsetY = TerrainGrounding.sampleElevationOffsetPx(_G.state.map, self.gx, self.gy)
        y = y - elevationOffsetY
        if quad then
            local atlasTag = _G.getQuadAtlasTag and _G.getQuadAtlasTag(quad) or "legacy"
            local prevAtlas = self.vertAtlas or "legacy"
            if prevAtlas ~= atlasTag then
                local cx, cy = self.vertCx or self.cx, self.vertCy or self.cy
                local targetMesh = _G.getChunkMesh and _G.getChunkMesh(cx, cy, atlasTag)
                if not targetMesh then return end
                _G.freeVertexFromTile(cx, cy, self.vertId, prevAtlas)
                local newVert = _G.getFreeVertexFromTile(cx, cy, self, atlasTag)
                if not newVert then
                    self.vertId = nil
                    self.vertAtlas = nil
                    self.instancemesh = nil
                    return
                end
                self.vertId = newVert
                self.vertCx, self.vertCy = cx, cy
                self.vertAtlas = atlasTag
                self.instancemesh = targetMesh
            end
            local qx, qy, qw, qh = quad:getViewport()
            self.instancemesh:setVertex(self.vertId, x, y, self:inferZ(), qx, qy, qw, qh, self.shadowValue, nil, nil, self.pallete)
        end
        return
    end
end

function Structure:serialize()
    local data = {}
    if self.float then
        data.float = _G.state:serializeObject(self.float)
    end
    local objectData = Object.serialize(self)
    for k, v in pairs(objectData) do
        if type(v) ~= "function" and type(v) ~= "userdata" and k ~= "float" then
            data[k] = v
        end
    end
    if data.className then
        data.sleeping = self.sleeping
        data.restoreExitPoint = self.restoreExitPoint
        data.lastBlessed = self.lastBlessed
        data.faction = self.faction
        data.health = self.health
        data.maxHealth = self.maxHealth
        data.isFreePlacement = self.isFreePlacement
        data.damageState = self.damageState
        data.isBurning = self.isBurning
    end
    return data
end

function Structure:respawnWorker(worker, state)
    if not worker then return false end
    worker.state = state
    worker.animated = true
    worker.gx = self.spawnpointGX
    worker.gy = self.spawnpointGY
    worker.fx = worker.gx * 1000 + 500
    worker.fy = worker.gy * 1000 + 500
    local cx, cy, i, o
    i = (worker.gx) % (_G.chunkWidth)
    o = (worker.gy) % (_G.chunkWidth)
    cx = math.floor(worker.gx / _G.chunkWidth)
    cy = math.floor(worker.gy / _G.chunkWidth)
    worker.locationsCx = { cx }
    worker.locationsCy = { cy }
    worker.locationsI = { i }
    worker.locationsO = { o }
    _G.addObjectAt(cx, cy, i, o, worker)
    worker.needNewVertAsap = true
    return true
end

function Structure:emitStorageUnreachable(storageType, reason)
    if storageType ~= "Stockpile" and storageType ~= "Granary" and storageType ~= "Armoury" then
        return false
    end
    local times = getStorageWarningTimes()
    local now = getStorageWarningNow()
    local last = times[storageType]
    if last ~= nil and now >= last and (now - last) < STORAGE_WARNING_THROTTLE then
        return false
    end
    times[storageType] = now
    if _G.bus and _G.bus.emit then
        _G.bus.emit(Events.OnStorageUnreachable, storageType, self, reason)
    end
    local warningTooltip = package.loaded["states.ui.warning_tooltip"]
    if warningTooltip and warningTooltip.ShowTooltip then
        local msg
        if reason == "missing" then
            msg = "No " .. storageType .. " available!"
        else
            msg = storageType .. " is unreachable!"
        end
        pcall(warningTooltip.ShowTooltip, warningTooltip, msg)
    end
    return true
end

function Structure:findExitPointTo(structure, foundCallback)
    local entryPoints = {}
    if structure == "Stockpile" then
        for _, v in ipairs(_G.stockpile.nodeList) do
            entryPoints[#entryPoints + 1] = { x = v.gx, y = v.gy }
        end
        if not next(entryPoints) then
            self:emitStorageUnreachable("Stockpile", "missing")
            foundCallback(false)
            return
        end
    elseif structure == "Granary" then
        for _, v in ipairs(_G.foodpile.nodeList) do
            entryPoints[#entryPoints + 1] = { x = v.gx, y = v.gy }
        end
        if not next(entryPoints) then
            self:emitStorageUnreachable("Granary", "missing")
            foundCallback(false)
            return
        end
    elseif structure == "Armoury" then
        for _, v in ipairs(_G.weaponpile.nodeList) do
            entryPoints[#entryPoints + 1] = { x = v.gx, y = v.gy }
        end
        if not next(entryPoints) then
            self:emitStorageUnreachable("Armoury", "missing")
            foundCallback(false)
            return
        end
    else
        entryPoints = structure:getEntryPoints()
    end
    self.restoreExitPoint = true
    _G.finder:requestPathToMultipleGoalsWithWalkableTargetArea(
        self.gx + math.ceil(self.class.WIDTH / 2),
        self.gy + math.ceil(self.class.LENGTH / 2),
        entryPoints,
        self:getStructureAreaPoints(),
        function(path)
            if path and next(path) ~= nil then
                self:setSpawnPoint(path[1][1], path[1][2])
                foundCallback(true, path)
            else
                self:setSpawnPoint(-1, -1)
                if structure == "Stockpile" or structure == "Granary" or structure == "Armoury" then
                    self:emitStorageUnreachable(structure, "unreachable")
                end
                foundCallback(false)
            end
            self.restoreExitPoint = false
        end
    )
end

---@private
function Structure:getStructureAreaPoints()
    local area = {}
    for x = 0, self.class.WIDTH - 1 do
        for y = 0, self.class.LENGTH - 1 do
            area[#area + 1] = { self.gx + x, self.gy + y }
        end
    end
    return area
end

function Structure:getEntryPoints()
    local endNodes = {}
    for x = -1, self.class.WIDTH do
        if x ~= -1 then
            if _G.state.map:isWalkable(x + self.gx, self.gy - 1) then
                endNodes[#endNodes + 1] = { x = x + self.gx, y = self.gy - 1 }
            end
        end
        if x ~= self.class.WIDTH then
            if _G.state.map:isWalkable(x + self.gx, self.gy + self.class.LENGTH) then
                endNodes[#endNodes + 1] = { x = x + self.gx, y = self.gy + self.class.LENGTH }
            end
        end
    end
    for y = -1, self.class.LENGTH do
        if y ~= -1 then
            if _G.state.map:isWalkable(self.gx - 1, y + self.gy) then
                endNodes[#endNodes + 1] = { x = self.gx - 1, y = y + self.gy }
            end
        end
        if y ~= self.class.LENGTH then
            if _G.state.map:isWalkable(self.gx + self.class.WIDTH, y + self.gy) then
                endNodes[#endNodes + 1] = { x = self.gx + self.class.WIDTH, y = y + self.gy }
            end
        end
    end
    return endNodes
end

function Structure:shadeWithAliases()
    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            local buildingX = self.gx + xx
            local buildingY = self.gy + yy
            local buildings = _G.allObjectsFromSubclassAtGlobal(buildingX, buildingY, Object)
            for i, v in ipairs(buildings) do
                if v.parent == self and v.tile then
                    v.shadowValue = self.shadowValue
                    v:render()
                end
            end
        end
    end
end

function Structure:setSpawnPoint(gx, gy)
    self.spawnpointGX, self.spawnpointGY = gx, gy
end

function Structure:applyBuildingHeightMap(skipNoneBiome, skipWalkable)
    for xx = 0, self.class.WIDTH - 1 do
        for yy = 0, self.class.LENGTH - 1 do
            local buildingX = self.gx + xx
            local buildingY = self.gy + yy
            if not skipNoneBiome then
                _G.terrainSetTileAt(buildingX, buildingY, _G.terrainBiome.none)
            end
            local ccx, ccy, xxx, yyy = _G.getLocalCoordinatesFromGlobal(buildingX, buildingY)
            _G.state.map.buildingheightmap[ccx][ccy][xxx][yyy] = self.class.HEIGHT
            if not skipWalkable then
                _G.state.map:setWalkable(buildingX, buildingY, 1)
            end
        end
    end
    self:shadeFromTerrain()
    self:render()
end

function Structure:load(data)
    Object.initialize(self, data.gx, data.gy, data.type)
    if data.float then
        self.float = _G.state:dereferenceObject(data.float)
        data.float = nil
    end
    self.lastBlessed = data.lastBlessed or (-ReligionController.class.static.BLESSING_DURATION - 1)
    self.faction = data.faction ~= nil and data.faction or Factions.PLAYER
    if data.health ~= nil then
        self.health = data.health
    end
    self.maxHealth = data.maxHealth or self.health or 100
    if data.isFreePlacement ~= nil then
        self.isFreePlacement = data.isFreePlacement == true
    end
    if data.damageState ~= nil then
        self.damageState = data.damageState
    else
        self.damageState = self:getDamageState()
    end
    if data.isBurning ~= nil then
        self.isBurning = data.isBurning == true
    else
        self.isBurning = (self.damageState == "burning")
    end
    if _G.Commander and _G.Commander.damagedStructures and not self.parent
        and (self.health or 0) > 0 and self.maxHealth > 0 and self.health < self.maxHealth then
        _G.Commander.damagedStructures[self] = true
    end
    self.lastHitSfxTime = -math.huge
end

return Structure
