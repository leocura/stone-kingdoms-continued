-- Declarative ActionBar production, weapon-toggle, preservation, and farm panels:
-- workshop, weapon_workshop, preserve_workshop, farm.
-- Registered cleanly via ActionBar:registerPanel(mode, spec). Zero _G mutations.

local Layout = require("src.ui.layout")
local Prefabs = require("src.data.prefabs")
local Recipes = require("src.data.recipes")
local Jobs = require("src.sim.jobs")
local Civic = require("src.sim.civic")

local ProductionPanels = {}

ProductionPanels.MODE_BY_PREFAB = {
    -- Standard workshops & extraction/service workplaces
    WoodcutterHut  = "workshop",
    Quarry         = "workshop",
    OxTether       = "workshop",
    Mine           = "workshop",
    PitchRig       = "workshop",
    Windmill       = "workshop",
    TannerWorkshop = "workshop",
    Armorer        = "workshop",
    Apothecary     = "workshop",
    -- Weapon-toggle workshops
    Fletcher       = "weapon_workshop",
    Poleturner     = "weapon_workshop",
    Blacksmith     = "weapon_workshop",
    -- Preserve-mode workshops
    Bakery         = "preserve_workshop",
    Brewery        = "preserve_workshop",
    HunterHut      = "preserve_workshop",
    -- Crop / orchard / dairy farms
    WheatFarm      = "farm",
    HopsFarm       = "farm",
    Orchard        = "farm",
    DairyFarm      = "farm",
}

local MODE_LABELS = {
    chop = "Chop Wood",
    quarry = "Cut Stone",
    haul = "Haul Stone",
    mine = "Mine Iron",
    pitch = "Tap Pitch",
    milling = "Mill Flour",
    dried_grain = "Dry Grain",
    leatherArmor = "Leather",
    shield = "Iron Armor",
    bow = "Bow",
    crossbow = "Crossbow",
    spear = "Spear",
    pike = "Pike",
    mace = "Mace",
    sword = "Sword",
    bread = "Bread",
    hardtack = "Hardtack",
    ale = "Ale",
    spiced_ale = "Spiced Ale",
    hunt = "Hunt",
    salted_meat = "Salt Meat",
    smoked_fish = "Smoke Fish",
    rye = "Rye",
    barley = "Barley",
    fine_wheat = "Fine Wheat",
    hops = "Hops",
    apples = "Apples",
    dried_fruit = "Dried Fruit",
    cheese = "Cheese",
    aged_cheese = "Aged Cheese",
    serve_ale = "Serve Ale",
    heal = "Heal",
    bless = "Bless",
}

local STAGE_LABELS = {
    [Jobs.STAGE.IDLE]            = "Idle",
    [Jobs.STAGE.SEEK_INPUT]      = "Seeking Input",
    [Jobs.STAGE.FETCH_INPUT]     = "Fetching Input",
    [Jobs.STAGE.GO_WORKPLACE]    = "Walking to Work",
    [Jobs.STAGE.CRAFT_TICKS]     = "Crafting",
    [Jobs.STAGE.DELIVER_OUTPUT]  = "Delivering",
    [Jobs.STAGE.SEEK_TARGET]     = "Searching",
    [Jobs.STAGE.GO_TARGET]       = "Walking to Target",
    [Jobs.STAGE.EXTRACT_TICKS]   = "Working",
    [Jobs.STAGE.RETURN_HOME]     = "Returning",
    [Jobs.STAGE.RETURN_CAMPFIRE] = "Heading Home",
    [Jobs.STAGE.PATROL]          = "Patrolling",
    [Jobs.STAGE.GO_PICKUP]       = "Going to Pickup",
}

local function humanizeSlug(slug)
    return (tostring(slug or "Workplace"):gsub("(%l)(%u)", "%1 %2"))
end

local function drawProgressBar(widgets, r, ratio, fgColor)
    if widgets.headless or not love or not love.graphics then
        return
    end
    local frac = math.max(0, math.min(1, ratio or 0))
    love.graphics.push("all")
    love.graphics.setColor(0.10, 0.09, 0.08, 0.90)
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
    if frac > 0 then
        love.graphics.setColor(fgColor or widgets.theme.colors.good)
        love.graphics.rectangle("fill", r.x + 1, r.y + 1, math.max(2, (r.w - 2) * frac), r.h - 2, 2, 2)
    end
    love.graphics.setColor(widgets.theme.colors.borderIron)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
    love.graphics.pop()
