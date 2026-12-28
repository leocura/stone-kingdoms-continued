local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local BiomeRegistry = require("objects.Economy.BiomeRegistry")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local EconomyText = require("objects.Economy.EconomyText")

local LedgerOverlay = {}
LedgerOverlay.visible = false
LedgerOverlay.activeTab = "ledger"
LedgerOverlay.selectedFiefId = "vale_do_trigo"
LedgerOverlay.statusMessage = nil
LedgerOverlay.hitboxes = {}
LedgerOverlay.panelBounds = nil
LedgerOverlay.alertBounds = nil
LedgerOverlay.tradeQuantity = 5
LedgerOverlay.scrollOffset = 0
LedgerOverlay.maxScrollOffset = 0

local function getMarketFiefTrade()
    return require("states.ui.market.market_fief_trade")
end

function LedgerOverlay.setTradeQuantity(qty)
    local mft = getMarketFiefTrade()
    local ok = mft.setTradeQuantity(qty)
    LedgerOverlay.tradeQuantity = mft.tradeQuantity
    return ok
end

function LedgerOverlay.cycleTradeQuantity()
    local mft = getMarketFiefTrade()
    local nextQty = mft.cycleTradeQuantity()
    LedgerOverlay.tradeQuantity = nextQty
    return nextQty
end

function LedgerOverlay.wheelmoved(_, dy)
    if not LedgerOverlay.visible then
        return false
    end
    if (LedgerOverlay.maxScrollOffset or 0) <= 0 then
        LedgerOverlay.scrollOffset = 0
        return true
    end
    local nextOffset = (LedgerOverlay.scrollOffset or 0) - (dy or 0) * 28
    if nextOffset < 0 then
        nextOffset = 0
    elseif nextOffset > LedgerOverlay.maxScrollOffset then
        nextOffset = LedgerOverlay.maxScrollOffset
    end
    LedgerOverlay.scrollOffset = nextOffset
    return true
end

local TABS = { "ledger", "levies" }

local function getTabLabel(tabId)
    if tabId == "ledger" then
        return EconomyText.get("ledger.tabLedger", "1: Ledger")
    elseif tabId == "levies" then
        return EconomyText.get("ledger.tabLevies", "2: Levies")
    end
    return tostring(tabId)
end

local ICON_PATHS_BY_CATEGORY = {
    grain = "assets/ui/goods/wheatIcon.png",
    flour = "assets/ui/goods/flourIcon.png",
    bread = "assets/ui/goods/breadIcon.png",
    meat = "assets/ui/goods/meatIcon.png",
    apples = "assets/ui/goods/appleIcon.png",
    cheese = "assets/ui/goods/cheeseIcon.png",
    ale = "assets/ui/goods/aleIcon.png",
    timber = "assets/ui/goods/woodIcon.png",
    stone = "assets/ui/goods/stoneIcon.png",
}
LedgerOverlay.ICON_PATHS_BY_CATEGORY = ICON_PATHS_BY_CATEGORY

local DISPLAY_CATEGORIES = { "grain", "flour", "bread", "meat", "apples", "cheese", "ale", "timber", "stone" }

local iconCache = {}
local iconPathCache = {}

local function refreshActionBarGoldSafe()
    local ok, ActionBar = pcall(require, "states.ui.ActionBar")
    if ok and type(ActionBar) == "table" and type(ActionBar.updateGoldCount) == "function" then
        pcall(ActionBar.updateGoldCount, ActionBar)
    end
    local keepTax = package.loaded["states.ui.keep.keep_tax"]
    if type(keepTax) == "table" and type(keepTax.refreshLeviesButton) == "function" then
        pcall(keepTax.refreshLeviesButton)
    end
end

local function pointInRect(px, py, rect)
    if not rect then
        return false
    end
    return px >= rect.x and px <= (rect.x + rect.w) and py >= rect.y and py <= (rect.y + rect.h)
end

local function isValidTab(tab)
    for _, t in ipairs(TABS) do
        if t == tab then
            return true
        end
    end
    return false
end

