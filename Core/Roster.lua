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

------------------------------------------------------------------------
-- talents
--
-- WoW Forever uses the newer talent system (C_Traits: nodes with a position on the talent
-- frame). Each tree is sent as its name, points, background and "s": one entry per talent,
--   row,col,rank,max,spellID,edges        edges = the talents it leads to, as "row.col/row.col"
-- The talent's name and icon come from its spell, on whoever looks at it.
-- Clients with the old talent API (GetTalentInfo) still send "g": tier,col,rank,max,icon,name.
------------------------------------------------------------------------
local TREE_NAMES = {
    WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Feral Combat", "Restoration" },
}
RO.TREE_NAMES = TREE_NAMES
local function safe(t) return (tostring(t or ""):gsub("[;,|~%^/]", "")) end

-- the talent tree names, icons and backgrounds the game gives (two shapes of GetTalentTabInfo)
local function tabInfo()
    if not (GetNumTalentTabs and GetTalentTabInfo) then return nil end
    local ok, count = pcall(GetNumTalentTabs)
    if not ok or type(count) ~= "number" or count < 1 or count > 5 then return nil end
    local out = {}
    for tab = 1, count do
        local v = { pcall(GetTalentTabInfo, tab) }
        if v[1] then
            local name, icon, bg
            if type(v[2]) == "number" and type(v[3]) == "string" then name, icon, bg = v[3], v[5], v[7]
            else name, icon, bg = v[2], v[3], v[5] end
            out[tab] = { n = type(name) == "string" and name ~= "" and name or nil, ic = icon, bg = type(bg) == "string" and bg ~= "" and bg or nil }
        end
    end
    if not (out[1] and out[1].n) then return nil end
    return out
end

