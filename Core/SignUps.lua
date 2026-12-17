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

------------------------------------------------------------------------
-- roles: what each player comes as, and how many of each the night needs
------------------------------------------------------------------------
SU.ROLES = { { key = "tank", label = "Tank", plural = "Tanks" }, { key = "healer", label = "Healer", plural = "Healers" }, { key = "dps", label = "DPS", plural = "DPS" } }
local ROLE = { tank = true, healer = true, dps = true }
SU.ROLE = ROLE
local ROLE_WORDS = { tank = "tank", mt = "tank", ot = "tank", heal = "healer", healer = "healer", heals = "healer", healz = "healer",
    dps = "dps", dd = "dps", melee = "dps", ranged = "dps", caster = "dps" }
function SU.RoleWord(w) return ROLE_WORDS[(w or ""):lower()] end
local function guessRole(class)
    if class == "PRIEST" then return "healer" end
    return "dps"
end
-- each class's three talent trees, and the role each one plays (Feral can tank or deal damage)
SU.SPECS = {
    WARRIOR = { { "Arms", "dps" }, { "Fury", "dps" }, { "Protection", "tank" } },
    PALADIN = { { "Holy", "healer" }, { "Protection", "tank" }, { "Retribution", "dps" } },
    HUNTER = { { "Beast Mastery", "dps" }, { "Marksmanship", "dps" }, { "Survival", "dps" } },
    ROGUE = { { "Assassination", "dps" }, { "Combat", "dps" }, { "Subtlety", "dps" } },
    PRIEST = { { "Discipline", "healer" }, { "Holy", "healer" }, { "Shadow", "dps" } },
    SHAMAN = { { "Elemental", "dps" }, { "Enhancement", "dps" }, { "Restoration", "healer" } },
    MAGE = { { "Arcane", "dps" }, { "Fire", "dps" }, { "Frost", "dps" } },
    WARLOCK = { { "Affliction", "dps" }, { "Demonology", "dps" }, { "Destruction", "dps" } },
    DRUID = { { "Balance", "dps" }, { "Feral (tank)", "tank" }, { "Feral (damage)", "dps" }, { "Restoration", "healer" } },
}
-- melee specs, for putting groups together
SU.MELEE = { Arms = true, Fury = true, Protection = true, Retribution = true, Assassination = true, Combat = true, Subtlety = true,
    Enhancement = true, ["Feral (tank)"] = true, ["Feral (damage)"] = true }
local function cleanSpec(sp) return type(sp) == "string" and #sp <= 24 and sp:match("^[%w%s%(%)]+$") and sp or nil end
SU.CleanSpec = cleanSpec
function SU.MySpec()
    local d = CC.DB()
    d.mySpec = d.mySpec or {}
    return d.mySpec[CC.Me()]
end
function SU.SetMySpec(spec)
    local _, class = UnitClass("player")
    for _, sp in ipairs(SU.SPECS[class or ""] or {}) do
        if sp[1] == spec then
            local d = CC.DB()
            d.mySpec = d.mySpec or {}
            d.mySpec[CC.Me()] = spec
            SU.SetMyRole(sp[2])
            return
        end
    end
end

function SU.MyRole()
    local d = CC.DB()
    d.myRole = d.myRole or {}
    return d.myRole[CC.Me()] or guessRole(select(2, UnitClass("player")))
end
function SU.SetMyRole(r)
    if not ROLE[r] then return end
    local d = CC.DB()
    d.myRole = d.myRole or {}
    d.myRole[CC.Me()] = r
    -- already signed up for upcoming nights? they get the new role too
    for _, e in ipairs(SU.List()) do
        local a = not e.past and e.ans and e.ans[CC.Me()]
        if a then SU.Answer(e.id, a.s) end
    end
    CC:Fire("SIGNUPS")
