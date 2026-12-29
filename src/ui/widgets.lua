-- Lightweight custom UI widget toolkit with immediate drawing + retained hitboxes.
-- Replaces LoveFrames completely. Works identically in GPU LÖVE and headless test mode.
-- Zero _G mutations.

local Layout = require("src.ui.layout")
local Theme = require("src.ui.theme")

local floor, max, min = math.floor, math.max, math.min

local Widgets = {}
Widgets.__index = Widgets

local function hasGfx(self)
    return not self.headless and love ~= nil and love.graphics ~= nil
end

local function setColor(c, alphaScale)
    if alphaScale and alphaScale ~= 1 then
        love.graphics.setColor(c[1], c[2], c[3], (c[4] or 1) * alphaScale)
    else
        love.graphics.setColor(c[1], c[2], c[3], c[4] or 1)
    end
end

local function measureTextWidth(font, text)
    if font and font.getWidth then
        return font:getWidth(text)
    end
    return #text * 7
end

local function measureFontHeight(font)
    if font and font.getHeight then
        return font:getHeight()
    end
    return 14
end

---@param theme? table Theme instance
---@param opts? table { headless }
---@return table
function Widgets.new(theme, opts)
    local options = opts or {}
    local th = theme or Theme.new({ headless = options.headless })
    return setmetatable({
        theme = th,
        headless = options.headless == true or th.headless == true,
        mouseX = 0,
        mouseY = 0,
        mouseDown = false,
        hitboxes = {},
        scrollBoxes = {},
        scrollOffsets = {},
        pressedId = nil,
        hoveredId = nil,
        activeSliderId = nil,
        focusedInputId = nil,
        focusedInputState = nil,
        tooltip = nil,
        tooltipX = 0,
        tooltipY = 0,
        showTooltips = true,
    }, Widgets)
end

function Widgets:beginFrame(mx, my)
    if mx ~= nil then self.mouseX = mx end
    if my ~= nil then self.mouseY = my end
    self.hitboxes = {}
    self.scrollBoxes = {}
    self.tooltip = nil
    self.hoveredId = nil
end

function Widgets:endFrame()
    -- Hover is resolved top-down across hitboxes registered this frame.
    local mx, my = self.mouseX, self.mouseY
    for i = #self.hitboxes, 1, -1 do
        local hb = self.hitboxes[i]
        if Layout.contains(hb.rect, mx, my) then
            self.hoveredId = hb.id
            if self.showTooltips and hb.tooltip and hb.tooltip ~= "" then
                self.tooltip = hb.tooltip
                self.tooltipX = mx + 14
                self.tooltipY = my + 16
            end
            break
        end
    end
end

