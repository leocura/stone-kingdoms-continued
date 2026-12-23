local buildings = require("objects.buildings")
local Events = require "objects.Enums.Events"

---@class BuildingManager
---@field private buildings table<string, table<integer, Object>>
---@field private initialize function
local BuildingManager = _G.class("BuildingManager")
function BuildingManager:initialize()
    self.buildings = {}
    for k, _ in pairs(buildings) do
        self.buildings[k] = {}
    end
end

---register a building in the building manager
---@param building Object
function BuildingManager:add(building)
    self.buildings[building.class.name][building.id] = building
    _G.bus.emit(Events.OnBuildingPlaced, building.class.name, building.gx, building.gy)
    if building.class.name == "House" or
        building.class.name == "Flat" or
        building.class.name == "Residence" or
        building.class.name == "BigResidence" then
        _G.bus.emit(Events.OnMaxPopChanged, building.class.name, building.gx, building.gy)
    end
end

---prints how many of each buildings exist
function BuildingManager:print()
    print("_____________________")
    for k, _ in pairs(self.buildings) do
        print(string.format("%s: %d", k, self:count(k)))
    end
end

---register a building in the building manager
---@param building Object
---@return boolean whether the building existed in the building manager
function BuildingManager:remove(building)
    if self.buildings[building.class.name] and self.buildings[building.class.name][building.id] then
        self.buildings[building.class.name][building.id] = nil
        _G.bus.emit(Events.OnBuildingDestroyed, building.class.name)
        if building.class.name == "House" or
            building.class.name == "Flat" or
            building.class.name == "Residence" or
            building.class.name == "BigResidence" then
            _G.bus.emit(Events.OnMaxPopChanged, building.class.name, building.gx, building.gy)
        end
        return true
    end
    return false
end

---@param buildingClass {name: string}|string
---@return table listOfBuildings list of player owned buildings
function BuildingManager:getPlayerBuildings(buildingClass)
    buildingClass = type(buildingClass) == "string" and buildingClass or buildingClass.name
    -- create a new list so the original doesn't get modified
    local list = {}
    for _, v in pairs(self.buildings[buildingClass]) do
        list[#list + 1] = v
    end
    return list
end

---@return integer positiveBuildings count of player owned positive buildings
function BuildingManager:getCountOfPositiveBuildings()
    local count = 0
    count = count + #self:getPlayerBuildings("LargeGarden")
    count = count + #self:getPlayerBuildings("MediumGarden")
    count = count + #self:getPlayerBuildings("SmallGarden")
    count = count + #self:getPlayerBuildings("SmallPond")
    count = count + #self:getPlayerBuildings("LargePond")
    count = count + #self:getPlayerBuildings("Maypole")
    count = count + #self:getPlayerBuildings("StatueNordic")
    count = count + #self:getPlayerBuildings("Statue")
    count = count + #self:getPlayerBuildings("Shrine")
    count = count + #self:getPlayerBuildings("Well")
    return count
end

---@return integer negativeBuildings count of player owned negative (Fear) buildings
function BuildingManager:getCountOfNegativeBuildings()
    local count = 0
    count = count + #self:getPlayerBuildings("Gallows")
    count = count + #self:getPlayerBuildings("Gibbet")
    count = count + #self:getPlayerBuildings("Dungeon")
    count = count + #self:getPlayerBuildings("Rack")
    count = count + #self:getPlayerBuildings("Stake")
    count = count + #self:getPlayerBuildings("Stocks")
    count = count + #self:getPlayerBuildings("DuckingStool")
    count = count + #self:getPlayerBuildings("ChoppingBlock")
    count = count + #self:getPlayerBuildings("StretchingRack")
    count = count + #self:getPlayerBuildings("HeadOnStick")
    count = count + #self:getPlayerBuildings("Graveyard")
    return count
end

---@return table listOfBuildings list of all player owned buildings
function BuildingManager:getAllPlayerBuildings()
    local list = {}
    for _, buildingList in pairs(self.buildings) do
        for _, building in pairs(buildingList) do
            list[#list + 1] = building
        end
    end
    return list
end

---@return table listOfBuildings list of all nearby buildings from the targetBuilding
function BuildingManager:getAllNearbyBuildings(targetBuilding, radius)
    local list = {}
    for _, buildingList in pairs(self.buildings) do
        for _, building in pairs(buildingList) do
            local dist = _G.manhattanDistance(targetBuilding.gx, targetBuilding.gy, building.gx, building.gy)
            if dist < radius then
                list[#list + 1] = building
            end
        end
    end
    return list
end

---@return boolean workerHasLeft whether a worker has left a workplace
function BuildingManager:makeWorkerLeave()
    for _, buildingList in pairs(self.buildings) do
        for _, building in pairs(buildingList) do
            if building.leave then
                local left = building:leave()
                if left then
                    return true
                end
            end
        end
    end
    return false
end

---@param buildingClass {name: string}|string
---@return integer count total count of a specific building class
function BuildingManager:count(buildingClass)
    if type(buildingClass) == "table" then
        buildingClass = buildingClass.name
    end
    local count = 0
    for _, _ in pairs(self.buildings[buildingClass]) do
        count = count + 1
    end
    return count
end

function BuildingManager:serialize()
    local data = {}
    local list = {}
    for _, v in pairs(self.buildings) do
        for _, sv in pairs(v) do
            list[#list + 1] = _G.state:serializeObject(sv)
        end
    end
    data.rawlist = list
    return data
end

---Builds an indexed list of all buildings that are managed by the building manager.
---@return table buildingList   list of all active buildings
function BuildingManager:listAllActiveBuildings(withoutWalls)
    local buildingList = {}
    for buildingType, typeBuildings in pairs(self.buildings) do
        if not (withoutWalls and (buildingType == "WalkableWoodenWall" or buildingType == "WoodenWall"
            or buildingType == "WoodenStairs" or buildingType == "StoneWall" or buildingType == "StoneStairs")) then
            for _, building in pairs(typeBuildings) do
                table.insert(buildingList, building)
            end
        end
    end
    return buildingList
end

--- As the name suggests, returns a random key, value pair of any of the table's properties
---@param tbl table table to choose a key from
---@return any k the randomly chosen key
---@return any v the randomly chosen value at that key
local function getRandomTableKey(tbl)
    local function tableLength(T)
        local count = 0
        for _, _ in pairs(T) do
            count = count + 1
        end
        return count
    end

    local keyCount = tableLength(tbl)
    if keyCount == 0 then
        return nil, nil
    end
    local randomKey = math.random(1, keyCount)

    local i = 0
    for k, v in pairs(tbl) do
        i = i + 1
        if i == randomKey then
            return k, v
        end
    end
end

---chooses at random a placed building and returns its object
---@return table randomBuilding the randomly chosen building object
function BuildingManager:getRandomBuilding()
    local buildingsToChooseFrom = _G.BuildingManager:listAllActiveBuildings(true)
    local _, randomBuilding = getRandomTableKey(buildingsToChooseFrom)

    return randomBuilding
end

function BuildingManager:deserialize(data)
    self:initialize()
    if type(data) ~= "table" or type(data.rawlist) ~= "table" then
        return
    end
    for _, v in ipairs(data.rawlist) do
        local building = _G.state:dereferenceObject(v)
        if building then
            self:add(building)
        end
    end
end

---@type BuildingManager
local manager = BuildingManager:new()
return manager
