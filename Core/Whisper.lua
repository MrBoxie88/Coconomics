local _, CC = ...
local L = CC.Ledger

-- Whisper commands, for raiders without Zugnomics. They whisper the session owner (loot) or an officer
-- (points, sign-ups); the answer goes into the session as if they had clicked it, and they get a reply.
local WH = {}
CC.Whisper = WH

local PREFIX = "[Zugnomics] "

-- words people type, per answer key
local WORDS = {
    BIS = { "bis", "best" },
    MAJOR = { "need", "ms", "main", "mainspec", "major", "upgrade", "up" },
    MINOR = { "minor", "small", "sidegrade" },
    OFF = { "os", "off", "offspec", "offset" },
    XMOG = { "xmog", "transmog", "mog" },
    GREED = { "greed", "de", "disenchant" },
    NEED = { "need", "ms", "main", "mainspec", "bis", "upgrade" },
    ROLL = { "roll", "need", "ms", "main", "mainspec" },
    OSROLL = { "os", "off", "offspec", "osroll", "greed" },
    PASS = { "pass", "p", "no", "nope" },
}

-- the answer key a word means in this session
function WH.Key(s, word)
    word = (word or ""):lower()
    if word == "" then return nil end
    for _, w in ipairs(WORDS.PASS) do if w == word then return "PASS" end end
    local list = CC.ResponseList(s)
    for _, r in ipairs(list) do
        if word == r.key:lower() or word == (r.short or ""):lower() or word == (r.label or ""):lower() then return r.key end
    end
    for _, r in ipairs(list) do
        for _, w in ipairs(WORDS[r.key] or {}) do if w == word then return r.key end end
    end
end

-- a short "how to answer" for this session's system
function WH.Examples(s)
    if s.sys == "dkp" then return "'1 bid 50' (bid 50 on item 1), '1 pass'" end
    if s.sys == "sr" then return "'1 roll' then /roll 100, '1 os' then /roll 99, '1 pass'" end
    if s.sys == "epgp" then return "'1 need', '1 os', '1 greed', '1 pass'" end
    return "'1 need', '1 minor', '1 os', '1 pass'"
end

local function reply(to, text)
    pcall(SendChatMessage, PREFIX .. text, "WHISPER", nil, to)
end
WH.Reply = reply

