local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local ActionBarButton = require("states.ui.ActionBarButton")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local SeasonCalendar = require("objects.Economy.SeasonCalendar")
local EconomyText = require("objects.Economy.EconomyText")

local scale = actionBar.element.scalex
local WheatFarmUI = {}

WheatFarmUI.scale = scale
WheatFarmUI.currentFarm = nil

local MAX_CROP_SLOTS = 3
local wheatIconImage = love.graphics.newImage("assets/ui/goods/wheatIcon.png")

local CROP_TOOLTIP_KEYS = {
    rye = {
        key = "farm.ryeTooltip",
        fallback = "Rye: Hardy low-spoilage grain for Rye Bread",
    },
    barley = {
        key = "farm.barleyTooltip",
        fallback = "Barley: Brewed into Strong Ale at the Brewery",
    },
    fine_wheat = {
        key = "farm.fineWheatTooltip",
        fallback = "Fine Wheat: High-morale grain for White Bread",
    },
}

local function createTooltipFor(widget, title, body)
    local tooltip = loveframes.Create("tooltip")
    if tooltip and tooltip.SetObject then
        tooltip:SetObject(widget)
        if tooltip.SetState then
            tooltip:SetState(states.STATE_WHEAT_FARM)
        end
        if tooltip.SetPadding then
            tooltip:SetPadding(8)
        end
        tooltip.visible = false
        if tooltip.SetText then
            tooltip:SetText(body or "", title or "")
        end
    end
    return tooltip
end

local function makeParchmentCard(x, y, w, h)
    local card = loveframes.Create("image")
    card:SetState(states.STATE_WHEAT_FARM)
    card:SetImage(wheatIconImage)
    card:SetPos(x, y)
    card:SetSize(w, h)
    card.disablehover = true
    card.clickable = false
    card.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local cx, cy = self:GetX(), self:GetY()
        local cw, ch = self:GetWidth(), self:GetHeight()
        love.graphics.push("all")
        love.graphics.setColor(0.89, 0.83, 0.68, 0.94)
        love.graphics.rectangle("fill", cx, cy, cw, ch, 4, 4)
        love.graphics.setColor(0.44, 0.31, 0.16, 0.95)
        love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", cx, cy, cw, ch, 4, 4)
        love.graphics.pop()
    end
    return card
end

local function formatButtonDraw(btn, opts)
    local textLeftPad = (opts and opts.textLeftPad) or 0
    btn.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local x, y = self:GetX(), self:GetY()
        local w, h = self:GetWidth(), self:GetHeight()
        local hover = self:GetHover()
        local down = self:GetDown()
        local enabled = self:GetEnabled() and self:GetClickable()
        local selected = self._selected == true

        local bgR, bgG, bgB, bgA = 0.25, 0.19, 0.13, 0.92
        local brR, brG, brB, brA = 0.62, 0.48, 0.28, 0.95
        local txR, txG, txB, txA = 0.96, 0.91, 0.79, 1

        if not enabled then
            bgR, bgG, bgB, bgA = 0.22, 0.19, 0.16, 0.55
            brR, brG, brB, brA = 0.45, 0.39, 0.30, 0.50
            txR, txG, txB, txA = 0.62, 0.58, 0.50, 0.70
        elseif selected then
            bgR, bgG, bgB, bgA = 0.45, 0.32, 0.15, 0.98
            brR, brG, brB, brA = 0.95, 0.78, 0.34, 1
            txR, txG, txB, txA = 1, 0.97, 0.86, 1
        elseif down then
            bgR, bgG, bgB, bgA = 0.18, 0.14, 0.10, 0.96
            brR, brG, brB, brA = 0.84, 0.66, 0.34, 1
        elseif hover then
            bgR, bgG, bgB, bgA = 0.36, 0.27, 0.17, 0.95
            brR, brG, brB, brA = 0.86, 0.70, 0.38, 1
        end

        love.graphics.push("all")
        love.graphics.setColor(bgR, bgG, bgB, bgA)
        love.graphics.rectangle("fill", x, y, w, h, 3, 3)
        love.graphics.setColor(brR, brG, brB, brA)
        love.graphics.setLineWidth(selected and 2 or 1)
        love.graphics.rectangle("line", x, y, w, h, 3, 3)
        local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        love.graphics.setColor(txR, txG, txB, txA)
        local label = tostring(self:GetText() or "")
        local fh = (font and font.getHeight) and font:getHeight() or 12
        local ty = math.floor(y + (h - fh) * 0.5)
        local drawX = x + 3 + textLeftPad
        local drawW = math.max(1, w - 6 - textLeftPad)
        if love.graphics.printf then
            love.graphics.printf(label, drawX, ty, drawW, "center")
        end
        love.graphics.pop()
    end
