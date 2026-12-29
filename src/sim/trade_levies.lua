-- TradeAndLevySystem: Classic Market buy/sell, Neighboring FiefTradeNetwork dynamic pricing,
-- and Crown Feudal Levies. All authoritative fief stocks, prices, reputations, and levy records
-- live inside SK_FiefState and SK_LevyState FFI pools (auto-saved by SKV2).
-- Every purchase is strictly rollback-safe when physical StoragePads are full.
-- Zero _G mutations.

local FfiDefs = require("src.ecs.ffi_defs")
local Variants = require("src.data.variants")
local Prefabs = require("src.data.prefabs")
local Storage = require("src.sim.storage")

local floor, min, max = math.floor, math.min, math.max

local FIEF_SLOTS = FfiDefs.FIEF_MAX_STOCK_SLOTS
local LEVY_SLOTS = FfiDefs.LEVY_MAX_REQ_SLOTS

local TradeLevies = {}
TradeLevies.__index = TradeLevies

TradeLevies.LEVY_STATUS = {
    INACTIVE = 0,
    ACTIVE = 1,
    FULFILLED = 2,
    FAILED = 3,
}

TradeLevies.DEFAULT_LEVY_INTERVAL_TICKS = 30 * 180 -- every 3 sim minutes

local function resolveVariantDef(variantOrPhys)
    if type(variantOrPhys) == "number" then
        return Variants.getById(variantOrPhys)
    elseif type(variantOrPhys) == "string" then
        local id = Variants.resolveId(variantOrPhys)
        return id and Variants.getById(id) or nil
    end
    return nil
end

local function isInList(list, value)
    if not list then return false end
    for i = 1, #list do
        if list[i] == value then
            return true
        end
    end
    return false
end

---@param world table FFI ECS World
---@param storage table StorageSystem
---@param civic table CivicSystem
---@param opts? table { faction, requireMarket, autoLevies, levyIntervalTicks, levyDeadlineTicks }
---@return table
function TradeLevies.new(world, storage, civic, opts)
    if not world then error("TradeLevies.new requires World", 2) end
    if not storage then error("TradeLevies.new requires StorageSystem", 2) end
    if not civic then error("TradeLevies.new requires CivicSystem", 2) end
    local options = opts or {}
    return setmetatable({
        world = world,
        storage = storage,
        civic = civic,
        faction = options.faction or 1,
        requireMarket = options.requireMarket ~= false,
        autoLevies = options.autoLevies == true,
        levyIntervalTicks = options.levyIntervalTicks or TradeLevies.DEFAULT_LEVY_INTERVAL_TICKS,
        levyDeadlineTicks = options.levyDeadlineTicks or (30 * 240),
        lockedTradeCheck = options.lockedTradeCheck,
    }, TradeLevies)
end

function TradeLevies:setLockedTradeCheck(fn)
    self.lockedTradeCheck = fn
end

function TradeLevies:_isLocked(def)
    if not self.lockedTradeCheck or not def then
        return false
    end
    return self.lockedTradeCheck(def) == true
end

function TradeLevies:hasMarket(faction)
    if not self.requireMarket then
        return true
    end
    local fac = faction or self.faction
    local marketId = Prefabs.REGISTRY:requireId("Market")
    local stPool = self.world.pools.Structure
    for i = 0, stPool.count - 1 do
        local eid = stPool.denseToEid[i]
        if self.world:alive(eid) then
            local st = stPool.data[i]
            if st.faction == fac and st.prefab_id == marketId then
                return true
            end
        end
    end
    return false
end

---Canonical classic Market unit buy price for a variant or physical slug.
function TradeLevies.getMarketBuyPrice(variantOrPhys)
    local def = resolveVariantDef(variantOrPhys)
    if not def then return 0 end
    local canonical = Variants.GOOD_PRICES[def.physicalResource]
    if canonical then
        return max(1, canonical.gold)
    end
    return max(1, floor((def.baseValue or 5) * 4 + 0.5))
end

