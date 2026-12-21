local Soldier = require("objects.Units.Soldier")
local Factions = require("objects.Enums.Factions")
local an = require("objects.Animations.Ladderman")

local Ladderman = _G.class("Ladderman", Soldier)

Ladderman.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Ladderman.static.DEATH_SOUNDS = { _G.fx["swdth_06"], _G.fx["swdth_07"] }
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
    if self.faction == Factions.PLAYER and _G.selectedRecruitLocation then
        self.state = "Go to guild"
        self.pathState = "No path"
    end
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
