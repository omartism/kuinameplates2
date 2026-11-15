--[[
    Provides aura frames to the layout based on table configuration.

    In layout initialise
    ====================

    self.Auras = {
        font = path to font to use for aura countdown and stack count
        font_size_cd = size of font used for aura countdown
        font_size_count = size of font used for aura stack count
        font_flags = additional font flags (OUTLINE, et al)
        colour_short = colour of short timer text (like {1,1,1})
        colour_medium = colour of medium timer text
        colour_long = colour of long timer text
        decimal_threshold = time under which decimals will be shown
    }
        Configuration table. Can be an empty table.
        Element will not initialise if this is missing or not a table.

        The element needs to be informed of changes made to this table:
            KuiNameplates:GetPlugin('Auras'):UpdateConfig()

        Font values are only used upon button creation - the layout must update
        fonts on buttons which have already been created.

    Creating aura frames
    ====================

    Aura frames can be created with the function:
        frame.handler:CreateAuraFrame(frame_def)

    frame_def is a table which may contain the following values:
    frame_def = {
        id = key for this frame in the [nameplate].Auras.frames table,
        size = icon size,
        squareness = icon width/height ratio,
        point = {
            [1] = point to place first aura icon in auras frame
            [2] = point of icon to attach to previous icon in a row
            [3] = point of previous icon on to which the next will be attached
        },
        x_spacing = horizontal spacing between icons,
        y_spacing = vertical spacing between icons,
        max = maximum number of auras to display,
        rows = maximum number of rows,
        row_growth = direction in which rows will grow ('UP' or 'DOWN'),
        sort = aura sorting function, or index in sort_lookup,
        filter = filter used in UnitAura calls;
                 if left nil, frame will be dynamic, meaning it will look for
                 buffs on friends and debuffs on enemies,
        purge = ignore whitelist and only show auras which can be purged;
                also sets filter to 'HELPFUL' if it was left nil,
        num_per_row = number of icons per row;
                      if left nil, calculates as max / rows,
        whitelist = a table of spellids to to show in the aura frame,
        pulsate = whether or not to pulsate icons with low time remaining,
        timer_threshold = threshold below which to show timer text,
        centred = centre visible auras in the frame,
        external = create an external aura frame (see below),
    }

    External aura frames
    ====================

    External aura frames are aura frames which are managed by external code;
    that is to say, they do not automatically scan for auras. Icons must be
    created and deleted on-demand.

    They have the additional functions:
        frame:UpdateVisibility
        frame:AddAura(uid,icon,count,duration,expiration)
        frame:RemoveAura(uid,icon)

    The BossMods module makes use of external aura frames.

    Callbacks
    =========

    ArrangeButtons(auraframe)
        Used to replace the built in ArrangeButtons function which arranges the
        aura buttons in the aura frame whenever they are updated.
        If false (or nil) is returned, the built-in ArrangeButtons function will
        still be run.

    CreateAuraButton(auraframe)
        Used to replace the built in CreateAuraButton function. Button functions
        will be mixed-in to the returned frame which can then be edited via the
        PostCreateAuraButton callback.

    PostCreateAuraButton(auraframe,button)
        Called after an aura button is created.

    PostDisplayAuraButton(auraframe,button)
        Called after a button is displayed.

    PostCreateAuraFrame(auraframe)
        Called after an aura frame is created.

    PostUpdateAuraFrame(auraframe)
        Called after a shown aura frame is updated (buttons arranged, etc).

    DisplayAura(auraframe,spellid,name,duration,caster,own,can_purge,nps_own,
     nps_all,index)
        Can be used to arbitrarily filter auras.
        Can return:
            1 (CB_HIDE): forcibly HIDE this aura
            2 (CB_SHOW): forcibly SHOW this aura
            Else:        process as normal (whitelist & nameplate filter)

]]
local addon = KuiNameplates
local kui = LibStub('Kui-1.0')
local ele = addon:NewElement('Auras',1)
local AuraLib

local player_class
local function GetPlayerClass()
    if not player_class then
        local _, class = UnitClass('player')
        player_class = class
    end
    return player_class
end

local function AuraIsPurgeable(dispel_name, is_stealable)
    if is_stealable and not (issecretvalue and issecretvalue(is_stealable)) then
        return true
    end
    if not dispel_name or (issecretvalue and issecretvalue(dispel_name)) then
        return false
    end
    local d = strlower(dispel_name)
    if d == 'magic' then
        return true
    elseif d == 'enrage' then
        local pclass = GetPlayerClass()
        return pclass == 'HUNTER' or pclass == 'DRUID' or pclass == 'ROGUE'
    end
    return false
