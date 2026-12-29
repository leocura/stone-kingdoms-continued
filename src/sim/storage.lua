-- Pad-authoritative FFI inventory engine over SK_StoragePad components.
-- Every resource, food (including preserved variants), strategic good (iron, pitch, hops),
-- and weapon lives strictly inside fixed StorageSlot[64] arrays on Stockpile, Granary,
-- and Armoury entities. Destroying a pad removes its exact stored goods with zero drift.
-- Zero _G mutations.

local ffi = require("ffi")
local bit = require("bit")
local FfiDefs = require("src.ecs.ffi_defs")
local Registry = require("src.core.registry")
local Variants = require("src.data.variants")

local rshift = bit.rshift
local floor, min, max = math.floor, math.min, math.max

local CHUNK_SHIFT = FfiDefs.CHUNK_SHIFT
local MAX_SLOTS = FfiDefs.STORAGE_PAD_MAX_SLOTS

local Storage = {}
Storage.__index = Storage

Storage.POLICY = {
    HIGHEST_SPOILAGE = FfiDefs.STORAGE_POLICY_HIGHEST_SPOILAGE,
    LOWEST_VALUE = FfiDefs.STORAGE_POLICY_LOWEST_VALUE,
    HIGHEST_MORALE = FfiDefs.STORAGE_POLICY_HIGHEST_MORALE,
    NEAREST_PAD = FfiDefs.STORAGE_POLICY_NEAREST_PAD,
}

-- Canonical ordered list of all 20 physical resource/food/weapon slugs
Storage.PHYSICAL_ORDER = {}
for i = 1, #Variants.RESOURCES do Storage.PHYSICAL_ORDER[#Storage.PHYSICAL_ORDER + 1] = Variants.RESOURCES[i] end
for i = 1, #Variants.FOODS do Storage.PHYSICAL_ORDER[#Storage.PHYSICAL_ORDER + 1] = Variants.FOODS[i] end
for i = 1, #Variants.WEAPONS do Storage.PHYSICAL_ORDER[#Storage.PHYSICAL_ORDER + 1] = Variants.WEAPONS[i] end

Storage.PHYSICAL_REGISTRY = Registry.new("physical_good", Storage.PHYSICAL_ORDER, { startId = 1 })

Storage.PHYSICAL_PAD_KIND = {}
Storage.PHYSICAL_PAD_CAP = {}
Storage.IS_FOOD_PHYSICAL = {}
Storage.IS_WEAPON_PHYSICAL = {}
Storage.IS_RESOURCE_PHYSICAL = {}

for i = 1, #Variants.RESOURCES do
    local s = Variants.RESOURCES[i]
    Storage.PHYSICAL_PAD_KIND[s] = "stockpile"
    Storage.PHYSICAL_PAD_CAP[s] = Variants.PAD_CAPACITIES.stockpile[s] or 0
    Storage.IS_RESOURCE_PHYSICAL[s] = true
end
for i = 1, #Variants.FOODS do
    local s = Variants.FOODS[i]
    Storage.PHYSICAL_PAD_KIND[s] = "granary"
    Storage.PHYSICAL_PAD_CAP[s] = Variants.PAD_CAPACITIES.granary[s] or 0
    Storage.IS_FOOD_PHYSICAL[s] = true
end
for i = 1, #Variants.WEAPONS do
    local s = Variants.WEAPONS[i]
    Storage.PHYSICAL_PAD_KIND[s] = "armoury"
    Storage.PHYSICAL_PAD_CAP[s] = Variants.PAD_CAPACITIES.armoury[s] or 0
    Storage.IS_WEAPON_PHYSICAL[s] = true
end

