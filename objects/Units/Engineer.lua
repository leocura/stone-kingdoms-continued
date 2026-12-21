local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Engineer")

local Engineer = _G.class("Engineer", Soldier)

Engineer.static.SELECTED_SOUNDS = {
    _G.fx["Crossbowman_Selected_1"], _G.fx["Crossbowman_Selected_2"], _G.fx["Archer_Selected_1"],
}
Engineer.static.MOVE_SOUNDS = {
    _G.fx["Crossbowman_Move_1"], _G.fx["Crossbowman_Move_2"], _G.fx["Crossbowman_Move_3"],
}
Engineer.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Crossbowman_Move_Inaccessible"]
Engineer.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Engineer.static.DEATH_SOUNDS = { _G.fx["swdth_04"], _G.fx["swdth_05"] }
Engineer.static.ANIMATIONS = an
Engineer.static.WALK_ANIM = "body_siege_engineer_walk"
Engineer.static.IDLE_ANIM = "body_siege_engineer_idle_stand"
Engineer.static.ATTACK_ANIMS = {}
Engineer.static.DIE_ANIM = "body_siege_engineer_die"

function Engineer:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Engineer", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Engineer:load(data)
    Soldier.load(self, data)
end

function Engineer:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_siege_engineer_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Engineer:serialize()
    return Soldier.serialize(self)
end

return Engineer
