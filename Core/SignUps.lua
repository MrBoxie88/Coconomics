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
        if a then SU.Answer(e.id, a.s, a.n) end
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
    for id, e in pairs(list) do if (e.t or 0) < time() - 14 * 86400 then list[id] = nil end end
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
local function wire(e) return { id = e.id, t = e.t, ti = e.title, n = e.note, o = e.o, u = e.u, ans = e.ans, del = e.del, tg = e.tg, sz = e.sz, rh = e.rh } end

function SU.Post(title, when, note, tg, size)
    if not L.CanEdit() then CC.Print("Only officers can post raid nights."); return end
    local t = type(when) == "number" and when or SU.ParseWhen(when)
    if not t then CC.Print("Couldn't read that date. Try \"Fri 19:30\" or \"2026-12-12 19:30\"."); return end
    -- "Onyxia's Lair (2/8/30)": role targets for this night
    tg = tg or SU.ParseTargets(title or "")
    title = (title or ""):gsub("%s*%(%s*%d+%s*/%s*%d+%s*/%s*%d+%s*%)", "")
    local e = { id = CC.Me() .. "-" .. time() .. "-" .. math.random(100, 999), t = t, title = CC.Trim(title or ""), note = note, o = CC.Me(), u = time(), ans = {}, tg = tg, sz = tonumber(size) }
    if e.title == "" then e.title = "Raid" end
    SU.Data()[e.id] = e
    CC.Send("EV", { e = wire(e) }, "GUILD")
    CC:Fire("SIGNUPS")
    return e
end
-- change a night's name, day and time, roles or size; answers stay
function SU.Edit(id, title, t, tg, size)
    local e = SU.Get(id)
    if not e then return end
    if not L.CanEdit() then CC.Print("Only officers can change raid nights."); return end
    title = CC.Trim(title or "")
    e.title = title ~= "" and title:sub(1, 60) or e.title
    e.t = tonumber(t) or e.t
    if type(tg) == "table" then e.tg = { tank = tg.tank or 0, healer = tg.healer or 0, dps = tg.dps or 0 } end
    e.sz = tonumber(size) or e.sz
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
function SU.Answer(id, status, note)
    local e = SU.Get(id)
    if not e or not VALID[status] then return end
    e.ans = e.ans or {}
    local _, class = UnitClass("player")
    local a = { s = status, c = class, t = time(), n = note and note ~= "" and note:sub(1, 80) or nil, ro = SU.MyRole() }
    e.ans[CC.Me()] = a
    CC.Send("EA", { id = id, s = a.s, c = a.c, t = a.t, n = a.n, ro = a.ro }, "GUILD")
    CC:Fire("SIGNUPS")
end

-- an officer answers for someone without Coconomics (they whispered "signup coming")
-- (also used by officers to move someone or change their role: their note stays)
function SU.AnswerFor(id, name, status, class, role, note)
    local e = SU.Get(id)
    if not e or not VALID[status] or not L.CanEdit() then return false end
    e.ans = e.ans or {}
    local had = e.ans[name]
    class = class or (had and had.c) or CC.ClassOf(name)
    role = ROLE[role] and role or (had and had.ro) or guessRole(class)
    local a = { s = status, c = class, t = math.max(time(), (had and had.t or 0) + 1), n = note or (had and had.n) or "by whisper", ro = role }
    e.ans[name] = a
    CC.Send("EA", { id = id, s = a.s, c = a.c, t = a.t, n = a.n, f = name, ro = a.ro }, "GUILD")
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
        if type(w.tg) == "table" and tonumber(w.tg.tank) then
            e.tg = { tank = tonumber(w.tg.tank) or 0, healer = tonumber(w.tg.healer) or 0, dps = tonumber(w.tg.dps) or 0 }
        end
        local sz = tonumber(w.sz)
        if sz and sz >= 5 and sz <= 40 then e.sz = sz end
        if type(w.rh) == "string" and #w.rh <= 40 then e.rh = w.rh end
    end
    if type(w.ans) == "table" then
        for name, a in pairs(w.ans) do
            name = type(name) == "string" and CC.Short(name) or nil
            if name and type(a) == "table" and VALID[a.s] then
                local have = e.ans[name]
                if not have or (tonumber(a.t) or 0) > (have.t or 0) then
                    e.ans[name] = { s = a.s, c = type(a.c) == "string" and a.c or nil, t = tonumber(a.t) or 0, n = type(a.n) == "string" and a.n:sub(1, 80) or nil, ro = ROLE[a.ro] and a.ro or nil }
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
                e.ans[who] = { s = d.s, c = type(d.c) == "string" and d.c or nil, t = tonumber(d.t) or time(), n = type(d.n) == "string" and d.n:sub(1, 80) or nil, ro = ROLE[d.ro] and d.ro or nil }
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
CC:On("MYNAME", function() CC:Fire("SIGNUPS") end)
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
