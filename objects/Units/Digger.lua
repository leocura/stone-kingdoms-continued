local Soldier = require("objects.Units.Soldier")
local Factions = require("objects.Enums.Factions")
local an = require("objects.Animations.Digger")

local Digger = _G.class("Digger", Soldier)

Digger.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Digger.static.DEATH_SOUNDS = { _G.fx["swdth_08"], _G.fx["swdth_09"] }
Digger.static.ANIMATIONS = an
Digger.static.WALK_ANIM = "body_tunnelor_walk"
Digger.static.IDLE_ANIM = "body_tunnelor_idle_stand"
Digger.static.ATTACK_ANIMS = { "body_tunnelor_attack" }
Digger.static.DIE_ANIM = "body_tunnelor_die"

function Digger:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Digger", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
    if self.faction == Factions.PLAYER and _G.selectedRecruitLocation then
        self.state = "Go to guild"
        self.pathState = "No path"
    end
end

function Digger:load(data)
    Soldier.load(self, data)
end

function Digger:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_tunnelor_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Digger:serialize()
    return Soldier.serialize(self)
end

return Digger
