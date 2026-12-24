local console = require("libraries.console")

---@class JobController
local JOB_ORDER = {
    "Stonemason",
    "Woodcutter",
    "Hunter",
    "Miner",
    "OrchardFarmer",
    "WheatFarmer",
    "HopsFarmer",
    "DairyFarmer",
    "Miller",
    "Baker",
    "Fletcher",
    "Poleturner",
    "Armourer",
    "Tanner",
    "Blacksmith",
    "Brewer",
    "OxHandler",
    "Pitcher",
    "Priest",
    "Healer",
    "Innkeeper",
}

local JobController = _G.class("JobController")
function JobController:initialize()
    self:initializeWorkplaces()
    self.workers = 0
    self.requestedWorkers = 0
end

function JobController:initializeWorkplaces()
    self.list = {
        ["Stonemason"] = {},
        ["Woodcutter"] = {},
        ["Hunter"] = {},
        ["Miner"] = {},
        ["OrchardFarmer"] = {},
        ["WheatFarmer"] = {},
        ["HopsFarmer"] = {},
        ["DairyFarmer"] = {},
        ["Miller"] = {},
        ["Baker"] = {},
        ["Fletcher"] = {},
        ["Poleturner"] = {},
        ["Armourer"] = {},
        ["Tanner"] = {},
        ["Blacksmith"] = {},
        ["Brewer"] = {},
        ["OxHandler"] = {},
        ["Pitcher"] = {},
        ["Priest"] = {},
        ["Healer"] = {},
        ["Innkeeper"] = {}
    }
    self.unlimitedWorkers = false
end

function JobController:add(job, workplace)
    table.insert(self.list[job], workplace)
end

function JobController:remove(job, workplace)
    local list = self.list[job]
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == workplace then
            table.remove(list, i)
        end
    end
end

function JobController:toggleUnlimitedWorkers()
    self.unlimitedWorkers = not self.unlimitedWorkers
    if self.unlimitedWorkers then
        print("No longer waiting for peasants to fill worker pool.")
    else
        print("Peasants now work almost normally. Bugs are to be expected.")
    end
end

function JobController:addAvailableWorker()
    self.workers = self.workers + 1
    self.requestedWorkers = math.max(0, (self.requestedWorkers or 0) - 1)
end

function JobController:makeWorker()
    for _, job in ipairs(JOB_ORDER) do
        local workplaces = self.list[job] or {}
        local i = 1
        while i <= #workplaces do
            local workplace = workplaces[i]
            if workplace.health == -1 then
                self:remove(job, workplace)
            elseif workplace.freeSpots > 0 and not workplace.sleeping then
                if not self.unlimitedWorkers then
                    if self.workers <= 0 then
                        if self.requestedWorkers == 0 then
                            local peasant = _G.campfire:getFreePeasant()
                            if peasant then
                                peasant:getAJob()
                                self.requestedWorkers = self.requestedWorkers + 1
                            end
                        end
                        return
                    end
                    self.workers = self.workers - 1
                end
                local workerClass = _G.getClassByName(job)
                local worker = workerClass:new(_G.spawnPointX, _G.spawnPointY, job)

                workplace:join(worker)
                if worker.toBeDeleted then
                    return nil
                end
                worker.state = "Go to workplace"
                return worker
            else
                i = i + 1
            end
        end
    end
end

function JobController:makeSoldier(class)
    if not _G.selectedRecruitLocation then return end
    local soldierClass
    if type(class) == "string" then
        soldierClass = _G.getClassByName(class)
        if not soldierClass then error("soldier class '" .. class .. "' doesn't exist") end
    elseif type(class) == "table" then
        soldierClass = class
    else
        error("unexpected soldier class, expected Class|String, got '" .. type(class) .. "'")
    end
    if self.unlimitedWorkers then
        soldierClass:new(_G.spawnPointX, _G.spawnPointY)
        return true
    else
        local peasant = _G.campfire:getFreePeasant()
        if peasant then
            peasant:enlist(soldierClass)
            return true
        else
            return false
        end
    end
end

function JobController:serialize()
    local data = {}
    local ls = {}
    for k, v in pairs(self.list) do
        ls[k] = {}
        for idx, sv in ipairs(v) do
            ls[k][idx] = _G.state:serializeObject(sv)
        end
    end
    data.rawlist = ls
    data.workers = self.workers
    data.requestedWorkers = self.requestedWorkers
    return data
end

local SchemaDeserialize = require("objects.SchemaDeserialize")
local JOB_SCHEMA = {
    workers = { type = "integer", min = 0, default = 0 },
    requestedWorkers = { type = "integer", min = 0, default = 0 },
}

function JobController:deserialize(data)
    self:initializeWorkplaces()
    SchemaDeserialize.apply(self, type(data) == "table" and data or {}, JOB_SCHEMA)
    if type(data) == "table" and type(data.rawlist) == "table" then
        for k, v in pairs(data.rawlist) do
            if self.list[k] and type(v) == "table" then
                for idx, sv in ipairs(v) do
                    local wp = _G.state:dereferenceObject(sv)
                    if wp then
                        self.list[k][idx] = wp
                    end
                end
            end
        end
    end
end

local instance = JobController:new()
console.addCommand("unlimitedWorkers", function()
    if not _G.debugMode then
        print("Debug mode is disabled. Launch with --debug to use 'unlimitedWorkers'.")
        return
    end
    instance:toggleUnlimitedWorkers()
end, "Directly spawn workers without waiting for peasants.")
return instance