local function loadIconSafe(path)
    if not path or _G.testMode or not love or not love.graphics or not love.filesystem then
        return nil
    end
    if iconCache[path] ~= nil then
        return iconCache[path] or nil
    end
    if love.filesystem.getInfo and love.filesystem.getInfo(path) then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            iconCache[path] = img
            return img
        end
    end
    iconCache[path] = false
    return nil
end

---Clears the memoized variant icon path cache (primarily for tests).
function LedgerOverlay.clearIconPathCache()
    iconPathCache = {}
end

---Resolves the tinted/sliced overlay icon path for a variant, falling back to base market icon.
---@param variantId string
---@return string|nil
function LedgerOverlay.getIconPath(variantId)
    if type(variantId) ~= "string" then
        return nil
    end
    local cached = iconPathCache[variantId]
    if cached ~= nil then
        return cached or nil
    end
    local def = VariantRegistry.getVariant(variantId)
    if not def then
        return nil
    end
    local resolved = ICON_PATHS_BY_CATEGORY[def.category]
    local slicedPath = "assets/ui/ledger/" .. variantId .. "_icon.png"
    if love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(slicedPath) then
        resolved = slicedPath
    end
    iconPathCache[variantId] = resolved or false
    return resolved
end

function LedgerOverlay.toggle()
    LedgerOverlay.visible = not LedgerOverlay.visible
    return LedgerOverlay.visible
end

function LedgerOverlay.setVisible(flag)
    LedgerOverlay.visible = flag == true
end

function LedgerOverlay.isVisible()
    return LedgerOverlay.visible == true
end

function LedgerOverlay.setTab(tab)
    if not isValidTab(tab) then
        return false
    end
    LedgerOverlay.activeTab = tab
    LedgerOverlay.scrollOffset = 0
    LedgerOverlay.statusMessage = nil
    return true
end

function LedgerOverlay.getTab()
    return LedgerOverlay.activeTab
end

function LedgerOverlay.getTabs()
    return { unpack(TABS) }
end