function Widgets:registerHitbox(hb)
    self.hitboxes[#self.hitboxes + 1] = hb
end

function Widgets:findTopHitbox(x, y)
    for i = #self.hitboxes, 1, -1 do
        local hb = self.hitboxes[i]
        if Layout.contains(hb.rect, x, y) then
            return hb
        end
    end
    return nil
end

function Widgets:isOverAnyHitbox(x, y)
    return self:findTopHitbox(x, y) ~= nil
end

function Widgets:setFocus(id, state)
    self.focusedInputId = id
    self.focusedInputState = state
end

function Widgets:clearFocus()
    self.focusedInputId = nil
    self.focusedInputState = nil
end

function Widgets:getScrollOffset(id)
    return self.scrollOffsets[id] or 0
end

function Widgets:setScrollOffset(id, val, maxScroll)
    local v = max(0, val or 0)
    if maxScroll ~= nil then
        v = min(v, max(0, maxScroll))
    end
    self.scrollOffsets[id] = v
    return v
end

function Widgets:drawBackdrop(screenW, screenH, alphaScale)
    if not hasGfx(self) then return end
    love.graphics.push("all")
    setColor(self.theme.colors.backdrop, alphaScale)
    love.graphics.rectangle("fill", 0, 0, screenW, screenH)
    love.graphics.pop()
end

function Widgets:drawNineSlice(name, r, tint)
    if not hasGfx(self) then return false end
    local img, spec, quads = self.theme:getNineSlice(name)
    if not img or not quads or not spec then
        return false
    end
    local l, t, ri, b = spec.l, spec.t, spec.r, spec.b
    local iw, ih = img:getDimensions()
    local mw = max(1, iw - l - ri)
    local mh = max(1, ih - t - b)
    local dstMW = max(0, r.w - l - ri)
    local dstMH = max(0, r.h - t - b)
    local sx = dstMW / mw
    local sy = dstMH / mh
    local x0, y0 = floor(r.x), floor(r.y)
    local x1, y1 = x0 + l, y0 + t
    local x2, y2 = x1 + dstMW, y1 + dstMH

    love.graphics.push("all")
    if tint then
        setColor(tint)
    else
        love.graphics.setColor(1, 1, 1, 1)
    end
    love.graphics.draw(img, quads[1], x0, y0)
    if dstMW > 0 then love.graphics.draw(img, quads[2], x1, y0, 0, sx, 1) end
    love.graphics.draw(img, quads[3], x2, y0)
    if dstMH > 0 then love.graphics.draw(img, quads[4], x0, y1, 0, 1, sy) end
    if dstMW > 0 and dstMH > 0 then love.graphics.draw(img, quads[5], x1, y1, 0, sx, sy) end
    if dstMH > 0 then love.graphics.draw(img, quads[6], x2, y1, 0, 1, sy) end
    love.graphics.draw(img, quads[7], x0, y2)
    if dstMW > 0 then love.graphics.draw(img, quads[8], x1, y2, 0, sx, 1) end
    love.graphics.draw(img, quads[9], x2, y2)
    love.graphics.pop()
    return true
end

function Widgets:drawPanel(r, opts)
    local options = opts or {}
    -- Register opaque panel blocker hitbox when modal/blocking so lower clicks are swallowed.
    if options.blockClicks ~= false then
        self:registerHitbox({
            id = options.id or "panel",
            rect = r,
            kind = "panel",
        })
    end
    if not hasGfx(self) then return r end

    local c = self.theme.colors
    local bg = options.bg or c.panelBg
    local border = options.goldTrim and c.borderGold or c.borderIron
    local rad = options.radius or self.theme.radius.md

    love.graphics.push("all")
    -- Soft drop shadow
    setColor(c.shadow)
    love.graphics.rectangle("fill", r.x + 3, r.y + 4, r.w, r.h, rad, rad)
    -- Main fill
    setColor(bg)
    love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, rad, rad)
    -- Outer dark + inner iron/gold frame
    setColor(c.borderOuter)
    love.graphics.rectangle("line", r.x - 1, r.y - 1, r.w + 2, r.h + 2, rad, rad)
    setColor(border)
    love.graphics.rectangle("line", r.x, r.y, r.w, r.h, rad, rad)

    if options.title then
        local hdrH = options.headerH or 36
        setColor(c.panelHeader)
        love.graphics.rectangle("fill", r.x + 1, r.y + 1, r.w - 2, hdrH, rad, rad)
        setColor(c.borderGold, 0.7)
        love.graphics.rectangle("fill", r.x + 8, r.y + hdrH, r.w - 16, 1)
        local font = self.theme:getFont("title", options.titleSize or 18)
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        setColor(c.textGold)
        local fh = measureFontHeight(font)
        love.graphics.print(options.title, r.x + 16, r.y + floor((hdrH - fh) * 0.5))
    end
    love.graphics.pop()

    if options.title and options.onClose then
        local closeR = Layout.rect(r.x + r.w - 32, r.y + 6, 24, 24)
        self:drawButton((options.id or "panel") .. ":close", closeR, "×", {
            onClick = options.onClose,
            tooltip = "Close (Esc)",
            fontSize = 16,
        })
    end
    return r
end

function Widgets:drawText(text, x, y, opts)
    if not hasGfx(self) then return end
    local options = opts or {}
    local font = self.theme:getFont(options.fontKind or "body", options.fontSize or 13)
    love.graphics.push("all")
    if font and love.graphics.setFont then
        love.graphics.setFont(font)
    end
    setColor(options.color or self.theme.colors.text)
    if options.wrapWidth and love.graphics.printf then
        love.graphics.printf(text or "", x, y, options.wrapWidth, options.align or "left")
    else
        love.graphics.print(text or "", x, y)
    end
    love.graphics.pop()
end

