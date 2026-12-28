local _, secondArg = ...
local objectAtlas = (type(secondArg) == "userdata" or type(secondArg) == "table") and secondArg or _G.objectAtlas
local image = love.graphics.newImage("assets/tiles/info_tiles_strip.png")
local ActionBar = require("states.ui.ActionBar")
local WallController = require("objects.Controllers.WallController")
local console = require("libraries.console")
local RESOURCES = require("objects.Enums.Resources")
local Events = require("objects.Enums.Events")
local warningTooltip = require("states.ui.warning_tooltip")
local SID = require("objects.Controllers.LanguageController").lines

local building = require("objects.buildings")
local SchemaDeserialize = require("objects.SchemaDeserialize")
local EconomySync = require("objects.Economy.EconomySync")

local function removeWhileIterating(t, fnKeep)
    local j, n = 1, #t
    for i = 1, n do
        if (fnKeep(t, i, j)) then
            if (i ~= j) then
                t[j] = t[i]
                t[i] = nil
            end
            j = j + 1
        else
            t[i] = nil
        end
    end
    return t
end

local function isAllowedObstacleAt(gx, gy, allowedClasses)
    if not allowedClasses then
        return false
    end
    for _, className in ipairs(allowedClasses) do
        if _G.objectFromClassAtGlobal(gx, gy, className) then
            return true
        end
    end
    return false
end

local BuildController = _G.class("BuildController")
function BuildController:initialize()
    self.width = 0
    self.height = 0
    self.active = false
    self.canAfford = true
    self.start = false
    self.gx = 0
    self.gy = 0
    self.FX = 0
    self.FY = 0
    self.previousGx = 0
    self.previousGy = 0
    self.elevationOffsetY = 0
    self.canBuild = false
    self.previousCanBuild = false
    self.building = ""
    self.batch = love.graphics.newSpriteBatch(image)
    self.quads = {}
    self.cannotBuildBecauseSpecial = false
    self.quads[1] = love.graphics.newQuad(0, 0, 30, 16, image:getWidth(), image:getHeight())
    self.quads[2] = love.graphics.newQuad(30, 0, 30, 16, image:getWidth(), image:getHeight())
    self.quads[3] = love.graphics.newQuad(60, 0, 30, 16, image:getWidth(), image:getHeight())
    self.quads[4] = love.graphics.newQuad(90, 0, 30, 16, image:getWidth(), image:getHeight())
    self.isMultispriteBuilding = false
    self.multispriteSwitchTimer = 0
    self.currentSprite = 1
    self.freeBuildings = false
    self.resourceSound = nil
    self.onBuildCallback = nil
    self.lastBuilding = nil
    self.firstTerrainHeight = nil
    self._lastPlacementWasFree = false
end

function BuildController:disable()
    self.active = false
    warningTooltip:HideTooltip()
end

function BuildController:serialize()
    local data = {}
    data.width = self.width
    data.height = self.height
    data.active = self.active
    data.canAfford = self.canAfford
    data.start = self.start
    data.gx = self.gx
    data.gy = self.gy
    data.FX = self.FX
    data.FY = self.FY
    data.previousGx = self.previousGx
    data.previousGy = self.previousGy
    data.elevationOffsetY = self.elevationOffsetY
    data.canBuild = self.canBuild
    data.previousCanBuild = self.previousCanBuild
    data.building = self.building
    data.cannotBuildBecauseSpecial = self.cannotBuildBecauseSpecial
    return data
end

local BUILD_SCHEMA = {
    width = { type = "integer", min = 0, default = 0 },
    height = { type = "integer", min = 0, default = 0 },
    active = { type = "boolean", default = false },
    canAfford = { type = "boolean", default = true },
    start = { type = "boolean", default = false },
    gx = { type = "number", default = 0 },
    gy = { type = "number", default = 0 },
    FX = { type = "number", default = 0 },
    FY = { type = "number", default = 0 },
    previousGx = { type = "number", default = 0 },
    previousGy = { type = "number", default = 0 },
    elevationOffsetY = { type = "number", default = 0 },
    canBuild = { type = "boolean", default = false },
    previousCanBuild = { type = "boolean", default = false },
    building = { type = "string", default = "" },
    cannotBuildBecauseSpecial = { type = "boolean", default = false },
}

