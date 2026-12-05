--------------------------------------------------------------------------------
-- Kui Nameplates
-- By Kesava at curse.com
-- All rights reserved
--------------------------------------------------------------------------------
-- Initialise addon events & begin to find nameplates
--------------------------------------------------------------------------------
_G['KuiNameplates'] = CreateFrame('Frame')
local addon = KuiNameplates
local kui = LibStub('Kui-1.0')
addon.MAJOR,addon.MINOR = 2,5

--@debug@
addon.debug = true
--addon.debug_config = true
--addon.debug_units = true
--addon.debug_messages = true
--addon.debug_events = true
--addon.debug_callbacks = true
--addon.draw_frames = true
--@end-debug@
addon.DEBUG_IGNORE = {
    ['m:Create'] = true,
    ['m:Show'] = true,
    ['m:Hide'] = true,
    ['m:HealthUpdate'] = true,
    ['m:HealthColourChange'] = true,
    ['e:UNIT_POWER_UPDATE'] = true,
    ['e:UNIT_POWER_FREQUENT'] = true,
    ['e:UNIT_HEALTH'] = true,
    ['e:UNIT_HEALTH_FREQUENT'] = true,
    ['e:UNIT_AURA'] = true,
    ['e:UNIT_ABSORB_AMOUNT_CHANGED'] = true,
    ['c:Auras:DisplayAura'] = true,
    ['c:Auras:PostDisplayAuraButton'] = true,
    ['c:Auras:PostUpdateAuraFrame'] = true,
}

-- can be changed during run time:
addon.IGNORE_UISCALE = nil
-- should be set in layout initialise, if desired:
addon.USE_BLIZZARD_PERSONAL = nil
addon.USE_BLIZZARD_POWERS = nil

local framelist = {}

-- plugin & element vars
local sort, tinsert = table.sort, tinsert
local UnitIsUnit = UnitIsUnit
local function PluginSort(a,b)
    return a.priority < b.priority
end
addon.plugins = {}
--------------------------------------------------------------------------------
function addon:print(...)
    if not addon.debug then return end
    print('KNP2','|cff666666'..GetTime()..'|r',...)
end
function addon:ui_print(...)
    print('|cffbb99ffKui Nameplates|r',...)
end
function addon:Frames()
    return ipairs(framelist)
end
function addon:GetNameplateForUnit(unit)
    -- return nameplate.kui for unit if it exists
    if not unit then return end
    local ok, f = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and f and f.kui then return f.kui end
end
function addon:GetActiveNameplateForUnit(unit)
    -- return nameplate.kui for unit, if extant, visible and maybe functional
    if not unit then return end
    local f = self:GetNameplateForUnit(unit)
    if f and f.unit and f:IsShown() then return f end
end
function addon:GetNameplateForGuid(guid)
    if (issecretvalue and issecretvalue(guid)) or not guid then return end
    for _,f in self:Frames() do
        if f.unit and f.guid and not (issecretvalue and issecretvalue(f.guid)) and f.guid == guid and f:IsShown() then
            return f
        end
    end
end
--------------------------------------------------------------------------------
function addon:NAME_PLATE_CREATED(frame)
    self:HookNameplate(frame)

    if frame.kui then
        tinsert(framelist,frame.kui)
    end
end
function addon:NAME_PLATE_UNIT_ADDED(unit)
    if not unit or unit == 'softinteract' then return end
    local ok, f = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not f or not f.kui then return end

    if addon.debug_units then
        local uname = UnitName(unit)
        if issecretvalue and issecretvalue(uname) then uname = '<secret>' end
        self:print('unit |cff88ff88added|r: '..tostring(unit)..' ('..tostring(uname)..')')
    end

    if self.USE_BLIZZARD_PERSONAL and UnitIsUnit(unit,'player') then
        -- don't process anything for the personal nameplate if disabled
        return
    end

    if UnitNameplateShowsWidgetsOnly and UnitNameplateShowsWidgetsOnly(unit) then
        return
    end

    if f.UnitFrame then
        if not f.UnitFrame.kui and self.UnitFrame_OnShow then
            f.UnitFrame.kui = true
            f.UnitFrame:HookScript('OnShow', self.UnitFrame_OnShow)
        end
        f.UnitFrame:Hide()
        f.UnitFrame:SetAlpha(0)

        if f.UnitFrame.WidgetContainer then
            -- reparent widget container (xp bars, that thing in bastion...)
            f.UnitFrame.WidgetContainer:SetParent(f)
        end
    end

    f.kui.handler:OnUnitAdded(unit)
end
function addon:NAME_PLATE_UNIT_REMOVED(unit)
    local f = self:GetActiveNameplateForUnit(unit)
    if not f then return end

    if addon.debug_units then
        local sname = f.state.name
        if issecretvalue and issecretvalue(sname) then sname = '<secret>' end
        self:print('unit |cffff8888removed|r: '..tostring(unit)..' ('..tostring(sname)..')')
    end
    f.handler:OnHide()
end
function addon:PLAYER_LEAVING_WORLD()
    if #framelist > 0 then
        for _,f in self:Frames() do
            if f:IsShown() then
                f.handler:OnHide()
            end
        end
    end
