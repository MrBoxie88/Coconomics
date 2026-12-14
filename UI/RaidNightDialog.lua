local _, CC = ...
local W = CC.W

-- Post or edit a raid night: a name, a day picked on a calendar, a time and the roles it needs.
local frame
local state = {}   -- { id = editing id or nil, title, y, m, d, hour, min, tg }

-- the raids open on WoW Forever right now: name, size (add new ones here as they release)
local RAIDS = { { "Barrow Deeps", 10 }, { "Hyjal Summit", 20 }, { "Onyxia's Lair", 40 } }
local WEEK = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }

local function daysIn(y, m) return date("*t", time({ year = y, month = m + 1, day = 0, hour = 12 })).day end
local function stamp() return time({ year = state.y, month = state.m, day = state.d, hour = state.hour, min = state.min, sec = 0 }) end
local function today()
    local n = date("*t")
    return time({ year = n.year, month = n.month, day = n.day, hour = 0 })
end

local paint

local function setSize(n)
    state.size = n
    local st = CC.SignUps.SIZE_TARGETS[n]
    if st then state.tg = { tank = st.tank, healer = st.healer, dps = st.dps } end
end

local function build()
    local f = W.Window("CoconomicsRaidNight", 560, 712)
    f:SetFrameStrata("DIALOG")
    frame = f
    f:DragBy(f)
    f.title = W.Text(f, 19, "text", "head"); f.title:SetPoint("TOPLEFT", 24, -20)
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -60, 0)
    f.sub:SetText("Everyone in the guild with Coconomics sees it and can answer.")
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)

    -- name, with the usual raids one click away
    local cap1 = W.Text(f, 10, "dim", "bold"); cap1:SetPoint("TOPLEFT", 24, -78); cap1:SetText("RAID")
    f.name = W.Input(f, 512, "Name, like Barrow Deeps", function(t) state.title = CC.Trim(t) end, function(t) state.title = CC.Trim(t); paint() end)
    f.name:SetPoint("TOPLEFT", cap1, "BOTTOMLEFT", 0, -8)
    f.chips = {}
    local prev
    for k, r in ipairs(RAIDS) do
        local b = W.Button(f, ("%s · %d"):format(r[1], r[2]), 164, 26, "quiet")
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 10, 0) else b:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -8) end
        W.Tip(b, r[1], ("%d-man raid. Fills in the name, size and roles."):format(r[2]))
        b:SetScript("OnClick", function() state.title = r[1]; f.name:SetValue(r[1]); setSize(r[2]); paint() end)
        f.chips[k] = b
        prev = b
    end

    -- the calendar
    local cap2 = W.Text(f, 10, "dim", "bold"); cap2:SetPoint("TOPLEFT", 24, -184); cap2:SetText("DAY")
    local cal = CreateFrame("Frame", nil, f)
    cal:SetPoint("TOPLEFT", cap2, "BOTTOMLEFT", 0, -8); cal:SetSize(512, 278)
    W.Box(cal, "deep", "line", 10)
    f.month = W.Text(cal, 14, "text", "head", "CENTER"); f.month:SetPoint("TOP", 0, -12)
    local prevM = W.Button(cal, "‹", 34, 28, "quiet"); prevM:SetPoint("TOPLEFT", 10, -8)
    local nextM = W.Button(cal, "›", 34, 28, "quiet"); nextM:SetPoint("TOPRIGHT", -10, -8)
    local function shift(n)
        local m, y = state.vm + n, state.vy
        if m < 1 then m, y = 12, y - 1 elseif m > 12 then m, y = 1, y + 1 end
        state.vm, state.vy = m, y
        paint()
    end
    prevM:SetScript("OnClick", function() shift(-1) end)
    nextM:SetScript("OnClick", function() shift(1) end)
    local cw, ch = (512 - 20) / 7, 34
    for k, wd in ipairs(WEEK) do
        local t = W.Text(cal, 10, "dim", "bold", "CENTER")
        t:SetPoint("TOPLEFT", 10 + (k - 1) * cw, -46); t:SetWidth(cw); t:SetText(wd:upper())
    end
    f.days = {}
    for i = 1, 42 do
        local b = CreateFrame("Button", nil, cal)
        b:SetSize(cw - 4, ch - 4)
        local r, c = math.floor((i - 1) / 7), (i - 1) % 7
        b:SetPoint("TOPLEFT", 12 + c * cw, -64 - r * ch)
        b.box = W.Box(b, "raise", "line", 7)
        b.t = W.Text(b, 12, "text", "bold", "CENTER"); b.t:SetPoint("CENTER")
        b:SetScript("OnClick", function(self)
            if not self.day or self.past then return end
            state.y, state.m, state.d = state.vy, state.vm, self.day
            paint()
        end)
        f.days[i] = b
    end

    -- time and roles
    local cap3 = W.Text(f, 10, "dim", "bold"); cap3:SetPoint("TOPLEFT", 24, -496); cap3:SetText("START")
    f.hour = W.Stepper(f, 0, 23, 1, function(v) state.hour = v; paint() end, function(v) return ("%02d"):format(v) end)
    f.hour:SetPoint("TOPLEFT", cap3, "BOTTOMLEFT", 0, -8); f.hour:SetWidth(110)
    f.min = W.Stepper(f, 0, 45, 15, function(v) state.min = v; paint() end, function(v) return (":%02d"):format(v) end)
    f.min:SetPoint("LEFT", f.hour, "RIGHT", 8, 0); f.min:SetWidth(110)

    local cap5 = W.Text(f, 10, "dim", "bold"); cap5:SetPoint("TOPLEFT", 280, -496); cap5:SetText("RAID SIZE")
    f.size = W.Segmented(f, { { "10", "10-man" }, { "20", "20-man" }, { "40", "40-man" } }, function(k) setSize(tonumber(k)); paint() end, 34)
    f.size:SetPoint("TOPLEFT", cap5, "BOTTOMLEFT", 0, -8)

    local cap4 = W.Text(f, 10, "dim", "bold"); cap4:SetPoint("TOPLEFT", 24, -566); cap4:SetText("ROLES IT NEEDS")
    local function role(v, k) state.tg[k] = v; paint() end
    f.tank = W.Stepper(f, 0, 10, 1, function(v) role(v, "tank") end, function(v) return v .. " tanks" end)
    f.tank:SetPoint("TOPLEFT", cap4, "BOTTOMLEFT", 0, -8); f.tank:SetWidth(150)
    f.heal = W.Stepper(f, 0, 15, 1, function(v) role(v, "healer") end, function(v) return v .. " healers" end)
    f.heal:SetPoint("LEFT", f.tank, "RIGHT", 8, 0); f.heal:SetWidth(160)
    f.dps = W.Stepper(f, 0, 40, 1, function(v) role(v, "dps") end, function(v) return v .. " DPS" end)
    f.dps:SetPoint("LEFT", f.heal, "RIGHT", 8, 0); f.dps:SetWidth(150)
    f.total = W.Text(f, 11, "dim"); f.total:SetPoint("TOPLEFT", f.tank, "BOTTOMLEFT", 0, -8)

    f.when = W.Text(f, 12, "sub"); f.when:SetPoint("BOTTOMLEFT", 24, 30); f.when:SetPoint("RIGHT", -170, 0)
    f.when:SetWordWrap(false)
    f.ok = W.Button(f, "Post", 130, 38, "primary"); f.ok:SetPoint("BOTTOMRIGHT", -20, 18)
    f.ok:SetScript("OnClick", function()
        local SU = CC.SignUps
        local title = (state.title and state.title ~= "") and state.title or "Raid"
        local t = stamp()
        if t < time() - 3600 then CC.Print("Pick a day and time that hasn't passed."); return end
        local tg = { tank = state.tg.tank, healer = state.tg.healer, dps = state.tg.dps }
        local e
        if state.id then e = SU.Edit(state.id, title, t, tg, state.size) else e = SU.Post(title, t, nil, tg, state.size) end
        if e then f:Hide(); if f.done then f.done(e) end end
    end)
