-- Freebuild Modal: preset, seed, biome, world size, raid toggle, and rival AI Lord selection.
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local Biomes = require("src.data.biomes")
local Lords = require("src.data.lords")

local FreebuildModal = {}
FreebuildModal.__index = FreebuildModal

FreebuildModal.PRESETS = { "fernhaven", "grasslands" }
FreebuildModal.SIZES = {
    { label = "128 × 128", chunks = 4 },
    { label = "256 × 256", chunks = 8 },
    { label = "384 × 384", chunks = 12 },
    { label = "512 × 512", chunks = 16 },
}

local function cycleIndex(idx, delta, count)
    return ((idx - 1 + delta) % count) + 1
end

---@param opts? table { preset, seed, biome, chunks, raidsEnabled, lordSlug, onStart, onClose }
---@return table
function FreebuildModal.new(opts)
    local options = opts or {}
    local presetIdx = 1
    for i = 1, #FreebuildModal.PRESETS do
        if FreebuildModal.PRESETS[i] == options.preset then
            presetIdx = i
            break
        end
    end
    local biomeIdx = 2 -- river_valley default matches fernhaven
    for i = 1, #Biomes.ORDER do
        if Biomes.ORDER[i] == options.biome then
            biomeIdx = i
            break
        end
    end
    local sizeIdx = 2 -- 256x256 default
    for i = 1, #FreebuildModal.SIZES do
        if FreebuildModal.SIZES[i].chunks == options.chunks then
            sizeIdx = i
            break
        end
    end
    local lordIdx = 1
    for i = 1, #Lords.ORDER do
        if Lords.ORDER[i] == options.lordSlug then
            lordIdx = i
            break
        end
    end

    return setmetatable({
        id = "freebuild_modal",
        presetIdx = presetIdx,
        biomeIdx = biomeIdx,
        sizeIdx = sizeIdx,
        lordIdx = lordIdx,
        seedText = tostring(options.seed or 1337),
        raidsEnabled = options.raidsEnabled == true,
        onStart = options.onStart,
        onClose = options.onClose,
        _rngCounter = 1,
    }, FreebuildModal)
end

function FreebuildModal:getConfig()
    local preset = FreebuildModal.PRESETS[self.presetIdx]
    local biomeSlug = Biomes.ORDER[self.biomeIdx]
    local sizeDef = FreebuildModal.SIZES[self.sizeIdx]
    local lordSlug = Lords.ORDER[self.lordIdx]
    local parsedSeed = math.floor(tonumber(self.seedText) or 1337)
    if parsedSeed < 0 then parsedSeed = -parsedSeed end
    return {
        preset = preset,
        biome = biomeSlug,
        chunks = sizeDef.chunks,
        seed = parsedSeed,
        raidsEnabled = self.raidsEnabled,
        lordSlug = lordSlug,
    }
end

function FreebuildModal:randomizeSeed()
    self._rngCounter = self._rngCounter + 1
    local t = (love and love.timer and love.timer.getTime) and math.floor(love.timer.getTime() * 1000) or os.time()
    local mixed = ((t * 1103515245) + self._rngCounter * 12345) % 999999
    if mixed < 1 then mixed = mixed + 1337 end
    self.seedText = tostring(math.floor(mixed))
end