function BuildController:deserialize(data)
    if type(data) ~= "table" then
        self:initialize()
        return
    end
    SchemaDeserialize.apply(self, data, BUILD_SCHEMA)
    self.onBuildCallback = nil
    self.lastBuilding = nil
    self.firstTerrainHeight = nil
    self._lastPlacementWasFree = false
    if self.start then
        ActionBar:showGroup(nil)
    end
end

function BuildController:set(type, callback)
    if _G.DestructionController.active then
        _G.DestructionController:toggle()
    end

    if not building[type] then
        error("want to build an unknown building: " .. tostring(type))
    end
    if WallController:isWallType(type) then
        WallController:setWallType(type)
    end
    self.onBuildCallback = callback
    self.building = type
    if _G.state.map.buildingheightmap[type].quads ~= nil and building[type].quad == nil then
        self.multispriteSwitchTimer = 0
        self.isMultispriteBuilding = 1
        self.currentSprite = 1
    else
        self.isMultispriteBuilding = false
    end
    self.width, self.height = building[type].w, building[type].h
    self.batch:clear()
    for x = 0, self.width - 1 do
        for y = 0, self.height - 1 do
            type = 2
            self.batch:add(self.quads[type], (x - y) * _G.tileWidth * 0.5, (x + y) * _G.tileHeight * 0.5, 0, 1.06666, 1)
        end
    end
    self.batch:flush()
    self.active = true
end

function BuildController:upgradeKeep(level)
    if level == 2 and self:isBuildingAffordable("WoodenKeep") then
        self:purchaseBuilding("WoodenKeep")
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 2, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 4, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX, _G.state.keepY, true, nil, true)
        local WoodenKeep = require("objects.Structures.WoodenKeep")
        local built = WoodenKeep:new(_G.state.keepX, _G.state.keepY)
        if built and _G.BuildingManager and _G.BuildingManager.add then
            _G.BuildingManager:add(built)
        end
        return true
    elseif level == 3 and self:isBuildingAffordable("Keep") then
        self:purchaseBuilding("Keep")
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 2, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 4, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX, _G.state.keepY, true, nil, true)
        local Keep = require("objects.Structures.Keep")
        local built = Keep:new(_G.state.keepX, _G.state.keepY)
        if built and _G.BuildingManager and _G.BuildingManager.add then
            _G.BuildingManager:add(built)
        end
        return true
    elseif level == 4 and self:isBuildingAffordable("Fortress") then
        self:purchaseBuilding("Fortress")
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 2, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX + 4, _G.state.keepY + 7, true, true, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX, _G.state.keepY, true, nil, true)
        -- the new keep is bigger, so destroy neighbour objects
        -- this is a temporary solution
        _G.DestructionController:destroyAtLocation(_G.state.keepX - 1, _G.state.keepY, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX - 1, _G.state.keepY - 1, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX, _G.state.keepY - 1, true)
        _G.DestructionController:destroyAtLocation(_G.state.keepX, _G.state.keepY - 2, true)
        local Fortress = require("objects.Structures.Fortress")
        local built = Fortress:new(_G.state.keepX - 1, _G.state.keepY - 2)
        if built and _G.BuildingManager and _G.BuildingManager.add then
            _G.BuildingManager:add(built)
        end
        return true
    end
end

