local loveframes = require("libraries.loveframes")
local states = require("states.ui.states")
local framesActionBar = require("states.ui.action_bar_frames")
local actionBar = require("states.ui.ActionBar")
local ActionBarButton = require("states.ui.ActionBarButton")
local VariantRegistry = require("objects.Economy.VariantRegistry")
local FiefTradeNetwork = require("objects.Economy.FiefTradeNetwork")
local EconomySync = require("objects.Economy.EconomySync")
local EconomyText = require("objects.Economy.EconomyText")

local scale = actionBar.element.scalex
local MarketFiefTrade = {}

MarketFiefTrade.scale = scale
MarketFiefTrade.selectedFiefId = "vale_do_trigo"
MarketFiefTrade.tradeQuantity = 5
MarketFiefTrade.page = 1
MarketFiefTrade.ROWS_PER_PAGE = 4
MarketFiefTrade.statusMessage = nil

local TRADE_QUANTITIES = { 1, 5, 10 }

local CATEGORY_ICON_PATHS = {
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

local imageCache = {}

local function loadImageCached(path)
    if not path then
        return nil
    end
    if imageCache[path] ~= nil then
        return imageCache[path] or nil
    end
    if love and love.graphics and love.graphics.newImage then
        local ok, img = pcall(love.graphics.newImage, path)
        if ok and img then
            imageCache[path] = img
            return img
        end
    end
    imageCache[path] = false
    return nil
end

local function isValidQuantity(qty)
    for _, valid in ipairs(TRADE_QUANTITIES) do
        if valid == qty then
            return true
        end
    end
    return false
end

local function formatButtonDraw(btn, opts)
    local isSelected = opts and opts.selected == true
    local activeTint = opts and opts.activeTint
    btn.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local x, y = self:GetX(), self:GetY()
        local w, h = self:GetWidth(), self:GetHeight()
        local hover = self:GetHover()
        local down = self:GetDown()
        local enabled = self:GetEnabled() and self:GetClickable()

        local bgR, bgG, bgB, bgA = 0.25, 0.19, 0.13, 0.90
        local brR, brG, brB, brA = 0.62, 0.48, 0.28, 0.95
        local txR, txG, txB, txA = 0.95, 0.90, 0.78, 1

        if not enabled then
            bgR, bgG, bgB, bgA = 0.22, 0.19, 0.16, 0.55
            brR, brG, brB, brA = 0.45, 0.39, 0.30, 0.50
            txR, txG, txB, txA = 0.62, 0.58, 0.50, 0.70
        elseif isSelected or (btn._selected == true) then
            bgR, bgG, bgB, bgA = 0.42, 0.31, 0.16, 0.96
            brR, brG, brB, brA = 0.92, 0.74, 0.34, 1
            txR, txG, txB, txA = 1, 0.96, 0.84, 1
        elseif down then
            bgR, bgG, bgB, bgA = 0.18, 0.14, 0.10, 0.96
            brR, brG, brB, brA = 0.84, 0.66, 0.34, 1
        elseif hover then
            bgR, bgG, bgB, bgA = 0.36, 0.27, 0.17, 0.95
            brR, brG, brB, brA = 0.86, 0.70, 0.38, 1
        elseif activeTint then
            bgR, bgG, bgB, bgA = activeTint[1], activeTint[2], activeTint[3], activeTint[4] or 0.92
        end

        love.graphics.push("all")
        love.graphics.setColor(bgR, bgG, bgB, bgA)
        love.graphics.rectangle("fill", x, y, w, h, 3, 3)
        love.graphics.setColor(brR, brG, brB, brA)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", x, y, w, h, 3, 3)
        local font = loveframes.basicfontsmall or (love.graphics.getFont and love.graphics.getFont())
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        love.graphics.setColor(txR, txG, txB, txA)
        local label = tostring(self:GetText() or "")
        local fh = (font and font.getHeight) and font:getHeight() or 12
        local ty = math.floor(y + (h - fh) * 0.5)
        if love.graphics.printf then
            love.graphics.printf(label, x + 2, ty, math.max(1, w - 4), "center")
        end
        love.graphics.pop()
    end
end

local function createTooltipFor(widget, title, body)
    local tooltip = loveframes.Create("tooltip")
    if tooltip and tooltip.SetObject then
        tooltip:SetObject(widget)
        if tooltip.SetState then
            tooltip:SetState(states.STATE_MARKET_FIEFS)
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

function MarketFiefTrade.hasMarket()
    if not (_G.BuildingManager and _G.BuildingManager.count) then
        return false
    end
    if _G.BuildingManager.buildings and not _G.BuildingManager.buildings["Market"] then
        return false
    end
    return (_G.BuildingManager:count("Market") or 0) > 0
end

---Builds a pure-data snapshot for Neighboring Fief trading inside the Market ActionBar.
---@param fiefId? string
---@param state? table
---@param ledger? table
---@param quantity? number
---@return table
function MarketFiefTrade.buildTradeSnapshot(fiefId, state, ledger, quantity)
    local targetState = state or _G.state
    local targetLedger = ledger or _G.LedgerController
    local fiefs = FiefTradeNetwork.getAllFiefs()
    local resolvedId = fiefId or MarketFiefTrade.selectedFiefId
    local selectedFief = FiefTradeNetwork.getFief(resolvedId) or fiefs[1]
    local marketBuilt = MarketFiefTrade.hasMarket()
    local gold = (targetState and targetState.gold) or 0
    local qty = quantity or MarketFiefTrade.tradeQuantity or 5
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
                name = EconomyText.variantName(variantId),
                category = def and def.category or nil,
                tint = def and def.tint or { 1, 1, 1, 1 },
                iconPath = def and CATEGORY_ICON_PATHS[def.category] or nil,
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

    local perPage = MarketFiefTrade.ROWS_PER_PAGE
    local totalPages = math.max(1, math.ceil(#rows / perPage))
    local page = math.max(1, math.min(MarketFiefTrade.page or 1, totalPages))
    local startIdx = (page - 1) * perPage + 1
    local endIdx = math.min(#rows, startIdx + perPage - 1)
    local visibleRows = {}
    for i = startIdx, endIdx do
        visibleRows[#visibleRows + 1] = rows[i]
    end

    return {
        fiefs = fiefs,
        selectedFief = selectedFief,
        marketBuilt = marketBuilt,
        gold = gold,
        tradeQuantity = qty,
        rows = rows,
        visibleRows = visibleRows,
        page = page,
        totalPages = totalPages,
        statusMessage = MarketFiefTrade.statusMessage,
    }
end

-- Diegetic ActionBar widgets inside STATE_MARKET_FIEFS
local backButtonA = ActionBarButton:new(love.graphics.newImage("assets/ui/back_ab.png"), states.STATE_MARKET_FIEFS, 12)
backButtonA.background:SetPos(framesActionBar.frFull.x + 1920 * scale, framesActionBar.frFull.y + 1080 * scale)
backButtonA.foreground:SetPos(framesActionBar.frFull.x + 1920 * scale, framesActionBar.frFull.y + 1080 * scale)
backButtonA:setOnClick(function()
    actionBar:switchMode("market")
end)
if type(actionBar.registerGroup) == "function" then
    actionBar:registerGroup("market_fiefs", { backButtonA })
end

local foodButtonImage = love.graphics.newImage("assets/ui/goods/apple_button_normal.png")
local foodButtonHoverImage = love.graphics.newImage("assets/ui/goods/apple_button_hover.png")
local materialButtonImage = love.graphics.newImage("assets/ui/goods/hammer_button_normal.png")
local materialButtonHoverImage = love.graphics.newImage("assets/ui/goods/hammer_button_hover.png")
local weaponButtonImage = love.graphics.newImage("assets/ui/goods/shield_button_normal.png")
local weaponButtonHoverImage = love.graphics.newImage("assets/ui/goods/shield_button_hover.png")
local scalesIconImage = love.graphics.newImage("assets/ui/goods/scalesIcon.png")
local backButtonImage = love.graphics.newImage("assets/ui/goods/back_ab_market.png")
local backButtonHoverImage = love.graphics.newImage("assets/ui/goods/back_ab_market_hover.png")

local quickTabW = foodButtonImage:getWidth() * scale

local function makeQuickTab(xOffset, img, hoverImg, groupIndex)
    local btn = loveframes.Create("image")
    btn:SetState(states.STATE_MARKET_FIEFS)
    btn:SetImage(img)
    btn:SetScaleX(quickTabW / btn:GetImageWidth())
    btn:SetScaleY(btn:GetScaleX())
    btn:SetSize(quickTabW, btn:GetImageHeight() * btn:GetScaleY())
    btn:SetPos(framesActionBar.frFull.x + xOffset * scale, framesActionBar.frFull.y + 60 * scale)
    btn.OnMouseEnter = function(self)
        self:SetImage(hoverImg)
        self:SetSize(quickTabW, self:GetImageHeight() * self:GetScaleY())
    end
    btn.OnMouseExit = function(self)
        self:SetImage(img)
        self:SetSize(quickTabW, self:GetImageHeight() * self:GetScaleY())
    end
    btn.OnClick = function()
        actionBar:switchMode("market_trade")
        local switchTradeGroup = unpack(require("states.ui.market.market_trade"))
        switchTradeGroup(groupIndex)
        require("states.ui.market.market_trade_main").name = groupIndex
    end
    return btn
end

local foodTabButton = makeQuickTab(124, foodButtonImage, foodButtonHoverImage, 1)
local materialTabButton = makeQuickTab(160, materialButtonImage, materialButtonHoverImage, 2)
local weaponTabButton = makeQuickTab(198, weaponButtonImage, weaponButtonHoverImage, 3)

local fiefsTabButton = loveframes.Create("image")
fiefsTabButton:SetState(states.STATE_MARKET_FIEFS)
fiefsTabButton:SetImage(scalesIconImage)
fiefsTabButton:SetScaleX(quickTabW / fiefsTabButton:GetImageWidth())
fiefsTabButton:SetScaleY(fiefsTabButton:GetScaleX())
fiefsTabButton:SetSize(quickTabW, fiefsTabButton:GetImageHeight() * fiefsTabButton:GetScaleY())
fiefsTabButton:SetPos(framesActionBar.frFull.x + 236 * scale, framesActionBar.frFull.y + 60 * scale)
fiefsTabButton:SetColor(1, 0.90, 0.56, 1)
local fiefsTabTooltip = createTooltipFor(
    fiefsTabButton,
    EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs"),
    EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs")
)

-- Card backgrounds (created before card widgets so they draw behind text & buttons)
local cardFrames = {}
for idx = 1, MarketFiefTrade.ROWS_PER_PAGE do
    local col = (idx - 1) % 2
    local rowIdx = math.floor((idx - 1) / 2)
    local cardX = framesActionBar.frFull.x + (294 + col * 344) * scale
    local cardY = framesActionBar.frFull.y + (117 + rowIdx * 36) * scale
    local cardW = 338 * scale
    local cardH = 34 * scale

    local cardBg = loveframes.Create("image")
    cardBg:SetState(states.STATE_MARKET_FIEFS)
    cardBg:SetImage(scalesIconImage)
    cardBg:SetPos(cardX, cardY)
    cardBg:SetSize(cardW, cardH)
    cardBg.disablehover = true
    cardBg.clickable = false
    cardBg.Draw = function(self)
        if not love or not love.graphics or not love.graphics.rectangle then
            return
        end
        local x, y = self:GetX(), self:GetY()
        love.graphics.push("all")
        love.graphics.setColor(0.22, 0.16, 0.10, 0.14)
        love.graphics.rectangle("fill", x, y, cardW, cardH, 3, 3)
        love.graphics.setColor(0.45, 0.34, 0.20, 0.45)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle("line", x, y, cardW, cardH, 3, 3)
        love.graphics.pop()
    end
    cardFrames[idx] = { widget = cardBg, x = cardX, y = cardY, w = cardW, h = cardH }
end

-- Left column: 3 Fief selector buttons + Back, Qty, Page controls
local fiefButtons = {}
local fiefOrderIds = { "vale_do_trigo", "abadia_dourada", "porto_cinza" }
for i = 1, 3 do
    local fiefId = fiefOrderIds[i]
    local btn = loveframes.Create("button")
    btn:SetState(states.STATE_MARKET_FIEFS)
    btn:SetPos(framesActionBar.frFull.x + 130 * scale, framesActionBar.frFull.y + (100 + (i - 1) * 22) * scale)
    btn:SetSize(156 * scale, 20 * scale)
    btn:SetText(EconomyText.fiefName(fiefId))
    btn._fiefId = fiefId
    btn._selected = (fiefId == MarketFiefTrade.selectedFiefId)
    formatButtonDraw(btn, {})
    btn.OnClick = function(self)
        MarketFiefTrade.handleAction({ type = "select_fief", fiefId = self._fiefId })
    end
    fiefButtons[i] = btn
end

local backButton = loveframes.Create("image")
backButton:SetState(states.STATE_MARKET_FIEFS)
backButton:SetImage(backButtonImage)
backButton:SetScaleX((22 * scale) / backButton:GetImageWidth())
backButton:SetScaleY((21 * scale) / backButton:GetImageHeight())
backButton:SetSize(22 * scale, 21 * scale)
backButton:SetPos(framesActionBar.frFull.x + 130 * scale, framesActionBar.frFull.y + 166 * scale)
backButton.OnMouseEnter = function(self)
    self:SetImage(backButtonHoverImage)
    self:SetSize(22 * scale, 21 * scale)
end
backButton.OnMouseDown = function(self)
    self:SetImage(backButtonHoverImage)
    self:SetSize(22 * scale, 21 * scale)
    self:SetColor(0.85, 0.85, 0.85, 1)
end
backButton.OnMouseExit = function(self)
    self:SetImage(backButtonImage)
    self:SetSize(22 * scale, 21 * scale)
    self:SetColor(1, 1, 1, 1)
end
backButton.OnClick = function(self)
    self:SetColor(1, 1, 1, 1)
    MarketFiefTrade.handleAction({ type = "back" })
end
local backTooltip = createTooltipFor(backButton, EconomyText.get("trade.back", "Back"), nil)

local qtyButton = loveframes.Create("button")
qtyButton:SetState(states.STATE_MARKET_FIEFS)
qtyButton:SetPos(framesActionBar.frFull.x + 156 * scale, framesActionBar.frFull.y + 166 * scale)
qtyButton:SetSize(74 * scale, 21 * scale)
qtyButton:SetText(EconomyText.format("trade.quantityLabel", "Qty: %d", MarketFiefTrade.tradeQuantity))
formatButtonDraw(qtyButton, {})
qtyButton.OnClick = function()
    MarketFiefTrade.handleAction({ type = "cycle_trade_qty" })
end

local prevPageButton = loveframes.Create("button")
prevPageButton:SetState(states.STATE_MARKET_FIEFS)
prevPageButton:SetPos(framesActionBar.frFull.x + 234 * scale, framesActionBar.frFull.y + 166 * scale)
prevPageButton:SetSize(24 * scale, 21 * scale)
prevPageButton:SetText("<")
formatButtonDraw(prevPageButton, {})
prevPageButton.OnClick = function()
    MarketFiefTrade.handleAction({ type = "prev_page" })
end

local nextPageButton = loveframes.Create("button")
nextPageButton:SetState(states.STATE_MARKET_FIEFS)
nextPageButton:SetPos(framesActionBar.frFull.x + 262 * scale, framesActionBar.frFull.y + 166 * scale)
nextPageButton:SetSize(24 * scale, 21 * scale)
nextPageButton:SetText(">")
formatButtonDraw(nextPageButton, {})
nextPageButton.OnClick = function()
    MarketFiefTrade.handleAction({ type = "next_page" })
end

-- Header bar texts
local headerFont = loveframes.basicfontsmall or loveframes.font_times_new_normal
local headerText = loveframes.Create("text")
headerText:SetState(states.STATE_MARKET_FIEFS)
if headerFont then
    headerText:SetFont(headerFont)
end
headerText:SetPos(framesActionBar.frFull.x + 296 * scale, framesActionBar.frFull.y + 99 * scale)
headerText:SetMaxWidth(280 * scale)
headerText:SetShadow(false)
headerText:SetText({ { color = { 0.14, 0.10, 0.06, 1 } }, "" })
headerText.disablehover = true

local statusText = loveframes.Create("text")
statusText:SetState(states.STATE_MARKET_FIEFS)
if headerFont then
    statusText:SetFont(headerFont)
end
statusText:SetPos(framesActionBar.frFull.x + 580 * scale, framesActionBar.frFull.y + 99 * scale)
statusText:SetMaxWidth(288 * scale)
statusText:SetShadow(false)
statusText:SetText({ { color = { 0.48, 0.12, 0.08, 1 } }, "" })
statusText.disablehover = true

local pageText = loveframes.Create("text")
pageText:SetState(states.STATE_MARKET_FIEFS)
if headerFont then
    pageText:SetFont(headerFont)
end
pageText:SetPos(framesActionBar.frFull.x + 876 * scale, framesActionBar.frFull.y + 99 * scale)
pageText:SetMaxWidth(100 * scale)
pageText:SetShadow(false)
pageText:SetText({ { color = { 0.18, 0.13, 0.08, 1 } }, "" })
pageText.disablehover = true

-- 4 Visible variant card slots
local rowWidgets = {}
for idx = 1, MarketFiefTrade.ROWS_PER_PAGE do
    local frame = cardFrames[idx]
    local cardX, cardY = frame.x, frame.y

    local icon = loveframes.Create("image")
    icon:SetState(states.STATE_MARKET_FIEFS)
    icon:SetImage(scalesIconImage)
    icon:SetPos(cardX + 4 * scale, cardY + 7 * scale)
    icon:SetScaleX((20 * scale) / icon:GetImageWidth())
    icon:SetScaleY((20 * scale) / icon:GetImageHeight())
    icon.disablehover = true

    local nameText = loveframes.Create("text")
    nameText:SetState(states.STATE_MARKET_FIEFS)
    if headerFont then
        nameText:SetFont(headerFont)
    end
    nameText:SetPos(cardX + 28 * scale, cardY + 2 * scale)
    nameText:SetMaxWidth(208 * scale)
    nameText:SetShadow(false)
    nameText:SetText({ { color = { 0.14, 0.10, 0.06, 1 } }, "" })
    nameText.disablehover = true

    local priceText = loveframes.Create("text")
    priceText:SetState(states.STATE_MARKET_FIEFS)
    if headerFont then
        priceText:SetFont(headerFont)
    end
    priceText:SetPos(cardX + 28 * scale, cardY + 17 * scale)
    priceText:SetMaxWidth(208 * scale)
    priceText:SetShadow(false)
    priceText:SetText({ { color = { 0.28, 0.20, 0.12, 1 } }, "" })
    priceText.disablehover = true

    local buyBtn = loveframes.Create("button")
    buyBtn:SetState(states.STATE_MARKET_FIEFS)
    buyBtn:SetPos(cardX + 240 * scale, cardY + 5 * scale)
    buyBtn:SetSize(46 * scale, 24 * scale)
    buyBtn:SetText(EconomyText.get("trade.buy", "Buy"))
    formatButtonDraw(buyBtn, { activeTint = { 0.18, 0.36, 0.22, 0.94 } })
    buyBtn.OnClick = function(self)
        if self._variantId then
            MarketFiefTrade.handleAction({
                type = "trade",
                fiefId = MarketFiefTrade.selectedFiefId,
                variantId = self._variantId,
                side = "buy",
                quantity = MarketFiefTrade.tradeQuantity,
            })
        end
    end

    local sellBtn = loveframes.Create("button")
    sellBtn:SetState(states.STATE_MARKET_FIEFS)
    sellBtn:SetPos(cardX + 288 * scale, cardY + 5 * scale)
    sellBtn:SetSize(46 * scale, 24 * scale)
    sellBtn:SetText(EconomyText.get("trade.sell", "Sell"))
    formatButtonDraw(sellBtn, { activeTint = { 0.38, 0.24, 0.14, 0.94 } })
    sellBtn.OnClick = function(self)
        if self._variantId then
            MarketFiefTrade.handleAction({
                type = "trade",
                fiefId = MarketFiefTrade.selectedFiefId,
                variantId = self._variantId,
                side = "sell",
                quantity = MarketFiefTrade.tradeQuantity,
            })
        end
    end

    rowWidgets[idx] = {
        frame = frame,
        icon = icon,
        nameText = nameText,
        priceText = priceText,
        buyBtn = buyBtn,
        sellBtn = sellBtn,
    }
end

MarketFiefTrade.widgets = {
    foodTabButton = foodTabButton,
    materialTabButton = materialTabButton,
    weaponTabButton = weaponTabButton,
    fiefsTabButton = fiefsTabButton,
    fiefButtons = fiefButtons,
    backButton = backButton,
    qtyButton = qtyButton,
    prevPageButton = prevPageButton,
    nextPageButton = nextPageButton,
    headerText = headerText,
    statusText = statusText,
    pageText = pageText,
    rowWidgets = rowWidgets,
}

local function formatDemandNames(demands)
    if type(demands) ~= "table" or #demands == 0 then
        return "-"
    end
    local parts = {}
    for _, cat in ipairs(demands) do
        parts[#parts + 1] = EconomyText.categoryName(cat)
    end
    return table.concat(parts, ", ")
end

function MarketFiefTrade.refreshUI(state, ledger)
    local snap = MarketFiefTrade.buildTradeSnapshot(MarketFiefTrade.selectedFiefId, state, ledger)
    MarketFiefTrade.page = snap.page

    if fiefsTabTooltip and fiefsTabTooltip.SetText then
        fiefsTabTooltip:SetText(
            EconomyText.get("trade.neighboringFiefsTooltip", "Trade regional variants with neighboring fiefs"),
            EconomyText.get("trade.neighboringFiefs", "Neighboring Fiefs")
        )
    end
    if backTooltip and backTooltip.SetText then
        backTooltip:SetText("", EconomyText.get("trade.back", "Back"))
    end

    for i, btn in ipairs(fiefButtons) do
        local fief = snap.fiefs[i]
        if fief then
            btn:SetVisible(true)
            btn._fiefId = fief.id
            btn._selected = (snap.selectedFief and snap.selectedFief.id == fief.id) == true
            btn:SetText(fief.name)
        else
            btn:SetVisible(false)
        end
    end

    qtyButton:SetText(EconomyText.format("trade.quantityLabel", "Qty: %d", snap.tradeQuantity))
    pageText:SetText({
        { color = { 0.18, 0.13, 0.08, 1 } },
        EconomyText.format("trade.pageLabel", "Page %d/%d", snap.page, snap.totalPages),
    })

    prevPageButton:SetEnabled(snap.page > 1)
    prevPageButton:SetClickable(snap.page > 1)
    nextPageButton:SetEnabled(snap.page < snap.totalPages)
    nextPageButton:SetClickable(snap.page < snap.totalPages)

    if snap.selectedFief then
        local specName = EconomyText.categoryName(snap.selectedFief.specialty or "-")
        local demandList = formatDemandNames(snap.selectedFief.demand)
        headerText:SetText({
            { color = { 0.14, 0.10, 0.06, 1 } },
            EconomyText.format("trade.specialtyDemands", "Specialty: %s | Demands: %s", specName, demandList),
        })
    else
        headerText:SetText({ { color = { 0.14, 0.10, 0.06, 1 } }, "" })
    end

    if MarketFiefTrade.statusMessage then
        statusText:SetText({ { color = { 0.20, 0.28, 0.10, 1 } }, MarketFiefTrade.statusMessage })
    elseif not snap.marketBuilt then
        statusText:SetText({
            { color = { 0.56, 0.12, 0.10, 1 } },
            EconomyText.errorMessage("market_required"),
        })
    else
        statusText:SetText({ { color = { 0.14, 0.10, 0.06, 1 } }, "" })
    end

    local buyLabel = EconomyText.get("trade.buy", "Buy")
    local sellLabel = EconomyText.get("trade.sell", "Sell")

    for idx = 1, MarketFiefTrade.ROWS_PER_PAGE do
        local rw = rowWidgets[idx]
        local row = snap.visibleRows[idx]
        if row then
            rw.frame.widget:SetVisible(true)
            rw.icon:SetVisible(true)
            rw.nameText:SetVisible(true)
            rw.priceText:SetVisible(true)
            rw.buyBtn:SetVisible(true)
            rw.sellBtn:SetVisible(true)

            local iconImg = loadImageCached(row.iconPath) or scalesIconImage
            rw.icon:SetImage(iconImg)
            rw.icon:SetScaleX((20 * scale) / rw.icon:GetImageWidth())
            rw.icon:SetScaleY((20 * scale) / rw.icon:GetImageHeight())
            local tint = row.tint or { 1, 1, 1, 1 }
            rw.icon:SetColor(tint[1], tint[2], tint[3], tint[4] or 1)

            rw.nameText:SetText({ { color = { 0.14, 0.10, 0.06, 1 } }, row.name })
            rw.priceText:SetText({
                { color = { 0.28, 0.20, 0.12, 1 } },
                EconomyText.format(
                    "trade.stockPrices",
                    "F:%d  P:%d | Buy:%dg  Sell:%dg",
                    row.fiefStock,
                    row.playerBalance,
                    row.buyPrice or 0,
                    row.sellPrice or 0
                ),
            })

            rw.buyBtn._variantId = row.variantId
            rw.buyBtn:SetText(buyLabel)
            rw.buyBtn:SetEnabled(row.canBuy)
            rw.buyBtn:SetClickable(row.canBuy)

            rw.sellBtn._variantId = row.variantId
            rw.sellBtn:SetText(sellLabel)
            rw.sellBtn:SetEnabled(row.canSell)
            rw.sellBtn:SetClickable(row.canSell)
        else
            rw.frame.widget:SetVisible(false)
            rw.icon:SetVisible(false)
            rw.nameText:SetVisible(false)
            rw.priceText:SetVisible(false)
            rw.buyBtn:SetVisible(false)
            rw.sellBtn:SetVisible(false)
            rw.buyBtn._variantId = nil
            rw.sellBtn._variantId = nil
        end
    end
    return snap
end

function MarketFiefTrade.setSelectedFief(fiefId)
    if not FiefTradeNetwork.getFief(fiefId) then
        return false
    end
    MarketFiefTrade.selectedFiefId = fiefId
    MarketFiefTrade.page = 1
    MarketFiefTrade.statusMessage = nil
    MarketFiefTrade.refreshUI()
    return true
end

function MarketFiefTrade.setTradeQuantity(qty)
    if not isValidQuantity(qty) then
        return false
    end
    MarketFiefTrade.tradeQuantity = qty
    MarketFiefTrade.refreshUI()
    return true
end

function MarketFiefTrade.cycleTradeQuantity()
    for i, valid in ipairs(TRADE_QUANTITIES) do
        if valid == MarketFiefTrade.tradeQuantity then
            MarketFiefTrade.tradeQuantity = TRADE_QUANTITIES[(i % #TRADE_QUANTITIES) + 1]
            MarketFiefTrade.refreshUI()
            return MarketFiefTrade.tradeQuantity
        end
    end
    MarketFiefTrade.tradeQuantity = 5
    MarketFiefTrade.refreshUI()
    return 5
end

function MarketFiefTrade.setPage(pageNum, state, ledger)
    local snap = MarketFiefTrade.buildTradeSnapshot(MarketFiefTrade.selectedFiefId, state, ledger)
    local p = tonumber(pageNum) or 1
    p = math.max(1, math.min(math.floor(p), snap.totalPages))
    MarketFiefTrade.page = p
    MarketFiefTrade.refreshUI(state, ledger)
    return p
end

function MarketFiefTrade.nextPage(state, ledger)
    return MarketFiefTrade.setPage((MarketFiefTrade.page or 1) + 1, state, ledger)
end

function MarketFiefTrade.prevPage(state, ledger)
    return MarketFiefTrade.setPage((MarketFiefTrade.page or 1) - 1, state, ledger)
end

function MarketFiefTrade.reset()
    MarketFiefTrade.selectedFiefId = "vale_do_trigo"
    MarketFiefTrade.tradeQuantity = 5
    MarketFiefTrade.page = 1
    MarketFiefTrade.statusMessage = nil
    MarketFiefTrade.refreshUI()
end

---Pure headless-testable action dispatcher for Neighboring Fief Market UI.
---@param action table
---@param state? table
---@param ledger? table
---@return boolean, table|string|number|nil
function MarketFiefTrade.handleAction(action, state, ledger)
    if type(action) ~= "table" then
        return false, "invalid_action"
    end
    if action.type == "back" then
        actionBar:switchMode("market")
        return true
    elseif action.type == "select_fief" then
        local ok = MarketFiefTrade.setSelectedFief(action.fiefId)
        return ok, ok and nil or "unknown_fief"
    elseif action.type == "set_trade_qty" then
        local ok = MarketFiefTrade.setTradeQuantity(action.quantity)
        return ok, ok and MarketFiefTrade.tradeQuantity or "invalid_amount"
    elseif action.type == "cycle_trade_qty" then
        return true, MarketFiefTrade.cycleTradeQuantity()
    elseif action.type == "prev_page" then
        return true, MarketFiefTrade.prevPage(state, ledger)
    elseif action.type == "next_page" then
        return true, MarketFiefTrade.nextPage(state, ledger)
    elseif action.type == "trade" then
        if _G.paused then
            MarketFiefTrade.statusMessage = EconomyText.errorMessage("game_paused")
            MarketFiefTrade.refreshUI(state, ledger)
            return false, "game_paused"
        end
        if not MarketFiefTrade.hasMarket() then
            MarketFiefTrade.statusMessage = EconomyText.errorMessage("market_required")
            MarketFiefTrade.refreshUI(state, ledger)
            return false, "market_required"
        end
        local fiefId = action.fiefId or MarketFiefTrade.selectedFiefId
        local qty = action.quantity or MarketFiefTrade.tradeQuantity or 5
        local ok, res = FiefTradeNetwork.executeOrder(fiefId, action.variantId, action.side, qty, state, ledger)
        if ok then
            EconomySync.refreshActionBarSafe(state or _G.state)
            local label = EconomyText.variantName(action.variantId)
            if action.side == "buy" then
                MarketFiefTrade.statusMessage = EconomyText.format(
                    "trade.boughtStatus",
                    "Bought %d %s (%dg)",
                    res.quantity,
                    label,
                    res.totalPrice
                )
            else
                MarketFiefTrade.statusMessage = EconomyText.format(
                    "trade.soldStatus",
                    "Sold %d %s (%dg)",
                    res.quantity,
                    label,
                    res.totalPrice
                )
            end
            MarketFiefTrade.refreshUI(state, ledger)
            return true, res
        end
        MarketFiefTrade.statusMessage = EconomyText.errorMessage(res)
        MarketFiefTrade.refreshUI(state, ledger)
        return false, res
    end
    return false, "unknown_action"
end

MarketFiefTrade.refreshUI()

return MarketFiefTrade