function FreebuildModal:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH)
    local panelR = Layout.center(screenW, screenH, 520, 410)
    local closeFn = self.onClose
    widgets:drawPanel(panelR, {
        id = "freebuild_panel",
        title = "Freebuild Setup",
        goldTrim = true,
        onClose = closeFn,
    })

    local inner = Layout.inset(panelR, 22, 52, 22, 20)
    local rows = Layout.vstack(inner, 6, 36, 10)

    local presetSlug = FreebuildModal.PRESETS[self.presetIdx]
    local presetLabel = presetSlug == "fernhaven" and "Fernhaven" or "Grasslands"
    widgets:drawStepper("fb:preset", rows[1], "Map Preset", presetLabel, function()
        self.presetIdx = cycleIndex(self.presetIdx, -1, #FreebuildModal.PRESETS)
    end, function()
        self.presetIdx = cycleIndex(self.presetIdx, 1, #FreebuildModal.PRESETS)
    end)

    local biomeSlug = Biomes.ORDER[self.biomeIdx]
    local biomeDef = Biomes.DEFS[biomeSlug]
    widgets:drawStepper("fb:biome", rows[2], "Biome", biomeDef and biomeDef.name or biomeSlug, function()
        self.biomeIdx = cycleIndex(self.biomeIdx, -1, #Biomes.ORDER)
    end, function()
        self.biomeIdx = cycleIndex(self.biomeIdx, 1, #Biomes.ORDER)
    end)

    local sizeDef = FreebuildModal.SIZES[self.sizeIdx]
    widgets:drawStepper("fb:size", rows[3], "World Size", sizeDef.label, function()
        self.sizeIdx = cycleIndex(self.sizeIdx, -1, #FreebuildModal.SIZES)
    end, function()
        self.sizeIdx = cycleIndex(self.sizeIdx, 1, #FreebuildModal.SIZES)
    end)

    -- Seed input + Randomize button
    local labelW = math.floor(rows[4].w * 0.44)
    widgets:drawText("Seed", rows[4].x, rows[4].y + 9, {
        color = widgets.theme.colors.textMuted,
        fontSize = 13,
    })
    local inputW = rows[4].w - labelW - 96
    widgets:drawTextInput("fb:seed", Layout.rect(rows[4].x + labelW, rows[4].y + 2, inputW, 32), self.seedText, {
        maxLen = 10,
        filter = "^[0-9]+$",
        placeholder = "1337",
        onChange = function(val) self.seedText = val end,
    })
    widgets:drawButton("fb:rand_seed", Layout.rect(rows[4].x + labelW + inputW + 8, rows[4].y + 2, 88, 32), "Random", {
        fontSize = 12,
        onClick = function() self:randomizeSeed() end,
    })

    widgets:drawCheckbox("fb:raids", rows[5], "Enable Rival Raids", self.raidsEnabled, function(checked)
        self.raidsEnabled = checked
    end)

    if self.raidsEnabled then
        local lordSlug = Lords.ORDER[self.lordIdx]
        local lord = Lords.getProfile(lordSlug)
        widgets:drawStepper("fb:lord", rows[6], "Rival Lord", lord and (lord.name .. " (" .. lord.title .. ")") or lordSlug, function()
            self.lordIdx = cycleIndex(self.lordIdx, -1, #Lords.ORDER)
        end, function()
            self.lordIdx = cycleIndex(self.lordIdx, 1, #Lords.ORDER)
        end)
    else
        widgets:drawText("Peaceful sandbox — build at your own pace.", rows[6].x, rows[6].y + 9, {
            color = widgets.theme.colors.textMuted,
            fontSize = 12,
        })
    end

    local footerY = panelR.y + panelR.h - 56
    local footerCols = Layout.columns(Layout.rect(inner.x, footerY, inner.w, 38), 2, 16)
    widgets:drawButton("fb:back", footerCols[1], "Back", {
        onClick = function() if self.onClose then self.onClose() end end,
    })
    widgets:drawButton("fb:start", footerCols[2], "Start Kingdom", {
        selected = true,
        onClick = function()
            if self.onStart then self.onStart(self:getConfig()) end
        end,
    })
end

function FreebuildModal:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "modal",
        modal = true,
        cancelPop = true,
        onCancel = function()
            if self.onClose then
                self.onClose()
                return false
            end
            return true
        end,
        onMousePressed = function(x, y, button)
            widgets:handleMousePressed(x, y, button)
            return true
        end,
        onMouseMoved = function(x, y)
            widgets:handleMouseMoved(x, y)
            return true
        end,
        onMouseReleased = function(x, y, button)
            widgets:handleMouseReleased(x, y, button)
            return true
        end,
        onWheelMoved = function(dx, dy)
            widgets:handleWheelMoved(dx, dy)
            return true
        end,
        onKeyPressed = function(key)
            if widgets.focusedInputId then
                return widgets:handleKeyPressed(key)
            end
            if key == "return" or key == "kpenter" then
                if self.onStart then self.onStart(self:getConfig()) end
                return true
            end
            return false
        end,
        onTextInput = function(text)
            return widgets:handleTextInput(text)
        end,
    }
end

return FreebuildModal
