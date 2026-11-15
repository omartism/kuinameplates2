-- provides f.state.arenaid when in an arena
local addon = KuiNameplates
local mod = addon:NewPlugin('ArenaID')

local in_arena
local IsInInstance,UnitIsUnit,GetNumArenaOpponents =
      IsInInstance,UnitIsUnit,GetNumArenaOpponents

-- local functions #############################################################
local function GetArenaID(unit)
    local num_opponents = 0
    if GetNumArenaOpponents then
        local ok, n = pcall(GetNumArenaOpponents)
        if ok and n then num_opponents = n end
    elseif C_PvP and C_PvP.GetNumArenaOpponents then
        local ok, n = pcall(C_PvP.GetNumArenaOpponents)
        if ok and n then num_opponents = n end
    elseif GetNumArenaOpponentSpecs then
        local ok, n = pcall(GetNumArenaOpponentSpecs)
        if ok and n then num_opponents = n end
    end
    for i=1,num_opponents do
        if  UnitIsUnit(unit,'arena'..i) or
            UnitIsUnit(unit,'arenapet'..i)
        then
            return i
        end
    end
end
-- messages ####################################################################
function mod:Show(f)
    if in_arena then
        f.state.arenaid = GetArenaID(f.unit)
    end
end
-- events ######################################################################
function mod:PLAYER_ENTERING_WORLD()
    local in_instance,instance_type = IsInInstance()
    in_arena = in_instance and instance_type == 'arena'
end
-- register ####################################################################
function mod:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterEvent('PLAYER_ENTERING_WORLD')
end
