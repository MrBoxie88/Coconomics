local _, CC = ...
local W = CC.W
local L = CC.Ledger

-- The night report as a card: the night's numbers, every item with its winner and how they got
-- it, and who came. Copy gives the Markdown; Post to Discord hands it to the Zugnomics bot.
local frame
local hours = 12

local function build()
    local f = W.Window("ZugnomicsReportCard", 720, 600)
    f:SetFrameStrata("DIALOG")
    f:DragBy(f)
    frame = f
    f.title = W.Text(f, 19, "text", "head"); f.title:SetPoint("TOPLEFT", 24, -20); f.title:SetPoint("RIGHT", -320, 0); f.title:SetWordWrap(false)
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -320, 0); f.sub:SetWordWrap(false)
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)
    f.post = W.Button(f, "Post to Discord", 140, 34, "primary"); f.post:SetPoint("TOPRIGHT", -52, -18)
    W.Tip(f.post, "Post to Discord", "The Zugnomics bot posts it to your reports channel after your next /reload or logout. Posting again the same night edits the post.")
    f.post:SetScript("OnClick", function() CC.Report.Queue(hours) end)
    f.copy = W.Button(f, "Copy", 80, 34, "ghost"); f.copy:SetPoint("RIGHT", f.post, "LEFT", -8, 0)
    f.copy:SetScript("OnClick", function()
        CC.W.CopyBox("Night report", (CC.Report.Markdown(hours)), "Markdown: Ctrl+A, Ctrl+C, then paste into Discord or a wiki.")
    end)

    -- the numbers
    f.facts = {}
    for k = 1, 4 do
        local b = CreateFrame("Frame", nil, f)
        b:SetSize(160, 66)
        b:SetPoint("TOPLEFT", 24 + (k - 1) * 170, -78)
        W.Box(b, "shell", "line", 10)
        b.k = W.Text(b, 10, "dim", "bold"); b.k:SetPoint("TOPLEFT", 12, -12)
        b.v = W.Text(b, 22, "text", "head"); b.v:SetPoint("TOPLEFT", b.k, "BOTTOMLEFT", 0, -4)
        b.n = W.Text(b, 10, "mute"); b.n:SetPoint("LEFT", b.v, "RIGHT", 8, -2); b.n:SetPoint("RIGHT", -8, 0); b.n:SetWordWrap(false)
        f.facts[k] = b
    end

    -- the loot
    f.cols = W.Columns(f, { { "Item", nil }, { "Winner", 130 }, { "How", 160 }, { "Boss", 140 } })
    f.cols:SetPoint("TOPLEFT", 20, -160); f.cols:SetPoint("TOPRIGHT", -20, -160)
    f.list = W.List(f, 28, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "epic", "bold"), W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub"), W.Text(row, 11, "dim") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row.getLink = function(self) return self.data and self.data.l end
        W.LinkHover(row, function(self) return self.data and self.data.l end)
    end, function(row, e)
        f.cols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(CC.ItemName(e.l) or "?")
        local q = CC.LinkQuality(e.l)
        local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if c then row.cells[1]:SetTextColor(c.r, c.g, c.b) end
        row.cells[2]:SetText(e.w == CC.DISENCHANT and (W.Hex("mute") .. "Disenchanted|r") or CC.Colored(e.w, e.c))
        local how = e.rl or e.r or ""
        if e.ro then how = how .. " · " .. e.ro .. (e.bo and (W.Hex("mint") .. " +" .. e.bo .. "|r") or "") end
        if e.p and e.p > 0 then how = how .. " · " .. e.p .. " " .. (e.cu == "gp" and "GP" or "DKP") end
        row.cells[3]:SetText(how)
        row.cells[4]:SetText((e.b or "") .. (e.t and (W.Hex("mute") .. " " .. date("%H:%M", e.t) .. "|r") or ""))
    end)
    f.list:SetPoint("TOPLEFT", f.cols, "BOTTOMLEFT", 0, -4); f.list:SetPoint("RIGHT", -20, 0); f.list:SetPoint("BOTTOM", 0, 150)
    f.empty = W.Text(f, 12, "mute", "body", "CENTER"); f.empty:SetPoint("TOP", f.list, "TOP", 0, -30)

    -- who came
    f.whoCap = W.Text(f, 10, "dim", "bold"); f.whoCap:SetPoint("BOTTOMLEFT", 24, 122); f.whoCap:SetText("WHO CAME")
    f.who = W.Text(f, 11, "sub"); f.who:SetPoint("TOPLEFT", f.whoCap, "BOTTOMLEFT", 0, -6); f.who:SetPoint("RIGHT", -24, 0)
    f.who:SetJustifyH("LEFT"); f.who:SetJustifyV("TOP"); f.who:SetWordWrap(true); f.who:SetSpacing(4); f.who:SetHeight(96)
