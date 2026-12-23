local tileQuads = require("objects.object_quads")

local StoragePileMixin = {}

local function getConfig(self)
    return self.class.static.STORAGE_PILE_CONFIG
end

function StoragePileMixin:initStoragePiles(count)
    local cfg = getConfig(self)
    local piles = {}
    for i = 1, count do
        piles[i] = {
            id = nil,
            empty = true,
            type = nil,
            quantity = 0,
            index = i
        }
    end
    self[cfg.pileField] = piles
    return piles
end

function StoragePileMixin:removePileFromGlobalList(pile, itemType)
    local cfg = getConfig(self)
    local pileType = itemType or pile.type
    local ctrl = cfg.globalController()
    local globalItems = ctrl and ctrl[cfg.globalItemsKey]
    local list = globalItems and pileType and globalItems[pileType]
    if type(list) == "table" then
        local idx = pile.key
        if not idx or list[idx] ~= pile then
            idx = nil
            for i = 1, #list do
                if list[i] == pile then
                    idx = i
                    break
                end
            end
        end
        if idx then
            table.remove(list, idx)
            for i = idx, #list do
                if list[i] then
                    list[i].key = i
                end
            end
        end
    end
    pile.key = nil
end

function StoragePileMixin:store(item)
    local cfg = getConfig(self)
    local piles = self[cfg.pileField]
    local maxQty = cfg.maxQuantity[item]
    if not maxQty then
        return false
    end
    local stateCounts = _G.state[cfg.stateCountKey]
    local stateNotFull = _G.state[cfg.stateNotFullKey]
    local ctrl = cfg.globalController()
    local globalItems = ctrl[cfg.globalItemsKey]

    for index = 1, #piles do
        local pile = piles[index]
        if pile.type == item and pile.quantity < maxQty then
            pile.quantity = pile.quantity + 1
            stateCounts[item] = stateCounts[item] + 1
            self:updateStoragePile(index)
            if cfg.onStore then
                cfg.onStore(self, item)
            end
            return true
        end
    end

    for index = 1, #piles do
        local currPile = piles[index]
        if currPile.empty then
            currPile.empty = false
            currPile.type = item
            currPile.quantity = 1
            stateNotFull[item] = stateNotFull[item] + 1
            stateCounts[item] = stateCounts[item] + 1
            currPile.key = #globalItems[item] + 1
            globalItems[item][currPile.key] = currPile
            self:updateStoragePile(index)
            if cfg.onStore then
                cfg.onStore(self, item)
            end
            return true
        end
    end

    return false
end

function StoragePileMixin:take(item, from)
    local cfg = getConfig(self)
    local piles = self[cfg.pileField]
    local maxQty = cfg.maxQuantity[item]
    local stateCounts = _G.state[cfg.stateCountKey]
    local stateNotFull = _G.state[cfg.stateNotFullKey]

    if from and from.type == item and from.quantity > 0 then
        if from.quantity == maxQty then
            stateNotFull[item] = stateNotFull[item] + 1
        end
        from.quantity = from.quantity - 1
        stateCounts[item] = stateCounts[item] - 1
        self:updateStoragePile(from)
        return true
    end

    for index = 1, #piles do
        local pile = piles[index]
        if pile.type == item and pile.quantity > 0 then
            if pile.quantity == maxQty then
                stateNotFull[item] = stateNotFull[item] + 1
            end
            pile.quantity = pile.quantity - 1
            stateCounts[item] = stateCounts[item] - 1
            self:updateStoragePile(index)
            return true
        end
    end

    return false
end

function StoragePileMixin:updateStoragePile(indexOrPile, induced)
    local cfg = getConfig(self)
    local piles = self[cfg.pileField]
    local pile
    if type(indexOrPile) ~= "number" then
        pile = indexOrPile
    else
        pile = piles[indexOrPile]
    end
    if not pile then
        return
    end
    local ctrl = cfg.globalController()
    local globalItems = ctrl and ctrl[cfg.globalItemsKey]
    if cfg.requireGlobalList and (not globalItems or not globalItems[pile.type]) then
        return
    end

    if pile.quantity == 0 then
        local pileType = pile.type
        self:removePileFromGlobalList(pile, pileType)
        if pileType then
            _G.state[cfg.stateNotFullKey][pileType] = _G.state[cfg.stateNotFullKey][pileType] - 1
        end
        pile.quantity = -1
        pile.type = nil
        pile.empty = true
        pile.id.tile = tileQuads["empty"]
        pile.id:render()
        return
    elseif pile.quantity < 0 then
        pile.id.tile = tileQuads["empty"]
        pile.id:render()
        return
    end

    pile.id.tile = cfg.quadMap[pile.type][pile.quantity]
    local offsetEntry = cfg.offsetY[pile.type]
    if type(offsetEntry) == "table" then
        pile.id.additionalOffsetY = offsetEntry[pile.quantity]
    else
        pile.id.additionalOffsetY = offsetEntry
    end
    pile.id.offsetY = pile.id.additionalOffsetY - pile.id.baseOffsetY
    pile.id:render()

    if pile.quantity == cfg.maxQuantity[pile.type] then
        _G.state[cfg.stateNotFullKey][pile.type] = _G.state[cfg.stateNotFullKey][pile.type] - 1
    end
    if cfg.onUpdateVisual then
        cfg.onUpdateVisual(self, pile, induced)
    end
end

function StoragePileMixin:hideStoragePiles()
    local cfg = getConfig(self)
    for _, pile in ipairs(self[cfg.pileField]) do
        pile.id.tile = tileQuads["empty"]
        pile.id:render()
    end
end

function StoragePileMixin:showStoragePiles()
    local cfg = getConfig(self)
    for idx, pile in ipairs(self[cfg.pileField]) do
        if pile.quantity > 0 then
            self:updateStoragePile(idx, true)
        end
    end
end

function StoragePileMixin:serializeStoragePiles()
    local cfg = getConfig(self)
    local raw = {}
    for _, pile in ipairs(self[cfg.pileField]) do
        local entry = {}
        for sk, sv in pairs(pile) do
            if sk == "id" then
                entry[sk] = _G.state:serializeObject(sv)
            else
                entry[sk] = sv
            end
        end
        raw[#raw + 1] = entry
    end
    return raw
end

function StoragePileMixin:deserializeStoragePiles(stPileRaw)
    local cfg = getConfig(self)
    local piles = {}
    self[cfg.pileField] = piles
    local ctrl = cfg.registerGlobalOnLoad and cfg.globalController() or nil
    local globalItems = ctrl and ctrl[cfg.globalItemsKey] or nil

    for idx, v in ipairs(stPileRaw or {}) do
        local entry = {
            id = nil,
            empty = true,
            type = nil,
            quantity = 0,
            index = idx
        }
        for sk, sv in pairs(v) do
            if sk == "id" then
                entry[sk] = _G.state:dereferenceObject(sv)
                if entry[sk] then
                    entry[sk].parent = self
                end
            else
                entry[sk] = sv
            end
        end
        piles[idx] = entry
        if cfg.registerGlobalOnLoad and entry.quantity and entry.quantity > 0 and entry.type then
            if type(globalItems[entry.type]) == "table" then
                local newKey = #globalItems[entry.type] + 1
                globalItems[entry.type][newKey] = entry
                entry.key = newKey
            else
                globalItems[entry.type] = { entry }
                entry.key = 1
            end
        end
    end
end

return StoragePileMixin
