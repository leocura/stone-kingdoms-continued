local WeaponController = _G.class('WeaponController')
local WEAPON = require("objects.Enums.Weapon")
local Events = require("objects.Enums.Events")

function WeaponController:initialize()
    self.list = {}
    self.weapons = {}

    for _, v in pairs(WEAPON) do
        self.weapons[v] = {}
    end

    self.nodeList = {}
end

---Stores one or more units of a weapon in available armouries.
---@param weapon string name of the weapon.
---@param amount? number amount of weapon to store (defaults to 1).
---@return boolean true if all units were stored (or amount <= 0); false if storage filled before completing.
function WeaponController:store(weapon, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    for _ = 1, amount do
        local stored = false
        if _G.state.notFullArmoury[weapon] < 1 then
            for _, v in ipairs(self.list) do
                if v:store(weapon) then
                    _G.bus.emit(Events.OnWeaponStore, WEAPON[weapon])
                    stored = true
                    break
                end
            end
        else
            local pile = self.weapons[weapon][#self.weapons[weapon]]
            if pile and pile.id.parent:store(weapon) then
                _G.bus.emit(Events.OnWeaponStore, WEAPON[weapon])
                stored = true
            end
        end
        if not stored then
            return false
        end
    end
    return true
end

---Atomically takes one or more units of a weapon from armouries.
---@param weapon string name of the weapon.
---@param amount? number amount of weapon to take (defaults to 1).
---@return boolean true if all units were taken (or amount <= 0); false with no side effects if insufficient stock.
function WeaponController:take(weapon, amount)
    amount = amount or 1
    if amount <= 0 then
        return true
    end
    if (_G.state.weapons[weapon] or 0) < amount then
        return false
    end
    local weaponPile = self.weapons[weapon]
    if not weaponPile or next(weaponPile) == nil then
        return false
    end
    local pileAvailable = 0
    local hasQuantities = false
    for idx = 1, #weaponPile do
        local pile = weaponPile[idx]
        if pile and type(pile.quantity) == "number" then
            hasQuantities = true
            pileAvailable = pileAvailable + pile.quantity
        end
    end
    if hasQuantities and pileAvailable < amount then
        return false
    end
    for _ = 1, amount do
        if not weaponPile or next(weaponPile) == nil then
            return false
        end
        weaponPile[#weaponPile].id.parent:take(weapon, weaponPile[#weaponPile])
        _G.bus.emit(Events.OnWeaponTake, WEAPON[weapon])
    end
    return true
end

function WeaponController:serialize()
    local data = {}
    data.nodeList = self.nodeList
    local weapon = {}
    for weapontype, weaponlist in pairs(self.weapons) do
        weapon[weapontype] = {}
        for i, weaponpile in ipairs(weaponlist) do
            weapon[weapontype][i] = {}
            for sk, sv in pairs(weaponpile) do
                if sk == "id" then
                    weapon[weapontype][i][sk] = _G.state:serializeObject(sv)
                else
                    weapon[weapontype][i][sk] = sv
                end
            end
        end
    end
    local armouryList = {}
    for _, v in ipairs(self.list) do
        armouryList[#armouryList + 1] = _G.state:serializeObject(v)
    end
    data.armouryList = armouryList
    data.rawWeapon = weapon
    return data
end

local SchemaDeserialize = require("objects.SchemaDeserialize")
local WEAPON_SCHEMA = {
    nodeList = { type = "table", default = function() return {} end },
}

function WeaponController:deserialize(data)
    SchemaDeserialize.apply(self, type(data) == "table" and data or {}, WEAPON_SCHEMA)
    local cleanNodes = {}
    for _, node in ipairs(self.nodeList) do
        if type(node) == "table"
            and SchemaDeserialize.isFiniteNumber(node.gx)
            and SchemaDeserialize.isFiniteNumber(node.gy) then
            cleanNodes[#cleanNodes + 1] = node
        end
    end
    self.nodeList = cleanNodes

    self.weapons = {}
    for _, v in pairs(WEAPON) do
        self.weapons[v] = {}
    end
    if type(data) == "table" and type(data.rawWeapon) == "table" then
        for weapontype, weaponlist in pairs(data.rawWeapon) do
            if type(weapontype) == "string"
                and self.weapons[weapontype] ~= nil
                and type(weaponlist) == "table" then
                local bucket = self.weapons[weapontype]
                for _, weaponpile in ipairs(weaponlist) do
                    if type(weaponpile) == "table" then
                        local valid = true
                        if weaponpile.quantity ~= nil
                            and (not SchemaDeserialize.isFiniteNumber(weaponpile.quantity) or weaponpile.quantity < 0) then
                            valid = false
                        end
                        local restoredPile = {}
                        if valid then
                            for sk, sv in pairs(weaponpile) do
                                if sk == "id" then
                                    if _G.state and _G.state.dereferenceObject then
                                        local ok, deref = pcall(_G.state.dereferenceObject, _G.state, sv)
                                        if ok and type(deref) == "table" then
                                            restoredPile[sk] = deref
                                        else
                                            valid = false
                                            break
                                        end
                                    else
                                        valid = false
                                        break
                                    end
                                elseif type(sv) ~= "function" and type(sv) ~= "userdata" then
                                    restoredPile[sk] = sv
                                end
                            end
                        end
                        if valid then
                            bucket[#bucket + 1] = restoredPile
                        end
                    end
                end
            end
        end
    end
    self.list = {}
    if type(data) == "table" and type(data.armouryList) == "table" and _G.state and _G.state.dereferenceObject then
        for _, v in ipairs(data.armouryList) do
            if v ~= nil then
                local ok, armoury = pcall(_G.state.dereferenceObject, _G.state, v)
                if ok and type(armoury) == "table" then
                    self.list[#self.list + 1] = armoury
                end
            end
        end
    end
end

return WeaponController:new()
