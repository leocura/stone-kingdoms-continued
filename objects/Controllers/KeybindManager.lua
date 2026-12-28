---@class KeybindManager
local KeybindManager = _G.class("KeybindManager")
local json = require("libraries.json")
local EVENT = require("objects.Enums.KeyEvents")

local EVENT_PRIORITY = {
    EVENT.IncreaseGameSpeed,
    EVENT.NormalizeGameSpeed,
    EVENT.DecreaseGameSpeed,
    EVENT.Screenshot,
    EVENT.Escape,
    EVENT.ToggleDebugView,
    EVENT.CenterViewToKeep,
    EVENT.CenterViewToGranary,
    EVENT.CenterViewToRaid,
    EVENT.ToggleLedger,
    EVENT.ToggleBrush,
    EVENT.ToggleDestruction,
    EVENT.LedgerTabCycle,
    EVENT.CamUp,
    EVENT.CamLeft,
    EVENT.CamDown,
    EVENT.CamRight,
    EVENT.ActionBar1,
    EVENT.ActionBar2,
    EVENT.ActionBar3,
    EVENT.ActionBar4,
    EVENT.ActionBar5,
    EVENT.ActionBar6,
    EVENT.ActionBar7,
    EVENT.ActionBar8,
    EVENT.ActionBar9,
    EVENT.ActionBar10,
    EVENT.ActionBar11,
    EVENT.ActionBar12,
}

local function buildDefaultKeybinds()
    return {
        [EVENT.IncreaseGameSpeed]   = { "+", "kp+" },
        [EVENT.NormalizeGameSpeed]  = { "=" },
        [EVENT.DecreaseGameSpeed]   = { "-", "kp-" },
        [EVENT.Screenshot]          = { "f12" },
        [EVENT.Escape]              = { "escape" },
        [EVENT.ToggleDebugView]     = { "f2" },
        [EVENT.CenterViewToKeep]    = { "h" },
        [EVENT.CenterViewToGranary] = { "g" },
        [EVENT.CenterViewToRaid]    = { "space" },
        [EVENT.ToggleLedger]        = { "l" },
        [EVENT.ToggleBrush]         = { "b" },
        [EVENT.ToggleDestruction]   = { "delete" },
        [EVENT.LedgerTabCycle]      = { "tab" },
        [EVENT.CamUp]               = { "w", "up" },
        [EVENT.CamLeft]             = { "a", "left" },
        [EVENT.CamDown]             = { "s", "down" },
        [EVENT.CamRight]            = { "d", "right" },
        [EVENT.ActionBar1]          = { "1" },
        [EVENT.ActionBar2]          = { "2" },
        [EVENT.ActionBar3]          = { "3" },
        [EVENT.ActionBar4]          = { "4" },
        [EVENT.ActionBar5]          = { "5" },
        [EVENT.ActionBar6]          = { "6" },
        [EVENT.ActionBar7]          = { "7" },
        [EVENT.ActionBar8]          = { "8" },
        [EVENT.ActionBar9]          = { "9" },
        [EVENT.ActionBar10]         = { "0" },
        [EVENT.ActionBar11]         = { "[" },
        [EVENT.ActionBar12]         = { "]" },
    }
end

function KeybindManager:initialize()
    ---@type table<keyEvents, love.KeyConstant[]>
    self.keybinds = buildDefaultKeybinds()
end

--- Returns a fresh table of default keybinds.
---@return table<keyEvents, love.KeyConstant[]>
function KeybindManager:getDefaultKeybinds()
    return buildDefaultKeybinds()
end

--How to use:
-- 1. Add your desired keybind to the above table like this:
-- [EVENT.GenericNameHere] = {"key", "alternativekey"},

-- 2. Add your desired keybind to \objects\Enums\KeyEvents script in it's table like this:
-- GenericNameHere   = "GenericNameHere",

-- 3. Require the KeybindManager in your script.
-- local keybindManager = require("objects.Controllers.KeybindManager")

-- 4. Require the KeyEvents in your script.
-- local EVENT = require("objects.Enums.KeyEvents")

-- 5. Add this line of code in a keypressed() callback.
-- local event = keybindManager:getEventForKeypress(key)

-- 6. Utilize your keybind in if statements.
-- if event == EVENT.GenericNameHere

