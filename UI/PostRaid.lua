local _, CC = ...
local W = CC.W

-- Post or edit a raid: which raid, the day, the start time, when invites go out, the size,
-- the roles it needs and a note. Officers only.
local frame
local state = {}

-- the raids open on WoW Forever right now: name, size (add new ones here as they open)
local RAIDS = { { "Barrow Deeps", 10 }, { "Hyjal Summit", 20 }, { "Onyxia's Lair", 40 } }
local WEEK = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }

local function daysIn(y, m) return date("*t", time({ year = y, month = m + 1, day = 0, hour = 12 })).day end
local function stamp() return time({ year = state.y, month = state.m, day = state.d, hour = state.hour, min = state.min, sec = 0 }) end
local function today()
    local n = date("*t")
    return time({ year = n.year, month = n.month, day = n.day, hour = 0 })
end
-- "8:00 PM"
function CC.Clock(t)
    return tostring(tonumber(date("%I", t))) .. date(":%M %p", t)
end
local function clockOf(h, m) return CC.Clock(time({ year = 2026, month = 1, day = 1, hour = h, min = m })) end

local paint

local function setSize(n)
    state.size = n
    local st = CC.SignUps.SIZE_TARGETS[n]
    if st then state.tg = { tank = st.tank, healer = st.healer, dps = st.dps } end
end

