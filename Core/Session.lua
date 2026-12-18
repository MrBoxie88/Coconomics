local _, CC = ...

--[[ A session is one batch of loot, usually one boss. Any number of items can be
in it at once: raiders answer each one in the same popup, the council votes on
them in any order, the owner awards them one by one.

  session = {
    id, owner, started, timeout, anonymous, test,
    responses = { {key, label, short, color}, ... },
    council   = { "Name", ... },        councilSet = { [lower name] = true },
    items     = { [i] = item },
    closed,
  }
  item = {
    link, boss, deadline (GetTime), awarded, awardResp,
    cands = { [name] = { r, n, e = {links}, d, b, l, c = class, rk, p } },
    votes = { [voter] = candidate },
  }

Messages:  SS start/full state   IA items added   RS a raider's answers + gear
           VT vote   AW award   SE end   SQ "what's running?"   HQ/HD history sync ]]

CC.session = nil
CC.mine = {}      -- [sessionId] = { [i] = { r, n } }  my own answers
CC.pending = nil  -- loot seen in the master looter's loot window, not started yet
CC.toTrade = {}   -- awards that still have to be traded by hand

local DISENCHANT = "Disenchant"
CC.DISENCHANT = DISENCHANT

------------------------------------------------------------------------
-- council
------------------------------------------------------------------------
local function lower(n) return n and n:lower() or "" end

