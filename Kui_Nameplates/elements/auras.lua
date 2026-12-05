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

local function AuraDebug(...)
    if addon.debug_auras then
        print('|cff33ff99[KNP Aura]|r', ...)
    end
end

local player_class
local function GetPlayerClass()
    if not player_class then
        local _, class = UnitClass('player')
        player_class = class
    end
    return player_class
end

local function AuraIsPurgeable(dispel_name, is_stealable, unit, aura_instance_id)
    if not (issecretvalue and issecretvalue(is_stealable)) and is_stealable then
        return true
    end
    if not (issecretvalue and issecretvalue(dispel_name)) and dispel_name then
        local d = strlower(dispel_name)
        if d == 'magic' then
            return true
        elseif d == 'enrage' then
            local pclass = GetPlayerClass()
            return pclass == 'HUNTER' or pclass == 'DRUID' or pclass == 'ROGUE'
        end
    end
    -- On 12.x / kui.FOREVER, dispelName and isStealable on enemy buffs can be secret values;
    -- use IsAuraFilteredOutByInstanceID with RAID_PLAYER_DISPELLABLE to check safely.
    if C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID and unit and aura_instance_id and
       not (issecretvalue and issecretvalue(aura_instance_id))
    then
        local ok, filtered_out = pcall(C_UnitAuras.IsAuraFilteredOutByInstanceID, unit, aura_instance_id, 'HELPFUL|RAID_PLAYER_DISPELLABLE')
        if ok and not (issecretvalue and issecretvalue(filtered_out)) and filtered_out == false then
            return true
        end
    end
    return false
end

-- kui.FOREVER: bulk-fetch the engine's own dispellable set so purgeable
-- buffs are detected automatically, without manual spell lists.
-- Returns a membership set (keyed 'i'..instanceID / 's'..spellID) plus the
-- raw aura list for the merge pass.
local function GetDispellableSet(unitToken)
    local set = {}
    if not (C_UnitAuras and C_UnitAuras.GetUnitAuras) then return set, nil end
    if not unitToken or (issecretvalue and issecretvalue(unitToken)) then return set, nil end
    local ok, auras_list = pcall(C_UnitAuras.GetUnitAuras, unitToken, 'HELPFUL|RAID_PLAYER_DISPELLABLE')
    if not ok or type(auras_list) ~= 'table' then return set, nil end
    for _, auraData in ipairs(auras_list) do
        if type(auraData) == 'table' then
            local inst = auraData.auraInstanceID
            if inst and not (issecretvalue and issecretvalue(inst)) and inst ~= 0 then
                set['i' .. inst] = true
            end
            local sid = auraData.spellId
            if sid and not (issecretvalue and issecretvalue(sid)) and sid ~= 0 then
                if not set['s' .. sid] then set['s' .. sid] = true end
            end
        end
    end
    return set, auras_list
end
local function IsEngineDispellable(set, aura_instance_id, spellid)
    if aura_instance_id and not (issecretvalue and issecretvalue(aura_instance_id)) and aura_instance_id ~= 0 then
        if set['i' .. aura_instance_id] then return true end
    end
    if spellid and not (issecretvalue and issecretvalue(spellid)) and spellid ~= 0 then
        if set['s' .. spellid] then return true end
    end
    return false
end
local function MarkDisplayed(displayed, aura_instance_id, spellid)
    if aura_instance_id and not (issecretvalue and issecretvalue(aura_instance_id)) and aura_instance_id ~= 0 then
        displayed['i' .. aura_instance_id] = true
    end
    if spellid and not (issecretvalue and issecretvalue(spellid)) and spellid ~= 0 then
        displayed['s' .. spellid] = true
    end
end

local function GetAuraSpellName(spellid)
    if (issecretvalue and issecretvalue(spellid)) or not spellid then return nil end
    if C_Spell and C_Spell.GetSpellName then
        local ok, sname = pcall(C_Spell.GetSpellName, spellid)
        if ok and sname and not (issecretvalue and issecretvalue(sname)) and sname ~= '' then
            return sname
        end
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, sinfo = pcall(C_Spell.GetSpellInfo, spellid)
        if ok and type(sinfo) == 'table' and sinfo.name and not (issecretvalue and issecretvalue(sinfo.name)) and sinfo.name ~= '' then
            return sinfo.name
        end
    end
    if _G.GetSpellInfo then
        local ok, sname = pcall(_G.GetSpellInfo, spellid)
        if ok and sname and not (issecretvalue and issecretvalue(sname)) and sname ~= '' then
            return sname
        end
    end
    return nil
end

local function GetSpellTextureSafe(spellid)
    if (issecretvalue and issecretvalue(spellid)) or not spellid then return nil end
    if C_Spell then
        if C_Spell.GetSpellTexture then
            local ok, tex = pcall(C_Spell.GetSpellTexture, spellid)
            if ok and tex and not (issecretvalue and issecretvalue(tex)) then return tex end
        end
        if C_Spell.GetSpellInfo then
            local ok, sinfo = pcall(C_Spell.GetSpellInfo, spellid)
            if ok and type(sinfo) == 'table' and sinfo.iconID and not (issecretvalue and issecretvalue(sinfo.iconID)) then
                return sinfo.iconID
            end
        end
    end
    if _G.GetSpellTexture then
        local ok, tex = pcall(_G.GetSpellTexture, spellid)
        if ok and tex and not (issecretvalue and issecretvalue(tex)) then return tex end
    end
    return nil
end

local CLASS_DEBUFFS = {
    SHAMAN = {
        ['flame shock'] = true,
        ['frost shock'] = true,
        -- NOTE (kui.FOREVER): Earth Shock deals instant damage + interrupt and
        -- applies NO lasting debuff aura in Classic. It must NOT be tracked or
        -- it renders as a permanent phantom (native scan is secret-blocked so
        -- synthetic is the only source). See Searing Lava Spider dump.
        ['earthbind'] = true,
        ['earthbind totem'] = true,
        ['stormstrike'] = true,
    },
    WARLOCK = {
        ['corruption'] = true,
        ['curse of agony'] = true,
        ['curse of shadow'] = true,
        ['curse of the elements'] = true,
        ['curse of weakness'] = true,
        ['curse of recklessness'] = true,
        ['curse of tongues'] = true,
        ['curse of doom'] = true,
        ['curse of exhaustion'] = true,
        ['immolate'] = true,
        ['siphon life'] = true,
        ['fear'] = true,
        ['drain life'] = true,
        ['drain soul'] = true,
        ['drain mana'] = true,
        -- NOTE: 'shadowburn' removed: instant damage, no aura (was phantom).
        ['death coil'] = true,
        ['banish'] = true,
        ['howl of terror'] = true,
    },
    PRIEST = {
        ['shadow word: pain'] = true,
        ['devouring plague'] = true,
        ['holy fire'] = true,
        ['mind flay'] = true,
        ['mind soothe'] = true,
        ['silence'] = true,
        ['psychic scream'] = true,
        ['vampiric embrace'] = true,
        ['shackle undead'] = true,
    },
    DRUID = {
        ['moonfire'] = true,
        ['insect swarm'] = true,
        ['faerie fire'] = true,
        ['faerie fire (feral)'] = true,
        ['rake'] = true,
        ['rip'] = true,
        ['demoralizing roar'] = true,
        ['pounce'] = true,
        ['pounce bleed'] = true,
        ['entangling roots'] = true,
        ['hibernate'] = true,
        ['soothe animal'] = true,
        ['bash'] = true,
        ['feral charge'] = true,
    },
    MAGE = {
        ['frostbolt'] = true,
        ['cone of cold'] = true,
        ['frost nova'] = true,
        ['blizzard'] = true,
        ['fireball'] = true,
        ['pyroblast'] = true,
        ['ignite'] = true,
        ['scorch'] = true,
        ['flamestrike'] = true,
        ['polymorph'] = true,
        -- NOTE: 'slow fall' removed: friendly buff, never a hostile debuff.
        ['winter\'s chill'] = true,
        ['fire vulnerability'] = true,
        ['chilled'] = true,
        ['frostbite'] = true,
        ['blast wave'] = true,
    },
    WARRIOR = {
        ['rend'] = true,
        ['thunder clap'] = true,
        ['demoralizing shout'] = true,
        ['hamstring'] = true,
        ['sunder armor'] = true,
        ['disarm'] = true,
        ['mortal strike'] = true,
        ['piercing howl'] = true,
        ['concussion blow'] = true,
        ['deep wounds'] = true,
        ['mocking blow'] = true,
        ['taunt'] = true,
    },
    ROGUE = {
        ['deadly poison'] = true,
        -- NOTE: 'instant poison' removed: instant damage, no aura (was phantom).
        ['crippling poison'] = true,
        ['mind-numbing poison'] = true,
        ['wound poison'] = true,
        ['gouge'] = true,
        ['kidney shot'] = true,
        ['cheap shot'] = true,
        ['blind'] = true,
        ['sap'] = true,
        ['garrote'] = true,
        ['rupture'] = true,
        ['expose armor'] = true,
        -- NOTE: 'riposte'/'hemorrhage' removed: instant damage, no aura.
    },
    HUNTER = {
        ['hunter\'s mark'] = true,
        ['serpent sting'] = true,
        ['viper sting'] = true,
        ['scorpid sting'] = true,
        ['concussive shot'] = true,
        ['wing clip'] = true,
        ['freezing trap'] = true,
        ['frost trap'] = true,
        ['immolation trap'] = true,
        ['wyvern sting'] = true,
        ['scare beast'] = true,
        ['counterattack'] = true,
    },
    PALADIN = {
        ['judgement of light'] = true,
        ['judgement of wisdom'] = true,
        ['judgement of justice'] = true,
        ['judgement of the crusader'] = true,
        ['hammer of justice'] = true,
        ['repentance'] = true,
    },
}

