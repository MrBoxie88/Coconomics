local _, CC = ...

--[[ The ledger: every point change, only ever added to.

  entry = {
    id = "Author#seq", a = author, s = seq, t = time,
    k = kind      award | item | decay | undo | alt
    c = currency  dkp | ep | gp | epgp (decay of both EP and GP)
    n = amount    points, or percent for decay
    w = { names } who it applies to (decay: everyone)
    r = reason, l = item link, b = boss, u = undone entry id, m = main (alt links)
  }

Balances are worked out by replaying the entries in time order, so undo, decay
and late-arriving entries from other officers always give the same answer on
every client. Each guild has its own book. ]]

local L = {}
CC.Ledger = L

local KINDS = { award = true, item = true, decay = true, undo = true, alt = true, att = true, srp = true }
local CURRENCIES = { dkp = true, ep = true, gp = true, epgp = true }

------------------------------------------------------------------------
-- which book: one per guild and realm
------------------------------------------------------------------------
local function bookKey()
    local g = IsInGuild and IsInGuild() and GetGuildInfo and GetGuildInfo("player")
    if not g then return nil end
    local realm = GetRealmName and GetRealmName() or "?"
    return g .. " - " .. realm
end

function L.Book()
    local d = CC.DB()
    d.books = d.books or {}
    local key = bookKey() or "Unguilded"
    local b = d.books[key]
    if not b then
        b = { entries = {}, pending = {} }
        d.books[key] = b
    end
    b.entries = b.entries or {}
    b.pending = b.pending or {}
    return b, key
end
function L.Ready() return bookKey() ~= nil end

------------------------------------------------------------------------
-- settings for points
------------------------------------------------------------------------
local PDEF = { officerRank = 1, dkpDecay = 10, epgpDecay = 15, baseGP = 100, minEP = 0, standby = "" }
function L.Settings()
    local d = CC.DB()
    d.points = d.points or {}
    for k, v in pairs(PDEF) do if d.points[k] == nil then d.points[k] = v end end
    return d.points
end

------------------------------------------------------------------------
-- who may write: guild master and officers (by rank index)
------------------------------------------------------------------------
function L.IsOfficer(name)
    name = name or CC.Me()
    -- the guild master always counts, whatever the officer rank is set to
    if name == CC.Me() and IsGuildLeader and IsGuildLeader() then return true end
    local idx = CC.GuildRank(name)
    if idx == 0 then return true end
    local GS = CC.GuildSystem
    -- names the guild master added count whatever their rank
    if GS and GS.IsAdmin(name) then return true end
    if idx == nil then return nil end   -- unknown yet (roster not loaded)
    -- the guild master's officer rank for the guild; before one is set, the old per-client setting
    return idx <= ((GS and GS.OfficerRank()) or L.Settings().officerRank or 1)
end
function L.CanEdit() return L.Ready() and L.IsOfficer(CC.Me()) == true end

