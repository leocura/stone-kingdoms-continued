local VariantRegistry = require("objects.Economy.VariantRegistry")

local LedgerOverlay = {}
LedgerOverlay.visible = false

local ICON_PATHS_BY_CATEGORY = {
    grain = "assets/ui/market/wheatIcon.png",
    flour = "assets/ui/market/flourIcon.png",
    bread = "assets/ui/market/breadIcon.png",
    ale = "assets/ui/market/aleIcon.png",
    timber = "assets/ui/market/woodIcon.png",
    stone = "assets/ui/market/stoneIcon.png",
}

local DISPLAY_CATEGORIES = { "grain", "flour", "bread", "ale" }

local iconCache = {}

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

---Resolves the tinted/sliced overlay icon path for a variant, falling back to base market icon.
---@param variantId string
---@return string|nil
function LedgerOverlay.getIconPath(variantId)
    local def = VariantRegistry.getVariant(variantId)
    if not def then
        return nil
    end
    local slicedPath = "assets/ui/ledger/" .. variantId .. "_icon.png"
    if love and love.filesystem and love.filesystem.getInfo and love.filesystem.getInfo(slicedPath) then
        return slicedPath
    end
    return ICON_PATHS_BY_CATEGORY[def.category]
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

function LedgerOverlay.draw()
    if _G.testMode or not LedgerOverlay.visible or not love or not love.graphics then
        return
    end
    local ledger = _G.LedgerController
    if not ledger then
        return
    end
    local rows = LedgerOverlay.buildSnapshot(ledger)
    local panelW = 280
    local rowH = 24
    local headerH = 34
    local footerH = 26
    local panelH = headerH + (#rows * rowH) + footerH + 12
    local x = 16
    local y = 90

    love.graphics.push("all")
    love.graphics.setColor(0.11, 0.09, 0.07, 0.88)
    love.graphics.rectangle("fill", x, y, panelW, panelH, 6, 6)
    love.graphics.setColor(0.72, 0.58, 0.34, 0.95)
    love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line", x, y, panelW, panelH, 6, 6)

    love.graphics.setColor(0.98, 0.93, 0.78, 1)
    love.graphics.print("Economic Ledger (L)", x + 12, y + 10)

    local cy = y + headerH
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
        love.graphics.printf(tostring(row.quantity), x + 190, cy + 4, 76, "right")
        cy = cy + rowH
    end

    local prodMult = 1.0
    if _G.PopularityController and _G.PopularityController.getProductivityMultiplier then
        prodMult = _G.PopularityController:getProductivityMultiplier()
    end
    love.graphics.setColor(0.85, 0.88, 0.72, 1)
    love.graphics.print(string.format("Productivity: x%.2f", prodMult), x + 12, cy + 6)
    love.graphics.pop()
end

return LedgerOverlay
