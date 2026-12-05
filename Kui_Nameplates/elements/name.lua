-- get unit name and provide to the NameText element
local addon = KuiNameplates
local ele = addon:NewElement('NameText')
-- prototype additions #########################################################
function addon.Nameplate.UpdateName(f)
    f = f.parent
    local uname = UnitName(f.unit)
    -- SetText(secret) is widget-safe, but `or ''` truthiness on secret throws: guard first
    if issecretvalue and issecretvalue(uname) then
        f.state.name = uname
    else
        f.state.name = uname or ''
    end

    if f.elements.NameText then
        f.NameText:SetText(f.state.name)
    end
end
-- messages ####################################################################
function ele:Show(f)
    f.handler:UpdateName()
end
-- events ######################################################################
function ele:UNIT_NAME_UPDATE(_,f)
    if not f or type(f) ~= 'table' or not f.handler then return end
    f.handler:UpdateName()
end
-- register ####################################################################
function ele:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterUnitEvent('UNIT_NAME_UPDATE')
end
