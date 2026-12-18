local _, CC = ...
local L = CC.Ledger

-- The guild's loot system: an officer picks it, everyone in the guild with Zugnomics follows.
-- Members can't change it; pages the system doesn't use are hidden for everyone.
local GS = {}
CC.GuildSystem = GS

local VALID = { council = true, dkp = true, epgp = true, hybrid = true, sr = true }
GS.VALID = VALID

local function key()
    return (GetGuildInfo and GetGuildInfo("player") or "none") .. "-" .. (GetRealmName and GetRealmName() or "?")
end
function GS.Data()
    local d = CC.DB()
    d.guildSys = d.guildSys or {}
    d.guildSys[key()] = d.guildSys[key()] or {}
    return d.guildSys[key()]
end
function GS.InGuild() return IsInGuild and IsInGuild() or false end

-- true when this player may not change the loot system
function GS.Locked()
    if not GS.InGuild() then return false end
    return not L.CanEdit()
end
function GS.SetBy() local g = GS.Data(); return g.by, g.t end

------------------------------------------------------------------------
-- officers: the guild master sets the officer rank and any extra names, for the whole guild
------------------------------------------------------------------------
function GS.AmGM()
    if not GS.InGuild() then return false end
    if IsGuildLeader and IsGuildLeader() then return true end
    return CC.GuildRank(CC.Me()) == 0
end
-- the rank that counts as officer (nil until the guild master has set one)
function GS.OfficerRank() return GS.Data().rank end
function GS.Admins() return GS.Data().admins or {} end
function GS.IsAdmin(name)
    if not name or not GS.InGuild() then return false end
    name = CC.Short(name):lower()
    for _, n in ipairs(GS.Admins()) do if CC.SameName(n:lower(), name) then return true end end
    return false
end
function GS.OfficersBy() local g = GS.Data(); return g.oby, g.ot end

