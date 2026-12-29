-- WaveDirectorSystem & DiplomacySystem: rival AI Lord profiles, diplomacy/truces,
-- scripted campaign waves, endless freebuild escalating raids, breach alerts, and
-- combined-arms siege target orchestration over pure 100% FFI ECS entities.
-- Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Lords = require("src.data.lords")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Kinematics = require("src.sim.kinematics")
local Fortifications = require("src.sim.fortifications")
local SiegeUnits = require("src.sim.siege_units")
local Construction = require("src.sim.construction")
local PathPoolMod = require("src.sim.path_pool")

local band, bxor, lshift, rshift = bit.band, bit.bxor, bit.lshift, bit.rshift
local floor, min, max, abs = math.floor, math.min, math.max, math.abs

local ACCESS_AUTO_GATE_ENEMY = FfiDefs.ACCESS_AUTO_GATE_ENEMY
local JOB_FLAG_HAS_LADDER = FfiDefs.JOB_FLAG_HAS_LADDER
local FORT_FLAG_CLIMB_BRIDGE = FfiDefs.FORT_FLAG_CLIMB_BRIDGE
local NULL_HANDLE = PathPoolMod.NULL_HANDLE

local SIM_HZ = 30

local SiegeAI = {}
SiegeAI.__index = SiegeAI

SiegeAI.TELEGRAPH_LEAD_TICKS = SIM_HZ * 15      -- 15s telegraph banner before wave arrival
SiegeAI.ENDLESS_FIRST_WAVE_TICKS = SIM_HZ * 90  -- 90s before first freebuild raid
SiegeAI.ENDLESS_INTERVAL_TICKS = SIM_HZ * 120   -- 120s between freebuild waves
SiegeAI.RETARGET_INTERVAL_TICKS = SIM_HZ * 2    -- 2s combined-arms retarget cadence
SiegeAI.BREACH_ALERT_TICKS = SIM_HZ * 8         -- 8s breach alert flash
SiegeAI.TRUCE_DURATION_TICKS = SIM_HZ * 180     -- 3 min truce after tribute
SiegeAI.TRIBUTE_BASE_GOLD = 250
SiegeAI.EDGE_MARGIN = 3

local MOAT_PREFAB_ID = Prefabs.REGISTRY:requireId("Moat")
local LADDER_PREFAB_ID = Prefabs.REGISTRY:requireId("SiegeLadder")
local LORD_TYPE_ID = Units.REGISTRY:requireId("Lord")
local LADDERMAN_TYPE_ID = Units.REGISTRY:requireId("Ladderman")
local DIGGER_TYPE_ID = Units.REGISTRY:requireId("Digger")
local SIEGE_TOWER_TYPE_ID = Units.REGISTRY:requireId("SiegeTower")
local BATTERING_RAM_TYPE_ID = Units.REGISTRY:requireId("BatteringRam")
local CATAPULT_TYPE_ID = Units.REGISTRY:requireId("Catapult")
local TREBUCHET_TYPE_ID = Units.REGISTRY:requireId("Trebuchet")
local MANGONEL_TYPE_ID = Units.REGISTRY:requireId("Mangonel")
local BALLISTA_TYPE_ID = Units.REGISTRY:requireId("Ballista")

local ARTILLERY_TYPES = {
    [CATAPULT_TYPE_ID] = true,
    [TREBUCHET_TYPE_ID] = true,
    [MANGONEL_TYPE_ID] = true,
    [BALLISTA_TYPE_ID] = true,
}

local EDGE_ORDER = { "north", "east", "south", "west" }

local function u32(v)
    local b = band(v, 0xFFFFFFFF)
    if b < 0 then return b + 4294967296 end
    return b
end

local function nextRng(self)
    local s = self.rngState
    if s == 0 then s = 0x6D2B79F5 end
    s = bxor(s, lshift(s, 13))
    s = bxor(s, rshift(s, 17))
    s = bxor(s, lshift(s, 5))
    s = u32(s)
    self.rngState = s
    return s
end

