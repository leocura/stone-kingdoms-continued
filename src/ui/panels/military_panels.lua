-- Declarative ActionBar military, guild, gatehouse, and unit-control panels:
-- barracks, guild, gatehouse, units_control.
-- Registered cleanly via ActionBar:registerPanel(mode, spec). Zero _G mutations.

local Layout = require("src.ui.layout")
local Prefabs = require("src.data.prefabs")
local Units = require("src.data.units")
local SiegeUnits = require("src.sim.siege_units")
local Combat = require("src.sim.combat")

local MilitaryPanels = {}

MilitaryPanels.MODE_BY_PREFAB = {
    Barracks          = "barracks",
    StoneBarracks     = "barracks",
    Cathedral         = "barracks",
    EngineersGuild    = "guild",
    TunnelersGuild    = "guild",
    Stable            = "guild",
    StoneGate         = "gatehouse",
    StoneGateBig      = "gatehouse",
    StoneGateEast     = "gatehouse",
    StoneGateSouth    = "gatehouse",
    StoneGateEastBig  = "gatehouse",
    StoneGateSouthBig = "gatehouse",
    WoodenGate        = "gatehouse",
    WoodenGateBig     = "gatehouse",
    WoodenGateEast    = "gatehouse",
    WoodenGateSouth   = "gatehouse",
    WoodenGateEastBig = "gatehouse",
    WoodenGateSouthBig= "gatehouse",
    Drawbridge        = "gatehouse",
    DrawbridgeEast    = "gatehouse",
    DrawbridgeSouth   = "gatehouse",
}

local function humanize(slug)
    return (tostring(slug or ""):gsub("(%l)(%u)", "%1 %2"))
end