end

local function getWorkplaceContext(world, getSelectedEntity)
    local eid = getSelectedEntity and getSelectedEntity() or 0
    if eid == 0 or not world:alive(eid) then
        return 0, nil, nil, nil
    end
    local st = world.pools.Structure:get(eid)
    local ws = world.pools.Workshop:get(eid)
    local def = st and Prefabs.getById(st.prefab_id) or nil
    if not st or not ws or not def then
        return 0, nil, nil, nil
    end
    return eid, st, ws, def
end

local function drawSleepAndHeader(widgets, r, jobs, eid, ws, def, extraText, onNotify)
    local c = widgets.theme.colors
    local sleeping = ws.sleeping ~= 0
    local title = humanizeSlug(def.slug) .. (sleeping and "  [SLEEPING]" or "")
    widgets:drawText(title, r.x, r.y, {
        fontKind = "bold",
        fontSize = 14,
        color = sleeping and c.bad or c.textGold,
    })
    if extraText then
        widgets:drawText(extraText, r.x, r.y + 20, { fontSize = 11, color = c.textMuted })
    end
    local btnLabel = sleeping and "Wake" or "Sleep"
    widgets:drawButton("prod:sleep", Layout.rect(r.x + r.w - 84, r.y - 2, 84, 24), btnLabel, {
        selected = sleeping,
        fontSize = 11,
        useNineSlice = false,
        tooltip = sleeping and "Wake workplace and assign a peasant" or "Put workplace to sleep and release worker",
        onClick = function()
            jobs:toggleSleeping(eid)
            onNotify(humanizeSlug(def.slug) .. (jobs:isSleeping(eid) and " paused" or " resumed"))
        end,
    })
end

local function drawWorkerProgress(widgets, r, world, ws, yOffset)
    local c = widgets.theme.colors
    local staffed = (ws.worker_eid ~= 0 and world:alive(ws.worker_eid))
    local stageText = "Unstaffed"
    if ws.sleeping ~= 0 then
        stageText = "Sleeping"
    elseif staffed then
        local j = world.pools.Job:get(ws.worker_eid)
        local stId = j ~= nil and j.stage or ws.stage
        stageText = STAGE_LABELS[stId] or "Active"
    end
    widgets:drawText(string.format("Worker: %d/%d  |  State: %s", staffed and 1 or 0, math.max(1, ws.worker_cap), stageText),
        r.x, r.y + yOffset, { fontSize = 11, color = staffed and c.text or c.textMuted })

    local ratio = 0
    if ws.duration_ticks > 0 then
        ratio = ws.timer_ticks / ws.duration_ticks
    end
    drawProgressBar(widgets, Layout.rect(r.x, r.y + yOffset + 18, math.min(260, r.w), 12), ratio, c.textGold)
end

local function drawModeButtons(widgets, r, jobs, production, eid, ws, def, yOffset, onNotify)
    local spec = Jobs.getWorkplaceSpec(def.slug)
    if not spec or not spec.modes or #spec.modes <= 1 then
        return
    end
    local count = #spec.modes
    local gap = 6
    local btnW = math.min(130, math.floor((r.w - gap * (count - 1)) / count))
    for i = 1, count do
        local modeSlug = spec.modes[i]
        local active = (ws.active_mode == i)
        widgets:drawButton("prod:mode:" .. modeSlug, Layout.rect(r.x + (i - 1) * (btnW + gap), r.y + yOffset, btnW, 28),
            MODE_LABELS[modeSlug] or humanizeSlug(modeSlug), {
                selected = active,
                fontSize = 11,
                useNineSlice = false,
                onClick = function()
                    production:setWorkplaceMode(eid, i)
                    onNotify(humanizeSlug(def.slug) .. " -> " .. (MODE_LABELS[modeSlug] or modeSlug))
                end,
            })
    end
    local _ = jobs
end

