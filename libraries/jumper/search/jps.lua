-- Jump Point search algorithm

if (...) then
    local ffi = require 'ffi'
    -- Dependancies
    local _PATH = (...):match('(.+)%.search.jps$')
    local Heuristics = require(_PATH .. '.core.heuristics')
    local Heap = require(_PATH .. '.core.bheap')
    local Grid = require(_PATH .. '.grid')
    -- Internalization
    local sNodex, sNodey
    local max, abs = math.max, math.abs

    local function canStep(grid, fromX, fromY, toX, toY, profile)
        if toX >= _G.MAP_W or toX < 0 or toY >= _G.MAP_H or toY < 0
            or abs(sNodex - toX) > _G.MAP_W or abs(sNodey - toY) > _G.MAP_H then
            return false
        end
        return Grid.canStepNode(grid, grid:getNodeAt(fromX, fromY), grid:getNodeAt(toX, toY), profile)
    end

    local function matchesGoal(node, endNodes, multipleEndNodes)
        local nLayer = node.layer or 0
        if multipleEndNodes then
            for _, nd in ipairs(endNodes) do
                if node._x == nd._x and node._y == nd._y and nLayer == (nd.layer or 0) then
                    return true
                end
            end
            return false
        end
        return node._x == endNodes._x and node._y == endNodes._y and nLayer == (endNodes.layer or 0)
    end

    -- Local helpers, these routines will stay private
    -- As they are internally used by the public interface

    -- Resets properties of nodes expanded during a search
    -- This is a lot faster than resetting all nodes
    -- between consecutive pathfinding requests

    --[[
    Looks for the neighbours of a given node.
    Returns its natural neighbours plus forced neighbours when the given
    node has no parent (generally occurs with the starting node).
    Otherwise, based on the direction of move from the parent, returns
    neighbours while pruning directions which will lead to symmetric paths.

    In case diagonal moves are forbidden, when the given node has no
    parent, we return straight neighbours (up, down, left and right).
    Otherwise, we add left and right node (perpendicular to the direction
    of move) in the neighbours list.
  --]]
    local function findNeighbours(finder, node, clearance)
        local grid = finder._grid
        local profile = finder._profile
        if node.init == true then
            -- Layer, overpass-adjacency, elevation, or access transitions: return all valid
            -- neighbors so JPS never prunes a turn onto/off a gatehouse overpass, stair, or gate.
            if (node.layer or 0) == 1
                or (node._parent.layer or 0) == 1
                or (node.walkingHeight or 0) ~= (node._parent.walkingHeight or 0)
                or (node.accessFlags or 0) ~= (node._parent.accessFlags or 0)
                or grid:hasOverpassNear(node._x, node._y) then
                return grid:getNeighbours(
                    node, finder._walkable, finder._allowDiagonal, finder._tunnel, clearance, profile)
            end
            local neighbours = {}
            local x, y = node._x, node._y
            -- Node have a parent, we will prune some neighbours
            -- Gets the direction of move
            local dx = (x - node._parent._x) / max(abs(x - node._parent._x), 1)
            local dy = (y - node._parent._y) / max(abs(y - node._parent._y), 1)

            -- Diagonal move case
            if dx ~= 0 and dy ~= 0 then
                local walkY, walkX

                -- Natural neighbours
                if canStep(grid, x, y, x, y + dy, profile) then
                    neighbours[#neighbours + 1] = grid:getNodeAt(x, y + dy)
                    walkY = true
                end
                if canStep(grid, x, y, x + dx, y, profile) then
                    neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y)
                    walkX = true
                end
                if (walkX or walkY) and canStep(grid, x, y, x + dx, y + dy, profile) then
                    neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y + dy)
                end

                -- Forced neighbours
                if (not canStep(grid, x, y, x - dx, y, profile)) and walkY and canStep(grid, x, y, x - dx, y + dy, profile) then
                    neighbours[#neighbours + 1] = grid:getNodeAt(x - dx, y + dy)
                end
                if (not canStep(grid, x, y, x, y - dy, profile)) and walkX and canStep(grid, x, y, x + dx, y - dy, profile) then
                    neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y - dy)
                end
            else
                -- Move along Y-axis case
                if dx == 0 then
                    if canStep(grid, x, y, x, y + dy, profile) then
                        neighbours[#neighbours + 1] = grid:getNodeAt(x, y + dy)

                        -- Forced neighbours are left and right ahead along Y
                        if (not canStep(grid, x, y, x + 1, y, profile)) and canStep(grid, x, y, x + 1, y + dy, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x + 1, y + dy)
                        end
                        if (not canStep(grid, x, y, x - 1, y, profile)) and canStep(grid, x, y, x - 1, y + dy, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x - 1, y + dy)
                        end
                    end
                    -- In case diagonal moves are forbidden : Needs to be optimized
                    if not finder._allowDiagonal then
                        if canStep(grid, x, y, x + 1, y, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x + 1, y)
                        end
                        if canStep(grid, x, y, x - 1, y, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x - 1, y)
                        end
                    end
                else
                    -- Move along X-axis case
                    if canStep(grid, x, y, x + dx, y, profile) then
                        neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y)

                        -- Forced neighbours are up and down ahead along X
                        if (not canStep(grid, x, y, x, y + 1, profile)) and canStep(grid, x, y, x + dx, y + 1, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y + 1)
                        end
                        if (not canStep(grid, x, y, x, y - 1, profile)) and canStep(grid, x, y, x + dx, y - 1, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x + dx, y - 1)
                        end
                    end
                    -- : In case diagonal moves are forbidden
                    if not finder._allowDiagonal then
                        if canStep(grid, x, y, x, y + 1, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x, y + 1)
                        end
                        if canStep(grid, x, y, x, y - 1, profile) then
                            neighbours[#neighbours + 1] = grid:getNodeAt(x, y - 1)
                        end
                    end
                end
            end
            return neighbours
        end
        -- Node do not have parent, we return all neighbouring nodes
        return grid:getNeighbours(node, finder._walkable, finder._allowDiagonal, finder._tunnel, clearance, profile)
    end

    --[[
    Searches for a jump point (or a turning point) in a specific direction.
    This is a generic translation of the algorithm 2 in the paper:
      http://users.cecs.anu.edu.au/~dharabor/data/papers/harabor-grastien-aaai11.pdf
    The current expanded node is a jump point if near a forced node

    In case diagonal moves are forbidden, when lateral nodes (perpendicular to
    the direction of moves are walkable, we force them to be turning points in other
    to perform a straight move.
  --]]
    local function jump(finder, node, parent, endNodes, clearance, multipleEndNodes)
        if not node then return end
        local grid = finder._grid
        local profile = finder._profile
        local x, y = node._x, node._y
        if x >= _G.MAP_W or x < 0 or y >= _G.MAP_H or y < 0
            or abs(sNodex - x) > _G.MAP_W or abs(sNodey - y) > _G.MAP_H then
            return
        end
        local dx, dy = x - parent._x, y - parent._y
        -- If the node to be examined cannot be stepped to from parent, return nil
        if not Grid.canStepNode(grid, parent, node, profile) then return end
        -- If the node to be examined is the endNode (matching layer too), return this node
        if matchesGoal(node, endNodes, multipleEndNodes) then return node end
        -- Stop jumping at layer, overpass-adjacency, elevation, or access transitions
        if (node.layer or 0) == 1
            or (parent.layer or 0) == 1
            or (node.walkingHeight or 0) ~= (parent.walkingHeight or 0)
            or (node.accessFlags or 0) ~= (parent.accessFlags or 0)
            or grid:hasOverpassNear(x, y) then
            return node
        end
        -- Diagonal search case
        if dx ~= 0 and dy ~= 0 then
            -- Current node is a jump point if one of his leftside/rightside neighbours ahead is forced
            if (canStep(grid, x, y, x - dx, y + dy, profile) and (not canStep(grid, x, y, x - dx, y, profile))) or
                (canStep(grid, x, y, x + dx, y - dy, profile) and (not canStep(grid, x, y, x, y - dy, profile))) then
                return node
            end
        else
            -- Search along X-axis case
            if dx ~= 0 then
                if finder._allowDiagonal then
                    -- Current node is a jump point if one of his upside/downside neighbours is forced
                    if (canStep(grid, x, y, x + dx, y + 1, profile) and (not canStep(grid, x, y, x, y + 1, profile))) or
                        (canStep(grid, x, y, x + dx, y - 1, profile) and (not canStep(grid, x, y, x, y - 1, profile))) then
                        return node
                    end
                else
                    -- : in case diagonal moves are forbidden
                    if canStep(grid, x, y, x + 1, y, profile) or canStep(grid, x, y, x - 1, y, profile) then return node end
                end
            else
                -- Search along Y-axis case
                -- Current node is a jump point if one of his leftside/rightside neighbours is forced
                if finder._allowDiagonal then
                    if (canStep(grid, x, y, x + 1, y + dy, profile) and (not canStep(grid, x, y, x + 1, y, profile))) or
                        (canStep(grid, x, y, x - 1, y + dy, profile) and (not canStep(grid, x, y, x - 1, y, profile))) then
                        return node
                    end
                else
                    -- : in case diagonal moves are forbidden
                    if canStep(grid, x, y, x, y + 1, profile) or canStep(grid, x, y, x, y - 1, profile) then return node end
                end
            end
        end
        -- Recursive horizontal/vertical search
        if dx ~= 0 and dy ~= 0 then
            if jump(finder, grid:getNodeAt(x + dx, y), node, endNodes, clearance, multipleEndNodes) then return node end
            if jump(finder, grid:getNodeAt(x, y + dy), node, endNodes, clearance, multipleEndNodes) then return node end
        end
        -- Recursive diagonal search
        if finder._allowDiagonal then
            if canStep(grid, x, y, x + dx, y, profile) or canStep(grid, x, y, x, y + dy, profile) then
                return jump(finder, grid:getNodeAt(x + dx, y + dy), node, endNodes, clearance, multipleEndNodes)
            end
        end
    end

    --[[
    Searches for successors of a given node in the direction of each of its neighbours.
    This is a generic translation of the algorithm 1 in the paper:
      http://users.cecs.anu.edu.au/~dharabor/data/papers/harabor-grastien-aaai11.pdf

    Also, we notice that processing neighbours in a reverse order producing a natural
    looking path, as the pathfinder tends to keep heading in the same direction.
    In case a jump point was found, and this node happened to be diagonal to the
    node currently expanded in a straight mode search, we skip this jump point.
  --]]
    local function identifySuccessors(finder, openList, node, endNodes, clearance, toClear, multipleEndNodes)
        -- Gets the valid neighbours of the given node
        -- Looks for a jump point in the direction of each neighbour
        local neighbours = findNeighbours(finder, node, clearance)
        for i = #neighbours, 1, -1 do
            local skip = false
            local neighbour = neighbours[i]
            local jumpNode = jump(finder, neighbour, node, endNodes, clearance, multipleEndNodes)
            -- : in case a diagonal jump point was found in straight mode, skip it.
            if jumpNode and not finder._allowDiagonal then
                if ((jumpNode._x ~= node._x) and (jumpNode._y ~= node._y)) then skip = true end
            end
            -- Performs regular A-star on a set of jump points
            if jumpNode and not skip then
                -- Update the jump node and move it in the closed list if it wasn't there
                if not jumpNode._closed then
                    local extraG = Heuristics.EUCLIDIAN(jumpNode, node)
                    local newG = node._g + extraG
                    if not jumpNode._opened or newG < jumpNode._g then
                        toClear[jumpNode] = true -- Records this node to reset its properties later.
                        jumpNode._g = newG
                        if multipleEndNodes then
                            jumpNode._h = jumpNode._h or
                                (finder._heuristic(jumpNode, endNodes[1]))
                        else
                            jumpNode._h = jumpNode._h or
                                (finder._heuristic(jumpNode, endNodes))
                        end
                        jumpNode._f = jumpNode._g + jumpNode._h
                        jumpNode._parent = node
                        jumpNode.init = true
                        if not jumpNode._opened then
                            openList:push(jumpNode)
                            jumpNode._opened = true
                        else
                            openList:heapify(jumpNode)
                        end
                    end
                end
            end
        end
    end

    -- Calculates a path.
    -- Returns the path from location `<startX, startY>` to location `<endX, endY>`.
    return function(finder, startNode, endNode, clearance, toClear, multipleEndNodes)
        startNode._g, startNode._f, startNode._h = 0, 0, 0
        sNodex = startNode._x
        sNodey = startNode._y
        local openList = Heap()
        openList:push(startNode)
        startNode._opened = true
        toClear[startNode] = true
        local node
        local counter = 0
        while not openList:empty() do
            counter = counter + 1
            -- Pops the lowest F-cost node, moves it in the closed list
            node = openList:pop()
            node._closed = true
            -- If the popped node is the endNode (matching layer too), return it
            if matchesGoal(node, endNode, multipleEndNodes) then
                return node
            end
            -- otherwise, identify successors of the popped node
            identifySuccessors(finder, openList, node, endNode, clearance, toClear, multipleEndNodes)
        end

        -- No path found, return nil
        return nil
    end
end
