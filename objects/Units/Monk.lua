local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Monk")

local Monk = _G.class("Monk", Soldier)

Monk.static.SELECTED_SOUNDS = {
    _G.fx["Pikeman_Selected_1"], _G.fx["Pikeman_Selected_2"], _G.fx["Pikeman_Selected_3"],
}
Monk.static.MOVE_SOUNDS = {
    _G.fx["Pikeman_Move_1"], _G.fx["Pikeman_Move_2"], _G.fx["Pikeman_Move_3"],
}
Monk.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Pikeman_Move_Inaccessible"]
Monk.static.ATTACK_SOUNDS = { _G.fx["hit_01"], _G.fx["hit_02"] }
Monk.static.DEATH_SOUNDS = { _G.fx["clubdth_04"], _G.fx["clubdth_05"] }
Monk.static.ANIMATIONS = an
Monk.static.WALK_ANIM = "body_fighting_monk_run"
Monk.static.IDLE_ANIM = "body_fighting_monk_idle_stand"
Monk.static.ATTACK_ANIMS = { "body_fighting_monk_attack" }
Monk.static.DIE_ANIM = "body_fighting_monk_die"

function Monk:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Monk", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Monk:load(data)
    Soldier.load(self, data)
end

function Monk:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_fighting_monk_run", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Monk:serialize()
    return Soldier.serialize(self)
end

return Monk
