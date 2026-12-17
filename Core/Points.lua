local _, CC = ...
local L = CC.Ledger

-- The rules of each loot system: what an item costs, which bids count, who wins and what they pay.
local P = {}
CC.Points = P

------------------------------------------------------------------------
-- settings (kept with the other points settings)
------------------------------------------------------------------------
local DEF = {
    -- DKP
    style = "second",   -- open | sealed | second
    minBid = 10, bidStep = 5, maxPct = 100, zeroSum = false,
    -- EP/GP
    gpScale = 20, offspecPct = 25,
    -- Council + points
    hybridPoints = "epgp", hybridCharge = true,
    antiSnipe = 10,   -- seconds; a bid this close to the end of an open auction adds time (0 = off)
}
function P.Rules()
    local s = L.Settings()
    for k, v in pairs(DEF) do if s[k] == nil then s[k] = v end end
    return s
end

-- the rules a session runs by: taken from the owner, sent with the session
function P.Snapshot()
    local s = P.Rules()
    return { style = s.style, min = s.minBid, step = s.bidStep, max = s.maxPct, zs = s.zeroSum and true or nil,
        scale = s.gpScale, os = s.offspecPct, base = s.baseGP, minEP = s.minEP, hp = s.hybridPoints, hc = s.hybridCharge and true or nil, sn = s.antiSnipe }
end

------------------------------------------------------------------------
-- responses per system
------------------------------------------------------------------------
P.EPGP_RESPONSES = {
    { key = "NEED",  label = "Need",    short = "Need",    color = { 0.37, 0.83, 0.76 } },
    { key = "OFF",   label = "Offspec", short = "Offspec", color = { 0.76, 0.65, 1.00 } },
    { key = "GREED", label = "Greed",   short = "Greed",   color = { 0.85, 0.80, 0.71 } },
}
P.SR_RESPONSES = {
    { key = "ROLL",   label = "Roll main spec (100)", short = "Roll MS", color = { 0.37, 0.83, 0.76 } },
    { key = "OSROLL", label = "Roll off spec (99)",   short = "Roll OS", color = { 0.76, 0.65, 1.00 } },
}
function P.ResponsesFor(sys)
    if sys == "epgp" then return P.EPGP_RESPONSES end
    if sys == "sr" then return P.SR_RESPONSES end
    if sys == "dkp" then return {} end
    return CC.DEFAULT_RESPONSES
end
CC.STATUS.BID = { label = "Bid", color = { 0.96, 0.64, 0.35 }, prio = 1 }
CC.STATUS.DE = { label = "Disenchanted", color = { 0.6, 0.54, 0.44 }, prio = 99 }

------------------------------------------------------------------------
-- GP: item level and slot set the price
--   GP = scale * 2^(ilvl/26 + quality - 4) * slot
------------------------------------------------------------------------
P.SLOT_MOD = {
    INVTYPE_2HWEAPON = 2.0, INVTYPE_WEAPONMAINHAND = 1.5, INVTYPE_WEAPON = 1.5,
    INVTYPE_HEAD = 1.0, INVTYPE_CHEST = 1.0, INVTYPE_ROBE = 1.0, INVTYPE_LEGS = 1.0,
    INVTYPE_SHOULDER = 0.75, INVTYPE_HAND = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75,
    INVTYPE_TRINKET = 1.25, INVTYPE_NECK = 0.56, INVTYPE_CLOAK = 0.56, INVTYPE_WRIST = 0.56, INVTYPE_FINGER = 0.56,
    INVTYPE_WEAPONOFFHAND = 0.5, INVTYPE_SHIELD = 0.5, INVTYPE_HOLDABLE = 0.5,
    INVTYPE_RANGED = 1.0, INVTYPE_RANGEDRIGHT = 0.5, INVTYPE_THROWN = 0.5, INVTYPE_RELIC = 0.5,
}
P.SLOT_LABEL = { [2.0] = "2H × 2.0", [1.5] = "1H × 1.5", [1.25] = "trinket × 1.25", [1.0] = "× 1.0", [0.75] = "× 0.75", [0.56] = "× 0.56", [0.5] = "× 0.5" }