end

local function GetAuraSpellName(spellid)
    if not spellid or (issecretvalue and issecretvalue(spellid)) then return nil end
    if C_Spell and C_Spell.GetSpellName then
        local ok, sname = pcall(C_Spell.GetSpellName, spellid)
        if ok and sname and not (issecretvalue and issecretvalue(sname)) then
            return sname
        end
    end
    if _G.GetSpellInfo then
        local ok, sname = pcall(_G.GetSpellInfo, spellid)
        if ok and sname and not (issecretvalue and issecretvalue(sname)) then
            return sname
        end
    end
    return nil
end

local UnitAura = function(unitToken, index, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local had_error = false
        local ok, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, filter)
        if not ok then had_error = true end
        if (not ok or not auraData) and filter and not filter:find('INCLUDE_NAME_PLATE_ONLY') then
            local np_filter = filter .. '|INCLUDE_NAME_PLATE_ONLY'
            local np_ok, np_data = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, np_filter)
            if not np_ok then
                had_error = true
            elseif np_data then
                ok = np_ok
                auraData = np_data
            end
        end
        if (not ok or not auraData) and C_UnitAuras.GetAuraSlots and C_UnitAuras.GetAuraDataBySlot then
            local sok, slotReturns = pcall(function() return { select(2, C_UnitAuras.GetAuraSlots(unitToken, filter, 40)) } end)
            if sok and slotReturns then
                local slot = slotReturns[index + 1]
                if slot then
                    local dok, ddata = pcall(C_UnitAuras.GetAuraDataBySlot, unitToken, slot)
                    if dok and ddata then
                        ok = true
                        auraData = ddata
                    else
                        had_error = true
                    end
                end
            end
        end
        if (not ok or not auraData) and _G.UnitAura then
            local uok, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14 = pcall(_G.UnitAura, unitToken, index, filter)
            if uok and (a1 or a2 or a10) then
                return a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, false
            elseif not uok then
                had_error = true
            end
        end
        if ok and auraData then
            local name = auraData.name
            local spellId = auraData.spellId
            if (issecretvalue and issecretvalue(name)) or not name then
                name = GetAuraSpellName(spellId)
            end
            return name,
                   auraData.icon,
                   auraData.applications,
                   auraData.dispelName,
                   auraData.duration,
                   auraData.expirationTime,
                   auraData.sourceUnit,
                   auraData.isStealable,
                   auraData.nameplateShowPersonal,
                   spellId,
                   auraData.canApplyAura,
                   auraData.isBossAura,
                   auraData.isFromPlayerOrPlayerPet,
                   auraData.nameplateShowAll,
                   false
        end
        return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, had_error
    elseif _G.UnitAura then
        local ok, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14 = pcall(_G.UnitAura, unitToken, index, filter)
        if ok and (a1 or a2 or a10) then
            return a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, false
        end
        return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, not ok
    end
    return nil
end

local strlower,tinsert,tsort,     pairs,ipairs =
      strlower,tinsert,table.sort,pairs,ipairs

local FONT,FONT_SIZE_CD,FONT_SIZE_COUNT,FONT_FLAGS,
      COLOUR_SHORT,COLOUR_MEDIUM,COLOUR_LONG,DECIMAL_THRESHOLD,
      TIME_THRESHOLD_SHORT,TIME_THRESHOLD_LONG

-- DisplayAura callback return behaviour enums
local CB_HIDE,CB_SHOW = 1,2

-- row growth lookup table
local row_growth_points = {
    UP = {'BOTTOM','TOP'},
    DOWN = {'TOP','BOTTOM'}
}
-- aura sorting functions ######################################################
local index_sort = function(a,b)
    -- sort by aura index
    local a_idx = a and a.index
    local b_idx = b and b.index
    if not a_idx or not b_idx then return false end
    if issecretvalue and (issecretvalue(a_idx) or issecretvalue(b_idx)) then return false end
    return a_idx < b_idx
end
local time_sort = function(a,b)
    -- sort by time remaining ( shorter > longer > timeless )
    local a_exp = a and a.expiration
    local b_exp = b and b.expiration
    local a_sec = issecretvalue and issecretvalue(a_exp)
    local b_sec = issecretvalue and issecretvalue(b_exp)
    if a_sec or b_sec then
        return index_sort(a,b)
    end
    if a_exp and b_exp then
        if a_exp == b_exp then
            return index_sort(a,b)
        else
            return a_exp < b_exp
        end
    elseif not a_exp and not b_exp then
        return index_sort(a,b)
    else
        return a_exp and not b_exp
    end
