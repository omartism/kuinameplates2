--[[
    Provides cast state and dispatches cast bar messages.

    Elements
    ========

    [StatusBar] CastBar
        Value and min/max values updated while a cast is ongoing.

    [FontString] SpellName
        Set to name of spell being cast.

    [Texture] SpellIcon
        Set to icon of spell being cast.

    Messages
    ========

    CastBarShow(frame)
        Informs the layout that cast information is available in the frames'
        `cast_state` table, as such:
            name = The spell's name.
            icon = The spell's icon texture.
            start_time = Time of cast start (in seconds)
            end_time = Time of cast end.
            guid = Cast event GUID.
            interruptible = True if the cast can be interrupted.

    CastBarHide(frame,hide_cause,force)
        Informs the layout that the cast bar should be hidden.
        `hide_cause`
            ele.HIDE_FRAME (0): The frame was hidden.
            ele.HIDE_INTERRUPT (1): The cast was interrupted.
            ele.HIDE_STOP (2): The cast or channel was stopped.
            ele.HIDE_SUCCESS (3): The cast was successful.
        `force`
            True upon frame hiding or element being disabled.
]]
local addon = KuiNameplates
local kui = LibStub('Kui-1.0')
local ele = addon:NewElement('CastBar')
local _,LibCC,UnitCastingInfo,UnitChannelInfo
local UnitCastingDuration = _G['UnitCastingDuration']
local UnitChannelDuration = _G['UnitChannelDuration']
local UnitEmpoweredChannelDuration = _G['UnitEmpoweredChannelDuration']

local DIRECTION_REMAINING = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
local DIRECTION_ELAPSED = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime) or 0
local INTERPOLATION_IMMEDIATE = (Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate) or nil

-- castbar hide causes (first argument of CastBarHide)
ele.HIDE_FRAME=0
ele.HIDE_INTERRUPT=1
ele.HIDE_STOP=2
ele.HIDE_SUCCESS=3

-- cast bar update scripts #####################################################
local function CastBarUpdate_Cast(self,elap)
    local val = self.parent.CastBar:GetValue()
    if (issecretvalue and issecretvalue(val)) or not val then return end
    self.parent.CastBar:SetValue(val+elap)
end
local function CastBarUpdate_Channel(self,elap)
    local val = self.parent.CastBar:GetValue()
    if (issecretvalue and issecretvalue(val)) or not val then return end
    self.parent.CastBar:SetValue(val-elap)
end
-- prototype additions #########################################################
function addon.Nameplate.CastBarShow(f)
    f = f.parent

    if f.elements.CastBar then
        local timer_set = false
        if f.CastBar.SetTimerDuration then
            local u = f.cast_state.unit or f.unit
            local durationObject
            if u then
                if f.cast_state.channel or f.cast_state.empowered then
                    if f.cast_state.empowered and UnitEmpoweredChannelDuration then
                        local ok, res = pcall(UnitEmpoweredChannelDuration, u)
                        if ok then durationObject = res end
                    end
                    if not durationObject and UnitChannelDuration then
                        local ok, res = pcall(UnitChannelDuration, u)
                        if ok then durationObject = res end
                    end
                elseif UnitCastingDuration then
                    local ok, res = pcall(UnitCastingDuration, u)
                    if ok then durationObject = res end
                end
            end

            if durationObject then
                local direction = (f.cast_state.channel and not f.cast_state.empowered) and DIRECTION_REMAINING or DIRECTION_ELAPSED
                local ok = pcall(f.CastBar.SetTimerDuration, f.CastBar, durationObject, INTERPOLATION_IMMEDIATE, direction)
                if ok then
                    timer_set = true
                    f.CastBar._has_timer_duration = true
                    f.CastBarUpdateFrame:SetScript('OnUpdate', nil)
                end
            end
        end

        if not timer_set then
            if f.CastBar._has_timer_duration then
                f.CastBar._has_timer_duration = nil
                pcall(f.CastBar.SetTimerDuration, f.CastBar, nil)
            end

            local dur = (f.cast_state.end_time and f.cast_state.start_time and
                not (issecretvalue and (issecretvalue(f.cast_state.end_time) or issecretvalue(f.cast_state.start_time))) and
                (f.cast_state.end_time - f.cast_state.start_time)) or nil

            if dur and dur > 0 then
                f.CastBar:SetMinMaxValues(0, dur)

                if f.cast_state.channel then
                    f.CastBar:SetValue(dur - (GetTime() - f.cast_state.start_time))
                    f.CastBarUpdateFrame:SetScript('OnUpdate', CastBarUpdate_Channel)
                else
                    f.CastBar:SetValue(GetTime() - f.cast_state.start_time)
                    f.CastBarUpdateFrame:SetScript('OnUpdate', CastBarUpdate_Cast)
                end
            else
                f.CastBar:SetMinMaxValues(0, 1)
                f.CastBar:SetValue(1)
                f.CastBarUpdateFrame:SetScript('OnUpdate', nil)
            end
        end

        f.CastBarUpdateFrame.duration = nil
        f.CastBarUpdateFrame:Show()
    end

    if f.elements.SpellName then
        f.SpellName:SetText(f.cast_state.name)
    end
    if f.elements.SpellTarget then
        local t = f.cast_state.target
        if issecretvalue and issecretvalue(t) then
            -- widget-only passing of secret strings is safe (Rule 1)
            f.SpellTarget:SetText(t)
        elseif t then
            f.SpellTarget:SetText(t)
        else
            f.SpellTarget:SetText('')
        end
    end

    if f.elements.SpellIcon then
        f.SpellIcon:SetTexture(f.cast_state.icon)
    end

    addon:DispatchMessage('CastBarShow', f)
