-- listen for raid icon changes and dispatch to nameplates
--luacheck:globals KuiNameplatesCore
local addon = KuiNameplates
local ele = addon:NewElement('RaidIcon')
-- native icon adoption ########################################################
-- kui.FOREVER: GetRaidTargetIndex returns <secret> for masked units, which Lua
-- cannot read or branch on, so the index can't be resolved in Lua at all.
-- Blizzard's own raid target component (UnitFrame.RaidTargetFrame,
-- NamePlateRaidTargetMixin) is the only object its updater drives, so adopt it
-- directly. Never guess via atlas matching: static atlas decoys show a fixed
-- face on every plate (the "same mark everywhere" bug).
function addon.Nameplate.TryAdoptNativeRaidIcon(f)
    f = f.parent
    if not f or type(f) ~= 'table' then return false end
    if f.nativeRaidIcon then return true end
    if f.state and f.state.personal then return false end

    local plate = f.GetParent and f:GetParent()
    local unitframe = plate and plate.UnitFrame
    -- direct component lookup via parentKey; no heuristic scan
    local native = unitframe and unitframe.RaidTargetFrame
    if not native or not native.RaidTargetIcon then return false end

    -- adopt: hide the manual texture (if any), register the native component
    -- and let Blizzard's updater drive texture & visibility from here on.
    -- Position stays ours: applied now and re-asserted on every update,
    -- since Blizzard's layout may re-anchor the component afterwards.
    local old = f.RaidIcon
    local placed = pcall(function()
        native:SetParent(f)
        local core = KuiNameplatesCore
        if core and core.InitRaidIcon then
            core:InitRaidIcon(native)
        end
    end)
    if not placed then return false end
    f.RaidIcon = native
    f.elements.RaidIcon = true
    if old and old ~= native then
        old:Hide()
    end
    f.nativeRaidIcon = true
    return true
end
-- prototype additions #########################################################
function addon.Nameplate.UpdateRaidIcon(f,show)
    f = f.parent
    if not f or type(f) ~= 'table' then return end

    if f.elements and f.elements.RaidIcon and f.unit then
        if f.state and f.state.personal then
            -- don't show on the personal frame
            f.RaidIcon:Hide()
        elseif f.nativeRaidIcon then
            -- adopted native component: Blizzard drives texture & visibility,
            -- but the position stays ours (re-assert; Blizzard may re-anchor)
            local core = KuiNameplatesCore
            if core and core.InitRaidIcon and f.RaidIcon then
                core:InitRaidIcon(f.RaidIcon)
            end
        elseif f.handler and f.handler:TryAdoptNativeRaidIcon() then
            -- just adopted; Blizzard has already set the correct state
        else
            -- manual fallback: index is secret-checked before any other test (Rule 1)
            local idx
            local ok, res = pcall(GetRaidTargetIndex, f.unit)
            if ok then
                if not (issecretvalue and issecretvalue(res)) then
                    if type(res) == 'number' and res > 0 then
                        idx = res
                    end
                end
            end

            if idx then
                -- only show when the icon texture was actually applied;
                -- otherwise we'd display a stale/full-atlas texture
                local set_ok = SetRaidTargetIconTexture and
                    pcall(SetRaidTargetIconTexture, f.RaidIcon, idx)
                if set_ok then
                    f.RaidIcon:Show()
                else
                    f.RaidIcon:Hide()
                end
            else
                f.RaidIcon:Hide()
            end
        end
    end

    if not show then
        addon:DispatchMessage('RaidIconUpdate', f)
    end
end
-- messages ####################################################################
function ele:Show(f)
    f.handler:UpdateRaidIcon(true)
end
-- events ######################################################################
function ele:RAID_TARGET_UPDATE()
    -- update all frames
    for _,f in addon:Frames() do
        if f:IsShown() then
            f.handler:UpdateRaidIcon()
        end
    end
    -- Blizzard may set up the native texture after our handler runs on the
    -- same event; retry adoption once shortly after (covers event ordering)
    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, function()
            for _,ff in addon:Frames() do
                if ff:IsShown() and not ff.nativeRaidIcon then
                    pcall(function() ff.handler:UpdateRaidIcon() end)
                end
            end
        end)
    end
end
-- register ####################################################################
function ele:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterEvent('RAID_TARGET_UPDATE')
    -- refresh already-visible frames; otherwise enabling shows
    -- nothing until the next Show/RAID_TARGET_UPDATE
    for _,f in addon:Frames() do
        if f:IsShown() then
            f.handler:UpdateRaidIcon()
        end
    end
