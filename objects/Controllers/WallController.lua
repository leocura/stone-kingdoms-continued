local bresenham = require('libraries.bresenham')
local WoodenWall = require("objects.Structures.WoodenWall")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local WoodenStairs = require("objects.Structures.WoodenStairs")
local StoneWall = require("objects.Structures.StoneWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local tileQuads = require("objects.object_quads")

local woodIcon = love.graphics.newImage("assets/ui/goods/woodIcon.png")
local stoneIcon = love.graphics.newImage("assets/ui/goods/stoneIcon.png")

local WALL_TYPES = {
    WoodenWall = {
        class = WoodenWall,
        resource = "wood",
        icon = woodIcon,
        quad = "tile_buildings_wood_wall (1)",
        offsetY = 112,
        isUpgrade = false
    },
    WalkableWoodenWall = {
        class = WalkableWoodenWall,
        resource = "wood",
        icon = woodIcon,
        quad = "wood_wall_walkable",
        offsetY = 112 - 44,
        isUpgrade = false
    },
    WoodenStairs = {
        class = WoodenStairs,
        resource = "wood",
        icon = woodIcon,
        quad = "tile_land3_wood_stairs (1)",
        offsetY = 16,
        isUpgrade = false
    },
    StoneWall = {
        class = StoneWall,
        resource = "stone",
        icon = stoneIcon,
        quad = "tile_buildings_stone_wall_full (1)",
        offsetY = 81,
        isUpgrade = false
    },
    StoneStairs = {
        class = StoneStairs,
        resource = "stone",
        icon = stoneIcon,
        quad = "tile_land3_stair_stone (1)",
        offsetY = 12,
        isUpgrade = false
    },
    Crenellation = {
        class = StoneWall,
        resource = "stone",
        icon = stoneIcon,
        quad = "tile_buildings_stone_wall_crenelated_empty (1)",
        offsetY = 101,
        redQuad = "tile_buildings_stone_wall_crenelated_red",
        redOffsetY = 101,
        isUpgrade = true
    }
}

local function hasWallAt(gx, gy)
    return _G.objectFromClassAtGlobal(gx, gy, WoodenWall)
        or _G.objectFromClassAtGlobal(gx, gy, WalkableWoodenWall)
        or _G.objectFromClassAtGlobal(gx, gy, WoodenStairs)
        or _G.objectFromClassAtGlobal(gx, gy, StoneWall)
        or _G.objectFromClassAtGlobal(gx, gy, StoneStairs)
end

local WallController = _G.class("WallController")
function WallController:initialize()
    self.clicked = false
    self.wallType = "WoodenWall"
    self.initialGX = nil
    self.initialGY = nil
    self.lastFinalGX = nil
    self.lastFinalGY = nil
    self.buildingCount = 0
    self.offsetY = WALL_TYPES.WoodenWall.offsetY
    self.quad = WALL_TYPES.WoodenWall.quad
end

function WallController:clear()
    self:initialize()
end

function WallController:isWallType(name)
    return WALL_TYPES[name] ~= nil
end

function WallController:setWallType(name)
    local config = WALL_TYPES[name]
    if not config then
        error("unknown wall type: " .. tostring(name))
    end
    self.wallType = name
    self.quad = config.quad
    self.offsetY = config.offsetY
end

function WallController:setWalkableWall()
    self:setWallType("WalkableWoodenWall")
end

function WallController:setWoodenWall()
    self:setWallType("WoodenWall")
end

function WallController:build()
    if not self.clicked then
        self.clicked = true
        local mx, my = love.mouse.getPosition()
        self.initialGX, self.initialGY = _G.getTerrainTileOnMouse(mx, my)
    else
        self.clicked = false
        local finalMX, finalMY = love.mouse.getPosition()
        local finalGX, finalGY = _G.getTerrainTileOnMouse(finalMX, finalMY)
        local config = WALL_TYPES[self.wallType]
        bresenham.los(self.initialGX, self.initialGY, finalGX, finalGY, function(gx, gy)
            if config.isUpgrade then
                local wall = _G.objectFromClassAtGlobal(gx, gy, StoneWall)
                if not wall or wall.crenelated then
                    return true
                end
                if _G.BuildController:isBuildingAffordable(self.wallType) then
                    _G.BuildController:purchaseBuilding(self.wallType)
                    wall:setCrenelated(true)
                    return true
                end
                return false
            end

            if hasWallAt(gx, gy) then return true end
            if _G.importantObjectAtGlobal(gx, gy) then
                return false
            end
            if _G.state.map.terrainGrid and _G.state.map.terrainGridSynced then
                local ok = _G.state.map:canBuildFootprint(gx, gy, 1, 1, true)
                if not ok then
                    return false
                end
            elseif _G.state.map:isWaterAt(gx, gy) then
                return false
            end
            if _G.BuildController:isBuildingAffordable(self.wallType) then
                _G.BuildController:purchaseBuilding(self.wallType)
                local builtBuilding = config.class:new(gx, gy)
                _G.BuildingManager:add(builtBuilding)
                for k, v in ipairs(_G.foodpile.nodeList) do
                    if v.gx == gx and v.gy == gy then
                        table.remove(_G.foodpile.nodeList, k)
                        break
                    end
                end
                return true
            else
                return false
            end
        end)
    end
end

function WallController:drawMouse()
    if not self.clicked then return end
    local config = WALL_TYPES[self.wallType]
    local totalCost = _G.BuildController:getResourceCost(self.wallType, config.resource, self.buildingCount)
    local available = _G.state.resources[config.resource] or 0
    local mx, my = love.mouse.getPosition()
    love.graphics.draw(config.icon, mx + 30, my + 20, nil, 0.5)
    if totalCost > available then
        love.graphics.setColor(1, 0.6, 0.6, 1)
        love.graphics.print(totalCost .. " / " .. available, mx + 30 + 30, my + 20)
    else
        love.graphics.print(totalCost, mx + 30 + 30, my + 20)
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function WallController:draw()
    if not self.clicked then
        return
    end
    local config = WALL_TYPES[self.wallType]
    local mx, my = love.mouse.getPosition()
    local igx, igy = _G.getTerrainTileOnMouse(mx, my)
    self.buildingCount = 0
    self.canAfford = false
    bresenham.los(self.initialGX, self.initialGY, igx, igy, function(gx, gy)
        if config.isUpgrade then
            local wall = _G.objectFromClassAtGlobal(gx, gy, StoneWall)
            if not wall or wall.crenelated then
                return true
            end
            self.buildingCount = self.buildingCount + 1
        else
            local sameWallAtPosition = hasWallAt(gx, gy)
            if sameWallAtPosition then
                return true
            end
            if _G.importantObjectAtGlobal(gx, gy) then
                return false
            end
            if _G.state.map.terrainGrid and _G.state.map.terrainGridSynced then
                local ok = _G.state.map:canBuildFootprint(gx, gy, 1, 1, true)
                if not ok then
                    return false
                end
            elseif _G.state.map:isWaterAt(gx, gy) then
                return false
            end
            self.buildingCount = self.buildingCount + 1
        end
        local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
        local elevationOffsetY = (_G.state.map.heightmap[cx][cy][x][y] or 0) * 2
        local fx = _G.IsoToScreenX(gx, gy) - _G.state.viewXview - ((_G.IsoToScreenX(gx, gy)) - _G.state.viewXview) * (1 - _G.state.scaleX)
        local fy = _G.IsoToScreenY(gx, gy) - _G.state.viewYview - ((_G.IsoToScreenY(gx, gy)) - _G.state.viewYview) * (1 - _G.state.scaleX)
        local canAfford = _G.BuildController:isBuildingAffordable(self.wallType, self.buildingCount)
        if canAfford then
            love.graphics.draw(
                _G.objectAtlas,
                tileQuads[self.quad],
                fx,
                fy + (-elevationOffsetY - self.offsetY) * _G.state.scaleX,
                0, _G.state.scaleX
            )
        else
            love.graphics.draw(
                _G.objectAtlas,
                tileQuads[config.redQuad or "tile_buildings_stone_wall_red"],
                fx,
                fy + (-elevationOffsetY - (config.redOffsetY or 81)) * _G.state.scaleX,
                0, _G.state.scaleX
            )
        end
        self.canAfford = canAfford
        return true
    end)
end

return WallController:new()
