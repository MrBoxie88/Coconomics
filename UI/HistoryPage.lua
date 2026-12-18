local _, CC = ...
local W = CC.W

-- Pages that arrive with DKP and EP/GP: listed now so the sidebar matches the design.

local function csv(s)
    s = tostring(s or "")
    if s:find('[,"]') then s = '"' .. s:gsub('"', '""') .. '"' end
    return s
end

-- Loot history: every award, searchable, exportable, mergeable from an officer.
local function build(page)
    local filter = ""
    local head = CC.PageHeader(page, "Loot history", "Every award, newest first")
    local exp = head:AddRight(W.Button(page, "Export CSV", 108, 36, "ghost"))
    local disc = head:AddRight(W.Button(page, "Discord", 92, 36, "ghost"))
    W.Tip(disc, "Copy for Discord", "Tonight's loot (the last 12 hours), boss by boss, ready to paste into Discord.")
    disc:SetScript("OnClick", function() CC.Discord.ShowAwards(12) end)
    local sync = head:AddRight(W.Button(page, "Sync from officer", 140, 36, "ghost"))
    local search = head:AddRight(W.Input(page, 220, "Search player or item", nil, function(t) filter = CC.Trim(t):lower(); page.refresh() end))

    -- three facts across the top
    local stats = {}
    local labels = { "AWARDED · 30 DAYS", "BIS AWARDS · 30 DAYS", "DISENCHANTED · 30 DAYS", "MOST LOOT · 30 DAYS" }
    for i = 1, 4 do
        local b = CreateFrame("Frame", nil, page)
        b:SetHeight(76)
        W.Box(b, "shell", "line", 10)
        b.k = W.Text(b, 10, "dim", "bold"); b.k:SetPoint("TOPLEFT", 14, -14); b.k:SetText(labels[i])
        b.v = W.Text(b, 20, "text", "mono"); b.v:SetPoint("TOPLEFT", b.k, "BOTTOMLEFT", 0, -8)
        -- long names (with surnames) stay inside the box: cut off with "…"
        b.v:SetPoint("RIGHT", b, "RIGHT", -14, 0)
        b.v:SetWordWrap(false)
        stats[i] = b
    end
    local function layout()
        local w = (page:GetWidth() or 900) - 48
        local bw = (w - 36) / 4
        for i, b in ipairs(stats) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 24 + (i - 1) * (bw + 12), -86)
            b:SetWidth(bw)
        end
    end
    page:HookScript("OnSizeChanged", layout)
    page:HookScript("OnShow", layout)

    local cols = W.Columns(page, { { "When", 110 }, { "Item", nil }, { "Player", 150 }, { "Response", 120 }, { "Votes", 70 }, { "Boss", 160 } })
    cols:SetPoint("TOPLEFT", 24, -180); cols:SetPoint("TOPRIGHT", -28, -180)
    local list = W.List(page, 40, function(row)
        row.hl = W.Box(row, "raise", nil, 8); row.hl:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = {}
        row.cells[1] = W.Text(row, 12, "dim")
        row.cells[2] = W.Text(row, 13, "epic", "bold")
        row.cells[3] = W.Text(row, 13, "text", "bold")
        row.cells[4] = W.Pill(row); row.cells[4].keepWidth = true
        row.cells[5] = W.Text(row, 12, "sub", "mono")
        row.cells[6] = W.Text(row, 12, "dim")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnEnter", function(self)
            self.hl:Show()
            local e = self.data
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetHyperlink(e.l)
            if e.n then GameTooltip:AddLine(" "); GameTooltip:AddLine("Note: " .. e.n, 0.85, 0.8, 0.71, true) end
            if e.o then GameTooltip:AddLine("Awarded by " .. e.o, 0.6, 0.54, 0.44) end
            if e.re then GameTooltip:AddLine("Re-awarded from " .. e.re .. (e.fix and (" by " .. e.fix) or ""), 0.90, 0.72, 0.31) end
            GameTooltip:AddLine(CC.Ledger.CanEdit() and "Right-click: change the winner or undo · Shift+right-click: remove from your list" or "Shift+right-click: remove from your list", 0.6, 0.54, 0.44)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self, button)
            local e = self.data
            if not e then return end
            if button == "RightButton" then
                if IsShiftKeyDown() then
                    local h = CC.History()
                    for i, x in ipairs(h) do if x == e then table.remove(h, i); break end end
                    CC:Fire("HISTORY")
                elseif CC.Ledger.CanEdit() and e.k then
                    CC.AskReaward(e.k)
                else
                    CC.Print("Shift + right-click removes an award from your loot history.")
                end
            end
        end)
        row:SetScript("OnSizeChanged", function(self) cols:Layout(self, function(i) return self.cells[i] end) end)
        row.getLink = function(self) return self.data and self.data.l end
    end, function(row, e)
        cols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(date("%b %d  %H:%M", e.t))
        row.cells[2]:SetText(CC.ItemName(e.l))
        row.cells[3]:SetText(e.w == CC.DISENCHANT and (W.Hex("mute") .. "Disenchanted|r") or CC.Colored(e.w, e.c))
        local label = e.rl or (e.r and CC.ResponseInfo(e.r)) or "—"
        local _, r, g, b = CC.ResponseInfo(e.r or "WAIT")
        if e.r == "DE" then r, g, b = W.Color("mute") end
        row.cells[4]:Set(label, r, g, b)
        row.cells[5]:SetText(e.of and e.of > 0 and (e.v .. " of " .. e.of) or "—")
        row.cells[6]:SetText(e.b or e.z or "—")
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4)
    list:SetPoint("BOTTOMRIGHT", -24, 16)
    local empty = W.Text(page, 14, "dim", "body", "CENTER")
    empty:SetPoint("CENTER", list, "CENTER", 0, 20)

    exp:SetScript("OnClick", function()
        local out = { "date,item,player,class,response,votes,council,boss,instance,note,awarded_by" }
        for _, e in ipairs(CC.History()) do
            out[#out + 1] = table.concat({ date("%Y-%m-%d %H:%M", e.t), csv(CC.ItemName(e.l)), csv(e.w), e.c or "",
                csv(e.rl or e.r or ""), e.v or 0, e.of or 0, csv(e.b or ""), csv(e.z or ""), csv(e.n or ""), csv(e.o or "") }, ",")
        end
        W.CopyBox("Loot history", table.concat(out, "\n"))
    end)
    sync:SetScript("OnClick", function()
        local t = UnitExists("target") and UnitIsPlayer("target") and CC.Short(UnitName("target"))
        if t then CC:RequestHistory(t) else CC.Print("Target an officer and click again, or type /zug sync <name>.") end
    end)
    W.Tip(sync, "Sync from officer", "Target an officer with Zugnomics and click to merge their award history into yours.")

    function page.refresh()
        local rows = {}
        for _, e in ipairs(CC.History()) do
            if filter == "" or (e.w or ""):lower():find(filter, 1, true) or CC.ItemName(e.l):lower():find(filter, 1, true) then rows[#rows + 1] = e end
        end
        list:SetData(rows)
        empty:SetText(#rows == 0 and (filter ~= "" and "Nothing matches that search." or "Nothing awarded yet. Awards land here after your first council.") or "")
        local cutoff = time() - 30 * 86400
        local total, bis, de = 0, 0, 0
        for _, e in ipairs(CC.History()) do
            if e.t >= cutoff then
                if e.w == CC.DISENCHANT then de = de + 1 else total = total + 1 end
                if e.r == "BIS" then bis = bis + 1 end
            end
        end
        local top, topN, topC = nil, 0, nil
        for n, c in pairs(CC.LootCounts(30)) do if c.items > topN then top, topN, topC = n, c.items, c.class end end
        stats[1].v:SetText(tostring(total))
        stats[2].v:SetText(W.Hex("crown") .. bis .. "|r")
        stats[3].v:SetText(tostring(de))
        -- the name in the body font (narrower than the numbers' font), the count on the label line
        stats[4].v:SetFont(W.Font(top and "bold" or "mono"), top and 17 or 20, "")
        stats[4].v:SetText(top and CC.Colored(top, topC) or "—")
        stats[4].k:SetText("MOST LOOT · 30 DAYS" .. (top and (" · " .. topN .. (topN == 1 and " ITEM" or " ITEMS")) or ""))
        layout()
    end
    return page.refresh
end

CC.RegisterPage("history", "Loot history", "history", build)
CC:On("HISTORY", function() CC.Refresh("history") end)
