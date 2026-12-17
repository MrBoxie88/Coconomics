local _, CC = ...
local L = CC.Ledger

-- Loot plans: priority lists (by hand or from That's My BiS), raiders' own wishlists,
-- item price overrides, and loot tables per boss.
local PL = {}
CC.Plans = PL

local function id(x)
    if type(x) == "number" then return x end
    return CC.ItemID(x) or tonumber(x)
end
PL.ID = id

-- a link for an item ID (a plain "item:n" until the game knows the item), and its name
function PL.Link(i)
    local info = (GetItemInfo or (C_Item and C_Item.GetItemInfo))
    local _, link = info and info(i)
    return link or ("item:" .. i)
end
function PL.Label(i)
    local name = CC.ItemInfo("item:" .. i)
    if not name then PL.Request(i) end
    return name or ("Item " .. i)
end

------------------------------------------------------------------------
-- items the game hasn't loaded yet. The server drops some requests when many go out at once,
-- so each one is asked again every 2 seconds (up to 8 times) until it arrives.
-- "ITEMS" fires (once per burst) when any of them come in.
------------------------------------------------------------------------
local pending = {}   -- [id] = { n = tries, t = last ask }
PL.pending = pending
local function ask(i)
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, i)
    elseif GetItemInfo then GetItemInfo(i) end
end
local firing
local function arrived()
    if firing then return end
    firing = true
    C_Timer.After(0.25, function() firing = nil; CC:Fire("ITEMS") end)
end
local ticking
local function tick()
    local any, got = false, false
    for i, p in pairs(pending) do
        if CC.ItemInfo("item:" .. i) then pending[i] = nil; got = true
        elseif p.n >= 8 then pending[i] = nil   -- the game doesn't know it
        else
            any = true
            if GetTime() - p.t >= 2 then p.n, p.t = p.n + 1, GetTime(); ask(i) end
        end
    end
    if got then arrived() end
    if any then C_Timer.After(2, tick) else ticking = nil end
end
function PL.Request(i)
    i = tonumber(i)
    if not i or pending[i] then return end
    pending[i] = { n = 1, t = GetTime() }
    ask(i)
    if not ticking then ticking = true; C_Timer.After(2, tick) end
end
local itemEv = CreateFrame("Frame")
itemEv:RegisterEvent("GET_ITEM_INFO_RECEIVED")
itemEv:SetScript("OnEvent", function(_, _, i, ok)
    i = tonumber(i)
    if i and pending[i] then
        pending[i] = nil
        if ok ~= false then arrived() end
    end
end)

local function cap(n)
    n = CC.Trim(tostring(n or ""))
    if n == "" then return nil end
    if n:match("^[%a]+$") then return n:sub(1, 1):upper() .. n:sub(2):lower() end
    return CC.Short(n)
end
PL.Name = cap

-- this guild's plans
function PL.Data()
    local d = CC.DB()
    d.plans = d.plans or {}
    local key = (GetGuildInfo and GetGuildInfo("player") or "none") .. "-" .. (GetRealmName and GetRealmName() or "?")
    local p = d.plans[key]
    if not p then p = { prio = {}, tmbWish = {}, notes = {}, t = 0 }; d.plans[key] = p end
    return p
end