function BuildController:update()
    if self.active and _G.loaded then
        if self.start and ActionBar.currentGroup ~= "start" then
            ActionBar:showGroup("start")
        end
        if self.isMultispriteBuilding then
            self.multispriteSwitchTimer = self.multispriteSwitchTimer + _G.dt
            if self.multispriteSwitchTimer >= 1 then
                if self.currentSprite == #building[self.building].sprites then
                    self.currentSprite = 1
                else
                    self.currentSprite = self.currentSprite + 1
                end
                self.multispriteSwitchTimer = 0
            end
        end
        local MX, MY = love.mouse.getPosition()
        local LX, LY = _G.getTerrainTileOnMouse(MX, MY)
        LX, LY = LX - math.floor(self.width / 2), LY - math.floor(self.height / 2)
        self.gx, self.gy = LX, LY
        local function safeHeightAt(hcx, hcy, hx, hy)
            if not _G.isChunkCoordinateInsideMap(hcx, hcy) then
                return 0
            end
            local hmap = _G.state.map and _G.state.map.heightmap
            local c1 = hmap and hmap[hcx]
            local c2 = c1 and c1[hcy]
            local c3 = c2 and c2[hx]
            return (c3 and c3[hy]) or 0
        end
        local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(self.gx, self.gy)
        local tileType
        self.elevationOffsetY = safeHeightAt(cx, cy, x, y) * 2
        self.FX = _G.IsoToScreenX(LX, LY) - _G.state.viewXview - ((_G.IsoToScreenX(LX, LY)) - _G.state.viewXview) *
            (1 - _G.state.scaleX)
        self.FY = _G.IsoToScreenY(LX, LY) - _G.state.viewYview - ((_G.IsoToScreenY(LX, LY)) - _G.state.viewYview) *
            (1 - _G.state.scaleX)
        -- No point to flush the batch everytime
        if self.lastBuilding ~= self.building or self.previousGx ~= self.gx or self.previousGy ~= self.gy or not self.firstTerrainHeight then
            local mapW = _G.chunkWidth * _G.chunksWide
            local mapH = _G.chunkHeight * _G.chunksHigh
            local outOfBounds = (self.gx < 0 or self.gy < 0
                or self.gx + self.width > mapW
                or self.gy + self.height > mapH)
            if outOfBounds then
                self.canBuild = false
                self.batch:clear()
                warningTooltip:ShowTooltip(SID.tips.warning.outOfBounds)
                self.previousGx = self.gx
                self.previousGy = self.gy
                self.previousCanBuild = self.canBuild
                self.lastBuilding = self.building
                return
            end
            self.canBuild = true
            self.targetGX, self.targetGY = self.gx + math.floor(self.width / 2),
                self.gy + math.floor(self.height / 2)
            local fcx, fcy, fxx, fyy = _G.getLocalCoordinatesFromGlobal(self.targetGX, self.targetGY)
            local firstTerrainHeight = safeHeightAt(fcx, fcy, fxx, fyy) * 2
            self.firstTerrainHeight = firstTerrainHeight
            local spec = building[self.building]
            if spec.overrideRequirements then
                spec:overrideRequirements(self)
            else
                local totalTerrainDifference = 0
                local gridSynced = _G.state.map.terrainGrid and _G.state.map.terrainGridSynced
                local TerrainConfig = gridSynced and require("terrain.TerrainConfig") or nil
                for xx = 0, self.width - 1 do
                    for yy = 0, self.height - 1 do
                        local tx, ty = xx + self.gx, yy + self.gy
                        local ccx, ccy, xxx, yyy = _G.getLocalCoordinatesFromGlobal(tx, ty)
                        if spec.skipObstacleCheck then
                            if _G.objectFromSubclassAtGlobal(tx, ty, "Unit") then
                                warningTooltip:ShowTooltip(SID.tips.warning.unitsInTheWay)
                                self.canBuild = false
                                break
                            elseif _G.objectFromSubclassAtGlobal(tx, ty, "Structure") then
                                warningTooltip:ShowTooltip(SID.tips.warning.structuresInTheWay)
                                self.canBuild = false
                                break
                            end
                        elseif _G.importantObjectAt(ccx, ccy, xxx, yyy) and
                            not isAllowedObstacleAt(tx, ty, spec.allowedObstacleClasses) then
                            warningTooltip:ShowTooltip(SID.tips.warning.obstacle)
                            self.canBuild = false
                            break
                        end
                        if _G.isWithinKeepUpgradeRadius(tx, ty) then
                            warningTooltip:ShowTooltip(SID.tips.warning.tooCloseToKeep)
                            self.canBuild = false
                            break
                        end
                        if gridSynced then
                            local fp = _G.state.map.terrainGrid:getFootprint(tx, ty)
                            local bit = _G.bit or require("bit")
                            if bit.band(fp, TerrainConfig.BIT_WATER) ~= 0 then
                                warningTooltip:ShowTooltip(SID.tips.warning.water)
                                self.canBuild = false
                                break
                            elseif bit.band(fp, TerrainConfig.BIT_CLIFF_WALL) ~= 0 then
                                warningTooltip:ShowTooltip(SID.tips.warning.cliffs)
                                self.canBuild = false
                                break
                            elseif bit.band(fp, TerrainConfig.BIT_WALKABLE_SLOPE) ~= 0 then
                                warningTooltip:ShowTooltip(SID.tips.warning.unevenTerrain)
                                self.canBuild = false
                                break
                            elseif bit.band(fp, TerrainConfig.BIT_FLAT_GROUND) == 0 then
                                warningTooltip:ShowTooltip(SID.tips.warning.unevenTerrain)
                                self.canBuild = false
                                break
                            end
                        else
                            local terrainDiff = math.abs(firstTerrainHeight -
                                (_G.state.map.heightmap[ccx][ccy][xxx][yyy] or 0) * 2)
                            if terrainDiff >= 28 then
                                -- height difference is too drastic
                                warningTooltip:ShowTooltip(SID.tips.warning.cliffs)
                                self.canBuild = false
                                break
                            elseif firstTerrainHeight ~= (_G.state.map.heightmap[ccx][ccy][xxx][yyy] or 0) * 2 then
                                totalTerrainDifference = totalTerrainDifference + terrainDiff
                            end
                            if _G.state.map:isWaterAt(tx, ty) then
                                warningTooltip:ShowTooltip(SID.tips.warning.water)
                                self.canBuild = false
                                break
                            end
                            if _G.state.Terrain:getTerrainBiomeAt(tx, ty) == _G.terrainBiome.seaWalkable then
                                self.canBuild = false
                                warningTooltip:ShowTooltip(SID.tips.warning.water)
                                break
                            end
                        end
                    end
                end
                self.totalTerrainDifference = totalTerrainDifference
                if self.totalTerrainDifference >= math.min(3 * self.width * self.height, 220) then
                    warningTooltip:ShowTooltip(SID.tips.warning.unevenTerrain)
                    self.canBuild = false
                end
                if not building[self.building]:specialRequirements(self.gx, self.gy) then
                    self.canBuild = false
                    self.cannotBuildBecauseSpecial = true
                else
                    self.cannotBuildBecauseSpecial = false
                end
                if not self.start and not self:isBuildingAffordable(self.building) then
                    self.canBuild = false
                    warningTooltip:ShowTooltip(SID.tips.warning.notEnoughResources)
                end
                self.batch:clear()
                local isAttach = spec.isWallAttachment == true
                for xx = 0, self.width - 1 do
                    for yy = 0, self.height - 1 do
                        local tx, ty = xx + self.gx, yy + self.gy
                        local ccx, ccy, xxx, yyy = _G.getLocalCoordinatesFromGlobal(tx, ty)
                        if _G.state.map:getWalkable(tx, ty) == 1 then
                            if self.canBuild then
                                tileType = 2
                            else
                                tileType = 3
                            end
                        else
                            if self.canBuild then
                                tileType = 3
                            else
                                tileType = 1
                            end
                        end
                        local elevationOffsetY = safeHeightAt(ccx, ccy, xxx, yyy) * 2
                        if isAttach and _G.state and _G.state.map then
                            local wh = _G.state.map.getWalkingHeight and (_G.state.map:getWalkingHeight(tx, ty) or 0) or 0
                            local oh = _G.state.map.getOverpassHeight and (_G.state.map:getOverpassHeight(tx, ty) or 0) or 0
                            elevationOffsetY = elevationOffsetY + math.max(wh, oh)
                        end
                        self.batch:add(self.quads[tileType], (xx - yy) * _G.tileWidth * 0.5,
                            (xx + yy) * _G.tileHeight * 0.5 - elevationOffsetY, 0, 1, 1)
                    end
                end
                if self.canBuild then
                    warningTooltip:HideTooltip()
                end
                self.batch:flush()
                self.previousGx = self.gx
                self.previousGy = self.gy
                self.previousCanBuild = self.canBuild
                self.lastBuilding = self.building
            end
            if (self.gx < 0 or self.gy < 0
                    or self.gx + self.width > _G.chunkWidth * _G.chunksWide
                    or self.gy + self.height > _G.chunkHeight * _G.chunksHigh) then
                self.canBuild = false
                warningTooltip:ShowTooltip(SID.tips.warning.outOfBounds)
            end
        end
    end
