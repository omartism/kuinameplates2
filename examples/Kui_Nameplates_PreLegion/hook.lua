local folder,ns=...
local addon = KuiNameplates

KuiNameplatesPreLegion = addon:Layout()
local layout = KuiNameplatesPreLegion
if not layout then return end

-- messages ####################################################################
function layout:Create(f)
    self:CreateBorder(f)
    self:CreateHealthBar(f)
    self:CreateCastBar(f)
    self:CreateStateIcon(f)
end
function layout:Show(f)
    self:UNIT_LEVEL(nil,f)
    self:ClassificationChanged(f)
end
function layout:CastBarShow(f)
    -- show attached elements
    f.CastBar.bg:Show()
    f.CastBar.icon:Show()

    -- set bg texture
    self:UpdateCastBar(f)
end
function layout:CastBarHide(f)
    -- hide attached elements
    f.CastBar.bg:Hide()
    f.CastBar.icon:Hide()
end
function layout:ClassificationChanged(f)
    self:UpdateStateIcon(f)
end
-- events ######################################################################
function layout:UNIT_LEVEL(event,f)
    local c = (kui and kui.GetCreatureDifficultyColor and kui.GetCreatureDifficultyColor(f.state.level, f.unit))
           or (GetCreatureDifficultyColor and GetCreatureDifficultyColor(f.state.level <= 0 and 999 or f.state.level))
           or GetQuestDifficultyColor(f.state.level <= 0 and 999 or f.state.level)
    f.LevelText:SetText(f.state.level == -1 and '??' or f.state.level)
    if c and c.r and c.g and c.b then
        f.LevelText:SetTextColor(c.r,c.g,c.b)
    end
end
-- initialise ##################################################################
function layout:Initialise()
    print('|cff9966ffKui Nameplates|r: |cffff6666You are using Kui_Nameplates_PreLegion which is not updated by the Curse package.|r If you experience errors, check the repository on GitHub for updates.')

    self:RegisterMessage('Create')
    self:RegisterMessage('Show')
    self:RegisterMessage('CastBarShow')
    self:RegisterMessage('CastBarHide')
    self:RegisterMessage('ClassificationChanged')

    self:RegisterUnitEvent('UNIT_LEVEL')
end
