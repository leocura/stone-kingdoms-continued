local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Maceman")

local Maceman = _G.class("Maceman", Soldier)

Maceman.static.SELECTED_SOUNDS = { _G.fx["Maceman_Selected_1"], _G.fx["Maceman_Selected_2"], _G.fx["Maceman_Selected_3"], _G.fx["Maceman_Selected_4"], _G.fx["Maceman_Selected_5"], _G.fx["Maceman_Selected_6"] }
Maceman.static.MOVE_SOUNDS = { _G.fx["Maceman_Move_1"], _G.fx["Maceman_Move_2"], _G.fx["Maceman_Move_3"] }
Maceman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Maceman_Move_Inaccessible"]
Maceman.static.ATTACK_SOUNDS = { _G.fx["macebasic_01"], _G.fx["macebasic_02"], _G.fx["macebasic_03"] }
Maceman.static.DEATH_SOUNDS = { _G.fx["clubdth_01"], _G.fx["clubdth_02"], _G.fx["clubdth_03"] }
Maceman.static.ANIMATIONS = an
Maceman.static.WALK_ANIM = "body_maceman_walk"
Maceman.static.IDLE_ANIM = "body_maceman_idle_stand"
Maceman.static.ATTACK_ANIMS = { "body_maceman_attack_1", "body_maceman_attack_2" }
Maceman.static.DIE_ANIM = "body_maceman_die"

function Maceman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Maceman", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Maceman:load(data)
    Soldier.load(self, data)
end

function Maceman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_maceman_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Maceman:serialize()
    return Soldier.serialize(self)
end

return Maceman