local CLASS_DEBUFF_DURATIONS = {
    -- SHAMAN
    ['flame shock'] = 12,
    ['frost shock'] = 8,
    ['earthbind'] = 5,
    ['earthbind totem'] = 5,
    ['stormstrike'] = 12,

    -- MAGE
    ['frostbolt'] = 9,
    ['cone of cold'] = 8,
    ['frost nova'] = 8,
    ['polymorph'] = 50,
    ['fireball'] = 8,
    ['pyroblast'] = 12,
    ['ignite'] = 4,
    ['flamestrike'] = 8,
    ['blast wave'] = 6,
    ['scorch'] = 30,
    ['winter\'s chill'] = 15,
    ['fire vulnerability'] = 30,
    -- NOTE: 'slow fall' removed: friendly buff, never tracked as hostile.
    ['detect magic'] = 120,

    -- WARLOCK
    ['corruption'] = 18,
    ['curse of agony'] = 24,
    ['curse of shadow'] = 300,
    ['curse of the elements'] = 300,
    ['curse of weakness'] = 120,
    ['curse of recklessness'] = 120,
    ['curse of tongues'] = 30,
    ['curse of doom'] = 60,
    ['curse of exhaustion'] = 12,
    ['immolate'] = 15,
    ['siphon life'] = 30,
    ['fear'] = 20,
    ['death coil'] = 3,
    ['howl of terror'] = 15,
    ['banish'] = 30,
    -- NOTE: 'shadowburn' removed: instant damage, no aura.
    ['shadow vulnerability'] = 12,

    -- PRIEST
    ['shadow word: pain'] = 18,
    ['devouring plague'] = 24,
    ['holy fire'] = 10,
    ['mind flay'] = 3,
    ['psychic scream'] = 8,
    ['silence'] = 5,
    ['mind soothe'] = 15,
    ['shackle undead'] = 50,
    ['shadow vulnerability'] = 15,
    ['vampiric embrace'] = 60,
    -- NOTE: 'mind vision' removed: not a hostile debuff, never tracked.

    -- DRUID
    ['moonfire'] = 12,
    ['insect swarm'] = 12,
    ['faerie fire'] = 40,
    ['faerie fire (feral)'] = 40,
    ['entangling roots'] = 27,
    ['rip'] = 12,
    ['rake'] = 9,
    ['pounce'] = 18,
    ['pounce bleed'] = 18,
    ['demoralizing roar'] = 30,
    ['hibernate'] = 40,
    ['bash'] = 4,
    ['feral charge'] = 4,

    -- WARRIOR
    ['rend'] = 21,
    ['hamstring'] = 15,
    ['thunder clap'] = 30,
    ['demoralizing shout'] = 30,
    ['sunder armor'] = 30,
    ['piercing howl'] = 6,
    ['disarm'] = 10,
    ['mortal strike'] = 10,
    ['concussion blow'] = 5,
    ['mocking blow'] = 6,
    ['taunt'] = 3,
    ['deep wounds'] = 12,

    -- ROGUE
    ['garrote'] = 18,
    ['rupture'] = 16,
    ['kidney shot'] = 6,
    ['cheap shot'] = 4,
    ['blind'] = 10,
    ['gouge'] = 4,
    ['sap'] = 45,
    ['expose armor'] = 30,
    ['crippling poison'] = 12,
    ['deadly poison'] = 12,
    ['mind-numbing poison'] = 14,
    ['wound poison'] = 15,

    -- HUNTER
    ['hunter\'s mark'] = 120,
    ['serpent sting'] = 15,
    ['viper sting'] = 8,
    ['scorpid sting'] = 20,
    ['concussive shot'] = 4,
    ['wing clip'] = 10,
    ['freezing trap'] = 20,
    ['frost trap'] = 30,
    ['immolation trap'] = 15,
    ['wyvern sting'] = 12,
    ['scare beast'] = 20,
    ['counterattack'] = 5,

    -- PALADIN (Classic: judgements 10s, HoJ 6s stun, Repentance 6s PvP / 60s PvE -> 6s safe)
    ['judgement of light'] = 10,
    ['judgement of wisdom'] = 10,
    ['judgement of justice'] = 10,
    ['judgement of the crusader'] = 10,
    ['hammer of justice'] = 6,
    ['repentance'] = 6,
}

local DEBUFF_MAX_STACKS = {
    ['sunder armor'] = 5,
    ['deadly poison'] = 5,
    ['winter\'s chill'] = 5,
    ['shadow vulnerability'] = 5,
    ['scorch'] = 5,
}

local tracked_guid_debuffs = {}
local player_spells = {}
local recent_player_casts = {}
local target_auras = {}

-- kui.FOREVER: synthetic tracked debuffs must never outlive server truth.
-- TRACKED_CONFIRM_GRACE covers UNIT_AURA replication delay after a cast.
-- After the grace window, a tracked entry is only shown when the native
-- scan was secret-blocked or the aura is confirmed in the UNIT_AURA cache.
-- Otherwise the cast missed / was resisted / dodged and must not display.
local TRACKED_CONFIRM_GRACE = 3
local RECENT_CAST_TTL = 60

local function IsRecentCast(key)
    local t = key and recent_player_casts[key]
    if not t then return false end
    if (issecretvalue and issecretvalue(t)) then return false end
    local now = GetTime()
    if not now or (issecretvalue and issecretvalue(now)) then return true end
    if (now - t) > RECENT_CAST_TTL then
        recent_player_casts[key] = nil
        return false
    end
    return true
end

local function TrackedAuraConfirmedInCache(cache, base_name, spellId, aura_name)
    if not cache then return false end
    for _, auraData in pairs(cache) do
        if type(auraData) == 'table' then
            local cid = auraData.spellId
            if spellId and cid and not (issecretvalue and issecretvalue(cid)) and cid == spellId then
                return true
            end
            local cname = auraData.name
            if cname and not (issecretvalue and issecretvalue(cname)) then
                local lower = strlower(cname)
                local cbase = lower:gsub('%s*%b()', ''):gsub('^%s+', ''):gsub('%s+$', '')
                if (base_name and (lower == base_name or cbase == base_name)) or
                   (aura_name and (lower == aura_name or cbase == aura_name)) then
                    return true
                end
            end
        end
    end
    return false
end

local function AddPlayerSpell(name, id)
    if id and not (issecretvalue and issecretvalue(id)) and id > 0 then
        player_spells[id] = true
        if (issecretvalue and issecretvalue(name)) or not name or name == '' then
            name = GetAuraSpellName(id)
        end
    end
    if name and not (issecretvalue and issecretvalue(name)) and name ~= '' then
        local lower_name = strlower(name)
        player_spells[lower_name] = true

        -- Strip rank/form like (Rank 1) or (Feral)
        local base_name = lower_name:gsub('%s*%b()', ''):gsub('^%s+', ''):gsub('%s+$', '')
        if base_name ~= '' then
            player_spells[base_name] = true
            -- Strip trailing " totem" (e.g. "earthbind totem" -> "earthbind")
            local totem_base = base_name:gsub('%s*totem$', '')
            if totem_base ~= '' then
                player_spells[totem_base] = true
            end
        end
    end
end