end
local auras_sort = function(a,b)
    -- sort template; sort unused buttons
    if not a.index and not b.index then
        return
    elseif a.index and not b.index then
        return true
    elseif not a.index and b.index then
        return
    end

    -- and call the frame's desired sort function
    return a.parent.sort(a,b)
end

local sort_lookup = {
    index_sort,
    time_sort,
}
-- aura button functions #######################################################
local function button_OnUpdate(self,elapsed)
    self.cd_elap = (self.cd_elap or 0) - elapsed
    if self.cd_elap <= 0 then
        self.cd_elap = 1

        local remaining = self.expiration - GetTime()

        if remaining <= 0 then
            -- stop until the cooldown is updated
            self:StartPulsate()
            self.cd:SetText(0)
            self:SetScript('OnUpdate',nil)
            return
        end

        if remaining <= TIME_THRESHOLD_SHORT then
            self:StartPulsate()
        else
            self:StopPulsate()
        end

        if not self.parent.timer_threshold or
           remaining <= self.parent.timer_threshold
        then
            -- define cd text
            if remaining <= DECIMAL_THRESHOLD+1 then
                -- faster updates in the last few seconds
                self.cd_elap = .05
            else
                self.cd_elap = .5
            end

            if remaining <= TIME_THRESHOLD_SHORT then
                self.cd:SetTextColor(unpack(COLOUR_SHORT))
            elseif remaining <= TIME_THRESHOLD_LONG then
                self.cd:SetTextColor(unpack(COLOUR_MEDIUM))
            else
                self.cd:SetTextColor(unpack(COLOUR_LONG))
            end

            if remaining <= DECIMAL_THRESHOLD then
                self.cd:SetText(format('%.1f',remaining))
            else
                self.cd:SetText(format('%.f',remaining))
            end
        else
            -- hide cd text
            self.cd:SetText('')
        end
    end
end
local function button_UpdateCooldown(self,_,expiration)
    if (issecretvalue and issecretvalue(expiration)) or not expiration or expiration <= 0 then
        self.expiration = nil
        self:SetScript('OnUpdate',nil)
        self.cd:Hide()
    else
        self.expiration = expiration
        self.cd_elap = 0
        self:SetScript('OnUpdate',button_OnUpdate)
        self.cd:Show()
    end
end
local function button_SetTexture(self,texture)
    self.icon:SetTexture(texture)
end
local button_StartPulsate, button_StopPulsate
do
    -- button pulsate functions
    local DoPulsateButton
    local function OnFadeOutFinished(button)
        button.fading = nil
        button.faded = true
        DoPulsateButton(button)
    end
    local function OnFadeInFinished(button)
        button.fading = nil
        button.faded = nil
        DoPulsateButton(button)
    end

    function DoPulsateButton(button)
        if button.fading or not button.pulsating then return end
        button.fading = true

        if button.faded then
            -- fade in
            kui.frameFade(button, {
                startAlpha = .5,
                timeToFade = .5,
                finishedFunc = OnFadeInFinished
            })
        else
            -- fade out
            kui.frameFade(button, {
                mode = 'OUT',
                endAlpha = .5,
                timeToFade = .5,
                finishedFunc = OnFadeOutFinished
            })
        end
    end

    function button_StartPulsate(self)
        if not self.parent.pulsate then return end
        if self.pulsating then return end

        self.pulsating = true
        DoPulsateButton(self)
    end
    function button_StopPulsate(self)
        if not self.pulsating then return end

        kui.frameFadeRemoveFrame(self)
        self.pulsating = nil
        self.fading = nil
        self.faded = nil
        self:SetAlpha(1)
    end
