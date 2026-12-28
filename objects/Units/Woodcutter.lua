local Object = require("objects.Object")
local ProductionChains = require("objects.Economy.ProductionChains")
local anim = _G.anim
local indexQuads = _G.indexQuads
local Worker = require("objects.Units.Worker")

local cuttingFx = { _G.fx["chop1 22k"], _G.fx["chop2 22k"], _G.fx["chop3 22k"], _G.fx["chop4 22k"] }
local choppingFx = { _G.fx["wood_chop_1"], _G.fx["wood_chop_2"], _G.fx["wood_chop_3"] }

local fr_walking_plank_east = indexQuads("body_woodcutter_walk_plank_e", 16)
local fr_walking_plank_north = indexQuads("body_woodcutter_walk_plank_n", 16)
local fr_walking_plank_west = indexQuads("body_woodcutter_walk_plank_w", 16)
local fr_walking_plank_south = indexQuads("body_woodcutter_walk_plank_s", 16)
local fr_walking_plank_northeast = indexQuads("body_woodcutter_walk_plank_ne", 16)
local fr_walking_plank_northwest = indexQuads("body_woodcutter_walk_plank_nw", 16)
local fr_walking_plank_southeast = indexQuads("body_woodcutter_walk_plank_se", 16)
local fr_walking_plank_southwest = indexQuads("body_woodcutter_walk_plank_sw", 16)
local fr_walking_log_east = indexQuads("body_woodcutter_walk_log_e", 16)
local fr_walking_log_north = indexQuads("body_woodcutter_walk_log_n", 16)
local fr_walking_log_west = indexQuads("body_woodcutter_walk_log_w", 16)
local fr_walking_log_south = indexQuads("body_woodcutter_walk_log_s", 16)
local fr_walking_log_northeast = indexQuads("body_woodcutter_walk_log_ne", 16)
local fr_walking_log_northwest = indexQuads("body_woodcutter_walk_log_nw", 16)
local fr_walking_log_southeast = indexQuads("body_woodcutter_walk_log_se", 16)
local fr_walking_log_southwest = indexQuads("body_woodcutter_walk_log_sw", 16)
local fr_walking_east = indexQuads("body_woodcutter_walk_e", 16)
local fr_walking_north = indexQuads("body_woodcutter_walk_n", 16)
local fr_walking_northeast = indexQuads("body_woodcutter_walk_ne", 16)
local fr_walking_northwest = indexQuads("body_woodcutter_walk_nw", 16)
local fr_walking_south = indexQuads("body_woodcutter_walk_s", 16)
local fr_walking_southeast = indexQuads("body_woodcutter_walk_se", 16)
local fr_walking_southwest = indexQuads("body_woodcutter_walk_sw", 16)
local fr_walking_west = indexQuads("body_woodcutter_walk_w", 16)
local fr_cutting_northeast = indexQuads("body_woodcutter_cut_ne", 12)
local fr_idle = _G.indexQuads("body_woodcutter_flex", 24, nil, true)

local AN_CUTTING_NORTHEAST = "Cutting northeast"
local AN_WALKING_WEST = "Walking west"
local AN_WALKING_SOUTHWEST = "Walking southwest"
local AN_WALKING_NORTHWEST = "Walking northwest"
local AN_WALKING_NORTH = "Walking north"
local AN_WALKING_SOUTH = "Walking south"
local AN_WALKING_EAST = "Walking east"
local AN_WALKING_SOUTHEAST = "Walking southeast"
local AN_WALKING_NORTHEAST = "Walking northeast"
local AN_WALKING_PLANK_WEST = "Walking with plank west"
local AN_WALKING_PLANK_SOUTHWEST = "Walking with plank southwest"
local AN_WALKING_PLANK_NORTHWEST = "Walking with plank northwest"
local AN_WALKING_PLANK_NORTH = "Walking with plank north"
local AN_WALKING_PLANK_SOUTH = "Walking with plank south"
local AN_WALKING_PLANK_EAST = "Walking with plank east"
local AN_WALKING_PLANK_SOUTHEAST = "Walking with plank southeast"
local AN_WALKING_PLANK_NORTHEAST = "Walking with plank northeast"
local AN_WALKING_LOG_WEST = "Walking with log west"
local AN_WALKING_LOG_SOUTHWEST = "Walking with log southwest"
local AN_WALKING_LOG_NORTHWEST = "Walking with log northwest"
local AN_WALKING_LOG_NORTH = "Walking with log north"
local AN_WALKING_LOG_SOUTH = "Walking with log south"
local AN_WALKING_LOG_EAST = "Walking with log east"
local AN_WALKING_LOG_SOUTHEAST = "Walking with log southeast"
local AN_WALKING_LOG_NORTHEAST = "Walking with log northeast"
local AN_IDLE = "Idle"

