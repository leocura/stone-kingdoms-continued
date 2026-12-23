local Worker = require("objects.Units.Worker")
local Object = require("objects.Object")
local indexQuads = _G.indexQuads
local anim = _G.anim

local INV_SQRT2 = 1 / math.sqrt(2)
local DEFAULT_STRAIGHT_SPEED = 2400
local HOE_STRAIGHT_SPEED = 1276.7
local SEED_STRAIGHT_SPEED = 638.4
local SCYTHE_STRAIGHT_SPEED = 1715.26586621

local harvestFx = {
    _G.fx["harvest_01"], _G.fx["harvest_02"], _G.fx["harvest_03"],
    _G.fx["harvest_04"], _G.fx["harvest_05"], _G.fx["harvest_06"]
}

local hoeFx = {
    _G.fx["hoe_01"], _G.fx["hoe_02"], _G.fx["hoe_03"], _G.fx["hoe_04"],
    _G.fx["hoe_05"], _G.fx["hoe_06"], _G.fx["hoe_07"]
}

local DIRECTIONS = {
    { key = "north", suffix = "n", label = "North" },
    { key = "south", suffix = "s", label = "South" },
    { key = "east", suffix = "e", label = "East" },
    { key = "west", suffix = "w", label = "West" },
    { key = "northeast", suffix = "ne", label = "Northeast" },
    { key = "northwest", suffix = "nw", label = "Northwest" },
    { key = "southeast", suffix = "se", label = "Southeast" },
    { key = "southwest", suffix = "sw", label = "Southwest" },
}

local CARDINAL_7 = {
    { key = "north", suffix = "n", label = "North" },
    { key = "west", suffix = "w", label = "West" },
    { key = "south", suffix = "s", label = "South" },
    { key = "northeast", suffix = "ne", label = "Northeast" },
    { key = "northwest", suffix = "nw", label = "Northwest" },
    { key = "southeast", suffix = "se", label = "Southeast" },
    { key = "southwest", suffix = "sw", label = "Southwest" },
}

local WORK_DIR_CHECK_ORDER = {
    { token = "Northeast", dir = "northeast" },
    { token = "Southeast", dir = "southeast" },
    { token = "North", dir = "north" },
    { token = "South", dir = "south" },
    { token = "East", dir = "east" },
}

local WORK_DIR_LABELS = {
    south = "South",
    north = "North",
    east = "East",
    northeast = "Northeast",
    southeast = "Southeast",
}

local HOE_STATE_SET = {
    ["Hoe walking to southern tile"] = true,
    ["Hoe walking to northern tile"] = true,
    ["Hoe walking to eastern tile"] = true,
    ["Hoe walking to southeastern tile"] = true,
    ["Hoe walking to northeastern tile"] = true,
}

local SEED_STATE_SET = {
    ["Seed walking to southern tile"] = true,
    ["Seed walking to northern tile"] = true,
    ["Seed walking to eastern tile"] = true,
    ["Seed walking to southeastern tile"] = true,
    ["Seed walking to northeastern tile"] = true,
}

local SCYTHE_STATE_SET = {
    ["Scythe walking to southern tile"] = true,
    ["Scythe walking to northern tile"] = true,
    ["Scythe walking to eastern tile"] = true,
    ["Scythe walking to southeastern tile"] = true,
    ["Scythe walking to northeastern tile"] = true,
}

local CropFarmerMixin = {}

