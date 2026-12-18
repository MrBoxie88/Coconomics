local _, CC = ...
local L = CC.Ledger

-- Roster: every guild member's professions, resistances and attunements, with their raid
-- record. Raiders with Zugnomics share their profile at login and when their skills change.
local RO = {}
CC.Roster = RO

function RO.Data()
    local d = CC.DB()
    d.roster = d.roster or {}
    return d.roster
end
-- a profile by name; the game leaves surnames out of some names, so "Rafa" finds "Rafa Boxie"
-- (and the other way round) when only one player fits
function RO.Get(name)
    if not name then return nil end
    local d = RO.Data()
    -- the newest of the profiles that could be this player (an old one can sit under the other
    -- spelling of the name); two different players with the same first name: only an exact match
    local found, firsts = nil, {}
    for n, p in pairs(d) do
        if CC.SameName(n, name) then
            firsts[#firsts + 1] = n
            if not found or (p.t or 0) > (found.t or 0) then found = p end
        end
    end
    local surnames = 0
    for _, n in ipairs(firsts) do if CC.HasSurname(n) then surnames = surnames + 1 end end
    if surnames > 1 then return d[name] end
    return found
end

-- my own profile, read fresh (a few seconds at most), so my own gear and talents always show
local mineAt, mineCache = -100, nil
function RO.MineNow()
    if GetTime() - mineAt > 3 or not mineCache then
        local ok, m = pcall(RO.Mine)
        if ok and m then mineCache = m; mineAt = GetTime(); RO.Data()[CC.Me()] = m end
    end
    return mineCache
end

-- professions and their skill, from the skills list
local PROF = {}
for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining", "Skinning",
    "Tailoring", "Jewelcrafting", "Inscription", "Cooking", "First Aid", "Fishing" }) do PROF[p] = true end