local an = {
    [AN_CUTTING_NORTHEAST] = fr_cutting_northeast,
    [AN_WALKING_WEST] = fr_walking_west,
    [AN_WALKING_SOUTHWEST] = fr_walking_southwest,
    [AN_WALKING_NORTHWEST] = fr_walking_northwest,
    [AN_WALKING_NORTH] = fr_walking_north,
    [AN_WALKING_SOUTH] = fr_walking_south,
    [AN_WALKING_EAST] = fr_walking_east,
    [AN_WALKING_SOUTHEAST] = fr_walking_southeast,
    [AN_WALKING_NORTHEAST] = fr_walking_northeast,
    [AN_WALKING_PLANK_WEST] = fr_walking_plank_west,
    [AN_WALKING_PLANK_SOUTHWEST] = fr_walking_plank_southwest,
    [AN_WALKING_PLANK_NORTHWEST] = fr_walking_plank_northwest,
    [AN_WALKING_PLANK_NORTH] = fr_walking_plank_north,
    [AN_WALKING_PLANK_SOUTH] = fr_walking_plank_south,
    [AN_WALKING_PLANK_EAST] = fr_walking_plank_east,
    [AN_WALKING_PLANK_SOUTHEAST] = fr_walking_plank_southeast,
    [AN_WALKING_PLANK_NORTHEAST] = fr_walking_plank_northeast,
    [AN_WALKING_LOG_WEST] = fr_walking_log_west,
    [AN_WALKING_LOG_SOUTHWEST] = fr_walking_log_southwest,
    [AN_WALKING_LOG_NORTHWEST] = fr_walking_log_northwest,
    [AN_WALKING_LOG_NORTH] = fr_walking_log_north,
    [AN_WALKING_LOG_SOUTH] = fr_walking_log_south,
    [AN_WALKING_LOG_EAST] = fr_walking_log_east,
    [AN_WALKING_LOG_SOUTHEAST] = fr_walking_log_southeast,
    [AN_WALKING_LOG_NORTHEAST] = fr_walking_log_northeast,
    [AN_IDLE] = fr_idle
}

local Woodcutter = _G.class('Woodcutter', Worker)

local function storePlank()
    if _G.stockpile:store('wood') and _G.LedgerController then
        ProductionChains.recordGather("pine_timber", 1)
    end
end