---Canonical classic Market unit sell price (50% of buy price, min 1).
function TradeLevies.getMarketSellPrice(variantOrPhys)
    local buy = TradeLevies.getMarketBuyPrice(variantOrPhys)
    return max(1, floor(buy * 0.5))
end

---Rollback-safe Market purchase directly into StoragePads.
---@return boolean ok, string|integer errOrCost
function TradeLevies:buyFromMarket(faction, variantOrPhys, qty)
    local fac = faction or self.faction
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return false, "Invalid quantity"
    end
    if not self:hasMarket(fac) then
        return false, "Requires a Market building"
    end
    local def = resolveVariantDef(variantOrPhys)
    if not def then
        return false, "Unknown good"
    end
    if self:_isLocked(def) then
        return false, def.name .. " trade is locked in this mission"
    end
    local totalCost = TradeLevies.getMarketBuyPrice(def.id) * amount
    local ks = self.civic:ensureState(fac)
    if ks.gold < totalCost then
        return false, "Insufficient gold"
    end
    if self.storage:getFreeCapacity(fac, def.id) < amount then
        return false, "Storage full for " .. def.name
    end

    local ok, _, err = self.storage:depositBatchTransactional(fac, { { variant = def.id, qty = amount } })
    if not ok then
        return false, err or "Storage full"
    end
    ks.gold = ks.gold - totalCost
    ks.total_gold_spent = ks.total_gold_spent + totalCost
    ks.trade_volume_total = ks.trade_volume_total + amount
    return true, totalCost
end

---Rollback-safe Market sale directly from StoragePads.
---@return boolean ok, string|integer errOrEarned
function TradeLevies:sellToMarket(faction, variantOrPhys, qty)
    local fac = faction or self.faction
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return false, "Invalid quantity"
    end
    if not self:hasMarket(fac) then
        return false, "Requires a Market building"
    end
    local isPhys = type(variantOrPhys) == "string" and Storage.PHYSICAL_PAD_KIND[variantOrPhys] ~= nil and Variants.DEFS[variantOrPhys] == nil
    local def = resolveVariantDef(variantOrPhys)
    if not def then
        return false, "Unknown good"
    end
    if self:_isLocked(def) then
        return false, def.name .. " trade is locked in this mission"
    end

    local earned = TradeLevies.getMarketSellPrice(def.id) * amount
    local taken
    if isPhys then
        taken = self.storage:withdrawPhysical(fac, variantOrPhys, amount, Storage.POLICY.LOWEST_VALUE)
    else
        taken = self.storage:withdrawVariantExact(fac, def.id, amount)
    end
    if taken < amount then
        return false, "Insufficient " .. def.name .. " in storage"
    end

    local ks = self.civic:ensureState(fac)
    ks.gold = ks.gold + earned
    ks.trade_gold_earned = ks.trade_gold_earned + earned
    ks.trade_volume_total = ks.trade_volume_total + amount
    return true, earned
end

-- === Neighboring FiefTradeNetwork (backed by SK_FiefState FFI pool) ===