end
-- targets as tank, healer, dps counts; an event's own, else the guild's (Settings: "2/8/30")
function SU.ParseTargets(text)
    local t, h, d = tostring(text or ""):match("(%d+)%s*/%s*(%d+)%s*/%s*(%d+)")
    if t then return { tank = tonumber(t), healer = tonumber(h), dps = tonumber(d) } end
end
-- raid sizes and the roles each usually needs
SU.SIZES = { 10, 20, 40 }
SU.SIZE_TARGETS = { [10] = { tank = 2, healer = 3, dps = 5 }, [20] = { tank = 2, healer = 5, dps = 13 }, [40] = { tank = 2, healer = 8, dps = 30 } }
function SU.Targets(e)
    if e and type(e.tg) == "table" then return e.tg end
    local st = e and SU.SIZE_TARGETS[e.sz]
    if st then return { tank = st.tank, healer = st.healer, dps = st.dps } end
    return SU.ParseTargets(CC.RaidNight.Settings().roleTargets or "2/8/30") or { tank = 2, healer = 8, dps = 30 }
end
-- how many players the night is for: its size, else its role targets added up
function SU.Size(e)
    if e and tonumber(e.sz) then return tonumber(e.sz) end
    local tg = SU.Targets(e)
    return (tg.tank or 0) + (tg.healer or 0) + (tg.dps or 0)
end
-- who is coming (or late), per role
function SU.RoleCounts(e)
    local c = { tank = 0, healer = 0, dps = 0 }
    for _, a in pairs(e.ans or {}) do
        if a.s == "coming" or a.s == "late" then
            local r = ROLE[a.ro] and a.ro or "dps"
            c[r] = c[r] + 1
        end
    end
    return c
end