local function UpdatePlayerSpells()
    -- Guard against execution in combat: scanning spellbooks/action bars in combat causes taint
    if InCombatLockdown and InCombatLockdown() then
        return
    end

    -- Method 0: Pre-populate known debuffs for player's class
    local pclass = GetPlayerClass()
    if pclass and CLASS_DEBUFFS[pclass] then
        for debuff_name in pairs(CLASS_DEBUFFS[pclass]) do
            player_spells[debuff_name] = true
        end
    end

    local player_bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
    local pet_bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet) or 1

    -- Method 1: Modern C_SpellBook tab / skill line iteration
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo then
        local ok_lines, numTabs = pcall(C_SpellBook.GetNumSpellBookSkillLines)
        if ok_lines and numTabs and numTabs > 0 then
            for tab = 1, numTabs do
                local ok_tab, info = pcall(C_SpellBook.GetSpellBookSkillLineInfo, tab)
                if ok_tab and info and info.numSpellBookItems and info.numSpellBookItems > 0 then
                    local offset = info.itemIndexOffset or 0
                    for slot = offset + 1, offset + info.numSpellBookItems do
                        for _, bank in ipairs({ player_bank, pet_bank }) do
                            if C_SpellBook.GetSpellBookItemInfo then
                                local ok_info, itemInfo, extraID = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
                                if ok_info and itemInfo then
                                    if type(itemInfo) == 'table' then
                                        local is_future = false
                                        if Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell then
                                            if itemInfo.itemType == Enum.SpellBookItemType.FutureSpell then
                                                is_future = true
                                            end
                                        end
                                        if not is_future then
                                            local sid = itemInfo.spellID or itemInfo.actionID
                                            local sname = itemInfo.name
                                            if (not sname or sname == '') and sid then
                                                sname = GetAuraSpellName(sid)
                                            end
                                            AddPlayerSpell(sname, sid)
                                        end
                                    else
                                        local itemType = itemInfo
                                        local actionID = extraID
                                        if itemType ~= 'FUTURESPELL' and actionID and actionID > 0 then
                                            AddPlayerSpell(GetAuraSpellName(actionID), actionID)
                                        end
                                    end
                                end
                            end
                            if C_SpellBook.GetSpellBookItemName then
                                local ok_name, name = pcall(C_SpellBook.GetSpellBookItemName, slot, bank)
                                if ok_name and name and name ~= '' then
                                    AddPlayerSpell(name, nil)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Method 2: Classic GetNumSpellTabs / GetSpellTabInfo
    if GetNumSpellTabs and GetSpellTabInfo then
        local ok_tabs, numTabs = pcall(GetNumSpellTabs)
        if ok_tabs and numTabs and numTabs > 0 then
            for tab = 1, numTabs do
                local ok_tab, _, _, offset, numSpells = pcall(GetSpellTabInfo, tab)
                if ok_tab and offset and numSpells and numSpells > 0 then
                    for slot = offset + 1, offset + numSpells do
                        for _, bookType in ipairs({ 'spell', 'pet' }) do
                            local sname, sid
                            if GetSpellBookItemName then
                                local ok_name, name = pcall(GetSpellBookItemName, slot, bookType)
                                if ok_name and name and name ~= '' then sname = name end
                            end
                            if GetSpellBookItemInfo then
                                local ok_info, itemType, id = pcall(GetSpellBookItemInfo, slot, bookType)
                                if ok_info and itemType ~= 'FUTURESPELL' and id and id > 0 then sid = id end
                            end
                            if sname or sid then
                                AddPlayerSpell(sname, sid)
                            end
                        end
                    end
                end
            end
        end
    end

    -- Method 3: Flat scan (slots 1 to 500) covering any standalone slots without tab index
    for slot = 1, 500 do
        if C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
            for _, bank in ipairs({ player_bank, pet_bank }) do
                local ok_info, itemInfo, extraID = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
                if ok_info and itemInfo then
                    if type(itemInfo) == 'table' then
                        local is_future = false
                        if Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell then
                            if itemInfo.itemType == Enum.SpellBookItemType.FutureSpell then
                                is_future = true
                            end
                        end
                        if not is_future then
                            local sid = itemInfo.spellID or itemInfo.actionID
                            local sname = itemInfo.name
                            if (not sname or sname == '') and sid then
                                sname = GetAuraSpellName(sid)
                            end
                            AddPlayerSpell(sname, sid)
                        end
                    elseif itemInfo ~= 'FUTURESPELL' and extraID and extraID > 0 then
                        AddPlayerSpell(nil, extraID)
                    end
                end
                if C_SpellBook.GetSpellBookItemName then
                    local ok_name, name = pcall(C_SpellBook.GetSpellBookItemName, slot, bank)
                    if ok_name and name and name ~= '' then
                        AddPlayerSpell(name, nil)
                    end
                end
            end
        end
        if GetSpellBookItemName or GetSpellBookItemInfo then
            for _, bookType in ipairs({ 'spell', 'pet' }) do
                local sname, sid
                if GetSpellBookItemName then
                    local ok_name, name = pcall(GetSpellBookItemName, slot, bookType)
                    if ok_name and name and name ~= '' then sname = name end
                end
                if GetSpellBookItemInfo then
                    local ok_info, itemType, id = pcall(GetSpellBookItemInfo, slot, bookType)
                    if ok_info and itemType ~= 'FUTURESPELL' and id and id > 0 then sid = id end
                end
                if sname or sid then
                    AddPlayerSpell(sname, sid)
                end
            end
        end
    end

    -- Method 4: Scan Action Bars (slots 1 to 120)
    if GetActionInfo then
        for slot = 1, 120 do
            local ok_act, actionType, id = pcall(GetActionInfo, slot)
            if ok_act and id and id > 0 then
                if actionType == 'spell' then
                    AddPlayerSpell(nil, id)
                elseif actionType == 'macro' and GetMacroSpell then
                    local ok_m, spellId = pcall(GetMacroSpell, id)
                    if ok_m and spellId and spellId > 0 then
                        AddPlayerSpell(nil, spellId)
                    end
                end
            end
        end
    end

    -- Method 5: Scan Player Class Talents (passive debuff procs like Deep Wounds, Ignite)
    if GetNumTalents and GetTalentInfo then
        local numTabs = 3
        if GetNumTalentTabs then
            local ok_tabs, n = pcall(GetNumTalentTabs)
            if ok_tabs and n then numTabs = n end
        end
        for tab = 1, numTabs do
            local ok_n, numTalents = pcall(GetNumTalents, tab)
            numTalents = (ok_n and numTalents) or 0
            for t = 1, numTalents do
                local ok_t, name, _, _, _, curRank = pcall(GetTalentInfo, tab, t)
                if ok_t and name and curRank and curRank > 0 then
                    AddPlayerSpell(name, nil)
                end
            end
        end
    end

    if addon.debug_auras then
        local count = 0
        for _ in pairs(player_spells) do count = count + 1 end
        AuraDebug(string.format('UpdatePlayerSpells completed: %d learned/class debuffs tracked', count))
    end
end

local function OnSpellcastSucceeded(unit, spellID)
    if unit ~= 'player' then return end
    if (issecretvalue and issecretvalue(spellID)) or not spellID then return end

    local now = GetTime()
    recent_player_casts[spellID] = now
    AddPlayerSpell(nil, spellID)

    local sname = GetAuraSpellName(spellID)
    local base_name
    if sname and not (issecretvalue and issecretvalue(sname)) then
        local lower_name = strlower(sname)
        base_name = lower_name:gsub('%s*%b()', ''):gsub('^%s+', ''):gsub('%s+$', '')
        recent_player_casts[lower_name] = now
        if base_name ~= '' then
            recent_player_casts[base_name] = now
            local totem_base = base_name:gsub('%s*totem$', '')
            if totem_base ~= '' then
                recent_player_casts[totem_base] = now
            end
        end
        AddPlayerSpell(sname, spellID)
    end

    -- Option B: Client-side Debuff Tracking for hostile targets.
    -- Only spells with a known aura duration in CLASS_DEBUFF_DURATIONS are
    -- tracked. Membership in CLASS_DEBUFFS alone is NOT enough: instant
    -- damage/interrupt spells with no aura (e.g. Earth Shock) would otherwise
    -- render as full-duration phantoms while native scan is secret-blocked.
    if base_name and base_name ~= '' then
        local is_known_debuff = (CLASS_DEBUFF_DURATIONS[base_name] ~= nil)

        if is_known_debuff then
            local duration = CLASS_DEBUFF_DURATIONS[base_name]
            local target_guid = nil
            if UnitExists and UnitExists('target') and not UnitIsUnit('target', 'player') and (not UnitCanAttack or UnitCanAttack('player', 'target')) then
                if UnitGUID then target_guid = UnitGUID('target') end
            end
            if not target_guid and UnitExists and UnitExists('mouseover') and not UnitIsUnit('mouseover', 'player') and (not UnitCanAttack or UnitCanAttack('player', 'mouseover')) then
                if UnitGUID then target_guid = UnitGUID('mouseover') end
            end

            if target_guid and not (issecretvalue and issecretvalue(target_guid)) then
                tracked_guid_debuffs[target_guid] = tracked_guid_debuffs[target_guid] or {}
                local existing = tracked_guid_debuffs[target_guid][base_name]
                local cur_stacks = 1
                local max_stacks = DEBUFF_MAX_STACKS[base_name] or 1
                if existing and existing.expirationTime and existing.expirationTime > now then
                    cur_stacks = math.min(max_stacks, (existing.applications or 1) + 1)
                end

                local tex = GetSpellTextureSafe(spellID)
                tracked_guid_debuffs[target_guid][base_name] = {
                    spellId = spellID,
                    name = sname,
                    icon = tex,
                    duration = duration,
                    expirationTime = now + duration,
                    castTime = now,
                    applications = cur_stacks,
                    sourceUnit = 'player',
                    isFromPlayerOrPlayerPet = true,
                    canApplyAura = true,
                    isHarmful = true,
                    own = true,
                }

                if addon.debug_auras then
                    AuraDebug(string.format('Tracked debuff applied: "%s" on guid %s (dur=%ds, stacks=%d)',
                        tostring(sname), tostring(target_guid), duration, cur_stacks))
                end

                -- Trigger instant update on target nameplate if active
                local f = addon.GetActiveNameplateForUnit and addon:GetActiveNameplateForUnit('target')
                if f and f.Auras and f.Auras.frames then
                    for _, auras_frame in pairs(f.Auras.frames) do
                        auras_frame:Update()
                    end
                end
            end
        end
    end
