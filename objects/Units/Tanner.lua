local Worker = require("objects.Units.Worker")
local Object = require("objects.Object")
local anim = require("libraries.anim8")
local WEAPON = require("objects.Enums.Weapon")

local ANIM_WALKING_EAST = "walking_east"
local ANIM_WALKING_NORTH = "walking_north"
local ANIM_WALKING_NORTHEAST = "walking_northeast"
local ANIM_WALKING_NORTHWEST = "walking_northwest"
local ANIM_WALKING_SOUTH = "walking_south"
local ANIM_WALKING_SOUTHEAST = "walking_southeast"
local ANIM_WALKING_SOUTHWEST = "walking_southwest"
local ANIM_WALKING_WEST = "walking_west"
-- leather armor
local ANIM_WALKING_LEATHER_EAST = "walking_LEATHER_east"
local ANIM_WALKING_LEATHER_NORTH = "walking_LEATHER_north"
local ANIM_WALKING_LEATHER_NORTHEAST = "walking_LEATHER_northeast"
local ANIM_WALKING_LEATHER_NORTHWEST = "walking_LEATHER_northwest"
local ANIM_WALKING_LEATHER_SOUTH = "walking_LEATHER_south"
local ANIM_WALKING_LEATHER_SOUTHEAST = "walking_LEATHER_southeast"
local ANIM_WALKING_LEATHER_SOUTHWEST = "walking_LEATHER_southwest"
local ANIM_WALKING_LEATHER_WEST = "walking_LEATHER_west"

-- idle
local ANIM_IDLE = "idle"

local an = {
    [ANIM_WALKING_EAST] = _G.indexQuads("body_tanner_walk_e", 16),
    [ANIM_WALKING_NORTH] = _G.indexQuads("body_tanner_walk_n", 16),
    [ANIM_WALKING_NORTHEAST] = _G.indexQuads("body_tanner_walk_ne", 16),
    [ANIM_WALKING_NORTHWEST] = _G.indexQuads("body_tanner_walk_nw", 16),
    [ANIM_WALKING_SOUTH] = _G.indexQuads("body_tanner_walk_s", 16),
    [ANIM_WALKING_SOUTHEAST] = _G.indexQuads("body_tanner_walk_se", 16),
    [ANIM_WALKING_SOUTHWEST] = _G.indexQuads("body_tanner_walk_sw", 16),
    [ANIM_WALKING_WEST] = _G.indexQuads("body_tanner_walk_w", 16),
    [ANIM_WALKING_LEATHER_EAST] = _G.indexQuads("body_tanner_walk_leather_armor_e", 16),
    [ANIM_WALKING_LEATHER_NORTH] = _G.indexQuads("body_tanner_walk_leather_armor_n", 16),
    [ANIM_WALKING_LEATHER_NORTHEAST] = _G.indexQuads("body_tanner_walk_leather_armor_ne", 16),
    [ANIM_WALKING_LEATHER_NORTHWEST] = _G.indexQuads("body_tanner_walk_leather_armor_nw", 16),
    [ANIM_WALKING_LEATHER_SOUTH] = _G.indexQuads("body_tanner_walk_leather_armor_s", 16),
    [ANIM_WALKING_LEATHER_SOUTHEAST] = _G.indexQuads("body_tanner_walk_leather_armor_se", 16),
    [ANIM_WALKING_LEATHER_SOUTHWEST] = _G.indexQuads("body_tanner_walk_leather_armor_sw", 16),
    [ANIM_WALKING_LEATHER_WEST] = _G.indexQuads("body_tanner_walk_leather_armor_w", 16),

    [ANIM_IDLE] = _G.indexQuads("body_tanner_idle_1", 16),
}

local Tanner = _G.class('Tanner', Worker)

function Tanner:initialize(gx, gy, type)
    Worker.initialize(self, gx, gy, type)
    self:usePallete(2)
    self.state = 'Find a job'
    self.waitTimer = 0
    self.offsetY = -10
    self.offsetX = -5
    self.count = 1
    self.targetFarm = nil
    self.animation = anim.newAnimation(an[ANIM_WALKING_WEST], 10, nil, ANIM_WALKING_WEST)
end

function Tanner:findDairyFarmWithCow()
    local farms = _G.BuildingManager:getPlayerBuildings("DairyFarm")
    local closestFarm
    local distance = math.huge
    for _, farm in ipairs(farms) do
        if farm and not farm.toBeDeleted and farm:hasAvailableCow() then
            local tmp = _G.manhattanDistance(farm.gx, farm.gy, self.gx, self.gy)
            if tmp < distance then
                distance = tmp
                closestFarm = farm
            end
        end
    end
    return closestFarm
end

