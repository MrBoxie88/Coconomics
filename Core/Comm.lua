local _, CC = ...

-- Addon messages: tables are packed into a string, cut into slices,
-- queued so the server never throttles us, and glued back together.
local PREFIX = "Coconomics"   -- the addon's old name: kept so every version, old and new, still talks to each other
local SLICE = 230
local GAP = 0.2

------------------------------------------------------------------------
-- packing: s<len>:<bytes>  n<number>;  T  F  Z(nil)  { key value ... }
------------------------------------------------------------------------
local function enc(v, out)
    local t = type(v)
    if t == "string" then
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "number" then
        out[#out + 1] = "n" .. tostring(v) .. ";"
    elseif t == "boolean" then
        out[#out + 1] = v and "T" or "F"
    elseif t == "table" then
        out[#out + 1] = "{"
        for k, x in pairs(v) do
            local kt, xt = type(k), type(x)
            if (kt == "string" or kt == "number") and xt ~= "function" and xt ~= "userdata" then
                enc(k, out); enc(x, out)
            end
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = "Z"
    end
end
function CC.Pack(v)
    local out = {}
    enc(v, out)
    return table.concat(out)
end

local function dec(s, i, depth)
    local c = s:sub(i, i)
    if c == "s" then
        local colon = s:find(":", i + 1, true)
        local len = tonumber(s:sub(i + 1, colon - 1))
        if not len or len < 0 or colon + len > #s then error("bad string") end
        return s:sub(colon + 1, colon + len), colon + len + 1
    elseif c == "n" then
        local semi = s:find(";", i + 1, true)
        local n = tonumber(s:sub(i + 1, semi - 1))
        if not n then error("bad number") end
        return n, semi + 1
    elseif c == "T" then return true, i + 1
    elseif c == "F" then return false, i + 1
    elseif c == "Z" then return nil, i + 1
    elseif c == "{" then
        if depth > 10 then error("too deep") end
        local t = {}
        i = i + 1
        while s:sub(i, i) ~= "}" do
            if i > #s then error("unfinished table") end
            local k, v
            k, i = dec(s, i, depth + 1)
            v, i = dec(s, i, depth + 1)
            if k ~= nil then t[k] = v end
        end
        return t, i + 1
    end
    error("bad tag")
end
function CC.Unpack(s)
    if type(s) ~= "string" or s == "" then return nil end
    local ok, v = pcall(dec, s, 1, 0)
    if ok then return v end
end

------------------------------------------------------------------------
-- sending
------------------------------------------------------------------------
local queue, ticking, serial = {}, false, 0
-- what I sent lately: my own messages come back from the server with my full name (surname
-- included), which is how Zugnomics learns it
local sentIds = {}

local function sendOne(item)
    local api = C_ChatInfo
    local fn = (api and api.SendAddonMessage) or SendAddonMessage
    if not fn then return true end
    local ok, result = pcall(fn, PREFIX, item.text, item.channel, item.target)
    if not ok then return true end
    if result == false then return false end
    if type(result) == "number" and Enum and Enum.SendAddonMessageResult then
        local r = Enum.SendAddonMessageResult
        if result == r.AddonMessageThrottle or result == r.ChannelThrottle or result == r.GeneralError then return false end
    end
    return true
end

local function pump()
    if #queue == 0 then ticking = false; return end
    local item = queue[1]
    item.tries = (item.tries or 0) + 1
    if sendOne(item) or item.tries >= 20 then table.remove(queue, 1) end
    C_Timer.After(GAP, pump)
end

-- kind: a short word. data: any table. channel: RAID/PARTY/INSTANCE_CHAT/GUILD/WHISPER.
-- Group messages are handled here at once as well, so the sender's own window
-- updates without waiting for the echo (and a solo test works with no group).
function CC.Send(kind, data, channel, target)
    if CC.dormant then return false end
    local payload = CC.Pack(data or {})
    local me = CC.Me()
    if channel ~= "WHISPER" then
        CC:Fire("COMM", kind, data or {}, me, channel or "LOCAL")
    elseif target == me then
        CC:Fire("COMM", kind, data or {}, me, "WHISPER")
        return true
    end
    if not channel then return true end
    serial = (serial % 4095) + 1
    sentIds[kind .. ":" .. serial] = GetTime()
    local total = math.max(1, math.ceil(#payload / SLICE))
    for i = 1, total do
        queue[#queue + 1] = {
            text = ("%s~%x~%x~%x~%s"):format(kind, serial, i, total, payload:sub((i - 1) * SLICE + 1, i * SLICE)),
            channel = channel,
            target = target,
        }
    end
    if not ticking then ticking = true; pump() end
    return true
end

function CC.SendGroup(kind, data)
    return CC.Send(kind, data, CC.GroupChannel())
end

function CC.Busy() return #queue end

------------------------------------------------------------------------
-- receiving
------------------------------------------------------------------------
local CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true, GUILD = true, WHISPER = true }
local inbox = {}
local MAX_INBOX = 80

-- a sender may not flood us: 40 slices in 5 seconds is already a lot
local rate = {}
local function overLimit(sender)
    local now = GetTime()
    local r = rate[sender]
    if not r or now - r.t > 5 then r = { t = now, n = 0 }; rate[sender] = r end
    r.n = r.n + 1
    return r.n > 60
end

local function deliver(kind, text, who, channel)
    local data = CC.Unpack(text)
    if type(data) ~= "table" then return end
    CC:Fire("COMM", kind, data, who, channel)
end

local myProbe
local function receive(prefix, text, channel, sender)
    prefix, text, channel, sender = CC.Readable(prefix), CC.Readable(text), CC.Readable(channel), CC.Readable(sender)
    if prefix ~= PREFIX or type(text) ~= "string" or type(sender) ~= "string" or not CHANNELS[channel] then return end
    local who = CC.Short(sender)
    if not who or who == CC.Me() then return end
    -- "hello me": a message I sent to learn the name the server gives me
    local probe = text:match("^ME~(%w+)$")
    if probe then
        if probe == myProbe then CC.SetMyName(who) end
        return
    end
    local kind, id, index, total, slice = text:match("^(%w+)~(%x+)~(%x+)~(%x+)~(.*)$")
    if not kind then return end
    -- my own message coming back under a name I didn't expect: before I knew my surname, or with
    -- a wrong one saved (another character with the same first name). The server's name is right.
    local mine = CC.Short(UnitName("player"))
    if CC.FirstName(who) == CC.FirstName(mine) then
        local at = sentIds[kind .. ":" .. tonumber(id, 16)]
        if at and GetTime() - at < 30 then CC.SetMyName(who); return end
    end
    if overLimit(who) then return end
    index, total = tonumber(index, 16), tonumber(total, 16)
    if not index or not total or total < 1 or total > 400 or index < 1 or index > total then return end
    if total == 1 then deliver(kind, slice, who, channel); return end
    local key = who .. ":" .. channel .. ":" .. kind .. ":" .. id
    local box = inbox[key]
    if not box or box.total ~= total then
        local count, oldest, oldestBorn = 0, nil, math.huge
        for k, other in pairs(inbox) do
            count = count + 1
            if other.born < oldestBorn then oldest, oldestBorn = k, other.born end
        end
        if count >= MAX_INBOX and oldest then inbox[oldest] = nil end
        box = { total = total, got = 0, parts = {}, born = GetTime() }
        inbox[key] = box
    end
    if not box.parts[index] then
        box.parts[index] = slice
        box.got = box.got + 1
    end
    if box.got == box.total then
        inbox[key] = nil
        deliver(kind, table.concat(box.parts, "", 1, box.total), who, channel)
    end
    for k, other in pairs(inbox) do
        if GetTime() - other.born > 120 then inbox[k] = nil end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("CHAT_MSG_ADDON")
f:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        elseif RegisterAddonMessagePrefix then
            RegisterAddonMessagePrefix(PREFIX)
        end
        -- ask the server for my own full name: a message to the guild (or group) comes back to me
        -- with it. A whisper to myself doesn't work: whispers need the surname I don't know yet.
        myProbe = tostring(math.random(100000, 999999))
        local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
        local function ask()
            if not send then return end
            local ch = (IsInGuild and IsInGuild()) and "GUILD" or CC.GroupChannel()
            if ch then pcall(send, PREFIX, "ME~" .. myProbe, ch)
            else pcall(send, PREFIX, "ME~" .. myProbe, "WHISPER", UnitName("player")) end
        end
        ask()
        C_Timer.After(15, ask)
        CC:Fire("LOGIN")
    elseif not CC.dormant then
        local prefix, text, channel, sender = ...
        if not (CC.Readable(prefix) and CC.Readable(text) and CC.Readable(sender)) then return end
        receive(...)
    end
end)

------------------------------------------------------------------------
-- /zug comm: does anything get through? Sends a ping to the group and to each member by
-- whisper, shows what the game answered for each send, and logs for 15 seconds every addon
-- message that arrives (ours raw, before any checks, and a count of other addons').
------------------------------------------------------------------------
local diag
local function v(x)
    if x == nil then return "nil" end
    if issecretvalue and issecretvalue(x) then return "SECRET" end
    return tostring(x)
end
local probe = CreateFrame("Frame")
probe:RegisterEvent("CHAT_MSG_ADDON")
probe:SetScript("OnEvent", function(_, _, prefix, text, channel, sender)
    if not diag then return end
    if issecretvalue and issecretvalue(prefix) then diag.secret = diag.secret + 1; return end
    if prefix ~= PREFIX then diag.other = diag.other + 1; return end
    diag.ours = diag.ours + 1
    if #diag.lines < 40 then
        diag.lines[#diag.lines + 1] = ("  in  %s from %s: %s"):format(v(channel), v(sender), (v(text)):sub(1, 40))
    end
end)

local function sendRaw(text, channel, target)
    local api = C_ChatInfo
    local fn = (api and api.SendAddonMessage) or SendAddonMessage
    if not fn then return "no SendAddonMessage" end
    local r = { pcall(fn, PREFIX, text, channel, target) }
    if not r[1] then return "error: " .. tostring(r[2]) end
    local code = r[2]
    local name
    if type(code) == "number" and Enum and Enum.SendAddonMessageResult then
        for k, n in pairs(Enum.SendAddonMessageResult) do if n == code then name = k end end
    end
    return v(code) .. (name and (" (" .. name .. ")") or "")
end

function CC.CommCheck()
    if diag then CC.Print("Already checking, wait for the results."); return end
    diag = { lines = {}, ours = 0, other = 0, secret = 0 }
    local L = diag.lines
    local reg = C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered and C_ChatInfo.IsAddonMessagePrefixRegistered(PREFIX)
    L[#L + 1] = ("Zugnomics %s · me %s (game name %s) · prefix %s registered: %s · dormant: %s"):format(CC.VERSION or "?", v(CC.Me()), v(UnitName("player")), PREFIX, v(reg), v(CC.dormant))
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then L[#L + 1] = "  chat lockdown: " .. v(select(2, pcall(C_ChatInfo.InChatMessagingLockdown))) end
    local ch = CC.GroupChannel()
    L[#L + 1] = ("  in a group: %s · channel %s · in combat: %s · in instance: %s"):format(v(IsInGroup and IsInGroup()), v(ch), v(InCombatLockdown and InCombatLockdown()), v(IsInInstance and IsInInstance()))
    -- keep it registered, just in case
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then L[#L + 1] = "  register again: " .. v(select(2, pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX))) end
    if ch then L[#L + 1] = ("  out %s ping: %s"):format(ch, sendRaw("PI~1~1~1~", ch)) end
    for _, u in ipairs(CC.GroupUnits()) do
        if u ~= "player" then
            local n = UnitName(u)
            local full = CC.Short(n)
            L[#L + 1] = ("  member %s: game name %s · whisper ping: %s"):format(u, v(n), sendRaw("PI~1~1~1~", "WHISPER", full))
        end
    end
    L[#L + 1] = ("  whisper myself: %s"):format(sendRaw("PI~1~1~1~", "WHISPER", UnitName("player")))
    L[#L + 1] = "listening for 15 seconds…"
    CC.Print("Checking addon messages for 15 seconds. Ask your friend to type /zug comm too.")
    C_Timer.After(15, function()
        local d = diag
        diag = nil
        d.lines[#d.lines + 1] = ("heard: %d of ours, %d from other addons, %d secret"):format(d.ours, d.other, d.secret)
        CC.W.CopyBox("Zugnomics message check", table.concat(d.lines, "\n"), "Ctrl+A, Ctrl+C, then paste it to Claude.")
    end)
end
