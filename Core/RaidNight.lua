local _, CC = ...
local L = CC.Ledger

--[[ Raid night: points and attendance that look after themselves.

  - On a boss kill: attendance for the raid and the online bench, and (in DKP or EP/GP)
    the boss award, with a share for the bench.
  - At the start time: an on-time bonus for whoever is in the raid.
  - A bench list shared by the officers; players whisper "bench" to join it.

Only one officer in the raid writes these, so nothing is paid twice: the raid leader
if they are an officer, otherwise the officer whose name sorts first. ]]

local RN = {}
CC.RaidNight = RN

local DEF = {
    autoBoss = true, bossDKP = 10, bossEP = 100, benchPct = 50,
    autoOnTime = true, startTime = "19:30", onTimeDKP = 5, onTimeEP = 50,
    benchWord = "bench", bossOverride = {},
}
function RN.Settings()
    local s = L.Settings()
    for k, v in pairs(DEF) do
        if s[k] == nil then
            if type(v) == "table" then s[k] = {} else s[k] = v end
        end
    end
    return s
end

-- tonight's notes (kept on this computer; the ledger holds the real record)
local function nightKey(t) return date("%Y-%m-%d", (t or time()) - 6 * 3600) end
function RN.Tonight()
    local d = CC.DB()
    d.nights = d.nights or {}
    local k = nightKey()
    d.nights[k] = d.nights[k] or { bosses = {}, onTime = nil }
    -- keep two weeks of notes
    for key in pairs(d.nights) do if key < nightKey(time() - 14 * 86400) then d.nights[key] = nil end end
    return d.nights[k]
end

-- note a step of tonight's run sheet (invites, ready check, assignments, end of night)
function RN.Note(key, value)
    local t = RN.Tonight()
    if key == "asg" then t.asg = t.asg or {}; t.asg[value] = time()
    else t[key] = value end
    CC:Fire("RAIDNIGHT")
end
-- tonight's raid: the one posted in Sign-ups for about now (and its loot table), else where I am
function RN.TonightRaid()
    local zone = GetInstanceInfo and GetInstanceInfo() or nil
    local _, kind = GetInstanceInfo and GetInstanceInfo()
    local SU = CC.SignUps
    local e = SU and SU.TonightFor(kind == "raid" and zone or nil)
    if not e and SU then e = SU.TonightFor(nil) end
    local x = CC.Plans.Find(e and e.title or zone) or (kind == "raid" and CC.Plans.Find(zone)) or nil
    return e, x
end

------------------------------------------------------------------------
-- which points, and who writes them
------------------------------------------------------------------------
function RN.Currency()
    local sys = CC.DB().system
    if sys == "dkp" then return "dkp" end
    if sys == "epgp" then return "ep" end
    if sys == "hybrid" then return (CC.Points.Rules().hybridPoints == "dkp") and "dkp" or "ep" end
    return nil   -- loot council: attendance only
end