end
-- button creation #############################################################
local button_meta = {
    UpdateCooldown = button_UpdateCooldown,
    SetTexture = button_SetTexture,
    StartPulsate = button_StartPulsate,
    StopPulsate = button_StopPulsate
}
local function CreateAuraButton(parent)
    local button = ele:RunCallback('CreateAuraButton',parent)

    if not button then
        button = CreateFrame('Frame',nil,parent)
        button:SetWidth(parent.size)
        button:SetHeight(parent.icon_height)

        local icon = button:CreateTexture(nil, 'ARTWORK', nil, 1)
        icon:SetTexCoord(.1,.9,.1+parent.icon_ratio,.9-parent.icon_ratio)

        local bg = button:CreateTexture(nil, 'ARTWORK', nil, 0)
        bg:SetTexture('interface/buttons/white8x8')
        bg:SetVertexColor(0,0,0,1)
        bg:SetAllPoints(button)

        icon:SetPoint('TOPLEFT',bg,1,-1)
        icon:SetPoint('BOTTOMRIGHT',bg,-1,1)

        local count = button:CreateFontString(nil,'OVERLAY')
        count:SetFont(FONT, FONT_SIZE_COUNT, FONT_FLAGS)
        count:SetPoint('BOTTOMRIGHT',4,-2)
        count:Hide()

        local cd = button:CreateFontString(nil,'OVERLAY')
        cd:SetFont(FONT, FONT_SIZE_CD, FONT_FLAGS)
        cd:SetPoint('TOPLEFT',-2,2)

        button.icon   = icon
        button.bg     = bg
        button.count  = count
        button.cd     = cd
    end

    button.parent = parent
    button:SetFrameLevel(parent:GetFrameLevel() + 1)

    -- mixin prototype
    for k,v in pairs(button_meta) do
        button[k] = v
    end

    ele:RunCallback('PostCreateAuraButton',parent,button)

    return button
end
-- aura frame functions ########################################################
local function AuraFrame_Enable(self,force_update)
    if not self.__DISABLED and not force_update then return end

    self.__DISABLED = nil

    self:FactionUpdate()
    self:Update()
end
local function AuraFrame_Disable(self)
    if self.__DISABLED then return end

    self:Hide()
    self.__DISABLED = true
end
local function AuraFrame_Update(self)
    if self.__DISABLED then return end

    self:GetAuras()

    for _,button in ipairs(self.buttons) do
        if button.spellid and not button.used then
            self:HideButton(button)
        end

        button.used = nil
    end

    self:ArrangeButtons()

    if self.visible and self.visible > 0 then
        self:Show()
        ele:RunCallback('PostUpdateAuraFrame',self)
    else
        self:Hide()
    end
end
local function AuraFrame_FactionUpdate(self)
    if self.__DISABLED then return end
    if self.dynamic and self.parent.unit then
        -- update filter on faction change
        local is_harmful = self.parent.state.attackable or (self.parent.state.friend ~= nil and not self.parent.state.friend)
        self.filter = is_harmful and 'HARMFUL' or 'HELPFUL'
    end
end
local function AuraFrame_GetAuras(self)
    local unit = self.parent.unit
    if not unit then return end
    local query_unit = (UnitExists('target') and UnitIsUnit(unit, 'target') and 'target') or unit

    -- dynamic frames: ensure filter is updated to HARMFUL for enemies/attackable, HELPFUL for friends
    if self.dynamic then
        local is_harmful = false
        if UnitCanAttack('player', query_unit) or (self.parent.unit and UnitCanAttack('player', self.parent.unit)) then
            is_harmful = true
        elseif self.parent.state and self.parent.state.attackable then
            is_harmful = true
        elseif self.parent.state and self.parent.state.friend ~= nil then
            is_harmful = not self.parent.state.friend
        elseif not UnitIsFriend('player', query_unit) then
            is_harmful = true
        end
        self.filter = is_harmful and 'HARMFUL' or 'HELPFUL'
    end

    local filter = self.filter or 'HELPFUL'

    local nil_count = 0
    for i = 1, 40 do
        local name, icon, count, dispel_name, duration, expiration, caster, is_stealable,
              nps_own, spellid, _, _, isFromPlayerOrPlayerPet, nps_all, is_secret_slot =
              UnitAura(query_unit, i, filter)

        if not icon and not spellid and ((issecretvalue and issecretvalue(name)) or not name) then
            if not is_secret_slot then
                nil_count = nil_count + 1
                if nil_count >= 2 then break end
            else
                nil_count = 0
            end
        else
            nil_count = 0

            if (not name or (issecretvalue and issecretvalue(name))) and spellid then
                name = GetAuraSpellName(spellid)
            end
            if (not icon or (issecretvalue and issecretvalue(icon))) and spellid then
                if C_Spell and C_Spell.GetSpellTexture then
                    local ok, tex = pcall(C_Spell.GetSpellTexture, spellid)
                    if ok and tex then icon = tex end
                elseif _G.GetSpellTexture then
                    local ok, tex = pcall(_G.GetSpellTexture, spellid)
                    if ok and tex then icon = tex end
                end
            end

            local can_purge = AuraIsPurgeable(dispel_name, is_stealable)
            if self:ShouldShowAura(spellid, name, duration, caster, can_purge, nps_own, nps_all, i, isFromPlayerOrPlayerPet) then
                self:DisplayButton(spellid, icon, count, duration, expiration, caster, can_purge, i, isFromPlayerOrPlayerPet)
            end
        end
    end