-- the spacing of a set of positions: the smallest gap between neighbours that isn't a stray
-- (half the middle gap or more). Returns it and the sorted distinct values.
local function spacing(values)
    local u, seen = {}, {}
    for _, v in ipairs(values) do if not seen[v] then seen[v] = true; u[#u + 1] = v end end
    table.sort(u)
    if #u < 2 then return 1, u end
    local gaps, sorted = {}, {}
    for i = 2, #u do gaps[#gaps + 1] = u[i] - u[i - 1]; sorted[#sorted + 1] = u[i] - u[i - 1] end
    table.sort(sorted)
    local mid = sorted[math.floor((#sorted + 1) / 2)]
    local best
    for _, d in ipairs(gaps) do if d >= 1 and d >= mid * 0.5 and (not best or d < best) then best = d end end
    return best or 1, u
end
-- the game sometimes gives a position ten times too big: bring it back when a tenth of it lines up
local function tame(v, others, step, far)
    local near
    for _, o in ipairs(others) do local d = math.abs(v - o); if not near or d < near then near = d end end
    if not near or near <= far * step then return v end
    for _, o in ipairs(others) do if math.abs(v / 10 - o) <= 0.25 * step then return o end end
    return nil
end

-- lay the talents out like the talent frame: trees side by side, rows shared by all trees
function RO.Layout(nodes, wantTrees)
    local xs, ys = {}, {}
    for i, n in ipairs(nodes) do xs[i], ys[i] = n.x, n.y end
    local sx0, sy0 = spacing(xs), spacing(ys)
    local keep, kx, ky = {}, {}, {}
    for i, n in ipairs(nodes) do
        local ox, oy = {}, {}
        for j, m in ipairs(nodes) do if j ~= i then ox[#ox + 1] = m.x; oy[#oy + 1] = m.y end end
        local x, y = tame(n.x, ox, sx0, 6), tame(n.y, oy, sy0, 3)
        if x and y then keep[#keep + 1] = n; kx[#kx + 1] = x; ky[#ky + 1] = y; n.gx, n.gy = x, y end
    end
    if #keep == 0 then return nil end
    local sx, ux = spacing(kx)
    local sy, uy = spacing(ky)
    local starts = { ux[1] }
    for i = 2, #ux do if ux[i] - ux[i - 1] > 1.5 * sx then starts[#starts + 1] = ux[i] end end
    -- the game says how many trees there are: when the gaps don't agree, the widest gaps split them
    if wantTrees and wantTrees >= 2 and #starts ~= wantTrees and #ux >= wantTrees then
        local gaps = {}
        for i = 2, #ux do gaps[#gaps + 1] = { i = i, d = ux[i] - ux[i - 1] } end
        table.sort(gaps, function(a, b) if a.d ~= b.d then return a.d > b.d end return a.i < b.i end)
        local cut = {}
        for k = 1, wantTrees - 1 do cut[k] = gaps[k].i end
        table.sort(cut)
        starts = { ux[1] }
        for _, i in ipairs(cut) do starts[#starts + 1] = ux[i] end
    end
    for _, n in ipairs(keep) do
        local t = 1
        for i = #starts, 1, -1 do if n.gx >= starts[i] then t = i; break end end
        n.tree = t
        n.col = math.floor((n.gx - starts[t]) / sx + 0.5) + 1
        n.row = math.floor((n.gy - uy[1]) / sy + 0.5) + 1
    end
    return keep, #starts
end

-- my talents from the newer talent system, or nil when the client doesn't have it
local function traitsTalents()
    local CT, TR = C_ClassTalents, C_Traits
    if not (CT and TR and CT.GetActiveConfigID and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo and TR.GetEntryInfo and TR.GetDefinitionInfo) then return nil end
    local ok, cfg = pcall(CT.GetActiveConfigID)
    if not ok or not cfg then return nil end
    local ok2, info = pcall(TR.GetConfigInfo, cfg)
    if not ok2 or type(info) ~= "table" or type(info.treeIDs) ~= "table" or not info.treeIDs[1] then return nil end
    local ok3, ids = pcall(TR.GetTreeNodes, info.treeIDs[1])
    if not ok3 or type(ids) ~= "table" or #ids == 0 then return nil end
    local nodes, byId, subs = {}, {}, {}
    for _, id in ipairs(ids) do
        local okN, n = pcall(TR.GetNodeInfo, cfg, id)
        if okN and type(n) == "table" and n.isVisible ~= false and tonumber(n.posX) and tonumber(n.posY) then
            local entry = (type(n.activeEntry) == "table" and n.activeEntry.entryID) or (n.entryIDs and n.entryIDs[1])
            local spell
            if entry then
                local okE, e = pcall(TR.GetEntryInfo, cfg, entry)
                if okE and type(e) == "table" and e.definitionID then
                    local okD, d = pcall(TR.GetDefinitionInfo, e.definitionID)
                    if okD and type(d) == "table" then spell = tonumber(d.spellID) or tonumber(d.overriddenSpellID) end
                end
            end
            local node = { id = id, x = tonumber(n.posX), y = tonumber(n.posY), max = tonumber(n.maxRanks) or 1,
                bought = tonumber(n.ranksPurchased) or 0, rank = tonumber(n.currentRank) or tonumber(n.ranksPurchased) or 0,
                spell = spell or 0, sub = tonumber(n.subTreeID), to = {} }
            for _, e in ipairs(n.visibleEdges or {}) do if type(e) == "table" and e.targetNode then node.to[#node.to + 1] = e.targetNode end end
            nodes[#nodes + 1] = node
            byId[id] = node
            if node.sub then subs[node.sub] = true end
        end
    end
    if #nodes == 0 then return nil end
    local tabs = tabInfo()
    local laid, count = RO.Layout(nodes, tabs and #tabs or 3)
    if not laid then return nil end
    -- tree names: the game's talent tabs, else its sub-trees, else the usual three for the class
    local class = select(2, UnitClass("player"))
    local out = {}
    for t = 1, math.min(count, 4) do out[t] = { list = {}, p = 0 } end
    for _, n in ipairs(laid) do
        local tr = out[n.tree]
        if tr then
            tr.p = tr.p + n.bought
            local edges = {}
            for _, to in ipairs(n.to) do
                local m = byId[to]
                if m and m.tree == n.tree and m.row then edges[#edges + 1] = m.row .. "." .. m.col end
            end
            tr.list[#tr.list + 1] = ("%d,%d,%d,%d,%d,%s"):format(n.row, n.col, n.rank, n.max, n.spell, table.concat(edges, "/"))
            if not tr.sub then tr.sub = n.sub end
        end
    end
    local result = {}
    for t, tr in ipairs(out) do
        local tab = tabs and tabs[t]
        local name = tab and tab.n
        if (not name or name:match("^Tree %d")) and tr.sub and TR.GetSubTreeInfo then
            local okS, si = pcall(TR.GetSubTreeInfo, cfg, tr.sub)
            if okS and type(si) == "table" and type(si.name) == "string" and si.name ~= "" then name = si.name end
        end
        if not name or name:match("^Tree %d") then name = TREE_NAMES[class or ""] and TREE_NAMES[class][t] or ("Tree " .. t) end
        result[t] = { n = safe(name), p = tr.p, s = table.concat(tr.list, ";"),
            ic = tab and (type(tab.ic) == "number" or type(tab.ic) == "string") and safe(tab.ic) or nil,
            bg = tab and tab.bg and tab.bg:gsub("[^%w_]", "") or nil }
    end
    return result
end

-- the old talent API (one tab per tree, GetTalentInfo per talent)
local function classicTalents(inspect)
    local out = {}
    local tabs = GetNumTalentTabs and GetNumTalentTabs(inspect) or 0
    for tab = 1, math.min(tabs, 3) do
        local name, _, points, bg = GetTalentTabInfo(tab, inspect)
        if type(name) ~= "string" then return nil end   -- the newer shape: this client uses C_Traits
        local taken, grid, sum = {}, {}, 0
        local n = GetNumTalents and GetNumTalents(tab, inspect) or 0
        for i = 1, n do
            local tname, icon, tier, column, rank, maxRank = GetTalentInfo(tab, i, inspect)
            if type(tname) == "string" and type(tier) == "number" then
                tname = safe(tname)
                rank, maxRank = rank or 0, maxRank or rank or 0
                if rank > 0 then taken[#taken + 1] = ("%s %d/%d"):format(tname, rank, maxRank); sum = sum + rank end
                grid[#grid + 1] = ("%d,%d,%d,%d,%s,%s"):format(tier, column or 1, rank, maxRank, safe(icon), tname)
            end
        end
        if #grid == 0 then return nil end
        if type(points) ~= "number" then points = sum end
        out[tab] = { n = name, p = points, t = table.concat(taken, ";"), g = table.concat(grid, ";"),
            bg = type(bg) == "string" and bg:gsub("[^%w_]", "") or nil }
    end
    return out[1] and out or nil
end

local function talentsOf(inspect)
    if not inspect then
        local ok, t = pcall(traitsTalents)
        if ok and t and t[1] then return t end
    end
    local ok, t = pcall(classicTalents, inspect)
    return ok and t or {}
end

-- a talent's name and icon, from its spell
local spellCache = {}
local function spellInfo(id)
    if not id or id == 0 then return nil end
    local c = spellCache[id]
    if c and c.name then return c.name, c.icon end
    local name, icon
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, i = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(i) == "table" then name, icon = i.name, i.iconID end
    end
    if not name and GetSpellInfo then
        local ok, n, _, ic = pcall(GetSpellInfo, id)
        if ok then name, icon = n, ic end
    end
    if not icon and C_Spell and C_Spell.GetSpellTexture then
        local ok, ic = pcall(C_Spell.GetSpellTexture, id); if ok then icon = ic end
    end
    spellCache[id] = { name = name, icon = icon }
    return name, icon
end

-- a tree's talents: { {tier, col, rank, max, icon, name, spell, edges = { {row, col} } }, ... }
function RO.Grid(tree)
    local out = {}
    if not tree then return out end
    if tree.s and tree.s ~= "" then
        for item in tree.s:gmatch("[^;]+") do
            local r, c, k, m, sp, e = item:match("^(%d+),(%d+),(%d+),(%d+),(%d+),?(.*)$")
            if r then
                local spell = tonumber(sp)
                local name, icon = spellInfo(spell)
                local edges = {}
                for er, ec in (e or ""):gmatch("(%d+)%.(%d+)") do edges[#edges + 1] = { tonumber(er), tonumber(ec) } end
                out[#out + 1] = { tier = tonumber(r), col = tonumber(c), rank = tonumber(k), max = tonumber(m), spell = spell,
                    icon = icon, name = name or "Talent", edges = edges }
            end
        end
        return out
    end
    for item in (tree.g or ""):gmatch("[^;]+") do
        local t, c, r, m, icon, name = item:match("^(%d+),(%d+),(%d+),(%d+),([^,]*),(.*)$")
        if t then out[#out + 1] = { tier = tonumber(t), col = tonumber(c), rank = tonumber(r), max = tonumber(m), icon = tonumber(icon) or (icon ~= "" and icon or nil), name = name, edges = {} } end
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
        ri = UnitRace and select(3, UnitRace("player")) or nil, sx = UnitSex and UnitSex("player") or nil,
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
        r = type(d.r) == "string" and d.r:sub(1, 24) or nil, ri = tonumber(d.ri), sx = (d.sx == 2 or d.sx == 3) and d.sx or nil,
        t = time(), src = "addon", g = {}, tl = {}, pr = {} }
    if type(d.g) == "table" then
        for _, s in ipairs(RO.SLOTS) do
            local str = d.g[s[1]] or d.g[tostring(s[1])]
            if type(str) == "string" and #str <= 80 and str:match("^item:%d+[%-%d:]*$") then p.g[s[1]] = str end
        end
    end
    if type(d.tl) == "table" then
        for i = 1, 4 do
            local x = d.tl[i]
            if type(x) == "table" then
                p.tl[i] = { n = type(x.n) == "string" and x.n:sub(1, 30) or ("Tree " .. i), p = tonumber(x.p) or 0, t = type(x.t) == "string" and x.t:sub(1, 900) or "",
                    g = type(x.g) == "string" and x.g:sub(1, 4000) or nil, s = type(x.s) == "string" and x.s:sub(1, 3000) or nil,
                    ic = (type(x.ic) == "string" or type(x.ic) == "number") and tostring(x.ic):sub(1, 120) or nil, bg = type(x.bg) == "string" and x.bg:match("^[%w_]+$") and x.bg:sub(1, 40) or nil }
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
for _, e in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end   -- the newer talent system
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
                ri = UnitRace and select(3, UnitRace(x.unit)) or had.ri, sx = UnitSex and UnitSex(x.unit) or had.sx,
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
