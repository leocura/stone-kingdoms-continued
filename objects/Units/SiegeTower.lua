local SiegeEngine = require("objects.Units.SiegeEngine")
local an = require("objects.Animations.SiegeTower")

local SiegeTower = _G.class("SiegeTower", SiegeEngine)

SiegeTower.static.ATTACK_SOUNDS = { _G.fx["woodhit_01"], _G.fx["ramhit_01"] }
SiegeTower.static.ANIMATIONS = an
SiegeTower.static.WALK_ANIM = "body_tower_bottom_move"
SiegeTower.static.IDLE_ANIM = "body_tower_idle_stand"
SiegeTower.static.ATTACK_ANIMS = { "body_tower_top_door" }
SiegeTower.static.DIE_ANIM = "body_tower_top_destroyed"

local CARDINAL_MAP = {
    n = "n", north = "n", ne = "n", northeast = "n",
    e = "e", east = "e", se = "e", southeast = "e",
    s = "s", south = "s", sw = "s", southwest = "s",
    w = "w", west = "w", nw = "w", northwest = "w",
}

function SiegeTower:initialize(gx, gy, faction, options)
    SiegeEngine.initialize(self, gx, gy, "SiegeTower", faction, options)
    self.offsetY = -36
    self.offsetX = -18
    self.bridgeDeployed = false
end

function SiegeTower:deployBridge()
    self.bridgeDeployed = true
    local card = CARDINAL_MAP[self.moveDir or "south"] or "s"
    self.bridgeQuadKey = "body_tower_top_door_open_" .. card
    if _G.playSfx and _G.fx and _G.fx["ladder_04"] then
        _G.playSfx(self, _G.fx["ladder_04"])
    end
    return self.bridgeQuadKey
end

function SiegeTower:retractBridge()
    self.bridgeDeployed = false
    self.bridgeQuadKey = nil
end

function SiegeTower:performMeleeAttack(target)
    if not self.bridgeDeployed then
        self:deployBridge()
    end
    return SiegeEngine.performMeleeAttack(self, target)
end

function SiegeTower:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_tower_bottom_move", 0.12, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function SiegeTower:load(data)
    SiegeEngine.load(self, data)
    if self.bridgeDeployed then
        local card = CARDINAL_MAP[self.moveDir or "south"] or "s"
        self.bridgeQuadKey = "body_tower_top_door_open_" .. card
    end
end

function SiegeTower:serialize()
    return SiegeEngine.serialize(self)
end

return SiegeTower
