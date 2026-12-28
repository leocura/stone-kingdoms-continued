--- The Grid class.
-- Implementation of the `grid` class.
-- The `grid` is a implicit graph which represents the 2D
-- world map layout on which the `pathfinder` object will run.
-- During a search, the `pathfinder` object needs to save some critical values. These values are cached within each `node`
-- object, and the whole set of nodes are tight inside the `grid` object itself.
if (...) then
    -- Dependencies
    local _PATH = (...):gsub('%.grid$', '')
    local ffi = require 'ffi'
    local bit = require 'bit'
    -- Local references
    local Utils = require(_PATH .. '.core.utils')
    local Assert = require(_PATH .. '.core.assert')
    local Node = require(_PATH .. '.core.node')
    local NodeFfi = require(_PATH .. '.core.node_ffi')
    local Factions = require('objects.Enums.Factions')

    -- Local references
    local pairs = pairs
    local assert = assert
    local next = next
    local setmetatable = setmetatable
    local floor = math.floor
    local coroutine = coroutine

    -- Offsets for straights moves
    local straightOffsets = { {
        x = 1,
        y = 0
    } --[[W]], {
        x = -1,
        y = 0
    }, --[[E]] {
        x = 0,
        y = 1
    } --[[S]], {
        x = 0,
        y = -1
    } --[[N]] }

    -- Offsets for diagonal moves
    local diagonalOffsets = { {
        x = -1,
        y = -1
    } --[[NW]], {
        x = 1,
        y = -1
    }, --[[NE]] {
        x = -1,
        y = 1
    } --[[SW]], {
        x = 1,
        y = 1
    } --[[SE]] }

    --- The `Grid` class.<br/>
    -- This class is callable.
    -- Therefore,_ <code>Grid(...)</code> _acts as a shortcut to_ <code>Grid:new(...)</code>.
    -- @type Grid
    local Grid = {}
    Grid.__index = Grid
    Grid.MAX_STEP_HEIGHT = 28

    local abs = math.abs
    local ACCESS_AUTO_GATE_PLAYER = NodeFfi.ACCESS_AUTO_GATE_PLAYER
    local DEFAULT_PROFILE = { faction = Factions.PLAYER, canClimb = true }

    local function isNodePassable(fromNode, toNode, profile)
        if not fromNode or not toNode then
            return false
        end
        local fx, fy = fromNode._x, fromNode._y
        local tx, ty = toNode._x, toNode._y
        if tx >= _G.MAP_W or tx < 0 or ty >= _G.MAP_H or ty < 0 then
            return false
        end
        if fx >= _G.MAP_W or fx < 0 or fy >= _G.MAP_H or fy < 0 then
            return false
        end
        if toNode.walkable ~= 0 then
            return false
        end
        local p = profile or DEFAULT_PROFILE
        local canClimb = p.canClimb ~= false
        local toLayer = toNode.layer or 0
        local hFrom = fromNode.walkingHeight or 0
        local hTo = toNode.walkingHeight or 0
        if not canClimb and (toLayer == 1 or hTo > 0) then
            return false
        end
        if toLayer == 0 and p.faction == Factions.ENEMY
            and bit.band(toNode.accessFlags or 0, ACCESS_AUTO_GATE_PLAYER) ~= 0 then
            return false
        end
        if abs(hFrom - hTo) > Grid.MAX_STEP_HEIGHT then
            return false
        end
        return true
    end

    --- Checks whether a unit with `profile` can step from `fromNode` to `toNode`
    -- across layer 0 (ground/walls) and sparse layer 1 (gatehouse arch overpasses).
    function Grid.canStepNode(grid, fromNode, toNode, profile)
        if not isNodePassable(fromNode, toNode, profile) then
            return false
        end
        local fx, fy = fromNode._x, fromNode._y
        local tx, ty = toNode._x, toNode._y
        local dx = tx - fx
        local dy = ty - fy
        if dx ~= 0 and dy ~= 0 then
            local maxStep = Grid.MAX_STEP_HEIGHT
            local hTo = toNode.walkingHeight or 0
            local function cornerPassable(cx, cy)
                local c0 = grid and grid:getNodeAt(cx, cy)
                if c0 and isNodePassable(fromNode, c0, profile) and abs((c0.walkingHeight or 0) - hTo) <= maxStep then
                    return true
                end
                local c1 = grid and grid.getOverpassNodeAt and grid:getOverpassNodeAt(cx, cy)
                if c1 and isNodePassable(fromNode, c1, profile) and abs((c1.walkingHeight or 0) - hTo) <= maxStep then
                    return true
                end
                return false
            end
            if not cornerPassable(fx + dx, fy) and not cornerPassable(fx, fy + dy) then
                return false
            end
        end
        return true
    end

    --- Checks whether a unit can step from `[fromX, fromY]` to `[toX, toY]`
    -- enforcing map bounds, destination walkability, access flags, climbing eligibility,
    -- and maximum elevation step height.
    function Grid.canStep(nodes, fromX, fromY, toX, toY, profile)
        if toX >= _G.MAP_W or toX < 0 or toY >= _G.MAP_H or toY < 0 then
            return false
        end
        if fromX >= _G.MAP_W or fromX < 0 or fromY >= _G.MAP_H or fromY < 0 then
            return false
        end
        local fromNode = nodes[fromX][fromY]
        local toNode = nodes[toX][toY]
        if not isNodePassable(fromNode, toNode, profile) then
            return false
        end
        local dx = toX - fromX
        local dy = toY - fromY
        if dx ~= 0 and dy ~= 0 then
            local maxStep = Grid.MAX_STEP_HEIGHT
            local hTo = toNode.walkingHeight or 0
            local c1 = nodes[fromX + dx][fromY]
            local c2 = nodes[fromX][fromY + dy]
            local c1Passable = isNodePassable(fromNode, c1, profile) and abs((c1.walkingHeight or 0) - hTo) <= maxStep
            local c2Passable = isNodePassable(fromNode, c2, profile) and abs((c2.walkingHeight or 0) - hTo) <= maxStep
            if not c1Passable and not c2Passable then
                return false
            end
        end
        return true
    end

    -- Specialized grids
    local PreProcessGrid = setmetatable({}, Grid)
    local PostProcessGrid = setmetatable({}, Grid)
    PreProcessGrid.__index = PreProcessGrid
    PostProcessGrid.__index = PostProcessGrid
    PreProcessGrid.__call = function(self, x, y)
        return self:getNodeAt(x, y)
    end
    PostProcessGrid.__call = function(self, x, y, create)
        if create then
            return self:getNodeAt(x, y)
        end
        return self._nodes[y] and self._nodes[y][x]
    end

    --- Inits a new `grid`
    -- @class function
    -- @tparam table|string map A collision map - (2D array) with consecutive indices (starting at 0 or 1)
    -- or a `string` with line-break chars (<code>\n</code> or <code>\r</code>) as row delimiters.
    -- @tparam[opt] bool cacheNodeAtRuntime When __true__, returns an empty `grid` instance, so that
    -- later on, indexing a non-cached `node` will cause it to be created and cache within the `grid` on purpose (i.e, when needed).
    -- This is a __memory-safe__ option, in case your dealing with some tight memory constraints.
    -- Defaults to __false__ when omitted.
    -- @treturn grid a new `grid` instance
    -- @usage
    -- -- A simple 3x3 grid
    -- local myGrid = Grid:new({{0,0,0},{0,0,0},{0,0,0}})
    --
    -- -- A memory-safe 3x3 grid
    -- myGrid = Grid('000\n000\n000', true)
    function Grid:new(map, cacheNodeAtRuntime)
        if type(map) == 'string' then
            assert(Assert.isStrMap(map), 'Wrong argument #1. Not a valid string map')
            map = Utils.strToMap(map)
        end
        -- assert(Assert.isMap(map),('Bad argument #1. Not a valid map'))
        assert(Assert.isBool(cacheNodeAtRuntime) or Assert.isNil(cacheNodeAtRuntime),
            ('Bad argument #2. Expected \'boolean\', got %s.'):format(type(cacheNodeAtRuntime)))
        if cacheNodeAtRuntime then
            return PostProcessGrid:new(map, walkable)
        end
        return PreProcessGrid:new(map, walkable)
    end

    --- Checks if `node` at [x,y] is __walkable__.
    -- Will check if `node` at location [x,y] both *exists* on the collision map and *is walkable*
    -- @class function
    -- @tparam int x the x-location of the node
    -- @tparam int y the y-location of the node
    -- @tparam[opt] string|int|func walkable the value for walkable locations in the collision map array (see @{Grid:new}).
    -- Defaults to __false__ when omitted.
    -- If this parameter is a function, it should be prototyped as __f(value)__ and return a `boolean`:
    -- __true__ when value matches a __walkable__ `node`, __false__ otherwise. If this parameter is not given
    -- while location [x,y] __is valid__, this actual function returns __true__.
    -- @tparam[optchain] int clearance the amount of clearance needed. Defaults to 1 (normal clearance) when not given.
    -- @treturn bool __true__ if `node` exists and is __walkable__, __false__ otherwise
    -- @usage
    -- -- Always true
    -- print(myGrid:isWalkableAt(2,3))
    --
    -- -- True if node at [2,3] collision map value is 0
    -- print(myGrid:isWalkableAt(2,3,0))
    --
    -- -- True if node at [2,3] collision map value is 0 and has a clearance higher or equal to 2
    -- print(myGrid:isWalkableAt(2,3,0,2))
    --

    function Grid:isWalkableAt(x, y, walkable, clearance)
        -- TODO: MAP COORDS kaylemaster
        if x >= _G.MAP_W or x < 0 or y >= _G.MAP_H or y < 0 then
            return false
        end -- print("Not walkable"..x.."|"..y)
        -- print("Walkable"..x.."|"..y.." :".. self._nodes[x][y].walkable)
        return (self._nodes[x][y].walkable == 0)
    end

    --- Returns the `grid` width.
    -- @class function
    -- @treturn int the `grid` width
    -- @usage print(myGrid:getWidth())
    function Grid:getWidth()
        return self._width
    end

    --- Returns the `grid` height.
    -- @class function
    -- @treturn int the `grid` height
    -- @usage print(myGrid:getHeight())
    function Grid:getHeight()
        return self._height
    end

    --- Returns the collision map.
    -- @class function
    -- @treturn map the collision map (see @{Grid:new})
    -- @usage local map = myGrid:getMap()
    function Grid:getMap()
        return self._map
    end

    --- Returns the set of nodes.
    -- @class function
    -- @treturn {{node,...},...} an array of nodes
    -- @usage local nodes = myGrid:getNodes()
    function Grid:getNodes()
        return self._nodes
    end

    --- Returns the `grid` bounds. Returned values corresponds to the upper-left
    -- and lower-right coordinates (in tile units) of the actual `grid` instance.
    -- @class function
    -- @treturn int the upper-left corner x-coordinate
    -- @treturn int the upper-left corner y-coordinate
    -- @treturn int the lower-right corner x-coordinate
    -- @treturn int the lower-right corner y-coordinate
    -- @usage local left_x, left_y, right_x, right_y = myGrid:getBounds()
    function Grid:getBounds()
        return self._min_x, self._min_y, self._max_x, self._max_y
    end

    --- Returns neighbours. The returned value is an array of __walkable__ nodes neighbouring a given `node`.
    -- @class function
    -- @tparam node node a given `node`
    -- @tparam[opt] string|int|func walkable the value for walkable locations in the collision map array (see @{Grid:new}).
    -- Defaults to __false__ when omitted.
    -- @tparam[optchain] bool allowDiagonal when __true__, allows adjacent nodes are included (8-neighbours).
    -- Defaults to __false__ when omitted.
    -- @tparam[optchain] bool tunnel When __true__, allows the `pathfinder` to tunnel through walls when heading diagonally.
    -- @tparam[optchain] int clearance When given, will prune for the neighbours set all nodes having a clearance value lower than the passed-in value
    -- Defaults to __false__ when omitted.
    -- @treturn {node,...} an array of nodes neighbouring a given node
    -- @usage
    -- local aNode = myGrid:getNodeAt(5,6)
    -- local neighbours = myGrid:getNeighbours(aNode, 0, true)
    function Grid:setOverpassHeight(x, y, h)
        if x < 0 or x >= _G.MAP_W or y < 0 or y >= _G.MAP_H then
            return
        end
        self._overpassNodes = self._overpassNodes or {}
        self._overpassBuffers = self._overpassBuffers or {}
        self._overpassCount = self._overpassCount or 0
        local height = h or 0
        local col = self._overpassNodes[x]
        local existing = col and col[y]
        if height > 0 then
            if existing then
                existing.walkable = 0
                existing.walkingHeight = height
                existing.layer = 1
            else
                local box = ffi.new("node[1]")
                local n = box[0]
                n._x = x
                n._y = y
                n._h = 0
                n._g = 0
                n._f = 0
                n.walkable = 0
                n.walkingHeight = height
                n.accessFlags = 0
                n.layer = 1
                n._opened = false
                n._closed = false
                n.init = false
                n._parent = nil
                if not col then
                    col = {}
                    self._overpassNodes[x] = col
                    self._overpassBuffers[x] = {}
                end
                self._overpassBuffers[x][y] = box
                col[y] = n
                self._overpassCount = self._overpassCount + 1
            end
        elseif existing then
            col[y] = nil
            if self._overpassBuffers[x] then
                self._overpassBuffers[x][y] = nil
            end
            if next(col) == nil then
                self._overpassNodes[x] = nil
                self._overpassBuffers[x] = nil
            end
            self._overpassCount = math.max(0, self._overpassCount - 1)
        end
    end

    function Grid:getOverpassNodeAt(x, y)
        if (self._overpassCount or 0) == 0 then
            return nil
        end
        local col = self._overpassNodes and self._overpassNodes[x]
        return col and col[y] or nil
    end

    function Grid:hasOverpassAt(x, y)
        return self:getOverpassNodeAt(x, y) ~= nil
    end

    function Grid:hasOverpassNear(x, y)
        if (self._overpassCount or 0) == 0 then
            return false
        end
        local map = self._overpassNodes
        for dx = -1, 1 do
            local col = map[x + dx]
            if col then
                for dy = -1, 1 do
                    if col[y + dy] ~= nil then
                        return true
                    end
                end
            end
        end
        return false
    end

    function Grid:getNodeAtLayer(x, y, layer)
        if x < 0 or x >= _G.MAP_W or y < 0 or y >= _G.MAP_H then
            return false
        end
        if layer == 1 then
            return self:getOverpassNodeAt(x, y) or false
        end
        return self:getNodeAt(x, y)
    end

    function Grid:setTileAccess(x, y, flags)
        if x < 0 or x >= _G.MAP_W or y < 0 or y >= _G.MAP_H then
            return
        end
        local node = self:getNodeAt(x, y)
        if node then
            node.accessFlags = flags or 0
        end
    end

    function Grid:getNeighbours(node, walkable, allowDiagonal, tunnel, clearance, profile)
        local neighbours = {}
        local x, y = node._x, node._y
        local hasOverpass = (self._overpassCount or 0) > 0
        for i = 1, #straightOffsets do
            local nx, ny = x + straightOffsets[i].x, y + straightOffsets[i].y
            local cand0 = self:getNodeAt(nx, ny)
            if cand0 and Grid.canStepNode(self, node, cand0, profile) then
                neighbours[#neighbours + 1] = cand0
            end
            if hasOverpass then
                local cand1 = self:getOverpassNodeAt(nx, ny)
                if cand1 and Grid.canStepNode(self, node, cand1, profile) then
                    neighbours[#neighbours + 1] = cand1
                end
            end
        end
        if allowDiagonal ~= false then
            for i = 1, #diagonalOffsets do
                local nx, ny = x + diagonalOffsets[i].x, y + diagonalOffsets[i].y
                local cand0 = self:getNodeAt(nx, ny)
                if cand0 and Grid.canStepNode(self, node, cand0, profile) then
                    neighbours[#neighbours + 1] = cand0
                end
                if hasOverpass then
                    local cand1 = self:getOverpassNodeAt(nx, ny)
                    if cand1 and Grid.canStepNode(self, node, cand1, profile) then
                        neighbours[#neighbours + 1] = cand1
                    end
                end
            end
        end
        return neighbours
    end

    --- Grid iterator. Iterates on every single node
    -- in the `grid`. Passing __lx, ly, ex, ey__ arguments will iterate
    -- only on nodes inside the bounding-rectangle delimited by those given coordinates.
    -- @class function
    -- @tparam[opt] int lx the leftmost x-coordinate of the rectangle. Default to the `grid` leftmost x-coordinate (see @{Grid:getBounds}).
    -- @tparam[optchain] int ly the topmost y-coordinate of the rectangle. Default to the `grid` topmost y-coordinate (see @{Grid:getBounds}).
    -- @tparam[optchain] int ex the rightmost x-coordinate of the rectangle. Default to the `grid` rightmost x-coordinate (see @{Grid:getBounds}).
    -- @tparam[optchain] int ey the bottom-most y-coordinate of the rectangle. Default to the `grid` bottom-most y-coordinate (see @{Grid:getBounds}).
    -- @treturn node a `node` on the collision map, upon each iteration step
    -- @treturn int the iteration count
    -- @usage
    -- for node, count in myGrid:iter() do
    --   print(node:getX(), node:getY(), count)
    -- end
    function Grid:iter(lx, ly, ex, ey)
        local min_x = lx or self._min_x
        local min_y = ly or self._min_y
        local max_x = ex or self._max_x
        local max_y = ey or self._max_y

        local x, y
        y = min_y
        return function()
            x = not x and min_x or x + 1
            if x > max_x then
                x = min_x
                y = y + 1
            end
            if y > max_y then
                y = nil
            end
            return self._nodes[y] and self._nodes[y][x] or self:getNodeAt(x, y)
        end
    end

    --- Grid iterator. Iterates on each node along the outline (border) of a squared area
    -- centered on the given node.
    -- @tparam node node a given `node`
    -- @tparam[opt] int radius the area radius (half-length). Defaults to __1__ when not given.
    -- @treturn node a `node` at each iteration step
    -- @usage
    -- for node in myGrid:around(node, 2) do
    --   ...
    -- end
    function Grid:around(node, radius)
        local x, y = node._x, node._y
        radius = radius or 1
        local _around = Utils.around()
        local _nodes = {}
        repeat
            local state, x, y = coroutine.resume(_around, x, y, radius)
            local nodeAt = state and self:getNodeAt(x, y)
            if nodeAt then
                _nodes[#_nodes + 1] = nodeAt
            end
        until (not state)
        local _i = 0
        return function()
            _i = _i + 1
            return _nodes[_i]
        end
    end

    --- Each transformation. Calls the given function on each `node` in the `grid`,
    -- passing the `node` as the first argument to function __f__.
    -- @class function
    -- @tparam func f a function prototyped as __f(node,...)__
    -- @tparam[opt] vararg ... args to be passed to function __f__
    -- @treturn grid self (the calling `grid` itself, can be chained)
    -- @usage
    -- local function printNode(node)
    --   print(node:getX(), node:getY())
    -- end
    -- myGrid:each(printNode)
    function Grid:each(f, ...)
        for node in self:iter() do
            f(node, ...)
        end
        return self
    end

    --- Each (in range) transformation. Calls a function on each `node` in the range of a rectangle of cells,
    -- passing the `node` as the first argument to function __f__.
    -- @class function
    -- @tparam int lx the leftmost x-coordinate coordinate of the rectangle
    -- @tparam int ly the topmost y-coordinate of the rectangle
    -- @tparam int ex the rightmost x-coordinate of the rectangle
    -- @tparam int ey the bottom-most y-coordinate of the rectangle
    -- @tparam func f a function prototyped as __f(node,...)__
    -- @tparam[opt] vararg ... args to be passed to function __f__
    -- @treturn grid self (the calling `grid` itself, can be chained)
    -- @usage
    -- local function printNode(node)
    --   print(node:getX(), node:getY())
    -- end
    -- myGrid:eachRange(1,1,8,8,printNode)
    function Grid:eachRange(lx, ly, ex, ey, f, ...)
        for node in self:iter(lx, ly, ex, ey) do
            f(node, ...)
        end
        return self
    end

    --- Map transformation.
    -- Calls function __f(node,...)__ on each `node` in a given range, passing the `node` as the first arg to function __f__ and replaces
    -- it with the returned value. Therefore, the function should return a `node`.
    -- @class function
    -- @tparam func f a function prototyped as __f(node,...)__
    -- @tparam[opt] vararg ... args to be passed to function __f__
    -- @treturn grid self (the calling `grid` itself, can be chained)
    -- @usage
    -- local function nothing(node)
    --   return node
    -- end
    -- myGrid:imap(nothing)
    function Grid:imap(f, ...)
        for node in self:iter() do
            node = f(node, ...)
        end
        return self
    end

    --- Map in range transformation.
    -- Calls function __f(node,...)__ on each `node` in a rectangle range, passing the `node` as the first argument to the function and replaces
    -- it with the returned value. Therefore, the function should return a `node`.
    -- @class function
    -- @tparam int lx the leftmost x-coordinate coordinate of the rectangle
    -- @tparam int ly the topmost y-coordinate of the rectangle
    -- @tparam int ex the rightmost x-coordinate of the rectangle
    -- @tparam int ey the bottom-most y-coordinate of the rectangle
    -- @tparam func f a function prototyped as __f(node,...)__
    -- @tparam[opt] vararg ... args to be passed to function __f__
    -- @treturn grid self (the calling `grid` itself, can be chained)
    -- @usage
    -- local function nothing(node)
    --   return node
    -- end
    -- myGrid:imap(1,1,6,6,nothing)
    function Grid:imapRange(lx, ly, ex, ey, f, ...)
        for node in self:iter(lx, ly, ex, ey) do
            node = f(node, ...)
        end
        return self
    end

    -- Specialized grids
    -- Inits a preprocessed grid
    function PreProcessGrid:new(map)
        local newGrid = {}
        newGrid._map = map
        newGrid._nodes, newGrid._min_x, newGrid._max_x, newGrid._min_y, newGrid._max_y =
            Utils.arrayToNodes(newGrid._map)
        newGrid._width = (newGrid._max_x - newGrid._min_x) + 1
        newGrid._height = (newGrid._max_y - newGrid._min_y) + 1
        newGrid._isAnnotated = {}
        newGrid._overpassNodes = {}
        newGrid._overpassBuffers = {}
        newGrid._overpassCount = 0
        return setmetatable(newGrid, PreProcessGrid)
    end

    -- Inits a postprocessed grid
    function PostProcessGrid:new(map)
        local newGrid = {}
        newGrid._map = map
        newGrid._nodes = {}
        newGrid._min_x, newGrid._max_x, newGrid._min_y, newGrid._max_y = Utils.getArrayBounds(newGrid._map)
        newGrid._width = (newGrid._max_x - newGrid._min_x) + 1
        newGrid._height = (newGrid._max_y - newGrid._min_y) + 1
        newGrid._isAnnotated = {}
        newGrid._overpassNodes = {}
        newGrid._overpassBuffers = {}
        newGrid._overpassCount = 0
        return setmetatable(newGrid, PostProcessGrid)
    end

    --- Returns the `node` at location [x,y].
    -- @class function
    -- @name Grid:getNodeAt
    -- @tparam int x the x-coordinate coordinate
    -- @tparam int y the y-coordinate coordinate
    -- @treturn node a `node`
    -- @usage local aNode = myGrid:getNodeAt(2,2)

    -- Gets the node at location <x,y> on a preprocessed grid
    function PreProcessGrid:getNodeAt(x, y)
        -- TODO: Map fix kaylemaster
        if (x < _G.MAP_W and x >= 0) and y < _G.MAP_H and y >= 0 then
            return self._nodes[x][y]
        else
            return false
        end
        -- return self._nodes[y] and self._nodes[y][x] or nil
    end

    -- Gets the node at location <x,y> on a postprocessed grid
    function PostProcessGrid:getNodeAt(x, y)
        if not x or not y then
            return
        end
        if Utils.outOfRange(x, self._min_x, self._max_x) then
            return
        end
        if Utils.outOfRange(y, self._min_y, self._max_y) then
            return
        end
        if not self._nodes[y] then
            self._nodes[y] = {}
        end
        if not self._nodes[y][x] then
            self._nodes[y][x] = Node:new(x, y)
        end
        return self._nodes[y][x]
    end

    return setmetatable(Grid, {
        __call = function(self, ...)
            return self:new(...)
        end
    })
end
