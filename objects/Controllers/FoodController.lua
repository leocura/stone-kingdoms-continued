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
        for foodType in pairs(self.food) do
            totalAvailable = totalAvailable + (_G.state.food[foodType] or 0)
        end
        if totalAvailable < amount then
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

function FoodController:deserialize(data)
    self.nodeList = data.nodeList
    for _, v in ipairs(data.granaryList) do
        self.list[#self.list + 1] = _G.state:dereferenceObject(v)
    end
    self.food = {}
    for _, v in pairs(FOOD) do
        self.food[v] = {}
    end
    for _, granary in ipairs(self.list) do
        for _, pile in ipairs(granary.foodpile) do
            if pile.quantity > 0 then
                self.food[pile.type][pile.key] = pile
            end
        end
    end
end

return FoodController:new()
