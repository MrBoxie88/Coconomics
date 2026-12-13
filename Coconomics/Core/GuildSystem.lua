local _, CC = ...
local L = CC.Ledger

-- The guild's loot system: an officer picks it, everyone in the guild with Coconomics follows.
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
            CC.Print(("Your guild's loot system is now |cff5fd3c2%s|r (set by %s)."):format((CC.SYSTEMS and CC.SYSTEMS[sys] and CC.SYSTEMS[sys][1]) or sys, by or "an officer"))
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
    elseif kind == "GQ" then
        local g = GS.Data()
        if g.sys and L.CanEdit() then
            C_Timer.After(math.random(5, 40) / 10, function() CC.Send("GS", { s = g.sys, t = g.t, by = g.by }, "WHISPER", who) end)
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
        for _, x in ipairs(list) do take(x[1], x[2]) end
    end)
end)
