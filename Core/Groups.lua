local _, CC = ...

--[[ Group setups: eight groups of five, saved by name, applied to the raid.
Text format is the same as FojjiCore's, so setups move between the two:
  #Title,1-Name,Name,Name,2-Name,...      a class name ("Warrior") fills a slot with any spare player of that class ]]

local G = {}
CC.Groups = G

local CLASSES = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
G.CLASSES = CLASSES
local BY_WORD = {}
for token, word in pairs(CLASSES) do BY_WORD[word:lower()] = token end

-- a first guess at someone's role, from their class
local GUESS = { WARRIOR = "D", ROGUE = "D", MAGE = "D", WARLOCK = "D", HUNTER = "D", PRIEST = "H", PALADIN = "H", SHAMAN = "H", DRUID = "H" }
G.ROLE_LABEL = { T = "Tank", H = "Heal", D = "DPS" }

local function trim(s) return CC.Trim(s) end
local function db()
    local d = CC.DB()
    d.groups = d.groups or {}
    d.groups.list = d.groups.list or {}
    return d.groups
end
local function changed() CC:Fire("GROUPS") end

function G.New(name)
    local s = { name = name or "New setup", groups = {}, roles = {} }
    for g = 1, 8 do s.groups[g] = {} end
    return s
end
function G.List() return db().list end
function G.Current()
    local d = db()
    local s = d.list[d.cur or 0]
    if not s then
        s = d.work or G.New("Unsaved setup")
        d.work = s
    end
    s.roles = s.roles or {}
    for g = 1, 8 do s.groups[g] = s.groups[g] or {} end
    return s
end
function G.Select(i) db().cur = i; changed() end
function G.CurrentIndex() return db().cur end

function G.Count(s)
    local n = 0
    for g = 1, 8 do for k = 1, 5 do if (s.groups[g] or {})[k] then n = n + 1 end end end
    return n
end

-- where someone is in a setup
function G.Find(s, name)
    for g = 1, 8 do for k = 1, 5 do if s.groups[g][k] == name then return g, k end end end
end

-- put a name in a slot; whoever was there swaps into the old spot (or leaves)
function G.Place(s, name, g, k)
    local og, ok = G.Find(s, name)
    local there = s.groups[g][k]
    if og then s.groups[og][ok] = there else there = nil end
    s.groups[g][k] = name
    changed()
end
function G.Remove(s, g, k) s.groups[g][k] = nil; changed() end
function G.Clear(s) for g = 1, 8 do s.groups[g] = {} end; changed() end

function G.Role(s, name)
    if s.roles[name] then return s.roles[name] end
    local class = CC.ClassOf(name)
    return class and GUESS[class] or "D"
end
function G.CycleRole(s, name)
    local nextRole = { T = "H", H = "D", D = "T" }
    s.roles[name] = nextRole[G.Role(s, name)]
    changed()
end

------------------------------------------------------------------------
-- saving
------------------------------------------------------------------------
function G.Save(s, name)
    local d = db()
    name = trim(name or s.name or "")
    if name == "" then name = "Setup " .. (#d.list + 1) end
    s.name = name
    for i, old in ipairs(d.list) do
        if old == s or old.name == name then d.list[i] = s; d.cur = i; d.work = nil; changed(); return i end
    end
    d.list[#d.list + 1] = s
    d.cur = #d.list
    d.work = nil
    changed()
    return d.cur
end
function G.Delete(i)
    local d = db()
    table.remove(d.list, i)
    d.cur = nil
    changed()
end
function G.Duplicate(s)
    local c = G.New(s.name)
    for g = 1, 8 do for k = 1, 5 do c.groups[g][k] = s.groups[g][k] end end
    for n, r in pairs(s.roles or {}) do c.roles[n] = r end
    return c
end

------------------------------------------------------------------------
-- text in and out (FojjiCore's format)
------------------------------------------------------------------------
function G.Export(s, withTitle)
    local parts = {}
    if withTitle and s.name then parts[1] = "#" .. s.name end
    for g = 1, 8 do
        local first = true
        for k = 1, 5 do
            local n = s.groups[g][k]
            if n then parts[#parts + 1] = (first and (g .. "-") or "") .. n; first = false end
        end
    end
    return table.concat(parts, ",")
end

function G.Parse(text, defaultName)
    text = (text or ""):gsub("\r", ""):gsub("[\n;|]", ",")
    local out, warn = {}, {}
    local cur, g
    local function start(title) cur = G.New(title); out[#out + 1] = cur; g = 1 end
    for token in (text .. ","):gmatch("([^,]*),") do
        local t = trim(token)
        if t:sub(1, 1) == "#" then
            start(trim(t:sub(2)) ~= "" and trim(t:sub(2)) or nil)
        elseif t ~= "" then
            if not cur then start(defaultName) end
            local num, rest = t:match("^[Gg]?(%d+)%s*[%-%.:%)]%s*(.*)$")
            if num then
                num = tonumber(num)
                if num >= 1 and num <= 8 then g = num else warn[#warn + 1] = "group " .. num .. " ignored (1-8 only)" end
                t = trim(rest)
            end
            if t ~= "" then
                local grp, placed = cur.groups[g], false
                for k = 1, 5 do if not grp[k] then grp[k] = t; placed = true; break end end
                if not placed then warn[#warn + 1] = t .. " skipped (group " .. g .. " is full)" end
            end
        end
    end
    for i, s in ipairs(out) do if not s.name then s.name = defaultName or ("Imported " .. i) end end
    return out, warn
end

function G.Import(text, name)
    local list, warn = G.Parse(text, name)
    local n = 0
    for _, s in ipairs(list) do
        if G.Count(s) > 0 then G.Save(s, s.name); n = n + 1 end
    end
    for _, w in ipairs(warn) do CC.Print("|cfff4a259" .. w .. "|r") end
    return n
end

-- FojjiCore's saved setups, copied once
function G.CopyFromFojji()
    local f = FojjiCoreDB and FojjiCoreDB.groupSetups and FojjiCoreDB.groupSetups.list
    if type(f) ~= "table" then return 0 end
    local n = 0
    for _, old in ipairs(f) do
        if type(old) == "table" and type(old.groups) == "table" then
            local s = G.New(old.name or "From FojjiCore")
            for g = 1, 8 do
                local src = old.groups[g] or {}
                for k = 1, 5 do if type(src[k]) == "string" then s.groups[g][k] = src[k] end end
            end
            if G.Count(s) > 0 then
                local exists = false
                for _, have in ipairs(db().list) do if have.name == s.name then exists = true end end
                if not exists then db().list[#db().list + 1] = s; n = n + 1 end
            end
        end
    end
    if n > 0 then changed() end
    return n
end

------------------------------------------------------------------------
-- the raid as it is now
------------------------------------------------------------------------
function G.RaidRoster()
    local out = {}
    if IsInRaid and IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local name, rank, sub, _, _, class, _, online = GetRaidRosterInfo(i)
            name = CC.Short(name)
            if name then out[#out + 1] = { name = name, class = class, group = sub, index = i, online = online, rank = rank } end
        end
    else
        for i, u in ipairs(CC.GroupUnits()) do
            local name = CC.Short(UnitName(u))
            if name then out[#out + 1] = { name = name, class = select(2, UnitClass(u)), group = 1, index = i, online = true } end
        end
    end
    return out
end

function G.FromRaid(s)
    G.Clear(s)
    for _, p in ipairs(G.RaidRoster()) do
        local grp = s.groups[p.group or 1]
        for k = 1, 5 do if not grp[k] then grp[k] = p.name; break end end
    end
    changed()
end

-- online guild members, for planning a bench
function G.GuildOnline()
    local out = {}
    if not (IsInGuild and IsInGuild()) then return out end
    for i = 1, (GetNumGuildMembers and GetNumGuildMembers()) or 0 do
        local name, _, _, _, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
        name = CC.Short(name)
        if name and online then out[#out + 1] = { name = name, class = class } end
    end
    return out
end

------------------------------------------------------------------------
-- applying: moves players one step at a time until the raid matches
------------------------------------------------------------------------
local need, passes, gen = nil, 0, 0
local busy = false
function G.Busy() return busy end

local function canMove()
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    if UnitIsGroupAssistant and UnitIsGroupAssistant("player") then return true end
    return false
end
G.CanMove = canMove

local function fighting()
    local list
    for i = 1, GetNumGroupMembers() do
        local u = "raid" .. i
        if UnitAffectingCombat and UnitAffectingCombat(u) then list = (list and list .. ", " or "") .. (UnitName(u) or "?") end
    end
    return list
end

local driver = CreateFrame("Frame")
local function finish(msg)
    need, busy = nil, false
    driver:UnregisterEvent("GROUP_ROSTER_UPDATE")
    if msg then CC.Print(msg) end
    changed()
end

local step
local function later(delay)
    gen = gen + 1
    local mine = gen
    C_Timer.After(delay, function() if mine == gen and need then step() end end)
end

step = function()
    if not need then return end
    passes = passes + 1
    if passes > 40 then return finish("|cffff8f80Group sort stopped|r - the raid did not settle.") end
    local f = fighting()
    if f then return finish("|cffff8f80Group sort stopped|r - in combat: " .. f) end
    local cur, id, size = {}, {}, {}
    for g = 1, 8 do size[g] = 0 end
    for i = 1, GetNumGroupMembers() do
        local name, _, sub = GetRaidRosterInfo(i)
        name = CC.Short(name)
        if name then cur[name] = sub; id[name] = i; size[sub] = size[sub] + 1 end
    end
    local moved = false
    for name, want in pairs(need) do
        local have = cur[name]
        if have and have ~= want and size[want] < 5 then
            SetRaidSubgroup(id[name], want)
            size[have], size[want] = size[have] - 1, size[want] + 1
            cur[name] = want
            moved = true
        end
    end
    if moved then return later(2) end
    local used = {}
    for name, want in pairs(need) do
        local have = cur[name]
        if have and have ~= want and not used[name] then
            for other, og in pairs(cur) do
                if og == want and not used[other] and need[other] ~= og then
                    SwapRaidSubgroup(id[name], id[other])
                    used[name], used[other] = true, true
                    moved = true
                    break
                end
            end
        end
    end
    if moved then return later(2) end
    finish("|cffa9d98bGroups sorted.|r")
end

driver:SetScript("OnEvent", function() later(0.4) end)

function G.Apply(s)
    if not s then return end
    if not (IsInRaid and IsInRaid()) then CC.Print("You need to be in a raid."); return end
    if not canMove() then CC.Print("You need to be raid leader or assistant to move players."); return end
    local f = fighting()
    if f then CC.Print("|cffff8f80Can't sort in combat:|r " .. f); return end
    local roster = G.RaidRoster()
    local byName, missing = {}, {}
    for _, p in ipairs(roster) do byName[p.name:lower()] = p end
    need = {}
    local classSlots = {}
    for g = 1, 8 do
        for k = 1, 5 do
            local n = s.groups[g][k]
            if n then
                local token = BY_WORD[n:lower()]
                if token then classSlots[#classSlots + 1] = { g = g, class = token }
                else
                    local p = byName[CC.Short(n):lower()]
                    if p and not need[p.name] then need[p.name] = g else missing[#missing + 1] = n end
                end
            end
        end
    end
    local spare = {}
    for _, p in ipairs(roster) do if not need[p.name] then spare[#spare + 1] = p end end
    for _, slot in ipairs(classSlots) do
        local hit
        for i, p in ipairs(spare) do if p.class == slot.class then hit = i; break end end
        if hit then need[spare[hit].name] = slot.g; table.remove(spare, hit) else missing[#missing + 1] = CLASSES[slot.class] end
    end
    if #missing > 0 then CC.Print("|cfff4a259Not in the raid:|r " .. table.concat(missing, ", ")) end
    if not next(need) then return finish("Nobody from \"" .. (s.name or "?") .. "\" is in the raid.") end
    busy, passes = true, 0
    driver:RegisterEvent("GROUP_ROSTER_UPDATE")
    CC.Print("Applying \"" .. (s.name or "setup") .. "\"…")
    changed()
    step()
end

-- first login: offer FojjiCore's setups
CC:On("LOGIN", function()
    local d = db()
    if d.copiedFojji then return end
    C_Timer.After(3, function()
        local n = G.CopyFromFojji()
        d.copiedFojji = true
        if n > 0 then CC.Print(("Copied %d group setup%s from FojjiCore."):format(n, n == 1 and "" or "s")) end
    end)
end)