function TradeLevies:ensureFiefs(faction)
    local fac = faction or self.faction
    local pool = self.world.pools.FiefState
    local present = {}
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if self.world:alive(eid) and pool.data[i].faction == fac then
            present[pool.data[i].fief_idx] = eid
        end
    end
    for idx = 1, #Variants.DEFAULT_FIEFS do
        if not present[idx] then
            local src = Variants.DEFAULT_FIEFS[idx]
            local eid = self.world:create()
            local fs = self.world:add("FiefState", eid)
            fs.fief_idx = idx
            fs.faction = fac
            fs.price_mod_bp = floor((src.priceModifier or 1.0) * 10000 + 0.5)
            fs.reputation = 50
            fs.cooldown_ticks = 0
            fs.flags = 0

            local keys = {}
            for vSlug, q in pairs(src.stock or {}) do
                if q > 0 then keys[#keys + 1] = vSlug end
            end
            table.sort(keys)
            local sIdx = 0
            for k = 1, #keys do
                if sIdx >= FIEF_SLOTS then break end
                local vid = Variants.resolveId(keys[k])
                if vid then
                    fs.stock_variant_id[sIdx] = vid
                    fs.stock_qty[sIdx] = min(65535, floor(src.stock[keys[k]]))
                    sIdx = sIdx + 1
                end
            end
            present[idx] = eid
        end
    end
    return present
end

function TradeLevies:findFiefState(faction, fiefIdx)
    local fac = faction or self.faction
    local pool = self.world.pools.FiefState
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if self.world:alive(eid) and pool.data[i].faction == fac and pool.data[i].fief_idx == fiefIdx then
            return pool.data[i], eid
        end
    end
    return nil, 0
end

local function fiefStockFindSlot(fs, variantId)
    local empty = -1
    for s = 0, FIEF_SLOTS - 1 do
        if fs.stock_variant_id[s] == variantId then
            return s, true
        elseif empty < 0 and (fs.stock_variant_id[s] == 0 or fs.stock_qty[s] == 0) then
            empty = s
        end
    end
    return empty, false
end

function TradeLevies.computeFiefUnitPrice(fiefDef, fs, variantId, isBuy)
    local def = Variants.getById(variantId)
    if not def or not fiefDef then return 0 end
    local base = TradeLevies.getMarketBuyPrice(variantId)
    local mod = (tonumber(fs.price_mod_bp) or 10000) / 10000.0
    local repDiscount = 1.0 - (max(0, min(100, tonumber(fs.reputation) or 50)) - 50) * 0.002

    if isBuy then
        if def.category == fiefDef.specialty then
            mod = mod * 0.85
        elseif isInList(fiefDef.demand, def.category) then
            mod = mod * 1.25
        end
        return max(1, floor(base * mod * repDiscount + 0.5))
    else
        local sellBase = base * 0.55
        if isInList(fiefDef.demand, def.category) then
            sellBase = base * 0.78
        elseif def.category == fiefDef.specialty then
            sellBase = base * 0.45
        end
        return max(1, floor(sellBase * mod * (2.0 - repDiscount) + 0.5))
    end
end

---Rollback-safe purchase from a neighboring fief caravan directly into player StoragePads.
---@return boolean ok, string|integer errOrCost
function TradeLevies:buyFromFief(faction, fiefIdx, variantOrSlug, qty)
    local fac = faction or self.faction
    self:ensureFiefs(fac)
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return false, "Invalid quantity"
    end
    local fiefDef = Variants.DEFAULT_FIEFS[fiefIdx]
    local fs = self:findFiefState(fac, fiefIdx)
    if not fiefDef or not fs then
        return false, "Unknown fief"
    end
    local def = resolveVariantDef(variantOrSlug)
    if not def then
        return false, "Unknown good"
    end
    if self:_isLocked(def) then
        return false, def.name .. " trade is locked in this mission"
    end

    local slotIdx, found = fiefStockFindSlot(fs, def.id)
    if not found or fs.stock_qty[slotIdx] < amount then
        return false, fiefDef.name .. " lacks sufficient " .. def.name
    end

    local unitPrice = TradeLevies.computeFiefUnitPrice(fiefDef, fs, def.id, true)
    local totalCost = unitPrice * amount
    local ks = self.civic:ensureState(fac)
    if ks.gold < totalCost then
        return false, "Insufficient gold"
    end

    -- Transactional deposit into physical pads; rolls back cleanly if pads cannot fit all units.
    local ok, _, err = self.storage:depositBatchTransactional(fac, { { variant = def.id, qty = amount } })
    if not ok then
        return false, err or "Storage full"
    end

    fs.stock_qty[slotIdx] = fs.stock_qty[slotIdx] - amount
    if fs.stock_qty[slotIdx] == 0 then
        fs.stock_variant_id[slotIdx] = 0
    end
    fs.price_mod_bp = min(16000, fs.price_mod_bp + 120)
    fs.reputation = min(100, fs.reputation + 1)
    ks.gold = ks.gold - totalCost
    ks.total_gold_spent = ks.total_gold_spent + totalCost
    ks.trade_volume_total = ks.trade_volume_total + amount
    return true, totalCost
end

---Rollback-safe sale from player StoragePads to a neighboring fief.
---@return boolean ok, string|integer errOrEarned
function TradeLevies:sellToFief(faction, fiefIdx, variantOrSlug, qty)
    local fac = faction or self.faction
    self:ensureFiefs(fac)
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return false, "Invalid quantity"
    end
    local fiefDef = Variants.DEFAULT_FIEFS[fiefIdx]
    local fs = self:findFiefState(fac, fiefIdx)
    if not fiefDef or not fs then
        return false, "Unknown fief"
    end
    local def = resolveVariantDef(variantOrSlug)
    if not def then
        return false, "Unknown good"
    end
    if self:_isLocked(def) then
        return false, def.name .. " trade is locked in this mission"
    end

    local slotIdx = fiefStockFindSlot(fs, def.id)
    if slotIdx < 0 then
        return false, fiefDef.name .. " warehouse is full"
    end

    local unitPrice = TradeLevies.computeFiefUnitPrice(fiefDef, fs, def.id, false)
    local earned = unitPrice * amount
    local taken = self.storage:withdrawVariantExact(fac, def.id, amount)
    if taken < amount then
        return false, "Insufficient " .. def.name .. " in storage"
    end

    fs.stock_variant_id[slotIdx] = def.id
    fs.stock_qty[slotIdx] = min(65535, fs.stock_qty[slotIdx] + amount)
    fs.price_mod_bp = max(6500, fs.price_mod_bp - 80)
    fs.reputation = min(100, fs.reputation + 2)
    local ks = self.civic:ensureState(fac)
    ks.gold = ks.gold + earned
    ks.trade_gold_earned = ks.trade_gold_earned + earned
    ks.trade_volume_total = ks.trade_volume_total + amount
    return true, earned
end

function TradeLevies:getFiefSnapshots(faction)
    local fac = faction or self.faction
    self:ensureFiefs(fac)
    local out = {}
    for idx = 1, #Variants.DEFAULT_FIEFS do
        local fiefDef = Variants.DEFAULT_FIEFS[idx]
        local fs = self:findFiefState(fac, idx)
        local stockList = {}
        if fs then
            for s = 0, FIEF_SLOTS - 1 do
                local vid = fs.stock_variant_id[s]
                local qty = fs.stock_qty[s]
                if vid ~= 0 and qty > 0 then
                    local vdef = Variants.getById(vid)
                    if vdef then
                        stockList[#stockList + 1] = {
                            variantId = vid,
                            slug = vdef.slug,
                            name = vdef.name,
                            category = vdef.category,
                            qty = qty,
                            buyPrice = TradeLevies.computeFiefUnitPrice(fiefDef, fs, vid, true),
                            sellPrice = TradeLevies.computeFiefUnitPrice(fiefDef, fs, vid, false),
                        }
                    end
                end
            end
        end
        out[#out + 1] = {
            fiefIdx = idx,
            id = fiefDef.id,
            name = fiefDef.name,
            specialty = fiefDef.specialty,
            demand = fiefDef.demand,
            reputation = fs and tonumber(fs.reputation) or 50,
            priceModifier = fs and (tonumber(fs.price_mod_bp) / 10000.0) or 1.0,
            stock = stockList,
        }
    end
    return out
end

function TradeLevies:onMonthAdvance(faction)
    local fac = faction or self.faction
    self:ensureFiefs(fac)
    for idx = 1, #Variants.DEFAULT_FIEFS do
        local fiefDef = Variants.DEFAULT_FIEFS[idx]
        local fs = self:findFiefState(fac, idx)
        if fs then
            local targetBp = floor((fiefDef.priceModifier or 1.0) * 10000 + 0.5)
            if fs.price_mod_bp > targetBp then
                fs.price_mod_bp = max(targetBp, fs.price_mod_bp - 200)
            elseif fs.price_mod_bp < targetBp then
                fs.price_mod_bp = min(targetBp, fs.price_mod_bp + 200)
            end
            local stockKeys = {}
            for vSlug in pairs(fiefDef.stock or {}) do
                stockKeys[#stockKeys + 1] = vSlug
            end
            table.sort(stockKeys)
            for k = 1, #stockKeys do
                local vSlug = stockKeys[k]
                local baseQty = fiefDef.stock[vSlug]
                local vid = Variants.resolveId(vSlug)
                if vid then
                    local slotIdx = fiefStockFindSlot(fs, vid)
                    if slotIdx >= 0 and fs.stock_qty[slotIdx] < baseQty then
                        fs.stock_variant_id[slotIdx] = vid
                        fs.stock_qty[slotIdx] = min(baseQty, fs.stock_qty[slotIdx] + max(1, floor(baseQty * 0.25)))
                    end
                end
            end
        end
    end
end

-- === Crown Feudal Levies (backed by SK_LevyState FFI pool) ===

---Creates a Crown Feudal Levy entity in SK_LevyState.
---@param faction integer
---@param spec table { kind, requirements = { { variant = slugOrId, qty = n }, ... }, deadlineTick, issuedTick, rewardGold, penaltyFavor }
---@return integer eid
function TradeLevies:issueLevy(faction, spec)
    local fac = faction or self.faction
    local ks = self.civic:ensureState(fac)
    ks.levy_counter = ks.levy_counter + 1
    local eid = self.world:create()
    local lv = self.world:add("LevyState", eid)
    lv.id = ks.levy_counter
    lv.faction = fac
    lv.status = TradeLevies.LEVY_STATUS.ACTIVE
    lv.levy_kind = spec.kind or 1
    lv.issued_tick = floor(spec.issuedTick or 0)
    lv.deadline_tick = floor(spec.deadlineTick or (lv.issued_tick + self.levyDeadlineTicks))
    lv.reward_gold = max(0, floor(spec.rewardGold or 120))
    lv.penalty_favor = max(0, floor(spec.penaltyFavor or 10))

    local reqs = spec.requirements or {}
    local count = min(#reqs, LEVY_SLOTS)
    lv.req_count = count
    for i = 1, count do
        local r = reqs[i]
        local vid = r.variant and (type(r.variant) == "number" and r.variant or Variants.resolveId(r.variant)) or 0
        lv.req_variant_id[i - 1] = vid or 0
        lv.req_qty[i - 1] = max(0, floor(r.qty or 0))
        lv.req_delivered[i - 1] = 0
    end
    return eid
end

function TradeLevies:getLevies(faction)
    local fac = faction or self.faction
    local pool = self.world.pools.LevyState
    local list = {}
    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if self.world:alive(eid) and pool.data[i].faction == fac then
            local lv = pool.data[i]
            local reqs = {}
            for r = 0, lv.req_count - 1 do
                local vid = lv.req_variant_id[r]
                local vdef = Variants.getById(vid)
                reqs[#reqs + 1] = {
                    variantId = vid,
                    slug = vdef and vdef.slug or "",
                    name = vdef and vdef.name or "Unknown",
                    physicalResource = vdef and vdef.physicalResource or "",
                    qty = tonumber(lv.req_qty[r]),
                    delivered = tonumber(lv.req_delivered[r]),
                }
            end
            list[#list + 1] = {
                eid = eid,
                id = tonumber(lv.id),
                status = tonumber(lv.status),
                levyKind = tonumber(lv.levy_kind),
                issuedTick = tonumber(lv.issued_tick),
                deadlineTick = tonumber(lv.deadline_tick),
                rewardGold = tonumber(lv.reward_gold),
                penaltyFavor = tonumber(lv.penalty_favor),
                requirements = reqs,
            }
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

---All-or-nothing fulfillment of an active levy directly from StoragePads.
---@return boolean ok, string|nil err
function TradeLevies:fulfillLevy(faction, levyEid)
    local fac = faction or self.faction
    if not self.world:alive(levyEid) then
        return false, "Levy no longer exists"
    end
    local lv = self.world.pools.LevyState:get(levyEid)
    if lv == nil or lv.faction ~= fac or lv.status ~= TradeLevies.LEVY_STATUS.ACTIVE then
        return false, "Levy is not active"
    end

    -- Verify player holds every required good (by physical resource match) before mutating pads.
    for r = 0, lv.req_count - 1 do
        local vdef = Variants.getById(lv.req_variant_id[r])
        local need = lv.req_qty[r] - lv.req_delivered[r]
        if need > 0 then
            if not vdef or self.storage:getTotalPhysical(fac, vdef.physicalResource) < need then
                return false, "Missing " .. (vdef and vdef.name or "goods") .. " for levy"
            end
        end
    end

    local withdrawn = {}
    for r = 0, lv.req_count - 1 do
        local vdef = Variants.getById(lv.req_variant_id[r])
        local need = lv.req_qty[r] - lv.req_delivered[r]
        if need > 0 and vdef then
            local got, breakdown = self.storage:withdrawPhysical(fac, vdef.physicalResource, need, Storage.POLICY.LOWEST_VALUE)
            if got < need then
                for j = 1, #withdrawn do
                    self.storage:depositVariant(fac, withdrawn[j].variantId, withdrawn[j].qty, { skipFlow = true })
                end
                for j = 1, #breakdown do
                    self.storage:depositVariant(fac, breakdown[j].variantId, breakdown[j].qty, { skipFlow = true })
                end
                return false, "Storage withdrawal failed"
            end
            for j = 1, #breakdown do
                withdrawn[#withdrawn + 1] = breakdown[j]
            end
            lv.req_delivered[r] = lv.req_qty[r]
        end
    end

    lv.status = TradeLevies.LEVY_STATUS.FULFILLED
    local ks = self.civic:ensureState(fac)
    ks.gold = ks.gold + lv.reward_gold
    ks.royal_favor = min(100, ks.royal_favor + 10)
    return true, nil
end

---Checks levy deadlines and optionally auto-issues periodic Crown levies.
function TradeLevies:step(_dt, tick, faction)
    local fac = faction or self.faction
    local ks = self.civic:ensureState(fac)
    local pool = self.world.pools.LevyState
    local nowTick = floor(tick or 0)

    for i = 0, pool.count - 1 do
        local eid = pool.denseToEid[i]
        if self.world:alive(eid) then
            local lv = pool.data[i]
            if lv.faction == fac and lv.status == TradeLevies.LEVY_STATUS.ACTIVE and nowTick >= lv.deadline_tick then
                lv.status = TradeLevies.LEVY_STATUS.FAILED
                ks.royal_favor = max(-100, ks.royal_favor - lv.penalty_favor)
                ks.popularity_fp = max(0, ks.popularity_fp - 500)
            end
        end
    end

    if self.autoLevies then
        ks.levy_ticks = ks.levy_ticks + 1
        if ks.levy_ticks >= self.levyIntervalTicks then
            ks.levy_ticks = 0
            local idx = (ks.levy_counter % 3) + 1
            if idx == 1 then
                self:issueLevy(fac, {
                    kind = 1, issuedTick = nowTick, deadlineTick = nowTick + self.levyDeadlineTicks,
                    rewardGold = 150, penaltyFavor = 10,
                    requirements = { { variant = "rye_bread", qty = 10 } },
                })
            elseif idx == 2 then
                self:issueLevy(fac, {
                    kind = 2, issuedTick = nowTick, deadlineTick = nowTick + self.levyDeadlineTicks,
                    rewardGold = 180, penaltyFavor = 10,
                    requirements = { { variant = "pine_timber", qty = 12 }, { variant = "fieldstone", qty = 8 } },
                })
            else
                self:issueLevy(fac, {
                    kind = 3, issuedTick = nowTick, deadlineTick = nowTick + self.levyDeadlineTicks,
                    rewardGold = 240, penaltyFavor = 12,
                    requirements = { { variant = "spear", qty = 4 }, { variant = "bow", qty = 4 } },
                })
            end
        end
    end
end

return TradeLevies