---Builds the animation frame lookup table (`an`) for a crop farmer class.
---@param opts table `{ cropLabel = "Wheat"|"Hops", cropPrefix = "wheat"|"hops", hasScythe = boolean }`
---@return table an map from animationIdentifier string -> quad array
function CropFarmerMixin.buildAnimations(opts)
    local an = {}
    local cropLabel = opts.cropLabel
    local cropPrefix = opts.cropPrefix

    for _, d in ipairs(DIRECTIONS) do
        local s = d.suffix
        local l = d.label
        an["Walking_Apples_" .. l] = indexQuads("body_farmer_walk_apples_" .. s, 16)
        an["Walking_" .. cropLabel .. "_" .. l] = indexQuads("body_farmer_walk_" .. cropPrefix .. "_" .. s, 16)
        an["Walking_" .. l] = indexQuads("body_farmer_walk_" .. s, 16)
        an["Gather_Walk_Hoe_" .. l] = indexQuads("body_farmer_hoe_" .. s, 8)
        an["Gather_Hoe_" .. l] = indexQuads("body_farmer_hoe_" .. s, 12, 9)
        an["Gather_Hoe_Part2_" .. l] = indexQuads("body_farmer_hoe_" .. s, 16, 13)
        an["Gather_Planting_" .. l] = indexQuads("body_farmer_seed_" .. s, 16)
        if opts.hasScythe then
            an["Gather_Moving_Scythe_1_" .. l] = indexQuads("body_farmer_mow_scythe_" .. s, 6)
            an["Gather_Moving_Scythe_2_" .. l] = indexQuads("body_farmer_mow_scythe_" .. s, 9, 7)
            an["Gather_Moving_Scythe_3_" .. l] = indexQuads("body_farmer_mow_scythe_" .. s, 16, 10)
        end
    end

    for _, d in ipairs(CARDINAL_7) do
        local s = d.suffix
        local l = d.label
        an["Gather_Earthing_" .. l] = indexQuads("body_farmer_earth_" .. s, 8)
        an["Gather_Walk_" .. cropLabel .. "_" .. l] = indexQuads("body_farmer_walk_" .. cropPrefix .. "_" .. s, 16)
        if opts.hasScythe then
            an["Gather_Scythe_" .. l] = indexQuads("body_farmer_mow_scythe_" .. s, 8)
            an["Gather_Walk_Scythe_" .. l] = indexQuads("body_farmer_walk_scythe_" .. s, 16)
        end
    end

    an["Idle"] = indexQuads("body_farmer_idle", 16)
    an["Idle_Loop"] = indexQuads("body_farmer_idle", 16, 12, true)
    return an
end

local function getConfig(self)
    return self.class.static.CROP_FARMER_CONFIG
end

local function roundInt(v)
    return v >= 0 and math.floor(v + 0.5) or math.ceil(v - 0.5)
end

local function setWalkSpeeds(self, straight)
    self.straightWalkSpeed = straight
    self.diagonalWalkSpeed = straight * INV_SQRT2
end

local function detectDirFromAnimId(animId)
    if not animId then
        return nil
    end
    for _, entry in ipairs(WORK_DIR_CHECK_ORDER) do
        if string.find(animId, entry.token, 1, true) then
            return entry.dir
        end
    end
    return nil
end

local function dirToLabel(dir)
    for _, d in ipairs(DIRECTIONS) do
        if d.key == dir then
            return d.label
        end
    end
    return nil
end

function CropFarmerMixin:initCropFarmer(gx, gy, type)
    local cfg = getConfig(self)
    Worker.initialize(self, gx, gy, type)
    self:usePallete(2, "Farmer")
    self.workplace = nil
    self.state = "Find a job"
    self.marked = 0
    self.count = 1
    self.farmlandTiles = {}
    self.offsetY = -10
    self.offsetX = -5
    self.timr = 0
    self.animated = true
    self.animation = anim.newAnimation(cfg.animations["Walking_West"], 10, nil, "Walking_West")
    self[cfg.cropField] = 0
end

function CropFarmerMixin:dirSubUpdate()
    if self.state == "Working" then
        return
    end
    local label = dirToLabel(self.moveDir)
    if not label then
        return
    end
    local cfg = getConfig(self)
    local an = cfg.animations
    local animId
    local carryCount = self[cfg.cropField] or 0
    if self.state == "Going to stockpile" or (self.state == cfg.pickupState and carryCount > 0) then
        animId = "Walking_" .. cfg.cropLabel .. "_" .. label
    elseif self.state == "Going to seed the land" then
        animId = "Walking_Apples_" .. label
    else
        animId = "Walking_" .. label
    end
    self.animation = anim.newAnimation(an[animId], 0.05, nil, animId)