end
function addon.Nameplate.CastBarHide(f,hide_cause,force)
    f = f.parent
    if not f.state.casting then return end

    f.CastBarUpdateFrame:SetScript('OnUpdate',nil)
    f.CastBarUpdateFrame:Hide()

    if f.CastBar and f.CastBar._has_timer_duration then
        f.CastBar._has_timer_duration = nil
        pcall(f.CastBar.SetTimerDuration, f.CastBar, nil)
    end

    f.state.casting = nil
    wipe(f.cast_state)

    addon:DispatchMessage('CastBarHide',f,hide_cause,force)
end
-- messages ####################################################################
function ele:Create(f)
    if not f.CastBarUpdateFrame then
        f.CastBarUpdateFrame = CreateFrame('Frame')
        f.CastBarUpdateFrame:Hide()
        f.CastBarUpdateFrame.parent = f
        f.cast_state = {}
    end
end
function ele:Show(f)
    if UnitCastingInfo(f.unit) then
        self:CastStart('UNIT_SPELLCAST_START',f,f.unit)
        return
    end

    if UnitChannelInfo(f.unit) then
        local is_empowered = false
        if UnitEmpoweredChannelDuration then
            local ok, dur = pcall(UnitEmpoweredChannelDuration, f.unit)
            if ok and dur then is_empowered = true end
        end
        if not is_empowered then
            local _,_,_,_,_,_,_,_,_,numStages = UnitChannelInfo(f.unit)
            if not (issecretvalue and issecretvalue(numStages)) and numStages and numStages > 0 then
                is_empowered = true
            end
        end

        if is_empowered and (not kui.CLASSIC or kui.FOREVER) then
            self:CastStart('UNIT_SPELLCAST_EMPOWER_START',f,f.unit)
        else
            self:CastStart('UNIT_SPELLCAST_CHANNEL_START',f,f.unit)
        end
        return
    end
end
function ele:Hide(f)
    if not f or type(f) ~= 'table' or not f.handler then return end
    f.handler:CastBarHide(ele.HIDE_FRAME,true)
end
local function GetCastTargetName(unit)
    -- kui.FOREVER: snapshot the caster's current target; the client exposes
    -- no true spell-target field via UnitCastingInfo/UnitChannelInfo.
    if not unit then return nil end
    local target_token = unit..'target'
    local exists = UnitExists(target_token)
    if (issecretvalue and issecretvalue(exists)) or not exists then return nil end
    local ok, target_name = pcall(UnitName, target_token)
    if not ok then return nil end
    if issecretvalue and issecretvalue(target_name) then return target_name end
    if not target_name or target_name == '' then return nil end
    return target_name