local function build()
    local f = W.Window("ZugnomicsPostRaid", 560, 770)
    f:SetFrameStrata("DIALOG")
    frame = f
    f:DragBy(f)
    f.title = W.Text(f, 19, "text", "head"); f.title:SetPoint("TOPLEFT", 24, -20)
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -60, 0)
    f.sub:SetText("Everyone in the guild with Zugnomics sees it on the calendar right away.")
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)

    -- the raid
    local cap1 = W.Text(f, 10, "dim", "bold"); cap1:SetPoint("TOPLEFT", 24, -76); cap1:SetText("RAID")
    f.chips = {}
    local prev
    for k, r in ipairs(RAIDS) do
        local b = W.Button(f, ("%s · %d"):format(r[1], r[2]), 164, 32, "ghost")
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 10, 0) else b:SetPoint("TOPLEFT", cap1, "BOTTOMLEFT", 0, -8) end
        b:SetScript("OnClick", function() state.title = r[1]; setSize(r[2]); paint() end)
        b.raid = r[1]
        f.chips[k] = b
        prev = b
    end

    -- the day
    local cap2 = W.Text(f, 10, "dim", "bold"); cap2:SetPoint("TOPLEFT", 24, -138); cap2:SetText("DAY")
    local cal = CreateFrame("Frame", nil, f)
    cal:SetPoint("TOPLEFT", cap2, "BOTTOMLEFT", 0, -8); cal:SetSize(512, 262)
    W.Box(cal, "deep", "line", 10)
    f.month = W.Text(cal, 14, "text", "head", "CENTER"); f.month:SetPoint("TOP", 0, -12)
    local prevM = W.Button(cal, "<", 34, 28, "quiet"); prevM:SetPoint("TOPLEFT", 10, -8)
    local nextM = W.Button(cal, ">", 34, 28, "quiet"); nextM:SetPoint("TOPRIGHT", -10, -8)
    local function shift(n)
        local m, y = state.vm + n, state.vy
        if m < 1 then m, y = 12, y - 1 elseif m > 12 then m, y = 1, y + 1 end
        state.vm, state.vy = m, y
        paint()
    end
    prevM:SetScript("OnClick", function() shift(-1) end)
    nextM:SetScript("OnClick", function() shift(1) end)
    local cw, ch = (512 - 20) / 7, 32
    for k, wd in ipairs(WEEK) do
        local t = W.Text(cal, 10, "dim", "bold", "CENTER")
        t:SetPoint("TOPLEFT", 10 + (k - 1) * cw, -46); t:SetWidth(cw); t:SetText(wd:upper())
    end
    f.days = {}
    for i = 1, 42 do
        local b = CreateFrame("Button", nil, cal)
        b:SetSize(cw - 4, ch - 4)
        local r, c = math.floor((i - 1) / 7), (i - 1) % 7
        b:SetPoint("TOPLEFT", 12 + c * cw, -62 - r * ch)
        b.box = W.Box(b, "raise", "line", 7)
        b.t = W.Text(b, 12, "text", "bold", "CENTER"); b.t:SetPoint("CENTER")
        b.dot = W.Text(b, 9, "lagoonText", "bold", "RIGHT"); b.dot:SetPoint("TOPRIGHT", -3, -2)
        b:SetScript("OnClick", function(self)
            if not self.day or self.past then return end
            state.y, state.m, state.d = state.vy, state.vm, self.day
            paint()
        end)
        f.days[i] = b
    end

    -- time, invites, size
    local cap3 = W.Text(f, 10, "dim", "bold"); cap3:SetPoint("TOPLEFT", 24, -436); cap3:SetText("START")
    f.time = W.Stepper(f, 0, 24 * 4 - 1, 1, function(v) state.hour, state.min = math.floor(v / 4), (v % 4) * 15; paint() end,
        function(v) return clockOf(math.floor(v / 4), (v % 4) * 15) end)
    f.time:SetPoint("TOPLEFT", cap3, "BOTTOMLEFT", 0, -8); f.time:SetWidth(170)

    local cap6 = W.Text(f, 10, "dim", "bold"); cap6:SetPoint("TOPLEFT", 214, -436); cap6:SetText("INVITES")
    f.inv = W.Segmented(f, { { "0", "None" }, { "15", "15 min before" }, { "30", "30 min" } }, function(k) state.inv = tonumber(k); paint() end, 32)
    f.inv:SetPoint("TOPLEFT", cap6, "BOTTOMLEFT", 0, -8)

    local cap5 = W.Text(f, 10, "dim", "bold"); cap5:SetPoint("TOPLEFT", 24, -502); cap5:SetText("SIZE")
    f.size = W.Segmented(f, { { "10", "10-man" }, { "20", "20-man" }, { "40", "40-man" } }, function(k) setSize(tonumber(k)); paint() end, 32)
    f.size:SetPoint("TOPLEFT", cap5, "BOTTOMLEFT", 0, -8)

    local cap4 = W.Text(f, 10, "dim", "bold"); cap4:SetPoint("TOPLEFT", 24, -568); cap4:SetText("ROLES IT NEEDS")
    local function role(v, k) state.tg[k] = v; paint() end
    f.tank = W.Stepper(f, 0, 10, 1, function(v) role(v, "tank") end, function(v) return v .. " tanks" end)
    f.tank:SetPoint("TOPLEFT", cap4, "BOTTOMLEFT", 0, -8); f.tank:SetWidth(164)
    f.heal = W.Stepper(f, 0, 15, 1, function(v) role(v, "healer") end, function(v) return v .. " healers" end)
    f.heal:SetPoint("LEFT", f.tank, "RIGHT", 10, 0); f.heal:SetWidth(164)
    f.dps = W.Stepper(f, 0, 40, 1, function(v) role(v, "dps") end, function(v) return v .. " DPS" end)
    f.dps:SetPoint("LEFT", f.heal, "RIGHT", 10, 0); f.dps:SetWidth(164)
    f.total = W.Text(f, 11, "dim"); f.total:SetPoint("TOPLEFT", f.tank, "BOTTOMLEFT", 0, -6)

    local cap7 = W.Text(f, 10, "dim", "bold"); cap7:SetPoint("TOPLEFT", 24, -654); cap7:SetText("NOTE")
    f.note = W.Input(f, 512, "Fire resist gear, bring flasks", function(t) state.note = t end, function(t) state.note = t end)
    f.note:SetPoint("TOPLEFT", cap7, "BOTTOMLEFT", 0, -8)

    f.when = W.Text(f, 12, "sub"); f.when:SetPoint("BOTTOMLEFT", 24, 30); f.when:SetPoint("RIGHT", -170, 0)
    f.when:SetWordWrap(false)
    f.ok = W.Button(f, "Post raid", 130, 38, "primary"); f.ok:SetPoint("BOTTOMRIGHT", -20, 18)
    f.ok:SetScript("OnClick", function()
        local SU = CC.SignUps
        if not state.title then CC.Print("Pick a raid first."); return end
        local t = stamp()
        if t < time() - 3600 then CC.Print("Pick a day and time that hasn't passed."); return end
        local tg = { tank = state.tg.tank, healer = state.tg.healer, dps = state.tg.dps }
        local e
        if state.id then e = SU.Edit(state.id, state.title, t, tg, state.size, state.note or "", state.inv)
        else e = SU.Post(state.title, t, state.note, tg, state.size, state.inv) end
        if e then f:Hide(); if f.done then f.done(e) end end
    end)