------------------------------------------------------------------------
-- checking an entry that came from someone else
------------------------------------------------------------------------
local function cleanNames(w)
    if type(w) ~= "table" then return nil end
    local out = {}
    for i = 1, math.min(#w, 80) do
        local n = type(w[i]) == "string" and CC.Short(w[i]) or nil
        if n and #n > 0 and #n <= 24 then out[#out + 1] = n end
    end
    return out
end

function L.Clean(e)
    if type(e) ~= "table" then return nil end
    local a, s, t = type(e.a) == "string" and CC.Short(e.a) or nil, tonumber(e.s), tonumber(e.t)
    if type(a) ~= "string" or not s or s < 1 or s % 1 ~= 0 or not t then return nil end
    if not KINDS[e.k] then return nil end
    local out = { id = a .. "#" .. s, a = a, s = s, t = t, k = e.k }
    if e.k == "undo" then
        if type(e.u) ~= "string" then return nil end
        local un, us = e.u:match("^(.-)#(%d+)$")
        out.u = un and (CC.Short(un) .. "#" .. us) or e.u
    elseif e.k == "att" then
        -- attendance: who was there for a boss or the start of the raid
        out.w = cleanNames(e.w)
        if not out.w or #out.w == 0 then return nil end
    elseif e.k == "srp" then
        -- SR+: a raid's tally (m = { name = itemID }), a win (x = "won"), or an officer's fix (x = "set", c = count)
        if type(e.m) == "table" then
            out.m = {}
            local n = 0
            for name, i in pairs(e.m) do
                name = type(name) == "string" and CC.Short(name) or nil
                if name and #name <= 24 and tonumber(i) and n < 60 then out.m[name] = tonumber(i); n = n + 1 end
            end
            if n == 0 then return nil end
        else
            out.w = cleanNames(e.w)
            if not out.w or #out.w ~= 1 or (e.x ~= "won" and e.x ~= "set") then return nil end
            out.x, out.i, out.c = e.x, tonumber(e.i), tonumber(e.c)
            if e.x == "set" and (not out.i or not out.c or out.c < 0 or out.c > 100) then return nil end
        end
    elseif e.k == "alt" then
        out.w = cleanNames(e.w)
        if not out.w or #out.w ~= 1 then return nil end
        out.m = type(e.m) == "string" and e.m ~= "" and CC.Short(e.m) or nil   -- nil main = unlink
    else
        if not CURRENCIES[e.c] then return nil end
        out.c = e.c
        out.n = tonumber(e.n)
        if not out.n or out.n ~= out.n or math.abs(out.n) > 1e6 then return nil end
        if e.k == "decay" then
            if out.n <= 0 or out.n >= 100 then return nil end
        else
            out.w = cleanNames(e.w)
            if not out.w or #out.w == 0 then return nil end
        end
    end
    if type(e.r) == "string" then out.r = e.r:sub(1, 80) end
    if type(e.l) == "string" and e.l:find("|Hitem:") then out.l = e.l end
    if type(e.b) == "string" then out.b = e.b:sub(1, 40) end
    return out
end

------------------------------------------------------------------------
-- adding
------------------------------------------------------------------------
local cache
local function changed()
    cache = nil
    CC:Fire("LEDGER")
end
L.Changed = changed

-- several at once (a sync), with one refresh at the end
function L.AddMany(list)
    local n = 0
    L.quiet = true
    for _, e in ipairs(list) do if L.Add(e) then n = n + 1 end end
    L.quiet = nil
    if n > 0 then changed() end
    return n
end

-- returns true when it was new
function L.Add(e)
    local b = L.Book()
    e = L.Clean(e)
    if not e or b.entries[e.id] then return false end
    local ok = L.IsOfficer(e.a)
    if ok == nil then
        -- the roster has not told us their rank yet: park it and look again later
        b.pending[e.id] = e
        return false
    elseif not ok then
        return false
    end
    b.entries[e.id] = e
    b.pending[e.id] = nil
    if L.quiet then cache = nil else changed() end
    return true
end

function L.RetryPending()
    local b = L.Book()
    local any = false
    for id, e in pairs(b.pending) do
        local ok = L.IsOfficer(e.a)
        if ok == true then b.entries[id] = e; b.pending[id] = nil; any = true
        elseif ok == false then b.pending[id] = nil end
    end
    if any then changed() end
end

local function nextSeq()
    local b = L.Book()
    local me, max = CC.Me(), 0
    for _, e in pairs(b.entries) do if e.a == me and e.s > max then max = e.s end end
    for _, e in pairs(b.pending) do if e.a == me and e.s > max then max = e.s end end
    return max + 1
end

-- an officer writes an entry: saved here, then sent to the guild
function L.Write(fields)
    if CC.dormant then return nil end
    if not L.CanEdit() then
        CC.Print("Only officers can change points.")
        return nil
    end
    local e = {}
    for k, v in pairs(fields) do e[k] = v end
    e.a, e.s, e.t = CC.Me(), nextSeq(), time()
    if not L.Add(e) then return nil end
    if L.OnWrite then L.OnWrite(L.Book().entries[e.a .. "#" .. e.s]) end
    return e.a .. "#" .. e.s
end

------------------------------------------------------------------------
-- the officer actions
------------------------------------------------------------------------
-- names: list of character names; amount may be negative
function L.Award(currency, names, amount, reason, extra)
    if type(names) ~= "table" or #names == 0 or not amount or amount == 0 then return nil end
    local f = { k = "award", c = currency, n = amount, w = names, r = reason }
    if extra then for k, v in pairs(extra) do f[k] = v end end
    return L.Write(f)
end
function L.Decay(currency, percent, reason)
    return L.Write({ k = "decay", c = currency, n = percent, r = reason or "Decay" })
end
function L.Undo(id)
    local b = L.Book()
    local e = b.entries[id]
    if not e or e.k == "undo" then return nil end
    if L.IsUndone(id) then return nil end
    return L.Write({ k = "undo", u = id, r = "Undo" })
end
function L.SetMain(alt, main)
    if main == alt then main = nil end
    return L.Write({ k = "alt", w = { alt }, m = main, r = main and ("Alt of " .. main) or "No longer an alt" })
end

------------------------------------------------------------------------
-- replay: balances, alts and per-player history
------------------------------------------------------------------------
local function sorted()
    local list = {}
    for _, e in pairs(L.Book().entries) do list[#list + 1] = e end
    table.sort(list, function(x, y)
        if x.t ~= y.t then return x.t < y.t end
        if x.a ~= y.a then return x.a < y.a end
        return x.s < y.s
    end)
    return list
end
L.Sorted = sorted

local function round(v) return math.floor(v * 100 + 0.5) / 100 end

function L.State()
    if cache then return cache end
    local list = sorted()
    local undone = {}
    for _, e in ipairs(list) do if e.k == "undo" then undone[e.u] = e.id end end
    local st = { dkp = {}, ep = {}, gp = {}, mains = {}, alts = {}, log = {}, names = {}, count = #list, weekly = {},
        earned = { dkp = {}, ep = {}, gp = {} }, spent = { dkp = {}, ep = {}, gp = {} },
        att = {}, nights = {}, seen = {}, srp = {} }
    local cutoff = time() - 30 * 86400
    local function main(n) return st.mains[n] or n end
    local function note(n, e, delta, cur)
        st.log[n] = st.log[n] or {}
        table.insert(st.log[n], 1, { e = e, d = delta, c = cur })
        st.names[n] = true
        if e.t >= cutoff then
            local E, P = st.earned[cur], st.spent[cur]
            if delta > 0 then E[n] = (E[n] or 0) + delta else P[n] = (P[n] or 0) - delta end
        end
        -- net change per week, for the little bar chart
        local wk = math.floor((time() - e.t) / (7 * 86400))
        if wk < 12 and cur ~= "gp" then
            st.weekly[n] = st.weekly[n] or {}
            st.weekly[n][wk] = (st.weekly[n][wk] or 0) + delta
        end
    end
    for _, e in ipairs(list) do
        if e.k == "alt" then
            if not undone[e.id] then
                local alt = e.w[1]
                st.mains[alt] = e.m and main(e.m) or nil
            end
        elseif e.k == "srp" then
            if not undone[e.id] then
                -- SR+: one more raid on the same reserve, or a fresh start on a new one
                if e.m then
                    for raw, i in pairs(e.m) do
                        local n = main(raw)
                        local cur = st.srp[n]
                        if not cur or cur.i ~= i then cur = { i = i, base = 0, hits = {} }; st.srp[n] = cur end
                        cur.hits[#cur.hits + 1] = e.t
                    end
                elseif e.x == "won" then
                    local n = main(e.w[1])
                    if st.srp[n] and (not e.i or st.srp[n].i == e.i) then st.srp[n] = nil end
                elseif e.x == "set" then
                    st.srp[main(e.w[1])] = { i = e.i, base = e.c, hits = {} }
                end
            end
        elseif e.k == "att" then
            if not undone[e.id] then
                -- a raid night runs past midnight: count it from 6 in the morning
                local night = date("%Y-%m-%d", e.t - 6 * 3600)
                st.nights[night] = st.nights[night] or e.t
                for _, raw in ipairs(e.w) do
                    local n = main(raw)
                    st.att[n] = st.att[n] or {}
                    st.att[n][night] = true
                    if e.t > (st.seen[n] or 0) then st.seen[n] = e.t end
                end
            end
        elseif e.k ~= "undo" and not undone[e.id] then
            if e.k == "decay" then
                local p = e.n / 100
                local cur = e.c == "epgp" and { "ep", "gp" } or { e.c }
                for _, c in ipairs(cur) do
                    for n, v in pairs(st[c]) do
                        local cut = c == "dkp" and math.floor(v * p + 0.5) or round(v * p)
                        if cut ~= 0 then
                            st[c][n] = round(v - cut)
                            note(n, e, -cut, c)
                        end
                    end
                end
            else
                local seen = {}
                for _, raw in ipairs(e.w) do
                    local n = main(raw)
                    if not seen[n] then
                        seen[n] = true
                        st[e.c][n] = round((st[e.c][n] or 0) + e.n)
                        note(n, e, e.n, e.c)
                    end
                end
            end
        end
    end
    for alt, m in pairs(st.mains) do
        st.alts[m] = st.alts[m] or {}
        table.insert(st.alts[m], alt)
    end
    st.undone = undone
    cache = st
    return st
end

function L.IsUndone(id) return L.State().undone[id] ~= nil end
function L.MainOf(name) return L.State().mains[name] or name end
function L.DKP(name) return L.State().dkp[L.MainOf(name)] or 0 end
function L.EP(name) return L.State().ep[L.MainOf(name)] or 0 end
function L.GP(name) return (L.State().gp[L.MainOf(name)] or 0) + (L.Settings().baseGP or 0) end
function L.PR(name)
    local gp = L.GP(name)
    if gp <= 0 then return 0 end
    return L.EP(name) / gp
end
function L.Count() return L.State().count end

-- attendance over the last `days` days: percent, nights there, nights in total (nil when nothing is recorded)
function L.Attendance(name, days)
    local st = L.State()
    local cutoff = time() - (days or 30) * 86400
    local total, there = 0, 0
    local mine = st.att[L.MainOf(name)] or {}
    for night, t in pairs(st.nights) do
        if t >= cutoff then
            total = total + 1
            if mine[night] then there = there + 1 end
        end
    end
    if total == 0 then return nil end
    return math.floor(there / total * 100 + 0.5), there, total
end
function L.LastSeen(name) return L.State().seen[L.MainOf(name)] end

-- who to send everyone a point: the raid now, standby names, or a list
function L.RaidNames()
    local out = {}
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        if n then out[#out + 1] = n end
    end
    return out
end
function L.StandbyNames()
    local out = {}
    for n in (L.Settings().standby or ""):gmatch("[^,;%s]+") do out[#out + 1] = n end
    return out
end
function L.ParseNames(text)
    local out, seen = {}, {}
    for n in (text or ""):gmatch("[^,;%s]+") do
        n = n:sub(1, 1):upper() .. n:sub(2)
        if not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    return out
end

-- how a ledger entry reads in a list
local CUR = { dkp = "DKP", ep = "EP", gp = "GP", epgp = "EP and GP" }
function L.CurrencyLabel(c) return CUR[c] or c or "" end
function L.Describe(e)
    if e.k == "decay" then return (e.r or "Decay") .. " · " .. L.CurrencyLabel(e.c) end
    if e.k == "undo" then
        local target = L.Book().entries[e.u]
        return "Undid: " .. (target and (target.r or target.k) or e.u)
    end
    if e.k == "alt" then return e.m and ("Alt of " .. e.m) or "Unlinked from main" end
    if e.k == "att" then return (e.r or "Attendance") .. (e.b and (" · " .. e.b) or "") end
    if e.k == "srp" then
        if e.m then local n = 0; for _ in pairs(e.m) do n = n + 1 end; return ("SR+ · %d reserve%s counted"):format(n, n == 1 and "" or "s") end
        return e.x == "won" and "SR+ · won, back to zero" or ("SR+ · set to " .. (e.c or 0) .. " raids")
    end
    return e.r or e.k
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("GUILD_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_GUILD_UPDATE")
-- ask the server for the guild roster, so ranks (who is an officer) are known early
CC:On("LOGIN", function()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
end)

local retrying = false
ev:SetScript("OnEvent", function()
    if retrying then return end
    retrying = true
    C_Timer.After(2, function()
        retrying = false
        CC.ForgetRoster()
        if next(L.Book().pending) then L.RetryPending() end
    end)
end)
