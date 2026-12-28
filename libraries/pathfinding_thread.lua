local id, mapWidth = ...
local ffi = require('ffi')

local mapHeight = mapWidth
_G.MAP_W, _G.MAP_H = mapWidth, mapHeight

require("love.timer")
require("libraries.jumper.core.node_ffi")
_G.collisionMap = ffi.new("unsigned char[" .. mapWidth .. "][" .. mapWidth .. "]", {})
local Grid = require("libraries.jumper.grid")             -- The grid class
local Pathfinder = require("libraries.jumper.pathfinder") -- The pathfinder class
local bitser = require("libraries.bitser")
local grid = Grid(_G.collisionMap)
local finder = Pathfinder(grid, 'JPS', 0)
local channel = {}
channel.request = love.thread.getChannel("request")
channel.receive = love.thread.getChannel("receive")
channel.mapUpdate = love.thread.getChannel("mapUpdate" .. id)
channel.ready = love.thread.getChannel("pathfindingReady" .. id)

local backupMapUpdates = {}
local backupMapByKey = {}

local function inBounds(x, y)
    return type(x) == "number" and type(y) == "number"
        and x >= 0 and x < mapWidth and y >= 0 and y < mapHeight
end

local function applyMapUpdate(msg)
    if not msg or msg == "final" then return end
    if msg[1] == "height" then
        if inBounds(msg[2], msg[3]) then
            _G.nodes[msg[2]][msg[3]].walkingHeight = msg[4]
        end
    elseif msg[1] == "overpass" then
        if inBounds(msg[2], msg[3]) then
            grid:setOverpassHeight(msg[2], msg[3], msg[4])
        end
    elseif msg[1] == "access" then
        if inBounds(msg[2], msg[3]) then
            grid:setTileAccess(msg[2], msg[3], msg[4])
        end
    else
        local x, y, walkable = msg[1], msg[2], msg[3]
        if inBounds(x, y) then
            local key = x .. ":" .. y
            local backupEntry = backupMapByKey[key]
            if backupEntry then
                backupEntry[3] = walkable
            else
                _G.nodes[x][y].walkable = walkable
            end
        end
    end
end

local function isLayerNodeWalkable(x, y, layer)
    if layer == 1 then
        local on = grid:getOverpassNodeAt(x, y)
        return on ~= nil and on.walkable == 0
    end
    return _G.nodes[x][y].walkable == 0
end

local DEFAULT_PROFILE_KEY = "1:1:0:0"

local function makeProfileKey(profile)
    if not profile then
        return DEFAULT_PROFILE_KEY
    end
    local faction = profile.faction
    if faction == nil then
        faction = 1
    end
    local climb = (profile.canClimb == false) and 0 or 1
    local startLayer = profile.startLayer or 0
    local endLayer = profile.endLayer or 0
    return tostring(faction) .. ":" .. tostring(climb) .. ":" .. tostring(startLayer) .. ":" .. tostring(endLayer)
end

local function serializeNode(node)
    if node.layer == 1 then
        return { node._x, node._y, 1 }
    end
    return { node._x, node._y }
end

local mapUpdate
while true do
    mapUpdate = channel.mapUpdate:demand()
    if mapUpdate == "final" then
        break
    end
    if mapUpdate then
        applyMapUpdate(mapUpdate)
    end
end
channel.ready:push(true)

