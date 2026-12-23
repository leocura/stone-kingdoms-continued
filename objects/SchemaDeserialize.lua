local SchemaDeserialize = {}

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

SchemaDeserialize.isFiniteNumber = isFiniteNumber

local function resolveDefault(spec, target, data)
    if type(spec.default) == "function" then
        return spec.default(target, data)
    end
    return spec.default
end

local function sanitizeField(key, raw, spec, target, data)
    if raw == nil then
        if spec.preserveOnMissing then
            return target[key]
        end
        return resolveDefault(spec, target, data)
    end

    if type(spec.validate) == "function" then
        local ok, sanitized = spec.validate(raw, target, data)
        if ok then
            return sanitized
        end
        return resolveDefault(spec, target, data)
    end

    local fieldType = spec.type
    if fieldType == "number" or fieldType == "integer" then
        local num = raw
        if spec.coerceNumber and type(num) ~= "number" then
            num = tonumber(num)
        end
        if not isFiniteNumber(num) then
            return resolveDefault(spec, target, data)
        end
        if fieldType == "integer" then
            num = math.floor(num)
        end
        if spec.wrapMin ~= nil and spec.wrapMax ~= nil then
            local span = spec.wrapMax - spec.wrapMin + 1
            if span > 0 then
                num = ((math.floor(num) - spec.wrapMin) % span) + spec.wrapMin
            end
        else
            if spec.min ~= nil and num < spec.min then
                num = spec.min
            end
            if spec.max ~= nil and num > spec.max then
                num = spec.max
            end
        end
        if spec.enum and not spec.enum[num] then
            return resolveDefault(spec, target, data)
        end
        return num
    elseif fieldType == "boolean" then
        if type(raw) ~= "boolean" then
            return resolveDefault(spec, target, data)
        end
        return raw
    elseif fieldType == "string" then
        if type(raw) ~= "string" then
            return resolveDefault(spec, target, data)
        end
        if spec.enum and not spec.enum[raw] then
            return resolveDefault(spec, target, data)
        end
        return raw
    elseif fieldType == "table" then
        if type(raw) ~= "table" then
            return resolveDefault(spec, target, data)
        end
        return raw
    elseif fieldType == "any" then
        if spec.enum and not spec.enum[raw] then
            return resolveDefault(spec, target, data)
        end
        return raw
    end

    return resolveDefault(spec, target, data)
end

---Applies a schema-validated subset of fields from `data` onto `target`.
---Only keys explicitly declared in `schema` are read; unknown or injected keys
---in `data` are ignored.
---@param target table Destination controller or object
---@param data any Untrusted serialized payload
---@param schema table Map of fieldName -> fieldSpec
---@return boolean ok
---@return number|string countOrReason
function SchemaDeserialize.apply(target, data, schema)
    if type(target) ~= "table" then
        return false, "invalid_target"
    end
    if type(data) ~= "table" then
        return false, "invalid_data"
    end
    if type(schema) ~= "table" then
        return false, "invalid_schema"
    end
    local applied = 0
    for key, spec in pairs(schema) do
        if type(spec) == "table" then
            target[key] = sanitizeField(key, data[key], spec, target, data)
            applied = applied + 1
        end
    end
    return true, applied
end

return SchemaDeserialize