end

function CropFarmerMixin:jobUpdate()
    _G.removeObjectAt(self.lrcx, self.lrcy, self.lrx, self.lry, self)
end

function CropFarmerMixin:anchorWorkPosition()
    if not self.waypointX or not self.waypointY then
        return
    end
    self.fx = self.waypointX * 1000
    self.fy = self.waypointY * 1000
    self.gx = roundInt(self.fx * 0.001)
    self.gy = roundInt(self.fy * 0.001)
end

local function buildDeserializeCallback(self, animId, hasScythe)
    if not animId then
        return nil
    end
    if string.find(animId, "^Gather_Planting_") then
        return function()
            self:seedLandCallback()
        end
    elseif string.find(animId, "^Gather_Walk_Hoe_") then
        return function()
            self:hoeLandCallback(1)
        end
    elseif string.find(animId, "^Gather_Hoe_Part2_") then
        return function()
            self:hoeLandCallback(3)
        end
    elseif string.find(animId, "^Gather_Hoe_") then
        return function()
            self:hoeLandCallback(2)
        end
    elseif hasScythe then
        if string.find(animId, "^Gather_Moving_Scythe_1_") then
            return function()
                self:scytheLandCallback(1)
            end
        elseif string.find(animId, "^Gather_Moving_Scythe_2_") then
            return function()
                self:scytheLandCallback(2)
            end
        elseif string.find(animId, "^Gather_Moving_Scythe_3_") then
            return function()
                self:scytheLandCallback(3)
            end
        end
    end
    return nil
end