function P.GPCost(link, scale, raw)
    local o = not raw and CC.Plans and CC.Plans.Override(link)
    if o and o.gp then
        local _, _, il, lc = CC.ItemInfo(link)
        return o.gp, il, P.SLOT_MOD[lc or ""] or 1.0, true
    end
    local _, quality, ilvl, loc = CC.ItemInfo(link)
    if not ilvl or ilvl <= 0 then return nil end
    quality = quality or CC.LinkQuality(link) or 4
    local mod = P.SLOT_MOD[loc or ""] or 1.0   -- tokens and quest items cost like a chest piece
    local gp = (scale or P.Rules().gpScale) * 2 ^ (ilvl / 26 + (quality - 4)) * mod
    return math.floor(gp + 0.5), ilvl, mod
end

------------------------------------------------------------------------
-- balances inside a session (a test session uses made-up ones)
------------------------------------------------------------------------
function P.DKP(name, s)
    if s and s.test and s.fake and s.fake[name] then return s.fake[name].dkp end
    return L.DKP(name)
end
function P.EPGP(name, s)
    local base = (s and s.rules and s.rules.base) or L.Settings().baseGP or 0
    if s and s.test and s.fake and s.fake[name] then
        local f = s.fake[name]
        return f.ep, f.gp + base, (f.gp + base) > 0 and f.ep / (f.gp + base) or 0
    end
    local st = L.State()
    local m = L.MainOf(name)
    local ep, gp = st.ep[m] or 0, (st.gp[m] or 0) + base
    return ep, gp, gp > 0 and ep / gp or 0
end

------------------------------------------------------------------------
-- DKP bids
------------------------------------------------------------------------
-- returns ok, why
function P.MinBid(s, it)
    return (it and it.min) or (s and s.rules and s.rules.min) or P.Rules().minBid or 0
end
function P.CheckBid(name, amount, s, it)
    local r = s.rules or P.Snapshot()
    local min = P.MinBid(s, it)
    amount = tonumber(amount)
    if not amount then return false, "No bid" end
    if amount < min then return false, "Below minimum (" .. min .. ")" end
    local bal = P.DKP(name, s)
    local cap = math.floor(bal * (r.max or 100) / 100)
    if amount > cap then return false, "Over balance (" .. cap .. ")" end
    if r.style == "open" and r.step and r.step > 1 and amount % r.step ~= 0 and amount ~= min then
        return false, "Bids go up in steps of " .. r.step
    end
    return true
end