end
function addon:UI_SCALE_CHANGED()
    if self.IGNORE_UISCALE then
        -- set 1:1 scale from screen width
        local screen_size = {GetPhysicalScreenSize()}
        if screen_size and screen_size[2] and screen_size[2] > 0 then
            self.uiscale = 768 / screen_size[2]
        end
    else
        -- inherit from UIParent
        self.uiscale = UIParent:GetScale()
    end

    if #framelist > 0 then
        for _,f in self:Frames() do
            f:SetScale(self.uiscale)
        end
    end
end
--------------------------------------------------------------------------------
local function OnEvent(self,event,...)
    if event ~= 'PLAYER_LOGIN' then
        if self[event] then
            self[event](self,...)
        end
        return
    end

    self:UI_SCALE_CHANGED()

    if not self.layout then
        -- throw missing layout
        self:ui_print('A compatible layout was not loaded.')
        print(' Make sure Kui Nameplates: Core is enabled, or reinstall the addon from Curse if it isn\'t present.')
        return
    end

    -- initialise plugins & elements
    if #self.plugins > 0 then
        -- sort to be initialised by order of priority
        sort(self.plugins, PluginSort)

        for _,plugin in ipairs(self.plugins) do
            if type(plugin.Initialise) == 'function' then
                plugin:Initialise()
            end

            if plugin.enable_on_load then
                -- enable on load if requested
                plugin:Enable()
            end
        end
    end

    -- initialise the layout
    if type(self.layout.Initialise) == 'function' then
        self.layout:Initialise()
    end

    -- fire layout initialised to plugins
    -- for plugins to fetch values from the layout, etc
    for _,plugin in ipairs(self.plugins) do
        if type(plugin.Initialised) == 'function' then
            plugin:Initialised()
        end
    end

    -- disable the default class resource bars
    --luacheck:globals NamePlateDriverFrame
    if NamePlateDriverFrame and not kui.CLASSIC and not kui.FOREVER then
        if not self.USE_BLIZZARD_PERSONAL then
            if NamePlateDriverFrame.SetClassNameplateManaBar then
                NamePlateDriverFrame:SetClassNameplateManaBar(nil)
            end
            --luacheck:globals ClassNameplateManaBarFrame
            if ClassNameplateManaBarFrame then
                ClassNameplateManaBarFrame:UnregisterAllEvents()
            end
        end
        if not self.USE_BLIZZARD_PERSONAL and not self.USE_BLIZZARD_POWERS then
            if NamePlateDriverFrame.SetClassNameplateBar then
                NamePlateDriverFrame:SetClassNameplateBar(nil)
            end
            local frames = {
                DeathKnightResourceOverlayFrame,
                ClassNameplateBarMageFrame,
                ClassNameplateBarWindwalkerMonkFrame,
                ClassNameplateBarPaladinFrame,
                ClassNameplateBarRogueFrame,
                ClassNameplateBarFeralDruidFrame,
                ClassNameplateBarWarlockFrame,
                ClassNameplateBrewmasterBarFrame,
                ClassNameplateBarDracthyrFrame,
                ClassNameplateEbonMightBarFrame,
            }
            for _, f in ipairs(frames) do
                if f then
                    f:UnregisterAllEvents()
                    f:HookScript("OnShow", f.Hide)
                end
            end
        end
    end
    -- hide default unit frames
    if NamePlateDriverFrame then
        if NamePlateDriverFrame.AcquireUnitFrame then
            hooksecurefunc(NamePlateDriverFrame,'AcquireUnitFrame',self.NamePlateDriverFrame_AcquireUnitFrame)
        end
        if NamePlateDriverFrame.OnNamePlateAdded then
            hooksecurefunc(NamePlateDriverFrame,'OnNamePlateAdded',function(_, unit)
                if not unit then return end
                if self.USE_BLIZZARD_PERSONAL and UnitIsUnit(unit,'player') then return end
                local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
                if ok and plate and plate.UnitFrame then
                    if not plate.UnitFrame.kui and self.UnitFrame_OnShow then
                        plate.UnitFrame.kui = true
                        plate.UnitFrame:HookScript('OnShow', self.UnitFrame_OnShow)
                    end
                    plate.UnitFrame:Hide()
                    plate.UnitFrame:SetAlpha(0)
                end
            end)
        end
    end
    if C_NamePlate and C_NamePlate.GetNamePlates then
        for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
            if not plate.kui then
                self:NAME_PLATE_CREATED(plate)
            end
            if plate.UnitFrame then
                if not plate.UnitFrame.kui and self.UnitFrame_OnShow then
                    plate.UnitFrame.kui = true
                    plate.UnitFrame:HookScript('OnShow', self.UnitFrame_OnShow)
                end
                plate.UnitFrame:Hide()
                plate.UnitFrame:SetAlpha(0)
            end
            local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
            if unit then
                self:NAME_PLATE_UNIT_ADDED(unit)
            end
        end
    end
end
------------------------------------------- initialise addon scripts & events --
addon:SetScript('OnEvent',OnEvent)
addon:RegisterEvent('PLAYER_LOGIN')
addon:RegisterEvent('PLAYER_LEAVING_WORLD')
addon:RegisterEvent('NAME_PLATE_CREATED')
addon:RegisterEvent('NAME_PLATE_UNIT_ADDED')
addon:RegisterEvent('NAME_PLATE_UNIT_REMOVED')
addon:RegisterEvent('UI_SCALE_CHANGED')
