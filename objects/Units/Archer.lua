local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Archer")

local Archer = _G.class("Archer", Soldier)

Archer.static.SELECTED_SOUNDS = { _G.fx["Archer_Selected_1"], _G.fx["Archer_Selected_2"], _G.fx["Archer_Selected_3"], _G.fx["Archer_Selected_4"], _G.fx["Archer_Selected_5"], _G.fx["Archer_Selected_6"] }
Archer.static.MOVE_SOUNDS = { _G.fx["Archer_Move_1"], _G.fx["Archer_Move_2"], _G.fx["Archer_Move_3"] }
Archer.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Archer_Move_Inaccessible"]
Archer.static.ATTACK_SOUNDS = { _G.fx["arrowshoot1 22k"] }
Archer.static.HIT_SOUNDS = { _G.fx["arrowbasic_01"], _G.fx["arrowbasic_02"] }
Archer.static.DEATH_SOUNDS = { _G.fx["arrwdth_01"], _G.fx["arrwdth_02"], _G.fx["arrwdth_03"], _G.fx["arrwdth_04"] }
Archer.static.ANIMATIONS = an
Archer.static.WALK_ANIM = "body_archer_walk"
Archer.static.IDLE_ANIM = "body_archer_idle_stand"
Archer.static.ATTACK_ANIMS = { "body_archer_attack_1", "body_archer_attack_2" }
Archer.static.DIE_ANIM = "body_archer_die"

function Archer:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Archer", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Archer:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_archer_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Archer:load(data)
    Soldier.load(self, data)
end

function Archer:serialize()
    return Soldier.serialize(self)
end

return Archer
