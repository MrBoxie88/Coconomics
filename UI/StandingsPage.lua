local _, CC = ...
local W = CC.W
local L = CC.Ledger

-- Standings: everyone's points, worked out from the ledger.
local CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "MAGE", "WARLOCK", "HUNTER", "DRUID", "PALADIN", "SHAMAN" }
local CLASS_LABEL = { WARRIOR = "Warrior", ROGUE = "Rogue", PRIEST = "Priest", MAGE = "Mage", WARLOCK = "Warlock",
    HUNTER = "Hunter", DRUID = "Druid", PALADIN = "Paladin", SHAMAN = "Shaman" }

local function fmt(n)
    n = tonumber(n) or 0
    local whole = math.floor(math.abs(n) + 0.5)
    local s = tostring(whole):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (n < 0 and "-" or "") .. s
end
CC.FmtPoints = fmt

local function build(page)
    local mode = (CC.DB().system == "epgp") and "epgp" or "dkp"
    local cls, filter, selected = nil, "", nil
    local head = CC.PageHeader(page, "Standings", "Worked out from the ledger")
    local decay = head:AddRight(W.Button(page, "Run decay", 108, 36, "sunset"))
    local exp = head:AddRight(W.Button(page, "Export", 84, 36, "ghost"))
    local disc = head:AddRight(W.Button(page, "Discord", 92, 36, "ghost"))
    W.Tip(disc, "Copy for Discord", "A ready-made standings table to paste into your Discord.")
    disc:SetScript("OnClick", function() CC.Discord.ShowStandings(mode) end)
    head:AddRight(W.Input(page, 190, "Search players", nil, function(t) filter = CC.Trim(t):lower(); page.refresh() end))
    local seg = W.Segmented(head, { { "dkp", "DKP" }, { "epgp", "EP/GP" } }, function(k) mode = k; page.refresh() end)
    seg:SetPoint("LEFT", head.title, "RIGHT", 18, 0)
    head.title:SetPoint("TOPLEFT", 24, -15)

    -- right: the selected player
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -68); aside:SetPoint("BOTTOMRIGHT", 0, 0)
    aside:SetWidth(300)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local A = {}
    A.name = W.Text(aside, 21, "text", "head"); A.name:SetPoint("TOPLEFT", 20, -20); A.name:SetPoint("RIGHT", -20, 0)
    A.meta = W.Text(aside, 11, "dim"); A.meta:SetPoint("TOPLEFT", A.name, "BOTTOMLEFT", 0, -6); A.meta:SetPoint("RIGHT", -20, 0)
    A.meta:SetWordWrap(true); A.meta:SetJustifyV("TOP")
    local box = CreateFrame("Frame", nil, aside)
    box:SetPoint("TOPLEFT", 20, -84); box:SetPoint("TOPRIGHT", -20, -84); box:SetHeight(140)
    W.Box(box, "shell", "line", 10)
    A.bigK = W.Text(box, 10, "dim", "bold"); A.bigK:SetPoint("TOPLEFT", 14, -16)
    A.bigV = W.Text(box, 22, "sunset", "mono", "RIGHT"); A.bigV:SetPoint("TOPRIGHT", -14, -10)
    A.bars = {}
    for i = 1, 12 do
        local t = box:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8x8")
        A.bars[i] = t
    end
    A.cap = W.Text(box, 10, "mute"); A.cap:SetPoint("BOTTOMLEFT", 14, 12); A.cap:SetText("Net change, last 12 weeks")
    local rc = W.Text(aside, 10, "dim", "bold"); rc:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -20); rc:SetText("RECENT")
    A.recent = {}
    for i = 1, 6 do
        local r = CreateFrame("Frame", nil, aside)
        r:SetHeight(36)
        r:SetPoint("TOPLEFT", rc, "BOTTOMLEFT", 0, -10 - (i - 1) * 40); r:SetPoint("RIGHT", -20, 0)
        r.dot = r:CreateTexture(nil, "ARTWORK"); r.dot:SetTexture(W.MEDIA .. "circle"); r.dot:SetSize(8, 8); r.dot:SetPoint("TOPLEFT", 0, -5)
        r.what = W.Text(r, 12, "text"); r.what:SetPoint("TOPLEFT", 16, 0); r.what:SetPoint("RIGHT", -70, 0)
        r.when = W.Text(r, 10, "mute"); r.when:SetPoint("TOPLEFT", r.what, "BOTTOMLEFT", 0, -3)
        r.amt = W.Text(r, 13, "text", "mono", "RIGHT"); r.amt:SetPoint("TOPRIGHT", 0, 0)
        A.recent[i] = r
        W.LinkHover(r, function(self) return self.link end)
    end
    A.adjust = W.Button(aside, "Adjust points…", 120, 38, "ghost")
    A.adjust:SetPoint("BOTTOMLEFT", 20, 18); A.adjust:SetPoint("BOTTOMRIGHT", aside, "BOTTOM", -4, 18)
    A.main = W.Button(aside, "Set main…", 120, 38, "ghost")
    A.main:SetPoint("BOTTOMRIGHT", -20, 18); A.main:SetPoint("BOTTOMLEFT", aside, "BOTTOM", 4, 18)
    A.empty = W.Text(aside, 12, "dim", "body", "CENTER"); A.empty:SetPoint("CENTER")
    A.empty:SetWidth(240); A.empty:SetWordWrap(true)

    -- left: stats, class chips, table
    local stats = {}
    for i = 1, 4 do
        local b = CreateFrame("Frame", nil, page)
        b:SetHeight(76)
        W.Box(b, "shell", "line", 10)
        b.k = W.Text(b, 10, "dim", "bold"); b.k:SetPoint("TOPLEFT", 14, -14)
        b.v = W.Text(b, 19, "text", "mono"); b.v:SetPoint("TOPLEFT", b.k, "BOTTOMLEFT", 0, -6)
        b.n = W.Text(b, 10, "mute"); b.n:SetPoint("TOPLEFT", b.v, "BOTTOMLEFT", 0, -4)
        stats[i] = b
    end
    local chips = {}
    local function chip(key, label)
        local c = W.Button(page, label, 60, 28, "quiet")
        c.fontSize = 11
        c:SetWidth(math.ceil(c.label:GetStringWidth() or 40) + 24)
        c:SetScript("OnClick", function() cls = key; page.refresh() end)
        if key then
            local r, g, b = CC.ClassColor(key)
            c.classColor = { r, g, b }
            c.textRGB = c.classColor
        end
        chips[#chips + 1] = c
        return c
    end
    chip(nil, "All")
    for _, k in ipairs(CLASSES) do chip(k, CLASS_LABEL[k]) end

    local colsD = W.Columns(page, { { "#", 30 }, { "Player", nil }, { "Balance", 86, "RIGHT" }, { "Earned 30d", 90, "RIGHT" }, { "Spent 30d", 84, "RIGHT" }, { "Attend", 64, "RIGHT" }, { "Items 30d", 76, "RIGHT" } })
    local colsE = W.Columns(page, { { "#", 30 }, { "Player", nil }, { "EP", 80, "RIGHT" }, { "GP", 80, "RIGHT" }, { "Priority", 80, "RIGHT" }, { "Attend", 64, "RIGHT" }, { "Status", 110, "RIGHT" } })
    local function cur() return mode == "epgp" and colsE or colsD end

    local list = W.List(page, 36, function(row)
        row.sel = W.Box(row, "selRow", nil, 8); row.sel:Hide()
        row.hov = W.Box(row, "raise", nil, 8); row.hov:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = {}
        row.cells[1] = W.Text(row, 12, "mute", "mono")
        row.cells[2] = W.Text(row, 13, "text", "bold")
        for i = 3, 6 do row.cells[i] = W.Text(row, 13, "text", "mono", "RIGHT") end
        row.cells[7] = W.Text(row, 13, "text", "mono", "RIGHT")
        row.pill = W.Pill(row, 10)
        row:SetScript("OnClick", function(self) selected = self.data and self.data.name; page.refresh() end)
        row:SetScript("OnEnter", function(self) if not (self.data and self.data.name == selected) then self.hov:Show() end end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
        row:SetScript("OnSizeChanged", function(self) cur():Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, d)
        cur():Layout(row, function(i) return row.cells[i] end)
        if d.name == selected then row.sel:Show() else row.sel:Hide() end
        local c = row.cells
        c[1]:SetText(tostring(d.rank))
        c[2]:SetText(CC.Colored(d.name, d.class) .. (d.alts and (" " .. W.Hex("mute") .. "+" .. d.alts .. "|r") or ""))
        c[6]:SetText(d.att and (d.att .. "%") or (W.Hex("mute") .. "—|r"))
        row.pill:Hide()
        if mode == "dkp" then
            c[3]:SetText(W.Hex("sunset") .. fmt(d.dkp) .. "|r")
            c[4]:SetText(d.earn > 0 and (W.Hex("mint") .. "+" .. fmt(d.earn) .. "|r") or (W.Hex("mute") .. "0|r"))
            c[5]:SetText(d.spent > 0 and (W.Hex("coral") .. "-" .. fmt(d.spent) .. "|r") or (W.Hex("mute") .. "0|r"))
            c[7]:SetText(tostring(d.items))
        else
            c[3]:SetText(fmt(d.ep))
            c[4]:SetText(W.Hex("dim") .. fmt(d.gp) .. "|r")
            c[5]:SetText(W.Hex("lagoonText") .. ("%.2f"):format(d.pr) .. "|r")
            c[7]:SetText("")
            local min = L.Settings().minEP or 0
            row.pill:ClearAllPoints(); row.pill:SetPoint("RIGHT", c[7], "RIGHT", 0, 0)
            if min > 0 and d.ep < min then row.pill:Set("Below min EP", W.Color("coral")) else row.pill:Set("Main", W.Color("sub")) end
            row.pill:Show()
        end
    end)
    local empty = W.Text(page, 13, "dim", "body", "CENTER")
    empty:SetWidth(420); empty:SetWordWrap(true)

    local function layout()
        local w = (page:GetWidth() or 1000) - 300 - 44
        local bw = (w - 36) / 4
        for i, b in ipairs(stats) do
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", 22 + (i - 1) * (bw + 12), -86); b:SetWidth(bw)
        end
        local x, y = 22, -176
        for _, c in ipairs(chips) do
            if x + c:GetWidth() > w + 22 then x, y = 22, y - 34 end
            c:ClearAllPoints(); c:SetPoint("TOPLEFT", x, y)
            x = x + c:GetWidth() + 6
        end
        local top = y - 44
        for _, cl in ipairs({ colsD, colsE }) do
            cl:ClearAllPoints(); cl:SetPoint("TOPLEFT", 22, top); cl:SetPoint("TOPRIGHT", aside, "TOPLEFT", -26, 0)
        end
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", 22, top - 32); list:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", -22, 12)
        empty:ClearAllPoints(); empty:SetPoint("CENTER", list, "CENTER")
    end
    page:HookScript("OnSizeChanged", layout)

    -- everyone worth listing: anyone with points, plus the group right now
    local function rows()
        local st = L.State()
        local names = {}
        for n in pairs(st.names) do if not st.mains[n] then names[n] = true end end
        for _, n in ipairs(L.RaidNames()) do names[L.MainOf(n)] = true end
        local counts = CC.LootCounts(30)
        local out = {}
        for n in pairs(names) do
            local class = CC.ClassOf(n)
            if not class then local h = counts[n]; class = h and h.class end
            local ok = (not cls or class == cls) and (filter == "" or n:lower():find(filter, 1, true))
            if ok then
                local alts = st.alts[n]
                out[#out + 1] = { name = n, class = class, dkp = st.dkp[n] or 0, ep = st.ep[n] or 0,
                    gp = (st.gp[n] or 0) + (L.Settings().baseGP or 0), earn = (st.earned.dkp[n] or 0), spent = (st.spent.dkp[n] or 0),
                    items = counts[n] and counts[n].items or 0, att = CC.Attendance(n), alts = alts and #alts or nil }
            end
        end
        for _, r in ipairs(out) do r.pr = r.gp > 0 and r.ep / r.gp or 0 end
        table.sort(out, function(a, b)
            local x, y
            if mode == "dkp" then x, y = a.dkp, b.dkp else x, y = a.pr, b.pr end
            if x ~= y then return x > y end
            return a.name < b.name
        end)
        for i, r in ipairs(out) do r.rank = i end
        return out
    end

    local function paintAside(data)
        local st = L.State()
        local d
        for _, r in ipairs(data) do if r.name == selected then d = r end end
        if not d then d = data[1]; selected = d and d.name end
        local show = d ~= nil
        for _, x in ipairs({ A.name, A.meta, box, rc, A.adjust, A.main }) do x:SetShown(show) end
        for _, r in ipairs(A.recent) do r:SetShown(show) end
        A.empty:SetShown(not show)
        A.empty:SetText("Nobody has points yet. Officers award them from the Ledger page.")
        if not show then return end
        local r, g, b = CC.ClassColor(d.class)
        A.name:SetText(d.name); A.name:SetTextColor(r, g, b)
        local _, rankName = CC.GuildRank(d.name)
        local alts = st.alts[d.name]
        A.meta:SetText((CLASS_LABEL[d.class or ""] or "Unknown class") .. (rankName and (" · " .. rankName) or "")
            .. (d.att and (" · attended " .. d.att .. "%") or "") .. (alts and ("\nAlts: " .. table.concat(alts, ", ")) or ""))
        if mode == "dkp" then A.bigK:SetText("BALANCE"); A.bigV:SetText(fmt(d.dkp) .. " DKP"); A.bigV:SetTextColor(W.Color("sunset"))
        else A.bigK:SetText("PRIORITY"); A.bigV:SetText(("%.2f"):format(d.pr)); A.bigV:SetTextColor(W.Color("lagoonText")) end
        -- weekly bars, oldest on the left
        local wk = st.weekly[d.name] or {}
        local max = 1
        for i = 0, 11 do max = math.max(max, math.abs(wk[i] or 0)) end
        local bw = (box:GetWidth() - 28 - 11 * 4) / 12
        for i = 1, 12 do
            local v = wk[12 - i] or 0
            local t = A.bars[i]
            t:ClearAllPoints()
            t:SetSize(math.max(2, bw), math.max(2, 56 * math.abs(v) / max))
            t:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 14 + (i - 1) * (bw + 4), 34)
            if i == 12 then t:SetVertexColor(W.Color(v < 0 and "coral" or "sunset")) else t:SetVertexColor(W.Color(v < 0 and "coral" or "border")) end
            t:SetAlpha(v == 0 and 0.4 or 1)
        end
        local log = st.log[d.name] or {}
        for i, rr in ipairs(A.recent) do
            local x = log[i]
            if x then
                rr:Show()
                local e = x.e
                rr.what:SetText(e.l and CC.ItemName(e.l) or L.Describe(e))
                rr.link = e.l
                rr.when:SetText(CC.Ago(e.t) .. (e.b and (" · " .. e.b) or "") .. " · by " .. e.a)
                local col = x.d < 0 and "coral" or "mint"
                rr.amt:SetText((x.d > 0 and "+" or "") .. fmt(x.d) .. " " .. L.CurrencyLabel(x.c))
                rr.amt:SetTextColor(W.Color(col))
                rr.dot:SetVertexColor(W.Color(col))
            else
                rr:Hide()
            end
        end
        A.adjust:SetUsable(L.CanEdit())
        A.main:SetUsable(L.CanEdit())
        A.adjust:SetScript("OnClick", function() CC.OpenAward({ d.name }, mode == "epgp" and "ep" or "dkp") end)
        A.main:SetScript("OnClick", function()
            W.Prompt("Set main for " .. d.name, "Type their main's name. Their points move to the main. Leave it empty to unlink.",
                st.mains[d.name] or "", "Save", function(main)
                    main = main ~= "" and (main:sub(1, 1):upper() .. main:sub(2)) or nil
                    L.SetMain(d.name, main)
                end)
        end)
    end

    decay:SetScript("OnClick", function()
        local P = L.Settings()
        local pct = mode == "dkp" and P.dkpDecay or P.epgpDecay
        local what = mode == "dkp" and "everyone's DKP" or "everyone's EP and GP"
        W.Confirm("Run decay", ("Take %d%% off %s? It goes on the ledger and can be undone."):format(pct, what), "Run decay", function()
            L.Decay(mode == "dkp" and "dkp" or "epgp", pct, "Decay " .. pct .. "%")
        end)
    end)
    exp:SetScript("OnClick", function()
        local out = { mode == "dkp" and "player,class,dkp,earned_30d,spent_30d,attendance,items_30d" or "player,class,ep,gp,pr,attendance" }
        for _, r in ipairs(rows()) do
            if mode == "dkp" then out[#out + 1] = table.concat({ r.name, r.class or "", r.dkp, r.earn, r.spent, r.att or "", r.items }, ",")
            else out[#out + 1] = table.concat({ r.name, r.class or "", r.ep, r.gp, ("%.3f"):format(r.pr), r.att or "" }, ",") end
        end
        W.CopyBox("Standings · " .. (mode == "dkp" and "DKP" or "EP/GP"), table.concat(out, "\n"))
    end)

    function page.refresh()
        layout()
        seg:Select(mode)
        colsD:SetShown(mode == "dkp"); colsE:SetShown(mode == "epgp")
        decay:SetUsable(L.CanEdit())
        local P = L.Settings()
        local data = rows()
        list:SetData(data)
        empty:SetText(#data == 0 and (L.Ready() and "No one to show. Award points from the Ledger page, or clear the filters." or "Join a guild to keep a points ledger.") or "")
        -- chips: the picked one lit, others in class colour
        for i, c in ipairs(chips) do
            local key = i == 1 and nil or CLASSES[i - 1]
            c:SetOn(key == cls)
        end
        local st = L.State()
        local total, spent, count = 0, 0, 0
        if mode == "dkp" then
            for n, v in pairs(st.dkp) do if not st.mains[n] then total = total + v; count = count + 1 end end
            for _, v in pairs(st.spent.dkp) do spent = spent + v end
            local s1 = { { "IN CIRCULATION", fmt(total) .. " DKP", "sunset", count .. " players" },
                { "DECAY", P.dkpDecay .. "%", "text", "officers run it from here" },
                { "SPENT · 30 DAYS", fmt(spent), "coral", "DKP taken for items" },
                { "LEDGER", fmt(L.Count()), "text", (CC.Sync and select(1, CC.Sync.Status())) or "" } }
            for i, x in ipairs(s1) do stats[i].k:SetText(x[1]); stats[i].v:SetText(x[2]); stats[i].v:SetTextColor(W.Color(x[3])); stats[i].n:SetText(x[4]) end
        else
            local sum, n, below = 0, 0, 0
            for _, r in ipairs(data) do sum = sum + r.pr; n = n + 1; if (P.minEP or 0) > 0 and r.ep < P.minEP then below = below + 1 end end
            local s2 = { { "AVERAGE PR", n > 0 and ("%.2f"):format(sum / n) or "—", "lagoonText", n .. " players" },
                { "DECAY", P.epgpDecay .. "%", "text", "EP and GP both" },
                { "BASE GP", fmt(P.baseGP), "text", "added to everyone" },
                { "MIN EP", fmt(P.minEP), "text", below .. " below it" } }
            for i, x in ipairs(s2) do stats[i].k:SetText(x[1]); stats[i].v:SetText(x[2]); stats[i].v:SetTextColor(W.Color(x[3])); stats[i].n:SetText(x[4]) end
        end
        paintAside(data)
    end
    return page.refresh
end

CC.RegisterPage("standings", "Standings", "standings", build)
CC:On("LEDGER", function() CC.Refresh("standings") end)
CC:On("SYNC", function() CC.Refresh() end)