function CC.BuildCouncil()
    local d = CC.DB()
    local set, list = {}, {}
    local function add(n)
        n = CC.Short(n)
        if n and n ~= "" and not set[lower(n)] then set[lower(n)] = true; list[#list + 1] = n end
    end
    add(CC.Me())
    add(CC.MasterLooter())
    for n in (d.council.names or ""):gmatch("[^,;%s]+") do add(n) end
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        local ri = n and CC.GuildRank(n)
        if ri and ri <= (d.council.maxRank or 1) then add(n) end
        if UnitIsGroupLeader and UnitIsGroupLeader(u) then add(n) end
    end
    table.sort(list)
    return list
end

function CC.IsCouncil(name, s)
    s = s or CC.session
    if not (s and s.councilSet and name) then return false end
    local set = s.councilSet
    if set[lower(name)] then return true end
    -- the council list can have a name with or without its surname
    if CC.HasSurname(name) then return set[lower(CC.FirstName(name))] == true end
    local want = lower(name)
    for n in pairs(set) do if lower(CC.FirstName(n)) == want then return true end end
    return false
end
function CC.AmCouncil() return CC.IsCouncil(CC.Me()) end
function CC.AmOwner() return CC.session ~= nil and CC.session.owner == CC.Me() end

------------------------------------------------------------------------
-- votes
------------------------------------------------------------------------
function CC.Voters(item, cand)
    local out = {}
    for voter, c in pairs(item.votes or {}) do if c == cand then out[#out + 1] = voter end end
    table.sort(out)
    return out
end
function CC.VoteCount(item, cand) return #CC.Voters(item, cand) end
function CC.MyVote(item) return item.votes and item.votes[CC.Me()] end

------------------------------------------------------------------------
-- quality of a link, even before the game has the item cached
------------------------------------------------------------------------
local COLOR_Q = { ff9d9d9d = 0, ffffffff = 1, ff1eff00 = 2, ff0070dd = 3, ffa335ee = 4, ffff8000 = 5, ffe6cc80 = 6 }
function CC.LinkQuality(link)
    local q = select(2, CC.ItemInfo(link))
    if q then return q end
    local hex = link and link:match("|c(%x%x%x%x%x%x%x%x)")
    return hex and COLOR_Q[hex:lower()] or 0
end

------------------------------------------------------------------------
-- wire format: what goes in an SS message
------------------------------------------------------------------------
local function wireItems(s, from)
    local out = {}
    for i = from or 1, #s.items do
        local it = s.items[i]
        out[#out + 1] = { i = i, l = it.link, b = it.boss, w = it.awarded, r = it.awardResp, g = it.gp, m = it.min, sr = it.sr, pr = it.prio, tw = it.tw }
    end
    return out
end
local function wireResponses(list)
    local out = {}
    for _, r in ipairs(list) do
        out[#out + 1] = { k = r.key, x = r.label, s = r.short, c = { r.color[1], r.color[2], r.color[3] } }
    end
    return out
end
local function readResponses(list)
    if type(list) ~= "table" or #list == 0 then return CC.DEFAULT_RESPONSES end
    local out = {}
    for i = 1, math.min(#list, 10) do
        local r = list[i]
        if type(r) == "table" and type(r.k) == "string" then
            local c = type(r.c) == "table" and r.c or {}
            out[#out + 1] = { key = r.k, label = tostring(r.x or r.k), short = tostring(r.s or r.x or r.k),
                color = { tonumber(c[1]) or 0.7, tonumber(c[2]) or 0.7, tonumber(c[3]) or 0.7 } }
        end
    end
    return #out > 0 and out or CC.DEFAULT_RESPONSES
end

local function fullState(s)
    return {
        id = s.id, o = s.owner, t = s.timeout, a = s.anonymous and true or false, test = s.test,
        c = s.council, rs = wireResponses(s.responses), it = wireItems(s),
        sys = s.sys, ru = s.rules, fake = s.fake, v = CC.VERSION,
    }
end

-- the systems a session can run, and which need an officer to charge points
local SYSTEMS = { council = true, dkp = true, epgp = true, hybrid = true, sr = true }
local function chargesPoints(sys, rules)
    if sys == "dkp" or sys == "epgp" then return true end
    return sys == "hybrid" and rules and rules.hc
end
CC.ChargesPoints = chargesPoints

-- rules from the wire, with sane limits
local function readRules(r)
    r = type(r) == "table" and r or {}
    local function num(v, lo, hi, def) v = tonumber(v); if not v then return def end return math.max(lo, math.min(hi, v)) end
    local style = (r.style == "open" or r.style == "sealed" or r.style == "second") and r.style or "second"
    return { style = style, min = num(r.min, 0, 100000, 10), step = num(r.step, 1, 10000, 5), max = num(r.max, 1, 100, 100),
        zs = r.zs == true, scale = num(r.scale, 0.1, 10000, 20), os = num(r.os, 0, 100, 25), base = num(r.base, 0, 100000, 100),
        minEP = num(r.minEP, 0, 1000000, 0), hp = (r.hp == "dkp") and "dkp" or "epgp", hc = r.hc == true, sn = num(r.sn, 0, 30, 10) }
end

------------------------------------------------------------------------
-- my answers: sent as one message with everything, a moment after the last click
------------------------------------------------------------------------
local sendTimer
local function sendMine(now)
    local s = CC.session
    if not s then return end
    if sendTimer and not now then return end
    local function go()
        sendTimer = nil
        s = CC.session
        if not s or s.closed then return end
        local mine = CC.mine[s.id] or {}
        local a, g = {}, nil
        -- gear only goes out when the item list changed, answers every time
        local withGear = s.gearSent ~= #s.items
        if withGear then g = {} end
        for i, it in ipairs(s.items) do
            if mine[i] then a[i] = { r = mine[i].r, n = mine[i].n, bid = mine[i].bid } end
            if withGear then
                g[i] = CC.MyGearFor(it.link)
                g[i].w = CC.Plans.MyRank(it.link)
            end
        end
        s.gearSent = #s.items
        local _, class = UnitClass("player")
        local _, rankName = CC.GuildRank(CC.Me())
        local msg = { id = s.id, a = a, g = g, c = class, rk = rankName, p = CC.MyBiSProgress(), v = CC.VERSION }
        if s.test then
            CC:Fire("COMM", "RS", msg, CC.Me(), "LOCAL")
        elseif s.sys == "dkp" and s.rules and s.rules.style ~= "open" then
            -- sealed bids go to the session owner only
            CC.Send("RS", msg, "WHISPER", s.owner)
        else
            CC.SendGroup("RS", msg)
        end
    end
    if now then go() else sendTimer = true; C_Timer.After(0.5, go) end
end

function CC:Answer(i, r, note)
    local s = CC.session
    if not s or not s.items[i] or s.items[i].awarded then return end
    CC.mine[s.id] = CC.mine[s.id] or {}
    local cur = CC.mine[s.id][i] or {}
    cur.r = r or cur.r
    if r and r ~= "BID" then cur.bid = nil end
    if note ~= nil then cur.n = note ~= "" and note or nil end
    CC.mine[s.id][i] = cur
    CC:Fire("MINE", i)
    sendMine()
end
-- a DKP bid; ok, why
function CC:Bid(i, amount)
    local s = CC.session
    if not s or not s.items[i] or s.items[i].awarded then return false end
    amount = tonumber(amount)
    local ok, why = CC.Points.CheckBid(CC.Me(), amount, s, s.items[i])
    if not ok then return false, why end
    CC.mine[s.id] = CC.mine[s.id] or {}
    local cur = CC.mine[s.id][i] or {}
    cur.r, cur.bid = "BID", amount
    CC.mine[s.id][i] = cur
    CC:Fire("MINE", i)
    sendMine()
    return true
end

function CC:MyAnswer(i)
    local s = CC.session
    return s and CC.mine[s.id] and CC.mine[s.id][i]
end

-- gear for new items is sent as soon as the game knows the items
local function sendGearWhenReady(s)
    local left = #s.items
    if left == 0 then return end
    local done = false
    for _, it in ipairs(s.items) do
        CC.WhenLoaded(it.link, function()
            left = left - 1
            if left <= 0 and not done then done = true; sendMine() end
        end)
    end
end

------------------------------------------------------------------------
-- owner: start, add, award, end
------------------------------------------------------------------------
-- what the owner knows about an item: price, reserves, priority lists
local function decorate(it, rules)
    local PL = CC.Plans
    it.gp = CC.Points.GPCost(it.link, rules and rules.scale)
    local o = PL.Override(it.link)
    it.min = o and o.min or nil
    local sr = CC.Reserve.For(it.link)
    it.sr = #sr > 0 and sr or nil
    local pr = PL.Prio(it.link)
    if #pr > 0 then
        it.prio = {}
        for k = 1, math.min(10, #pr) do it.prio[k] = pr[k] end
    else
        it.prio = nil
    end
    local tw = PL.TMBWish(it.link)
    if #tw > 0 then
        it.tw = {}
        for k = 1, math.min(10, #tw) do it.tw[k] = tw[k].n end
    else
        it.tw = nil
    end
    return it
end
CC.DecorateItem = decorate

local function newItems(links, boss)
    local out = {}
    for _, l in ipairs(links) do
        if type(l) == "string" and l:find("|Hitem:") then out[#out + 1] = { link = l, boss = boss } end
    end
    return out
end

function CC:StartSession(links, boss)
    if not CC.CanLead() then
        CC.Print("Only the raid leader, an assistant or the master looter can start a loot council.")
        return
    end
    local items = newItems(links, boss)
    if #items == 0 then CC.Print("No items to council."); return end
    local s = CC.session
    -- a test session still open (from /zug test) is only on this screen: in a group, a real
    -- session takes its place, or nobody else would ever see the items
    if s and not s.closed and s.test and IsInGroup and IsInGroup() then
        CC.session = nil; s = nil
        CC:Fire("SESSION", true)
        CC.Print("Closed the test session so the group gets this one.")
    end
    if s and not s.closed and s.owner == CC.Me() then return CC:AddItems(links, boss) end
    local d = CC.DB()
    local sys = SYSTEMS[d.system] and d.system or "council"
    local rules = CC.Points.Snapshot()
    if chargesPoints(sys, rules) and not CC.Ledger.CanEdit() then
        CC.Print("This loot system charges points, and only officers can write to the ledger. Ask an officer to run the session, or switch to Loot council in Settings.")
        return
    end
    for _, it in ipairs(items) do decorate(it, rules) end
    s = {
        id = CC.Me() .. "-" .. time() .. "-" .. math.random(1000, 9999), owner = CC.Me(), timeout = d.timeout, anonymous = d.anonymous,
        council = CC.BuildCouncil(), responses = CC.Points.ResponsesFor(sys), items = items,
        sys = sys, rules = rules,
    }
    CC.pending = nil
    CC.SendGroup("SS", fullState(s))
end

function CC:AddItems(links, boss)
    local s = CC.session
    if not s or s.closed or (s.test and IsInGroup and IsInGroup()) then return CC:StartSession(links, boss) end
    if s.owner ~= CC.Me() then CC.Print("Only " .. s.owner .. " can add items to this session."); return end
    local from = #s.items + 1
    local items = newItems(links, boss)
    if #items == 0 then return end
    local out = {}
    for k, it in ipairs(items) do
        decorate(it, s.rules)
        out[#out + 1] = { i = from + k - 1, l = it.link, b = it.boss, g = it.gp, m = it.min, sr = it.sr, pr = it.prio, tw = it.tw }
    end
    CC.pending = nil
    if s.test then CC:Fire("COMM", "IA", { id = s.id, it = out }, CC.Me(), "LOCAL")
    else CC.SendGroup("IA", { id = s.id, it = out }) end
end

function CC:Reannounce()
    local s = CC.session
    if not (s and s.owner == CC.Me() and not s.closed) then return end
    if s.test then return end
    CC.SendGroup("SS", fullState(s))
end

function CC:EndSession()
    local s = CC.session
    if not (s and s.owner == CC.Me()) then return end
    if s.test then CC:Fire("COMM", "SE", { id = s.id }, CC.Me(), "LOCAL")
    else CC.SendGroup("SE", { id = s.id }) end
end

function CC:Vote(i, cand)
    local s = CC.session
    if not (s and CC.AmCouncil() and s.items[i] and not s.items[i].awarded) then return end
    local it = s.items[i]
    local now = (CC.MyVote(it) == cand) and "" or cand
    local msg = { id = s.id, i = i, c = now }
    if s.test then CC:Fire("COMM", "VT", msg, CC.Me(), "LOCAL") else CC.SendGroup("VT", msg) end
end

-- the item goes straight to the winner when the loot window is open and we are master looter
local function giveMasterLoot(link, name)
    if not (GetNumLootItems and GetLootSlotLink and GetMasterLootCandidate and GiveMasterLoot) then return false end
    for slot = 1, GetNumLootItems() do
        if CC.SameItem(GetLootSlotLink(slot), link) then
            for ci = 1, 40 do
                local cand = CC.Short(GetMasterLootCandidate(slot, ci))
                if cand and cand == name then
                    local ok = pcall(GiveMasterLoot, slot, ci)
                    return ok
                end
            end
        end
    end
    return false
end

-- what the winner pays: currency, amount (nil = nothing to charge)
function CC.AwardCost(i, winner, price)
    local s = CC.session
    local it = s and s.items[i]
    if not it or winner == DISENCHANT then return nil end
    local P = CC.Points
    if s.sys == "dkp" then return "dkp", price or P.DKPPrice(it, s, winner) end
    if s.sys == "epgp" then return "gp", price or P.GPCharge(it, s, winner) end
    if s.sys == "hybrid" then
        local cur, amt = P.HybridCharge(it, s, winner)
        if cur then return cur, price or amt end
    end
    return nil
end

function CC:Award(i, winner, price)
    local s = CC.session
    if not (s and s.owner == CC.Me()) then return end
    local it = s.items[i]
    if not it or it.awarded or not winner then return end
    local c = it.cands[winner]
    local resp = winner == DISENCHANT and "DE" or (c and c.r) or "WAIT"
    local cur, cost = CC.AwardCost(i, winner, price)
    if cur and cost == nil then
        -- Council + DKP: the owner names the price
        CC.W.Prompt("Price for " .. winner, "How much DKP does " .. winner .. " pay for " .. CC.ItemName(it.link) .. "?",
            tostring(s.rules and s.rules.min or 10), "Award", function(v)
                local n = tonumber(v)
                if n and n >= 0 then CC:Award(i, winner, n) end
            end)
        return
    end
    local msg = { id = s.id, i = i, w = winner, r = resp, cl = c and c.c, v = CC.VoteCount(it, winner), of = #s.council, n = c and c.n,
        cu = cur, p = cost, ro = c and c.roll, bo = (c and c.roll and CC.SRPlus) and CC.SRPlus.Bonus(winner, it.link) or nil }
    -- the ledger: the winner pays, and with zero-sum DKP the rest of the raid gets it.
    -- The entry ids go to the loot history, so the award can be undone or given to someone else.
    if cur and cost and cost > 0 and not s.test then
        local L = CC.Ledger
        local boss = it.boss
        local le = {}
        if cur == "dkp" then
            le[#le + 1] = L.Award("dkp", { winner }, -cost, "Item", { k = "item", l = it.link, b = boss })
            if s.rules and s.rules.zs then
                local others = {}
                for _, n in ipairs(L.RaidNames()) do if n ~= winner then others[#others + 1] = n end end
                if #others > 0 then
                    le[#le + 1] = L.Award("dkp", others, math.floor(cost / #others * 100) / 100, "Zero-sum share", { b = boss })
                end
            end
        else
            le[#le + 1] = L.Award("gp", { winner }, cost, "Item", { k = "item", l = it.link, b = boss })
        end
        msg.le = le
    end
    if s.test then
        CC:Fire("COMM", "AW", msg, CC.Me(), "LOCAL")
        return
    end
    CC.SendGroup("AW", msg)
    local given = winner ~= DISENCHANT and giveMasterLoot(it.link, winner)
    if CC.DB().announce then
        local ch = CC.GroupChannel()
        if ch then
            local label = winner == DISENCHANT and "disenchanted" or ("to " .. winner .. " (" .. (CC.ResponseInfo(resp, s)) .. ")"
                .. (cur and cost and cost > 0 and (" for " .. cost .. " " .. (cur == "dkp" and "DKP" or "GP")) or ""))
            pcall(SendChatMessage, it.link .. " " .. label, ch)
        end
    end
    if not given and winner ~= DISENCHANT and winner ~= CC.Me() then
        CC.toTrade[#CC.toTrade + 1] = { link = it.link, who = winner, t = time() }
        CC.Print(("Trade %s to %s."):format(it.link, winner))
        CC:Fire("TRADE")
    end
end

------------------------------------------------------------------------
-- a solo test: your own equipped items, a few made-up raiders
------------------------------------------------------------------------
local FAKES = {
    { "Thorgrim", "WARRIOR" }, { "Brakka", "WARRIOR" }, { "Velaine", "PALADIN" }, { "Shivv", "ROGUE" },
    { "Mournhal", "HUNTER" }, { "Seraphine", "PRIEST" }, { "Ombrae", "WARLOCK" }, { "Ithryn", "MAGE" }, { "Fennick", "DRUID" },
}
function CC:StartTest()
    local links = {}
    for _, slot in ipairs({ 1, 2, 16, 13, 5 }) do
        local l = GetInventoryItemLink("player", slot)
        if l then links[#links + 1] = l end
    end
    if #links == 0 then CC.Print("Wear some gear first - the test uses your equipped items."); return end
    local council = { CC.Me(), "Seraphine", "Ombrae" }
    local sys = SYSTEMS[CC.DB().system] and CC.DB().system or "council"
    local rules = CC.Points.Snapshot()
    local fake = { [CC.Me()] = { dkp = 320, ep = 2400, gp = 1150 } }
    for k, f in ipairs(FAKES) do fake[f[1]] = { dkp = 60 + ((k * 97) % 400), ep = 900 + ((k * 431) % 2400), gp = 400 + ((k * 277) % 1500) } end
    local s = {
        id = "test-" .. time() .. "-" .. math.random(1000, 9999), o = CC.Me(), t = CC.DB().timeout, a = CC.DB().anonymous, test = true,
        c = council, rs = wireResponses(CC.Points.ResponsesFor(sys)), it = {}, sys = sys, ru = rules, fake = fake,
    }
    for i, l in ipairs(links) do
        local it = decorate({ link = l }, rules)
        if sys == "sr" and i == 1 and not it.sr then it.sr = { "Shivv", "Ithryn" } end
        s.it[i] = { i = i, l = l, b = "Test", g = it.gp, m = it.min, sr = it.sr, pr = it.prio, tw = it.tw }
    end
    CC:Fire("COMM", "SS", s, CC.Me(), "LOCAL")
    -- made-up raiders answer over the next few seconds
    local keys = { "BIS", "MAJOR", "MINOR", "OFF", "XMOG", "GREED", "PASS" }
    local notes = { "", "", "Still on my quest item", "For the off-set", "", "Need it for the 2-set", "" }
    for n, f in ipairs(FAKES) do
        C_Timer.After(0.4 + n * 0.35, function()
            local cur = CC.session
            if not (cur and cur.id == s.id) then return end
            local a, g = {}, {}
            for i, it in ipairs(cur.items) do
                local pick = math.random(1, #keys)
                a[i] = { r = keys[pick], n = notes[pick] ~= "" and notes[pick] or nil }
                if cur.sys == "dkp" then
                    if pick <= 4 then
                        local bal = fake[f[1]].dkp
                        local bid = math.max(rules.min, math.floor(bal * math.random(10, 60) / 100 / 5) * 5)
                        a[i] = { r = "BID", bid = bid }
                    else
                        a[i] = { r = "PASS" }
                    end
                elseif cur.sys == "epgp" then
                    local ek = ({ "NEED", "NEED", "OFF", "GREED", "PASS", "NEED", "PASS" })[pick]
                    a[i] = { r = ek }
                elseif cur.sys == "sr" then
                    local reserved = it.sr and #it.sr > 0
                    local mine = false
                    for _, n in ipairs(it.sr or {}) do if n == f[1] then mine = true end end
                    local key = (reserved and not mine) and "PASS" or (pick <= 3 and "ROLL" or (pick <= 5 and "OSROLL" or "PASS"))
                    a[i] = { r = key }
                    if key ~= "PASS" then
                        local hi = key == "ROLL" and 100 or 99
                        C_Timer.After(0.6, function() CC.Reserve.OnRoll(f[1], math.random(1, hi), 1, hi) end)
                    end
                end
                local mine = CC.MyGearFor(it.link)
                g[i] = { e = mine.e, d = math.random(-6, 22), b = pick == 1, l = mine.l }
            end
            CC:Fire("COMM", "RS", { id = s.id, a = a, g = g, c = f[2], rk = "Raider", p = math.random(20, 90) }, f[1], "LOCAL")
            if n % 3 == 0 then
                local voter = council[(n / 3) % 2 == 0 and 2 or 3]
                CC:Fire("COMM", "VT", { id = s.id, i = 1, c = f[1] }, voter, "LOCAL")
            end
        end)
    end
end

------------------------------------------------------------------------
-- history
------------------------------------------------------------------------
local function addHistory(s, it, i, msg)
    if s.test then return end
    local h = CC.DB().history
    local key = s.id .. ":" .. i
    for _, e in ipairs(h) do if e.k == key then return end end
    local label = msg.r == "DE" and "Disenchanted" or (CC.ResponseInfo(msg.r, s))
    local zone = GetInstanceInfo and GetInstanceInfo() or nil
    table.insert(h, 1, {
        k = key, t = time(), l = it.link, w = msg.w, c = msg.cl, r = msg.r, rl = label,
        v = tonumber(msg.v) or 0, of = tonumber(msg.of) or 0, b = it.boss, z = zone, o = s.owner,
        n = type(msg.n) == "string" and msg.n:sub(1, 120) or nil,
        p = tonumber(msg.p), cu = (msg.cu == "dkp" or msg.cu == "gp") and msg.cu or nil,
        le = type(msg.le) == "table" and msg.le or nil,
        ro = tonumber(msg.ro), bo = tonumber(msg.bo) and tonumber(msg.bo) > 0 and tonumber(msg.bo) or nil,
    })
    while #h > 3000 do table.remove(h) end
    CC:Fire("HISTORY")
end

function CC.History() return CC.DB().history end

------------------------------------------------------------------------
-- fixing an award: give it to someone else, or undo it. Points go back through the ledger
-- (the old charge is undone, the new winner is charged), and the loot history follows everywhere.
------------------------------------------------------------------------
function CC.FindAward(key)
    for i, e in ipairs(CC.History()) do if e.k == key then return e, i end end
end
local function applyFix(key, w, p, le, by, del)
    local e, idx = CC.FindAward(key)
    -- an award still in the open session changes there too
    local s = CC.session
    local sid, i = key:match("^(.*):(%d+)$")
    local it = s and s.id == sid and s.items[tonumber(i)]
    if del then
        if idx then table.remove(CC.History(), idx) end
        if it then it.awarded, it.awardResp = nil, nil end
    elseif e then
        e.re, e.w, e.p, e.le = e.w, w, p or e.p, le or e.le
        e.c = CC.ClassOf(w) or e.c
        e.fix = by
        if it then it.awarded = w end
    end
    -- the item to trade follows the new winner
    for _, x in ipairs(CC.toTrade) do
        if e and CC.SameItem(x.link, e.l) and x.who == (e.re or "") then x.who = w end
    end
    CC:Fire("HISTORY"); CC:Fire("UPDATE"); CC:Fire("TRADE")
end

-- newWinner nil or "" undoes the award (and refunds); price nil keeps the old price
function CC.Reaward(key, newWinner, newPrice)
    local L = CC.Ledger
    if not L.CanEdit() then CC.Print("Only officers can change an award."); return false end
    local e = CC.FindAward(key)
    if not e then CC.Print("That award isn't in the loot history."); return false end
    newWinner = newWinner and CC.Trim(newWinner) ~= "" and CC.Plans.Name(newWinner) or nil
    if newWinner and newWinner == e.w and (newPrice == nil or newPrice == e.p) then return false end
    local le = e.le or {}
    local newLe
    if newWinner then
        -- undo the old winner's charge; zero-sum shares stay with the raid
        if le[1] and not L.IsUndone(le[1]) then L.Undo(le[1]) end
        local price = newPrice or e.p
        newLe = {}
        if e.cu and price and price > 0 then
            newLe[1] = L.Award(e.cu, { newWinner }, e.cu == "dkp" and -price or price, "Item (re-awarded)", { k = "item", l = e.l, b = e.b })
        end
        for k = 2, #le do newLe[#newLe + 1] = le[k] end
        local old = e.w
        local msg = { k = key, w = newWinner, p = price, le = newLe, by = CC.Me() }
        applyFix(key, newWinner, price, newLe, CC.Me())
        CC.Send("HX", msg, "GUILD")
        if CC.GroupChannel() then CC.SendGroup("HX", msg) end
        local ch = CC.GroupChannel()
        if ch and CC.DB().announce then
            pcall(SendChatMessage, ("%s re-awarded to %s (was %s)%s"):format(e.l, newWinner, old, (e.cu and price and price > 0) and (" for " .. price .. " " .. (e.cu == "dkp" and "DKP" or "GP")) or ""), ch)
        end
        CC.Print(("%s now goes to %s (was %s).%s"):format(e.l, newWinner, old, le[1] and (" " .. old .. " got the points back.") or ""))
    else
        for _, id in ipairs(le) do if id and not L.IsUndone(id) then L.Undo(id) end end
        local msg = { k = key, del = true, by = CC.Me() }
        CC.Print(("Award of %s to %s undone%s."):format(e.l, e.w, #le > 0 and ", points refunded" or ""))
        applyFix(key, nil, nil, nil, CC.Me(), true)
        CC.Send("HX", msg, "GUILD")
        if CC.GroupChannel() then CC.SendGroup("HX", msg) end
    end
    return true
end
function CC.AskReaward(key)
    local e = CC.FindAward(key)
    if not e then return end
    CC.W.Prompt("Change award · " .. CC.ItemName(e.l),
        ("Now: %s%s. Type a new winner, and a price if it changes (\"Shivv\" or \"Shivv, 40\"). Leave it empty to undo the award and refund."):format(
            e.w, e.p and (" for " .. e.p .. " " .. (e.cu == "gp" and "GP" or "DKP")) or ""),
        "", "Save", function(v)
            local name, price = CC.Trim(v or ""):match("^([^,]*),?%s*(%d*)$")
            CC.Reaward(key, name, tonumber(price))
        end)
end

-- awards per player in the last `days` days (BiS answers counted apart)
function CC.LootCounts(days)
    local cutoff = time() - (days or 30) * 86400
    local out = {}
    for _, e in ipairs(CC.History()) do
        if e.t >= cutoff and e.w and e.w ~= DISENCHANT then
            local r = out[e.w] or { items = 0, bis = 0, last = 0, class = e.c }
            r.items = r.items + 1
            if e.r == "BIS" then r.bis = r.bis + 1 end
            if e.t > r.last then r.last = e.t end
            r.class = r.class or e.c
            out[e.w] = r
        end
    end
    return out
end

function CC:RequestHistory(from)
    from = CC.Short(from)
    if not from or from == "" then return end
    CC.Send("HQ", { since = time() - 90 * 86400 }, "WHISPER", from)
    CC.Print("Asked " .. from .. " for their loot history.")
end

------------------------------------------------------------------------
-- incoming
------------------------------------------------------------------------
local function trustedOwner(who, channel, data)
    if channel == "LOCAL" then return true end
    if data and data.test then return false end
    return CC.CanLead(who)
end

local function readItem(w, s)
    if type(w) ~= "table" or type(w.l) ~= "string" or not w.l:find("|Hitem:") then return nil end
    local i = tonumber(w.i)
    if not i or i < 1 or i > 60 then return nil end
    local function names(t)
        if type(t) ~= "table" then return nil end
        local out = {}
        for k = 1, math.min(#t, 15) do if type(t[k]) == "string" then out[#out + 1] = t[k] end end
        return #out > 0 and out or nil
    end
    return i, { link = w.l, boss = type(w.b) == "string" and w.b or nil, awarded = type(w.w) == "string" and w.w or nil,
        awardResp = w.r, cands = {}, votes = {}, deadline = GetTime() + (s.timeout or 60), gp = tonumber(w.g),
        min = tonumber(w.m), sr = names(w.sr), prio = names(w.pr), tw = names(w.tw) }
end

local handlers = {}

handlers.SS = function(d, who, channel)
    -- the owner's own name may lack the surname (the game leaves it out), the sender's has it
    if type(d.id) ~= "string" or type(d.o) ~= "string" or not CC.SameName(d.o, who) then return end
    if not trustedOwner(who, channel, d) then return end
    local s = CC.session
    local fresh = not (s and s.id == d.id)
    if fresh then
        s = { id = d.id, owner = who, timeout = math.max(15, math.min(600, tonumber(d.t) or 60)), anonymous = d.a == true,
            test = d.test == true and channel == "LOCAL", items = {}, council = {}, councilSet = {}, started = time() }
    end
    s.sys = SYSTEMS[d.sys] and d.sys or "council"
    s.rules = readRules(d.ru)
    if s.test and type(d.fake) == "table" then s.fake = d.fake end
    s.responses = s.sys == "dkp" and {} or readResponses(d.rs)
    s.council, s.councilSet = {}, {}
    if type(d.c) == "table" then
        for _, n in ipairs(d.c) do
            if type(n) == "string" and n ~= "" then s.council[#s.council + 1] = n; s.councilSet[lower(n)] = true end
        end
    end
    s.closed = nil
    if type(d.it) == "table" then
        for _, w in ipairs(d.it) do
            local i, it = readItem(w, s)
            if i then
                local had = s.items[i]
                if had and CC.SameItem(had.link, it.link) then
                    had.awarded, had.awardResp = it.awarded or had.awarded, it.awardResp or had.awardResp
                    had.gp, had.min, had.sr, had.prio, had.tw = it.gp, it.min, it.sr, it.prio, it.tw
                else
                    s.items[i] = it
                end
            end
        end
    end
    s.gearSent = nil
    CC.session = s
    CC:Fire("SESSION", fresh)
    sendGearWhenReady(s)
end

handlers.IA = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and CC.SameName(who, s.owner) and type(d.it) == "table") then return end
    for _, w in ipairs(d.it) do
        local i, it = readItem(w, s)
        if i and not s.items[i] then s.items[i] = it end
    end
    s.closed = nil
    s.gearSent = nil
    CC:Fire("SESSION", false)
    sendGearWhenReady(s)
end

handlers.RS = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and type(who) == "string") then return end
    local a = type(d.a) == "table" and d.a or {}
    local g = type(d.g) == "table" and d.g or {}
    for i, it in ipairs(s.items) do
        local ans, gear = a[i], g[i]
        if type(ans) == "table" or type(gear) == "table" then
            local c = it.cands[who] or {}
            if type(ans) == "table" and type(ans.r) == "string" then
                c.r = ans.r
                c.bid = ans.r == "BID" and tonumber(ans.bid) or nil
                c.n = type(ans.n) == "string" and ans.n:sub(1, 120) or nil
                c.t = c.t or time()
            end
            if type(gear) == "table" then
                c.e = {}
                if type(gear.e) == "table" then
                    for k = 1, math.min(2, #gear.e) do if type(gear.e[k]) == "string" then c.e[k] = gear.e[k] end end
                end
                c.d = tonumber(gear.d)
                c.b = gear.b == true
                c.l = tonumber(gear.l)
                c.w = tonumber(gear.w)
                c.st, c.tk = tonumber(gear.st), gear.tk == true or nil
            end
            c.c = type(d.c) == "string" and d.c or c.c
            c.rk = type(d.rk) == "string" and d.rk or c.rk
            c.p = tonumber(d.p) or c.p
            it.cands[who] = c
        end
    end
    CC:Fire("UPDATE")
end

-- an answer the session owner took by whisper, for a player without Zugnomics
handlers.RX = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and CC.SameName(who, s.owner) and type(d.w) == "string" and type(d.a) == "table") then return end
    handlers.RS({ id = d.id, a = d.a, c = d.c }, d.w)
    for i, it in ipairs(s.items) do
        if d.a[i] and it.cands[d.w] then it.cands[d.w].wh = true end
    end
end
-- the owner records an answer for someone else; true when it was taken
function CC:Relay(name, i, r, bid, note)
    local s = CC.session
    if not (s and s.owner == CC.Me() and not s.closed and s.items[i] and not s.items[i].awarded) then return false end
    local u = CC.UnitFor(name)
    local d = { id = s.id, w = name, a = { [i] = { r = r, bid = bid, n = note } }, c = u and select(2, UnitClass(u)) or CC.ClassOf(name) }
    local sealed = s.sys == "dkp" and s.rules and s.rules.style ~= "open"
    if s.test or sealed then handlers.RX(d, CC.Me()) else CC.SendGroup("RX", d) end
    return true
end

handlers.VT = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and CC.IsCouncil(who, s)) then return end
    local it = s.items[tonumber(d.i) or 0]
    if not it or it.awarded then return end
    it.votes[who] = (type(d.c) == "string" and d.c ~= "") and d.c or nil
    CC:Fire("UPDATE")
end

handlers.AW = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and CC.SameName(who, s.owner)) then return end
    local i = tonumber(d.i) or 0
    local it = s.items[i]
    if not it or type(d.w) ~= "string" then return end
    it.awarded, it.awardResp = d.w, d.r
    addHistory(s, it, i, d)
    CC:Fire("UPDATE")
    CC:Fire("AWARDED", i)
    local all = true
    for _, x in ipairs(s.items) do if not x.awarded then all = false end end
    if all and s.owner == CC.Me() and not s.test then
        CC.Print("Every item is awarded. End the session from the council window when you are done.")
    end
end

handlers.HX = function(d, who)
    if who == CC.Me() or type(d.k) ~= "string" or not CC.Ledger.IsOfficer(who) then return end
    if d.del then applyFix(d.k, nil, nil, nil, who, true); return end
    if type(d.w) ~= "string" then return end
    local le = {}
    if type(d.le) == "table" then for k = 1, math.min(#d.le, 4) do if type(d.le[k]) == "string" then le[#le + 1] = d.le[k] end end end
    applyFix(d.k, d.w, tonumber(d.p), le, who)
end

handlers.SE = function(d, who)
    local s = CC.session
    if not (s and d.id == s.id and CC.SameName(who, s.owner)) then return end
    s.closed = true
    CC:Fire("ENDED")
end

-- someone reloaded or joined late: the owner sends them the whole session
handlers.SQ = function(_, who, channel)
    local s = CC.session
    if not (s and s.owner == CC.Me() and not s.closed and not s.test) or channel == "LOCAL" then return end
    if not CC.UnitFor(who) then return end
    CC.Send("SS", fullState(s), "WHISPER", who)
end

handlers.HQ = function(d, who)
    if not (CC.UnitFor(who) or CC.GuildRank(who)) then return end
    local since = tonumber(d.since) or 0
    local out = {}
    for _, e in ipairs(CC.History()) do
        if e.t >= since then out[#out + 1] = e end
        if #out >= 400 then break end
    end
    CC.Send("HD", { h = out }, "WHISPER", who)
end

handlers.HD = function(d, who)
    if type(d.h) ~= "table" then return end
    local h = CC.DB().history
    local have = {}
    for _, e in ipairs(h) do if e.k then have[e.k] = true end end
    local added = 0
    for _, e in ipairs(d.h) do
        if type(e) == "table" and type(e.k) == "string" and not have[e.k] and type(e.l) == "string" and type(e.w) == "string" and tonumber(e.t) then
            h[#h + 1] = { k = e.k, t = tonumber(e.t), l = e.l, w = e.w, c = type(e.c) == "string" and e.c or nil,
                r = type(e.r) == "string" and e.r or nil, rl = type(e.rl) == "string" and e.rl or nil, v = tonumber(e.v) or 0,
                of = tonumber(e.of) or 0, b = type(e.b) == "string" and e.b or nil, z = type(e.z) == "string" and e.z or nil,
                o = type(e.o) == "string" and e.o or nil, n = type(e.n) == "string" and e.n:sub(1, 120) or nil }
            have[e.k] = true
            added = added + 1
        end
    end
    table.sort(h, function(a, b) return (a.t or 0) > (b.t or 0) end)
    CC.Print(("Merged %d award%s from %s."):format(added, added == 1 and "" or "s", who))
    CC:Fire("HISTORY")
end

CC:On("COMM", function(kind, data, who, channel)
    local h = handlers[kind]
    if h and type(data) == "table" then h(data, who, channel) end
end)

------------------------------------------------------------------------
-- game events
------------------------------------------------------------------------
local seenLoot = {}
local function bossName()
    local F = CC.Fojji()
    local RL = F and F.RaidLead
    if RL and RL.lastBoss and RL.lastBoss.t and GetTime() - RL.lastBoss.t < 600 then return RL.lastBoss.name end
    if UnitExists("target") and UnitIsDead("target") then return CC.Readable(UnitName("target")) end
end

local function onLootOpened()
    if CC.MasterLooter() ~= CC.Me() then return end
    local d = CC.DB()
    local links = {}
    for slot = 1, (GetNumLootItems and GetNumLootItems()) or 0 do
        local link = GetLootSlotLink(slot)
        if link and CC.LinkQuality(link) >= (d.minQuality or 4) then
            local guid = GetLootSourceInfo and select(1, GetLootSourceInfo(slot)) or "?"
            local key = tostring(guid) .. link
            local s = CC.session
            local inSession = false
            if s and not s.closed then
                for _, it in ipairs(s.items) do if it.link == link and not it.awarded then inSession = true end end
            end
            if not seenLoot[key] and not inSession then links[#links + 1] = link end
            seenLoot[key] = true
        end
    end
    if #links == 0 then return end
    CC.pending = { links = links, boss = bossName() }
    CC:Fire("PENDING")
    if d.autoOpen and CC.Open then CC.Open("session") end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("LOOT_OPENED")
pcall(ev.RegisterEvent, ev, "GROUP_LEFT")
ev:SetScript("OnEvent", function(_, event)
    if event == "LOOT_OPENED" then
        onLootOpened()
    elseif event == "GROUP_LEFT" then
        if CC.session and not CC.session.test then CC.session.closed = true; CC:Fire("ENDED") end
    end
end)

-- after a reload in a group, ask whether a session is running
CC:On("LOGIN", function()
    C_Timer.After(6, function()
        if CC.GroupChannel() and not CC.session then CC.Send("SQ", {}, CC.GroupChannel()) end
    end)
end)

function CC.RemoveTrade(i) table.remove(CC.toTrade, i); CC:Fire("TRADE") end