end

local spells_update_pending = false
local player_event_frame = CreateFrame('Frame')
player_event_frame:SetScript('OnEvent', function(_, event, unit, _, spellID)
    if event == 'UNIT_SPELLCAST_SUCCEEDED' then
        OnSpellcastSucceeded(unit, spellID)
    elseif event == 'PLAYER_TARGET_CHANGED' then
        local f = addon.GetActiveNameplateForUnit and addon:GetActiveNameplateForUnit('target')
        if f and f.Auras and f.Auras.frames then
            for _, auras_frame in pairs(f.Auras.frames) do
                auras_frame:Update()
            end
        end
    elseif event == 'PLAYER_REGEN_ENABLED' then
        if spells_update_pending then
            spells_update_pending = false
            UpdatePlayerSpells()
        end
        -- Clean up expired debuffs across all tracked GUIDs
        local now = GetTime()
        for guid, debuffs in pairs(tracked_guid_debuffs) do
            for k, d in pairs(debuffs) do
                if not d.expirationTime or d.expirationTime <= now then
                    debuffs[k] = nil
                end
            end
            if not next(debuffs) then
                tracked_guid_debuffs[guid] = nil
            end
        end
    elseif event == 'SPELLS_CHANGED' or event == 'PLAYER_ENTERING_WORLD' or event == 'PLAYER_LOGIN' or event == 'PLAYER_ALIVE' or event == 'CHARACTER_POINTS_CHANGED' or event == 'PLAYER_TALENT_UPDATE' then
        if InCombatLockdown and InCombatLockdown() then
            spells_update_pending = true
        else
            UpdatePlayerSpells()
        end
    end
end)
if player_event_frame.RegisterUnitEvent then
    player_event_frame:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
else
    player_event_frame:RegisterEvent('UNIT_SPELLCAST_SUCCEEDED')
end
player_event_frame:RegisterEvent('SPELLS_CHANGED')
player_event_frame:RegisterEvent('PLAYER_ENTERING_WORLD')
player_event_frame:RegisterEvent('PLAYER_LOGIN')
player_event_frame:RegisterEvent('PLAYER_REGEN_ENABLED')
player_event_frame:RegisterEvent('PLAYER_ALIVE')
player_event_frame:RegisterEvent('PLAYER_TARGET_CHANGED')
if pcall(player_event_frame.RegisterEvent, player_event_frame, 'CHARACTER_POINTS_CHANGED') then end
if pcall(player_event_frame.RegisterEvent, player_event_frame, 'PLAYER_TALENT_UPDATE') then end

local function IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, name, canApplyAura)
    -- 1. Native retail engine confirmation
    if not (issecretvalue and issecretvalue(isFromPlayerOrPlayerPet)) and isFromPlayerOrPlayerPet then
        return true
    end
    if not (issecretvalue and issecretvalue(caster)) and caster and caster ~= '' then
        if caster == 'player' or caster == 'pet' or caster == 'vehicle' then
            return true
        end
        if UnitIsUnit and (UnitIsUnit(caster, 'player') or UnitIsUnit(caster, 'pet')) then
            return true
        end
        -- In Retail (not Classic / Forever), if a known non-player unit token is explicitly provided, it's not ours
        if not kui.CLASSIC and not kui.FOREVER then
            return false
        end
    end

    -- 2. Classic / Forever fallback for enemy debuffs where server omits caster
    if kui.CLASSIC or kui.FOREVER then
        local sname = name and not (issecretvalue and issecretvalue(name)) and strlower(name)
        local sid = spellid and not (issecretvalue and issecretvalue(spellid)) and spellid
        local sbase = sname and sname:gsub('%s*%b()', ''):gsub('^%s+', ''):gsub('%s+$', '')

        -- Check known player class debuffs
        local pclass = GetPlayerClass()
        if pclass and CLASS_DEBUFFS[pclass] then
            if sname and CLASS_DEBUFFS[pclass][sname] then
                return true
            end
            if sbase and CLASS_DEBUFFS[pclass][sbase] then
                return true
            end
        end

        -- Check learned player spells table (from spellbook, talents, action bars)
        if sname and player_spells[sname] then
            return true
        end
        if sbase and player_spells[sbase] then
            return true
        end
        if sid and player_spells[sid] then
            return true
        end

        -- Check recent player casts (time-bounded: stale casts must not
        -- permanently claim other players' same-name debuffs as ours)
        if sname and IsRecentCast(sname) then
            return true
        end
        if sbase and IsRecentCast(sbase) then
            return true
        end
        if sid and IsRecentCast(sid) then
            return true
        end

        -- Check Blizzard spell known APIs
        if sid then
            if C_SpellBook then
                local player_bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
                if C_SpellBook.IsSpellInSpellBook and C_SpellBook.IsSpellInSpellBook(sid, player_bank) then
                    return true
                end
                if C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(sid, player_bank) then
                    return true
                end
            end
            if IsSpellKnown and IsSpellKnown(sid, false) then
                return true
            end
            if IsPlayerSpell and IsPlayerSpell(sid) then
                return true
            end
        end

        -- canApplyAura positive confirmation (if true, player can definitely apply it)
        if not (issecretvalue and issecretvalue(canApplyAura)) and canApplyAura then
            return true
        end

        -- Rogue poisons fallback
        if pclass == 'ROGUE' and sname and (sname:find('poison') or sname:find('venom')) then
            return true
        end

        -- Solo play fallback: when not in a group or raid, any debuff on the enemy is from the player!
        if (not IsInGroup or not IsInGroup()) and (not IsInRaid or not IsInRaid()) then
            return true
        end
    end

    return false
end

local UnitAura = function(unitToken, index, filter)
    if C_UnitAuras then
        local had_error = false
        local secret_blocked = false
        local ok, auraData
        if C_UnitAuras.GetAuraDataByIndex then
            ok, auraData = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, filter)
            if not ok then
                had_error = true
                if auraData and type(auraData) == 'string' and auraData:find('secret') then
                    secret_blocked = true
                end
                if addon.debug_auras and index == 1 then
                    AuraDebug(string.format('UnitAura ERR [%s idx %d %s]: %s', tostring(unitToken), index, tostring(filter), tostring(auraData)))
                end
            end
        end
        -- Fallback 0: Try narrower native filters to bypass secret enemy auras on 12.x / kui.FOREVER
        if (not ok or not auraData) and filter and C_UnitAuras.GetAuraDataByIndex then
            if filter:find('HELPFUL') and not filter:find('RAID_PLAYER_DISPELLABLE') then
                local r_filter = filter .. '|RAID_PLAYER_DISPELLABLE'
                local rok, rdata = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, r_filter)
                if rok and rdata then
                    ok, auraData = rok, rdata
                    secret_blocked = false
                end
            elseif not filter:find('PLAYER') then
                local p_filter = filter .. '|PLAYER'
                local pok, pdata = pcall(C_UnitAuras.GetAuraDataByIndex, unitToken, index, p_filter)
                if pok and pdata then
                    ok, auraData = pok, pdata
                    secret_blocked = false
                end
            end
        end
        if secret_blocked then
            return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, true, nil, true
        end
        -- Fallback 1: C_UnitAuras.GetAuraSlots and GetAuraDataBySlot (modern Dragonflight / Midnight slot API)
        if (not ok or not auraData) and C_UnitAuras.GetAuraSlots and C_UnitAuras.GetAuraDataBySlot then
            local sok, continuationToken, s1, s2, s3, s4, s5, s6, s7, s8, s9, s10 = pcall(C_UnitAuras.GetAuraSlots, unitToken, filter, 10)
            if sok then
                local slots = { s1, s2, s3, s4, s5, s6, s7, s8, s9, s10 }
                local slot = slots[index]
                if slot then
                    local dok, ddata = pcall(C_UnitAuras.GetAuraDataBySlot, unitToken, slot)
                    if dok and ddata then
                        ok = true
                        auraData = ddata
                    end
                end
            end
        end
        -- Fallback 2: AuraUtil.ForEachAura
        if (not ok or not auraData) and AuraUtil and AuraUtil.ForEachAura then
            local curr_idx = 0
            pcall(AuraUtil.ForEachAura, unitToken, filter, index, function(aData)
                curr_idx = curr_idx + 1
                if curr_idx == index then
                    ok = true
                    auraData = aData
                    return true
                end
            end, true)
        end
        if (not ok or not auraData) and filter and filter:find('HARMFUL') and C_UnitAuras.GetDebuffDataByIndex then
            local dok, ddata = pcall(C_UnitAuras.GetDebuffDataByIndex, unitToken, index, filter)
            if dok and ddata then
                ok, auraData = dok, ddata
            elseif not dok then
                had_error = true
            end
        end
        if (not ok or not auraData) and filter and filter:find('HELPFUL') and C_UnitAuras.GetBuffDataByIndex then
            local bok, bdata = pcall(C_UnitAuras.GetBuffDataByIndex, unitToken, index, filter)
            if bok and bdata then
                ok, auraData = bok, bdata
            elseif not bok then
                had_error = true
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
            local icon = auraData.icon
            if (issecretvalue and issecretvalue(icon)) or not icon then
                if not (issecretvalue and issecretvalue(spellId)) and spellId then
                    if C_Spell and C_Spell.GetSpellTexture then
                        local tok, tex = pcall(C_Spell.GetSpellTexture, spellId)
                        if tok and tex then icon = tex end
                    elseif _G.GetSpellTexture then
                        local tok, tex = pcall(_G.GetSpellTexture, spellId)
                        if tok and tex then icon = tex end
                    end
                end
            end
            return name,
                   icon,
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
                   false,
                   auraData.auraInstanceID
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
        return (a_exp and not b_exp) and true or false
    end
