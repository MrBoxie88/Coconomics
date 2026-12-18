local _, CC = ...
Zugnomics = CC
-- the version comes from the .toc, so a release only changes it in one place
do
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = meta and meta("Zugnomics", "Version")
    CC.VERSION = (type(v) == "string" and v:match("^%d+[%.%d]*$")) and v or "0.11.1"
end
-- where players get updates
CC.DOWNLOAD = {
    { "CurseForge", "https://www.curseforge.com/wow/addons/coconomics" },
    { "GitHub", "https://github.com/MrBoxie88/coconomics/releases" },
}
-- FojjiCore is optional: when it is loaded we borrow its BiS lists and attendance
local function Fojji() return FojjiCoreNS end
CC.Fojji = Fojji

------------------------------------------------------------------------
-- small helpers every file uses
------------------------------------------------------------------------
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
function CC.Readable(v) if v == nil or secret(v) then return nil end return v end
-- a character's name without the realm. WoW Forever has surnames, and two players can share
-- a first name, so "Ice Broccoli" stays "Ice Broccoli". Chat and addon messages carry the
-- surname; UnitName and the rosters may not, so names are compared with CC.SameName.
function CC.Short(n)
    n = CC.Readable(n)
    if type(n) ~= "string" then return nil end
    n = (strsplit("-", n))
    n = n:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if n == "" then return nil end
    return n
end
function CC.FirstName(n) return n and (n:match("^(%S+)") or n) end
function CC.HasSurname(n) return n ~= nil and n:find(" ") ~= nil end
-- the same player: equal, or one of them has no surname and the first names match
function CC.SameName(a, b)
    if not a or not b then return false end
    if a == b then return true end
    if CC.HasSurname(a) and CC.HasSurname(b) then return false end
    return CC.FirstName(a) == CC.FirstName(b)
end

-- my own name with my surname: the game's UnitName leaves it out, so Comm learns it from the
-- server (the name my own messages come back with) and it's kept per character. Kept by the
-- character's GUID: two characters can share a first name (Coconut Crackalot, Coconut Dotalot)
local myFull
local function myKey()
    local g = UnitGUID and CC.Readable(UnitGUID("player"))
    return g and ("guid:" .. g) or nil
end
function CC.Me()
    if myFull then return myFull end
    local base = CC.Short(UnitName("player"))
    local d = ZugnomicsDB and ZugnomicsDB.myNames
    local key = myKey()
    local saved = d and base and key and d[key]
    if saved and CC.FirstName(saved) == base then myFull = saved; return saved end
    return base
end
function CC.SetMyName(full)
    full = CC.Short(full)
    local base = CC.Short(UnitName("player"))
    if not full or not base or CC.FirstName(full) ~= CC.FirstName(base) or full == myFull then return end
    local old = CC.Me()
    myFull = full
    if ZugnomicsDB then
        ZugnomicsDB.myNames = ZugnomicsDB.myNames or {}
        local key = myKey()
        if key then ZugnomicsDB.myNames[key] = full end
    end
    if old ~= full then CC:Fire("MYNAME", full, old) end
end
function CC.Print(msg)
    print("|cffb48cf0Zug|r|cffe6b84fnomics|r: " .. tostring(msg))
end
function CC.Trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function CC.ItemID(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end
function CC.SameItem(a, b)
    local x, y = CC.ItemID(a), CC.ItemID(b)
    return x ~= nil and x == y
end
function CC.ItemName(link)
    return type(link) == "string" and (link:match("%[(.-)%]") or link) or "?"
end

function CC.ClassColor(token)
    local c = token and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[token]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]))
    if c then return c.r, c.g, c.b end
    return 0.80, 0.82, 0.85