local function cleanAdmins(list)
    local out, seen = {}, {}
    if type(list) ~= "table" then return out end
    for i = 1, math.min(#list, 30) do
        local n = type(list[i]) == "string" and CC.Short(CC.Trim(list[i])) or nil
        if n and n ~= "" and #n <= 40 and not n:find("[,;]") then
            n = n:sub(1, 1):upper() .. n:sub(2)
            if not seen[n:lower()] then seen[n:lower()] = true; out[#out + 1] = n end
        end
    end
    return out
end
GS.ParseNames = function(text)
    local list = {}
    for n in (text or ""):gmatch("[^,;]+") do list[#list + 1] = n end
    return cleanAdmins(list)
end

local function applyOfficers(rank, admins, by, t)
    local g = GS.Data()
    g.rank, g.admins, g.oby, g.ot = rank, admins, by, t
    CC:Fire("SYSTEM", CC.DB().system)   -- pages and settings redraw for the new officers
end

function GS.SetOfficers(rank, admins)
    if not GS.AmGM() then CC.Print("Only the guild master can change who counts as an officer."); return false end
    rank = math.max(0, math.min(9, math.floor(tonumber(rank) or 1)))
    admins = cleanAdmins(admins)
    applyOfficers(rank, admins, CC.Me(), math.max(time(), (GS.Data().ot or 0) + 1))
    CC.Send("GO", { r = rank, a = admins, t = GS.Data().ot, by = CC.Me() }, "GUILD")
    return true
end

------------------------------------------------------------------------
-- soft reserve settings for the guild: SR or SR+, reserves each, and SR+'s bonus per raid and cap
------------------------------------------------------------------------
GS.PLUS_DEFAULT = { on = false, max = 1, step = 10, cap = 50 }
function GS.Plus()
    local g = GS.Data()
    local p = g.plus or {}
    return { on = p.on == true, max = p.max or GS.PLUS_DEFAULT.max, step = p.step or GS.PLUS_DEFAULT.step, cap = p.cap or GS.PLUS_DEFAULT.cap, by = p.by, t = p.t }
end
local function cleanPlus(p)
    local step = math.max(1, math.min(100, math.floor(tonumber(p.step) or 10)))
    return { on = p.on == true, max = math.max(1, math.min(5, math.floor(tonumber(p.max) or 1))), step = step,
        cap = math.max(step, math.min(500, math.floor(tonumber(p.cap) or 50))) }
end
function GS.SetPlus(changes)
    if GS.Locked() then CC.Print("Your officers set the soft reserve rules."); return false end
    local p = GS.Plus()
    for k, v in pairs(changes) do p[k] = v end
    p = cleanPlus(p)
    p.by, p.t = CC.Me(), math.max(time(), (GS.Data().plus and GS.Data().plus.t or 0) + 1)
    GS.Data().plus = p
    if GS.InGuild() then CC.Send("GX", p, "GUILD") end
    CC:Fire("SYSTEM", CC.DB().system)
    return true
end
local function takePlus(d, who)
    if L.IsOfficer(who) ~= true then return end
    local t = tonumber(d.t) or 0
    local have = GS.Data().plus
    if have and t <= (have.t or 0) then return end
    local p = cleanPlus(d)
    p.by, p.t = type(d.by) == "string" and CC.Short(d.by) or who, t
    GS.Data().plus = p
    CC:Fire("SYSTEM", CC.DB().system)
end

-- whether the guild's system uses points (DKP or EP/GP)
function GS.UsesPoints(sys)
    sys = sys or CC.DB().system
    return sys == "dkp" or sys == "epgp" or sys == "hybrid"
end

local function apply(sys, by, t, quiet)
    local g = GS.Data()
    g.sys, g.by, g.t = sys, by, t
    local d = CC.DB()
    if d.testSystem then CC:Fire("SYSTEM", d.system); return end   -- testing locally: keep the test system
    if d.system ~= sys then
        d.system = sys
        if not quiet and by ~= CC.Me() then
            CC.Print(("Your guild's loot system is now |cffb48cf0%s|r (set by %s)."):format((CC.SYSTEMS and CC.SYSTEMS[sys] and CC.SYSTEMS[sys][1]) or sys, by or "an officer"))
        end
    end
    CC:Fire("SYSTEM", sys)
end

-- try a system on your own client only, whatever the guild uses (nil goes back to the guild's)
function GS.Testing() return CC.DB().testSystem end
function GS.SetTest(sys)
    local d = CC.DB()
    if sys then
        if not VALID[sys] then return false end
        d.testSystem, d.system = sys, sys
    else
        d.testSystem = nil
        d.system = GS.Data().sys or d.system
    end
    CC:Fire("SYSTEM", d.system)
    return true
end

function GS.Set(sys)
    if not VALID[sys] then return false end
    if GS.Locked() then
        CC.Print("Your officers pick the guild's loot system.")
        return false
    end
    CC.DB().testSystem = nil   -- a real pick ends local testing
    apply(sys, CC.Me(), math.max(time(), (GS.Data().t or 0) + 1), true)
    if GS.InGuild() then CC.Send("GS", { s = sys, t = GS.Data().t, by = CC.Me() }, "GUILD") end
    return true
end

-- messages from officers that came before the guild roster was known wait for it
local waiting = {}
-- officer lists come from the guild master, or are passed on by an officer
local function takeOfficers(d, who)
    local by = type(d.by) == "string" and CC.Short(d.by) or who
    local r = tonumber(d.r)
    if not r or r < 0 or r > 9 or r % 1 ~= 0 then return end
    local byRank, whoOff = CC.GuildRank(by), (by == who) or L.IsOfficer(who)
    if byRank == nil or whoOff == nil then waiting[#waiting + 1] = { d, who, "GO" }; return end
    if byRank ~= 0 or not whoOff then return end
    local t = tonumber(d.t) or 0
    if t <= (GS.Data().ot or 0) then return end
    local was = L.IsOfficer(CC.Me()) == true
    applyOfficers(r, cleanAdmins(d.a), by, t)
    local now = L.IsOfficer(CC.Me()) == true
    if was ~= now then
        CC.Print(now and ("%s made you an officer in Zugnomics: you can change its settings now."):format(by)
            or ("%s changed the officers: Zugnomics settings are read-only for you now."):format(by))
    end
end
local function take(d, who)
    if not VALID[d.s] then return end
    local off = L.IsOfficer(who)
    if off == nil then waiting[#waiting + 1] = { d, who }; return end
    if not off then return end
    local t = tonumber(d.t) or 0
    if t <= (GS.Data().t or 0) then return end
    apply(d.s, who, t)
end

CC:On("COMM", function(kind, d, who, channel)
    if channel == "LOCAL" or who == CC.Me() then return end
    if kind == "GS" then
        take(d, who)
    elseif kind == "GO" then
        takeOfficers(d, who)
    elseif kind == "GX" then
        takePlus(d, who)
    elseif kind == "GQ" then
        local g = GS.Data()
        if g.sys and L.CanEdit() then
            C_Timer.After(math.random(5, 40) / 10, function() CC.Send("GS", { s = g.sys, t = g.t, by = g.by }, "WHISPER", who) end)
        end
        if g.plus and g.plus.t and L.CanEdit() then
            C_Timer.After(math.random(5, 40) / 10, function() CC.Send("GX", g.plus, "WHISPER", who) end)
        end
        if g.rank and g.oby and L.CanEdit() then
            C_Timer.After(math.random(5, 40) / 10, function() CC.Send("GO", { r = g.rank, a = g.admins or {}, t = g.ot, by = g.oby }, "WHISPER", who) end)
        end
    end
end)

CC:On("LOGIN", function()
    C_Timer.After(15, function()
        local g = GS.Data()
        if g.sys and VALID[g.sys] and CC.DB().system ~= g.sys and not CC.DB().testSystem then CC.DB().system = g.sys; CC:Fire("SYSTEM", g.sys) end
        if GS.InGuild() then CC.Send("GQ", {}, "GUILD") end
    end)
    -- try the waiting messages again once the roster is in
    C_Timer.After(25, function()
        local list = waiting
        waiting = {}
        for _, x in ipairs(list) do if x[3] == "GO" then takeOfficers(x[1], x[2]) else take(x[1], x[2]) end end
    end)
    -- a guild master who never set officers: the rank they already use becomes the guild's
    C_Timer.After(40, function()
        if GS.AmGM() and GS.OfficerRank() == nil then GS.SetOfficers(L.Settings().officerRank or 1, {}) end
    end)
end)
