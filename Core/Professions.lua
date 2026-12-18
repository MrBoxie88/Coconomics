local _, CC = ...

-- Professions: who in the guild can make what.
-- Your own recipes are read when a profession window is open (WoW Forever only gives an addon the
-- recipe list then), or, with FojjiCore Professions installed, checked against its recipe list at
-- login. Other players' recipes come from their own Zugnomics: only when someone asks for them, then
-- kept, so logging in doesn't flood the guild.
local PR = {}
CC.Professions = PR

local function db()
    local d = CC.DB()
    d.recipes = d.recipes or {}            -- [my character] = { [profession] = { r, m, t, list = { { s, i } } } }
    d.recipeLists = d.recipeLists or {}    -- [player] = { [profession] = { r, m, t, l = "spell.item,..." } }
    return d
end
local function myKey()
    local g = UnitGUID and CC.Readable(UnitGUID("player"))
    return g or CC.Me()
end

------------------------------------------------------------------------
-- my own recipes
------------------------------------------------------------------------
function PR.MineAll()
    local d = db()
    d.recipes[myKey()] = d.recipes[myKey()] or {}
    return d.recipes[myKey()]
end

-- my professions and their skill, as the game lists them (works without any window open)
function PR.MySkills()
    local out = {}
    if not (GetProfessions and GetProfessionInfo) then return out end
    local ok, a, b, c, dd, e, f = pcall(GetProfessions)
    if not ok then return out end
    local list = { a, b, c, dd, e, f }
    for i = 1, 6 do
        local idx = list[i]
        if idx then
            local okI, name, _, rank, max = pcall(GetProfessionInfo, idx)
            if okI and type(name) == "string" then out[#out + 1] = { n = name, r = rank or 0, m = max or 0 } end
        end
    end
    return out
end

local function store(prof, list, rank, max)
    if type(prof) ~= "string" or prof == "" then return end
    local mine = PR.MineAll()
    local old = mine[prof]
    -- a partial read (the game still loading) never shrinks what was saved
    if old and old.list and #old.list > #list then
        local have = {}
        for _, x in ipairs(list) do have[x.s] = true end
        for _, x in ipairs(old.list) do if not have[x.s] then list[#list + 1] = x end end
    end
    mine[prof] = { r = rank or (old and old.r), m = max or (old and old.m), t = time(), list = list }
    db().recipeLists[CC.Me()] = db().recipeLists[CC.Me()] or {}
    db().recipeLists[CC.Me()][prof] = PR.Encode(mine[prof])
    CC:Fire("PROFESSIONS", CC.Me())
end

-- the open profession window
local function readOpen()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return end
    local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    local prof = info and CC.Readable(info.professionName)
    if type(prof) ~= "string" or prof == "" then return end
    local list = {}
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local ri = T.GetRecipeInfo(recipeID)
        if ri and ri.learned and not ri.isDummyRecipe then
            local item = 0
            if T.GetRecipeSchematic then
                local sch = T.GetRecipeSchematic(recipeID, false)
                item = sch and tonumber(sch.outputItemID) or 0
            end
            list[#list + 1] = { s = recipeID, i = item }
        end
    end
    if #list == 0 then return end
    local rank, max
    if T.GetProfessionInfoBySkillLineID and info.professionID then
        local pi = T.GetProfessionInfoBySkillLineID(info.professionID)
        rank, max = pi and pi.skillLevel, pi and pi.maxSkillLevel
    end
    store(prof, list, rank, max)
end

-- FojjiCore Professions' recipe list: what I know of it, checked one by one (no window needed)
function PR.FojjiData()
    local F = rawget(_G, "FojjiCoreNS")
    local D = F and F.ProfessionData
    return D and type(D.recipes) == "table" and type(D.profs) == "table" and D or nil
end
local function readFojji()
    local D = PR.FojjiData()
    if not (D and IsPlayerSpell) then return end
    local bySlug = {}
    for _, p in ipairs(D.profs) do bySlug[p.name] = p.slug end
    for _, sk in ipairs(PR.MySkills()) do
        local slug = bySlug[sk.n]
        local recs = slug and D.recipes[slug]
        if type(recs) == "table" then
            local list = {}
            for _, rec in ipairs(recs) do
                if type(rec.s) == "number" then
                    local ok, known = pcall(IsPlayerSpell, rec.s)
                    if ok and known then list[#list + 1] = { s = rec.s, i = tonumber(rec.i) or 0 } end
                end
            end
            if #list > 0 then store(sk.n, list, sk.r, sk.m) end
        end
    end
end

-- for the profile: my professions, skill and how many recipes I know
function PR.Summary()
    local mine = PR.MineAll()
    local out = {}
    for _, sk in ipairs(PR.MySkills()) do
        local saved = mine[sk.n]
        out[#out + 1] = { n = sk.n, r = sk.r, m = sk.m, c = saved and saved.list and #saved.list or 0 }
    end
    return out
end

------------------------------------------------------------------------
-- recipe lists, packed for sending: "spell.item,spell.item"
------------------------------------------------------------------------
function PR.Encode(p)
    local parts = {}
    for _, x in ipairs(p.list or {}) do parts[#parts + 1] = x.s .. "." .. (x.i or 0) end
    return { r = p.r, m = p.m, t = p.t or time(), l = table.concat(parts, ",") }
end
function PR.Decode(l)
    local out = {}
    for s, i in (l or ""):gmatch("(%d+)%.(%d+)") do out[#out + 1] = { s = tonumber(s), i = tonumber(i) } end
    return out
end

-- a player's professions, as far as known: { [profession] = { r, m, t, list } }
function PR.Of(name)
    local out = {}
    local lists = db().recipeLists
    local mine = lists[name]
    if not mine then for k, v in pairs(lists) do if CC.SameName(k, name) then mine = v; break end end end
    for prof, x in pairs(mine or {}) do out[prof] = { r = x.r, m = x.m, t = x.t, list = PR.Decode(x.l) } end
    return out
end

------------------------------------------------------------------------
-- asking for recipes, and answering
------------------------------------------------------------------------
local asked, askedAll = {}, 0
function PR.Fetch(name)
    if not name or CC.SameName(name, CC.Me()) then return end
    if asked[name] and GetTime() - asked[name] < 120 then return end
    asked[name] = GetTime()
    CC.Send("RQ", {}, "WHISPER", name)
end
function PR.FetchAll(force)
    if not (IsInGuild and IsInGuild()) then return false end
    if not force and GetTime() - askedAll < 600 then return false end
    askedAll = GetTime()
    CC.Send("RQ", {}, "GUILD")
    return true
end
function PR.Asked() return askedAll > 0 end

local answered = {}
CC:On("COMM", function(kind, d, who)
    if who == CC.Me() or type(d) ~= "table" then return end
    if kind == "RQ" then
        if not (CC.GuildRank(who) or CC.UnitFor(who)) then return end
        if answered[who] and GetTime() - answered[who] < 60 then return end
        answered[who] = GetTime()
        local mine = PR.MineAll()
        if not next(mine) then return end
        -- spread the answers out, so a guild-wide ask doesn't all land at once
        C_Timer.After(math.random(5, 200) / 10, function()
            for prof, p in pairs(mine) do
                local e = PR.Encode(p)
                CC.Send("RL", { p = prof, r = e.r, m = e.m, l = e.l }, "WHISPER", who)
            end
        end)
    elseif kind == "RL" then
        if not (CC.GuildRank(who) or CC.UnitFor(who)) then return end
        if type(d.p) ~= "string" or #d.p > 40 or type(d.l) ~= "string" or #d.l > 20000 or not d.l:match("^[%d%.,]*$") then return end
        local lists = db().recipeLists
        lists[who] = lists[who] or {}
        lists[who][d.p] = { r = tonumber(d.r), m = tonumber(d.m), t = time(), l = d.l }
        CC:Fire("PROFESSIONS", who)
    end
end)

------------------------------------------------------------------------
-- names, materials and searching
------------------------------------------------------------------------
local fojjiBySpell
local function fojjiRec(spell)
    if fojjiBySpell == nil then
        fojjiBySpell = false
        local D = PR.FojjiData()
        if D then
            fojjiBySpell = {}
            for _, recs in pairs(D.recipes) do
                for _, rec in ipairs(recs) do if type(rec.s) == "number" then fojjiBySpell[rec.s] = rec end end
            end
        end
    end
    return fojjiBySpell and fojjiBySpell[spell] or nil
end

function PR.Name(x)
    if x.i and x.i > 0 then
        local name = CC.ItemInfo("item:" .. x.i)
        if name then return name end
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, x.i) end
    end
    local rec = fojjiRec(x.s)
    if rec and rec.n then return rec.n end
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(x.s)
    return name or ("Recipe " .. x.s)
end

-- materials: { { itemID, count } }, from FojjiCore's list, or my own open window
function PR.Materials(spell)
    local rec = fojjiRec(spell)
    if rec and type(rec.rg) == "table" then
        local out = {}
        for k = 1, #rec.rg, 2 do out[#out + 1] = { rec.rg[k], rec.rg[k + 1] or 1 } end
        return out
    end
    local T = C_TradeSkillUI
    if T and T.GetRecipeSchematic then
        local ok, sch = pcall(T.GetRecipeSchematic, spell, false)
        if ok and sch and sch.reagentSlotSchematics then
            local out = {}
            for _, slot in ipairs(sch.reagentSlotSchematics) do
                if slot.reagents and slot.reagents[1] and slot.reagents[1].itemID then out[#out + 1] = { slot.reagents[1].itemID, slot.quantityRequired or 1 } end
            end
            if #out > 0 then return out end
        end
    end
    return nil
end

-- everything anyone in the guild can make: { { key, s, i, prof, name, crafters = { names } } }
function PR.All()
    local byKey, out, profs = {}, {}, {}
    for name, ps in pairs(db().recipeLists) do
        for prof, x in pairs(ps) do
            profs[prof] = profs[prof] or {}
            profs[prof][name] = true
            for _, r in ipairs(PR.Decode(x.l)) do
                local key = (r.i and r.i > 0) and ("i" .. r.i) or ("s" .. r.s)
                local e = byKey[key]
                if not e then
                    e = { key = key, s = r.s, i = r.i, prof = prof, crafters = {} }
                    byKey[key] = e
                    out[#out + 1] = e
                end
                e.crafters[#e.crafters + 1] = name
            end
        end
    end
    local counts = {}
    for prof, names in pairs(profs) do
        local n = 0
        for _ in pairs(names) do n = n + 1 end
        counts[#counts + 1] = { prof, n }
    end
    table.sort(counts, function(a, b) return a[1] < b[1] end)
    return out, counts
end

------------------------------------------------------------------------
-- when to read
------------------------------------------------------------------------
local f = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do pcall(f.RegisterEvent, f, e) end
local pending
f:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(1.5, function() pending = false; pcall(readOpen) end)
end)
CC:On("LOGIN", function()
    C_Timer.After(25, function() pcall(readFojji) end)
end)

-- an item's tooltip, its materials and (for the guild list) who makes it
function PR.Tip(owner, x, crafters)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local okTip = x.i and x.i > 0 and pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. x.i)
    if not okTip then GameTooltip:SetText(PR.Name(x)) end
    local mats = PR.Materials(x.s)
    if mats then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Materials", 0.90, 0.72, 0.31)
        for _, m in ipairs(mats) do
            local name = CC.ItemInfo("item:" .. m[1]) or ("item " .. m[1])
            GameTooltip:AddDoubleLine(name, "x" .. m[2], 1, 1, 1, 1, 1, 1)
        end
    end
    if crafters then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Made by: " .. crafters, 0.71, 0.55, 0.94, true)
        GameTooltip:AddLine("Click to whisper the first one online", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

-- the game's own profession icons
local ICONS = {
    Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving",
    Engineering = "Trade_Engineering", Leatherworking = "INV_Misc_ArmorKit_17", Tailoring = "Trade_Tailoring",
    Mining = "Trade_Mining", Herbalism = "Spell_Nature_NatureTouchGrow", Skinning = "INV_Misc_Pelt_Wolf_01",
    Cooking = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice", Fishing = "Trade_Fishing",
    Jewelcrafting = "INV_Misc_Gem_01", Inscription = "INV_Inscription_Tradeskill01", Survival = "Trade_Survival",
}
local learnedIcons = {}
function PR.Icon(name)
    if learnedIcons[name] then return learnedIcons[name] end
    local base = ICONS[name] or "INV_Misc_Note_01"
    return "Interface\\Icons\\" .. base
end
-- the icon inline in text: "|T...|t Name"
function PR.IconText(name, size)
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t %s"):format(PR.Icon(name), size or 14, size or 14, name)
end
-- my own professions tell us their real icon (covers names this list doesn't know)
local _MySkills = PR.MySkills
function PR.MySkills()
    local out = _MySkills()
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, f = pcall(GetProfessions)
        if ok then
            for _, idx in ipairs({ a, b, c, d, e, f }) do
                local okI, name, icon = pcall(GetProfessionInfo, idx)
                if okI and type(name) == "string" and icon then learnedIcons[name] = icon end
            end
        end
    end
    return out
end