end
local function AuraFrame_GetButton(self,spellid,index)
    local key = (spellid and not (issecretvalue and issecretvalue(spellid))) and spellid or index
    if key and self.spellids[key] then
        -- use existing button with this spellid
        return self.spellids[key]
    end

    for _,button in ipairs(self.buttons) do
        if not button:IsShown() and not button.spellid then
            -- use unused button
            return button
        end
    end

    -- create new button
    local button = CreateAuraButton(self)

    tinsert(self.buttons, button)
    return button
end
local function AuraFrame_ShouldShowAura(self,spellid,name,duration,caster,can_purge,nps_own,nps_all,index,isFromPlayerOrPlayerPet)
    if not spellid and not name and not index then return end

    if (issecretvalue and issecretvalue(name)) or not name then
        name = GetAuraSpellName(spellid)
    end
    if name and not (issecretvalue and issecretvalue(name)) then
        name = strlower(name)
    end

    if kui.CLASSIC or kui.FOREVER then
        -- show all own auras on classic / forever
        nps_own = true
    end

    local is_secret_player = issecretvalue and issecretvalue(isFromPlayerOrPlayerPet)
    local is_secret_caster = issecretvalue and issecretvalue(caster)
    local own = false
    if not is_secret_player and isFromPlayerOrPlayerPet then
        own = true
    elseif not is_secret_caster and (caster == 'player' or caster == 'pet' or caster == 'vehicle') then
        own = true
    elseif kui.CLASSIC or kui.FOREVER then
        -- In Classic / Forever Era, debuffs on enemies often have no caster/sourceUnit set by server.
        local no_caster = is_secret_caster or not caster or caster == ''
        local no_player = is_secret_player or not isFromPlayerOrPlayerPet
        if no_caster and no_player then
            own = true
        end
    end

    local cbr = ele:RunCallback('DisplayAura',self,spellid,name,duration,
        caster,own,can_purge,nps_own,nps_all,index)
    if cbr then
        -- forcibly hidden
        if cbr == CB_HIDE then return end
        -- forcibly shown
        if cbr == CB_SHOW then return true end
        -- or continue processing
    end

    if self.purge then
        -- only show purgable auras
        return can_purge
    elseif self.whitelist then
        -- only obey whitelist
        local sid = spellid and not (issecretvalue and issecretvalue(spellid)) and spellid
        local sname = name and not (issecretvalue and issecretvalue(name)) and name
        return (sid and self.whitelist[sid]) or (sname and self.whitelist[sname])
    else
        -- fallback to API's nameplate filter
        return nps_all or (nps_own and own)
    end
end
local function AuraFrame_DisplayButton(self,spellid,icon,count,duration,expiration,caster,can_purge,index,isFromPlayerOrPlayerPet)
    local button_key = (spellid and not (issecretvalue and issecretvalue(spellid))) and spellid or index
    local button = self:GetButton(spellid,index)

    button:SetTexture(icon)
    button.used = true
    button.spellid = spellid or index
    button.index = index

    local is_secret_player = issecretvalue and issecretvalue(isFromPlayerOrPlayerPet)
    local is_secret_caster = issecretvalue and issecretvalue(caster)
    local own = false
    if not is_secret_player and isFromPlayerOrPlayerPet then
        own = true
    elseif not is_secret_caster and (caster == 'player' or caster == 'vehicle' or caster == 'pet') then
        own = true
    elseif kui.CLASSIC or kui.FOREVER then
        local no_caster = is_secret_caster or not caster or caster == ''
        local no_player = is_secret_player or not isFromPlayerOrPlayerPet
        if no_caster and no_player then
            own = true
        end
    end
    button.own = own
    button.can_purge = can_purge

    if count and not (issecretvalue and issecretvalue(count)) and count > 1 then
        button.count:SetText(count)
        button.count:Show()
    else
        button.count:Hide()
    end

    button:UpdateCooldown(duration,expiration)
    if button_key then
        self.spellids[button_key] = button
    end

    ele:RunCallback('PostDisplayAuraButton',self,button)
