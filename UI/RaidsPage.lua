local _, CC = ...
local W = CC.W
local L = CC.Ledger
local RN = CC.RaidNight

-- Raid night: tonight as a run sheet (invites, ready check, on-time bonus, bosses, end of night)
-- that ticks itself off, one card per boss with what it paid and what dropped (or, for the
-- next boss, its reserved items and assignments), and the bench with who signed up but isn't here.
local selBoss

local function clock(t) return t and date("%H:%M", t) or "" end
local function nightStart() return time() - 12 * 3600 end

local function build(page)
    local U = {}   -- widgets (a table keeps refresh under Lua's upvalue limit)
    local head = CC.PageHeader(page, "Raid night", "")
    U.head = head
    local onTime = head:AddRight(W.Button(page, "On-time bonus", 130, 36, "ghost"))
    onTime:SetScript("OnClick", function()
        W.Confirm("On-time bonus", "Give the on-time bonus to everyone in the raid now (and the bench share)?", "Give bonus", function() RN.OnTime(true) end)
    end)
    local assign = head:AddRight(W.Button(page, "Assignments", 120, 36, "ghost"))
    W.Tip(assign, "Boss assignments", "Tank and healer jobs per boss, posted to the raid.")
    assign:SetScript("OnClick", function() CC.OpenAssign(selBoss) end)
    local check = head:AddRight(W.Button(page, "Raid check", 110, 36, "ghost", "check"))
    W.Tip(check, "Raid check", "Flasks, elixirs and food, gear, and who has Zugnomics.")
    check:SetScript("OnClick", function() CC.OpenCheck("buffs") end)
    local boss = head:AddRight(W.Button(page, "Boss kill…", 104, 36, "ghost"))
    boss:SetScript("OnClick", function()
        W.Prompt("Boss kill", "The boss's name. Everyone in the raid gets the boss award and attendance, the bench gets its share.",
            selBoss or "", "Save kill", function(name) if name ~= "" then RN.BossKill(name, true) end end)
    end)
    U.onTime, U.boss = onTime, boss

    ------------------------------------------------------------------
    -- left: the run sheet
    ------------------------------------------------------------------
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 0, -68); left:SetPoint("BOTTOMLEFT", 0, 0); left:SetWidth(280)
    W.Fill(left, "deep", 0.6)
    local ll = W.Line(left, "line", true); ll:SetPoint("TOPRIGHT"); ll:SetPoint("BOTTOMRIGHT")
    local lt = W.Text(left, 10, "dim", "bold"); lt:SetPoint("TOPLEFT", 20, -20); lt:SetText("TONIGHT, STEP BY STEP")
    U.steps = {}
    for k = 1, 5 do
        local s = CreateFrame("Button", nil, left)
        s:SetHeight(74)
        s:SetPoint("TOPLEFT", 14, -40 - (k - 1) * 82); s:SetPoint("RIGHT", -14, 0)
        s.box = W.Box(s, "shell", "line", 10)
        s.dot = CreateFrame("Frame", nil, s); s.dot:SetSize(24, 24); s.dot:SetPoint("TOPLEFT", 10, -10)
        s.dot.box = W.Box(s.dot, "shell", "border", 12)
        s.dot.t = W.Text(s.dot, 11, "sub", "mono", "CENTER"); s.dot.t:SetPoint("CENTER")
        s.dot.check = W.Icon(s.dot, "tick", 13, "mint"); s.dot.check:SetPoint("CENTER")
        s.t = W.Text(s, 13, "text", "bold"); s.t:SetPoint("TOPLEFT", s.dot, "TOPRIGHT", 10, -1); s.t:SetPoint("RIGHT", -10, 0); s.t:SetWordWrap(false)
        s.s = W.Text(s, 11, "dim"); s.s:SetPoint("TOPLEFT", s.t, "BOTTOMLEFT", 0, -4); s.s:SetPoint("RIGHT", -10, 0); s.s:SetWordWrap(false)
        s.b = W.Button(s, "", 120, 24, "quiet"); s.b:SetPoint("BOTTOMLEFT", 44, 8)
        s.b.label:SetFont(W.Font("bold"), 11, ""); s.b.fontSize = 11
        s.b:SetScript("OnClick", function(self) if self.fn then self.fn() end end)
        s:SetScript("OnClick", function(self) if self.b:IsShown() and self.b.fn and self.b:IsEnabled() then self.b.fn() end end)
        U.steps[k] = s
    end
    U.stepHint = W.Text(left, 10, "mute"); U.stepHint:SetPoint("TOPLEFT", 20, -40 - 5 * 82 - 2); U.stepHint:SetPoint("RIGHT", -20, 0)
    U.stepHint:SetWordWrap(true); U.stepHint:SetText("Steps tick off by themselves when Zugnomics sees them happen.")

    ------------------------------------------------------------------
    -- right: bench, and who signed up but isn't here
    ------------------------------------------------------------------
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -68); aside:SetPoint("BOTTOMRIGHT", 0, 0); aside:SetWidth(250)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    U.benchCap = W.Text(aside, 10, "dim", "bold"); U.benchCap:SetPoint("TOPLEFT", 18, -20)
    U.benchHelp = W.Text(aside, 10, "mute"); U.benchHelp:SetPoint("TOPLEFT", U.benchCap, "BOTTOMLEFT", 0, -4); U.benchHelp:SetPoint("RIGHT", -16, 0)
    U.benchHelp:SetWordWrap(true)
    local function nameRow(row)
        row.hov = W.Box(row, "raise", nil, 7); row.hov:Hide()
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(7, 7); row.dot:SetPoint("LEFT", 8, 0)
        row.name = W.Text(row, 12, "text", "bold"); row.name:SetPoint("LEFT", row.dot, "RIGHT", 8, 0); row.name:SetPoint("RIGHT", -70, 0); row.name:SetWordWrap(false)
        row.state = W.Text(row, 10, "mute", "body", "RIGHT"); row.state:SetPoint("RIGHT", -30, 0)
        row.x = W.CloseButton(row); row.x:SetSize(22, 22); row.x:SetPoint("RIGHT", -2, 0)
        row:SetScript("OnEnter", function(self) self.hov:Show() end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
    end
    U.bench = W.List(aside, 28, nameRow, function(row, d)
        row.name:SetText(CC.Colored(d.name, CC.ClassOf(d.name)))
        row.dot:SetVertexColor(W.Color(d.inRaid and "lagoon" or (d.online and "mint" or "border")))
        row.state:SetText(d.inRaid and "in raid" or (d.online and "online" or "offline"))
        row.x:SetShown(L.CanEdit())
        row.x:SetScript("OnClick", function() RN.BenchRemove(d.name) end)
    end, 2)
    U.bench:SetPoint("TOPLEFT", 10, -62); U.bench:SetPoint("RIGHT", -10, 0); U.bench:SetHeight(150)
    U.add = W.Input(aside, 140, "Name", nil)
    U.add:SetPoint("TOPLEFT", 18, -220)
    U.addBtn = W.Button(aside, "Bench", 70, 34, "ghost"); U.addBtn:SetPoint("LEFT", U.add, "RIGHT", 6, 0)
    local function doAdd()
        local n = CC.Trim(U.add:GetValue())
        if n ~= "" then RN.BenchAdd(n); U.add.edit:SetText("") end
    end
    U.addBtn:SetScript("OnClick", doAdd)
    U.add.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); doAdd() end)
    U.clear = W.Button(aside, "Clear bench", 100, 26, "quiet"); U.clear:SetPoint("TOPLEFT", 18, -262)
    U.clear.label:SetFont(W.Font("bold"), 11, ""); U.clear.fontSize = 11
    U.clear:SetScript("OnClick", function() W.Confirm("Clear the bench", "Take everyone off the bench?", "Clear", function() RN.BenchClear() end) end)

    U.missCap = W.Text(aside, 10, "dim", "bold"); U.missCap:SetPoint("TOPLEFT", 18, -304)
    U.missHelp = W.Text(aside, 10, "mute"); U.missHelp:SetPoint("TOPLEFT", U.missCap, "BOTTOMLEFT", 0, -4); U.missHelp:SetPoint("RIGHT", -16, 0)
    U.missHelp:SetWordWrap(true)
    U.miss = W.List(aside, 28, nameRow, function(row, d)
        row.name:SetText(CC.Colored(d.name, d.class or CC.ClassOf(d.name)) .. (d.sb and (W.Hex("mute") .. "  standby|r") or ""))
        row.dot:SetVertexColor(W.Color(d.online and "mint" or "border"))
        row.state:SetText(d.online and "online" or "offline")
        row.x:Hide()
    end, 2)
    U.miss:SetPoint("TOPLEFT", 10, -346); U.miss:SetPoint("BOTTOMRIGHT", -10, 14)

    ------------------------------------------------------------------
    -- middle: the bosses
    ------------------------------------------------------------------
    local mid = CreateFrame("Frame", nil, page)
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0); mid:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", 0, 0)
    U.mid = mid
    U.title = W.Text(mid, 10, "dim", "bold"); U.title:SetPoint("TOPLEFT", 20, -20)
    U.cards = {}
    local function card(k)
        local c = U.cards[k]
        if c then return c end
        c = CreateFrame("Button", nil, mid)
        c:SetHeight(64)
        c.box = W.Box(c, "shell", "line", 10)
        c.n = W.Text(c, 13, "text", "bold"); c.n:SetPoint("TOPLEFT", 12, -12); c.n:SetPoint("RIGHT", -12, 0); c.n:SetWordWrap(false)
        c.s = W.Text(c, 11, "dim"); c.s:SetPoint("TOPLEFT", c.n, "BOTTOMLEFT", 0, -4); c.s:SetPoint("RIGHT", -12, 0); c.s:SetWordWrap(false)
        c.s2 = W.Text(c, 10, "mute"); c.s2:SetPoint("TOPLEFT", c.s, "BOTTOMLEFT", 0, -3); c.s2:SetPoint("RIGHT", -12, 0); c.s2:SetWordWrap(false)
        c:SetScript("OnClick", function(self) selBoss = self.boss; page.refresh() end)
        U.cards[k] = c
        return c
    end
    U.detailCap = W.Text(mid, 10, "dim", "bold")
    U.detailBtns = {}
    for k, def in ipairs({ { "Edit assignments", function() CC.OpenAssign(selBoss) end }, { "Post assignments", function() if selBoss then CC.Assign.Post(selBoss) end end } }) do
        local b = W.Button(mid, def[1], 130, 26, "quiet")
        b.label:SetFont(W.Font("bold"), 11, ""); b.fontSize = 11
        b:SetScript("OnClick", def[2])
        U.detailBtns[k] = b
    end
    U.detail = W.List(mid, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.a = W.Text(row, 12, "text", "bold"); row.a:SetPoint("LEFT", 6, 0); row.a:SetWidth(220); row.a:SetWordWrap(false)
        row.b = W.Text(row, 11, "sub", "body", "RIGHT"); row.b:SetPoint("RIGHT", -6, 0); row.b:SetPoint("LEFT", row.a, "RIGHT", 8, 0); row.b:SetWordWrap(false)
        row.getLink = function(self) return self.data and self.data.link end
        W.LinkHover(row, function(self) return self.data and self.data.link end)
    end, function(row, d)
        row.a:SetText(d.a); row.b:SetText(d.b or "")
        row.a:SetWidth(d.wide and 360 or 220)
    end)
    U.empty = W.Text(mid, 12, "mute", "body", "CENTER")
    U.empty:SetPoint("TOPLEFT", 30, -80); U.empty:SetPoint("RIGHT", -30, 0); U.empty:SetWordWrap(true)

    ------------------------------------------------------------------
    local function step(k, num, done, title, sub, btnLabel, fn, usable)
        local s = U.steps[k]
        s.t:SetText(title); s.s:SetText(sub or "")
        s.box:SetFill(done and "lagoonDeep" or "shell", 1)
        s.box:SetBorder(done and "lagoon" or (s.now and "sunset" or "line"), 1)
        s.dot.check:SetShown(done); s.dot.t:SetText(done and "" or tostring(num))
        s.t:SetTextColor(W.Color(done and "lagoonText" or "text"))
        if btnLabel and fn then s.b:SetLabel(btnLabel); s.b.fn = fn; s.b:SetUsable(usable ~= false); s.b:Show() else s.b.fn = nil; s.b:Hide() end
    end

    function page.refresh()
        local can = L.CanEdit()
        local lead = CC.CanLead() or can
        local inRaid = IsInRaid and IsInRaid() or false
        local t = RN.Tonight()
        local e, x = RN.TonightRaid()
        local SU, SR, PL = CC.SignUps, CC.Reserve, CC.Plans
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        local here = {}
        for _, n in ipairs(L.RaidNames()) do here[n] = true end
        local nHere = 0
        for _ in pairs(here) do nHere = nHere + 1 end
        local title = (e and e.title) or (x and x.name) or (inRaid and zone) or "No raid tonight"
        head.sub:SetText(title .. " · " .. date("%a %d %b") .. (e and (" · " .. CC.Clock(e.t)) or "") .. (inRaid and (" · " .. nHere .. " in the raid") or " · not in a raid"))

        -- who's on the list tonight, who's here
        local lu = e and SU.Lineup(e)
        local missing = {}
        if lu then
            for _, list in ipairs({ lu.inn, lu.sb }) do
                for _, c in ipairs(list) do
                    if not here[c.name] then missing[#missing + 1] = { name = c.name, class = c.a.c, online = CC.GuildOnline(c.name) ~= false, sb = list == lu.sb } end
                end
            end
        end

        -- the run sheet
        local dead = {}
        for _, b in ipairs(t.bosses or {}) do dead[(b.name or ""):lower()] = b end
        local bosses = x and x.bosses or {}
        local nDead, nextBoss = 0, nil
        for _, b in ipairs(bosses) do if dead[b.name:lower()] then nDead = nDead + 1 elseif not nextBoss then nextBoss = b end end
        if #bosses == 0 then nDead = #(t.bosses or {}) end
        local cur = RN.Currency()
        local _, onAmt = RN.PointsFor("ontime")
        local nowStep
        local s1 = t.inv ~= nil
        local s2 = t.rc ~= nil
        local s3 = t.onTime ~= nil
        local s4 = #bosses > 0 and nDead >= #bosses
        local s5 = t.ended ~= nil
        for k, d in ipairs({ s1, s2, s3, s4, s5 }) do if not d and not nowStep then nowStep = k end end
        for k, s in ipairs(U.steps) do s.now = k == nowStep end
        step(1, 1, s1, "Invite sign-ups",
            s1 and (("%d invited%s · %s"):format(t.inv.n or 0, (t.inv.off or 0) > 0 and (" · " .. t.inv.off .. " offline") or "", clock(t.inv.t)))
                or (lu and (("%d in, %d on standby · %d not here"):format(#lu.inn, #lu.sb, #missing)) or "No raid posted in Sign-ups for tonight"),
            e and "Invite all" or "Open Sign-ups", function() if e then CC.Invite.SignUps(e.id) else CC.Open("signups") end end, (not e) or lead)
        step(2, 2, s2, "Ready check",
            s2 and (("%s · %s"):format((t.rc.flask + t.rc.food) == 0 and "everyone ready" or (t.rc.flask .. " no flask, " .. t.rc.food .. " no food"), clock(t.rc.t)))
                or "Checks flasks, elixirs and food",
            "Ready check", function() if DoReadyCheck then pcall(DoReadyCheck) end end, inRaid and lead)
        step(3, 3, s3, "On-time bonus",
            s3 and (("%s · %s"):format(cur and ("+" .. (onAmt or 0) .. " " .. L.CurrencyLabel(cur)) or "attendance saved", clock(t.onTime)))
                or ("At " .. (RN.Settings().startTime or "?") .. (RN.Settings().autoOnTime and ", by itself" or ", by hand")),
            "Give it now", function() W.Confirm("On-time bonus", "Give the on-time bonus to everyone in the raid now (and the bench share)?", "Give bonus", function() RN.OnTime(true) end) end,
            inRaid and can and not s3)
        step(4, 4, s4, "Bosses",
            #bosses > 0 and (("%d of %d down%s"):format(nDead, #bosses, nextBoss and (" · next " .. nextBoss.name) or "")) or (nDead .. " killed tonight"),
            "Boss kill…", function() U.boss:Click() end, inRaid and can)
        step(5, 5, s5, "End the night", s5 and ("Report saved · " .. clock(t.ended)) or "Opens the report card",
            "Report card", function() CC.ShowReportCard(12) end)

        -- the boss cards, two to a row
        local w = (mid:GetWidth() or 540) - 40
        local cw = (w - 10) / 2
        if not selBoss or (x and not x.byBoss[selBoss]) then selBoss = (nextBoss and nextBoss.name) or (bosses[1] and bosses[1].name) end
        U.title:SetText(x and ("BOSSES · " .. x.name:upper()) or "BOSSES")
        local y = 40
        for k, b in ipairs(bosses) do
            local c = card(k)
            local r, col = math.floor((k - 1) / 2), (k - 1) % 2
            c:ClearAllPoints(); c:SetPoint("TOPLEFT", 20 + col * (cw + 10), -(40 + r * 72)); c:SetWidth(cw)
            c.boss = b.name
            local kill = dead[b.name:lower()]
            local nres = 0
            for _, i in ipairs(b.items) do if #SR.For(i) > 0 then nres = nres + 1 end end
            if e then for _, ids in pairs(SU.Reserves(e)) do for _, i in ipairs(ids) do for _, bi in ipairs(b.items) do if bi == i then nres = nres + 1 end end end end end
            local hasAsg = CC.Assign.Get(b.name) ~= ""
            c.n:SetText(b.name)
            if kill then
                c.s:SetText(W.Hex("mint") .. "Killed " .. clock(kill.t) .. "|r" .. ((kill.amt or 0) > 0 and (" · +" .. kill.amt .. " " .. L.CurrencyLabel(kill.cur) .. " × " .. (kill.raid or 0)) or ""))
                local won = 0
                for _, h in ipairs(CC.History()) do if h.t >= nightStart() and h.b == b.name then won = won + 1 end end
                c.s2:SetText(won > 0 and (won .. " item" .. (won == 1 and "" or "s") .. " handed out") or "No loot handed out yet")
            else
                local isNext = b == nextBoss
                c.s:SetText((isNext and (W.Hex("sunset") .. "Next|r") or "Later") .. (nres > 0 and (" · " .. nres .. " reserved") or ""))
                c.s2:SetText(hasAsg and ((t.asg and t.asg[b.name]) and ("Assignments posted " .. clock(t.asg[b.name])) or "Assignments ready") or "No assignments yet")
            end
            local on = b.name == selBoss
            c.box:SetFill(kill and "lagoonDeep" or "shell", 1)
            c.box:SetBorder(on and "text" or (kill and "lagoon" or (b == nextBoss and "sunset" or "line")), 1)
            c:Show()
            y = 40 + (r + 1) * 72
        end
        for k = #bosses + 1, #U.cards do U.cards[k]:Hide() end

        -- what the picked boss has: its loot once it's dead, else reserves and assignments
        local rows = {}
        local b = x and x.byBoss[selBoss]
        local kill = b and dead[b.name:lower()]
        U.detailCap:ClearAllPoints(); U.detailCap:SetPoint("TOPLEFT", 20, -(y + 8))
        for _, bt in ipairs(U.detailBtns) do bt:Hide() end
        if b and kill then
            U.detailCap:SetText(b.name:upper() .. " · LOOT")
            for _, h in ipairs(CC.History()) do
                if h.t >= nightStart() and h.b == b.name then
                    local how = h.rl or h.r or ""
                    if h.ro then how = how .. " · " .. h.ro .. (h.bo and (" +" .. h.bo) or "") end
                    if h.p and h.p > 0 then how = how .. " · " .. h.p .. " " .. (h.cu == "gp" and "GP" or "DKP") end
                    rows[#rows + 1] = { a = W.Hex("epic") .. (CC.ItemName(h.l) or "?") .. "|r", b = (h.w == CC.DISENCHANT and "Disenchanted" or CC.Colored(h.w, h.c)) .. W.Hex("mute") .. "  " .. how .. "|r", link = h.l }
                end
            end
            if #rows == 0 then rows[1] = { a = W.Hex("mute") .. "Nothing handed out yet.|r", wide = true } end
        elseif b then
            U.detailCap:SetText(b.name:upper() .. " · RESERVED AND ASSIGNMENTS")
            local res = {}
            for _, i in ipairs(b.items) do
                local names = {}
                for _, n in ipairs(SR.For(i)) do names[#names + 1] = n end
                if e then for n, ids in pairs(SU.Reserves(e)) do for _, ri in ipairs(ids) do if ri == i then names[#names + 1] = n end end end end
                if #names > 0 then
                    local seen, out = {}, {}
                    for _, n in ipairs(names) do
                        if not seen[n] then
                            seen[n] = true
                            local bonus = CC.SRPlus and CC.SRPlus.Bonus(n, i) or 0
                            out[#out + 1] = CC.Colored(n, CC.ClassOf(n)) .. (bonus > 0 and (W.Hex("mint") .. " +" .. bonus .. "|r") or "")
                        end
                    end
                    res[#res + 1] = { a = PL.Label(i), b = table.concat(out, ", "), link = PL.Link(i) }
                end
            end
            for _, r in ipairs(res) do rows[#rows + 1] = r end
            if #res == 0 then rows[#rows + 1] = { a = W.Hex("mute") .. "Nothing reserved on this boss.|r", wide = true } end
            for _, line in ipairs(CC.Assign.Parse(CC.Assign.Get(b.name))) do
                rows[#rows + 1] = { a = W.Hex("lagoonText") .. (line.job or line.line) .. "|r", b = line.job and table.concat(line.names, ", ") or "" }
            end
            if lead then
                U.detailBtns[1]:ClearAllPoints(); U.detailBtns[1]:SetPoint("TOPRIGHT", -20, -(y + 2)); U.detailBtns[1]:Show()
                if CC.Assign.Get(b.name) ~= "" then U.detailBtns[2]:ClearAllPoints(); U.detailBtns[2]:SetPoint("RIGHT", U.detailBtns[1], "LEFT", -6, 0); U.detailBtns[2]:Show() end
            end
        else
            U.detailCap:SetText("")
        end
        U.detail:ClearAllPoints(); U.detail:SetPoint("TOPLEFT", 20, -(y + 30)); U.detail:SetPoint("BOTTOMRIGHT", -20, 14)
        U.detail:SetData(rows)
        U.empty:SetText(#bosses == 0 and ("No raid to show yet. Post tonight's raid in Sign-ups, or zone into the raid: its bosses show here with what they drop." ..
            (#(t.bosses or {}) > 0 and ("\n\nKilled tonight: " .. (function() local n = {} for _, k in ipairs(t.bosses) do n[#n + 1] = k.name .. " " .. clock(k.t) end return table.concat(n, ", ") end)()) or "")) or "")

        -- the bench
        local bench = RN.Bench()
        local brows = {}
        for _, n in ipairs(bench) do brows[#brows + 1] = { name = n, online = CC.GuildOnline(n), inRaid = here[n] } end
        U.bench:SetData(brows)
        local s = RN.Settings()
        U.benchCap:SetText("BENCH · " .. #bench)
        U.benchHelp:SetText(cur and (("Online bench gets %d%% of boss and on-time points. Whisper \"%s\" to an officer to join."):format(s.benchPct, s.benchWord))
            or (("Whisper \"%s\" to an officer to join."):format(s.benchWord)))
        U.add:SetShown(can); U.addBtn:SetShown(can); U.clear:SetShown(can)
        U.missCap:SetText("SIGNED UP, NOT HERE · " .. #missing)
        U.missHelp:SetText(e and (lead and "Click someone to invite them." or "From tonight's sign-ups.") or "No raid posted in Sign-ups for tonight.")
        U.miss:SetData(missing)
        for _, row in ipairs(U.miss.rows) do
            row:SetScript("OnClick", function(self)
                if self.data and lead then
                    if C_PartyInfo and C_PartyInfo.InviteUnit then pcall(C_PartyInfo.InviteUnit, self.data.name) elseif InviteUnit then pcall(InviteUnit, self.data.name) end
                    CC.Print("Invited " .. self.data.name .. ".")
                end
            end)
        end
        U.onTime:SetUsable(can and inRaid)
        U.boss:SetUsable(can and inRaid)
    end
    page:HookScript("OnSizeChanged", function() if page:IsVisible() then page.refresh() end end)
    return page.refresh
end

CC.RegisterPage("raids", "Raid night", "raids", build)
CC:On("RAIDNIGHT", function() CC.Refresh("raids") end)
CC:On("BENCH", function() CC.Refresh("raids") end)
CC:On("LEDGER", function() CC.Refresh("raids") end)
CC:On("SIGNUPS", function() CC.Refresh("raids") end)
CC:On("ASSIGN", function() CC.Refresh("raids") end)
CC:On("HISTORY", function() CC.Refresh("raids") end)
CC:On("RESERVE", function() CC.Refresh("raids") end)