end

paint = function()
    local f = frame
    f.title:SetText(state.id and "Edit raid night" or "Post a raid night")
    f.ok:SetLabel(state.id and "Save" or "Post")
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
            local isToday = ts == t0
            b.day, b.past = day, ts < t0
            b:Show()
            b.t:SetText(day)
            b.box:SetFill(sel and "lagoonDeep" or "raise", sel and 1 or (b.past and 0.25 or 0.8))
            b.box:SetBorder(sel and "lagoon" or (isToday and "sunset" or "line"), 1)
            b.t:SetTextColor(W.Color(sel and "lagoonText" or (b.past and "mute" or "text")))
        else
            b.day = nil
            b:Hide()
        end
    end
    f.hour:SetValue(state.hour); f.min:SetValue(state.min)
    f.tank:SetValue(state.tg.tank); f.heal:SetValue(state.tg.healer); f.dps:SetValue(state.tg.dps)
    f.size:Select(tostring(state.size))
    local sum = state.tg.tank + state.tg.healer + state.tg.dps
    f.total:SetText(sum == state.size and (W.Hex("mint") .. ("%d players, a full %d-man"):format(sum, state.size) .. "|r")
        or (W.Hex("sunset") .. ("%d players for a %d-man raid"):format(sum, state.size) .. "|r"))
    local t = stamp()
    local left = t - time()
    local away = left < 0 and "already started" or (left < 86400 and ("in " .. math.floor(left / 3600) .. " h") or ("in " .. math.floor((left + 43200) / 86400) .. " days"))
    f.when:SetText(W.Hex("text") .. ((state.title and state.title ~= "") and state.title or "Raid") .. "|r · " .. date("%A %d %B, %H:%M", t) .. " · " .. away)
end

-- id = a raid night to edit, or nil for a new one; done(e) after it's saved
function CC.OpenRaidNight(id, done)
    if not CC.Ledger.CanEdit() then CC.Print("Only officers can post or change raid nights."); return end
    if not frame then build() end
    local SU = CC.SignUps
    local e = id and SU.Get(id)
    local t
    if e then
        t = e.t
        state = { id = id, title = e.title, tg = SU.Targets(e), size = SU.Size(e) }
    else
        local hh, mm = (CC.RaidNight.Settings().startTime or "19:30"):match("(%d+):(%d+)")
        local n = date("*t", time() + 86400)
        t = time({ year = n.year, month = n.month, day = n.day, hour = tonumber(hh) or 19, min = tonumber(mm) or 30 })
        state = { title = "", tg = SU.Targets() }
        state.size = (state.tg.tank or 0) + (state.tg.healer or 0) + (state.tg.dps or 0)
    end
    state.tg = { tank = state.tg.tank or 2, healer = state.tg.healer or 8, dps = state.tg.dps or 30 }
    -- the nearest of 10, 20 and 40
    local best = 40
    for _, n in ipairs(SU.SIZES) do if math.abs(n - (state.size or 40)) < math.abs(best - (state.size or 40)) then best = n end end
    state.size = best
    local d = date("*t", t)
    state.y, state.m, state.d, state.hour = d.year, d.month, d.day, d.hour
    state.min = math.floor(d.min / 15 + 0.5) * 15
    if state.min == 60 then state.min = 45 end
    state.vy, state.vm = d.year, d.month
    frame.done = done
    frame.name:SetValue(state.title)
    frame:Show()
    paint()
end
