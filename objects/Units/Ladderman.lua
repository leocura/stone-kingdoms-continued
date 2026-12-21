local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Ladderman")

local Ladderman = _G.class("Ladderman", Soldier)

Ladderman.static.SELECTED_SOUNDS = {
    _G.fx["Spearman_Selected_1"], _G.fx["Spearman_Selected_2"], _G.fx["Spearman_Selected_3"],
}
Ladderman.static.MOVE_SOUNDS = {
    _G.fx["Spearman_Move_1"], _G.fx["Spearman_Move_2"], _G.fx["Spearman_Move_3"],
}
Ladderman.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Spearman_Move_Inaccessible"]
Ladderman.static.LADDER_SOUNDS = { _G.fx["ladder_01"], _G.fx["ladder_02"], _G.fx["ladder_03"] }
Ladderman.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Ladderman.static.DEATH_SOUNDS = {
    _G.fx["swdth_06"], _G.fx["swdth_07"],
    _G.fx["ladderbreak_01"], _G.fx["ladderbreak_02"],
}
Ladderman.static.ANIMATIONS = an
Ladderman.static.WALK_ANIM = "body_ladder_bearer_walk"
Ladderman.static.IDLE_ANIM = "body_ladder_bearer_idle_stand"
Ladderman.static.ATTACK_ANIMS = {}
Ladderman.static.DIE_ANIM = "body_ladder_bearer_die"

function Ladderman:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Ladderman", faction)
    self.count = 1
    self.offsetY = -60
    self.offsetX = -50
    self.animated = true
end

function Ladderman:load(data)
    Soldier.load(self, data)
end

function Ladderman:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_ladder_bearer_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

function Ladderman:serialize()
    return Soldier.serialize(self)
end

return Ladderman