-- 7. Done.


--- Assigns a key to a certain Keybind.
---@param keyInput love.KeyConstant
---@param event keyEvents
function KeybindManager:mapKey(keyInput, event)
    -- check if key is already associated with this event
    if self:isKeyAssignedToEvent(keyInput, event) then return end
    if not self.keybinds[event] then
        self.keybinds[event] = {}
    end
    table.insert(self.keybinds[event], keyInput)
end

--- Checks if a key is assigned to an event.
---@param key love.KeyConstant
---@param event keyEvents
---@return boolean
function KeybindManager:isKeyAssignedToEvent(key, event)
    if self.keybinds[event] then
        for _, comparedKey in ipairs(self.keybinds[event]) do
            if key == comparedKey then return true end
        end
    end
    return false
end

--- Returns an event that matches the input key in deterministic priority order.
---@param key love.KeyConstant
---@return keyEvents|false
function KeybindManager:getEventForKeypress(key)
    local checked = {}
    for _, event in ipairs(EVENT_PRIORITY) do
        checked[event] = true
        if self:isKeyAssignedToEvent(key, event) then
            return event
        end
    end
    -- Deterministic fallback for any custom/non-standard event keys
    local extras = {}
    for event, _ in pairs(self.keybinds) do
        if not checked[event] then
            table.insert(extras, event)
        end
    end
    table.sort(extras, function(a, b)
        return tostring(a) < tostring(b)
    end)
    for _, event in ipairs(extras) do
        if self:isKeyAssignedToEvent(key, event) then
            return event
        end
    end
    return false
end

--- Validates if the keybinds table is in proper format.
---@private
---@return boolean valid the keybinds table is formatted
function KeybindManager:validateKeybindsTable(keybinds)
    if type(keybinds) ~= "table" then return false end
    for key, value in pairs(keybinds) do
        if EVENT[key] == nil then return false end
        if type(value) ~= "table" then return false end
        for _, scancode in ipairs(value) do
            if type(scancode) ~= "string" then return false end
        end
    end
    return true
end

--- Saves the current Keybinds to the .json file, if the file does not exists, it creates one.
function KeybindManager:saveKeybinds()
    if not love.filesystem.getInfo("keybinds.json") then
        love.filesystem.write("keybinds.json", "")
        print("Writing new Keybinds file!")
    end
    love.filesystem.write("keybinds.json", json.encode(self.keybinds))
end

--- Loads the Keybinds out of the keybind .json file, if it exists.
function KeybindManager:loadKeybinds()
    if love.filesystem.getInfo("keybinds.json") then
        local okRead, rawContent, readErr = pcall(love.filesystem.read, "keybinds.json")
        if not okRead or type(rawContent) ~= "string" then
            print("Warning: failed to read keybinds.json (" ..
                tostring(readErr or rawContent) .. "). Falling back to defaults.")
            self.keybinds = buildDefaultKeybinds()
            self:saveKeybinds()
            return
        end

        local okDecode, loadedKeybinds = pcall(json.decode, rawContent)
        if not okDecode or type(loadedKeybinds) ~= "table" then
            print("Warning: failed to decode keybinds.json (" ..
                tostring(loadedKeybinds) .. "). Falling back to defaults.")
            self.keybinds = buildDefaultKeybinds()
            self:saveKeybinds()
            return
        end

        -- Check for missing keybindings
        local defaults = buildDefaultKeybinds()
        local incomplete = false
        for key, value in pairs(defaults) do
            if loadedKeybinds[key] == nil then
                print("Keybinds incomplete, added missing keybindings for", key)
                incomplete = true
                loadedKeybinds[key] = value
            end
        end
        if self:validateKeybindsTable(loadedKeybinds) then
            self.keybinds = loadedKeybinds
            print("Found a valid keybind file!")
            if incomplete then
                self:saveKeybinds()
            end
        else
            print("Found keybinds, but they are not valid. Falling back to defaults.")
            self.keybinds = buildDefaultKeybinds()
            self:saveKeybinds()
        end
    else
        print("No keybind file found, generating one...")
        self.keybinds = buildDefaultKeybinds()
        self:saveKeybinds()
    end
end

---@type KeybindManager
local manager = KeybindManager:new()
return manager
