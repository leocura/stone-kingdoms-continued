local Soldier = require("objects.Units.Soldier")
local an = require("objects.Animations.Digger")

local Digger = _G.class("Digger", Soldier)

Digger.static.SELECTED_SOUNDS = {
    _G.fx["Maceman_Selected_1"], _G.fx["Maceman_Selected_2"], _G.fx["Maceman_Selected_3"],
}
Digger.static.MOVE_SOUNDS = {
    _G.fx["Maceman_Move_1"], _G.fx["Maceman_Move_2"], _G.fx["Maceman_Move_3"],
}
Digger.static.MOVE_INACCESSIBLE_SOUND = _G.fx["Maceman_Move_Inaccessible"]
Digger.static.TUNNEL_SOUNDS = {
    _G.fx["tunnel1"], _G.fx["tunnel2"], _G.fx["tunnel3"], _G.fx["tunnel4"],
}
Digger.static.ATTACK_SOUNDS = { _G.fx["hit_01"] }
Digger.static.DEATH_SOUNDS = { _G.fx["swdth_08"], _G.fx["swdth_09"] }
Digger.static.ANIMATIONS = an
Digger.static.PALETTE_CLASS = "Tunnelor"
Digger.static.WALK_ANIM = "body_tunnelor_walk"
Digger.static.IDLE_ANIM = "body_tunnelor_idle_stand"
Digger.static.ATTACK_ANIMS = { "body_tunnelor_attack" }
Digger.static.DIE_ANIM = "body_tunnelor_die"

function Digger:initialize(gx, gy, faction)
    Soldier.initialize(self, gx, gy, "Digger", faction)
    self.count = 1
    self.offsetY = -10
    self.offsetX = -6
    self.animated = true
end

function Digger:load(data)
    Soldier.load(self, data)
end

function Digger:dirSubUpdate()
    local unitAnim = self:getDirectionalAnimation(an, "body_tunnelor_walk", 0.08, nil, self.moveDir)
    if unitAnim then
        self.animation = unitAnim
    end
end

local MOAT_DIG_SFX = { "moatdig1", "moatdig2", "moatdig3", "moatdig4" }

local function playDigSfx(self)
    if _G.playSfx and _G.fx then
        local key = MOAT_DIG_SFX[math.random(1, #MOAT_DIG_SFX)]
        if _G.fx[key] then
            _G.playSfx(self, _G.fx[key])
        end
    end
end

function Digger:digMoat(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return nil, "dead"
    end
    gx, gy = math.floor(gx), math.floor(gy)
    if _G.isGlobalCoordInsideMap and not _G.isGlobalCoordInsideMap(gx, gy) then
        return nil, "out_of_bounds"
    end
    local existing = _G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(gx, gy, "Moat")
    if existing then
        return existing, "already_moat"
    end
    local Moat = require("objects.Structures.Moat")
    local moat = Moat:new(gx, gy)
    playDigSfx(self)
    return moat
end

function Digger:fillMoat(gx, gy)
    if self.isDead or self.state == "Dying" or self.toBeDeleted then
        return false, "dead"
    end
    gx, gy = math.floor(gx), math.floor(gy)
    local moat = _G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(gx, gy, "Moat")
    if not moat then
        return false, "no_moat"
    end
    moat:fill()
    if _G.DestructionController and _G.DestructionController.destroyAtLocation then
        _G.DestructionController:destroyAtLocation(gx, gy, true, false, true)
    end
    playDigSfx(self)
    return true
end

function Digger:serialize()
    return Soldier.serialize(self)
end

return Digger