end
-- events ######################################################################
function ele:CastStart(event,f,unit)
    if not f or type(f) ~= 'table' or not f.state or not f.cast_state then return end
    local name,text,texture,startTime,endTime,guid,notInterruptible
    local numStages,spellId
    if event == 'UNIT_SPELLCAST_CHANNEL_START' or event == 'UNIT_SPELLCAST_EMPOWER_START' then
        name,text,texture,startTime,endTime,_,notInterruptible,spellId,numStages = UnitChannelInfo(unit)
    else
        name,text,texture,startTime,endTime,_,guid,notInterruptible,spellId = UnitCastingInfo(unit)
    end
    if ((issecretvalue and issecretvalue(name)) or not name) and not (issecretvalue and issecretvalue(spellId)) and spellId then
        if C_Spell and C_Spell.GetSpellName then
            local ok, sname = pcall(C_Spell.GetSpellName, spellId)
            if ok and sname and not (issecretvalue and issecretvalue(sname)) then
                name = sname
            end
        end
    end
    if ((issecretvalue and issecretvalue(texture)) or not texture) and not (issecretvalue and issecretvalue(spellId)) and spellId then
        if C_Spell and C_Spell.GetSpellTexture then
            local ok, tex = pcall(C_Spell.GetSpellTexture, spellId)
            if ok and tex and not (issecretvalue and issecretvalue(tex)) then
                texture = tex
            end
        end
    end
    if not (issecretvalue and issecretvalue(name)) and not name then return end

    f.state.casting            = true
    f.cast_state.name          = text or name
    f.cast_state.icon          = texture
    f.cast_state.guid          = guid
    f.cast_state.unit          = unit
    f.cast_state.spellid       = spellId
    if (issecretvalue and issecretvalue(notInterruptible)) or notInterruptible == nil then
        f.cast_state.interruptible = true
    else
        f.cast_state.interruptible = not notInterruptible
    end
    f.cast_state.target      = GetCastTargetName(unit)
    f.cast_state.num_stages    = (not (issecretvalue and issecretvalue(numStages)) and numStages) or nil
    f.cast_state.empowered     = event == 'UNIT_SPELLCAST_EMPOWER_START'
    f.cast_state.channel       = event == 'UNIT_SPELLCAST_CHANNEL_START'

    if not (issecretvalue and (issecretvalue(startTime) or issecretvalue(endTime))) and startTime and endTime then
        f.cast_state.start_time = startTime / 1000
        f.cast_state.end_time   = endTime / 1000
    else
        f.cast_state.start_time = nil
        f.cast_state.end_time   = nil
    end

    f.handler:CastBarShow()
end
function ele:CastStop(event,f,_,guid)
    if not f or type(f) ~= 'table' or not f.state or not f.state.casting then return end
    if not (issecretvalue and (issecretvalue(guid) or issecretvalue(f.cast_state.guid))) then
        if guid and f.cast_state.guid and guid ~= f.cast_state.guid then return end
    end
    f.handler:CastBarHide(
        ((event == 'UNIT_SPELLCAST_INTERRUPTED' or event == 'UNIT_SPELLCAST_FAILED') and ele.HIDE_INTERRUPT) or
        (event == 'UNIT_SPELLCAST_SUCCEEDED' and ele.HIDE_SUCCESS) or
        ele.HIDE_STOP)
end
function ele:CastInterruptible(_,f)
    if not f or type(f) ~= 'table' or not f.state or not f.state.casting then return end
    f.cast_state.interruptible = true
    f.handler:CastBarShow()
end
function ele:CastNotInterruptible(_,f)
    if not f or type(f) ~= 'table' or not f.state or not f.state.casting then return end
    f.cast_state.interruptible = false
    f.handler:CastBarShow()
end
function ele:CastUpdate(_,f,unit)
    if not f or type(f) ~= 'table' or not f.state or not f.cast_state then return end
    f.cast_state.unit = unit
    f.cast_state.target = GetCastTargetName(unit)
    local startTime,endTime
    if f.cast_state.channel or f.cast_state.empowered then
        _,_,_,startTime,endTime = UnitChannelInfo(unit)
    else
        _,_,_,startTime,endTime = UnitCastingInfo(unit)
    end

    if (issecretvalue and (issecretvalue(startTime) or issecretvalue(endTime))) or (f.CastBar and f.CastBar.SetTimerDuration) then
        f.handler:CastBarShow()
        return
    end

    if not startTime or not endTime then
        return
    end

    f.cast_state.start_time = startTime / 1000
    f.cast_state.end_time   = endTime / 1000

    f.handler:CastBarShow()
end
function ele:UNIT_SPELLCAST_CHANNEL_STOP(_,f)
    if not f or type(f) ~= 'table' or not f.state or not f.state.casting then return end
    if not f.cast_state or (not f.cast_state.channel and not f.cast_state.empowered) then return end
    f.handler:CastBarHide(ele.HIDE_STOP)