end

-- resource nodes are nodes to which the workers can pathfind
-- in order to drop off their resources
function BuildController:removeResourceNodes()
    local w, h = building[self.building].w, building[self.building].h
    for x = 0, w - 1 do
        for y = 0, h - 1 do
            removeWhileIterating(_G.foodpile.nodeList, function(t, i, _)
                local node = t[i]
                return not (node.gx == self.gx + x and node.gy == self.gy + y)
            end)
        end
    end
end

local function resourceRequestSound(resource)
    if _G.ScribeController and _G.ScribeController.onResourceNeeded then
        _G.ScribeController:onResourceNeeded(resource)
        return
    end
    local randomNumber = math.random(1, 5)
    if resource == "wood" then
        _G.playSpeech("Resource_Need_Wood_" .. randomNumber)
    elseif resource == "stone" then
        _G.playSpeech("Resource_Need_Stone_" .. randomNumber)
    elseif resource == "gold" then
        _G.playSpeech("Resource_Need_Gold_" .. randomNumber)
    elseif resource == "iron" then
        _G.playSpeech("Resource_Need_Iron_" .. randomNumber)
    elseif resource == "tar" then
        _G.playSpeech("Resource_Need_Pitch_" .. randomNumber)
    end
end

function BuildController:mousepressed(_, _)
    if self.resourceSound ~= nil and self.resourceSound ~= "" and self.canBuild == false and self.active and self.firstTerrainHeight then
        resourceRequestSound(self.resourceSound)
        self.resourceSound = nil
        return
    end
    if not _G.paused and self.active and self.firstTerrainHeight then
        if self.canBuild then
            local targetHeight = self.firstTerrainHeight / 2
            self.firstTerrainHeight = nil
            if WallController:isWallType(self.building) then
                return WallController:build()
            end
            if not self.start and not self:isBuildingAffordable(self.building, 1) then
                self.resourceSound = nil
                return false
            end
            local spec = building[self.building]
            local built = self:build(self.gx, self.gy)
            if built then
                if not (spec and spec.isWallAttachment) then
                    for xx = 0, self.width - 1 do
                        for yy = 0, self.height - 1 do
                            _G.state.Terrain:terrainSetHeight(xx + self.gx, yy + self.gy, targetHeight)
                        end
                    end
                end
                _G.playInterfaceSfx({ _G.fx["building_place"], _G.fx["building_place_v2"] })
                self:removeResourceNodes()
            end
            self.resourceSound = nil
            return built
        else
            if self.cannotBuildBecauseSpecial and building[self.building].onFailedSpecialRequirement then
                building[self.building]:onFailedSpecialRequirement()
            else
                local sfxi = math.random(1, 2)
                if sfxi == 1 then
                    _G.playSpeech("cannot_place_1")
                else
                    _G.playSpeech("cannot_place_2")
                end
            end
        end
    end
