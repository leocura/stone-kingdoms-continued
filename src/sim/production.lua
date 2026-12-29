-- Unified table-driven ProductionSystem executing src/data/recipes.lua across all workshops
-- (Windmill, Bakery, Brewery, TannerWorkshop, Fletcher, Poleturner, Blacksmith, Armorer, Inn)
-- and preservation-mode overrides on HunterHut, Orchard, and DairyFarm.
-- State machine: SEEK_INPUT -> FETCH_INPUT -> GO_WORKPLACE -> CRAFT_TICKS -> DELIVER_OUTPUT.
-- Zero Lua state, 100% authoritative FFI SK_Workshop/SK_Job timers & reservations. Zero _G mutations.

local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Recipes = require("src.data.recipes")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")
local Jobs = require("src.sim.jobs")
local Storage = require("src.sim.storage")
local Kinematics = require("src.sim.kinematics")

local STAGE = Jobs.STAGE
local floor, max = math.floor, math.max

local DAIRY_FARM_PREFAB_ID = Prefabs.REGISTRY:requireId("DairyFarm")
local BACKOFF_TICKS = 30

local Production = {}
Production.__index = Production

---@param world table FFI ECS World
---@param jobs table JobSystem
---@param storage table StorageSystem
---@param opts? table { faction, featureFlags }
---@return table
function Production.new(world, jobs, storage, opts)
    if not world then error("Production.new requires World", 2) end
    if not jobs then error("Production.new requires JobSystem", 2) end
    if not storage then error("Production.new requires StorageSystem", 2) end
    local options = opts or {}
    return setmetatable({
        world = world,
        jobs = jobs,
        storage = storage,
        faction = options.faction or 1,
        featureFlags = options.featureFlags or {},
    }, Production)
end

---Returns true if ProductionSystem owns execution of this workplace in its current mode.
function Production.handlesWorkplace(ws)
    if ws == nil then
        return false
    end
    local spec = Jobs.WORKPLACE_BY_PREFAB_ID[ws.prefab_id]
    if not spec then
        return false
    end
    if spec.kind == "workshop" then
        return true
    end
    -- Inn ale consumption & morale coverage are handled authoritatively by CivicSystem:processAleTick.
    return Jobs.isPreserveModeActive(ws.prefab_id, ws.active_mode)
end

local function isRecipeEnabled(self, r)
    if not r.featureFlag then
        return true
    end
    return self.featureFlags[r.featureFlag] == true
end

local function pickRecipeForWorkshop(self, fac, ws, reservedMap)
    local spec = Jobs.WORKPLACE_BY_PREFAB_ID[ws.prefab_id]
    if not spec then
        return nil, 0, 0
    end
    local modeSlug = Jobs.getModeSlug(ws.prefab_id, ws.active_mode)
    local list = Recipes.getForWorkplace(spec.prefabSlug)
    local best = nil
    local chosenVarId = 0
    local chosenQty = 0

    for i = 1, #list do
        local r = list[i]
        if isRecipeEnabled(self, r) and (r.kind == "workshop" or r.kind == "preservation" or r.kind == "service" or r.kind == "extended") then
            local modeMatch = (modeSlug == nil or r.mode == modeSlug)
                or (r.mode == nil and not (modeSlug == "dried_grain" and r.kind == "workshop"))
                or (modeSlug == "leatherArmor" and r.slug == "craft_leather_armor")
                or (modeSlug == "shield" and r.slug == "craft_iron_armor")
            if modeMatch then
                local canCraft = false
                local vid = 0
                local qty = 0
                if r.requiresCow then
                    -- Tanner draws raw hides staged by DairyFarm cows.
                    canCraft = true
                elseif #r.inputs == 0 then
                    canCraft = true
                else
                    local inp = r.inputs[1]
                    if inp.variantId then
                        local avail = self.storage:getTotalVariant(fac, inp.variantId) - (reservedMap[inp.variantId] or 0)
                        if avail >= inp.qty then
                            canCraft = true
                            vid = inp.variantId
                            qty = inp.qty
                        end
                    elseif inp.categoryId then
                        local vars = Variants.BY_CATEGORY[inp.category]
                        if vars then
                            -- Sort candidates by policy (highest_morale for Inn ale, else lowest value)
                            local bestVar = 0
                            local bestScore = -1e9
                            for v = 1, #vars do
                                local candidateId = vars[v]
                                local vdef = Variants.getById(candidateId)
                                local avail = self.storage:getTotalVariant(fac, candidateId) - (reservedMap[candidateId] or 0)
                                if vdef and avail >= inp.qty then
                                    local score = (inp.policy == "highest_morale") and (vdef.morale or 0) or -(vdef.baseValue or 0)
                                    if score > bestScore or (score == bestScore and candidateId < bestVar) then
                                        bestScore = score
                                        bestVar = candidateId
                                    end
                                end
                            end
                            if bestVar ~= 0 then
                                canCraft = true
                                vid = bestVar
                                qty = inp.qty
                            end
                        end
                    end
                end
                if canCraft then
                    if not best or (r.priority or 99) < (best.priority or 99) then
                        best = r
                        chosenVarId = vid
                        chosenQty = qty
                    end
                end
            end
        end
    end
    return best, chosenVarId, chosenQty
