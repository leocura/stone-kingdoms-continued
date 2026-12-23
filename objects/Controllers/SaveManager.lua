local bitser = require("libraries.bitser")
local loveframes = require("libraries.loveframes")
local config = require("config_file")
local Events = require("objects.Enums.Events")

local SaveManager = _G.class("SaveManager")

SaveManager.static.AUTOSAVE_INTERVAL = config.general.autosaveInterval or -1
SaveManager.static.ITEMS_PER_PAGE = 8

function SaveManager:initialize()
    self.savefiles = {}
    self.maps = {}
    self.userInterface = {}
    self.paginationControls = nil
    self.currentPage = 1
    self.lastNameIndex = 1
    self.defaultMap = {}
    self.fromPauseMenu = false
    self.autosaveEventCounter = 0

    self.savefileChunkSize = {}

    -- Guard against stacking duplicate autosave listeners across re-initializations
    if self._autosaveBusHandle and _G.bus and _G.bus.off then
        _G.bus.off(Events.OnInGameTimeChanged, self._autosaveBusHandle)
        self._autosaveBusHandle = nil
    end
    if (SaveManager.static.AUTOSAVE_INTERVAL >= 1) and _G.bus and _G.bus.on then
        self._autosaveBusHandle = _G.bus.on(Events.OnInGameTimeChanged, function()
            self:autosave()
        end)
    end
end

function SaveManager:sanitizeSaveName(name)
    if type(name) ~= "string" then
        return nil, "invalid save name"
    end
    if name:find("[%z\1-\31\127]") then
        return nil, "invalid save name: control characters are not allowed"
    end
    if name:find("[/\\]") or name:find("%.%.") then
        return nil, "invalid save name: path separators and traversal are not allowed"
    end
    local trimmed = name:match("^%s*(.-)%s*$")
    if not trimmed or #trimmed == 0 or trimmed == "." then
        return nil, "invalid save name: empty"
    end
    return string.lower(trimmed)
end

function SaveManager:getMapSizeInChunks(name)
    local foundMap = self.savefileChunkSize[name]
    if foundMap then
        return foundMap.w, foundMap.h
    end
    return 8, 8
end

function SaveManager:getMaps()
    return self.maps
end

function SaveManager:getMapMetadata(name)
    return self.maps and self.maps[name] or nil
end

function SaveManager:registerMapMetadata(metadata)
    if not metadata or not metadata.name then
        return
    end
    self.maps[metadata.name] = metadata
    local hasExplicitDefault = self.defaultMap and self.defaultMap.isDefault
    if metadata.isDefault
        or (metadata.name == "map_Fernhaven" and not hasExplicitDefault)
        or not self.defaultMap
        or not self.defaultMap.name then
        self.defaultMap = metadata
    end
end

