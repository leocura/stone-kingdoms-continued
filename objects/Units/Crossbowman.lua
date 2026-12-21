local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Crossbowman")

local Crossbowman = _G.class("Crossbowman", Soldier)

Crossbowman.static.SELECTED_SOUNDS = { _G.fx["Crossbowman_Selected_1"], _G.fx["Crossbowman_Selected_2"], _G.fx["Crossbowman_Selected_3"], _G.fx["Crossbowman_Selected_4"], _G.fx["Crossbowman_Selected_5"], _G.fx["Crossbowman_Selected_6"] }
Crossbowman.static.MOVE_SOUNDS = { _G.fx["Crossbowman_Move_1"], _G.fx["Crossbowman_Move_2"], _G.fx["Crossbowman_Move_3"] }
Crossbowman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Crossbowman_Move_Inaccessible"]
Crossbowman.static.ATTACK_SOUNDS = { _G.fx["cbow_01"], _G.fx["cbow_02"], _G.fx["cbow_03"] }
Crossbowman.static.HIT_SOUNDS = { _G.fx["arrowhit4 22k"], _G.fx["arrowstab_01"] }
Crossbowman.static.DEATH_SOUNDS = { _G.fx["arrwdth_01"], _G.fx["arrwdth_02"], _G.fx["arrwdth_03"], _G.fx["arrwdth_04"] }
Crossbowman.static.ANIMATIONS = an
Crossbowman.static.WALK_ANIM = "body_crossbowman_walk"
Crossbowman.static.IDLE_ANIM = "body_crossbowman_idle_stand"
Crossbowman.static.ATTACK_ANIMS = { "body_crossbowman_attack_1", "body_crossbowman_attack_2" }
Crossbowman.static.DIE_ANIM = "body_crossbowman_die"
Crossbowman.static.PROJECTILE_TYPE = "crossbow_bolt"

function Crossbowman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Crossbowman", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Crossbowman:load(data)
    Soldier.load(self, data)
end

function Crossbowman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_crossbowman_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Crossbowman:serialize()
    return Soldier.serialize(self)
end

return Crossbowman