end

local function findDairyFarmWithHides(world, fac, fromGx, fromGy)
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local posPool = world.pools.Position
    local bestEid = 0
    local bestD2 = 1e18
    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local ws = wsPool.data[i]
            if ws.prefab_id == DAIRY_FARM_PREFAB_ID and ws.staged_qty > 0 then
                local st = stPool:get(eid)
                if st ~= nil and st.faction == fac then
                    local pos = posPool:get(eid)
                    local d2 = 0
                    if pos ~= nil then
                        local dx = pos.gx - fromGx
                        local dy = pos.gy - fromGy
                        d2 = dx * dx + dy * dy
                    end
                    if d2 < bestD2 or (d2 == bestD2 and eid < bestEid) then
                        bestD2 = d2
                        bestEid = eid
                    end
                end
            end
        end
    end
    return bestEid
end

local function startCrafting(self, fac, wpEid, ws, wEid, job, recipe)
    local duration = self.jobs:scaleTicks(fac, recipe.craftTicks)
    ws.recipe_id = recipe.id
    ws.timer_ticks = 0
    ws.duration_ticks = duration
    ws.stage = STAGE.CRAFT_TICKS
    job.stage = STAGE.CRAFT_TICKS
    job.carry_qty = 0
    job.carry_variant_id = 0
    job.flags = bit.band(job.flags, bit.bnot(FfiDefs.JOB_FLAG_CARRY_INPUT))
    job.target_eid = wpEid
    job.timer_ticks = 0
    self.jobs:stopMotion(wEid)
    self.jobs:setWorkplaceVisualWorking(wpEid, true)
end

local function assignOutputDelivery(self, fac, wpEid, ws, wEid, job, recipe)
    if not recipe.outputs or #recipe.outputs == 0 then
        ws.stage = STAGE.IDLE
        job.stage = STAGE.SEEK_INPUT
        job.target_eid = 0
        job.timer_ticks = 0
        return
    end
    local primaryOut = recipe.outputs[1]
    local outDef = Variants.getById(primaryOut.variantId)
    if not outDef then
        ws.stage = STAGE.IDLE
        job.stage = STAGE.SEEK_INPUT
        return
    end
    -- Deposit any secondary recipe outputs (e.g. beeswax alongside honey) directly.
    for oi = 2, #recipe.outputs do
        local sec = recipe.outputs[oi]
        if sec.variantId and sec.qty and sec.qty > 0 then
            self.storage:depositVariant(fac, sec.variantId, sec.qty)
        end
    end
    job.carry_variant_id = primaryOut.variantId
    job.carry_qty = primaryOut.qty
    job.flags = bit.band(job.flags, bit.bnot(FfiDefs.JOB_FLAG_CARRY_INPUT))
    job.stage = STAGE.DELIVER_OUTPUT
    ws.stage = STAGE.DELIVER_OUTPUT

    local pos = self.world.pools.Position:get(wEid)
    local gx = pos ~= nil and pos.gx or 0
    local gy = pos ~= nil and pos.gy or 0
    local padEid = self.jobs:findNearestPadWithFreeSpace(fac, outDef.physicalResource, gx, gy)
    if padEid ~= 0 then
        job.target_eid = padEid
        self.jobs:pathToEntity(wEid, padEid)
    else
        job.target_eid = 0
        job.timer_ticks = BACKOFF_TICKS
    end
    local _ = wpEid
end

