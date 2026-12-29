-- Ledger & Levies Overlay: tabbed modal/overlay pushed onto LIFO UIInputStack.
-- Tabs: Goods (all 43 variants across pads), Civic (calendar, weather, popularity, taxes, rations),
-- Fiefs (neighboring caravan trade with rollback safety), and Levies (Crown feudal demands).
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local Variants = require("src.data.variants")
local TradeLevies = require("src.sim.trade_levies")

local LedgerOverlay = {}
LedgerOverlay.__index = LedgerOverlay

local LEVY_STATUS_LABELS = {
    [0] = "Inactive",
    [1] = "Active",
    [2] = "Fulfilled",
    [3] = "Failed",
}

---@param opts table { ledger, civic, tradeLevies, faction?, onClose?, onNotify?, getTick? }
---@return table
function LedgerOverlay.new(opts)
    local options = opts or {}
    return setmetatable({
        id = "ledger_overlay",
        ledger = options.ledger,
        civic = options.civic,
        tradeLevies = options.tradeLevies,
        faction = options.faction or 1,
        onClose = options.onClose,
        onNotify = options.onNotify or function() end,
        getTick = options.getTick or function() return 0 end,
        activeTab = "goods",
        selectedFiefIdx = 1,
        selectedLevyEid = 0,
        statusMsg = nil,
        statusErr = false,
    }, LedgerOverlay)
end

function LedgerOverlay:setStatus(msg, isErr)
    self.statusMsg = msg
    self.statusErr = isErr == true
end

function LedgerOverlay:drawGoodsTab(widgets, r)
    local snap = self.ledger:getSnapshot()
    local c = widgets.theme.colors
    widgets:drawText(string.format(
        "Pads: Stockpile %d | Granary %d | Armoury %d   —   Res %d | Food %d | Arms %d | Est. Value %dg",
        snap.pads.stockpile, snap.pads.granary, snap.pads.armoury,
        snap.totalResources, snap.totalFood, snap.totalWeapons, snap.totalValue
    ), r.x, r.y, { fontSize = 12, color = c.textGold })

    local items = {}
    for i = 1, #snap.variants do
        local v = snap.variants[i]
        local pinfo = snap.physical[v.physicalResource]
        local cap = pinfo and pinfo.cap or 0
        local flowStr = ""
        if v.flowIn > 0 or v.flowOut > 0 then
            flowStr = string.format(" (+%d/-%d)", v.flowIn, v.flowOut)
        end
        items[#items + 1] = {
            key = v.slug,
            label = string.format("%s  [%s]", v.name, v.padKind),
            sublabel = string.format("val %dg | spoil %.1f%%%s", v.baseValue, (v.spoilageRate or 0) * 100, flowStr),
            rightText = string.format("%d / %d", v.qty, cap),
        }
    end
    widgets:drawScrollList("ledger:goods", Layout.rect(r.x, r.y + 24, r.w, r.h - 24), items, { rowH = 34 })
end

