local VariantRegistry = require("objects.Economy.VariantRegistry")
local AgronomySystem = require("objects.Economy.AgronomySystem")
local BiomeRegistry = require("objects.Economy.BiomeRegistry")
local FeudalLevyController = require("objects.Economy.FeudalLevyController")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")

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

local TRADE_QUANTITIES = { 1, 5, 10 }

function LedgerOverlay.setTradeQuantity(qty)
    for _, valid in ipairs(TRADE_QUANTITIES) do
        if valid == qty then
            LedgerOverlay.tradeQuantity = qty
            return true
        end
    end
    return false
end

function LedgerOverlay.cycleTradeQuantity()
    for i, valid in ipairs(TRADE_QUANTITIES) do
        if valid == LedgerOverlay.tradeQuantity then
            LedgerOverlay.tradeQuantity = TRADE_QUANTITIES[(i % #TRADE_QUANTITIES) + 1]
            return LedgerOverlay.tradeQuantity
        end
    end
    LedgerOverlay.tradeQuantity = 5
    return 5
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

local TABS = { "ledger", "trade", "levies" }
local TAB_LABELS = {
    ledger = "1:Ledger",
    trade = "2:Trade",
    levies = "3:Levies",
}

local LEVY_ERROR_MESSAGES = {
    insufficient_gold = "Insufficient gold",
    insufficient_balance = "Insufficient goods",
    unknown_levy = "Levy not found",
    already_fulfilled = "Levy already fulfilled",
    missing_context = "Missing game state",
}

local TRADE_ERROR_MESSAGES = {
    market_required = "Build a Market to trade",
    insufficient_gold = "Insufficient gold",
    insufficient_balance = "Insufficient goods",
    insufficient_fief_stock = "Fief out of stock",
    capacity_exceeded = "Ledger capacity full",
    missing_context = "Missing game state",
    unknown_fief = "Unknown fief",
    unknown_variant = "Unknown variant",
}

local ICON_PATHS_BY_CATEGORY = {
    grain = "assets/ui/goods/wheatIcon.png",
    flour = "assets/ui/goods/flourIcon.png",
    bread = "assets/ui/goods/breadIcon.png",
    ale = "assets/ui/goods/aleIcon.png",
    timber = "assets/ui/goods/woodIcon.png",
    stone = "assets/ui/goods/stoneIcon.png",
}
LedgerOverlay.ICON_PATHS_BY_CATEGORY = ICON_PATHS_BY_CATEGORY

local DISPLAY_CATEGORIES = { "grain", "flour", "bread", "ale" }

local iconCache = {}
local iconPathCache = {}

local function refreshActionBarGoldSafe()
    local ok, ActionBar = pcall(require, "states.ui.ActionBar")
    if ok and type(ActionBar) == "table" and type(ActionBar.updateGoldCount) == "function" then
        pcall(ActionBar.updateGoldCount, ActionBar)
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
    LedgerOverlay.scrollOffset = 0
    LedgerOverlay.statusMessage = nil
    return true
end

function LedgerOverlay.hasMarket()
    if not (_G.BuildingManager and _G.BuildingManager.count) then
        return false
    end
    if _G.BuildingManager.buildings and not _G.BuildingManager.buildings["Market"] then
        return false
    end
    return (_G.BuildingManager:count("Market") or 0) > 0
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
                name = def.name,
                category = category,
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
        hasGraceWarning = hasGraceWarning,
        canFulfillById = canFulfillById,
    }
end

---Builds a pure-data snapshot for the Fief Trade tab.
---@param fiefId? string
---@param state? table
---@param ledger? table
---@return table
function LedgerOverlay.buildTradeSnapshot(fiefId, state, ledger, quantity)
    local targetState = state or _G.state
    local targetLedger = ledger or _G.LedgerController
    local fiefs = FiefTradeNetwork.getAllFiefs()
    local resolvedId = fiefId or LedgerOverlay.selectedFiefId
    local selectedFief = FiefTradeNetwork.getFief(resolvedId) or fiefs[1]
    local marketBuilt = LedgerOverlay.hasMarket()
    local gold = (targetState and targetState.gold) or 0
    local qty = quantity or LedgerOverlay.tradeQuantity or 5
    local rows = {}

    if selectedFief then
        local seen = {}
        local variantIds = {}
        if type(selectedFief.stock) == "table" then
            for variantId in pairs(selectedFief.stock) do
                if VariantRegistry.hasVariant(variantId) and not seen[variantId] then
                    seen[variantId] = true
                    variantIds[#variantIds + 1] = variantId
                end
            end
        end
        if targetLedger and type(targetLedger.balances) == "table" then
            for variantId, bal in pairs(targetLedger.balances) do
                if type(bal) == "number" and bal > 0
                    and VariantRegistry.hasVariant(variantId) and not seen[variantId] then
                    seen[variantId] = true
                    variantIds[#variantIds + 1] = variantId
                end
            end
        end
        table.sort(variantIds)

        for _, variantId in ipairs(variantIds) do
            local def = VariantRegistry.getVariant(variantId)
            local fiefStock = (selectedFief.stock and selectedFief.stock[variantId]) or 0
            local playerBalance = targetLedger and targetLedger:getBalance(variantId) or 0
            local buyPrice = FiefTradeNetwork.getUnitPrice(selectedFief.id, variantId, "buy")
            local sellPrice = FiefTradeNetwork.getUnitPrice(selectedFief.id, variantId, "sell")

            local capOk = true
            if targetLedger and def and targetLedger.getCategoryCapacity then
                local cap = targetLedger:getCategoryCapacity(def.category)
                if cap ~= nil and (targetLedger:getCategoryTotal(def.category) + qty) > cap then
                    capOk = false
                end
            end

            local canBuy = marketBuilt and capOk and fiefStock >= qty and buyPrice ~= nil and gold >= (buyPrice * qty)
            local canSell = marketBuilt and playerBalance >= qty and sellPrice ~= nil

            rows[#rows + 1] = {
                variantId = variantId,
                name = def and def.name or variantId,
                fiefStock = fiefStock,
                playerBalance = playerBalance,
                buyPrice = buyPrice,
                sellPrice = sellPrice,
                capOk = capOk,
                canBuy = canBuy,
                canSell = canSell,
                canBuy5 = canBuy,
                canSell5 = canSell,
            }
        end
    end

    return {
        fiefs = fiefs,
        selectedFief = selectedFief,
        marketBuilt = marketBuilt,
        gold = gold,
        tradeQuantity = qty,
        rows = rows,
    }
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
            LedgerOverlay.statusMessage = "Game is paused"
            return false, "game_paused"
        end
        local ok, err = FeudalLevyController.fulfillLevy(action.levyId, state, ledger)
        if ok then
            refreshActionBarGoldSafe()
            LedgerOverlay.statusMessage = "Levy fulfilled"
            return true
        end
        LedgerOverlay.statusMessage = LEVY_ERROR_MESSAGES[err] or tostring(err)
        return false, err
    elseif action.type == "select_fief" then
        local ok = LedgerOverlay.setSelectedFief(action.fiefId)
        return ok, ok and nil or "unknown_fief"
    elseif action.type == "trade" then
        if _G.paused then
            LedgerOverlay.statusMessage = "Game is paused"
            return false, "game_paused"
        end
        if not LedgerOverlay.hasMarket() then
            LedgerOverlay.statusMessage = TRADE_ERROR_MESSAGES.market_required
            return false, "market_required"
        end
        local fiefId = action.fiefId or LedgerOverlay.selectedFiefId
        local qty = action.quantity or LedgerOverlay.tradeQuantity or 5
        local ok, res = FiefTradeNetwork.executeOrder(fiefId, action.variantId, action.side, qty, state, ledger)
        if ok then
            refreshActionBarGoldSafe()
            local def = VariantRegistry.getVariant(action.variantId)
            local label = def and def.name or tostring(action.variantId)
            local verb = action.side == "buy" and "Bought" or "Sold"
            LedgerOverlay.statusMessage = string.format("%s %d %s (%dg)", verb, res.quantity, label, res.totalPrice)
            return true, res
        end
        LedgerOverlay.statusMessage = TRADE_ERROR_MESSAGES[res] or tostring(res)
        return false, res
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
    local ax, ay, aw, ah = 16, 90, 178, 28
    LedgerOverlay.alertBounds = { x = ax, y = ay, w = aw, h = ah }

    love.graphics.push("all")
    local dueSoon = false
    for _, levy in ipairs(activeLevies) do
        if levy.status == "pending" and (levy.monthsRemaining or 0) <= 1 then
            dueSoon = true
            break
        end
    end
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
    local label
    if overduePenalty > 0 then
        label = string.format("Levy Overdue (%d)!", #activeLevies)
    elseif dueSoon then
        label = "Levy Due Next Month!"
    else
        label = string.format("Royal Levy Due (%d)", #activeLevies)
    end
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
        prodMult = _G.PopularityController:getProductivityMultiplier()
    end
    love.graphics.setColor(0.85, 0.88, 0.72, 1)
    love.graphics.print(string.format("Productivity: x%.2f", prodMult), x + 12, cy + 6)
    local agronomy = LedgerOverlay.buildAgronomySummary()
    love.graphics.setColor(0.78, 0.84, 0.68, 1)
    love.graphics.print(
        string.format("Biome: %s | Soil: %d%%", agronomy.biome, math.floor(agronomy.avgFertility * 100 + 0.5)),
        x + 12,
        cy + 24
    )
end

local function drawLeviesBody(x, startY, panelW, snap)
    local cy = startY
    if #snap.levies == 0 then
        love.graphics.setColor(0.82, 0.80, 0.74, 0.9)
        love.graphics.print("No active royal levies.", x + 12, cy + 8)
        cy = cy + 36
    else
        for _, levy in ipairs(snap.levies) do
            local variantDef = levy.variantId and VariantRegistry.getVariant(levy.variantId) or nil
            local variantName = variantDef and variantDef.name or (levy.variantId or "")
            local isOverdue = levy.status == "overdue"
            love.graphics.setColor(isOverdue and 1.0 or 0.96, isOverdue and 0.45 or 0.92, isOverdue and 0.45 or 0.78, 1)
            local dueText = isOverdue and "OVERDUE" or string.format("%dm left", levy.monthsRemaining)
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
            love.graphics.printf("Fulfill", bx, by + 4, bw, "center")
            registerHitbox(bx, by, bw, bh, { type = "fulfill_levy", levyId = levy.id })

            cy = cy + 44
        end
    end

    local penaltyColor = snap.overduePenalty > 0 and { 0.95, 0.42, 0.42, 1 } or { 0.82, 0.86, 0.72, 1 }
    love.graphics.setColor(penaltyColor[1], penaltyColor[2], penaltyColor[3], penaltyColor[4])
    love.graphics.print(
        string.format("Overdue Penalty: -%d popularity / %s", snap.overduePenalty, snap.penaltyCadence or "month"),
        x + 12, cy + 4
    )
    local msgY = cy + 22
    if snap.hasGraceWarning and snap.overduePenalty == 0 then
        love.graphics.setColor(0.98, 0.76, 0.32, 1)
        love.graphics.print("Grace Warning: Levy due next month", x + 12, msgY)
        msgY = msgY + 18
    end
    if LedgerOverlay.statusMessage then
        love.graphics.setColor(0.96, 0.86, 0.54, 1)
        love.graphics.print(LedgerOverlay.statusMessage, x + 12, msgY)
    end
end

local function drawTradeButton(bx, by, bw, bh, label, enabled, action)
    if enabled then
        love.graphics.setColor(0.24, 0.42, 0.28, 0.95)
    else
        love.graphics.setColor(0.24, 0.21, 0.18, 0.65)
    end
    love.graphics.rectangle("fill", bx, by, bw, bh, 3, 3)
    love.graphics.setColor(0.80, 0.70, 0.46, enabled and 0.95 or 0.35)
    love.graphics.rectangle("line", bx, by, bw, bh, 3, 3)
    love.graphics.setColor(0.96, 0.94, 0.88, enabled and 1 or 0.45)
    love.graphics.printf(label, bx, by + 3, bw, "center")
    registerHitbox(bx, by, bw, bh, action)
end

local function drawTradeBody(x, startY, panelW, snap)
    local cy = startY
    local fiefCount = #snap.fiefs
    if fiefCount > 0 then
        local fw = math.floor((panelW - 24 - (fiefCount - 1) * 4) / fiefCount)
        for i, fief in ipairs(snap.fiefs) do
            local fx = x + 12 + (i - 1) * (fw + 4)
            local isSel = snap.selectedFief and snap.selectedFief.id == fief.id
            if isSel then
                love.graphics.setColor(0.34, 0.27, 0.15, 0.95)
            else
                love.graphics.setColor(0.18, 0.15, 0.11, 0.85)
            end
            love.graphics.rectangle("fill", fx, cy, fw, 22, 4, 4)
            love.graphics.setColor(0.76, 0.62, 0.36, isSel and 1 or 0.5)
            love.graphics.rectangle("line", fx, cy, fw, 22, 4, 4)
            love.graphics.setColor(0.96, 0.92, 0.80, isSel and 1 or 0.72)
            love.graphics.printf(fief.name, fx + 2, cy + 4, fw - 4, "center")
            registerHitbox(fx, cy, fw, 22, { type = "select_fief", fiefId = fief.id })
        end
        cy = cy + 28
    end

    if snap.selectedFief then
        local demands = table.concat(snap.selectedFief.demand or {}, ", ")
        love.graphics.setColor(0.84, 0.82, 0.72, 0.95)
        love.graphics.print(
            string.format("Specialty: %s | Demands: %s", snap.selectedFief.specialty or "-", demands),
            x + 12,
            cy
        )
        cy = cy + 20
    end

    if not snap.marketBuilt then
        love.graphics.setColor(0.95, 0.58, 0.42, 1)
        love.graphics.print("Build a Market to trade with neighboring fiefs.", x + 12, cy)
        cy = cy + 20
    end

    for _, row in ipairs(snap.rows) do
        love.graphics.setColor(0.95, 0.93, 0.86, 1)
        love.graphics.print(row.name, x + 12, cy + 2)
        love.graphics.setColor(0.78, 0.80, 0.72, 0.95)
        love.graphics.print(
            string.format(
                "F:%d P:%d | B:%dg S:%dg",
                row.fiefStock, row.playerBalance, row.buyPrice or 0, row.sellPrice or 0
            ),
            x + 12,
            cy + 17
        )
        local fiefId = snap.selectedFief and snap.selectedFief.id or LedgerOverlay.selectedFiefId
        local qty = snap.tradeQuantity or LedgerOverlay.tradeQuantity or 5
        local canBuyQty = row.canBuy
        if canBuyQty == nil then
            local capOk = row.capOk ~= false
            canBuyQty = snap.marketBuilt and capOk and row.fiefStock >= qty and row.buyPrice ~= nil and snap.gold >= (row.buyPrice * qty)
        end
        local canSellQty = row.canSell
        if canSellQty == nil then
            canSellQty = snap.marketBuilt and row.playerBalance >= qty and row.sellPrice ~= nil
        end
        drawTradeButton(
            x + panelW - 118, cy + 7, 50, 20, "Buy " .. tostring(qty), canBuyQty,
            { type = "trade", fiefId = fiefId, variantId = row.variantId, side = "buy", quantity = qty }
        )
        drawTradeButton(
            x + panelW - 62, cy + 7, 50, 20, "Sell " .. tostring(qty), canSellQty,
            { type = "trade", fiefId = fiefId, variantId = row.variantId, side = "sell", quantity = qty }
        )
        cy = cy + 36
    end

    love.graphics.setColor(0.94, 0.86, 0.50, 1)
    love.graphics.print(string.format("Gold: %dg", snap.gold), x + 12, cy + 4)
    if LedgerOverlay.statusMessage then
        love.graphics.setColor(0.96, 0.86, 0.54, 1)
        love.graphics.print(LedgerOverlay.statusMessage, x + 12, cy + 22)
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
    local tradeSnap
    if LedgerOverlay.activeTab == "levies" then
        leviesSnap = LedgerOverlay.buildLeviesSnapshot(_G.state, ledger)
        local itemsH = math.max(36, #leviesSnap.levies * 44)
        bodyH = itemsH + 44
    elseif LedgerOverlay.activeTab == "trade" then
        tradeSnap = LedgerOverlay.buildTradeSnapshot(LedgerOverlay.selectedFiefId, _G.state, ledger)
        local extraWarn = tradeSnap.marketBuilt and 0 or 20
        bodyH = 48 + extraWarn + (#tradeSnap.rows * 36) + 44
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
    love.graphics.print("Economic Ledger (L)", x + 12, y + 8)
    local closeX, closeY, closeW, closeH = x + panelW - 28, y + 5, 20, 20
    love.graphics.setColor(0.32, 0.16, 0.14, 0.92)
    love.graphics.rectangle("fill", closeX, closeY, closeW, closeH, 3, 3)
    love.graphics.setColor(0.96, 0.88, 0.72, 1)
    love.graphics.print("X", closeX + 6, closeY + 3)
    LedgerOverlay.hitboxes[#LedgerOverlay.hitboxes + 1] = {
        x = closeX, y = closeY, w = closeW, h = closeH, action = { type = "close" },
    }
    if LedgerOverlay.activeTab == "trade" then
        local qtyX, qtyY, qtyW, qtyH = closeX - 58, y + 5, 52, 20
        love.graphics.setColor(0.24, 0.22, 0.16, 0.95)
        love.graphics.rectangle("fill", qtyX, qtyY, qtyW, qtyH, 3, 3)
        love.graphics.setColor(0.96, 0.90, 0.64, 1)
        love.graphics.print("Qty:" .. tostring(LedgerOverlay.tradeQuantity or 5), qtyX + 6, qtyY + 3)
        LedgerOverlay.hitboxes[#LedgerOverlay.hitboxes + 1] = {
            x = qtyX, y = qtyY, w = qtyW, h = qtyH, action = { type = "cycle_trade_qty" },
        }
    end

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
        love.graphics.printf(TAB_LABELS[tabId] or tabId, tx, tabY + 4, tabW, "center")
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
    elseif LedgerOverlay.activeTab == "trade" then
        drawTradeBody(x, bodyY, panelW, tradeSnap)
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