end

local function makeTextWidget(x, y, maxW, color)
    local txt = loveframes.Create("text")
    txt:SetState(states.STATE_WHEAT_FARM)
    local font = loveframes.basicfontsmall or loveframes.font_times_new_normal
    if font then
        txt:SetFont(font)
    end
    txt:SetPos(x, y)
    txt:SetMaxWidth(maxW)
    txt:SetShadow(false)
    txt:SetText({ { color = color or { 0.14, 0.10, 0.06, 1 } }, "" })
    txt.disablehover = true
    return txt
end

---Builds a headless-inspectable view model for a WheatFarm agronomy panel.
---@param farm table|nil
---@return table
function WheatFarmUI.buildViewModel(farm)
    local targetFarm = farm or WheatFarmUI.currentFarm or actionBar.chosenWheatFarm
    local plantable = VariantRegistry.getPlantableGrainVariants()
    local fallbackCrop = (plantable[1] and plantable[1].id) or "rye"

    local plotId = (targetFarm and targetFarm.getPlotId and targetFarm:getPlotId()) or "default"
    local cropVariant = (targetFarm and targetFarm.getCropVariant and targetFarm:getCropVariant()) or fallbackCrop
    local isFallow = targetFarm ~= nil and targetFarm.isFallowPlot ~= nil and targetFarm:isFallowPlot() == true

    local plotState = AgronomySystem.getPlotState(plotId)
    local fertility = (plotState and plotState.fertility) or 1.0
    local fertilityPct = math.floor(fertility * 100 + 0.5)
    local yieldMultiplier = AgronomySystem.getYieldMultiplier(plotId, cropVariant)

    local biomeId = AgronomySystem.getActiveBiome()
    local biomeName = EconomyText.biomeName(biomeId)
    local seasonId = (_G.TimeController and _G.TimeController.getSeason and _G.TimeController:getSeason()) or "Spring"
    local seasonName = EconomyText.seasonName(seasonId)
    local isGrowing = SeasonCalendar.isGrowingSeason(seasonId)

    local title = EconomyText.get("farm.title", "Grain Farm")
    local statusLabel = isFallow
        and EconomyText.get("farm.fallowActive", "Fallow Active")
        or EconomyText.format("farm.cropSelected", "Crop: %s", EconomyText.variantName(cropVariant))

    local crops = {}
    for _, def in ipairs(plantable) do
        local tipEntry = CROP_TOOLTIP_KEYS[def.id]
        local tooltip = tipEntry
            and EconomyText.get(tipEntry.key, tipEntry.fallback)
            or EconomyText.variantName(def.id)
        crops[#crops + 1] = {
            id = def.id,
            name = EconomyText.variantName(def.id),
            tint = def.tint or { 1, 1, 1, 1 },
            selected = (not isFallow) and (cropVariant == def.id),
            tooltip = tooltip,
        }
    end

    return {
        hasFarm = targetFarm ~= nil,
        plotId = plotId,
        cropVariant = cropVariant,
        isFallow = isFallow,
        fertility = fertility,
        fertilityPct = fertilityPct,
        yieldMultiplier = yieldMultiplier,
        biomeId = biomeId,
        biomeName = biomeName,
        seasonId = seasonId,
        seasonName = seasonName,
        isGrowing = isGrowing,
        title = title,
        statusLabel = statusLabel,
        fertilityLabel = EconomyText.format("farm.soilFertility", "Soil Fertility: %d%%", fertilityPct),
        yieldLabel = EconomyText.format("farm.projectedYield", "Yield: x%.2f", yieldMultiplier),
        biomeLabel = EconomyText.format("farm.biomeLabel", "Biome: %s", biomeName),
        seasonLabel = EconomyText.format(
            isGrowing and "farm.seasonGrowing" or "farm.seasonDormant",
            isGrowing and "Season: %s (Growing)" or "Season: %s (Dormant)",
            seasonName
        ),
        fallowLabel = EconomyText.get("farm.fallow", "Fallow (Rest Soil)"),
        fallowActiveLabel = EconomyText.get("farm.fallowActive", "Fallow Active"),
        fallowTooltip = EconomyText.get(
            "farm.fallowTooltip",
            "Rest plot for a cycle to recover soil fertility and reset monoculture penalty"
        ),
        crops = crops,
    }
