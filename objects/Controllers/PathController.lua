local bitser = require("libraries.bitser")
local lume = require("lume")

local PathController = _G.class('PathController')
PathController.static.MAX_CACHED_PATHS = 512

local function pathKey(sx, sy, ex, ey)
    return tostring(sx) .. ":" .. tostring(sy) .. ":" .. tostring(ex) .. ":" .. tostring(ey)
end

function PathController:initialize()
    self.paths = newAutotable(4)
    self.onPathFoundCallbacks = {}
    self.rememberedPaths = {}
    self.rememberedKeys = {}
    self.rememberedHead = 1
    self.rememberedTail = 0
    self.rememberedCount = 0
    self.framesPassed = 0
    self.cacheGeneration = 0
end

function PathController:invalidateCache()
    self.cacheGeneration = (self.cacheGeneration or 0) + 1
    self.onPathFoundCallbacks = {}
    if self.rememberedCount == 0 and next(self.paths) == nil then
        self.framesPassed = 0
        return
    end
    self.paths = newAutotable(4)
    self.rememberedPaths = {}
    self.rememberedKeys = {}
    self.rememberedHead = 1
    self.rememberedTail = 0
    self.rememberedCount = 0
    self.framesPassed = 0
end

function PathController:_evictOldest()
    while self.rememberedHead <= self.rememberedTail do
        local entry = self.rememberedPaths[self.rememberedHead]
        self.rememberedPaths[self.rememberedHead] = nil
        self.rememberedHead = self.rememberedHead + 1
        if entry then
            local key = entry[5]
            self.rememberedKeys[key] = nil
            self.rememberedCount = math.max(0, self.rememberedCount - 1)
            local t1 = rawget(self.paths, entry[1])
            local t2 = t1 and rawget(t1, entry[2])
            local t3 = t2 and rawget(t2, entry[3])
            if t3 then
                t3[entry[4]] = nil
            end
            if self.rememberedCount == 0 then
                self.rememberedHead = 1
                self.rememberedTail = 0
            end
            return true
        end
    end
    self.rememberedHead = 1
    self.rememberedTail = 0
    self.rememberedCount = 0
    return false
end

function PathController:_rememberPath(sx, sy, ex, ey)
    local key = pathKey(sx, sy, ex, ey)
    if self.rememberedKeys[key] then
        return
    end
    local maxPaths = self.maxCachedPaths or self.class.MAX_CACHED_PATHS
    while self.rememberedCount >= maxPaths do
        if not self:_evictOldest() then
            break
        end
    end
    self.rememberedTail = self.rememberedTail + 1
    self.rememberedPaths[self.rememberedTail] = { sx, sy, ex, ey, key }
    self.rememberedKeys[key] = true
    self.rememberedCount = self.rememberedCount + 1
end

function PathController:requestPath(startx, starty, endx, endy)
    _G.channel.request:push({
        sx = startx,
        sy = starty,
        ex = endx,
        ey = endy,
        generation = self.cacheGeneration or 0
    })
end

function PathController:requestPathToMultipleGoals(startx, starty, endNodes)
    _G.channel.request:push({
        sx = startx,
        sy = starty,
        endNodes = endNodes,
        generation = self.cacheGeneration or 0
    })
end

-- Do not use unless you know what you're doing
function PathController:requestPathToMultipleGoalsWithWalkableTargetArea(centerx, centery, endNodes, walkableNodes,
                                                                         onPathFoundCallback)
    if not next(endNodes) then error("trying to pathfind to nothing") end
    local uuid = lume.uuid()
    _G.channel.request:push({
        sx = centerx,
        sy = centery,
        endNodes = endNodes,
        walkableNodes = walkableNodes,
        uuid = uuid,
        generation = self.cacheGeneration or 0
    })
    self.onPathFoundCallbacks[uuid] = onPathFoundCallback
end

function PathController:update()
    local pathdata
    if self.rememberedCount > 1 then
        self.framesPassed = self.framesPassed + 1
    end
    if self.framesPassed > 250 then
        if self.rememberedCount > 1 then
            self:_evictOldest()
        end
        self.framesPassed = 0
    end
    repeat
        pathdata = _G.channel.receive:pop()
        if pathdata then
            pathdata = bitser.loads(pathdata)
            local currentGen = self.cacheGeneration or 0
            local msgGen = pathdata.generation
            if (msgGen ~= nil and msgGen ~= currentGen) or (msgGen == nil and currentGen > 0) then
                if pathdata.uuid then
                    self.onPathFoundCallbacks[pathdata.uuid] = nil
                end
            elseif not pathdata.found then
                if pathdata.uuid then
                    local cb = self.onPathFoundCallbacks[pathdata.uuid]
                    self.onPathFoundCallbacks[pathdata.uuid] = nil
                    if cb then cb(false) end
                else
                    self:_rememberPath(pathdata.sx, pathdata.sy, pathdata.ex, pathdata.ey)
                    self.paths[pathdata.sx][pathdata.sy][pathdata.ex][pathdata.ey] = 1
                end
            else
                if pathdata.uuid then
                    local cb = self.onPathFoundCallbacks[pathdata.uuid]
                    self.onPathFoundCallbacks[pathdata.uuid] = nil
                    if cb then cb(pathdata.nodes) end
                else
                    self:_rememberPath(pathdata.sx, pathdata.sy, pathdata.ex, pathdata.ey)
                    self.paths[pathdata.sx][pathdata.sy][pathdata.ex][pathdata.ey] = pathdata.nodes
                end
            end
        else
            break
        end
    until (not pathdata)
end

function PathController:getPath(startx, starty, endx, endy)
    local t1 = rawget(self.paths, startx)
    local t2 = t1 and rawget(t1, starty)
    local t3 = t2 and rawget(t2, endx)
    local cached = t3 and rawget(t3, endy)
    if cached then
        if cached == 1 then
            return 2
        elseif type(cached) == 'table' then
            self:_rememberPath(startx, starty, endx, endy)
            local copy = {}
            for idx = 1, #cached do
                copy[idx] = cached[idx]
            end
            return copy
        end
    end
    return false
end

return PathController:new()
