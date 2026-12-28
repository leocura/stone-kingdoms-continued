local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Knight")

local Knight = _G.class("Knight", Soldier)

Knight.static.SELECTED_SOUNDS = {
    _G.fx["Swordsman_Selected_1"], _G.fx["Swordsman_Selected_2"], _G.fx["Swordsman_Selected_3"],
    _G.fx["Swordsman_Selected_4"], _G.fx["Swordsman_Selected_5"], _G.fx["Swordsman_Selected_6"],
}
Knight.static.MOVE_SOUNDS = { _G.fx["Swordsman_Move_1"], _G.fx["Swordsman_Move_2"], _G.fx["Swordsman_Move_3"] }
Knight.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Swordsman_Move_Inaccessible"]
Knight.static.ATTACK_SOUNDS = {
    _G.fx["swordbasic_01"], _G.fx["swordbasic_02"],
    _G.fx["swclang1"], _G.fx["swclang2"], _G.fx["swclang3"],
    _G.fx["swhit1"], _G.fx["swhit3"],
}
Knight.static.CHARGE_SOUNDS = {
    _G.fx["armycharge1"], _G.fx["armycharge2"],
    _G.fx["whinny_m_01"], _G.fx["whinny_s_02"],
}
Knight.static.MOUNT_MOVE_SFX = {
    _G.fx["trot_mult_01"], _G.fx["trot_mult_02"], _G.fx["trot_sing_01"],
}
Knight.static.DEATH_SOUNDS = {
    _G.fx["horsedie_01"], _G.fx["horsedie_02"], _G.fx["horsedie_03"],
    _G.fx["swdth_01"], _G.fx["swdth_02"], _G.fx["swdth_03"],
}
Knight.static.ANIMATIONS = an
Knight.static.WALK_ANIM = "body_knight_walk"
Knight.static.IDLE_ANIM = "body_knight_idle_stand"
Knight.static.ATTACK_ANIMS = { "body_knight_top_attack", "body_knight_top_attack_2" }
Knight.static.DIE_ANIM = "body_knight_die"

function Knight:canClimb()
    return false
end

function Knight:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Knight", faction)
    self.count = 1
    self.offsetY = -12
    self.offsetX = -8
    self.animated = true
end

function Knight:load(data)
    Soldier.load(self, data)
end

function Knight:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_knight_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Knight:serialize()
    return Soldier.serialize(self)
end

return Knight