function SaveManager:getSaveFiles()
    self.savefiles = {}
    self.maps = {}
    self.defaultMap = {}
    local files = love.filesystem.getDirectoryItems(_G.SAVEGAME_DIR)
    for _, file in ipairs(files) do
        if string.find(file, "_metadata.bin") then
            local ok, metadataSave = pcall(bitser.loadLoveFile, _G.SAVEGAME_DIR .. "/" .. file, false)
            if ok and type(metadataSave) == "table" and type(metadataSave.name) == "string" then
                self.savefiles[#self.savefiles + 1] = metadataSave
                self.savefileChunkSize[metadataSave.name] = { w = metadataSave.w or 8, h = metadataSave.h or 8 }
                if metadataSave.isMap then
                    self:registerMapMetadata(metadataSave)
                end
            else
                print(string.format("Skipping unreadable or corrupt save metadata '%s': %s",
                    tostring(file), tostring(metadataSave)))
            end
        end
    end
    print(string.format("Found %d save files", #self.savefiles))
    self:sortByDate()
end

function SaveManager:sortByDate()
    table.sort(self.savefiles, function(save1, save2)
        local date1 = (save1.dateModified or ""):gsub("-", ""):gsub(":", ""):gsub(" ", "")
        local date2 = (save2.dateModified or ""):gsub("-", ""):gsub(":", ""):gsub(" ", "")
        return date1 > date2
    end)
end

function SaveManager:findIndex(name)
    if type(name) ~= "string" then
        return nil
    end
    for index, save in ipairs(self.savefiles) do
        if save.name == name then
            return index
        end
    end
    local lowerName = string.lower(name)
    for index, save in ipairs(self.savefiles) do
        if type(save.name) == "string" and string.lower(save.name) == lowerName then
            return index
        end
    end
end

function SaveManager:getNextFreeName()
    if #self.savefiles == 0 then
        self.lastNameIndex = 1
        return "savefile 1"
    end
    local startIdx = math.max(1, self.lastNameIndex or 1)
    for pass = 1, 2 do
        local fromIdx = pass == 1 and startIdx or 1
        local toIdx = pass == 1 and 1000 or (startIdx - 1)
        for i = fromIdx, toIdx do
            local potentialName = string.format("savefile %d", i)
            local found = false
            for _, v in ipairs(self.savefiles) do
                if potentialName == v.name then
                    found = true
                    break
                end
            end
            if not found then
                self.lastNameIndex = i
                return potentialName
            end
        end
    end
    local fallbackIdx = #self.savefiles + 1
    self.lastNameIndex = fallbackIdx
    return string.format("savefile %d", fallbackIdx)
end

function SaveManager:delete(name)
    local safeName = self:sanitizeSaveName(name)
    if not safeName then
        return
    end

    -- Find the metastate in table of saves
    local idxToRemove = self:findIndex(name) or self:findIndex(safeName)
    if (type(idxToRemove) == 'nil') then
        -- Skip if save is not found
        return
    end

    -- Delete the local files
    love.filesystem.remove(string.format("%s/%s.bin", _G.SAVEGAME_DIR, safeName))
    love.filesystem.remove(string.format("%s/%s_metadata.bin", _G.SAVEGAME_DIR, safeName))

    -- Remove metastate from table of saves
    table.remove(self.savefiles, idxToRemove)

    self:updateInterface()
end

function SaveManager:save(name)
    local state, metastate = _G.state:save()

    -- Adjust and sanitize save name, if custom was supplied
    local safeName, err = self:sanitizeSaveName(name or metastate.name)
    if not safeName then
        error(err)
    end
    metastate.name = safeName

    -- Atomic save via temp files + verification + swap so a crash cannot corrupt existing saves
    local savename = string.format("%s/%s.bin", _G.SAVEGAME_DIR, metastate.name)
    local savenameMeta = string.format("%s/%s_metadata.bin", _G.SAVEGAME_DIR, metastate.name)
    local tmpState = savename .. ".tmp"
    local tmpMeta = savenameMeta .. ".tmp"

    local okState, errState = pcall(bitser.dumpLoveFile, tmpState, state)
    local stateInfo = okState and love.filesystem.getInfo(tmpState) or nil
    if not okState or not stateInfo or (stateInfo.size or 0) <= 0 then
        love.filesystem.remove(tmpState)
        error("atomic save failed (state): " .. tostring(errState or "empty payload"))
    end

    local okMeta, errMeta = pcall(bitser.dumpLoveFile, tmpMeta, metastate, true)
    local metaInfo = okMeta and love.filesystem.getInfo(tmpMeta) or nil
    if not okMeta or not metaInfo or (metaInfo.size or 0) <= 0 then
        love.filesystem.remove(tmpState)
        love.filesystem.remove(tmpMeta)
        error("atomic save failed (metadata): " .. tostring(errMeta or "empty payload"))
    end

    local function atomicCommit(tmpPath, finalPath)
        local saveDir = love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory()
        if saveDir and os and os.rename then
            local src = saveDir .. "/" .. tmpPath
            local dst = saveDir .. "/" .. finalPath
            local okRename = os.rename(src, dst)
            if okRename then
                return true
            end
        end
        local raw, readErr = love.filesystem.read(tmpPath)
        if not raw or #raw == 0 then
            error("atomic commit read failed: " .. tostring(readErr))
        end
        local okWrite, writeErr = love.filesystem.write(finalPath, raw)
        love.filesystem.remove(tmpPath)
        if not okWrite then
            error("atomic commit write failed: " .. tostring(writeErr))
        end
        return true
    end

    atomicCommit(tmpState, savename)
    atomicCommit(tmpMeta, savenameMeta)

    -- Save metastate in table of saves
    local index = self:findIndex(metastate.name)
    if (type(index) == 'nil') then
        index = #self.savefiles + 1
    end
    self.savefileChunkSize[metastate.name] = { w = metastate.w or 8, h = metastate.h or 8 }

    self.savefiles[index] = metastate

    self:sortByDate()
end

function SaveManager:copy(originalName, newName)
    -- Initialize self, if necessary
    if (type(self.savefiles) == 'nil') then
        self:initialize()
        self:getSaveFiles()
    end

    local safeOrigName = self:sanitizeSaveName(originalName)
    local safeNewName, err = self:sanitizeSaveName(newName)
    if not safeOrigName or not safeNewName then
        error(err or "invalid save name")
    end

    -- Find the original metastate in table of saves
    local originalIndex = self:findIndex(originalName) or self:findIndex(safeOrigName)
    if (type(originalIndex) == 'nil') then
        -- Skip, if the original save is not found
        return
    end
    local originalMetastate = self.savefiles[originalIndex]
    local origFileName = self:sanitizeSaveName(originalMetastate.name) or safeOrigName

    -- Create new metastate
    local newMetastate = loveframes.DeepCopy(originalMetastate)
    newMetastate.name = safeNewName
    newMetastate.dateCreated = os.date("%Y-%m-%d %X")
    newMetastate.dateModified = newMetastate.dateCreated

    -- Copy the save payload as raw bytes (avoids bitser deserialization/FFI validator issues)
    local originalSavename = string.format("%s/%s.bin", _G.SAVEGAME_DIR, origFileName)
    local rawBytes, readErr = love.filesystem.read(originalSavename)
    if not rawBytes then
        return false, string.format("failed to read save '%s': %s", originalSavename, tostring(readErr))
    end

    -- Save the local files
    local newSavename = string.format("%s/%s.bin", _G.SAVEGAME_DIR, newMetastate.name)
    local newSavenameMeta = string.format("%s/%s_metadata.bin", _G.SAVEGAME_DIR, newMetastate.name)

    local okWrite, writeErr = love.filesystem.write(newSavename, rawBytes)
    if not okWrite then
        return false, string.format("failed to write save '%s': %s", newSavename, tostring(writeErr))
    end

    local okMeta, metaErr = pcall(bitser.dumpLoveFile, newSavenameMeta, newMetastate, true)
    if not okMeta then
        love.filesystem.remove(newSavename)
        return false, string.format("failed to write metadata '%s': %s", newSavenameMeta, tostring(metaErr))
    end

    -- Save new metastate in table of saves
    local newIndex = self:findIndex(newMetastate.name)
    if (type(newIndex) == 'nil') then
        newIndex = #self.savefiles + 1
    end

    self.savefiles[newIndex] = newMetastate

    self:sortByDate()
    return true
end

function SaveManager:load(name)
    local safeName = self:sanitizeSaveName(name)
    if not safeName then
        return
    end
    local filename = string.format("%s/%s.bin", _G.SAVEGAME_DIR, safeName)
    for _, save in ipairs(self.savefiles) do
        if save.name == name or (type(save.name) == "string" and string.lower(save.name) == safeName) then
            if self.fromPauseMenu then
                if _G.state and _G.state.destroy then
                    _G.state:destroy()
                end
                self.fromPauseMenu = false
                if loveframes and loveframes.TogglePause then
                    loveframes.TogglePause()
                end
                if loveframes and loveframes.SetState then
                    loveframes.SetState()
                end
            end
            _G.state.newGame = save.isMap and true or false
            _G.state:load(filename, save.compressed)
            return
        end
    end
end

function SaveManager:registerListItem(item, i)
    self.userInterface[i] = item
end

function SaveManager:registerPaginationControls(prevButton, nextButton, pageText)
    self.paginationControls = {
        prevButton = prevButton,
        nextButton = nextButton,
        pageText = pageText,
    }
end

function SaveManager:getSaveEntries()
    local entries = {}
    for _, savegame in ipairs(self.savefiles) do
        if not savegame.isMap then
            entries[#entries + 1] = savegame
        end
    end
    return entries
end

function SaveManager:getPageCount()
    local total = #self:getSaveEntries()
    return math.max(1, math.ceil(total / SaveManager.static.ITEMS_PER_PAGE))
end

function SaveManager:setPage(page)
    local pageCount = self:getPageCount()
    self.currentPage = math.max(1, math.min(pageCount, page or 1))
    self:updateInterface(self.fromPauseMenu)
    return self.currentPage
end

function SaveManager:nextPage()
    return self:setPage((self.currentPage or 1) + 1)
end

function SaveManager:prevPage()
    return self:setPage((self.currentPage or 1) - 1)
end

function SaveManager:updateInterface(fromPauseMenu)
    if fromPauseMenu ~= nil then
        self.fromPauseMenu = fromPauseMenu
    end
    local perPage = SaveManager.static.ITEMS_PER_PAGE
    for i = 1, perPage do
        if self.userInterface[i] then
            self.userInterface[i]:hide()
        end
    end
    local entries = self:getSaveEntries()
    local pageCount = math.max(1, math.ceil(#entries / perPage))
    self.currentPage = math.max(1, math.min(pageCount, self.currentPage or 1))
    local startIndex = (self.currentPage - 1) * perPage + 1
    for slot = 1, perPage do
        local savegame = entries[startIndex + slot - 1]
        local item = self.userInterface[slot]
        if savegame and item then
            item:setValues(savegame.name, savegame.mapName, savegame.dateModified, savegame.version)
            item:show()
        end
    end
    if self.paginationControls then
        local showControls = pageCount > 1
        if self.paginationControls.prevButton then
            self.paginationControls.prevButton:SetVisible(showControls and self.currentPage > 1)
        end
        if self.paginationControls.nextButton then
            self.paginationControls.nextButton:SetVisible(showControls and self.currentPage < pageCount)
        end
        if self.paginationControls.pageText then
            self.paginationControls.pageText:SetVisible(showControls)
            self.paginationControls.pageText:SetText(string.format("%d / %d", self.currentPage, pageCount))
        end
    end
end

function SaveManager:autosave()
    -- Skip every N events (in-game months)
    self.autosaveEventCounter = self.autosaveEventCounter + 1
    if self.autosaveEventCounter % SaveManager.static.AUTOSAVE_INTERVAL ~= 0 then
        return
    end

    -- Perform save
    self:save('autosave')
end

return SaveManager:new()