end

function BuildController:getResourceCost(buildingKey, resource, amountOfBuildings)
    local cost = building[buildingKey] and building[buildingKey].cost
    return ((cost and cost[resource]) or 0) * (amountOfBuildings or 1)
end

function BuildController:getWoodCost(buildingKey, amountOfBuildings)
    return self:getResourceCost(buildingKey, "wood", amountOfBuildings)
end

function BuildController:getBuildingCost(key)
    return building[key].cost
end

function BuildController:toggleFreeBuildings()
    self.freeBuildings = not self.freeBuildings
    if self.freeBuildings then print("Buildings are now free.") else print("Buildings now require resources.") end
end

local woodCostForHouseUpgrade = 5
function BuildController:isHouseUpgradeAffordable()
    if self.freeBuildings then return true end
    if _G.state.resources[RESOURCES.wood] < woodCostForHouseUpgrade then
        self.resourceSound = RESOURCES.wood
        return false
    end
    return true
end

function BuildController:purchaseHouseUpgrade()
    if self.freeBuildings then return true end
    _G.stockpile:take(RESOURCES.wood, woodCostForHouseUpgrade)
    EconomySync.syncConstructionSpend(RESOURCES.wood, woodCostForHouseUpgrade, _G.LedgerController)
end

function BuildController:isBuildingAffordable(buildingKey, amountOfBuildings)
    if self.freeBuildings then return true end
    amountOfBuildings = amountOfBuildings or 1
    for resource, amount in pairs(building[buildingKey].cost) do
        if resource == "gold" then
            if _G.state.gold < amount * amountOfBuildings then
                self.resourceSound = resource
                return false
            end
        elseif _G.state.resources[resource] < amount * amountOfBuildings then
            if buildingKey == "WoodcutterHut" and _G.BuildingManager:count("WoodcutterHut") == 0 then
                return true
            end
            self.resourceSound = resource
            return false
        end
    end
    return true