function Widgets:drawButton(id, r, label, opts)
    local options = opts or {}
    local disabled = options.disabled == true
    local selected = options.selected == true
    local hovered = not disabled and Layout.contains(r, self.mouseX, self.mouseY)
    local pressed = hovered and self.pressedId == id and self.mouseDown

    self:registerHitbox({
        id = id,
        rect = r,
        kind = "button",
        disabled = disabled,
        tooltip = options.tooltip,
        onClick = not disabled and options.onClick or nil,
    })

    if hasGfx(self) then
        local c = self.theme.colors
        local sliceName = disabled and "button_disabled"
            or pressed and "button_pressed"
            or hovered and "button_hover"
            or "button"
        local usedSlice = false
        if options.useNineSlice ~= false and not selected then
            usedSlice = self:drawNineSlice(sliceName, r)
        end
        love.graphics.push("all")
        if not usedSlice then
            local fill = disabled and c.btnDisabled
                or selected and c.btnSelected
                or pressed and c.btnPressed
                or hovered and c.btnHover
                or c.btnNormal
            setColor(fill)
            love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)
            setColor(selected and c.borderGold or hovered and c.borderGold or c.borderIron)
            love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)
        elseif selected then
            setColor(c.borderGold)
            love.graphics.rectangle("line", r.x + 1, r.y + 1, r.w - 2, r.h - 2, 3, 3)
        end

        local font = self.theme:getFont(options.fontKind or "heading", options.fontSize or 14)
        if font and love.graphics.setFont then
            love.graphics.setFont(font)
        end
        local txt = label or ""
        local tw = measureTextWidth(font, txt)
        local fh = measureFontHeight(font)
        local ty = r.y + floor((r.h - fh) * 0.5) + (pressed and 1 or 0)
        local tx = (options.align == "left") and (r.x + 10) or (r.x + floor((r.w - tw) * 0.5))
        setColor(disabled and c.textDisabled or (selected and c.textGold or (options.textColor or c.text)))
        love.graphics.print(txt, tx, ty)
        love.graphics.pop()
    end

    return hovered, pressed
end

function Widgets:drawImageButton(id, r, imagePath, opts)
    local options = opts or {}
    local disabled = options.disabled == true
    local selected = options.selected == true
    local hovered = not disabled and Layout.contains(r, self.mouseX, self.mouseY)
    local pressed = hovered and self.pressedId == id and self.mouseDown

    self:registerHitbox({
        id = id,
        rect = r,
        kind = "image_button",
        disabled = disabled,
        tooltip = options.tooltip,
        onClick = not disabled and options.onClick or nil,
    })

    if hasGfx(self) then
        local c = self.theme.colors
        love.graphics.push("all")
        setColor(disabled and c.btnDisabled or selected and c.btnSelected or pressed and c.btnPressed or hovered and c.btnHover or c.btnNormal)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)

        local img = imagePath and self.theme:getImage(imagePath) or nil
        if img then
            local iw, ih = img:getDimensions()
            local pad = options.iconPad or 4
            local availW = max(1, r.w - pad * 2)
            local availH = max(1, r.h - pad * 2)
            local s = min(availW / max(1, iw), availH / max(1, ih))
            local dw = iw * s
            local dh = ih * s
            local dx = r.x + (r.w - dw) * 0.5
            local dy = r.y + (r.h - dh) * 0.5 + (pressed and 1 or 0)
            if disabled then
                love.graphics.setColor(0.55, 0.55, 0.55, 0.65)
            elseif options.tint then
                setColor(options.tint)
            else
                love.graphics.setColor(1, 1, 1, 1)
            end
            love.graphics.draw(img, dx, dy, 0, s, s)
        elseif options.fallbackLabel then
            local font = self.theme:getFont("body", options.fontSize or 11)
            if font and love.graphics.setFont then love.graphics.setFont(font) end
            setColor(disabled and c.textDisabled or c.text)
            if love.graphics.printf then
                love.graphics.printf(options.fallbackLabel, r.x + 2, r.y + floor((r.h - 16) * 0.5), r.w - 4, "center")
            else
                love.graphics.print(options.fallbackLabel, r.x + 4, r.y + 4)
            end
        end

        setColor(selected and c.borderGold or hovered and c.textGold or c.borderIron)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)

        if options.hotkey then
            local font = self.theme:getFont("mono", 10)
            if font and love.graphics.setFont then love.graphics.setFont(font) end
            setColor(c.textGold)
            love.graphics.print(options.hotkey, r.x + 3, r.y + 2)
        end
        if options.badge then
            local font = self.theme:getFont("bold", 10)
            if font and love.graphics.setFont then love.graphics.setFont(font) end
            setColor(c.text)
            local bw = measureTextWidth(font, options.badge)
            love.graphics.print(options.badge, r.x + r.w - bw - 3, r.y + r.h - 13)
        end
        love.graphics.pop()
    end

    return hovered, pressed