function Woodcutter:initialize(gx, gy, type)
    Worker.initialize(self, gx, gy, type)
    self:usePallete(2)
    local anSpd = 0.05
    self.workplace = nil
    self.anWalkingPlankWest = anim.newAnimation(an[AN_WALKING_PLANK_WEST], anSpd, nil, AN_WALKING_PLANK_WEST)
    self.anWalkingLogWest = anim.newAnimation(an[AN_WALKING_LOG_WEST], anSpd, nil, AN_WALKING_LOG_WEST)
    self.anWalkingWest = anim.newAnimation(an[AN_WALKING_WEST], anSpd, nil, AN_WALKING_WEST)
    self.anWalkingPlankSouthwest = anim.newAnimation(an[AN_WALKING_PLANK_SOUTHWEST], anSpd, nil,
        AN_WALKING_PLANK_SOUTHWEST)
    self.anWalkingLogSouthwest = anim.newAnimation(an[AN_WALKING_LOG_SOUTHWEST], anSpd, nil, AN_WALKING_LOG_SOUTHWEST)
    self.anWalkingSouthwest = anim.newAnimation(an[AN_WALKING_SOUTHWEST], anSpd, nil, AN_WALKING_SOUTHWEST)
    self.anWalkingPlankNorthwest = anim.newAnimation(an[AN_WALKING_PLANK_NORTHWEST], anSpd, nil,
        AN_WALKING_PLANK_NORTHWEST)
    self.anWalkingLogNorthwest = anim.newAnimation(an[AN_WALKING_LOG_NORTHWEST], anSpd, nil, AN_WALKING_LOG_NORTHWEST)
    self.anWalkingNorthwest = anim.newAnimation(an[AN_WALKING_NORTHWEST], anSpd, nil, AN_WALKING_NORTHWEST)
    self.anWalkingPlankNorth = anim.newAnimation(an[AN_WALKING_PLANK_NORTH], anSpd, nil, AN_WALKING_PLANK_NORTH)
    self.anWalkingLogNorth = anim.newAnimation(an[AN_WALKING_LOG_NORTH], anSpd, nil, AN_WALKING_LOG_NORTH)
    self.anWalkingNorth = anim.newAnimation(an[AN_WALKING_NORTH], anSpd, nil, AN_WALKING_NORTH)
    self.anWalkingPlankSouth = anim.newAnimation(an[AN_WALKING_PLANK_SOUTH], anSpd, nil, AN_WALKING_PLANK_SOUTH)
    self.anWalkingLogSouth = anim.newAnimation(an[AN_WALKING_LOG_SOUTH], anSpd, nil, AN_WALKING_LOG_SOUTH)
    self.anWalkingSouth = anim.newAnimation(an[AN_WALKING_SOUTH], anSpd, nil, AN_WALKING_SOUTH)
    self.anWalkingPlankEast = anim.newAnimation(an[AN_WALKING_PLANK_EAST], anSpd, nil, AN_WALKING_PLANK_EAST)
    self.anWalkingLogEast = anim.newAnimation(an[AN_WALKING_LOG_EAST], anSpd, nil, AN_WALKING_LOG_EAST)
    self.anWalkingEast = anim.newAnimation(an[AN_WALKING_EAST], anSpd, nil, AN_WALKING_EAST)
    self.anWalkingPlankSoutheast = anim.newAnimation(an[AN_WALKING_PLANK_SOUTHEAST], anSpd, nil,
        AN_WALKING_PLANK_SOUTHEAST)
    self.anWalkingLogSoutheast = anim.newAnimation(an[AN_WALKING_LOG_SOUTHEAST], anSpd, nil, AN_WALKING_LOG_SOUTHEAST)
    self.anWalkingSoutheast = anim.newAnimation(an[AN_WALKING_SOUTHEAST], anSpd, nil, AN_WALKING_SOUTHEAST)
    self.anWalkingPlankNortheast = anim.newAnimation(an[AN_WALKING_PLANK_NORTHEAST], anSpd, nil,
        AN_WALKING_PLANK_NORTHEAST)
    self.anWalkingLogNortheast = anim.newAnimation(an[AN_WALKING_LOG_NORTHEAST], anSpd, nil, AN_WALKING_LOG_NORTHEAST)
    self.anWalkingNortheast = anim.newAnimation(an[AN_WALKING_NORTHEAST], anSpd, nil, AN_WALKING_NORTHEAST)
    self.state = 'Find a job'
    -- self.marked = 0
    self.count = 1
    self.offsetX = -5
    self.offsetY = -10
    self.storeTimer = 0
    self.targetTree = nil
    self.animation = self.anWalkingWest
end

