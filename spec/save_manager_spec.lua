local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local SaveManager = require("objects.Controllers.SaveManager")

local function makeMockListItem()
    return {
        visible = false,
        lastValues = nil,
        hide = function(self)
            self.visible = false
        end,
        show = function(self)
            self.visible = true
        end,
        setValues = function(self, name, mapName, dateModified, version)
            self.lastValues = {
                name = name,
                mapName = mapName,
                dateModified = dateModified,
                version = version,
            }
        end,
    }
end

local function makeMockControl()
    return {
        visible = nil,
        text = nil,
        SetVisible = function(self, v)
            self.visible = v
        end,
        SetText = function(self, t)
            self.text = t
        end,
    }
end

describe("SaveManager critical-path coverage (TST-03)", function()
    local originalSaveDir
    local originalState
    local originalAutosaveInterval
    local testSaveDir

    before_each(function()
        originalSaveDir = _G.SAVEGAME_DIR
        originalState = _G.state
        originalAutosaveInterval = SaveManager.class.static.AUTOSAVE_INTERVAL

        testSaveDir = "tst03_save_manager_spec_tmp"
        _G.SAVEGAME_DIR = testSaveDir
        love.filesystem.createDirectory(testSaveDir)
        for _, file in ipairs(love.filesystem.getDirectoryItems(testSaveDir)) do
            love.filesystem.remove(testSaveDir .. "/" .. file)
        end

        SaveManager:initialize()
    end)

    after_each(function()
        for _, file in ipairs(love.filesystem.getDirectoryItems(testSaveDir)) do
            love.filesystem.remove(testSaveDir .. "/" .. file)
        end
        love.filesystem.remove(testSaveDir)

        _G.SAVEGAME_DIR = originalSaveDir
        _G.state = originalState
        SaveManager.class.static.AUTOSAVE_INTERVAL = originalAutosaveInterval
        SaveManager:initialize()
    end)

    describe("sanitizeSaveName", function()
        it("trims whitespace and lowercases valid save names", function()
            local safe, err = SaveManager:sanitizeSaveName("  My_Save 01  ")
            assert.is_nil(err)
            assert.are.equal("my_save 01", safe)
        end)

        it("rejects non-strings, empty names, and dot-only names", function()
            assert.is_nil((SaveManager:sanitizeSaveName(nil)))
            assert.is_nil((SaveManager:sanitizeSaveName(123)))
            assert.is_nil((SaveManager:sanitizeSaveName("")))
            assert.is_nil((SaveManager:sanitizeSaveName("   ")))
            assert.is_nil((SaveManager:sanitizeSaveName(".")))
        end)

        it("rejects path traversal, separators, and control characters", function()
            assert.is_nil((SaveManager:sanitizeSaveName("../escape")))
            assert.is_nil((SaveManager:sanitizeSaveName("dir/file")))
            assert.is_nil((SaveManager:sanitizeSaveName("dir\\file")))
            assert.is_nil((SaveManager:sanitizeSaveName("bad\0name")))
            assert.is_nil((SaveManager:sanitizeSaveName("bad\nname")))
            assert.is_nil((SaveManager:sanitizeSaveName("bad\127name")))
        end)
    end)

    describe("map metadata and chunk sizing", function()
        it("selects default map with explicit isDefault > map_Fernhaven > first precedence", function()
            SaveManager:registerMapMetadata({ name = "map_alpha", w = 4, h = 4 })
            assert.are.equal("map_alpha", SaveManager.defaultMap.name)

            SaveManager:registerMapMetadata({ name = "map_Fernhaven", w = 8, h = 8 })
            assert.are.equal("map_Fernhaven", SaveManager.defaultMap.name)

            SaveManager:registerMapMetadata({ name = "map_custom", w = 6, h = 6, isDefault = true })
            assert.are.equal("map_custom", SaveManager.defaultMap.name)

            -- Later non-default Fernhaven does not override explicit isDefault
            SaveManager:registerMapMetadata({ name = "map_Fernhaven", w = 8, h = 8 })
            assert.are.equal("map_custom", SaveManager.defaultMap.name)
        end)

        it("ignores nil or nameless metadata and returns registered or fallback chunk sizes", function()
            SaveManager:registerMapMetadata(nil)
            SaveManager:registerMapMetadata({})
            assert.is_nil(SaveManager:getMapMetadata("missing"))

            SaveManager.savefileChunkSize["custom_map"] = { w = 12, h = 10 }
            local w, h = SaveManager:getMapSizeInChunks("custom_map")
            assert.are.equal(12, w)
            assert.are.equal(10, h)

            local dw, dh = SaveManager:getMapSizeInChunks("unknown_map")
            assert.are.equal(8, dw)
            assert.are.equal(8, dh)
        end)
    end)

    describe("indexing, sorting, and free name generation", function()
        it("finds saves by exact match first and falls back to case-insensitive match", function()
            SaveManager.savefiles = {
                { name = "AlphaSave", dateModified = "2026-01-01 10:00:00" },
                { name = "beta", dateModified = "2026-01-02 10:00:00" },
            }
            assert.are.equal(1, SaveManager:findIndex("AlphaSave"))
            assert.are.equal(1, SaveManager:findIndex("alphasave"))
            assert.are.equal(2, SaveManager:findIndex("BETA"))
            assert.is_nil(SaveManager:findIndex("gamma"))
            assert.is_nil(SaveManager:findIndex(42))
        end)

        it("sorts saves newest-first by dateModified and handles missing timestamps", function()
            SaveManager.savefiles = {
                { name = "older", dateModified = "2025-12-01 08:00:00" },
                { name = "missing_date" },
                { name = "newest", dateModified = "2026-06-15 12:30:00" },
            }
            SaveManager:sortByDate()
            assert.are.equal("newest", SaveManager.savefiles[1].name)
            assert.are.equal("older", SaveManager.savefiles[2].name)
            assert.are.equal("missing_date", SaveManager.savefiles[3].name)
        end)

        it("generates sequential free save names skipping occupied slots", function()
            assert.are.equal("savefile 1", SaveManager:getNextFreeName())
            SaveManager.savefiles = {
                { name = "savefile 1" },
                { name = "savefile 2" },
            }
            assert.are.equal("savefile 3", SaveManager:getNextFreeName())
            assert.are.equal(3, SaveManager.lastNameIndex)
        end)
    end)

    describe("pagination and UI slot updates", function()
        it("filters out maps, clamps pages, and updates registered UI controls", function()
            SaveManager.savefiles = {
                { name = "map_one", isMap = true, mapName = "One", dateModified = "2026-01-01", version = "1" },
            }
            for i = 1, 10 do
                SaveManager.savefiles[#SaveManager.savefiles + 1] = {
                    name = string.format("slot_%02d", i),
                    isMap = false,
                    mapName = "Fernhaven",
                    dateModified = string.format("2026-01-%02d", i),
                    version = "0.5",
                }
            end

            local slots = {}
            for i = 1, SaveManager.class.ITEMS_PER_PAGE do
                slots[i] = makeMockListItem()
                SaveManager:registerListItem(slots[i], i)
            end
            local prevBtn = makeMockControl()
            local nextBtn = makeMockControl()
            local pageText = makeMockControl()
            SaveManager:registerPaginationControls(prevBtn, nextBtn, pageText)

            assert.are.equal(10, #SaveManager:getSaveEntries())
            assert.are.equal(2, SaveManager:getPageCount())

            assert.are.equal(1, SaveManager:setPage(0))
            assert.is_false(prevBtn.visible)
            assert.is_true(nextBtn.visible)
            assert.is_true(pageText.visible)
            assert.are.equal("1 / 2", pageText.text)
            assert.is_true(slots[1].visible)
            assert.are.equal("slot_01", slots[1].lastValues.name)
            assert.is_true(slots[8].visible)

            assert.are.equal(2, SaveManager:nextPage())
            assert.is_true(prevBtn.visible)
            assert.is_false(nextBtn.visible)
            assert.are.equal("2 / 2", pageText.text)
            assert.is_true(slots[1].visible)
            assert.are.equal("slot_09", slots[1].lastValues.name)
            assert.is_true(slots[2].visible)
            assert.are.equal("slot_10", slots[2].lastValues.name)
            assert.is_false(slots[3].visible)

            assert.are.equal(2, SaveManager:setPage(99))
            assert.are.equal(1, SaveManager:prevPage())
        end)
    end)

    describe("disk round-trip (save, getSaveFiles, load, delete, autosave)", function()
        it("saves/reloads state and metadata, tolerates corrupt metadata, and deletes cleanly", function()
            local loadedArgs = nil
            _G.state = {
                newGame = true,
                save = function()
                    return { gold = 777, tier = 2 }, {
                        name = "ignored_default",
                        mapName = "Fernhaven",
                        dateModified = "2026-12-22 18:00:00",
                        version = "0.5",
                        w = 6,
                        h = 6,
                        compressed = true,
                        isMap = false,
                    }
                end,
                load = function(_, filename, compressed)
                    loadedArgs = { filename = filename, compressed = compressed }
                end,
            }

            SaveManager:save("Campaign_One")
            assert.is_not_nil(love.filesystem.getInfo(testSaveDir .. "/campaign_one.bin"))
            assert.is_not_nil(love.filesystem.getInfo(testSaveDir .. "/campaign_one_metadata.bin"))

            -- Write an intentionally corrupt metadata file alongside the valid save
            love.filesystem.write(testSaveDir .. "/corrupt_metadata.bin", "not-valid-bitser-data!!!")

            -- Also write a map save + metadata file to verify map registration
            bitser.dumpLoveFile(testSaveDir .. "/map_test.bin", { savename = "map_test", isMap = true }, true)
            bitser.dumpLoveFile(testSaveDir .. "/map_test_metadata.bin", {
                name = "map_test",
                isMap = true,
                w = 4,
                h = 5,
                dateModified = "2026-12-21 12:00:00",
                compressed = false,
            }, true)

            SaveManager:getSaveFiles()
            assert.are.equal(2, #SaveManager.savefiles)
            assert.is_not_nil(SaveManager:getMapMetadata("map_test"))
            local mw, mh = SaveManager:getMapSizeInChunks("map_test")
            assert.are.equal(4, mw)
            assert.are.equal(5, mh)

            -- Loading a regular save sets newGame = false
            SaveManager:load("campaign_one")
            assert.is_false(_G.state.newGame)
            assert.is_not_nil(loadedArgs)
            assert.are.equal(testSaveDir .. "/campaign_one.bin", loadedArgs.filename)
            assert.is_true(loadedArgs.compressed)

            -- Loading a map sets newGame = true
            SaveManager:load("map_test")
            assert.is_true(_G.state.newGame)
            assert.are.equal(testSaveDir .. "/map_test.bin", loadedArgs.filename)

            -- Deleting removes both .bin files and removes the entry
            SaveManager:delete("campaign_one")
            assert.is_nil(love.filesystem.getInfo(testSaveDir .. "/campaign_one.bin"))
            assert.is_nil(love.filesystem.getInfo(testSaveDir .. "/campaign_one_metadata.bin"))
            assert.is_nil(SaveManager:findIndex("campaign_one"))
        end)

        it("triggers autosave only on every AUTOSAVE_INTERVAL tick", function()
            local savedCount = 0
            SaveManager.class.static.AUTOSAVE_INTERVAL = 3
            SaveManager:initialize()
            _G.state = {
                save = function()
                    savedCount = savedCount + 1
                    return { tick = savedCount }, {
                        name = "autosave",
                        dateModified = "2026-12-22 19:00:00",
                        w = 2,
                        h = 2,
                    }
                end,
            }

            SaveManager:autosave()
            SaveManager:autosave()
            assert.are.equal(0, savedCount)
            SaveManager:autosave()
            assert.are.equal(1, savedCount)
            assert.is_not_nil(SaveManager:findIndex("autosave"))
        end)
    end)
end)
