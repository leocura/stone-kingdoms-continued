local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Spearman")

local Spearman = _G.class("Spearman", Soldier)

Spearman.static.SELECTED_SOUNDS = { _G.fx["Spearman_Selected_1"], _G.fx["Spearman_Selected_2"], _G.fx["Spearman_Selected_3"], _G.fx["Spearman_Selected_4"], _G.fx["Spearman_Selected_5"], _G.fx["Spearman_Selected_6"] }
Spearman.static.MOVE_SOUNDS = { _G.fx["Spearman_Move_1"], _G.fx["Spearman_Move_2"], _G.fx["Spearman_Move_3"] }
Spearman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Spearman_Move_Inaccessible"]
Spearman.static.ATTACK_SOUNDS = { _G.fx["spearbasic_01"], _G.fx["spearbasic_02"] }
Spearman.static.DEATH_SOUNDS = { _G.fx["speardth_01"], _G.fx["speardth_02"], _G.fx["speardth_03"] }
Spearman.static.ANIMATIONS = an
Spearman.static.WALK_ANIM = "spearman_walk"
Spearman.static.IDLE_ANIM = "spearman_idle_stand"
Spearman.static.ATTACK_ANIMS = { "spearman_attack_1", "spearman_attack_2" }
Spearman.static.DIE_ANIM = "spearman_die"

function Spearman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Spearman", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Spearman:load(data)
    Soldier.load(self, data)
end

function Spearman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "spearman_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Spearman:serialize()
    return Soldier.serialize(self)
end

return Spearman