end

function Widgets:drawTabBar(idPrefix, r, tabs, activeId, onSelect)
    local count = #tabs
    if count == 0 then return end
    local cols = Layout.columns(r, count, 6)
    for i = 1, count do
        local tab = tabs[i]
        self:drawButton(idPrefix .. ":" .. tab.id, cols[i], tab.label, {
            selected = tab.id == activeId,
            fontSize = 13,
            onClick = function()
                if onSelect then onSelect(tab.id) end
            end,
        })
    end
end

function Widgets:drawCheckbox(id, r, label, checked, onToggle)
    local boxSize = min(20, r.h - 4)
    local hovered = Layout.contains(r, self.mouseX, self.mouseY)
    self:registerHitbox({
        id = id,
        rect = r,
        kind = "checkbox",
        onClick = function()
            if onToggle then onToggle(not checked) end
        end,
    })
    if hasGfx(self) then
        local c = self.theme.colors
        local by = r.y + floor((r.h - boxSize) * 0.5)
        love.graphics.push("all")
        setColor(hovered and c.btnHover or c.inputBg)
        love.graphics.rectangle("fill", r.x, by, boxSize, boxSize, 3, 3)
        setColor(hovered and c.borderGold or c.borderIron)
        love.graphics.rectangle("line", r.x, by, boxSize, boxSize, 3, 3)
        if checked then
            setColor(c.accent)
            love.graphics.rectangle("fill", r.x + 4, by + 4, boxSize - 8, boxSize - 8, 2, 2)
        end
        local font = self.theme:getFont("body", 13)
        if font and love.graphics.setFont then love.graphics.setFont(font) end
        setColor(c.text)
        love.graphics.print(label or "", r.x + boxSize + 10, r.y + floor((r.h - measureFontHeight(font)) * 0.5))
        love.graphics.pop()
    end
end

local function sliderValueFromX(r, x, minVal, maxVal, step)
    local t = (x - r.x) / max(1, r.w)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local v = minVal + t * (maxVal - minVal)
    if step and step > 0 then
        v = floor(v / step + 0.5) * step
        if v < minVal then v = minVal elseif v > maxVal then v = maxVal end
    end
    return v
end

function Widgets:drawSlider(id, r, value, minVal, maxVal, opts)
    local options = opts or {}
    local step = options.step
    local onChange = options.onChange
    local t = (value - minVal) / max(1e-6, maxVal - minVal)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local hovered = Layout.contains(r, self.mouseX, self.mouseY)

    self:registerHitbox({
        id = id,
        rect = r,
        kind = "slider",
        minVal = minVal,
        maxVal = maxVal,
        step = step,
        onChange = onChange,
        onPress = function(px)
            self.activeSliderId = id
            local nextVal = sliderValueFromX(r, px, minVal, maxVal, step)
            if onChange then onChange(nextVal) end
        end,
    })

    if hasGfx(self) then
        local c = self.theme.colors
        local trackH = 8
        local ty = r.y + floor((r.h - trackH) * 0.5)
        local knobX = r.x + t * r.w
        love.graphics.push("all")
        setColor(c.scrollTrack)
        love.graphics.rectangle("fill", r.x, ty, r.w, trackH, 4, 4)
        setColor(c.accent)
        love.graphics.rectangle("fill", r.x, ty, max(0, knobX - r.x), trackH, 4, 4)
        setColor(hovered and c.textGold or c.borderIron)
        love.graphics.rectangle("line", r.x, ty, r.w, trackH, 4, 4)
        -- Handle
        setColor(self.activeSliderId == id and c.textGold or c.scrollThumb)
        love.graphics.rectangle("fill", knobX - 7, r.y + 3, 14, r.h - 6, 3, 3)
        setColor(c.borderOuter)
        love.graphics.rectangle("line", knobX - 7, r.y + 3, 14, r.h - 6, 3, 3)
        love.graphics.pop()
    end
