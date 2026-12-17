local _, CC = ...
local W = CC.W
local L = CC.Ledger
local PL = CC.Plans
local SR = CC.Reserve

-- Loot plan: tonight's raid, boss by boss. A strip of bosses in kill order across the top,
-- the picked boss's loot as cards, and "your night" (your wishlist items still to drop) on the right.
local selInst, selBoss
local query, searchBox = "", nil
-- picking a raid or a boss leaves the search
local function clearSearch()
    if query ~= "" then query = ""; if searchBox then searchBox:SetValue("") end end
end
local refresh

-- one redraw for a burst of events (a ledger sync fires hundreds)
local queued
local function upd()
    if queued then return end
    queued = true
    C_Timer.After(0.15, function() queued = nil; CC.Refresh("plan") end)
end

-- items the game hasn't loaded yet: ask for them, and redraw once they arrive
local function want(i) PL.Request(i) end

local function cname(n) return CC.Colored(n, CC.ClassOf(n)) end
local function join(list, max)
    local out = {}
    for k, s in ipairs(list) do
        if k > max then out[#out + 1] = W.Hex("mute") .. "+" .. (#list - max) .. "|r"; break end
        out[#out + 1] = s
    end
    return table.concat(out, "   ")
end
local function claims(int)
    local s = {}
    for _, n in ipairs(int.prio) do s[n] = true end
    for _, e in ipairs(int.wish) do s[e.n] = true end
    for _, e in ipairs(int.tmb) do s[e.n] = true end
    for _, n in ipairs(int.sr) do s[n] = true end
    local c = 0
    for _ in pairs(s) do c = c + 1 end
    return c
end

local function editPrio(i)
    if not L.CanEdit() then CC.Print("Only officers can set loot priorities."); return end
    W.Prompt("Priority · " .. PL.Label(i), "Names in order, comma separated. The first name has priority. Empty clears the list.",
        table.concat(PL.Prio(i), ", "), "Save", function(v) PL.SetPrio(i, L.ParseNames(v)) end)
end

local function importTMB()
    W.Paste("Import That's My BiS",
        "In That's My BiS: Guild › Exports › the character loot CSV (prio and wishlist rows). The item notes CSV works too, for class priorities. Received items are skipped.",
        "Import", function(text)
            local c, err = PL.ImportTMB(text, true)
            if not c then return W.Hex("coral") .. err .. "|r" end
            CC.Print(("That's My BiS: %d priority rows, %d wishlist rows, %d item notes."):format(c.prio, c.wishlist, c.notes))
            return nil
        end)
end

------------------------------------------------------------------------
-- the soft reserves window (opened from "Manage reserves")
------------------------------------------------------------------------
local resWin
local function refreshReserves()
    local f = resWin
    if not (f and f:IsShown()) then return end
    local r = SR.Data()
    local owner, can = SR.IsOwner(), SR.CanRun()
    if r.id then
        f.state:Set(r.locked and "LOCKED" or "OPEN", W.Color(r.locked and "coral" or "mint")); f.state:Show()
        local p, n = SR.Count()
        f.sub:SetText(("Run by %s · %d per player%s · %d player%s, %d item%s. Raiders whisper \"sr [item]\" to %s, or use SR on the Loot plan."):format(
            r.o or "?", r.max or 1, r.zone and (" · " .. r.zone) or "", p, p == 1 and "" or "s", n, n == 1 and "" or "s", r.o or "the leader"))
    else
        f.state:Hide()
        f.sub:SetText("Nobody has opened soft reserves. The raid leader opens them, then raiders reserve with SR on an item card.")
    end
    f.open:SetShown(can); f.open:SetLabel(owner and "New list" or "Open")
    f.lock:SetShown(owner); f.lock:SetLabel(r.locked and "Unlock" or "Lock")
    f.import:SetShown(can)
    f.copy:SetShown(r.id ~= nil); f.close2:SetShown(r.id ~= nil)
    local rows = {}
    for name, ids in pairs(r.list or {}) do rows[#rows + 1] = { name = name, ids = ids } end
    table.sort(rows, function(a, b) return a.name < b.name end)
    f.cap:SetText(r.id and ("RESERVES · " .. #rows) or "")
    f.list:SetData(rows)
    f.empty:SetText(r.id and #rows == 0 and "No reserves yet." or "")
end
local function openReserves()
    if not resWin then
        local f = W.Window("CoconomicsReserves", 460, 520)
        resWin = f
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        local t = W.Text(f, 19, "text", "head"); t:SetPoint("TOPLEFT", 22, -20); t:SetText("Soft reserves")
        f.state = W.Pill(f, 10); f.state:SetPoint("LEFT", t, "RIGHT", 10, 0)
        local x = W.CloseButton(f); x:SetPoint("TOPRIGHT", -12, -12); x:SetScript("OnClick", function() f:Hide() end)
        f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -24, 0)
        f.sub:SetWordWrap(true); f.sub:SetJustifyV("TOP")
        f.open = W.Button(f, "Open", 96, 34, "primary"); f.open:SetPoint("TOPLEFT", 22, -96)
        local function ask() W.Prompt("Soft reserves", "Items each player may reserve (1-5).", "1", "Open", function(v) SR.Open(v) end) end
        f.open:SetScript("OnClick", function()
            if SR.IsOwner() then W.Confirm("New soft reserve list", "Start over? Everyone's reserves are cleared.", "Start over", ask) else ask() end
        end)
        f.lock = W.Button(f, "Lock", 80, 34, "ghost"); f.lock:SetPoint("LEFT", f.open, "RIGHT", 6, 0)
        f.lock:SetScript("OnClick", function() SR.SetLocked(not SR.Data().locked) end)
        f.import = W.Button(f, "Import softres.it", 140, 34, "ghost"); f.import:SetPoint("LEFT", f.lock, "RIGHT", 6, 0)
        f.import:SetScript("OnClick", function()
            W.Paste("Import soft reserves", "softres.it › your raid › CSV export. Reserves are added to the open list.", "Import", function(text)
                local n, p = SR.ImportCSV(text)
                if not n then return W.Hex("coral") .. (p or "Couldn't read that.") .. "|r" end
                CC.Print(("Soft reserves: %d item%s for %d player%s."):format(n, n == 1 and "" or "s", p, p == 1 and "" or "s"))
                return nil
            end)
        end)
        f.cap = W.Text(f, 10, "dim", "bold"); f.cap:SetPoint("TOPLEFT", 24, -146)
        f.list = W.List(f, 36, function(row)
            row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
            row.n = W.Text(row, 12, "text", "bold"); row.n:SetPoint("TOPLEFT", 8, -4); row.n:SetPoint("RIGHT", -34, 0)
            row.i = W.Text(row, 10, "epic"); row.i:SetPoint("TOPLEFT", row.n, "BOTTOMLEFT", 0, -2); row.i:SetPoint("RIGHT", -34, 0)
            row.x = W.CloseButton(row); row.x:SetSize(24, 24); row.x:SetPoint("RIGHT", -4, 0)
            W.LinkHover(row, function(self) return self.link end)
        end, function(row, d)
            row.n:SetText(cname(d.name))
            local labels = {}
            for _, i in ipairs(d.ids) do labels[#labels + 1] = PL.Label(i) end
            row.i:SetText(table.concat(labels, ", "))
            row.link = d.ids[1] and PL.Link(d.ids[1]) or nil
            row.x:SetShown(SR.IsOwner() or d.name == CC.Me())
            row.x:SetScript("OnClick", function() if SR.IsOwner() then SR.Set(d.name, {}) else SR.Send({}) end end)
        end)
        f.list:SetPoint("TOPLEFT", 16, -164); f.list:SetPoint("BOTTOMRIGHT", -16, 66)
        f.empty = W.Text(f, 11, "mute", "body", "CENTER"); f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
        f.copy = W.Button(f, "Copy list", 100, 34, "quiet"); f.copy:SetPoint("BOTTOMLEFT", 22, 18)
        f.copy:SetScript("OnClick", function() W.CopyBox("Soft reserves", SR.Export(), "CSV: Name,ItemId") end)
        f.close2 = W.Button(f, "Close list", 100, 34, "danger"); f.close2:SetPoint("LEFT", f.copy, "RIGHT", 8, 0)
        f.close2:SetScript("OnClick", function() W.Confirm("Close soft reserves", "Forget this soft reserve list on your client?", "Close", function() SR.Close() end) end)
    end
    resWin:Show()
    refreshReserves()
end
CC.OpenReserves = openReserves
CC:On("RESERVE", refreshReserves)

------------------------------------------------------------------------
-- the page
------------------------------------------------------------------------
local function build(page)
    local head = CC.PageHeader(page, "Loot plan", "")
    local share = head:AddRight(W.Button(page, "Share", 80, 36, "ghost"))
    share:SetScript("OnClick", function() PL.Share() end)
    W.Tip(share, "Share with the guild", "Sends priorities and That's My BiS lists to everyone in the guild with Coconomics.")
    local tmb = head:AddRight(W.Button(page, "Import TMB", 110, 36, "ghost"))
    tmb:SetScript("OnClick", importTMB)
    local raidBtn = head:AddRight(W.Button(page, "Raid", 200, 36, "ghost"))
    raidBtn.box:SetFill("deep", 1)
    raidBtn.chev = W.Icon(raidBtn, "down", 14, "dim"); raidBtn.chev:SetPoint("RIGHT", -12, 0)
    raidBtn.label:ClearAllPoints(); raidBtn.label:SetPoint("LEFT", 14, 0); raidBtn.label:SetPoint("RIGHT", -30, 0)
    raidBtn.label:SetJustifyH("LEFT")

    -- the raid menu
    local menu = CreateFrame("Frame", nil, page)
    menu:SetFrameStrata("DIALOG")
    menu:SetSize(260, 300)
    menu:SetPoint("TOPRIGHT", raidBtn, "BOTTOMRIGHT", 0, -6)
    W.Box(menu, "husk", "border", 10, 0.98)
    menu:EnableMouse(true)
    menu:Hide()
    local menuList = W.List(menu, 30, function(row)
        row.hov = W.Box(row, "raise", nil, 7); row.hov:Hide()
        row.t = W.Text(row, 12, "sub", "bold"); row.t:SetPoint("LEFT", 10, 0); row.t:SetPoint("RIGHT", -84, 0)
        row.t:SetWordWrap(false)
        row.k = W.Text(row, 9, "mute", "bold", "RIGHT"); row.k:SetPoint("RIGHT", -10, 0)
        row:SetScript("OnEnter", function(self) self.hov:Show() end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
        row:SetScript("OnClick", function(self) selInst = self.data.name; selBoss = nil; clearSearch(); menu:Hide(); refresh() end)
    end, function(row, x)
        row.t:SetText(x.name)
        row.t:SetTextColor(W.Color(x.name == selInst and "lagoonText" or "sub"))
        row.k:SetText(x.here and "YOU ARE HERE" or ({ forever = "RAID", legacy = "CLASSIC RAID", dungeon = "DUNGEON" })[x.kind] or "")
    end, 2)
    menuList:SetPoint("TOPLEFT", 8, -8); menuList:SetPoint("BOTTOMRIGHT", -8, 8)
    raidBtn:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
    page:HookScript("OnHide", function() menu:Hide() end)

    ------------------------------------------------------------------
    -- the boss strip
    ------------------------------------------------------------------
    local strip = CreateFrame("Frame", nil, page)
    strip:SetPoint("TOPLEFT", 0, -68); strip:SetPoint("TOPRIGHT", 0, -68)
    strip:SetHeight(96)
    if strip.SetClipsChildren then strip:SetClipsChildren(true) end
    local sl = W.Line(strip, "lineSoft"); sl:SetPoint("BOTTOMLEFT"); sl:SetPoint("BOTTOMRIGHT")
    strip.buttons, strip.offset = {}, 0
    strip:EnableMouseWheel(true)
    strip:SetScript("OnMouseWheel", function(self, d) self.offset = math.max(0, self.offset - d); refresh() end)
    local function bossButton(k)
        local b = strip.buttons[k]
        if b then return b end
        b = CreateFrame("Button", nil, strip)
        b:SetHeight(68)
        b.box = W.Box(b, "lagoonDeep", "lagoon", 9)
        b.dot = CreateFrame("Frame", nil, b); b.dot:SetSize(26, 26); b.dot:SetPoint("LEFT", 10, 0)
        b.dot.box = W.Box(b.dot, "shell", "border", 13)
        b.dot.t = W.Text(b.dot, 12, "sub", "mono", "CENTER"); b.dot.t:SetPoint("CENTER", 0, 0)
        b.dot.check = W.Icon(b.dot, "tick", 14, "mute"); b.dot.check:SetPoint("CENTER")
        b.name = W.Text(b, 13, "text", "bold"); b.name:SetPoint("TOPLEFT", b.dot, "TOPRIGHT", 10, 1); b.name:SetPoint("RIGHT", -8, 0)
        b.name:SetWordWrap(false)
        b.state = W.Text(b, 11, "mute", "bold"); b.state:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -4); b.state:SetPoint("RIGHT", -8, 0)
        b:SetScript("OnClick", function(self) selBoss = self.boss; clearSearch(); refresh() end)
        b:SetScript("OnEnter", function(self)
            if not self.on then self.box:Show(); self.box:SetFill("raise", 1); self.box:SetBorder(0, 0, 0, 0) end
            if self.full then GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText(self.full, 1, 1, 1); GameTooltip:Show() end
        end)
        b:SetScript("OnLeave", function(self) if not self.on then self.box:Hide() end; GameTooltip:Hide() end)
        strip.buttons[k] = b
        return b
    end

    ------------------------------------------------------------------
    -- right: your night
    ------------------------------------------------------------------
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -164); aside:SetPoint("BOTTOMRIGHT", 0, 0)
    aside:SetWidth(272)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local yt = W.Text(aside, 17, "text", "head"); yt:SetPoint("TOPLEFT", 18, -18); yt:SetText("Your night")
    local ys = W.Text(aside, 11, "dim"); ys:SetPoint("TOPLEFT", yt, "BOTTOMLEFT", 0, -6); ys:SetPoint("RIGHT", -16, 0)
    ys:SetWordWrap(true); ys:SetJustifyV("TOP")
    ys:SetText("Your wishlist items still to drop tonight, in kill order.")
    local mine = W.List(aside, 52, function(row)
        row.box = W.Box(row, "shell", "line", 8)
        row.rank = W.Text(row, 13, "crown", "mono"); row.rank:SetPoint("LEFT", 10, 0); row.rank:SetWidth(28)
        row.n = W.Text(row, 12, "epic", "bold"); row.n:SetPoint("TOPLEFT", row.rank, "TOPRIGHT", 4, 8); row.n:SetPoint("RIGHT", -8, 0)
        row.n:SetWordWrap(false)
        row.w = W.Text(row, 10, "mute"); row.w:SetPoint("TOPLEFT", row.n, "BOTTOMLEFT", 0, -4); row.w:SetPoint("RIGHT", -8, 0)
        row.w:SetWordWrap(false)
        row:SetScript("OnClick", function(self) selInst = self.data.inst; selBoss = self.data.boss; clearSearch(); refresh() end)
        row.getLink = function(self) return PL.Link(self.data.id) end
        row:SetScript("OnEnter", function(self) self.box:SetFill("raise", 1) end)
        row:SetScript("OnLeave", function(self) self.box:SetFill("shell", 1) end)
    end, function(row, d)
        row.rank:SetText("#" .. d.rank)
        row.n:SetText(PL.Label(d.id))
        row.w:SetText(d.where)
    end, 6)
    mine:SetPoint("TOPLEFT", 14, -70); mine:SetPoint("BOTTOMRIGHT", -14, 168)
    local mineEmpty = W.Text(aside, 11, "mute", "body", "CENTER")
    mineEmpty:SetPoint("TOPLEFT", mine, "TOPLEFT", 6, -10); mineEmpty:SetPoint("RIGHT", -20, 0); mineEmpty:SetWordWrap(true)

    local res = CreateFrame("Frame", nil, aside)
    res:SetPoint("BOTTOMLEFT", 14, 16); res:SetPoint("BOTTOMRIGHT", -14, 16)
    res:SetHeight(138)
    W.Box(res, "shell", "border", 10)
    local rc = W.Text(res, 10, "dim", "bold"); rc:SetPoint("TOPLEFT", 12, -14); rc:SetText("SOFT RESERVES")
    local rp = W.Pill(res, 9); rp:SetPoint("TOPRIGHT", -10, -10)
    local rt = W.Text(res, 11, "sub"); rt:SetPoint("TOPLEFT", 12, -36); rt:SetPoint("RIGHT", -12, 0)
    rt:SetWordWrap(true); rt:SetJustifyV("TOP")
    local manage = W.Button(res, "Manage reserves", 100, 34, "quiet")
    manage:SetPoint("BOTTOMLEFT", 10, 10); manage:SetPoint("BOTTOMRIGHT", -10, 10)
    manage:SetScript("OnClick", openReserves)

    ------------------------------------------------------------------
    -- the boss's loot, as cards two to a row
    ------------------------------------------------------------------
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", 0, -164); body:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", 0, 0)
    local tag = W.Pill(body, 10); tag:SetPoint("TOPLEFT", 24, -22)
    local bn = W.Text(body, 20, "text", "head"); bn:SetPoint("LEFT", tag, "RIGHT", 12, 0)
    local bsub = W.Text(body, 11, "dim"); bsub:SetPoint("LEFT", bn, "RIGHT", 12, 0)
    bsub:SetWordWrap(false)

    local function makeCard(parent)
        local c = CreateFrame("Button", nil, parent)
        c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        c.box = W.Box(c, "shell", "line", 8)
        c.icon = W.ItemIcon(c, 30); c.icon:SetPoint("TOPLEFT", 10, -9)
        c.star = W.IconButton(c, "star", 26); c.star:SetPoint("TOPRIGHT", -8, -9)
        W.Tip(c.star, "My wishlist", "The council sees your rank when this drops.")
        c.sr = W.Button(c, "SR", 34, 26, "quiet"); c.sr.fontSize = 10; c.sr:SetPoint("RIGHT", c.star, "LEFT", -4, 0)
        W.Tip(c.sr, "Soft reserve", "Reserve this item for tonight.")
        c.name = W.Text(c, 12, "epic", "bold"); c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, -1); c.name:SetPoint("RIGHT", c.sr, "LEFT", -6, 0)
        c.name:SetWordWrap(false)
        c.meta = W.Text(c, 10, "mute"); c.meta:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3); c.meta:SetPoint("RIGHT", c.sr, "LEFT", -6, 0)
        c.meta:SetWordWrap(false)
        c.rows = {}
        for k, def in ipairs({ { "PRIORITY", "lagoonText" }, { "WISHLISTS", "crown" }, { "RESERVED", "sunset" } }) do
            local lab = W.Text(c, 9, def[2], "bold"); lab:SetPoint("TOPLEFT", 10, -47 - (k - 1) * 16); lab:SetText(def[1])
            local v = W.Text(c, 11, "text"); v:SetPoint("LEFT", lab, "LEFT", 68, 0); v:SetPoint("RIGHT", c, "RIGHT", -10, 0)
            v:SetWordWrap(false)
            c.rows[k] = v
        end
        c:SetScript("OnEnter", function(self)
            local d = self.data
            if not d then return end
            self.box:SetFill("raise", 1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(PL.Link(d.id))
            local int = d.int
            if int.note then GameTooltip:AddLine(" "); GameTooltip:AddLine("Priority note: " .. int.note, 0.37, 0.83, 0.76, true) end
            if #int.tmb > 0 then
                local t = {}
                for _, e in ipairs(int.tmb) do t[#t + 1] = e.n .. (e.os and " (OS)" or "") end
                GameTooltip:AddLine("That's My BiS wishlists: " .. table.concat(t, ", "), 0.85, 0.8, 0.71, true)
            end
            if L.CanEdit() then GameTooltip:AddLine(" "); GameTooltip:AddLine("Right-click: priority list · Shift+right-click: price", 0.6, 0.54, 0.44) end
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function(self) self.box:SetFill("shell", 1); GameTooltip:Hide() end)
        c:SetScript("OnClick", function(self, button)
            local d = self.data
            if not d then return end
            if button == "RightButton" then
                if IsShiftKeyDown() then PL.EditPrice(PL.Link(d.id)) else editPrio(d.id) end
            else
                W.TryLink(PL.Link(d.id))
            end
        end)
        return c
    end
    local function fillCard(c, d)
        c.data = d
        if not d then c:Hide(); return end
        c:Show()
        local link = PL.Link(d.id)
        local int = d.int
        local _, q, ilvl, loc = CC.ItemInfo(link)
        if not q then want(d.id) end
        c.icon:SetItem(link)
        c.name:SetText(q and PL.Label(d.id) or (W.Hex("mute") .. "Loading item " .. d.id .. "…|r"))
        local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if qc then c.name:SetTextColor(qc.r, qc.g, qc.b) else c.name:SetTextColor(W.Color("epic")) end
        local gp, _, _, over = CC.Points.GPCost(link)
        local o = int.override
        local meta = {}
        if loc and loc ~= "" then meta[#meta + 1] = CC.SlotName(loc) end
        if ilvl and ilvl > 0 then meta[#meta + 1] = "ilvl " .. ilvl end
        if gp then meta[#meta + 1] = (over and W.Hex("sunset") or "") .. CC.FmtPoints(gp) .. " GP" .. (over and "|r" or "") end
        if o and o.min then meta[#meta + 1] = W.Hex("sunset") .. "min bid " .. o.min .. "|r" end
        if int.note then meta[#meta + 1] = W.Hex("lagoonText") .. int.note .. "|r" end
        if d.seen then meta[#meta + 1] = W.Hex("mint") .. "seen dropping|r" end
        if d.boss then table.insert(meta, 1, W.Hex("sub") .. d.boss .. "|r") end
        c.meta:SetText(table.concat(meta, " · "))
        local p = {}
        for k, n in ipairs(int.prio) do p[#p + 1] = W.Hex("mute") .. k .. ".|r " .. cname(n) end
        c.rows[1]:SetText(#p > 0 and join(p, 3) or (W.Hex("mute") .. "Open roll|r"))
        local w, named = {}, {}
        for _, e in ipairs(int.wish) do
            if not named[e.n:lower()] then named[e.n:lower()] = true; w[#w + 1] = cname(e.n) .. W.Hex("mute") .. " #" .. e.r .. "|r" end
        end
        for _, e in ipairs(int.tmb) do
            if not named[e.n:lower()] then named[e.n:lower()] = true; w[#w + 1] = cname(e.n) .. W.Hex("mute") .. " TMB " .. e.o .. "|r" end
        end
        c.rows[2]:SetText(#w > 0 and join(w, 3) or (W.Hex("mute") .. "Nobody|r"))
        local r = {}
        for _, n in ipairs(int.sr) do r[#r + 1] = cname(n) end
        c.rows[3]:SetText(#r > 0 and join(r, 3) or (W.Hex("mute") .. "Nobody|r"))
        -- contested items get a warmer edge
        if claims(int) >= 2 then c.box:SetBorder(0.29, 0.23, 0.13, 1) else c.box:SetBorder("line", 1) end
        c.star:SetOn(int.mine ~= nil)
        c.star:SetIcon(int.mine and "star-fill" or "star")
        c.star:SetScript("OnClick", function() PL.WishToggle(d.id) end)
        local mineSR = false
        for _, n in ipairs(int.sr) do if n == CC.Me() then mineSR = true end end
        c.sr:SetShown((SR.Active() and not SR.Data().locked) or mineSR)
        c.sr:SetOn(mineSR)
        c.sr:SetScript("OnClick", function() SR.Toggle(d.id) end)
    end

    local CARD_H, GAP = 98, 8
    local grid = W.List(body, CARD_H, function(row)
        row:EnableMouse(false)
        row.a = makeCard(row); row.b = makeCard(row)
        row.a:SetPoint("TOPLEFT"); row.a:SetPoint("BOTTOMLEFT")
        row.b:SetPoint("TOPRIGHT"); row.b:SetPoint("BOTTOMRIGHT")
        row:SetScript("OnSizeChanged", function(self, w)
            local half = ((w or self:GetWidth() or 700) - GAP) / 2
            self.a:SetWidth(half); self.b:SetWidth(half)
        end)
    end, function(row, pair)
        local half = ((row:GetWidth() or 700) - GAP) / 2
        row.a:SetWidth(half); row.b:SetWidth(half)
        fillCard(row.a, pair[1]); fillCard(row.b, pair[2])
    end, GAP)
    grid:SetPoint("TOPLEFT", 24, -80); grid:SetPoint("BOTTOMRIGHT", -18, 16)   -- below the search box and its hint line
    local empty = W.Text(body, 12, "mute", "body", "CENTER")
    empty:SetPoint("TOPLEFT", grid, "TOPLEFT", 20, -40); empty:SetPoint("RIGHT", grid, "RIGHT", -20, 0); empty:SetWordWrap(true)
    -- search every raid's loot by item, boss or player
    local search = W.Input(body, 200, "Search items, bosses, players", nil, function(t)
        query = CC.Trim(t or ""):lower()
        refresh()
    end)
    search:SetPoint("TOPRIGHT", -18, -16)
    searchBox = search
    W.Tip(search, "Search the loot plan", "Item names, bosses, and players on a priority list, a wishlist or a reserve, in every raid. Empty it to go back to the boss.")
    local hint = W.Text(body, 10, "mute", "body", "RIGHT"); hint:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 0, -4)
    bsub:SetPoint("RIGHT", search, "LEFT", -12, 0)

    refresh = function()
        if not page:IsVisible() then return end
        local insts = PL.Instances()
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        if not selInst or not PL.Find(selInst) then
            selInst = (PL.Find(zone) and zone) or (insts[1] and insts[1].name)
        end
        if strip.inst ~= selInst then strip.inst = selInst; strip.offset = 0 end
        local x = PL.Find(selInst)
        local here = x and zone == x.name
        local mrows = {}
        for _, inst in ipairs(insts) do mrows[#mrows + 1] = { name = inst.name, kind = inst.kind, here = inst.name == zone } end
        local ordered = {}
        for _, m in ipairs(mrows) do if m.here then ordered[#ordered + 1] = m end end
        for _, m in ipairs(mrows) do if not m.here then ordered[#ordered + 1] = m end end
        menuList:SetData(ordered)
        menu:SetHeight(math.min(360, #ordered * 32 + 18))
        raidBtn:SetLabel(x and x.name or "No loot tables")

        -- killed tonight, and the next boss
        local dead = {}
        for _, b in ipairs(CC.RaidNight.Tonight().bosses or {}) do dead[(b.name or ""):lower()] = b.t end
        local nb = x and PL.NextBoss(x, dead)
        local killed = 0
        if x then for _, b in ipairs(x.bosses) do if dead[b.name:lower()] then killed = killed + 1 end end end
        if x and (not selBoss or not x.byBoss[selBoss]) then selBoss = nb and nb.name or (x.bosses[1] and x.bosses[1].name) end
        head.sub:SetText(x and (("%s · %s · %d of %d down"):format(x.name, here and "tonight" or "planning ahead", killed, #x.bosses)) or "No loot tables yet")

        -- the strip
        local bosses = x and x.bosses or {}
        local avail = (strip:GetWidth() or 1000) - 48
        local bw = math.max(116, avail / math.max(1, #bosses))
        local fit = math.max(1, math.floor((avail + 1) / bw))
        strip.offset = math.max(0, math.min(strip.offset, #bosses - fit))
        for k, b in ipairs(bosses) do
            local btn = bossButton(k)
            local slot = k - strip.offset
            btn:SetShown(slot >= 1 and slot <= fit)
            btn:ClearAllPoints(); btn:SetPoint("LEFT", strip, "LEFT", 24 + (slot - 1) * bw, -2); btn:SetWidth(bw - 6)
            local isDead, isNext = dead[b.name:lower()] ~= nil, (nb == b and here)
            btn.boss, btn.full = b.name, b.name
            btn.on = b.name == selBoss
            if btn.on then btn.box:Show(); btn.box:SetFill("lagoonDeep", 1); btn.box:SetBorder("lagoon", 1) else btn.box:Hide() end
            btn.name:SetText(b.name)
            btn.name:SetTextColor(W.Color(isDead and "mute" or "text"))
            btn.state:SetText(isDead and ("Killed " .. date("%H:%M", dead[b.name:lower()])) or (isNext and "Next" or (#b.items .. " items")))
            btn.state:SetTextColor(W.Color(isNext and "sunset" or (isDead and "mute" or "dim")))
            btn.dot.t:SetText(isDead and "" or tostring(k))
            btn.dot.check:SetShown(isDead)
            if isNext then btn.dot.box:SetFill("sunset", 1); btn.dot.box:SetBorder(0, 0, 0, 0); btn.dot.t:SetTextColor(W.Color("husk"))
            else btn.dot.box:SetFill(isDead and "raise" or "shell", 1); btn.dot.box:SetBorder("border", 1); btn.dot.t:SetTextColor(W.Color("sub")) end
        end
        for k = #bosses + 1, #strip.buttons do strip.buttons[k]:Hide() end

        -- the picked boss
        local boss = x and x.byBoss[selBoss]
        local bossDead = boss and dead[boss.name:lower()] ~= nil
        local bossNext = boss and nb == boss and here
        if boss then
            tag:Show()
            tag:Set(bossNext and "NEXT UP" or (bossDead and "KILLED" or (here and "LATER" or "BOSS")), W.Color(bossNext and "sunset" or (bossDead and "mute" or "dim")))
        else tag:Hide() end
        bn:SetText(boss and boss.name or "")
        local cards, wanted, seen = {}, 0, 0
        if query ~= "" then
            -- every raid, every boss: items whose name, boss or interested players match
            local found = {}
            for _, inst in ipairs(insts) do
                for _, b in ipairs(inst.bosses) do
                    local bossHit = b.name:lower():find(query, 1, true) ~= nil
                    for _, i in ipairs(b.items) do
                        if not found[i] then
                            local hit = bossHit
                            local name = CC.ItemInfo(PL.Link(i))
                            if not name then want(i) end
                            if not hit and name and name:lower():find(query, 1, true) then hit = true end
                            local int = PL.Interest(i)
                            if not hit then
                                for _, list in ipairs({ int.prio, int.sr }) do
                                    for _, n in ipairs(list) do if n:lower():find(query, 1, true) then hit = true end end
                                end
                                for _, list in ipairs({ int.wish, int.tmb }) do
                                    for _, e in ipairs(list) do if e.n:lower():find(query, 1, true) then hit = true end end
                                end
                            end
                            if hit then
                                found[i] = true
                                if claims(int) > 0 then wanted = wanted + 1 end
                                cards[#cards + 1] = { id = i, int = int, seen = b.src and b.src[i] == "seen", boss = b.name .. (#insts > 1 and (" · " .. inst.name) or "") }
                            end
                        end
                    end
                end
            end
            tag:Hide()
            bn:SetText("Search")
            bsub:SetText(("%d item%s for \"%s\"%s"):format(#cards, #cards == 1 and "" or "s", query, wanted > 0 and (" · " .. wanted .. " with a plan") or ""))
        else
            for _, i in ipairs(boss and boss.items or {}) do
                local int = PL.Interest(i)
                if claims(int) > 0 then wanted = wanted + 1 end
                local isSeen = boss.src and boss.src[i] == "seen"
                if isSeen then seen = seen + 1 end
                cards[#cards + 1] = { id = i, int = int, seen = isSeen }
            end
            bsub:SetText(boss and (("%d item%s · %d with a plan%s"):format(#cards, #cards == 1 and "" or "s", wanted,
                seen > 0 and (" · " .. seen .. " seen dropping") or "")) or "")
        end
        local rows2 = {}
        for k = 1, #cards, 2 do rows2[#rows2 + 1] = { cards[k], cards[k + 1] } end
        grid:SetData(rows2)
        empty:SetText(not x and "No loot tables yet. They come from FojjiCore's Codex and Dungeon Journal, and from loot Coconomics sees in sessions."
            or (#cards == 0 and query ~= "" and "Nothing matches. Items still loading are found once the game has them, so try again in a moment.")
            or (#cards == 0 and "No loot known for this boss yet. Coconomics learns it the first time it drops, from anyone in the guild with the addon, and shares it with everyone." or ""))
        hint:SetText(L.CanEdit() and "Right-click a card: priority · Shift+right-click: price" or "")

        -- your night: my wishlist items still to drop here, in kill order
        local list, listed = {}, {}
        if x then
            for _, b in ipairs(x.bosses) do
                if not dead[b.name:lower()] then
                    for _, i in ipairs(b.items) do
                        local rank = not listed[i] and PL.MyRank(i)
                        if rank then
                            listed[i] = true
                            local pr = PL.PrioRank(i, CC.Me())
                            local stake = pr == 1 and "you have priority" or (pr and ("priority #" .. pr) or "no priority set")
                            list[#list + 1] = { id = i, rank = rank, inst = x.name, boss = b.name,
                                where = b.name .. ((nb == b and here) and " · next" or "") .. " · " .. stake }
                        end
                    end
                end
            end
        end
        mine:SetData(list)
        mineEmpty:SetText(#list == 0 and "Nothing on your wishlist drops here. Star an item to add it." or "")

        -- soft reserves: only for guilds that use them, or while a list is open
        local showSR = CC.DB().system == "sr" or SR.Active()
        res:SetShown(showSR)
        mine:ClearAllPoints(); mine:SetPoint("TOPLEFT", 14, -70); mine:SetPoint("BOTTOMRIGHT", -14, showSR and 168 or 16)
        local r = SR.Data()
        if r.id then
            rp:Set(r.locked and "LOCKED" or "OPEN", W.Color(r.locked and "coral" or "mint")); rp:Show()
            local players = SR.Count()
            local my = {}
            for _, i in ipairs(SR.Mine()) do my[#my + 1] = W.Hex("epic") .. PL.Label(i) .. "|r" end
            rt:SetText(("%d per player · %d reserved. Yours: %s"):format(r.max or 1, players, #my > 0 and table.concat(my, ", ") or (W.Hex("mute") .. "none yet|r")))
        else
            rp:Hide()
            rt:SetText("Not open. The raid leader opens soft reserves from here.")
        end
        manage:SetLabel((SR.CanRun() and not r.id) and "Open soft reserves" or "Manage reserves")
        share:SetUsable(L.CanEdit())
        tmb:SetUsable(L.CanEdit())
    end
    page.refresh = refresh
    return refresh
end

CC.RegisterPage("plan", "Loot plan", "plan", build)
CC:On("PLANS", upd)
CC:On("ITEMS", upd)
CC:On("SYSTEM", upd)
CC:On("WISH", upd)
CC:On("RESERVE", upd)
CC:On("RAIDNIGHT", upd)
CC:On("LEDGER", upd)

-- /coco plan <text>: open the loot plan searching for it
function CC.PlanSearch(text)
    CC.Open("plan")
    query = CC.Trim(text or ""):lower()
    if searchBox then searchBox:SetValue(query) end
    if refresh then refresh() end
end