-- Exact legacy atlas pile quad prefixes, frame counts (matching Variants.PAD_CAPACITIES),
-- and deterministic isometric pad tile offsets (pure visual projection metadata).
Storage.PILE_QUAD_META = {
    -- Stockpile (5x5 pad)
    wood         = { prefix = "wood_stockpile",   maxFrame = 48, ox = 1, oy = 1 },
    stone        = { prefix = "stone_stockpile",  maxFrame = 48, ox = 3, oy = 1 },
    wheat        = { prefix = "wheat_stockpile",  maxFrame = 32, ox = 1, oy = 3 },
    iron         = { prefix = "iron_stockpile",   maxFrame = 48, ox = 3, oy = 3 },
    flour        = { prefix = "flour_stockpile",  maxFrame = 32, ox = 2, oy = 1 },
    hop          = { prefix = "hops_stockpile",   maxFrame = 16, ox = 2, oy = 2 },
    tar          = { prefix = "pitch_stockpile",  maxFrame = 16, ox = 2, oy = 3 },
    ale          = { prefix = "kegs_stockpile",   maxFrame = 16, ox = 3, oy = 2 },
    -- Granary (4x4 pad)
    apples       = { prefix = "apple_goods",      maxFrame = 8,  ox = 1, oy = 1 },
    bread        = { prefix = "bread_goods",      maxFrame = 32, ox = 2, oy = 1 },
    cheese       = { prefix = "cheese_goods",     maxFrame = 16, ox = 1, oy = 2 },
    meat         = { prefix = "meat_goods",       maxFrame = 16, ox = 2, oy = 2 },
    -- Armoury (4x4 pad)
    bow          = { prefix = "bow_goods",        maxFrame = 16, ox = 0, oy = 1 },
    crossbow     = { prefix = "crossbow_goods",   maxFrame = 16, ox = 1, oy = 1 },
    spear        = { prefix = "spear_goods",      maxFrame = 16, ox = 2, oy = 1 },
    pike         = { prefix = "pike_goods",       maxFrame = 16, ox = 3, oy = 1 },
    mace         = { prefix = "mace_goods",       maxFrame = 16, ox = 0, oy = 2 },
    sword        = { prefix = "sword_goods",      maxFrame = 16, ox = 1, oy = 2 },
    leatherArmor = { prefix = "leather_goods",    maxFrame = 16, ox = 2, oy = 2 },
    shield       = { prefix = "shield_goods",     maxFrame = 16, ox = 3, oy = 2 },
}

local function resolveVariantDef(variantOrSlug)
    if type(variantOrSlug) == "number" then
        return Variants.getById(variantOrSlug)
    elseif type(variantOrSlug) == "string" then
        local id = Variants.resolveId(variantOrSlug)
        return id and Variants.getById(id) or nil
    end
    return nil
end

local function resolvePadKindId(padKindOrId)
    if padKindOrId == nil then
        return nil
    end
    if type(padKindOrId) == "number" then
        return padKindOrId
    end
    return Variants.PAD_KIND_REGISTRY:id(padKindOrId)
end

local function resolveCategoryId(catOrSlug)
    if type(catOrSlug) == "number" then
        return catOrSlug
    end
    return Variants.CATEGORY_REGISTRY:id(catOrSlug)
end

local function getPadFaction(world, eid)
    local st = world.pools.Structure:get(eid)
    if st ~= nil then
        return st.faction
    end
    return 1
end

local function markPadChunkDirty(world, eid)
    local pos = world.pools.Position:get(eid)
    if pos ~= nil then
        world:markChunkDirty(rshift(pos.gx, CHUNK_SHIFT), rshift(pos.gy, CHUNK_SHIFT))
    end
end

local function padDistSq(world, eid, gx, gy)
    if gx == nil or gy == nil then
        return 0
    end
    local pos = world.pools.Position:get(eid)
    if pos == nil then
        return 0
    end
    local dx = pos.gx - gx
    local dy = pos.gy - gy
    return dx * dx + dy * dy
end

---@param world table FFI ECS World
---@param opts? table { ledger }
---@return table
function Storage.new(world, opts)
    if not world then
        error("Storage.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    return setmetatable({
        world = world,
        ledger = options.ledger,
        version = 1,
    }, Storage)
end

function Storage:setLedger(ledger)
    self.ledger = ledger
end

function Storage:bumpVersion()
    self.version = self.version + 1
    if self.ledger and self.ledger.markDirty then
        self.ledger:markDirty()
    end
end

