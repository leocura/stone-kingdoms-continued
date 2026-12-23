local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local json = require("libraries.json")
local KeybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")

describe("KeybindManager critical-path coverage (TST-03)", function()
    local hadOriginalFile
    local originalFileContent

    before_each(function()
        hadOriginalFile = love.filesystem.getInfo("keybinds.json") ~= nil
        if hadOriginalFile then
            originalFileContent = love.filesystem.read("keybinds.json")
        else
            originalFileContent = nil
        end
        KeybindManager:initialize()
    end)

    after_each(function()
        if hadOriginalFile and originalFileContent ~= nil then
            love.filesystem.write("keybinds.json", originalFileContent)
        else
            love.filesystem.remove("keybinds.json")
        end
        KeybindManager:initialize()
    end)

    it("returns a fresh independent table from getDefaultKeybinds", function()
        local d1 = KeybindManager:getDefaultKeybinds()
        local d2 = KeybindManager:getDefaultKeybinds()
        assert.is_table(d1[EVENT.CamUp])
        d1[EVENT.CamUp][1] = "z"
        assert.are.equal("w", d2[EVENT.CamUp][1])
        assert.are.equal("w", KeybindManager.keybinds[EVENT.CamUp][1])
    end)

    it("maps new keys without duplicating existing assignments", function()
        assert.is_true(KeybindManager:isKeyAssignedToEvent("w", EVENT.CamUp))
        assert.is_false(KeybindManager:isKeyAssignedToEvent("i", EVENT.CamUp))

        KeybindManager:mapKey("i", EVENT.CamUp)
        assert.is_true(KeybindManager:isKeyAssignedToEvent("i", EVENT.CamUp))
        local countAfterFirst = #KeybindManager.keybinds[EVENT.CamUp]

        KeybindManager:mapKey("i", EVENT.CamUp)
        assert.are.equal(countAfterFirst, #KeybindManager.keybinds[EVENT.CamUp])
    end)

    it("creates a new binding list when mapping a custom event", function()
        KeybindManager:mapKey("f9", "CustomAlphaEvent")
        assert.is_true(KeybindManager:isKeyAssignedToEvent("f9", "CustomAlphaEvent"))
        assert.are.equal("CustomAlphaEvent", KeybindManager:getEventForKeypress("f9"))
    end)

    it("resolves shared keys deterministically by priority order and alphabetical fallback", function()
        -- Escape has higher priority than ActionBar12
        KeybindManager:mapKey("x", EVENT.ActionBar12)
        KeybindManager:mapKey("x", EVENT.Escape)
        assert.are.equal(EVENT.Escape, KeybindManager:getEventForKeypress("x"))

        -- Custom events not in EVENT_PRIORITY sort alphabetically
        KeybindManager:mapKey("q", "ZetaEvent")
        KeybindManager:mapKey("q", "AlphaEvent")
        assert.are.equal("AlphaEvent", KeybindManager:getEventForKeypress("q"))

        assert.is_false(KeybindManager:getEventForKeypress("unmapped_key_xyz"))
    end)

    it("validates keybind table schemas strictly", function()
        assert.is_true(KeybindManager:validateKeybindsTable(KeybindManager:getDefaultKeybinds()))
        assert.is_false(KeybindManager:validateKeybindsTable("not-a-table"))
        assert.is_false(KeybindManager:validateKeybindsTable({ UnknownEvent = { "a" } }))
        assert.is_false(KeybindManager:validateKeybindsTable({ [EVENT.CamUp] = "w" }))
        assert.is_false(KeybindManager:validateKeybindsTable({ [EVENT.CamUp] = { 123 } }))
    end)

    it("saves and reloads valid custom keybinds from keybinds.json", function()
        KeybindManager:mapKey("k", EVENT.Screenshot)
        KeybindManager:saveKeybinds()

        KeybindManager:initialize()
        assert.is_false(KeybindManager:isKeyAssignedToEvent("k", EVENT.Screenshot))

        KeybindManager:loadKeybinds()
        assert.is_true(KeybindManager:isKeyAssignedToEvent("k", EVENT.Screenshot))
    end)

    it("recovers to defaults when keybinds.json contains corrupt JSON", function()
        love.filesystem.write("keybinds.json", "{corrupt json")
        KeybindManager:loadKeybinds()
        assert.is_true(KeybindManager:isKeyAssignedToEvent("w", EVENT.CamUp))
        assert.is_true(KeybindManager:validateKeybindsTable(KeybindManager.keybinds))
    end)

    it("backfills missing events from an incomplete keybinds.json and persists them", function()
        local partial = {
            [EVENT.CamUp] = { "i" },
        }
        love.filesystem.write("keybinds.json", json.encode(partial))
        KeybindManager:loadKeybinds()

        assert.is_true(KeybindManager:isKeyAssignedToEvent("i", EVENT.CamUp))
        assert.is_true(KeybindManager:isKeyAssignedToEvent("escape", EVENT.Escape))

        local persisted = json.decode(love.filesystem.read("keybinds.json"))
        assert.is_table(persisted[EVENT.Escape])
    end)

    it("resets to defaults when keybinds.json fails schema validation", function()
        local invalid = KeybindManager:getDefaultKeybinds()
        invalid[EVENT.CamUp] = { 999 }
        love.filesystem.write("keybinds.json", json.encode(invalid))

        KeybindManager:loadKeybinds()
        assert.is_true(KeybindManager:isKeyAssignedToEvent("w", EVENT.CamUp))
        assert.is_false(KeybindManager:isKeyAssignedToEvent(999, EVENT.CamUp))
    end)
end)