end
function CC.ClassHex(token)
    local r, g, b = CC.ClassColor(token)
    return ("ff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end
function CC.Colored(name, token)
    return "|c" .. CC.ClassHex(token) .. (name or "?") .. "|r"
end

function CC.Ago(t)
    if not t then return "—" end
    local d = time() - t
    if d < 3600 * 12 then return "Today" end
    local days = math.floor(d / 86400 + 0.5)
    if days <= 1 then return "Yesterday" end
    if days < 14 then return days .. " days" end
    return math.floor(days / 7) .. " weeks"
end

------------------------------------------------------------------------
-- events between files (the UI listens, the session talks)
------------------------------------------------------------------------
local listeners = {}
function CC:On(event, fn)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], fn)
end
function CC:Fire(event, ...)
    if CC.dormant then return end   -- the old Coconomics is running this session (see below)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and CC.debug then CC.Print("|cffff4444" .. event .. ":|r " .. tostring(err)) end
    end
end

------------------------------------------------------------------------
-- responses: what a raider can answer. The session owner's list travels
-- with the session, so every client shows the same buttons.
------------------------------------------------------------------------
CC.DEFAULT_RESPONSES = {
    { key = "BIS",   label = "BiS",           short = "BiS",     color = { 0.95, 0.72, 0.29 } },
    { key = "MAJOR", label = "Major upgrade", short = "Major",   color = { 0.40, 0.70, 1.00 } },
    { key = "MINOR", label = "Minor upgrade", short = "Minor",   color = { 0.62, 0.88, 0.71 } },
    { key = "OFF",   label = "Offspec",       short = "Offspec", color = { 0.70, 0.61, 1.00 } },
    { key = "XMOG",  label = "Transmog",      short = "Xmog",    color = { 0.73, 0.75, 0.78 } },
    { key = "GREED", label = "Greed / DE",    short = "Greed",   color = { 0.73, 0.75, 0.78 } },
}
-- states that are not buttons
CC.STATUS = {
    PASS    = { label = "Pass",        color = { 0.50, 0.53, 0.57 }, prio = 90 },
    WAIT    = { label = "Waiting",     color = { 0.50, 0.53, 0.57 }, prio = 95 },
    TIMEOUT = { label = "No answer",   color = { 0.50, 0.53, 0.57 }, prio = 96 },
    NOADDON = { label = "No addon",    color = { 0.45, 0.47, 0.50 }, prio = 99 },
}

function CC.ResponseList(session)
    return (session and session.responses) or CC.DEFAULT_RESPONSES
end
-- label, r, g, b, priority (lower sorts first)
function CC.ResponseInfo(key, session)
    for i, r in ipairs(CC.ResponseList(session)) do
        if r.key == key then return r.label, r.color[1], r.color[2], r.color[3], i, r.short end
    end
    local s = CC.STATUS[key] or CC.STATUS.WAIT
    return s.label, s.color[1], s.color[2], s.color[3], s.prio, s.label
end