end

function BuildController:purchaseBuilding(buildingKey)
    if self.freeBuildings then return true, true end
    local isFreeStarter = (buildingKey == "WoodcutterHut" and _G.BuildingManager:count("WoodcutterHut") == 0)
    for resource, amount in pairs(building[buildingKey].cost) do
        if resource == "gold" then
            local goldBefore = _G.state.gold
            _G.state.gold = _G.state.gold - amount
            ActionBar:updateGoldCount()
            if _G.bus and _G.bus.emit then
                _G.bus.emit(Events.OnGoldChanged, goldBefore, _G.state.gold)
            end
        else
            if isFreeStarter then
                _G.stockpile:take(resource, 0)
            else
                _G.stockpile:take(resource, amount)
                EconomySync.syncConstructionSpend(resource, amount, _G.LedgerController)
            end
        end
    end
    return true, isFreeStarter
end

function BuildController:build(gx, gy, b)
    self.building = b or self.building
    if not building[self.building] then
        return false
    end
    local mapW = _G.chunkWidth * _G.chunksWide
    local mapH = _G.chunkHeight * _G.chunksHigh
    local buildGx = gx or self.gx
    local buildGy = gy or self.gy
    if (self.active or b ~= nil)
        and buildGx ~= nil and buildGy ~= nil
        and buildGx >= 0 and buildGx < mapW
        and buildGy >= 0 and buildGy < mapH then
        if self.canBuild then
            self.canAfford = true
            if not self.start then
                self.canAfford = self:isBuildingAffordable(self.building)
                if self.canAfford then
                    local _, isFreePlacement = self:purchaseBuilding(self.building)
                    self._lastPlacementWasFree = isFreePlacement == true
                    for xx = 0, building[self.building].w - 1 do
                        for yy = 0, building[self.building].h - 1 do
                            _G.removeObjectFromClassAtGlobal(buildGx + xx, buildGy + yy, "Shrub")
                            local potentialStump = _G.objectFromSubclassAtGlobal(buildGx + xx, buildGy + yy, "Tree")
                            if potentialStump and potentialStump.stump then
                                _G.removeObjectFromClassAtGlobal(buildGx + xx, buildGy + yy, potentialStump.class.name)
                            end
                        end
                    end
                    if self.isMultispriteBuilding then
                        building[self.building]:build(buildGx, buildGy, self.currentSprite)
                    else
                        building[self.building]:build(buildGx, buildGy)
                    end
                    local builtBuilding = _G.objectFromClassAtGlobal(buildGx, buildGy, self.building)
                    if builtBuilding and self._lastPlacementWasFree then
                        builtBuilding.isFreePlacement = true
                    end
                    self._lastPlacementWasFree = false
                    _G.BuildingManager:add(builtBuilding)
                    if self.building == "Armoury" and _G.MissionController and _G.MissionController.setWeapons
                        and not _G.MissionController._startWeaponsApplied then
                        _G.MissionController:setWeapons()
                    end
                    if self.onBuildCallback then
                        self.onBuildCallback()
                        self.onBuildCallback = nil
                    end
                    return true
                end
            else
                for xx = 0, building[self.building].w - 1 do
                    for yy = 0, building[self.building].h - 1 do
                        _G.removeObjectFromClassAtGlobal(buildGx + xx, buildGy + yy, "Shrub")
                    end
                end
                local startButtons = require("states.ui.construction.level_1_new_game")
                if self.building == "SaxonHall" then
                    building[self.building]:build(buildGx, buildGy)
                    local builtBuilding = _G.objectFromClassAtGlobal(buildGx, buildGy, self.building)
                    _G.BuildingManager:add(builtBuilding)
                    _G.campfireFloatPop:immigrantCallback()()
                    _G.campfireFloatPop:immigrantCallback()()
                    _G.campfireFloatPop:immigrantCallback()()
                    _G.campfireFloatPop:immigrantCallback()()
                    _G.campfireFloatPop:immigrantCallback()()
                    self:disable()
                    ActionBar:unselectAll()
                    ActionBar:unlockTier(1)
                    startButtons.castleButton:disable()
                    startButtons.stockpileButton:enable()
                    startButtons.granaryButton:disable()
                    return true
                elseif self.building == "Stockpile" then
                    building[self.building]:build(buildGx, buildGy)
                    local builtBuilding = _G.objectFromClassAtGlobal(buildGx, buildGy, self.building)
                    _G.BuildingManager:add(builtBuilding)
                    _G.playSpeech("place_granary")
                    -- Starting resources
                    if _G.state.missionNr then
                        _G.MissionController:setGoods()
                    else
                        for _ = 1, 10 do
                            _G.stockpile:store("wheat")
                        end
                        for _ = 1, 6 do
                            _G.stockpile:store("flour")
                        end
                        for _ = 1, 19 do
                            _G.stockpile:store("stone")
                        end
                        for _ = 1, 49 do
                            _G.stockpile:store("wood")
                        end
                    end
                    self:disable()
                    ActionBar:unselectAll()
                    startButtons.stockpileButton:disable()
                    startButtons.granaryButton:enable()
                    return true
                elseif self.building == "Granary" then
                    building[self.building]:build(buildGx, buildGy)
                    local builtBuilding = _G.objectFromClassAtGlobal(buildGx, buildGy, self.building)
                    _G.BuildingManager:add(builtBuilding)
                    -- Starting food
                    if _G.state.missionNr then
                        _G.MissionController:setFood()
                    else
                        for _ = 1, 26 do
                            _G.foodpile:store("bread")
                        end
                    end
                    self.active = false
                    self.start = false
                    startButtons.granaryButton:disable()
                    ActionBar:showGroup("main")
                    return true
                end
            end
        end
    end
