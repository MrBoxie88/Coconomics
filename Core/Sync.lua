local _, CC = ...
local L = CC.Ledger

--[[ Keeping every copy of the ledger the same.

  LV  "here is what I have": the highest unbroken seq per author (GUILD, or whisper as a reply)
  LQ  "send me these": from seq per author (whisper to an officer)
  LD  entries (whisper reply, up to 200 a message)
  LE  one new entry, sent to the guild the moment an officer writes it

Only entries written by officers are kept, and synced entries are only taken
from officers, so a raider cannot slip points into anyone's book. ]]

local S = {}
CC.Sync = S
local BATCH = 200
local asked = {}      -- [name] = GetTime() of our last LQ to them
local replied = {}    -- [name] = GetTime() of our last LV reply to them
S.lastSync, S.busy = nil, false

local function guildChannel() return IsInGuild and IsInGuild() and "GUILD" or nil end

-- highest seq per author with no gaps below it
function S.Vector()
    local b = L.Book()
    local have = {}
    for _, e in pairs(b.entries) do
        have[e.a] = have[e.a] or {}
        have[e.a][e.s] = true
    end
    local v = {}
    for a, set in pairs(have) do
        local k = 0
        while set[k + 1] do k = k + 1 end
        v[a] = k
    end
    return v
end

function S.Announce(ask, to)
    if not L.Ready() then return end
    local msg = { v = S.Vector(), q = ask and true or nil, n = L.Count() }
    if to then CC.Send("LV", msg, "WHISPER", to)
    elseif guildChannel() then CC.Send("LV", msg, "GUILD") end
end

-- an officer just wrote something: everyone online gets it now
L.OnWrite = function(e)
    if guildChannel() then CC.Send("LE", { e = e }, "GUILD") end
end

local function ask(from, theirs)
    if asked[from] and GetTime() - asked[from] < 15 then return end
    local mine = S.Vector()
    local need, any = {}, false
    for a, k in pairs(theirs) do
        if type(a) == "string" and tonumber(k) and tonumber(k) > (mine[a] or 0) then
            need[a] = (mine[a] or 0) + 1
            any = true
        end
    end
    if not any then return end
    asked[from] = GetTime()
    S.busy = true
    CC:Fire("SYNC")
    CC.Send("LQ", { need = need }, "WHISPER", from)
    -- if nothing comes back, stop showing "syncing"
    C_Timer.After(20, function() if S.busy and asked[from] and GetTime() - asked[from] >= 19 then S.busy = false; CC:Fire("SYNC") end end)
end

local H = {}

H.LV = function(d, who, channel)
    if channel == "LOCAL" or who == CC.Me() or not L.Ready() then return end
    if type(d.v) ~= "table" then return end
    if L.IsOfficer(who) then ask(who, d.v) end
    -- someone logged in and asked: officers tell them what they have
    if d.q and L.CanEdit() and not (replied[who] and GetTime() - replied[who] < 30) then
        replied[who] = GetTime()
        C_Timer.After(math.random() * 3, function() S.Announce(false, who) end)
    end
end

H.LQ = function(d, who)
    if not (L.Ready() and L.CanEdit() and type(d.need) == "table") then return end
    local list = {}
    for _, e in ipairs(L.Sorted()) do
        local from = tonumber(d.need[e.a])
        if from and e.s >= from then list[#list + 1] = e end
    end
    table.sort(list, function(x, y) if x.a ~= y.a then return x.a < y.a end return x.s < y.s end)
    local out = {}
    for i = 1, math.min(#list, BATCH) do
        local e = list[i]
        out[i] = { a = e.a, s = e.s, t = e.t, k = e.k, c = e.c, n = e.n, w = e.w, r = e.r, l = e.l, b = e.b, u = e.u, m = e.m, x = e.x, i = e.i }
    end
    CC.Send("LD", { e = out, more = #list > BATCH or nil }, "WHISPER", who)
end

H.LD = function(d, who)
    if type(d.e) ~= "table" or L.IsOfficer(who) ~= true then return end
    local n = L.AddMany(d.e)
    asked[who] = nil
    S.busy = false
    S.lastSync = time()
    if n > 0 then CC.Print(("Ledger: %d new entr%s from %s."):format(n, n == 1 and "y" or "ies", who)) end
    CC:Fire("SYNC")
    if d.more then C_Timer.After(1, function() CC.Send("LQ", { need = (function()
        local need, mine = {}, S.Vector()
        for _, e in ipairs(d.e) do if type(e) == "table" and type(e.a) == "string" then need[e.a] = (mine[e.a] or 0) + 1 end end
        return need end)() }, "WHISPER", who) end) end
end

H.LE = function(d, who, channel)
    if channel == "LOCAL" or who == CC.Me() then return end
    local e = d.e
    if type(e) ~= "table" then return end
    if e.a ~= who and L.IsOfficer(who) ~= true then return end
    L.Add(e)
end

CC:On("COMM", function(kind, data, who, channel)
    local h = H[kind]
    if h and type(data) == "table" then h(data, who, channel) end
end)

-- after login: wait for the guild to be known, then ask who has more
local tries = 0
local function start()
    tries = tries + 1
    if not L.Ready() then
        if tries < 12 then C_Timer.After(5, start) end
        return
    end
    L.RetryPending()
    S.Announce(true)
end
CC:On("LOGIN", function()
    C_Timer.After(8, start)
    -- officers repeat what they have now and then, so a missed entry is found
    local function tick()
        if L.CanEdit() then S.Announce(false) end
        C_Timer.After(600, tick)
    end
    C_Timer.After(600, tick)
end)

function S.Status()
    if not L.Ready() then return "No guild", "mute" end
    if S.busy then return "Syncing…", "sunset" end
    return "Synced · " .. L.Count() .. " entries", "lagoon"
end
