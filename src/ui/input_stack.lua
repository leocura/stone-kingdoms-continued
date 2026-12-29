-- LIFO UIInputStack: single source of input routing priority and Escape unwinding.
-- Priority (bottom -> top): camera -> world_selection -> active_tool -> hud/action_bar -> overlay -> modal.
-- Zero _G access.

local UIInputStack = {}
UIInputStack.__index = UIInputStack

---@return table
function UIInputStack.new()
    return setmetatable({
        layers = {},
    }, UIInputStack)
end

local function findIndex(self, id)
    local layers = self.layers
    for i = #layers, 1, -1 do
        if layers[i].id == id then
            return i
        end
    end
    return nil
end

---Pushes a layer onto the top of the LIFO stack. If a layer with the same id exists, moves/replaces it on top.
---@param layer table { id, kind, modal, cancelPop, onMousePressed, onMouseReleased, onMouseMoved, onWheelMoved, onKeyPressed, onTextInput, onCancel, onPop }
---@return table layer
function UIInputStack:push(layer)
    if type(layer) ~= "table" or type(layer.id) ~= "string" or layer.id == "" then
        error("UIInputStack:push requires a layer table with a non-empty string id", 2)
    end
    local idx = findIndex(self, layer.id)
    if idx then
        table.remove(self.layers, idx)
    end
    self.layers[#self.layers + 1] = layer
    return layer
end

---Pops the top layer, or removes a specific layer by id if provided.
---@param id? string
---@return table|nil popped
function UIInputStack:pop(id)
    local layers = self.layers
    if #layers == 0 then
        return nil
    end
    local idx
    if id ~= nil then
        idx = findIndex(self, id)
    else
        idx = #layers
    end
    if not idx then
        return nil
    end
    local popped = table.remove(layers, idx)
    if popped and popped.onPop then
        popped.onPop(popped)
    end
    return popped
end

function UIInputStack:remove(id)
    return self:pop(id)
end

function UIInputStack:top()
    return self.layers[#self.layers]
end

function UIInputStack:get(id)
    local idx = findIndex(self, id)
    return idx and self.layers[idx] or nil
end

function UIInputStack:has(id)
    return findIndex(self, id) ~= nil
end

function UIInputStack:count()
    return #self.layers
end

function UIInputStack:hasModal()
    local layers = self.layers
    for i = #layers, 1, -1 do
        if layers[i].modal then
            return true
        end
    end
    return false
end

function UIInputStack:getIds()
    local out = {}
    for i = 1, #self.layers do
        out[i] = self.layers[i].id
    end
    return out
end

function UIInputStack:clear()
    while #self.layers > 0 do
        self:pop()
    end
end

function UIInputStack:mousepressed(x, y, button, istouch, presses)
    local layers = self.layers
    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onMousePressed and layer.onMousePressed(x, y, button, istouch, presses) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

function UIInputStack:mousereleased(x, y, button, istouch, presses)
    local layers = self.layers
    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onMouseReleased and layer.onMouseReleased(x, y, button, istouch, presses) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

function UIInputStack:mousemoved(x, y, dx, dy, istouch)
    local layers = self.layers
    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onMouseMoved and layer.onMouseMoved(x, y, dx, dy, istouch) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

function UIInputStack:wheelmoved(x, y)
    local layers = self.layers
    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onWheelMoved and layer.onWheelMoved(x, y) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

function UIInputStack:textinput(text)
    local layers = self.layers
    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onTextInput and layer.onTextInput(text) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

---Single-rule LIFO key routing and Escape cancellation.
---Exactly one layer handles or unwinds per Escape press.
function UIInputStack:keypressed(key, scancode, isRepeat)
    local layers = self.layers
    if key == "escape" then
        if isRepeat then
            return true, nil
        end
        for i = #layers, 1, -1 do
            local layer = layers[i]
            if layer then
                -- Give topmost layer a chance to consume Escape internally (e.g. closing text focus or hotkey capture).
                if layer.onKeyPressed and layer.onKeyPressed(key, scancode, isRepeat) then
                    return true, layer.id
                end
                if layer.onCancel then
                    local shouldPop = layer.onCancel(layer)
                    if shouldPop ~= false and findIndex(self, layer.id) ~= nil and layer.cancelPop ~= false then
                        self:pop(layer.id)
                    end
                    return true, layer.id
                end
                if layer.cancelPop ~= false then
                    self:pop(layer.id)
                    return true, layer.id
                end
                if layer.modal then
                    return true, layer.id
                end
            end
        end
        return false, nil
    end

    for i = #layers, 1, -1 do
        local layer = layers[i]
        if layer then
            if layer.onKeyPressed and layer.onKeyPressed(key, scancode, isRepeat) then
                return true, layer.id
            end
            if layer.modal then
                return true, layer.id
            end
        end
    end
    return false, nil
end

return UIInputStack
