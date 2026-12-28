local firstArg = ...
local objectAtlas = (type(firstArg) == "userdata" or type(firstArg) == "table") and firstArg or _G.objectAtlas
local UniformCache = require("shaders.UniformCache")
local newAutotable = _G.newAutotable
local love = _G.love
local bit = _G.bit
local prof = require("libraries.jprof")
local inspect = require("libraries.inspect")
local Object = require("objects.Object")
local console = require("libraries.console")
local Events = require("objects.Enums.Events")
local showPaths = false
console.addCommand("togglePaths", function() showPaths = not showPaths end, "Show units paths")

_G.colortables = {}
_G.ctables = {}
local contiguousColortables = {}
local colortableCounter = 0
local loadedFarmerColortables = false

function _G.recursiveLoadModules(folder, fileTree, modules)
    modules = modules or {}
    local filesTable = love.filesystem.getDirectoryItems(folder)
    for _, v in ipairs(filesTable) do
        local file = folder .. "/" .. v
        local info = love.filesystem.getInfo(folder .. "/" .. v)
        if info then
            if info.type == "file" then
                local extension = file:match("^.+(%..+)$")
                if extension == ".lua" then
                    local filename = file:gsub("%.lua", "")
                    filename = filename:gsub("/", ".")
                    if string.find(file, "/Units/") or string.find(file, "Environment/") then
                        local className = string.match(filename, "%.([^.]+)$")
                        if string.find(className, "Farmer") and not loadedFarmerColortables then
                            className = "Farmer"
                            loadedFarmerColortables = true
                        elseif className == "PortableShield" then
                            className = "Shield"
                        elseif className == "Digger" then
                            className = "Tunnelor"
                        elseif className == "TownBoy" then
                            className = "Boy"
                        elseif className == "TownGirl" then
                            className = "Girl"
                        elseif className == "TownLady" then
                            className = "Lady"
                        elseif className == "TownMother" then
                            className = "Mother"
                        elseif className == "TownTrader" then
                            className = "Trader"
                        elseif className == "TownMan" then
                            className = "Peasant"
                        end
                        local folderPath = "colortables/" .. className
                        local classColortables = {}
                        if love.filesystem.getInfo(folderPath, "directory") then
                            for _, colorFile in ipairs(love.filesystem.getDirectoryItems(folderPath)) do
                                local number = string.match(colorFile, "^ColorTable(%d+)%.png$")
                                if number then
                                    local filePath = folderPath .. "/" .. colorFile
                                    classColortables[number] = love.image.newImageData(filePath)
                                    _G.ctables[classColortables[number]] = colortableCounter
                                    colortableCounter = colortableCounter + 1
                                    contiguousColortables[colortableCounter] = classColortables[number]
                                end
                            end
                        end
                        _G.colortables[className] = classColortables
                    end
                    modules[filename] = require(filename)
                end
            elseif info.type == "directory" then
                fileTree = _G.recursiveLoadModules(file, fileTree, modules)
            end
        end
    end
    return fileTree
end

_G.recursiveLoadModules("objects/Units", "")
_G.recursiveLoadModules("objects/Structures", "")
_G.recursiveLoadModules("objects/Environment", "")
local colortableVolume = love.graphics.newVolumeImage(contiguousColortables)

local PineTree = require("objects.Environment.PineTree")
local Shrub = require("objects.Environment.Shrub")
local Stone = require("objects.Environment.Stone")
local Iron = require("objects.Environment.Iron")
local Rock_4x4 = require("objects.Environment.Rock_4x4")
local Rock_3x3 = require("objects.Environment.Rock_3x3")
local Rock_2x2 = require("objects.Environment.Rock_2x2")
local Rock_1x1 = require("objects.Environment.Rock_1x1")

local location = {
    gx = 0,
    gy = 0,
    x = 0,
    y = 0,
    cx = 0,
    cy = 0
}
function location:new(o)
    o = o or {}
    setmetatable(o, self)
    self.__index = self
    return o
end

local press = location:new()
----Calculate center chunk
if _G.state then
    local CenterX = math.round(_G.ScreenToIsoX(_G.ScreenWidth / 2 - 16 + _G.state.viewXview,
        _G.ScreenHeight / 2 - 8 + _G.state.viewYview))
    local CenterY = math.round(_G.ScreenToIsoY(_G.ScreenWidth / 2 - 16 + _G.state.viewXview,
        _G.ScreenHeight / 2 - 8 + _G.state.viewYview))
    _G.xchunk = math.floor(CenterX / _G.chunkWidth)
    _G.ychunk = math.floor(CenterY / _G.chunkWidth)
end
----Generate spriteBatch
-- local canvas = love.graphics.newCanvas()
if not _G.testMode then
    objectAtlas:setFilter("nearest", "nearest")
    if _G.quaterniusAtlas and _G.quaterniusAtlas.setFilter then
        _G.quaterniusAtlas:setFilter("nearest", "nearest")
    end
end


_G.stockpile = require("objects.Controllers.StockpileController")
_G.foodpile = require("objects.Controllers.FoodController")
_G.weaponpile = require("objects.Controllers.WeaponController")
--- NOTE --------------------------
--- NOTE --------------------------
--- NOTE Object classes END ---

