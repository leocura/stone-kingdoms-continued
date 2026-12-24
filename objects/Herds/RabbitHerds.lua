local Rabbit = require("objects.Units.Rabbit")

local UPDATE_PERIOD = 1
local RABBIT_STAY_PERIOD = 15
local MIGRATION_RADIUS = 10
local MAX_MOVE_ATTEMPTS = 32

local RabbitHerds = _G.class("RabbitHerds")
function RabbitHerds:initialize()
    self.updateTimer = UPDATE_PERIOD
    self.initialHerdsSpawned = false
    self.rabbitHerds = {}
end

function RabbitHerds:spawnRabbit(gx, gy, herdIndex)
    return Rabbit:new(gx, gy, herdIndex)
end

function RabbitHerds:registerRabbit(rabbit)
    local herd = self.rabbitHerds[rabbit.herdIndex]
    if not herd then
        herd = { ["rabbits"] = {}, ["numberOfRabbits"] = 0 }
        self.rabbitHerds[rabbit.herdIndex] = herd
    end
    herd.rabbits[rabbit] = rabbit
    herd.numberOfRabbits = herd.numberOfRabbits + 1
end

function RabbitHerds:removeRabbit(rabbit)
    local herd = self.rabbitHerds[rabbit.herdIndex]
    if not herd then return end
    if herd.rabbits[rabbit] ~= nil then
        herd.rabbits[rabbit] = nil
        herd.numberOfRabbits = math.max(0, (herd.numberOfRabbits or 0) - 1)
    end
end

function RabbitHerds:respawnHerd(herdIndex)
    if not (_G.state and _G.state.map) then return false end
    local pointList = self:defineSpawnPoints()
    local spawnPoint = pointList[herdIndex]
    if not spawnPoint then return false end
    if not _G.state.map:isWalkable(spawnPoint.gx, spawnPoint.gy) then
        return false
    end
    local herd = self.rabbitHerds[herdIndex]
    if not herd then
        herd = {
            ["gx"] = spawnPoint.gx,
            ["gy"] = spawnPoint.gy,
            ["rabbits"] = {},
            ["waitTimer"] = 0,
            ["migrating"] = false,
            ["numberOfRabbits"] = 0
        }
        self.rabbitHerds[herdIndex] = herd
    else
        herd.gx = spawnPoint.gx
        herd.gy = spawnPoint.gy
    end
    for _ = 1, spawnPoint.numberOfRabbits do
        self:spawnRabbit(spawnPoint.gx, spawnPoint.gy, herdIndex)
    end
    return true
end

function RabbitHerds:getHerd(herdIndex)
    return self.rabbitHerds[herdIndex]
end

function RabbitHerds:getHerdPosition(herdIndex)
    local herd = self.rabbitHerds[herdIndex]
    if not herd then return nil, nil end
    return herd.gx, herd.gy
end

function RabbitHerds:getRabbitHerds()
    return self.rabbitHerds
end

--TODO: remove as soon spawnpoints can be defined by map data
function RabbitHerds:defineSpawnPoints()
    local pointList = {}
    local mapWidth = _G.state.map:getMapWidthInTiles()
    if mapWidth == 512 then --Fernhaven
        table.insert(pointList, { ["gx"] = 202, ["gy"] = 233, ["numberOfRabbits"] = 5 })
        table.insert(pointList, { ["gx"] = 407, ["gy"] = 426, ["numberOfRabbits"] = 6 })
    end

    return pointList
end

function RabbitHerds:spawnInitialHerds()
    local pointList = self:defineSpawnPoints()

    for _, v in ipairs(pointList) do
        local herdIndex = #self.rabbitHerds + 1
        if _G.state.map:isWalkable(v.gx, v.gy) then
            self.rabbitHerds[herdIndex] = {
                ["gx"] = v.gx,
                ["gy"] = v.gy,
                ["rabbits"] = {},
                ["waitTimer"] = 0,
                ["migrating"] = false,
                ["numberOfRabbits"] = 0
            }
            for _ = 1, v.numberOfRabbits do
                self:spawnRabbit(v.gx, v.gy, herdIndex)
            end
        end
    end
    self.initialHerdsSpawned = true
end

function RabbitHerds:updateHerds()
    for _, herd in ipairs(self.rabbitHerds) do
        if herd.waitTimer >= RABBIT_STAY_PERIOD and not herd.migrating then
            self:moveHerd(herd)
        else
            herd.waitTimer = herd.waitTimer + _G.dt
        end
    end
end

function RabbitHerds:moveHerd(herd)
    local map = _G.state and _G.state.map
    if not herd or not map then return false end
    local mapWidth = map.getMapWidthInTiles and map:getMapWidthInTiles() or 0
    local mapHeight = map.getMapHeightInTiles and map:getMapHeightInTiles() or mapWidth
    if mapWidth <= 0 or mapHeight <= 0 then
        herd.waitTimer = 0
        herd.migrating = false
        return false
    end
    local minX = math.max(0, math.floor((herd.gx or 0) - MIGRATION_RADIUS))
    local maxX = math.min(mapWidth - 1, math.floor((herd.gx or 0) + MIGRATION_RADIUS))
    local minY = math.max(0, math.floor((herd.gy or 0) - MIGRATION_RADIUS))
    local maxY = math.min(mapHeight - 1, math.floor((herd.gy or 0) + MIGRATION_RADIUS))
    if minX > maxX or minY > maxY then
        herd.waitTimer = 0
        herd.migrating = false
        return false
    end
    for _ = 1, MAX_MOVE_ATTEMPTS do
        local targetX = math.random(minX, maxX)
        local targetY = math.random(minY, maxY)
        if map:getWalkable(targetX, targetY) == 0 then
            herd.gx = targetX
            herd.gy = targetY
            herd.migrating = true
            return true
        end
    end
    herd.waitTimer = 0
    herd.migrating = false
    return false
end

function RabbitHerds:herdReachedLocation(herdIndex)
    local herd = self.rabbitHerds[herdIndex]
    if not herd then return end
    herd.waitTimer = 0
    if herd.migrating then
        herd.migrating = false
    end
end

function RabbitHerds:update()
    if self.updateTimer >= UPDATE_PERIOD then
        self.updateTimer = 0
        if not self.initialHerdsSpawned then
            self:spawnInitialHerds()
        end
    else
        self.updateTimer = self.updateTimer + _G.dt
    end
    self:updateHerds()
end

function RabbitHerds:serialize()
    local data = {}
    data.updateTimer = self.updateTimer
    data.initialHerdsSpawned = self.initialHerdsSpawned
    data.rabbitHerds = {}
    for index, herd in ipairs(self.rabbitHerds) do
        local herdData = {
            ["gx"] = herd.gx,
            ["gy"] = herd.gy,
            ["waitTimer"] = herd.waitTimer,
            ["migrating"] = herd.migrating
        }
        data.rabbitHerds[index] = herdData
    end
    return data
end

function RabbitHerds:deserialize(data)
    if type(data) ~= "table" then return end
    if type(data.rabbitHerds) == "table" then
        for index, savedHerd in ipairs(data.rabbitHerds) do
            local herd = self.rabbitHerds[index]
            if herd and type(savedHerd) == "table" then
                herd.gx = savedHerd.gx
                herd.gy = savedHerd.gy
                herd.waitTimer = savedHerd.waitTimer
                herd.migrating = savedHerd.migrating
            end
        end
    end
    self.initialHerdsSpawned = data.initialHerdsSpawned
    self.updateTimer = data.updateTimer
end

return RabbitHerds:new()