end
local function AuraFrame_HideButton(self,button)
    local button_key = (button.spellid and not (issecretvalue and issecretvalue(button.spellid))) and button.spellid or button.index
    if button_key and self.spellids[button_key] then
        self.spellids[button_key] = nil
    end

    -- hide cooldown
    button:UpdateCooldown()

    -- reset pulsating
    button:StopPulsate()

    button.duration   = nil
    button.expiration = nil
    button.cd_elap    = nil
    button.spellid    = nil
    button.index      = nil

    button:Hide()
end
local function AuraFrame_HideAllButtons(self)
    for _,button in ipairs(self.buttons) do
        self:HideButton(button)
    end

    self.visible = nil
    self:Hide()
end
local function AuraFrame_ArrangeButtons(self)
    if ele:RunCallback('ArrangeButtons',self) then
        return
    end

    tsort(self.buttons, auras_sort)

    local prev,prev_row
    self.visible = 0

    for _,button in ipairs(self.buttons) do
        if button.spellid then
            if not self.max or self.visible < self.max then
                self.visible = self.visible + 1
                button:ClearAllPoints()

                -- if centred, we just need to count the number of buttons
                -- visible to position them more efficiently later.
                -- otherwise, set position in 1 iteration:
                if not self.centred then
                    if not prev then
                        button:SetPoint(self.point[1])
                        prev_row = button
                    else
                        if  self.rows and self.rows > 1 and
                            (self.visible - 1) % self.num_per_row == 0
                        then
                            button:SetPoint(
                                self.row_point[1], prev_row, self.row_point[2],
                                0, self.y_spacing
                            )
                            prev_row = button
                        else
                            button:SetPoint(
                                self.point[2], prev, self.point[3],
                                self.x_spacing, 0
                            )
                        end
                    end
                    prev = button
                end

                button:Show()
            else
                button:Hide()
            end
        end
    end

    if self.centred and self.visible > 0 then
        -- align buttons from centre of frame
        local i = 0
        local row_i = 0
        local rows = ceil(self.visible / self.num_per_row)-1
        for _,button in ipairs(self.buttons) do
            if button.spellid and button:IsShown() then
                if not prev or (i % self.num_per_row) == 0 then
                    -- start of row
                    local visible_in_row =
                        row_i < rows and
                        self.num_per_row or
                        self.visible - (self.num_per_row * rows)

                    local row_width =
                        (visible_in_row * self.size) +
                        (self.x_spacing * (visible_in_row - 1))

                    local sw = self:GetWidth() or 0
                    if sw < row_width then sw = row_width end
                    local row_x =
                        floor((sw - row_width) / 2) + 1

                    local row_y =
                        (self.icon_height * row_i) +
                        (self.y_spacing * row_i)

                    if self.row_growth == 'DOWN' then
                        row_y = -row_y
                    end

                    button:SetPoint(self.point[1],row_x,row_y)

                    row_i = row_i + 1
                else
                    -- subsequent button in row
                    button:SetPoint(
                        self.point[2], prev, self.point[3],
                        self.x_spacing, 0
                    )
                end

                prev = button
                i = i + 1
            end
        end
    end
end
local function AuraFrame_SetIconSize(self,size)
    -- set icon size and related variables, update buttons
    if not size then
        size = self.size or 24
    end

    self.size = size
    self.icon_height = floor(size * self.squareness)
    self.icon_ratio = (1 - (self.icon_height / size)) / 2.5

    -- update existing buttons
    for _,button in ipairs(self.buttons) do
        button:SetWidth(size)
        button:SetHeight(self.icon_height)
        button.icon:SetTexCoord(.1,.9,.1+self.icon_ratio,.9-self.icon_ratio)
    end

    if self.visible and self.visible > 0 then
        -- re-arrange visible buttons
        self:ArrangeButtons()
    end
end
local function AuraFrame_SetSort(self,sort_f)
    if type(sort_f) == 'number' then
        -- get sorting function from index
        if type(sort_lookup[sort_f]) == 'function' then
            self.sort = sort_lookup[sort_f]
        else
            self.sort = nil
        end
    elseif type(sort_f) == 'function' then
        self.sort = sort_f
    end

    if not self.sort then
        -- or set default
        self.sort = index_sort
    end
end
local function AuraFrame_OnHide(self)
    -- hide all buttons
    if self.parent.IGNORE_VISIBILITY_BUBBLE then return end
    self:HideAllButtons()