function LedgerOverlay.cycleTab()
    for i, t in ipairs(TABS) do
        if t == LedgerOverlay.activeTab then
            local nextTab = TABS[(i % #TABS) + 1]
            LedgerOverlay.setTab(nextTab)
            return nextTab
        end
    end
    LedgerOverlay.setTab(TABS[1])
    return TABS[1]
end

function LedgerOverlay.setSelectedFief(fiefId)
    if not FiefTradeNetwork.getFief(fiefId) then
        return false
    end
    LedgerOverlay.selectedFiefId = fiefId
    local mft = getMarketFiefTrade()
    mft.setSelectedFief(fiefId)
    LedgerOverlay.scrollOffset = 0
    LedgerOverlay.statusMessage = nil
    return true
end

function LedgerOverlay.hasMarket()
    return getMarketFiefTrade().hasMarket()
end

---Builds a pure-data snapshot of rows for rendering and headless UI testing.
---@param ledger? table
---@return table
function LedgerOverlay.buildSnapshot(ledger)
    local target = ledger or _G.LedgerController
    local rows = {}
    if not target then
        return rows
    end
    for _, category in ipairs(DISPLAY_CATEGORIES) do
        local variants = VariantRegistry.getVariantsByCategory(category)
        for _, def in ipairs(variants) do
            local qty = target:getBalance(def.id)
            rows[#rows + 1] = {
                id = def.id,
                name = EconomyText.variantName(def.id),
                category = category,
                categoryName = EconomyText.categoryName(category),
                quantity = qty,
                morale = def.morale,
                productivity = def.productivity,
                tint = def.tint,
                iconPath = LedgerOverlay.getIconPath(def.id),
            }
        end
    end
    return rows
end

---Builds a pure-data agronomy summary for the Ledger footer and headless tests.
---@return table
function LedgerOverlay.buildAgronomySummary()
    local biomeId = AgronomySystem.getActiveBiome()
    local biomeDef = BiomeRegistry.getBiome(biomeId)
    local baseFertility = biomeDef and biomeDef.baseFertility or 1.0
    local plotCount = 0
    local fertilitySum = 0

    if _G.BuildingManager and _G.BuildingManager.getPlayerBuildings then
        local wheatFarms = _G.BuildingManager.buildings and _G.BuildingManager.buildings["WheatFarm"]
            and _G.BuildingManager:getPlayerBuildings("WheatFarm") or nil
        if not wheatFarms and not _G.BuildingManager.buildings then
            wheatFarms = _G.BuildingManager:getPlayerBuildings("WheatFarm")
        end
        if type(wheatFarms) == "table" then
            for _, farm in ipairs(wheatFarms) do
                if farm and farm.getPlotId then
                    local state = AgronomySystem.getPlotState(farm:getPlotId())
                    fertilitySum = fertilitySum + (state and state.fertility or baseFertility)
                    plotCount = plotCount + 1
                end
            end
        end
    end

    local avgFertility = plotCount > 0 and (fertilitySum / plotCount) or baseFertility
    return {
        biome = biomeId,
        biomeName = EconomyText.biomeName(biomeId),
        plotCount = plotCount,
        avgFertility = avgFertility,
    }
end

---Builds a pure-data snapshot of active feudal levies and fulfillment readiness.
---@param state? table
---@param ledger? table
---@return table
function LedgerOverlay.buildLeviesSnapshot(state, ledger)
    local targetState = state or _G.state
    local targetLedger = ledger or _G.LedgerController
    local levies = FeudalLevyController.getActiveLevies()
    local overduePenalty = FeudalLevyController.getOverduePenalty()
    local canFulfillById = {}
    local hasGraceWarning = false
    local gold = (targetState and targetState.gold) or 0

    for _, levy in ipairs(levies) do
        local hasGold = gold >= (levy.gold or 0)
        local hasGoods = true
        if levy.variantId and (levy.amount or 0) > 0 then
            local bal = targetLedger and targetLedger:getBalance(levy.variantId) or 0
            hasGoods = bal >= levy.amount
        end
        canFulfillById[levy.id] = (targetState ~= nil) and hasGold and hasGoods
        if levy.status == "pending" and (levy.monthsRemaining or 0) <= 1 then
            hasGraceWarning = true
        end
    end

    return {
        levies = levies,
        overduePenalty = overduePenalty,
        penaltyCadence = "month",
        penaltyCadenceLabel = EconomyText.get("levies.cadenceMonth", "month"),
        hasGraceWarning = hasGraceWarning,
        canFulfillById = canFulfillById,
    }
end

---Compatibility delegate for `MarketFiefTrade.buildTradeSnapshot`.
---@param fiefId? string
---@param state? table
---@param ledger? table
---@param quantity? number
---@return table
function LedgerOverlay.buildTradeSnapshot(fiefId, state, ledger, quantity)
    local mft = getMarketFiefTrade()
    local qty = quantity or LedgerOverlay.tradeQuantity or mft.tradeQuantity or 5
    return mft.buildTradeSnapshot(fiefId or LedgerOverlay.selectedFiefId, state, ledger, qty)
end

---Pure headless-testable action dispatcher for overlay buttons.
---@param action table
---@param state? table
---@param ledger? table
---@return boolean, table|string|nil
function LedgerOverlay.handleAction(action, state, ledger)
    if type(action) ~= "table" then
        return false, "invalid_action"
    end
    if action.type == "close" then
        LedgerOverlay.setVisible(false)
        return true
    elseif action.type == "cycle_trade_qty" then
        return true, LedgerOverlay.cycleTradeQuantity()
    elseif action.type == "select_tab" then
        LedgerOverlay.scrollOffset = 0
        local ok = LedgerOverlay.setTab(action.tab)
        return ok, ok and nil or "invalid_tab"
    elseif action.type == "open_levies" then
        LedgerOverlay.setVisible(true)
        LedgerOverlay.setTab("levies")
        return true
    elseif action.type == "fulfill_levy" then
        if _G.paused then
            LedgerOverlay.statusMessage = EconomyText.errorMessage("game_paused")
            return false, "game_paused"
        end
        local ok, err = FeudalLevyController.fulfillLevy(action.levyId, state, ledger)
        if ok then
            refreshActionBarGoldSafe()
            LedgerOverlay.statusMessage = EconomyText.get("levies.fulfilled", "Levy fulfilled")
            return true
        end
        LedgerOverlay.statusMessage = EconomyText.errorMessage(err)
        return false, err
    elseif action.type == "select_fief" or action.type == "trade" then
        local mft = getMarketFiefTrade()
        local fiefAction = action
        if action.type == "trade" and not action.fiefId then
            fiefAction = {
                type = "trade",
                fiefId = LedgerOverlay.selectedFiefId,
                variantId = action.variantId,
                side = action.side,
                quantity = action.quantity or LedgerOverlay.tradeQuantity or 5,
            }
        end
        local ok, res = mft.handleAction(fiefAction, state, ledger)
        LedgerOverlay.selectedFiefId = mft.selectedFiefId
        LedgerOverlay.statusMessage = mft.statusMessage
        return ok, res
    end
    return false, "unknown_action"
end

---Handles mouse clicks against cached overlay hitboxes and consumes clicks inside bounds.
---@param x number
---@param y number
---@param button number
---@return boolean
function LedgerOverlay.mousepressed(x, y, button)
    if LedgerOverlay.visible then
        if button == 1 then
            for _, hb in ipairs(LedgerOverlay.hitboxes) do
                if pointInRect(x, y, hb) then
                    LedgerOverlay.handleAction(hb.action)
                    return true
                end
            end
        end
        if pointInRect(x, y, LedgerOverlay.panelBounds) then
            return true
        end
        return false
    end

    if button == 1 and pointInRect(x, y, LedgerOverlay.alertBounds) then
        LedgerOverlay.handleAction({ type = "open_levies" })
        return true
    end
    return false
end

local activeBodyOffsetY = 0
local activeBodyClip = nil

local function registerHitbox(x, y, w, h, action)
    local hx, hy, hw, hh = x, y, w, h
    if activeBodyClip then
        local sy = hy + activeBodyOffsetY
        local top = math.max(sy, activeBodyClip.y)
        local bottom = math.min(sy + hh, activeBodyClip.y + activeBodyClip.h)
        if bottom <= top then
            return
        end
        hy = top
        hh = bottom - top
    end
    LedgerOverlay.hitboxes[#LedgerOverlay.hitboxes + 1] = {
        x = hx,
        y = hy,
        w = hw,
        h = hh,
        action = action,
    }
end

local function drawAlertPill()
    local activeLevies = FeudalLevyController.getActiveLevies()
    if #activeLevies == 0 then
        return
    end
    local overduePenalty = FeudalLevyController.getOverduePenalty()
    local dueSoon = false
    for _, levy in ipairs(activeLevies) do
        if levy.status == "pending" and (levy.monthsRemaining or 0) <= 1 then
            dueSoon = true
            break
        end
    end
    local label
    if overduePenalty > 0 then
        label = EconomyText.format("levies.alertOverdue", "Levy Overdue (%d)!", #activeLevies)
    elseif dueSoon then
        label = EconomyText.get("levies.alertDueSoon", "Levy Due Next Month!")
    else
        label = EconomyText.format("levies.alertDue", "Royal Levy Due (%d)", #activeLevies)
    end

    local textW = 158
    if love.graphics.getFont and love.graphics.getFont() then
        textW = love.graphics.getFont():getWidth(label)
    end
    local ax, ay, aw, ah = 16, 90, math.max(178, textW + 22), 28
    LedgerOverlay.alertBounds = { x = ax, y = ay, w = aw, h = ah }

    love.graphics.push("all")
    if overduePenalty > 0 then
        love.graphics.setColor(0.55, 0.12, 0.12, 0.92)
    elseif dueSoon then
        love.graphics.setColor(0.58, 0.34, 0.06, 0.92)
    else
        love.graphics.setColor(0.36, 0.25, 0.08, 0.90)
    end
    love.graphics.rectangle("fill", ax, ay, aw, ah, 6, 6)
    love.graphics.setColor(0.90, 0.76, 0.42, 0.95)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", ax, ay, aw, ah, 6, 6)

    love.graphics.setColor(0.98, 0.95, 0.86, 1)
    love.graphics.print(label, ax + 10, ay + 7)
    love.graphics.pop()
end

local function drawLedgerBody(x, startY, panelW, rows)
    local cy = startY
    local rowH = 24
    for _, row in ipairs(rows) do
        local img = loadIconSafe(row.iconPath)
        local tint = row.tint or { 1, 1, 1, 1 }
        if img then
            local isPreTinted = row.iconPath and string.find(row.iconPath, "_icon.png", 1, true) ~= nil
            if isPreTinted then
                love.graphics.setColor(1, 1, 1, 1)
            else
                love.graphics.setColor(tint[1], tint[2], tint[3], tint[4] or 1)
            end
            local iw, ih = img:getWidth(), img:getHeight()
            local scale = (iw > 0 and ih > 0) and math.min(18 / iw, 18 / ih) or 1
            love.graphics.draw(img, x + 12, cy + 2, 0, scale, scale)
        else
            love.graphics.setColor(tint[1], tint[2], tint[3], tint[4] or 1)
            love.graphics.rectangle("fill", x + 12, cy + 4, 14, 14, 2, 2)
        end
        love.graphics.setColor(0.94, 0.92, 0.86, row.quantity > 0 and 1 or 0.55)
        love.graphics.print(row.name, x + 36, cy + 4)
        love.graphics.printf(tostring(row.quantity), x + panelW - 92, cy + 4, 80, "right")
        cy = cy + rowH
    end

    local prodMult = 1.0
    if _G.PopularityController and _G.PopularityController.getProductivityMultiplier then
        local okProd, mult = pcall(_G.PopularityController.getProductivityMultiplier, _G.PopularityController)
        if okProd and type(mult) == "number" then
            prodMult = mult
        end
    end
    love.graphics.setColor(0.85, 0.88, 0.72, 1)
    love.graphics.print(
        EconomyText.format("ledger.productivity", "Productivity: x%.2f", prodMult),
        x + 12,
        cy + 6
    )
    local agronomy = LedgerOverlay.buildAgronomySummary()
    love.graphics.setColor(0.78, 0.84, 0.68, 1)
    love.graphics.print(
        EconomyText.format(
            "ledger.biomeSoil",
            "Biome: %s | Soil: %d%%",
            agronomy.biomeName or EconomyText.biomeName(agronomy.biome),
            math.floor(agronomy.avgFertility * 100 + 0.5)
        ),
        x + 12,
        cy + 24
    )
end

local function drawLeviesBody(x, startY, panelW, snap)
    local cy = startY
    if #snap.levies == 0 then
        love.graphics.setColor(0.82, 0.80, 0.74, 0.9)
        love.graphics.print(EconomyText.get("levies.noneActive", "No active royal levies."), x + 12, cy + 8)
        cy = cy + 36
    else
        local fulfillLabel = EconomyText.get("levies.fulfill", "Fulfill")
        for _, levy in ipairs(snap.levies) do
            local variantName = levy.variantId and EconomyText.variantName(levy.variantId) or ""
            local isOverdue = levy.status == "overdue"
            love.graphics.setColor(isOverdue and 1.0 or 0.96, isOverdue and 0.45 or 0.92, isOverdue and 0.45 or 0.78, 1)
            local dueText = isOverdue
                and EconomyText.get("levies.overdue", "OVERDUE")
                or EconomyText.format("levies.monthsLeft", "%dm left", levy.monthsRemaining)
            love.graphics.print(string.format("%s (%s)", levy.label, dueText), x + 12, cy + 2)

            local reqParts = {}
            if (levy.gold or 0) > 0 then
                reqParts[#reqParts + 1] = string.format("%dg", levy.gold)
            end
            if levy.variantId and (levy.amount or 0) > 0 then
                reqParts[#reqParts + 1] = string.format("%d %s", levy.amount, variantName)
            end
            love.graphics.setColor(0.86, 0.84, 0.76, 1)
            love.graphics.print(table.concat(reqParts, " + "), x + 12, cy + 20)

            local canFulfill = snap.canFulfillById[levy.id] == true
            local bx, by, bw, bh = x + panelW - 78, cy + 8, 66, 22
            if canFulfill then
                love.graphics.setColor(0.24, 0.46, 0.24, 0.95)
            else
                love.graphics.setColor(0.28, 0.24, 0.20, 0.75)
            end
            love.graphics.rectangle("fill", bx, by, bw, bh, 4, 4)
            love.graphics.setColor(0.82, 0.74, 0.52, canFulfill and 0.95 or 0.45)
            love.graphics.rectangle("line", bx, by, bw, bh, 4, 4)
            love.graphics.setColor(0.96, 0.95, 0.90, canFulfill and 1 or 0.5)
            love.graphics.printf(fulfillLabel, bx, by + 4, bw, "center")
            registerHitbox(bx, by, bw, bh, { type = "fulfill_levy", levyId = levy.id })

            cy = cy + 44
        end
    end

    local penaltyColor = snap.overduePenalty > 0 and { 0.95, 0.42, 0.42, 1 } or { 0.82, 0.86, 0.72, 1 }
    love.graphics.setColor(penaltyColor[1], penaltyColor[2], penaltyColor[3], penaltyColor[4])
    love.graphics.print(
        EconomyText.format(
            "levies.overduePenalty",
            "Overdue Penalty: -%d popularity / %s",
            snap.overduePenalty,
            snap.penaltyCadenceLabel or EconomyText.get("levies.cadenceMonth", "month")
        ),
        x + 12, cy + 4
    )
    local msgY = cy + 22
    if snap.hasGraceWarning and snap.overduePenalty == 0 then
        love.graphics.setColor(0.98, 0.76, 0.32, 1)
        love.graphics.print(EconomyText.get("levies.graceWarning", "Grace Warning: Levy due next month"), x + 12, msgY)
        msgY = msgY + 18
    end
    if LedgerOverlay.statusMessage then
        love.graphics.setColor(0.96, 0.86, 0.54, 1)
        love.graphics.print(LedgerOverlay.statusMessage, x + 12, msgY)
    end
end

function LedgerOverlay.draw()
    if _G.testMode or not love or not love.graphics then
        return
    end
    LedgerOverlay.hitboxes = {}
    LedgerOverlay.panelBounds = nil
    LedgerOverlay.alertBounds = nil

    if not LedgerOverlay.visible then
        drawAlertPill()
        return
    end

    local ledger = _G.LedgerController
    if not ledger then
        return
    end

    local panelW = 390
    local headerH = 30
    local tabBarH = 28
    local x = 16
    local y = 90

    local bodyH
    local ledgerRows
    local leviesSnap
    if LedgerOverlay.activeTab == "levies" then
        leviesSnap = LedgerOverlay.buildLeviesSnapshot(_G.state, ledger)
        local itemsH = math.max(36, #leviesSnap.levies * 44)
        bodyH = itemsH + 44
    else
        ledgerRows = LedgerOverlay.buildSnapshot(ledger)
        bodyH = (#ledgerRows * 24) + 44
    end

    local screenH = (love.graphics.getHeight and love.graphics.getHeight()) or 720
    local fullPanelH = headerH + tabBarH + bodyH + 10
    local maxPanelH = math.max(160, screenH - y - 16)
    local panelH = math.min(fullPanelH, maxPanelH)
    LedgerOverlay.maxScrollOffset = math.max(0, fullPanelH - panelH)
    if (LedgerOverlay.scrollOffset or 0) < 0 then
        LedgerOverlay.scrollOffset = 0
    elseif LedgerOverlay.scrollOffset > LedgerOverlay.maxScrollOffset then
        LedgerOverlay.scrollOffset = LedgerOverlay.maxScrollOffset
    end
    LedgerOverlay.panelBounds = { x = x, y = y, w = panelW, h = panelH }

    love.graphics.push("all")
    love.graphics.setColor(0.11, 0.09, 0.07, 0.90)
    love.graphics.rectangle("fill", x, y, panelW, panelH, 6, 6)
    love.graphics.setColor(0.72, 0.58, 0.34, 0.95)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", x, y, panelW, panelH, 6, 6)

    love.graphics.setColor(0.98, 0.93, 0.78, 1)
    love.graphics.print(EconomyText.get("ledger.buttonTooltip", "Economic Ledger (L)"), x + 12, y + 8)
    local closeX, closeY, closeW, closeH = x + panelW - 28, y + 5, 20, 20
    love.graphics.setColor(0.32, 0.16, 0.14, 0.92)
    love.graphics.rectangle("fill", closeX, closeY, closeW, closeH, 3, 3)
    love.graphics.setColor(0.96, 0.88, 0.72, 1)
    love.graphics.print("X", closeX + 6, closeY + 3)
    LedgerOverlay.hitboxes[#LedgerOverlay.hitboxes + 1] = {
        x = closeX, y = closeY, w = closeW, h = closeH, action = { type = "close" },
    }

    local tabW = math.floor((panelW - 24 - (#TABS - 1) * 6) / #TABS)
    local tabY = y + headerH
    for i, tabId in ipairs(TABS) do
        local tx = x + 12 + (i - 1) * (tabW + 6)
        local isActive = LedgerOverlay.activeTab == tabId
        if isActive then
            love.graphics.setColor(0.32, 0.25, 0.14, 0.95)
        else
            love.graphics.setColor(0.17, 0.14, 0.10, 0.85)
        end
        love.graphics.rectangle("fill", tx, tabY, tabW, 22, 4, 4)
        love.graphics.setColor(0.76, 0.62, 0.36, isActive and 1 or 0.55)
        love.graphics.rectangle("line", tx, tabY, tabW, 22, 4, 4)
        love.graphics.setColor(0.96, 0.92, 0.80, isActive and 1 or 0.72)
        love.graphics.printf(getTabLabel(tabId), tx, tabY + 4, tabW, "center")
        registerHitbox(tx, tabY, tabW, 22, { type = "select_tab", tab = tabId })
    end

    local bodyY = tabY + tabBarH
    local bodyClipH = math.max(0, (y + panelH - 4) - bodyY)
    local scrollY = LedgerOverlay.scrollOffset or 0

    local prevSx, prevSy, prevSw, prevSh
    if love.graphics.getScissor then
        prevSx, prevSy, prevSw, prevSh = love.graphics.getScissor()
    end

    love.graphics.push("all")
    if love.graphics.setScissor then
        love.graphics.setScissor(x, bodyY, panelW, bodyClipH)
    end
    if love.graphics.translate then
        love.graphics.translate(0, -scrollY)
    end
    activeBodyOffsetY = -scrollY
    activeBodyClip = { x = x, y = bodyY, w = panelW, h = bodyClipH }

    if LedgerOverlay.activeTab == "levies" then
        drawLeviesBody(x, bodyY, panelW, leviesSnap)
    else
        drawLedgerBody(x, bodyY, panelW, ledgerRows)
    end

    activeBodyOffsetY = 0
    activeBodyClip = nil
    if love.graphics.setScissor then
        if prevSx ~= nil then
            love.graphics.setScissor(prevSx, prevSy, prevSw, prevSh)
        else
            love.graphics.setScissor()
        end
    end
    love.graphics.pop()

    if LedgerOverlay.maxScrollOffset > 0 and bodyClipH > 16 then
        local trackX = x + panelW - 6
        local trackW = 3
        love.graphics.setColor(0.28, 0.23, 0.16, 0.55)
        love.graphics.rectangle("fill", trackX, bodyY + 2, trackW, bodyClipH - 4, 2, 2)
        local visibleRatio = math.max(0.15, math.min(1, bodyClipH / math.max(1, bodyH)))
        local thumbH = math.max(16, math.floor((bodyClipH - 4) * visibleRatio))
        local travel = math.max(0, (bodyClipH - 4) - thumbH)
        local scrollRatio = scrollY / math.max(1, LedgerOverlay.maxScrollOffset)
        local thumbY = bodyY + 2 + math.floor(travel * scrollRatio)
        love.graphics.setColor(0.76, 0.62, 0.36, 0.9)
        love.graphics.rectangle("fill", trackX, thumbY, trackW, thumbH, 2, 2)
    end
    love.graphics.pop()
end

return LedgerOverlay
