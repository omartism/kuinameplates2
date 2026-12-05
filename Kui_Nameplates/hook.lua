--------------------------------------------------------------------------------
-- Kui Nameplates
-- By Kesava at curse.com
-- All rights reserved
--------------------------------------------------------------------------------
-- Create base frame and hook scripts
--------------------------------------------------------------------------------
local addon = KuiNameplates
local kui = LibStub('Kui-1.0')

local function UnitFrame_OnShow(self)
    -- hide blizzard nameplate frames
    if addon.debug_units then
        addon:print('default unit frame shown',self:GetParent():GetName())
    end
    if addon.USE_BLIZZARD_PERSONAL and self.unit and UnitIsUnit(self.unit,'player') then
        return
    end
    if self:GetParent().kui then
        self:Hide()
        self:SetAlpha(0)
    end
end
addon.UnitFrame_OnShow = UnitFrame_OnShow

local function FrameOnHide(self)
    self.kui.handler:OnHide()
end
function addon.NamePlateDriverFrame_AcquireUnitFrame(_,frame)
    if frame and frame.UnitFrame and not (frame.UnitFrame.IsForbidden and frame.UnitFrame:IsForbidden()) then
        if not frame.UnitFrame.kui then
            frame.UnitFrame.kui = true
            frame.UnitFrame:HookScript('OnShow',UnitFrame_OnShow)
        end
        frame.UnitFrame:Hide()
        frame.UnitFrame:SetAlpha(0)
    end
end
function addon:HookNameplate(parent)
    local kui = CreateFrame('Frame','Kui'..parent:GetName(),parent)

    kui:Hide()
    kui:SetAllPoints()
    kui:SetFrameStrata('BACKGROUND')
    kui:SetFrameLevel(0)
    kui:SetScale(addon.uiscale)

    kui.state = {}
    kui.elements = {}
    kui.parent = parent

    kui.handler = { parent = kui }
    setmetatable(kui.handler,addon.Nameplate)

    if self.draw_frames then
        -- debug; visible frames
        if not parent.SetBackdrop then
            Mixin(parent,BackdropTemplateMixin)
            Mixin(kui,BackdropTemplateMixin)
        end
        parent:SetBackdrop({bgFile='interface/buttons/white8x8'})
        parent:SetBackdropColor(0,0,0)
        kui:SetBackdrop({edgeFile='interface/buttons/white8x8',edgeSize=1})
        kui:SetBackdropBorderColor(1,1,1)
    end

    if parent.UnitFrame then
        self.NamePlateDriverFrame_AcquireUnitFrame(nil,parent)
    end

    parent:HookScript('OnHide',FrameOnHide)
    -- API event NAME_PLATE_UNIT_ADDED shows frames via OnUnitAdded

    parent.kui = kui
    kui.handler:Create()
end