end

-- Slot 12 standard Back button
local backButton = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_WHEAT_FARM, 12)
backButton:setOnClick(function()
    WheatFarmUI.setFarm(nil)
    actionBar:switchMode()
end)
if type(actionBar.registerGroup) == "function" then
    actionBar:registerGroup("wheat_farm", { backButton })
end

-- Parchment cards inside ActionBar tray (x = 244..914, y = 112..188)
local baseX = framesActionBar.frFull.x
local baseY = framesActionBar.frFull.y
local leftCard = makeParchmentCard(baseX + 244 * scale, baseY + 112 * scale, 320 * scale, 76 * scale)
local rightCard = makeParchmentCard(baseX + 572 * scale, baseY + 112 * scale, 342 * scale, 76 * scale)

local titleText = makeTextWidget(baseX + 252 * scale, baseY + 116 * scale, 304 * scale, { 0.14, 0.10, 0.06, 1 })
local metricsText = makeTextWidget(baseX + 252 * scale, baseY + 133 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })
local biomeText = makeTextWidget(baseX + 252 * scale, baseY + 150 * scale, 304 * scale, { 0.20, 0.15, 0.09, 1 })
local seasonText = makeTextWidget(baseX + 252 * scale, baseY + 167 * scale, 304 * scale, { 0.18, 0.24, 0.10, 1 })

-- Right block: 3 plantable crop buttons + Fallow toggle button
local cropButtons = {}
local cropIcons = {}
local cropTooltips = {}

for i = 1, MAX_CROP_SLOTS do
    local btnX = baseX + (576 + (i - 1) * 113) * scale
    local btnY = baseY + 116 * scale
    local btnW = 108 * scale
    local btnH = 32 * scale

    local btn = loveframes.Create("button")
    btn:SetState(states.STATE_WHEAT_FARM)
    btn:SetPos(btnX, btnY)
    btn:SetSize(btnW, btnH)
    btn:SetText("")
    btn._selected = false
    formatButtonDraw(btn, { textLeftPad = 14 * scale })
    btn.OnClick = function(self)
        if self._variantId then
            WheatFarmUI.selectCrop(self._variantId)
        end
    end

    local icon = loveframes.Create("image")
    icon:SetState(states.STATE_WHEAT_FARM)
    icon:SetImage(wheatIconImage)
    local imgW = math.max(1, icon:GetImageWidth())
    local imgH = math.max(1, icon:GetImageHeight())
    local fitScale = math.min((12 * scale) / imgW, (24 * scale) / imgH)
    local drawW = imgW * fitScale
    local drawH = imgH * fitScale
    icon:SetScaleX(fitScale)
    icon:SetScaleY(fitScale)
    icon:SetSize(drawW, drawH)
    icon:SetPos(btnX + 4 * scale + (12 * scale - drawW) * 0.5, btnY + (btnH - drawH) * 0.5)
    icon.disablehover = true
    icon.clickable = false

    cropButtons[i] = btn
    cropIcons[i] = icon
    cropTooltips[i] = createTooltipFor(btn, "", "")
end

local fallowButton = loveframes.Create("button")
fallowButton:SetState(states.STATE_WHEAT_FARM)
fallowButton:SetPos(baseX + 576 * scale, baseY + 152 * scale)
fallowButton:SetSize(334 * scale, 32 * scale)
fallowButton:SetText(EconomyText.get("farm.fallow", "Fallow (Rest Soil)"))
fallowButton._selected = false
formatButtonDraw(fallowButton, {})
fallowButton.OnClick = function()
    WheatFarmUI.toggleFallow()
