local addon = KuiNameplates
local kui = LibStub('Kui-1.0')
local ele = addon:NewElement('AbsorbBar')
-- prototype additions #########################################################
function addon.Nameplate.UpdateAbsorb(f)
    f = f.parent
    local absorbs = UnitGetTotalAbsorbs(f.unit)
    if issecretvalue and issecretvalue(absorbs) then
        f.state.absorbs = absorbs
    else
        f.state.absorbs = absorbs or 0
    end

    if f.elements.AbsorbBar then
        local is_secret = issecretvalue and (issecretvalue(f.state.absorbs) or issecretvalue(f.state.health_max))
        if is_secret or (f.state.health_max and f.state.absorbs and f.state.absorbs > 0) then
            f.AbsorbBar:SetMinMaxValues(0,f.state.health_max)
            f.AbsorbBar:SetValue(f.state.absorbs)
            f.AbsorbBar:Show()

            if f.AbsorbBar.spark then
                -- show spark for over-absorbs
                if not is_secret and f.state.absorbs > f.state.health_max then
                    f.AbsorbBar.spark:Show()
                else
                    f.AbsorbBar.spark:Hide()
                end
            end
        else
            f.AbsorbBar:SetValue(0)
            f.AbsorbBar:Hide()
            if f.AbsorbBar.spark then
                f.AbsorbBar.spark:Hide()
            end
        end
    end
end
-- messages ####################################################################
function ele:Show(f)
    f.handler:UpdateAbsorb()
end
-- events ######################################################################
function ele:AbsorbEvent(_,f)
    if not f or type(f) ~= 'table' or not f.handler then return end
    f.handler:UpdateAbsorb()
end
-- enable/disable per frame ####################################################
function ele:EnableOnFrame(f)
    if not self.enabled then return end
    if f:IsShown() then
        self:Show(f)
    end
end
function ele:DisableOnFrame(f)
    f.AbsorbBar:Hide()
    if f.AbsorbBar.spark then
        f.AbsorbBar.spark:Hide()
    end
end
-- register ####################################################################
function ele:OnDisable()
    for _,f in addon:Frames() do
        self:DisableOnFrame(f)
    end
end
function ele:OnEnable()
    if kui.CLASSIC then return false end -- XXX nil out for classic

    self:RegisterMessage('Show')

    self:RegisterUnitEvent('UNIT_MAXHEALTH','AbsorbEvent')
    self:RegisterUnitEvent('UNIT_ABSORB_AMOUNT_CHANGED','AbsorbEvent')
end
