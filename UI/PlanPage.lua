local _, CC = ...
local W = CC.W
local L = CC.Ledger
local PL = CC.Plans
local SR = CC.Reserve

-- Loot plan: the raid's bosses on the left, each boss's loot as compact rows with who reserved it
-- (and their SR+ bonus), wishlists and priority; a Raiders tab lists each raider's reserve and SR+.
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

-- import a BiS plan from FojjiCore's BiS Manager onto my wishlist
local bisWin
local function openBiS()
    local plans = PL.FojjiBiS()
    if not plans then CC.Print("FojjiCore BiS Manager isn't loaded."); return end
    if not bisWin then
        local f = W.Window("ZugnomicsBiSImport", 480, 460)
        bisWin = f
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        local t = W.Text(f, 19, "text", "head"); t:SetPoint("TOPLEFT", 22, -20); t:SetText("Import BiS from FojjiCore")
        local x = W.CloseButton(f); x:SetPoint("TOPRIGHT", -12, -12); x:SetScript("OnClick", function() f:Hide() end)
        f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -24, 0)
        f.sub:SetWordWrap(true); f.sub:SetJustifyH("LEFT")
        f.sub:SetText("Pick one of your BiS plans. The items from Barrow Deeps, Hyjal and Onyxia go on your wishlist in slot order; items from dungeons, crafting and vendors are left out.")
        f.rep = W.Switch(f); f.rep:SetPoint("BOTTOMLEFT", 22, 22); f.rep:SetValue(false)
        local rl = W.Text(f, 12, "sub"); rl:SetPoint("LEFT", f.rep, "RIGHT", 10, 0); rl:SetText("Replace my wishlist (otherwise added after it)")
        f.list = W.List(f, 52, function(row)
            row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
            row.n = W.Text(row, 13, "text", "bold"); row.n:SetPoint("TOPLEFT", 8, -8); row.n:SetPoint("RIGHT", -110, 0); row.n:SetWordWrap(false)
            row.d = W.Text(row, 11, "dim"); row.d:SetPoint("TOPLEFT", row.n, "BOTTOMLEFT", 0, -4); row.d:SetPoint("RIGHT", -110, 0); row.d:SetWordWrap(false)
            row.go = W.Button(row, "Import", 90, 32, "primary"); row.go:SetPoint("RIGHT", -6, 0)
        end, function(row, d)
            row.n:SetText(d.name .. (d.active and (W.Hex("mint") .. "  active|r") or ""))
            row.d:SetText(("%s%s · %d of %d item%s drop in raids"):format(d.spec or "", d.phase > 1 and (" · phase " .. d.phase) or "",
                #d.ids, d.total, d.total == 1 and "" or "s"))
            row.go:SetUsable(#d.ids > 0)
            row.go:SetScript("OnClick", function()
                if #d.ids == 0 then return end
                local function go()
                    local added, had, full = PL.ImportBiS(d, bisWin.rep.value)
                    CC.Print(("BiS \"%s\": %d item%s added to your wishlist%s%s."):format(d.name, added, added == 1 and "" or "s",
                        had > 0 and (", " .. had .. " already on it") or "", full > 0 and (", " .. full .. " left out (wishlist is full at 40)") or ""))
                    bisWin:Hide()
                end
                if bisWin.rep.value and #PL.MyWish() > 0 then
                    W.Confirm("Replace wishlist", "Your wishlist is cleared and replaced by \"" .. d.name .. "\".", "Replace", go)
                else go() end
            end)
        end)
        f.list:SetPoint("TOPLEFT", 16, -92); f.list:SetPoint("BOTTOMRIGHT", -16, 60)
        f.empty = W.Text(f, 12, "mute", "body", "CENTER"); f.empty:SetPoint("TOP", f.list, "TOP", 0, -30); f.empty:SetWidth(400)
    end
    bisWin.list:SetData(plans)
    bisWin.empty:SetText(#plans == 0 and "You have no BiS plans in FojjiCore yet. Make one in FojjiCore's BiS Manager, then come back." or "")
    bisWin:Show()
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
        local f = W.Window("ZugnomicsReserves", 460, 520)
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
-- the page: a Bosses tab (boss list, then one compact row per item) and a Raiders tab
-- (one row per raider: tonight's reserve, SR+ so far, and their wishlist)
------------------------------------------------------------------------
local tab, filter = "bosses", "all"
local SRP = CC.SRPlus

-- reserves on an item, with SR+ bonuses: "Rafa +20   Mira"
local function reserveText(i, int, max)
    local out = {}
    for _, n in ipairs(int.sr) do
        local b = SRP and SRP.Bonus(n, i) or 0
        out[#out + 1] = cname(n) .. (b > 0 and (W.Hex("mint") .. " +" .. b .. "|r") or "")
    end
    return #out > 0 and join(out, max or 3) or (W.Hex("mute") .. "Nobody|r")
end
-- reserves for an instance's next raid: the open soft reserve list, else the reserves on the
-- next posted raid in Sign-ups for that instance
local function reservesFor(x)
    local map = {}
    if SR.Active() then for name, ids in pairs(SR.Data().list or {}) do map[name] = ids end return map, "list" end
    local SU = CC.SignUps
    local night
    for _, e in ipairs(SU.List()) do
        if not e.past and x and PL.Find(e.title) == x then night = e; break end
    end
    if night then for name, ids in pairs(SU.Reserves(night)) do map[name] = ids end end
    return map, night and "signups" or nil, night
end

local function build(page)
    local U = {}   -- the page's widgets (a table keeps refresh under Lua's upvalue limit)
    local head = CC.PageHeader(page, "Loot plan", " ")
    U.head = head
    local share = head:AddRight(W.Button(page, "Share", 80, 36, "ghost"))
    share:SetScript("OnClick", function() PL.Share() end)
    W.Tip(share, "Share with the guild", "Sends priorities and That's My BiS lists to everyone in the guild with Zugnomics.")
    U.share = share
    local tmb = head:AddRight(W.Button(page, "Import TMB", 110, 36, "ghost"))
    tmb:SetScript("OnClick", importTMB)
    U.tmb = tmb
    local bis = head:AddRight(W.Button(page, "Import BiS", 110, 36, "ghost"))
    bis:SetScript("OnClick", openBiS)
    W.Tip(bis, "Import BiS from FojjiCore", "Puts the raid items from one of your FojjiCore BiS plans on your wishlist.")
    U.bis = bis
    local raidBtn = head:AddRight(W.Button(page, "Raid", 200, 36, "ghost"))
    raidBtn.box:SetFill("deep", 1)
    raidBtn.chev = W.Icon(raidBtn, "down", 14, "dim"); raidBtn.chev:SetPoint("RIGHT", -12, 0)
    raidBtn.label:ClearAllPoints(); raidBtn.label:SetPoint("LEFT", 14, 0); raidBtn.label:SetPoint("RIGHT", -30, 0)
    raidBtn.label:SetJustifyH("LEFT")
    U.raidBtn = raidBtn
    U.tabs = head:AddRight(W.Segmented(page, { { "bosses", "Bosses" }, { "raiders", "Raiders" } }, function(k) tab = k; refresh() end, 36), 16)

    -- the raid menu
    local menu = CreateFrame("Frame", nil, page)
    menu:SetFrameStrata("DIALOG")
    menu:SetSize(260, 300)
    menu:SetPoint("TOPRIGHT", raidBtn, "BOTTOMRIGHT", 0, -6)
    W.Box(menu, "husk", "border", 10, 0.98)
    menu:EnableMouse(true)
    menu:Hide()
    U.menu = menu
    U.menuList = W.List(menu, 30, function(row)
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
        row.k:SetText(x.here and "YOU ARE HERE" or "RAID")
    end, 2)
    U.menuList:SetPoint("TOPLEFT", 8, -8); U.menuList:SetPoint("BOTTOMRIGHT", -8, 8)
    raidBtn:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
    page:HookScript("OnHide", function() menu:Hide() end)

    ------------------------------------------------------------------
    -- left: bosses, what to show, search, soft reserves
    ------------------------------------------------------------------
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 0, -68); left:SetPoint("BOTTOMLEFT", 0, 0); left:SetWidth(232)
    W.Fill(left, "deep", 0.6)
    local ll = W.Line(left, "line", true); ll:SetPoint("TOPRIGHT"); ll:SetPoint("BOTTOMRIGHT")
    U.left = left
    U.search = W.Input(left, 200, "Search items, players", nil, function(t) query = CC.Trim(t or ""):lower(); refresh() end)
    U.search:SetPoint("TOPLEFT", 16, -16)
    searchBox = U.search
    W.Tip(U.search, "Search", "Item names, bosses, and players with a priority, wishlist or reserve, in every raid.")
    U.filter = W.Segmented(left, { { "all", "All" }, { "reserved", "Reserved" }, { "mine", "Mine" } }, function(k) filter = k; refresh() end, 30)
    U.filter:SetPoint("TOPLEFT", U.search, "BOTTOMLEFT", 0, -8)
    W.Tip(U.filter, "Show", "All items, only reserved ones, or the ones on your wishlist or reserve.")
    U.bossCap = W.Text(left, 10, "dim", "bold"); U.bossCap:SetPoint("TOPLEFT", 18, -100); U.bossCap:SetText("BOSSES")
    U.bosses = W.List(left, 40, function(row)
        row.box = W.Box(row, "lagoonDeep", "lagoon", 8); row.box:Hide()
        row.hov = W.Box(row, "raise", nil, 8); row.hov:Hide()
        row.dot = CreateFrame("Frame", nil, row); row.dot:SetSize(22, 22); row.dot:SetPoint("LEFT", 8, 0)
        row.dot.box = W.Box(row.dot, "shell", "border", 11)
        row.dot.t = W.Text(row.dot, 11, "sub", "mono", "CENTER"); row.dot.t:SetPoint("CENTER", 0, 0)
        row.dot.check = W.Icon(row.dot, "tick", 12, "mute"); row.dot.check:SetPoint("CENTER")
        row.n = W.Text(row, 12, "text", "bold"); row.n:SetPoint("TOPLEFT", row.dot, "TOPRIGHT", 8, 2); row.n:SetPoint("RIGHT", -8, 0); row.n:SetWordWrap(false)
        row.s = W.Text(row, 10, "mute", "bold"); row.s:SetPoint("TOPLEFT", row.n, "BOTTOMLEFT", 0, -2); row.s:SetPoint("RIGHT", -8, 0); row.s:SetWordWrap(false)
        row:SetScript("OnClick", function(self) selBoss = self.data.name; clearSearch(); refresh() end)
        row:SetScript("OnEnter", function(self) if not self.on then self.hov:Show() end end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
    end, function(row, d)
        row.on = d.name == selBoss and query == ""
        if row.on then row.box:Show() else row.box:Hide() end
        row.n:SetText(d.name); row.n:SetTextColor(W.Color(d.dead and "mute" or "text"))
        row.s:SetText(d.state); row.s:SetTextColor(W.Color(d.next and "sunset" or (d.dead and "mute" or "dim")))
        row.dot.t:SetText(d.dead and "" or tostring(d.k)); row.dot.check:SetShown(d.dead)
        if d.next then row.dot.box:SetFill("sunset", 1); row.dot.box:SetBorder(0, 0, 0, 0); row.dot.t:SetTextColor(W.Color("husk"))
        else row.dot.box:SetFill(d.dead and "raise" or "shell", 1); row.dot.box:SetBorder("border", 1); row.dot.t:SetTextColor(W.Color("sub")) end
    end, 3)
    U.bosses:SetPoint("TOPLEFT", 10, -118); U.bosses:SetPoint("BOTTOMRIGHT", -10, 150)

    -- soft reserves at the bottom
    local res = CreateFrame("Frame", nil, left)
    res:SetPoint("BOTTOMLEFT", 12, 14); res:SetPoint("BOTTOMRIGHT", -12, 14); res:SetHeight(124)
    W.Box(res, "shell", "border", 10)
    U.res = res
    U.rc = W.Text(res, 10, "dim", "bold"); U.rc:SetPoint("TOPLEFT", 12, -12)
    U.rp = W.Pill(res, 9); U.rp:SetPoint("TOPRIGHT", -10, -9)
    U.rt = W.Text(res, 11, "sub"); U.rt:SetPoint("TOPLEFT", 12, -32); U.rt:SetPoint("RIGHT", -12, 0)
    U.rt:SetWordWrap(true); U.rt:SetJustifyV("TOP"); U.rt:SetHeight(44)
    U.manage = W.Button(res, "Manage reserves", 100, 30, "quiet")
    U.manage:SetPoint("BOTTOMLEFT", 10, 10); U.manage:SetPoint("BOTTOMRIGHT", -10, 10)
    U.manage:SetScript("OnClick", openReserves)

    ------------------------------------------------------------------
    -- the item table
    ------------------------------------------------------------------
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0); body:SetPoint("BOTTOMRIGHT", 0, 0)
    U.body = body
    U.tag = W.Pill(body, 10); U.tag:SetPoint("TOPLEFT", 24, -20)
    U.bn = W.Text(body, 19, "text", "head"); U.bn:SetPoint("LEFT", U.tag, "RIGHT", 10, 0)
    U.bsub = W.Text(body, 11, "dim"); U.bsub:SetPoint("LEFT", U.bn, "RIGHT", 12, 0); U.bsub:SetPoint("RIGHT", -24, 0)
    U.bsub:SetWordWrap(false)
    U.hint = W.Text(body, 10, "mute"); U.hint:SetPoint("TOPLEFT", 24, -46)

    U.icols = W.Columns(body, { { "Item", nil }, { "Reserved", 190 }, { "Wishlists", 130 }, { "Priority", 120 }, { "", 64 } })
    U.icols:SetPoint("TOPLEFT", 20, -66); U.icols:SetPoint("TOPRIGHT", -20, -66)
    U.items = W.List(body, 42, function(row)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.hov = W.Box(row, "raise", nil, 6); row.hov:Hide()
        row.cell = CreateFrame("Frame", nil, row)
        row.icon = W.ItemIcon(row.cell, 28); row.icon:SetPoint("LEFT", 0, 0); row.icon:EnableMouse(false)
        row.n = W.Text(row.cell, 12, "epic", "bold"); row.n:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1); row.n:SetPoint("RIGHT", -4, 0); row.n:SetWordWrap(false)
        row.m = W.Text(row.cell, 10, "mute"); row.m:SetPoint("TOPLEFT", row.n, "BOTTOMLEFT", 0, -2); row.m:SetPoint("RIGHT", -4, 0); row.m:SetWordWrap(false)
        row.res = W.Text(row, 11, "text"); row.res:SetWordWrap(false)
        row.wish = W.Text(row, 11, "sub"); row.wish:SetWordWrap(false)
        row.prio = W.Text(row, 11, "sub"); row.prio:SetWordWrap(false)
        row.act = CreateFrame("Frame", nil, row)
        row.star = W.IconButton(row.act, "star", 24); row.star:SetPoint("RIGHT", 0, 0)
        W.Tip(row.star, "My wishlist", "The council sees your rank when this drops.")
        row.sr = W.Button(row.act, "SR", 34, 24, "quiet"); row.sr.fontSize = 10; row.sr:SetPoint("RIGHT", row.star, "LEFT", -4, 0)
        W.Tip(row.sr, "Soft reserve", "Reserve this item for tonight.")
        row.getLink = function(self) return self.data and PL.Link(self.data.id) end
        row:SetScript("OnEnter", function(self)
            local d = self.data
            if not d then return end
            self.hov:Show()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(PL.Link(d.id))
            local int = d.int
            if int.note then GameTooltip:AddLine(" "); GameTooltip:AddLine("Priority note: " .. int.note, 0.71, 0.55, 0.94, true) end
            if #int.sr > 0 then
                local t = {}
                for _, n in ipairs(int.sr) do local b = SRP and SRP.Bonus(n, d.id) or 0; t[#t + 1] = n .. (b > 0 and (" +" .. b) or "") end
                GameTooltip:AddLine("Reserved: " .. table.concat(t, ", "), 0.90, 0.72, 0.31, true)
            end
            if #int.wish > 0 or #int.tmb > 0 then
                local t = {}
                for _, e in ipairs(int.wish) do t[#t + 1] = e.n .. " #" .. e.r end
                for _, e in ipairs(int.tmb) do t[#t + 1] = e.n .. " (TMB " .. e.o .. (e.os and ", OS" or "") .. ")" end
                GameTooltip:AddLine("Wishlists: " .. table.concat(t, ", "), 0.85, 0.8, 0.71, true)
            end
            if L.CanEdit() then GameTooltip:AddLine(" "); GameTooltip:AddLine("Right-click: priority list · Shift+right-click: price", 0.6, 0.54, 0.44) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hov:Hide(); GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self, button)
            local d = self.data
            if not d then return end
            if button == "RightButton" then
                if IsShiftKeyDown() then PL.EditPrice(PL.Link(d.id)) else editPrio(d.id) end
            else
                W.TryLink(PL.Link(d.id))
            end
        end)
    end, function(row, d)
        U.icols:Layout(row, function(i) return ({ row.cell, row.res, row.wish, row.prio, row.act })[i] end)
        row.cell:SetHeight(42); row.act:SetHeight(42)
        local link = PL.Link(d.id)
        local int = d.int
        local _, q, ilvl, loc = CC.ItemInfo(link)
        if not q then want(d.id) end
        row.icon:SetItem(link)
        row.n:SetText(q and PL.Label(d.id) or (W.Hex("mute") .. "Loading item " .. d.id .. "…|r"))
        local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if qc then row.n:SetTextColor(qc.r, qc.g, qc.b) else row.n:SetTextColor(W.Color("epic")) end
        local gp, _, _, over = CC.Points.GPCost(link)
        local o = int.override
        local meta = {}
        if d.boss then meta[#meta + 1] = W.Hex("sub") .. d.boss .. "|r" end
        if loc and loc ~= "" then meta[#meta + 1] = CC.SlotName(loc) end
        if ilvl and ilvl > 0 then meta[#meta + 1] = "ilvl " .. ilvl end
        if gp and CC.GuildSystem.UsesPoints() then meta[#meta + 1] = (over and W.Hex("sunset") or "") .. CC.FmtPoints(gp) .. " GP" .. (over and "|r" or "") end
        if o and o.min then meta[#meta + 1] = W.Hex("sunset") .. "min bid " .. o.min .. "|r" end
        if d.seen then meta[#meta + 1] = W.Hex("mint") .. "seen dropping|r" end
        row.m:SetText(table.concat(meta, " · "))
        row.res:SetText(reserveText(d.id, int, 2))
        local w, named = {}, {}
        for _, e in ipairs(int.wish) do
            if not named[e.n:lower()] then named[e.n:lower()] = true; w[#w + 1] = cname(e.n) .. W.Hex("mute") .. " #" .. e.r .. "|r" end
        end
        for _, e in ipairs(int.tmb) do
            if not named[e.n:lower()] then named[e.n:lower()] = true; w[#w + 1] = cname(e.n) .. W.Hex("mute") .. " TMB|r" end
        end
        row.wish:SetText(#w > 0 and join(w, 2) or (W.Hex("mute") .. "—|r"))
        local p = {}
        for k, n in ipairs(int.prio) do p[#p + 1] = W.Hex("mute") .. k .. ".|r " .. cname(n) end
        row.prio:SetText(#p > 0 and join(p, 2) or (int.note and (W.Hex("lagoonText") .. int.note .. "|r") or (W.Hex("mute") .. "Open roll|r")))
        row.star:SetOn(int.mine ~= nil)
        row.star:SetIcon(int.mine and "star-fill" or "star")
        row.star:SetScript("OnClick", function() PL.WishToggle(d.id) end)
        local mineSR = false
        for _, n in ipairs(int.sr) do if n == CC.Me() then mineSR = true end end
        row.sr:SetShown((SR.Active() and not SR.Data().locked) or mineSR)
        row.sr:SetOn(mineSR)
        row.sr:SetScript("OnClick", function() SR.Toggle(d.id) end)
    end)
    U.items:SetPoint("TOPLEFT", U.icols, "BOTTOMLEFT", 0, -4); U.items:SetPoint("BOTTOMRIGHT", -20, 14)
    U.empty = W.Text(body, 12, "mute", "body", "CENTER")
    U.empty:SetPoint("TOPLEFT", 40, -140); U.empty:SetPoint("RIGHT", -40, 0); U.empty:SetWordWrap(true)

    ------------------------------------------------------------------
    -- the Raiders tab
    ------------------------------------------------------------------
    U.rcols = W.Columns(body, { { "Raider", 160 }, { "Soft reserve", nil }, { "SR+", 150 }, { "Wishlist", 220 } })
    U.rcols:SetPoint("TOPLEFT", 20, -66); U.rcols:SetPoint("TOPRIGHT", -20, -66)
    U.raiders = W.List(body, 34, function(row)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.hov = W.Box(row, "raise", nil, 6); row.hov:Hide()
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 12, "epic", "bold"), W.Text(row, 11, "sub"), W.Text(row, 11, "sub") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnEnter", function(self) self.hov:Show() end)
        row:SetScript("OnLeave", function(self) self.hov:Hide() end)
        row.getLink = function(self) return self.data and self.data.item and PL.Link(self.data.item) end
        row:SetScript("OnClick", function(self)
            local d = self.data
            if not (d and L.CanEdit() and SRP and SRP.On()) then return end
            local item = d.item or (d.plus and d.plus.i)
            if not item then CC.Print(d.name .. " has no reserve to count SR+ for."); return end
            W.Prompt("SR+ · " .. d.name, ("Raids counted for %s. The bonus is %d × %d."):format(PL.Label(item), CC.GuildSystem.Plus().step, d.plus and d.plus.n or 0),
                tostring(d.plus and d.plus.n or 0), "Save", function(v)
                    local n = tonumber(v)
                    if n and n >= 0 then SRP.Set(d.name, item, n) end
                end)
        end)
    end, function(row, d)
        U.rcols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(cname(d.name) .. (d.signed and (W.Hex("mute") .. "  " .. d.signed .. "|r") or ""))
        row.cells[2]:SetText(d.item and PL.Label(d.item) or (W.Hex("mute") .. "No reserve|r"))
        local pl = d.plus
        if pl and SRP.On() then
            local same = d.item == nil or pl.i == d.item
            row.cells[3]:SetText(same and ((pl.bonus > 0 and (W.Hex("mint") .. "+" .. pl.bonus .. "|r") or (W.Hex("dim") .. "new|r")) ..
                W.Hex("mute") .. " · " .. pl.n .. " raid" .. (pl.n == 1 and "" or "s") .. "|r")
                or (W.Hex("sunset") .. "changed: starts over|r"))
        else
            row.cells[3]:SetText(W.Hex("mute") .. (SRP and SRP.On() and (d.item and "new" or "—") or "—") .. "|r")
        end
        local w = {}
        for k, i in ipairs(d.wish or {}) do if k > 3 then w[#w + 1] = W.Hex("mute") .. "+" .. (#d.wish - 3) .. "|r"; break end; w[#w + 1] = PL.Label(i) end
        row.cells[4]:SetText(#w > 0 and table.concat(w, ", ") or (W.Hex("mute") .. "—|r"))
    end)
    U.raiders:SetPoint("TOPLEFT", U.rcols, "BOTTOMLEFT", 0, -4); U.raiders:SetPoint("BOTTOMRIGHT", -20, 14)

    local function fillRaiders(x)
        local map, source, night = reservesFor(x)
        local names = {}
        local function add(n) if n and not names[n] then names[n] = { name = n } end return names[n] end
        if night then
            for n, a in pairs(night.ans or {}) do
                if a.s == "coming" or a.s == "late" then add(n).signed = a.s == "late" and "late" or nil end
            end
        end
        for n, ids in pairs(map) do add(n).item = ids[1] end
        if SRP and SRP.On() then for n in pairs(L.State().srp or {}) do local r = SRP.Of(n); if r and x then for _, b in ipairs(x.bosses) do for _, i in ipairs(b.items) do if i == r.i then add(n) end end end end end end
        local items = {}
        if x then for _, b in ipairs(x.bosses) do for _, i in ipairs(b.items) do items[i] = true end end end
        local rows = {}
        for n, d in pairs(names) do
            d.plus = SRP and SRP.Of(n)
            local list = n == CC.Me() and PL.MyWish() or (PL.seen and PL.seen[n]) or {}
            d.wish = {}
            for _, i in ipairs(list) do if items[i] then d.wish[#d.wish + 1] = i end end
            if query == "" or n:lower():find(query, 1, true) or (d.item and (PL.Label(d.item) or ""):lower():find(query, 1, true)) then rows[#rows + 1] = d end
        end
        table.sort(rows, function(a, b)
            local ab, bb = a.plus and a.plus.bonus or -1, b.plus and b.plus.bonus or -1
            if (a.item ~= nil) ~= (b.item ~= nil) then return a.item ~= nil end
            if ab ~= bb then return ab > bb end
            return a.name < b.name
        end)
        U.raiders:SetData(rows)
        U.tag:Hide()
        U.bn:SetText("Raiders")
        U.bsub:SetText(("%d raider%s%s"):format(#rows, #rows == 1 and "" or "s",
            source == "list" and " · reserves from the open list" or (night and (" · reserves from Sign-ups, " .. date("%a ", night.t) .. CC.Clock(night.t)) or " · no raid posted yet")))
        U.hint:SetText((L.CanEdit() and SRP and SRP.On()) and "Click a raider to set their SR+ count by hand." or "")
        U.empty:SetText(#rows == 0 and "Nobody yet. Reserves show here once raiders sign up for this raid with a reserve, or soft reserves open." or "")
    end

    refresh = function()
        if not page:IsVisible() then return end
        local insts = PL.Instances()
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        if not selInst or not PL.Find(selInst) then
            local zx = PL.Find(zone)
            selInst = (zx and zx.name) or (insts[1] and insts[1].name)
        end
        local x = PL.Find(selInst)
        local here = x and PL.Find(zone) == x
        local mrows = {}
        for _, inst in ipairs(insts) do mrows[#mrows + 1] = { name = inst.name, kind = inst.kind, here = PL.Find(zone) == inst } end
        U.menuList:SetData(mrows)
        U.menu:SetHeight(math.min(360, #mrows * 32 + 18))
        U.raidBtn:SetLabel(x and x.name or "No loot tables")
        U.tabs:Select(tab)
        U.filter:Select(filter)

        local dead = {}
        for _, b in ipairs(CC.RaidNight.Tonight().bosses or {}) do dead[(b.name or ""):lower()] = b.t end
        local nb = x and PL.NextBoss(x, dead)
        local killed = 0
        if x then for _, b in ipairs(x.bosses) do if dead[b.name:lower()] then killed = killed + 1 end end end
        if x and (not selBoss or not x.byBoss[selBoss]) then selBoss = nb and nb.name or (x.bosses[1] and x.bosses[1].name) end
        local sysName = CC.DB().system == "sr" and (SRP and SRP.On() and " · SR+" or " · soft reserve") or ""
        U.head.sub:SetText(x and (("%s%s · %s · %d of %d down"):format(x.name, sysName, here and "tonight" or "planning ahead", killed, #x.bosses)) or "No loot tables yet")

        -- the boss list
        local brows = {}
        for k, b in ipairs(x and x.bosses or {}) do
            local isDead, isNext = dead[b.name:lower()] ~= nil, (nb == b and here)
            local nres = 0
            for _, i in ipairs(b.items) do if #(SR.For(i)) > 0 then nres = nres + 1 end end
            brows[#brows + 1] = { k = k, name = b.name, dead = isDead, next = isNext,
                state = isDead and ("Killed " .. date("%H:%M", dead[b.name:lower()])) or ((isNext and "Next · " or "") .. #b.items .. " items" .. (nres > 0 and (" · " .. nres .. " reserved") or "")) }
        end
        U.bosses:SetData(brows)

        -- soft reserves box
        local showSR = CC.DB().system == "sr" or CC.DB().system == "hybrid" or SR.Active()
        U.res:SetShown(showSR)
        U.bosses:ClearAllPoints(); U.bosses:SetPoint("TOPLEFT", 10, -118); U.bosses:SetPoint("BOTTOMRIGHT", -10, showSR and 150 or 14)
        local r = SR.Data()
        U.rc:SetText(SRP and SRP.On() and "SOFT RESERVES · SR+" or "SOFT RESERVES")
        if r.id then
            U.rp:Set(r.locked and "LOCKED" or "OPEN", W.Color(r.locked and "coral" or "mint")); U.rp:Show()
            local players = SR.Count()
            local my = {}
            for _, i in ipairs(SR.Mine()) do
                local b = SRP and SRP.Bonus(CC.Me(), i) or 0
                my[#my + 1] = W.Hex("epic") .. PL.Label(i) .. "|r" .. (b > 0 and (W.Hex("mint") .. " +" .. b .. "|r") or "")
            end
            U.rt:SetText(("%d each · %d reserved. Yours: %s"):format(r.max or 1, players, #my > 0 and table.concat(my, ", ") or (W.Hex("mute") .. "none yet|r")))
        else
            U.rp:Hide()
            U.rt:SetText("Not open. Raiders can reserve when they sign up; the raid leader opens the list on the night.")
        end
        U.manage:SetLabel((SR.CanRun() and not r.id) and "Open soft reserves" or "Manage reserves")
        U.share:SetUsable(L.CanEdit()); U.tmb:SetUsable(L.CanEdit())
        local F = CC.Fojji()
        U.bis:SetShown(F and F.DJ and F.DJ.Gear and true or false)

        -- the right side: one tab or the other
        local bossTab = tab == "bosses"
        U.icols:SetShown(bossTab); U.items:SetShown(bossTab)
        U.rcols:SetShown(not bossTab); U.raiders:SetShown(not bossTab)
        U.bossCap:SetText(bossTab and "BOSSES" or "BOSSES · pick on the Bosses tab")
        if not bossTab then fillRaiders(x); return end

        local boss = x and x.byBoss[selBoss]
        local bossDead = boss and dead[boss.name:lower()] ~= nil
        local bossNext = boss and nb == boss and here
        U.tag:Show()
        U.tag:Set(bossNext and "NEXT UP" or (bossDead and "KILLED" or (here and "LATER" or "BOSS")), W.Color(bossNext and "sunset" or (bossDead and "mute" or "dim")))
        U.bn:SetText(boss and boss.name or "")
        local mineRes = {}
        for _, i in ipairs(SR.Mine()) do mineRes[i] = true end
        local function keep(i, int)
            if filter == "reserved" then return #int.sr > 0 end
            if filter == "mine" then return int.mine ~= nil or mineRes[i] or false end
            return true
        end
        local rows, wanted, seen, reserved = {}, 0, 0, 0
        if query ~= "" then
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
                            if hit and keep(i, int) then
                                found[i] = true
                                if claims(int) > 0 then wanted = wanted + 1 end
                                rows[#rows + 1] = { id = i, int = int, seen = b.src and b.src[i] == "seen", boss = b.name .. (#insts > 1 and (" · " .. inst.name) or "") }
                            end
                        end
                    end
                end
            end
            U.tag:Hide()
            U.bn:SetText("Search")
            U.bsub:SetText(("%d item%s for \"%s\"%s"):format(#rows, #rows == 1 and "" or "s", query, wanted > 0 and (" · " .. wanted .. " with a plan") or ""))
        else
            for _, i in ipairs(boss and boss.items or {}) do
                local int = PL.Interest(i)
                if #int.sr > 0 then reserved = reserved + 1 end
                if keep(i, int) then
                    if claims(int) > 0 then wanted = wanted + 1 end
                    local isSeen = boss.src and boss.src[i] == "seen"
                    if isSeen then seen = seen + 1 end
                    rows[#rows + 1] = { id = i, int = int, seen = isSeen }
                end
            end
            -- reserved and wanted items first
            table.sort(rows, function(a, b)
                local ar, br = #a.int.sr, #b.int.sr
                if (ar > 0) ~= (br > 0) then return ar > 0 end
                local ac, bc = claims(a.int), claims(b.int)
                if ac ~= bc then return ac > bc end
                return a.id < b.id
            end)
            U.bsub:SetText(boss and (("%d item%s · %d reserved · %d with a plan%s"):format(#(boss.items), #boss.items == 1 and "" or "s", reserved, wanted,
                seen > 0 and (" · " .. seen .. " seen dropping") or "")) or "")
        end
        U.items:SetData(rows)
        U.empty:SetText(not x and "No loot tables yet. They come from FojjiCore's Codex and Dungeon Journal, and from loot Zugnomics sees in sessions."
            or (#rows == 0 and query ~= "" and "Nothing matches. Items still loading are found once the game has them, so try again in a moment.")
            or (#rows == 0 and filter ~= "all" and "Nothing here with this filter.")
            or (#rows == 0 and "No loot known for this boss yet. Zugnomics learns it the first time it drops, from anyone in the guild with the addon, and shares it with everyone." or ""))
        U.hint:SetText(L.CanEdit() and "Right-click an item: priority list · Shift+right-click: price" or "Shift-click an item to link it")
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
CC:On("SIGNUPS", upd)

-- /zug plan <text>: open the loot plan searching for it
function CC.PlanSearch(text)
    CC.Open("plan")
    query = CC.Trim(text or ""):lower()
    if searchBox then searchBox:SetValue(query) end
    if refresh then refresh() end
end
