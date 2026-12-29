-- Declarative ActionBar economy & civic panels registered via ActionBar:registerPanel(mode, spec):
-- stockpile, granary, armoury, keep, market (incl. Fief Trade), house, inn, religion.
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local Variants = require("src.data.variants")
local TradeLevies = require("src.sim.trade_levies")

local EconomyPanels = {}

EconomyPanels.GOOD_ICONS = {
    wood         = "assets/ui/goods/woodIcon.png",
    stone        = "assets/ui/goods/stoneIcon.png",
    wheat        = "assets/ui/goods/wheatIcon.png",
    iron         = "assets/ui/goods/ironIcon.png",
    flour        = "assets/ui/goods/flourIcon.png",
    hop          = "assets/ui/goods/hopIcon.png",
    tar          = "assets/ui/goods/tarIcon.png",
    ale          = "assets/ui/goods/aleIcon.png",
    apples       = "assets/ui/goods/appleIcon.png",
    bread        = "assets/ui/goods/breadIcon.png",
    cheese       = "assets/ui/goods/cheeseIcon.png",
    meat         = "assets/ui/goods/meatIcon.png",
    bow          = "assets/ui/goods/bowIcon.png",
    crossbow     = "assets/ui/goods/crossbowIcon.png",
    spear        = "assets/ui/goods/spearIcon.png",
    pike         = "assets/ui/goods/pikeIcon.png",
    mace         = "assets/ui/goods/maceIcon.png",
    sword        = "assets/ui/goods/swordIcon.png",
    leatherArmor = "assets/ui/goods/leatherIcon.png",
    shield       = "assets/ui/goods/armorIcon.png",
}

local GOOD_LABELS = {
    wood = "Wood", stone = "Stone", wheat = "Wheat", iron = "Iron",
    flour = "Flour", hop = "Hops", tar = "Pitch", ale = "Ale",
    apples = "Apples", bread = "Bread", cheese = "Cheese", meat = "Meat",
    bow = "Bow", crossbow = "Xbow", spear = "Spear", pike = "Pike",
    mace = "Mace", sword = "Sword", leatherArmor = "L.Armor", shield = "Armor",
}

local TAX_LABELS = {
    GenerousBribe = "Gen. Bribe", LargeBribe = "Lrg. Bribe", SmallBribe = "Sm. Bribe",
    NoTaxes = "No Tax", LowTaxes = "Low Tax", AverageTaxes = "Avg. Tax",
    HighTaxes = "High Tax", MeanTaxes = "Mean Tax", ExtortionateTaxes = "Extort.",
    DownrightCruelTaxes = "Cruel Tax",
}

local RATION_LABELS = {
    NoRations = "None", SmallRations = "Half", NormalRations = "Normal",
    ExtraRations = "Extra", LargeRations = "Double",
}

EconomyPanels.MODE_BY_PREFAB = {
    Stockpile    = "stockpile",
    Granary      = "granary",
    Armoury      = "armoury",
    SaxonHall    = "keep",
    WoodenKeep   = "keep",
    Keep         = "keep",
    Fortress     = "keep",
    Stronghold   = "keep",
    Market       = "market",
    House        = "house",
    Flat         = "house",
    Residence    = "house",
    BigResidence = "house",
    Inn          = "inn",
    Chapel       = "religion",
    Church       = "religion",
    Cathedral    = "religion",
}

local function drawGoodsRow(widgets, r, idPrefix, list, ledger, onClickGood)
    local count = #list
    if count == 0 then return end
    local gap = 6
    local cellW = math.floor((r.w - gap * (count - 1)) / count)
    local iconSz = math.min(34, cellW - 8, r.h - 24)
    local c = widgets.theme.colors
    for i = 1, count do
        local slug = list[i]
        local cx = r.x + (i - 1) * (cellW + gap)
        local qty = ledger:getPhysicalQty(slug)
        local cap = ledger:getPhysicalCapacity(slug)
        local tip = string.format("%s: %d / %d", GOOD_LABELS[slug] or slug, qty, cap)
        local ix = cx + math.floor((cellW - iconSz) * 0.5)
        widgets:drawImageButton(idPrefix .. ":" .. slug, Layout.rect(ix, r.y, iconSz, iconSz), EconomyPanels.GOOD_ICONS[slug], {
            fallbackLabel = (GOOD_LABELS[slug] or slug):sub(1, 3),
            tooltip = tip,
            onClick = onClickGood and function() onClickGood(slug) end or nil,
        })
        widgets:drawText(string.format("%d/%d", qty, cap), cx, r.y + iconSz + 2, {
            fontSize = 10,
            color = qty > 0 and c.text or c.textMuted,
            wrapWidth = cellW,
            align = "center",
        })
        widgets:drawText(GOOD_LABELS[slug] or slug, cx, r.y + iconSz + 15, {
            fontSize = 10,
            color = c.textMuted,
            wrapWidth = cellW,
            align = "center",
        })
    end
