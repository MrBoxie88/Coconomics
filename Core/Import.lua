local _, CC = ...
local L = CC.Ledger

-- Bringing points and loot history in from elsewhere, and backing the ledger up.
-- Every import is previewed first and lands on the ledger as ordinary entries, so it can be undone.
local I = {}
CC.Import = I

local function cap(n)
    n = CC.Trim((n or ""):gsub('^"', ""):gsub('"$', ""))
    n = CC.Short(n) or n
    if n == "" then return nil end
    return n:sub(1, 1):upper() .. n:sub(2)
end
local function num(v)
    v = CC.Trim((v or ""):gsub('"', ""))
    return tonumber(v)
end

------------------------------------------------------------------------
-- sources of points: each returns rows { name, class, dkp | ep, gp }, and a note
------------------------------------------------------------------------

-- pasted CSV: "name,dkp" or "name,ep,gp"; commas, semicolons or tabs; a header line is skipped
function I.FromCSV(text, currency)
    local rows, bad = {}, 0
    for line in (text or ""):gmatch("[^\r\n]+") do
        local f = {}
        for cell in (line .. ","):gmatch("([^,;\t]*)[,;\t]") do f[#f + 1] = cell end
        local name = cap(f[1])
        if name and not name:lower():find("^name") and not name:lower():find("^player") then
            if currency == "epgp" then
                local ep, gp = num(f[2]), num(f[3])
                if ep and gp then rows[#rows + 1] = { name = name, ep = ep, gp = gp } else bad = bad + 1 end
            else
                local v = num(f[2])
                if v then rows[#rows + 1] = { name = name, dkp = v } else bad = bad + 1 end
            end
        end
    end
    return rows, bad > 0 and (bad .. " line" .. (bad == 1 and "" or "s") .. " could not be read") or nil
end

-- guild officer notes in "EP,GP" form (EPGP, CEPGP and most EP/GP addons)
function I.FromOfficerNotes()
    local rows = {}
    if not (IsInGuild and IsInGuild()) then return rows, "You are not in a guild." end
    for i = 1, (GetNumGuildMembers and GetNumGuildMembers()) or 0 do
        local name, _, _, _, _, _, _, officerNote, _, _, class = GetGuildRosterInfo(i)
        name = CC.Short(name)
        local ep, gp = (officerNote or ""):match("^%s*(%-?%d+%.?%d*)%s*,%s*(%-?%d+%.?%d*)%s*$")
        if name and ep then rows[#rows + 1] = { name = name, class = class, ep = tonumber(ep), gp = tonumber(gp) } end
    end
    local note
    if #rows == 0 then
        note = (CanViewOfficerNote and not CanViewOfficerNote()) and "Your rank cannot read officer notes." or "No officer notes in EP,GP form found."
    end
    return rows, note
end

-- MonolithDKP's table, when that addon is loaded
function I.FromMonolith()
    local t = rawget(_G, "MonDKP_DKPTable")
    if type(t) ~= "table" then return {}, "MonolithDKP is not loaded. Enable it, log in, then try again." end
    local rows = {}
    for _, e in pairs(t) do
        if type(e) == "table" and type(e.player) == "string" and tonumber(e.dkp) then
            rows[#rows + 1] = { name = cap(e.player), class = e.class, dkp = tonumber(e.dkp) }
        end
    end
    return rows, #rows == 0 and "MonolithDKP has no players saved." or nil
end

------------------------------------------------------------------------
-- preview: what each player has now and what they will have
------------------------------------------------------------------------
-- mode: "set" (make balances match) or "add" (add on top); gpHasBase: imported GP already includes base GP
function I.Preview(rows, currency, mode, gpHasBase)
    local st = L.State()
    local base = L.Settings().baseGP or 0
    local out = {}
    for _, r in ipairs(rows) do
        local m = L.MainOf(r.name)
        local p = { name = r.name, main = m, class = r.class or CC.ClassOf(r.name) }
        if currency == "epgp" then
            local gpIn = (r.gp or 0) - (gpHasBase and base or 0)
            p.nowEP, p.nowGP = st.ep[m] or 0, st.gp[m] or 0
            p.dEP = mode == "add" and (r.ep or 0) or ((r.ep or 0) - p.nowEP)
            p.dGP = mode == "add" and gpIn or (gpIn - p.nowGP)
            p.newEP, p.newGP = p.nowEP + p.dEP, p.nowGP + p.dGP
        else
            p.now = st.dkp[m] or 0
            p.d = mode == "add" and (r.dkp or 0) or ((r.dkp or 0) - p.now)
            p.new = p.now + p.d
        end
        out[#out + 1] = p
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- write it: one ledger entry per amount, so a 40-player import stays small
function I.Apply(preview, currency, source)
    if not L.CanEdit() then CC.Print("Only officers can import points."); return 0 end
    local groups = {}
    local function add(cur, name, d)
        d = math.floor(d * 100 + 0.5) / 100
        if d == 0 then return end
        local key = cur .. ":" .. d
        groups[key] = groups[key] or { cur = cur, d = d, names = {} }
        table.insert(groups[key].names, name)
    end
    for _, p in ipairs(preview) do
        if currency == "epgp" then add("ep", p.main, p.dEP or 0); add("gp", p.main, p.dGP or 0)
        else add("dkp", p.main, p.d or 0) end
    end
    local n = 0
    for _, g in pairs(groups) do
        -- the ledger takes up to 80 names an entry
        for i = 1, #g.names, 80 do
            local chunk = {}
            for k = i, math.min(i + 79, #g.names) do chunk[#chunk + 1] = g.names[k] end
            if L.Award(g.cur, chunk, g.d, "Import · " .. source) then n = n + 1 end
        end
    end
    return n
end

------------------------------------------------------------------------
-- loot history from RCLootCouncil
------------------------------------------------------------------------
function I.RCHistory()
    local db = rawget(_G, "RCLootCouncilLootDB")
    local fr = type(db) == "table" and db.factionrealm
    if type(fr) ~= "table" then return {}, "RCLootCouncil's history is not loaded. Enable it, log in, then try again." end
    local out = {}
    for _, players in pairs(fr) do
        if type(players) == "table" then
            for who, list in pairs(players) do
                if type(list) == "table" then
                    for _, e in ipairs(list) do
                        if type(e) == "table" and type(e.lootWon) == "string" and e.lootWon:find("|Hitem:") then
                            local d, m, y = tostring(e.date or ""):match("(%d+)/(%d+)/(%d+)")
                            local hh, mm, ss = tostring(e.time or ""):match("(%d+):(%d+):(%d+)")
                            local t = time()
                            if d then
                                y = tonumber(y); if y < 100 then y = 2000 + y end
                                local ok, v = pcall(time, { year = y, month = tonumber(m), day = tonumber(d), hour = tonumber(hh) or 20, min = tonumber(mm) or 0, sec = tonumber(ss) or 0 })
                                if ok and v then t = v end
                            end
                            local name = cap(who)
                            out[#out + 1] = { k = "rc:" .. name .. ":" .. (e.date or "") .. (e.time or "") .. ":" .. (CC.ItemID(e.lootWon) or 0),
                                t = t, l = e.lootWon, w = name, c = e.class, rl = type(e.response) == "string" and e.response or "Imported",
                                b = type(e.boss) == "string" and e.boss or nil, z = type(e.instance) == "string" and e.instance or nil,
                                n = type(e.note) == "string" and e.note:sub(1, 120) or nil, o = "RCLootCouncil", v = 0, of = 0 }
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.t > b.t end)
    return out, #out == 0 and "RCLootCouncil has no history saved." or nil
end

function I.AddHistory(list)
    local h = CC.History()
    local have = {}
    for _, e in ipairs(h) do if e.k then have[e.k] = true end end
    local n = 0
    for _, e in ipairs(list) do
        if not have[e.k] then h[#h + 1] = e; have[e.k] = true; n = n + 1 end
    end
    table.sort(h, function(a, b) return (a.t or 0) > (b.t or 0) end)
    while #h > 3000 do table.remove(h) end
    CC:Fire("HISTORY")
    return n
end

------------------------------------------------------------------------
-- ledger backup: the whole book as one line of text
------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64enc(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local q = { math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64 }
        out[#out + 1] = B64:sub(q[1] + 1, q[1] + 1) .. B64:sub(q[2] + 1, q[2] + 1)
            .. (b and B64:sub(q[3] + 1, q[3] + 1) or "=") .. (c and B64:sub(q[4] + 1, q[4] + 1) or "=")
    end
    return table.concat(out)
end
local DEC = {}
for i = 1, 64 do DEC[B64:sub(i, i)] = i - 1 end
local function b64dec(s)
    s = s:gsub("[^%w%+/=]", "")
    local out = {}
    for i = 1, #s, 4 do
        local c1, c2, c3, c4 = s:sub(i, i), s:sub(i + 1, i + 1), s:sub(i + 2, i + 2), s:sub(i + 3, i + 3)
        local a, b = DEC[c1], DEC[c2]
        if not a or not b then return nil end
        local c, d = DEC[c3], DEC[c4]
        local n = a * 262144 + b * 4096 + (c or 0) * 64 + (d or 0)
        out[#out + 1] = string.char(math.floor(n / 65536) % 256)
        if c3 ~= "=" and c then out[#out + 1] = string.char(math.floor(n / 256) % 256) end
        if c4 ~= "=" and d then out[#out + 1] = string.char(n % 256) end
    end
    return table.concat(out)
end
I.b64enc, I.b64dec = b64enc, b64dec

function I.Backup()
    local _, key = L.Book()
    local list = {}
    for _, e in ipairs(L.Sorted()) do
        list[#list + 1] = { a = e.a, s = e.s, t = e.t, k = e.k, c = e.c, n = e.n, w = e.w, r = e.r, l = e.l, b = e.b, u = e.u, m = e.m }
    end
    return "COCO1:" .. b64enc(CC.Pack({ g = key, v = 1, at = time(), e = list }))
end

-- returns added, total, guild name in the backup (or nil, why)
function I.Restore(text)
    local body = CC.Trim(text or ""):match("^COCO1:(.+)$")
    if not body then return nil, "That is not a Coconomics backup." end
    local raw = b64dec(body)
    local data = raw and CC.Unpack(raw)
    if type(data) ~= "table" or type(data.e) ~= "table" then return nil, "The backup is damaged or cut off." end
    local n = L.AddMany(data.e)
    return n, #data.e, data.g
end