function Woodcutter:load(data)
    Object.deserialize(self, data)
    Worker.load(self, data)
    local anData = data.animation
    if anData then
        local callback
        if anData.animationIdentifier == AN_CUTTING_NORTHEAST then
            callback = function() self:cutCallback() end
        end
        self.animation = anim.newAnimation(an[anData.animationIdentifier], 1, callback, anData.animationIdentifier)
        self.animation:deserialize(anData)
    end
    self.anWalkingPlankWest = anim.newAnimation(an[data.anWalkingPlankWest.animationIdentifier], 1, nil,
        data.anWalkingPlankWest.animationIdentifier)
    self.anWalkingPlankWest:deserialize(data.anWalkingPlankWest)
    self.anWalkingLogWest = anim.newAnimation(an[data.anWalkingLogWest.animationIdentifier], 1, nil,
        data.anWalkingLogWest.animationIdentifier)
    self.anWalkingLogWest:deserialize(data.anWalkingLogWest)
    self.anWalkingWest = anim.newAnimation(an[data.anWalkingWest.animationIdentifier], 1, nil,
        data.anWalkingWest.animationIdentifier)
    self.anWalkingWest:deserialize(data.anWalkingWest)
    self.anWalkingPlankSouthwest = anim.newAnimation(an[data.anWalkingPlankSouthwest.animationIdentifier], 1, nil,
        data.anWalkingPlankSouthwest.animationIdentifier)
    self.anWalkingPlankSouthwest:deserialize(data.anWalkingPlankSouthwest)
    self.anWalkingLogSouthwest = anim.newAnimation(an[data.anWalkingLogSouthwest.animationIdentifier], 1, nil,
        data.anWalkingLogSouthwest.animationIdentifier)
    self.anWalkingLogSouthwest:deserialize(data.anWalkingLogSouthwest)
    self.anWalkingSouthwest = anim.newAnimation(an[data.anWalkingSouthwest.animationIdentifier], 1, nil,
        data.anWalkingSouthwest.animationIdentifier)
    self.anWalkingSouthwest:deserialize(data.anWalkingSouthwest)
    self.anWalkingPlankNorthwest = anim.newAnimation(an[data.anWalkingPlankNorthwest.animationIdentifier], 1, nil,
        data.anWalkingPlankNorthwest.animationIdentifier)
    self.anWalkingPlankNorthwest:deserialize(data.anWalkingPlankNorthwest)
    self.anWalkingLogNorthwest = anim.newAnimation(an[data.anWalkingLogNorthwest.animationIdentifier], 1, nil,
        data.anWalkingLogNorthwest.animationIdentifier)
    self.anWalkingLogNorthwest:deserialize(data.anWalkingLogNorthwest)
    self.anWalkingNorthwest = anim.newAnimation(an[data.anWalkingNorthwest.animationIdentifier], 1, nil,
        data.anWalkingNorthwest.animationIdentifier)
    self.anWalkingNorthwest:deserialize(data.anWalkingNorthwest)
    self.anWalkingPlankNorth = anim.newAnimation(an[data.anWalkingPlankNorth.animationIdentifier], 1, nil,
        data.anWalkingPlankNorth.animationIdentifier)
    self.anWalkingPlankNorth:deserialize(data.anWalkingPlankNorth)
    self.anWalkingLogNorth = anim.newAnimation(an[data.anWalkingLogNorth.animationIdentifier], 1, nil,
        data.anWalkingLogNorth.animationIdentifier)
    self.anWalkingLogNorth:deserialize(data.anWalkingLogNorth)
    self.anWalkingNorth = anim.newAnimation(an[data.anWalkingNorth.animationIdentifier], 1, nil,
        data.anWalkingNorth.animationIdentifier)
    self.anWalkingNorth:deserialize(data.anWalkingNorth)
    self.anWalkingPlankSouth = anim.newAnimation(an[data.anWalkingPlankSouth.animationIdentifier], 1, nil,
        data.anWalkingPlankSouth.animationIdentifier)
    self.anWalkingPlankSouth:deserialize(data.anWalkingPlankSouth)
    self.anWalkingLogSouth = anim.newAnimation(an[data.anWalkingLogSouth.animationIdentifier], 1, nil,
        data.anWalkingLogSouth.animationIdentifier)
    self.anWalkingLogSouth:deserialize(data.anWalkingLogSouth)
    self.anWalkingSouth = anim.newAnimation(an[data.anWalkingSouth.animationIdentifier], 1, nil,
        data.anWalkingSouth.animationIdentifier)
    self.anWalkingSouth:deserialize(data.anWalkingSouth)
    self.anWalkingPlankEast = anim.newAnimation(an[data.anWalkingPlankEast.animationIdentifier], 1, nil,
        data.anWalkingPlankEast.animationIdentifier)
    self.anWalkingPlankEast:deserialize(data.anWalkingPlankEast)
    self.anWalkingLogEast = anim.newAnimation(an[data.anWalkingLogEast.animationIdentifier], 1, nil,
        data.anWalkingLogEast.animationIdentifier)
    self.anWalkingLogEast:deserialize(data.anWalkingLogEast)
    self.anWalkingEast = anim.newAnimation(an[data.anWalkingEast.animationIdentifier], 1, nil,
        data.anWalkingEast.animationIdentifier)
    self.anWalkingEast:deserialize(data.anWalkingEast)
    self.anWalkingPlankSoutheast = anim.newAnimation(an[data.anWalkingPlankSoutheast.animationIdentifier], 1, nil,
        data.anWalkingPlankSoutheast.animationIdentifier)
    self.anWalkingPlankSoutheast:deserialize(data.anWalkingPlankSoutheast)
    self.anWalkingLogSoutheast = anim.newAnimation(an[data.anWalkingLogSoutheast.animationIdentifier], 1, nil,
        data.anWalkingLogSoutheast.animationIdentifier)
    self.anWalkingLogSoutheast:deserialize(data.anWalkingLogSoutheast)
    self.anWalkingSoutheast = anim.newAnimation(an[data.anWalkingSoutheast.animationIdentifier], 1, nil,
        data.anWalkingSoutheast.animationIdentifier)
    self.anWalkingSoutheast:deserialize(data.anWalkingSoutheast)
    self.anWalkingPlankNortheast = anim.newAnimation(an[data.anWalkingPlankNortheast.animationIdentifier], 1, nil,
        data.anWalkingPlankNortheast.animationIdentifier)
    self.anWalkingPlankNortheast:deserialize(data.anWalkingPlankNortheast)
    self.anWalkingLogNortheast = anim.newAnimation(an[data.anWalkingLogNortheast.animationIdentifier], 1, nil,
        data.anWalkingLogNortheast.animationIdentifier)
    self.anWalkingLogNortheast:deserialize(data.anWalkingLogNortheast)
    self.anWalkingNortheast = anim.newAnimation(an[data.anWalkingNortheast.animationIdentifier], 1, nil,
        data.anWalkingNortheast.animationIdentifier)
    self.anWalkingNortheast:deserialize(data.anWalkingNortheast)
    if data.targetTree then
        self.targetTree = _G.state:dereferenceObject(data.targetTree)
    end
