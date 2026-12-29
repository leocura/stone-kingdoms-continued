-- Campaign Modal: tabs for Economic (mission1..5), Military (military1..5), and Raid Test.
-- Wired cleanly to src/data/missions.lua and src/assets/locale.lua. Zero _G mutations.

local Layout = require("src.ui.layout")
local Missions = require("src.data.missions")

local CampaignModal = {}
CampaignModal.__index = CampaignModal

CampaignModal.TABS = {
    { id = "economic", label = "Economic" },
    { id = "military", label = "Military" },
    { id = "skirmish", label = "Raid Test" },
}

local function missionGroup(slug)
    if slug:sub(1, 8) == "military" then
        return "military"
    elseif slug == "mission_raid_test" then
        return "skirmish"
    end
    return "economic"
end

---@param opts? table { locale, onLaunch, onClose }
---@return table
function CampaignModal.new(opts)
    local options = opts or {}
    return setmetatable({
        id = "campaign_modal",
        locale = options.locale,
        activeTab = "economic",
        selectedSlug = "mission1",
        onLaunch = options.onLaunch,
        onClose = options.onClose,
    }, CampaignModal)
end

function CampaignModal:getMissionList(tabId)
    local out = {}
    for i = 1, #Missions.ORDER do
        local slug = Missions.ORDER[i]
        if missionGroup(slug) == tabId then
            local def = Missions.DEFS[slug]
            local name = (self.locale and def.nameKey and self.locale:get(def.nameKey)) or slug
            local desc = (self.locale and def.descKey and self.locale:get(def.descKey)) or ""
            out[#out + 1] = {
                key = slug,
                label = name,
                sublabel = string.format("Gold: %d  |  Pop: %d", def.startGold or 0, def.startPopulation or 0),
                rightText = slug,
                tooltip = desc,
                def = def,
            }
        end
    end
    return out
end

function CampaignModal:draw(widgets, screenW, screenH)
    widgets:drawBackdrop(screenW, screenH)
    local panelR = Layout.center(screenW, screenH, 680, 480)
    widgets:drawPanel(panelR, {
        id = "campaign_panel",
        title = "Campaign Missions",
        goldTrim = true,
        onClose = self.onClose,
    })

    local inner = Layout.inset(panelR, 20, 50, 20, 18)
    local tabR = Layout.rect(inner.x, inner.y, inner.w, 34)
    widgets:drawTabBar("cmp:tab", tabR, CampaignModal.TABS, self.activeTab, function(tabId)
        self.activeTab = tabId
        local list = self:getMissionList(tabId)
        if list[1] then
            self.selectedSlug = list[1].key
        end
    end)

    local items = self:getMissionList(self.activeTab)
    local selectedItem = nil
    for i = 1, #items do
        if items[i].key == self.selectedSlug then
            selectedItem = items[i]
            break
        end
    end
    if not selectedItem and items[1] then
        selectedItem = items[1]
        self.selectedSlug = selectedItem.key
    end

    local bodyY = tabR.y + tabR.h + 12
    local bodyH = inner.h - 34 - 12 - 52
    local listR = Layout.rect(inner.x, bodyY, 320, bodyH)
    widgets:drawScrollList("cmp:list", listR, items, {
        rowH = 44,
        selectedKey = self.selectedSlug,
        onSelect = function(item)
            self.selectedSlug = item.key
        end,
    })

    local detailR = Layout.rect(listR.x + listR.w + 14, bodyY, inner.w - listR.w - 14, bodyH)
    widgets:drawPanel(detailR, {
        id = "cmp:detail",
        bg = widgets.theme.colors.panelBgAlt,
        blockClicks = false,
    })
    if selectedItem then
        local def = selectedItem.def
        local c = widgets.theme.colors
        widgets:drawText(selectedItem.label, detailR.x + 14, detailR.y + 12, {
            fontKind = "heading",
            fontSize = 18,
            color = c.textGold,
        })
        local desc = (self.locale and def.descKey and self.locale:get(def.descKey)) or "Prepare your kingdom and fulfill the Crown's objectives."
        widgets:drawText(desc, detailR.x + 14, detailR.y + 42, {
            fontSize = 12,
            color = c.text,
            wrapWidth = detailR.w - 28,
        })
        local gy = detailR.y + 132
        widgets:drawText("Objectives:", detailR.x + 14, gy, {
            fontKind = "bold",
            fontSize = 12,
            color = c.textGold,
        })
        gy = gy + 20
        local goalKeys = {}
        for k in pairs(def.goals or {}) do
            goalKeys[#goalKeys + 1] = k
        end
        table.sort(goalKeys)
        for i = 1, math.min(5, #goalKeys) do
            local g = def.goals[goalKeys[i]]
            local txt = string.format("- %s%s", tostring(g.taskText or g.taskResource or "Goal"), tostring(g.taskValue or ""))
            widgets:drawText(txt, detailR.x + 18, gy, {
                fontSize = 12,
                color = c.textMuted,
                wrapWidth = detailR.w - 32,
            })
            gy = gy + 18
        end
        if def.timeLimit then
            widgets:drawText(string.format("Time Limit: %d years", def.timeLimit), detailR.x + 14, detailR.y + detailR.h - 28, {
                fontSize = 12,
                color = c.warn,
            })
        end
    end

    local footerCols = Layout.columns(Layout.rect(inner.x, panelR.y + panelR.h - 54, inner.w, 38), 2, 16)
    widgets:drawButton("cmp:back", footerCols[1], "Back", {
        onClick = function() if self.onClose then self.onClose() end end,
    })
    widgets:drawButton("cmp:launch", footerCols[2], "Launch Mission", {
        selected = true,
        disabled = selectedItem == nil,
        onClick = function()
            if selectedItem and self.onLaunch then
                self.onLaunch(selectedItem.key, selectedItem.def)
            end
        end,
    })
end

function CampaignModal:toInputLayer(widgets)
    return {
        id = self.id,
        kind = "modal",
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
        onKeyPressed = function(key)
            if key == "return" or key == "kpenter" then
                local def = Missions.DEFS[self.selectedSlug]
                if def and self.onLaunch then
                    self.onLaunch(self.selectedSlug, def)
                    return true
                end
            end
            return false
        end,
    }
end

return CampaignModal
