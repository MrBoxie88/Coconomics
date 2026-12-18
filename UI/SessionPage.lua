local _, CC = ...
local W = CC.W

-- Live session: the items on the left, the selected item's candidates in the middle,
-- vote and award along the bottom.
local selItem, selCand = 1, nil
local hidePasses = false
local refresh

-- columns per loot system; cells maps each column to a row cell
-- row cells: 1 player, 2 pill, 3 equipped, 4 gain, 5-7 numbers, 8 votes
local MODES = {
    council = { cols = { { "Player", nil }, { "Response", 112 }, { "Equipped", 170 }, { "Gain", 50 }, { "Won 30d", 60 }, { "Attend", 56 }, { "Votes", 100, "RIGHT" } }, cells = { 1, 2, 3, 4, 5, 6, 8 } },
    hybrid  = { cols = { { "Player", nil }, { "Response", 112 }, { "Equipped", 160 }, { "Gain", 46 }, { "Points", 76, "RIGHT" }, { "Won 30d", 56 }, { "Votes", 100, "RIGHT" } }, cells = { 1, 2, 3, 4, 5, 6, 8 } },
    dkp     = { cols = { { "Player", nil }, { "Bid", 70, "RIGHT" }, { "Balance", 80, "RIGHT" }, { "After", 76, "RIGHT" }, { "Status", 124 }, { "Equipped", 170 } }, cells = { 1, 5, 6, 7, 2, 3 } },
    epgp    = { cols = { { "Player", nil }, { "Response", 100 }, { "EP", 66, "RIGHT" }, { "GP", 66, "RIGHT" }, { "PR", 60, "RIGHT" }, { "PR after", 72, "RIGHT" }, { "Equipped", 150 } }, cells = { 1, 2, 5, 6, 7, 4, 3 } },
    sr      = { cols = { { "Player", nil }, { "Answer", 112 }, { "Roll", 60, "RIGHT" }, { "Reserve", 84 }, { "Equipped", 170 }, { "Gain", 50 }, { "Won 30d", 60 } }, cells = { 1, 2, 5, 6, 3, 4, 7 } },
}
local function modeOf(s) local m = s and s.sys or "council"; return MODES[m] and m or "council" end
local SYS_NAME = { council = "Loot council", dkp = "DKP", epgp = "EP/GP", hybrid = "Council + points", sr = "Soft reserve" }

