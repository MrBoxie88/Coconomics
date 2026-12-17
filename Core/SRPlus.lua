local _, CC = ...
local L = CC.Ledger

-- SR+: soft reserve with a growing bonus. Each raid a raider signs up for and attends while
-- reserving the same item adds one step to their roll for it, up to the guild's cap. Winning the
-- item, or reserving a different one, starts them over. The counts live in the officers' ledger,
-- so every officer (and every raider) sees the same numbers.
local SRP = {}
CC.SRPlus = SRP

local TONIGHT = 12 * 3600   -- a tally from the last 12 hours is tonight's: it counts from the next raid on

function SRP.On()
    local sys = CC.DB().system
    return (sys == "sr" or sys == "hybrid") and CC.GuildSystem.Plus().on
end

-- someone's SR+ record: { item, raids before tonight, bonus }
function SRP.Of(name)
    if not name then return nil end
    local r = L.State().srp[L.MainOf(name)]
    if not r then return nil end
    local n = r.base or 0
    for _, t in ipairs(r.hits) do if t < time() - TONIGHT then n = n + 1 end end
    local p = CC.GuildSystem.Plus()
    return { i = r.i, n = n, bonus = math.min(p.cap, n * p.step), tonight = #r.hits > 0 and r.hits[#r.hits] >= time() - TONIGHT }
end
-- the bonus a raider rolls with for an item (0 unless it's their SR+ item)
function SRP.Bonus(name, item)
    if not SRP.On() then return 0 end
    local r = SRP.Of(name)
    local i = item and CC.ItemID(item) or tonumber(item)
    if not r or not i or r.i ~= i then return 0 end
    return r.bonus
end

------------------------------------------------------------------------
-- counting a raid: once a night, by the points officer, at the first boss kill
------------------------------------------------------------------------
-- who reserved what tonight: the open soft reserve list, else the reserves on tonight's sign-ups.
-- Only raiders who signed up count, when the raid was posted in Sign-ups.
function SRP.TonightReserves()
    local zone = GetInstanceInfo and GetInstanceInfo() or nil
    local SU, SR = CC.SignUps, CC.Reserve
    local night = SU and SU.TonightFor(zone)
    local here = {}
    for _, n in ipairs(L.RaidNames()) do here[n] = true end
    local out = {}
    local r = SR.Data()
    local fromList = r.id and r.t and r.t > time() - TONIGHT
    if fromList then
        for name, ids in pairs(r.list) do if ids[1] then out[name] = ids[1] end end
    elseif night then
        for name, ids in pairs(SU.Reserves(night)) do out[name] = ids[1] end
    end
    local counted = {}
    for name, i in pairs(out) do
        local a = night and night.ans and night.ans[name]
        local signed = not night or (a and (a.s == "coming" or a.s == "late"))
        if here[name] and signed then counted[name] = i end
    end
    return counted, night
end
function SRP.Tally(force)
    if not SRP.On() or not L.CanEdit() then return 0 end
    local t = CC.RaidNight.Tonight()
    if t.srp and not force then return 0 end
    local m, night = SRP.TonightReserves()
    local n = 0
    for _ in pairs(m) do n = n + 1 end
    if n == 0 then return 0 end
    if L.Write({ k = "srp", m = m, r = "SR+" .. (night and (" · " .. night.title) or "") }) then
        t.srp = time()
        CC.Print(("SR+: counted tonight's reserve for %d raider%s."):format(n, n == 1 and "" or "s"))
    end
    return n
end

-- an officer fixes someone's count by hand
function SRP.Set(name, item, count)
    if not L.CanEdit() then return end
    return L.Write({ k = "srp", x = "set", w = { name }, i = CC.ItemID(item) or tonumber(item), c = math.max(0, math.floor(tonumber(count) or 0)), r = "SR+ set by hand" })
end

-- a reserved item won: that raider starts over (written by the points officer, once)
CC:On("AWARDED", function(i)
    local s = CC.session
    if not (s and SRP.On() and not s.test) then return end
    local it = s.items[i]
    if not it or not it.awarded or it.awarded == CC.DISENCHANT then return end
    -- the owner writes it when they're an officer; otherwise the raid's points officer does
    local writer = L.CanEdit() and ((s.owner == CC.Me()) or (L.IsOfficer(s.owner) ~= true and CC.RaidNight.PointsOfficer() == CC.Me()))
    if not writer then return end
    local id = CC.ItemID(it.link)
    local r = SRP.Of(it.awarded)
    if not r or r.i ~= id then return end
    L.Write({ k = "srp", x = "won", w = { it.awarded }, i = id, r = "SR+ won" })
end)

------------------------------------------------------------------------
-- a reserved roll lands: the session owner tells the raid the total
------------------------------------------------------------------------
function SRP.Announce(name, roll, it)
    local s = CC.session
    if not (s and s.owner == CC.Me() and not s.test and SRP.On()) then return end
    local b = SRP.Bonus(name, it.link)
    if b <= 0 then return end
    local ch = CC.GroupChannel()
    if ch then pcall(SendChatMessage, ("%s rolls %d +%d (SR+) = %d for %s"):format(name, roll, b, roll + b, CC.ItemName(it.link)), ch) end
end
