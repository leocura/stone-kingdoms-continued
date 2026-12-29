-- DerivedLedger: pure reactive FFI aggregate cache over active SK_StoragePad components.
-- Never authoritative and never serialized to save files; always rebuildable from ECS StoragePads.
-- Zero _G mutations.

local ffi = require("ffi")
local FfiDefs = require("src.ecs.ffi_defs")
local Variants = require("src.data.variants")
local Storage = require("src.sim.storage")

local min = math.min

local MAX_SLOTS = FfiDefs.STORAGE_PAD_MAX_SLOTS
local VARIANT_SLOTS = 64
local CATEGORY_SLOTS = 32
local PHYSICAL_SLOTS = 24
local PAD_KIND_SLOTS = 4

local Ledger = {}
Ledger.__index = Ledger

---@param world table FFI ECS World
---@param storage? table StorageSystem
---@param opts? table { faction }
---@return table
function Ledger.new(world, storage, opts)
    if not world then
        error("Ledger.new requires an ECS World instance", 2)
    end
    local options = opts or {}
    local self = setmetatable({
        world = world,
        storage = storage,
        faction = options.faction or 1,
        byVariant = ffi.new("uint32_t[?]", VARIANT_SLOTS),
        byCategory = ffi.new("uint32_t[?]", CATEGORY_SLOTS),
        byPhysical = ffi.new("uint32_t[?]", PHYSICAL_SLOTS),
        capByPhysical = ffi.new("uint32_t[?]", PHYSICAL_SLOTS),
        padCounts = ffi.new("uint32_t[?]", PAD_KIND_SLOTS),
        flowIn = ffi.new("uint32_t[?]", VARIANT_SLOTS),
        flowOut = ffi.new("uint32_t[?]", VARIANT_SLOTS),
        totalResources = 0,
        totalFood = 0,
        totalWeapons = 0,
        totalValue = 0,
        foodDiversityCount = 0,
        version = 0,
        _dirty = true,
        _lastStorageVersion = -1,
        _lastPadCount = -1,
        _lastAliveCount = -1,
    }, Ledger)
    if storage and storage.setLedger then
        storage:setLedger(self)
    end
    return self
end

function Ledger:markDirty()
    self._dirty = true
end

function Ledger:recordFlow(variantId, delta)
    if variantId and variantId > 0 and variantId < VARIANT_SLOTS and delta ~= 0 then
        if delta > 0 then
            self.flowIn[variantId] = self.flowIn[variantId] + delta
        else
            self.flowOut[variantId] = self.flowOut[variantId] + (-delta)
        end
    end
end

function Ledger:resetFlow()
    ffi.fill(self.flowIn, VARIANT_SLOTS * 4, 0)
    ffi.fill(self.flowOut, VARIANT_SLOTS * 4, 0)
end

---Recomputes all aggregate totals strictly from active SK_StoragePad entities for self.faction.
function Ledger:rebuild()
    ffi.fill(self.byVariant, VARIANT_SLOTS * 4, 0)
    ffi.fill(self.byCategory, CATEGORY_SLOTS * 4, 0)
    ffi.fill(self.byPhysical, PHYSICAL_SLOTS * 4, 0)
    ffi.fill(self.capByPhysical, PHYSICAL_SLOTS * 4, 0)
    ffi.fill(self.padCounts, PAD_KIND_SLOTS * 4, 0)

    local totalRes = 0
    local totalFood = 0
    local totalWeapons = 0
    local totalVal = 0

    local world = self.world
    local padPool = world.pools.StoragePad
    local structPool = world.pools.Structure
    local fac = self.faction
    local physReg = Storage.PHYSICAL_REGISTRY

    for i = 0, padPool.count - 1 do
        local eid = padPool.denseToEid[i]
        if world:alive(eid) then
            local st = structPool:get(eid)
            local owner = st ~= nil and st.faction or 1
            if owner == fac then
                local pad = padPool.data[i]
                local pk = pad.pad_kind
                if pk > 0 and pk < PAD_KIND_SLOTS then
                    self.padCounts[pk] = self.padCounts[pk] + 1
                    local kindSlug = Variants.PAD_KIND_REGISTRY:slug(pk)
                    local caps = kindSlug and Variants.PAD_CAPACITIES[kindSlug]
                    if caps then
                        for physSlug, capVal in pairs(caps) do
                            local pid = physReg:id(physSlug)
                            if pid and pid < PHYSICAL_SLOTS then
                                self.capByPhysical[pid] = self.capByPhysical[pid] + capVal
                            end
                        end
                    end
                end

                local slotCap = min(pad.slot_cap > 0 and pad.slot_cap or MAX_SLOTS, MAX_SLOTS)
                for s = 0, slotCap - 1 do
                    local slot = pad.slots[s]
                    local vid = slot.variant_id
                    local qty = slot.qty
                    if vid > 0 and vid < VARIANT_SLOTS and qty > 0 then
                        self.byVariant[vid] = self.byVariant[vid] + qty
                        local def = Variants.getById(vid)
                        if def then
                            if def.categoryId > 0 and def.categoryId < CATEGORY_SLOTS then
                                self.byCategory[def.categoryId] = self.byCategory[def.categoryId] + qty
                            end
                            local phys = def.physicalResource
                            local pid = physReg:id(phys)
                            if pid and pid < PHYSICAL_SLOTS then
                                self.byPhysical[pid] = self.byPhysical[pid] + qty
                            end
                            if Storage.IS_FOOD_PHYSICAL[phys] then
                                totalFood = totalFood + qty
                            elseif Storage.IS_WEAPON_PHYSICAL[phys] then
                                totalWeapons = totalWeapons + qty
                            elseif Storage.IS_RESOURCE_PHYSICAL[phys] then
                                totalRes = totalRes + qty
                            end
                            totalVal = totalVal + qty * (def.baseValue or 0)
                        end
                    end
                end
            end
        end
    end

    local foodVariety = 0
    for i = 1, #Variants.FOODS do
        local pid = physReg:id(Variants.FOODS[i])
        if pid and self.byPhysical[pid] > 0 then
            foodVariety = foodVariety + 1
        end
    end

    self.totalResources = totalRes
    self.totalFood = totalFood
    self.totalWeapons = totalWeapons
    self.totalValue = totalVal
    self.foodDiversityCount = foodVariety
    self.version = self.version + 1
    self._dirty = false
    self._lastStorageVersion = self.storage and self.storage.version or 0
    self._lastPadCount = padPool.count
    self._lastAliveCount = world.aliveCount