-- priority, wishlist and reserve tags for a player on an item
local function tagsFor(it, name, c)
    local out = {}
    local low = name:lower()
    for k, n in ipairs(it.prio or {}) do if n:lower() == low then out[#out + 1] = W.Hex("lagoonText") .. "Prio #" .. k .. "|r"; break end end
    for _, n in ipairs(it.sr or {}) do if n:lower() == low then out[#out + 1] = W.Hex("sunset") .. "Reserved|r"; break end end
    for k, n in ipairs(it.tw or {}) do if n:lower() == low then out[#out + 1] = W.Hex("crown") .. "TMB #" .. k .. "|r"; break end end
    if c and c.w then out[#out + 1] = W.Hex("crown") .. "Wishlist #" .. c.w .. "|r" end
    if c and c.wh then out[#out + 1] = W.Hex("dim") .. "by whisper|r" end
    if c and c.st then
        out[#out + 1] = W.Hex("epic") .. (c.tk and ("wears " .. c.st .. " set piece" .. (c.st == 1 and "" or "s")) or ("set piece " .. (c.st + 1))) .. "|r"
    end
    return #out > 0 and table.concat(out, W.Hex("mute") .. " · |r") or nil
end
CC.TagsFor = tagsFor

local function candidates(s, it)
    local out, seen = {}, {}
    local counts = CC.LootCounts(30)
    local added = (it.deadline or GetTime()) - (s.timeout or 60)
    local timedOut = GetTime() > (it.deadline or 0)
    for name, c in pairs(it.cands) do
        seen[name] = true
        out[#out + 1] = { name = name, c = c, key = c.r or (timedOut and "TIMEOUT" or "WAIT"), class = c.c }
    end
    if not s.test then
        for _, u in ipairs(CC.GroupUnits()) do
            local n = CC.Short(UnitName(u))
            -- answers come in under the full name, the group may list them without the surname
            if n and not seen[n] then
                for name in pairs(it.cands) do if CC.SameName(name, n) then seen[n] = true; break end end
            end
            if n and not seen[n] then
                local _, class = UnitClass(u)
                out[#out + 1] = { name = n, key = (GetTime() - added > 12) and "NOADDON" or "WAIT", class = class }
            end
        end
    end
    local P, mode = CC.Points, modeOf(s)
    local EORDER = { NEED = 1, OFF = 2, GREED = 3 }
    for _, row in ipairs(out) do
        local _, _, _, _, prio = CC.ResponseInfo(row.key, s)
        row.prio = prio
        row.votes = CC.VoteCount(it, row.name)
        row.gain = row.c and row.c.d or -999
        local lc = counts[row.name]
        row.won = lc and lc.items or 0
        if mode == "dkp" then
            row.bal = P.DKP(row.name, s)
            row.bid = row.c and row.c.r == "BID" and row.c.bid or nil
            if row.bid then row.valid, row.why = P.CheckBid(row.name, row.bid, s) end
            -- valid bids first, then refused bids, then everyone else
            row.rank = row.bid and (row.valid and 0 or 1) or 2
        elseif mode == "epgp" then
            row.ep, row.gp, row.pr = P.EPGP(row.name, s)
            row.rank = EORDER[row.key] or 4
            local minEP = s.rules and s.rules.minEP or 0
            row.below = minEP > 0 and row.ep < minEP
        elseif mode == "hybrid" then
            if s.rules and s.rules.hp == "dkp" then row.pts = P.DKP(row.name, s) else row.pts = select(3, P.EPGP(row.name, s)) end
        elseif mode == "sr" then
            row.roll = row.c and (row.c.r == "ROLL" or row.c.r == "OSROLL") and row.c.roll or nil
            row.reserved = false
            for _, n in ipairs(it.sr or {}) do if n:lower() == row.name:lower() then row.reserved = true end end
            row.bonus = row.reserved and CC.SRPlus and CC.SRPlus.Bonus(row.name, it.link) or 0
            row.total = row.roll and (row.roll + row.bonus) or nil
            local counts = (it.sr and #it.sr > 0) and not row.reserved
            row.rank = (row.roll and not counts) and ((row.reserved or row.key == "ROLL") and 0 or 1) or (row.reserved and 2 or 3)
        end
    end
    table.sort(out, function(a, b)
        if mode == "dkp" then
            if a.rank ~= b.rank then return a.rank < b.rank end
            if (a.bid or 0) ~= (b.bid or 0) then return (a.bid or 0) > (b.bid or 0) end
            if a.bal ~= b.bal then return a.bal > b.bal end
        elseif mode == "epgp" then
            if a.rank ~= b.rank then return a.rank < b.rank end
            if a.below ~= b.below then return not a.below end
            if a.pr ~= b.pr then return a.pr > b.pr end
        elseif mode == "sr" then
            if a.rank ~= b.rank then return a.rank < b.rank end
            if (a.total or 0) ~= (b.total or 0) then return (a.total or 0) > (b.total or 0) end
            if a.prio ~= b.prio then return a.prio < b.prio end
        else
            if a.prio ~= b.prio then return a.prio < b.prio end
            if mode == "hybrid" and a.pts ~= b.pts then return (a.pts or 0) > (b.pts or 0) end
            if a.votes ~= b.votes then return a.votes > b.votes end
            if a.gain ~= b.gain then return a.gain > b.gain end
        end
        return a.name < b.name
    end)
    if hidePasses then
        local kept = {}
        for _, r in ipairs(out) do if r.prio < 90 then kept[#kept + 1] = r end end
        out = kept
    end
    return out
end

local function addFromCursor()
    local kind, _, link = GetCursorInfo()
    if kind == "item" and link then
        ClearCursor()
        CC:AddItems({ link })
        return true
    end
end
CC.AddFromCursor = addFromCursor

local function build(page)
    local P = {}
    local head = CC.PageHeader(page, "Live session", "No loot on the table")
    P.head = head
    P.btnEnd = head:AddRight(W.Button(page, "End session", 108, 36, "danger"))
    P.btnEnd:SetScript("OnClick", function() CC:EndSession() end)
    P.btnAnnounce = head:AddRight(W.Button(page, "Re-announce", 112, 36, "ghost"))
    P.btnAnnounce:SetScript("OnClick", function() CC:Reannounce() end)
    P.btnAdd = head:AddRight(W.Button(page, "Add item", 100, 36, "ghost", "plus"))
    P.btnAdd:SetScript("OnClick", function()
        if not addFromCursor() then CC.Print("Pick up an item, then click Add item - or drop it on the item list. /zug add [item] works too.") end
    end)
    P.btnAdd:SetScript("OnReceiveDrag", addFromCursor)
    P.sysPill = head:AddRight(W.Pill(page, 11), 14)
    P.tools = CC.RaidTools(page, 68)
    P.night = CC.NightBar(page)

    -- items rail
    local rail = CreateFrame("Frame", nil, page)
    rail:SetPoint("TOPLEFT", 0, -68); rail:SetPoint("BOTTOMLEFT", 0, 0)
    rail:SetWidth(230)
    W.Fill(rail, "deep", 0.6)
    local re = W.Line(rail, "line", true); re:SetPoint("TOPRIGHT"); re:SetPoint("BOTTOMRIGHT")
    rail:EnableMouse(true)
    rail:SetScript("OnReceiveDrag", addFromCursor)
    rail:SetScript("OnMouseUp", function() addFromCursor() end)

    P.pending = CreateFrame("Frame", nil, rail)
    P.pending:SetPoint("TOPLEFT", 12, -14); P.pending:SetPoint("TOPRIGHT", -12, -14)
    P.pending:SetHeight(84)
    W.Box(P.pending, "lagoonDeep", "lagoon", 10)
    P.pending.t = W.Text(P.pending, 12, "text", "bold")
    P.pending.t:SetPoint("TOPLEFT", 12, -12); P.pending.t:SetPoint("RIGHT", -12, 0)
    P.pending.go = W.Button(P.pending, "Start council", 120, 32, "primary")
    P.pending.go:SetPoint("BOTTOMLEFT", 10, 10)
    P.pending.go:SetScript("OnClick", function() local p = CC.pending; if p then CC:StartSession(p.links, p.boss) end end)
    P.pending.skip = W.Button(P.pending, "Ignore", 70, 32, "quiet")
    P.pending.skip:SetPoint("LEFT", P.pending.go, "RIGHT", 6, 0)
    P.pending.skip:SetScript("OnClick", function() CC.pending = nil; refresh() end)

    P.cap = W.Text(rail, 10, "dim", "bold")
    P.items = W.List(rail, 62, function(row)
        row.box = W.Box(row, "raise", "border", 9)
        row.icon = W.ItemIcon(row, 38)
        row.icon:SetPoint("LEFT", 10, 0)
        row.name = W.Text(row, 12, "epic", "bold")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 1); row.name:SetPoint("RIGHT", -8, 0)
        row.sub = W.Text(row, 10, "dim")
        row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4); row.sub:SetPoint("RIGHT", -8, 0)
        row.status = W.Text(row, 10, "lagoonText", "bold")
        row.status:SetPoint("TOPLEFT", row.sub, "BOTTOMLEFT", 0, -4); row.status:SetPoint("RIGHT", -8, 0)
        row.dot = row:CreateTexture(nil, "OVERLAY")
        row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(8, 8); row.dot:SetVertexColor(W.Color("crown"))
        row.dot:SetPoint("TOPRIGHT", -8, -8)
        W.Tip(row, function(self) return self.needVote and "Waiting for your vote" or nil end)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.getLink = function(self) local it = CC.session and CC.session.items[self.index]; return it and it.link end
        row:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                local it = CC.session and CC.session.items[self.index]
                if it then CC.Plans.EditPrice(it.link) end
                return
            end
            selItem = self.index; selCand = nil; refresh()
        end)
        W.Tip(row, function(self) return CC.Ledger.CanEdit() and not self.needVote and "Right-click to set this item's price" or nil end)
        row:SetScript("OnReceiveDrag", addFromCursor)
        row:SetScript("OnEnter", function(self) if self.index ~= selItem then self.box:Show(); self.box:SetBorder(0, 0, 0, 0) end end)
        row:SetScript("OnLeave", function(self) if self.index ~= selItem then self.box:Hide() end end)
    end, function(row, it, index)
        row.index = index
        local s0 = CC.session
        local m0 = modeOf(s0)
        row.needVote = (m0 == "council" or m0 == "hybrid") and CC.AmCouncil() and not it.awarded and not CC.MyVote(it)
        row.dot:SetShown(row.needVote and true or false)
        if index == selItem then row.box:Show(); row.box:SetBorder("border", 1) else row.box:Hide() end
        row.icon:SetItem(it.link)
        row.name:SetText(CC.ItemName(it.link))
        local _, _, ilvl, loc = CC.ItemInfo(it.link)
        row.sub:SetText(CC.SlotName(loc) .. (ilvl and ilvl > 0 and (" · " .. ilvl) or "") .. (it.boss and (" · " .. it.boss) or ""))
        if it.awarded then
            row.status:SetText(W.Hex("mint") .. "Awarded to " .. it.awarded .. "|r")
        else
            local answered, votes = 0, 0
            for _, c in pairs(it.cands) do if c.r and c.r ~= "PASS" and c.r ~= "TIMEOUT" then answered = answered + 1 end end
            for _ in pairs(it.votes) do votes = votes + 1 end
            if m0 == "dkp" then
                local bids = CC.Points.Bids(it, s0)
                row.status:SetText(#bids > 0 and ("%d bid%s · top %d"):format(#bids, #bids == 1 and "" or "s", bids[1].bid) or "No bids yet")
            elseif m0 == "epgp" then
                local need = 0
                for _, c in pairs(it.cands) do if c.r == "NEED" then need = need + 1 end end
                row.status:SetText(("%d need · %s GP"):format(need, it.gp and CC.FmtPoints(it.gp) or "?"))
            elseif m0 == "sr" then
                local rolls = CC.Points.Rolls(it)
                local res = it.sr and #it.sr or 0
                row.status:SetText((res > 0 and (W.Hex("sunset") .. res .. " reserved|r · ") or "") .. (rolls[1] and ("top roll " .. rolls[1].roll) or "no rolls yet"))
            else
                row.status:SetText(("%d want it · %d vote%s"):format(answered, votes, votes == 1 and "" or "s"))
            end
        end
    end, 4)
    P.rail = rail
    P.trade = CreateFrame("Button", nil, rail)
    P.trade:SetPoint("BOTTOMLEFT", 12, 12); P.trade:SetPoint("BOTTOMRIGHT", -12, 12)
    P.trade:SetHeight(56)
    W.Box(P.trade, "shell", "sunset", 10)
    P.trade.k = W.Text(P.trade, 10, "sunset", "bold"); P.trade.k:SetPoint("TOPLEFT", 12, -10)
    P.trade.v = W.Text(P.trade, 11, "text"); P.trade.v:SetPoint("TOPLEFT", P.trade.k, "BOTTOMLEFT", 0, -5); P.trade.v:SetPoint("RIGHT", -10, 0)
    P.trade.v:SetWordWrap(false)
    W.Tip(P.trade, "Items to trade", function()
        local lines = {}
        for _, e in ipairs(CC.Trade.List()) do
            lines[#lines + 1] = CC.ItemName(e.link) .. " for " .. e.who .. (e.left and ("  (" .. (e.left > 0 and (math.floor(e.left / 60) .. " min left") or "expired") .. ")") or "")
        end
        return table.concat(lines, "\n") .. "\n\nOpen a trade with the winner: the item goes in by itself."
    end)

    -- detail
    local mid = CreateFrame("Frame", nil, page)
    mid:SetPoint("TOPLEFT", rail, "TOPRIGHT", 0, 0)
    mid:SetPoint("BOTTOMRIGHT", 0, 0)
    P.mid = mid
    page.mid = mid

    P.bigIcon = W.ItemIcon(mid, 56)
    P.bigIcon:SetPoint("TOPLEFT", 22, -18)
    P.bigName = W.Text(mid, 20, "epic", "head")
    P.bigName:SetPoint("TOPLEFT", P.bigIcon, "TOPRIGHT", 16, -6); P.bigName:SetPoint("RIGHT", -150, 0)
    -- the item name links too
    local nameHit = CreateFrame("Button", nil, mid)
    nameHit:SetPoint("TOPLEFT", P.bigName, "TOPLEFT"); nameHit:SetPoint("BOTTOMRIGHT", P.bigName, "BOTTOMRIGHT")
    W.LinkHover(nameHit, function() return P.bigIcon.link end)
    P.meta = W.Text(mid, 12, "dim")
    P.meta:SetPoint("TOPLEFT", P.bigName, "BOTTOMLEFT", 0, -7)
    P.btnHide = W.Button(mid, "Hide passes", 110, 32, "quiet")
    P.btnHide:SetPoint("TOPRIGHT", -22, -30)
    P.btnHide:SetScript("OnClick", function(self)
        hidePasses = not hidePasses
        self:SetLabel(hidePasses and "Show everyone" or "Hide passes")
        refresh()
    end)

    -- the strip: facts about the vote, and the answer timer
    local strip = CreateFrame("Frame", nil, mid)
    strip:SetPoint("TOPLEFT", 22, -88); strip:SetPoint("TOPRIGHT", -22, -88)
    strip:SetHeight(58)
    W.Box(strip, "shell", "line", 10)
    P.facts = {}
    for i = 1, 4 do
        local k = W.Text(strip, 10, "dim", "bold")
        local v = W.Text(strip, 14, "text", i == 4 and "mono" or "bold")
        v:SetPoint("TOPLEFT", k, "BOTTOMLEFT", 0, -5)
        P.facts[i] = { k = k, v = v }
    end
    local function placeFacts()
        local cw = ((strip:GetWidth() or 700) - 32) / 4
        for i, fct in ipairs(P.facts) do
            fct.k:ClearAllPoints(); fct.k:SetPoint("TOPLEFT", 16 + (i - 1) * cw, -12)
            fct.v:SetWidth(cw - 12)
        end
    end
    strip:SetScript("OnSizeChanged", placeFacts)
    placeFacts()
    P.barBack = strip:CreateTexture(nil, "ARTWORK")
    P.barBack:SetTexture("Interface\\Buttons\\WHITE8x8"); P.barBack:SetVertexColor(W.Color("line"))
    P.barBack:SetSize(96, 4); P.barBack:SetPoint("LEFT", P.facts[4].v, "LEFT", 52, 0)
    P.bar = strip:CreateTexture(nil, "OVERLAY")
    P.bar:SetTexture("Interface\\Buttons\\WHITE8x8"); P.bar:SetVertexColor(W.Color("sunset"))
    P.bar:SetHeight(4); P.bar:SetPoint("TOPLEFT", P.barBack, "TOPLEFT")

    P.colsBy = {}
    for key, m in pairs(MODES) do
        local c = W.Columns(mid, m.cols)
        c:SetPoint("TOPLEFT", 22, -160); c:SetPoint("TOPRIGHT", -26, -160)
        c:Hide()
        P.colsBy[key] = c
    end
    P.mode = "council"
    P.cols = P.colsBy.council
    local function layoutRow(row)
        local m = MODES[P.mode]
        local used = {}
        P.cols:Layout(row, function(i) local cell = row.cells[m.cells[i]]; used[cell] = true; return cell end)
        for _, cell in ipairs(row.cells) do cell:SetShown(used[cell] and true or false) end
    end

    P.cands = W.List(mid, 44, function(row)
        row.sel = W.Box(row, "selRow", nil, 8)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = {}
        local who = CreateFrame("Button", nil, row)
        who:SetHeight(36)
        who.t = W.Text(who, 13, "text", "bold"); who.t:SetPoint("LEFT"); who.t:SetPoint("RIGHT")
        who.n = W.Text(who, 11, "dim"); who.n:SetPoint("TOPLEFT", who.t, "BOTTOMLEFT", 0, -3); who.n:SetPoint("RIGHT")
        who:SetScript("OnEnter", function(self)
            if not self.full then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(self.full, 1, 1, 1, 1, true); GameTooltip:Show()
        end)
        who:SetScript("OnLeave", function() GameTooltip:Hide() end)
        who:SetScript("OnClick", function() row:Click() end)
        row.cells[1] = who
        row.cells[2] = W.Pill(row); row.cells[2].keepWidth = true
        local eq = CreateFrame("Button", nil, row)
        eq:SetHeight(34)
        eq.t = W.Text(eq, 11, "epic"); eq.t:SetPoint("TOPLEFT", 0, -3); eq.t:SetPoint("RIGHT")
        eq.t2 = W.Text(eq, 10, "mute"); eq.t2:SetPoint("TOPLEFT", eq.t, "BOTTOMLEFT", 0, -3); eq.t2:SetPoint("RIGHT")
        W.LinkHover(eq, function(self) return self.link end)
        eq:SetScript("OnClick", function() row:Click() end)
        row.cells[3] = eq
        row.cells[4] = W.Text(row, 13, "text", "mono")
        row.cells[5] = W.Text(row, 13, "text", "mono")
        row.cells[6] = W.Text(row, 13, "text", "mono")
        row.cells[7] = W.Text(row, 13, "text", "mono")
        local votes = CreateFrame("Frame", nil, row)
        votes:SetHeight(34)
        votes.btn = W.Button(votes, "Vote", 62, 30, "ghost")
        votes.btn:SetPoint("RIGHT", 0, 0)
        votes.n = CreateFrame("Button", nil, votes)
        votes.n:SetSize(28, 30); votes.n:SetPoint("RIGHT", votes.btn, "LEFT", -8, 0)
        votes.n.t = W.Text(votes.n, 13, "text", "mono", "RIGHT"); votes.n.t:SetAllPoints()
        votes.n:SetScript("OnEnter", function(self)
            if not self.names or #self.names == 0 then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Votes")
            for _, n in ipairs(self.names) do GameTooltip:AddLine(n, 1, 1, 1) end
            GameTooltip:Show()
        end)
        votes.n:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.cells[8] = votes
        row:SetScript("OnClick", function(self) selCand = self.data and self.data.name; refresh() end)
        row:SetScript("OnSizeChanged", function(self) layoutRow(self) end)
    end, function(row, d)
        local s = CC.session
        local it = s and s.items[selItem]
        if not it then return end
        layoutRow(row)
        local mode = P.mode
        for i = 4, 7 do row.cells[i]:SetJustifyH(MODES[mode].cols[(function() for k, ci in ipairs(MODES[mode].cells) do if ci == i then return k end end return 1 end)()][3] or "LEFT") end
        if (selCand or P.suggest) == d.name then row.sel:Show() else row.sel:Hide() end
        local who = row.cells[1]
        who.t:SetText(CC.Colored(d.name, d.class) .. (CC.IsCouncil(d.name) and (" " .. W.Hex("mute") .. "· C|r") or ""))
        local noteText = d.c and d.c.n
        local tags = tagsFor(it, d.name, d.c)
        who.full = noteText
        local line = tags and noteText and (tags .. W.Hex("mute") .. " · |r" .. noteText) or tags or noteText
        noteText = line
        who.n:SetText(line or "")
        who.t:ClearAllPoints()
        if noteText then who.t:SetPoint("TOPLEFT", 0, -2); who.t:SetPoint("RIGHT") else who.t:SetPoint("LEFT"); who.t:SetPoint("RIGHT") end
        local label, r, g, b = CC.ResponseInfo(d.key, s)
        if mode == "dkp" and d.bid and not d.valid then label, r, g, b = d.why or "Refused", W.Color("coral") end
        if mode == "dkp" and d.bid and d.valid then label = "Bid" end
        if mode == "epgp" and d.below and d.rank <= 3 then label = label .. " · low EP" end
        if mode == "sr" and d.c and d.c.auto then label = "Auto-pass" end
        row.cells[2]:Set(label, r, g, b)
        local c, eq = d.c, row.cells[3]
        if c and c.e and c.e[1] then
            eq.link = c.e[1]; eq.t:SetText(CC.ItemName(c.e[1]))
            eq.t2:SetText(c.e[2] and CC.ItemName(c.e[2]) or (c.b and (W.Hex("crown") .. "On their BiS list|r") or ""))
        elseif c then
            eq.link = nil; eq.t:SetText(W.Hex("mute") .. "Nothing in that slot|r")
            eq.t2:SetText(c.b and (W.Hex("crown") .. "On their BiS list|r") or "")
        else
            eq.link = nil; eq.t:SetText(W.Hex("mute") .. "—|r"); eq.t2:SetText("")
        end
        if c and c.d then
            row.cells[4]:SetText(c.d > 0 and (W.Hex("mint") .. "+" .. c.d .. "|r") or (W.Hex(c.d == 0 and "mute" or "coral") .. c.d .. "|r"))
        else
            row.cells[4]:SetText(W.Hex("mute") .. "—|r")
        end
        local dash = W.Hex("mute") .. "—|r"
        local fmt = CC.FmtPoints
        if mode == "dkp" then
            local after = (d.bid and d.valid and d.name == P.suggest) and (d.bal - (P.price or d.bid)) or nil
            row.cells[5]:SetText(d.bid and (W.Hex(d.valid and "sunset" or "coral") .. fmt(d.bid) .. "|r") or dash)
            row.cells[6]:SetText(fmt(d.bal))
            row.cells[7]:SetText(after and (W.Hex("dim") .. fmt(after) .. "|r") or dash)
        elseif mode == "epgp" then
            row.cells[5]:SetText(fmt(d.ep))
            row.cells[6]:SetText(W.Hex("dim") .. fmt(d.gp) .. "|r")
            local wants = d.rank <= 3
            row.cells[7]:SetText(wants and (W.Hex(d.name == P.suggest and "lagoonText" or "text") .. ("%.2f"):format(d.pr) .. "|r") or (W.Hex("mute") .. ("%.2f"):format(d.pr) .. "|r"))
            local charge = wants and CC.Points.GPCharge(it, s, d.name) or 0
            row.cells[4]:SetText(wants and (W.Hex("dim") .. ("%.2f"):format(d.ep / math.max(1, d.gp + charge)) .. "|r") or dash)
        elseif mode == "sr" then
            local counts = not (it.sr and #it.sr > 0) or d.reserved
            row.cells[5]:SetText(d.roll and (W.Hex(counts and (d.name == P.suggest and "lagoonText" or "text") or "mute") .. d.roll ..
                ((d.bonus or 0) > 0 and (W.Hex("mint") .. "+" .. d.bonus .. "|r") or "") .. "|r") or dash)
            row.cells[6]:SetText(d.reserved and (W.Hex("sunset") .. ((d.bonus or 0) > 0 and ("SR+ " .. d.bonus) or "Reserved") .. "|r") or dash)
            row.cells[7]:SetText(tostring(d.won))
        else
            if mode == "hybrid" then
                if s.rules and s.rules.hp == "dkp" then row.cells[5]:SetText(W.Hex("sunset") .. fmt(d.pts or 0) .. "|r")
                else row.cells[5]:SetText(W.Hex("lagoonText") .. ("%.2f"):format(d.pts or 0) .. "|r") end
                row.cells[6]:SetText(tostring(d.won))
            else
                row.cells[5]:SetText(tostring(d.won))
                local att = CC.Attendance(d.name)
                row.cells[6]:SetText(att and (att .. "%") or dash)
            end
        end
        local v = row.cells[8]
        local names = CC.Voters(it, d.name)
        v.n.names = (not s.anonymous) and names or nil
        v.n.t:SetText(#names > 0 and tostring(#names) or (W.Hex("mute") .. "0|r"))
        local mine = CC.MyVote(it) == d.name
        v.btn:SetLabel(mine and "Voted" or "Vote")
        v.btn:SetOn(mine)
        v.btn:SetShown(CC.AmCouncil())
        v.btn:SetUsable(CC.AmCouncil() and not it.awarded and d.key ~= "NOADDON")
        v.btn:SetScript("OnClick", function() CC:Vote(selItem, d.name) end)
    end)
    P.cands:SetPoint("TOPLEFT", P.cols, "BOTTOMLEFT", 0, -4)
    P.cands:SetPoint("BOTTOMRIGHT", mid, "BOTTOMRIGHT", -22, 72)

    -- footer
    local foot = CreateFrame("Frame", nil, mid)
    foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
    foot:SetHeight(64)
    W.Fill(foot, "header", 1)
    local fl = W.Line(foot, "line"); fl:SetPoint("TOPLEFT"); fl:SetPoint("TOPRIGHT")
    P.status = W.Text(foot, 13, "sub")
    P.status:SetPoint("LEFT", 22, 0)
    P.btnAward = W.Button(foot, "Award", 180, 40, "primary")
    P.btnAward:SetPoint("RIGHT", -22, 0)
    P.btnAward:SetScript("OnClick", function()
        local s = CC.session
        local it = s and s.items[selItem]
        if it and it.awarded then
            if not s.test then CC.AskReaward(s.id .. ":" .. selItem) end
            return
        end
        local pick = selCand or P.suggest
        if pick then CC:Award(selItem, pick) end
    end)
    P.btnDE = W.Button(foot, "Disenchant", 110, 40, "ghost")
    P.btnDE:SetPoint("RIGHT", P.btnAward, "LEFT", -8, 0)
    P.btnDE:SetScript("OnClick", function() CC:Award(selItem, CC.DISENCHANT) end)
    P.status:SetPoint("RIGHT", P.btnDE, "LEFT", -14, 0)

    -- nothing running: a friendly empty state
    local empty = CreateFrame("Frame", nil, page)
    empty:SetPoint("TOPLEFT", 0, -68); empty:SetPoint("BOTTOMRIGHT")
    local el = W.Logo(empty, 96); el:SetPoint("CENTER", 0, 70)
    local et = W.Text(empty, 22, "text", "head", "CENTER"); et:SetPoint("TOP", el, "BOTTOM", 0, -16)
    et:SetText("No loot on the table")
    local es = W.Text(empty, 13, "dim", "body", "CENTER"); es:SetPoint("TOP", et, "BOTTOM", 0, -8)
    es:SetText("Open a boss corpse as master looter, drop an item here, or try a test session.")
    local eTest = W.Button(empty, "Start a test session", 170, 40, "primary")
    eTest:SetPoint("TOP", es, "BOTTOM", -60, -20)
    eTest:SetScript("OnClick", function() CC:StartTest() end)
    local eAdd = W.Button(empty, "Add item", 110, 40, "ghost", "plus")
    eAdd:SetPoint("LEFT", eTest, "RIGHT", 8, 0)
    eAdd:SetScript("OnClick", function() if not addFromCursor() then CC.Print("Pick up an item first, then click Add item.") end end)
    eAdd:SetScript("OnReceiveDrag", addFromCursor)
    empty:EnableMouse(true)
    empty:SetScript("OnReceiveDrag", addFromCursor)
    P.empty = empty

    local acc = 0
    page:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 1 then return end
        acc = 0
        refresh()
    end)

    refresh = function()
        if not page:IsVisible() then return end
        local s, p = CC.session, CC.pending
        local sysName = (s and not s.closed and SYS_NAME[modeOf(s)]) or (CC.SYSTEMS[CC.DB().system] or CC.SYSTEMS.council)[1]
        P.sysPill:Set(sysName, W.Color("sunset"))

        -- raid tools and tonight's reserves sit on top; the session moves down under them
        local band = P.tools:Refresh()
        local foot = P.night:Refresh()
        if band ~= P.band or foot ~= P.foot then
            P.band, P.foot = band, foot
            P.rail:ClearAllPoints(); P.rail:SetPoint("TOPLEFT", 0, -68 - band); P.rail:SetPoint("BOTTOMLEFT", 0, foot)
            P.empty:ClearAllPoints(); P.empty:SetPoint("TOPLEFT", 0, -68 - band); P.empty:SetPoint("BOTTOMRIGHT", 0, foot)
            P.mid:ClearAllPoints(); P.mid:SetPoint("TOPLEFT", P.rail, "TOPRIGHT", 0, 0); P.mid:SetPoint("BOTTOMRIGHT", 0, foot)
        end

        -- pending loot banner
        local showPending = p ~= nil and CC.CanLead()
        P.pending:SetShown(showPending)
        if showPending then
            P.pending.t:SetText(("%d item%s in the loot window%s"):format(#p.links, #p.links == 1 and "" or "s", p.boss and (" · " .. p.boss) or ""))
            P.pending.go:SetLabel((s and not s.closed and CC.AmOwner()) and "Add to session" or "Start council")
        end
        P.cap:ClearAllPoints()
        P.cap:SetPoint("TOPLEFT", 18, showPending and -114 or -16)
        P.items:ClearAllPoints()
        P.items:SetPoint("TOPLEFT", 12, showPending and -134 or -36)
        local trades = #CC.toTrade
        P.trade:SetShown(trades > 0)
        if trades > 0 then
            local text, left = CC.Trade.Summary()
            P.trade.k:SetText(("TO TRADE · %d"):format(trades))
            P.trade.v:SetText(text or "")
            P.trade.k:SetTextColor(W.Color(left and left < 20 * 60 and "coral" or "sunset"))
        end
        P.items:SetPoint("BOTTOMRIGHT", -8, trades > 0 and 76 or 16)

        -- an ended session has gone down into the tonight bar: the page is clear for the next boss
        local hasSession = s ~= nil and not s.closed and #s.items > 0
        P.rail:SetShown(hasSession or showPending or trades > 0)
        P.mid:SetShown(hasSession)
        P.empty:SetShown(not hasSession and not showPending)
        local owner = CC.AmOwner() and s and not s.closed
        P.btnAdd:SetUsable(CC.CanLead())
        P.btnAnnounce:SetUsable(owner and not s.test)
        P.btnEnd:SetUsable(owner)

        if not hasSession then
            P.head.title:SetText("Live session")
            P.head.sub:SetText(showPending and "Loot is waiting - start a council for it" or "No loot on the table")
            P.cap:SetText("")
            P.items:SetData({})
            return
        end

        if not s.items[selItem] then selItem = 1 end
        local it = s.items[selItem]
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        P.head.title:SetText((s.test and "Test session" or (zone or "Live session")) .. (it.boss and it.boss ~= "Test" and (" · " .. it.boss) or ""))
        local online = 0
        for _, n in ipairs(s.council) do if n == CC.Me() or CC.UnitFor(n) then online = online + 1 end end
        P.head.sub:SetText(("Started by %s · %d in group · council %d of %d online%s"):format(s.owner, s.test and 10 or CC.GroupSize(),
            online, #s.council, s.closed and ("  ·  " .. W.Hex("coral") .. "ended|r") or ""))
        P.cap:SetText(("%d ITEM%s · %d AWARDED"):format(#s.items, #s.items == 1 and "" or "S", (function()
            local n = 0; for _, x in ipairs(s.items) do if x.awarded then n = n + 1 end end; return n end)()))
        P.items:SetData(s.items)

        P.bigIcon:SetItem(it.link)
        P.bigName:SetText(CC.ItemName(it.link))
        local _, _, ilvl, loc = CC.ItemInfo(it.link)
        local bis, answered = 0, 0
        for _, c in pairs(it.cands) do
            if c.b then bis = bis + 1 end
            if c.r then answered = answered + 1 end
        end
        local tok = CC.TokenClasses(it.link)
        P.meta:SetText((tok and (W.Hex("epic") .. "Token · " .. tok .. "|r") or CC.SlotName(loc)) .. (ilvl and ilvl > 0 and (" · item level " .. ilvl) or "") .. (bis > 0 and (" · " .. W.Hex("crown") .. "BiS for " .. bis .. "|r") or ""))

        -- the system decides the columns, the facts and the suggested winner
        local mode = modeOf(s)
        if P.mode ~= mode or not P.cols:IsShown() then
            P.mode = mode
            for k, c in pairs(P.colsBy) do c:SetShown(k == mode) end
            P.cols = P.colsBy[mode]
        end
        local Pt = CC.Points
        local ru = s.rules or {}
        P.suggest, P.price, P.why = Pt.Suggest(it, s)
        local myVote = CC.MyVote(it)
        local facts
        if mode == "dkp" then
            local bids = Pt.Bids(it, s)
            local styles = { open = "Open bids", sealed = "Sealed bids", second = "Sealed · second price" }
            facts = {
                { "AUCTION", styles[ru.style] or "Sealed", "text" },
                { "MIN BID", Pt.MinBid(s, it) .. " DKP" .. (it.min and " · item price" or "") .. (ru.zs and " · zero-sum" or ""), it.min and "sunset" or "text" },
                { "TOP BID", bids[1] and (bids[1].bid .. " · " .. bids[1].name) or "None yet", bids[1] and "sunset" or "dim" },
                { "TIME LEFT", "", "sunset" },
            }
        elseif mode == "epgp" then
            local _, il, mod = Pt.GPCost(it.link, ru.scale)
            facts = {
                { "GP COST", it.gp and (CC.FmtPoints(it.gp) .. " GP") or "?", "sunset" },
                { "FORMULA", il and ("ilvl " .. il .. " · " .. (Pt.SLOT_LABEL[mod] or ("× " .. mod))) or "—", "text" },
                { "OFFSPEC", (ru.os or 25) .. "% GP · greed free", "text" },
                { "TIME LEFT", "", "sunset" },
            }
        elseif mode == "sr" then
            local rolls = Pt.Rolls(it)
            local res = it.sr or {}
            facts = {
                { "RESERVED BY", #res > 0 and table.concat(res, ", ") or "Nobody · open roll", #res > 0 and "sunset" or "text" },
                { "ROLLS", #res > 0 and "Reservers only · /roll 100" or "Main spec 100 · off spec 99", "text" },
                { "TOP ROLL", rolls[1] and (rolls[1].roll .. " · " .. rolls[1].name) or "None yet", rolls[1] and "lagoonText" or "dim" },
                { "TIME LEFT", "", "sunset" },
            }
        else
            facts = {
                { "VOTING", (s.anonymous and "Anonymous" or "Open") .. " · " .. #s.council .. " council", "text" },
                { "YOUR VOTE", CC.AmCouncil() and (myVote or "Not cast") or "Not on council", myVote and "lagoonText" or "dim" },
                mode == "hybrid" and { "CHARGE", ru.hc and (ru.hp == "dkp" and "DKP · you set the price" or (it.gp and (CC.FmtPoints(it.gp) .. " GP") or "GP")) or "Nothing", ru.hc and "sunset" or "dim" }
                    or { "ANSWERS", ("%d of %d"):format(answered, s.test and 10 or CC.GroupSize()), "text" },
                { "TIME LEFT", "", "sunset" },
            }
        end
        for i, fct in ipairs(facts) do
            P.facts[i].k:SetText(fct[1]); P.facts[i].v:SetText(fct[2]); P.facts[i].v:SetTextColor(W.Color(fct[3]))
        end
        local left = math.max(0, (it.deadline or 0) - GetTime())
        local tv = P.facts[4].v
        if it.awarded then
            tv:SetFont(W.Font("bold"), 14, ""); tv:SetText("Awarded"); tv:SetTextColor(W.Color("mint")); P.bar:Hide(); P.barBack:Hide()
        elseif left <= 0 or s.closed then
            tv:SetFont(W.Font("bold"), 14, ""); tv:SetText("Answers closed"); tv:SetTextColor(W.Color("dim")); P.bar:Hide(); P.barBack:Hide()
        else
            tv:SetFont(W.Font("mono"), 14, ""); tv:SetText(("%d:%02d"):format(math.floor(left / 60), math.floor(left) % 60))
            tv:SetTextColor(W.Color("sunset"))
            P.bar:Show(); P.barBack:Show()
            P.bar:SetWidth(math.max(1, 96 * left / (s.timeout or 60)))
        end

        if not CC.AmCouncil() then
            P.cands:SetData({})
            P.status:SetText(mode == "dkp" and ("Bids go to " .. s.owner .. ". Yours are in the loot popup.") or "You are not on the council for this session. Your answers go in the loot popup.")
            P.btnAward:SetUsable(false); P.btnDE:SetUsable(false)
            return
        end
        P.cands:SetData(candidates(s, it))

        if it.awarded then
            P.status:SetText(W.Hex("mint") .. "Awarded to " .. it.awarded .. "|r · saved to loot history")
            local canFix = CC.Ledger.CanEdit() and not s.test
            P.btnAward:SetLabel(canFix and "Change winner" or "Awarded")
            P.btnAward:SetUsable(canFix); P.btnDE:SetUsable(false)
        elseif not CC.AmOwner() then
            P.status:SetText("Only " .. s.owner .. " can award. Your votes go to the council.")
            P.btnAward:SetLabel("Award")
            P.btnAward:SetUsable(false); P.btnDE:SetUsable(false)
        else
            -- points systems pick a winner for you; clicking someone else overrules it
            local pick = selCand or P.suggest
            local c = pick and it.cands[pick]
            local cur, cost = pick and CC.AwardCost(selItem, pick)
            local priceText = (cur and cost and cost > 0) and (" · " .. CC.FmtPoints(cost) .. " " .. (cur == "dkp" and "DKP" or "GP")) or ""
            if pick then
                if not selCand and P.why then
                    P.status:SetText(P.why)
                else
                    local label = c and c.r and CC.ResponseInfo(c.r, s) or "no answer"
                    if c and c.r == "BID" then label = "bid " .. (c.bid or "?") end
                    local n = CC.VoteCount(it, pick)
                    local votes = (mode == "council" or mode == "hybrid") and (" · %d vote%s"):format(n, n == 1 and "" or "s") or ""
                    local over = (P.suggest and P.suggest ~= pick) and (" · overrules " .. P.suggest) or ""
                    P.status:SetText(("Selected %s · %s%s%s"):format(pick, label, votes, over))
                end
                P.btnAward:SetLabel("Award to " .. pick .. priceText)
            else
                P.status:SetText(P.why or "Click a player to pick the winner.")
                P.btnAward:SetLabel("Award")
            end
            P.btnAward:SetWidth(math.max(180, math.ceil(P.btnAward.label:GetStringWidth() or 100) + 40))
            P.btnAward:SetUsable(pick ~= nil and not s.closed)
            P.btnDE:SetUsable(not s.closed)
        end
    end
    return refresh
end

CC.RegisterPage("session", "Live session", "session", build)

local function update() CC.Refresh("session") end
CC:On("SESSION", function(fresh)
    if fresh then selItem, selCand = 1, nil end
    if fresh and CC.AmCouncil() then CC.Open("session") else update() end
end)
CC:On("UPDATE", update)
CC:On("ENDED", update)
CC:On("PENDING", update)
CC:On("TRADE", update)
CC:On("AWARDED", function(i)
    local s = CC.session
    if s and i == selItem then
        for k = 1, #s.items do
            local j = ((selItem + k - 1) % #s.items) + 1
            if not s.items[j].awarded then selItem = j; selCand = nil; break end
        end
    end
    update()
end)