end
local auras_sort = function(a,b)
    -- sort template; sort unused buttons
    if not a.index and not b.index then
        return false
    elseif a.index and not b.index then
        return true
    elseif not a.index and b.index then
        return false
    end

    -- always prioritize player's own auras before other players' auras
    local a_own = not not a.own
    local b_own = not not b.own
    if a_own ~= b_own then
        return a_own
    end

    -- and call the frame's desired sort function
    if a.parent and a.parent.sort then
        return a.parent.sort(a,b)
    end
    return index_sort(a,b)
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
            self:StopPulsate()
            self.cd:SetText('')
            self:SetScript('OnUpdate',nil)
            self:Hide()
            if self.parent and self.parent.Update then
                self.parent:Update()
            end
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

    if addon.debug_auras then
        AuraDebug(string.format('GetAuras on [%s] (unit: %s, filter: %s)', tostring(query_unit), tostring(unit), tostring(filter)))
    end

    local found_any = false
    local nil_count = 0
    local secret_blocked_unit = false

    -- kui.FOREVER: prefetch the engine's dispellable set for purge frames so
    -- detection below is automatic (no manual spell lists); anything missed
    -- by the index scan is merged in afterwards
    local dispellable, dispellable_list = {}, nil
    if self.purge then
        dispellable, dispellable_list = GetDispellableSet(query_unit)
    end
    local displayed = {}
    for i = 1, 40 do
        local name, icon, count, dispel_name, duration, expiration, caster, is_stealable,
              nps_own, spellid, canApplyAura, isBossAura, isFromPlayerOrPlayerPet, nps_all, is_secret_slot, aura_instance_id, secret_blocked =
              UnitAura(query_unit, i, filter)

        if secret_blocked then
            secret_blocked_unit = true
            break
        end

        local has_icon = not (issecretvalue and issecretvalue(icon)) and icon
        local has_sid = not (issecretvalue and issecretvalue(spellid)) and spellid
        local is_name_empty = (issecretvalue and issecretvalue(name)) or not name
        if not has_icon and not has_sid and is_name_empty then
            if not is_secret_slot then
                nil_count = nil_count + 1
                local max_nil = found_any and 2 or 5
                if nil_count >= max_nil then break end
            else
                nil_count = 0
            end
        else
            nil_count = 0

            if is_name_empty and has_sid then
                name = GetAuraSpellName(spellid)
            end
            if ((issecretvalue and issecretvalue(icon)) or not icon) and has_sid then
                if C_Spell and C_Spell.GetSpellTexture then
                    local ok, tex = pcall(C_Spell.GetSpellTexture, spellid)
                    if ok and tex then icon = tex end
                elseif _G.GetSpellTexture then
                    local ok, tex = pcall(_G.GetSpellTexture, spellid)
                    if ok and tex then icon = tex end
                end
            end

            local can_purge = AuraIsPurgeable(dispel_name, is_stealable, query_unit, aura_instance_id)
                or (self.purge and IsEngineDispellable(dispellable, aura_instance_id, spellid))
            local should_show = self:ShouldShowAura(spellid, name, duration, caster, can_purge, nps_own, nps_all, i, isFromPlayerOrPlayerPet, canApplyAura)
            if addon.debug_auras then
                local own = IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, name, canApplyAura)
                local is_sec_dur = issecretvalue and issecretvalue(duration)
                local dur_str = is_sec_dur and '<sec>' or tostring(duration)
                AuraDebug(string.format('  [%d] "%s" (id=%s, own=%s, caster=%s, fromPlayer=%s, dur=%s) -> %s',
                    i, tostring(name), tostring(spellid), tostring(own), tostring(caster), tostring(isFromPlayerOrPlayerPet), dur_str, should_show and '|cff88ff88SHOW|r' or '|cffff8888HIDE|r'))
            end
            if should_show then
                self:DisplayButton(spellid, icon, count, duration, expiration, caster, can_purge, i, isFromPlayerOrPlayerPet, aura_instance_id, canApplyAura, name)
                MarkDisplayed(displayed, aura_instance_id, spellid)
                found_any = true
            end
        end
    end

    -- If querying 'target' yielded no auras but nameplate unit token exists, query unit directly as fallback
    if not found_any and not secret_blocked_unit and query_unit ~= unit and unit then
        nil_count = 0
        for i = 1, 40 do
            local name, icon, count, dispel_name, duration, expiration, caster, is_stealable,
                  nps_own, spellid, canApplyAura, isBossAura, isFromPlayerOrPlayerPet, nps_all, is_secret_slot, aura_instance_id, secret_blocked =
                  UnitAura(unit, i, filter)

            if secret_blocked then
                secret_blocked_unit = true
                break
            end

            local has_icon = not (issecretvalue and issecretvalue(icon)) and icon
            local has_sid = not (issecretvalue and issecretvalue(spellid)) and spellid
            local is_name_empty = (issecretvalue and issecretvalue(name)) or not name
            if not has_icon and not has_sid and is_name_empty then
                if not is_secret_slot then
                    nil_count = nil_count + 1
                    local max_nil = found_any and 2 or 5
                    if nil_count >= max_nil then break end
                else
                    nil_count = 0
                end
            else
                nil_count = 0

                if is_name_empty and has_sid then
                    name = GetAuraSpellName(spellid)
                end
                if ((issecretvalue and issecretvalue(icon)) or not icon) and has_sid then
                    if C_Spell and C_Spell.GetSpellTexture then
                        local ok, tex = pcall(C_Spell.GetSpellTexture, spellid)
                        if ok and tex then icon = tex end
                    elseif _G.GetSpellTexture then
                        local ok, tex = pcall(_G.GetSpellTexture, spellid)
                        if ok and tex then icon = tex end
                    end
                end

                local can_purge = AuraIsPurgeable(dispel_name, is_stealable, unit, aura_instance_id)
                    or (self.purge and IsEngineDispellable(dispellable, aura_instance_id, spellid))
                local should_show = self:ShouldShowAura(spellid, name, duration, caster, can_purge, nps_own, nps_all, i, isFromPlayerOrPlayerPet, canApplyAura)
                if addon.debug_auras then
                    local own = IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, name, canApplyAura)
                    local is_sec_dur = issecretvalue and issecretvalue(duration)
                    local dur_str = is_sec_dur and '<sec>' or tostring(duration)
                    AuraDebug(string.format('  [fallback %d] "%s" (id=%s, own=%s, dur=%s) -> %s',
                        i, tostring(name), tostring(spellid), tostring(own), dur_str, should_show and '|cff88ff88SHOW|r' or '|cffff8888HIDE|r'))
                end
                if should_show then
                    self:DisplayButton(spellid, icon, count, duration, expiration, caster, can_purge, i, isFromPlayerOrPlayerPet, aura_instance_id, canApplyAura, name)
                    MarkDisplayed(displayed, aura_instance_id, spellid)
                    found_any = true
                end
            end
        end
    end

    -- kui.FOREVER: merge any engine-flagged dispellable buffs the index scans
    -- missed (secret-blocked slots, early nil-break). Displayed auras are
    -- skipped via the per-run set so nothing shows twice.
    if self.purge and type(dispellable_list) == 'table' then
        for idx, auraData in ipairs(dispellable_list) do
            if type(auraData) == 'table' then
                local instID = auraData.auraInstanceID
                local spellId = auraData.spellId
                local inst_valid = instID and not (issecretvalue and issecretvalue(instID)) and instID ~= 0
                local sid_valid = spellId and not (issecretvalue and issecretvalue(spellId)) and spellId ~= 0
                local already = (inst_valid and displayed['i' .. instID]) or
                    (not inst_valid and sid_valid and displayed['s' .. spellId])
                if not already then
                    local name = auraData.name
                    if (issecretvalue and issecretvalue(name)) or not name then
                        name = GetAuraSpellName(spellId)
                    end
                    local icon = auraData.icon
                    if (issecretvalue and issecretvalue(icon)) or not icon then
                        if sid_valid then
                            if C_Spell and C_Spell.GetSpellTexture then
                                local tok, tex = pcall(C_Spell.GetSpellTexture, spellId)
                                if tok and tex then icon = tex end
                            elseif _G.GetSpellTexture then
                                local tok, tex = pcall(_G.GetSpellTexture, spellId)
                                if tok and tex then icon = tex end
                            end
                        end
                    end
                    local should_show = self:ShouldShowAura(spellId, name, auraData.duration, auraData.sourceUnit, true, auraData.nameplateShowPersonal, auraData.nameplateShowAll, instID or idx, auraData.isFromPlayerOrPlayerPet, auraData.canApplyAura)
                    if should_show then
                        self:DisplayButton(spellId, icon, auraData.applications, auraData.duration, auraData.expirationTime, auraData.sourceUnit, true, instID or idx, auraData.isFromPlayerOrPlayerPet, instID, auraData.canApplyAura, name)
                        MarkDisplayed(displayed, instID, spellId)
                        found_any = true
                    end
                end
            end
        end
    end

    -- If index-based scans were blocked by secret/private aura restrictions,
    -- display auras from the event-driven UNIT_AURA updateInfo cache
    if not found_any and secret_blocked_unit then
        local cache_source = (query_unit == 'target' and target_auras and next(target_auras) and target_auras) or
                             (self.parent and self.parent.unit_auras)
        if cache_source and next(cache_source) then
            for instID, auraData in pairs(cache_source) do
                local matches_filter = false
                local is_harm = not (issecretvalue and issecretvalue(auraData.isHarmful)) and auraData.isHarmful
                local is_help = not (issecretvalue and issecretvalue(auraData.isHelpful)) and auraData.isHelpful
                if filter == 'HELPFUL' and not is_help and C_UnitAuras and C_UnitAuras.IsAuraFilteredOutByInstanceID and
                   not (issecretvalue and issecretvalue(instID))
                then
                    local fok, filtered_out = pcall(C_UnitAuras.IsAuraFilteredOutByInstanceID, query_unit, instID, 'HELPFUL')
                    if fok and not (issecretvalue and issecretvalue(filtered_out)) and filtered_out == false then
                        is_help = true
                    end
                end
                if filter == 'HARMFUL' and (is_harm or not is_help) then
                    matches_filter = true
                elseif filter == 'HELPFUL' and is_help then
                    matches_filter = true
                end
                if matches_filter then
                    local spellId = auraData.spellId
                    local name = auraData.name
                    if (issecretvalue and issecretvalue(name)) or not name then
                        name = GetAuraSpellName(spellId)
                    end
                    local icon = auraData.icon
                    if (issecretvalue and issecretvalue(icon)) or not icon then
                        if not (issecretvalue and issecretvalue(spellId)) and spellId then
                            if C_Spell and C_Spell.GetSpellTexture then
                                local ok, tex = pcall(C_Spell.GetSpellTexture, spellId)
                                if ok and tex then icon = tex end
                            elseif _G.GetSpellTexture then
                                local ok, tex = pcall(_G.GetSpellTexture, spellId)
                                if ok and tex then icon = tex end
                            end
                        end
                    end
                    local can_purge = AuraIsPurgeable(auraData.dispelName, auraData.isStealable, query_unit, instID)
                    local should_show = self:ShouldShowAura(spellId, name, auraData.duration, auraData.sourceUnit, can_purge, auraData.nameplateShowPersonal, auraData.nameplateShowAll, instID, auraData.isFromPlayerOrPlayerPet, auraData.canApplyAura)
                    if addon.debug_auras then
                        local own = IsAuraFromPlayer(auraData.isFromPlayerOrPlayerPet, auraData.sourceUnit, spellId, name, auraData.canApplyAura)
                        AuraDebug(string.format('  [cache %s] "%s" (id=%s, own=%s) -> %s',
                            tostring(instID), tostring(name), tostring(spellId), tostring(own), should_show and '|cff88ff88SHOW|r' or '|cffff8888HIDE|r'))
                    end
                    if should_show then
                        self:DisplayButton(spellId, icon, auraData.applications, auraData.duration, auraData.expirationTime, auraData.sourceUnit, can_purge, instID, auraData.isFromPlayerOrPlayerPet, instID, auraData.canApplyAura, name)
                        found_any = true
                    end
                end
            end
        end
    end

    -- Option B: Client-side tracked debuffs fallback for hostile units.
    -- Strict verification: synthetic entries are only a replication-delay
    -- bridge, never server truth. After TRACKED_CONFIRM_GRACE they require
    -- either secret-blocked native scans or confirmation in the UNIT_AURA
    -- cache; otherwise the cast missed/was resisted and must be dropped.
    if (filter == 'HARMFUL' or self.dynamic) and (not self.purge) then
        local guid = (self.parent and (self.parent.guid or (self.parent.unit and UnitGUID and UnitGUID(self.parent.unit)))) or
                     (query_unit == 'target' and UnitGUID and UnitGUID('target'))

        local is_dead = false
        if self.parent then
            if self.parent.state and self.parent.state.dead then
                is_dead = true
            elseif self.parent.unit and UnitIsDead and UnitIsDead(self.parent.unit) then
                is_dead = true
            end
        end

        if guid and not (issecretvalue and issecretvalue(guid)) then
            if is_dead then
                tracked_guid_debuffs[guid] = nil
            elseif tracked_guid_debuffs[guid] then
                local now = GetTime()
                local cache_for_unit = (self.parent and self.parent.unit_auras) or
                    (query_unit == 'target' and target_auras)
                for key, debuff in pairs(tracked_guid_debuffs[guid]) do
                    if debuff.expirationTime and debuff.expirationTime > now then
                        -- Check if this aura was already displayed by native index scan
                        -- (compare spellId AND name: rank-stripped names can differ in id)
                        local already_displayed = false
                        local debuff_lower = debuff.name and not (issecretvalue and issecretvalue(debuff.name)) and strlower(debuff.name) or nil
                        local debuff_base = debuff_lower and debuff_lower:gsub('%s*%b()', ''):gsub('^%s+', ''):gsub('%s+$', '') or nil
                        for _, button in ipairs(self.buttons) do
                            if button.used then
                                local b_sid = button.spellid
                                local d_sid = debuff.spellId
                                if not (issecretvalue and (issecretvalue(b_sid) or issecretvalue(d_sid))) and b_sid and d_sid and b_sid == d_sid then
                                    already_displayed = true
                                    break
                                end
                                if button.button_key and type(button.button_key) == 'string' and debuff_lower and
                                   strlower(tostring(button.button_key)):find(debuff_lower, 1, true) then
                                    already_displayed = true
                                    break
                                end
                            end
                        end
                        if not already_displayed then
                            local cast_age = (debuff.castTime and now and not (issecretvalue and issecretvalue(now))) and (now - debuff.castTime) or 0
                            local within_grace = cast_age <= TRACKED_CONFIRM_GRACE
                            local confirmed = TrackedAuraConfirmedInCache(cache_for_unit, key, debuff.spellId, debuff_lower or debuff_base)
                            if secret_blocked_unit then
                                -- Native scan blind: keep synthetic for full duration.
                            elseif confirmed then
                                -- Server confirms aura exists; native index scan just missed
                                -- the slot (index shift / filter fallback). Safe to show.
                            elseif within_grace then
                                -- Replication delay window: show briefly until UNIT_AURA arrives.
                                if addon.debug_auras then
                                    AuraDebug(string.format('  [tracked %s] unconfirmed but within grace (age=%.1fs)',
                                        tostring(key), cast_age))
                                end
                            else
                                -- Grace expired with no server confirmation: miss/resist/
                                -- dodge/parry/immune. Drop so it never becomes a phantom.
                                if addon.debug_auras then
                                    AuraDebug(string.format('  [tracked %s] dropped: no server aura after %.1fs grace (miss/resist?)',
                                        tostring(key), cast_age))
                                end
                                tracked_guid_debuffs[guid][key] = nil
                            end
                            if tracked_guid_debuffs[guid] and tracked_guid_debuffs[guid][key] then
                                local spellId = debuff.spellId
                                local name = debuff.name
                                local icon = debuff.icon
                                if (issecretvalue and issecretvalue(icon)) or not icon then
                                    icon = GetSpellTextureSafe(spellId)
                                end
                                local duration = debuff.duration
                                local expiration = debuff.expirationTime
                                local count = debuff.applications or 1
                                local can_purge = false
                                local should_show = self:ShouldShowAura(spellId, name, duration, 'player', can_purge, true, false, key, true, true)
                                if addon.debug_auras then
                                    AuraDebug(string.format('  [tracked %s] "%s" (id=%s, dur=%s, rem=%.1fs) -> %s',
                                        tostring(key), tostring(name), tostring(spellId), tostring(duration), expiration - now, should_show and '|cff88ff88SHOW|r' or '|cffff8888HIDE|r'))
                                end
                                if should_show then
                                    self:DisplayButton(spellId, icon, count, duration, expiration, 'player', can_purge, key, true, nil, true, name)
                                    found_any = true
                                end
                            end
                        end
                    else
                        tracked_guid_debuffs[guid][key] = nil
                    end
                end
            end
        end
    end
