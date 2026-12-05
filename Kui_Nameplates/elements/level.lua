-- get unit name and provide to LevelText element
local addon = KuiNameplates
local ele = addon:NewElement('LevelText')
local kui = LibStub('Kui-1.0')
local instanced_pvp
-- prototype additions #########################################################
function addon.Nameplate.UpdateLevel(f)
    f = f.parent
    if not f or type(f) ~= 'table' or not f.state then return end

    local raw_level = UnitLevel(f.unit)
    if issecretvalue and issecretvalue(raw_level) then
        f.state.level = raw_level
    elseif kui.CLASSIC or kui.FOREVER then
        f.state.level = raw_level or 0
    else
        local eff_level = not instanced_pvp and UnitEffectiveLevel and UnitEffectiveLevel(f.unit)
        if issecretvalue and issecretvalue(eff_level) then
            f.state.level = eff_level
        else
            f.state.level = (not instanced_pvp and eff_level) or raw_level or 0
        end
    end

    if f.elements.LevelText then
        local l,cl,d = kui.UnitLevel(f.unit,nil,instanced_pvp)
        f.LevelText:SetText(l..cl)
        if d and d.r and d.g and d.b then
            f.LevelText:SetTextColor(d.r,d.g,d.b)
        end
    end
end
-- messages ####################################################################
function ele:Show(f)
    if not f or type(f) ~= 'table' or not f.handler or not f.handler.UpdateLevel then return end
    f.handler:UpdateLevel()
end
-- events ######################################################################
function ele:UNIT_LEVEL(_,f)
    if not f or type(f) ~= 'table' or not f.handler or not f.handler.UpdateLevel then return end
    f.handler:UpdateLevel()
end
function ele:PLAYER_ENTERING_WORLD()
    local in_instance,instance_type = IsInInstance()
    instanced_pvp = in_instance and
                    (instance_type == 'arena' or instance_type == 'pvp')
end
-- register ####################################################################
function ele:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterUnitEvent('UNIT_LEVEL')
    self:RegisterEvent('PLAYER_ENTERING_WORLD')
end

-- Decoupled player event listener (AGENTS.md Rule 5)
local player_event_frame = CreateFrame('Frame')
player_event_frame:RegisterEvent('PLAYER_LEVEL_UP')
player_event_frame:SetScript('OnEvent', function(self, event)
    if event == 'PLAYER_LEVEL_UP' then
        for _, frame in addon:Frames() do
            if frame.unit and frame:IsShown() and frame.handler and frame.handler.UpdateLevel then
                frame.handler:UpdateLevel()
            end
        end
    end
end)