--- Add an _G.state.object at a location and add it to a table.
---@param cx number X position in Chunk.
---@param cy number Y position in Chunk.
---@param x number local X position in Chunk 0-63
---@param y number local Y position in Chunk 0-63
---@param objectToAdd Object Object to add.
---@return Object
function _G.addObjectAt(cx, cy, x, y, objectToAdd)
    if type(_G.state.object[cx][cy][x][y]) ~= "table" then
        _G.state.object[cx][cy][x][y] = {}
    end
    _G.state.object[cx][cy][x][y][#_G.state.object[cx][cy][x][y] + 1] = objectToAdd
    return objectToAdd
end

objectAtlas:setWrap("clampzero")
if _G.quaterniusAtlas and _G.quaterniusAtlas.setWrap then
    _G.quaterniusAtlas:setWrap("clampzero")
end

--- Add an _G.state.object at a location and add it to a table.
---@param cx number X position in Chunk.
---@param cy number Y position in Chunk.
---@param x number local X position in Chunk 0-63
---@param y number local Y position in Chunk 0-63
---@param objectToRemove? Object If provided: Removes that specific _G.state.object from the tile. If nil: Remove all objects from the tile.
function _G.removeObjectAt(cx, cy, x, y, objectToRemove)
    x = math.floor(x)
    y = math.floor(y)
    if x > 63 or y > 63 then
        print("Trying to remove at position", cx, cy, x, y)
        error((debug.traceback("Error: trying to remove out of bounds unit", 1):gsub("\n[^\n]+$", "")))
    end
    -- If objectToRemove, then remove only that _G.state.object from the specified tile.
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        if objectToRemove then
            for index, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
                if currentObject == objectToRemove then
                    table.remove(_G.state.object[cx][cy][x][y], index)
                    break
                end
            end
            -- If nil, then remove all objects from the specified tile.
        else
            local tileObjects = _G.state.object[cx][cy][x][y]
            local snapshot = {}
            for idx = 1, #tileObjects do
                snapshot[idx] = tileObjects[idx]
            end
            _G.state.object[cx][cy][x][y] = {}
            for idx = 1, #snapshot do
                snapshot[idx]:destroy()
            end
        end
    end
end

--- Remove a class from a Global position.
---@param gx number Global X coordinate.
---@param gy number Global Y coordinate.
---@param classToRemove string|table Name of the class to remove or the class itself.
function _G.removeObjectFromClassAtGlobal(gx, gy, classToRemove)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if x < 0 or x >= _G.chunkWidth or y < 0 or y >= _G.chunkHeight then
        print("Trying to remove at position", cx, cy, x, y)
        error((debug.traceback("Error: global trying to remove out of bounds unit", 1):gsub("\n[^\n]+$", "")))
    end
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for index, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject.class.name == classToRemove or currentObject.type == classToRemove then
                _G.state.map:setWalkable(gx, gy, 0)
                table.remove(_G.state.object[cx][cy][x][y], index)
                currentObject:destroy()
                break
            end
        end
    end
end

--- Returns the currentObject if it is of the given type.
---@param cx number X position in Chunk.
---@param cy number Y position in Chunk.
---@param x number local X position in Chunk 0-63
---@param y number local Y position in Chunk 0-63
---@param objType string Name of the Type.
function _G.objectFromTypeAt(cx, cy, x, y, objType)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if (currentObject.type and currentObject.type == objType) or currentObject.class.name == objType then
                return currentObject
            end
        end
    end
    return false
end

--- Returns the currentObject if it is of the given type.
---@param cx number X position in Chunk.
---@param cy number Y position in Chunk.
---@param x number local X position in Chunk 0-63
---@param y number local Y position in Chunk 0-63
---@param objectCompared Object Object to compare.
function _G.isObjectAt(cx, cy, x, y, objectCompared)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject == objectCompared then
                return currentObject
            end
        end
    end
    return false
end

--- Returns the currentObject if it is a table.
---@param gx number Global X coordinate.
---@param gy number Global Y coordinate.
---@param objClass string|table Name of the _G.state.object's class or the class itself.
---@return false|Object
function _G.objectFromClassAtGlobal(gx, gy, objClass)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject.class.name == objClass or currentObject.class == objClass then
                return currentObject
            end
        end
    end
    return false
end

--- Returns the currentObject if it is a table.
---@param gx number Global X coordinate.
---@param gy number Global Y coordinate.
---@param objClass table|string Class or name of the _G.state.object's class.
---@return Object|false
function _G.objectFromSubclassAtGlobal(gx, gy, objClass)
    if (not _G.isGlobalCoordInsideMap(gx, gy)) then
        return false
    end
    if type(objClass) == "string" then
        local className = objClass
        objClass = _G.getClassByName(className)
        if not objClass then error(string.format("invalid class name: %s", className)) end
    end
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject.class.isSubclassOf and currentObject.class:isSubclassOf(objClass) then
                return currentObject
            end
        end
    end
    return false
end

--- Returns the currentObject if it is a table.
---@param gx number Global X coordinate.
---@param gy number Global Y coordinate.
---@param objClass table The _G.state.object's class.
---@return Object[]
function _G.allObjectsFromSubclassAtGlobal(gx, gy, objClass)
    local data = {}
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject.class.isSubclassOf and currentObject.class:isSubclassOf(objClass) then
                data[#data + 1] = currentObject
            end
        end
    end
    return data
end

--- Returns the currentObject if it is a table.
---@param gx number Global X coordinate.
---@param gy number Global Y coordinate.
---@return Object[]
function _G.allObjectsAtGlobal(gx, gy)
    local data = {}
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if type(_G.state.object[cx][cy][x][y]) == "table" then
        for _, currentObject in ipairs(_G.state.object[cx][cy][x][y]) do
            if currentObject then
                data[#data + 1] = currentObject
            end
        end
    end
    return data
end

---Returns whether something is an _G.state.object at a given location.
---@param cx number X position in Chunk.
---@param cy number Y position in Chunk.
---@param x number local X position in Chunk 0-63
---@param y number local Y position in Chunk 0-63
---@return boolean
function _G.objectAt(cx, cy, x, y)
    if (type(_G.state.object[cx][cy][x][y]) == "table" and next(_G.state.object[cx][cy][x][y]) == nil) or not _G.state.object[cx][cy][x][y] or
        _G.objectFromTypeAt(cx, cy, x, y, "Stump") then
        return false
    else
        return true
    end
end

function _G.importantObjectAt(cx, cy, x, y)
    if (type(_G.state.object[cx][cy][x][y]) == "table" and next(_G.state.object[cx][cy][x][y]) == nil) or not _G.state.object[cx][cy][x][y] or
        _G.objectFromTypeAt(cx, cy, x, y, "Stump") or _G.objectFromTypeAt(cx, cy, x, y, "Tall shrub") or
        _G.objectFromTypeAt(cx, cy, x, y, "Short shrub") then
        return false
    else
        return true
    end
end

function _G.isWithinKeepUpgradeRadius(gx, gy)
    for xx = -3, 3 do
        for yy = -3, 3 do
            if not (gx + xx < 0 or gy + yy < 0
                    or gx + xx > _G.chunkWidth * _G.chunksWide
                    or gy + yy > _G.chunkHeight * _G.chunksHigh) then
                local structure = _G.objectFromSubclassAtGlobal(gx + xx, gy + yy, "Structure")
                if structure then
                    structure = structure.parent or structure

                    if not structure.class then
                        return false
                    end

                    if structure.class.name == "SaxonHall" or structure.class.name == "Keep" or structure.class.name == "WoodenKeep" or structure.class.name == "Fortress" then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function _G.shouldTileBeWalkable(gx, gy)
    if _G.objectFromSubclassAtGlobal(gx, gy, "Structure") then
        return false
    end
    if _G.objectFromSubclassAtGlobal(gx, gy, "Tree") then
        return false
    end
    if _G.state.map:isWaterAt(gx, gy) then
        return false
    end
    return true
end

function _G.importantObjectAtGlobal(gx, gy)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if (type(_G.state.object[cx][cy][x][y]) == "table" and next(_G.state.object[cx][cy][x][y]) == nil) or not _G.state.object[cx][cy][x][y] or
        _G.objectFromTypeAt(cx, cy, x, y, "Stump") or _G.objectFromTypeAt(cx, cy, x, y, "Tall shrub") or
        _G.objectFromTypeAt(cx, cy, x, y, "Short shrub") then
        return false
    else
        return true
    end
end

function _G.objectAtGlobal(gx, gy)
    local cx, cy, x, y = _G.getLocalCoordinatesFromGlobal(gx, gy)
    if (type(_G.state.object[cx][cy][x][y]) == "table" and next(_G.state.object[cx][cy][x][y]) == nil) or not _G.state.object[cx][cy][x][y] or
        _G.objectFromTypeAt(cx, cy, x, y, "Stump") then
        return false
    else
        return true
    end
end

function _G.genObjects(cx, cy)
    for i = 0, _G.chunkWidth - 1, 1 do
        for o = 0, _G.chunkHeight - 1, 1 do
            local gx = _G.chunkWidth * cx + i
            local gy = _G.chunkHeight * cy + o
            local treeGenerated = false
            if _G.getWaterAt(gx, gy) then
                goto continue
            end
            if _G.forestGen[math.round((gx) / 8) + 1][math.round((gy) / 8) + 1] ~= false then
                _G.terrainSetTileAt(gx, gy, _G.terrainBiome.scarceGrass)
                local rand = math.random(5)
                if rand ~= 3 then
                    goto continue
                end
                if _G.objectAtGlobal(gx, gy + 1) then
                    goto continue
                end
                if _G.objectAtGlobal(gx, gy - 1) then
                    goto continue
                end
                if _G.objectAtGlobal(gx + 1, gy + 1) then
                    goto continue
                end
                if _G.objectAtGlobal(gx + 1, gy) then
                    goto continue
                end
                if _G.objectAtGlobal(gx + 1, gy - 1) then
                    goto continue
                end
                if _G.objectAtGlobal(gx - 1, gy + 1) then
                    goto continue
                end
                if _G.objectAtGlobal(gx - 1, gy) then
                    goto continue
                end
                if _G.objectAtGlobal(gx - 1, gy - 1) then
                    goto continue
                end
                rand = math.random(2)
                if rand ~= 2 then
                    goto continue
                end
                if love.math.random(1, 25) == 1 then
                    PineTree:new(gx, gy, "Dead pine tree")
                else
                    local tree = PineTree:new(gx, gy, "Pine tree")
                    tree.animation:gotoFrame(math.random(1, 20))
                end
                treeGenerated = true
            elseif not treeGenerated then
                if _G.objectAtGlobal(gx, gy - 1) then
                    goto continue
                end
                local chance = 0
                for sx = -1, 1 do
                    for sy = -1, 1 do
                        if _G.forestGen[math.round((gx) / 8) + 1 + sx] and
                            _G.forestGen[math.round((gx) / 8) + 1 + sx][math.round((gy) / 8) + 1 + sy] == true then
                            chance = chance + 1
                        end
                    end
                end
                if chance > 0 then
                    local rand = math.random(20 - chance)
                    if rand ~= 3 and rand ~= 5 then
                        if rand == 4 then
                            local shrub = Shrub:new(gx, gy, "Tall shrub")
                            shrub.animation:gotoFrame(math.random(1, 20))
                        end
                        goto continue
                    end
                    local tree = PineTree:new(gx, gy, "Medium pine tree")
                    tree.animation:gotoFrame(math.random(1, 20))
                    goto continue
                else
                    for sx = -2, 2 do
                        for sy = -2, 2 do
                            if _G.forestGen[math.round((gx) / 8) + 1 + sx] and
                                _G.forestGen[math.round((gx) / 8) + 1 + sx][math.round((gy) / 8) + 1 + sy] == true then
                                chance = chance + 1
                            end
                        end
                    end
                end
                if chance > 0 then
                    local rand = math.random(30 - chance)
                    if rand ~= 3 then
                        if rand == 4 then
                            local tree = PineTree:new(gx, gy, "Very small pine tree")
                            tree.animation:gotoFrame(math.random(1, 20))
                        end
                        if rand == 5 then
                            local shrub = Shrub:new(gx, gy, "Tall shrub")
                            shrub.animation:gotoFrame(math.random(1, 20))
                        end
                        goto continue
                    end
                    local tree = PineTree:new(gx, gy, "Small pine tree")
                    tree.animation:gotoFrame(math.random(1, 20))
                    goto continue
                end
                if not treeGenerated and love.math.random(1000) == 4 then
                    local tree = PineTree:new(gx, gy, "Medium pine tree")
                    tree.animation:gotoFrame(math.random(1, 20))
                    treeGenerated = true
                end
                if not treeGenerated and love.math.random(800) == 4 then
                    local shrub = Shrub:new(gx, gy, "Short shrub")
                    shrub.animation:gotoFrame(math.random(1, 20))
                end
            end
            if not treeGenerated and _G.stoneGen[math.round((gx) / 3) + 1][math.round((gy) / 3) + 1] ~= false then
                local border = false
                for lx = -1, 1, 1 do
                    for ly = -1, 1, 1 do
                        if not (lx == 0 and ly == 0) then
                            if _G.stoneGen[math.round((gx + lx) / 3) + 1][math.round((gy + ly) / 3) + 1] == false then
                                border = true
                            end
                        end
                    end
                end
                if border then
                    if love.math.random(1, 2) == 2 then
                        Stone:new(gx, gy)
                        if gy - 1 > 0 and not _G.objectAtGlobal(gx, gy - 1) then
                            Stone:new(gx, gy - 1)
                        end
                    end
                else
                    Stone:new(gx, gy)
                    if gy - 1 > 0 and not _G.objectAtGlobal(gx, gy - 1) then
                        Stone:new(gx, gy - 1)
                    end
                end
            end
            if not treeGenerated and _G.ironGen[math.round((gx) / 3) + 1][math.round((gy) / 3) + 1] ~= false then
                local border = false
                for lx = -1, 1, 1 do
                    for ly = -1, 1, 1 do
                        if not (lx == 0 and ly == 0) then
                            if _G.ironGen[math.round((gx + lx) / 3) + 1][math.round((gy + ly) / 3) + 1] == false then
                                border = true
                            end
                        end
                    end
                end
                if border then
                    if love.math.random(1, 2) == 2 then
                        Iron:new(gx, gy)
                        if gy - 1 > 0 and not _G.objectAtGlobal(gx, gy - 1) then
                            Iron:new(gx, gy - 1)
                        end
                    end
                else
                    Iron:new(gx, gy)
                    if gy - 1 > 0 and not _G.objectAtGlobal(gx, gy - 1) then
                        Iron:new(gx, gy - 1)
                    end
                end
            end
            ::continue::
        end
    end
end

local shader
if not _G.testMode then
    shader = love.graphics.newShader("shaders/main.glsl")
    shader:send("colortables", colortableVolume)
end
local spriteGroundingShader = nil
local spriteGroundingUniformCache = nil
local mainShaderUniformCache = nil
local spriteGroundingInit = false
local configuredQuaterniusAtlas = nil

local function ensureQuaterniusAtlasConfigured()
    local qAtlas = _G.quaterniusAtlas
    if not qAtlas or configuredQuaterniusAtlas == qAtlas then
        return qAtlas
    end
    configuredQuaterniusAtlas = qAtlas
    if not _G.testMode and qAtlas.setFilter then
        qAtlas:setFilter("nearest", "nearest")
    end
    if qAtlas.setWrap then
        qAtlas:setWrap("clampzero")
    end
    if _G.state and _G.state.bindQuaterniusAtlas then
        _G.state:bindQuaterniusAtlas(qAtlas)
    end
    return qAtlas
end

local function getActiveQuaterniusBatch(xx, yy, qAtlas)
    if not qAtlas or not _G.state then
        return nil, 0
    end
    local qBatchCols = _G.state.quaterniusBatch
    local qKeeperCols = _G.state.quaterniusVertexKeeper
    local qBatch = qBatchCols and qBatchCols[xx] and qBatchCols[xx][yy]
    local qKeeper = qKeeperCols and qKeeperCols[xx] and qKeeperCols[xx][yy]
    if not qBatch or not qKeeper or #qKeeper.data == 0 then
        return nil, 0
    end
    if qBatch.getTexture and qBatch.setTexture and qBatch:getTexture() ~= qAtlas then
        qBatch:setTexture(qAtlas)
    end
    return qBatch, #qKeeper.data
end

local function ensureSpriteGroundingShader()
    if not spriteGroundingInit then
        spriteGroundingInit = true
        if not _G.testMode and love and love.graphics then
            local okSh, sh = pcall(love.graphics.newShader, "shaders/sprite_grounding.glsl")
            if okSh and sh then
                spriteGroundingShader = sh
            end
        end
    end
    return spriteGroundingShader
end

local function drawObject()
    local tileStartX, tileStartY, tileEndX, tileEndY = _G.state.topLeftChunkX - 1, _G.state.topLeftChunkY,
        _G.state.bottomRightChunkX + 1, _G.state.bottomRightChunkY

    local firstRow = math.min(tileStartX + tileStartY, tileEndX + tileEndY)
    local lastRow = math.max(tileStartX + tileStartY, tileEndX + tileEndY)

    local firstColumn = math.min(tileStartX - tileStartY, tileEndX - tileEndY)
    local lastColumn = math.max(tileStartX - tileStartY, tileEndX - tileEndY)

    local TerrainConfig = require("terrain.TerrainConfig")
    local TerrainPipeline = require("terrain.TerrainPipeline")
    local depthContract = TerrainPipeline:getDepthContract(_G.state)
    local atmo = TerrainPipeline:getAtmosphereUniforms()
    local snowAmt = atmo.snowAmount
    local shadowTint = atmo.shadowTint
    local cloudTex = atmo.cloudTex
    local elapsedTime = atmo.elapsedTime

    local map = _G.state and _G.state.map
    local lmTex = TerrainPipeline:getShadowLightmapTexture(_G.state)
    local mapW = map and (map.mapWidthInTiles or (map.terrainGrid and map.terrainGrid.mapW)) or 64
    local mapH = map and (map.mapHeightInTiles or (map.terrainGrid and map.terrainGrid.mapH)) or 64
    local isoX, isoY = _G.IsoX or 0, _G.IsoY or 0
    local tileW, tileH = TerrainConfig.TILE_WIDTH, TerrainConfig.TILE_HEIGHT
    local shadowDepthMode = depthContract.shadowDepthMode
    local spriteDepthMode = depthContract.spriteDepthMode
    local qAtlas = ensureQuaterniusAtlasConfigured()
    local hasAnyQuaternius = false

    -- Phase 6: GPU-instanced directional sprite shadows + contact AO + foot shadow lightmap
    local gShader = depthContract.usesSpriteGrounding and ensureSpriteGroundingShader() or nil
    if gShader then
        if not spriteGroundingUniformCache or spriteGroundingUniformCache:getShader() ~= gShader then
            spriteGroundingUniformCache = UniformCache.new(gShader, "objects.sprite_grounding")
        end
        local guc = spriteGroundingUniformCache
        love.graphics.setDepthMode(shadowDepthMode, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(gShader)
        if type(shadowTint) == "table" then
            guc:sendVec3IfChanged("u_shadowTint", shadowTint[1], shadowTint[2], shadowTint[3])
        end
        guc:sendIfChanged("u_shadowAlpha", 0.24)
        local skew = TerrainConfig.SPRITE_SHADOW_SKEW
        guc:sendVec2IfChanged("u_sunSkew", (skew and skew[1]) or 0.48, (skew and skew[2]) or 0.14)
        guc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then
            guc:sendIfChanged("u_shadowLightmap", lmTex)
        end
        guc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        guc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        guc:sendVec2IfChanged("u_tileSize", tileW, tileH)
        guc:sendIfChanged("u_shadowDepthBias", TerrainConfig.SHADOW_DEPTH_BIAS)
        for row = firstRow, lastRow do
            local shift = bit.band(bit.bxor(row, firstColumn), 1)
            for column = firstColumn + shift, lastColumn, 2 do
                local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
                if _G.state.objectBatch[xx][yy] ~= nil then
                    guc:sendVec2IfChanged(
                        "u_chunkOrigin",
                        (xx - yy) * _G.chunkWidth * _G.tileWidth * 0.5,
                        (xx + yy) * _G.chunkHeight * _G.tileHeight * 0.5
                    )
                    local drawX = math.floor(-_G.state.viewXview * _G.state.scaleX +
                        (xx * _G.state.scaleX - yy * _G.state.scaleX) * _G.chunkWidth *
                        _G.tileWidth * 0.5 + 0.5)
                    local drawY = math.floor(-_G.state.viewYview * _G.state.scaleX +
                        (xx * _G.state.scaleX + yy * _G.state.scaleX) * _G.chunkHeight * _G.tileHeight * 0.5 + 0.5)
                    love.graphics.drawInstanced(_G.state.objectBatch[xx][yy], #_G.state.vertexKeeper[xx][yy].data + 1,
                        drawX, drawY, 0,
                        _G.state.scaleX, _G.state.scaleX)
                end
            end
        end
    end

    if qAtlas then
        for row = firstRow, lastRow do
            local shift = bit.band(bit.bxor(row, firstColumn), 1)
            for column = firstColumn + shift, lastColumn, 2 do
                local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
                local qBatch, qCount = getActiveQuaterniusBatch(xx, yy, qAtlas)
                if qBatch and qCount > 0 then
                    hasAnyQuaternius = true
                    break
                end
            end
            if hasAnyQuaternius then break end
        end
    end

    local muc = nil
    if shader and shader.send then
        if not mainShaderUniformCache or mainShaderUniformCache:getShader() ~= shader then
            mainShaderUniformCache = UniformCache.new(shader, "objects.main")
        end
        muc = mainShaderUniformCache
    end

    -- Soft baked Cycles ground-contact shadow pass for Quaternius sprites (0 < alpha < 1, no depth write)
    if hasAnyQuaternius and muc then
        love.graphics.setDepthMode(shadowDepthMode, false)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(shader)
        muc:sendIfChanged("u_alphaMode", 1)
        muc:sendIfChanged("u_billboardDepthBias", -TerrainConfig.SHADOW_DEPTH_BIAS)
        for row = firstRow, lastRow do
            local shift = bit.band(bit.bxor(row, firstColumn), 1)
            for column = firstColumn + shift, lastColumn, 2 do
                local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
                local qBatch, qCount = getActiveQuaterniusBatch(xx, yy, qAtlas)
                if qBatch and qCount > 0 then
                    muc:sendVec2IfChanged(
                        "u_chunkOrigin",
                        (xx - yy) * _G.chunkWidth * _G.tileWidth * 0.5,
                        (xx + yy) * _G.chunkHeight * _G.tileHeight * 0.5
                    )
                    local drawX = math.floor(-_G.state.viewXview * _G.state.scaleX +
                        (xx * _G.state.scaleX - yy * _G.state.scaleX) * _G.chunkWidth *
                        _G.tileWidth * 0.5 + 0.5)
                    local drawY = math.floor(-_G.state.viewYview * _G.state.scaleX +
                        (xx * _G.state.scaleX + yy * _G.state.scaleX) * _G.chunkHeight * _G.tileHeight * 0.5 + 0.5)
                    love.graphics.drawInstanced(qBatch, qCount, drawX, drawY, 0,
                        _G.state.scaleX, _G.state.scaleX)
                end
            end
        end
    end

    love.graphics.setDepthMode(spriteDepthMode, true)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(shader)
    if muc then
        muc:sendIfChanged("u_alphaMode", 0)
        muc:sendIfChanged("u_snowAmount", snowAmt)
        muc:sendVec3IfChanged(
            "u_groundFootTint",
            0.42 + 0.44 * snowAmt,
            0.48 + 0.42 * snowAmt,
            0.34 + 0.61 * snowAmt
        )
        muc:sendIfChanged("u_time", elapsedTime)
        muc:sendIfChanged("u_hasCloud", cloudTex and 1.0 or 0.0)
        if cloudTex then
            muc:sendIfChanged("u_cloudTex", cloudTex)
        end
        muc:sendIfChanged("u_useShadowLightmap", lmTex and 1 or 0)
        if lmTex then
            muc:sendIfChanged("u_shadowLightmap", lmTex)
        end
        muc:sendVec2IfChanged("u_mapSize", mapW, mapH)
        muc:sendVec2IfChanged("u_isoOrigin", isoX, isoY)
        muc:sendVec2IfChanged("u_tileSize", tileW, tileH)
        muc:sendIfChanged("u_billboardDepthBias", depthContract.billboardDepthBias)
    end
    for row = firstRow, lastRow do
        local shift = bit.band(bit.bxor(row, firstColumn), 1)
        for column = firstColumn + shift, lastColumn, 2 do
            local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
            local batch = _G.state.objectBatch[xx][yy]
            local qBatch, qCount = nil, 0
            if hasAnyQuaternius then
                qBatch, qCount = getActiveQuaterniusBatch(xx, yy, qAtlas)
            end
            if batch ~= nil or (qBatch ~= nil and qCount > 0) then
                if muc then
                    muc:sendVec2IfChanged(
                        "u_chunkOrigin",
                        (xx - yy) * _G.chunkWidth * _G.tileWidth * 0.5,
                        (xx + yy) * _G.chunkHeight * _G.tileHeight * 0.5
                    )
                end
                local drawX = math.floor(-_G.state.viewXview * _G.state.scaleX +
                    (xx * _G.state.scaleX - yy * _G.state.scaleX) * _G.chunkWidth *
                    _G.tileWidth * 0.5 + 0.5)
                local drawY = math.floor(-_G.state.viewYview * _G.state.scaleX +
                    (xx * _G.state.scaleX + yy * _G.state.scaleX) * _G.chunkHeight * _G.tileHeight * 0.5 + 0.5)
                if batch ~= nil then
                    love.graphics.drawInstanced(batch, #_G.state.vertexKeeper[xx][yy].data + 1,
                        drawX, drawY, 0,
                        _G.state.scaleX, _G.state.scaleX)
                end
                if qBatch ~= nil and qCount > 0 then
                    love.graphics.drawInstanced(qBatch, qCount,
                        drawX, drawY, 0,
                        _G.state.scaleX, _G.state.scaleX)
                end
            end
        end
    end

    love.graphics.setShader()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode()

    if showPaths then
        for _, obj in ipairs(_G.state.activeEntities) do
            if obj:isVisibleOnScreen() then
                if obj.debugDrawPath then obj:debugDrawPath() end
            end
        end
    end
end

local function mousepressed(x, y, button)
    local mx, my = x, y
    press.gx, press.gy = _G.getTerrainTileOnMouse(mx, my)
    press.cx = math.floor(press.gx / _G.chunkWidth)
    press.cy = math.floor(press.gy / _G.chunkHeight)
    press.x = (press.gx) % _G.chunkWidth
    press.y = (press.gy) % _G.chunkHeight
    if button == 1 then
        if (not _G.isGlobalCoordInsideMap(press.gx, press.gy)) then
            return false
        end
        local buildActive = _G.BuildController and _G.BuildController.active
        local destroyActive = _G.DestructionController and _G.DestructionController.active
        local brushActive = _G.BrushController and _G.BrushController.active
        local commandModeActive = _G.Commander and _G.Commander.commandMode ~= nil
        if buildActive then
            _G.BuildController:mousepressed(mx, my)
            return true
        end
        if destroyActive or brushActive or commandModeActive then
            return false
        end
        local Structure = require("objects.Structure")
        local structures = _G.allObjectsFromSubclassAtGlobal(press.gx, press.gy, Structure)
        local clickableStructure = nil
        for _, struct in ipairs(structures) do
            if struct and not struct.toBeDeleted then
                local base = struct.parent or struct
                if base and not base.toBeDeleted and base.onClick then
                    clickableStructure = base
                    break
                end
            end
        end
        if clickableStructure then
            clickableStructure:onClick()
            return true
        end
        local Unit = require("objects.Units.Unit")
        local unit = _G.objectFromSubclassAtGlobal(press.gx, press.gy, Unit)
        local Soldier = require("objects.Units.Soldier")
        local ActionBar = require("states.ui.ActionBar")
        if unit and not unit:isInstanceOf(Soldier) then
            ActionBar:switchMode("unit_details")
            _G.bus.emit(Events.OnUnitDetailsSelected, unit)
            return true
        elseif unit and unit.onClick then
            if _G.selectedUnit ~= nil then
                _G.selectedUnitUI = _G.selectedUnit.type --TEMPORARY SOLUTION IT WOULD BE NICE TO HANDLE IT WITH AN EVENT
                print(_G.selectedUnitUI)
            end
            ActionBar:switchMode("unitsUI")
            unit:onClick()
            return false
        end
        return false
    elseif button == 2 then
        if (_G.BuildController and _G.BuildController.active)
            or (_G.Commander and (_G.Commander.commandMode ~= nil or (#_G.Commander.selectedUnits > 0))) then
            return false
        end
        if _G.selectedUnit then
            _G.selectedUnit:gotoUserWaypoint(press.gx, press.gy)
            return true
        else
            if _G.debugMode then
                _G.state.map:setWalkableWater(press.gx, press.gy)
            end
            local loveframes = require("libraries.loveframes")
            local states = require("states.ui.states")
            if loveframes.GetState() == states.STATE_GRANARY then
                local ActionBar = require("states.ui.ActionBar")
                ActionBar:switchMode()
            end
        end
        return false
    elseif button == 3 then
        -- require("objects.Controllers.Ferdnhoven")
        -- _G.getTerrainTileOnMouse(mx, my)
        if not _G.objectAt(press.cx, press.cy, press.x, press.y) then
            if love.keyboard.isDown("1") then
                Rock_1x1:new(press.gx, press.gy)
            elseif love.keyboard.isDown("2") then
                Rock_2x2:new(press.gx, press.gy)
            elseif love.keyboard.isDown("3") then
                Rock_3x3:new(press.gx, press.gy)
            elseif love.keyboard.isDown("4") then
                Rock_4x4:new(press.gx, press.gy)
            end
        end
    end
end

local function preload(dt)
    -- Animates all the objects once so they don't pop in when scrolling
    for i = 0, _G.chunksWide - 1 do
        for o = 0, _G.chunksHigh - 1 do
            if _G.state.chunkObjects[i][o] then
                for _, obj in pairs(_G.state.chunkObjects[i][o]) do
                    if obj.animated then
                        obj:animate(dt)
                    else
                        obj:update(dt)
                    end
                end
            end
        end
    end
end

function _G.setWaterAt(gx, gy)
    return _G.state.map:setWater(gx, gy)
end

function _G.removeWaterAt(gx, gy)
    return _G.state.map:removeWater(gx, gy)
end

function _G.getWaterAt(gx, gy)
    return _G.state.map:isWaterAt(gx, gy)
end

function _G.registerAnimatedEntity(obj)
    if _G.state.chunkObjects[obj.cx][obj.cy] == nil then
        _G.state.chunkObjects[obj.cx][obj.cy] = {}
    end
    _G.state.chunkObjects[obj.cx][obj.cy][obj] = obj
end

function _G.unregisterAnimatedEntity(obj)
    if not obj or not _G.state or not _G.state.chunkObjects then
        return
    end
    local col = _G.state.chunkObjects[obj.cx]
    if col and col[obj.cy] then
        col[obj.cy][obj] = nil
    end
end

local firstUpdate = true
local function update(dt)
    _G.JobController:makeWorker()
    prof.push("CUL")
    if firstUpdate then
        preload(dt)
        firstUpdate = false
    end
    prof.pop("CUL")
    prof.push("AE")
    _G.state.gameTime = _G.state.gameTime + dt
    _G.state.previousTopLeftChunkX = _G.state.topLeftChunkX
    _G.state.wheatSeasonCounter = _G.state.wheatSeasonCounter + dt
    if _G.state.wheatSeasonCounter > 5 then
        _G.state.wheatSeasonCounter = 0
        _G.state.wheatGrowingSeason = true
    end
    if _G.state.wheatGrowingSeason and _G.state.wheatSeasonCounter > 0.5 then
        _G.state.wheatGrowingSeason = false
    end

    _G.state.hopsSeasonCounter = _G.state.hopsSeasonCounter + dt
    if _G.state.hopsSeasonCounter > 5 then
        _G.state.hopsSeasonCounter = 0
        _G.state.hopsGrowingSeason = true
    end
    if _G.state.hopsGrowingSeason and _G.state.hopsSeasonCounter > 0.5 then
        _G.state.hopsGrowingSeason = false
    end
    local updatedChunks = _G.newAutotable(2)
    local objectsToBeDeleted
    local needsToBeDeleted = false
    for idx, obj in ipairs(_G.state.activeEntities) do
        if obj.toBeDeleted then
            if needsToBeDeleted == false then
                needsToBeDeleted = true
                objectsToBeDeleted = {}
            end
            objectsToBeDeleted[idx] = true
        else
            obj:animate(dt)
        end
    end
    if needsToBeDeleted then
        _G.state.activeEntities = _G.removeFromObjectsArray(_G.state.activeEntities, function(t, i, j)
            return not objectsToBeDeleted[i]
        end)
    end
    if _G.state.combatants then
        local spatialIndex = _G.state.combatSpatialIndex
        local combatantsToBeDeleted
        local needsCombatantPrune = false
        for idx, obj in ipairs(_G.state.combatants) do
            if obj.toBeDeleted then
                if needsCombatantPrune == false then
                    needsCombatantPrune = true
                    combatantsToBeDeleted = {}
                end
                combatantsToBeDeleted[idx] = true
                if spatialIndex then
                    spatialIndex:remove(obj)
                end
            elseif spatialIndex then
                spatialIndex:update(obj)
            end
        end
        if needsCombatantPrune then
            _G.state.combatants = _G.removeFromObjectsArray(_G.state.combatants, function(_, i)
                return not combatantsToBeDeleted[i]
            end)
        end
    end
    local projectilesToBeDeleted
    needsToBeDeleted = false
    for idx, projectile in ipairs(_G.state.projectiles) do
        if projectile.toBeDeleted then
            if needsToBeDeleted == false then
                needsToBeDeleted = true
                projectilesToBeDeleted = {}
            end
            projectilesToBeDeleted[idx] = true
        else
            projectile:update(dt)
        end
    end
    if needsToBeDeleted then
        _G.state.projectiles = _G.removeFromProjectilesArray(_G.state.projectiles, function(t, i, j)
            return not projectilesToBeDeleted[i]
        end)
    end
    prof.pop("AE")

    prof.push("UPDATE_CHUNK_OBJ")
    local tileStartX, tileStartY, tileEndX, tileEndY = _G.state.topLeftChunkX - 1, _G.state.topLeftChunkY,
        _G.state.bottomRightChunkX + 1, _G.state.bottomRightChunkY

    local firstRow = math.min(tileStartX + tileStartY, tileEndX + tileEndY)
    local lastRow = math.max(tileStartX + tileStartY, tileEndX + tileEndY)

    local firstColumn = math.min(tileStartX - tileStartY, tileEndX - tileEndY)
    local lastColumn = math.max(tileStartX - tileStartY, tileEndX - tileEndY)

    for row = firstRow, lastRow do
        local shift = bit.band(bit.bxor(row, firstColumn), 1)
        for column = firstColumn + shift, lastColumn, 2 do
            local xx, yy = bit.rshift(row + column, 1), bit.rshift(row - column, 1)
            if updatedChunks[xx][yy] ~= true then
                if _G.state.chunkObjects[xx][yy] then
                    for _, obj in pairs(_G.state.chunkObjects[xx][yy]) do
                        if obj.animated then
                            if obj:isVisibleOnScreen() then
                                obj:animate(dt)
                            end
                        else
                            obj:update(dt)
                        end
                    end
                end
            end
        end
    end
    prof.pop("UPDATE_CHUNK_OBJ")
end

local function getCurrentChunk()
    if _G.state and _G.state.object then
        return _G.state.object[press.cx][press.cy]
    end
    return nil
end

local function getActiveEntities()
    if _G.state then
        return _G.state.activeEntities
    end
    return nil
end

local tableOfFunctions = setmetatable({
    update = update,
    draw = drawObject,
    mousepressed = mousepressed,
    getChunk = getCurrentChunk,
    getActive = getActiveEntities,
}, {
    __index = function(_, key)
        if key == "chunk" then
            return getCurrentChunk()
        elseif key == "active" then
            return getActiveEntities()
        end
    end
})
return tableOfFunctions
