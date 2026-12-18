local _, CC = ...
local L = CC.Ledger

-- Gear check: missing enchants, resistances and raid attunements for everyone in the raid.
-- Raiders with Zugnomics report their own (exact); everyone else is inspected for enchants when in range.
local GC = {}
CC.GearCheck = GC
GC.rows = {}       -- [name] = { missing = { slot names }, res = {...}, att = {...}, src = "addon"|"inspect", t }
GC.asked = nil

local SLOTS = {
    { 1, "Head" }, { 3, "Shoulder" }, { 15, "Back" }, { 5, "Chest" }, { 9, "Wrist" }, { 10, "Hands" },
    { 7, "Legs" }, { 8, "Feet" }, { 16, "Main hand" }, { 17, "Off hand" },
}
GC.SLOTS = SLOTS
local OFFHAND_OK = { INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }
GC.RES = { { 2, "Fire", "F" }, { 3, "Nature", "N" }, { 4, "Frost", "Fr" }, { 5, "Shadow", "S" }, { 6, "Arcane", "A" } }

local function enchanted(link)
    local e = link and link:match("item:%d+:(%-?%d*)")
    return e and e ~= "" and tonumber(e) and tonumber(e) > 0
end
-- slots without an enchant, for a unit whose item links we can read
function GC.Missing(unit)
    local out = {}
    for _, s in ipairs(SLOTS) do
        local link = GetInventoryItemLink(unit, s[1])
        if link then
            local ok = true
            if s[1] == 17 then
                local _, _, _, loc = CC.ItemInfo(link)
                ok = OFFHAND_OK[loc or ""] or false
            end
            if ok and not enchanted(link) then out[#out + 1] = s[2] end
        end
    end
    return out
end

local function done(q)
    local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
    return f and f(q) and true or false
end
-- the classic raids' attunements
function GC.MyAttunements()
    return {
        ony = (GetItemCount and GetItemCount(16309, true) or 0) > 0 or done(6502) or done(6602),
        mc = done(7848),
        bwl = done(7761),
        naxx = done(9121) or done(9122) or done(9123),
    }
end
-- shown in the gear check: only the raids open on WoW Forever that need an attunement
GC.ATT = { { "ony", "Onyxia" } }
function GC.MyResists()
    local out = {}
    for _, r in ipairs(GC.RES) do
        local _, total = UnitResistance("player", r[1])
        out[r[3]] = total or 0
    end
    return out
end
function GC.Mine()
    return { missing = GC.Missing("player"), res = GC.MyResists(), att = GC.MyAttunements(), src = "addon", t = time() }
end

------------------------------------------------------------------------
-- asking the raid
------------------------------------------------------------------------
local queue, inspecting = {}, nil
local function nextInspect()
    if inspecting or #queue == 0 then return end
    local u = table.remove(queue, 1)
    local name = CC.UnitNameOf(u)
    if not name or GC.rows[name] or not (CanInspect and CanInspect(u)) or (CheckInteractDistance and not CheckInteractDistance(u, 1)) then
        C_Timer.After(0.1, nextInspect); return
    end
    inspecting = { unit = u, guid = UnitGUID(u), name = name }
    NotifyInspect(u)
    C_Timer.After(3, function()   -- no answer: give up on this one
        if inspecting and inspecting.name == name then inspecting = nil; nextInspect() end
    end)
end

function GC.Check()
    GC.rows = {}
    GC.asked = GetTime()
    GC.rows[CC.Me()] = GC.Mine()
    local ch = CC.GroupChannel()
    if ch then CC.Send("XQ", {}, ch) end
    -- after a few seconds, inspect whoever hasn't answered (when in range)
    C_Timer.After(4, function()
        queue = {}
        for _, u in ipairs(CC.GroupUnits()) do
            local n = CC.UnitNameOf(u)
            if n and not GC.rows[n] and not UnitIsUnit(u, "player") then queue[#queue + 1] = u end
        end
        nextInspect()
    end)
    CC:Fire("GEAR")
end

function GC.Rows()
    local out = {}
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.UnitNameOf(u)
        if n then
            local r = GC.rows[n]
            -- an answer that came in under the full name (with surname)
            if not r then for k, x in pairs(GC.rows) do if CC.SameName(k, n) then r = x; break end end end
            out[#out + 1] = { name = n, class = select(2, UnitClass(u)), r = r }
        end
    end
    table.sort(out, function(a, b)
        local x, y = a.r and #a.r.missing or -1, b.r and #b.r.missing or -1
        if x ~= y then return x > y end
        return a.name < b.name
    end)
    return out
end

function GC.Announce()
    local ch = CC.GroupChannel()
    if not ch then return end
    local lines = {}
    for _, row in ipairs(GC.Rows()) do
        if row.r and #row.r.missing > 0 then lines[#lines + 1] = row.name .. " (" .. table.concat(row.r.missing, ", ") .. ")" end
    end
    if #lines == 0 then pcall(SendChatMessage, "[Zugnomics] Gear check: no missing enchants found.", ch); return end
    local msg = "[Zugnomics] Missing enchants: "
    for _, l in ipairs(lines) do
        if #msg + #l > 240 then pcall(SendChatMessage, msg, ch); msg = "[Zugnomics] " end
        msg = msg .. l .. "  "
    end
    pcall(SendChatMessage, msg, ch)
end

CC:On("COMM", function(kind, d, who, channel)
    if channel == "LOCAL" then return end
    if kind == "XQ" and who ~= CC.Me() then
        if CC.CanLead(who) or L.IsOfficer(who) then CC.Send("XR", GC.Mine(), "WHISPER", who) end
    elseif kind == "XR" and type(d.missing) == "table" then
        local miss = {}
        for k = 1, math.min(#d.missing, 12) do if type(d.missing[k]) == "string" then miss[#miss + 1] = d.missing[k] end end
        GC.rows[who] = { missing = miss, res = type(d.res) == "table" and d.res or {}, att = type(d.att) == "table" and d.att or {}, src = "addon", t = time() }
        CC:Fire("GEAR")
    end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("INSPECT_READY")
ev:SetScript("OnEvent", function(_, _, guid)
    local x = inspecting
    if not x or guid ~= x.guid then return end
    inspecting = nil
    -- the links can take a moment to fill in
    C_Timer.After(0.3, function()
        if UnitGUID(x.unit) == x.guid then
            GC.rows[x.name] = { missing = GC.Missing(x.unit), src = "inspect", t = time() }
            CC:Fire("GEAR")
        end
        if ClearInspectPlayer then ClearInspectPlayer() end
        C_Timer.After(1.2, nextInspect)
    end)
end)