end
-- external aura frame functions ###############################################
local function ExternalAuraFrame_UpdateVisibility(self)
    -- show/frame based on visible auras
    -- (_Update does this for standard frames)
    if self.visible and self.visible > 0 then
        self:Show()
    else
        self:Hide()
    end
end
local function ExternalAuraFrame_AddAura(self,uid,icon,count,duration,expiration)
    if not icon then return end
    if not count then count = 1 end
    if not uid then uid = icon end

    if duration and not expiration and not (issecretvalue and issecretvalue(duration)) then
        -- imply expiration
        expiration = GetTime() + duration
    end

    self:DisplayButton(uid,icon,count,duration,expiration)
    self:ArrangeButtons()
    self:UpdateVisibility()

    local key = (uid and not (issecretvalue and issecretvalue(uid))) and uid or nil
    return key and self.spellids[key]
end
local function ExternalAuraFrame_RemoveAura(self,uid,icon)
    if not icon then return end
    if not uid then uid = icon end

    local key = (uid and not (issecretvalue and issecretvalue(uid))) and uid or nil
    if key and self.spellids[key] then
        self:HideButton(self.spellids[key])
        self:ArrangeButtons()
        self:UpdateVisibility()
    end
end
-- aura frame creation #########################################################
-- aura frame metatable
local aura_meta = {
    squareness = 1,
    x_spacing  = 0,
    y_spacing  = 0,
    pulsate    = true,

    Enable         = AuraFrame_Enable,
    Disable        = AuraFrame_Disable,
    Update         = AuraFrame_Update,
    FactionUpdate  = AuraFrame_FactionUpdate,
    GetAuras       = AuraFrame_GetAuras,
    GetButton      = AuraFrame_GetButton,
    DisplayButton  = AuraFrame_DisplayButton,
    HideButton     = AuraFrame_HideButton,
    HideAllButtons = AuraFrame_HideAllButtons,
    ArrangeButtons = AuraFrame_ArrangeButtons,
    SetIconSize    = AuraFrame_SetIconSize,
    SetSort        = AuraFrame_SetSort,
    ShouldShowAura = AuraFrame_ShouldShowAura,
}
local function CreateAuraFrame(parent)
    local auraframe = CreateFrame('Frame',nil,parent)

    -- mixin prototype
    for k,v in pairs(aura_meta) do
        auraframe[k] = v
    end

    auraframe:SetScript('OnHide', AuraFrame_OnHide)

    auraframe.parent = parent
    auraframe.buttons = {}
    auraframe.spellids = {}

    if addon.draw_frames then
        if not auraframe.SetBackdrop then
            Mixin(auraframe,BackdropTemplateMixin)
        end
        auraframe:SetBackdrop({
            bgFile='interface/buttons/white8x8'
        })
        auraframe:SetBackdropColor(1,1,1,.5)
    end

    return auraframe
end
-- prototype additions #########################################################
function addon.Nameplate.CreateAuraFrame(f,frame_def)
    f = f.parent
    local new_frame = CreateAuraFrame(f)

    -- mixin configuration
    for k,v in pairs(frame_def) do
        new_frame[k] = v
    end

    -- purge: dispellable & stealable buffs on enemies
    if new_frame.purge and not new_frame.filter then
        new_frame.filter = 'HELPFUL'
    end

    -- dynamic: buffs on friends, debuffs on enemies, player-cast only
    new_frame.dynamic = not new_frame.filter

    -- set defaults
    if not new_frame.max then
        new_frame.max = 12
    end
    if not new_frame.rows then
        new_frame.rows = 2
    end
    if not new_frame.num_per_row then
        new_frame.num_per_row = floor(new_frame.max / new_frame.rows)
    end
    if not new_frame.row_growth then
        new_frame.row_growth = 'UP'
    end

    if type(new_frame.sort) ~= 'function' then
        new_frame:SetSort(new_frame.sort)
    end

    new_frame.row_point = row_growth_points[new_frame.row_growth]

    new_frame:SetIconSize()

    if not f.Auras then
        f.Auras = {}
    end

    if new_frame.external then
        -- mixin external-only functions
        new_frame.UpdateVisibility = ExternalAuraFrame_UpdateVisibility
        new_frame.AddAura = ExternalAuraFrame_AddAura
        new_frame.RemoveAura = ExternalAuraFrame_RemoveAura

        -- insert into list of external frames
        if not f.Auras.external_frames then
            f.Auras.external_frames = {}
        end

        new_frame.id = new_frame.id or #f.Auras.external_frames+1
        f.Auras.external_frames[new_frame.id] = new_frame
    else
        -- insert into frame list
        if not f.Auras or not f.Auras.frames then
            f.Auras = { frames = {} }
        end

        new_frame.id = new_frame.id or #f.Auras.frames+1
        f.Auras.frames[new_frame.id] = new_frame
    end

    ele:RunCallback('PostCreateAuraFrame',new_frame)

    return new_frame