end

local function fill()
    local f = frame
    local g = CC.Report.Gather(hours)
    local e, x = CC.RaidNight.TonightRaid()
    local name = (e and e.title) or (x and x.name) or g.zone or "Raid night"
    f.title:SetText(name .. " · " .. date("%A %d %B", g.since + 6 * 3600))
    local first, last = g.bosses[1] and g.bosses[1].t, g.bosses[#g.bosses] and g.bosses[#g.bosses].t
    local t = CC.RaidNight.Tonight()
    local start = (t.inv and t.inv.t) or (t.onTime) or first
    f.sub:SetText((start and last) and (date("%H:%M", start) .. "–" .. date("%H:%M", math.max(last, (g.loot[#g.loot] and g.loot[#g.loot].t) or last))) or "Nothing recorded yet tonight")
    local there = 0
    for _ in pairs(g.there) do there = there + 1 end
    local paid, cur = 0, CC.RaidNight.Currency()
    for _, b in ipairs(g.bosses) do paid = paid + (b.amt or 0) end
    local total = x and #x.bosses or nil
    local facts = {
        { "BOSSES", total and (#g.bosses .. " / " .. total) or tostring(#g.bosses), "" },
        { "ITEMS", tostring(#g.loot), "" },
        { "RAIDERS", tostring(there), #g.bench > 0 and ("+" .. #g.bench .. " bench") or "" },
        cur and { "POINTS PAID", "+" .. paid, L.CurrencyLabel(cur) .. " each" } or { "SIGNED UP", e and tostring(#CC.SignUps.Lineup(e).inn) or "—", e and "from Sign-ups" or "" },
    }
    for k, b in ipairs(f.facts) do b.k:SetText(facts[k][1]); b.v:SetText(facts[k][2]); b.n:SetText(facts[k][3]) end
    f.list:SetData(g.loot)
    f.empty:SetText(#g.loot == 0 and "No loot handed out tonight." or "")
    -- who came, who was late, the bench, and who signed up but didn't come
    local came = {}
    for n in pairs(g.there) do came[#came + 1] = n end
    table.sort(came)
    local lines = { ("Came (%d): %s"):format(#came, #came > 0 and table.concat(came, ", ") or "nobody recorded yet") }
    if e then
        local late, noshow = {}, {}
        for n, a in pairs(e.ans or {}) do
            local was = g.there[L.MainOf(n)] or g.there[n]
            if a.s == "late" then late[#late + 1] = n end
            if (a.s == "coming" or a.s == "late") and not was and CC.SignUps.Lineup(e).where[n] == "in" then noshow[#noshow + 1] = n end
        end
        table.sort(late); table.sort(noshow)
        if #late > 0 then lines[#lines + 1] = W.Hex("sunset") .. "Late: |r" .. table.concat(late, ", ") end
        if #noshow > 0 then lines[#lines + 1] = W.Hex("coral") .. "Signed up, didn't come: |r" .. table.concat(noshow, ", ") end
    end
    if #g.bench > 0 then lines[#lines + 1] = W.Hex("lagoonText") .. "Bench: |r" .. table.concat(g.bench, ", ") end
    f.who:SetText(table.concat(lines, "\n"))
    f.post:SetShown(L.CanEdit())
end

function CC.ShowReportCard(h)
    hours = h or 12
    if not frame then build() end
    fill()
    frame:Show()
    frame:Raise()
end
CC:On("HISTORY", function() if frame and frame:IsShown() then fill() end end)
CC:On("RAIDNIGHT", function() if frame and frame:IsShown() then fill() end end)
-- the old text report opens the card now
CC.Report.Show = function(h) CC.ShowReportCard(h) end
