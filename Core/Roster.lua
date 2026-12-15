local _, CC = ...
local L = CC.Ledger

-- Roster: every guild member's gear, talents, professions, resistances and attunements.
-- Raiders with Coconomics share their own profile (at login, and when their gear or talents
-- change); anyone else in your group can be inspected when they're close.
local RO = {}
CC.Roster = RO

-- equipment slots in the order the character sheet shows them
RO.SLOTS = {
    { 1, "Head" }, { 2, "Neck" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 4, "Shirt" }, { 19, "Tabard" }, { 9, "Wrist" },
    { 10, "Hands" }, { 6, "Waist" }, { 7, "Legs" }, { 8, "Feet" }, { 11, "Ring" }, { 12, "Ring" }, { 13, "Trinket" }, { 14, "Trinket" },
    { 16, "Main hand" }, { 17, "Off hand" }, { 18, "Ranged" },
}
-- slots an enchant goes on (off hand only for a shield or a weapon)
RO.ENCHANTABLE = { [1] = true, [3] = true, [5] = true, [7] = true, [8] = true, [9] = true, [10] = true, [15] = true, [16] = true, [17] = true }
local OFFHAND_OK = { INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }
local NO_ILVL = { [4] = true, [19] = true }   -- shirt and tabard don't count

function RO.Data()
    local d = CC.DB()
    d.roster = d.roster or {}
    return d.roster
end
-- item level over time, one point per snapshot that changed it (the last 30)
function RO.History(name)
    local d = CC.DB()
    d.rosterHist = d.rosterHist or {}
    return d.rosterHist[name] or {}