end

function Woodcutter:serialize()
    local data = {}
    local unitData = Worker.serialize(self)
    for k, v in pairs(unitData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    -- self.marked = 0
    data.anWalkingPlankWest = self.anWalkingPlankWest:serialize()
    data.anWalkingLogWest = self.anWalkingLogWest:serialize()
    data.anWalkingWest = self.anWalkingWest:serialize()
    data.anWalkingPlankSouthwest = self.anWalkingPlankSouthwest:serialize()
    data.anWalkingLogSouthwest = self.anWalkingLogSouthwest:serialize()
    data.anWalkingSouthwest = self.anWalkingSouthwest:serialize()
    data.anWalkingPlankNorthwest = self.anWalkingPlankNorthwest:serialize()
    data.anWalkingLogNorthwest = self.anWalkingLogNorthwest:serialize()
    data.anWalkingNorthwest = self.anWalkingNorthwest:serialize()
    data.anWalkingPlankNorth = self.anWalkingPlankNorth:serialize()
    data.anWalkingLogNorth = self.anWalkingLogNorth:serialize()
    data.anWalkingNorth = self.anWalkingNorth:serialize()
    data.anWalkingPlankSouth = self.anWalkingPlankSouth:serialize()
    data.anWalkingLogSouth = self.anWalkingLogSouth:serialize()
    data.anWalkingSouth = self.anWalkingSouth:serialize()
    data.anWalkingPlankEast = self.anWalkingPlankEast:serialize()
    data.anWalkingLogEast = self.anWalkingLogEast:serialize()
    data.anWalkingEast = self.anWalkingEast:serialize()
    data.anWalkingPlankSoutheast = self.anWalkingPlankSoutheast:serialize()
    data.anWalkingLogSoutheast = self.anWalkingLogSoutheast:serialize()
    data.anWalkingSoutheast = self.anWalkingSoutheast:serialize()
    data.anWalkingPlankNortheast = self.anWalkingPlankNortheast:serialize()
    data.anWalkingLogNortheast = self.anWalkingLogNortheast:serialize()
    data.anWalkingNortheast = self.anWalkingNortheast:serialize()
    if self.animation then
        data.animation = self.animation:serialize()
    end
    data.state = self.state
    data.count = self.count
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.storeTimer = self.storeTimer
    if self.targetTree then
        data.targetTree = _G.state:serializeObject(self.targetTree)
    end
    return data
end

function Woodcutter:cutCallback()
    if self.state == "Cutting down" then
        local treeProgress
        if self.targetTree.tree and self.targetTree.cuttable and self.targetTree.type ~= "Stump" then
            treeProgress = self.targetTree:cut()
            if self.targetTree.chop or self.targetTree.falling then
                _G.playSfx(self, choppingFx)
            else
                _G.playSfx(self, cuttingFx)
            end
        else
            self.state = "Looking to chop tree"
            self.moveDir = "none"
        end
        if treeProgress == 2 then
            self.animation:pause()
            self.moveDir = "none"
            self.count = 1
            self.state = "Going to workplace with wood"
            self:requestPathToStructure(self.workplace, function() self:onNoPathToWorkplace() end)
        end
    end
end

function Woodcutter:jobUpdate()
    _G.removeObjectAt(self.lrcx, self.lrcy, self.lrx, self.lry, self)
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    self.instancemesh = nil
    self.animation = nil
end

function Woodcutter:checkTrees(cx, cy)
    local Tree = require("objects.Environment.Tree")
    local chunkx, chunky = cx or self.cx, cy or self.cy
    local closestObject, closestDistance = nil, math.huge
    local map = _G.state and _G.state.map
    local defaultW = _G.chunksWide * _G.chunkWidth
    local defaultH = (_G.chunksHigh or _G.chunksWide) * (_G.chunkHeight or _G.chunkWidth)
    local mapWidth = (map and map:getMapWidthInTiles()) or defaultW
    local mapHeight = (map and map:getMapHeightInTiles()) or defaultH
    local minTileX, maxTileX = 1, mapWidth - 2
    local minTileY, maxTileY = 1, mapHeight - 2
    if _G.state.chunkObjects[chunkx][chunky] then
        for _, obj in pairs(_G.state.chunkObjects[chunkx][chunky]) do
            if obj.class:isSubclassOf(Tree) and obj.cuttable and not self.stump and not obj.marked then
                if obj.gx >= minTileX and obj.gx <= maxTileX and obj.gy >= minTileY and obj.gy <= maxTileY then
                    local dist = _G.manhattanDistance(self.gx, self.gy, obj.gx, obj.gy)
                    if dist < closestDistance then
                        closestObject = obj
                        closestDistance = dist
                    end
                end
            end
        end
    end
    if not closestObject then
        return false, false
    else
        return closestObject, closestDistance
    end
end

function Woodcutter:findTree()
    local tree = self.workplace:getNextTree()
    if not tree then
        self.state = "No trees"
        self.animation = _G.anim.newAnimation(an[AN_IDLE], 0.11, nil, AN_IDLE)
        self:onNoPathToWorkplace()
        return
    end
    self.targetTree = tree
    self.targetTree.marked = true
    self.endx = tree.gx
    self.endy = tree.gy + 1
    if self.endx == self.gx and self.endy == self.gy then
        self.state = "Cutting down"
        self.animation = anim.newAnimation(an[AN_CUTTING_NORTHEAST], 0.08, function() self:cutCallback() end, AN_CUTTING_NORTHEAST)
        self:clearPath()
        return
    else
        self.state = "Going to tree"
        self:requestPath(self.endx, self.endy, function() self:onNoPathToTree() end)
        return
    end
end

function Woodcutter:dirSubUpdate()
    if self.moveDir == "west" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankWest
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogWest
        else
            self.animation = self.anWalkingWest
        end
    elseif self.moveDir == "southwest" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankSouthwest
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogSouthwest
        else
            self.animation = self.anWalkingSouthwest
        end
    elseif self.moveDir == "northwest" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankNorthwest
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogNorthwest
        else
            self.animation = self.anWalkingNorthwest
        end
    elseif self.moveDir == "north" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankNorth
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogNorth
        else
            self.animation = self.anWalkingNorth
        end
    elseif self.moveDir == "south" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankSouth
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogSouth
        else
            self.animation = self.anWalkingSouth
        end
    elseif self.moveDir == "east" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankEast
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogEast
        else
            self.animation = self.anWalkingEast
        end
    elseif self.moveDir == "southeast" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankSoutheast
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogSoutheast
        else
            self.animation = self.anWalkingSoutheast
        end
    elseif self.moveDir == "northeast" then
        if self.state == "Going to stockpile" then
            self.animation = self.anWalkingPlankNortheast
        elseif self.state == "Going to workplace with wood" then
            self.animation = self.anWalkingLogNortheast
        else
            self.animation = self.anWalkingNortheast
        end
    end
end

function Woodcutter:onNoPathToWorkplace()
    self.workplace.float:activate()
    local Peasant = require("objects.Units.Peasant")
    self.toBeDeleted = true
    _G.freeVertexFromTile(self.cx, self.cy, self.previousVertId)
    self.animation = nil
    _G.freeVertexFromTile(self.cx, self.cy, self.vertId)
    _G.removeObjectAt(self.cx, self.cy, self.i, self.o, self)
    if _G.campfire.peasants < _G.campfire.maxPeasants then
        Peasant:new(_G.spawnPointX, _G.spawnPointY)
    end
end

function Woodcutter:onNoPathToTree()
    self.state = "Looking to chop tree"
    self:clearPath()
    self:findTree()
end

function Woodcutter:update()
    self.storeTimer = self.storeTimer + _G.dt
    if self.pathState == "Waiting for path" then
        self:pathfind()
        if self.animation and self.animation.animationIdentifier ~= AN_IDLE then
            self.animation = _G.anim.newAnimation(an[AN_IDLE], 0.11, nil, AN_IDLE)
        end
    elseif self.state == "Find a job" then
        _G.JobController:findJob(self, "Woodcutter")
    elseif self.state == "Storing second plank" and self.storeTimer > 0.3 then
        self.storeTimer = 0
        self.state = "Storing third plank"
        storePlank()
    elseif self.state == "Storing third plank" and self.storeTimer > 0.3 then
        self.storeTimer = 0
        storePlank()
        self.state = "Storing fourth plank"
    elseif self.state == "Storing fourth plank" and self.storeTimer > 0.3 then
        self.storeTimer = 0
        storePlank()
        self.animation:resume()
        self.state = "Looking to chop tree"
    elseif self.state == "Go to stockpile" then
        if _G.stockpile then
            self.state = "Going to stockpile"
            local closestNode
            local distance = math.huge
            for _, v in ipairs(_G.stockpile.nodeList) do
                local tmp = _G.manhattanDistance(v.gx, v.gy, self.gx, self.gy)
                if tmp < distance then
                    distance = tmp
                    closestNode = v
                end
            end
            if not closestNode then
                print("Closest stockpile node not found")
                self:onNoPathToWorkplace()
            else
                self:requestPath(closestNode.gx, closestNode.gy, function() self:onNoPathToWorkplace() end)
            end
            self.moveDir = "none"
        end
    elseif self.state ~= "No trees" then
        if self.state == "Looking to chop tree" or self.state == "Go to tree" then
            self:findTree()
        elseif self.state == "Go to workplace" then
            self.gx, self.gy = math.round(self.gx), math.round(self.gy)
            self.fx, self.fy = self.gx * 1000 + 500, self.gy * 1000 + 500
            self:requestPathToStructure(self.workplace, function() self:onNoPathToWorkplace() end)
            self.state = "Going to workplace"
            self.moveDir = "none"
        elseif self.state == "Going to tree" or self.state == "Going to stockpile" or self.state == "Going to workplace" or
            self.state == "Going to workplace with wood" or self.state == "Going to waypoint" then
            if self.moveDir == "none" then
                self:updateDirection()
                self:dirSubUpdate()
            end
            self:move()
        end
        if self:reachedWaypoint() then
            if self.state == "Going to tree" then
                if self:reachedPathEnd() then
                    self.state = "Cutting down"
                    self.animation = anim.newAnimation(an[AN_CUTTING_NORTHEAST], 0.08, function() self:cutCallback() end, AN_CUTTING_NORTHEAST)
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to workplace with wood" then
                if self:reachedPathEnd() then
                    self.workplace:work(self)
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to stockpile" then
                if self:reachedPathEnd() then
                    storePlank()
                    self.state = "Storing second plank"
                    self.animation:pause()
                    self.storeTimer = 0
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to workplace" then
                if self:reachedPathEnd() then
                    self.state = "Looking to chop tree"
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to waypoint" then
                if self:reachedPathEnd() then
                    self.state = "none"
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            end
        end
    end
end

function Woodcutter:animate()
    self:update()
    Worker.animate(self)
end

return Woodcutter