-- items still open, as "1) [link]"
local function openItems(s)
    local out = {}
    for i, it in ipairs(s.items) do if not it.awarded then out[#out + 1] = { i = i, it = it } end end
    return out
end

------------------------------------------------------------------------
-- reading a whisper: returns a command table, or nil when it isn't one
------------------------------------------------------------------------
function WH.Parse(msg)
    local t = CC.Trim((msg or ""):lower()):gsub("%s+", " ")
    if t == "" or #t > 120 then return nil end
    t = t:gsub("^!", "")
    if t == "help" or t == "zug" or t == "zugnomics" or t == "commands" then return { k = "help" } end
    if t == "loot" or t == "items" or t == "list" then return { k = "items" } end
    if t == "dkp" or t == "points" or t == "ep" or t == "gp" or t == "pr" or t == "epgp" or t == "standing" or t == "balance" then return { k = "points" } end
    if t == "pass all" or t == "all pass" or t == "passall" then return { k = "passall" } end
    local st, ro = t:match("^sign ?up (%a+)%s*(%a*)$")
    if st then
        -- "signup tank coming" works as well as "signup coming tank"
        if CC.SignUps.RoleWord(st) and ro ~= "" then st, ro = ro, st end
        return { k = "signup", s = st, ro = ro ~= "" and ro or nil }
    end
    local i, n = t:match("^(%d+) bid (%d+)$")
    if not i then n, i = t:match("^bid (%d+) on (%d+)$") end
    if not i then i, n = t:match("^bid (%d+) (%d+)$") end
    if i then return { k = "bid", i = tonumber(i), n = tonumber(n) } end
    i, n = t:match("^(%d+) (%d+)$")
    if i then return { k = "bid", i = tonumber(i), n = tonumber(n), bare = true } end
    local w, note
    i, w, note = t:match("^(%d+)[%.%)%:]? ([%a/]+)%s*(.*)$")
    if not i then w, i, note = t:match("^([%a/]+) (%d+)%s*(.*)$") end
    if i then return { k = "answer", i = tonumber(i), w = w, note = note ~= "" and note or nil } end
    if t:match("^[%a/]+$") then return { k = "answer", w = t } end
    return nil
end

------------------------------------------------------------------------
-- doing it
------------------------------------------------------------------------
local function handleLoot(who, cmd, s)
    local open = openItems(s)
    if #open == 0 then reply(who, "Nothing is up for loot right now."); return end
    if cmd.k == "items" then
        for _, x in ipairs(open) do reply(who, ("%d) %s"):format(x.i, x.it.link)) end
        reply(who, "Answer like " .. WH.Examples(s) .. ".")
        return
    end
    if cmd.k == "passall" then
        local n = 0
        for _, x in ipairs(open) do if CC:Relay(who, x.i, "PASS") then n = n + 1 end end
        reply(who, ("Passed on %d item%s."):format(n, n == 1 and "" or "s"))
        return
    end
    -- which item
    local i = cmd.i
    if not i then
        if #open == 1 then i = open[1].i
        else reply(who, ("There are %d items up: put the number first, like %s. Whisper 'loot' for the list."):format(#open, WH.Examples(s))); return end
    end
    local it = s.items[i]
    if not it then reply(who, ("There's no item %d. Whisper 'loot' for the list."):format(i)); return end
    if it.awarded then reply(who, ("%s already went to %s."):format(it.link, it.awarded)); return end

    if cmd.k == "bid" then
        if s.sys ~= "dkp" then
            if cmd.bare then reply(who, "This isn't a DKP auction. Answer like " .. WH.Examples(s) .. "."); return end
            reply(who, "This isn't a DKP auction. Answer like " .. WH.Examples(s) .. "."); return
        end
        local ok, why = CC.Points.CheckBid(who, cmd.n, s, it)
        if not ok then reply(who, ("Bid not taken for %s: %s."):format(it.link, why or "not valid")); return end
        CC:Relay(who, i, "BID", cmd.n)
        local sealed = s.rules and s.rules.style ~= "open"
        reply(who, ("Bid %d on %s taken%s. You have %s DKP."):format(cmd.n, it.link, sealed and " (sealed: only the loot master sees it)" or "", CC.FmtPoints(L.DKP(who))))
        return
    end

    local key = WH.Key(s, cmd.w)
    if s.sys == "dkp" and key ~= "PASS" then
        reply(who, ("This is a DKP auction: bid with '%d bid 50', or '%d pass'."):format(i, i)); return
    end
    if not key then reply(who, ("I didn't understand '%s'. Answer like %s."):format(cmd.w, WH.Examples(s))); return end
    -- soft reserve: reserved items are for the reservers
    if s.sys == "sr" and key ~= "PASS" and it.sr and #it.sr > 0 then
        local mine = false
        for _, n in ipairs(it.sr) do if n:lower() == who:lower() then mine = true end end
        if not mine then reply(who, ("%s is reserved by %s, so only they roll."):format(it.link, table.concat(it.sr, ", "))); return end
        key = "ROLL"
    end
    CC:Relay(who, i, key, nil, cmd.note and cmd.note:sub(1, 80) or nil)
    local label = CC.ResponseInfo(key, s)
    if key == "ROLL" or key == "OSROLL" then
        reply(who, ("%s: %s. Now type /roll %d - that roll counts for this item."):format(it.link, label, key == "ROLL" and 100 or 99))
    else
        reply(who, ("Got it: %s - %s.%s"):format(it.link, label, (#open > 1) and " Whisper 'loot' for the other items." or ""))
    end
end

local function handlePoints(who)
    local sys = CC.DB().system
    local main = L.MainOf(who)
    local alt = main ~= who and (" (as " .. main .. "'s alt)") or ""
    if sys == "dkp" or (sys == "hybrid" and CC.Points.Rules().hybridPoints == "dkp") then
        local mine, place = L.DKP(who), 1
        for name, v in pairs(L.State().dkp) do if name ~= main and v > mine then place = place + 1 end end
        reply(who, ("You have %s DKP%s · #%d in the guild."):format(CC.FmtPoints(mine), alt, place))
    elseif sys == "epgp" or sys == "hybrid" then
        local pr, place = L.PR(who) or 0, 1
        for name in pairs(L.State().ep) do if name ~= main and (L.PR(name) or 0) > pr then place = place + 1 end end
        reply(who, ("EP %s · GP %s · priority %.2f%s · #%d in the guild."):format(CC.FmtPoints(L.EP(who)), CC.FmtPoints(L.GP(who)), pr, alt, place))
    else
        local pct, there, total = L.Attendance(who, 30)
        reply(who, ("We use %s, so there are no points. Attendance: %s."):format(sys == "sr" and "soft reserves" or "loot council",
            pct and (pct .. "% (" .. there .. " of " .. total .. " nights, 30 days)") or "no nights yet"))
    end
end

local function handleSignup(who, status, roleWord)
    local SU = CC.SignUps
    local alias = { yes = "coming", come = "coming", coming = "coming", late = "late", maybe = "tentative", tentative = "tentative",
        tent = "tentative", ["in"] = "coming", bench = "bench", standby = "bench", no = "absent", absent = "absent", out = "absent", cant = "absent" }
    local key = alias[status]
    if not key then reply(who, "Sign up with 'signup coming', 'signup late', 'signup tentative', 'signup bench' or 'signup absent'."); return end
    local e = SU.Next()
    if not e then reply(who, "There's no raid night posted yet."); return end
    local role = roleWord and SU.RoleWord(roleWord)
    SU.AnswerFor(e.id, who, key, CC.ClassOf(who), role)
    local a = e.ans[who]
    reply(who, ("Signed you up as %s (%s) for %s, %s.%s"):format(SU.VALID[key].label:lower(), a and a.ro or "dps", e.title, date("%A %H:%M", e.t),
        role and "" or " Add your role: 'signup coming tank', 'healer' or 'dps'."))
end

local function help(who)
    local s = CC.session
    if s and not s.closed and s.owner == CC.Me() then
        reply(who, "Loot: 'loot' lists the items, then " .. WH.Examples(s) .. ". 'pass all' passes on everything.")
    end
    if L.CanEdit() then
        reply(who, "Also: 'dkp' (your points), 'signup coming|late|tentative|bench|absent' plus 'tank|healer|dps', 'inv', 'bench' (join the bench)" ..
            (CC.Reserve.IsOwner() and ", 'sr [item]' (soft reserve)" or "") .. ".")
    end
end

-- may this client answer this command?
local function mine(cmd)
    local s = CC.session
    local owner = s and not s.closed and s.owner == CC.Me()
    if cmd.k == "answer" or cmd.k == "bid" or cmd.k == "items" or cmd.k == "passall" then return owner, s end
    if cmd.k == "points" or cmd.k == "signup" then return L.CanEdit() end
    if cmd.k == "help" then return owner or L.CanEdit() end
end
WH.Mine = mine

-- a single word ("need", "pass") only counts while a session is open, so ordinary chat isn't taken
local function wanted(cmd)
    if not cmd then return false end
    if cmd.k == "answer" and not cmd.i then
        local s = CC.session
        return s and not s.closed and s.owner == CC.Me() and WH.Key(s, cmd.w) ~= nil
    end
    return true
end

WH.recent = {}
local recent = WH.recent
function WH.Handle(msg, sender)
    if CC.DB().whisperCommands == false then return false end
    local who = CC.Short(sender)
    if not who or who == CC.Me() then return false end
    local cmd = WH.Parse(msg)
    if not wanted(cmd) then return false end
    local ok, s = mine(cmd)
    if not ok then return false end
    -- a little flood guard: 8 commands in 10 seconds
    local now = GetTime()
    local r = recent[who] or {}
    local keep = {}
    for _, t in ipairs(r) do if now - t < 10 then keep[#keep + 1] = t end end
    if #keep >= 8 then return true end
    keep[#keep + 1] = now
    recent[who] = keep
    if cmd.k == "help" then help(who)
    elseif cmd.k == "points" then handlePoints(who)
    elseif cmd.k == "signup" then handleSignup(who, cmd.s, cmd.ro)
    else handleLoot(who, cmd, s) end
    return true
end

------------------------------------------------------------------------
-- telling the raid how, when a session starts
------------------------------------------------------------------------
local told = {}
CC:On("SESSION", function()
    local s = CC.session
    if not s or s.test or s.closed or s.owner ~= CC.Me() then return end
    if CC.DB().whisperAnnounce == false or CC.DB().whisperCommands == false then return end
    local ch = CC.GroupChannel()
    if not ch then return end
    local from = (told[s.id] or 0) + 1
    if from > #s.items then return end
    told[s.id] = #s.items
    local parts = {}
    for i = from, #s.items do parts[#parts + 1] = i .. ") " .. s.items[i].link end
    -- a chat line holds about three item links
    local line = {}
    for k, p in ipairs(parts) do
        line[#line + 1] = p
        if #line == 3 or k == #parts then pcall(SendChatMessage, "Loot: " .. table.concat(line, "  "), ch); line = {} end
    end
    if from == 1 then
        pcall(SendChatMessage, ("No Zugnomics? Whisper %s: %s. 'help' for more."):format(CC.Me(), WH.Examples(s)), ch)
    end
end)

------------------------------------------------------------------------
-- events, and keeping the chat window clean
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_WHISPER")
ev:SetScript("OnEvent", function(_, _, msg, sender)
    msg, sender = CC.Readable(msg), CC.Readable(sender)
    if msg and sender then WH.Handle(msg, sender) end
end)

if ChatFrame_AddMessageEventFilter then
    -- commands I answer, and my own replies, stay out of the chat window
    ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER", function(_, _, msg, sender)
        msg, sender = CC.Readable(msg), CC.Readable(sender)
        if not (msg and sender) then return false end
        if CC.DB().hideWhispers == false or CC.DB().whisperCommands == false then return false end
        local cmd = WH.Parse(msg)
        if wanted(cmd) and mine(cmd) and CC.Short(sender) ~= CC.Me() then return true end
        return false
    end)
    ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", function(_, _, msg)
        msg = CC.Readable(msg)
        if not msg or CC.DB().hideWhispers == false then return false end
        return type(msg) == "string" and msg:sub(1, #PREFIX) == PREFIX
    end)
end
