-- MissionSystem: executes all 5 Economic Missions (mission1..5), 5 Military Siege Missions
-- (military1..5), mission_raid_test, and Endless Freebuild Raids from src/data/missions.lua.
-- Evaluates quest goals, building locks, time limits, Keep/Lord loss, wave-clear victory,
-- battle telemetry, and continue-in-sandbox transitions. Zero _G mutations.

local MissionsData = require("src.data.missions")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local Lords = require("src.data.lords")
local Variants = require("src.data.variants")
local Civic = require("src.sim.civic")

local floor, max = math.floor, math.max

local SIM_HZ = 30
local LORD_TYPE_ID = Units.REGISTRY:requireId("Lord")

local MissionSystem = {}
MissionSystem.__index = MissionSystem

MissionSystem.STATUS = {
    NONE = "none",
    ACTIVE = "active",
    VICTORY = "victory",
    DEFEAT = "defeat",
    SANDBOX = "sandbox",
}

-- Maps legacy campaign lock tokens (saves/Missions/*.lua) onto prefab slugs or categories.
local LOCK_ALIAS_PREDICATES = {
    stoneBuildings = function(def)
        return def.material == "stone" and (def.category == "castle_stone" or def.slug == "Keep" or def.slug == "Fortress" or def.slug == "StoneBarracks")
    end,
    ironMine = function(def) return def.slug == "Mine" end,
    market = function(def) return def.slug == "Market" end,
    quarry = function(def) return def.slug == "Quarry" end,
    ox = function(def) return def.slug == "OxTether" end,
    pitchRig = function(def) return def.slug == "PitchRig" end,
    engineersGuild = function(def) return def.slug == "EngineersGuild" end,
    tunnelersGuild = function(def) return def.slug == "TunnelersGuild" end,
    stable = function(def) return def.slug == "Stable" end,
}

---@param world table FFI ECS World
---@param opts? table { ledger, civic, combat, siegeAI, faction, onStatusChange }
---@return table
function MissionSystem.new(world, opts)
    if not world then
        error("MissionSystem.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    return setmetatable({
        world = world,
        ledger = options.ledger,
        civic = options.civic,
        combat = options.combat,
        siegeAI = options.siegeAI,
        faction = options.faction or 1,
        onStatusChange = options.onStatusChange,

        activeSlug = nil,
        activeDef = nil,
        status = MissionSystem.STATUS.NONE,
        defeatReason = nil,
        elapsedTicks = 0,
        timeLimitTicks = 0,
        winOnAllWavesCleared = false,
        goals = {},
        lockedTokens = {},
        lockedTradeGoods = {},
        _flowBaseline = {},
        _savedProduced = {},
        _producedTotal = {},
        _hasSeenKeep = false,
        _hasSeenLord = false,
        _savedKills = 0,
        _startKills = 0,
        _startPlayerUnits = 0,
        _startPlayerUnitsKilled = 0,
        _playerUnitsLost = 0,
        _prevPlayerUnits = 0,
        _startPlayerStructs = 0,
        _startPlayerStructsLost = 0,
        _structuresLost = 0,
        _prevPlayerStructs = 0,
        _peakPopulation = 0,
        _startGoldEarned = 0,
        _startTaxGold = 0,
        _startTradeGold = 0,
        _endSnapshot = nil,
    }, MissionSystem)
end

local function populateTradeLocks(self, def)
    self.lockedTradeGoods = {}
    if not def then return end
    local lists = {
        def.lockedTradeResources,
        def.lockedTradeFood,
        def.lockedTradeWeapons,
        def.lockedTradeList,
    }
    for l = 1, #lists do
        local list = lists[l]
        if type(list) == "table" then
            for i = 1, #list do
                local key = list[i]
                if type(key) == "string" and key ~= "" then
                    self.lockedTradeGoods[key] = true
                end
            end
        end
    end
end

local function encodeKvTable(tbl)
    local keys = {}
    for k, v in pairs(tbl or {}) do
        if type(v) == "number" and v > 0 then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        parts[i] = k .. ":" .. tostring(floor(tbl[k]))
    end
    return table.concat(parts, ",")
end

local function decodeKvTable(str)
    local out = {}
    if type(str) ~= "string" or str == "" then
        return out
    end
    for pair in str:gmatch("[^,]+") do
        local k, v = pair:match("^([^:]+):(%-?%d+)$")
        if k and v then
            out[k] = max(0, floor(tonumber(v) or 0))
        end
    end
    return out
end

function MissionSystem:reset()
    self.activeSlug = nil
    self.activeDef = nil
    self.status = MissionSystem.STATUS.NONE
    self.defeatReason = nil
    self.elapsedTicks = 0
    self.timeLimitTicks = 0
    self.winOnAllWavesCleared = false
    self.goals = {}
    self.lockedTokens = {}
    self.lockedTradeGoods = {}
    self._flowBaseline = {}
    self._savedProduced = {}
    self._producedTotal = {}
    self._hasSeenKeep = false
    self._hasSeenLord = false
    self._savedKills = 0
    self._startKills = 0
    self._startPlayerUnits = 0
    self._startPlayerUnitsKilled = 0
    self._playerUnitsLost = 0
    self._prevPlayerUnits = 0
    self._startPlayerStructs = 0
    self._startPlayerStructsLost = 0
    self._structuresLost = 0
    self._prevPlayerStructs = 0
    self._peakPopulation = 0
    self._startGoldEarned = 0
    self._startTaxGold = 0
    self._startTradeGold = 0
    self._endSnapshot = nil
end

function MissionSystem:_snapshotFlowBaseline()
    self._flowBaseline = {}
    self._producedTotal = {}
    if not self.ledger then return end
    for id = 1, Variants.REGISTRY:count() do
        local fin = self.ledger:getFlow(id)
        self._flowBaseline[id] = fin
    end
end

function MissionSystem:_updateProducedTotals()
    local byPhys = {}
    for k, v in pairs(self._savedProduced) do
        byPhys[k] = v
    end
    if self.ledger then
        for id = 1, Variants.REGISTRY:count() do
            local fin = self.ledger:getFlow(id)
            local base = self._flowBaseline[id] or 0
            local delta = max(0, fin - base)
            local def = Variants.getById(id)
            if def and def.physicalResource and delta > 0 then
                byPhys[def.physicalResource] = (byPhys[def.physicalResource] or 0) + delta
            end
        end
    end
    self._producedTotal = byPhys
end

function MissionSystem:_countFactionStructures(slugFilter)
    local world = self.world
    local stPool = world.pools.Structure
    local fac = self.faction
    local targetId = slugFilter and Prefabs.REGISTRY:id(slugFilter) or nil
    local count = 0
    local maxKeepTier = 0
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if world:alive(eid) and stPool.data[i].faction == fac then
            local pid = stPool.data[i].prefab_id
            if targetId then
                if pid == targetId then count = count + 1 end
            else
                count = count + 1
            end
            local def = Prefabs.getById(pid)
            if def and def.keepTier and def.keepTier > maxKeepTier then
                maxKeepTier = def.keepTier
            end
        end
    end
    return count, maxKeepTier
end

function MissionSystem:_countFactionUnits()
    local world = self.world
    local uPool = world.pools.Unit
    local fac = self.faction
    local total = 0
    local hasLord = false
    for i = 0, uPool.count - 1 do
        local eid = uPool.denseToEid[i]
        if world:alive(eid) and uPool.data[i].faction == fac then
            total = total + 1
            if uPool.data[i].unit_type_id == LORD_TYPE_ID then
                hasLord = true
            end
        end
    end
    return total, hasLord
end

---Starts a campaign or raid-test mission from src/data/missions.lua.
---@return boolean ok, string|nil err
function MissionSystem:startMission(slug, opts)
    local def = MissionsData.getBySlug(slug)
    if not def then
        return false, "Unknown mission: " .. tostring(slug)
    end
    local options = opts or {}
    self:reset()
    self.activeSlug = slug
    self.activeDef = def
    self.status = MissionSystem.STATUS.ACTIVE
    self.winOnAllWavesCleared = def.winOnAllWavesCleared == true

    local years = tonumber(def.timeLimit) or 0
    if years > 0 then
        local monthTicks = (self.civic and self.civic.monthDurationTicks) or Civic.DEFAULT_MONTH_TICKS
        self.timeLimitTicks = floor(years * 12 * monthTicks)
    else
        self.timeLimitTicks = 0
    end

    -- Copy goals deterministically sorted by key.
    local keys = {}
    for k in pairs(def.goals or {}) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    for i = 1, #keys do
        local g = def.goals[keys[i]]
        self.goals[i] = {
            key = keys[i],
            resourceType = g.resourceType or "",
            taskResource = g.taskResource or "",
            taskText = g.taskText or "",
            taskValue = tonumber(g.taskValue) or 0,
            current = 0,
            done = false,
        }
    end

    -- Lock list
    local locked = def.lockedBuildings or {}
    for i = 1, #locked do
        self.lockedTokens[locked[i]] = true
    end
    populateTradeLocks(self, def)

    -- Baseline telemetry
    self:_snapshotFlowBaseline()
    self._savedKills = 0
    self._startKills = self.combat and (self.combat.enemyUnitsKilled or self.combat.killsCount or 0) or 0
    self._startPlayerUnitsKilled = self.combat and (self.combat.playerUnitsKilled or 0) or 0
    self._startPlayerStructsLost = self.combat and (self.combat.playerStructuresLost or 0) or 0
    local uCount, hasLord = self:_countFactionUnits()
    local sCount, maxTier = self:_countFactionStructures(nil)
    self._startPlayerUnits = uCount
    self._prevPlayerUnits = uCount
    self._startPlayerStructs = sCount
    self._prevPlayerStructs = sCount
    self._peakPopulation = uCount
    self._hasSeenKeep = maxTier > 0
    self._hasSeenLord = hasLord
    if self.civic then
        local ks = self.civic:ensureState(self.faction)
        self._startTaxGold = tonumber(ks.tax_gold_earned)
        self._startTradeGold = tonumber(ks.trade_gold_earned)
    end

    -- Wire SiegeAI for military / raid missions.
    if self.siegeAI then
        if def.waves and #def.waves > 0 then
            self.siegeAI:configureScripted(def, { seed = options.seed })
        else
            self.siegeAI:reset(options.seed)
        end
    end

    if self.onStatusChange then
        self.onStatusChange(self.status, nil, self:getTelemetry())
    end
    return true, nil
end

---Configures endless freebuild mode (optional escalating rival lord raids).
function MissionSystem:startFreebuildEndless(lordSlug, raidsEnabled, opts)
    local options = opts or {}
    self:reset()
    self.activeSlug = raidsEnabled and "freebuild_endless" or nil
    self.activeDef = nil
    self.status = raidsEnabled and MissionSystem.STATUS.ACTIVE or MissionSystem.STATUS.SANDBOX
    self.winOnAllWavesCleared = false
    self:_snapshotFlowBaseline()
    self._savedKills = 0
    self._startKills = self.combat and (self.combat.enemyUnitsKilled or self.combat.killsCount or 0) or 0
    self._startPlayerUnitsKilled = self.combat and (self.combat.playerUnitsKilled or 0) or 0
    self._startPlayerStructsLost = self.combat and (self.combat.playerStructuresLost or 0) or 0
    local uCount, hasLord = self:_countFactionUnits()
    local sCount, maxTier = self:_countFactionStructures(nil)
    self._startPlayerUnits = uCount
    self._prevPlayerUnits = uCount
    self._startPlayerStructs = sCount
    self._prevPlayerStructs = sCount
    self._peakPopulation = uCount
    self._hasSeenKeep = maxTier > 0
    self._hasSeenLord = hasLord

    if self.siegeAI then
        if raidsEnabled then
            self.siegeAI:configureEndless(lordSlug or Lords.DEFAULT_ID, options)
        else
            self.siegeAI:reset(options.seed)
        end
    end
    return true
end

function MissionSystem:isBuildingLocked(prefabSlug)
    if self.status == MissionSystem.STATUS.SANDBOX or not next(self.lockedTokens) then
        return false
    end
    local def = Prefabs.getBySlug(prefabSlug)
    if not def then
        return false
    end
    if self.lockedTokens[prefabSlug] then
        return true
    end
    for token in pairs(self.lockedTokens) do
        local pred = LOCK_ALIAS_PREDICATES[token]
        if pred and pred(def) then
            return true
        end
    end
    return false
end

function MissionSystem:isTradeLocked(variantDefOrSlug)
    if self.status == MissionSystem.STATUS.SANDBOX or not next(self.lockedTradeGoods) then
        return false
    end
    if type(variantDefOrSlug) == "table" then
        local slug = variantDefOrSlug.slug
        local phys = variantDefOrSlug.physicalResource
        return (slug ~= nil and self.lockedTradeGoods[slug] == true)
            or (phys ~= nil and self.lockedTradeGoods[phys] == true)
    elseif type(variantDefOrSlug) == "string" then
        if self.lockedTradeGoods[variantDefOrSlug] then
            return true
        end
        local id = Variants.resolveId(variantDefOrSlug)
        local def = id and Variants.getById(id) or nil
        if def and def.physicalResource and self.lockedTradeGoods[def.physicalResource] then
            return true
        end
    end
    return false
end

function MissionSystem:_evaluateGoal(g)
    local rt = g.resourceType
    local res = g.taskResource
    local cur = 0
    if rt == "resources" or rt == "food" or rt == "weapons" then
        local liveQty = self.ledger and self.ledger:getPhysicalQty(res) or 0
        local prodQty = self._producedTotal[res] or 0
        cur = max(liveQty, prodQty)
    elseif rt == "buildings" then
        cur = self:_countFactionStructures(res)
    elseif rt == "tier" then
        local _, maxTier = self:_countFactionStructures(nil)
        cur = maxTier
    elseif rt == "gold" then
        local ks = self.civic and self.civic:getState(self.faction) or nil
        cur = ks and tonumber(ks.gold) or 0
    elseif rt == "goldTax" then
        local ks = self.civic and self.civic:getState(self.faction) or nil
        cur = ks and max(0, tonumber(ks.tax_gold_earned) - self._startTaxGold) or 0
    elseif rt == "goldTrade" then
        local ks = self.civic and self.civic:getState(self.faction) or nil
        cur = ks and max(0, tonumber(ks.trade_gold_earned) - self._startTradeGold) or 0
    end
    g.current = max(g.current or 0, cur)
    g.done = g.done or (g.current >= g.taskValue)
    return g.done
end

function MissionSystem:_setOutcome(nextStatus, reason)
    if self.status ~= MissionSystem.STATUS.ACTIVE then
        return
    end
    self.status = nextStatus
    self.defeatReason = reason
    self._endSnapshot = self:getTelemetry()
    if self.onStatusChange then
        self.onStatusChange(nextStatus, reason, self._endSnapshot)
    end
end

function MissionSystem:continueInSandbox()
    if self.status ~= MissionSystem.STATUS.VICTORY then
        return false
    end
    self.status = MissionSystem.STATUS.SANDBOX
    self.lockedTokens = {}
    self.lockedTradeGoods = {}
    self.timeLimitTicks = 0
    self.winOnAllWavesCleared = false
    if self.siegeAI then
        self.siegeAI.enabled = false
    end
    return true
end

function MissionSystem:getTelemetry()
    if self._endSnapshot and (self.status == MissionSystem.STATUS.VICTORY or self.status == MissionSystem.STATUS.DEFEAT) then
        return self._endSnapshot
    end
    local aiSnap = self.siegeAI and self.siegeAI:getSnapshot() or nil
    local goalsDone = 0
    for i = 1, #self.goals do
        if self.goals[i].done then goalsDone = goalsDone + 1 end
    end
    local ks = self.civic and self.civic:getState(self.faction) or nil
    local lordSlug = (self.activeDef and self.activeDef.lordId)
        or (aiSnap and aiSnap.primaryLordSlug)
        or Lords.DEFAULT_ID
    local lord = Lords.getProfile(lordSlug)
    return {
        missionSlug = self.activeSlug or "freebuild",
        status = self.status,
        defeatReason = self.defeatReason,
        elapsedSeconds = self.elapsedTicks / SIM_HZ,
        timeLimitSeconds = self.timeLimitTicks > 0 and (self.timeLimitTicks / SIM_HZ) or 0,
        secondsRemaining = self.timeLimitTicks > 0 and max(0, (self.timeLimitTicks - self.elapsedTicks) / SIM_HZ) or 0,
        goalsDone = goalsDone,
        goalsTotal = #self.goals,
        goals = self.goals,
        wavesSpawned = aiSnap and aiSnap.wavesSpawned or 0,
        wavesCleared = aiSnap and aiSnap.wavesCleared or 0,
        wavesTotal = aiSnap and aiSnap.totalScriptedWaves or 0,
        activeEnemies = aiSnap and aiSnap.activeEnemies or 0,
        enemiesDefeated = self._savedKills + max(0, (self.combat and (self.combat.enemyUnitsKilled or self.combat.killsCount or 0) or 0) - self._startKills),
        playerUnitsLost = self._playerUnitsLost + (self.combat and max(0, (self.combat.playerUnitsKilled or 0) - self._startPlayerUnitsKilled) or 0),
        structuresLost = self._structuresLost + (self.combat and max(0, (self.combat.playerStructuresLost or 0) - self._startPlayerStructsLost) or 0),
        breaches = aiSnap and aiSnap.breachCount or 0,
        peakPopulation = self._peakPopulation,
        gold = ks and tonumber(ks.gold) or 0,
        taxGold = ks and max(0, tonumber(ks.tax_gold_earned) - self._startTaxGold) or 0,
        tradeGold = ks and max(0, tonumber(ks.trade_gold_earned) - self._startTradeGold) or 0,
        lord = lord,
        lordQuote = (lord and lord.lines) and (
            self.status == MissionSystem.STATUS.VICTORY and (lord.lines.defeat and lord.lines.defeat[1] or "")
            or self.status == MissionSystem.STATUS.DEFEAT and (lord.lines.victory and lord.lines.victory[1] or "")
            or (lord.lines.taunt and lord.lines.taunt[1] or "")
        ) or "",
    }
end

function MissionSystem:step(_dt, _tick)
    if self.status ~= MissionSystem.STATUS.ACTIVE then
        return
    end
    self.elapsedTicks = self.elapsedTicks + 1
    self:_updateProducedTotals()

    -- Track casualties & Keep/Lord presence.
    local uCount, hasLord = self:_countFactionUnits()
    if not self.combat and uCount < self._prevPlayerUnits then
        self._playerUnitsLost = self._playerUnitsLost + (self._prevPlayerUnits - uCount)
    end
    if uCount > self._peakPopulation then
        self._peakPopulation = uCount
    end
    self._prevPlayerUnits = uCount

    local sCount, maxTier = self:_countFactionStructures(nil)
    if not self.combat and sCount < self._prevPlayerStructs then
        self._structuresLost = self._structuresLost + (self._prevPlayerStructs - sCount)
    end
    self._prevPlayerStructs = sCount

    if maxTier > 0 then self._hasSeenKeep = true end
    if hasLord then self._hasSeenLord = true end

    -- Defeat checks (Keep destroyed or Lord slain once present).
    if self._hasSeenKeep and maxTier == 0 then
        self:_setOutcome(MissionSystem.STATUS.DEFEAT, "keep_destroyed")
        return
    end
    if self._hasSeenLord and not hasLord then
        self:_setOutcome(MissionSystem.STATUS.DEFEAT, "lord_killed")
        return
    end

    -- Evaluate all mission quest goals.
    local allGoalsDone = true
    for i = 1, #self.goals do
        if not self:_evaluateGoal(self.goals[i]) then
            allGoalsDone = false
        end
    end

    -- Check victory conditions.
    if self.activeDef ~= nil then
        local waveVictoryOk = true
        if self.winOnAllWavesCleared and self.siegeAI then
            local aiSnap = self.siegeAI:getSnapshot()
            waveVictoryOk = aiSnap.allScriptedSpawned and aiSnap.activeEnemies == 0
        end
        if allGoalsDone and waveVictoryOk and (#self.goals > 0 or self.winOnAllWavesCleared) then
            self:_setOutcome(MissionSystem.STATUS.VICTORY, nil)
            return
        end
    end

    -- Check time limit expiry.
    if self.timeLimitTicks > 0 and self.elapsedTicks >= self.timeLimitTicks then
        self:_setOutcome(MissionSystem.STATUS.DEFEAT, "time_expired")
    end
end

function MissionSystem:exportMeta()
    local doneFlags = {}
    local goalVals = {}
    for i = 1, #self.goals do
        doneFlags[i] = self.goals[i].done and "1" or "0"
        goalVals[i] = tostring(max(0, floor(self.goals[i].current or 0)))
    end
    local totalKills = self._savedKills + max(0, (self.combat and (self.combat.enemyUnitsKilled or self.combat.killsCount or 0) or 0) - self._startKills)
    local totalULost = self._playerUnitsLost + (self.combat and max(0, (self.combat.playerUnitsKilled or 0) - self._startPlayerUnitsKilled) or 0)
    local totalSLost = self._structuresLost + (self.combat and max(0, (self.combat.playerStructuresLost or 0) - self._startPlayerStructsLost) or 0)
    return {
        mission = self.activeSlug or "",
        mission_status = self.status,
        mission_elapsed = tostring(self.elapsedTicks),
        mission_defeat = self.defeatReason or "",
        mission_goals = table.concat(doneFlags, ""),
        mission_goal_vals = table.concat(goalVals, ","),
        mission_produced = encodeKvTable(self._producedTotal),
        mission_start_kills = tostring(totalKills),
        mission_start_tax = tostring(floor(self._startTaxGold)),
        mission_start_trade = tostring(floor(self._startTradeGold)),
        mission_seen_keep = self._hasSeenKeep and "1" or "0",
        mission_seen_lord = self._hasSeenLord and "1" or "0",
        mission_ulost = tostring(totalULost),
        mission_slost = tostring(totalSLost),
        mission_peak_pop = tostring(self._peakPopulation),
    }
end

function MissionSystem:importMeta(meta)
    self:reset()
    if type(meta) ~= "table" then return end
    local slug = meta.mission
    if type(slug) == "string" and slug ~= "" and slug ~= "freebuild_endless" then
        local def = MissionsData.getBySlug(slug)
        if def then
            self.activeSlug = slug
            self.activeDef = def
            self.winOnAllWavesCleared = def.winOnAllWavesCleared == true
            local years = tonumber(def.timeLimit) or 0
            local monthTicks = (self.civic and self.civic.monthDurationTicks) or Civic.DEFAULT_MONTH_TICKS
            self.timeLimitTicks = years > 0 and floor(years * 12 * monthTicks) or 0
            self.goals = {}
            local keys = {}
            for k in pairs(def.goals or {}) do keys[#keys + 1] = k end
            table.sort(keys)
            local doneStr = meta.mission_goals or ""
            local valParts = {}
            if type(meta.mission_goal_vals) == "string" and meta.mission_goal_vals ~= "" then
                for tok in meta.mission_goal_vals:gmatch("[^,]+") do
                    valParts[#valParts + 1] = max(0, floor(tonumber(tok) or 0))
                end
            end
            for i = 1, #keys do
                local g = def.goals[keys[i]]
                self.goals[i] = {
                    key = keys[i],
                    resourceType = g.resourceType or "",
                    taskResource = g.taskResource or "",
                    taskText = g.taskText or "",
                    taskValue = tonumber(g.taskValue) or 0,
                    current = valParts[i] or 0,
                    done = (doneStr:sub(i, i) == "1"),
                }
            end
            self.lockedTokens = {}
            local locked = def.lockedBuildings or {}
            for i = 1, #locked do
                self.lockedTokens[locked[i]] = true
            end
            populateTradeLocks(self, def)
        end
    elseif slug == "freebuild_endless" then
        self.activeSlug = "freebuild_endless"
        self.activeDef = nil
    end
    self.status = meta.mission_status or self.status
    self.elapsedTicks = floor(tonumber(meta.mission_elapsed) or 0)
    self.defeatReason = (meta.mission_defeat and meta.mission_defeat ~= "") and meta.mission_defeat or nil
    self._savedProduced = decodeKvTable(meta.mission_produced)
    self:_snapshotFlowBaseline()
    self._producedTotal = decodeKvTable(meta.mission_produced)
    self._savedKills = max(0, floor(tonumber(meta.mission_start_kills) or 0))
    self._startKills = self.combat and (self.combat.enemyUnitsKilled or self.combat.killsCount or 0) or 0
    self._startTaxGold = floor(tonumber(meta.mission_start_tax) or 0)
    self._startTradeGold = floor(tonumber(meta.mission_start_trade) or 0)
    self._hasSeenKeep = meta.mission_seen_keep == "1"
    self._hasSeenLord = meta.mission_seen_lord == "1"
    self._playerUnitsLost = max(0, floor(tonumber(meta.mission_ulost) or 0))
    self._structuresLost = max(0, floor(tonumber(meta.mission_slost) or 0))
    self._startPlayerUnitsKilled = self.combat and (self.combat.playerUnitsKilled or 0) or 0
    self._startPlayerStructsLost = self.combat and (self.combat.playerStructuresLost or 0) or 0
    self._peakPopulation = floor(tonumber(meta.mission_peak_pop) or 0)

    local uCount, hasLord = self:_countFactionUnits()
    local sCount, maxTier = self:_countFactionStructures(nil)
    self._prevPlayerUnits = uCount
    self._prevPlayerStructs = sCount
    if maxTier > 0 then self._hasSeenKeep = true end
    if hasLord then self._hasSeenLord = true end

    if self.status == MissionSystem.STATUS.VICTORY or self.status == MissionSystem.STATUS.DEFEAT then
        self._endSnapshot = self:getTelemetry()
    end
end

return MissionSystem