end

---Registers all 8 Phase 5 economy/civic panels on ActionBar.
---@param actionBar table
---@param deps table { ledger, storage, civic, tradeLevies, faction?, onOpenLedger?, onNotify? }
function EconomyPanels.registerAll(actionBar, deps)
    local ledger = deps.ledger
    local civic = deps.civic
    local tradeLevies = deps.tradeLevies
    local fac = deps.faction or 1
    local onOpenLedger = deps.onOpenLedger
    local onNotify = deps.onNotify or function() end

    local marketState = { tab = "materials", tradeQty = 5, fiefIdx = 1 }

    local function drawHeader(widgets, bodyRect, title, rightBtnLabel, rightBtnFn)
        local c = widgets.theme.colors
        widgets:drawText(title, bodyRect.x, bodyRect.y, { fontKind = "bold", fontSize = 14, color = c.textGold })
        local rx = bodyRect.x + bodyRect.w
        widgets:drawButton("eco:ledger", Layout.rect(rx - 78, bodyRect.y - 2, 78, 22), "Ledger", {
            fontSize = 11, useNineSlice = false,
            onClick = function() if onOpenLedger then onOpenLedger() end end,
        })
        if rightBtnLabel and rightBtnFn then
            widgets:drawButton("eco:extra", Layout.rect(rx - 154, bodyRect.y - 2, 70, 22), rightBtnLabel, {
                fontSize = 11, useNineSlice = false, onClick = rightBtnFn,
            })
        end
    end

    actionBar:registerPanel("stockpile", {
        id = "stockpile",
        title = "Stockpile",
        draw = function(_bar, widgets, r)
            local pads = ledger:getPadCount("stockpile")
            drawHeader(widgets, r, string.format("Stockpile (%d pads) — %d goods", pads, ledger:getResourceTotal()))
            drawGoodsRow(widgets, Layout.rect(r.x, r.y + 28, r.w, r.h - 28), "sp", Variants.RESOURCES, ledger)
        end,
    })

    actionBar:registerPanel("granary", {
        id = "granary",
        title = "Granary",
        draw = function(_bar, widgets, r)
            local pads = ledger:getPadCount("granary")
            drawHeader(widgets, r, string.format("Granary (%d) — %d food (div +%d)",
                pads, ledger:getFoodTotal(), Variants.FOOD_DIVERSITY_BONUS[ledger:getFoodDiversityCount() + 1] or 0))
            local leftW = math.floor(r.w * 0.56)
            drawGoodsRow(widgets, Layout.rect(r.x, r.y + 28, leftW, r.h - 28), "gr", Variants.FOODS, ledger)

            local ctrlX = r.x + leftW + 12
            local ctrlW = r.w - leftW - 12
            local curRation = civic:getRationLevel(fac, "commoners")
            widgets:drawText("Rations (all tiers):", ctrlX, r.y + 28, { fontSize = 11, color = widgets.theme.colors.textMuted })
            local bw = math.max(38, math.floor((ctrlW - 16) / #Variants.RATION_ORDER))
            for i = 1, #Variants.RATION_ORDER do
                local slug = Variants.RATION_ORDER[i]
                widgets:drawButton("gr:rat:" .. slug, Layout.rect(ctrlX + (i - 1) * (bw + 4), r.y + 46, bw, 28), RATION_LABELS[slug] or slug, {
                    selected = curRation == slug,
                    fontSize = 10,
                    useNineSlice = false,
                    tooltip = string.format("%s (Mood %+d)", slug, Variants.RATION_MOOD_LEVELS[slug] or 0),
                    onClick = function()
                        civic:setRationLevel(fac, "all", slug)
                        onNotify("Rations set to " .. (RATION_LABELS[slug] or slug))
                    end,
                })
            end
        end,
    })

    actionBar:registerPanel("armoury", {
        id = "armoury",
        title = "Armoury",
        draw = function(_bar, widgets, r)
            local pads = ledger:getPadCount("armoury")
            drawHeader(widgets, r, string.format("Armoury (%d pads) — %d weapons", pads, ledger:getWeaponTotal()))
            drawGoodsRow(widgets, Layout.rect(r.x, r.y + 28, r.w, r.h - 28), "ar", Variants.WEAPONS, ledger)
        end,
    })

    actionBar:registerPanel("keep", {
        id = "keep",
        title = "Keep & Taxes",
        draw = function(_bar, widgets, r)
            local ks = civic:getState(fac)
            local br = civic:getPopularityBreakdown(fac)
            drawHeader(widgets, r, string.format("Keep — Tax & Popularity (Favor %d)", tonumber(ks.royal_favor)))
            local taxSlug = civic:getTaxLevel(fac)
            local taxIdx = Variants.TAX_REGISTRY:requireId(taxSlug)
            local taxMood = Variants.TAX_MOOD_LEVELS[taxSlug] or 0
            local c = widgets.theme.colors
            widgets:drawStepper("kp:tax", Layout.rect(r.x, r.y + 28, 250, 30), "Tax:",
                string.format("%s (%+d)", TAX_LABELS[taxSlug] or taxSlug, taxMood),
                function()
                    local nextIdx = math.max(1, taxIdx - 1)
                    civic:setTaxLevel(fac, nextIdx)
                end,
                function()
                    local nextIdx = math.min(#Variants.TAX_ORDER, taxIdx + 1)
                    civic:setTaxLevel(fac, nextIdx)
                end
            )
            widgets:drawText(string.format(
                "Pop %.0f -> %.0f  |  Tax %+d  Rat %+d  Div +%d  Ale +%d  Rel +%d  Fear %+d  Prod %d%%",
                br.current, br.target, br.tax, br.rations, br.diversity, br.ale, br.religion, br.fearGood, br.productivityPct
            ), r.x, r.y + 68, { fontSize = 11, color = c.text, wrapWidth = r.w })
        end,
    })

    actionBar:registerPanel("market", {
        id = "market",
        title = "Market & Fiefs",
        draw = function(_bar, widgets, r)
            local tabW = math.min(280, r.w - 160)
            widgets:drawTabBar("mk:tab", Layout.rect(r.x, r.y - 2, tabW, 22), {
                { id = "materials", label = "Goods" },
                { id = "food", label = "Food" },
                { id = "weapons", label = "Arms" },
                { id = "fiefs", label = "Fiefs" },
            }, marketState.tab, function(id) marketState.tab = id end)

            local qtyX = r.x + tabW + 8
            widgets:drawButton("mk:qty", Layout.rect(qtyX, r.y - 2, 56, 22), "x" .. marketState.tradeQty, {
                fontSize = 11, useNineSlice = false,
                tooltip = "Toggle trade batch size (1 / 5 / 10)",
                onClick = function()
                    marketState.tradeQty = (marketState.tradeQty == 1 and 5) or (marketState.tradeQty == 5 and 10) or 1
                end,
            })
            widgets:drawButton("mk:ledger", Layout.rect(r.x + r.w - 72, r.y - 2, 72, 22), "Ledger", {
                fontSize = 11, useNineSlice = false,
                onClick = function() if onOpenLedger then onOpenLedger() end end,
            })

            if marketState.tab == "fiefs" then
                local fiefs = tradeLevies:getFiefSnapshots(fac)
                local fief = fiefs[marketState.fiefIdx] or fiefs[1]
                if fief then
                    widgets:drawStepper("mk:fief", Layout.rect(r.x, r.y + 26, 220, 26), "Fief:", fief.name,
                        function() marketState.fiefIdx = ((marketState.fiefIdx - 2) % #fiefs) + 1 end,
                        function() marketState.fiefIdx = (marketState.fiefIdx % #fiefs) + 1 end)
                    local sx = r.x + 230
                    local maxItems = math.min(4, #fief.stock)
                    for i = 1, maxItems do
                        local st = fief.stock[i]
                        local bx = sx + (i - 1) * 96
                        widgets:drawText(string.format("%s (%d)", st.name:sub(1, 9), st.qty), bx, r.y + 26, { fontSize = 10, color = widgets.theme.colors.text })
                        widgets:drawButton("mk:fb:" .. st.slug, Layout.rect(bx, r.y + 42, 44, 24), "B" .. st.buyPrice, {
                            fontSize = 10, useNineSlice = false,
                            onClick = function()
                                local ok, res = tradeLevies:buyFromFief(fac, fief.fiefIdx, st.slug, marketState.tradeQty)
                                onNotify(ok and string.format("Bought %d %s (%dg)", marketState.tradeQty, st.name, res) or tostring(res))
                            end,
                        })
                        widgets:drawButton("mk:fs:" .. st.slug, Layout.rect(bx + 47, r.y + 42, 44, 24), "S" .. st.sellPrice, {
                            fontSize = 10, useNineSlice = false,
                            onClick = function()
                                local ok, res = tradeLevies:sellToFief(fac, fief.fiefIdx, st.slug, marketState.tradeQty)
                                onNotify(ok and string.format("Sold %d %s (+%dg)", marketState.tradeQty, st.name, res) or tostring(res))
                            end,
                        })
                    end
                end
                return
            end

            local list = marketState.tab == "food" and Variants.FOODS
                or (marketState.tab == "weapons" and Variants.WEAPONS or Variants.RESOURCES)
            local gap = 4
            local colW = math.floor((r.w - gap * (#list - 1)) / #list)
            for i = 1, #list do
                local slug = list[i]
                local bx = r.x + (i - 1) * (colW + gap)
                local bp = TradeLevies.getMarketBuyPrice(slug)
                local sp = TradeLevies.getMarketSellPrice(slug)
                local qty = ledger:getPhysicalQty(slug)
                widgets:drawText(string.format("%s:%d", (GOOD_LABELS[slug] or slug):sub(1, 5), qty), bx, r.y + 26, {
                    fontSize = 10, color = widgets.theme.colors.text, wrapWidth = colW, align = "center",
                })
                widgets:drawButton("mk:b:" .. slug, Layout.rect(bx, r.y + 42, colW, 24), "Buy " .. bp, {
                    fontSize = 10, useNineSlice = false,
                    tooltip = string.format("Buy %d %s for %dg", marketState.tradeQty, slug, bp * marketState.tradeQty),
                    onClick = function()
                        local ok, res = tradeLevies:buyFromMarket(fac, slug, marketState.tradeQty)
                        onNotify(ok and string.format("Bought %d %s (%dg)", marketState.tradeQty, slug, res) or tostring(res))
                    end,
                })
                widgets:drawButton("mk:s:" .. slug, Layout.rect(bx, r.y + 69, colW, 24), "Sell " .. sp, {
                    fontSize = 10, useNineSlice = false,
                    tooltip = string.format("Sell %d %s for %dg", marketState.tradeQty, slug, sp * marketState.tradeQty),
                    onClick = function()
                        local ok, res = tradeLevies:sellToMarket(fac, slug, marketState.tradeQty)
                        onNotify(ok and string.format("Sold %d %s (+%dg)", marketState.tradeQty, slug, res) or tostring(res))
                    end,
                })
            end
        end,
    })

    actionBar:registerPanel("house", {
        id = "house",
        title = "Housing",
        draw = function(_bar, widgets, r)
            local popInfo = civic:getPopulationBreakdown(fac)
            local stInfo = civic:scanStructures(fac)
            local ks = civic:getState(fac)
            drawHeader(widgets, r, "Housing & Population")
            local c = widgets.theme.colors
            widgets:drawText(string.format("Population: %d / %d  (Idle peasants: %d)", popInfo.total, stInfo.housingCap, popInfo.idlePeasants),
                r.x, r.y + 30, { fontSize = 13, color = c.text })
            widgets:drawText(string.format("Overcrowding mood: %+d   |   House +4, Flat +8, Residence +12, Big +16", ks.overcrowding_mood),
                r.x, r.y + 56, { fontSize = 11, color = ks.overcrowding_mood < 0 and c.bad or c.textMuted })
        end,
    })

    actionBar:registerPanel("inn", {
        id = "inn",
        title = "Inn & Ale",
        draw = function(_bar, widgets, r)
            local ks = civic:getState(fac)
            local stInfo = civic:scanStructures(fac)
            local aleQty = ledger:getPhysicalQty("ale")
            drawHeader(widgets, r, "Inn & Ale Service")
            local c = widgets.theme.colors
            widgets:drawText(string.format("Active Inns: %d  |  Ale Stock: %d  |  Coverage: %d%%  |  Mood Bonus: +%d",
                stInfo.innCount, aleQty, ks.ale_coverage_pct, ks.ale_mood),
                r.x, r.y + 34, { fontSize = 13, color = c.text })
            widgets:drawText("Each Inn serves up to 30 peasants using 1 Ale per cycle (most perishable first).",
                r.x, r.y + 62, { fontSize = 11, color = c.textMuted })
        end,
    })

    actionBar:registerPanel("religion", {
        id = "religion",
        title = "Religion",
        draw = function(_bar, widgets, r)
            local ks = civic:getState(fac)
            local stInfo = civic:scanStructures(fac)
            drawHeader(widgets, r, "Faith & Blessings")
            local c = widgets.theme.colors
            widgets:drawText(string.format("Chapels: %d  |  Churches: %d  |  Cathedrals: %d",
                stInfo.chapelCount, stInfo.churchCount, stInfo.cathedralCount),
                r.x, r.y + 32, { fontSize = 13, color = c.text })
            widgets:drawText(string.format("Congregation Blessed: %d%%  |  Religion Popularity Bonus: +%d",
                ks.blessed_pct, ks.religion_mood),
                r.x, r.y + 58, { fontSize = 12, color = ks.religion_mood > 0 and c.good or c.textMuted })
        end,
    })
end

return EconomyPanels