function SU.Data()
    local d = CC.DB()
    d.events = d.events or {}
    local key = (GetGuildInfo and GetGuildInfo("player") or "none") .. "-" .. (GetRealmName and GetRealmName() or "?")
    d.events[key] = d.events[key] or {}
    local list = d.events[key]
    -- forget nights older than two weeks
    for id, e in pairs(list) do if (e.t or 0) < time() - 45 * 86400 then list[id] = nil end end
    -- one answer per player: an answer saved under a bare first name ("Ice", from a client that
    -- didn't know its surname yet) belongs to the one player with that first name and a surname
    local me, myBase = CC.Me(), CC.Short(UnitName("player"))
    for _, e in pairs(list) do
        if e.ans then
            local full = {}
            for name in pairs(e.ans) do
                if CC.HasSurname(name) then
                    local f = CC.FirstName(name)
                    full[f] = full[f] == nil and name or false   -- false: two players share it
                end
            end
            local moves = {}
            for name in pairs(e.ans) do
                if not CC.HasSurname(name) then
                    local to = (name == myBase and CC.HasSurname(me)) and me or full[name]
                    if to then moves[#moves + 1] = { name, to } end
                end
            end
            for _, m in ipairs(moves) do
                local a, have = e.ans[m[1]], e.ans[m[2]]
                if not have or (a.t or 0) > (have.t or 0) then e.ans[m[2]] = a end
                e.ans[m[1]] = nil
            end
        end
    end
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
    for n, a in pairs(e.ans or {}) do if a.s == status then out[#out + 1] = { name = n, class = a.c, note = a.n, t = a.t, role = ROLE[a.ro] and a.ro or "dps" } end end
    local order = { tank = 1, healer = 2, dps = 3 }
    table.sort(out, function(a, b)
        if a.role ~= b.role then return order[a.role] < order[b.role] end
        if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
        return a.name < b.name
    end)
    return out
end
function SU.Mine(e) return e.ans and e.ans[CC.Me()] end

-- the raids on one day (for the calendar), earliest first
function SU.OnDay(y, m, d)
    local from = time({ year = y, month = m, day = d, hour = 0, min = 0, sec = 0 })
    local to = time({ year = y, month = m, day = d + 1, hour = 0, min = 0, sec = 0 })
    local out = {}
    for _, e in pairs(SU.Data()) do if not e.del and e.t >= from and e.t < to then out[#out + 1] = e end end
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
    return out
end
-- short raid names for the calendar ("Ony", "Hyjal"); two of the same raid on one day get 1 and 2
SU.SHORT = { ["Onyxia's Lair"] = "Onyxia", ["Hyjal Summit"] = "Hyjal", ["Barrow Deeps"] = "Barrow" }
function SU.Short(e) return SU.SHORT[e.title] or e.title end

------------------------------------------------------------------------
-- who's in and who's on standby: a raid never closes. The first players to say coming (or late)
-- fill it, role by role, up to its size; everyone after waits on standby in sign-up order and
-- moves up when someone drops out. Officers can put someone in or on standby by hand.
------------------------------------------------------------------------
function SU.Lineup(e)
    local cand = {}
    for name, a in pairs(e.ans or {}) do
        if a.s == "coming" or a.s == "late" then
            cand[#cand + 1] = { name = name, a = a, role = ROLE[a.ro] and a.ro or "dps", at = a.f or a.t or 0 }
        end
    end
    table.sort(cand, function(x, y) if x.at ~= y.at then return x.at < y.at end return x.name < y.name end)
    local size, tg = SU.Size(e), SU.Targets(e)
    local inn, sb, where, count, n = {}, {}, {}, { tank = 0, healer = 0, dps = 0 }, 0
    local function take(c) where[c.name] = "in"; inn[#inn + 1] = c; count[c.role] = count[c.role] + 1; n = n + 1 end
    for _, c in ipairs(cand) do if c.a.p == "in" then take(c) end end
    -- first by role, up to what each role needs
    for _, c in ipairs(cand) do
        if not where[c.name] and c.a.p ~= "sb" and n < size and count[c.role] < (tg[c.role] or 0) then take(c) end
    end
    -- then anyone, while there's room
    for _, c in ipairs(cand) do
        if not where[c.name] and c.a.p ~= "sb" and n < size then take(c) end
    end
    for _, c in ipairs(cand) do if not where[c.name] then where[c.name] = "sb"; sb[#sb + 1] = c end end
    return { inn = inn, sb = sb, where = where, count = count, size = size, full = n >= size }
end

-- my other raids I said I'm coming to that start within three hours of this one
function SU.Clashes(e)
    local out = {}
    for _, o in pairs(SU.Data()) do
        local a = o ~= e and not o.del and o.ans and o.ans[CC.Me()]
        if a and (a.s == "coming" or a.s == "late") and math.abs(o.t - e.t) < 3 * 3600 then out[#out + 1] = o end
    end
    return out
end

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
local function wire(e) return { id = e.id, t = e.t, ti = e.title, n = e.note, o = e.o, u = e.u, ans = e.ans, del = e.del, tg = e.tg, sz = e.sz, rh = e.rh, inv = e.inv } end

function SU.Post(title, when, note, tg, size, inv)
    if not L.CanEdit() then CC.Print("Only officers can post raid nights."); return end
    local t = type(when) == "number" and when or SU.ParseWhen(when)
    if not t then CC.Print("Couldn't read that date. Try \"Fri 19:30\" or \"2026-12-12 19:30\"."); return end
    -- "Onyxia's Lair (2/8/30)": role targets for this night
    tg = tg or SU.ParseTargets(title or "")
    title = (title or ""):gsub("%s*%(%s*%d+%s*/%s*%d+%s*/%s*%d+%s*%)", "")
    note = note and CC.Trim(note) ~= "" and CC.Trim(note):sub(1, 200) or nil
    local e = { id = CC.Me() .. "-" .. time() .. "-" .. math.random(100, 999), t = t, title = CC.Trim(title or ""), note = note, o = CC.Me(), u = time(), ans = {}, tg = tg, sz = tonumber(size), inv = tonumber(inv) }
    if e.title == "" then e.title = "Raid" end
    SU.Data()[e.id] = e
    CC.Send("EV", { e = wire(e) }, "GUILD")
    CC:Fire("SIGNUPS")
    return e
end
-- change a night's name, day and time, roles or size; answers stay
function SU.Edit(id, title, t, tg, size, note, inv)
    local e = SU.Get(id)
    if not e then return end
    if not L.CanEdit() then CC.Print("Only officers can change raid nights."); return end
    title = CC.Trim(title or "")
    e.title = title ~= "" and title:sub(1, 60) or e.title
    e.t = tonumber(t) or e.t
    if type(tg) == "table" then e.tg = { tank = tg.tank or 0, healer = tg.healer or 0, dps = tg.dps or 0 } end
    e.sz = tonumber(size) or e.sz
    if note ~= nil then note = CC.Trim(note); e.note = note ~= "" and note:sub(1, 200) or nil end
    if inv ~= nil then e.inv = tonumber(inv) end
    e.u = math.max(time(), (e.u or 0) + 1)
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
-- my note and soft reserve for a raid I haven't answered yet: kept until I answer
local function pending(id)
    local d = CC.DB()
    d.suPending = d.suPending or {}
    d.suPending[id] = d.suPending[id] or {}
    return d.suPending[id]
end
local function send(id, name, a, forName)
    CC.Send("EA", { id = id, s = a.s, c = a.c, t = a.t, n = a.n, ro = a.ro, sp = a.sp, sr = a.sr, srx = a.srx, f = forName, fi = a.f, p = a.p, x = a.x }, "GUILD")
end
function SU.Answer(id, status, note)
    local e = SU.Get(id)
    if not e or not VALID[status] then return end
    e.ans = e.ans or {}
    local had = e.ans[CC.Me()]
    local pend = pending(id)
    local _, class = UnitClass("player")
    local a = { s = status, c = class, t = math.max(time(), (had and had.t or 0) + 1), ro = SU.MyRole(), sp = SU.MySpec() }
    if note ~= nil then a.n = CC.Trim(note) ~= "" and CC.Trim(note):sub(1, 80) or nil else a.n = (had and had.n) or pend.n end
    if had then a.sr, a.srx = had.sr, had.srx else a.sr = pend.sr end
    -- my place in line: from the first time I said coming, kept while I stay coming or late
    if status == "coming" or status == "late" then
        a.f = (had and (had.s == "coming" or had.s == "late") and had.f) or a.t
        a.p = had and had.p
    end
    e.ans[CC.Me()] = a
    CC.DB().suPending[id] = nil
    send(id, CC.Me(), a)
    CC:Fire("SIGNUPS")
end
-- my note or soft reserve for a raid: saved with my answer (or until I answer)
function SU.SetMine(id, field, value)
    local e = SU.Get(id)
    if not e or (field ~= "n" and field ~= "sr") then return end
    if field == "n" then value = value and CC.Trim(value) ~= "" and CC.Trim(value):sub(1, 80) or nil end
    if field == "sr" then value = tonumber(value) end
    local a = e.ans and e.ans[CC.Me()]
    if not a then pending(id)[field] = value; CC:Fire("SIGNUPS"); return end
    a[field] = value
    a.t = math.max(time(), (a.t or 0) + 1)
    send(id, CC.Me(), a)
    CC:Fire("SIGNUPS")
end
function SU.Pending(id) local d = CC.DB(); return d.suPending and d.suPending[id] or {} end

-- an officer answers for someone without Zugnomics (they whispered "signup coming")
-- (also used by officers to move someone or change their role: their note stays)
function SU.AnswerFor(id, name, status, class, role, note, pin)
    local e = SU.Get(id)
    if not e or not VALID[status] or not L.CanEdit() then return false end
    e.ans = e.ans or {}
    local had = e.ans[name]
    class = class or (had and had.c) or CC.ClassOf(name)
    role = ROLE[role] and role or (had and had.ro) or guessRole(class)
    local t = math.max(time(), (had and had.t or 0) + 1)
    local a = { s = status, c = class, t = t, n = note or (had and had.n) or "by whisper", ro = role,
        sp = had and had.sp, sr = had and had.sr, srx = had and had.srx, x = (not had or had.x) and true or nil }
    if status == "coming" or status == "late" then
        a.f = (had and (had.s == "coming" or had.s == "late") and had.f) or t
        if pin == false then a.p = nil elseif pin then a.p = pin else a.p = had and had.p end
    end
    e.ans[name] = a
    send(id, name, a, name)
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
function SU.ToGroups(id) return SU.MakeGroups(id) end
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
-- an answer from another client, checked
function SU.CleanAnswer(a, t)
    return { s = a.s, c = type(a.c) == "string" and a.c:sub(1, 12) or nil, t = tonumber(t or a.t) or 0, n = type(a.n) == "string" and a.n:sub(1, 80) or nil,
        ro = ROLE[a.ro] and a.ro or nil, sp = cleanSpec(a.sp), sr = tonumber(a.sr), f = tonumber(a.f), p = (a.p == "in" or a.p == "sb") and a.p or nil, x = a.x == true or nil,
        srx = type(a.srx) == "string" and a.srx:match("^[%d,]+$") and a.srx:sub(1, 40) or nil }
end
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
        if type(w.tg) == "table" and tonumber(w.tg.tank) then
            e.tg = { tank = tonumber(w.tg.tank) or 0, healer = tonumber(w.tg.healer) or 0, dps = tonumber(w.tg.dps) or 0 }
        end
        local sz = tonumber(w.sz)
        if sz and sz >= 5 and sz <= 40 then e.sz = sz end
        if type(w.rh) == "string" and #w.rh <= 40 then e.rh = w.rh end
        local inv = tonumber(w.inv)
        e.inv = inv and inv >= 0 and inv <= 120 and inv or nil
    end
    if type(w.ans) == "table" then
        for name, a in pairs(w.ans) do
            name = type(name) == "string" and CC.Short(name) or nil
            if name and type(a) == "table" and VALID[a.s] then
                local have = e.ans[name]
                if not have or (tonumber(a.t) or 0) > (have.t or 0) then
                    e.ans[name] = SU.CleanAnswer(a)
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
                local a = SU.CleanAnswer({ s = d.s, c = d.c, t = d.t, n = d.n, ro = d.ro, sp = d.sp, sr = d.sr, srx = d.srx, f = d.fi, p = d.p, x = d.x }, tonumber(d.t) or time())
                -- only officers put someone in or on standby by hand
                if not (type(d.f) == "string" and d.f ~= "") then a.p, a.x = have and have.p, nil end
                e.ans[who] = a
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

-- raids in the next week I haven't answered
function SU.Unanswered()
    local out = {}
    for _, e in pairs(SU.Data()) do
        if not e.del and e.t > time() and e.t < time() + 7 * 86400 and not SU.Mine(e) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

-- after login: catch up, then ask about raids I haven't answered
CC:On("MYNAME", function() CC:Fire("SIGNUPS") end)
CC:On("LOGIN", function()
    C_Timer.After(12, function()
        if IsInGuild and IsInGuild() then CC.Send("EQ", {}, "GUILD") end
        C_Timer.After(10, function()
            if CC.DB().suRemind == false then return end
            local list = SU.Unanswered()
            if #list > 0 and CC.ShowSignupReminder then CC.ShowSignupReminder(list) end
        end)
    end)
end)

------------------------------------------------------------------------
-- moving up from standby: my own Zugnomics tells me; the officer who posted the raid whispers
-- the players an officer signed up by hand (they don't have the addon)
------------------------------------------------------------------------
local seen = {}
local function watch()
    for _, e in pairs(SU.Data()) do
        if not e.del and e.t > time() - 3600 then
            local lu = SU.Lineup(e)
            local before = seen[e.id]
            if before then
                for name, w in pairs(lu.where) do
                    if w == "in" and before[name] == "sb" then
                        local when = date("%a ", e.t) .. (CC.Clock and CC.Clock(e.t) or date("%H:%M", e.t))
                        if name == CC.Me() then
                            CC.Print(("|cffa9d98bYou're in|r for %s on %s: a spot opened up."):format(e.title, when))
                            if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then pcall(PlaySound, SOUNDKIT.READY_CHECK) end
                        elseif e.o == CC.Me() and e.ans[name] and e.ans[name].x then
                            pcall(SendChatMessage, ("[Zugnomics] A spot opened up: you're in for %s on %s."):format(e.title, when), "WHISPER", nil, name)
                        end
                    end
                end
            end
            seen[e.id] = lu.where
        end
    end
end
local watching
CC:On("SIGNUPS", function()
    if watching then return end
    watching = true
    C_Timer.After(1, function() watching = false; watch() end)
end)

------------------------------------------------------------------------
-- officers: whisper everyone online who hasn't answered (once every 10 minutes per raid)
------------------------------------------------------------------------
local reminded = {}
function SU.NoAnswerOnline(e)
    local out = {}
    local n = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        name = CC.Short(name)
        if name and online and name ~= CC.Me() and not (e.ans and e.ans[name]) then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end
function SU.Remind(id)
    local e = SU.Get(id)
    if not (e and L.CanEdit()) then return 0 end
    if reminded[id] and GetTime() - reminded[id] < 600 then CC.Print("Already reminded for this raid in the last 10 minutes."); return 0 end
    reminded[id] = GetTime()
    local list = SU.NoAnswerOnline(e)
    local msg = ("[Zugnomics] Sign up for %s on %s: /zug signups, or whisper me \"signup coming\" (or late, tentative, bench, absent)."):format(e.title, date("%A ", e.t) .. (CC.Clock and CC.Clock(e.t) or date("%H:%M", e.t)))
    for k, name in ipairs(list) do
        if k > 40 then break end
        C_Timer.After((k - 1) * 0.4, function() pcall(SendChatMessage, msg, "WHISPER", nil, name) end)
    end
    CC.Print(("Reminded %d player%s who haven't answered."):format(math.min(#list, 40), #list == 1 and "" or "s"))
    return #list
end

------------------------------------------------------------------------
-- soft reserves picked at sign-up: when the raid leader opens reserves for tonight's raid,
-- everyone who's in starts with the item they picked
------------------------------------------------------------------------
function SU.TonightFor(zone)
    local best
    for _, e in pairs(SU.Data()) do
        if not e.del and math.abs(e.t - time()) < 6 * 3600 and (not zone or not e.title or zone:find(e.title, 1, true) or e.title:find(zone, 1, true)) then
            if not best or math.abs(e.t - time()) < math.abs(best.t - time()) then best = e end
        end
    end
    return best
end
function SU.Reserves(e)
    local out = {}
    if not e then return out end
    local lu = SU.Lineup(e)
    for name, w in pairs(lu.where) do
        local a = e.ans[name]
        if a and a.sr then
            local ids = { a.sr }
            for i in (a.srx or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(i) end
            out[name] = ids
        end
    end
    return out
end

------------------------------------------------------------------------
-- softres.it: an officer pastes the raid's CSV export, and each reserve goes onto that raider's
-- sign-up for this raid. Guild members who reserved but haven't answered are signed up as coming.
------------------------------------------------------------------------
function SU.ImportSoftres(id, text)
    local e = SU.Get(id)
    if not (e and L.CanEdit()) then return nil, "Only officers can import reserves." end
    local recs, cols = CC.Plans.Records(text or "")
    local idCol = cols.itemid and "itemid" or (cols.item_id and "item_id") or (cols.id and "id")
    local nameCol = cols.name and "name" or (cols.attendee and "attendee") or (cols.character and "character")
    if not (idCol and nameCol) then return nil, "That doesn't look like softres.it's CSV export (it needs the ItemId and Name columns)." end
    -- every guild member, by lower-case name and by first name
    local roster, byFirst = {}, {}
    local n = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, _, _, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
        name = CC.Short(name)
        if name then
            roster[name:lower()] = { name = name, class = class }
            local f = CC.FirstName(name):lower()
            byFirst[f] = byFirst[f] == nil and name or false
        end
    end
    local function match(raw)
        local nm = CC.Short(CC.Trim(raw or ""))
        if not nm or nm == "" then return nil end
        for have in pairs(e.ans or {}) do if CC.SameName(have, nm) then return have end end
        local r = roster[nm:lower()]
        if r then return r.name end
        local f = byFirst[CC.FirstName(nm):lower()]
        return f or nil
    end
    local picks, order, missing, seenMissing = {}, {}, {}, {}
    for _, rec in ipairs(recs) do
        local item, who = tonumber(rec[idCol]), match(rec[nameCol])
        if item and who then
            if not picks[who] then picks[who] = {}; order[#order + 1] = who end
            local dup = false
            for _, x in ipairs(picks[who]) do if x == item then dup = true end end
            if not dup and #picks[who] < 5 then table.insert(picks[who], item) end
        elseif item and rec[nameCol] ~= "" and not seenMissing[rec[nameCol]] then
            seenMissing[rec[nameCol]] = true
            missing[#missing + 1] = rec[nameCol]
        end
    end
    local items, signed = 0, 0
    for _, who in ipairs(order) do
        local ids = picks[who]
        local had = e.ans[who]
        if not had then
            local r = roster[who:lower()]
            SU.AnswerFor(id, who, "coming", r and r.class, nil, "from softres.it")
            signed = signed + 1
        end
        local a = e.ans[who]
        if a then
            a.sr = ids[1]
            local rest = {}
            for k = 2, #ids do rest[#rest + 1] = ids[k] end
            a.srx = #rest > 0 and table.concat(rest, ",") or nil
            a.t = math.max(time(), (a.t or 0) + 1)
            send(id, who, a, who)
            items = items + #ids
        end
    end
    CC:Fire("SIGNUPS")
    return items, #order, signed, missing
end

------------------------------------------------------------------------
-- groups from the sign-ups: tanks and healers spread out, melee with the tanks, casters after
------------------------------------------------------------------------
function SU.MakeGroups(id)
    local e = SU.Get(id)
    if not e then return end
    local G = CC.Groups
    local lu = SU.Lineup(e)
    local s = G.New(e.title .. " · " .. date("%a %d %b", e.t))
    local n = #lu.inn
    local groups = math.max(1, math.min(8, math.ceil(n / 5)))
    local tanks, heals, melee, casters = {}, {}, {}, {}
    for _, c in ipairs(lu.inn) do
        local sp = c.a.sp
        if c.role == "tank" then tanks[#tanks + 1] = c.name
        elseif c.role == "healer" then heals[#heals + 1] = c.name
        elseif (sp and SU.MELEE[sp]) or (not sp and (c.a.c == "WARRIOR" or c.a.c == "ROGUE")) then melee[#melee + 1] = c.name
        else casters[#casters + 1] = c.name end
    end
    local function put(name, g0)
        for k = 0, groups - 1 do
            local g = (g0 + k - 1) % groups + 1
            if #s.groups[g] < 5 then table.insert(s.groups[g], name); return end
        end
    end
    for k, name in ipairs(tanks) do put(name, k); s.roles[name] = "T" end
    for k, name in ipairs(heals) do put(name, k); s.roles[name] = "H" end
    for _, name in ipairs(melee) do put(name, 1); s.roles[name] = "D" end
    for _, name in ipairs(casters) do put(name, 1); s.roles[name] = "D" end
    G.Save(s, s.name)
    if IsInRaid and IsInRaid() and G.CanMove() then G.Apply(s)
    else CC.Print(("Groups ready for %d player%s. Press Make groups again once the raid is formed to sort it."):format(n, n == 1 and "" or "s")) end
    return s
end