while true do
    local pathRequest = channel.request:demand(0.5)
    repeat
        mapUpdate = channel.mapUpdate:pop()
        if mapUpdate then
            applyMapUpdate(mapUpdate)
        else
            break
        end
    until (not mapUpdate)
    if pathRequest then
        if pathRequest.stop then
            -- Free the memory from the pathfinding nodes safely (idempotent)
            if _G.nodes ~= nil then
                for i = 0, mapWidth - 1 do
                    if _G.nodes[i] ~= nil then
                        ffi.C.free(_G.nodes[i])
                        _G.nodes[i] = nil
                    end
                end
                ffi.C.free(_G.nodes)
                _G.nodes = nil
            end
            break
        end
        -- Get all map updates before starting pathfinding
        local profile = pathRequest.profile
        if pathRequest.endNodes and #pathRequest.endNodes == 1 then
            -- Only one valid end node, use regular search
            local onlyGoal = pathRequest.endNodes[1]
            pathRequest.ex = onlyGoal.x
            pathRequest.ey = onlyGoal.y
            if onlyGoal.layer ~= nil then
                profile = {
                    faction = profile and profile.faction,
                    canClimb = profile and profile.canClimb,
                    startLayer = profile and profile.startLayer or 0,
                    endLayer = onlyGoal.layer,
                }
                pathRequest.profile = profile
                pathRequest.profileKey = makeProfileKey(profile)
            end
            pathRequest.endNodes = nil
        end
        local startLayer = (profile and profile.startLayer) or 0
        local endLayer = (profile and profile.endLayer) or 0
        if pathRequest.walkableNodes then
            -- Temporarily set these nodes to walkable
            -- remember them so we can revert this
            for _, v in ipairs(pathRequest.walkableNodes) do
                if inBounds(v[1], v[2]) then
                    local key = v[1] .. ":" .. v[2]
                    if not backupMapByKey[key] then
                        local entry = { v[1], v[2], _G.nodes[v[1]][v[2]].walkable }
                        backupMapUpdates[#backupMapUpdates + 1] = entry
                        backupMapByKey[key] = entry
                    end
                    _G.nodes[v[1]][v[2]].walkable = 0
                end
            end
        end
        if pathRequest.endNodes then
            local validEndNodes = {}
            for _, en in ipairs(pathRequest.endNodes) do
                if en and inBounds(en.x, en.y) then
                    validEndNodes[#validEndNodes + 1] = en
                end
            end
            local path
            if inBounds(pathRequest.sx, pathRequest.sy) and #validEndNodes > 0 then
                path = finder:getPath(pathRequest.sx, pathRequest.sy, validEndNodes, nil, nil, true, profile)
            end
            if path and pathRequest.walkableNodes and path.fill then
                path = path:fill()
            end
            local pathToSend = {}
            pathToSend.sx = pathRequest.sx
            pathToSend.sy = pathRequest.sy
            pathToSend.found = false
            pathToSend.generation = pathRequest.generation
            if pathRequest.profileKey then
                pathToSend.profileKey = pathRequest.profileKey
            end
            if pathRequest.uuid then
                pathToSend.uuid = pathRequest.uuid
            end
            pathToSend.nodes = {}
            local offsetCount = 0
            local exitedLocalBuilding = false
            if path then
                pathToSend.found = true
                for node, count in path:nodes() do
                    if not exitedLocalBuilding and pathRequest.walkableNodes then
                        local isInside = false
                        for _, wn in ipairs(pathRequest.walkableNodes) do
                            if node._x == wn[1] and node._y == wn[2] then
                                isInside = true
                            end
                        end
                        if not isInside then
                            exitedLocalBuilding = true
                            pathToSend.nodes[count - offsetCount] = serializeNode(node)
                        else
                            offsetCount = offsetCount + 1
                        end
                    else
                        pathToSend.nodes[count - offsetCount] = serializeNode(node)
                    end
                end
            end
            pathToSend.ex = pathRequest.endNodes[1].x
            pathToSend.ey = pathRequest.endNodes[1].y

            channel.receive:push(bitser.dumps(pathToSend))
        else -- single goal pathfinding request
            if not inBounds(pathRequest.sx, pathRequest.sy) or not inBounds(pathRequest.ex, pathRequest.ey) then
                local noPathFound = {
                    sx = pathRequest.sx,
                    sy = pathRequest.sy,
                    ex = pathRequest.ex,
                    ey = pathRequest.ey,
                    found = false,
                    generation = pathRequest.generation,
                }
                if pathRequest.profileKey then
                    noPathFound.profileKey = pathRequest.profileKey
                end
                if pathRequest.uuid then
                    noPathFound.uuid = pathRequest.uuid
                end
                channel.receive:push(bitser.dumps(noPathFound))
                goto continue
            end
            -- Check if start or end node is walkable on its requested layer
            local startUnwalkable = not isLayerNodeWalkable(pathRequest.sx, pathRequest.sy, startLayer)
            local endUnwalkable = not isLayerNodeWalkable(pathRequest.ex, pathRequest.ey, endLayer)
            if startUnwalkable or endUnwalkable then
                -- it's not walkable, we're probably missing updates from the main thread!
                love.timer.sleep(0.005)
                -- fetch all updates
                repeat
                    mapUpdate = channel.mapUpdate:pop()
                    if mapUpdate then
                        applyMapUpdate(mapUpdate)
                    else
                        break
                    end
                until (not mapUpdate)
                -- check again
                startUnwalkable = not isLayerNodeWalkable(pathRequest.sx, pathRequest.sy, startLayer)
                endUnwalkable = not isLayerNodeWalkable(pathRequest.ex, pathRequest.ey, endLayer)
                if startUnwalkable or endUnwalkable then
                    -- still unwalkable, don't bother pathfinding
                    local noPathFound = {}
                    noPathFound.sx = pathRequest.sx
                    noPathFound.sy = pathRequest.sy
                    noPathFound.ex = pathRequest.ex
                    noPathFound.ey = pathRequest.ey
                    if pathRequest.profileKey then
                        noPathFound.profileKey = pathRequest.profileKey
                    end
                    if pathRequest.uuid then
                        noPathFound.uuid = pathRequest.uuid
                    end
                    noPathFound.found = false
                    noPathFound.generation = pathRequest.generation
                    channel.receive:push(bitser.dumps(noPathFound))
                    goto continue
                end
            end
            local path = finder:getPath(pathRequest.sx, pathRequest.sy, pathRequest.ex, pathRequest.ey, nil, false, profile)
            if path and pathRequest.walkableNodes and path.fill then
                path = path:fill()
            end
            local pathToSend = {}
            pathToSend.sx = pathRequest.sx
            pathToSend.sy = pathRequest.sy
            pathToSend.ex = pathRequest.ex
            pathToSend.ey = pathRequest.ey
            if pathRequest.profileKey then
                pathToSend.profileKey = pathRequest.profileKey
            end
            if pathRequest.uuid then
                pathToSend.uuid = pathRequest.uuid
            end
            pathToSend.generation = pathRequest.generation
            pathToSend.nodes = {}
            local offsetCount = 0
            local exitedLocalBuilding = false
            if path then
                pathToSend.found = true
                for node, count in path:nodes() do
                    if not exitedLocalBuilding and pathRequest.walkableNodes then
                        local isInside = false
                        for _, wn in ipairs(pathRequest.walkableNodes) do
                            if node._x == wn[1] and node._y == wn[2] then
                                isInside = true
                            end
                        end
                        if not isInside then
                            exitedLocalBuilding = true
                            pathToSend.nodes[count - offsetCount] = serializeNode(node)
                        else
                            offsetCount = offsetCount + 1
                        end
                    else
                        pathToSend.nodes[count - offsetCount] = serializeNode(node)
                    end
                end
            end

            channel.receive:push(bitser.dumps(pathToSend))
            ::continue::
        end

        -- revert overriden walkable tiles back to normal
        if next(backupMapUpdates) then
            for _, v in ipairs(backupMapUpdates) do
                if inBounds(v[1], v[2]) then
                    _G.nodes[v[1]][v[2]].walkable = v[3]
                end
            end
            backupMapUpdates = {}
            backupMapByKey = {}
        end
    end
end