end
local function note(name, p)
    local il, loading = RO.ItemLevel(p)
    if not il or loading then return end
    local d = CC.DB()
    d.rosterHist = d.rosterHist or {}
    local h = d.rosterHist[name] or {}
    if h[#h] and h[#h].il == il then return end
    h[#h + 1] = { t = p.t or time(), il = il }
    while #h > 30 do table.remove(h, 1) end
    d.rosterHist[name] = h
end
CC:On("ROSTER", function(name) local p = name and RO.Data()[name]; if p then note(name, p) end end)
function RO.Get(name) return name and RO.Data()[name] end

------------------------------------------------------------------------
-- reading a character: mine, or an inspected one
------------------------------------------------------------------------
local function itemString(link) return link and link:match("|H(item:[%-%d:]+)|h") end
function RO.LinkFor(s)
    if type(s) ~= "string" or not s:match("^item:%d+") then return nil end
    local name, link = GetItemInfo(s)
    return link or s
end

local function gearOf(unit)
    local g = {}
    for _, s in ipairs(RO.SLOTS) do
        local link = GetInventoryItemLink(unit, s[1])
        local str = itemString(link)
        if str then g[s[1]] = str end
    end
    return g
end

-- each talent tree: its name, points, background, the talents taken ("Name r/m"), and the
-- whole grid ("tier,column,rank,max,icon,name" per talent) to draw it like the talent frame
local function talentsOf(inspect)
    local out = {}
    local tabs = GetNumTalentTabs and GetNumTalentTabs(inspect) or 0
    for tab = 1, math.min(tabs, 3) do
        local name, _, points, bg = GetTalentTabInfo(tab, inspect)
        -- some clients put the points in another place: count them from the talents if needed
        local taken, grid, sum = {}, {}, 0
        local n = GetNumTalents and GetNumTalents(tab, inspect) or 0
        for i = 1, n do
            local tname, icon, tier, column, rank, maxRank = GetTalentInfo(tab, i, inspect)
            if tname then
                tname = tname:gsub("[;,|]", "")
                rank, maxRank = rank or 0, maxRank or rank or 0
                if rank > 0 then taken[#taken + 1] = ("%s %d/%d"):format(tname, rank, maxRank); sum = sum + rank end
                if tier and column then grid[#grid + 1] = ("%d,%d,%d,%d,%s,%s"):format(tier, column, rank, maxRank, tostring(icon or ""):gsub("[;,]", ""), tname) end
            end
        end
        if type(points) ~= "number" then points = sum end
        out[tab] = { n = name or ("Tree " .. tab), p = points, t = table.concat(taken, ";"), g = table.concat(grid, ";"),
            bg = type(bg) == "string" and bg:gsub("[^%w_]", "") or nil }
    end
    return out
end
-- a tree's grid: { {tier, col, rank, max, icon, name}, ... }
function RO.Grid(tree)
    local out = {}
    for item in ((tree and tree.g) or ""):gmatch("[^;]+") do
        local t, c, r, m, icon, name = item:match("^(%d+),(%d+),(%d+),(%d+),([^,]*),(.*)$")
        if t then out[#out + 1] = { tier = tonumber(t), col = tonumber(c), rank = tonumber(r), max = tonumber(m), icon = tonumber(icon) or (icon ~= "" and icon or nil), name = name } end
    end
    return out
end

-- professions and their skill, from the skills list
local PROF = {}
for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining", "Skinning",
    "Tailoring", "Jewelcrafting", "Inscription", "Cooking", "First Aid", "Fishing" }) do PROF[p] = true end
local function professions()
    local out = {}
    if not GetNumSkillLines then return out end
    for i = 1, GetNumSkillLines() do
        local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
        if name and not header and PROF[name] then out[#out + 1] = ("%s %d/%d"):format(name, rank or 0, max or 0) end
    end
    return out
end

function RO.Mine()
    local GC = CC.GearCheck
    return {
        v = CC.VERSION, lv = UnitLevel("player"), c = select(2, UnitClass("player")), r = UnitRace and UnitRace("player") or nil,
        g = gearOf("player"), tl = talentsOf(false), pr = professions(),
        rs = GC and GC.MyResists() or nil, at = GC and GC.MyAttunements() or nil,
        t = time(), src = "addon",
    }
end

------------------------------------------------------------------------
-- what a profile tells us
------------------------------------------------------------------------
-- average item level of what's worn (nil while items are loading)
function RO.ItemLevel(p)
    if not (p and p.g) then return nil end
    local sum, n, missing = 0, 0, false
    for _, s in ipairs(RO.SLOTS) do
        local str = p.g[s[1]]
        if str and not NO_ILVL[s[1]] then
            local _, _, ilvl = CC.ItemInfo(str)
            if ilvl then sum = sum + ilvl; n = n + 1 else missing = true end
        end
    end
    if n == 0 then return nil end
    return math.floor(sum / n + 0.5), missing
end
function RO.Enchanted(str) local e = str and str:match("^item:%d+:(%d*)") return e and e ~= "" and tonumber(e) > 0 end
-- enchantable slots worn without an enchant
function RO.MissingEnchants(p)
    local out = {}
    if not (p and p.g) then return out end
    for _, s in ipairs(RO.SLOTS) do
        local str = p.g[s[1]]
        if str and RO.ENCHANTABLE[s[1]] and not RO.Enchanted(str) then
            local ok = true
            if s[1] == 17 then local _, _, _, loc = CC.ItemInfo(str); ok = OFFHAND_OK[loc or ""] or false end
            if ok then out[#out + 1] = s[2] end
        end
    end
    return out
end
-- "Holy 31/20/0": the tree with the most points, then all three
function RO.Spec(p)
    local t = p and p.tl
    if not (t and t[1]) then return nil end
    local best, pts = 1, {}
    for i, x in ipairs(t) do pts[i] = x.p or 0; if (x.p or 0) > (t[best].p or 0) then best = i end end
    if (t[best].p or 0) == 0 then return "No talents", table.concat(pts, "/") end
    return t[best].n, table.concat(pts, "/")
end

------------------------------------------------------------------------
-- sharing
------------------------------------------------------------------------
local function clean(d, who)
    if type(d) ~= "table" then return nil end
    local p = { v = type(d.v) == "string" and d.v:sub(1, 12) or nil, lv = tonumber(d.lv), c = type(d.c) == "string" and d.c:upper():sub(1, 12) or nil,
        r = type(d.r) == "string" and d.r:sub(1, 24) or nil,
        t = time(), src = "addon", g = {}, tl = {}, pr = {} }
    if type(d.g) == "table" then
        for _, s in ipairs(RO.SLOTS) do
            local str = d.g[s[1]] or d.g[tostring(s[1])]
            if type(str) == "string" and #str <= 80 and str:match("^item:%d+[%-%d:]*$") then p.g[s[1]] = str end
        end
    end
    if type(d.tl) == "table" then
        for i = 1, 3 do
            local x = d.tl[i]
            if type(x) == "table" then
                p.tl[i] = { n = type(x.n) == "string" and x.n:sub(1, 30) or ("Tree " .. i), p = tonumber(x.p) or 0, t = type(x.t) == "string" and x.t:sub(1, 900) or "",
                    g = type(x.g) == "string" and x.g:sub(1, 4000) or nil, bg = type(x.bg) == "string" and x.bg:match("^[%w_]+$") and x.bg:sub(1, 40) or nil }
            end
        end
    end
    if type(d.pr) == "table" then for i = 1, math.min(#d.pr, 8) do if type(d.pr[i]) == "string" then p.pr[#p.pr + 1] = d.pr[i]:sub(1, 40) end end end
    if type(d.rs) == "table" then p.rs = {}; for k, v in pairs(d.rs) do if type(k) == "string" and #k <= 3 then p.rs[k] = tonumber(v) end end end
    if type(d.at) == "table" then p.at = {}; for k, v in pairs(d.at) do if type(k) == "string" and #k <= 8 then p.at[k] = v == true end end end
    return p
end

local lastSent = -1000
function RO.Share(force)
    if not (IsInGuild and IsInGuild()) then return end
    if not force and GetTime() - lastSent < 60 then return end
    lastSent = GetTime()
    local ok, mine = pcall(RO.Mine)
    if not ok then return end
    RO.Data()[CC.Me()] = mine
    CC.Send("PX", mine, "GUILD")
    CC:Fire("ROSTER", CC.Me())
end

-- ask everyone with Coconomics for their profile (when the roster is opened; not too often)
local lastAsk = -1000
function RO.AskAll(force)
    if not (IsInGuild and IsInGuild()) or GetTime() - lastAsk < (force and 30 or 300) then return end
    lastAsk = GetTime()
    CC.Send("PQ", {}, "GUILD")
end

local answered = {}
CC:On("COMM", function(kind, d, who, channel)
    if who == CC.Me() then return end
    if kind == "PX" then
        if not CC.GuildRank(who) and not CC.UnitFor(who) then return end   -- guild or group only
        local p = clean(d, who)
        if p then RO.Data()[who] = p; CC:Fire("ROSTER", who) end
    elseif kind == "PQ" then
        if not CC.GuildRank(who) then return end
        if answered[who] and GetTime() - answered[who] < 60 then return end
        answered[who] = GetTime()
        C_Timer.After(math.random(10, 60) / 10, function()
            local ok, mine = pcall(RO.Mine)
            if not ok then return end
            RO.Data()[CC.Me()] = mine
            CC.Send("PX", mine, "WHISPER", who)
        end)
    end
end)

------------------------------------------------------------------------
-- inspecting someone without Coconomics (in your group and close by)
------------------------------------------------------------------------
local inspecting
function RO.CanInspect(name)
    local u = CC.UnitFor(name)
    return u and u ~= "player" and CanInspect and CanInspect(u) and (not CheckInteractDistance or CheckInteractDistance(u, 1)) and true or false
end
function RO.Inspect(name)
    local u = CC.UnitFor(name)
    if not u or not RO.CanInspect(name) then CC.Print(name .. " has to be in your group and close by to inspect."); return false end
    inspecting = { unit = u, guid = UnitGUID(u), name = name }
    NotifyInspect(u)
    C_Timer.After(4, function() if inspecting and inspecting.name == name then inspecting = nil end end)
    return true
end
local ev = CreateFrame("Frame")
ev:RegisterEvent("INSPECT_READY")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("CHARACTER_POINTS_CHANGED")
ev:RegisterEvent("SKILL_LINES_CHANGED")
local pending
ev:SetScript("OnEvent", function(_, event, guid)
    if event == "INSPECT_READY" then
        local x = inspecting
        if not x or guid ~= x.guid then return end
        inspecting = nil
        C_Timer.After(0.4, function()
            if UnitGUID(x.unit) ~= x.guid then return end
            local had = RO.Data()[x.name] or {}
            local ok, tl = pcall(talentsOf, true)
            RO.Data()[x.name] = {
                lv = UnitLevel(x.unit), c = select(2, UnitClass(x.unit)), r = UnitRace and UnitRace(x.unit) or had.r, g = gearOf(x.unit),
                tl = (ok and tl and tl[1]) and tl or had.tl, pr = had.pr, rs = had.rs, at = had.at, v = had.v,
                t = time(), src = "inspect",
            }
            if ClearInspectPlayer then ClearInspectPlayer() end
            CC:Fire("ROSTER", x.name)
        end)
        return
    end
    -- my gear, talents or professions changed: share a little later (changes come in bursts)
    if pending then return end
    pending = true
    C_Timer.After(15, function() pending = false; RO.Share() end)
end)

CC:On("LOGIN", function()
    C_Timer.After(20, function() RO.Share(true) end)
    -- forget profiles not seen for two months
    local cutoff = time() - 60 * 86400
    for n, p in pairs(RO.Data()) do if (p.t or 0) < cutoff then RO.Data()[n] = nil end end
end)

------------------------------------------------------------------------
-- everyone to show: the guild roster, plus group members from outside the guild
------------------------------------------------------------------------
function RO.Members()
    local out, seen = {}, {}
    local n = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, n do
        local name, rank, rankIndex, level, _, zone, note, officerNote, online, _, class = GetGuildRosterInfo(i)
        name = CC.Short(name)
        if name and not seen[name] then
            seen[name] = true
            local y, m, dd, h = 0, 0, 0, 0
            if not online and GetGuildRosterLastOnline then y, m, dd, h = GetGuildRosterLastOnline(i) end
            out[#out + 1] = { name = name, rank = rank, ri = rankIndex, lv = level, zone = zone, note = note, onote = officerNote,
                online = online and true or false, class = class, last = (y or 0) * 365 + (m or 0) * 30 + (dd or 0) + (h or 0) / 24, guild = true }
        end
    end
    for _, u in ipairs(CC.GroupUnits()) do
        local name = CC.Short(UnitName(u))
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, lv = UnitLevel(u), class = select(2, UnitClass(u)), online = UnitIsConnected and UnitIsConnected(u) or true, guild = false }
        end
    end
    for _, m in ipairs(out) do
        local p = RO.Get(m.name)
        m.p = p
        m.class = m.class or (p and p.c)
        m.inRaid = CC.UnitFor(m.name) ~= nil
    end
    return out
end

-- this player's raid record: attendance and what they won
function RO.Record(name)
    local won, last = 0, nil
    local cutoff = time() - 30 * 86400
    for _, e in ipairs(CC.History()) do
        if e.w and CC.SameName(e.w, name) then
            if (e.t or 0) >= cutoff then won = won + 1 end
            if not last or (e.t or 0) > (last.t or 0) then last = e end
        end
    end
    local pct, there, total
    if L.Attendance then pct, there, total = L.Attendance(name, 30) end
    return { won30 = won, last = last, att = pct, there = there, total = total }
end
