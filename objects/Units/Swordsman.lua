local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Swordsman")

local Swordsman = _G.class("Swordsman", Soldier)

Swordsman.static.SELECTED_SOUNDS = { _G.fx["Swordsman_Selected_1"], _G.fx["Swordsman_Selected_2"], _G.fx["Swordsman_Selected_3"], _G.fx["Swordsman_Selected_4"], _G.fx["Swordsman_Selected_5"], _G.fx["Swordsman_Selected_6"] }
Swordsman.static.MOVE_SOUNDS = { _G.fx["Swordsman_Move_1"], _G.fx["Swordsman_Move_2"], _G.fx["Swordsman_Move_3"] }
Swordsman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Swordsman_Move_Inaccessible"]
Swordsman.static.ATTACK_SOUNDS = { _G.fx["swordbasic_01"], _G.fx["swordbasic_02"] }
Swordsman.static.DEATH_SOUNDS = { _G.fx["swdth_01"], _G.fx["swdth_02"], _G.fx["swdth_03"] }
Swordsman.static.ANIMATIONS = an
Swordsman.static.WALK_ANIM = "body_swordsman_walk"
Swordsman.static.IDLE_ANIM = "body_swordsman_idle_stand"
Swordsman.static.ATTACK_ANIMS = { "body_swordsman_attack_1", "body_swordsman_attack_2" }
Swordsman.static.DIE_ANIM = "body_swordsman_die"

function Swordsman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Swordsman", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Swordsman:load(data)
    Soldier.load(self, data)
end

function Swordsman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_swordsman_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Swordsman:serialize()
    return Soldier.serialize(self)
end

return Swordsman