end
-- mod functions ###############################################################
function ele:UpdateConfig()
    -- get config from layout
    if not self.enabled then return end
    if type(addon.layout.Auras) ~= 'table' then return end

    FONT = addon.layout.Auras.font or 'Fonts\\FRIZQT__.TTF'
    FONT_SIZE_CD = addon.layout.Auras.font_size_cd or 12
    FONT_SIZE_COUNT = addon.layout.Auras.font_size_count or 10
    FONT_FLAGS = addon.layout.Auras.font_flags or 'OUTLINE'

    COLOUR_SHORT = addon.layout.Auras.colour_short or {1,0,0,1}
    COLOUR_MEDIUM = addon.layout.Auras.colour_medium or {1,1,0,1}
    COLOUR_LONG = addon.layout.Auras.colour_long or {1,1,1,1}
    DECIMAL_THRESHOLD = addon.layout.Auras.decimal_threshold or 2

    TIME_THRESHOLD_SHORT = addon.layout.Auras.time_threshold_short or 5
    TIME_THRESHOLD_LONG = addon.layout.Auras.time_threshold_long or 20
end
-- messages ####################################################################
function ele:Show(f)
    if not self.enabled then return end
    self:FactionUpdate(f)
end
function ele:Hide(f)
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,frame in pairs(f.Auras.frames) do
        if frame.HideAllButtons then
            frame:HideAllButtons()
        else
            frame:Hide()
        end
    end
end
function ele:FactionUpdate(f)
    -- update each aura frame on this nameplate
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,auras_frame in pairs(f.Auras.frames) do
        auras_frame:FactionUpdate()
        auras_frame:Update()
    end
end
function ele:GainedTarget(f)
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,auras_frame in pairs(f.Auras.frames) do
        auras_frame:FactionUpdate()
        auras_frame:Update()
    end
end
function ele:LostTarget(f)
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,auras_frame in pairs(f.Auras.frames) do
        auras_frame:FactionUpdate()
        auras_frame:Update()
    end
end
-- events ######################################################################
function ele:UNIT_AURA(_,f)
    -- update each aura frame on this nameplate
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,auras_frame in pairs(f.Auras.frames) do
        auras_frame:Update()
    end
end
-- aura lib callback ###########################################################
local function AuraLib_UNIT_BUFF(_,unit)
    local f = addon:GetActiveNameplateForUnit(unit)
    if f then
        ele:UNIT_AURA(nil,f)
    end
end
-- register ####################################################################
function ele:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterMessage('Hide')
    self:RegisterMessage('FactionUpdate')
    self:RegisterMessage('GainedTarget')
    self:RegisterMessage('LostTarget')
    self:RegisterUnitEvent('UNIT_AURA')

    if AuraLib then
        AuraLib.RegisterCallback(self,'UNIT_BUFF',AuraLib_UNIT_BUFF)
    end
end
function ele:OnDisable()
    if AuraLib then
        AuraLib.UnregisterAllCallbacks(self)
    end
end
function ele:Initialised()
    if type(addon.layout.Auras) ~= 'table' then
        self:Disable()
        return
    end
    self:UpdateConfig()
end
function ele:Initialise()
    -- register callbacks
    self:RegisterCallback('ArrangeButtons',true)
    self:RegisterCallback('CreateAuraButton',true)
    self:RegisterCallback('PostCreateAuraButton')
    self:RegisterCallback('PostDisplayAuraButton')
    self:RegisterCallback('PostCreateAuraFrame')
    self:RegisterCallback('PostUpdateAuraFrame')
    self:RegisterCallback('DisplayAura',true)

    if kui.CLASSIC and not kui.CATA and not kui.FOREVER then
        AuraLib = LibStub('LibClassicDurations',true)
        if not AuraLib then return end

        AuraLib:Register('KuiNameplates')
        UnitAura = function(...)
            return AuraLib:UnitAura(...)
        end
    end
end
