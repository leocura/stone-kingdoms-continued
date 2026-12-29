-- Data-driven diegetic ActionBar with declarative registerPanel(mode, spec) registry,
-- dynamic category groups populated from src/data/prefabs.lua, Scribe portrait,
-- popularity/gold/population counters, speed controls, and timed warning toast banner.
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local Prefabs = require("src.data.prefabs")
local Variants = require("src.data.variants")

local ActionBar = {}
ActionBar.__index = ActionBar

ActionBar.BAR_HEIGHT = 128

ActionBar.CATEGORY_GROUPS = {
    {
        id = "castle",
        label = "Castle",
        icon = "assets/ui/castle_ab.png",
        hotkey = "B",
        categories = { "castle_stone", "castle_wood", "defenses" },
        subLabels = { castle_stone = "Stone", castle_wood = "Wood", defenses = "Defenses" },
    },
    {
        id = "industry",
        label = "Industry",
        icon = "assets/ui/hammer_ab.png",
        hotkey = "I",
        categories = { "resource" },
        subLabels = { resource = "Resources" },
    },
    {
        id = "farms",
        label = "Farms",
        icon = "assets/ui/apple_ab.png",
        hotkey = "F",
        categories = { "farm", "food" },
        subLabels = { farm = "Farms", food = "Food" },
    },
    {
        id = "town",
        label = "Town",
        icon = "assets/ui/house_ab.png",
        hotkey = "T",
        categories = { "housing", "civic", "positive", "fear" },
        subLabels = { housing = "Housing", civic = "Civic", positive = "Good", fear = "Fear" },
    },
    {
        id = "military",
        label = "Military",
        icon = "assets/ui/shield_ab.png",
        hotkey = "M",
        categories = { "weapon", "military" },
        subLabels = { weapon = "Weapons", military = "Military" },
    },
    {
        id = "keep",
        label = "Keep",
        icon = "assets/ui/keep_ab.png",
        categories = { "keep" },
        subLabels = { keep = "Keep" },
    },
}

