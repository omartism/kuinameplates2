-- provides frame.state[...]: guild_text
--   guild_text = player guilds, NPC vendor/tooltip titles, pet owners
local addon = KuiNameplates
local mod = addon:NewPlugin('GuildText')

local UnitIsPlayer,UnitIsOtherPlayersPet,GetGuildInfo=
      UnitIsPlayer,UnitIsOtherPlayersPet,GetGuildInfo

local tooltip = CreateFrame('GameTooltip','KNPNPCTitleTooltip',nil,'GameTooltipTemplate')
local cb_tooltips
local pattern,pattern_type

-- messages ####################################################################
function mod:Show(f)
    f.state.guild_text = nil

    if UnitIsPlayer(f.unit) then
        local guild = GetGuildInfo(f.unit)

        if (issecretvalue and issecretvalue(guild)) then
            f.state.guild_text = guild
        elseif guild and guild ~= 0 and guild ~= '' then
            f.state.guild_text = guild
        end
    elseif not UnitIsOtherPlayersPet(f.unit) then
        local found = false
        if C_TooltipInfo and C_TooltipInfo.GetUnit then
            local ok, data = pcall(C_TooltipInfo.GetUnit, f.unit)
            if ok and data and data.lines then
                local lineIdx = cb_tooltips and 3 or 2
                local lineData = data.lines[lineIdx]
                if lineData and lineData.leftText then
                    local gtext = lineData.leftText
                    if not (issecretvalue and issecretvalue(gtext)) and gtext ~= '' then
                        if not ((pattern and gtext:find(pattern)) or (pattern_type and gtext:find(pattern_type))) then
                            f.state.guild_text = gtext
                            found = true
                        end
                    end
                end
            end
        end
        if found then return end

        -- parse NPC tooltip
        tooltip:SetOwner(WorldFrame,'ANCHOR_NONE')
        local ok = pcall(tooltip.SetUnit, tooltip, f.unit)
        if not ok then return end

        -- luacheck:globals KNPNPCTitleTooltipTextLeft2 KNPNPCTitleTooltipTextLeft3
        local line = cb_tooltips and KNPNPCTitleTooltipTextLeft3 or KNPNPCTitleTooltipTextLeft2
        if not line then return end

        local gtext = line:GetText()

        -- secret string values cannot be pattern-matched in Lua; return early
        if (issecretvalue and issecretvalue(gtext)) or not gtext then
            return
        end

        -- ignore strings matching TOOLTIP_UNIT_LEVEL
        if (pattern and gtext:find(pattern)) or
           (pattern_type and gtext:find(pattern_type))
        then
            return
        end

        f.state.guild_text = gtext
    end
end
-- events ######################################################################
function mod:CVAR_UPDATE()
    cb_tooltips = GetCVarBool('colorblindmode')
end
-- register ####################################################################
function mod:Initialise()
    -- generate matching pattern for locale
    -- replace format substitution with match anything
    local function FixPattern(source)
        if not source then return end
        return "^"..source:gsub("%%.%$?s?",".+").."$"
    end
    pattern = FixPattern(TOOLTIP_UNIT_LEVEL)
    pattern_type = FixPattern(TOOLTIP_UNIT_LEVEL_TYPE)
end
function mod:OnEnable()
    self:RegisterMessage('Show')
    self:RegisterEvent('CVAR_UPDATE')
    self:CVAR_UPDATE()
end
