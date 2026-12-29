-- KeybindManager: declarative action-to-key registry persisted through a config table.
-- Supports rebinding with automatic conflict swapping, reset to defaults, and key labels.
-- Zero _G access and zero require-time side effects.

local KeybindManager = {}
KeybindManager.__index = KeybindManager

KeybindManager.ACTIONS = {
    { id = "pause", label = "Pause / Resume", default = "space", category = "simulation" },
    { id = "speed_1", label = "Speed 1x", default = "1", category = "simulation" },
    { id = "speed_2", label = "Speed 2x", default = "2", category = "simulation" },
    { id = "speed_4", label = "Speed 4x", default = "3", category = "simulation" },
    { id = "speed_10", label = "Speed 10x", default = "4", category = "simulation" },
    { id = "demolish", label = "Demolish Tool", default = "x", category = "build" },
    { id = "cat_castle", label = "Castle Category", default = "b", category = "build" },
    { id = "cat_industry", label = "Industry Category", default = "i", category = "build" },
    { id = "cat_farms", label = "Farms & Food Category", default = "f", category = "build" },
    { id = "cat_town", label = "Town Category", default = "t", category = "build" },
    { id = "cat_military", label = "Military Category", default = "m", category = "build" },
    { id = "toggle_ledger", label = "Ledger & Levies", default = "l", category = "economy" },
    { id = "snap_raid", label = "Snap Camera to Raid", default = "h", category = "military" },
    { id = "quick_save", label = "Quick Save", default = "f9", category = "system" },
    { id = "quick_load", label = "Quick Load", default = "f10", category = "system" },
    { id = "toggle_debug_view", label = "Cycle Terrain View", default = "f7", category = "debug" },
    { id = "toggle_grid", label = "Toggle Grid Overlay", default = "f8", category = "debug" },
    { id = "preset_fernhaven", label = "Generate Fernhaven", default = "f5", category = "debug" },
    { id = "preset_grasslands", label = "Generate Grasslands", default = "f6", category = "debug" },
    { id = "new_seed", label = "Regenerate Seed", default = "r", category = "debug" },
}

KeybindManager.RESERVED_KEYS = {
    escape = true,
}

local DEFAULT_BY_ID = {}
local ACTION_BY_ID = {}
for i = 1, #KeybindManager.ACTIONS do
    local a = KeybindManager.ACTIONS[i]
    DEFAULT_BY_ID[a.id] = a.default
    ACTION_BY_ID[a.id] = a
end

local function normalizeKey(key)
    -- libraries/inifile.lua coerces digit strings ("0".."9") to numbers on parse.
    if type(key) == "number" then
        key = tostring(math.floor(key))
    end
    if type(key) ~= "string" then
        return nil
    end
    local lower = string.lower(key)
    if lower == "" then
        return nil
    end
    return lower
end

---@param config? table Optional config table holding .hotkeys
---@return table
function KeybindManager.new(config)
    local bindings = {}
    for i = 1, #KeybindManager.ACTIONS do
        local a = KeybindManager.ACTIONS[i]
        bindings[a.id] = a.default
    end
    local self = setmetatable({
        config = config,
        bindings = bindings,
    }, KeybindManager)
    if config and type(config.hotkeys) == "table" then
        self:loadFromConfig(config)
    end
    return self
end

function KeybindManager:loadFromConfig(config)
    local src = config and config.hotkeys
    if type(src) ~= "table" then
        return
    end
    local usedKeys = {}
    local pending = {}
    for i = 1, #KeybindManager.ACTIONS do
        local a = KeybindManager.ACTIONS[i]
        local k = normalizeKey(src[a.id])
        if k and not KeybindManager.RESERVED_KEYS[k] and not usedKeys[k] then
            self.bindings[a.id] = k
            usedKeys[k] = true
        else
            pending[#pending + 1] = a
        end
    end
    for i = 1, #pending do
        local a = pending[i]
        if not usedKeys[a.default] then
            self.bindings[a.id] = a.default
            usedKeys[a.default] = true
        else
            -- Keep deterministic unique fallback if a manual edit collided with another action's default.
            self.bindings[a.id] = ""
        end
    end
end

function KeybindManager:syncToConfig(config)
    local target = config or self.config
    if not target then
        return
    end
    local out = {}
    for i = 1, #KeybindManager.ACTIONS do
        local id = KeybindManager.ACTIONS[i].id
        out[id] = self.bindings[id] or DEFAULT_BY_ID[id]
    end
    target.hotkeys = out
end

function KeybindManager:getKey(actionId)
    return self.bindings[actionId] or DEFAULT_BY_ID[actionId]
end

function KeybindManager:matches(actionId, key)
    local k = normalizeKey(key)
    if not k then
        return false
    end
    return self.bindings[actionId] == k
end

function KeybindManager:findActionByKey(key)
    local k = normalizeKey(key)
    if not k then
        return nil
    end
    for i = 1, #KeybindManager.ACTIONS do
        local id = KeybindManager.ACTIONS[i].id
        if self.bindings[id] == k then
            return id
        end
    end
    return nil
end

---Rebinds actionId to newKey, swapping with any conflicting action unless reserved.
---@param actionId string
---@param newKey string
---@return boolean ok, string|nil errOrSwappedAction
function KeybindManager:rebind(actionId, newKey)
    if not ACTION_BY_ID[actionId] then
        return false, "unknown action"
    end
    local k = normalizeKey(newKey)
    if not k then
        return false, "invalid key"
    end
    if KeybindManager.RESERVED_KEYS[k] then
        return false, "reserved key"
    end
    local oldKey = self.bindings[actionId]
    if oldKey == k then
        return true, nil
    end
    local conflictId = self:findActionByKey(k)
    self.bindings[actionId] = k
    if conflictId and conflictId ~= actionId then
        self.bindings[conflictId] = oldKey
    end
    self:syncToConfig()
    return true, conflictId
end

function KeybindManager:resetDefaults()
    for i = 1, #KeybindManager.ACTIONS do
        local a = KeybindManager.ACTIONS[i]
        self.bindings[a.id] = a.default
    end
    self:syncToConfig()
end

function KeybindManager.formatKey(key)
    local k = normalizeKey(key)
    if not k then
        return "-"
    end
    if k == "space" then return "Space" end
    if k == "return" then return "Enter" end
    if k == "escape" then return "Esc" end
    if #k == 1 then return string.upper(k) end
    return k:sub(1, 1):upper() .. k:sub(2)
end

return KeybindManager