end
local function AuraFrame_GetButton(self,button_key)
    if button_key and self.spellids[button_key] and not self.spellids[button_key].used then
        -- use existing button with this key if not already used in this update pass
        return self.spellids[button_key]
    end

    for _,button in ipairs(self.buttons) do
        if not button:IsShown() and not button.spellid and not button.used then
            -- use unused button
            return button
        end
    end

    -- create new button
    local button = CreateAuraButton(self)

    tinsert(self.buttons, button)
    return button
end
local function AuraFrame_ShouldShowAura(self,spellid,name,duration,caster,can_purge,nps_own,nps_all,index,isFromPlayerOrPlayerPet,canApplyAura)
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

    local own = IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, name, canApplyAura)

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
local function AuraFrame_DisplayButton(self,spellid,icon,count,duration,expiration,caster,can_purge,index,isFromPlayerOrPlayerPet,aura_instance_id,canApplyAura,name)
    if (issecretvalue and issecretvalue(name)) or not name then
        name = GetAuraSpellName(spellid)
    end
    local own = IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, name, canApplyAura)

    local valid_sid = (not (issecretvalue and issecretvalue(spellid)) and spellid and spellid > 0) and spellid
    local valid_inst = (not (issecretvalue and issecretvalue(aura_instance_id)) and aura_instance_id and aura_instance_id ~= 0) and aura_instance_id
    local valid_name = (not (issecretvalue and issecretvalue(name)) and name and name ~= '') and name

    local button_key
    if valid_inst then
        button_key = (own and 'own_' or 'other_') .. valid_inst
    elseif self.external then
        button_key = valid_sid or valid_name or index
    else
        local id_part = valid_sid or valid_name or index or '0'
        local c = (not (issecretvalue and issecretvalue(caster)) and caster) or index or '0'
        button_key = (own and 'own_' or ('other_' .. c .. '_')) .. id_part
    end

    local button = self:GetButton(button_key)

    if button.button_key and button.button_key ~= button_key and self.spellids[button.button_key] == button then
        self.spellids[button.button_key] = nil
    end

    button:SetTexture(icon)
    button.used = true
    button.spellid = spellid or index
    button.index = index
    button.button_key = button_key
    button.own = own
    button.can_purge = can_purge

    -- kui.FOREVER: only buffs the unit placed on itself earn the purge
    -- border. An unknown caster (nil/secret under Classic server omission)
    -- can't be proven foreign, so it counts as self.
    local caster_is_self = true
    local aura_unit = self.parent and self.parent.unit
    if aura_unit and caster and not (issecretvalue and issecretvalue(caster)) then
        local ok, same = pcall(UnitIsUnit, caster, aura_unit)
        if ok and not same then
            caster_is_self = false
        end
    end
    button.caster_is_self = caster_is_self

    if (issecretvalue and issecretvalue(count)) or not count then
        button.count:Hide()
    elseif count > 1 then
        button.count:SetText(count)
        button.count:Show()
    else
        button.count:Hide()
    end

    button:UpdateCooldown(duration,expiration)
    if button_key then
        self.spellids[button_key] = button
    end

    if addon.debug_auras then
        AuraDebug(string.format('    DisplayButton: key=%s, spellid=%s, index=%s, own=%s',
            tostring(button_key), tostring(spellid), tostring(index), tostring(own)))
    end

    ele:RunCallback('PostDisplayAuraButton',self,button)