---Returns deterministically ordered pad entity IDs matching faction and optional padKind.
---@param faction? integer Default 1
---@param padKindOrId? string|integer
---@return integer[]
function Storage:getPadEntityIds(faction, padKindOrId)
    local fac = faction or 1
    local wantKind = resolvePadKindId(padKindOrId)
    local world = self.world
    local padPool = world.pools.StoragePad
    local out = {}
    for i = 0, padPool.count - 1 do
        local eid = padPool.denseToEid[i]
        if world:alive(eid) then
            local pad = padPool.data[i]
            if (wantKind == nil or pad.pad_kind == wantKind) and getPadFaction(world, eid) == fac then
                out[#out + 1] = eid
            end
        end
    end
    table.sort(out)
    return out
end

function Storage:getPadCapacityForPhysical(padEid, physSlug)
    local pad = self.world.pools.StoragePad:get(padEid)
    if pad == nil then
        return 0
    end
    local kindSlug = Variants.PAD_KIND_REGISTRY:slug(pad.pad_kind)
    local caps = kindSlug and Variants.PAD_CAPACITIES[kindSlug]
    return (caps and caps[physSlug]) or 0
end

function Storage:getPadUsedForPhysical(padEid, physSlug)
    local pad = self.world.pools.StoragePad:get(padEid)
    if pad == nil then
        return 0
    end
    local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
    local used = 0
    for s = 0, cap - 1 do
        local slot = pad.slots[s]
        if slot.variant_id ~= 0 and slot.qty > 0 then
            local def = Variants.getById(slot.variant_id)
            if def and def.physicalResource == physSlug then
                used = used + slot.qty
            end
        end
    end
    return used
end

function Storage:getPadFreeForPhysical(padEid, physSlug)
    local cap = self:getPadCapacityForPhysical(padEid, physSlug)
    if cap <= 0 then
        return 0
    end
    return max(0, cap - self:getPadUsedForPhysical(padEid, physSlug))
end

function Storage:getPadVariantQty(padEid, variantOrSlug)
    local def = resolveVariantDef(variantOrSlug)
    local pad = self.world.pools.StoragePad:get(padEid)
    if not def or pad == nil then
        return 0
    end
    local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
    local total = 0
    for s = 0, cap - 1 do
        local slot = pad.slots[s]
        if slot.variant_id == def.id and slot.qty > 0 then
            total = total + slot.qty
        end
    end
    return total
end

function Storage:getPadContents(padEid)
    local pad = self.world.pools.StoragePad:get(padEid)
    if pad == nil then
        return {}
    end
    local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
    local items = {}
    for s = 0, cap - 1 do
        local slot = pad.slots[s]
        if slot.variant_id ~= 0 and slot.qty > 0 then
            local def = Variants.getById(slot.variant_id)
            items[#items + 1] = {
                slotIdx = s,
                variantId = slot.variant_id,
                slug = def and def.slug or "",
                name = def and def.name or "",
                physicalResource = def and def.physicalResource or "",
                category = def and def.category or "",
                qty = slot.qty,
                spoilBp = pad.spoil_bp[s],
            }
        end
    end
    return items
end

function Storage:getTotalVariant(faction, variantOrSlug)
    local def = resolveVariantDef(variantOrSlug)
    if not def then
        return 0
    end
    local pads = self:getPadEntityIds(faction, def.padKindId)
    local total = 0
    for i = 1, #pads do
        total = total + self:getPadVariantQty(pads[i], def.id)
    end
    return total
end

function Storage:getTotalCategory(faction, catOrSlug)
    local catId = resolveCategoryId(catOrSlug)
    if not catId then
        return 0
    end
    local pads = self:getPadEntityIds(faction, nil)
    local padPool = self.world.pools.StoragePad
    local total = 0
    for i = 1, #pads do
        local pad = padPool:get(pads[i])
        local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
        for s = 0, cap - 1 do
            local slot = pad.slots[s]
            if slot.variant_id ~= 0 and slot.qty > 0 then
                local def = Variants.getById(slot.variant_id)
                if def and def.categoryId == catId then
                    total = total + slot.qty
                end
            end
        end
    end
    return total
end

function Storage:getTotalPhysical(faction, physSlug)
    local kindSlug = Storage.PHYSICAL_PAD_KIND[physSlug]
    if not kindSlug then
        return 0
    end
    local pads = self:getPadEntityIds(faction, kindSlug)
    local total = 0
    for i = 1, #pads do
        total = total + self:getPadUsedForPhysical(pads[i], physSlug)
    end
    return total
end

function Storage:getTotalCapacity(faction, physSlug)
    local kindSlug = Storage.PHYSICAL_PAD_KIND[physSlug]
    if not kindSlug then
        return 0
    end
    local pads = self:getPadEntityIds(faction, kindSlug)
    local total = 0
    for i = 1, #pads do
        total = total + self:getPadCapacityForPhysical(pads[i], physSlug)
    end
    return total
end

function Storage:getFreeCapacity(faction, variantOrPhysSlug)
    local physSlug = Storage.PHYSICAL_PAD_KIND[variantOrPhysSlug] and variantOrPhysSlug or nil
    if not physSlug then
        local def = resolveVariantDef(variantOrPhysSlug)
        physSlug = def and def.physicalResource or nil
    end
    if not physSlug then
        return 0
    end
    local used = self:getTotalPhysical(faction, physSlug)
    local cap = self:getTotalCapacity(faction, physSlug)
    return max(0, cap - used)
end

local function snapshotPad(padPool, padEid)
    local pad = padPool:get(padEid)
    if pad == nil then
        return nil
    end
    local copy = ffi.new("SK_StoragePad")
    ffi.copy(copy, pad, ffi.sizeof("SK_StoragePad"))
    return copy
end

local function restorePad(padPool, padEid, snap)
    local pad = padPool:get(padEid)
    if pad ~= nil and snap ~= nil then
        ffi.copy(pad, snap, ffi.sizeof("SK_StoragePad"))
    end
end

local function depositIntoSinglePad(pad, variantId, qty, freeLimit)
    local toAdd = min(qty, freeLimit)
    if toAdd <= 0 then
        return 0
    end
    local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
    local emptyIdx = -1
    for s = 0, cap - 1 do
        local slot = pad.slots[s]
        if slot.variant_id == variantId and slot.qty > 0 then
            local room = 65535 - slot.qty
            local put = min(toAdd, room)
            slot.qty = slot.qty + put
            return put
        elseif emptyIdx < 0 and (slot.variant_id == 0 or slot.qty == 0) then
            emptyIdx = s
        end
    end
    if emptyIdx >= 0 then
        pad.slots[emptyIdx].variant_id = variantId
        pad.slots[emptyIdx].qty = toAdd
        pad.spoil_bp[emptyIdx] = 0
        return toAdd
    end
    return 0
end

local function orderPads(self, pads, opts)
    local options = opts or {}
    local pref = options.preferredPadEid
    local gx, gy = options.gx, options.gy
    local world = self.world

    table.sort(pads, function(a, b)
        if pref and pref ~= 0 then
            if a == pref and b ~= pref then return true end
            if b == pref and a ~= pref then return false end
        end
        if gx ~= nil and gy ~= nil then
            local da = padDistSq(world, a, gx, gy)
            local db = padDistSq(world, b, gx, gy)
            if da ~= db then
                return da < db
            end
        end
        return a < b
    end)
    return pads
end

---Deposits qty of variantOrSlug across matching faction StoragePads.
---Returns (depositedQty, remainderQty).
function Storage:depositVariant(faction, variantOrSlug, qty, opts)
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return 0, 0
    end
    local def = resolveVariantDef(variantOrSlug)
    if not def then
        return 0, amount
    end
    local options = opts or {}
    local pads = orderPads(self, self:getPadEntityIds(faction, def.padKindId), options)
    if #pads == 0 then
        return 0, amount
    end

    local remaining = amount
    local deposited = 0
    local padPool = self.world.pools.StoragePad

    for i = 1, #pads do
        if remaining <= 0 then
            break
        end
        local padEid = pads[i]
        local free = self:getPadFreeForPhysical(padEid, def.physicalResource)
        if free > 0 then
            local put = depositIntoSinglePad(padPool:get(padEid), def.id, remaining, free)
            if put > 0 then
                remaining = remaining - put
                deposited = deposited + put
                markPadChunkDirty(self.world, padEid)
            end
        end
    end

    if deposited > 0 then
        self:bumpVersion()
        if not options.skipFlow and self.ledger and self.ledger.recordFlow then
            self.ledger:recordFlow(def.id, deposited)
        end
    end
    return deposited, remaining
end

---All-or-nothing multi-item deposit: rolls back all touched pads if any item cannot fit completely.
---@param faction integer
---@param items table Array of { variant = slugOrId, qty = integer }
---@param opts? table
---@return boolean ok, integer totalDeposited, string|nil err
function Storage:depositBatchTransactional(faction, items, opts)
    if type(items) ~= "table" or #items == 0 then
        return true, 0, nil
    end
    local padPool = self.world.pools.StoragePad
    local snapshots = {}
    local touchedPads = {}
    local flowDeltas = {}
    local total = 0

    for i = 1, #items do
        local item = items[i]
        local qty = floor(tonumber(item.qty) or 0)
        if qty > 0 then
            local def = resolveVariantDef(item.variant)
            if not def then
                for eid, snap in pairs(snapshots) do restorePad(padPool, eid, snap) end
                return false, 0, "Unknown variant: " .. tostring(item.variant)
            end
            local pads = orderPads(self, self:getPadEntityIds(faction, def.padKindId), opts)
            local rem = qty
            for p = 1, #pads do
                if rem <= 0 then break end
                local padEid = pads[p]
                local free = self:getPadFreeForPhysical(padEid, def.physicalResource)
                if free > 0 then
                    if not snapshots[padEid] then
                        snapshots[padEid] = snapshotPad(padPool, padEid)
                        touchedPads[#touchedPads + 1] = padEid
                    end
                    local put = depositIntoSinglePad(padPool:get(padEid), def.id, rem, free)
                    rem = rem - put
                end
            end
            if rem > 0 then
                for eid, snap in pairs(snapshots) do restorePad(padPool, eid, snap) end
                return false, 0, "Storage full for " .. def.name
            end
            total = total + qty
            flowDeltas[#flowDeltas + 1] = { def.id, qty }
        end
    end

    if total > 0 then
        for i = 1, #touchedPads do
            markPadChunkDirty(self.world, touchedPads[i])
        end
        self:bumpVersion()
        if not (opts and opts.skipFlow) and self.ledger and self.ledger.recordFlow then
            for i = 1, #flowDeltas do
                self.ledger:recordFlow(flowDeltas[i][1], flowDeltas[i][2])
            end
        end
    end
    return true, total, nil
end

local function reduceSlotQty(pad, slotIdx, take)
    local slot = pad.slots[slotIdx]
    local oldQty = slot.qty
    if take >= oldQty then
        slot.variant_id = 0
        slot.qty = 0
        pad.spoil_bp[slotIdx] = 0
        return oldQty
    end
    local newQty = oldQty - take
    slot.qty = newQty
    pad.spoil_bp[slotIdx] = floor((pad.spoil_bp[slotIdx] * newQty) / oldQty)
    return take
end

---Withdraws an exact variant ID across matching StoragePads.
---All-or-nothing by default unless opts.allowPartial == true.
---@return integer withdrawn, integer shortage
function Storage:withdrawVariantExact(faction, variantOrSlug, qty, opts)
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return 0, 0
    end
    local def = resolveVariantDef(variantOrSlug)
    if not def then
        return 0, amount
    end
    local options = opts or {}
    local available = self:getTotalVariant(faction, def.id)
    if available < amount and not options.allowPartial then
        return 0, amount - available
    end

    local pads = orderPads(self, self:getPadEntityIds(faction, def.padKindId), options)
    local padPool = self.world.pools.StoragePad
    local remaining = amount
    local withdrawn = 0

    for i = 1, #pads do
        if remaining <= 0 then break end
        local padEid = pads[i]
        local pad = padPool:get(padEid)
        local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
        local touched = false
        for s = 0, cap - 1 do
            if remaining <= 0 then break end
            local slot = pad.slots[s]
            if slot.variant_id == def.id and slot.qty > 0 then
                local take = min(remaining, slot.qty)
                reduceSlotQty(pad, s, take)
                remaining = remaining - take
                withdrawn = withdrawn + take
                touched = true
            end
        end
        if touched then
            markPadChunkDirty(self.world, padEid)
        end
    end

    if withdrawn > 0 then
        self:bumpVersion()
        if not options.skipFlow and self.ledger and self.ledger.recordFlow then
            self.ledger:recordFlow(def.id, -withdrawn)
        end
    end
    return withdrawn, remaining
end

local function withdrawByMatcher(self, faction, matchFn, qty, policy, opts)
    local amount = floor(tonumber(qty) or 0)
    if amount <= 0 then
        return 0, {}
    end
    local options = opts or {}
    local pol = policy or Storage.POLICY.LOWEST_VALUE
    local gx, gy = options.gx, options.gy
    local pads = self:getPadEntityIds(faction, options.padKind)
    local padPool = self.world.pools.StoragePad
    local candidates = {}
    local totalAvail = 0

    for i = 1, #pads do
        local padEid = pads[i]
        local pad = padPool:get(padEid)
        local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
        local distSq = (gx ~= nil and gy ~= nil) and padDistSq(self.world, padEid, gx, gy) or 0
        for s = 0, cap - 1 do
            local slot = pad.slots[s]
            if slot.variant_id ~= 0 and slot.qty > 0 then
                local def = Variants.getById(slot.variant_id)
                if def and matchFn(def) then
                    totalAvail = totalAvail + slot.qty
                    candidates[#candidates + 1] = {
                        padEid = padEid,
                        slotIdx = s,
                        variantId = slot.variant_id,
                        qty = slot.qty,
                        def = def,
                        distSq = distSq,
                    }
                end
            end
        end
    end

    if totalAvail < amount and not options.allowPartial then
        return 0, {}
    end

    table.sort(candidates, function(a, b)
        local da, db = a.def, b.def
        if pol == Storage.POLICY.HIGHEST_SPOILAGE then
            if da.spoilageRate ~= db.spoilageRate then return da.spoilageRate > db.spoilageRate end
            if da.baseValue ~= db.baseValue then return da.baseValue < db.baseValue end
        elseif pol == Storage.POLICY.HIGHEST_MORALE then
            if da.morale ~= db.morale then return da.morale > db.morale end
            if da.nutrition ~= db.nutrition then return da.nutrition > db.nutrition end
        elseif pol == Storage.POLICY.NEAREST_PAD then
            if a.distSq ~= b.distSq then return a.distSq < b.distSq end
            if da.baseValue ~= db.baseValue then return da.baseValue < db.baseValue end
        else -- LOWEST_VALUE (default)
            if da.baseValue ~= db.baseValue then return da.baseValue < db.baseValue end
            if da.spoilageRate ~= db.spoilageRate then return da.spoilageRate > db.spoilageRate end
        end
        if a.padEid ~= b.padEid then return a.padEid < b.padEid end
        return a.slotIdx < b.slotIdx
    end)

    local remaining = amount
    local withdrawn = 0
    local breakdown = {}
    local dirtyPads = {}

    for i = 1, #candidates do
        if remaining <= 0 then break end
        local c = candidates[i]
        local pad = padPool:get(c.padEid)
        local take = min(remaining, pad.slots[c.slotIdx].qty)
        if take > 0 then
            reduceSlotQty(pad, c.slotIdx, take)
            remaining = remaining - take
            withdrawn = withdrawn + take
            dirtyPads[c.padEid] = true
            breakdown[#breakdown + 1] = {
                variantId = c.variantId,
                qty = take,
                def = c.def,
            }
            if not options.skipFlow and self.ledger and self.ledger.recordFlow then
                self.ledger:recordFlow(c.variantId, -take)
            end
        end
    end

    if withdrawn > 0 then
        for padEid in pairs(dirtyPads) do
            markPadChunkDirty(self.world, padEid)
        end
        self:bumpVersion()
    end
    return withdrawn, breakdown
end

---Withdraws qty from any variants belonging to categoryOrSlug under the specified policy.
---@return integer withdrawn, table breakdown
function Storage:withdrawCategory(faction, catOrSlug, qty, policy, opts)
    local catId = resolveCategoryId(catOrSlug)
    if not catId then
        return 0, {}
    end
    return withdrawByMatcher(self, faction, function(def)
        return def.categoryId == catId
    end, qty, policy, opts)
end

---Withdraws qty from any variants mapping to physicalResource slug (e.g., "wood", "stone", "bread").
---@return integer withdrawn, table breakdown
function Storage:withdrawPhysical(faction, physSlug, qty, policy, opts)
    local padKind = Storage.PHYSICAL_PAD_KIND[physSlug]
    if not padKind then
        return 0, {}
    end
    local options = opts and {} or {}
    if opts then
        for k, v in pairs(opts) do options[k] = v end
    end
    options.padKind = padKind
    return withdrawByMatcher(self, faction, function(def)
        return def.physicalResource == physSlug
    end, qty, policy, options)
end

---Builds ConstructionSystem economy callbacks backed by StoragePads + treasury functions.
---@param faction integer
---@param treasury table { getGold = fn()->number, addGold = fn(n), spendGold = fn(n)->bool }
---@return table
function Storage:makeConstructionEconomy(faction, treasury)
    local selfStorage = self
    local fac = faction or 1
    local function canAfford(cost)
        if not cost then return true end
        local goldCost = cost.gold or 0
        if goldCost > 0 and treasury and treasury.getGold and treasury.getGold() < goldCost then
            return false
        end
        for resSlug, qty in pairs(cost) do
            if resSlug ~= "gold" and qty and qty > 0 then
                if selfStorage:getTotalPhysical(fac, resSlug) < qty then
                    return false
                end
            end
        end
        return true
    end

    local function spend(cost, _def)
        if not cost then return true end
        if not canAfford(cost) then
            return false
        end
        local goldCost = cost.gold or 0
        if goldCost > 0 and treasury and treasury.spendGold then
            if treasury.spendGold(goldCost) == false then
                return false
            end
        end
        -- Deterministic sorted keys; rollback on unexpected failure.
        local keys = {}
        for k, qty in pairs(cost) do
            if k ~= "gold" and qty and qty > 0 then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys)
        local withdrawnItems = {}
        for i = 1, #keys do
            local resSlug = keys[i]
            local qty = cost[resSlug]
            local got, breakdown = selfStorage:withdrawPhysical(fac, resSlug, qty, Storage.POLICY.LOWEST_VALUE)
            if got < qty then
                for j = 1, #withdrawnItems do
                    local b = withdrawnItems[j]
                    selfStorage:depositVariant(fac, b.variantId, b.qty, { skipFlow = true })
                end
                for j = 1, #breakdown do
                    local b = breakdown[j]
                    selfStorage:depositVariant(fac, b.variantId, b.qty, { skipFlow = true })
                end
                if goldCost > 0 and treasury and treasury.addGold then
                    treasury.addGold(goldCost)
                end
                return false
            end
            for j = 1, #breakdown do
                withdrawnItems[#withdrawnItems + 1] = breakdown[j]
            end
        end
        return true
    end

    local function refund(cost, _def, gx, gy)
        if not cost then return end
        local goldCost = cost.gold or 0
        if goldCost > 0 and treasury and treasury.addGold then
            treasury.addGold(goldCost)
        end
        local keys = {}
        for k, qty in pairs(cost) do
            if k ~= "gold" and qty and qty > 0 then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys)
        for i = 1, #keys do
            local resSlug = keys[i]
            local defaultSlug = Variants.PHYSICAL_TO_DEFAULT_VARIANT[resSlug]
            if defaultSlug then
                selfStorage:depositVariant(fac, defaultSlug, cost[resSlug], {
                    gx = gx,
                    gy = gy,
                    policy = Storage.POLICY.NEAREST_PAD,
                })
            end
        end
    end

    return {
        canAfford = canAfford,
        spend = spend,
        refund = refund,
    }
end

---Pure visual projection helper: summarizes active physical piles stored on a single pad entity.
---Used by WorldSpriteRenderer to draw exact legacy pile sprites without gameplay *Pile entities.
---@param world table
---@param padEid integer
---@return table[] piles
function Storage.getVisualPilesForPad(world, padEid)
    local pad = world.pools.StoragePad:get(padEid)
    if pad == nil then
        return {}
    end
    local cap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
    local totals = {}
    local dominantVariant = {}
    local dominantQty = {}
    for s = 0, cap - 1 do
        local slot = pad.slots[s]
        if slot.variant_id ~= 0 and slot.qty > 0 then
            local def = Variants.getById(slot.variant_id)
            if def then
                local phys = def.physicalResource
                totals[phys] = (totals[phys] or 0) + slot.qty
                if not dominantQty[phys] or slot.qty > dominantQty[phys] then
                    dominantQty[phys] = slot.qty
                    dominantVariant[phys] = def.id
                end
            end
        end
    end
    local order = Storage.PHYSICAL_ORDER
    local piles = {}
    for i = 1, #order do
        local phys = order[i]
        local qty = totals[phys]
        if qty and qty > 0 then
            local meta = Storage.PILE_QUAD_META[phys]
            if meta then
                local frame = max(1, min(meta.maxFrame, qty))
                piles[#piles + 1] = {
                    physicalResource = phys,
                    variantId = dominantVariant[phys] or 0,
                    qty = qty,
                    cap = meta.maxFrame,
                    quadPrefix = meta.prefix,
                    quadName = string.format("%s (%d)", meta.prefix, frame),
                    frame = frame,
                    maxFrame = meta.maxFrame,
                    ox = meta.ox,
                    oy = meta.oy,
                }
            end
        end
    end
    return piles
end

return Storage
