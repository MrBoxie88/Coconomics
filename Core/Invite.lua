local _, CC = ...
local L = CC.Ledger

-- Inviting: everyone who signed up in one click, and "inv" whispers for anyone in the guild.
local IV = {}
CC.Invite = IV

IV.WORDS = { inv = true, invite = true, ["invite me"] = true, ["inv pls"] = true, ["inv please"] = true, ["+"] = true, ["123"] = true }

local function invite(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then pcall(C_PartyInfo.InviteUnit, name)
    elseif InviteUnit then pcall(InviteUnit, name) end
end
local function inGroup(name)
    return CC.UnitFor(name) ~= nil
end
local function canInvite()
    if not (IsInGroup and IsInGroup()) then return true end
    return CC.CanLead()
end
IV.CanInvite = canInvite

-- a party fills at 5: turn it into a raid as soon as there's someone to turn it with
local wantRaid = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("CHAT_MSG_WHISPER")
ev:SetScript("OnEvent", function(_, event, msg, sender)
    if event == "GROUP_ROSTER_UPDATE" then
        if wantRaid and IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid()) and UnitIsGroupLeader and UnitIsGroupLeader("player") then
            if C_PartyInfo and C_PartyInfo.ConvertToRaid then pcall(C_PartyInfo.ConvertToRaid) elseif ConvertToRaid then pcall(ConvertToRaid) end
            wantRaid = false
        end
        return
    end
    -- "inv" whispers (chat can be secret in combat: those can't be read)
    msg, sender = CC.Readable(msg), CC.Readable(sender)
    if not (msg and sender) then return end
    local d = CC.DB()
    if d.autoInvite == false then return end
    local word = CC.Trim((msg or ""):lower())
    if not IV.WORDS[word] then return end
    local who = CC.Short(sender)
    if not who or inGroup(who) or not canInvite() then return end
    if d.autoInviteGuildOnly ~= false and not CC.GuildRank(who) then return end
    if IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid()) and GetNumGroupMembers and GetNumGroupMembers() >= 4 then wantRaid = true end
    invite(who)
end)

-- invite everyone who's in for a raid night; with "more", the standby list too, in order (and the bench)
function IV.SignUps(id, more)
    local SU = CC.SignUps
    local e = SU.Get(id)
    if not e then return 0 end
    if not canInvite() then CC.Print("Only the raid leader or an assistant can invite."); return 0 end
    local lu = SU.Lineup(e)
    local names = {}
    for _, c in ipairs(lu.inn) do names[#names + 1] = c.name end
    if more then
        for _, c in ipairs(lu.sb) do names[#names + 1] = c.name end
        for _, r in ipairs(SU.Names(e, "bench")) do names[#names + 1] = r.name end
    end
    local list, skipped = {}, {}
    for _, name in ipairs(names) do
        if name ~= CC.Me() and not inGroup(name) then
            if CC.GuildOnline(name) == false then skipped[#skipped + 1] = name else list[#list + 1] = name end
        end
    end
    local total = (GetNumGroupMembers and GetNumGroupMembers() or 0) + #list
    if total > 5 then wantRaid = true end
    if total > 5 and IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid()) and UnitIsGroupLeader and UnitIsGroupLeader("player") then
        if C_PartyInfo and C_PartyInfo.ConvertToRaid then pcall(C_PartyInfo.ConvertToRaid) end
    end
    -- a few at a time, so the server doesn't drop any
    for k, name in ipairs(list) do C_Timer.After((k - 1) * 0.3, function() invite(name) end) end
    CC.RaidNight.Note("inv", { t = time(), n = #list, off = #skipped })
    CC.Print(("Inviting %d player%s%s."):format(#list, #list == 1 and "" or "s",
        #skipped > 0 and (" (offline: " .. table.concat(skipped, ", ") .. ")") or ""))
    return #list, skipped
end