ActionBar.PREFAB_ICONS = {
    Apothecary           = "assets/ui/apothecary_ab.png",
    Armorer              = "assets/ui/armorer_ab.png",
    Armoury              = "assets/ui/armoury_ab.png",
    Bakery               = "assets/ui/bakery_ab.png",
    Barracks             = "assets/ui/barracks_ab.png",
    BigResidence         = "assets/ui/bigresidence_ab.png",
    Blacksmith           = "assets/ui/blacksmith_ab.png",
    BoilingOilPot        = "assets/ui/defenses/boiling_oil_ab.png",
    Brewery              = "assets/ui/brewery_ab.png",
    Cathedral            = "assets/ui/cathedral_ab.png",
    Chapel               = "assets/ui/chapel_ab.png",
    ChoppingBlock        = "assets/ui/decor/chopping_block_ab.png",
    Church               = "assets/ui/church_ab.png",
    Crenellation         = "assets/ui/fortifications/stone/stone_battlements_ab.png",
    DairyFarm            = "assets/ui/cheese_farm_ab.png",
    DefenseTower         = "assets/ui/fortifications/stone/defense_tower_ab.png",
    DrawbridgeEast       = "assets/ui/defenses/drawbridge_east_ab.png",
    DrawbridgeSouth      = "assets/ui/defenses/drawbridge_south_ab.png",
    DuckingStool         = "assets/ui/decor/ducking_stool_ab.png",
    Dungeon              = "assets/ui/decor/dungeon_ab.png",
    EngineersGuild       = "assets/ui/engineersGuild_ab.png",
    Flat                 = "assets/ui/flat_ab.png",
    Fletcher             = "assets/ui/fletcher_ab.png",
    Fortress             = "assets/ui/fortress_ab.png",
    Gallows              = "assets/ui/gallows_ab.png",
    Gibbet               = "assets/ui/gibbet_ab.png",
    Granary              = "assets/ui/granary_ab.png",
    Graveyard            = "assets/ui/decor/graveyard_ab.png",
    HeadOnStick          = "assets/ui/decor/head_on_stick_ab.png",
    HopsFarm             = "assets/ui/hops_ab.png",
    House                = "assets/ui/house_ab.png",
    HunterHut            = "assets/ui/hunter_ab.png",
    Inn                  = "assets/ui/inn_ab.png",
    Keep                 = "assets/ui/keep_ab.png",
    KillingPits          = "assets/ui/defenses/killing_pits_ab.png",
    LargeGarden          = "assets/ui/large_garden_ab.png",
    LargePond            = "assets/ui/large_pond_ab.png",
    Market               = "assets/ui/market_ab.png",
    Maypole              = "assets/ui/maypole_ab.png",
    MediumGarden         = "assets/ui/medium_garden_ab.png",
    Mine                 = "assets/ui/iron_mine_ab.png",
    Moat                 = "assets/ui/defenses/moat_ab.png",
    Orchard              = "assets/ui/apple_farm_ab.png",
    OxTether             = "assets/ui/ox_ab.png",
    PerimeterTower       = "assets/ui/fortifications/stone/perimeter_tower_ab.png",
    PitchDitch           = "assets/ui/defenses/pitch_ditch_ab.png",
    PitchRig             = "assets/ui/pitch_rig_ab.png",
    Poleturner           = "assets/ui/poleturner_ab.png",
    Quarry               = "assets/ui/quarry_ab.png",
    Rack                 = "assets/ui/decor/rack_ab.png",
    Residence            = "assets/ui/residence_ab.png",
    RoundTower           = "assets/ui/fortifications/stone/round_tower_ab.png",
    SaxonHall            = "assets/ui/wooden_castle_ab.png",
    Shrine               = "assets/ui/decor/shrine_ab.png",
    SmallGarden          = "assets/ui/small_garden_ab.png",
    SmallPond            = "assets/ui/small_pond_ab.png",
    SquareTower          = "assets/ui/fortifications/stone/square_tower_ab.png",
    Stable               = "assets/ui/stable_ab.png",
    Stake                = "assets/ui/decor/stake_ab.png",
    Statue               = "assets/ui/decor/statue_ab.png",
    StatueNordic         = "assets/ui/decor/statue_nordic_ab.png",
    Stockpile            = "assets/ui/stockpile_ab.png",
    Stocks               = "assets/ui/decor/stocks_ab.png",
    StoneBarracks        = "assets/ui/stoneBarracks_ab.png",
    StoneGateEast        = "assets/ui/fortifications/stone/stone_gate_east_ab.png",
    StoneGateEastBig     = "assets/ui/fortifications/stone/stone_gate_big_east_ab.png",
    StoneGateSouth       = "assets/ui/fortifications/stone/stone_gate_south_ab.png",
    StoneGateSouthBig    = "assets/ui/fortifications/stone/stone_gate_big_south_ab.png",
    StoneStairs          = "assets/ui/fortifications/stone/stone_stairs_ab.png",
    StoneWall            = "assets/ui/fortifications/stone/stone_wall_ab.png",
    StretchingRack       = "assets/ui/decor/stretching_rack_ab.png",
    TannerWorkshop       = "assets/ui/tanner_ab.png",
    TunnelersGuild       = "assets/ui/tunnelersGuild_ab.png",
    WalkableWoodenWall   = "assets/ui/fortifications/wooden/wooden_wall_walkable_ab.png",
    Well                 = "assets/ui/decor/well_ab.png",
    WheatFarm            = "assets/ui/wheat_farm_ab.png",
    Windmill             = "assets/ui/windmill_ab.png",
    WoodcutterHut        = "assets/ui/woodcutter_hut_ab.png",
    WoodenDefenseTower   = "assets/ui/fortifications/wooden/wooden_defense_tower.png",
    WoodenGateEast       = "assets/ui/fortifications/wooden/wooden_gate_east.png",
    WoodenGateEastBig    = "assets/ui/fortifications/wooden/wooden_gate_east_big.png",
    WoodenGateSouth      = "assets/ui/fortifications/wooden/wooden_gate_south.png",
    WoodenGateSouthBig   = "assets/ui/fortifications/wooden/wooden_gate_south_big.png",
    WoodenKeep           = "assets/ui/wooden_keep_ab.png",
    WoodenPerimeterTower = "assets/ui/fortifications/wooden/wooden_perimeter_tower.png",
    WoodenStairs         = "assets/ui/fortifications/wooden/wooden_stairs_ab.png",
    WoodenTower          = "assets/ui/fortifications/wooden/wooden_tower.png",
    WoodenWall           = "assets/ui/fortifications/wooden/wooden_wall_ab.png",
}

