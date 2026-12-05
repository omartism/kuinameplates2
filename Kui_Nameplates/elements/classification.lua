-- provide unit classification to frame state
-- provide RareIcon and BossIcon elements
local addon = KuiNameplates
local ele = addon:NewElement('Classification',1)
-- prototype additions #########################################################
function addon.Nameplate.UpdateClassification(f,on_show)
    f = f.parent

    local c = UnitClassification(f.unit)
    if issecretvalue and issecretvalue(c) then c = nil end

    local is_boss = (c == 'worldboss')
    if not is_boss and UnitIsBossMob then
        local ok, bm = pcall(UnitIsBossMob, f.unit)
        if ok and not (issecretvalue and issecretvalue(bm)) and bm then is_boss = true end
    end

    f.state.minus = c == "minus"
    f.state.classification = c

    if f.elements.BossIcon then
        if is_boss then
            f.BossIcon:Show()
        else
            f.BossIcon:Hide()
        end
    end

    if f.elements.RareIcon then
        if c == 'rare' or c == 'rareelite' then
            f.RareIcon:Show()
        else
            f.RareIcon:Hide()
        end
    end

    if not on_show then
        addon:DispatchMessage('ClassificationChanged', f)
    end
end
-- messages ####################################################################
function ele:Show(f)
    f.handler:UpdateClassification(true)
end
-- events ######################################################################
function ele:UNIT_CLASSIFICATION_CHANGED(_,f)
    if not f or type(f) ~= 'table' or not f.handler then return end
    f.handler:UpdateClassification()
end
-- register ####################################################################
function ele:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterUnitEvent('UNIT_CLASSIFICATION_CHANGED')
end