---Registers all 4 Phase 6 production/extraction/farming ActionBar panels.
---@param actionBar table
---@param deps table { world, jobs, production, civic, getSelectedEntity, faction?, onNotify? }
function ProductionPanels.registerAll(actionBar, deps)
    local world = deps.world
    local jobs = deps.jobs
    local production = deps.production
    local civic = deps.civic
    local getSelectedEntity = deps.getSelectedEntity
    local fac = deps.faction or 1
    local onNotify = deps.onNotify or function() end

    actionBar:registerPanel("workshop", {
        id = "workshop",
        title = "Workshop",
        draw = function(_bar, widgets, r)
            local eid, _, ws, def = getWorkplaceContext(world, getSelectedEntity)
            if eid == 0 then
                widgets:drawText("Select a workshop or gatherer", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            local extra = nil
            if def.slug == "Quarry" then
                extra = string.format("Staged stone for Ox: %d / 64", ws.staged_qty)
            elseif ws.recipe_id ~= 0 then
                local rec = Recipes.getById(ws.recipe_id)
                if rec then
                    extra = "Recipe: " .. humanizeSlug(rec.slug:gsub("_", " "))
                end
            end
            drawSleepAndHeader(widgets, r, jobs, eid, ws, def, extra, onNotify)
            drawWorkerProgress(widgets, r, world, ws, 40)
            drawModeButtons(widgets, r, jobs, production, eid, ws, def, 76, onNotify)
        end,
    })

    actionBar:registerPanel("weapon_workshop", {
        id = "weapon_workshop",
        title = "Weapon Workshop",
        draw = function(_bar, widgets, r)
            local eid, _, ws, def = getWorkplaceContext(world, getSelectedEntity)
            if eid == 0 then
                widgets:drawText("Select Fletcher, Poleturner, or Blacksmith", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            local modeSlug = Jobs.getModeSlug(def.slug, ws.active_mode)
            drawSleepAndHeader(widgets, r, jobs, eid, ws, def, "Crafting: " .. (MODE_LABELS[modeSlug] or tostring(modeSlug)), onNotify)
            drawModeButtons(widgets, r, jobs, production, eid, ws, def, 38, onNotify)
            drawWorkerProgress(widgets, r, world, ws, 72)
        end,
    })

    actionBar:registerPanel("preserve_workshop", {
        id = "preserve_workshop",
        title = "Preservation & Food",
        draw = function(_bar, widgets, r)
            local eid, _, ws, def = getWorkplaceContext(world, getSelectedEntity)
            if eid == 0 then
                widgets:drawText("Select Bakery, Brewery, or Hunter Hut", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            local modeSlug = Jobs.getModeSlug(def.slug, ws.active_mode)
            local label = MODE_LABELS[modeSlug] or tostring(modeSlug)
            local hint = Jobs.isPreserveModeActive(def.slug, ws.active_mode) and " (Preserving)" or ""
            drawSleepAndHeader(widgets, r, jobs, eid, ws, def, "Mode: " .. label .. hint, onNotify)
            drawModeButtons(widgets, r, jobs, production, eid, ws, def, 38, onNotify)
            drawWorkerProgress(widgets, r, world, ws, 72)
        end,
    })

    actionBar:registerPanel("farm", {
        id = "farm",
        title = "Farm & Agronomy",
        draw = function(_bar, widgets, r)
            local eid, _, ws, def = getWorkplaceContext(world, getSelectedEntity)
            if eid == 0 then
                widgets:drawText("Select a farm or orchard", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            local cal = civic and civic:getCalendar(fac) or { biome = "grasslands", season = "Spring", weatherShock = "none" }
            local mult = Civic.computeYieldMultiplier(cal.biome, cal.season, cal.weatherShock, {
                fertility = ws.fertility_pct / 100.0,
                repeatCount = ws.repeat_count,
            })
            local fallow = jobs:isFallow(eid)
            local extra = string.format("Fertility: %d%%  |  %s  |  Yield: %.2fx%s",
                ws.fertility_pct, cal.season, mult,
                def.slug == "DairyFarm" and string.format("  |  Hides: %d", ws.staged_qty) or "")
            drawSleepAndHeader(widgets, r, jobs, eid, ws, def, extra, onNotify)
            drawModeButtons(widgets, r, jobs, production, eid, ws, def, 38, onNotify)

            widgets:drawButton("prod:fallow", Layout.rect(r.x + r.w - 178, r.y - 2, 86, 24),
                fallow and "End Fallow" or "Set Fallow", {
                    selected = fallow,
                    fontSize = 11,
                    useNineSlice = false,
                    tooltip = "Rest soil to recover fertility up to 115%",
                    onClick = function()
                        jobs:setFallow(eid, not fallow)
                        onNotify(humanizeSlug(def.slug) .. (jobs:isFallow(eid) and " resting fallow" or " planting resumed"))
                    end,
                })
            drawWorkerProgress(widgets, r, world, ws, 72)
        end,
    })
end

return ProductionPanels