end

function BuildController:draw()
    if self.active then
        if WallController:isWallType(self.building) and WallController.clicked then
            WallController:draw()
        else
            love.graphics.setColor(1, 1, 1, 0.5)
            love.graphics.draw(self.batch, self.FX, self.FY, nil, _G.state.scaleX)
            local quad = building[self.building].quad
            local offsetX, offsetY
            if self.isMultispriteBuilding then
                quad = building[self.building].sprites[self.currentSprite].quad
                offsetX = building[self.building].sprites[self.currentSprite].offsetX
                offsetY = building[self.building].sprites[self.currentSprite].offsetY
            else
                offsetX = building[self.building].offsetX
                offsetY = building[self.building].offsetY
            end
            if self.canBuild then
                local mountOffsetY = 0
                if building[self.building].isWallAttachment and _G.state and _G.state.map then
                    local wh = _G.state.map.getWalkingHeight and (_G.state.map:getWalkingHeight(self.gx, self.gy) or 0) or 0
                    local oh = _G.state.map.getOverpassHeight and (_G.state.map:getOverpassHeight(self.gx, self.gy) or 0) or 0
                    mountOffsetY = math.max(wh, oh)
                end
                local atlas = (_G.getQuadAtlasTag and _G.getQuadAtlasTag(quad) == "quaternius")
                    and (_G.quaterniusAtlas or objectAtlas)
                    or objectAtlas
                love.graphics.draw(atlas, quad,
                    self.FX - (offsetX) * _G.state.scaleX,
                    self.FY - (self.elevationOffsetY + mountOffsetY) * _G.state.scaleX - (offsetY) * _G.state.scaleX,
                    0, _G.state.scaleX)
            end
            love.graphics.setColor(1, 1, 1, 1)
        end
    end
end

local instance = BuildController:new()
console.addCommand("freeBuildings", function()
    if not _G.debugMode then
        print("Debug mode is disabled. Launch with --debug to use 'freeBuildings'.")
        return
    end
    instance:toggleFreeBuildings()
end, "Toggle whether buildings cost resources.")
return instance