local function professions()
    local out = {}
    -- WoW Forever has no skills list (GetNumSkillLines is gone): GetProfessions gives the indexes
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, f = pcall(GetProfessions)
        if ok then
            local list = { a, b, c, d, e, f }
            for i = 1, 6 do
                local idx = list[i]
                if idx then
                    local okI, name, _, rank, max = pcall(GetProfessionInfo, idx)
                    if okI and type(name) == "string" then out[#out + 1] = ("%s %d/%d"):format(name, rank or 0, max or 0) end
                end
            end
        end
        if #out > 0 then return out end
    end
    if not (GetNumSkillLines and GetSkillLineInfo) then return out end
    for i = 1, GetNumSkillLines() do
        local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
        if name and not header and PROF[name] then out[#out + 1] = ("%s %d/%d"):format(name, rank or 0, max or 0) end
    end
    return out
end

------------------------------------------------------------------------
-- gear: every slot's item string, from your own character (measured on WoW Forever: links,
-- item levels and icons all work; GetAverageItemLevel doesn't, so the average is worked out here)
------------------------------------------------------------------------
RO.SLOTS = 19
local NO_ILVL = { [4] = true, [19] = true }   -- shirt and tabard

local function itemString(link)
    local s = type(link) == "string" and link:match("|H(item:[^|]+)|h") or (type(link) == "string" and link:match("^item:[%d:%-]+$") and link)
    if not s then return nil end
    return (s:gsub(":+$", ""))
end
RO.ItemString = itemString

function RO.ItemLevel(link)
    if not link then return nil end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, x = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and tonumber(x) then return tonumber(x) end
    end
    local _, _, x = CC.ItemInfo(link)
    return tonumber(x)
end

-- the gear on a unit: { [slot] = "item:..." } and the average item level
function RO.GearOf(unit)
    local g, sum, n = {}, 0, 0
    for slot = 1, RO.SLOTS do
        local ok, link = pcall(GetInventoryItemLink, unit, slot)
        local s = ok and itemString(link)
        if s then
            g[slot] = s
            local lv = not NO_ILVL[slot] and RO.ItemLevel(link)
            if lv then sum = sum + lv; n = n + 1 end
        end
    end
    if not next(g) then return nil end
    return g, n > 0 and math.floor(sum / n * 10 + 0.5) / 10 or nil
end

------------------------------------------------------------------------
-- talents: WoW Forever keeps the three classic trees in ONE trait tree (measured: one treeID,
-- one talent tab, no sub-trees). The three trees sit side by side on it, four columns each,
-- seven rows, so they are split by position. Only your own client knows your class's tree,
-- so everyone sends their own.
------------------------------------------------------------------------
local TREE_NAMES = {
    WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Feral Combat", "Restoration" },
}
RO.TREE_NAMES = TREE_NAMES

-- read my talents: { { n = tree name, p = points, s = "row,col,rank,max,spell,toRow.toCol/...;..." } x3 }
function RO.MyTalents()
    local CT, TR = C_ClassTalents, C_Traits
    if not (CT and TR and CT.GetActiveConfigID and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo) then return nil end
    local ok, cfg = pcall(CT.GetActiveConfigID)
    if not ok or not cfg then return nil end
    local ok2, info = pcall(TR.GetConfigInfo, cfg)
    if not ok2 or type(info) ~= "table" or type(info.treeIDs) ~= "table" or not info.treeIDs[1] then return nil end
    local ok3, ids = pcall(TR.GetTreeNodes, info.treeIDs[1])
    if not ok3 or type(ids) ~= "table" then return nil end
    local nodes, byId, xs, ys = {}, {}, {}, {}
    for _, id in ipairs(ids) do
        local okN, nd = pcall(TR.GetNodeInfo, cfg, id)
        if okN and type(nd) == "table" and nd.isVisible ~= false and tonumber(nd.posX) and tonumber(nd.posY) then
            local entry = (type(nd.activeEntry) == "table" and nd.activeEntry.entryID) or (type(nd.entryIDs) == "table" and nd.entryIDs[1])
            local spell = 0
            if entry and TR.GetEntryInfo and TR.GetDefinitionInfo then
                local okE, e = pcall(TR.GetEntryInfo, cfg, entry)
                if okE and type(e) == "table" and e.definitionID then
                    local okD, d = pcall(TR.GetDefinitionInfo, e.definitionID)
                    if okD and type(d) == "table" then spell = tonumber(d.spellID) or tonumber(d.overriddenSpellID) or 0 end
                end
            end
            local x, y = tonumber(nd.posX), tonumber(nd.posY)
            local node = { id = id, x = x, y = y, rank = tonumber(nd.ranksPurchased) or 0, max = tonumber(nd.maxRanks) or 1, spell = spell, to = {} }
            for _, e in ipairs(type(nd.visibleEdges) == "table" and nd.visibleEdges or {}) do
                if type(e) == "table" and e.targetNode then node.to[#node.to + 1] = e.targetNode end
            end
            nodes[#nodes + 1] = node; byId[id] = node
            xs[x] = true; ys[y] = true
        end
    end
    if #nodes == 0 then return nil end
    -- columns: the x positions, split into trees where the gap is much wider than between columns
    local xl, yl = {}, {}
    for x in pairs(xs) do xl[#xl + 1] = x end
    for y in pairs(ys) do yl[#yl + 1] = y end
    table.sort(xl); table.sort(yl)
    local step = math.huge
    for i = 2, #xl do step = math.min(step, xl[i] - xl[i - 1]) end
    local treeOf, colOf, tree, col = {}, {}, 1, 0
    for i, x in ipairs(xl) do
        if i > 1 and xl[i] - xl[i - 1] > step * 1.8 then tree = tree + 1; col = 0 end
        col = col + 1
        treeOf[x], colOf[x] = tree, col
    end
    local ystep = math.huge
    for i = 2, #yl do ystep = math.min(ystep, yl[i] - yl[i - 1]) end
    if ystep == math.huge then ystep = 1 end
    for _, n in ipairs(nodes) do
        n.tree, n.col = treeOf[n.x], colOf[n.x]
        n.row = math.floor((n.y - yl[1]) / ystep + 0.5) + 1
    end
    local class = select(2, UnitClass("player"))
    local names = TREE_NAMES[class or ""] or {}
    local out = {}
    for t = 1, math.min(tree, 4) do out[t] = { n = names[t] or ("Tree " .. t), p = 0, list = {} } end
    for _, n in ipairs(nodes) do
        local tr = out[n.tree]
        if tr then
            tr.p = tr.p + n.rank
            local to = {}
            for _, id in ipairs(n.to) do
                local m = byId[id]
                if m and m.tree == n.tree then to[#to + 1] = m.row .. "." .. m.col end
            end
            tr.list[#tr.list + 1] = ("%d,%d,%d,%d,%d,%s"):format(n.row, n.col, n.rank, n.max, n.spell, table.concat(to, "/"))
        end
    end
    local result = {}
    for t, tr in ipairs(out) do result[t] = { n = tr.n, p = tr.p, s = table.concat(tr.list, ";") } end
    return result
end

-- a tree's nodes back from what was sent
function RO.TreeNodes(tr)
    local out = {}
    if type(tr) ~= "table" or type(tr.s) ~= "string" then return out end
    for part in tr.s:gmatch("[^;]+") do
        local r, c, rank, max, spell, to = part:match("^(%d+),(%d+),(%d+),(%d+),(%d+),?(.*)$")
        if r then
            local n = { row = tonumber(r), col = tonumber(c), rank = tonumber(rank), max = tonumber(max), spell = tonumber(spell), to = {} }
            for tr2, tc in (to or ""):gmatch("(%d+)%.(%d+)") do n.to[#n.to + 1] = { tonumber(tr2), tonumber(tc) } end
            out[#out + 1] = n
        end
    end
    return out
end

function RO.Mine()
    local GC = CC.GearCheck
    return {
        v = CC.VERSION, lv = UnitLevel("player"), c = select(2, UnitClass("player")), r = UnitRace and UnitRace("player") or nil,
        pr = professions(),
        rs = GC and GC.MyResists() or nil, at = GC and GC.MyAttunements() or nil,
        t = time(), src = "addon",
    }
end
-- gear and talents on their own, so one failing never loses the rest of the profile
local baseMine = RO.Mine
local warned
function RO.Mine()
    local m = baseMine()
    local ok, g, il = pcall(RO.GearOf, "player")
    if ok then m.g2, m.il = g, il end
    local ok2, tl = pcall(RO.MyTalents)
    if ok2 then m.tl2 = tl end
    local ok3, pf = pcall(function() return CC.Professions and CC.Professions.Summary() end)
    if ok3 and pf then m.pf = pf end
    if (not ok or not ok2) and not warned then
        warned = true
        CC.Print("Couldn't read your " .. (not ok and "gear" or "talents") .. ": " .. tostring(not ok and g or tl))
    end
    return m
end

------------------------------------------------------------------------
-- sharing
------------------------------------------------------------------------
local function clean(d, who)
    if type(d) ~= "table" then return nil end
    local p = { v = type(d.v) == "string" and d.v:sub(1, 12) or nil, lv = tonumber(d.lv), c = type(d.c) == "string" and d.c:upper():sub(1, 12) or nil,
        r = type(d.r) == "string" and d.r:sub(1, 24) or nil,
        t = time(), src = "addon", pr = {} }
    if type(d.pr) == "table" then for i = 1, math.min(#d.pr, 8) do if type(d.pr[i]) == "string" then p.pr[#p.pr + 1] = d.pr[i]:sub(1, 40) end end end
    if type(d.rs) == "table" then p.rs = {}; for k, v in pairs(d.rs) do if type(k) == "string" and #k <= 3 then p.rs[k] = tonumber(v) end end end
    if type(d.at) == "table" then p.at = {}; for k, v in pairs(d.at) do if type(k) == "string" and #k <= 8 then p.at[k] = v == true end end end
    if type(d.g2) == "table" then
        p.g2 = {}
        for slot = 1, RO.SLOTS do
            local x = d.g2[slot] or d.g2[tostring(slot)]
            if type(x) == "string" and #x <= 120 and x:match("^item:[%d:%-]+$") then p.g2[slot] = x end
        end
        p.gt = time()
    end
    p.il = tonumber(d.il)
    if type(d.pf) == "table" then
        p.pf = {}
        for k = 1, math.min(#d.pf, 8) do
            local x = d.pf[k]
            if type(x) == "table" and type(x.n) == "string" and #x.n <= 40 then
                p.pf[#p.pf + 1] = { n = x.n, r = tonumber(x.r) or 0, m = tonumber(x.m) or 0, c = tonumber(x.c) or 0 }
            end
        end
    end
    if type(d.tl2) == "table" then
        p.tl2 = {}
        for t = 1, math.min(#d.tl2, 4) do
            local tr = d.tl2[t]
            if type(tr) == "table" and type(tr.s) == "string" and #tr.s <= 2000 and tr.s:match("^[%d,;%./]*$") then
                p.tl2[t] = { n = type(tr.n) == "string" and tr.n:sub(1, 24) or ("Tree " .. t), p = tonumber(tr.p) or 0, s = tr.s }
            end
        end
    end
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

-- ask everyone with Zugnomics for their profile (when the roster is opened; not too often)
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
-- my professions changed: share a little later (changes come in bursts)
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "SKILL_LINES_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local pending
ev:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    -- changes come in bursts (a new set of gear, a respec): share once they settle
    C_Timer.After(15, function() pending = false; RO.Share(true) end)
end)

-- someone without Zugnomics, close by: their gear from an inspect
local inspecting
function RO.CanInspect(name)
    local u = CC.UnitFor(name)
    return u and u ~= "player" and CanInspect and CanInspect(u) and true or false
end
function RO.Inspect(name)
    local u = CC.UnitFor(name)
    if not (u and NotifyInspect and RO.CanInspect(name)) then CC.Print(name .. " has to be in your group and close by."); return end
    if InCombatLockdown and InCombatLockdown() then CC.Print("Not in combat."); return end
    inspecting = { name = name, unit = u, t = GetTime() }
    pcall(NotifyInspect, u)
end
local iev = CreateFrame("Frame")
pcall(iev.RegisterEvent, iev, "INSPECT_READY")
iev:SetScript("OnEvent", function()
    local q = inspecting
    if not q or GetTime() - q.t > 10 then return end
    inspecting = nil
    C_Timer.After(0.3, function()
        local g, il = RO.GearOf(q.unit)
        if ClearInspectPlayer then pcall(ClearInspectPlayer) end
        if not g then CC.Print("Couldn't read " .. q.name .. "'s gear. Try again a little closer."); return end
        local p = RO.Data()[q.name] or { src = "inspect" }
        p.g2, p.il, p.gt, p.gsrc = g, il, time(), "inspect"
        p.t = p.t or time()
        RO.Data()[q.name] = p
        CC:Fire("ROSTER", q.name)
    end)
end)

CC:On("LOGIN", function()
    C_Timer.After(20, function() RO.Share(true) end)
    -- forget profiles not seen for two months, and the gear and talents older versions kept
    local cutoff = time() - 60 * 86400
    for n, p in pairs(RO.Data()) do
        if (p.t or 0) < cutoff then RO.Data()[n] = nil else p.g, p.tl, p.ri, p.sx = nil, nil, nil, nil end
    end
    CC.DB().rosterHist = nil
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
        local name = CC.UnitNameOf(u)
        -- the game leaves the surname out here: someone already listed from the guild isn't new
        if name and not seen[name] then
            for n in pairs(seen) do if CC.SameName(n, name) then seen[name] = true; break end end
        end
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, lv = UnitLevel(u), class = select(2, UnitClass(u)), online = UnitIsConnected and UnitIsConnected(u) or true, guild = false }
        end
    end
    for _, m in ipairs(out) do
        local p = CC.SameName(m.name, CC.Me()) and RO.MineNow() or RO.Get(m.name)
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

-- /zug dump: what this client gives an addon for gear and talents, read from your own character,
-- so the roster's character sheet and talents are built on what really works here.
local function v(x)
    local t = type(x)
    if t == "string" then return '"' .. x:gsub("|", "||"):sub(1, 60) .. '"' end
    if t == "table" then
        local n = 0
        for _ in pairs(x) do n = n + 1 end
        return "{" .. n .. "}"
    end
    return tostring(x)
end
local function vals(...)
    local out = {}
    for i = 1, select("#", ...) do out[#out + 1] = v((select(i, ...))) end
    return table.concat(out, ", ")
end
local function has(path)
    local cur = _G
    for part in path:gmatch("[^%.]+") do
        if type(cur) ~= "table" then return false end
        cur = cur[part]
    end
    return type(cur) == "function"
end

local function dumpInto(L)
    local function add(s) L[#L + 1] = s end
    local ver, build, _, iface
    if GetBuildInfo then ver, build, _, iface = GetBuildInfo() end
    add(("Zugnomics %s · client %s (%s) · interface %s · %s %s"):format(CC.VERSION or "?", tostring(ver), tostring(build), tostring(iface),
        UnitClassBase and select(1, UnitClassBase("player")) or select(2, UnitClass("player")), tostring(UnitLevel("player"))))

    -- gear
    add("== GEAR ==")
    local n, sum, cnt = 0, 0, 0
    for slot = 1, 19 do
        local ok, link = pcall(GetInventoryItemLink, "player", slot)
        if ok and link then
            n = n + 1
            local ilvl
            if C_Item and C_Item.GetDetailedItemLevelInfo then local ok2, x = pcall(C_Item.GetDetailedItemLevelInfo, link); if ok2 then ilvl = x end end
            local icon = GetInventoryItemTexture and GetInventoryItemTexture("player", slot)
            if slot ~= 4 and slot ~= 19 and tonumber(ilvl) then sum = sum + ilvl; cnt = cnt + 1 end
            local ench = link:match("item:%d+:(%d*)")
            add(("  %d: %s ilvl=%s icon=%s ench=%s"):format(slot, (link:match("%[(.-)%]") or "?"), v(ilvl), v(icon), v(ench)))
        end
    end
    add(("  %d slots worn · own average %s · GetAverageItemLevel=%s"):format(n, cnt > 0 and string.format("%.1f", sum / cnt) or "-",
        GetAverageItemLevel and vals(pcall(GetAverageItemLevel)) or "missing"))
    add("  inspect: NotifyInspect=" .. tostring(has("NotifyInspect")) .. " CanInspect=" .. tostring(has("CanInspect")) ..
        " GenerateInspectImportString=" .. tostring(has("C_Traits.GenerateInspectImportString")))
    local okM, model = pcall(CreateFrame, "DressUpModel")
    add("  DressUpModel=" .. tostring(okM and model ~= nil) .. (okM and model and (" SetUnit=" .. tostring(type(model.SetUnit) == "function") .. " TryOn=" .. tostring(type(model.TryOn) == "function")) or ""))
    if okM and model then model:Hide() end

    -- the old talent API
    add("== TALENTS (old API) ==")
    add("  GetNumTalentTabs=" .. (GetNumTalentTabs and vals(pcall(GetNumTalentTabs)) or "missing"))
    for tab = 1, 3 do
        if GetTalentTabInfo then add(("  GetTalentTabInfo(%d) = %s"):format(tab, vals(pcall(GetTalentTabInfo, tab)))) end
    end
    if GetNumTalents then add("  GetNumTalents(1)=" .. vals(pcall(GetNumTalents, 1))) end
    if GetTalentInfo then add("  GetTalentInfo(1,1) = " .. vals(pcall(GetTalentInfo, 1, 1))) end

    -- the trait system
    add("== TALENTS (C_Traits) ==")
    local CT, TR = C_ClassTalents, C_Traits
    add("  C_ClassTalents=" .. tostring(CT ~= nil) .. " C_Traits=" .. tostring(TR ~= nil))
    if PlayerUtil and PlayerUtil.GetCurrentSpecID then add("  specID=" .. vals(pcall(PlayerUtil.GetCurrentSpecID))) end
    local cfg
    if CT and CT.GetActiveConfigID then local ok, c = pcall(CT.GetActiveConfigID); cfg = ok and c or nil; add("  active config=" .. v(cfg)) end
    if cfg and TR then
        if TR.GenerateImportString then local ok, s = pcall(TR.GenerateImportString, cfg); add("  import string length=" .. (ok and type(s) == "string" and #s or v(s))) end
        local ok, info = pcall(TR.GetConfigInfo, cfg)
        local tree = ok and type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs[1]
        add("  treeIDs=" .. (ok and type(info) == "table" and type(info.treeIDs) == "table" and table.concat(info.treeIDs, ",") or v(info)))
        if tree then
            local okN, ids = pcall(TR.GetTreeNodes, tree)
            ids = okN and type(ids) == "table" and ids or {}
            local vis, bought, pts = 0, 0, 0
            local xs, ys, subs = {}, {}, {}
            local minX, maxX, minY, maxY
            local sample = {}
            for _, id in ipairs(ids) do
                local okI, nd = pcall(TR.GetNodeInfo, cfg, id)
                if okI and type(nd) == "table" and nd.isVisible ~= false and nd.posX then
                    vis = vis + 1
                    local x, y = tonumber(nd.posX), tonumber(nd.posY)
                    xs[x] = true; ys[y] = true
                    minX, maxX = math.min(minX or x, x), math.max(maxX or x, x)
                    minY, maxY = math.min(minY or y, y), math.max(maxY or y, y)
                    if nd.subTreeID then subs[nd.subTreeID] = (subs[nd.subTreeID] or 0) + 1 end
                    local r = tonumber(nd.ranksPurchased) or 0
                    if r > 0 then
                        bought = bought + 1; pts = pts + r
                        if #sample < 6 then
                            local entry = (type(nd.activeEntry) == "table" and nd.activeEntry.entryID) or (nd.entryIDs and nd.entryIDs[1])
                            local spell
                            if entry then
                                local okE, e = pcall(TR.GetEntryInfo, cfg, entry)
                                if okE and type(e) == "table" and e.definitionID then
                                    local okD, d = pcall(TR.GetDefinitionInfo, e.definitionID)
                                    if okD and type(d) == "table" then spell = d.spellID or d.overriddenSpellID end
                                end
                            end
                            local sname = spell and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell)
                            sample[#sample + 1] = ("    node %s x=%s y=%s rank %s/%s current=%s spell=%s %s type=%s sub=%s edges=%s"):format(
                                v(id), v(nd.posX), v(nd.posY), v(nd.ranksPurchased), v(nd.maxRanks), v(nd.currentRank), v(spell), v(sname),
                                v(nd.type), v(nd.subTreeID), v(nd.visibleEdges))
                        end
                    end
                end
            end
            local function count(t) local c = 0 for _ in pairs(t) do c = c + 1 end return c end
            add(("  nodes=%d visible=%d bought=%d points=%d"):format(#ids, vis, bought, pts))
            add(("  x %s..%s (%d columns) · y %s..%s (%d rows)"):format(v(minX), v(maxX), count(xs), v(minY), v(maxY), count(ys)))
            local sl = {}
            for sid, c in pairs(subs) do
                local name
                if TR.GetSubTreeInfo then local okS, si = pcall(TR.GetSubTreeInfo, cfg, sid); name = okS and type(si) == "table" and si.name end
                sl[#sl + 1] = sid .. "=" .. c .. (name and (" " .. v(name)) or "")
            end
            add("  subtrees: " .. (#sl > 0 and table.concat(sl, " · ") or "none"))
            local xl = {}
            for x in pairs(xs) do xl[#xl + 1] = x end
            table.sort(xl)
            add("  column x: " .. table.concat(xl, ","):sub(1, 200))
            for _, s in ipairs(sample) do add(s) end
        end
    end
    add("== GUILD ==")
    add("  GetGuildRosterInfo(1) = " .. (GetGuildRosterInfo and vals(pcall(GetGuildRosterInfo, 1)) or "missing"))
    add("  CanEditPublicNote=" .. (C_GuildInfo and C_GuildInfo.CanEditPublicNote and vals(pcall(C_GuildInfo.CanEditPublicNote)) or (CanEditPublicNote and vals(pcall(CanEditPublicNote)) or "missing")) ..
        " CanEditOfficerNote=" .. (C_GuildInfo and C_GuildInfo.CanEditOfficerNote and vals(pcall(C_GuildInfo.CanEditOfficerNote)) or (CanEditOfficerNote and vals(pcall(CanEditOfficerNote)) or "missing")))
end

function CC.Dump()
    local L = {}
    local ok, err = pcall(dumpInto, L)
    if not ok then L[#L + 1] = "!! stopped: " .. tostring(err) end
    CC.W.CopyBox("Zugnomics dump", table.concat(L, "\n"), "Ctrl+A, Ctrl+C, then paste it to Claude.")
end
