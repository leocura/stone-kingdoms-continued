local b = require 'busted'
local assert = require 'luassert'

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local Events = require("objects.Enums.Events")
local Resources = require("objects.Enums.Resources")
local FOOD = require("objects.Enums.Food")
local WEAPON = require("objects.Enums.Weapon")
local StockpileController = require("objects.Controllers.StockpileController")
local FoodController = require("objects.Controllers.FoodController")
local WeaponController = require("objects.Controllers.WeaponController")

local function createFakeStore(stateTable, notFullTable, controllerPiles, maxPerPile)
    local store = { piles = {} }
    function store:store(item)
        for _, pile in ipairs(self.piles) do
            if pile.type == item and pile.quantity < maxPerPile then
                pile.quantity = pile.quantity + 1
                stateTable[item] = (stateTable[item] or 0) + 1
                if pile.quantity == maxPerPile then
                    notFullTable[item] = notFullTable[item] - 1
                end
                return true
            end
        end
        if #self.piles < 1 then
            local pile = {
                type = item,
                quantity = 1,
                id = { parent = self }
            }
            self.piles[#self.piles + 1] = pile
            controllerPiles[item][#controllerPiles[item] + 1] = pile
            pile.key = #controllerPiles[item]
            stateTable[item] = (stateTable[item] or 0) + 1
            notFullTable[item] = (notFullTable[item] or 0) + (maxPerPile > 1 and 1 or 0)
            return true
        end
        return false
    end

    function store:take(item, from)
        if from and from.type == item and from.quantity > 0 then
            if from.quantity == maxPerPile then
                notFullTable[item] = notFullTable[item] + 1
            end
            from.quantity = from.quantity - 1
            stateTable[item] = stateTable[item] - 1
            if from.quantity == 0 then
                table.remove(controllerPiles[item], from.key)
                notFullTable[item] = notFullTable[item] - 1
                from.type = nil
            end
            return true
        end
        return false
    end

    return store
end

local function makeState()
    local state = {
        resources = {},
        food = {},
        weapons = {},
        notFullStockpiles = {},
        notFullFoods = {},
        notFullArmoury = {}
    }
    for _, v in pairs(Resources) do
        state.resources[v] = 0
        state.notFullStockpiles[v] = 0
    end
    for _, v in pairs(FOOD) do
        state.food[v] = 0
        state.notFullFoods[v] = 0
    end
    for _, v in pairs(WEAPON) do
        state.weapons[v] = 0
        state.notFullArmoury[v] = 0
    end
    return state
end

local function recordEvents(eventName)
    local recorded = {}
    local handler = function(payload)
        recorded[#recorded + 1] = { payload = payload }
    end
    _G.bus.on(eventName, handler)
    return recorded, function()
        _G.bus.off(eventName, handler)
    end
end

-- =======================================================================--
describe("StockpileController", function()
    local controller
    local prevState
    local takeEvents, offTake
    local storeEvents, offStore

    before_each(function()
        prevState = _G.state
        _G.state = makeState()
        controller = StockpileController.class:new()
        takeEvents, offTake = recordEvents(Events.OnResourceTake)
        storeEvents, offStore = recordEvents(Events.OnResourceStore)
    end)

    after_each(function()
        offTake()
        offStore()
        _G.state = prevState
    end)

    it("takes exact amount and emits OnResourceTake per unit", function()
        controller.list[1] = createFakeStore(
            _G.state.resources, _G.state.notFullStockpiles, controller.resources, 5)
        assert.is_true(controller:store(Resources.wood, 3))
        assert.are.equal(3, _G.state.resources.wood)
        assert.are.equal(3, #storeEvents)

        assert.is_true(controller:take(Resources.wood, 3))
        assert.are.equal(0, _G.state.resources.wood)
        assert.are.equal(3, #takeEvents)
        for i = 1, 3 do
            assert.are.equal(Resources.wood, takeEvents[i].payload)
        end
    end)

    it("fails atomically when stock is insufficient", function()
        controller.list[1] = createFakeStore(
            _G.state.resources, _G.state.notFullStockpiles, controller.resources, 5)
        assert.is_true(controller:store(Resources.wood, 2))

        assert.is_false(controller:take(Resources.wood, 3))
        assert.are.equal(2, _G.state.resources.wood)
        assert.are.equal(0, #takeEvents)
    end)

    it("returns true with no side effects for amount <= 0", function()
        controller.list[1] = createFakeStore(
            _G.state.resources, _G.state.notFullStockpiles, controller.resources, 5)
        assert.is_true(controller:store(Resources.wood, 2))
        assert.is_true(controller:store(Resources.wood, 0))
        assert.are.equal(2, _G.state.resources.wood)
        assert.are.equal(2, #storeEvents)

        assert.is_true(controller:take(Resources.wood, 0))
        assert.is_true(controller:take(Resources.wood, -2))
        assert.are.equal(2, _G.state.resources.wood)
        assert.are.equal(0, #takeEvents)
    end)

    it("returns false when storage fills mid-loop during bulk store", function()
        controller.list[1] = createFakeStore(
            _G.state.resources, _G.state.notFullStockpiles, controller.resources, 2)
        assert.is_false(controller:store(Resources.stone, 3))
        assert.are.equal(2, _G.state.resources.stone)
        assert.are.equal(2, #storeEvents)
        for i = 1, 2 do
            assert.are.equal(Resources.stone, storeEvents[i].payload)
        end
    end)
end)

-- =======================================================================--
describe("FoodController", function()
    local controller
    local prevState
    local takeEvents, offTake
    local storeEvents, offStore

    before_each(function()
        prevState = _G.state
        _G.state = makeState()
        controller = FoodController.class:new()
        takeEvents, offTake = recordEvents(Events.OnFoodTake)
        storeEvents, offStore = recordEvents(Events.OnFoodStore)
    end)

    after_each(function()
        offTake()
        offStore()
        _G.state = prevState
    end)

    it("emits actual FOOD enum payload for random take(nil, 1)", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        assert.is_true(controller:store(FOOD.bread, 2))

        assert.is_true(controller:take(nil, 1))
        assert.are.equal(1, _G.state.food.bread)
        assert.are.equal(1, #takeEvents)
        assert.are.equal(FOOD.bread, takeEvents[1].payload)
    end)

    it("takes across multiple food types when food is nil", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        controller.list[2] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        assert.is_true(controller:store(FOOD.bread, 1))
        assert.is_true(controller:store(FOOD.apples, 1))

        assert.is_true(controller:take(nil, 2))
        assert.are.equal(0, _G.state.food.bread)
        assert.are.equal(0, _G.state.food.apples)
        assert.are.equal(2, #takeEvents)
        for i = 1, 2 do
            assert.is_not_nil(takeEvents[i].payload)
        end
    end)

    it("fails atomically for random take when total stock is insufficient", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        assert.is_true(controller:store(FOOD.cheese, 2))

        assert.is_false(controller:take(nil, 3))
        assert.are.equal(2, _G.state.food.cheese)
        assert.are.equal(0, #takeEvents)
    end)

    it("emits OnFoodTake with FOOD[food] for typed take and returns boolean", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        assert.is_true(controller:store(FOOD.meat, 3))

        assert.is_false(controller:take(FOOD.meat, 4))
        assert.are.equal(3, _G.state.food.meat)
        assert.are.equal(0, #takeEvents)

        assert.is_true(controller:take(FOOD.meat, 2))
        assert.are.equal(1, _G.state.food.meat)
        assert.are.equal(2, #takeEvents)
        assert.are.equal(FOOD.meat, takeEvents[1].payload)
        assert.are.equal(FOOD.meat, takeEvents[2].payload)
    end)

    it("returns true with no side effects for amount <= 0", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 5)
        assert.is_true(controller:store(FOOD.apples, 1))
        assert.is_true(controller:store(FOOD.apples, 0))
        assert.is_true(controller:take(FOOD.apples, 0))
        assert.is_true(controller:take(nil, 0))
        assert.are.equal(1, _G.state.food.apples)
        assert.are.equal(1, #storeEvents)
        assert.are.equal(0, #takeEvents)
    end)

    it("returns false when storage fills mid-loop during bulk store", function()
        controller.list[1] = createFakeStore(
            _G.state.food, _G.state.notFullFoods, controller.food, 2)
        assert.is_false(controller:store(FOOD.bread, 3))
        assert.are.equal(2, _G.state.food.bread)
        assert.are.equal(2, #storeEvents)
    end)
end)

-- =======================================================================--
describe("WeaponController", function()
    local controller
    local prevState
    local takeEvents, offTake
    local storeEvents, offStore

    before_each(function()
        prevState = _G.state
        _G.state = makeState()
        controller = WeaponController.class:new()
        takeEvents, offTake = recordEvents(Events.OnWeaponTake)
        storeEvents, offStore = recordEvents(Events.OnWeaponStore)
    end)

    after_each(function()
        offTake()
        offStore()
        _G.state = prevState
    end)

    it("takes exact amount and emits OnWeaponTake per unit", function()
        controller.list[1] = createFakeStore(
            _G.state.weapons, _G.state.notFullArmoury, controller.weapons, 5)
        assert.is_true(controller:store(WEAPON.sword, 3))
        assert.are.equal(3, _G.state.weapons.sword)
        assert.are.equal(3, #storeEvents)

        assert.is_true(controller:take(WEAPON.sword, 2))
        assert.are.equal(1, _G.state.weapons.sword)
        assert.are.equal(2, #takeEvents)
        assert.are.equal(WEAPON.sword, takeEvents[1].payload)
        assert.are.equal(WEAPON.sword, takeEvents[2].payload)
    end)

    it("fails atomically when stock is insufficient", function()
        controller.list[1] = createFakeStore(
            _G.state.weapons, _G.state.notFullArmoury, controller.weapons, 5)
        assert.is_true(controller:store(WEAPON.bow, 2))

        assert.is_false(controller:take(WEAPON.bow, 3))
        assert.are.equal(2, _G.state.weapons.bow)
        assert.are.equal(0, #takeEvents)
    end)

    it("returns true with no side effects for amount <= 0", function()
        controller.list[1] = createFakeStore(
            _G.state.weapons, _G.state.notFullArmoury, controller.weapons, 5)
        assert.is_true(controller:store(WEAPON.spear, 1))
        assert.is_true(controller:store(WEAPON.spear, 0))
        assert.is_true(controller:take(WEAPON.spear, 0))
        assert.is_true(controller:take(WEAPON.spear, -1))
        assert.are.equal(1, _G.state.weapons.spear)
        assert.are.equal(1, #storeEvents)
        assert.are.equal(0, #takeEvents)
    end)

    it("returns false when storage fills mid-loop during bulk store", function()
        controller.list[1] = createFakeStore(
            _G.state.weapons, _G.state.notFullArmoury, controller.weapons, 2)
        assert.is_false(controller:store(WEAPON.mace, 3))
        assert.are.equal(2, _G.state.weapons.mace)
        assert.are.equal(2, #storeEvents)
        for i = 1, 2 do
            assert.are.equal(WEAPON.mace, storeEvents[i].payload)
        end
    end)
end)
-- =======================================================================--