end

paint = function()
    local f = frame
    f.title:SetText(state.id and "Edit raid" or "Post raid")
    f.ok:SetLabel(state.id and "Save" or "Post raid")
    for _, b in ipairs(f.chips) do b:SetOn(b.raid == state.title) end
    f.month:SetText(MONTHS[state.vm] .. " " .. state.vy)
    -- Monday first
    local first = date("*t", time({ year = state.vy, month = state.vm, day = 1, hour = 12 })).wday   -- 1 = Sunday
    local lead = (first + 5) % 7
    local n = daysIn(state.vy, state.vm)
    local t0 = today()
    for i, b in ipairs(f.days) do
        local day = i - lead
        if day >= 1 and day <= n then
            local ts = time({ year = state.vy, month = state.vm, day = day, hour = 0 })
            local sel = state.y == state.vy and state.m == state.vm and state.d == day
            b.day, b.past = day, ts < t0
            b:Show()
            b.t:SetText(day)
            b.box:SetFill(sel and "lagoonDeep" or "raise", sel and 1 or (b.past and 0.25 or 0.8))
            b.box:SetBorder(sel and "lagoon" or (ts == t0 and "sunset" or "line"), 1)
            b.t:SetTextColor(W.Color(sel and "lagoonText" or (b.past and "mute" or "text")))
            -- raids already on that day
            local on = #CC.SignUps.OnDay(state.vy, state.vm, day)
            b.dot:SetText(on > 0 and (on .. "") or "")
        else
            b.day = nil
            b:Hide()
        end
    end
    f.time:SetValue(state.hour * 4 + math.floor(state.min / 15))
    f.inv:Select(tostring(state.inv or 0))
    f.size:Select(tostring(state.size or ""))
    f.tank:SetValue(state.tg.tank); f.heal:SetValue(state.tg.healer); f.dps:SetValue(state.tg.dps)
    local sum = state.tg.tank + state.tg.healer + state.tg.dps
    f.total:SetText(("%d in all%s"):format(sum, state.size and sum ~= state.size and (W.Hex("sunset") .. " · the raid is " .. state.size .. "|r") or ""))
    f.note:SetValue(state.note or "")
    local t = stamp()
    f.when:SetText(state.title and (("%s · %s at %s%s"):format(state.title, date("%A, %B %d", t), CC.Clock(t),
        (state.inv or 0) > 0 and (" · invites at " .. CC.Clock(t - state.inv * 60)) or "")) or (W.Hex("mute") .. "Pick a raid|r"))
end

-- open it: id to edit a raid, or a day ({ y, m, d }) to post on; done(e) after saving
function CC.OpenPostRaid(id, day, done)
    if not CC.Ledger.CanEdit() then CC.Print("Only officers can post raids."); return end
    if not frame then build() end
    frame.done = done
    local SU = CC.SignUps
    local e = id and SU.Get(id)
    local n = date("*t")
    local start = CC.RaidNight.Settings().startTime or "20:00"
    local h, m = start:match("(%d+):(%d+)")
    state = { tg = { tank = 2, healer = 8, dps = 30 }, hour = tonumber(h) or 20, min = math.floor((tonumber(m) or 0) / 15) * 15, inv = 15 }
    if e then
        local t = date("*t", e.t)
        state.id, state.title, state.y, state.m, state.d, state.hour, state.min = e.id, e.title, t.year, t.month, t.day, t.hour, t.min
        state.size, state.note, state.inv = SU.Size(e), e.note, e.inv or 0
        local tg = SU.Targets(e)
        state.tg = { tank = tg.tank or 0, healer = tg.healer or 0, dps = tg.dps or 0 }
    else
        state.y, state.m, state.d = day and day[1] or n.year, day and day[2] or n.month, day and day[3] or n.day
    end
    state.vy, state.vm = state.y, state.m
    paint()
    frame:Show()
    frame:Raise()
end
