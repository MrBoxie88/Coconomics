local _, CC = ...
local L = CC.Ledger

-- Raid sign-ups: officers post raid nights to the guild, members answer
-- coming / late / tentative / bench / absent. Everything travels over guild addon messages.
local SU = {}
CC.SignUps = SU

SU.STATUS = {
    { key = "coming",    label = "Coming",    color = "mint" },
    { key = "late",      label = "Late",      color = "sunset" },
    { key = "tentative", label = "Tentative", color = "crown" },
    { key = "bench",     label = "Bench",     color = "lagoonText" },
    { key = "absent",    label = "Absent",    color = "coral" },
}
local VALID = {}
for _, s in ipairs(SU.STATUS) do VALID[s.key] = s end
SU.VALID = VALID

function SU.Data()
    local d = CC.DB()
    d.events = d.events or {}
    local key = (GetGuildInfo and GetGuildInfo("player") or "none") .. "-" .. (GetRealmName and GetRealmName() or "?")
    d.events[key] = d.events[key] or {}
    local list = d.events[key]
    -- forget nights older than two weeks
    for id, e in pairs(list) do if (e.t or 0) < time() - 14 * 86400 then list[id] = nil end end
    return list
end

-- upcoming first (soonest first), then the last few days
function SU.List()
    local up, past = {}, {}
    for _, e in pairs(SU.Data()) do
        if not e.del then
            if e.t >= time() - 6 * 3600 then up[#up + 1] = e elseif e.t >= time() - 4 * 86400 then past[#past + 1] = e end
        end
    end
    table.sort(up, function(a, b) return a.t < b.t end)
    table.sort(past, function(a, b) return a.t > b.t end)
    for _, e in ipairs(past) do e.past = true; up[#up + 1] = e end
    return up
end
function SU.Get(id) return SU.Data()[id] end

function SU.Counts(e)
    local c = { total = 0 }
    for _, s in ipairs(SU.STATUS) do c[s.key] = 0 end
    for _, a in pairs(e.ans or {}) do if c[a.s] then c[a.s] = c[a.s] + 1; c.total = c.total + 1 end end
    return c
end
function SU.Names(e, status)
    local out = {}
    for n, a in pairs(e.ans or {}) do if a.s == status then out[#out + 1] = { name = n, class = a.c, note = a.n, t = a.t } end end
    table.sort(out, function(a, b) if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end return a.name < b.name end)
    return out
end
function SU.Mine(e) return e.ans and e.ans[CC.Me()] end

------------------------------------------------------------------------
-- "Fri 19:30", "tomorrow 20:00", "2026-12-12 19:30", "12/12 19:30", "19:30"
------------------------------------------------------------------------
local DAYS = { sun = 1, mon = 2, tue = 3, wed = 4, thu = 5, fri = 6, sat = 7 }
function SU.ParseWhen(text)
    text = CC.Trim((text or ""):lower())
    local def = CC.RaidNight.Settings().startTime or "19:30"
    local h, m = text:match("(%d%d?):(%d%d)")
    if not h then h, m = def:match("(%d%d?):(%d%d)") end
    h, m = tonumber(h) or 19, tonumber(m) or 30
    local now = date("*t")
    local t = { year = now.year, month = now.month, day = now.day, hour = h, min = m, sec = 0 }
    local y, mo, dd = text:match("(%d%d%d%d)%-(%d%d?)%-(%d%d?)")
    if y then
        t.year, t.month, t.day = tonumber(y), tonumber(mo), tonumber(dd)
    else
        local a, b = text:match("(%d%d?)/(%d%d?)")
        if a then
            t.month, t.day = tonumber(a), tonumber(b)
            if time(t) < time() - 86400 then t.year = t.year + 1 end
        elseif text:find("tomorrow") then
            t.day = t.day + 1
        else
            local want
            for k, v in pairs(DAYS) do if text:find(k) then want = v end end
            if want then
                local add = (want - now.wday) % 7
                t.day = t.day + add
                if add == 0 and time(t) < time() then t.day = t.day + 7 end
            elseif time(t) < time() then
                t.day = t.day + 1
            end
        end
    end
    local ok, v = pcall(time, t)
    return ok and v or nil
end

------------------------------------------------------------------------
-- officers: post and remove raid nights
------------------------------------------------------------------------
local function wire(e) return { id = e.id, t = e.t, ti = e.title, n = e.note, o = e.o, u = e.u, ans = e.ans, del = e.del } end

function SU.Post(title, when, note)
    if not L.CanEdit() then CC.Print("Only officers can post raid nights."); return end
    local t = type(when) == "number" and when or SU.ParseWhen(when)
    if not t then CC.Print("Couldn't read that date. Try \"Fri 19:30\" or \"2026-12-12 19:30\"."); return end
    local e = { id = CC.Me() .. "-" .. time() .. "-" .. math.random(100, 999), t = t, title = CC.Trim(title or ""), note = note, o = CC.Me(), u = time(), ans = {} }
    if e.title == "" then e.title = "Raid" end
    SU.Data()[e.id] = e
    CC.Send("EV", { e = wire(e) }, "GUILD")
    CC:Fire("SIGNUPS")
    return e
end
function SU.Delete(id)
    local e = SU.Get(id)
    if not (e and L.CanEdit()) then return end
    e.del, e.u = true, time()
    CC.Send("EX", { id = id, u = e.u }, "GUILD")
    CC:Fire("SIGNUPS")
end

------------------------------------------------------------------------
-- everyone: answer
------------------------------------------------------------------------
function SU.Answer(id, status, note)
    local e = SU.Get(id)
    if not e or not VALID[status] then return end
    e.ans = e.ans or {}
    local _, class = UnitClass("player")
    local a = { s = status, c = class, t = time(), n = note and note ~= "" and note:sub(1, 80) or nil }
    e.ans[CC.Me()] = a
    CC.Send("EA", { id = id, s = a.s, c = a.c, t = a.t, n = a.n }, "GUILD")
    CC:Fire("SIGNUPS")
end

-- an officer answers for someone without Coconomics (they whispered "signup coming")
function SU.AnswerFor(id, name, status, class)
    local e = SU.Get(id)
    if not e or not VALID[status] or not L.CanEdit() then return false end
    e.ans = e.ans or {}
    local a = { s = status, c = class, t = time(), n = "by whisper" }
    e.ans[name] = a
    CC.Send("EA", { id = id, s = a.s, c = a.c, t = a.t, n = a.n, f = name }, "GUILD")
    CC:Fire("SIGNUPS")
    return true
end
-- the next raid night nobody has started yet
function SU.Next()
    for _, e in ipairs(SU.List()) do if not e.past and e.t > time() - 3600 then return e end end
end

------------------------------------------------------------------------
-- after sign-ups: groups and the bench
------------------------------------------------------------------------
function SU.ToGroups(id)
    local e = SU.Get(id)
    if not e then return end
    local G = CC.Groups
    local s = G.New(e.title .. " · " .. date("%a %d %b", e.t))
    local names = {}
    for _, st in ipairs({ "coming", "late" }) do for _, r in ipairs(SU.Names(e, st)) do names[#names + 1] = r.name end end
    for k, n in ipairs(names) do
        local g = math.floor((k - 1) / 5) + 1
        if g <= 8 then s.groups[g][#s.groups[g] + 1] = n end
    end
    G.Save(s, s.name)
    CC.Print(("Made a group setup with %d sign-up%s."):format(math.min(40, #names), #names == 1 and "" or "s"))
    return s
end
function SU.ToBench(id)
    local e = SU.Get(id)
    if not (e and L.CanEdit()) then return 0 end
    local n = 0
    for _, r in ipairs(SU.Names(e, "bench")) do CC.RaidNight.BenchAdd(r.name); n = n + 1 end
    return n
end

------------------------------------------------------------------------
-- comms
------------------------------------------------------------------------
local function merge(w, who)
    if type(w) ~= "table" or type(w.id) ~= "string" or not tonumber(w.t) then return end
    local list = SU.Data()
    local e = list[w.id]
    local officer = L.IsOfficer(who)
    if not e then
        if not officer then return end
        e = { id = w.id, ans = {} }
        list[w.id] = e
    end
    if officer and (tonumber(w.u) or 0) >= (e.u or 0) then
        e.t, e.title, e.note, e.o, e.u, e.del = tonumber(w.t), type(w.ti) == "string" and w.ti:sub(1, 60) or e.title, type(w.n) == "string" and w.n:sub(1, 200) or nil,
            type(w.o) == "string" and w.o or e.o, tonumber(w.u) or e.u, w.del == true or nil
    end
    if type(w.ans) == "table" then
        for name, a in pairs(w.ans) do
            if type(name) == "string" and type(a) == "table" and VALID[a.s] then
                local have = e.ans[name]
                if not have or (tonumber(a.t) or 0) > (have.t or 0) then
                    e.ans[name] = { s = a.s, c = type(a.c) == "string" and a.c or nil, t = tonumber(a.t) or 0, n = type(a.n) == "string" and a.n:sub(1, 80) or nil }
                end
            end
        end
    end
end

CC:On("COMM", function(kind, d, who, channel)
    if channel == "LOCAL" or who == CC.Me() then return end
    if kind == "EV" then
        merge(d.e, who); CC:Fire("SIGNUPS")
    elseif kind == "EX" then
        local e = SU.Get(d.id)
        if e and L.IsOfficer(who) then e.del, e.u = true, tonumber(d.u) or time(); CC:Fire("SIGNUPS") end
    elseif kind == "EA" then
        local e = SU.Get(d.id)
        -- an officer may answer for someone who whispered them
        if type(d.f) == "string" and d.f ~= "" then
            if not L.IsOfficer(who) then return end
            who = d.f
        end
        if e and VALID[d.s] then
            local have = e.ans[who]
            if not have or (tonumber(d.t) or 0) >= (have.t or 0) then
                e.ans[who] = { s = d.s, c = type(d.c) == "string" and d.c or nil, t = tonumber(d.t) or time(), n = type(d.n) == "string" and d.n:sub(1, 80) or nil }
                CC:Fire("SIGNUPS")
            end
        end
    elseif kind == "EQ" then
        -- officers answer with what they know
        if not L.CanEdit() then return end
        local out = {}
        for _, e in pairs(SU.Data()) do if e.t >= time() - 2 * 86400 then out[#out + 1] = wire(e) end end
        if #out > 0 then C_Timer.After(math.random(1, 30) / 10, function() CC.Send("EL", { l = out }, "WHISPER", who) end) end
    elseif kind == "EL" and type(d.l) == "table" then
        for _, w in ipairs(d.l) do merge(w, who) end
        CC:Fire("SIGNUPS")
    end
end)

-- after login: catch up, and remind about nights I haven't answered
CC:On("LOGIN", function()
    C_Timer.After(12, function()
        if IsInGuild and IsInGuild() then CC.Send("EQ", {}, "GUILD") end
        C_Timer.After(8, function()
            for _, e in ipairs(SU.List()) do
                if not e.past and e.t < time() + 7 * 86400 and not SU.Mine(e) then
                    CC.Print(("Sign up for |cff5fd3c2%s|r on %s: /coco signups"):format(e.title, date("%A %H:%M", e.t)))
                    break
                end
            end
        end)
    end)
end)