end
local fallowTooltip = createTooltipFor(
    fallowButton,
    EconomyText.get("farm.fallow", "Fallow (Rest Soil)"),
    EconomyText.get("farm.fallowTooltip", "Rest plot for a cycle to recover soil fertility and reset monoculture penalty")
)

WheatFarmUI.widgets = {
    backButton = backButton,
    leftCard = leftCard,
    rightCard = rightCard,
    titleText = titleText,
    metricsText = metricsText,
    biomeText = biomeText,
    seasonText = seasonText,
    cropButtons = cropButtons,
    cropIcons = cropIcons,
    cropTooltips = cropTooltips,
    fallowButton = fallowButton,
    fallowTooltip = fallowTooltip,
}

---Refreshes the WheatFarm ActionBar UI widgets from the active or given farm.
---@param farm? table
---@return table viewModel
function WheatFarmUI.refreshUI(farm)
    if farm ~= nil then
        WheatFarmUI.currentFarm = farm
    end
    local vm = WheatFarmUI.buildViewModel(farm)

    local titleColor = vm.isFallow and { 0.48, 0.24, 0.08, 1 } or { 0.14, 0.10, 0.06, 1 }
    titleText:SetText({
        { color = titleColor },
        string.format("%s  |  %s", vm.title, vm.statusLabel),
    })
    metricsText:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        string.format("%s  |  %s", vm.fertilityLabel, vm.yieldLabel),
    })
    biomeText:SetText({
        { color = { 0.20, 0.15, 0.09, 1 } },
        vm.biomeLabel,
    })
    seasonText:SetText({
        { color = vm.isGrowing and { 0.16, 0.34, 0.10, 1 } or { 0.42, 0.20, 0.12, 1 } },
        vm.seasonLabel,
    })

    for i = 1, MAX_CROP_SLOTS do
        local btn = cropButtons[i]
        local icon = cropIcons[i]
        local tip = cropTooltips[i]
        local crop = vm.crops[i]
        if crop then
            btn:SetVisible(true)
            btn._variantId = crop.id
            btn._selected = crop.selected
            btn:SetText(crop.name)

            icon:SetVisible(true)
            local tint = crop.tint or { 1, 1, 1, 1 }
            icon:SetColor(tint[1], tint[2], tint[3], tint[4] or 1)

            if tip and tip.SetText then
                tip:SetText(crop.tooltip or "", crop.name or "")
            end
        else
            btn:SetVisible(false)
            btn._variantId = nil
            btn._selected = false
            icon:SetVisible(false)
        end
    end

    fallowButton:SetText(vm.fallowLabel)
    fallowButton._selected = vm.isFallow
    if fallowTooltip and fallowTooltip.SetText then
        fallowTooltip:SetText(vm.fallowTooltip or "", vm.fallowLabel or "")
    end

    return vm
end

---Binds a WheatFarm instance to the panel and refreshes the display.
---@param farm table|nil
---@return table|nil
function WheatFarmUI.setFarm(farm)
    WheatFarmUI.currentFarm = farm
    actionBar.chosenWheatFarm = farm
    WheatFarmUI.refreshUI(farm)
    return farm
end

---Selects a plantable grain crop on the active WheatFarm and clears fallow mode.
---@param variantId string
---@return boolean, string?
function WheatFarmUI.selectCrop(variantId)
    local farm = WheatFarmUI.currentFarm or actionBar.chosenWheatFarm
    if not farm then
        return false, "no_farm"
    end
    local ok = farm:setCropVariant(variantId)
    if not ok then
        return false, "invalid_crop_variant"
    end
    farm:setFallow(false)
    WheatFarmUI.refreshUI(farm)
    return true, variantId
end

---Toggles fallow resting mode on the active WheatFarm.
---@return boolean, boolean|string
function WheatFarmUI.toggleFallow()
    local farm = WheatFarmUI.currentFarm or actionBar.chosenWheatFarm
    if not farm then
        return false, "no_farm"
    end
    local nextFallow = not farm:isFallowPlot()
    farm:setFallow(nextFallow)
    WheatFarmUI.refreshUI(farm)
    return true, nextFallow
end

return WheatFarmUI