function LedgerOverlay:drawCivicTab(widgets, r)
    local fac = self.faction
    local cal = self.civic:getCalendar(fac)
    local br = self.civic:getPopularityBreakdown(fac)
    local popInfo = self.civic:getPopulationBreakdown(fac)
    local ks = self.civic:getState(fac)
    local c = widgets.theme.colors

    local y = r.y
    widgets:drawText(string.format(
        "Date: Month %d, Year %d  |  Season: %s  |  Biome: %s  |  Weather: %s",
        cal.month, cal.year, cal.season, cal.biome, cal.weatherLabel
    ), r.x, y, { fontKind = "bold", fontSize = 13, color = c.textGold })
    y = y + 26

    widgets:drawText(string.format(
        "Gold: %d  (Tax earned: %d  |  Trade earned: %d  |  Spoilage lost: %d  |  Favor: %d)",
        tonumber(ks.gold), tonumber(ks.tax_gold_earned), tonumber(ks.trade_gold_earned), cal.spoilageLostTotal, tonumber(ks.royal_favor)
    ), r.x, y, { fontSize = 12, color = c.text })
    y = y + 26

    widgets:drawText(string.format(
        "Popularity: %.1f -> Target %d  |  Tax %+d  |  Rations %+d  |  Diversity +%d  |  Ale +%d  |  Religion +%d  |  Fear/Good %+d  |  Crowd %+d",
        br.current, br.target, br.tax, br.rations, br.diversity, br.ale, br.religion, br.fearGood, br.overcrowding
    ), r.x, y, { fontSize = 12, color = c.text, wrapWidth = r.w })
    y = y + 36

    widgets:drawText(string.format(
        "Population: %d / %d (Commoners %d, Garrison %d, Elite %d, Idle %d)  |  Productivity: %d%%",
        popInfo.total, tonumber(ks.housing_cap), popInfo.commoners, popInfo.garrison, popInfo.elite, popInfo.idlePeasants, br.productivityPct
    ), r.x, y, { fontSize = 12, color = c.textMuted })
    y = y + 34

    local taxSlug = self.civic:getTaxLevel(fac)
    local taxIdx = Variants.TAX_REGISTRY:requireId(taxSlug)
    widgets:drawStepper("lv:tax", Layout.rect(r.x, y, 360, 32), "Tax Level:",
        string.format("%s (%+d)", taxSlug, Variants.TAX_MOOD_LEVELS[taxSlug] or 0),
        function() self.civic:setTaxLevel(fac, math.max(1, taxIdx - 1)) end,
        function() self.civic:setTaxLevel(fac, math.min(#Variants.TAX_ORDER, taxIdx + 1)) end
    )
    y = y + 42

    local tiers = Variants.RATION_TIERS
    for i = 1, #tiers do
        local tier = tiers[i]
        local rSlug = self.civic:getRationLevel(fac, tier)
        local rIdx = Variants.RATION_REGISTRY:requireId(rSlug)
        widgets:drawStepper("lv:rat:" .. tier, Layout.rect(r.x, y, 360, 30), "Rations (" .. tier .. "):",
            string.format("%s (%+d)", rSlug, Variants.RATION_MOOD_LEVELS[rSlug] or 0),
            function() self.civic:setRationLevel(fac, tier, math.max(1, rIdx - 1)) end,
            function() self.civic:setRationLevel(fac, tier, math.min(#Variants.RATION_ORDER, rIdx + 1)) end
        )
        y = y + 38
    end
end

function LedgerOverlay:drawFiefsTab(widgets, r)
    local fiefs = self.tradeLevies:getFiefSnapshots(self.faction)
    local fief = fiefs[self.selectedFiefIdx] or fiefs[1]
    if not fief then return end

    widgets:drawStepper("lv:fief", Layout.rect(r.x, r.y, 320, 30), "Fief:", fief.name,
        function() self.selectedFiefIdx = ((self.selectedFiefIdx - 2) % #fiefs) + 1 end,
        function() self.selectedFiefIdx = (self.selectedFiefIdx % #fiefs) + 1 end
    )
    widgets:drawText(string.format(
        "Specialty: %s  |  Demand: %s  |  Rep: %d  |  Price Mod: %.2fx",
        fief.specialty, table.concat(fief.demand, ", "), fief.reputation, fief.priceModifier
    ), r.x + 334, r.y + 7, { fontSize = 11, color = widgets.theme.colors.textMuted })

    local y = r.y + 42
    for i = 1, #fief.stock do
        local st = fief.stock[i]
        if y + 32 > r.y + r.h then break end
        widgets:drawText(string.format("%s — Stock: %d  (You have: %d)", st.name, st.qty, self.ledger:getVariantQty(st.variantId)),
            r.x, y + 6, { fontSize = 12, color = widgets.theme.colors.text })
        widgets:drawButton("lv:fb:" .. st.slug, Layout.rect(r.x + r.w - 190, y, 88, 28), string.format("Buy 5 (%dg)", st.buyPrice * 5), {
            fontSize = 11, useNineSlice = false,
            onClick = function()
                local ok, res = self.tradeLevies:buyFromFief(self.faction, fief.fiefIdx, st.slug, 5)
                local msg = ok and string.format("Bought 5 %s for %dg", st.name, res) or tostring(res)
                self:setStatus(msg, not ok)
                self.onNotify(msg)
            end,
        })
        widgets:drawButton("lv:fs:" .. st.slug, Layout.rect(r.x + r.w - 94, y, 90, 28), string.format("Sell 5 (+%dg)", st.sellPrice * 5), {
            fontSize = 11, useNineSlice = false,
            onClick = function()
                local ok, res = self.tradeLevies:sellToFief(self.faction, fief.fiefIdx, st.slug, 5)
                local msg = ok and string.format("Sold 5 %s for +%dg", st.name, res) or tostring(res)
                self:setStatus(msg, not ok)
                self.onNotify(msg)
            end,
        })
        y = y + 36
    end
end

function LedgerOverlay:drawLeviesTab(widgets, r)
    local levies = self.tradeLevies:getLevies(self.faction)
    local nowTick = self.getTick()
    if #levies == 0 then
        widgets:drawText("No Crown feudal levies issued yet.", r.x, r.y + 20, { fontSize = 13, color = widgets.theme.colors.textMuted })
        return
    end
    local items = {}
    local selectedLevy = nil
    for i = 1, #levies do
        local lv = levies[i]
        local reqParts = {}
        for j = 1, #lv.requirements do
            local req = lv.requirements[j]
            reqParts[#reqParts + 1] = string.format("%d %s", req.qty, req.name)
        end
        local secsLeft = math.max(0, math.floor((lv.deadlineTick - nowTick) / 30))
        items[#items + 1] = {
            key = lv.eid,
            label = string.format("Levy #%d — %s (Reward %dg)", lv.id, LEVY_STATUS_LABELS[lv.status] or "?", lv.rewardGold),
            sublabel = table.concat(reqParts, ", "),
            rightText = lv.status == TradeLevies.LEVY_STATUS.ACTIVE and string.format("%ds left", secsLeft) or "",
        }
        if lv.eid == self.selectedLevyEid then
            selectedLevy = lv
        end
    end
    if not selectedLevy then
        selectedLevy = levies[1]
        self.selectedLevyEid = selectedLevy.eid
    end

    widgets:drawScrollList("lv:list", Layout.rect(r.x, r.y, r.w, r.h - 46), items, {
        selectedKey = self.selectedLevyEid,
        rowH = 40,
        onSelect = function(item)
            self.selectedLevyEid = item.key
        end,
    })

    if selectedLevy and selectedLevy.status == TradeLevies.LEVY_STATUS.ACTIVE then
        widgets:drawButton("lv:fulfill", Layout.rect(r.x + r.w - 160, r.y + r.h - 36, 160, 32), "Fulfill Levy", {
            selected = true,
            onClick = function()
                local ok, err = self.tradeLevies:fulfillLevy(self.faction, selectedLevy.eid)
                local msg = ok and string.format("Levy #%d fulfilled (+%dg)!", selectedLevy.id, selectedLevy.rewardGold) or tostring(err)
                self:setStatus(msg, not ok)
                self.onNotify(msg)
            end,
        })
    end
end

function LedgerOverlay:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH, 0.72)
    local panelR = Layout.center(screenW, screenH, math.min(screenW - 40, 820), math.min(screenH - 60, 520))
    widgets:drawPanel(panelR, {
        id = "ledger_panel",
        title = "Kingdom Ledger & Feudal Levies",
        goldTrim = true,
        onClose = self.onClose,
    })

    local inner = Layout.inset(panelR, 20, 48, 20, 20)
    widgets:drawTabBar("ledger:tab", Layout.rect(inner.x, inner.y, 400, 28), {
        { id = "goods", label = "Goods" },
        { id = "civic", label = "Civic" },
        { id = "fiefs", label = "Fiefs" },
        { id = "levies", label = "Levies" },
    }, self.activeTab, function(id) self.activeTab = id end)

    local bodyR = Layout.rect(inner.x, inner.y + 38, inner.w, inner.h - 68)
    if self.activeTab == "goods" then
        self:drawGoodsTab(widgets, bodyR)
    elseif self.activeTab == "civic" then
        self:drawCivicTab(widgets, bodyR)
    elseif self.activeTab == "fiefs" then
        self:drawFiefsTab(widgets, bodyR)
    elseif self.activeTab == "levies" then
        self:drawLeviesTab(widgets, bodyR)
    end

    if self.statusMsg then
        widgets:drawText(self.statusMsg, inner.x, inner.y + inner.h - 22, {
            fontSize = 12,
            color = self.statusErr and widgets.theme.colors.bad or widgets.theme.colors.good,
            wrapWidth = inner.w - 110,
        })
    end

    widgets:drawButton("ledger:close", Layout.rect(inner.x + inner.w - 96, inner.y + inner.h - 28, 96, 28), "Close", {
        onClick = function() if self.onClose then self.onClose() end end,
    })
end

function LedgerOverlay:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "overlay",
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
    }
end

return LedgerOverlay