end

function Ledger:sync()
    local sv = self.storage and self.storage.version or 0
    if self._dirty
        or sv ~= self._lastStorageVersion
        or self.world.pools.StoragePad.count ~= self._lastPadCount
        or self.world.aliveCount ~= self._lastAliveCount then
        self:rebuild()
        return true
    end
    return false
end

function Ledger:getVariantQty(variantOrSlug)
    self:sync()
    local vid = type(variantOrSlug) == "number" and variantOrSlug or Variants.REGISTRY:id(variantOrSlug)
    if not vid or vid <= 0 or vid >= VARIANT_SLOTS then
        return 0
    end
    return tonumber(self.byVariant[vid])
end

function Ledger:getCategoryQty(catOrSlug)
    self:sync()
    local cid = type(catOrSlug) == "number" and catOrSlug or Variants.CATEGORY_REGISTRY:id(catOrSlug)
    if not cid or cid <= 0 or cid >= CATEGORY_SLOTS then
        return 0
    end
    return tonumber(self.byCategory[cid])
end

function Ledger:getPhysicalQty(physSlug)
    self:sync()
    local pid = Storage.PHYSICAL_REGISTRY:id(physSlug)
    if not pid or pid <= 0 or pid >= PHYSICAL_SLOTS then
        return 0
    end
    return tonumber(self.byPhysical[pid])
end

function Ledger:getPhysicalCapacity(physSlug)
    self:sync()
    local pid = Storage.PHYSICAL_REGISTRY:id(physSlug)
    if not pid or pid <= 0 or pid >= PHYSICAL_SLOTS then
        return 0
    end
    return tonumber(self.capByPhysical[pid])
end

function Ledger:getPadCount(padKindSlug)
    self:sync()
    local pk = Variants.PAD_KIND_REGISTRY:id(padKindSlug)
    if not pk or pk <= 0 or pk >= PAD_KIND_SLOTS then
        return 0
    end
    return tonumber(self.padCounts[pk])
end

function Ledger:getFoodTotal()
    self:sync()
    return self.totalFood
end

function Ledger:getWeaponTotal()
    self:sync()
    return self.totalWeapons
end

function Ledger:getResourceTotal()
    self:sync()
    return self.totalResources
end

function Ledger:getFoodDiversityCount()
    self:sync()
    return self.foodDiversityCount
end

function Ledger:getFlow(variantOrSlug)
    local vid = type(variantOrSlug) == "number" and variantOrSlug or Variants.REGISTRY:id(variantOrSlug)
    if not vid or vid <= 0 or vid >= VARIANT_SLOTS then
        return 0, 0
    end
    return tonumber(self.flowIn[vid]), tonumber(self.flowOut[vid])
end

---Returns a read-only snapshot table for UI panels and LedgerOverlay.
function Ledger:getSnapshot()
    self:sync()
    local physical = {}
    for i = 1, #Storage.PHYSICAL_ORDER do
        local slug = Storage.PHYSICAL_ORDER[i]
        local pid = Storage.PHYSICAL_REGISTRY:id(slug)
        physical[slug] = {
            qty = tonumber(self.byPhysical[pid]),
            cap = tonumber(self.capByPhysical[pid]),
        }
    end
    local variants = {}
    for id = 1, Variants.REGISTRY:count() do
        local def = Variants.getById(id)
        if def then
            variants[#variants + 1] = {
                id = id,
                slug = def.slug,
                name = def.name,
                category = def.category,
                physicalResource = def.physicalResource,
                padKind = def.padKind,
                qty = tonumber(self.byVariant[id]),
                baseValue = def.baseValue,
                spoilageRate = def.spoilageRate,
                morale = def.morale,
                flowIn = tonumber(self.flowIn[id]),
                flowOut = tonumber(self.flowOut[id]),
            }
        end
    end
    return {
        faction = self.faction,
        version = self.version,
        totalResources = self.totalResources,
        totalFood = self.totalFood,
        totalWeapons = self.totalWeapons,
        totalValue = self.totalValue,
        foodDiversityCount = self.foodDiversityCount,
        pads = {
            stockpile = tonumber(self.padCounts[Variants.PAD_KIND_REGISTRY:requireId("stockpile")]),
            granary = tonumber(self.padCounts[Variants.PAD_KIND_REGISTRY:requireId("granary")]),
            armoury = tonumber(self.padCounts[Variants.PAD_KIND_REGISTRY:requireId("armoury")]),
        },
        physical = physical,
        variants = variants,
    }
end

return Ledger