function RN.PointsOfficer()
    if not (IsInRaid and IsInRaid()) then return nil end
    local leader, officers = nil, {}
    for i = 1, GetNumGroupMembers() do
        local name, rank, _, _, _, _, _, online = GetRaidRosterInfo(i)
        name = CC.Short(name)
        if name and online ~= false and L.IsOfficer(name) then
            officers[#officers + 1] = name
            if rank == 2 then leader = name end
        end
    end
    if leader then return leader end
    table.sort(officers)
    return officers[1]
end
function RN.IAmPointsOfficer() return L.CanEdit() and RN.PointsOfficer() == CC.Me() end

------------------------------------------------------------------------
-- the bench
------------------------------------------------------------------------
function RN.Bench() return L.StandbyNames() end
local function saveBench(list, quiet)
    L.Settings().standby = table.concat(list, ", ")
    CC:Fire("BENCH")
    if not quiet and L.CanEdit() and IsInGuild and IsInGuild() then CC.Send("BN", { names = list }, "GUILD") end
end
function RN.BenchAdd(name)
    name = CC.Short(name)
    if not name or name == "" then return false end
    name = name:sub(1, 1):upper() .. name:sub(2)
    local list = RN.Bench()
    for _, n in ipairs(list) do if n == name then return false end end
    list[#list + 1] = name
    table.sort(list)
    saveBench(list)
    return true
end
function RN.BenchRemove(name)
    local list, out = RN.Bench(), {}
    for _, n in ipairs(list) do if n ~= name then out[#out + 1] = n end end
    saveBench(out)
end
function RN.BenchClear() saveBench({}) end

-- bench players who are online and not in the raid
function RN.BenchOnline()
    local inRaid = {}
    for _, n in ipairs(L.RaidNames()) do inRaid[n] = true end
    local out = {}
    for _, n in ipairs(RN.Bench()) do
        if not inRaid[n] and CC.GuildOnline(n) then out[#out + 1] = n end
    end
    return out
end

------------------------------------------------------------------------
-- awards
------------------------------------------------------------------------
local function pointsFor(kind, boss)
    local s, cur = RN.Settings(), RN.Currency()
    if not cur then return nil end
    if kind == "boss" then
        local o = boss and s.bossOverride[boss]
        if o then return cur, o end
        return cur, cur == "dkp" and s.bossDKP or s.bossEP
    end
    return cur, cur == "dkp" and s.onTimeDKP or s.onTimeEP
end
RN.PointsFor = pointsFor

local function benchShare(amount) return math.floor(amount * (RN.Settings().benchPct or 0) / 100 + 0.5) end

-- Every boss kill is recorded, on every raider's Zugnomics: it shows as down on the loot plan
-- and in tonight's kills. Attendance and points are written by the points officer only.
local lastKill = {}
function RN.RecordKill(boss, zone)
    if not boss or boss == "" then return nil end
    -- the same boss twice inside a minute is one kill (ENCOUNTER_END and BOSS_KILL both come)
    if lastKill[boss] and time() - lastKill[boss] < 60 then return nil end
    lastKill[boss] = time()
    local t = RN.Tonight()
    local raid = L.RaidNames()
    local k = { name = boss, zone = zone, t = time(), amt = 0, raid = #raid, bench = 0, benchAmt = 0 }
    table.insert(t.bosses, k)
    -- every kill, kept for a while
    local d = CC.DB()
    d.kills = d.kills or {}
    table.insert(d.kills, { b = boss, z = zone, t = k.t, n = #raid })
    while #d.kills > 500 do table.remove(d.kills, 1) end
    CC:Fire("RAIDNIGHT")
    return k
end

function RN.BossKill(boss, force, zone)
    local k = RN.RecordKill(boss, zone)
    if not k and not force then return end
    if not (force or RN.IAmPointsOfficer()) then
        if k then CC.Print(boss .. " killed: saved on tonight's raid.") end
        return
    end
    if not L.CanEdit() then return end
    if not k then k = { name = boss, zone = zone, t = time(), amt = 0 }; table.insert(RN.Tonight().bosses, k) end
    local raid, bench = L.RaidNames(), RN.BenchOnline()
    if #raid == 0 then return end
    local everyone = {}
    for _, n in ipairs(raid) do everyone[#everyone + 1] = n end
    for _, n in ipairs(bench) do everyone[#everyone + 1] = n end
    L.Write({ k = "att", w = everyone, b = boss, r = "Boss kill" })
    if CC.SRPlus then CC.SRPlus.Tally() end
    local cur, amt = pointsFor("boss", boss)
    local paid, benchPaid = 0, 0
    if cur and amt and amt ~= 0 and (force or RN.Settings().autoBoss) then
        L.Award(cur, raid, amt, "Boss kill", { b = boss }); paid = amt
        local share = benchShare(amt)
        if #bench > 0 and share > 0 then L.Award(cur, bench, share, "Boss kill · bench", { b = boss }); benchPaid = share end
    end
    k.amt, k.cur, k.raid, k.bench, k.benchAmt = paid, cur, #raid, #bench, benchPaid
    CC.Print(("%s: %s"):format(boss, paid > 0 and (("+%d %s to %d raiders%s"):format(paid, L.CurrencyLabel(cur), #raid,
        benchPaid > 0 and (" and +" .. benchPaid .. " to " .. #bench .. " on the bench") or "")) or "attendance saved"))
    CC:Fire("RAIDNIGHT")
end

function RN.OnTime(force)
    if not (force or RN.IAmPointsOfficer()) then return end
    if not L.CanEdit() then return end
    local t = RN.Tonight()
    if t.onTime and not force then return end
    local raid, bench = L.RaidNames(), RN.BenchOnline()
    if #raid == 0 then return end
    local everyone = {}
    for _, n in ipairs(raid) do everyone[#everyone + 1] = n end
    for _, n in ipairs(bench) do everyone[#everyone + 1] = n end
    L.Write({ k = "att", w = everyone, r = "On time" })
    local cur, amt = pointsFor("ontime")
    if cur and amt and amt ~= 0 then
        L.Award(cur, raid, amt, "On time")
        local share = benchShare(amt)
        if #bench > 0 and share > 0 then L.Award(cur, bench, share, "On time · bench") end
    end
    t.onTime = time()
    CC.Print(("On time: %d in the raid%s."):format(#raid, (cur and amt and amt ~= 0) and (" get +" .. amt .. " " .. L.CurrencyLabel(cur)) or ""))
    CC:Fire("RAIDNIGHT")
end

-- the start time today, as a time() value
function RN.StartToday()
    local h, m = (RN.Settings().startTime or ""):match("^(%d+):(%d+)$")
    if not h then return nil end
    local d = date("*t")
    d.hour, d.min, d.sec = tonumber(h), tonumber(m), 0
    return time(d)
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ENCOUNTER_END")
pcall(ev.RegisterEvent, ev, "BOSS_KILL")   -- some clients send this one too (or instead)
ev:RegisterEvent("CHAT_MSG_WHISPER")
local function killed(name)
    name = CC.Readable(name)
    if type(name) ~= "string" or name == "" then return end
    local zone, kind = GetInstanceInfo()
    if kind ~= "raid" then return end   -- raids only
    -- a moment later, so the raid roster has settled
    C_Timer.After(2, function() RN.BossKill(name, nil, CC.Readable(zone)) end)
end
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "ENCOUNTER_END" then
        local _, name, _, _, success = ...
        if success == 1 or success == true then killed(name) end
    elseif event == "BOSS_KILL" then
        local _, name = ...
        killed(name)
    elseif event == "CHAT_MSG_WHISPER" then
        local msg, sender = ...
        msg, sender = CC.Readable(msg), CC.Short(CC.Readable(sender))
        if not (msg and sender) or not L.CanEdit() then return end
        if CC.Trim(msg):lower() ~= (RN.Settings().benchWord or "bench"):lower() then return end
        if not CC.GuildRank(sender) then return end
        local added = RN.BenchAdd(sender)
        pcall(SendChatMessage, added and "Zugnomics: you're on the bench for tonight. You'll get bench points while you're online."
            or "Zugnomics: you're already on the bench.", "WHISPER", nil, sender)
    end
end)

-- the on-time bonus: checked every 30 seconds, paid once inside the first 15 minutes
local function tick()
    local s = RN.Settings()
    if s.autoOnTime and IsInRaid and IsInRaid() then
        local start = RN.StartToday()
        local now = time()
        if start and now >= start and now < start + 15 * 60 and not RN.Tonight().onTime then RN.OnTime() end
    end
    C_Timer.After(30, tick)
end
CC:On("LOGIN", function() C_Timer.After(30, tick) end)

-- the bench list from another officer
CC:On("COMM", function(kind, data, who, channel)
    if kind ~= "BN" or channel == "LOCAL" or who == CC.Me() then return end
    if L.IsOfficer(who) ~= true or type(data.names) ~= "table" then return end
    local list = {}
    for i = 1, math.min(#data.names, 60) do
        if type(data.names[i]) == "string" and #data.names[i] <= 24 then list[#list + 1] = data.names[i] end
    end
    saveBench(list, true)
end)
