local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Pikeman")

local Pikeman = _G.class("Pikeman", Soldier)

Pikeman.static.SELECTED_SOUNDS = { _G.fx["Pikeman_Selected_1"], _G.fx["Pikeman_Selected_2"], _G.fx["Pikeman_Selected_3"], _G.fx["Pikeman_Selected_4"], _G.fx["Pikeman_Selected_5"], _G.fx["Pikeman_Selected_6"] }
Pikeman.static.MOVE_SOUNDS = { _G.fx["Pikeman_Move_1"], _G.fx["Pikeman_Move_2"], _G.fx["Pikeman_Move_3"] }
Pikeman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Pikeman_Move_Inaccessible"]
Pikeman.static.ATTACK_SOUNDS = { _G.fx["pikebasic_01"], _G.fx["pikebasic_02"] }
Pikeman.static.DEATH_SOUNDS = { _G.fx["speardth_04"], _G.fx["speardth_05"], _G.fx["speardth_06"] }
Pikeman.static.ANIMATIONS = an
Pikeman.static.WALK_ANIM = "pikemen_walk"
Pikeman.static.IDLE_ANIM = "pikemen_idle_stand"
Pikeman.static.ATTACK_ANIMS = { "pikemen_attack_1", "pikemen_attack_2" }
Pikeman.static.DIE_ANIM = "pikemen_die"

function Pikeman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Pikeman", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Pikeman:load(data)
    Soldier.load(self, data)
end

function Pikeman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "pikemen_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Pikeman:serialize()
    return Soldier.serialize(self)
end

return Pikeman