end

function Widgets:drawStepper(idPrefix, r, label, valueLabel, onPrev, onNext)
    local btnW = min(30, floor(r.h))
    local labelW = floor(r.w * 0.44)
    local valW = max(40, r.w - labelW - btnW * 2 - 12)
    if hasGfx(self) then
        self:drawText(label, r.x, r.y + floor((r.h - 15) * 0.5), { color = self.theme.colors.textMuted, fontSize = 13 })
    end
    local prevR = Layout.rect(r.x + labelW, r.y + 1, btnW, r.h - 2)
    local valR = Layout.rect(prevR.x + btnW + 4, r.y + 1, valW, r.h - 2)
    local nextR = Layout.rect(valR.x + valW + 4, r.y + 1, btnW, r.h - 2)
    self:drawButton(idPrefix .. ":prev", prevR, "<", { onClick = onPrev, fontSize = 13 })
    if hasGfx(self) then
        local c = self.theme.colors
        love.graphics.push("all")
        setColor(c.inputBg)
        love.graphics.rectangle("fill", valR.x, valR.y, valR.w, valR.h, 3, 3)
        setColor(c.borderIron)
        love.graphics.rectangle("line", valR.x, valR.y, valR.w, valR.h, 3, 3)
        local font = self.theme:getFont("body", 13)
        if font and love.graphics.setFont then love.graphics.setFont(font) end
        setColor(c.text)
        if love.graphics.printf then
            love.graphics.printf(tostring(valueLabel or ""), valR.x + 4, valR.y + floor((valR.h - measureFontHeight(font)) * 0.5), valR.w - 8, "center")
        end
        love.graphics.pop()
    end
    self:drawButton(idPrefix .. ":next", nextR, ">", { onClick = onNext, fontSize = 13 })
end

function Widgets:drawTextInput(id, r, text, opts)
    local options = opts or {}
    local focused = self.focusedInputId == id
    local onChange = options.onChange
    local onSubmit = options.onSubmit
    local maxLen = options.maxLen or 40

    self:registerHitbox({
        id = id,
        rect = r,
        kind = "text_input",
        onClick = function()
            self:setFocus(id, {
                text = text or "",
                maxLen = maxLen,
                onChange = onChange,
                onSubmit = onSubmit,
                filter = options.filter,
            })
        end,
    })

    if hasGfx(self) then
        local c = self.theme.colors
        love.graphics.push("all")
        setColor(c.inputBg)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 3, 3)
        setColor(focused and c.borderGold or c.borderIron)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 3, 3)
        local font = self.theme:getFont("body", options.fontSize or 13)
        if font and love.graphics.setFont then love.graphics.setFont(font) end
        local showText = text or ""
        if showText == "" and not focused and options.placeholder then
            setColor(c.textMuted)
            showText = options.placeholder
        else
            setColor(c.text)
            if focused then
                showText = showText .. "|"
            end
        end
        love.graphics.print(showText, r.x + 8, r.y + floor((r.h - measureFontHeight(font)) * 0.5))
        love.graphics.pop()
    end
    return focused
end