-- valid bids for an item, highest first
function P.Bids(it, s)
    local out = {}
    for name, c in pairs(it.cands) do
        if c.r == "BID" and c.bid then
            local ok = P.CheckBid(name, c.bid, s, it)
            if ok then out[#out + 1] = { name = name, bid = c.bid, t = c.t or 0, bal = P.DKP(name, s) } end
        end
    end
    table.sort(out, function(a, b)
        if a.bid ~= b.bid then return a.bid > b.bid end
        if a.bal ~= b.bal then return a.bal > b.bal end   -- tie: the bigger balance wins
        return a.t < b.t
    end)
    return out
end

-- what a DKP winner pays
function P.DKPPrice(it, s, winner)
    local r = s.rules or P.Snapshot()
    local bids = P.Bids(it, s)
    local wbid
    for _, b in ipairs(bids) do if b.name == winner then wbid = b.bid end end
    if not wbid then
        local c = it.cands[winner]
        wbid = (c and c.bid) or P.MinBid(s, it)
    end
    if r.style == "second" then
        local second
        for _, b in ipairs(bids) do if b.name ~= winner then second = b.bid; break end end
        if not second then return math.min(wbid, P.MinBid(s, it)) end
        return math.min(wbid, second + 1)
    end
    return wbid
end

------------------------------------------------------------------------
-- EP/GP priority
------------------------------------------------------------------------
-- candidates ranked: Need, then Offspec, then Greed; by PR inside each
function P.Priority(it, s)
    local order = { NEED = 1, OFF = 2, GREED = 3 }
    local minEP = (s.rules and s.rules.minEP) or 0
    local out = {}
    for name, c in pairs(it.cands) do
        if order[c.r or ""] then
            local ep, gp, pr = P.EPGP(name, s)
            out[#out + 1] = { name = name, r = c.r, ep = ep, gp = gp, pr = pr, below = minEP > 0 and ep < minEP }
        end
    end
    table.sort(out, function(a, b)
        if order[a.r] ~= order[b.r] then return order[a.r] < order[b.r] end
        if a.below ~= b.below then return not a.below end
        if a.pr ~= b.pr then return a.pr > b.pr end
        return a.name < b.name
    end)
    return out
end

-- GP a winner is charged
function P.GPCharge(it, s, winner)
    local c = it.cands[winner]
    local cost = it.gp or P.GPCost(it.link, s.rules and s.rules.scale) or 0
    local r = c and c.r
    if r == "GREED" or r == "XMOG" then return 0 end
    if r == "OFF" then return math.floor(cost * ((s.rules and s.rules.os) or 25) / 100 + 0.5) end
    return cost
end

------------------------------------------------------------------------
-- the suggested winner, its price and a line explaining it
------------------------------------------------------------------------
function P.Suggest(it, s)
    if it.awarded then return nil end
    local sys = s.sys or "council"
    if sys == "dkp" then
        local bids = P.Bids(it, s)
        if not bids[1] then return nil, nil, "No valid bids yet" end
        local w = bids[1].name
        local price = P.DKPPrice(it, s, w)
        local style = (s.rules and s.rules.style) or "second"
        local why = style == "second" and ("pays the second bid + 1") or "pays their bid"
        return w, price, ("%s bid %d, %s: %d DKP"):format(w, bids[1].bid, why, price)
    elseif sys == "epgp" then
        local pr = P.Priority(it, s)
        if not pr[1] then return nil, nil, "Nobody wants it yet" end
        local w = pr[1]
        local gp = P.GPCharge(it, s, w.name)
        return w.name, gp, ("%s has the highest priority (%.2f) among %s: %d GP"):format(w.name, w.pr, w.r == "NEED" and "Need" or (w.r == "OFF" and "Offspec" or "Greed"), gp)
    elseif sys == "sr" then
        local rolls = P.Rolls(it)
        if not rolls[1] then
            return nil, nil, (it.sr and #it.sr > 0) and ("Reserved by " .. table.concat(it.sr, ", ") .. " · waiting for rolls") or "Waiting for rolls"
        end
        local w = rolls[1]
        local tie = rolls[2] and rolls[2].rank == w.rank and rolls[2].total == w.total
        local kind = w.reserved and "reserved" or (w.r == "ROLL" and "main spec" or "off spec")
        local shown = w.bonus > 0 and (("%d +%d SR+ = %d"):format(w.roll, w.bonus, w.total)) or tostring(w.roll)
        return w.name, nil, ("%s rolled %s (%s)%s"):format(w.name, shown, kind, tie and (" · tied with " .. rolls[2].name .. ", reroll") or "")
    end
    return nil
end

-- soft reserve: rolls that count, best first. With reserves only the reservers count.
function P.Rolls(it)
    local reserved = {}
    for _, n in ipairs(it.sr or {}) do reserved[n:lower()] = true end
    local anyReserve = next(reserved) ~= nil
    local out = {}
    for name, c in pairs(it.cands) do
        if c.roll and (c.r == "ROLL" or c.r == "OSROLL") then
            local res = reserved[name:lower()] or false
            if not anyReserve or res then
                local bonus = res and CC.SRPlus and CC.SRPlus.Bonus(name, it.link) or 0
                out[#out + 1] = { name = name, roll = c.roll, bonus = bonus, total = c.roll + bonus, r = c.r, reserved = res, rank = (res or c.r == "ROLL") and 1 or 2 }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end)
    return out
end

-- what an award costs in a hybrid session
function P.HybridCharge(it, s, winner)
    local r = s.rules or {}
    if not r.hc then return nil end
    if r.hp == "epgp" then return "gp", P.GPCharge(it, s, winner) end
    return "dkp", nil  -- the owner names a price
end
