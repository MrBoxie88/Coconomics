local _, CC = ...

-- Who in the group has Zugnomics, and which version.
local V = {}
CC.Version = V
V.seen = {}      -- [name] = { v = "0.6.0", t = time() }
V.asked = nil    -- GetTime() of the last check

local function parts(v)
    local out = {}
    for n in tostring(v or "0"):gmatch("%d+") do out[#out + 1] = tonumber(n) end
    return out
end
-- 1 when a is newer, -1 when older, 0 when the same
function V.Compare(a, b)
    local x, y = parts(a), parts(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q and 1 or -1 end
    end
    return 0
end

------------------------------------------------------------------------
-- the newest version anyone in the guild or group runs. Saved, so the notice
-- survives a relog; forgotten once you have it.
------------------------------------------------------------------------
function V.Latest()
    local d = CC.DB()
    local l = d.latestSeen
    if l and V.Compare(l.v, CC.VERSION) <= 0 then d.latestSeen = nil; l = nil end
    return l
end
function V.UpdateText()
    local l = V.Latest()
    if not l then return nil end
    return ("Zugnomics %s is out. You have %s."):format(l.v, CC.VERSION)
end
function V.ShowUpdate()
    local l = V.Latest()
    local lines = {}
    lines[#lines + 1] = l and ("Zugnomics " .. l.v .. " is out (seen on " .. (l.by or "a guildmate") .. "). You have " .. CC.VERSION .. ".")
        or ("You have Zugnomics " .. CC.VERSION .. ", the newest anyone in your guild or group runs.")
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Update in the CurseForge app (it finds Zugnomics by itself), or download it:"
    for _, x in ipairs(CC.DOWNLOAD) do lines[#lines + 1] = x[1] .. ": " .. x[2] end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Close the game, replace the Interface\\AddOns\\Zugnomics folder, and log in."
    CC.W.CopyBox(l and "Update Zugnomics" or "Zugnomics is up to date", table.concat(lines, "\n"), "Ctrl+A, Ctrl+C to copy a link, then paste it into your browser.")
end

local told = false
local function note(name, v)
    if type(name) ~= "string" or type(v) ~= "string" or #v > 16 or not v:match("^%d+[%.%d]*$") then return end
    V.seen[name] = { v = v, t = time() }
    if V.Compare(v, CC.VERSION) > 0 then
        local d = CC.DB()
        if not d.latestSeen or V.Compare(v, d.latestSeen.v) > 0 then
            d.latestSeen = { v = v, by = name, t = time() }
            told = false
        end
        if not told then
            told = true
            CC.Print(("|cffe6b84fUpdate available:|r Zugnomics %s is out (%s has it). You have %s. Update in the CurseForge app, or /zug update for the links."):format(d.latestSeen.v, d.latestSeen.by, CC.VERSION))
        end
        CC:Fire("UPDATE_AVAILABLE")
    end
    CC:Fire("VERSION")
end
V.Note = note

function V.Check()
    V.asked = GetTime()
    note(CC.Me(), CC.VERSION)
    local ch = CC.GroupChannel()
    if ch then CC.Send("VQ", { v = CC.VERSION }, ch) end
    CC:Fire("VERSION")
end

-- everyone in the group: name, class, version (nil = no answer), state
function V.Rows()
    local out = {}
    local waited = V.asked and GetTime() - V.asked > 8
    for _, u in ipairs(CC.GroupUnits()) do
        local n = CC.Short(UnitName(u))
        if n then
            local s = V.seen[n]
            if not s then for k, x in pairs(V.seen) do if CC.SameName(k, n) then s = x; break end end end
            local state
            if s then state = V.Compare(s.v, CC.VERSION) < 0 and "old" or (V.Compare(s.v, CC.VERSION) > 0 and "new" or "ok")
            else state = waited and "none" or "wait" end
            local online = not UnitIsConnected or UnitIsConnected(u)
            out[#out + 1] = { name = n, class = select(2, UnitClass(u)), v = s and s.v, state = online and state or "offline" }
        end
    end
    table.sort(out, function(a, b)
        local order = { none = 1, old = 2, offline = 3, wait = 4, new = 5, ok = 6 }
        if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
        return a.name < b.name
    end)
    return out
end
function V.Missing()
    local n = 0
    for _, r in ipairs(V.Rows()) do if r.state == "none" then n = n + 1 end end
    return n
end

CC:On("COMM", function(kind, data, who, channel)
    if channel == "LOCAL" then return end
    if kind == "VQ" then
        note(who, data.v)
        if who ~= CC.Me() then CC.Send("VR", { v = CC.VERSION }, "WHISPER", who) end
    elseif kind == "VR" then
        note(who, data.v)
    elseif kind == "VA" then
        -- a guildmate logged in and said which version they run. Only someone newer answers,
        -- after a little wait, so a guild full of people doesn't all whisper at once.
        note(who, data.v)
        if who ~= CC.Me() and type(data.v) == "string" and V.Compare(CC.VERSION, data.v) > 0 then
            C_Timer.After(math.random(10, 80) / 10, function() CC.Send("VR", { v = CC.VERSION }, "WHISPER", who) end)
        end
    elseif (kind == "RS" or kind == "SS") and type(data.v) == "string" then
        note(who, data.v)
    end
end)

-- check by itself when you join a raid
local inRaid = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:SetScript("OnEvent", function()
    local now = IsInRaid and IsInRaid() or false
    if now and not inRaid then C_Timer.After(5, V.Check) end
    inRaid = now
end)

-- logging in: tell the guild which version I run (newer guildmates answer), and remind me of an update I already know about
CC:On("LOGIN", function()
    C_Timer.After(20, function()
        if IsInGuild and IsInGuild() then CC.Send("VA", { v = CC.VERSION }, "GUILD") end
        local l = V.Latest()
        if l and not told then
            told = true
            CC.Print(("|cffe6b84fUpdate available:|r Zugnomics %s is out. You have %s. /zug update for the links."):format(l.v, CC.VERSION))
        end
        CC:Fire("UPDATE_AVAILABLE")
    end)
end)