function Tanner:dirSubUpdate()
    local dirMap = {
        west = { ANIM_WALKING_WEST, ANIM_WALKING_LEATHER_WEST },
        southwest = { ANIM_WALKING_SOUTHWEST, ANIM_WALKING_LEATHER_SOUTHWEST },
        northwest = { ANIM_WALKING_NORTHWEST, ANIM_WALKING_LEATHER_NORTHWEST },
        north = { ANIM_WALKING_NORTH, ANIM_WALKING_LEATHER_NORTH },
        south = { ANIM_WALKING_SOUTH, ANIM_WALKING_LEATHER_SOUTH },
        east = { ANIM_WALKING_EAST, ANIM_WALKING_LEATHER_EAST },
        southeast = { ANIM_WALKING_SOUTHEAST, ANIM_WALKING_LEATHER_SOUTHEAST },
        northeast = { ANIM_WALKING_NORTHEAST, ANIM_WALKING_LEATHER_NORTHEAST },
    }
    local pair = dirMap[self.moveDir]
    if not pair then return end
    local animKey = (self.state == "Going to armoury") and pair[2] or pair[1]
    self.animation = anim.newAnimation(an[animKey], 0.05, nil, animKey)
end

function Tanner:update()
    self.waitTimer = self.waitTimer + _G.dt
    if self.waitTimer > 1 then
        if self.state == "Waiting for COW" then
            self.waitTimer = 0
            local farm = self:findDairyFarmWithCow()
            if farm then
                self.targetFarm = farm
                self.state = "Go to dairy farm"
                self:clearPath()
                return
            end
            return
        end
    end
    if self.pathState == "Waiting for path" then
        self:pathfind()
    elseif self.state ~= "No path to workplace" and self.state ~= "Working" then
        if self.state == "Find a job" then
            _G.JobController:findJob(self, "Tanner")
        elseif self.state == "Go to armoury" or self.state == "Wait" then
            if next(_G.weaponpile.nodeList) ~= nil then
                self.state = "Going to armoury"
                local closestNode
                local distance = math.huge
                for _, v in ipairs(_G.weaponpile.nodeList) do
                    local tmp = _G.manhattanDistance(v.gx, v.gy, self.gx, self.gy)
                    if tmp < distance then
                        distance = tmp
                        closestNode = v
                    end
                end
                if not closestNode then
                    print("Closest weaponpile node not found")
                    self.state = "Wait"
                else
                    self:requestPath(closestNode.gx, closestNode.gy)
                end
                self.moveDir = "none"
            end
        elseif self.state == "Go to dairy farm" then
            local farm = self.targetFarm
            if not farm or farm.toBeDeleted or not farm:hasAvailableCow() then
                farm = self:findDairyFarmWithCow()
                self.targetFarm = farm
            end
            if farm then
                self.state = "Going to dairy farm"
                self:requestPath(farm.gx + 1, farm.gy + 4)
                self.moveDir = "none"
            else
                self.state = "Waiting for COW"
                self.animation = anim.newAnimation(an[ANIM_IDLE], 0.15, nil, ANIM_IDLE)
            end
        elseif self.state == "Go to workplace" or self.state == "Go to workplace with HIDE" then
            self:requestPathToStructure(self.workplace)
            if self.state == "Go to workplace with HIDE" then
                self.state = "Going to workplace with HIDE"
            else
                self.state = "Going to workplace"
            end
            self.moveDir = "none"
        elseif self.moveDir == "none" and
            (self.state == "Going to workplace" or self.state == "Going to armoury" or
                self.state == "Going to workplace with HIDE" or self.state == "Going to dairy farm") then
            self:updateDirection()
            self:dirSubUpdate()
        end
        if (self.state == "Going to workplace" or self.state == "Going to armoury" or
                self.state == "Going to workplace with HIDE" or self.state == "Going to dairy farm") then
            self:move()
        end
        if self:reachedWaypoint() then
            if self.state == "Going to workplace" or self.state == "Going to workplace with HIDE" then
                if self:reachedPathEnd() then
                    self.workplace:work(self)
                    self:clearPath()
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to dairy farm" then
                if self:reachedPathEnd() then
                    local farm = self.targetFarm
                    local gotCow = farm and not farm.toBeDeleted and farm:takeCow()
                    self.targetFarm = nil
                    if not gotCow then
                        self.state = "Waiting for COW"
                        self.animation = anim.newAnimation(an[ANIM_IDLE], 0.15, nil, ANIM_IDLE)
                        return
                    else
                        self.state = "Go to workplace with HIDE"
                        self:clearPath()
                        return
                    end
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to armoury" then
                if self:reachedPathEnd() then
                    _G.weaponpile:store(WEAPON.leatherArmor)
                    self.state = "Go to dairy farm"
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

function Tanner:animate()
    self:update()
    Worker.animate(self)
end

function Tanner:load(data)
    Object.deserialize(self, data)
    Worker.load(self, data)
    if data.targetFarm then
        self.targetFarm = _G.state:dereferenceObject(data.targetFarm)
    else
        self.targetFarm = nil
    end
    local anData = data.animation
    if anData then
        self.animation = anim.newAnimation(an[anData.animationIdentifier], 1, nil, anData.animationIdentifier)
        self.animation:deserialize(anData)
    end
end

function Tanner:serialize()
    local data = {}
    local unitData = Worker.serialize(self)
    for k, v in pairs(unitData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    if self.animation then
        data.animation = self.animation:serialize()
    end
    if self.targetFarm and not self.targetFarm.toBeDeleted then
        data.targetFarm = _G.state:serializeObject(self.targetFarm)
    end
    data.state = self.state
    data.waitTimer = self.waitTimer
    data.offsetY = self.offsetY
    data.offsetX = self.offsetX
    data.count = self.count
    return data
end

return Tanner
