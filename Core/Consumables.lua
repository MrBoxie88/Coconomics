local _, CC = ...
local L = CC.Ledger

-- Consumables and buff check: flasks, elixirs, food and world buffs on everyone in the raid.
local C = {}
CC.Consumables = C

local FLASK = { [17626] = "Titans", [17627] = "Distilled Wisdom", [17628] = "Supreme Power", [17629] = "Chromatic Resistance", [17624] = "Petrification" }
local ELIXIR = {
    [17538] = "Mongoose", [11405] = "Giants", [26276] = "Greater Firepower", [11474] = "Shadow Power", [17539] = "Greater Arcane",
    [17537] = "Brute Force", [3593] = "Fortitude", [11348] = "Superior Defense", [11334] = "Greater Agility", [24363] = "Mageblood",
    [11396] = "Greater Intellect", [21920] = "Frost Power", [16323] = "Juju Power", [16329] = "Juju Might",
}
local WORLD = {
    [22888] = "Rallying Cry", [16609] = "Warchief's Blessing", [24425] = "Zandalar", [15366] = "Songflower",
    [22817] = "Fengus", [22818] = "Mol'dar", [22820] = "Slip'kik",
    [23768] = "DMF", [23766] = "DMF", [23738] = "DMF", [23737] = "DMF", [23735] = "DMF", [23736] = "DMF", [23767] = "DMF", [23769] = "DMF",
}
C.FLASK, C.ELIXIR, C.WORLD = FLASK, ELIXIR, WORLD
local WELL_FED = "Well Fed"

-- name, spellId of buff i on a unit
local function buff(unit, i)
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        local a = C_UnitAuras.GetBuffDataByIndex(unit, i)
        if a then return a.name, a.spellId end
        return nil
    end
    if not UnitBuff then return nil end
    local name, _, _, _, _, _, _, _, _, spellId = UnitBuff(unit, i)
    return name, spellId
end

function C.Classify(name, spellId)
    if FLASK[spellId] then return "flask", FLASK[spellId] end
    if ELIXIR[spellId] then return "elixir", ELIXIR[spellId] end
    if WORLD[spellId] then return "world", WORLD[spellId] end
    if not name then return nil end
    if name == WELL_FED or name:find("Well Fed") then return "food", name end
    if name:find("^Flask of") then return "flask", name:gsub("^Flask of t?h?e? ?", "") end
    if name:find("^Elixir of") or name:find("^Greater .* Elixir") or name:find("^Juju") then return "elixir", (name:gsub("^Elixir of t?h?e? ?", "")) end
    return nil
end

function C.ScanUnit(unit)
    local r = { flask = nil, elixirs = {}, food = false, world = {} }
    for i = 1, 40 do
        local name, spellId = buff(unit, i)
        if not name then break end
        local kind, label = C.Classify(name, spellId)
        if kind == "flask" then r.flask = label
        elseif kind == "elixir" then r.elixirs[#r.elixirs + 1] = label
        elseif kind == "food" then r.food = true
        elseif kind == "world" then
            local dup = false
            for _, w in ipairs(r.world) do if w == label then dup = true end end
            if not dup then r.world[#r.world + 1] = label end
        end
    end
    return r
end

-- prepared = a flask or two elixirs, and food
function C.Prepared(r) return (r.flask ~= nil or #r.elixirs >= 2) and r.food end

C.last = nil
function C.Scan()
    local rows = {}
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        if n then
            local r = C.ScanUnit(u)
            r.name, r.class = n, select(2, UnitClass(u))
            r.online = not UnitIsConnected or UnitIsConnected(u) and true or false
            r.dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(u) or false
            r.ok = C.Prepared(r)
            rows[#rows + 1] = r
        end
    end
    table.sort(rows, function(a, b)
        if a.ok ~= b.ok then return not a.ok end
        return a.name < b.name
    end)
    C.last = { t = time(), rows = rows }
    CC:Fire("BUFFS")
    return rows
end

function C.Missing(rows)
    rows = rows or (C.last and C.last.rows) or {}
    local flask, food = {}, {}
    for _, r in ipairs(rows) do
        if r.online then
            if not r.flask and #r.elixirs < 2 then flask[#flask + 1] = r.name end
            if not r.food then food[#food + 1] = r.name end
        end
    end
    return flask, food
end

function C.Summary(rows)
    local flask, food = C.Missing(rows)
    local parts = {}
    if #flask > 0 then parts[#parts + 1] = "No flask or elixirs: " .. table.concat(flask, ", ") end
    if #food > 0 then parts[#parts + 1] = "No food buff: " .. table.concat(food, ", ") end
    return #parts > 0 and table.concat(parts, " · ") or "Everyone has a flask or elixirs, and food."
end

function C.Announce()
    local ch = CC.GroupChannel()
    if not ch then return end
    local rows = C.Scan()
    local flask, food = C.Missing(rows)
    if #flask == 0 and #food == 0 then pcall(SendChatMessage, "[Coconomics] Buff check: everyone is ready.", ch); return end
    if #flask > 0 then pcall(SendChatMessage, "[Coconomics] No flask/elixirs: " .. table.concat(flask, ", "), ch) end
    if #food > 0 then pcall(SendChatMessage, "[Coconomics] No food buff: " .. table.concat(food, ", "), ch) end
end

-- officers: points for everyone who came prepared
function C.Reward(amount)
    if not L.CanEdit() then CC.Print("Only officers can give points."); return end
    local cur = CC.RaidNight.Currency()
    if not cur then CC.Print("Loot council has no points to give. Pick DKP or EP/GP in Settings."); return end
    local rows = C.Scan()
    local names = {}
    for _, r in ipairs(rows) do if r.ok then names[#names + 1] = r.name end end
    if #names == 0 then CC.Print("Nobody is fully prepared yet."); return end
    L.Award(cur, names, tonumber(amount) or 0, "Prepared (flask, elixirs, food)")
    CC.Print(("+%d %s to %d prepared raider%s."):format(tonumber(amount) or 0, L.CurrencyLabel(cur), #names, #names == 1 and "" or "s"))
end

-- a ready check: look, and tell the leader who is missing what
local ev = CreateFrame("Frame")
ev:RegisterEvent("READY_CHECK")
ev:SetScript("OnEvent", function()
    if CC.DB().buffCheck == false then return end
    if not (IsInRaid and IsInRaid()) or not (CC.CanLead() or L.CanEdit()) then return end
    C_Timer.After(1, function()
        local rows = C.Scan()
        local flask, food = C.Missing(rows)
        if #flask + #food > 0 then CC.Print("Ready check · " .. C.Summary(rows)) end
    end)
end)