end
-- enable/disable per frame ####################################################
function ele:EnableOnFrame(frame)
    if not self.enabled then return end
    if frame:IsShown() then
        self:Show(frame)
    end
end
function ele:DisableOnFrame(frame)
    if frame.state.casting then
        frame.handler:CastBarHide(ele.HIDE_FRAME,true)
    end
end
-- castbar lib callbacks #######################################################
local function LibCC_Resolve(target,event,unit,...)
    if not event or not unit then return end
    local frame = addon:GetActiveNameplateForUnit(unit)
    if frame then
        ele[target](ele,event,frame,unit,...)
    end
end
local function LibCC_CastStart(...)
    LibCC_Resolve('CastStart',...)
end
local function LibCC_CastStop(...)
    LibCC_Resolve('CastStop',...)
end
local function LibCC_CastUpdate(...)
    LibCC_Resolve('CastUpdate',...)
end
local function LibCC_ChannelStop(...)
    LibCC_Resolve('UNIT_SPELLCAST_CHANNEL_STOP',...)
end
-- register ####################################################################
function ele:Initialise()
    UnitCastingDuration = _G['UnitCastingDuration']
    UnitChannelDuration = _G['UnitChannelDuration']
    UnitEmpoweredChannelDuration = _G['UnitEmpoweredChannelDuration']

    if kui.CLASSIC and not kui.CATA and not kui.FOREVER then
        LibCC = LibStub('LibClassicCasterino',true)
        if not LibCC then return end

        UnitCastingInfo = function(unit)
            return LibCC:UnitCastingInfo(unit)
        end
        UnitChannelInfo = function(unit)
            return LibCC:UnitChannelInfo(unit)
        end
    else
        UnitCastingInfo = _G['UnitCastingInfo']
        UnitChannelInfo = _G['UnitChannelInfo']
    end
end
function ele:OnDisable()
    if LibCC then
        LibCC.UnregisterAllCallbacks(self)
    end
    for _,f in addon:Frames() do
        self:DisableOnFrame(f)
    end
end
function ele:OnEnable()
    if not kui.CLASSIC or kui.CATA or kui.FOREVER then
        self:RegisterUnitEvent('UNIT_SPELLCAST_START','CastStart')
        self:RegisterUnitEvent('UNIT_SPELLCAST_STOP','CastStop')
        self:RegisterUnitEvent('UNIT_SPELLCAST_DELAYED','CastUpdate')
        self:RegisterUnitEvent('UNIT_SPELLCAST_INTERRUPTED','CastStop')
        self:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED','CastStop')
        self:RegisterUnitEvent('UNIT_SPELLCAST_FAILED','CastStop')

        if not kui.CATA then
            self:RegisterUnitEvent('UNIT_SPELLCAST_INTERRUPTIBLE','CastInterruptible')
            self:RegisterUnitEvent('UNIT_SPELLCAST_NOT_INTERRUPTIBLE','CastNotInterruptible')
            self:RegisterUnitEvent('UNIT_SPELLCAST_EMPOWER_START','CastStart')
            self:RegisterUnitEvent('UNIT_SPELLCAST_EMPOWER_STOP','CastStop')
            self:RegisterUnitEvent('UNIT_SPELLCAST_EMPOWER_UPDATE','CastUpdate')
        end

        self:RegisterUnitEvent('UNIT_SPELLCAST_CHANNEL_START','CastStart')
        self:RegisterUnitEvent('UNIT_SPELLCAST_CHANNEL_STOP')
        self:RegisterUnitEvent('UNIT_SPELLCAST_CHANNEL_UPDATE','CastUpdate')
    elseif LibCC then
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_START',LibCC_CastStart)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_STOP',LibCC_CastStop)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_DELAYED',LibCC_CastUpdate)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_INTERRUPTED',LibCC_CastStop)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_FAILED',LibCC_CastStop)

        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_CHANNEL_START',LibCC_CastStart)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_CHANNEL_STOP',LibCC_ChannelStop)
        LibCC.RegisterCallback(self,'UNIT_SPELLCAST_CHANNEL_UPDATE',LibCC_CastUpdate)
    else
        return false
    end

    self:RegisterMessage('Create')
    self:RegisterMessage('Show')
    self:RegisterMessage('Hide')

    for _,f in addon:Frames() do
        -- run create on missed frames
        self:Create(f)
    end
end
