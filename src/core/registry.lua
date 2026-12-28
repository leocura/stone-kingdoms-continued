-- Bidirectional immutable slug <-> integer ID registry.
-- Compiles string identifiers at boot into compact uint16_t/uint8_t IDs with zero _G usage.

local Registry = {}

local function freezeTable(tbl, label)
    return setmetatable({}, {
        __index = tbl,
        __newindex = function()
            error(string.format("Attempt to mutate frozen registry '%s'", label), 2)
        end,
        __metatable = false,
    })
end

local RegistryMt = {}
RegistryMt.__index = RegistryMt

function RegistryMt:id(slug)
    return self._bySlug[slug]
end

function RegistryMt:slug(id)
    return self._byId[id]
end

function RegistryMt:requireId(slug)
    local val = self._bySlug[slug]
    if val == nil then
        error(string.format("Unknown slug '%s' in registry '%s'", tostring(slug), self._label), 2)
    end
    return val
end

function RegistryMt:requireSlug(id)
    local val = self._byId[id]
    if val == nil then
        error(string.format("Unknown id '%s' in registry '%s'", tostring(id), self._label), 2)
    end
    return val
end

function RegistryMt:has(slug)
    return self._bySlug[slug] ~= nil
end

function RegistryMt:hasId(id)
    return self._byId[id] ~= nil
end

function RegistryMt:count()
    return self._count
end

function RegistryMt:label()
    return self._label
end

function RegistryMt:ids()
    local copy = {}
    for i = 1, self._count do
        copy[i] = self._orderedIds[i]
    end
    return copy
end

function RegistryMt:slugs()
    local copy = {}
    for i = 1, self._count do
        copy[i] = self._orderedSlugs[i]
    end
    return copy
end

function RegistryMt:maxId()
    return self._maxId
end

---Creates an immutable bidirectional registry mapping slugs <-> integer IDs.
---@param label string Registry name used in diagnostics.
---@param entries table Array of strings, array of { slug = string, id = integer }, or string->integer map.
---@param opts? table Optional { startId = integer (default 1), maxId = integer (default 65535) }.
---@return table
function Registry.new(label, entries, opts)
    if type(label) ~= "string" or label == "" then
        error("Registry.new requires a non-empty string label", 2)
    end
    if type(entries) ~= "table" then
        error("Registry.new requires an entries table", 2)
    end

    local options = opts or {}
    local nextAutoId = options.startId
    if nextAutoId == nil then
        nextAutoId = 1
    end
    local maxAllowed = options.maxId or 65535

    local bySlug = {}
    local byId = {}
    local orderedIds = {}
    local orderedSlugs = {}
    local maxId = -1

    local function insertEntry(slug, id)
        if type(slug) ~= "string" or slug == "" then
            error(string.format("Registry '%s': invalid slug '%s'", label, tostring(slug)), 3)
        end
        if type(id) ~= "number" or id ~= math.floor(id) or id < 0 or id > maxAllowed then
            error(string.format("Registry '%s': id '%s' for '%s' out of range [0, %d]", label, tostring(id), slug, maxAllowed), 3)
        end
        if bySlug[slug] ~= nil then
            error(string.format("Registry '%s': duplicate slug '%s'", label, slug), 3)
        end
        if byId[id] ~= nil then
            error(string.format("Registry '%s': duplicate id %d for '%s' (already '%s')", label, id, slug, byId[id]), 3)
        end
        bySlug[slug] = id
        byId[id] = slug
        local n = #orderedIds + 1
        orderedIds[n] = id
        orderedSlugs[n] = slug
        if id > maxId then
            maxId = id
        end
    end

    local isArray = (#entries > 0)
    if isArray then
        for i = 1, #entries do
            local item = entries[i]
            if type(item) == "string" then
                insertEntry(item, nextAutoId)
                nextAutoId = nextAutoId + 1
            elseif type(item) == "table" then
                local id = item.id
                if id == nil then
                    id = nextAutoId
                    nextAutoId = nextAutoId + 1
                elseif id >= nextAutoId then
                    nextAutoId = id + 1
                end
                insertEntry(item.slug, id)
            else
                error(string.format("Registry '%s': unsupported array entry type '%s' at index %d", label, type(item), i), 2)
            end
        end
    else
        local sortedKeys = {}
        for k in pairs(entries) do
            sortedKeys[#sortedKeys + 1] = k
        end
        table.sort(sortedKeys)
        for i = 1, #sortedKeys do
            local k = sortedKeys[i]
            insertEntry(k, entries[k])
        end
    end

    local instance = {
        _label = label,
        _bySlug = bySlug,
        _byId = byId,
        _orderedIds = orderedIds,
        _orderedSlugs = orderedSlugs,
        _count = #orderedIds,
        _maxId = maxId >= 0 and maxId or 0,
        ID = freezeTable(bySlug, label .. ".ID"),
        NAME = freezeTable(byId, label .. ".NAME"),
    }

    setmetatable(instance, {
        __index = RegistryMt,
        __newindex = function()
            error(string.format("Attempt to mutate frozen registry '%s'", label), 2)
        end,
        __len = function()
            return instance._count
        end,
        __metatable = false,
    })

    return instance
end

return Registry