local function formatUnitCost(def)
    local parts = {}
    if def.goldCost and def.goldCost > 0 then
        parts[#parts + 1] = tostring(def.goldCost) .. "g"
    end
    if def.woodCost and def.woodCost > 0 then
        parts[#parts + 1] = tostring(def.woodCost) .. " wood"
    end
    if def.weapons and #def.weapons > 0 then
        for i = 1, #def.weapons do
            parts[#parts + 1] = def.weapons[i]
        end
    end
    if def.requiresHorse then
        parts[#parts + 1] = "horse"
    end
    return #parts > 0 and table.concat(parts, ", ") or "Free"
end

local function drawRecruitRoster(widgets, r, world, siegeUnits, eid, def, onNotify)
    local c = widgets.theme.colors
    local roster = SiegeUnits.RECRUIT_ROSTER[def.slug]
    if not roster or #roster == 0 then
        if def.slug == "Stable" then
            local st = world.pools.Structure:get(eid)
            local horses = siegeUnits:getAvailableHorses(st and st.faction or 1)
            widgets:drawText(string.format("Stable  |  Bred Horses: %d / %d", horses, SiegeUnits.STABLE_MAX_HORSES),
                r.x, r.y + 8, { fontKind = "bold", fontSize = 14, color = c.textGold })
            widgets:drawText("Automatically breeds warhorses for Knights every 20s.",
                r.x, r.y + 34, { fontSize = 11, color = c.textMuted })
        end
        return
    end

    widgets:drawText(humanize(def.slug) .. "  —  Recruit", r.x, r.y, {
        fontKind = "bold", fontSize = 14, color = c.textGold,
    })
    local cols = math.min(#roster, 5)
    local gap = 6
    local btnW = math.min(130, math.floor((r.w - gap * (cols - 1)) / cols))
    local btnH = 34
    for i = 1, #roster do
        local slug = roster[i]
        local udef = Units.getBySlug(slug)
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local bx = r.x + col * (btnW + gap)
        local by = r.y + 26 + row * (btnH + 5)
        widgets:drawButton("mil:recruit:" .. slug, Layout.rect(bx, by, btnW, btnH), humanize(slug), {
            fontSize = 11,
            useNineSlice = false,
            tooltip = udef and formatUnitCost(udef) or "",
            onClick = function()
                local newEid, err = siegeUnits:recruit(eid, slug)
                if newEid ~= 0 then
                    onNotify("Recruited " .. humanize(slug))
                else
                    onNotify(err or ("Cannot recruit " .. humanize(slug)))
                end
            end,
        })
    end
end

---Registers barracks, guild, gatehouse, and units_control ActionBar panels.
---@param actionBar table
---@param deps table { world, fortifications, siegeUnits, commander, getSelectedEntity, onNotify? }
function MilitaryPanels.registerAll(actionBar, deps)
    local world = deps.world
    local fortifications = deps.fortifications
    local siegeUnits = deps.siegeUnits
    local commander = deps.commander
    local getSelectedEntity = deps.getSelectedEntity
    local onNotify = deps.onNotify or function() end

    actionBar:registerPanel("barracks", {
        id = "barracks",
        title = "Barracks",
        draw = function(_bar, widgets, r)
            local eid = getSelectedEntity and getSelectedEntity() or 0
            local st = (eid ~= 0 and world:alive(eid)) and world.pools.Structure:get(eid) or nil
            local def = st and Prefabs.getById(st.prefab_id) or nil
            if not def then
                widgets:drawText("Select a Barracks or Cathedral", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            drawRecruitRoster(widgets, r, world, siegeUnits, eid, def, onNotify)
        end,
    })

    actionBar:registerPanel("guild", {
        id = "guild",
        title = "Guild",
        draw = function(_bar, widgets, r)
            local eid = getSelectedEntity and getSelectedEntity() or 0
            local st = (eid ~= 0 and world:alive(eid)) and world.pools.Structure:get(eid) or nil
            local def = st and Prefabs.getById(st.prefab_id) or nil
            if not def then
                widgets:drawText("Select an Engineers Guild, Tunnelers Guild, or Stable", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            drawRecruitRoster(widgets, r, world, siegeUnits, eid, def, onNotify)
        end,
    })

    actionBar:registerPanel("gatehouse", {
        id = "gatehouse",
        title = "Gatehouse",
        draw = function(_bar, widgets, r)
            local eid = getSelectedEntity and getSelectedEntity() or 0
            local info = (eid ~= 0 and fortifications) and fortifications:getGateStatus(eid) or nil
            if not info then
                widgets:drawText("Select a Gatehouse or Drawbridge", r.x, r.y + 32, { fontSize = 12, color = widgets.theme.colors.textMuted })
                return
            end
            local c = widgets.theme.colors
            local badgeColor = c.good
            if info.captured or info.contested then
                badgeColor = c.bad
            elseif not info.isOpen then
                badgeColor = c.textGold
            end
            widgets:drawText(string.format("%s  (%d / %d HP)", humanize(info.slug), info.hp, info.maxHp),
                r.x, r.y, { fontKind = "bold", fontSize = 14, color = c.textGold })
            widgets:drawText("Status: " .. info.statusLabel,
                r.x, r.y + 22, { fontSize = 12, color = badgeColor })
            if info.linkedEid ~= 0 and world:alive(info.linkedEid) then
                local lInfo = fortifications:getGateStatus(info.linkedEid)
                if lInfo then
                    widgets:drawText("Linked: " .. humanize(lInfo.slug) .. " (" .. lInfo.statusLabel .. ")",
                        r.x + 210, r.y + 22, { fontSize = 11, color = c.textMuted })
                end
            end

            local modes = {
                { id = "auto", label = "Auto", mode = 0 },
                { id = "locked_open", label = "Lock Open", mode = 1 },
                { id = "locked_closed", label = "Lock Closed", mode = 2 },
            }
            local gap = 8
            local btnW = math.min(130, math.floor((r.w - gap * 2) / 3))
            for i = 1, #modes do
                local m = modes[i]
                widgets:drawButton("gate:mode:" .. m.id, Layout.rect(r.x + (i - 1) * (btnW + gap), r.y + 52, btnW, 32), m.label, {
                    selected = (info.mode == m.mode),
                    fontSize = 12,
                    useNineSlice = false,
                    onClick = function()
                        fortifications:setGateMode(eid, m.mode)
                        onNotify(humanize(info.slug) .. " -> " .. m.label)
                    end,
                })
            end
        end,
    })

    actionBar:registerPanel("units_control", {
        id = "units_control",
        title = "Units",
        draw = function(_bar, widgets, r)
            local summary = commander and commander:getSelectionSummary() or { count = 0 }
            local c = widgets.theme.colors
            if summary.count == 0 then
                widgets:drawText("Drag a box to select troops", r.x, r.y + 32, { fontSize = 12, color = c.textMuted })
                return
            end
            widgets:drawText(string.format("%d Unit(s) Selected", summary.count),
                r.x, r.y, { fontKind = "bold", fontSize = 14, color = c.textGold })

            -- Stance selector
            local stances = {
                { id = Combat.STANCE_STAND_GROUND, label = "Stand" },
                { id = Combat.STANCE_DEFENSIVE, label = "Defend" },
                { id = Combat.STANCE_AGGRESSIVE, label = "Attack" },
            }
            for i = 1, #stances do
                local s = stances[i]
                widgets:drawButton("unit:stance:" .. tostring(s.id), Layout.rect(r.x + (i - 1) * 78, r.y + 28, 72, 28), s.label, {
                    selected = (summary.stance == s.id),
                    fontSize = 11,
                    useNineSlice = false,
                    onClick = function()
                        commander:setStance(s.id)
                        onNotify("Stance: " .. s.label)
                    end,
                })
            end

            local ax = r.x + 250
            widgets:drawButton("unit:stop", Layout.rect(ax, r.y + 28, 64, 28), "Stop", {
                fontSize = 11, useNineSlice = false,
                onClick = function()
                    commander:stopSelected()
                end,
            })
            ax = ax + 72
            if summary.hasEngineers then
                widgets:drawButton("unit:crew_oil", Layout.rect(ax, r.y + 28, 86, 28), "Crew Oil", {
                    selected = (commander.commandMode == "assign_oil"),
                    fontSize = 11, useNineSlice = false,
                    tooltip = "Click a friendly Boiling Oil Pot to operate",
                    onClick = function()
                        commander:beginAssignOilPotMode()
                        onNotify("Click a friendly Boiling Oil Pot")
                    end,
                })
                ax = ax + 94
            end
            if summary.hasDiggers then
                widgets:drawButton("unit:dig_moat", Layout.rect(ax, r.y + 28, 86, 28), "Dig / Sap", {
                    selected = (commander.commandMode == "dig_moat"),
                    fontSize = 11, useNineSlice = false,
                    tooltip = "Drag to dig/fill moat, or click a wall/small tower to undermine",
                    onClick = function()
                        commander:beginDigMode()
                        onNotify("Drag moat line or click sappable wall")
                    end,
                })
            end
        end,
    })
end

return MilitaryPanels