------------------------------------------------------------------------
-- saved settings: ZugnomicsDB (account wide)
------------------------------------------------------------------------
local DEFAULTS = {
    council = { maxRank = 1, names = "" },
    minQuality = 4,
    timeout = 60,
    autoOpen = true,      -- open the council window when the master looter opens a corpse with council items
    announce = true,      -- say awards in raid chat
    anonymous = false,    -- council sees vote counts, not who voted
    passOnTimeout = true, -- unanswered items count as Pass when the timer runs out
    autoPass = true,      -- items you can't use are passed for you
    autoTrade = true,     -- awarded items go into the trade window with their winner
    buffCheck = true,     -- check flasks, elixirs and food on a ready check
}
function CC.DB()
    ZugnomicsDB = ZugnomicsDB or {}
    local d = ZugnomicsDB
    for k, v in pairs(DEFAULTS) do
        if d[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for a, b in pairs(v) do copy[a] = b end
                d[k] = copy
            else
                d[k] = v
            end
        end
    end
    d.history = d.history or {}
    d.windows = d.windows or {}
    d.system = d.system or "council"
    d.scale = d.scale or 1
    d.minimap = d.minimap or { angle = 200 }
    return d
end

------------------------------------------------------------------------
-- group helpers
------------------------------------------------------------------------
function CC.GroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

function CC.GroupUnits()
    local out = {}
    if IsInRaid and IsInRaid() then
        for i = 1, GetNumGroupMembers() do out[#out + 1] = "raid" .. i end
    else
        out[1] = "player"
        if IsInGroup and IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do out[#out + 1] = "party" .. i end
        end
    end
    return out
end

-- a group member's name: mine with my surname (the game leaves it out of UnitName)
function CC.UnitNameOf(u)
    if u == "player" or (UnitIsUnit and UnitIsUnit(u, "player")) then return CC.Me() end
    return CC.Short(UnitName(u))
end

-- name -> unit for everyone in the group
function CC.UnitFor(name)
    if not name then return nil end
    if name == CC.Me() then return "player" end
    local loose
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        if n == name then return u end
        if not loose and CC.SameName(n, name) then loose = u end
    end
    return loose
end

function CC.GroupSize()
    return math.max(1, (GetNumGroupMembers and GetNumGroupMembers()) or 1)
end

local function lootMethod()
    if GetLootMethod then return GetLootMethod() end
    if C_PartyInfo and C_PartyInfo.GetLootMethod then return C_PartyInfo.GetLootMethod() end
end

-- the master looter's name, if the group uses master loot
function CC.MasterLooter()
    local method, partyIndex, raidIndex = lootMethod()
    local isMaster = method == "master" or (Enum and Enum.LootMethod and (method == Enum.LootMethod.Masterlooter or method == Enum.LootMethod.MasterLooter or method == Enum.LootMethod.Master))
    if not isMaster then return nil end
    if raidIndex then return CC.Short(GetRaidRosterInfo(raidIndex)) end
    if partyIndex == 0 then return CC.Me() end
    if partyIndex then return CC.Short(UnitName("party" .. partyIndex)) end
end

-- who may run a session: the leader, an assistant or the master looter
function CC.CanLead(name)
    name = name or CC.Me()
    if not (IsInGroup and IsInGroup()) then return name == CC.Me() end
    if CC.SameName(CC.MasterLooter(), name) then return true end
    local u = CC.UnitFor(name)
    if not u then return false end
    return (UnitIsGroupLeader and UnitIsGroupLeader(u)) or (UnitIsGroupAssistant and UnitIsGroupAssistant(u)) or false
end

-- guild rank index (0 = guild master) for a name, from the roster
local rankCache, rankStamp = {}, -1000
function CC.GuildRank(name)
    if not (IsInGuild and IsInGuild()) then return nil end
    -- your own rank comes straight from the game, no roster needed
    if (name == CC.Me() or name == CC.Short(UnitName("player"))) and GetGuildInfo then
        local _, rankName, rankIndex = GetGuildInfo("player")
        if rankIndex then return rankIndex, rankName end
    end
    if GetTime() - rankStamp > 30 then
        rankStamp = GetTime()
        wipe(rankCache)
        for i = 1, (GetNumGuildMembers and GetNumGuildMembers()) or 0 do
            local n, rankName, rankIndex, _, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
            n = CC.Short(n)
            if n then rankCache[n] = { index = rankIndex, name = rankName, class = class, online = online } end
        end
    end
    local r = CC.RosterEntry(name)
    if r then return r.index, r.name end
end
-- the roster may list names with or without surnames: match either way
function CC.RosterEntry(name)
    if not name then return nil end
    local r = rankCache[name]
    if r then return r end
    if CC.HasSurname(name) then return rankCache[CC.FirstName(name)] end
    local found
    for n, x in pairs(rankCache) do
        if CC.FirstName(n) == name then
            if found then return nil end   -- two players with this first name: can't tell
            found = x
        end
    end
    return found
end

-- class token for a name: group first, then guild roster
function CC.ClassOf(name)
    local u = CC.UnitFor(name)
    if u then return select(2, UnitClass(u)) end
    CC.GuildRank(name)
    local r = CC.RosterEntry(name)
    return r and r.class
end
function CC.GuildOnline(name)
    CC.GuildRank(name)
    local r = CC.RosterEntry(name)
    return r and r.online
end
function CC.ForgetRoster() rankStamp = -1000 end

function CC.RankName(index)
    if GuildControlGetRankName then
        local ok, n = pcall(GuildControlGetRankName, (index or 0) + 1)
        if ok and n and n ~= "" then return n end
    end
    return "Rank " .. tostring(index)
end

------------------------------------------------------------------------
-- attendance comes from Raid Tools when it is loaded
------------------------------------------------------------------------
local attCache, attStamp = {}, -1000
function CC.Attendance(name)
    if CC.Ledger then
        local pct = CC.Ledger.Attendance(name, 30)
        if pct then return pct end
    end
    return CC.FojjiAttendance(name)
end
function CC.FojjiAttendance(name)
    local F = Fojji()
    local RL = F and F.RaidLead
    if not (RL and RL.AttendanceTable) then return nil end
    if GetTime() - attStamp > 20 then
        attStamp = GetTime()
        wipe(attCache)
        local ok, rows = pcall(RL.AttendanceTable, RL, 30)
        if ok and type(rows) == "table" then
            for _, r in ipairs(rows) do attCache[r.name] = r.pct end
        end
    end
    return attCache[name]
end

------------------------------------------------------------------------
-- Coconomics is now Zugnomics. The first time Zugnomics loads with the old Coconomics folder
-- still installed, it copies Coconomics' saved data (CoconomicsDB) and turns Coconomics off.
-- For that one session Zugnomics stays quiet (no window, no messages to others), so the two
-- don't both run; a /reload finishes the move.
------------------------------------------------------------------------
local function copy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, x in pairs(v) do out[copy(k, seen)] = copy(x, seen) end
    return out
end
local function oldRunning()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return loaded and loaded("Coconomics") and true or false
end
local takeover = CreateFrame("Frame")
takeover:RegisterEvent("ADDON_LOADED")
takeover:RegisterEvent("PLAYER_LOGIN")
takeover:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= "Zugnomics" then return end
        local d = rawget(_G, "ZugnomicsDB")
        local fresh = type(d) ~= "table" or not d.zugSince
        local old = rawget(_G, "CoconomicsDB")
        if fresh and type(old) == "table" then
            ZugnomicsDB = copy(old)
            ZugnomicsDB.fromCoconomics = time()
            CC.copiedOld = true
        elseif fresh then
            ZugnomicsDB = type(d) == "table" and d or {}
        end
        ZugnomicsDB.zugSince = ZugnomicsDB.zugSince or time()
        if oldRunning() then
            CC.dormant = true
            local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
            if disable then pcall(disable, "Coconomics") end
        end
        return
    end
    -- logged in: tell them what happened
    if not CC.dormant then
        if CC.copiedOld then print("|cffb48cf0Zug|r|cffe6b84fnomics|r: your Coconomics data was copied over.") end
        return
    end
    StaticPopupDialogs.ZUGNOMICS_TAKEOVER = {
        text = (CC.copiedOld and "Coconomics is now |cffb48cf0Zug|r|cffe6b84fnomics|r.\n\nYour Coconomics data was copied over and Coconomics has been turned off. Reload to finish, then you can delete the Coconomics folder."
            or "|cffb48cf0Zug|r|cffe6b84fnomics|r replaces Coconomics, which has been turned off.\n\nReload to finish, then you can delete the Coconomics folder."),
        button1 = "Reload now", button2 = "Later",
        OnAccept = function() ReloadUI() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("ZUGNOMICS_TAKEOVER")
end)