function CropFarmerMixin:load(data)
    local cfg = getConfig(self)
    Object.deserialize(self, data)
    Worker.load(self, data)
    local farmlandTiles = {}
    if data.farmlandTiles then
        for _, ftile in ipairs(data.farmlandTiles) do
            if ftile == false then
                farmlandTiles[#farmlandTiles + 1] = ftile
            else
                farmlandTiles[#farmlandTiles + 1] = _G.state:dereferenceObject(ftile)
            end
        end
    end
    self.farmlandTiles = farmlandTiles
    if data.resourceTile then
        self.resourceTile = _G.state:dereferenceObject(data.resourceTile)
    end
    local anData = data.animation
    if anData then
        local animId = anData.animationIdentifier
        local callback = buildDeserializeCallback(self, animId, cfg.hasScythe)
        self.animation = anim.newAnimation(cfg.animations[animId], 1, callback, animId)
        self.animation:deserialize(anData)
    end
    if self.path == 2 then
        self.path = 0
        self:clearPath()
        self:requestPath(self.endx, self.endy)
    end
end

function CropFarmerMixin:serialize()
    local cfg = getConfig(self)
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
    data.state = self.state
    data.count = self.count
    data.offsetX = self.offsetX
    data.offsetY = self.offsetY
    data[cfg.cropField] = self[cfg.cropField]
    local farmlandTilesRaw = {}
    for _, tile in ipairs(self.farmlandTiles) do
        if tile then
            farmlandTilesRaw[#farmlandTilesRaw + 1] = _G.state:serializeObject(tile)
        else
            farmlandTilesRaw[#farmlandTilesRaw + 1] = tile
        end
    end
    if #farmlandTilesRaw > 0 then
        data.farmlandTiles = farmlandTilesRaw
    end
    if self.resourceTile then
        data.resourceTile = _G.state:serializeObject(self.resourceTile)
    end
    return data
end

local function hoeAnimsForDir(dir)
    local label = WORK_DIR_LABELS[dir]
    if not label then
        return nil, nil, nil
    end
    return "Gather_Walk_Hoe_" .. label, "Gather_Hoe_" .. label, "Gather_Hoe_Part2_" .. label
end

function CropFarmerMixin:hoeLandGetAnim()
    local anim1, anim2, anim3
    if self.state == "Working" then
        local dir = self.moveDir
        if dir == nil or dir == "none" then
            dir = detectDirFromAnimId(self.animation and self.animation.animationIdentifier)
        end
        anim1, anim2, anim3 = hoeAnimsForDir(dir)
        if self.moveDir == "northeast"
            and self.currentTile
            and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 2)
        then
            anim2 = "Gather_Hoe_North"
            anim3 = "Gather_Hoe_Part2_North"
        end
    else
        anim1, anim2, anim3 = self:hoeLandPreprocess()
    end
    if not anim1 or not anim2 or not anim3 then
        error("Missing hoe animation for direction: " .. tostring(self.moveDir))
    end
    return anim1, anim2, anim3
end

function CropFarmerMixin:hoeLandPreprocess()
    local anim1, anim2, anim3, skipWalking
    local futureWaypointX, futureWaypointY = self.gx, self.gy
    if self.state == "Going to hoe the land from south" or self.state == "Going to hoe the land from north" then
        skipWalking = true
    end
    if self.state == "Hoe walking to southern tile" or self.state == "Going to hoe the land from north" then
        self.moveDir = "south"
        anim1, anim2, anim3 = hoeAnimsForDir("south")
        futureWaypointY = self.gy + 1
    elseif self.state == "Hoe walking to northern tile" or self.state == "Going to hoe the land from south" then
        self.moveDir = "north"
        anim1, anim2, anim3 = hoeAnimsForDir("north")
        futureWaypointY = self.gy - 1
    elseif self.state == "Hoe walking to eastern tile" or self.state == "Going to hoe the land from east" then
        self.moveDir = "east"
        anim1, anim2, anim3 = hoeAnimsForDir("east")
        futureWaypointX = self.gx + 1
    elseif self.state == "Hoe walking to northeastern tile" then
        self.moveDir = "northeast"
        anim1, anim2, anim3 = hoeAnimsForDir("northeast")
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy - 1
        if self.currentTile and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        elseif self.currentTile and self:isPositionAt(self.currentTile.gx - 2, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        elseif self.currentTile and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 2) then
            anim2 = "Gather_Hoe_North"
            anim3 = "Gather_Hoe_Part2_North"
        end
    elseif self.state == "Hoe walking to southeastern tile" then
        self.moveDir = "southeast"
        anim1, anim2, anim3 = hoeAnimsForDir("southeast")
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy + 1
    end
    return anim1, anim2, anim3, skipWalking, futureWaypointX, futureWaypointY
end

function CropFarmerMixin:hoeLandCallback(state)
    local an = getConfig(self).animations
    local _, anim2, anim3 = self:hoeLandGetAnim()
    local function state3Callback()
        setWalkSpeeds(self, DEFAULT_STRAIGHT_SPEED)
        self:updatePosition()
        self.animation:pause()
        self.workplace:work(self)
        self:clearPath()
    end

    if state == 1 then
        self:anchorWorkPosition()
        self:updatePosition()
        self.moveDir = "none"
        self.animation = anim.newAnimation(an[anim2], 0.1, function()
            _G.playSfx(self, hoeFx)
            self.workplace:updateTiles(self.farmlandTiles)
            self.animation = anim.newAnimation(an[anim3], 0.1, function(animObj)
                state3Callback()
                animObj:pauseAtEnd()
            end, anim3)
        end, anim2)
    elseif state == 2 then
        self.workplace:updateTiles(self.farmlandTiles)
        _G.playSfx(self, hoeFx)
        self.animation = anim.newAnimation(an[anim3], 0.1, function(animObj)
            state3Callback()
            animObj:pauseAtEnd()
        end, anim3)
    elseif state == 3 then
        state3Callback()
    else
        error("Received unknown state for hoe_land: " .. tostring(state))
    end
end

function CropFarmerMixin:hoeLand()
    local an = getConfig(self).animations
    local anim1, anim2, _, skipWalking, futureWaypointX, futureWaypointY = self:hoeLandPreprocess()
    self.state = "Working"
    self.hasMoveDir = true
    self.straightWalkSpeed = 0
    self.animation:resume()
    self.waypointX, self.waypointY = futureWaypointX, futureWaypointY
    if skipWalking then
        self.animation = anim.newAnimation(an[anim2], 0.1, function()
            self:hoeLandCallback(2)
        end, anim2)
    else
        setWalkSpeeds(self, HOE_STRAIGHT_SPEED)
        self:updatePosition()
        self.animation = anim.newAnimation(an[anim1], 0.1, function()
            self:hoeLandCallback(1)
        end, anim1)
    end
end

function CropFarmerMixin:seedLandCallback()
    self:anchorWorkPosition()
    self:updatePosition()
    self.moveDir = "none"
    setWalkSpeeds(self, DEFAULT_STRAIGHT_SPEED)
    self.animation:pause()
    self.workplace:updateTiles(self.farmlandTiles)
    self.workplace:work(self)
    self:clearPath()
end

function CropFarmerMixin:seedLand()
    local an = getConfig(self).animations
    local anim1, skipWalking
    local futureWaypointX, futureWaypointY = self.gx, self.gy
    if self.state == "Going to seed the land from south" or self.state == "Going to seed the land from north" then
        skipWalking = true
    end
    if self.state == "Seed walking to southern tile" or self.state == "Going to seed the land from north" then
        self.moveDir = "south"
        anim1 = "Gather_Planting_South"
        futureWaypointY = self.gy + 1
    elseif self.state == "Seed walking to northern tile" or self.state == "Going to seed the land from south" then
        self.moveDir = "north"
        anim1 = "Gather_Planting_North"
        futureWaypointY = self.gy - 1
    elseif self.state == "Seed walking to eastern tile" or self.state == "Going to seed the land from east" then
        self.moveDir = "east"
        anim1 = "Gather_Planting_East"
        futureWaypointX = self.gx + 1
    elseif self.state == "Seed walking to northeastern tile" then
        self.moveDir = "northeast"
        anim1 = "Gather_Planting_Northeast"
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy - 1
        if self.currentTile and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        elseif self.currentTile and self:isPositionAt(self.currentTile.gx - 2, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        end
    elseif self.state == "Seed walking to southeastern tile" then
        self.moveDir = "southeast"
        anim1 = "Gather_Planting_Southeast"
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy + 1
    end
    self.state = "Working"
    self.hasMoveDir = true
    self.animation:resume()
    self.waypointX, self.waypointY = futureWaypointX, futureWaypointY
    if skipWalking then
        self.workplace:updateTiles(self.farmlandTiles)
        self.workplace:work(self)
        self:clearPath()
    else
        setWalkSpeeds(self, SEED_STRAIGHT_SPEED)
        self.animation = anim.newAnimation(an[anim1], 0.1, function()
            self:seedLandCallback()
        end, anim1)
    end
end

local function scytheAnimsForDir(dir)
    local label = WORK_DIR_LABELS[dir]
    if not label then
        return nil, nil, nil
    end
    return "Gather_Moving_Scythe_1_" .. label,
        "Gather_Moving_Scythe_2_" .. label,
        "Gather_Moving_Scythe_3_" .. label
end

function CropFarmerMixin:scytheLandGetAnim()
    local anim1, anim2, anim3
    if self.state == "Working" then
        local dir = self.moveDir
        if dir == nil or dir == "none" then
            dir = detectDirFromAnimId(self.animation and self.animation.animationIdentifier)
        end
        anim1, anim2, anim3 = scytheAnimsForDir(dir)
        if self.moveDir == "northeast"
            and self.currentTile
            and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 2)
        then
            anim2 = "Gather_Moving_Scythe_2_North"
            anim3 = "Gather_Moving_Scythe_3_North"
        end
    else
        anim1, anim2, anim3 = self:scytheLandPreprocess()
    end
    return anim1, anim2, anim3
end

function CropFarmerMixin:scytheLandPreprocess()
    local anim1, anim2, anim3, skipWalking
    local futureWaypointX, futureWaypointY = self.gx, self.gy
    if self.state == "Going to scythe the land from south" or self.state == "Going to scythe the land from north" then
        skipWalking = true
    end
    if self.state == "Scythe walking to southern tile" or self.state == "Going to scythe the land from north" then
        self.moveDir = "south"
        anim1, anim2, anim3 = scytheAnimsForDir("south")
        futureWaypointY = self.gy + 1
    elseif self.state == "Scythe walking to northern tile" or self.state == "Going to scythe the land from south" then
        self.moveDir = "north"
        anim1, anim2, anim3 = scytheAnimsForDir("north")
        futureWaypointY = self.gy - 1
    elseif self.state == "Scythe walking to eastern tile" or self.state == "Going to scythe the land from east" then
        self.moveDir = "east"
        anim1, anim2, anim3 = scytheAnimsForDir("east")
        futureWaypointX = self.gx + 1
    elseif self.state == "Scythe walking to northeastern tile" then
        self.moveDir = "northeast"
        anim1, anim2, anim3 = scytheAnimsForDir("northeast")
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy - 1
        if self.currentTile and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        elseif self.currentTile and self:isPositionAt(self.currentTile.gx - 2, self.currentTile.gy + 1) then
            skipWalking = true
            futureWaypointX = self.gx
            futureWaypointY = self.gy
        elseif self.currentTile and self:isPositionAt(self.currentTile.gx - 1, self.currentTile.gy + 2) then
            anim2 = "Gather_Moving_Scythe_2_North"
            anim3 = "Gather_Moving_Scythe_3_North"
        end
    elseif self.state == "Scythe walking to southeastern tile" then
        self.moveDir = "southeast"
        anim1, anim2, anim3 = scytheAnimsForDir("southeast")
        futureWaypointX = self.gx + 1
        futureWaypointY = self.gy + 1
    end
    return anim1, anim2, anim3, skipWalking, futureWaypointX, futureWaypointY
end

function CropFarmerMixin:scytheLandCallback(state)
    local an = getConfig(self).animations
    local _, anim2, anim3 = self:scytheLandGetAnim()
    local function state3Callback()
        self.moveDir = "none"
        setWalkSpeeds(self, DEFAULT_STRAIGHT_SPEED)
        self.animation:pauseAtEnd()
        self.workplace:work(self)
        self:clearPath()
    end

    if state == 1 then
        self:anchorWorkPosition()
        self:updatePosition()
        self.moveDir = "none"
        self.animation = anim.newAnimation(an[anim2], 0.1, function()
            self.workplace:updateTiles(self.farmlandTiles)
            _G.playSfx(self, harvestFx)
            self.animation = anim.newAnimation(an[anim3], 0.1, function()
                state3Callback()
            end, anim3)
        end, anim2)
    elseif state == 2 then
        self.workplace:updateTiles(self.farmlandTiles)
        _G.playSfx(self, harvestFx)
        self.animation = anim.newAnimation(an[anim3], 0.1, function()
            state3Callback()
        end, anim3)
    elseif state == 3 then
        state3Callback()
    else
        error("Received unknown state for scythe_land: " .. tostring(state))
    end
end

function CropFarmerMixin:scytheLand()
    local an = getConfig(self).animations
    local anim1, anim2, _, skipWalking, futureWaypointX, futureWaypointY = self:scytheLandPreprocess()
    self.state = "Working"
    self.hasMoveDir = true
    self.straightWalkSpeed = 0
    self.animation:resume()
    self.waypointX, self.waypointY = futureWaypointX, futureWaypointY
    if skipWalking then
        self.animation = anim.newAnimation(an[anim2], 0.1, function()
            self:scytheLandCallback(2)
        end, anim2)
    else
        setWalkSpeeds(self, SCYTHE_STRAIGHT_SPEED)
        self.animation = anim.newAnimation(an[anim1], 0.1, function()
            self:scytheLandCallback(1)
        end, anim1)
    end
end

local function isGoingToWorkState(state, hasScythe)
    if state == "Going to workplace"
        or state == "Going to hoe the land from south"
        or state == "Going to hoe the land from north"
        or state == "Going to seed the land from south"
        or state == "Going to seed the land from north"
    then
        return true
    end
    if hasScythe
        and (state == "Going to scythe the land from north" or state == "Going to scythe the land from south")
    then
        return true
    end
    return false
end

function CropFarmerMixin:update()
    local cfg = getConfig(self)
    local an = cfg.animations
    if self.pathState == "Waiting for path" and self.state ~= "Working" and self.state ~= "Resting" then
        self:pathfind()
    elseif self.state == "Working" and self.moveDir ~= "none" then
        self:move(true)
    elseif cfg.goPickupState and self.state == cfg.goPickupState then
        self.state = cfg.pickupState
        self:clearPath()
        self:requestPath(self.resourceTile.gx, self.resourceTile.gy)
    elseif self.state == "Go to rest" then
        self.animation = anim.newAnimation(an["Idle"], 0.1, "pauseAtEnd", "Idle")
        self.state = "Resting"
    elseif self.state == "Resting" then
        self.workplace:work(self)
    elseif self.state ~= "No path to farm" then
        if self.state == "Find a job" then
            _G.JobController:findJob(self, cfg.jobName)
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
                else
                    self:requestPath(closestNode.gx, closestNode.gy)
                end
                self.moveDir = "none"
            end
        elseif self.state == "Go to workplace" then
            self:requestPath(self.workplace.gx, self.workplace.gy + 4)
            self.state = "Going to workplace"
            self.moveDir = "none"
        elseif self.moveDir == "none" and _G.string.startsWith(self.state, "Going") then
            self:updateDirection()
        end
        if _G.string.startsWith(self.state, "Going") then
            self:move()
        end
        if HOE_STATE_SET[self.state] then
            self:hoeLand()
        elseif SEED_STATE_SET[self.state] then
            self:seedLand()
        elseif cfg.hasScythe and SCYTHE_STATE_SET[self.state] then
            self:scytheLand()
        elseif self:reachedWaypoint() then
            if isGoingToWorkState(self.state, cfg.hasScythe) then
                if self:reachedPathEnd() then
                    if self.state == "Going to hoe the land from south"
                        or self.state == "Going to hoe the land from north"
                    then
                        self:hoeLand()
                    elseif self.state == "Going to seed the land from south"
                        or self.state == "Going to seed the land from north"
                    then
                        self:seedLand()
                    elseif cfg.hasScythe
                        and (self.state == "Going to scythe the land from south"
                            or self.state == "Going to scythe the land from north")
                    then
                        self:scytheLand()
                    else
                        self.workplace:work(self)
                        self:clearPath()
                        self:updatePosition()
                    end
                    return
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == cfg.pickupState then
                if self:reachedPathEnd() then
                    self.resourceTile:takeResource()
                    self[cfg.cropField] = self[cfg.cropField] + 1
                    if self[cfg.cropField] < cfg.carryCapacity then
                        self.workplace:work(self)
                        self:clearPath()
                    else
                        self.state = "Go to stockpile"
                        self:clearPath()
                        return
                    end
                else
                    self:setNextWaypoint()
                end
                self.count = self.count + 1
            elseif self.state == "Going to stockpile" then
                if self:reachedPathEnd() then
                    cfg.onDropOff(self)
                    self.state = "Go to workplace"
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

function CropFarmerMixin:animate()
    self:update()
    Worker.animate(self)
end

return CropFarmerMixin
