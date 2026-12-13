local _, CC = ...
local W = CC.W
local L = CC.Ledger
local RN = CC.RaidNight

-- Raids & EP: tonight's boss awards and on-time bonus, the bench, and attendance.
local function build(page)
    local head = CC.PageHeader(page, "Raids & EP", "")
    local onTime = head:AddRight(W.Button(page, "On-time bonus now", 150, 36, "sunset"))
    onTime:SetScript("OnClick", function()
        W.Confirm("On-time bonus", "Give the on-time bonus to everyone in the raid now (and the bench share)?", "Give bonus", function() RN.OnTime(true) end)
    end)
    local boss = head:AddRight(W.Button(page, "Boss kill…", 104, 36, "ghost"))
    local report = head:AddRight(W.Button(page, "Night report", 120, 36, "ghost", "report"))
    report:SetScript("OnClick", function() CC.Report.Show(12) end)
    W.Tip(report, "End-of-night report", "Bosses, loot, points and attendance from the last 12 hours, as Markdown for Discord.")
    local check = head:AddRight(W.Button(page, "Raid check", 116, 36, "ghost", "check"))
    local assign = head:AddRight(W.Button(page, "Assignments", 120, 36, "ghost"))
    W.Tip(assign, "Boss assignments", "Tank and healer jobs per boss, posted to the raid.")
    assign:SetScript("OnClick", function() CC.OpenAssign() end)
    check:SetScript("OnClick", function() CC.OpenCheck("buffs") end)
    W.Tip(check, "Raid check", "Flasks, elixirs, food and world buffs, and who has Coconomics.")
    boss:SetScript("OnClick", function()
        W.Prompt("Boss kill", "The boss's name. Everyone in the raid gets the boss award and attendance, the bench gets its share.",
            "", "Award", function(name) if name ~= "" then RN.BossKill(name, true) end end)
    end)

    ------------------------------------------------------------------
    -- right: the bench
    ------------------------------------------------------------------
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -68); aside:SetPoint("BOTTOMRIGHT", 0, 0)
    aside:SetWidth(300)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local bt = W.Text(aside, 18, "text", "head"); bt:SetPoint("TOPLEFT", 20, -20); bt:SetText("Bench")
    local bs = W.Text(aside, 11, "dim"); bs:SetPoint("TOPLEFT", bt, "BOTTOMLEFT", 0, -6); bs:SetPoint("RIGHT", -20, 0)
    bs:SetWordWrap(true); bs:SetJustifyV("TOP")
    local add = W.Input(aside, 170, "Name", nil)
    add:SetPoint("TOPLEFT", 20, -92)
    local addBtn = W.Button(aside, "Add", 80, 34, "ghost")
    addBtn:SetPoint("LEFT", add, "RIGHT", 8, 0)
    local function doAdd()
        local n = CC.Trim(add:GetValue())
        if n ~= "" then RN.BenchAdd(n); add.edit:SetText("") end
    end
    addBtn:SetScript("OnClick", doAdd)
    add.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); doAdd() end)
    local benchList = W.List(aside, 34, function(row)
        row.hov = W.Box(row, "raise", nil, 8); row.hov:Hide()
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(8, 8); row.dot:SetPoint("LEFT", 10, 0)
        row.name = W.Text(row, 13, "text", "bold"); row.name:SetPoint("LEFT", row.dot, "RIGHT", 10, 0)
        row.state = W.Text(row, 11, "mute", "body", "RIGHT"); row.state:SetPoint("RIGHT", -40, 0)
        row.x = W.CloseButton(row); row.x:SetSize(26, 26); row.x:SetPoint("RIGHT", -4, 0)
        row:SetScript("OnEnter", function(self) self.hov:Show() end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
    end, function(row, d)
        row.name:SetText(CC.Colored(d.name, CC.ClassOf(d.name)))
        row.dot:SetVertexColor(W.Color(d.inRaid and "lagoon" or (d.online and "mint" or "border")))
        row.state:SetText(d.inRaid and "in the raid" or (d.online and "online" or "offline"))
        row.x:SetShown(L.CanEdit())
        row.x:SetScript("OnClick", function() RN.BenchRemove(d.name) end)
    end, 2)
    benchList:SetPoint("TOPLEFT", 14, -140); benchList:SetPoint("BOTTOMRIGHT", -14, 70)
    local clear = W.Button(aside, "Clear bench", 120, 34, "quiet")
    clear:SetPoint("BOTTOMLEFT", 20, 20)
    clear:SetScript("OnClick", function() W.Confirm("Clear the bench", "Take everyone off the bench?", "Clear", function() RN.BenchClear() end) end)
    local benchNote = W.Text(aside, 10, "mute"); benchNote:SetPoint("LEFT", clear, "RIGHT", 10, 0); benchNote:SetPoint("RIGHT", -20, 0)
    benchNote:SetWordWrap(true)

    ------------------------------------------------------------------
    -- left: tonight, then attendance
    ------------------------------------------------------------------
    local facts = {}
    for i = 1, 4 do
        local b = CreateFrame("Frame", nil, page)
        b:SetHeight(72)
        W.Box(b, "shell", "line", 10)
        b.k = W.Text(b, 10, "dim", "bold"); b.k:SetPoint("TOPLEFT", 14, -14)
        b.v = W.Text(b, 15, "text", "bold"); b.v:SetPoint("TOPLEFT", b.k, "BOTTOMLEFT", 0, -6); b.v:SetPoint("RIGHT", -10, 0)
        b.n = W.Text(b, 10, "mute"); b.n:SetPoint("TOPLEFT", b.v, "BOTTOMLEFT", 0, -4); b.n:SetPoint("RIGHT", -10, 0)
        facts[i] = b
    end
    local capKills = W.Text(page, 10, "dim", "bold")
    local killCols = W.Columns(page, { { "Time", 70 }, { "Boss", nil }, { "Raid", 140, "RIGHT" }, { "Bench", 140, "RIGHT" } })
    local kills = W.List(page, 32, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "dim", "mono"), W.Text(row, 13, "text", "bold"), W.Text(row, 12, "text", "mono", "RIGHT"), W.Text(row, 12, "dim", "mono", "RIGHT") }
        row:SetScript("OnSizeChanged", function(self) killCols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, k)
        killCols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(date("%H:%M", k.t))
        row.cells[2]:SetText(k.name)
        local cur = k.cur and L.CurrencyLabel(k.cur) or ""
        row.cells[3]:SetText((k.amt or 0) > 0 and (W.Hex("mint") .. "+" .. k.amt .. " " .. cur .. "|r" .. W.Hex("mute") .. " × " .. k.raid .. "|r") or (k.raid .. " there"))
        row.cells[4]:SetText(k.bench > 0 and (((k.benchAmt or 0) > 0 and ("+" .. k.benchAmt .. " × ") or "") .. k.bench) or "—")
    end)
    local killsEmpty = W.Text(page, 12, "mute", "body", "CENTER")

    local capAtt = W.Text(page, 10, "dim", "bold")
    local attCols = W.Columns(page, { { "Player", nil }, { "Nights", 90, "RIGHT" }, { "Attendance", 120, "RIGHT" }, { "Last seen", 110, "RIGHT" } })
    local att = W.List(page, 32, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 13, "text", "bold"), W.Text(row, 12, "sub", "mono", "RIGHT"), W.Text(row, 13, "text", "mono", "RIGHT"), W.Text(row, 12, "dim", "body", "RIGHT") }
        row.bar = row:CreateTexture(nil, "ARTWORK"); row.bar:SetTexture("Interface\\Buttons\\WHITE8x8"); row.bar:SetHeight(4)
        row.barBack = row:CreateTexture(nil, "BORDER"); row.barBack:SetTexture("Interface\\Buttons\\WHITE8x8"); row.barBack:SetHeight(4)
        row.barBack:SetVertexColor(W.Color("line"))
        row:SetScript("OnSizeChanged", function(self) attCols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, a)
        attCols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(CC.Colored(a.name, a.class))
        row.cells[2]:SetText(a.there .. " / " .. a.total)
        row.cells[3]:SetText(a.pct .. "%")
        row.cells[3]:SetTextColor(W.Color(a.pct >= 90 and "mint" or (a.pct >= 70 and "text" or "coral")))
        row.cells[4]:SetText(a.seen and CC.Ago(a.seen) or "—")
        -- a small bar to the left of the percentage
        row.barBack:ClearAllPoints(); row.barBack:SetPoint("RIGHT", row.cells[3], "RIGHT", -50, 0); row.barBack:SetWidth(60)
        row.bar:ClearAllPoints(); row.bar:SetPoint("LEFT", row.barBack, "LEFT"); row.bar:SetWidth(math.max(1, 60 * a.pct / 100))
        row.bar:SetVertexColor(W.Color(a.pct >= 90 and "mint" or (a.pct >= 70 and "sunset" or "coral")))
    end)
    local attEmpty = W.Text(page, 12, "mute", "body", "CENTER")

    local function layout()
        local w = (page:GetWidth() or 1000) - 300 - 44
        local bw = (w - 36) / 4
        for i, b in ipairs(facts) do b:ClearAllPoints(); b:SetPoint("TOPLEFT", 22 + (i - 1) * (bw + 12), -86); b:SetWidth(bw) end
        capKills:ClearAllPoints(); capKills:SetPoint("TOPLEFT", 24, -178)
        killCols:ClearAllPoints(); killCols:SetPoint("TOPLEFT", 22, -194); killCols:SetPoint("TOPRIGHT", aside, "TOPLEFT", -26, -126)
        kills:ClearAllPoints(); kills:SetPoint("TOPLEFT", 22, -224); kills:SetPoint("TOPRIGHT", aside, "TOPLEFT", -22, -156); kills:SetHeight(160)
        killsEmpty:ClearAllPoints(); killsEmpty:SetPoint("CENTER", kills, "CENTER")
        capAtt:ClearAllPoints(); capAtt:SetPoint("TOPLEFT", 24, -402)
        attCols:ClearAllPoints(); attCols:SetPoint("TOPLEFT", 22, -418); attCols:SetPoint("TOPRIGHT", aside, "TOPLEFT", -26, -350)
        att:ClearAllPoints(); att:SetPoint("TOPLEFT", 22, -448); att:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", -22, 12)
        attEmpty:ClearAllPoints(); attEmpty:SetPoint("CENTER", att, "CENTER")
    end
    page:HookScript("OnSizeChanged", layout)

    function page.refresh()
        layout()
        local s = RN.Settings()
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        local officer = RN.PointsOfficer()
        head.sub:SetText((IsInRaid and IsInRaid() and (zone or "In a raid") or "Not in a raid") .. " · " .. date("%A %b %d"))
        local cur = RN.Currency()
        local _, bossAmt = RN.PointsFor("boss")
        local _, onAmt = RN.PointsFor("ontime")
        local t = RN.Tonight()
        local start = RN.StartToday()
        local onState
        if t.onTime then onState = "Paid at " .. date("%H:%M", t.onTime)
        elseif not s.autoOnTime then onState = "Off"
        elseif start and time() > start + 15 * 60 then onState = "Missed - use the button"
        else onState = "Waiting for " .. (s.startTime or "?") end
        local online, inRaid = 0, {}
        for _, n in ipairs(L.RaidNames()) do inRaid[n] = true end
        local bench = RN.Bench()
        for _, n in ipairs(bench) do if CC.GuildOnline(n) and not inRaid[n] then online = online + 1 end end
        local F = {
            { "POINTS WRITTEN BY", officer or "No officer in the raid", officer and (officer == CC.Me() and "you, automatically" or "automatically") or "needs an officer with Coconomics", officer and "lagoonText" or "coral" },
            { "BOSS AWARD", cur and (s.autoBoss and ("+" .. (bossAmt or 0) .. " " .. L.CurrencyLabel(cur)) or "Off") or "Attendance only", cur and ("bench gets " .. s.benchPct .. "%") or "loot council has no points", "sunset" },
            { "ON TIME · " .. (s.startTime or "?"), onState, cur and ("+" .. (onAmt or 0) .. " " .. L.CurrencyLabel(cur)) or "attendance only", t.onTime and "mint" or "text" },
            { "BENCH", online .. " online", #bench .. " on the list", "text" },
        }
        for i, f in ipairs(F) do
            facts[i].k:SetText(f[1]); facts[i].v:SetText(f[2]); facts[i].v:SetTextColor(W.Color(f[4])); facts[i].n:SetText(f[3])
        end

        capKills:SetText("BOSS KILLS TONIGHT · " .. #t.bosses)
        local rows = {}
        for i = #t.bosses, 1, -1 do rows[#rows + 1] = t.bosses[i] end
        kills:SetData(rows)
        killsEmpty:SetText(#rows == 0 and "No bosses yet tonight. Kills are picked up automatically." or "")

        -- attendance: mains with any recorded nights, plus the raid
        local st = L.State()
        local names = {}
        for n in pairs(st.att) do names[n] = true end
        for n in pairs(inRaid) do names[L.MainOf(n)] = true end
        local arows = {}
        local nights = 0
        for _, tt in pairs(st.nights) do if tt >= time() - 30 * 86400 then nights = nights + 1 end end
        for n in pairs(names) do
            local pct, there, total = L.Attendance(n, 30)
            if pct then arows[#arows + 1] = { name = n, class = CC.ClassOf(n), pct = pct, there = there, total = total, seen = L.LastSeen(n) } end
        end
        table.sort(arows, function(a, b) if a.pct ~= b.pct then return a.pct > b.pct end return a.name < b.name end)
        capAtt:SetText("ATTENDANCE · LAST 30 DAYS · " .. nights .. " RAID NIGHT" .. (nights == 1 and "" or "S"))
        att:SetData(arows)
        attEmpty:SetText(#arows == 0 and "Attendance starts with the first boss kill or on-time bonus." or "")

        -- the bench
        bs:SetText(("Online bench players get %d%% of boss and on-time points. Players can whisper \"%s\" to an officer to join."):format(s.benchPct, s.benchWord))
        local brows = {}
        for _, n in ipairs(bench) do brows[#brows + 1] = { name = n, online = CC.GuildOnline(n), inRaid = inRaid[n] } end
        benchList:SetData(brows)
        local can = L.CanEdit()
        add:SetShown(can); addBtn:SetShown(can); clear:SetShown(can)
        benchNote:SetText(can and "" or "Only officers can change the bench.")
        onTime:SetUsable(can and IsInRaid and IsInRaid() and true or false)
        boss:SetUsable(can and IsInRaid and IsInRaid() and true or false)
    end
    return page.refresh
end

CC.RegisterPage("raids", "Raids & EP", "raids", build)
CC:On("RAIDNIGHT", function() CC.Refresh("raids") end)
CC:On("BENCH", function() CC.Refresh("raids") end)
CC:On("LEDGER", function() CC.Refresh("raids") end)
