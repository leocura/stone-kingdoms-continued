local FoodController = _G.class('FoodController')
local FOOD = require("objects.Enums.Food")
local Events = require("objects.Enums.Events")

---Initializes the Food Controller by assigning variables.
function FoodController:initialize()
    self.list = {}
    self.food = {}

    for _, v in pairs(FOOD) do
        self.food[v] = {}
    end

    self.nodeList = {}
end

---Counts the amount of food consumed and returns that value.
---@return number foods returns the amount of food consumed.
function FoodController:foodsConsumed()
    local foods = 0
    for _, v in pairs(self.food) do
        if next(v) then foods = foods + 1 end
    end
    return foods
end

---Stores one or more units of food inside available granaries.
---@param food string name of the food.
---@param amount? number amount of food to store (defaults to 1).
---@return boolean true if all units were stored (or amount <= 0); false if storage filled before completing.
function FoodController:store(food, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    for _ = 1, amount do
        local stored = false
        if _G.state.notFullFoods[food] < 1 then
            for _, v in ipairs(self.list) do
                if v:store(food) then
                    _G.bus.emit(Events.OnFoodStore, FOOD[food])
                    stored = true
                    break
                end
            end
        else
            local pile = self.food[food][#self.food[food]]
            if pile and pile.id.parent:store(food) then
                _G.bus.emit(Events.OnFoodStore, FOOD[food])
                stored = true
            end
        end
        if not stored then
            return false
        end
    end
    return true
end

---Atomically takes food from the foodpile.
---@param food? string Food type. If not provided, takes across available food types.
---@param amount? number Amount of food taken. If not provided, takes only one food.
---@return boolean true if all units were taken (or amount <= 0); false with no side effects if insufficient stock.
function FoodController:take(food, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    if not food then
        local totalAvailable = 0
        local pileAvailable = 0
        local hasQuantities = false
        for foodType, foodPile in pairs(self.food) do
            totalAvailable = totalAvailable + (_G.state.food[foodType] or 0)
            for idx = 1, #foodPile do
                local pile = foodPile[idx]
                if pile and type(pile.quantity) == "number" then
                    hasQuantities = true
                    pileAvailable = pileAvailable + pile.quantity
                end
            end
        end
        if totalAvailable < amount or (hasQuantities and pileAvailable < amount) then
            return false
        end
        local takenFood = 0
        while takenFood < amount do
            local tookAny = false
            for foodType, foodPile in pairs(self.food) do
                if takenFood == amount then
                    return true
                end
                if next(foodPile) ~= nil then
                    takenFood = takenFood + 1
                    foodPile[#foodPile].id.parent:take(foodType, foodPile[#foodPile])
                    _G.bus.emit(Events.OnFoodTake, FOOD[foodType])
                    tookAny = true
                end
            end
            if not tookAny then
                return false
            end
        end
        return true
    else
        if (_G.state.food[food] or 0) < amount then
            return false
        end
        local foodPile = self.food[food]
        if not foodPile or next(foodPile) == nil then
            return false
        end
        local pileAvailable = 0
        local hasQuantities = false
        for idx = 1, #foodPile do
            local pile = foodPile[idx]
            if pile and type(pile.quantity) == "number" then
                hasQuantities = true
                pileAvailable = pileAvailable + pile.quantity
            end
        end
        if hasQuantities and pileAvailable < amount then
            return false
        end
        for _ = 1, amount do
            if not foodPile or next(foodPile) == nil then
                return false
            end
            foodPile[#foodPile].id.parent:take(food, foodPile[#foodPile])
            _G.bus.emit(Events.OnFoodTake, FOOD[food])
        end
        return true
    end
end

function FoodController:serialize()
    local data = {}
    data.nodeList = self.nodeList
    local granaryList = {}
    for _, v in ipairs(self.list) do
        granaryList[#granaryList + 1] = _G.state:serializeObject(v)
    end
    data.granaryList = granaryList
    return data
end

local SchemaDeserialize = require("objects.SchemaDeserialize")
local FOOD_SCHEMA = {
    nodeList = { type = "table", default = function() return {} end },
}

function FoodController:deserialize(data)
    SchemaDeserialize.apply(self, type(data) == "table" and data or {}, FOOD_SCHEMA)
    local cleanNodes = {}
    for _, node in ipairs(self.nodeList) do
        if type(node) == "table"
            and SchemaDeserialize.isFiniteNumber(node.gx)
            and SchemaDeserialize.isFiniteNumber(node.gy) then
            cleanNodes[#cleanNodes + 1] = node
        end
    end
    self.nodeList = cleanNodes

    self.list = {}
    if type(data) == "table" and type(data.granaryList) == "table" and _G.state and _G.state.dereferenceObject then
        for _, v in ipairs(data.granaryList) do
            if v ~= nil then
                local ok, granary = pcall(_G.state.dereferenceObject, _G.state, v)
                if ok and type(granary) == "table" then
                    self.list[#self.list + 1] = granary
                end
            end
        end
    end
    self.food = {}
    for _, v in pairs(FOOD) do
        self.food[v] = {}
    end
    for _, granary in ipairs(self.list) do
        if type(granary.foodpile) == "table" then
            for _, pile in ipairs(granary.foodpile) do
                if type(pile) == "table"
                    and type(pile.type) == "string"
                    and self.food[pile.type] ~= nil
                    and SchemaDeserialize.isFiniteNumber(pile.quantity)
                    and pile.quantity > 0
                    and pile.key ~= nil then
                    self.food[pile.type][pile.key] = pile
                end
            end
        end
    end
end

return FoodController:new()