function Widgets:drawScrollList(id, r, items, opts)
    local options = opts or {}
    local rowH = options.rowH or 34
    local gap = options.gap or 3
    local stride = rowH + gap
    local contentH = max(0, #items * stride - gap)
    local maxScroll = max(0, contentH - r.h + 8)
    local offset = self:setScrollOffset(id, self.scrollOffsets[id] or 0, maxScroll)

    self.scrollBoxes[#self.scrollBoxes + 1] = {
        id = id,
        rect = r,
        maxScroll = maxScroll,
        step = stride,
    }

    local prevScissor
    if hasGfx(self) then
        local c = self.theme.colors
        love.graphics.push("all")
        setColor(c.inputBg)
        love.graphics.rectangle("fill", r.x, r.y, r.w, r.h, 4, 4)
        setColor(c.borderIron)
        love.graphics.rectangle("line", r.x, r.y, r.w, r.h, 4, 4)
        love.graphics.pop()
        if love.graphics.getScissor and love.graphics.setScissor then
            prevScissor = { love.graphics.getScissor() }
            love.graphics.setScissor(r.x + 2, r.y + 2, max(0, r.w - 4), max(0, r.h - 4))
        end
    end

    local selectedKey = options.selectedKey
    local innerW = r.w - (maxScroll > 0 and 16 or 8)
    for i = 1, #items do
        local item = items[i]
        local ry = r.y + 4 + (i - 1) * stride - offset
        if ry + rowH >= r.y and ry <= r.y + r.h then
            local rowR = Layout.rect(r.x + 4, ry, innerW, rowH)
            local isSel = selectedKey ~= nil and item.key == selectedKey
            local hovered = Layout.contains(rowR, self.mouseX, self.mouseY)
                and Layout.contains(r, self.mouseX, self.mouseY)
            local clippedTop = max(rowR.y, r.y + 2)
            local clippedBot = min(rowR.y + rowR.h, r.y + r.h - 2)
            if clippedBot > clippedTop then
                self:registerHitbox({
                    id = id .. ":row:" .. tostring(item.key or i),
                    rect = Layout.rect(rowR.x, clippedTop, rowR.w, clippedBot - clippedTop),
                    kind = "list_row",
                    tooltip = item.tooltip,
                    onClick = function()
                        if options.onSelect then options.onSelect(item, i) end
                    end,
                })
            end
            if hasGfx(self) then
                local c = self.theme.colors
                love.graphics.push("all")
                if isSel then
                    setColor(c.rowSelected)
                    love.graphics.rectangle("fill", rowR.x, rowR.y, rowR.w, rowR.h, 3, 3)
                    setColor(c.borderGold)
                    love.graphics.rectangle("line", rowR.x, rowR.y, rowR.w, rowR.h, 3, 3)
                elseif hovered then
                    setColor(c.rowHover)
                    love.graphics.rectangle("fill", rowR.x, rowR.y, rowR.w, rowR.h, 3, 3)
                end
                local font = self.theme:getFont("body", 13)
                if font and love.graphics.setFont then love.graphics.setFont(font) end
                setColor(isSel and c.textGold or c.text)
                love.graphics.print(item.label or tostring(item.key), rowR.x + 8, rowR.y + 4)
                if item.sublabel then
                    local sf = self.theme:getFont("body", 11)
                    if sf and love.graphics.setFont then love.graphics.setFont(sf) end
                    setColor(c.textMuted)
                    love.graphics.print(item.sublabel, rowR.x + 8, rowR.y + rowH - 15)
                end
                if item.rightText then
                    local rf = self.theme:getFont("mono", 12)
                    if rf and love.graphics.setFont then love.graphics.setFont(rf) end
                    setColor(isSel and c.textGold or c.textMuted)
                    local rw = measureTextWidth(rf, item.rightText)
                    love.graphics.print(item.rightText, rowR.x + rowR.w - rw - 8, rowR.y + floor((rowH - measureFontHeight(rf)) * 0.5))
                end
                love.graphics.pop()
            end
        end
    end

    if hasGfx(self) and prevScissor and love.graphics.setScissor then
        if prevScissor[1] then
            love.graphics.setScissor(prevScissor[1], prevScissor[2], prevScissor[3], prevScissor[4])
        else
            love.graphics.setScissor()
        end
    end

    if hasGfx(self) and maxScroll > 0 then
        local c = self.theme.colors
        local trackR = Layout.rect(r.x + r.w - 10, r.y + 4, 6, r.h - 8)
        local ratio = min(1, (r.h - 8) / max(1, contentH))
        local thumbH = max(18, floor(trackR.h * ratio))
        local thumbY = trackR.y + floor((offset / maxScroll) * max(0, trackR.h - thumbH))
        love.graphics.push("all")
        setColor(c.scrollTrack)
        love.graphics.rectangle("fill", trackR.x, trackR.y, trackR.w, trackR.h, 3, 3)
        setColor(c.scrollThumb)
        love.graphics.rectangle("fill", trackR.x, thumbY, trackR.w, thumbH, 3, 3)
        love.graphics.pop()
    end
end

function Widgets:drawTooltip(screenW, screenH)
    if not hasGfx(self) or not self.showTooltips or not self.tooltip or self.tooltip == "" then
        return
    end
    local font = self.theme:getFont("body", 12)
    local tw = 0
    local lines = {}
    for line in (self.tooltip .. "\n"):gmatch("([^\n]*)\n") do
        lines[#lines + 1] = line
        local lw = measureTextWidth(font, line)
        if lw > tw then tw = lw end
    end
    local fh = measureFontHeight(font)
    local bw = tw + 18
    local bh = #lines * (fh + 2) + 12
    local box = Layout.clampToViewport(Layout.rect(self.tooltipX, self.tooltipY, bw, bh), screenW, screenH, 6)
    local c = self.theme.colors
    love.graphics.push("all")
    setColor(c.tooltipBg)
    love.graphics.rectangle("fill", box.x, box.y, box.w, box.h, 4, 4)
    setColor(c.borderGold, 0.85)
    love.graphics.rectangle("line", box.x, box.y, box.w, box.h, 4, 4)
    if font and love.graphics.setFont then love.graphics.setFont(font) end
    setColor(c.text)
    for i = 1, #lines do
        love.graphics.print(lines[i], box.x + 9, box.y + 6 + (i - 1) * (fh + 2))
    end
    love.graphics.pop()
end

function Widgets:handleMousePressed(x, y, button)
    self.mouseX = x
    self.mouseY = y
    if button == 1 then
        self.mouseDown = true
    end
    local hb = self:findTopHitbox(x, y)
    if not hb then
        if button == 1 then
            self:clearFocus()
        end
        return false
    end
    if hb.kind ~= "text_input" and button == 1 then
        self:clearFocus()
    end
    if button == 1 then
        self.pressedId = hb.id
        if hb.onPress then
            hb.onPress(x, y)
        end
    end
    return true
end

function Widgets:handleMouseMoved(x, y)
    self.mouseX = x
    self.mouseY = y
    if self.activeSliderId then
        for i = #self.hitboxes, 1, -1 do
            local hb = self.hitboxes[i]
            if hb.id == self.activeSliderId and hb.kind == "slider" then
                local nextVal = sliderValueFromX(hb.rect, x, hb.minVal, hb.maxVal, hb.step)
                if hb.onChange then hb.onChange(nextVal) end
                return true
            end
        end
    end
    return false
end

function Widgets:handleMouseReleased(x, y, button)
    self.mouseX = x
    self.mouseY = y
    if button ~= 1 then
        return false
    end
    self.mouseDown = false
    if self.activeSliderId then
        self.activeSliderId = nil
        self.pressedId = nil
        return true
    end
    local prevPressed = self.pressedId
    self.pressedId = nil
    local hb = self:findTopHitbox(x, y)
    if hb and prevPressed == hb.id and hb.onClick then
        hb.onClick(x, y)
        return true
    end
    return hb ~= nil
end

function Widgets:handleWheelMoved(_dx, dy)
    if not dy or dy == 0 then
        return false
    end
    for i = #self.scrollBoxes, 1, -1 do
        local sb = self.scrollBoxes[i]
        if Layout.contains(sb.rect, self.mouseX, self.mouseY) then
            local cur = self.scrollOffsets[sb.id] or 0
            self:setScrollOffset(sb.id, cur - dy * sb.step, sb.maxScroll)
            return true
        end
    end
    return false
end

function Widgets:handleKeyPressed(key)
    local st = self.focusedInputState
    if not self.focusedInputId or not st then
        return false
    end
    if key == "backspace" then
        local txt = st.text or ""
        if #txt > 0 then
            st.text = txt:sub(1, #txt - 1)
            if st.onChange then st.onChange(st.text) end
        end
        return true
    elseif key == "return" or key == "kpenter" then
        local submit = st.onSubmit
        local txt = st.text or ""
        self:clearFocus()
        if submit then submit(txt) end
        return true
    elseif key == "escape" then
        self:clearFocus()
        return true
    end
    return true -- Keep typing keys swallowed while editing text input
end

function Widgets:handleTextInput(text)
    local st = self.focusedInputState
    if not self.focusedInputId or not st or type(text) ~= "string" then
        return false
    end
    local cur = st.text or ""
    if #cur >= (st.maxLen or 40) then
        return true
    end
    if st.filter and not text:match(st.filter) then
        return true
    end
    st.text = cur .. text
    if st.onChange then st.onChange(st.text) end
    return true
end

return Widgets