end
local function AuraFrame_HideButton(self,button)
    local button_key = button.button_key
    if not button_key then
        local valid_sid = (button.spellid and not (issecretvalue and issecretvalue(button.spellid)) and button.spellid > 0) and button.spellid
        button_key = valid_sid or button.index
    end
    if button_key and self.spellids[button_key] == button then
        self.spellids[button_key] = nil
    end

    if addon.debug_auras and button.spellid then
        AuraDebug(string.format('    HideButton: key=%s, spellid=%s',
            tostring(button_key), tostring(button.spellid)))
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
    button.button_key = nil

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
                        button:SetPoint(self.point[1], self, self.point[1])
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
                            local rel_p1 = (self.point and self.point[2]) or (self.row_growth == 'DOWN' and 'TOPLEFT' or 'BOTTOMLEFT')
                            local rel_p2 = (self.point and self.point[3]) or (self.row_growth == 'DOWN' and 'TOPRIGHT' or 'BOTTOMRIGHT')
                            button:SetPoint(
                                rel_p1, prev, rel_p2,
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
        prev = nil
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

                    button:SetPoint(self.point[1], self, self.point[1], row_x, row_y)

                    row_i = row_i + 1
                else
                    -- subsequent button in row
                    local rel_p1 = (self.point and self.point[2]) or (self.row_growth == 'DOWN' and 'TOPLEFT' or 'BOTTOMLEFT')
                    local rel_p2 = (self.point and self.point[3]) or (self.row_growth == 'DOWN' and 'TOPRIGHT' or 'BOTTOMRIGHT')
                    button:SetPoint(
                        rel_p1, prev, rel_p2,
                        self.x_spacing, 0
                    )
                end

                prev = button
                i = i + 1
            end
        end
    end

    if addon.debug_auras then
        AuraDebug(string.format('ArrangeButtons [%s]: visible=%d total_buttons=%d centred=%s',
            tostring(self.id or 'frame'), self.visible or 0, #self.buttons, tostring(self.centred)))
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
    if f then
        f.unit_auras = nil
        if f.guid and f.state and f.state.dead then
            tracked_guid_debuffs[f.guid] = nil
        end
    end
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
    target_auras = {}
    if not self.enabled then return end
    if not f.Auras or not f.Auras.frames then return end
    for _,auras_frame in pairs(f.Auras.frames) do
        auras_frame:FactionUpdate()
        auras_frame:Update()
    end
end
-- events ######################################################################
function ele:UNIT_AURA(event, f, unit, updateInfo)
    -- update each aura frame on this nameplate
    if not self.enabled then return end
    if not f or type(f) ~= 'table' or not f.Auras or not f.Auras.frames then return end

    f.unit_auras = f.unit_auras or {}
    local is_target = (unit == 'target') or (f.unit and UnitIsUnit and UnitIsUnit(f.unit, 'target'))

    if updateInfo and not (issecretvalue and issecretvalue(updateInfo)) and type(updateInfo) == 'table' then
        local is_sec_full = issecretvalue and issecretvalue(updateInfo.isFullUpdate)
        if not is_sec_full and updateInfo.isFullUpdate then
            f.unit_auras = {}
            if is_target then target_auras = {} end
        end
        local added = updateInfo.addedAuras
        if added and not (issecretvalue and issecretvalue(added)) and type(added) == 'table' then
            for _, auraData in ipairs(added) do
                if auraData and not (issecretvalue and issecretvalue(auraData)) and type(auraData) == 'table' then
                    local instID = auraData.auraInstanceID
                    if instID and not (issecretvalue and issecretvalue(instID)) then
                        f.unit_auras[instID] = auraData
                        if is_target then target_auras[instID] = auraData end
                        if addon.debug_auras then
                            local sname = auraData.name
                            if issecretvalue and issecretvalue(sname) then sname = '<sec>' end
                            local sid = auraData.spellId
                            if issecretvalue and issecretvalue(sid) then sid = '<sec>' end
                            local sharm = auraData.isHarmful
                            if issecretvalue and issecretvalue(sharm) then sharm = '<sec>' end
                            AuraDebug(string.format('  UNIT_AURA addedAura: "%s" (id=%s, inst=%s, harmful=%s)',
                                tostring(sname), tostring(sid), tostring(instID), tostring(sharm)))
                        end
                    end
                end
            end
        end
        local updated = updateInfo.updatedAuraInstanceIDs
        if updated and not (issecretvalue and issecretvalue(updated)) and type(updated) == 'table' then
            for _, instID in ipairs(updated) do
                if instID and not (issecretvalue and issecretvalue(instID)) then
                    if C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID then
                        local ok, auraData = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit or f.unit, instID)
                        if ok and auraData and not (issecretvalue and issecretvalue(auraData)) and type(auraData) == 'table' then
                            f.unit_auras[instID] = auraData
                            if is_target then target_auras[instID] = auraData end
                        end
                    end
                end
            end
        end
        local removed = updateInfo.removedAuraInstanceIDs
        if removed and not (issecretvalue and issecretvalue(removed)) and type(removed) == 'table' then
            for _, instID in ipairs(removed) do
                if instID and not (issecretvalue and issecretvalue(instID)) then
                    f.unit_auras[instID] = nil
                    if is_target then target_auras[instID] = nil end
                    if addon.debug_auras then
                        AuraDebug(string.format('  UNIT_AURA removedAura: inst=%s', tostring(instID)))
                    end
                end
            end
        end
    else
        f.unit_auras = {}
        if is_target then target_auras = {} end
    end

    if addon.debug_auras and f.state then
        local c_count = 0
        if f.unit_auras then
            for _ in pairs(f.unit_auras) do c_count = c_count + 1 end
        end
        local sname = f.state.name
        if issecretvalue and issecretvalue(sname) then sname = '<sec>' end
        local upd_detail = 'nil'
        if updateInfo ~= nil then
            if issecretvalue and issecretvalue(updateInfo) then
                upd_detail = '<secret>'
            elseif type(updateInfo) == 'table' then
                local function tbl_len(t)
                    if not t or (issecretvalue and issecretvalue(t)) or type(t) ~= 'table' then return '?' end
                    local ok, n = pcall(function() return #t end)
                    return (ok and tostring(n)) or '?'
                end
                upd_detail = string.format('full=%s added=%s updated=%s removed=%s',
                    tostring(updateInfo.isFullUpdate),
                    tbl_len(updateInfo.addedAuras),
                    tbl_len(updateInfo.updatedAuraInstanceIDs),
                    tbl_len(updateInfo.removedAuraInstanceIDs))
            else
                upd_detail = type(updateInfo)
            end
        end
        AuraDebug(string.format('UNIT_AURA for unit: %s name: %s (cache=%d, updateInfo=%s)',
            tostring(f.unit), tostring(sname), c_count, upd_detail))
    end

    -- Reconcile synthetic tracked debuffs against server truth: if the
    -- Reconcile synthetic tracked debuffs against server truth.
    -- Critical: when C_UnitAuras index access is secret-blocked (tainted),
    -- f.unit_auras stays empty (cache=0) even for REAL auras -- empty cache
    -- is blindness, NOT proof of miss. Only drop when we have positive
    -- evidence of absence (cache non-empty and aura absent).
    do
        local guid = f.guid
        if (not guid or guid == '') and f.unit and UnitGUID then
            local ok_g, g = pcall(UnitGUID, f.unit)
            if ok_g then guid = g end
        end
        if guid and tracked_guid_debuffs[guid] then
            local has_cache_data = f.unit_auras and next(f.unit_auras) ~= nil
            if not has_cache_data then
                -- Blind: native API secret-blocked, UNIT_AURA payload carried
                -- no usable auraData. Cannot prove miss -- keep synthetic for
                -- its full duration (original Option B behaviour).
            else
                local now = GetTime()
                if now and not (issecretvalue and issecretvalue(now)) then
                    for key, debuff in pairs(tracked_guid_debuffs[guid]) do
                        local cast_age = (debuff.castTime and (now - debuff.castTime)) or 0
                        if cast_age > TRACKED_CONFIRM_GRACE then
                            local confirmed = TrackedAuraConfirmedInCache(f.unit_auras, key, debuff.spellId, debuff.name and not (issecretvalue and issecretvalue(debuff.name)) and strlower(debuff.name) or nil)
                            if not confirmed then
                                if issecretvalue and issecretvalue(cast_age) then
                                else
                                    if addon.debug_auras then
                                        AuraDebug(string.format('  UNIT_AURA reconcile: dropping unconfirmed tracked "%s" (age=%.1fs)',
                                            tostring(key), cast_age))
                                    end
                                    tracked_guid_debuffs[guid][key] = nil
                                end
                            end
                        end
                    end
                    if not next(tracked_guid_debuffs[guid]) then
                        tracked_guid_debuffs[guid] = nil
                    end
                end
            end
        end
    end

    for _, auras_frame in pairs(f.Auras.frames) do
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

    UpdatePlayerSpells()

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
    UpdatePlayerSpells()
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
-- debug diagnostics ###########################################################
function ele:GetAuraDebugDump(unit)
    unit = unit or 'target'
    local lines = {}
    local pclass = GetPlayerClass()
    table.insert(lines, string.format('Player: %s (%s)', UnitName('player') or '?', pclass or '?'))

    local spell_count = 0
    for _ in pairs(player_spells) do spell_count = spell_count + 1 end
    table.insert(lines, string.format('Tracked debuffs/spells: %d', spell_count))

    if pclass and CLASS_DEBUFFS[pclass] then
        local debuff_list = {}
        for dname in pairs(CLASS_DEBUFFS[pclass]) do
            table.insert(debuff_list, dname)
        end
        table.sort(debuff_list)
        table.insert(lines, 'Class baseline debuffs: ' .. table.concat(debuff_list, ', '))
    end

    if not UnitExists(unit) then
        table.insert(lines, string.format('Unit "%s" does not exist (target an enemy or friend to inspect auras)', unit))
        return table.concat(lines, '\n')
    end

    local uname = UnitName(unit)
    local uguid = UnitGUID(unit)
    local can_attack = UnitCanAttack('player', unit)
    local is_friend = UnitIsFriend('player', unit)
    table.insert(lines, string.format('Unit: %s (%s, attackable=%s, friend=%s, guid=%s)',
        uname or '?', unit, tostring(can_attack), tostring(is_friend), uguid or '?'))

    local np = addon:GetActiveNameplateForUnit(unit)
    if np and np.Auras and np.Auras.frames then
        for fid, aframe in pairs(np.Auras.frames) do
            local visible_count = aframe.visible or 0
            local num_buttons = (aframe.buttons and #aframe.buttons) or 0
            table.insert(lines, string.format('Nameplate Frame [%s]: visible=%d, buttons_total=%d, filter=%s, enabled=%s, shown=%s',
                tostring(fid), visible_count, num_buttons, tostring(aframe.filter), tostring(not aframe.__DISABLED), tostring(aframe:IsShown())))
            if aframe.buttons then
                for bi, b in ipairs(aframe.buttons) do
                    if b.spellid or b:IsShown() then
                        table.insert(lines, string.format('  Button %d: key=%s, spellid=%s, index=%s, own=%s, shown=%s, exp=%s',
                            bi, tostring(b.button_key), tostring(b.spellid), tostring(b.index), tostring(b.own), tostring(b:IsShown()), tostring(b.expiration)))
                    end
                end
            end
        end
    else
        table.insert(lines, 'Nameplate: no active nameplate frame for unit')
    end

    for _, filter in ipairs({ 'HARMFUL', 'HELPFUL' }) do
        table.insert(lines, string.format('--- %s AURAS on %s ---', filter, unit))
        local count = 0
        for i = 1, 40 do
            local name, icon, applications, dispel_name, duration, expiration, caster, is_stealable,
                  nps_own, spellid, canApplyAura, isBossAura, isFromPlayerOrPlayerPet, nps_all, is_secret_slot, aura_instance_id =
                  UnitAura(unit, i, filter)

            local has_icon = not (issecretvalue and issecretvalue(icon)) and icon
            local has_sid = not (issecretvalue and issecretvalue(spellid)) and spellid
            local is_name_empty = (issecretvalue and issecretvalue(name)) or not name
            if not has_icon and not has_sid and is_name_empty then
                if not is_secret_slot then
                    -- empty slot
                else
                    table.insert(lines, string.format('  [%d] <secret/protected aura slot>', i))
                    count = count + 1
                end
            else
                count = count + 1
                local sname = is_name_empty and GetAuraSpellName(spellid) or name
                local own = IsAuraFromPlayer(isFromPlayerOrPlayerPet, caster, spellid, sname, canApplyAura)
                local is_sec_dur = issecretvalue and issecretvalue(duration)
                local dur_str = is_sec_dur and '<secret>' or tostring(duration)
                local is_sec_exp = issecretvalue and issecretvalue(expiration)
                local exp_str = is_sec_exp and '<secret>' or tostring(expiration)
                local disp_str = (issecretvalue and issecretvalue(dispel_name)) and '<secret>' or tostring(dispel_name)
                local steal_str = (issecretvalue and issecretvalue(is_stealable)) and '<secret>' or tostring(is_stealable)
                local can_purge = AuraIsPurgeable(dispel_name, is_stealable, unit, aura_instance_id)
                table.insert(lines, string.format('  [%d] "%s" (id=%s, inst=%s, own=%s, dispel=%s, steal=%s, purge=%s, dur=%s, exp=%s, nps_own=%s)',
                    i, tostring(sname), tostring(spellid), tostring(aura_instance_id), tostring(own),
                    disp_str, steal_str, tostring(can_purge), dur_str, exp_str, tostring(nps_own)))
            end
        end
        if count == 0 then
            table.insert(lines, '  (none)')
        end
    end

    -- Synthetic client-side tracking (Option B): show pending entries so
    -- phantom reports can be distinguished from server-confirmed auras.
    do
        table.insert(lines, '--- TRACKED (synthetic, client-side) ---')
        local now = GetTime()
        local any_tracked = false
        for guid, debuffs in pairs(tracked_guid_debuffs) do
            for key, d in pairs(debuffs) do
                local rem = (d.expirationTime and now) and (d.expirationTime - now) or nil
                local age = (d.castTime and now) and (now - d.castTime) or nil
                local marker = (uguid and guid == uguid) and ' <-- this unit' or ''
                table.insert(lines, string.format('  "%s" (id=%s, guid=%s%s, age=%s, rem=%s)',
                    tostring(d.name or key), tostring(d.spellId), tostring(guid), marker, tostring(age), tostring(rem)))
                any_tracked = true
            end
        end
        if not any_tracked then
            table.insert(lines, '  (none)')
        end
    end

    return table.concat(lines, '\n')
end