local function pickLine(self, lordSlug, category)
    local profile = Lords.getProfile(lordSlug) or Lords.getProfile(Lords.DEFAULT_ID)
    local lines = profile and profile.lines and profile.lines[category]
    if not lines or #lines == 0 then
        return ""
    end
    return lines[(nextRng(self) % #lines) + 1]
end

local function distSq(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy
end

local function computeEdgeSpawnOrigin(world, edge)
    local w, h = world.worldW, world.worldH
    local m = min(SiegeAI.EDGE_MARGIN, max(1, floor(min(w, h) * 0.1)))
    if edge == "north" then
        return floor(w * 0.5), m
    elseif edge == "south" then
        return floor(w * 0.5), max(m, h - 1 - m)
    elseif edge == "west" then
        return m, floor(h * 0.5)
    elseif edge == "east" then
        return max(m, w - 1 - m), floor(h * 0.5)
    end
    return floor(w * 0.5), m
end

local function findWalkableTileNear(navSurface, world, gx, gy, facMask)
    local w, h = world.worldW, world.worldH
    local cx = max(0, min(w - 1, floor(gx)))
    local cy = max(0, min(h - 1, floor(gy)))
    if navSurface == nil or navSurface:isWalkable(cx, cy, 0, facMask) then
        return cx, cy
    end
    for r = 1, 12 do
        for dy = -r, r do
            for dx = -r, r do
                if abs(dx) == r or abs(dy) == r then
                    local nx, ny = cx + dx, cy + dy
                    if nx >= 0 and ny >= 0 and nx < w and ny < h then
                        if navSurface:isWalkable(nx, ny, 0, facMask) then
                            return nx, ny
                        end
                    end
                end
            end
        end
    end
    return cx, cy
end

local function initDiplomacyMap(primaryLordSlug, rivalSlugs)
    local map = {}
    local activeSet = {}
    if rivalSlugs and #rivalSlugs > 0 then
        for i = 1, #rivalSlugs do
            activeSet[rivalSlugs[i]] = true
        end
    elseif primaryLordSlug then
        activeSet[primaryLordSlug] = true
    end
    for i = 1, #Lords.ORDER do
        local slug = Lords.ORDER[i]
        local isRival = activeSet[slug] == true
        map[slug] = {
            slug = slug,
            status = isRival and "war" or "neutral",
            disposition = isRival and -60 or 10,
            truceTicks = 0,
            tributesPaid = 0,
            wavesSent = 0,
        }
    end
    return map
end

---@param world table FFI ECS World
---@param opts? table { spatial, navSurface, pathfinder, pathPool, kinematics, fortifications, combat, siegeUnits, civic, playerFaction, enemyFaction, seed, onEvent }
---@return table
function SiegeAI.new(world, opts)
    if not world then
        error("SiegeAI.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    local self = setmetatable({
        world = world,
        spatial = options.spatial,
        navSurface = options.navSurface,
        pathfinder = options.pathfinder,
        pathPool = options.pathPool,
        kinematics = options.kinematics,
        fortifications = options.fortifications,
        combat = options.combat,
        siegeUnits = options.siegeUnits,
        civic = options.civic,
        playerFaction = options.playerFaction or 1,
        enemyFaction = options.enemyFaction or 2,
        rngState = u32(options.seed or 4242),
        onEvent = options.onEvent,

        enabled = false,
        mode = "none", -- "none" | "scripted" | "endless"
        primaryLordSlug = Lords.DEFAULT_ID,
        scriptedWaves = {},
        nextWaveIdx = 1,
        elapsedTicks = 0,
        wavesSpawned = 0,
        wavesCleared = 0,
        endlessWaveNumber = 0,
        endlessNextWaveTick = SiegeAI.ENDLESS_FIRST_WAVE_TICKS,
        retargetTimer = 0,
        telegraphWaveIdx = 0,

        lastWaveEdge = nil,
        lastWaveGx = 0,
        lastWaveGy = 0,
        lastWaveLordSlug = Lords.DEFAULT_ID,
        lastWaveMessage = "",
        bannerTicks = 0,

        breachCount = 0,
        breachAlertTicks = 0,
        breachGx = 0,
        breachGy = 0,
        breachMessage = "",
        _prevBlockingStructs = 0,
        _prevEnemyAlive = 0,
        _seenBreachEids = {},
        _wasWaveActive = false,
        _useBreachHandler = false,

        diplomacy = initDiplomacyMap(Lords.DEFAULT_ID, nil),
    }, SiegeAI)
    return self
end

function SiegeAI:setUseBreachHandler(enabled)
    self._useBreachHandler = enabled == true
end

function SiegeAI:reset(seed)
    self.enabled = false
    self.mode = "none"
    self.primaryLordSlug = Lords.DEFAULT_ID
    self.scriptedWaves = {}
    self.nextWaveIdx = 1
    self.elapsedTicks = 0
    self.wavesSpawned = 0
    self.wavesCleared = 0
    self.endlessWaveNumber = 0
    self.endlessNextWaveTick = SiegeAI.ENDLESS_FIRST_WAVE_TICKS
    self.retargetTimer = 0
    self.telegraphWaveIdx = 0
    self.lastWaveEdge = nil
    self.lastWaveGx = 0
    self.lastWaveGy = 0
    self.lastWaveLordSlug = Lords.DEFAULT_ID
    self.lastWaveMessage = ""
    self.bannerTicks = 0
    self.breachCount = 0
    self.breachAlertTicks = 0
    self.breachGx = 0
    self.breachGy = 0
    self.breachMessage = ""
    self._prevBlockingStructs = 0
    self._prevEnemyAlive = 0
    self._seenBreachEids = {}
    self._wasWaveActive = false
    self.rngState = u32(seed or self.rngState or 4242)
    self.diplomacy = initDiplomacyMap(self.primaryLordSlug, nil)
end

function SiegeAI:_emit(kind, payload)
    if self.onEvent then
        self.onEvent(kind, payload)
    end
end

local function copySortedScriptedWaves(waves, primary)
    local copied = {}
    for i = 1, #waves do
        local w = waves[i]
        local uList = {}
        for j = 1, #(w.units or {}) do
            uList[j] = { type = w.units[j].type, count = w.units[j].count or 1 }
        end
        copied[i] = {
            index = i,
            triggerTime = tonumber(w.triggerTime) or (i * 120),
            triggerTick = max(1, floor((tonumber(w.triggerTime) or (i * 120)) * SIM_HZ + 0.5)),
            spawnEdge = w.spawnEdge or "north",
            lordId = w.lordId or primary,
            message = w.message or "",
            units = uList,
        }
    end
    table.sort(copied, function(a, b)
        if a.triggerTick ~= b.triggerTick then return a.triggerTick < b.triggerTick end
        return a.index < b.index
    end)
    return copied
end

---Configures scripted campaign siege waves from a mission definition.
function SiegeAI:configureScripted(missionDef, opts)
    local options = opts or {}
    self:reset(options.seed or self.rngState)
    local waves = missionDef and missionDef.waves
    if not waves or #waves == 0 then
        return false
    end
    local primary = (missionDef.lordId and Lords.getProfile(missionDef.lordId)) and missionDef.lordId or Lords.DEFAULT_ID
    self.primaryLordSlug = primary
    self.diplomacy = initDiplomacyMap(primary, missionDef.rivalLords)

    self.scriptedWaves = copySortedScriptedWaves(waves, primary)
    self.mode = "scripted"
    self.enabled = true
    self._prevBlockingStructs = self:_countPlayerFortifications()
    return true
end

---Repopulates scripted wave definitions after SKV2 load without resetting loaded progress/diplomacy.
function SiegeAI:restoreScriptedWaves(missionDef)
    local waves = missionDef and missionDef.waves
    if not waves or #waves == 0 then
        return false
    end
    local primary = (missionDef.lordId and Lords.getProfile(missionDef.lordId)) and missionDef.lordId or self.primaryLordSlug
    self.scriptedWaves = copySortedScriptedWaves(waves, primary)
    self._prevBlockingStructs = self:_countPlayerFortifications()
    return true
end

---Configures endless escalating freebuild raids led by the selected rival Lord.
function SiegeAI:configureEndless(lordSlug, opts)
    local options = opts or {}
    self:reset(options.seed or self.rngState)
    local slug = (lordSlug and Lords.getProfile(lordSlug)) and lordSlug or Lords.DEFAULT_ID
    self.primaryLordSlug = slug
    self.diplomacy = initDiplomacyMap(slug, options.rivalLords or { slug })
    self.mode = "endless"
    self.enabled = true
    self.endlessWaveNumber = 0
    self.endlessNextWaveTick = options.firstWaveTicks or SiegeAI.ENDLESS_FIRST_WAVE_TICKS
    self._prevBlockingStructs = self:_countPlayerFortifications()
    return true
end

---Diplomacy helpers.
function SiegeAI:getDiplomacy(lordSlug)
    local slug = lordSlug or self.primaryLordSlug
    return self.diplomacy[slug]
end

function SiegeAI:getAllDiplomacy()
    local out = {}
    for i = 1, #Lords.ORDER do
        local slug = Lords.ORDER[i]
        local d = self.diplomacy[slug]
        local profile = Lords.PROFILES[slug]
        out[i] = {
            slug = slug,
            name = profile.name,
            title = profile.title,
            status = d.status,
            disposition = d.disposition,
            truceTicks = d.truceTicks,
            tributesPaid = d.tributesPaid,
            wavesSent = d.wavesSent,
        }
    end
    return out
end

function SiegeAI:setRelation(lordSlug, status, dispositionDelta)
    local d = self.diplomacy[lordSlug]
    if not d then return false end
    d.status = status
    if dispositionDelta then
        d.disposition = max(-100, min(100, d.disposition + dispositionDelta))
    end
    if status ~= "truce" then
        d.truceTicks = 0
    end
    return true
end

function SiegeAI:offerTribute(lordSlug, goldAmount)
    local slug = lordSlug or self.primaryLordSlug
    local d = self.diplomacy[slug]
    if not d then return false, "Unknown lord" end
    if self:isLordOnTruce(slug) then
        return false, "Truce is already active"
    end
    local cost = floor(tonumber(goldAmount) or (SiegeAI.TRIBUTE_BASE_GOLD * (d.tributesPaid + 1)))
    if cost <= 0 then return false, "Invalid tribute amount" end
    if self.civic then
        local ks = self.civic:ensureState(self.playerFaction)
        if ks.gold < cost then
            return false, "Insufficient gold (" .. tostring(cost) .. "g required)"
        end
        ks.gold = ks.gold - cost
        ks.total_gold_spent = ks.total_gold_spent + cost
    end
    d.tributesPaid = d.tributesPaid + 1
    d.disposition = min(100, d.disposition + 25)
    d.status = "truce"
    d.truceTicks = SiegeAI.TRUCE_DURATION_TICKS
    if self.mode == "endless" and slug == self.primaryLordSlug then
        self.endlessNextWaveTick = max(self.endlessNextWaveTick, self.elapsedTicks + SiegeAI.TRUCE_DURATION_TICKS)
        if self.telegraphWaveIdx == self.endlessWaveNumber + 1 then
            self.telegraphWaveIdx = 0
            self.bannerTicks = 0
        end
    end
    self:_emit("tribute", { lordSlug = slug, cost = cost, message = pickLine(self, slug, "taunt") })
    return true, cost
end

function SiegeAI:isLordOnTruce(lordSlug)
    local d = self.diplomacy[lordSlug or self.primaryLordSlug]
    return d ~= nil and d.status == "truce" and d.truceTicks > 0
end

function SiegeAI:getLordLine(lordSlug, category)
    return pickLine(self, lordSlug or self.primaryLordSlug, category or "taunt")
end

---Builds the next endless wave spec scaled deterministically by wave number and lord profile.
function SiegeAI:buildEndlessWave(waveNum)
    local profile = Lords.getProfile(self.primaryLordSlug) or Lords.getProfile(Lords.DEFAULT_ID)
    local baseEdge = (profile.waveTemplate and profile.waveTemplate.spawnEdge) or "north"
    local edge = baseEdge
    if waveNum > 1 then
        edge = EDGE_ORDER[((waveNum - 1) % #EDGE_ORDER) + 1]
    end
    local scale = 1.0 + max(0, waveNum - 1) * 0.25
    local units = {}
    local tmplUnits = (profile.waveTemplate and profile.waveTemplate.units) or {}
    for i = 1, #tmplUnits do
        local entry = tmplUnits[i]
        local cnt = max(1, floor(entry.count * scale + 0.5))
        units[#units + 1] = { type = entry.type, count = cnt }
    end
    local esc = profile.escalationUnits or {}
    for i = 1, #esc do
        local e = esc[i]
        if waveNum >= (e.minWave or 2) then
            local extra = e.count or 1
            if e.isSiege then
                extra = min(3, e.count + floor((waveNum - (e.minWave or 2)) / 2))
            elseif e.maxCount then
                extra = min(e.maxCount, e.count + floor((waveNum - (e.minWave or 2)) / 2))
            end
            units[#units + 1] = { type = e.type, count = extra }
        end
    end
    return {
        index = waveNum,
        lordId = profile.slug,
        spawnEdge = edge,
        message = pickLine(self, profile.slug, "raid"),
        units = units,
    }
end

---Spawns a wave along its designated map edge and immediately executes combined-arms assignment.
function SiegeAI:spawnWave(waveSpec)
    if not waveSpec or not self.siegeUnits then
        return {}
    end
    local world = self.world
    local lordSlug = waveSpec.lordId or self.primaryLordSlug
    local edge = waveSpec.spawnEdge or "north"
    local ox, oy = computeEdgeSpawnOrigin(world, edge)
    local fMask = ACCESS_AUTO_GATE_ENEMY
    local spawned = {}

    local idx = 0
    local unitSpecs = waveSpec.units or {}
    for g = 1, #unitSpecs do
        local entry = unitSpecs[g]
        local count = entry.count or 1
        for _ = 1, count do
            local row = floor(idx / 6)
            local col = idx % 6
            local offX, offY
            if edge == "north" or edge == "south" then
                offX = (col - 2) * 2
                offY = (edge == "north") and (row * 2) or (-row * 2)
            else
                offX = (edge == "west") and (row * 2) or (-row * 2)
                offY = (col - 2) * 2
            end
            local sx, sy = findWalkableTileNear(self.navSurface, world, ox + offX, oy + offY, fMask)
            local eid = self.siegeUnits:spawnUnit(entry.type, self.enemyFaction, sx, sy, { stance = 2 })
            if eid ~= 0 then
                spawned[#spawned + 1] = eid
            end
            idx = idx + 1
        end
    end

    self.wavesSpawned = self.wavesSpawned + 1
    self.lastWaveEdge = edge
    self.lastWaveGx = ox
    self.lastWaveGy = oy
    self.lastWaveLordSlug = lordSlug
    local msg = waveSpec.message
    if not msg or msg == "" then
        msg = pickLine(self, lordSlug, "raid")
    end
    self.lastWaveMessage = msg
    self.bannerTicks = SIM_HZ * 10
    if #spawned > 0 then
        self._wasWaveActive = true
    else
        self.wavesCleared = self.wavesSpawned
    end

    local dip = self.diplomacy[lordSlug]
    if dip then
        dip.status = "war"
        dip.wavesSent = dip.wavesSent + 1
    end

    -- Trigger immediate combined-arms target assignment on newly spawned raiders.
    self:assignCombinedArmsOrders(spawned)
    self:_emit("wave_spawned", {
        waveIndex = waveSpec.index or self.wavesSpawned,
        lordSlug = lordSlug,
        edge = edge,
        gx = ox,
        gy = oy,
        count = #spawned,
        message = msg,
    })
    return spawned
end

function SiegeAI:_countPlayerFortifications()
    local world = self.world
    local fPool = world.pools.Fortification
    local stPool = world.pools.Structure
    local count = 0
    for i = 0, fPool.count - 1 do
        local eid = fPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            if st ~= nil and st.faction == self.playerFaction and st.prefab_id ~= MOAT_PREFAB_ID then
                count = count + 1
            end
        end
    end
    return count
end

---Collects authoritative player defense snapshot for combined-arms planning.
function SiegeAI:collectDefenseSnapshot()
    local world = self.world
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local uPool = world.pools.Unit
    local fpPool = world.pools.Footprint
    local fPool = world.pools.Fortification
    local attPool = world.pools.WallAttachment
    local pFac = self.playerFaction

    local snap = {
        keepEid = 0,
        keepGx = floor(world.worldW * 0.5),
        keepGy = floor(world.worldH * 0.5),
        lordEid = 0,
        lordGx = floor(world.worldW * 0.5),
        lordGy = floor(world.worldH * 0.5),
        blockingGates = {},
        openGates = {},
        climbableWalls = {},
        unmoatedWalls = {},
        sappableTargets = {},
        moatTiles = {},
        deployedBridges = {},
        allFortEids = {},
    }

    -- Locate player Keep, blocking/open gates, climbable walls, sappable walls/towers, and moats.
    local moatLookup = {}
    local loweredBridgeLookup = {}
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool.data[i]
            local pos = posPool:get(eid)
            if pos ~= nil and st.prefab_id ~= 0 then
                local def = Prefabs.getById(st.prefab_id)
                if def and def.isDrawbridge then
                    local fort = fPool:get(eid)
                    if fort ~= nil and (fort.gate_mode == 1 or fort.gate_open ~= 0) then
                        local fp = fpPool:get(eid)
                        local fw = fp ~= nil and fp.w or (def.w or 1)
                        local fh = fp ~= nil and fp.h or (def.h or 1)
                        for ly = 0, fh - 1 do
                            for lx = 0, fw - 1 do
                                loweredBridgeLookup[(pos.gy + ly) * world.worldW + (pos.gx + lx)] = true
                            end
                        end
                    end
                end
            end
        end
    end

    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool.data[i]
            local pos = posPool:get(eid)
            if pos ~= nil then
                if st.prefab_id == MOAT_PREFAB_ID then
                    local tidx = pos.gy * world.worldW + pos.gx
                    snap.moatTiles[#snap.moatTiles + 1] = { eid = eid, gx = pos.gx, gy = pos.gy }
                    if not loweredBridgeLookup[tidx] then
                        moatLookup[tidx] = true
                    end
                elseif st.faction == pFac then
                    local def = Prefabs.getById(st.prefab_id)
                    if def ~= nil then
                        local fp = fpPool:get(eid)
                        local fw = fp ~= nil and fp.w or (def.w or 1)
                        local fh = fp ~= nil and fp.h or (def.h or 1)
                        local cx = pos.gx + fw * 0.5
                        local cy = pos.gy + fh * 0.5
                        if def.keepTier and def.keepTier > 0 then
                            snap.keepEid = eid
                            snap.keepGx = floor(cx)
                            snap.keepGy = floor(cy)
                        end
                        if def.isGate or def.isDrawbridge then
                            local blocks = self.fortifications and self.fortifications:blocksEnemyGroundTraffic(eid)
                            if blocks == nil then
                                local fort = fPool:get(eid)
                                blocks = (fort ~= nil and fort.gate_mode ~= 1)
                            end
                            local entry = { eid = eid, gx = pos.gx, gy = pos.gy, w = fw, h = fh, cx = cx, cy = cy, isDrawbridge = def.isDrawbridge == true }
                            if blocks then
                                snap.blockingGates[#snap.blockingGates + 1] = entry
                            else
                                snap.openGates[#snap.openGates + 1] = entry
                            end
                            snap.allFortEids[#snap.allFortEids + 1] = entry
                        end
                        if SiegeUnits.CLIMBABLE_WALL_PREFABS[def.slug] then
                            local entry = { eid = eid, gx = pos.gx, gy = pos.gy, w = fw, h = fh, cx = cx, cy = cy }
                            snap.climbableWalls[#snap.climbableWalls + 1] = entry
                            snap.allFortEids[#snap.allFortEids + 1] = entry
                        end
                        if SiegeUnits.SAPPABLE_PREFABS[def.slug] then
                            snap.sappableTargets[#snap.sappableTargets + 1] = { eid = eid, gx = pos.gx, gy = pos.gy, w = fw, h = fh, cx = cx, cy = cy }
                        end
                    end
                end
            end
        end
    end

    -- Filter climbable walls that have a valid unmoated ground tile adjacent to them.
    for i = 1, #snap.climbableWalls do
        local w = snap.climbableWalls[i]
        local okTile = false
        local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        for d = 1, 4 do
            local nx, ny = w.gx + dirs[d][1], w.gy + dirs[d][2]
            if nx >= 0 and ny >= 0 and nx < world.worldW and ny < world.worldH then
                if not moatLookup[ny * world.worldW + nx] then
                    local ok = SiegeUnits.canPlaceBridgeAt(world, self.navSurface, self.siegeUnits and self.siegeUnits.terrainView or nil, self.spatial, nx, ny, w.eid)
                    if ok then
                        okTile = true
                        break
                    end
                end
            end
        end
        if okTile then
            snap.unmoatedWalls[#snap.unmoatedWalls + 1] = w
        end
    end
    snap.moatLookup = moatLookup

    -- Locate player Lord unit.
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if world:alive(eid) and uPool.data[i].faction == pFac and uPool.data[i].unit_type_id == LORD_TYPE_ID then
            local p = posPool:get(eid)
            if p ~= nil then
                snap.lordEid = eid
                snap.lordGx = p.gx
                snap.lordGy = p.gy
                break
            end
        end
    end

    -- Locate deployed enemy SiegeLadders & docked enemy SiegeTowers for assault routing.
    for i = 0, attPool.count - 1 do
        local eid = attPool.denseToEid[i]
        if world:alive(eid) and attPool.data[i].kind == LADDER_PREFAB_ID then
            local p = posPool:get(eid)
            if p ~= nil then
                snap.deployedBridges[#snap.deployedBridges + 1] = { eid = eid, gx = p.gx, gy = p.gy }
            end
        end
    end
    for i = 0, fPool.count - 1 do
        local eid = fPool.denseToEid[i]
        if world:alive(eid) and band(fPool.data[i].flags, FORT_FLAG_CLIMB_BRIDGE) ~= 0 then
            local p = posPool:get(eid)
            if p ~= nil then
                snap.deployedBridges[#snap.deployedBridges + 1] = { eid = eid, gx = p.gx, gy = p.gy }
            end
        end
    end

    return snap
end

local function hasMoatOnLine(world, moatLookup, x0, y0, x1, y1)
    if not moatLookup or not next(moatLookup) then
        return false
    end
    local pts = Construction.previewLine(x0, y0, x1, y1)
    local ww = world.worldW
    for i = 1, #pts do
        local pt = pts[i]
        if moatLookup[pt.gy * ww + pt.gx] then
            return true
        end
        -- Guard against diagonal Bresenham steps jumping across a 1-tile moat corner.
        if i > 1 then
            local prev = pts[i - 1]
            if pt.gx ~= prev.gx and pt.gy ~= prev.gy then
                if moatLookup[prev.gy * ww + pt.gx] or moatLookup[pt.gy * ww + prev.gx] then
                    return true
                end
            end
        end
    end
    return false
end

local function pickNearestUnmoatedWall(world, entries, moatLookup, fx, fy)
    local bestClear = nil
    local bestClearD2 = 1e18
    for i = 1, #entries do
        local e = entries[i]
        if not hasMoatOnLine(world, moatLookup, floor(fx), floor(fy), e.gx, e.gy) then
            local d2 = distSq(fx, fy, e.cx or e.gx, e.cy or e.gy)
            if d2 < bestClearD2 or (d2 == bestClearD2 and (bestClear == nil or e.eid < bestClear.eid)) then
                bestClearD2 = d2
                bestClear = e
            end
        end
    end
    return bestClear
end

local function pickNearestEntry(entries, fx, fy)
    local best = nil
    local bestD2 = 1e18
    for i = 1, #entries do
        local e = entries[i]
        local d2 = distSq(fx, fy, e.cx or e.gx, e.cy or e.gy)
        if d2 < bestD2 or (d2 == bestD2 and (best == nil or e.eid < best.eid)) then
            bestD2 = d2
            best = e
        end
    end
    return best
end

local function sendUnitToTile(self, eid, gx, gy, layer)
    local ap = self.world.pools.Position:get(eid)
    local mot = self.world.pools.Motion:get(eid)
    if ap == nil or mot == nil or not self.pathfinder or not self.kinematics then
        return false
    end
    local canClimb = band(mot.flags, Kinematics.FLAG_CAN_CLIMB) ~= 0
    local tgtLayer = layer ~= nil and layer or 0
    local handle, plen = self.pathfinder:findPath(ap.gx, ap.gy, ap.layer, gx, gy, tgtLayer, {
        canClimb = canClimb,
        factionMask = ACCESS_AUTO_GATE_ENEMY,
    })
    if handle ~= NULL_HANDLE and plen > 0 then
        self.kinematics:assignPath(self.world, eid, handle, plen, gx, gy)
        return true
    end
    return false
end

local function sendUnitAdjacentToRect(self, eid, rx, ry, rw, rh, layer)
    local ap = self.world.pools.Position:get(eid)
    local mot = self.world.pools.Motion:get(eid)
    local nav = self.navSurface
    if ap == nil or mot == nil or not self.pathfinder or not self.kinematics then
        return false
    end
    if not nav then
        return sendUnitToTile(self, eid, rx, ry, layer or 0)
    end
    local canClimb = band(mot.flags, Kinematics.FLAG_CAN_CLIMB) ~= 0
    local ww, wh = self.world.worldW, self.world.worldH
    local goals = {}
    local fMask = ACCESS_AUTO_GATE_ENEMY
    local tgtLayer = layer or 0
    for gy = max(0, ry - 1), min(wh - 1, ry + rh) do
        for gx = max(0, rx - 1), min(ww - 1, rx + rw) do
            if gx == rx - 1 or gx == rx + rw or gy == ry - 1 or gy == ry + rh then
                if nav:isWalkable(gx, gy, tgtLayer, fMask) then
                    goals[#goals + 1] = { gx = gx, gy = gy, layer = tgtLayer }
                end
            end
        end
    end
    if #goals == 0 then
        return false
    end
    local handle, plen, ggx, ggy = self.pathfinder:findPathToGoals(ap.gx, ap.gy, ap.layer, goals, {
        canClimb = canClimb,
        factionMask = fMask,
    })
    if handle ~= NULL_HANDLE and plen > 0 then
        self.kinematics:assignPath(self.world, eid, handle, plen, ggx, ggy)
        return true
    end
    return false
end

---Executes combined-arms siege role routing across all living enemy units (or given subset).
function SiegeAI:assignCombinedArmsOrders(unitEids)
    local world = self.world
    local snap = self:collectDefenseSnapshot()
    local uPool = world.pools.Unit
    local posPool = world.pools.Position
    local cPool = world.pools.Combat
    local jPool = world.pools.Job
    local motPool = world.pools.Motion

    local list = unitEids
    if not list then
        list = {}
        for i = 0, uPool.count - 1 do
            local eid = uPool.denseToEid[i]
            if world:alive(eid) and uPool.data[i].faction == self.enemyFaction then
                list[#list + 1] = eid
            end
        end
    end

    local primaryObjEid = (snap.lordEid ~= 0) and snap.lordEid or snap.keepEid
    local primaryObjGx = (snap.lordEid ~= 0) and snap.lordGx or snap.keepGx
    local primaryObjGy = (snap.lordEid ~= 0) and snap.lordGy or snap.keepGy
    local assigned = 0

    for i = 1, #list do
        local eid = list[i]
        if world:alive(eid) then
            local u = uPool:get(eid)
            local pos = posPool:get(eid)
            local c = cPool:get(eid)
            local j = jPool:get(eid)
            local mot = motPool:get(eid)
            if u ~= nil and pos ~= nil and c ~= nil and u.faction == self.enemyFaction then
                local utype = u.unit_type_id
                local busySpec = (j ~= nil and j.stage >= SiegeUnits.STAGE.PLACE_LADDER and j.stage <= SiegeUnits.STAGE.UNDERMINE)

                if utype == LADDERMAN_TYPE_ID and j ~= nil and band(j.flags, JOB_FLAG_HAS_LADDER) ~= 0 and not busySpec then
                    local wall = pickNearestUnmoatedWall(world, snap.unmoatedWalls, snap.moatLookup, pos.gx, pos.gy)
                    if wall and self.siegeUnits then
                        local ok = self.siegeUnits:orderPlaceLadder(eid, wall.eid)
                        if ok then assigned = assigned + 1 end
                    elseif #snap.moatTiles > 0 then
                        local mt = pickNearestEntry(snap.moatTiles, pos.gx, pos.gy)
                        if mt and sendUnitAdjacentToRect(self, eid, mt.gx, mt.gy, 1, 1, 0) then assigned = assigned + 1 end
                    end
                elseif utype == SIEGE_TOWER_TYPE_ID and not busySpec then
                    local wall = pickNearestUnmoatedWall(world, snap.unmoatedWalls, snap.moatLookup, pos.gx, pos.gy)
                    if wall and self.siegeUnits then
                        local ok = self.siegeUnits:orderDockWall(eid, wall.eid)
                        if ok then assigned = assigned + 1 end
                    else
                        local gate = pickNearestEntry(snap.blockingGates, pos.gx, pos.gy)
                        if gate and sendUnitAdjacentToRect(self, eid, gate.gx, gate.gy, gate.w or 1, gate.h or 1, 0) then assigned = assigned + 1 end
                    end
                elseif utype == DIGGER_TYPE_ID and not busySpec and self.siegeUnits then
                    -- Priority 1: fill moat tiles blocking approaches; Priority 2: sap unmoated walls/small towers.
                    local didOrder = false
                    if #snap.moatTiles > 0 then
                        local mt = pickNearestEntry(snap.moatTiles, pos.gx, pos.gy)
                        if mt then
                            local cnt = self.siegeUnits:orderMoatLine({ eid }, mt.gx, mt.gy, mt.gx, mt.gy, false)
                            if cnt > 0 then
                                didOrder = true
                                assigned = assigned + 1
                            end
                        end
                    end
                    if not didOrder and #snap.sappableTargets > 0 then
                        local sap = pickNearestEntry(snap.sappableTargets, pos.gx, pos.gy)
                        if sap then
                            local ok = self.siegeUnits:orderUndermine(eid, sap.eid)
                            if ok then
                                didOrder = true
                                assigned = assigned + 1
                            end
                        end
                    end
                    if not didOrder and primaryObjEid ~= 0 then
                        c.target_eid = primaryObjEid
                        if snap.lordEid ~= 0 then
                            sendUnitToTile(self, eid, primaryObjGx, primaryObjGy, 0)
                        else
                            local kx, ky, kw, kh = Fortifications.getRect(world, snap.keepEid)
                            sendUnitAdjacentToRect(self, eid, kx, ky, kw, kh, 0)
                        end
                        assigned = assigned + 1
                    end
                elseif utype == BATTERING_RAM_TYPE_ID or ARTILLERY_TYPES[utype] then
                    -- Recognize "auto" and "locked_closed" gates as blocking breach targets first!
                    local targetEntry = pickNearestEntry(snap.blockingGates, pos.gx, pos.gy)
                        or pickNearestEntry(snap.allFortEids, pos.gx, pos.gy)
                    if targetEntry then
                        c.target_eid = targetEntry.eid
                        if mot and mot.state ~= Kinematics.STATE_MOVING then
                            sendUnitAdjacentToRect(self, eid, targetEntry.gx, targetEntry.gy, targetEntry.w or 1, targetEntry.h or 1, 0)
                        end
                        assigned = assigned + 1
                    elseif primaryObjEid ~= 0 then
                        c.target_eid = primaryObjEid
                        if mot and mot.state ~= Kinematics.STATE_MOVING then
                            if snap.lordEid ~= 0 then
                                sendUnitToTile(self, eid, primaryObjGx, primaryObjGy, 0)
                            else
                                local kx, ky, kw, kh = Fortifications.getRect(world, snap.keepEid)
                                sendUnitAdjacentToRect(self, eid, kx, ky, kw, kh, 0)
                            end
                        end
                        assigned = assigned + 1
                    end
                elseif not busySpec then
                    -- Assault infantry & ranged escorts:
                    -- Prefer open/breached gates -> Keep/Lord; else climb deployed ladders/SiegeTowers; else hit blocking gate.
                    local canClimb = mot ~= nil and band(mot.flags, Kinematics.FLAG_CAN_CLIMB) ~= 0
                    local targetingOpenedGate = false
                    if c.target_eid ~= 0 and world:alive(c.target_eid) then
                        for oi = 1, #snap.openGates do
                            if snap.openGates[oi].eid == c.target_eid then
                                targetingOpenedGate = true
                                break
                            end
                        end
                    end
                    local idleAtBridge = false
                    if not targetingOpenedGate and canClimb and #snap.deployedBridges > 0 and c.target_eid == primaryObjEid and (not mot or mot.state ~= Kinematics.STATE_MOVING) then
                        local brCheck = pickNearestEntry(snap.deployedBridges, pos.gx, pos.gy)
                        if brCheck and abs(pos.gx - brCheck.gx) <= 1 and abs(pos.gy - brCheck.gy) <= 1 then
                            idleAtBridge = true
                        end
                    end
                    if c.target_eid == 0 or not world:alive(c.target_eid) or targetingOpenedGate or idleAtBridge then
                        local reachedDirect = false
                        if primaryObjEid ~= 0 and #snap.openGates > 0 then
                            local og = pickNearestEntry(snap.openGates, pos.gx, pos.gy)
                            if og then
                                local okObj
                                if snap.lordEid ~= 0 then
                                    okObj = sendUnitToTile(self, eid, primaryObjGx, primaryObjGy, 0)
                                else
                                    local kx, ky, kw, kh = Fortifications.getRect(world, snap.keepEid)
                                    okObj = sendUnitAdjacentToRect(self, eid, kx, ky, kw, kh, 0)
                                end
                                if okObj then
                                    c.target_eid = primaryObjEid
                                    reachedDirect = true
                                    assigned = assigned + 1
                                end
                            end
                        end
                        if not reachedDirect and canClimb and #snap.deployedBridges > 0 then
                            local br = pickNearestEntry(snap.deployedBridges, pos.gx, pos.gy)
                            if br then
                                local nearBridge = abs(pos.gx - br.gx) <= 1 and abs(pos.gy - br.gy) <= 1
                                if nearBridge and primaryObjEid ~= 0 then
                                    if sendUnitToTile(self, eid, primaryObjGx, primaryObjGy, 0xFF) then
                                        c.target_eid = primaryObjEid
                                        reachedDirect = true
                                        assigned = assigned + 1
                                    end
                                elseif not nearBridge and sendUnitToTile(self, eid, br.gx, br.gy, 0) then
                                    if primaryObjEid ~= 0 then c.target_eid = primaryObjEid end
                                    reachedDirect = true
                                    assigned = assigned + 1
                                end
                            end
                        end
                        if not reachedDirect and #snap.blockingGates > 0 then
                            local bg = pickNearestEntry(snap.blockingGates, pos.gx, pos.gy)
                            if bg then
                                c.target_eid = bg.eid
                                if mot and mot.state ~= Kinematics.STATE_MOVING then
                                    sendUnitAdjacentToRect(self, eid, bg.gx, bg.gy, bg.w or 1, bg.h or 1, 0)
                                end
                                assigned = assigned + 1
                            end
                        elseif not reachedDirect and primaryObjEid ~= 0 then
                            c.target_eid = primaryObjEid
                            if mot and mot.state ~= Kinematics.STATE_MOVING then
                                if snap.lordEid ~= 0 then
                                    sendUnitToTile(self, eid, primaryObjGx, primaryObjGy, 0)
                                else
                                    local kx, ky, kw, kh = Fortifications.getRect(world, snap.keepEid)
                                    sendUnitAdjacentToRect(self, eid, kx, ky, kw, kh, 0)
                                end
                            end
                            assigned = assigned + 1
                        end
                    end
                end
            end
        end
    end
    return assigned
end

function SiegeAI:getActiveEnemyCount()
    local world = self.world
    local uPool = world.pools.Unit
    local count = 0
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if world:alive(eid) and uPool.data[i].faction == self.enemyFaction then
            count = count + 1
        end
    end
    return count
end

function SiegeAI:getUpcomingWave()
    if not self.enabled then
        return nil
    end
    if self.mode == "scripted" then
        local w = self.scriptedWaves[self.nextWaveIdx]
        if not w then return nil end
        local ticksLeft = max(0, w.triggerTick - self.elapsedTicks)
        return {
            index = w.index,
            total = #self.scriptedWaves,
            lordId = w.lordId,
            spawnEdge = w.spawnEdge,
            message = w.message,
            ticksLeft = ticksLeft,
            secondsLeft = ticksLeft / SIM_HZ,
            telegraphed = ticksLeft <= SiegeAI.TELEGRAPH_LEAD_TICKS,
        }
    elseif self.mode == "endless" then
        local ticksLeft = max(0, self.endlessNextWaveTick - self.elapsedTicks)
        return {
            index = self.endlessWaveNumber + 1,
            total = 0, -- endless
            lordId = self.primaryLordSlug,
            spawnEdge = EDGE_ORDER[(self.endlessWaveNumber % #EDGE_ORDER) + 1],
            message = pickLine(self, self.primaryLordSlug, "taunt"),
            ticksLeft = ticksLeft,
            secondsLeft = ticksLeft / SIM_HZ,
            telegraphed = ticksLeft <= SiegeAI.TELEGRAPH_LEAD_TICKS,
        }
    end
    return nil
end

function SiegeAI:getSnapshot()
    local lord = Lords.getProfile(self.lastWaveLordSlug or self.primaryLordSlug)
    return {
        enabled = self.enabled,
        mode = self.mode,
        primaryLordSlug = self.primaryLordSlug,
        wavesSpawned = self.wavesSpawned,
        wavesCleared = self.wavesCleared,
        totalScriptedWaves = #self.scriptedWaves,
        allScriptedSpawned = (self.mode == "scripted" and self.nextWaveIdx > #self.scriptedWaves),
        activeEnemies = self:getActiveEnemyCount(),
        upcoming = self:getUpcomingWave(),
        bannerActive = self.bannerTicks > 0,
        bannerMessage = self.lastWaveMessage,
        bannerLord = lord,
        lastWaveEdge = self.lastWaveEdge,
        lastWaveGx = self.lastWaveGx,
        lastWaveGy = self.lastWaveGy,
        breachActive = self.breachAlertTicks > 0,
        breachCount = self.breachCount,
        breachMessage = self.breachMessage,
        breachGx = self.breachGx,
        breachGy = self.breachGy,
        diplomacy = self:getDiplomacy(self.primaryLordSlug),
    }
end

function SiegeAI:getSnapTarget()
    if self.breachAlertTicks > 0 then
        return self.breachGx, self.breachGy
    end
    if self.lastWaveEdge ~= nil then
        return self.lastWaveGx, self.lastWaveGy
    end
    local up = self:getUpcomingWave()
    if up then
        return computeEdgeSpawnOrigin(self.world, up.spawnEdge)
    end
    return nil, nil
end

---Registers breach notifications when a wall/gate falls during an active siege.
function SiegeAI:notifyBreach(gx, gy, label)
    self.breachCount = self.breachCount + 1
    self.breachAlertTicks = SiegeAI.BREACH_ALERT_TICKS
    self.breachGx = floor(gx or 0)
    self.breachGy = floor(gy or 0)
    self.breachMessage = label or pickLine(self, self.lastWaveLordSlug, "breach")
    self:_emit("breach", {
        gx = self.breachGx,
        gy = self.breachGy,
        count = self.breachCount,
        message = self.breachMessage,
    })
end

function SiegeAI:step(_dt, _tick)
    -- Tick diplomacy truce timers regardless of enabled wave mode.
    for i = 1, #Lords.ORDER do
        local slug = Lords.ORDER[i]
        local d = self.diplomacy[slug]
        if d and d.status == "truce" and d.truceTicks > 0 then
            d.truceTicks = d.truceTicks - 1
            if d.truceTicks == 0 then
                d.status = ((self.enabled and slug == self.primaryLordSlug) or d.disposition < 0) and "hostile" or "neutral"
            end
        end
    end

    if self.bannerTicks > 0 then self.bannerTicks = self.bannerTicks - 1 end
    if self.breachAlertTicks > 0 then self.breachAlertTicks = self.breachAlertTicks - 1 end

    if not self.enabled then
        return
    end

    self.elapsedTicks = self.elapsedTicks + 1

    -- Spawn scheduled scripted waves or endless escalating waves.
    if self.mode == "scripted" then
        local w = self.scriptedWaves[self.nextWaveIdx]
        if w then
            local waveLord = w.lordId or self.primaryLordSlug
            if self:isLordOnTruce(waveLord) then
                -- Pause remaining scripted wave schedule cleanly during an active truce.
                for wi = self.nextWaveIdx, #self.scriptedWaves do
                    self.scriptedWaves[wi].triggerTick = self.scriptedWaves[wi].triggerTick + 1
                end
            else
                local ticksLeft = w.triggerTick - self.elapsedTicks
                if ticksLeft <= SiegeAI.TELEGRAPH_LEAD_TICKS and self.telegraphWaveIdx ~= w.index then
                    self.telegraphWaveIdx = w.index
                    self.lastWaveLordSlug = waveLord
                    self.lastWaveMessage = (w.message ~= "" and w.message) or pickLine(self, self.lastWaveLordSlug, "raid")
                    self.lastWaveEdge = w.spawnEdge
                    self.lastWaveGx, self.lastWaveGy = computeEdgeSpawnOrigin(self.world, w.spawnEdge)
                    self.bannerTicks = min(ticksLeft + SIM_HZ * 5, SiegeAI.TELEGRAPH_LEAD_TICKS)
                    self:_emit("wave_telegraph", {
                        waveIndex = w.index,
                        lordSlug = self.lastWaveLordSlug,
                        edge = w.spawnEdge,
                        gx = self.lastWaveGx,
                        gy = self.lastWaveGy,
                        message = self.lastWaveMessage,
                    })
                end
                if self.elapsedTicks >= w.triggerTick then
                    self.nextWaveIdx = self.nextWaveIdx + 1
                    self:spawnWave(w)
                end
            end
        end
    elseif self.mode == "endless" then
        if not self:isLordOnTruce(self.primaryLordSlug) then
            local ticksLeft = self.endlessNextWaveTick - self.elapsedTicks
            if ticksLeft <= SiegeAI.TELEGRAPH_LEAD_TICKS and self.telegraphWaveIdx ~= self.endlessWaveNumber + 1 then
                self.telegraphWaveIdx = self.endlessWaveNumber + 1
                local nextEdge = EDGE_ORDER[(self.endlessWaveNumber % #EDGE_ORDER) + 1]
                self.lastWaveLordSlug = self.primaryLordSlug
                self.lastWaveMessage = pickLine(self, self.primaryLordSlug, "taunt")
                self.lastWaveEdge = nextEdge
                self.lastWaveGx, self.lastWaveGy = computeEdgeSpawnOrigin(self.world, nextEdge)
                self.bannerTicks = min(max(1, ticksLeft) + SIM_HZ * 4, SiegeAI.TELEGRAPH_LEAD_TICKS)
            end
            if self.elapsedTicks >= self.endlessNextWaveTick then
                self.endlessWaveNumber = self.endlessWaveNumber + 1
                local w = self:buildEndlessWave(self.endlessWaveNumber)
                self.endlessNextWaveTick = self.elapsedTicks + SiegeAI.ENDLESS_INTERVAL_TICKS
                self:spawnWave(w)
            end
        end
    end

    -- Track enemy wave clears & player fortification breaches.
    local enemyAlive = self:getActiveEnemyCount()
    if self._wasWaveActive and enemyAlive == 0 and self._prevEnemyAlive > 0 then
        self.wavesCleared = self.wavesSpawned
        self._wasWaveActive = false
        self:_emit("wave_cleared", { wavesCleared = self.wavesCleared })
    end
    self._prevEnemyAlive = enemyAlive

    if not self._useBreachHandler then
        local fortCount = self:_countPlayerFortifications()
        if enemyAlive > 0 and fortCount < self._prevBlockingStructs then
            local snap = self:collectDefenseSnapshot()
            self:notifyBreach(snap.keepGx, snap.keepGy, pickLine(self, self.lastWaveLordSlug, "breach"))
        end
        self._prevBlockingStructs = fortCount
    end

    -- Periodic combined-arms retargeting.
    if enemyAlive > 0 then
        self.retargetTimer = self.retargetTimer + 1
        if self.retargetTimer >= SiegeAI.RETARGET_INTERVAL_TICKS then
            self.retargetTimer = 0
            self:assignCombinedArmsOrders()
        end
    else
        self.retargetTimer = 0
    end
end

function SiegeAI:exportMeta()
    local dipParts = {}
    for i = 1, #Lords.ORDER do
        local slug = Lords.ORDER[i]
        local d = self.diplomacy[slug]
        dipParts[#dipParts + 1] = string.format("%s:%s:%d:%d:%d:%d", slug, d.status, d.disposition, d.truceTicks, d.tributesPaid, d.wavesSent or 0)
    end
    return {
        ai_enabled = self.enabled and "1" or "0",
        ai_mode = self.mode,
        ai_lord = self.primaryLordSlug,
        ai_elapsed = tostring(self.elapsedTicks),
        ai_next_wave = tostring(self.nextWaveIdx),
        ai_waves_spawned = tostring(self.wavesSpawned),
        ai_waves_cleared = tostring(self.wavesCleared),
        ai_endless_num = tostring(self.endlessWaveNumber),
        ai_endless_next = tostring(self.endlessNextWaveTick),
        ai_breaches = tostring(self.breachCount),
        ai_rng = tostring(self.rngState),
        ai_was_active = self._wasWaveActive and "1" or "0",
        ai_prev_enemies = tostring(self._prevEnemyAlive),
        ai_telegraph = tostring(self.telegraphWaveIdx),
        ai_last_edge = self.lastWaveEdge or "",
        ai_last_gx = tostring(self.lastWaveGx),
        ai_last_gy = tostring(self.lastWaveGy),
        ai_last_lord = self.lastWaveLordSlug or "",
        ai_last_msg = self.lastWaveMessage or "",
        ai_banner_ticks = tostring(self.bannerTicks),
        ai_breach_ticks = tostring(self.breachAlertTicks),
        ai_breach_gx = tostring(self.breachGx),
        ai_breach_gy = tostring(self.breachGy),
        ai_breach_msg = self.breachMessage or "",
        ai_diplomacy = table.concat(dipParts, ","),
    }
end

function SiegeAI:importMeta(meta)
    if type(meta) ~= "table" then return end
    self:reset(tonumber(meta.ai_rng) or self.rngState)
    self.enabled = (meta.ai_enabled == "1")
    self.mode = meta.ai_mode or "none"
    if meta.ai_lord and Lords.getProfile(meta.ai_lord) then
        self.primaryLordSlug = meta.ai_lord
    end
    self.elapsedTicks = floor(tonumber(meta.ai_elapsed) or 0)
    self.nextWaveIdx = max(1, floor(tonumber(meta.ai_next_wave) or 1))
    self.wavesSpawned = floor(tonumber(meta.ai_waves_spawned) or 0)
    self.wavesCleared = floor(tonumber(meta.ai_waves_cleared) or 0)
    self.endlessWaveNumber = floor(tonumber(meta.ai_endless_num) or 0)
    self.endlessNextWaveTick = floor(tonumber(meta.ai_endless_next) or SiegeAI.ENDLESS_FIRST_WAVE_TICKS)
    self.breachCount = floor(tonumber(meta.ai_breaches) or 0)
    self.rngState = u32(tonumber(meta.ai_rng) or self.rngState)
    self._wasWaveActive = (meta.ai_was_active == "1")
    self._prevEnemyAlive = floor(tonumber(meta.ai_prev_enemies) or self:getActiveEnemyCount())
    self.telegraphWaveIdx = floor(tonumber(meta.ai_telegraph) or 0)
    self.lastWaveEdge = (meta.ai_last_edge and meta.ai_last_edge ~= "") and meta.ai_last_edge or nil
    self.lastWaveGx = floor(tonumber(meta.ai_last_gx) or 0)
    self.lastWaveGy = floor(tonumber(meta.ai_last_gy) or 0)
    self.lastWaveLordSlug = (meta.ai_last_lord and meta.ai_last_lord ~= "" and Lords.getProfile(meta.ai_last_lord)) and meta.ai_last_lord or self.primaryLordSlug
    self.lastWaveMessage = meta.ai_last_msg or ""
    self.bannerTicks = floor(tonumber(meta.ai_banner_ticks) or 0)
    self.breachAlertTicks = floor(tonumber(meta.ai_breach_ticks) or 0)
    self.breachGx = floor(tonumber(meta.ai_breach_gx) or 0)
    self.breachGy = floor(tonumber(meta.ai_breach_gy) or 0)
    self.breachMessage = meta.ai_breach_msg or ""
    self._prevBlockingStructs = self:_countPlayerFortifications()
    if type(meta.ai_diplomacy) == "string" and #meta.ai_diplomacy > 0 then
        for part in meta.ai_diplomacy:gmatch("[^,]+") do
            local slug, status, disp, truce, trib, sent = part:match("^([^:]+):([^:]+):(-?%d+):(%d+):(%d+):?(%d*)$")
            if slug and self.diplomacy[slug] then
                self.diplomacy[slug].status = status
                self.diplomacy[slug].disposition = tonumber(disp) or 0
                self.diplomacy[slug].truceTicks = tonumber(truce) or 0
                self.diplomacy[slug].tributesPaid = tonumber(trib) or 0
                self.diplomacy[slug].wavesSent = tonumber(sent) or 0
            end
        end
    end
end

return SiegeAI
