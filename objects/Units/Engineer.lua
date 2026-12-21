local Soldier = require("objects.Units.Soldier")
local Factions = require("objects.Enums.Factions")
local an = require("objects.Animations.Engineer")

local Engineer = _G.class("Engineer", Soldier)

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
    if self.faction == Factions.PLAYER and _G.selectedRecruitLocation then
        self.state = "Go to guild"
        self.pathState = "No path"
    end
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