function Production:stepWorkplace(fac, wpEid, ws, reservedMap)
    if ws.sleeping ~= 0 then
        return
    end
    local wEid = ws.worker_eid
    if wEid == 0 or not self.world:alive(wEid) then
        return
    end
    local job = self.world.pools.Job:get(wEid)
    if job == nil or job.workplace_eid ~= wpEid then
        return
    end
    local pos = self.world.pools.Position:get(wEid)
    local mot = self.world.pools.Motion:get(wEid)
    if pos == nil then
        return
    end

    -- Wait during deterministic retry backoff
    if job.timer_ticks > 0 and job.stage ~= STAGE.CRAFT_TICKS then
        job.timer_ticks = job.timer_ticks - 1
        return
    end

    local stage = job.stage
    if stage == STAGE.IDLE or stage == STAGE.SEEK_INPUT then
        local recipe, inpVarId, inpQty = pickRecipeForWorkshop(self, fac, ws, reservedMap)
        if not recipe then
            job.stage = STAGE.SEEK_INPUT
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        ws.recipe_id = recipe.id
        if recipe.requiresCow then
            local farmEid = findDairyFarmWithHides(self.world, fac, pos.gx, pos.gy)
            if farmEid == 0 then
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            job.target_eid = farmEid
            job.stage = STAGE.FETCH_INPUT
            job.flags = bit.bor(job.flags, FfiDefs.JOB_FLAG_CARRY_INPUT)
            ws.stage = STAGE.FETCH_INPUT
            self.jobs:pathToEntity(wEid, farmEid)
        elseif inpVarId ~= 0 and inpQty > 0 then
            local padEid = self.jobs:findNearestPadWithVariant(fac, inpVarId, pos.gx, pos.gy, inpQty)
            if padEid == 0 then
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            ws.reserved_variant_id = inpVarId
            ws.reserved_qty = inpQty
            ws.flags = bit.bor(ws.flags, FfiDefs.WORKSHOP_FLAG_INPUT_RESERVED)
            reservedMap[inpVarId] = (reservedMap[inpVarId] or 0) + inpQty
            job.target_eid = padEid
            job.stage = STAGE.FETCH_INPUT
            ws.stage = STAGE.FETCH_INPUT
            self.jobs:pathToEntity(wEid, padEid)
        else
            job.target_eid = wpEid
            job.stage = STAGE.GO_WORKPLACE
            ws.stage = STAGE.GO_WORKPLACE
            self.jobs:pathToEntity(wEid, wpEid)
        end

    elseif stage == STAGE.FETCH_INPUT then
        local recipe = Recipes.getById(ws.recipe_id)
        if not recipe then
            self.jobs:clearWorkplaceReservation(wpEid)
            job.stage = STAGE.SEEK_INPUT
            return
        end
        local targetEid = job.target_eid
        if targetEid == 0 or not self.world:alive(targetEid) then
            self.jobs:clearWorkplaceReservation(wpEid)
            job.stage = STAGE.SEEK_INPUT
            job.timer_ticks = BACKOFF_TICKS
            return
        end
        if not self.jobs:isArrivedAtEntity(wEid, targetEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, targetEid) then
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end

        if recipe.requiresCow then
            local farmWs = self.world.pools.Workshop:get(targetEid)
            if farmWs == nil or farmWs.staged_qty <= 0 then
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            farmWs.staged_qty = farmWs.staged_qty - 1
            job.carry_qty = 1
            job.carry_variant_id = 0
            job.stage = STAGE.GO_WORKPLACE
            job.target_eid = wpEid
            ws.stage = STAGE.GO_WORKPLACE
            self.jobs:pathToEntity(wEid, wpEid)
        else
            local varId = ws.reserved_variant_id
            local qty = ws.reserved_qty
            self.jobs:clearWorkplaceReservation(wpEid)
            if (#recipe.inputs > 0) and (varId == 0 or qty <= 0) then
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            if varId == 0 or qty <= 0 then
                job.stage = STAGE.GO_WORKPLACE
                job.target_eid = wpEid
                ws.stage = STAGE.GO_WORKPLACE
                self.jobs:pathToEntity(wEid, wpEid)
                return
            end
            if self.storage:getPadVariantQty(targetEid, varId) < qty then
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            local got = self.storage:withdrawVariantExact(fac, varId, qty, {
                preferredPadEid = targetEid,
                gx = pos.gx,
                gy = pos.gy,
            })
            if got < qty then
                if got > 0 then
                    self.storage:depositVariant(fac, varId, got, { skipFlow = true })
                end
                job.stage = STAGE.SEEK_INPUT
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            job.carry_variant_id = varId
            job.carry_qty = got
            job.stage = STAGE.GO_WORKPLACE
            job.target_eid = wpEid
            ws.stage = STAGE.GO_WORKPLACE
            self.jobs:pathToEntity(wEid, wpEid)
        end

    elseif stage == STAGE.GO_WORKPLACE then
        local recipe = Recipes.getById(ws.recipe_id)
        if not recipe then
            job.stage = STAGE.SEEK_INPUT
            return
        end
        if not self.jobs:isArrivedAtEntity(wEid, wpEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, wpEid) then
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        startCrafting(self, fac, wpEid, ws, wEid, job, recipe)

    elseif stage == STAGE.CRAFT_TICKS then
        local recipe = Recipes.getById(ws.recipe_id)
        if not recipe then
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            job.stage = STAGE.SEEK_INPUT
            return
        end
        ws.timer_ticks = ws.timer_ticks + 1
        if ws.timer_ticks >= max(1, ws.duration_ticks) then
            ws.timer_ticks = 0
            self.jobs:setWorkplaceVisualWorking(wpEid, false)
            assignOutputDelivery(self, fac, wpEid, ws, wEid, job, recipe)
        end

    elseif stage == STAGE.DELIVER_OUTPUT then
        if job.carry_qty <= 0 or job.carry_variant_id == 0 then
            ws.stage = STAGE.IDLE
            job.stage = STAGE.SEEK_INPUT
            return
        end
        local outDef = Variants.getById(job.carry_variant_id)
        if not outDef then
            job.carry_qty = 0
            job.carry_variant_id = 0
            ws.stage = STAGE.IDLE
            job.stage = STAGE.SEEK_INPUT
            return
        end
        local padEid = job.target_eid
        if padEid == 0 or not self.world:alive(padEid)
            or self.storage:getPadFreeForPhysical(padEid, outDef.physicalResource) <= 0 then
            padEid = self.jobs:findNearestPadWithFreeSpace(fac, outDef.physicalResource, pos.gx, pos.gy)
            if padEid == 0 then
                job.target_eid = 0
                job.timer_ticks = BACKOFF_TICKS
                return
            end
            job.target_eid = padEid
            self.jobs:pathToEntity(wEid, padEid)
        end
        if not self.jobs:isArrivedAtEntity(wEid, padEid, 1) then
            if mot ~= nil and (mot.state == Kinematics.STATE_IDLE or mot.state == Kinematics.STATE_BLOCKED) then
                if not self.jobs:pathToEntity(wEid, padEid) then
                    job.timer_ticks = BACKOFF_TICKS
                end
            end
            return
        end
        local deposited, rem = self.storage:depositVariant(fac, job.carry_variant_id, job.carry_qty, {
            preferredPadEid = padEid,
            gx = pos.gx,
            gy = pos.gy,
        })
        if deposited > 0 then
            job.carry_qty = rem
        end
        if job.carry_qty <= 0 then
            job.carry_variant_id = 0
            job.target_eid = 0
            job.stage = STAGE.SEEK_INPUT
            ws.stage = STAGE.IDLE
        else
            job.target_eid = 0
            job.timer_ticks = BACKOFF_TICKS
        end
    end
end

---Convenience helper for UI panels to change a workshop's weapon/preserve/crop mode.
function Production:setWorkplaceMode(workplaceEid, modeSlugOrIdx)
    return self.jobs:setWorkplaceMode(workplaceEid, modeSlugOrIdx)
end

---Steps all crafting/service/preservation workshops deterministically by one 30 Hz tick.
function Production:step(_dt, _tick, faction)
    local fac = faction or self.faction
    local world = self.world
    local wsPool = world.pools.Workshop
    local stPool = world.pools.Structure
    local reservedMap = self.jobs:collectReservations(fac)

    local eids = {}
    for i = 0, wsPool.count - 1 do
        local eid = wsPool.denseToEid[i]
        if world:alive(eid) then
            local st = stPool:get(eid)
            if st ~= nil and st.faction == fac and Production.handlesWorkplace(wsPool.data[i]) then
                eids[#eids + 1] = eid
            end
        end
    end
    table.sort(eids)

    for i = 1, #eids do
        local wpEid = eids[i]
        local ws = wsPool:get(wpEid)
        if ws ~= nil then
            self:stepWorkplace(fac, wpEid, ws, reservedMap)
        end
    end
end

Production.STORAGE = Storage
Production.BACKOFF_TICKS = BACKOFF_TICKS
Production.floor = floor

return Production