end

-- diagnostics #################################################################
function ele:GetRaidIconDebugDump(unit)
    unit = unit or 'target'
    local out = {}
    local function add(s) out[#out + 1] = tostring(s) end
    local function safenum(v)
        if issecretvalue and issecretvalue(v) then return 'SECRET' end
        return tostring(v)
    end
    local core = KuiNameplatesCore
    add('show_raid_icon='..tostring(core and core.profile and core.profile.show_raid_icon))
    add('plugin_enabled='..tostring(self.enabled))
    local okp, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not okp or not plate then
        add('plate=MISSING')
        return table.concat(out, '\n')
    end
    add('plate='..tostring(plate:GetName()))
    local f = plate.kui
    if not f then
        add('kui=MISSING')
        return table.concat(out, '\n')
    end
    add('unit='..tostring(f.unit)..' native='..tostring(f.nativeRaidIcon))
    local oka, can = pcall(UnitCanAttack, 'player', unit)
    add('can_attack='..(oka and safenum(can) or 'ERR'))
    local oki, res = pcall(GetRaidTargetIndex, unit)
    add('raid_index='..(oki and safenum(res) or 'ERR'))
    local uf = plate.UnitFrame
    add('unitframe='..tostring(uf ~= nil)..
        ' forbidden='..tostring(uf and uf.IsForbidden and uf:IsForbidden()))
    local d_rtf = uf and uf.RaidTargetFrame
    add('raidtargetframe='..tostring(d_rtf ~= nil)..
        ' shown='..tostring(d_rtf and d_rtf:IsShown())..
        ' icon='..tostring(d_rtf and d_rtf.RaidTargetIcon and d_rtf.RaidTargetIcon:GetTexture()))
    if uf and not (uf.IsForbidden and uf:IsForbidden()) then
        local okr, regions = pcall(function() return { uf:GetRegions() } end)
        add('regions='..tostring(okr and #regions or 'ERR'))
        if okr then
            for i, r in ipairs(regions) do
                local ot = r and r.GetObjectType and r:GetObjectType() or '?'
                local tex = ''
                if ot == 'Texture' and r.GetTexture then
                    local tok, t = pcall(r.GetTexture, r)
                    tex = tok and tostring(t) or 'ERR'
                end
                add('r'..i..' '..tostring(ot)..' '..tex)
            end
        end
        local okc, children = pcall(function() return { uf:GetChildren() } end)
        add('children='..tostring(okc and #children or 'ERR'))
        if okc then
            for i, c in ipairs(children) do
                add('c'..i..' '..tostring(c and c.GetName and c:GetName())..
                    ' '..tostring(c and c.GetObjectType and c:GetObjectType()))
                if c and c.GetRegions then
                    local okg, greg = pcall(function() return { c:GetRegions() } end)
                    if okg and type(greg) == 'table' then
                        for j, g in ipairs(greg) do
                            local got = g and g.GetObjectType and g:GetObjectType() or '?'
                            local gtex = ''
                            if got == 'Texture' and g.GetTexture then
                                local tg, t = pcall(g.GetTexture, g)
                                gtex = tg and tostring(t) or 'ERR'
                            end
                            add('c'..i..'r'..j..' '..tostring(got)..' '..gtex)
                        end
                    end
                end
            end
        end
        -- the C-side marker may live on the plate itself rather than UnitFrame
        local okpr, pregions = pcall(function() return { plate:GetRegions() } end)
        add('plate_regions='..tostring(okpr and #pregions or 'ERR'))
        if okpr then
            for i, r in ipairs(pregions) do
                local ot = r and r.GetObjectType and r:GetObjectType() or '?'
                local tex = ''
                if ot == 'Texture' and r.GetTexture then
                    local tok, t = pcall(r.GetTexture, r)
                    tex = tok and tostring(t) or 'ERR'
                end
                add('p'..i..' '..tostring(ot)..' '..tex)
            end
        end
    end
    if f.RaidIcon then
        local pn = f.RaidIcon:GetParent() and f.RaidIcon:GetParent():GetName()
        add('RaidIcon shown='..tostring(f.RaidIcon:IsShown())..
            ' w='..tostring(f.RaidIcon:GetWidth())..
            ' parent='..tostring(pn))
    else
        add('RaidIcon=MISSING')
    end
    return table.concat(out, '\n')
end
