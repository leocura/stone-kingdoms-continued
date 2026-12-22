local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local KeybindManager = require("objects.Controllers.KeybindManager")
local EVENT = require("objects.Enums.KeyEvents")
local LanguageController = require("objects.Controllers.LanguageController")
local console = require("libraries.console")

describe("Pass 3 input/startup hardening, locale lazy-loading, and console gating", function()
    describe("KeybindManager", function()
        local origKeybinds
        local origGetInfo
        local origRead
        local origWrite

        before_each(function()
            origKeybinds = KeybindManager.keybinds
            origGetInfo = love.filesystem.getInfo
            origRead = love.filesystem.read
            origWrite = love.filesystem.write
            KeybindManager:initialize()
        end)

        after_each(function()
            KeybindManager.keybinds = origKeybinds
            love.filesystem.getInfo = origGetInfo
            love.filesystem.read = origRead
            love.filesystem.write = origWrite
        end)

        it("falls back to default keybinds without crashing on corrupt/truncated JSON", function()
            local savedPayload = nil
            love.filesystem.getInfo = function(path)
                if path == "keybinds.json" then
                    return { type = "file" }
                end
                return origGetInfo(path)
            end
            love.filesystem.read = function(path)
                if path == "keybinds.json" then
                    return "{\"IncreaseGameSpeed\": [\"+\"" -- truncated JSON
                end
                return origRead(path)
            end
            love.filesystem.write = function(path, data)
                if path == "keybinds.json" then
                    savedPayload = data
                    return true
                end
                return origWrite(path, data)
            end

            KeybindManager.keybinds = {}
            assert.has_no.errors(function()
                KeybindManager:loadKeybinds()
            end)

            assert.are.same({ "+", "kp+" }, KeybindManager.keybinds[EVENT.IncreaseGameSpeed])
            assert.are.same({ "=" }, KeybindManager.keybinds[EVENT.NormalizeGameSpeed])
            assert.are.same({ "-", "kp-" }, KeybindManager.keybinds[EVENT.DecreaseGameSpeed])
            assert.is_string(savedPayload)
        end)

        it("falls back to default keybinds when keybinds.json decodes to a non-table value", function()
            love.filesystem.getInfo = function(path)
                if path == "keybinds.json" then
                    return { type = "file" }
                end
                return origGetInfo(path)
            end
            love.filesystem.read = function(path)
                if path == "keybinds.json" then
                    return "null"
                end
                return origRead(path)
            end
            love.filesystem.write = function(path, data)
                if path == "keybinds.json" then
                    return true
                end
                return origWrite(path, data)
            end

            assert.has_no.errors(function()
                KeybindManager:loadKeybinds()
            end)
            assert.are.equal(EVENT.Escape, KeybindManager:getEventForKeypress("escape"))
        end)

        it("has conflict-free default bindings for speed and action bar keys", function()
            assert.are.equal(EVENT.DecreaseGameSpeed, KeybindManager:getEventForKeypress("-"))
            assert.are.equal(EVENT.NormalizeGameSpeed, KeybindManager:getEventForKeypress("="))
            assert.are.equal(EVENT.ActionBar11, KeybindManager:getEventForKeypress("["))
            assert.are.equal(EVENT.ActionBar12, KeybindManager:getEventForKeypress("]"))
        end)

        it("resolves overlapping custom bindings deterministically by priority order", function()
            KeybindManager:mapKey("x", EVENT.ActionBar12)
            KeybindManager:mapKey("x", EVENT.DecreaseGameSpeed)
            for _ = 1, 20 do
                assert.are.equal(EVENT.DecreaseGameSpeed, KeybindManager:getEventForKeypress("x"))
            end
        end)
    end)

    describe("LanguageController", function()
        local origCurrentLang
        local origAllTranslations
        local origCurrentLanguage
        local origLines

        before_each(function()
            origCurrentLang = _G.currentLang
            origAllTranslations = LanguageController.allTranslations
            origCurrentLanguage = LanguageController.currentLanguage
            origLines = LanguageController.lines
        end)

        after_each(function()
            _G.currentLang = origCurrentLang
            LanguageController.allTranslations = origAllTranslations
            LanguageController.currentLanguage = origCurrentLanguage
            LanguageController.lines = origLines
        end)

        it("lazy-loads only base and active locale at startup and loads others on demand", function()
            _G.currentLang = "ENG"
            LanguageController:initialize()

            assert.is_table(LanguageController.allTranslations["base"])
            assert.is_table(LanguageController.allTranslations["ENG"])
            assert.is_nil(LanguageController.allTranslations["POR"])
            assert.is_nil(LanguageController.allTranslations["DEU"])

            LanguageController.currentLanguage = "POR"
            LanguageController:loadLanguage()
            assert.is_table(LanguageController.allTranslations["POR"])
            assert.is_nil(LanguageController.allTranslations["DEU"])
        end)

        it("keeps base translations immutable across language switches", function()
            _G.currentLang = "ENG"
            LanguageController:initialize()

            local baseSnapshot = LanguageController.allTranslations["base"].settings.apply
            assert.is_string(baseSnapshot)

            LanguageController.allTranslations["FAKE_A"] = {
                settings = { apply = "Apply_A", onlyA = "Value_A" },
            }
            LanguageController.allTranslations["FAKE_B"] = {
                settings = { apply = "Apply_B" },
            }

            LanguageController.currentLanguage = "FAKE_A"
            LanguageController:loadLanguage()
            assert.are.equal("Apply_A", LanguageController.lines.settings.apply)
            assert.are.equal("Value_A", LanguageController.lines.settings.onlyA)
            assert.are.equal(baseSnapshot, LanguageController.allTranslations["base"].settings.apply)
            assert.is_nil(LanguageController.allTranslations["base"].settings.onlyA)

            LanguageController.currentLanguage = "FAKE_B"
            LanguageController:loadLanguage()
            assert.are.equal("Apply_B", LanguageController.lines.settings.apply)
            assert.is_nil(LanguageController.lines.settings.onlyA)
            assert.are.equal(baseSnapshot, LanguageController.allTranslations["base"].settings.apply)
        end)

        it("raises a clear error message when loading a missing language", function()
            _G.currentLang = "ENG"
            LanguageController:initialize()
            LanguageController.currentLanguage = "NONEXISTENT_LOCALE_XYZ"

            local ok, err = pcall(function()
                LanguageController:loadLanguage()
            end)
            assert.is_false(ok)
            assert.is_string(err)
            assert.is_truthy(err:find("missing translations for NONEXISTENT_LOCALE_XYZ", 1, true))
        end)
    end)

    describe("libraries/console.lua debug gating", function()
        local origDebugMode
        local origTestCommand
        local origColorprint
        local origProbe

        before_each(function()
            origDebugMode = _G.debugMode
            origTestCommand = console.COMMANDS._pass3_test_cmd
            origColorprint = console.colorprint
            origProbe = _G._pass3_console_probe
            _G._pass3_console_probe = nil
        end)

        after_each(function()
            _G.debugMode = origDebugMode
            console.COMMANDS._pass3_test_cmd = origTestCommand
            console.colorprint = origColorprint
            _G._pass3_console_probe = origProbe
        end)

        it("blocks arbitrary Lua evaluation outside debugMode while keeping registered commands working", function()
            _G.debugMode = false
            local cmdCalled = false
            local capturedErrors = {}

            console.COMMANDS._pass3_test_cmd = function(params)
                cmdCalled = params or true
            end
            console.colorprint = function(colored)
                table.insert(capturedErrors, colored)
                origColorprint(colored)
            end

            console.execute("_pass3_test_cmd", "ok")
            assert.are.equal("ok", cmdCalled)

            console.execute("_G._pass3_console_probe = 123")
            assert.is_nil(_G._pass3_console_probe)
            assert.is_true(#capturedErrors >= 1)
            local lastMsg = capturedErrors[#capturedErrors]
            assert.is_table(lastMsg)
            assert.is_truthy(tostring(lastMsg[2]):find("debug mode", 1, true))
        end)

        it("allows arbitrary Lua evaluation when debugMode is true", function()
            _G.debugMode = true
            console.execute("_G._pass3_console_probe = 456")
            assert.are.equal(456, _G._pass3_console_probe)
        end)
    end)
end)
