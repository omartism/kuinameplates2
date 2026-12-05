--[[
--  sets nameplate show/hide variables uponing entering/leaving combat

    in layout initialise
    ====================

    self.CombatToggle = {
        hostile = 1-3,
        friendly = 1-3
    }
        Configuration table.
        Can be modified during runtime.
        Element will not initialise if this is missing or not a table.
]]
local addon = KuiNameplates
local mod = addon:NewPlugin('CombatToggle',nil,nil,false)

-- actions cached upon entering combat and inverted upon leaving
local ati_hostile,ati_friendly

-- mod functions ###############################################################
local function SafeSetCVar(cvar, val)
    val = (val == 1 or val == '1' or val == true) and '1' or '0'
    if C_CVar and C_CVar.SetCVar then
        pcall(C_CVar.SetCVar, cvar, val)
    elseif SetCVar then
        pcall(SetCVar, cvar, val)
    end
end

-- events ######################################################################
function mod:PLAYER_REGEN_DISABLED()
    if type(addon.layout.CombatToggle) ~= 'table' then
        return
    end

    ati_hostile = addon.layout.CombatToggle.hostile
    ati_friendly = addon.layout.CombatToggle.friendly

    if ati_hostile and ati_hostile > 1 then
        SafeSetCVar('nameplateShowEnemies',ati_hostile == 3 and 1 or 0)
    end
    if ati_friendly and ati_friendly > 1 then
        SafeSetCVar('nameplateShowFriends',ati_friendly == 3 and 1 or 0)
    end
end
function mod:PLAYER_REGEN_ENABLED()
    if ati_hostile and ati_hostile > 1 then
        SafeSetCVar('nameplateShowEnemies',ati_hostile == 2 and 1 or 0)
    end
    if ati_friendly and ati_friendly > 1 then
        SafeSetCVar('nameplateShowFriends',ati_friendly == 2 and 1 or 0)
    end
end
-- register ####################################################################
function mod:OnEnable()
    self:RegisterEvent('PLAYER_REGEN_DISABLED')
    self:RegisterEvent('PLAYER_REGEN_ENABLED')
end
