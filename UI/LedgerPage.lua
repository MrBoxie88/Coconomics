local _, CC = ...
local W = CC.W
local L = CC.Ledger

-- Ledger: every point change, who made it and why; officers award points on the right.
local TAGS = {
    award = { "Award", "mint" }, item = { "Item", "epic" }, decay = { "Decay", "sub" },
    undo = { "Undo", "mute" }, alt = { "Alt", "lagoonText" }, penalty = { "Penalty", "coral" }, srp = { "SR+", "sunset" },
}
local REASONS = { "Boss kill", "On time", "Full clear", "Standby", "Penalty", "Manual" }
local QUICK = { 5, 10, 25, -10 }

local prefill -- names and currency handed over from Standings

local function build(page)
    local filter = ""
    local head = CC.PageHeader(page, "Ledger", "Every point change, who made it and why")
    local exp = head:AddRight(W.Button(page, "Export CSV", 108, 36, "ghost"))
    head:AddRight(W.Input(page, 230, "Search player or reason", nil, function(t) filter = CC.Trim(t):lower(); page.refresh() end))

    ------------------------------------------------------------------
    -- right: award points
    ------------------------------------------------------------------
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -68); aside:SetPoint("BOTTOMRIGHT", 0, 0)
    aside:SetWidth(330)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local F = { cur = "dkp", target = "raid", amount = 10, reason = "Boss kill" }
    local t = W.Text(aside, 18, "text", "head"); t:SetPoint("TOPLEFT", 20, -20); t:SetText("Award points")

    local function cap(text, y)
        local c = W.Text(aside, 10, "dim", "bold"); c:SetPoint("TOPLEFT", 20, y); c:SetText(text); return c
    end
    cap("POINTS", -58)
    local segCur = W.Segmented(aside, { { "dkp", "DKP" }, { "ep", "EP" }, { "gp", "GP" } }, function(k) F.cur = k; page.refresh() end, 32)
    segCur:SetPoint("TOPLEFT", 20, -74)
    cap("TO", -120)
    local segTo = W.Segmented(aside, { { "raid", "Raid" }, { "standby", "Standby" }, { "names", "Names" } }, function(k) F.target = k; page.refresh() end, 32)
    segTo:SetPoint("TOPLEFT", 20, -136)
    local names = W.Input(aside, 290, "Name, Name, Name", nil, function() page.refresh() end)
    names:SetPoint("TOPLEFT", 20, -176)
    local standby = W.Input(aside, 290, "Bench names, comma separated", function(text) L.Settings().standby = CC.Trim(text); page.refresh() end)
    standby:SetPoint("TOPLEFT", 20, -176)

    cap("AMOUNT", -224)
    local amt = W.Input(aside, 84, "", nil, function(text) F.amount = tonumber(text) or 0; page.refresh() end)
    amt:SetPoint("TOPLEFT", 20, -240)
    amt.edit:SetFont(W.Font("mono"), 15, "")
    local quick = {}
    for i, n in ipairs(QUICK) do
        local b = W.Button(aside, (n > 0 and "+" or "") .. n, 46, 34, "quiet")
        b:SetPoint("TOPLEFT", 112 + (i - 1) * 50, -240)
        b:SetScript("OnClick", function() F.amount = n; amt:SetValue(tostring(n)); page.refresh() end)
        quick[i] = { b = b, n = n }
    end

    cap("REASON", -290)
    local reasonBtns = {}
    local x, y = 20, -306
    for _, r in ipairs(REASONS) do
        local b = W.Button(aside, r, 60, 30, "quiet")
        b.fontSize = 11
        local w = math.ceil(b.label:GetStringWidth() or 40) + 22
        b:SetWidth(w)
        if x + w > 310 then x, y = 20, y - 36 end
        b:SetPoint("TOPLEFT", x, y)
        x = x + w + 6
        b:SetScript("OnClick", function() F.reason = r; page.refresh() end)
        reasonBtns[#reasonBtns + 1] = { b = b, r = r }
    end

    local prev = CreateFrame("Frame", nil, aside)
    prev:SetPoint("TOPLEFT", 20, y - 48); prev:SetPoint("RIGHT", -20, 0); prev:SetHeight(104)
    W.Box(prev, "shell", "line", 10)
    local pk = W.Text(prev, 10, "dim", "bold"); pk:SetPoint("TOPLEFT", 14, -14); pk:SetText("PREVIEW")
    local pv = W.Text(prev, 14, "text", "bold"); pv:SetPoint("TOPLEFT", pk, "BOTTOMLEFT", 0, -8); pv:SetPoint("RIGHT", -14, 0)
    local pn = W.Text(prev, 11, "mute"); pn:SetPoint("TOPLEFT", pv, "BOTTOMLEFT", 0, -6); pn:SetPoint("RIGHT", -14, 0)
    pn:SetWordWrap(true); pn:SetJustifyV("TOP")

    local add = W.Button(aside, "Add to ledger", 290, 44, "primary")
    add:SetPoint("BOTTOMLEFT", 20, 40); add:SetPoint("BOTTOMRIGHT", -20, 40)
    local foot = W.Text(aside, 10, "mute", "body", "CENTER")
    foot:SetPoint("BOTTOM", 0, 18)

    local function targets()
        if F.target == "raid" then return L.RaidNames()
        elseif F.target == "standby" then return L.StandbyNames()
        else return L.ParseNames(names:GetValue()) end
    end
    add:SetScript("OnClick", function()
        local who = targets()
        if #who == 0 or not F.amount or F.amount == 0 then return end
        local reason = F.reason
        if F.target == "standby" then reason = reason .. " · standby" end
        if L.Award(F.cur, who, F.amount, reason) then
            CC.Print(("%s%d %s to %d player%s."):format(F.amount > 0 and "+" or "", F.amount, L.CurrencyLabel(F.cur), #who, #who == 1 and "" or "s"))
        end
    end)

    ------------------------------------------------------------------
    -- left: the log
    ------------------------------------------------------------------
    local cols = W.Columns(page, { { "When", 104 }, { "Type", 80 }, { "Who", 150 }, { "Change", 84, "RIGHT" }, { "Reason", nil }, { "By", 96 }, { "", 64, "RIGHT" } })
    cols:SetPoint("TOPLEFT", 22, -86); cols:SetPoint("TOPRIGHT", aside, "TOPLEFT", -26, -18)
    local list = W.List(page, 40, function(row)
        row.hov = W.Box(row, "raise", nil, 8); row.hov:Hide()
        row.getLink = function(self) return self.data and self.data.l end
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = {}
        row.cells[1] = W.Text(row, 11, "dim")
        row.cells[2] = W.Pill(row, 10); row.cells[2].keepWidth = true
        row.cells[3] = W.Text(row, 12, "text", "bold")
        row.cells[4] = W.Text(row, 13, "text", "mono", "RIGHT")
        row.cells[5] = W.Text(row, 12, "sub")
        row.cells[6] = W.Text(row, 11, "dim")
        local undo = W.Button(row, "Undo", 60, 28, "quiet")
        undo.fontSize = 11
        row.cells[7] = undo
        row:SetScript("OnEnter", function(self)
            self.hov:Show()
            local e = self.data
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            if e.l then GameTooltip:SetHyperlink(e.l) else GameTooltip:SetText(L.Describe(e), 1, 1, 1) end
            if e.w and #e.w > 1 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(table.concat(e.w, ", "), 0.85, 0.8, 0.71, true)
            end
            GameTooltip:AddLine(date("%A %b %d, %H:%M", e.t) .. " · " .. e.a, 0.6, 0.54, 0.44)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hov:Hide(); GameTooltip:Hide() end)
        row:SetScript("OnSizeChanged", function(self) cols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, e)
        cols:Layout(row, function(i) return row.cells[i] end)
        local c = row.cells
        local gone = L.IsUndone(e.id)
        c[1]:SetText(date("%b %d  %H:%M", e.t))
        local kind = (e.k == "award" and e.n and e.n < 0) and "penalty" or e.k
        local tag = TAGS[kind] or TAGS.award
        c[2]:Set(gone and "Undone" or tag[1], W.Color(gone and "mute" or tag[2]))
        if e.k == "decay" then
            c[3]:SetText("Everyone")
        elseif e.w and #e.w == 1 then
            c[3]:SetText(CC.Colored(e.w[1], CC.ClassOf(e.w[1])))
        elseif e.w then
            c[3]:SetText(#e.w .. " players")
        else
            c[3]:SetText(W.Hex("mute") .. "—|r")
        end
        local change = ""
        if e.k == "decay" then change = W.Hex("coral") .. "-" .. e.n .. "%|r"
        elseif e.n then change = W.Hex(e.n < 0 and "coral" or "mint") .. (e.n > 0 and "+" or "") .. CC.FmtPoints(e.n) .. " " .. L.CurrencyLabel(e.c) .. "|r" end
        if gone then change = W.Hex("mute") .. change:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
        c[4]:SetText(change)
        c[5]:SetText(e.l and (W.Hex("epic") .. CC.ItemName(e.l) .. "|r") or L.Describe(e))
        c[6]:SetText(e.a)
        local canUndo = L.CanEdit() and e.k ~= "undo" and not gone
        c[7]:SetShown(canUndo)
        c[7]:SetScript("OnClick", function()
            W.Confirm("Undo this entry?", L.Describe(e) .. " - it stays on the ledger, crossed out, and the points come back off.", "Undo", function() L.Undo(e.id) end)
        end)
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4)
    list:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", -22, 12)
    local empty = W.Text(page, 13, "dim", "body", "CENTER")
    empty:SetPoint("CENTER", list, "CENTER"); empty:SetWidth(420); empty:SetWordWrap(true)

    exp:SetScript("OnClick", function()
        local out = { "date,type,players,change,currency,reason,item,by,undone" }
        for _, e in ipairs(L.Sorted()) do
            local who = e.k == "decay" and "everyone" or (e.w and table.concat(e.w, " ") or "")
            out[#out + 1] = table.concat({ date("%Y-%m-%d %H:%M", e.t), e.k, '"' .. who .. '"', e.n or "", e.c or "",
                '"' .. (L.Describe(e):gsub('"', "'")) .. '"', e.l and ('"' .. CC.ItemName(e.l) .. '"') or "", e.a, L.IsUndone(e.id) and "yes" or "" }, ",")
        end
        W.CopyBox("Ledger", table.concat(out, "\n"))
    end)

    function page.refresh()
        if prefill then
            F.target = "names"; F.cur = prefill.cur or F.cur
            names:SetValue(table.concat(prefill.names, ", "))
            prefill = nil
        end
        -- the log, newest first
        local rows = {}
        local all = L.Sorted()
        for i = #all, 1, -1 do
            local e = all[i]
            if e.k == "att" then e = nil end
            local hay = e and ((e.r or "") .. " " .. (e.w and table.concat(e.w, " ") or "") .. " " .. e.a .. " " .. (e.l and CC.ItemName(e.l) or "")):lower()
            if e and (filter == "" or hay:find(filter, 1, true)) then rows[#rows + 1] = e end
        end
        list:SetData(rows)
        empty:SetText(#rows == 0 and (L.Ready() and (filter ~= "" and "Nothing matches that search." or "The ledger is empty. Award some points on the right to start it.") or "Join a guild to keep a points ledger.") or "")

        -- the form
        local can = L.CanEdit()
        segCur:Select(F.cur)
        segTo:Select(F.target)
        names:SetShown(F.target == "names")
        standby:SetShown(F.target == "standby")
        standby:SetValue(L.Settings().standby or "")
        amt:SetValue(tostring(F.amount or 0))
        for _, q in ipairs(quick) do q.b:SetOn(q.n == F.amount) end
        for _, r in ipairs(reasonBtns) do r.b:SetOn(r.r == F.reason) end
        local who = targets()
        local n = F.amount or 0
        local word = ({ raid = "the raid", standby = "the bench", names = "them" })[F.target]
        pv:SetText(("%s%s %s each to %d player%s"):format(n > 0 and "+" or "", CC.FmtPoints(n), L.CurrencyLabel(F.cur), #who, #who == 1 and "" or "s"))
        pv:SetTextColor(W.Color(n < 0 and "coral" or "mint"))
        if #who == 0 then
            pn:SetText(F.target == "raid" and "You are not in a group." or (F.target == "standby" and "Add bench names above first." or "Type at least one name."))
        else
            local list2 = table.concat(who, ", ")
            if #list2 > 90 then list2 = list2:sub(1, 88) .. "…" end
            pn:SetText(("Reason: %s · %s. Undo from the ledger any time."):format(F.reason, list2))
        end
        add:SetUsable(can and #who > 0 and n ~= 0)
        foot:SetText(can and "Synced to everyone in the guild with Zugnomics" or (L.Ready() and "Only officers can change points" or "Join a guild to keep a points ledger"))
    end
    return page.refresh
end

-- Standings hands names over: open the ledger with them filled in
function CC.OpenAward(names, cur)
    prefill = { names = names, cur = cur }
    CC.Open("ledger")
end

CC.RegisterPage("ledger", "Ledger", "ledger", build)
CC:On("LEDGER", function() CC.Refresh("ledger") end)