local function formatCost(cost)
    if not cost then return "Free" end
    local keys = {}
    for k, qty in pairs(cost) do
        if qty and qty > 0 then
            keys[#keys + 1] = k
        end
    end
    if #keys == 0 then
        return "Free"
    end
    table.sort(keys)
    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        local def = Variants.getBySlug(Variants.PHYSICAL_TO_DEFAULT_VARIANT[k] or k)
        local label = def and def.name or (k:sub(1, 1):upper() .. k:sub(2))
        parts[#parts + 1] = string.format("%d %s", cost[k], label)
    end
    return table.concat(parts, ", ")
end

local function humanizeSlug(slug)
    local s = slug:gsub("(%l)(%u)", "%1 %2")
    return s
end

local function buildPrefabsByCategory()
    local byCat = {}
    for i = 1, #Prefabs.ORDER do
        local slug = Prefabs.ORDER[i]
        local def = Prefabs.DEFS[slug]
        if def and def.buildable then
            local list = byCat[def.category]
            if not list then
                list = {}
                byCat[def.category] = list
            end
            list[#list + 1] = def
        end
    end
    return byCat
end

local function scribePathForPopularity(pop)
    local clamped = math.max(0, math.min(100, math.floor((pop or 50) / 10 + 0.5) * 10))
    return string.format("assets/ui/scribe/scribe_%d.png", clamped)
end

---@param opts? table { callbacks, onSelectBuild, onSelectDemolish, onPauseMenu, onSetSpeed, onTogglePause, getStats }
---@return table
function ActionBar.new(opts)
    local options = opts or {}
    local self = setmetatable({
        id = "action_bar",
        mode = "build",
        activeGroupId = "castle",
        activeSubCategory = "castle_stone",
        selectedPrefab = nil,
        demolishActive = false,
        panels = {},
        panelOrder = {},
        prefabsByCategory = buildPrefabsByCategory(),
        onSelectBuild = options.onSelectBuild,
        onSelectDemolish = options.onSelectDemolish,
        onPauseMenu = options.onPauseMenu,
        onSetSpeed = options.onSetSpeed,
        onTogglePause = options.onTogglePause,
        getStats = options.getStats,
        warningText = nil,
        warningTimer = 0,
        barRect = Layout.rect(0, 0, 0, 0),
        panelRect = Layout.rect(0, 0, 0, 0),
        _pageOffset = 0,
    }, ActionBar)

    -- Register built-in declarative construction panel
    self:registerPanel("build", {
        id = "build",
        title = "Construction",
        draw = function(bar, widgets, bodyRect, _ctx)
            bar:drawBuildCategoryItems(widgets, bodyRect)
        end,
    })

    return self
end

---Registers or replaces a declarative panel descriptor on the ActionBar.
---@param mode string
---@param spec table { id?, title, draw = function(actionBar, widgets, bodyRect, ctx), onEnter?, onExit? }
function ActionBar:registerPanel(mode, spec)
    if type(mode) ~= "string" or mode == "" then
        error("ActionBar:registerPanel requires a non-empty mode string", 2)
    end
    if type(spec) ~= "table" or type(spec.draw) ~= "function" then
        error("ActionBar:registerPanel requires a spec table with a draw(actionBar, widgets, rect, ctx) function", 2)
    end
    if not self.panels[mode] then
        self.panelOrder[#self.panelOrder + 1] = mode
    end
    self.panels[mode] = spec
end

function ActionBar:hasPanel(mode)
    return self.panels[mode] ~= nil
end

function ActionBar:getRegisteredModes()
    local copy = {}
    for i = 1, #self.panelOrder do
        copy[i] = self.panelOrder[i]
    end
    return copy
end

function ActionBar:setMode(mode, ctx)
    if not self.panels[mode] then
        return false
    end
    local prev = self.panels[self.mode]
    if prev and prev.onExit and self.mode ~= mode then
        prev.onExit(self, ctx)
    end
    self.mode = mode
    local nxt = self.panels[mode]
    if nxt and nxt.onEnter then
        nxt.onEnter(self, ctx)
    end
    return true
end

function ActionBar:getGroup(groupId)
    for i = 1, #ActionBar.CATEGORY_GROUPS do
        if ActionBar.CATEGORY_GROUPS[i].id == groupId then
            return ActionBar.CATEGORY_GROUPS[i]
        end
    end
    return ActionBar.CATEGORY_GROUPS[1]
end

function ActionBar:selectGroup(groupId)
    local group = self:getGroup(groupId)
    if not group then return false end
    self.mode = "build"
    self.activeGroupId = group.id
    self.activeSubCategory = group.categories[1]
    self._pageOffset = 0
    return true
end

function ActionBar:selectSubCategory(catId)
    self.activeSubCategory = catId
    self._pageOffset = 0
end

function ActionBar:getVisiblePrefabs()
    return self.prefabsByCategory[self.activeSubCategory] or {}
end

function ActionBar:setActiveToolState(prefabSlug, demolishActive)
    self.selectedPrefab = prefabSlug
    self.demolishActive = demolishActive == true
end

function ActionBar:showWarning(text, duration)
    self.warningText = text
    self.warningTimer = duration or 3.0
end

function ActionBar:update(dt)
    if self.warningTimer > 0 then
        self.warningTimer = math.max(0, self.warningTimer - (dt or 0))
        if self.warningTimer == 0 then
            self.warningText = nil
        end
    end
end

function ActionBar:isPointInside(x, y)
    return Layout.contains(self.barRect, x, y)
        or (self.panelRect.w > 0 and Layout.contains(self.panelRect, x, y))
end

function ActionBar:drawBuildCategoryItems(widgets, bodyRect)
    local group = self:getGroup(self.activeGroupId)
    local y = bodyRect.y
    if group and #group.categories > 1 then
        local subH = 22
        local tabs = {}
        for i = 1, #group.categories do
            local cat = group.categories[i]
            tabs[i] = { id = cat, label = (group.subLabels and group.subLabels[cat]) or cat }
        end
        local tabW = math.min(bodyRect.w, #tabs * 92)
        widgets:drawTabBar("ab:sub", Layout.rect(bodyRect.x, y, tabW, subH), tabs, self.activeSubCategory, function(catId)
            self:selectSubCategory(catId)
        end)
        y = y + subH + 5
    end

    local items = self:getVisiblePrefabs()
    local rowH = math.max(40, bodyRect.y + bodyRect.h - y)
    local slotSize = math.min(54, rowH)
    local gap = 5
    local navW = 24
    local availW = bodyRect.w - (navW * 2 + 8)
    local perPage = math.max(1, math.floor((availW + gap) / (slotSize + gap)))
    local maxOffset = math.max(0, #items - perPage)
    if self._pageOffset > maxOffset then
        self._pageOffset = maxOffset
    end

    local startX = bodyRect.x
    if #items > perPage then
        widgets:drawButton("ab:page_prev", Layout.rect(startX, y + math.floor((slotSize - 32) * 0.5), navW, 32), "<", {
            disabled = self._pageOffset <= 0,
            fontSize = 12,
            onClick = function()
                self._pageOffset = math.max(0, self._pageOffset - 1)
            end,
        })
        startX = startX + navW + 4
    end

    local drawCount = math.min(perPage, #items - self._pageOffset)
    for i = 1, drawCount do
        local def = items[self._pageOffset + i]
        local r = Layout.rect(startX + (i - 1) * (slotSize + gap), y, slotSize, slotSize)
        local iconPath = ActionBar.PREFAB_ICONS[def.slug]
        local label = humanizeSlug(def.slug)
        local short = label:sub(1, 6)
        local tip = string.format("%s (%dx%d)\nCost: %s", label, def.w, def.h, formatCost(def.cost))
        if def.linearDraggable then
            tip = tip .. "\nDrag to build a line"
        end
        if def.placement and def.placement.requireBuilding then
            tip = tip .. "\nRequires: " .. humanizeSlug(def.placement.requireBuilding)
        end
        widgets:drawImageButton("ab:prefab:" .. def.slug, r, iconPath, {
            selected = self.selectedPrefab == def.slug,
            fallbackLabel = short,
            tooltip = tip,
            badge = def.linearDraggable and "≡" or nil,
            onClick = function()
                if self.onSelectBuild then
                    self.onSelectBuild(def.slug)
                end
            end,
        })
    end

    if #items > perPage then
        widgets:drawButton("ab:page_next", Layout.rect(bodyRect.x + bodyRect.w - navW, y + math.floor((slotSize - 32) * 0.5), navW, 32), ">", {
            disabled = self._pageOffset >= maxOffset,
            fontSize = 12,
            onClick = function()
                self._pageOffset = math.min(maxOffset, self._pageOffset + 1)
            end,
        })
    end
end

function ActionBar:draw(widgets, screenW, screenH, ctx)
    local barW = math.min(screenW - 12, 1180)
    local barH = ActionBar.BAR_HEIGHT
    local barX = math.floor((screenW - barW) * 0.5)
    local barY = screenH - barH - 6
    self.barRect = Layout.rect(barX, barY, barW, barH)

    -- Warning toast banner directly above the ActionBar
    if self.warningText and self.warningTimer > 0 then
        local toastW = math.min(barW - 40, 520)
        local toastR = Layout.rect(math.floor((screenW - toastW) * 0.5), barY - 38, toastW, 30)
        widgets:drawPanel(toastR, {
            id = "ab:warning",
            bg = { 0.28, 0.11, 0.09, 0.94 },
            blockClicks = false,
            goldTrim = true,
        })
        widgets:drawText(self.warningText, toastR.x + 8, toastR.y + 7, {
            fontSize = 12,
            color = widgets.theme.colors.warn,
            wrapWidth = toastR.w - 16,
            align = "center",
        })
    end

    widgets:drawPanel(self.barRect, {
        id = "ab:root",
        goldTrim = true,
        bg = { 0.14, 0.12, 0.10, 0.95 },
    })

    local inner = Layout.inset(self.barRect, 10, 8, 10, 8)
    local stats = self.getStats and self.getStats() or {
        popularity = 50,
        gold = 0,
        population = 0,
        maxPopulation = 0,
        speed = 1,
        paused = false,
    }

    -- Left column: build category icons + demolish + back
    local leftW = 248
    local catArea = Layout.rect(inner.x, inner.y, leftW, 56)
    local groups = ActionBar.CATEGORY_GROUPS
    local btnSize = 36
    local catGap = 4
    for i = 1, #groups do
        local g = groups[i]
        local r = Layout.rect(catArea.x + (i - 1) * (btnSize + catGap), catArea.y, btnSize, btnSize)
        widgets:drawImageButton("ab:cat:" .. g.id, r, g.icon, {
            selected = self.mode == "build" and self.activeGroupId == g.id,
            fallbackLabel = g.label:sub(1, 3),
            hotkey = g.hotkey,
            tooltip = g.label .. (g.hotkey and (" (" .. g.hotkey .. ")") or ""),
            onClick = function()
                self:selectGroup(g.id)
            end,
        })
    end

    local toolRowY = inner.y + 44
    widgets:drawImageButton("ab:demolish", Layout.rect(inner.x, toolRowY, 36, 36), "assets/ui/trash_can_clean.png", {
        selected = self.demolishActive,
        fallbackLabel = "Del",
        hotkey = "X",
        tooltip = "Demolish Structure (X)\nRemoves attachments first",
        onClick = function()
            if self.onSelectDemolish then self.onSelectDemolish() end
        end,
    })
    widgets:drawImageButton("ab:back", Layout.rect(inner.x + 42, toolRowY, 36, 36), "assets/ui/back_ab.png", {
        fallbackLabel = "Esc",
        tooltip = "Cancel Active Tool / Back",
        onClick = function()
            if self.mode ~= "build" then
                self:setMode("build", ctx)
            elseif self.onSelectBuild then
                self.onSelectBuild(nil)
            end
        end,
    })
    widgets:drawButton("ab:menu", Layout.rect(inner.x + 86, toolRowY + 2, 72, 32), "Menu", {
        fontSize = 12,
        tooltip = "Pause Menu (Esc)",
        onClick = function()
            if self.onPauseMenu then self.onPauseMenu() end
        end,
    })

    -- Small speed strip below tools
    local speedY = inner.y + 85
    local speeds = {
        { id = "pause", label = stats.paused and "►" or "||", active = stats.paused, fn = function()
            if self.onTogglePause then self.onTogglePause() end
        end },
        { id = "s1", label = "1x", active = (not stats.paused and stats.speed == 1), fn = function()
            if self.onSetSpeed then self.onSetSpeed(1) end
        end },
        { id = "s2", label = "2x", active = (not stats.paused and stats.speed == 2), fn = function()
            if self.onSetSpeed then self.onSetSpeed(2) end
        end },
        { id = "s4", label = "4x", active = (not stats.paused and stats.speed == 4), fn = function()
            if self.onSetSpeed then self.onSetSpeed(4) end
        end },
        { id = "s10", label = "10x", active = (not stats.paused and stats.speed == 10), fn = function()
            if self.onSetSpeed then self.onSetSpeed(10) end
        end },
    }
    for i = 1, #speeds do
        local sp = speeds[i]
        widgets:drawButton("ab:spd:" .. sp.id, Layout.rect(inner.x + (i - 1) * 44, speedY, 40, 24), sp.label, {
            selected = sp.active,
            fontSize = 11,
            useNineSlice = false,
            onClick = sp.fn,
        })
    end

    -- Right column: Scribe portrait + Popularity / Gold / Population counters
    local rightW = 216
    local rightX = inner.x + inner.w - rightW
    local scribeSize = 72
    local scribeR = Layout.rect(rightX + rightW - scribeSize, inner.y + 4, scribeSize, scribeSize)
    local scribeImg = widgets.theme:getImage(scribePathForPopularity(stats.popularity))
    if not widgets.headless and love and love.graphics then
        love.graphics.push("all")
        if scribeImg then
            local iw, ih = scribeImg:getDimensions()
            local s = math.min(scribeSize / math.max(1, iw), scribeSize / math.max(1, ih))
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(scribeImg, scribeR.x + (scribeSize - iw * s) * 0.5, scribeR.y + (scribeSize - ih * s) * 0.5, 0, s, s)
        else
            love.graphics.setColor(0.24, 0.20, 0.16, 0.95)
            love.graphics.rectangle("fill", scribeR.x, scribeR.y, scribeR.w, scribeR.h, 4, 4)
        end
        love.graphics.setColor(widgets.theme.colors.borderGold)
        love.graphics.rectangle("line", scribeR.x, scribeR.y, scribeR.w, scribeR.h, 4, 4)
        love.graphics.pop()
    end

    local c = widgets.theme.colors
    local popVal = math.floor(stats.popularity or 50)
    local popColor = popVal >= 60 and c.good or (popVal >= 40 and c.textGold or c.bad)
    widgets:drawText(string.format("Pop: %d", popVal), rightX, inner.y + 10, { fontKind = "bold", fontSize = 13, color = popColor })
    widgets:drawText(string.format("Gold: %d", math.floor(stats.gold or 0)), rightX, inner.y + 32, { fontKind = "bold", fontSize = 13, color = c.textGold })
    widgets:drawText(string.format("People: %d/%d", math.floor(stats.population or 0), math.floor(stats.maxPopulation or 0)), rightX, inner.y + 54, { fontSize = 12, color = c.text })

    if self.selectedPrefab then
        local def = Prefabs.getBySlug(self.selectedPrefab)
        if def then
            widgets:drawText(string.format("%s: %s", humanizeSlug(def.slug), formatCost(def.cost)), rightX, inner.y + 88, {
                fontSize = 11,
                color = c.textMuted,
                wrapWidth = rightW,
            })
        end
    elseif self.demolishActive then
        widgets:drawText("Demolish mode active", rightX, inner.y + 88, { fontSize = 11, color = c.bad })
    else
        widgets:drawText("Select building or tool", rightX, inner.y + 88, { fontSize = 11, color = c.textMuted })
    end

    -- Center dynamic registered panel
    local centerX = inner.x + leftW + 12
    local centerW = math.max(120, rightX - centerX - 12)
    local centerR = Layout.rect(centerX, inner.y + 4, centerW, inner.h - 8)
    self.panelRect = centerR
    local panel = self.panels[self.mode]
    if panel and panel.draw then
        panel.draw(self, widgets, centerR, ctx)
    end
end

function ActionBar:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "hud",
        modal = false,
        cancelPop = false,
        onMousePressed = function(x, y, button)
            if self:isPointInside(x, y) then
                widgets:handleMousePressed(x, y, button)
                return true
            end
            return false
        end,
        onMouseMoved = function(x, y)
            widgets:handleMouseMoved(x, y)
            return self:isPointInside(x, y)
        end,
        onMouseReleased = function(x, y, button)
            local over = self:isPointInside(x, y)
            local hadPress = widgets.pressedId ~= nil or widgets.activeSliderId ~= nil
            if over or hadPress then
                return widgets:handleMouseReleased(x, y, button) or over
            end
            return false
        end,
        onWheelMoved = function(dx, dy)
            if self:isPointInside(widgets.mouseX, widgets.mouseY) then
                widgets:handleWheelMoved(dx, dy)
                return true
            end
            return false
        end,
    }
end

return ActionBar
