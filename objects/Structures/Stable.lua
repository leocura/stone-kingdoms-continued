local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local envQuads = require("objects.Environment.env_quads")
local useQuaternius = envQuads.getQuad("stable") ~= nil
local tiles, quadArray
local structOffY = -60
if useQuaternius then
    tiles, quadArray = _G.indexBuildingQuads("stable", true, 2, envQuads.getRegistry())
    structOffY = envQuads.getStructureOffsetY("stable", 6)
else
    tiles, quadArray = _G.indexBuildingQuads("stable", true)
end
local StableAlias = _G.class("StableAlias", Structure)
StableAlias.static.IS_ALIAS = true
function StableAlias:initialize(tile, gx, gy, parent, offsetY, offsetX)
    local mytype = "Static structure"
    self.parent = parent
    Structure.initialize(self, gx, gy, mytype)
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.tile = tile
    self.baseOffsetY = offsetY or 0
    self.additionalOffsetY = 0
    self.offsetX = offsetX or 0
    self.offsetY = self.additionalOffsetY - self.baseOffsetY
    Structure.render(self)
end

function StableAlias:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.tileKey = self.tileKey
    data.baseOffsetY = self.baseOffsetY
    data.additionalOffsetY = self.additionalOffsetY
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.parent = _G.state:serializeObject(self.parent)
    return data
end

function StableAlias.static:deserialize(data)
    local obj = self:allocate()
    Object.deserialize(obj, data)
    Structure.load(obj, data)
    obj.parent = _G.state:dereferenceObject(data.parent)
    if data.tileKey then
        obj.tile = quadArray[data.tileKey]
        obj.tileKey = data.tileKey
        if useQuaternius then
            if data.tileKey <= tiles then
                obj.baseOffsetY = -structOffY + 8 * (tiles - data.tileKey + 1)
            elseif data.tileKey > tiles + 1 then
                obj.baseOffsetY = -structOffY + 8 * (data.tileKey - (tiles + 1))
            end
            obj.offsetY = (obj.additionalOffsetY or 0) - obj.baseOffsetY
        end
        obj:render()
    end
    return obj
end

local Stable = _G.class("Stable", Structure)

Stable.static.WIDTH = 6
Stable.static.LENGTH = 6
Stable.static.HEIGHT = 17
Stable.static.DESTRUCTIBLE = true
Stable.static.MAX_HORSES = 4
Stable.static.BREED_INTERVAL = 20

function Stable:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Stable")
    _G.state.map:setWalkable(self.gx, self.gy, 1)
    self.health = 50
    self.maxHealth = 50
    self.maxHorses = Stable.static.MAX_HORSES
    self.horses = 0
    self.breedTimer = 0
    self.tile = quadArray[tiles + 1]
    self.offsetX = 0
    self.offsetY = structOffY

    for tile = 1, tiles do
        local hsl = StableAlias:new(quadArray[tile], self.gx, self.gy + (tiles - tile + 1), self,
            -self.offsetY + 8 * (tiles - tile + 1))
        hsl.tileKey = tile
    end
    for tile = 1, tiles do
        local hsl = StableAlias:new(quadArray[tiles + 1 + tile], self.gx + tile, self.gy, self, -self.offsetY + 8 * tile
        , 16)
        hsl.tileKey = tiles + 1 + tile
    end
    for xx = 0, Stable.static.WIDTH - 1 do
        for yy = 0, Stable.static.LENGTH - 1 do
            if not _G.objectFromSubclassAtGlobal(self.gx + xx, self.gy + yy, Structure) then
                StableAlias:new(tileQuads["empty"], self.gx + xx, self.gy + yy, self, 0, 0)
            end
        end
    end
    self:applyBuildingHeightMap()
end

function Stable:getAvailableHorses()
    return self.horses or 0
end

function Stable:hasHorse()
    return (self.horses or 0) > 0
end

function Stable:addHorse(count)
    local amount = count or 1
    local cap = self.maxHorses or Stable.static.MAX_HORSES
    local before = self.horses or 0
    self.horses = math.min(cap, before + math.max(0, amount))
    return self.horses - before
end

function Stable:takeHorse()
    if (self.horses or 0) <= 0 then
        return false
    end
    self.horses = self.horses - 1
    return true
end

function Stable:returnHorse()
    local cap = self.maxHorses or Stable.static.MAX_HORSES
    if (self.horses or 0) >= cap then
        return false
    end
    self.horses = (self.horses or 0) + 1
    return true
end

function Stable:update(dt)
    local cap = self.maxHorses or Stable.static.MAX_HORSES
    self.horses = self.horses or 0
    self.breedTimer = self.breedTimer or 0
    if self.horses >= cap or not dt or dt <= 0 then
        return
    end
    self.breedTimer = self.breedTimer + dt
    local interval = Stable.static.BREED_INTERVAL
    while self.breedTimer >= interval and self.horses < cap do
        self.breedTimer = self.breedTimer - interval
        self.horses = self.horses + 1
    end
    if self.horses >= cap then
        self.breedTimer = 0
    end
end

function Stable.static.updateAll(dt)
    if not _G.BuildingManager or not _G.BuildingManager.getPlayerBuildings then
        return
    end
    local stables = _G.BuildingManager:getPlayerBuildings("Stable")
    for _, stable in ipairs(stables) do
        if stable and not stable.toBeDeleted and stable.update then
            stable:update(dt)
        end
    end
end

function Stable.static.getTotalHorses()
    if not _G.BuildingManager or not _G.BuildingManager.getPlayerBuildings then
        return 0
    end
    local total = 0
    local stables = _G.BuildingManager:getPlayerBuildings("Stable")
    for _, stable in ipairs(stables) do
        if stable and not stable.toBeDeleted and stable.getAvailableHorses then
            total = total + stable:getAvailableHorses()
        end
    end
    return total
end

function Stable.static.takeAvailableHorse()
    if not _G.BuildingManager or not _G.BuildingManager.getPlayerBuildings then
        return false, nil
    end
    local stables = _G.BuildingManager:getPlayerBuildings("Stable")
    for _, stable in ipairs(stables) do
        if stable and not stable.toBeDeleted and stable.takeHorse and stable:takeHorse() then
            return true, stable
        end
    end
    return false, nil
end

function Stable:destroy()
    Structure.destroy(self)
end

function Stable:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.maxHorses = data.maxHorses or Stable.static.MAX_HORSES
    self.horses = data.horses or 0
    self.breedTimer = data.breedTimer or 0
    if useQuaternius then
        self.offsetY = structOffY
    end
    self.tile = quadArray[tiles + 1]
    Structure.render(self)
end

function Stable:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.health = self.health
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data.horses = self.horses or 0
    data.maxHorses = self.maxHorses or Stable.static.MAX_HORSES
    data.breedTimer = self.breedTimer or 0
    return data
end

function Stable.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return Stable
