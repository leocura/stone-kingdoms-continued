local tileQuads = require("objects.object_quads")
local Structure = require("objects.Structure")
local Object = require("objects.Object")

local MOAT_TILE_ASSET = "assets/tiles/generated/moat_trench_tile.png"

local function getDefenseController()
    if _G.DefenseController then
        return _G.DefenseController
    end
    local ok, dc = pcall(require, "objects.Controllers.DefenseController")
    if ok then
        _G.DefenseController = dc
        return dc
    end
    return nil
end

local Moat = _G.class("Moat", Structure)
Moat.static.WIDTH = 1
Moat.static.LENGTH = 1
Moat.static.HEIGHT = 0
Moat.static.DESTRUCTIBLE = true
Moat.static.TILE_ASSET = MOAT_TILE_ASSET

function Moat:initialize(gx, gy)
    Structure.initialize(self, gx, gy, "Moat")
    self.health = 100
    self.maxHealth = 100
    self.tile = tileQuads["empty"]
    self.tileAsset = MOAT_TILE_ASSET
    self.filled = false
    self:applyWalkability()
    self:register()
    Structure.render(self)
end

function Moat:applyWalkability()
    if _G.state and _G.state.map then
        if self.filled then
            _G.state.map:setWalkable(self.gx, self.gy, 0)
        else
            _G.state.map:setWalkable(self.gx, self.gy, 1)
            _G.state.map:setWalkingHeight(self.gx, self.gy, 0)
        end
    end
end

function Moat:register()
    local dc = getDefenseController()
    if dc and dc.registerMoat then
        dc:registerMoat(self)
    end
end

function Moat:unregister()
    local dc = getDefenseController()
    if dc and dc.unregisterMoat then
        dc:unregisterMoat(self)
    end
end

function Moat:fill()
    self.filled = true
    self:applyWalkability()
    self:unregister()
    if _G.playSfx and _G.fx and _G.fx["moatdig2"] then
        _G.playSfx(self, _G.fx["moatdig2"])
    end
    return true
end

function Moat:destroy()
    self:unregister()
    if _G.state and _G.state.map then
        _G.state.map:setWalkable(self.gx, self.gy, 0)
    end
    Structure.destroy(self)
end

function Moat:serialize()
    local data = {}
    local structData = Structure.serialize(self)
    for k, v in pairs(structData) do
        if type(v) ~= "function" and type(v) ~= "userdata" then
            data[k] = v
        end
    end
    data.filled = self.filled == true
    return data
end

function Moat:load(data)
    Object.deserialize(self, data)
    Structure.load(self, data)
    self.tile = tileQuads["empty"]
    self.tileAsset = MOAT_TILE_ASSET
    self.filled = data.filled == true
    self:applyWalkability()
    if not self.filled then
        self:register()
    end
    Structure.render(self)
end

function Moat.static:deserialize(data)
    local obj = self:allocate()
    obj:load(data)
    return obj
end

return Moat