------------------------------------------------------------------------
-- a CSV reader that understands quotes
------------------------------------------------------------------------
function PL.CSV(text)
    local rows, row, field, i, q = {}, {}, {}, 1, false
    text = (text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    local n = #text
    while i <= n do
        local c = text:sub(i, i)
        if q then
            if c == '"' then
                if text:sub(i + 1, i + 1) == '"' then field[#field + 1] = '"'; i = i + 1 else q = false end
            else field[#field + 1] = c end
        elseif c == '"' then q = true
        elseif c == "," or c == "\t" or c == ";" then row[#row + 1] = table.concat(field); field = {}
        elseif c == "\n" then
            row[#row + 1] = table.concat(field); field = {}
            if #row > 1 or row[1] ~= "" then rows[#rows + 1] = row end
            row = {}
        else field[#field + 1] = c end
        i = i + 1
    end
    row[#row + 1] = table.concat(field)
    if #row > 1 or row[1] ~= "" then rows[#rows + 1] = row end
    return rows
end
-- rows as tables keyed by the lowercased header
function PL.Records(text)
    local rows = PL.CSV(text)
    local head = rows[1]
    if not head then return {}, {} end
    local cols = {}
    for k, h in ipairs(head) do cols[CC.Trim(h):lower():gsub("[%s%-]", "_")] = k end
    local out = {}
    for r = 2, #rows do
        local rec = {}
        for name, k in pairs(cols) do rec[name] = CC.Trim(rows[r][k] or "") end
        out[#out + 1] = rec
    end
    return out, cols
end

------------------------------------------------------------------------
-- priority lists
------------------------------------------------------------------------
-- names in order for an item (TMB prio first, then by hand)
function PL.Prio(item)
    return PL.Data().prio[id(item) or 0] or {}
end
function PL.SetPrio(item, names)
    local i = id(item)
    if not i then return end
    local out, seen = {}, {}
    for _, n in ipairs(names) do
        n = cap(n)
        if n and not seen[n:lower()] then seen[n:lower()] = true; out[#out + 1] = n end
    end
    PL.Data().prio[i] = #out > 0 and out or nil
    PL.Data().t = time()
    CC:Fire("PLANS")
end
function PL.PrioRank(item, name)
    for k, n in ipairs(PL.Prio(item)) do if n:lower() == (name or ""):lower() then return k end end
end
function PL.TMBWish(item) return PL.Data().tmbWish[id(item) or 0] or {} end
function PL.Note(item) return PL.Data().notes[id(item) or 0] end

-- That's My BiS: the "character loot" CSV export (type, character_name, item_id, sort_order, ...),
-- or the item notes export (id/item_id, prio / guild_note)
function PL.ImportTMB(text, replace)
    local recs, cols = PL.Records(text)
    if #recs == 0 then return nil, "Nothing to read. Paste the CSV from That's My BiS (Export)." end
    local itemCol = cols.item_id and "item_id" or (cols.id and "id") or (cols.itemid and "itemid")
    if not itemCol then return nil, "No item_id column. Use the character loot or item notes export." end
    local p = PL.Data()
    local prio, wish, notes = {}, {}, {}
    local counts = { prio = 0, wishlist = 0, notes = 0, skipped = 0 }
    for _, r in ipairs(recs) do
        local item = tonumber(r[itemCol])
        local kind = (r.type or ""):lower()
        local who = cap(r.character_name or r.name or "")
        local done = (r.received_at or "") ~= ""
        if item and cols.type and who then
            if done or kind == "received" then
                counts.skipped = counts.skipped + 1
            elseif kind == "prio" or kind == "wishlist" then
                local t = kind == "prio" and prio or wish
                t[item] = t[item] or {}
                table.insert(t[item], { n = who, o = tonumber(r.sort_order or r.order) or 99, os = r.is_offspec == "1" or r.is_offspec == "true" })
                counts[kind] = counts[kind] + 1
            end
        end
        local note = r.item_prio_note or r.prio or r.guild_note
        if item and note and note ~= "" and not notes[item] then notes[item] = note:sub(1, 160); counts.notes = counts.notes + 1 end
    end
    if replace then p.tmbWish = {} end
    for item, list in pairs(prio) do
        table.sort(list, function(a, b) if a.o ~= b.o then return a.o < b.o end return a.n < b.n end)
        local names = {}
        for _, e in ipairs(list) do names[#names + 1] = e.n end
        p.prio[item] = names
    end
    for item, list in pairs(wish) do
        table.sort(list, function(a, b) if a.o ~= b.o then return a.o < b.o end return a.n < b.n end)
        p.tmbWish[item] = list
    end
    for item, n in pairs(notes) do p.notes[item] = n end
    p.t = time()
    p.tmbAt = time()
    CC:Fire("PLANS")
    return counts
end

-- officers share the lists with the guild
function PL.Share()
    if not L.CanEdit() then CC.Print("Only officers can share loot priorities."); return end
    local p = PL.Data()
    CC.Send("PL", { prio = p.prio, notes = p.notes, w = p.tmbWish, t = p.t }, "GUILD")
    CC.Print("Loot priorities sent to the guild.")
end

------------------------------------------------------------------------
-- my wishlist (per character): item IDs in order
------------------------------------------------------------------------
function PL.MyWish()
    local d = CC.DB()
    d.wishes = d.wishes or {}
    local me = CC.Me()
    d.wishes[me] = d.wishes[me] or {}
    local w = d.wishes[me]
    -- one entry per item (older versions could save the same item twice)
    if not PL.wishClean then
        PL.wishClean = true
        local out, have = {}, {}
        for _, x in ipairs(w) do
            x = tonumber(x)
            if x and not have[x] then have[x] = true; out[#out + 1] = x end
        end
        for k = #w, 1, -1 do w[k] = nil end
        for k, x in ipairs(out) do w[k] = x end
    end
    return w
end
function PL.MyRank(item)
    local i = id(item)
    for k, x in ipairs(PL.MyWish()) do if x == i then return k end end
end
local wishTimer
local function shareWish()
    if wishTimer then return end
    wishTimer = true
    C_Timer.After(3, function()
        wishTimer = nil
        local ch = CC.GroupChannel()
        if ch then CC.Send("WL", { w = PL.MyWish() }, ch) end
    end)
end
PL.ShareWish = shareWish
function PL.WishAdd(item)
    local i = id(item)
    if not i or PL.MyRank(i) then return false end
    local w = PL.MyWish()
    if #w >= 40 then CC.Print("Your wishlist is full (40 items)."); return false end
    w[#w + 1] = i
    CC:Fire("WISH"); shareWish()
    return true
end
function PL.WishRemove(item)
    local i, w = id(item), PL.MyWish()
    for k = #w, 1, -1 do if w[k] == i then table.remove(w, k) end end
    CC:Fire("WISH"); shareWish()
end
function PL.WishMove(item, delta)
    local w, k = PL.MyWish(), PL.MyRank(item)
    if not k then return end
    local j = math.max(1, math.min(#w, k + delta))
    if j == k then return end
    w[k], w[j] = w[j], w[k]
    CC:Fire("WISH"); shareWish()
end
function PL.WishToggle(item) if PL.MyRank(item) then PL.WishRemove(item) else PL.WishAdd(item) end end

-- FojjiCore's BiS Manager: this character's BiS plans, with the items from the open raids in each
-- (slot order, only the item planned for each slot, not the backups behind it)
function PL.FojjiBiS()
    local F = CC.Fojji()
    local DJ = F and F.DJ
    local G = DJ and DJ.Gear
    if not (G and G.GROUPS) then return nil end
    local o = DJ.char
    local all = o and o.bisLists
    if type(all) ~= "table" then
        local ok, l = pcall(G.Lists)
        all = ok and l or nil
    end
    if type(all) ~= "table" then return {} end
    local drops = {}
    for _, x in ipairs(PL.Instances()) do
        for _, b in ipairs(x.bosses) do for _, i in ipairs(b.items) do drops[i] = x.name end end
    end
    local specNames = {}
    pcall(function() for _, sp in ipairs(G.Specs()) do specNames[sp.key] = sp.name end end)
    local out = {}
    for k, l in ipairs(all) do
        local ids, have, total = {}, {}, 0
        for _, g in ipairs(G.GROUPS) do
            local picks = type(l.picks) == "table" and l.picks[g.key] or {}
            for n = 1, math.min(#g.slots, #picks) do
                local i = tonumber(picks[n])
                if i and not g.flavour then
                    total = total + 1
                    if drops[i] and not have[i] then have[i] = true; ids[#ids + 1] = i end
                end
            end
        end
        if total > 0 then
            out[#out + 1] = { name = l.name or "BiS", spec = l.spec and (specNames[l.spec] or l.spec), phase = l.phase or 1,
                active = k == (o and tonumber(o.bisActive)), ids = ids, total = total }
        end
    end
    table.sort(out, function(a, b) if a.active ~= b.active then return a.active end return false end)
    return out
end

-- put a BiS plan's raid items on my wishlist, in slot order; replace starts the wishlist over
function PL.ImportBiS(plan, replace)
    local w = PL.MyWish()
    if replace then for k = #w, 1, -1 do w[k] = nil end end
    local added, had = 0, 0
    for _, i in ipairs(plan.ids) do
        if PL.MyRank(i) then had = had + 1
        elseif #w >= 40 then break
        else w[#w + 1] = i; added = added + 1 end
    end
    CC:Fire("WISH"); shareWish()
    return added, had, #plan.ids - added - had
end

-- other raiders' wishlists, as they send them
PL.seen = {}
function PL.Wishers(item)
    local i, out = id(item), {}
    local me = CC.Me()
    for name, list in pairs(PL.seen) do
        if name ~= me then
            for k, x in ipairs(list) do if x == i then out[#out + 1] = { n = name, r = k }; break end end
        end
    end
    if PL.MyRank(i) then out[#out + 1] = { n = me, r = PL.MyRank(i) } end
    table.sort(out, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.n < b.n end)
    return out
end

------------------------------------------------------------------------
-- price overrides: { gp = n, min = n } per item ID
------------------------------------------------------------------------
function PL.Overrides()
    local s = L.Settings()
    s.overrides = s.overrides or {}
    return s.overrides
end
function PL.Override(item) return PL.Overrides()[id(item) or 0] end
function PL.SetOverride(item, gp, min)
    local i = id(item)
    if not i then return end
    gp, min = tonumber(gp), tonumber(min)
    PL.Overrides()[i] = (gp or min) and { gp = gp, min = min } or nil
    CC:Fire("PLANS")
end
function PL.EditPrice(link)
    if not L.CanEdit() then CC.Print("Only officers can set item prices."); return end
    local o = PL.Override(link) or {}
    local auto = CC.Points.GPCost(link, nil, true)
    CC.W.Prompt("Price for " .. CC.ItemName(link),
        ("GP cost and minimum DKP bid, as \"GP, min\". Leave a side empty to keep the default (%s GP). Empty clears both."):format(auto or "?"),
        (o.gp or o.min) and ((o.gp or "") .. ", " .. (o.min or "")) or "", "Save", function(v)
            local gp, min = v:match("^%s*(%d*)%s*,?%s*(%d*)%s*$")
            if not gp then CC.Print("Write it as \"GP, min\", e.g. \"500, 40\"."); return end
            PL.SetOverride(link, tonumber(gp), tonumber(min))
            CC.Print(("%s: %s"):format(CC.ItemName(link), (gp ~= "" or min ~= "") and ("GP " .. (gp ~= "" and gp or "auto") .. ", min bid " .. (min ~= "" and min or "default")) or "back to default"))
        end)
end

------------------------------------------------------------------------
-- loot tables
--   1. WoW Forever's own raids (FojjiCore's Dungeon Journal: Onyxia, Barrow Deeps, Hyjal...)
--   2. the classic raids from FojjiCore's Codex, without the items WoW Forever doesn't have
--   3. dungeons
-- Every table is topped up with loot seen dropping in game, by anyone in the guild with Zugnomics.
-- Built once and cached; it is rebuilt only when something new is learned.
------------------------------------------------------------------------
local function learned()
    local d = CC.DB()
    d.learned = d.learned or {}
    return d.learned
end
PL.cache = nil
local function dirty() PL.cache = nil end
PL.Dirty = dirty

-- remember that an item dropped from a boss; true when it is new
function PL.Learn(zone, boss, item)
    item = id(item)
    if not (zone and zone ~= "" and boss and boss ~= "" and item) or boss == "Test" then return false end
    local l = learned()
    l[zone] = l[zone] or {}
    l[zone][boss] = l[zone][boss] or {}
    for _, x in ipairs(l[zone][boss]) do if x == item then return false end end
    table.insert(l[zone][boss], item)
    dirty()
    return true
end
function PL.Seen(zone, boss, item)
    local l = learned()[zone]
    local list = l and l[boss]
    if not list then return false end
    for _, x in ipairs(list) do if x == item then return true end end
    return false
end

local MIN_ODDS = 4   -- drops rarer than this in the Codex are world drops, not the boss's loot

local function build()
    local out, byName = {}, {}
    local function inst(name, kind)
        local x = byName[name]
        if not x then
            x = { name = name, raid = kind ~= "dungeon", kind = kind, bosses = {}, byBoss = {} }
            byName[name] = x; out[#out + 1] = x
        end
        return x
    end
    local function boss(x, name)
        local b = x.byBoss[name]
        if not b then b = { name = name, items = {}, have = {}, src = {} }; x.byBoss[name] = b; x.bosses[#x.bosses + 1] = b end
        return b
    end
    local function add(b, i, src)
        i = tonumber(i)
        if not i or b.have[i] then return end
        b.have[i] = true
        b.items[#b.items + 1] = i
        b.src[i] = src
    end
    local F = CC.Fojji()
    local codex = F and F.Codex
    local function gone(i)
        if not codex then return false end
        if type(codex.IsGone) == "function" then
            local ok, r = pcall(codex.IsGone, i)
            if ok then return r end
        end
        return codex.Gone and codex.Gone[i] or false
    end
    -- 1. WoW Forever raids
    local fraids = F and F.DJ and F.DJ.Raids
    if type(fraids) == "table" then
        for _, r in ipairs(fraids) do
            if type(r) == "table" and r.name and type(r.bosses) == "table" then
                local x = inst(r.name, "forever")
                for _, b in ipairs(r.bosses) do
                    local name = type(b) == "table" and b.n or b
                    if type(name) == "string" then
                        local bb = boss(x, name)
                        for _, i in ipairs(type(b) == "table" and b.loot or {}) do add(bb, i, "codex") end
                    end
                end
            end
        end
    end
    -- 2. classic raids, as WoW Forever has them
    local raids = codex and codex.Raids
    if type(raids) == "table" then
        for _, r in ipairs(raids) do
            if type(r) == "table" and r.name and type(r.sections) == "table" and not r.template then
                local x = inst(r.name, byName[r.name] and byName[r.name].kind or "legacy")
                for _, sct in ipairs(r.sections) do
                    if sct.title and type(sct.items) == "table" then
                        local b = boss(x, sct.title)
                        for _, i in ipairs(sct.items) do
                            local odds = sct.odds and sct.odds[i]
                            if not gone(i) and (not odds or odds >= MIN_ODDS) then add(b, i, "codex") end
                        end
                    end
                end
            end
        end
    end
    -- 3. dungeons
    local dungeons = F and F.DJ and F.DJ.Dungeons
    if type(dungeons) == "table" then
        for _, dg in ipairs(dungeons) do
            if type(dg) == "table" and dg.name and type(dg.bosses) == "table" then
                local x = inst(dg.name, byName[dg.name] and byName[dg.name].kind or "dungeon")
                for _, b in ipairs(dg.bosses) do
                    if b.n and type(b.loot) == "table" then
                        local bb = boss(x, b.n)
                        for _, i in ipairs(b.loot) do add(bb, i, "codex") end
                    end
                end
            end
        end
    end
    -- loot seen in game: goes first on its boss, and teaches bosses and raids the tables don't know
    for zone, bosses in pairs(learned()) do
        local x = inst(zone, byName[zone] and byName[zone].kind or "forever")
        local names = {}
        for bn in pairs(bosses) do names[#names + 1] = bn end
        table.sort(names)
        for _, bn in ipairs(names) do
            local b = boss(x, bn)
            local seen, rest = {}, {}
            for _, i in ipairs(bosses[bn]) do seen[#seen + 1] = i end
            for _, i in ipairs(b.items) do if not PL.Seen(zone, bn, i) then rest[#rest + 1] = i end end
            b.items, b.have = {}, {}
            for _, i in ipairs(seen) do add(b, i, "seen"); b.src[i] = "seen" end
            for _, i in ipairs(rest) do add(b, i, b.src[i] or "codex") end
        end
    end
    -- Forever raids, then classic raids, then dungeons
    local order = { forever = 1, legacy = 2, dungeon = 3 }
    for k, x in ipairs(out) do x.pos = k end
    table.sort(out, function(a, b)
        if order[a.kind] ~= order[b.kind] then return order[a.kind] < order[b.kind] end
        return a.pos < b.pos
    end)
    return { list = out, byName = byName }
end

-- { { name, raid, kind = forever|legacy|dungeon, bosses = { { name, items = {ids}, src = { [id] = "seen"|"codex" } } } } }
-- what the tables were built from: when FojjiCore's data shows up (or grows) later, build again
local function signature()
    local F = CC.Fojji()
    local dj, codex = F and F.DJ, F and F.Codex
    return table.concat({ dj and type(dj.Raids) == "table" and #dj.Raids or -1, dj and type(dj.Dungeons) == "table" and #dj.Dungeons or -1,
        codex and type(codex.Raids) == "table" and #codex.Raids or -1 }, ":")
end
local function cached()
    local sig = signature()
    if not PL.cache or PL.cache.sig ~= sig then
        PL.cache = build()
        PL.cache.sig = sig
    end
    return PL.cache
end
-- only the raids open on WoW Forever right now; add a raid here when it opens. Each one is known by
-- a word in its name, since the loot tables and the game don't always call it the same thing
-- (FojjiCore says "Mount Hyjal", the game and Sign-ups say "Hyjal Summit").
PL.OPEN_RAIDS = { { "Barrow Deeps", "barrow" }, { "Hyjal Summit", "hyjal" }, { "Onyxia's Lair", "onyxia" } }
local function openKey(name)
    local n = (name or ""):lower()
    if n == "" then return nil end
    for _, r in ipairs(PL.OPEN_RAIDS) do
        if type(r) == "string" then r = { r, r:lower() } end
        if n:find(r[2], 1, true) or n == r[1]:lower() then return r[2] end
    end
    return nil
end
local function isOpen(name) return openKey(name) ~= nil end
PL.IsOpenRaid = isOpen
local function listed()
    local c = cached()
    if not c.open then
        local open, by, byKey = {}, {}, {}
        for _, x in ipairs(c.list) do
            local k = x.raid and openKey(x.name)
            -- one per raid: the first table found (FojjiCore's own) wins
            if k and not byKey[k] then open[#open + 1] = x; by[x.name] = x; byKey[k] = x end
        end
        -- the loot tables name them differently: every raid rather than nothing
        if #open == 0 then for _, x in ipairs(c.list) do if x.raid then open[#open + 1] = x; by[x.name] = x end end end
        c.open, c.openBy, c.openKey = open, by, byKey
    end
    return c.open, c.openBy, c.openKey
end
function PL.Instances() return (listed()) end
function PL.Find(name)
    if not name then return nil end
    local _, by, byKey = listed()
    if by[name] then return by[name] end
    -- "Hyjal Summit" finds "Mount Hyjal"
    local k = openKey(name)
    return k and byKey[k] or nil
end

-- the next boss tonight: the first in the instance that has not died yet
function PL.NextBoss(x, dead)
    if not x then return nil end
    if not dead then
        dead = {}
        for _, b in ipairs(CC.RaidNight.Tonight().bosses or {}) do dead[(b.name or ""):lower()] = true end
    end
    for _, b in ipairs(x.bosses) do if not dead[b.name:lower()] then return b end end
    return x.bosses[1]
end

------------------------------------------------------------------------
-- learning loot in game: after a boss dies, loot from its body and loot handed out
-- in the next few minutes belongs to it. Shared with the guild.
------------------------------------------------------------------------
local lastKill   -- { zone, boss, t }
local outbox = {}
local function share(zone, boss, item)
    local key = zone .. "\001" .. boss
    outbox[key] = outbox[key] or { z = zone, b = boss, i = {} }
    table.insert(outbox[key].i, item)
    if PL.sending then return end
    PL.sending = true
    C_Timer.After(20, function()
        PL.sending = nil
        if IsInGuild and IsInGuild() then
            for _, m in pairs(outbox) do CC.Send("LT", m, "GUILD") end
        end
        outbox = {}
    end)
end
local function learnNow(item)
    if not lastKill or time() - lastKill.t > 300 then return end
    if PL.Learn(lastKill.zone, lastKill.boss, item) then
        share(lastKill.zone, lastKill.boss, id(item))
        CC:Fire("PLANS")
    end
end
-- rare or better, from the link's colour
local function goodLink(link)
    local c = link:match("|c(%x%x%x%x%x%x%x%x)|Hitem:")
    if not c then return false end
    c = c:lower()
    return c == "ff0070dd" or c == "ffa335ee" or c == "ffff8000"
end
PL.GoodLink = goodLink

local learner = CreateFrame("Frame")
learner:RegisterEvent("ENCOUNTER_END")
learner:RegisterEvent("LOOT_OPENED")
learner:RegisterEvent("CHAT_MSG_LOOT")
learner:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
    if event == "ENCOUNTER_END" then
        if a5 == 1 and type(a2) == "string" then
            local zone, kind = GetInstanceInfo()
            if kind == "raid" then lastKill = { zone = zone, boss = a2, t = time() } end
        end
    elseif event == "LOOT_OPENED" then
        if not lastKill or not GetNumLootItems then return end
        -- only the boss's own body: trash nearby must not teach the table
        local t = UnitName("target")
        local isBoss = t and UnitIsDead and UnitIsDead("target") and (t == lastKill.boss or lastKill.boss:find(t, 1, true)
            or (UnitClassification and UnitClassification("target") == "worldboss"))
        if not isBoss then return end
        for slot = 1, GetNumLootItems() do
            local link = GetLootSlotLink(slot)
            if link and goodLink(link) then learnNow(link) end
        end
    elseif event == "CHAT_MSG_LOOT" then
        a1 = CC.Readable(a1)
        if not lastKill or type(a1) ~= "string" then return end
        -- loot handed out after a kill: epics only, so trash greens and blues stay out
        for link in a1:gmatch("|c%x+|Hitem:[^|]+|h[^|]*|h|r") do
            local c = (link:match("^|c(%x+)") or ""):lower()
            if c == "ffa335ee" or c == "ffff8000" then learnNow(link) end
        end
    end
end)

-- everything known about one item, for a table row
function PL.Interest(item)
    local i = id(item)
    return {
        prio = PL.Prio(i), tmb = PL.TMBWish(i), wish = PL.Wishers(i),
        sr = CC.Reserve and CC.Reserve.For(i) or {}, note = PL.Note(i), mine = PL.MyRank(i), override = PL.Override(i),
    }
end

------------------------------------------------------------------------
-- comms
------------------------------------------------------------------------
CC:On("COMM", function(kind, data, who, channel)
    if channel == "LOCAL" then return end
    if kind == "WL" and type(data.w) == "table" then
        if who == CC.Me() then return end   -- my own list comes back to me: it is already counted
        local list, have = {}, {}
        for k = 1, math.min(40, #data.w) do
            local x = tonumber(data.w[k])
            if x and not have[x] then have[x] = true; list[#list + 1] = x end
        end
        PL.seen[who] = list
        CC:Fire("WISH")
    elseif kind == "PL" and L.IsOfficer(who) and who ~= CC.Me() and type(data.prio) == "table" then
        local p = PL.Data()
        if (tonumber(data.t) or 0) < (p.t or 0) then return end
        p.prio, p.notes = {}, {}
        for k, v in pairs(data.prio) do
            local i = tonumber(k)
            if i and type(v) == "table" then
                local names = {}
                for _, n in ipairs(v) do if type(n) == "string" then names[#names + 1] = n end end
                p.prio[i] = names
            end
        end
        if type(data.notes) == "table" then for k, v in pairs(data.notes) do if tonumber(k) and type(v) == "string" then p.notes[tonumber(k)] = v:sub(1, 160) end end end
        if type(data.w) == "table" then
            p.tmbWish = {}
            for k, v in pairs(data.w) do
                if tonumber(k) and type(v) == "table" then
                    local list = {}
                    for _, e in ipairs(v) do if type(e) == "table" and type(e.n) == "string" then list[#list + 1] = { n = e.n, o = tonumber(e.o) or 99, os = e.os == true } end end
                    p.tmbWish[tonumber(k)] = list
                end
            end
        end
        p.t = tonumber(data.t) or time()
        CC.Print("Loot priorities updated by " .. who .. ".")
        CC:Fire("PLANS")
    elseif kind == "LT" and type(data.z) == "string" and type(data.b) == "string" and type(data.i) == "table" then
        local any = false
        for k = 1, math.min(#data.i, 30) do
            if PL.Learn(data.z:sub(1, 60), data.b:sub(1, 60), tonumber(data.i[k])) then any = true end
        end
        if any then CC:Fire("PLANS") end
    elseif kind == "WQ" then
        local ch = CC.GroupChannel()
        if #PL.MyWish() > 0 and ch then shareWish() end
    end
end)

-- seen loot teaches the tables; joining a raid shares my wishlist and asks for others'
-- session items the game hasn't loaded: ask for them, and redraw the session and popup when they come
CC:On("SESSION", function()
    local s = CC.session
    if not s then return end
    for _, it in ipairs(s.items) do
        local i = CC.ItemID(it.link)
        if i and not CC.ItemInfo(it.link) then PL.Request(i) end
    end
end)
CC:On("ITEMS", function() if CC.session then CC:Fire("UPDATE") end end)

CC:On("SESSION", function()
    local s = CC.session
    if not s or s.test then return end
    local zone = GetInstanceInfo and GetInstanceInfo() or nil
    local any = false
    for _, it in ipairs(s.items) do if PL.Learn(zone, it.boss, it.link) then any = true end end
    if any then CC:Fire("PLANS") end
end)
local inRaid = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:SetScript("OnEvent", function()
    local now = IsInRaid and IsInRaid() or false
    if now and not inRaid then
        C_Timer.After(7, function()
            local ch = CC.GroupChannel()
            if not ch then return end
            if #PL.MyWish() > 0 then shareWish() end
            CC.Send("WQ", {}, ch)
        end)
    end
    inRaid = now
end)
