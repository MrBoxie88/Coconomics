local _, CC = ...
local L = CC.Ledger

-- Roster: every guild member's professions, resistances and attunements, with their raid
-- record. Raiders with Coconomics share their profile at login and when their skills change.
local RO = {}
CC.Roster = RO

function RO.Data()
    local d = CC.DB()
    d.roster = d.roster or {}
    return d.roster
end
function RO.Get(name) return name and RO.Data()[name] end

-- professions and their skill, from the skills list
local PROF = {}
for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining", "Skinning",
    "Tailoring", "Jewelcrafting", "Inscription", "Cooking", "First Aid", "Fishing" }) do PROF[p] = true end
local function professions()
    local out = {}
    if not GetNumSkillLines then return out end
    for i = 1, GetNumSkillLines() do
        local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
        if name and not header and PROF[name] then out[#out + 1] = ("%s %d/%d"):format(name, rank or 0, max or 0) end
    end
    return out
end

function RO.Mine()
    local GC = CC.GearCheck
    return {
        v = CC.VERSION, lv = UnitLevel("player"), c = select(2, UnitClass("player")), r = UnitRace and UnitRace("player") or nil,
        pr = professions(),
        rs = GC and GC.MyResists() or nil, at = GC and GC.MyAttunements() or nil,
        t = time(), src = "addon",
    }
end

------------------------------------------------------------------------
-- sharing
------------------------------------------------------------------------
local function clean(d, who)
    if type(d) ~= "table" then return nil end
    local p = { v = type(d.v) == "string" and d.v:sub(1, 12) or nil, lv = tonumber(d.lv), c = type(d.c) == "string" and d.c:upper():sub(1, 12) or nil,
        r = type(d.r) == "string" and d.r:sub(1, 24) or nil,
        t = time(), src = "addon", pr = {} }
    if type(d.pr) == "table" then for i = 1, math.min(#d.pr, 8) do if type(d.pr[i]) == "string" then p.pr[#p.pr + 1] = d.pr[i]:sub(1, 40) end end end
    if type(d.rs) == "table" then p.rs = {}; for k, v in pairs(d.rs) do if type(k) == "string" and #k <= 3 then p.rs[k] = tonumber(v) end end end
    if type(d.at) == "table" then p.at = {}; for k, v in pairs(d.at) do if type(k) == "string" and #k <= 8 then p.at[k] = v == true end end end
    return p
end

local lastSent = -1000
function RO.Share(force)
    if not (IsInGuild and IsInGuild()) then return end
    if not force and GetTime() - lastSent < 60 then return end
    lastSent = GetTime()
    local ok, mine = pcall(RO.Mine)
    if not ok then return end
    RO.Data()[CC.Me()] = mine
    CC.Send("PX", mine, "GUILD")
    CC:Fire("ROSTER", CC.Me())
end

-- ask everyone with Coconomics for their profile (when the roster is opened; not too often)
local lastAsk = -1000
function RO.AskAll(force)
    if not (IsInGuild and IsInGuild()) or GetTime() - lastAsk < (force and 30 or 300) then return end
    lastAsk = GetTime()
    CC.Send("PQ", {}, "GUILD")
end

local answered = {}
CC:On("COMM", function(kind, d, who, channel)
    if who == CC.Me() then return end
    if kind == "PX" then
        if not CC.GuildRank(who) and not CC.UnitFor(who) then return end   -- guild or group only
        local p = clean(d, who)
        if p then RO.Data()[who] = p; CC:Fire("ROSTER", who) end
    elseif kind == "PQ" then
        if not CC.GuildRank(who) then return end
        if answered[who] and GetTime() - answered[who] < 60 then return end
        answered[who] = GetTime()
        C_Timer.After(math.random(10, 60) / 10, function()
            local ok, mine = pcall(RO.Mine)
            if not ok then return end
            RO.Data()[CC.Me()] = mine
            CC.Send("PX", mine, "WHISPER", who)
        end)
    end
end)

------------------------------------------------------------------------
-- my professions changed: share a little later (changes come in bursts)
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("SKILL_LINES_CHANGED")
local pending
ev:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(15, function() pending = false; RO.Share() end)
end)

CC:On("LOGIN", function()
    C_Timer.After(20, function() RO.Share(true) end)
    -- forget profiles not seen for two months, and the gear and talents older versions kept
    local cutoff = time() - 60 * 86400
    for n, p in pairs(RO.Data()) do
        if (p.t or 0) < cutoff then RO.Data()[n] = nil else p.g, p.tl, p.ri, p.sx = nil, nil, nil, nil end
    end
    CC.DB().rosterHist = nil
end)

------------------------------------------------------------------------
-- everyone to show: the guild roster, plus group members from outside the guild
------------------------------------------------------------------------
function RO.Members()
    local out, seen = {}, {}
    local n = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, n do
        local name, rank, rankIndex, level, _, zone, note, officerNote, online, _, class = GetGuildRosterInfo(i)
        name = CC.Short(name)
        if name and not seen[name] then
            seen[name] = true
            local y, m, dd, h = 0, 0, 0, 0
            if not online and GetGuildRosterLastOnline then y, m, dd, h = GetGuildRosterLastOnline(i) end
            out[#out + 1] = { name = name, rank = rank, ri = rankIndex, lv = level, zone = zone, note = note, onote = officerNote,
                online = online and true or false, class = class, last = (y or 0) * 365 + (m or 0) * 30 + (dd or 0) + (h or 0) / 24, guild = true }
        end
    end
    for _, u in ipairs(CC.GroupUnits()) do
        local name = CC.Short(UnitName(u))
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, lv = UnitLevel(u), class = select(2, UnitClass(u)), online = UnitIsConnected and UnitIsConnected(u) or true, guild = false }
        end
    end
    for _, m in ipairs(out) do
        local p = RO.Get(m.name)
        m.p = p
        m.class = m.class or (p and p.c)
        m.inRaid = CC.UnitFor(m.name) ~= nil
    end
    return out
end

-- this player's raid record: attendance and what they won
function RO.Record(name)
    local won, last = 0, nil
    local cutoff = time() - 30 * 86400
    for _, e in ipairs(CC.History()) do
        if e.w and CC.SameName(e.w, name) then
            if (e.t or 0) >= cutoff then won = won + 1 end
            if not last or (e.t or 0) > (last.t or 0) then last = e end
        end
    end
    local pct, there, total
    if L.Attendance then pct, there, total = L.Attendance(name, 30) end
    return { won30 = won, last = last, att = pct, there = there, total = total }
end
