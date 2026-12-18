local _, CC = ...
local L = CC.Ledger

-- Soft reserves: the raid leader opens a list, raiders reserve items (in the addon, or by whispering
-- "sr [item]"), and in a soft reserve session the reservers roll for their items.
local SR = {}
CC.Reserve = SR

function SR.Data()
    local d = CC.DB()
    d.reserve = d.reserve or { list = {}, max = 1 }
    d.reserve.list = d.reserve.list or {}
    return d.reserve
end
function SR.IsOwner() local r = SR.Data(); return r.id ~= nil and r.o == CC.Me() end
function SR.Active() return SR.Data().id ~= nil end
function SR.CanRun() return CC.CanLead() or L.CanEdit() end

-- names who reserved an item
function SR.For(item)
    local i = CC.Plans.ID(item)
    local out = {}
    for name, ids in pairs(SR.Data().list) do
        for _, x in ipairs(ids) do if x == i then out[#out + 1] = name; break end end
    end
    table.sort(out)
    return out
end
function SR.Mine() return SR.Data().list[CC.Me()] or {} end
function SR.Count()
    local players, items = 0, 0
    for _, ids in pairs(SR.Data().list) do players = players + 1; items = items + #ids end
    return players, items
end

------------------------------------------------------------------------
-- the owner: open, lock, import, broadcast
------------------------------------------------------------------------
local bcTimer
local function broadcast(to)
    local r = SR.Data()
    if not SR.IsOwner() then return end
    local msg = { id = r.id, o = r.o, max = r.max, lk = r.locked and true or false, z = r.zone, list = r.list }
    if to then CC.Send("RL", msg, "WHISPER", to); return end
    if bcTimer then return end
    bcTimer = true
    C_Timer.After(2, function()
        bcTimer = nil
        local ch = CC.GroupChannel()
        if ch and SR.IsOwner() then CC.Send("RL", { id = r.id, o = r.o, max = r.max, lk = r.locked and true or false, z = r.zone, list = r.list }, ch) end
    end)
end
SR.Broadcast = broadcast

function SR.Open(max, zone)
    if not SR.CanRun() then CC.Print("Only the raid leader, an assistant or an officer can open soft reserves."); return end
    local r = SR.Data()
    r.id = CC.Me() .. "-" .. time()
    r.o = CC.Me()
    r.max = math.max(1, math.min(5, tonumber(max) or 1))
    r.locked = nil
    r.zone = zone or (GetInstanceInfo and GetInstanceInfo()) or nil
    r.list = {}
    r.t = time()
    -- items picked when signing up for tonight's raid
    local night = CC.SignUps and CC.SignUps.TonightFor(r.zone)
    local pre = 0
    for name, ids in pairs(night and CC.SignUps.Reserves(night) or {}) do r.list[name] = ids; pre = pre + 1 end
    if pre > 0 then CC.Print(("%d reserve%s picked at sign-up added."):format(pre, pre == 1 and "" or "s")) end
    local ch = CC.GroupChannel()
    if ch then pcall(SendChatMessage, ("Soft reserves are open: %d per player. Reserve in Zugnomics, or whisper me \"sr [item]\"."):format(r.max), ch) end
    broadcast()
    CC:Fire("RESERVE")
end
function SR.SetLocked(on)
    if not SR.IsOwner() then return end
    SR.Data().locked = on and true or nil
    broadcast()
    CC:Fire("RESERVE")
end
function SR.SetMax(n)
    if not SR.IsOwner() then return end
    SR.Data().max = math.max(1, math.min(5, tonumber(n) or 1))
    broadcast(); CC:Fire("RESERVE")
end
function SR.Close()
    local r = SR.Data()
    r.id, r.o, r.locked, r.list = nil, nil, nil, {}
    CC:Fire("RESERVE")
end
-- the owner changes someone's list (whisper, import, or by hand)
function SR.Set(name, ids)
    if not SR.IsOwner() then return end
    name = CC.Plans.Name(name)
    if not name then return end
    local r = SR.Data()
    r.list[name] = (#ids > 0) and ids or nil
    broadcast(); CC:Fire("RESERVE")
end
function SR.Remove(name, item)
    local r = SR.Data()
    local ids = r.list[name]
    if not ids then return end
    local i = CC.Plans.ID(item)
    local out = {}
    for _, x in ipairs(ids) do if x ~= i then out[#out + 1] = x end end
    if SR.IsOwner() then SR.Set(name, out)
    elseif name == CC.Me() then SR.Send(out) end
end

-- softres.it CSV: Item, ItemId, From, Name, Class, Spec, Note, Plus, Date
function SR.ImportCSV(text)
    if not SR.IsOwner() then SR.Open(SR.Data().max or 1) end
    if not SR.IsOwner() then return nil end
    local recs, cols = CC.Plans.Records(text)
    local idCol = cols.itemid and "itemid" or (cols.item_id and "item_id") or (cols.id and "id")
    local nameCol = cols.name and "name" or (cols.attendee and "attendee") or (cols.character and "character")
    if not (idCol and nameCol) then return nil, "Need ItemId and Name columns (the softres.it CSV export)." end
    local r = SR.Data()
    local n, people = 0, {}
    for _, rec in ipairs(recs) do
        local i, who = tonumber(rec[idCol]), CC.Plans.Name(rec[nameCol])
        if i and who then
            r.list[who] = r.list[who] or {}
            local has = false
            for _, x in ipairs(r.list[who]) do if x == i then has = true end end
            if not has then table.insert(r.list[who], i); n = n + 1 end
            people[who] = true
        end
    end
    local p = 0
    for _ in pairs(people) do p = p + 1 end
    broadcast(); CC:Fire("RESERVE")
    return n, p
end

function SR.Export()
    local out = { "Name,ItemId" }
    local names = {}
    for n in pairs(SR.Data().list) do names[#names + 1] = n end
    table.sort(names)
    for _, n in ipairs(names) do for _, i in ipairs(SR.Data().list[n]) do out[#out + 1] = n .. "," .. i end end
    return table.concat(out, "\n")
end

------------------------------------------------------------------------
-- raiders: reserve items
------------------------------------------------------------------------
function SR.Send(ids)
    local r = SR.Data()
    if not r.id then CC.Print("No soft reserves are open."); return false end
    if r.locked then CC.Print("Soft reserves are locked."); return false end
    if #ids > (r.max or 1) then CC.Print(("You can reserve %d item%s."):format(r.max or 1, (r.max or 1) == 1 and "" or "s")); return false end
    r.list[CC.Me()] = #ids > 0 and ids or nil
    local ch = CC.GroupChannel()
    if ch then CC.Send("RV", { id = r.id, it = ids }, ch)
    elseif r.o and r.o ~= CC.Me() then CC.Send("RV", { id = r.id, it = ids }, "WHISPER", r.o) end
    if SR.IsOwner() then broadcast() end
    CC:Fire("RESERVE")
    return true
end
function SR.Reserve(item)
    local i = CC.Plans.ID(item)
    if not i then return false end
    local mine = {}
    for _, x in ipairs(SR.Mine()) do if x == i then return true end mine[#mine + 1] = x end
    local max = SR.Data().max or 1
    if #mine >= max then
        if max == 1 then mine = {} else CC.Print(("You have reserved %d of %d already. Remove one first."):format(#mine, max)); return false end
    end
    mine[#mine + 1] = i
    return SR.Send(mine)
end
function SR.Toggle(item)
    local i = CC.Plans.ID(item)
    for _, x in ipairs(SR.Mine()) do if x == i then SR.Remove(CC.Me(), i); return end end
    SR.Reserve(i)
end

------------------------------------------------------------------------
-- rolls: /roll results from the chat, matched to the item the player rolled for
------------------------------------------------------------------------
local ROLL_PAT
do
    local g = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    g = g:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    g = g:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    ROLL_PAT = "^" .. g .. "$"
end
SR.ROLL_PAT = ROLL_PAT
local waiting = {}   -- [name] = { {roll, hi, t}, ... } rolls not matched to an item yet

local function place()
    local s = CC.session
    if not (s and s.sys == "sr") then return false end
    local changed = false
    for name, list in pairs(waiting) do
        local keep = {}
        for _, w in ipairs(list) do
            local done = false
            if GetTime() - w.t < 20 then
                local want = w.hi == 100 and "ROLL" or (w.hi == 99 and "OSROLL") or nil
                for _, it in ipairs(s.items) do
                    local c = it.cands[name]
                    if want and c and c.r == want and not c.roll and not it.awarded then
                        c.roll = w.roll; c.rollT = time(); done = true; changed = true
                        if CC.SRPlus and want == "ROLL" then CC.SRPlus.Announce(name, w.roll, it) end
                        break
                    end
                end
                if not done then keep[#keep + 1] = w end
            end
        end
        waiting[name] = #keep > 0 and keep or nil
    end
    return changed
end
SR.Place = place

function SR.OnRoll(name, roll, lo, hi)
    name = CC.Short(name)
    if not (name and roll) or lo ~= 1 or (hi ~= 100 and hi ~= 99) then return end
    waiting[name] = waiting[name] or {}
    table.insert(waiting[name], { roll = roll, hi = hi, t = GetTime() })
    if place() then CC:Fire("UPDATE") end
end

-- the popup's roll buttons
function SR.Roll(i, key)
    local s = CC.session
    local it = s and s.items[i]
    if not it or it.awarded then return end
    local c = it.cands[CC.Me()]
    local a = CC:MyAnswer(i)
    if (c and c.roll) or (a and a.rolled) then CC.Print("You already rolled for " .. CC.ItemName(it.link) .. "."); return end
    CC:Answer(i, key)
    a = CC:MyAnswer(i)
    if a then a.rolled = true end
    if s.test then
        C_Timer.After(0.3, function() SR.OnRoll(CC.Me(), math.random(1, key == "ROLL" and 100 or 99), 1, key == "ROLL" and 100 or 99) end)
    elseif RandomRoll then
        RandomRoll(1, key == "ROLL" and 100 or 99)
    end
end

CC:On("UPDATE", function() if next(waiting) and place() then CC:Fire("UPDATE") end end)

------------------------------------------------------------------------
-- proxy bids: in an open DKP auction, raise my bid by one step whenever I'm outbid, up to a max
------------------------------------------------------------------------
CC.proxy = {}
function SR.SetProxy(i, max)
    local s = CC.session
    if not s then return end
    CC.proxy[s.id] = CC.proxy[s.id] or {}
    CC.proxy[s.id][i] = tonumber(max)
    SR.RunProxy()
    CC:Fire("MINE", i)
end
function SR.Proxy(i)
    local s = CC.session
    return s and CC.proxy[s.id] and CC.proxy[s.id][i]
end
local proxyBusy = {}
function SR.RunProxy()
    local s = CC.session
    if not (s and s.sys == "dkp" and s.rules and s.rules.style == "open" and not s.closed) then return end
    local mine = CC.proxy[s.id]
    if not mine then return end
    local P = CC.Points
    local step = s.rules.step or 5
    for i, max in pairs(mine) do
        local it = s.items[i]
        if it and not it.awarded and GetTime() < (it.deadline or 0) and not proxyBusy[i] then
            local top = 0
            for name, c in pairs(it.cands) do
                if name ~= CC.Me() and c.r == "BID" and c.bid and P.CheckBid(name, c.bid, s, it) then top = math.max(top, c.bid) end
            end
            local a = CC:MyAnswer(i)
            local my = (a and a.r == "BID" and a.bid) or 0
            local min = P.MinBid(s, it)
            if my == 0 or top >= my then
                local want = top > 0 and (math.floor(top / step) + 1) * step or min
                want = math.max(want, min)
                if want <= max and want ~= my and P.CheckBid(CC.Me(), want, s, it) then
                    proxyBusy[i] = true
                    CC:Bid(i, want)
                    C_Timer.After(0.6, function() proxyBusy[i] = nil end)
                end
            end
        end
    end
end
CC:On("UPDATE", function() SR.RunProxy() end)

------------------------------------------------------------------------
-- comms and chat
------------------------------------------------------------------------
CC:On("COMM", function(kind, d, who, channel)
    if channel == "LOCAL" then return end
    local r = SR.Data()
    if kind == "RL" then
        if type(d.id) ~= "string" or not CC.SameName(d.o, who) or not (CC.CanLead(who) or L.IsOfficer(who)) then return end
        r.id, r.o, r.max, r.locked, r.zone = d.id, d.o, math.max(1, math.min(5, tonumber(d.max) or 1)), d.lk == true or nil, type(d.z) == "string" and d.z or nil
        r.list = {}
        if type(d.list) == "table" then
            for name, ids in pairs(d.list) do
                if type(name) == "string" and type(ids) == "table" then
                    local out = {}
                    for k = 1, math.min(#ids, 5) do if tonumber(ids[k]) then out[#out + 1] = tonumber(ids[k]) end end
                    if #out > 0 then r.list[name] = out end
                end
            end
        end
        CC:Fire("RESERVE")
    elseif kind == "RV" then
        if d.id ~= r.id or r.locked or type(d.it) ~= "table" then return end
        local out = {}
        for k = 1, math.min(#d.it, r.max or 1) do if tonumber(d.it[k]) then out[#out + 1] = tonumber(d.it[k]) end end
        r.list[who] = #out > 0 and out or nil
        if SR.IsOwner() then broadcast() end
        CC:Fire("RESERVE")
    elseif kind == "RQ" then
        if SR.IsOwner() then broadcast(who) end
    end
end)

local function reply(to, text) pcall(SendChatMessage, "[Zugnomics] " .. text, "WHISPER", nil, to) end
local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("CHAT_MSG_WHISPER")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
local inGroup = false
ev:SetScript("OnEvent", function(_, event, msg, sender)
    -- chat can arrive as secret values (in combat, when you die): addons can't read those
    msg, sender = CC.Readable(msg), CC.Readable(sender)
    if event ~= "GROUP_ROSTER_UPDATE" and not msg then return end
    if event == "CHAT_MSG_SYSTEM" then
        local name, roll, lo, hi = (msg or ""):match(ROLL_PAT)
        if name then SR.OnRoll(name, tonumber(roll), tonumber(lo), tonumber(hi)) end
    elseif event == "CHAT_MSG_WHISPER" then
        local text = CC.Trim(msg or "")
        local cmd, rest = text:match("^[Ss][Rr]%f[%A](.*)$"), nil
        if not cmd or not SR.IsOwner() then return end
        rest = CC.Trim(cmd)
        local who = CC.Short(sender)
        local r = SR.Data()
        if rest == "" then
            local mine = r.list[who] or {}
            local names = {}
            for _, i in ipairs(mine) do names[#names + 1] = CC.Plans.Link(i) end
            reply(who, #names > 0 and ("Your reserves: " .. table.concat(names, ", ")) or ("No reserves yet. Whisper \"sr [item]\" (up to " .. r.max .. ")."))
            return
        end
        if r.locked then reply(who, "Soft reserves are locked."); return end
        if rest:lower() == "clear" then SR.Set(who, {}); reply(who, "Your reserves are cleared."); return end
        local ids = {}
        for link in rest:gmatch("|Hitem:(%d+)") do ids[#ids + 1] = tonumber(link) end
        if #ids == 0 and tonumber(rest) then ids[1] = tonumber(rest) end
        if #ids == 0 then reply(who, "Link the item: sr [item]. \"sr clear\" removes yours."); return end
        local list = {}
        for _, x in ipairs(r.list[who] or {}) do list[#list + 1] = x end
        for _, i in ipairs(ids) do
            local has = false
            for _, x in ipairs(list) do if x == i then has = true end end
            if not has then
                if #list >= r.max then table.remove(list, 1) end
                list[#list + 1] = i
            end
        end
        SR.Set(who, list)
        local names = {}
        for _, i in ipairs(list) do names[#names + 1] = CC.Plans.Link(i) end
        reply(who, ("Reserved (%d/%d): %s"):format(#list, r.max, table.concat(names, ", ")))
    elseif event == "GROUP_ROSTER_UPDATE" then
        local now = CC.GroupChannel() ~= nil
        if now and not inGroup then C_Timer.After(8, function() if CC.GroupChannel() and not SR.IsOwner() then CC.Send("RQ", {}, CC.GroupChannel()) end end) end
        inGroup = now
    end
end)

------------------------------------------------------------------------
-- anti-snipe: in an open DKP auction, a new top bid in the last seconds puts time back on the clock
-- (the owner decides and tells everyone). At most 60 extra seconds per item.
------------------------------------------------------------------------
local MAX_EXTRA = 60
local function topBid(s, it)
    local best, who = 0, nil
    for name, c in pairs(it.cands) do
        if c.r == "BID" and c.bid and c.bid > best and CC.Points.CheckBid(name, c.bid, s, it) then best, who = c.bid, name end
    end
    return best, who
end
SR.TopBid = topBid
CC:On("UPDATE", function()
    local s = CC.session
    if not (s and s.owner == CC.Me() and not s.closed and s.sys == "dkp" and s.rules and s.rules.style == "open") then return end
    local window = tonumber(s.rules.sn) or 10
    if window <= 0 then return end
    for i, it in ipairs(s.items) do
        if not it.awarded then
            local best, who = topBid(s, it)
            local key = who and (who .. ":" .. best) or nil
            if key and key ~= it.topKey then
                it.topKey = key
                local left = (it.deadline or 0) - GetTime()
                if left > 0 and left < window and (it.extra or 0) < MAX_EXTRA then
                    it.extra = (it.extra or 0) + (window - left)
                    it.deadline = GetTime() + window
                    if not s.test then CC.SendGroup("AX", { id = s.id, i = i, left = window }) end
                    CC:Fire("SNIPE", i)
                end
            end
        end
    end
end)
CC:On("COMM", function(kind, d, who)
    if kind ~= "AX" then return end
    local s = CC.session
    if not (s and d.id == s.id and CC.SameName(who, s.owner) and who ~= CC.Me()) then return end
    local it = s.items[tonumber(d.i) or 0]
    local left = tonumber(d.left)
    if it and left and left > 0 and left <= 30 then
        it.deadline = GetTime() + left
        CC.Print(("Last-second bid on %s: %d more seconds."):format(it.link, left))
        CC:Fire("UPDATE")
    end
end)
