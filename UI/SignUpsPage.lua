local _, CC = ...
local W = CC.W
local L = CC.Ledger
local SU = CC.SignUps

-- Sign-ups: a month calendar of raids. Each raid is a band on its day, colored by my answer.
-- Pick one to answer, set my spec, note and soft reserve, and see who's coming. Officers also
-- post and edit raids, move players, whisper the ones who haven't answered, invite and sort groups.
local view = {}            -- { y, m } the month shown
local selDay, selId        -- { y, m, d } and the raid picked on it
local refresh
local dayClick

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
local WEEK = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local MAYBE = { late = true, tentative = true, bench = true }

local function daysIn(y, m) return date("*t", time({ year = y, month = m + 1, day = 0, hour = 12 })).day end
local function dayStart(y, m, d) return time({ year = y, month = m, day = d, hour = 0, min = 0, sec = 0 }) end
local function todayParts() local n = date("*t"); return n.year, n.month, n.day end

-- my answer to a raid, as a color: coming (and in), maybe (late, tentative, bench, standby), absent, not answered
local function myState(e)
    local a = SU.Mine(e)
    if not a then return "none", "crown" end
    if a.s == "absent" then return "absent", "coral" end
    if a.s == "coming" then
        if SU.Lineup(e).where[CC.Me()] == "sb" then return "standby", "lagoonText" end
        return "coming", "mint"
    end
    return a.s, "lagoonText"
end
local STATE_LABEL = { none = "Not answered", absent = "Absent", coming = "Coming", standby = "Standby", late = "Late", tentative = "Tentative", bench = "Bench" }

------------------------------------------------------------------------
-- a small menu next to a button (spec, and officers' player actions)
------------------------------------------------------------------------
local menu
local function showMenu(anchor, items)
    if not menu then
        menu = CreateFrame("Frame", "ZugnomicsSignupMenu", UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu.box = W.Box(menu, "shell", "border", 8)
        menu.rows = {}
        -- a click anywhere else closes it
        menu.catch = CreateFrame("Button", nil, UIParent)
        menu.catch:SetAllPoints(UIParent)
        menu.catch:SetFrameStrata("FULLSCREEN")
        menu.catch:SetScript("OnClick", function() menu:Hide() end)
        menu:SetScript("OnHide", function() menu.catch:Hide() end)
        menu:SetScript("OnShow", function() menu.catch:Show() end)
        menu:Hide(); menu.catch:Hide()
        if UISpecialFrames then tinsert(UISpecialFrames, "ZugnomicsSignupMenu") end
    end
    local y = 6
    for i, it in ipairs(items) do
        local r = menu.rows[i]
        if not r then
            r = CreateFrame("Button", nil, menu)
            r:SetHeight(24)
            r.hl = W.Box(r, "raise", nil, 6); r.hl:Hide()
            r.t = W.Text(r, 12, "text"); r.t:SetPoint("LEFT", 10, 0); r.t:SetPoint("RIGHT", -10, 0); r.t:SetWordWrap(false)
            r:SetScript("OnEnter", function(self) if self.fn then self.hl:Show() end end)
            r:SetScript("OnLeave", function(self) self.hl:Hide() end)
            r:SetScript("OnClick", function(self) if self.fn then menu:Hide(); self.fn() end end)
            menu.rows[i] = r
        end
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 4, -y); r:SetPoint("RIGHT", -4, 0)
        r.fn = it[2]
        if it.header then r.t:SetText(W.Hex("dim") .. it[1]:upper() .. "|r"); r.t:SetFont(W.Font("bold"), 10, "")
        else r.t:SetText((it.on and (W.Hex("lagoonText") .. "• ") or "  ") .. it[1] .. (it.on and "|r" or "")); r.t:SetFont(W.Font("body"), 12, "") end
        r:Show()
        y = y + (it.header and 22 or 24)
    end
    for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(190, y + 6)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    menu:Show()
    menu:Raise()
end

------------------------------------------------------------------------
-- officers: change someone's role, answer, or place
------------------------------------------------------------------------
local function playerMenu(anchor, e, name)
    if not L.CanEdit() then return end
    local a = e.ans[name] or {}
    local lu = SU.Lineup(e)
    local items = { { CC.Short(name), nil, header = true } }
    for _, r in ipairs(SU.ROLES) do
        items[#items + 1] = { r.label, function() SU.AnswerFor(e.id, name, a.s or "coming", nil, r.key) end, on = (a.ro or "dps") == r.key }
    end
    items[#items + 1] = { "Answer", nil, header = true }
    for _, st in ipairs(SU.STATUS) do
        items[#items + 1] = { st.label, function() SU.AnswerFor(e.id, name, st.key, nil, a.ro) end, on = a.s == st.key }
    end
    if a.s == "coming" or a.s == "late" then
        items[#items + 1] = { "Place", nil, header = true }
        if lu.where[name] == "sb" then items[#items + 1] = { "Move in", function() SU.AnswerFor(e.id, name, a.s, nil, a.ro, nil, "in") end }
        else items[#items + 1] = { "Put on standby", function() SU.AnswerFor(e.id, name, a.s, nil, a.ro, nil, "sb") end } end
        if a.p then items[#items + 1] = { "Back to sign-up order", function() SU.AnswerFor(e.id, name, a.s, nil, a.ro, nil, false) end } end
    end
    showMenu(anchor, items)
end

------------------------------------------------------------------------
-- who's coming: everyone who answered, by place and answer
------------------------------------------------------------------------
local who
local function fillWho()
    local e = who and who.id and SU.Get(who.id)
    if not e then if who then who:Hide() end return end
    local lu = SU.Lineup(e)
    who.title:SetText(e.title .. W.Hex("mute") .. "  " .. date("%a %b %d", e.t) .. " · " .. CC.Clock(e.t) .. "|r")
    local rows = {}
    local function head(label, n) rows[#rows + 1] = { head = label .. "  " .. W.Hex("mute") .. n .. "|r" } end
    local function add(name, extra)
        local a = e.ans[name] or {}
        rows[#rows + 1] = { name = name, a = a, extra = extra }
    end
    local order = { tank = 1, healer = 2, dps = 3 }
    local inn = {}
    for _, c in ipairs(lu.inn) do inn[#inn + 1] = c end
    table.sort(inn, function(x, y) if x.role ~= y.role then return order[x.role] < order[y.role] end return x.name < y.name end)
    head("In", #inn .. " / " .. lu.size)
    for _, c in ipairs(inn) do add(c.name, c.a.s == "late" and "late" or nil) end
    if #lu.sb > 0 then head("Standby", #lu.sb); for k, c in ipairs(lu.sb) do add(c.name, "#" .. k) end end
    for _, st in ipairs({ "tentative", "bench", "absent" }) do
        local list = SU.Names(e, st)
        if #list > 0 then head(SU.VALID[st].label, #list); for _, r in ipairs(list) do add(r.name) end end
    end
    if L.CanEdit() then
        local none = SU.NoAnswerOnline(e)
        if #none > 0 then head("Online, no answer", #none); for _, n in ipairs(none) do rows[#rows + 1] = { name = n, none = true } end end
    end
    who.list:SetData(rows)
    who.hint:SetText(L.CanEdit() and "Click a name to change their role or answer, or move them in or out." or "")
end
local function openWho(id)
    if not who then
        local f = W.Window("ZugnomicsSignupWho", 520, 600)
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        who = f
        f.title = W.Text(f, 17, "text", "head"); f.title:SetPoint("TOPLEFT", 20, -18); f.title:SetPoint("RIGHT", -50, 0)
        f.title:SetWordWrap(false)
        local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -10, -10)
        close:SetScript("OnClick", function() f:Hide() end)
        f.hint = W.Text(f, 11, "dim"); f.hint:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
        f.list = W.List(f, 26, function(row)
            row.t = W.Text(row, 12, "text", "bold"); row.t:SetPoint("LEFT", 6, 0); row.t:SetWidth(170); row.t:SetWordWrap(false)
            row.r = W.Text(row, 11, "sub"); row.r:SetPoint("LEFT", 180, 0); row.r:SetWidth(130); row.r:SetWordWrap(false)
            row.n = W.Text(row, 11, "mute"); row.n:SetPoint("LEFT", 314, 0); row.n:SetPoint("RIGHT", -4, 0); row.n:SetWordWrap(false)
            row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
            if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
            row:SetScript("OnClick", function(self)
                local d = self.data
                local e = who.id and SU.Get(who.id)
                if d and d.name and e and not d.none then playerMenu(self, e, d.name) end
            end)
        end, function(row, d)
            if d.head then
                row.t:SetText(W.Hex("dim") .. d.head:upper() .. "|r"); row.t:SetWidth(400)
                row.r:SetText(""); row.n:SetText(""); row.line:Show()
                return
            end
            row.t:SetWidth(170); row.line:Hide()
            local a = d.a or {}
            row.t:SetText(CC.Colored(d.name, a.c or CC.ClassOf(d.name)) .. (d.extra and (W.Hex("sunset") .. "  " .. d.extra .. "|r") or ""))
            if d.none then row.r:SetText(W.Hex("mute") .. "no answer|r"); row.n:SetText(""); return end
            local role = a.ro == "tank" and "Tank" or (a.ro == "healer" and "Healer" or "DPS")
            row.r:SetText(a.sp and (a.sp .. " · " .. role) or role)
            local bits = {}
            if a.sr then bits[#bits + 1] = "SR " .. ((CC.ItemInfo(a.sr)) or ("item " .. a.sr)) end
            if a.n then bits[#bits + 1] = a.n end
            if a.x then bits[#bits + 1] = "no addon" end
            row.n:SetText(table.concat(bits, " · "))
        end)
        f.list:SetPoint("TOPLEFT", 16, -62); f.list:SetPoint("BOTTOMRIGHT", -12, 14)
    end
    who.id = id
    fillWho()
    who:Show(); who:Raise()
end

------------------------------------------------------------------------
-- soft reserve: pick an item from the raid's loot
------------------------------------------------------------------------
local picker
local function fillPicker()
    local e = picker and SU.Get(picker.id)
    if not e then return end
    local x = CC.Plans.Find(e.title)
    local q = (picker.q or ""):lower()
    local rows = {}
    for _, b in ipairs(x and x.bosses or {}) do
        for _, i in ipairs(b.items) do
            local name = CC.ItemInfo(i)
            if not name then CC.Plans.Request(i) end
            if q == "" or (name and name:lower():find(q, 1, true)) or b.name:lower():find(q, 1, true) then
                rows[#rows + 1] = { id = i, boss = b.name }
            end
        end
    end
    picker.list:SetData(rows)
    picker.empty:SetText(#rows == 0 and (x and "Nothing matches." or "No loot table for this raid yet.") or "")
end
local function openPicker(id)
    if not picker then
        local f = W.Window("ZugnomicsSignupSR", 440, 520)
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        picker = f
        f.title = W.Text(f, 17, "text", "head"); f.title:SetPoint("TOPLEFT", 20, -18); f.title:SetText("Pick your soft reserve")
        local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -10, -10)
        close:SetScript("OnClick", function() f:Hide() end)
        f.search = W.Input(f, 280, "Search items or bosses", nil, function(t) f.q = t; fillPicker() end)
        f.search:SetPoint("TOPLEFT", 20, -52)
        local none = W.Button(f, "No reserve", 110, 34, "ghost"); none:SetPoint("LEFT", f.search, "RIGHT", 10, 0)
        none:SetScript("OnClick", function() SU.SetMine(f.id, "sr", nil); f:Hide() end)
        f.list = W.List(f, 34, function(row)
            row.icon = W.ItemIcon(row, 26); row.icon:SetPoint("LEFT", 4, 0); row.icon:EnableMouse(false)
            row.t = W.Text(row, 12, "text", "bold"); row.t:SetPoint("TOPLEFT", 38, -3); row.t:SetPoint("RIGHT", -4, 0); row.t:SetWordWrap(false)
            row.b = W.Text(row, 10, "mute"); row.b:SetPoint("TOPLEFT", row.t, "BOTTOMLEFT", 0, -2)
            row.hl = W.Box(row, "raise", nil, 6); row.hl:Hide()
            row:SetScript("OnEnter", function(self)
                self.hl:Show()
                if self.data then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.data.id); GameTooltip:Show() end
            end)
            row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
            row:SetScript("OnClick", function(self) if self.data then SU.SetMine(picker.id, "sr", self.data.id); picker:Hide() end end)
            row.getLink = function(self) local f = GetItemInfo or (C_Item and C_Item.GetItemInfo); return self.data and f and select(2, f(self.data.id)) end
        end, function(row, d)
            local name, quality = CC.ItemInfo(d.id)
            row.icon:SetItem("item:" .. d.id)
            local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            row.t:SetText((c and c.hex or "") .. (name or ("Item " .. d.id)) .. (c and "|r" or ""))
            row.b:SetText(d.boss)
        end)
        f.list:SetPoint("TOPLEFT", 16, -98); f.list:SetPoint("BOTTOMRIGHT", -12, 14)
        f.empty = W.Text(f, 12, "mute", "body", "CENTER"); f.empty:SetPoint("TOP", 0, -140)
    end
    picker.id, picker.q = id, ""
    picker.search:SetValue("")
    fillPicker()
    picker:Show(); picker:Raise()
end
CC:On("ITEMS", function() if picker and picker:IsShown() then fillPicker() end end)

------------------------------------------------------------------------
-- the page
------------------------------------------------------------------------
local function build(page)
    local head = CC.PageHeader(page, "Sign-ups", "Raids on the calendar, and who's coming")
    local post = head:AddRight(W.Button(page, "Post raid", 130, 36, "primary", "plus"))
    W.Tip(post, "Post raid", "Or right-click a day on the calendar.")
    post:SetScript("OnClick", function()
        local d = selDay and (dayStart(selDay[1], selDay[2], selDay[3]) >= dayStart(todayParts())) and selDay or nil
        CC.OpenPostRaid(nil, d, function(e) local t = date("*t", e.t); selDay, selId = { t.year, t.month, t.day }, e.id; refresh() end)
    end)

    local y0, m0 = todayParts()
    view.y, view.m = y0, m0

    --------------------------------------------------------------------
    -- the calendar
    --------------------------------------------------------------------
    local cal = CreateFrame("Frame", nil, page)
    cal:SetPoint("TOPLEFT", 16, -82); cal:SetPoint("BOTTOMRIGHT", -360, 14)
    local prevM = W.Button(cal, "<", 32, 30, "quiet"); prevM:SetPoint("TOPLEFT", 0, 0)
    local month = W.Text(cal, 17, "text", "head"); month:SetPoint("LEFT", prevM, "RIGHT", 10, 0); month:SetWidth(170)
    local nextM = W.Button(cal, ">", 32, 30, "quiet"); nextM:SetPoint("LEFT", month, "RIGHT", 6, 0)
    local todayB = W.Button(cal, "Today", 70, 30, "quiet"); todayB:SetPoint("LEFT", nextM, "RIGHT", 8, 0)
    local function shift(n)
        local m, y = view.m + n, view.y
        if m < 1 then m, y = 12, y - 1 elseif m > 12 then m, y = 1, y + 1 end
        view.m, view.y = m, y
        refresh()
    end
    prevM:SetScript("OnClick", function() shift(-1) end)
    nextM:SetScript("OnClick", function() shift(1) end)
    todayB:SetScript("OnClick", function() view.y, view.m = todayParts(); selDay = { todayParts() }; selId = nil; refresh() end)

    -- the legend
    -- (filled squares: the font has no "■", so they're drawn)
    local prev
    for _, k in ipairs({ { "mint", "Coming" }, { "lagoonText", "Late, tentative, bench or standby" }, { "crown", "Not answered" }, { "coral", "Absent" } }) do
        local sw = cal:CreateTexture(nil, "ARTWORK")
        sw:SetTexture("Interface\\Buttons\\WHITE8x8"); sw:SetSize(10, 10); sw:SetVertexColor(W.Color(k[1]))
        if prev then sw:SetPoint("LEFT", prev, "RIGHT", 18, 0) else sw:SetPoint("BOTTOMLEFT", 2, 2) end
        local t = W.Text(cal, 11, "dim"); t:SetPoint("LEFT", sw, "RIGHT", 6, 0); t:SetText(k[2])
        prev = t
    end

    local heads, cells = {}, {}
    for k, wd in ipairs(WEEK) do heads[k] = W.Text(cal, 10, "dim", "bold", "CENTER"); heads[k]:SetText(wd:upper()) end

    -- left-click picks the day (or the raid); an officer right-clicks a day to post a raid on it
    function dayClick(cell, id, button)
        if not cell.d then return end
        selDay, selId = { cell.y, cell.m, cell.d }, id
        if button == "RightButton" then
            if L.CanEdit() and dayStart(cell.y, cell.m, cell.d) >= dayStart(todayParts()) then
                CC.OpenPostRaid(nil, { cell.y, cell.m, cell.d }, function(e) selId = e.id; refresh() end)
            elseif L.CanEdit() then
                CC.Print("That day has passed.")
            end
        end
        refresh()
    end
    local function band(cell, k)
        local b = cell.bands[k]
        if b then return b end
        b = CreateFrame("Button", nil, cell)
        b.box = W.Box(b, "raise", "border", 5)
        b.t = W.Text(b, 11, "text", "bold"); b.t:SetPoint("TOPLEFT", 5, -3); b.t:SetPoint("RIGHT", -4, 0); b.t:SetWordWrap(false)
        b.s = W.Text(b, 10, "sub"); b.s:SetPoint("TOPLEFT", b.t, "BOTTOMLEFT", 0, -1); b.s:SetPoint("RIGHT", -4, 0); b.s:SetWordWrap(false)
        if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        b:SetScript("OnClick", function(self, button) dayClick(cell, self.id, button) end)
        b:SetScript("OnEnter", function(self) if self.id then self.box:SetBorder("text", 1) end end)
        b:SetScript("OnLeave", function(self) if self.id then self.box:SetBorder(self.id == selId and "text" or self.color, self.alpha or 1) end end)
        cell.bands[k] = b
        return b
    end

    for i = 1, 42 do
        local c = CreateFrame("Button", nil, cal)
        c.box = W.Box(c, "shell", "line", 7)
        c.num = W.Text(c, 11, "dim", "bold"); c.num:SetPoint("TOPLEFT", 6, -4)
        c.bands = {}
        if c.RegisterForClicks then c:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        c:SetScript("OnClick", function(self, button) dayClick(self, nil, button) end)
        cells[i] = c
    end

    local function layoutCal()
        local w, h = cal:GetWidth() or 700, cal:GetHeight() or 560
        local cw = (w - 6 * 4) / 7
        local top = 42
        for k, t in ipairs(heads) do t:ClearAllPoints(); t:SetPoint("TOPLEFT", (k - 1) * (cw + 4), -top); t:SetWidth(cw) end
        local ch = (h - top - 18 - 22 - 5 * 4) / 6
        for i, c in ipairs(cells) do
            local r, col = math.floor((i - 1) / 7), (i - 1) % 7
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", col * (cw + 4), -(top + 18 + r * (ch + 4)))
            c:SetSize(cw, ch)
        end
    end
    cal:SetScript("OnSizeChanged", layoutCal)

    local function paintCell(c, y, m, d, inMonth)
        c.y, c.m, c.d = y, m, d
        local t0 = dayStart(todayParts())
        local ds = dayStart(y, m, d)
        local isToday, past = ds == t0, ds < t0
        local sel = selDay and selDay[1] == y and selDay[2] == m and selDay[3] == d
        c.num:SetText(d .. (isToday and (W.Hex("sunset") .. "  today|r") or ""))
        c.box:SetFill(inMonth and "shell" or "deep", 1)
        c.box:SetBorder(sel and "lagoon" or (isToday and "sunset" or "line"), 1)
        c:SetAlpha(inMonth and 1 or 0.45)
        local raids = SU.OnDay(y, m, d)
        local n = #raids
        local shown = n > 3 and 2 or n
        local h = (c:GetHeight() or 80) - 20
        local bh = (n > 0) and math.floor((h - 4 - (math.min(n, 3) - 1) * 3) / math.min(n, 3)) or 0
        -- the same raid twice on a day: number them
        local seen, idx = {}, {}
        for _, e in ipairs(raids) do seen[e.title] = (seen[e.title] or 0) + 1; idx[e] = seen[e.title] end
        for k = 1, math.max(#c.bands, 3) do
            local b = (k <= math.min(n, 3)) and band(c, k) or c.bands[k]
            if b then
                if k <= shown then
                    local e = raids[k]
                    local _, color = myState(e)
                    local lu = SU.Lineup(e)
                    b.id = e.id
                    b:ClearAllPoints(); b:SetPoint("TOPLEFT", 3, -(18 + (k - 1) * (bh + 3))); b:SetPoint("RIGHT", -3, 0); b:SetHeight(bh)
                    local pastRaid = e.t < time() - 3 * 3600
                    b.box:SetFill(color, pastRaid and 0.08 or 0.2)
                    b.color, b.alpha = color, pastRaid and 0.4 or 1
                    b.box:SetBorder(e.id == selId and "text" or color, b.alpha)
                    local name = SU.Short(e) .. (seen[e.title] > 1 and (" " .. idx[e]) or "")
                    local count = #lu.inn .. "/" .. lu.size .. (#lu.sb > 0 and (" +" .. #lu.sb) or "")
                    if bh >= 30 then
                        b.t:SetText(name); b.s:SetText(CC.Clock(e.t) .. " · " .. (pastRaid and "done" or count)); b.s:Show()
                    else
                        b.t:SetText(name .. W.Hex("sub") .. " " .. CC.Clock(e.t) .. "|r"); b.s:Hide()
                    end
                    b.t:SetTextColor(W.Color(pastRaid and "dim" or color))
                    b:Show()
                elseif k == 3 and n > 3 then
                    b.id = raids[3].id
                    b:ClearAllPoints(); b:SetPoint("TOPLEFT", 3, -(18 + 2 * (bh + 3))); b:SetPoint("RIGHT", -3, 0); b:SetHeight(bh)
                    b.box:SetFill("raise", 1); b.box:SetBorder("border", 1); b.color, b.alpha = "border", 1
                    b.t:SetText("+" .. (n - 2) .. " more"); b.t:SetTextColor(W.Color("dim")); b.s:Hide()
                    b:Show()
                else
                    b.id = nil
                    b:Hide()
                end
            end
        end
    end

    --------------------------------------------------------------------
    -- the side panel
    --------------------------------------------------------------------
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", cal, "TOPRIGHT", 14, 0); side:SetPoint("BOTTOMRIGHT", -16, 14)
    W.Box(side, "shell", "line", 12)
    local P = {}   -- the panel's widgets
    P.tabs = {}
    for k = 1, 4 do
        local b = W.Button(side, "", 90, 26, "quiet")
        b.label:SetFont(W.Font("bold"), 11, ""); b.fontSize = 11
        b:SetScript("OnClick", function(self) selId = self.id; refresh() end)
        P.tabs[k] = b
    end
    P.title = W.Text(side, 17, "text", "head"); P.title:SetWordWrap(false)
    P.sub = W.Text(side, 11, "sub"); P.sub:SetWordWrap(false)
    P.note = W.Text(side, 11, "dim"); P.note:SetWordWrap(true); P.note:SetJustifyV("TOP")
    P.banner = CreateFrame("Frame", nil, side); P.banner:SetHeight(26)
    P.banner.box = W.Box(P.banner, "lagoonDeep", "lagoon", 6)
    P.banner.t = W.Text(P.banner, 11, "lagoonText", "bold"); P.banner.t:SetPoint("LEFT", 8, 0); P.banner.t:SetPoint("RIGHT", -8, 0)
    P.banner.t:SetWordWrap(false)
    P.capAns = W.Text(side, 10, "dim", "bold"); P.capAns:SetText("YOUR ANSWER")
    P.ans = {}
    for k, st in ipairs(SU.STATUS) do
        local b = W.Button(side, st.label, 54, 26, "ghost")
        b.label:SetFont(W.Font("bold"), 10, ""); b.fontSize = 10
        b.key = st.key
        b:SetScript("OnClick", function(self) if selId then SU.Answer(selId, self.key) end end)
        P.ans[k] = b
    end
    P.clash = W.Text(side, 10, "sunset"); P.clash:SetWordWrap(false)
    local function rowLabel(text) local t = W.Text(side, 11, "dim"); t:SetText(text); return t end
    P.specL = rowLabel("Spec")
    P.spec = W.Button(side, "", 190, 26, "quiet")
    P.spec.label:SetFont(W.Font("bold"), 11, ""); P.spec.fontSize = 11
    P.spec:SetScript("OnClick", function(self)
        local _, class = UnitClass("player")
        local items = {}
        local cur = SU.MySpec()
        for _, sp in ipairs(SU.SPECS[class or ""] or {}) do
            local roleLabel = sp[2] == "tank" and "Tank" or (sp[2] == "healer" and "Healer" or "DPS")
            items[#items + 1] = { sp[1] .. W.Hex("mute") .. "  " .. roleLabel .. "|r", function() SU.SetMySpec(sp[1]) end, on = cur == sp[1] }
        end
        showMenu(self, items)
    end)
    P.srL = rowLabel("Soft reserve")
    P.sr = W.Button(side, "", 190, 26, "quiet")
    P.sr.label:SetFont(W.Font("bold"), 11, ""); P.sr.fontSize = 11
    P.sr:SetScript("OnClick", function() if selId then openPicker(selId) end end)
    W.Tip(P.sr, "Soft reserve", "Pick the item you want from this raid. It's already reserved for you when the raid leader opens soft reserves that night.")
    P.noteL = rowLabel("Note")
    P.noteIn = W.Input(side, 190, "Can heal if needed", function(t) if selId then local a = SU.Mine(SU.Get(selId) or {}); local old = a and a.n or SU.Pending(selId).n; if (old or "") ~= CC.Trim(t or "") then SU.SetMine(selId, "n", t) end end end)
    P.noteIn:SetHeight(28)
    P.capIn = W.Text(side, 12, "text", "bold")
    P.capCount = W.Text(side, 11, "dim", "mono", "RIGHT")
    P.roles = {}
    for k = 1, 3 do
        local r = CreateFrame("Frame", nil, side); r:SetHeight(24)
        r.t = W.Text(r, 11, "sub"); r.t:SetPoint("TOPLEFT", 0, 0)
        r.c = W.Text(r, 11, "dim", "mono", "RIGHT"); r.c:SetPoint("TOPRIGHT", 0, 0)
        r.track = CreateFrame("Frame", nil, r); r.track:SetHeight(5)
        W.Box(r.track, "deep", nil, 2)
        r.bar = r:CreateTexture(nil, "ARTWORK"); r.bar:SetTexture("Interface\\Buttons\\WHITE8x8"); r.bar:SetHeight(5)
        r.bar:SetPoint("BOTTOMLEFT", 0, 2)
        P.roles[k] = r
    end
    P.capSb = W.Text(side, 12, "text", "bold")
    P.sb = {}
    for k = 1, 4 do
        local r = CreateFrame("Frame", nil, side); r:SetHeight(24)
        r.t = W.Text(r, 11, "sub"); r.t:SetPoint("LEFT", 0, 0); r.t:SetPoint("RIGHT", -86, 0); r.t:SetWordWrap(false)
        r.b = W.Button(r, "Move in", 80, 22, "quiet"); r.b:SetPoint("RIGHT", 0, 0)
        r.b.label:SetFont(W.Font("bold"), 10, ""); r.b.fontSize = 10
        r.b:SetScript("OnClick", function(self)
            local e = selId and SU.Get(selId)
            local a = e and e.ans[self.name]
            if a then SU.AnswerFor(e.id, self.name, a.s, nil, a.ro, nil, "in") end
        end)
        P.sb[k] = r
    end
    P.more = W.Text(side, 11, "mute"); P.more:SetWordWrap(false)
    P.counts = W.Text(side, 11, "dim"); P.counts:SetWordWrap(false)
    P.whoB = W.Button(side, "See all", 70, 22, "quiet")
    P.whoB.label:SetFont(W.Font("bold"), 10, ""); P.whoB.fontSize = 10
    P.whoB:SetScript("OnClick", function() if selId then openWho(selId) end end)
    W.Tip(P.whoB, "Who's coming", "Everyone who answered, with role, spec, note and soft reserve.")
    -- officer tools
    local function tool(label, tip, fn)
        local b = W.Button(side, label, 92, 28, "quiet")
        b.label:SetFont(W.Font("bold"), 11, ""); b.fontSize = 11
        W.Tip(b, label, tip)
        b:SetScript("OnClick", function() local e = selId and SU.Get(selId); if e then fn(e) end end)
        return b
    end
    P.tools = {
        tool("Invite all", "Invite everyone who's in. Shift-click to invite standby and bench too.", function(e) CC.Invite.SignUps(e.id, IsShiftKeyDown and IsShiftKeyDown()) end),
        tool("Make groups", "Sort the raid's groups from the sign-ups: tanks and healers spread out, melee with the tanks.", function(e) SU.MakeGroups(e.id) end),
        tool("Remind", "Whisper everyone online in the guild who hasn't answered.", function(e) SU.Remind(e.id) end),
        tool("Add player", "Sign up someone who told you another way (no addon).", function(e)
            W.Prompt("Add player", "Name (with surname if they have one), then how they're coming: \"Thorgrim\", \"Thorgrim Ironhide tank\" or \"Thorgrim healer bench\".", "", "Add", function(v)
                local words, role, status = {}, nil, nil
                for w in CC.Trim(v or ""):gmatch("%S+") do
                    local lw = w:lower()
                    local r = SU.RoleWord(lw)
                    if r or SU.VALID[lw] then
                        role = role or r
                        if SU.VALID[lw] then status = lw end
                    elseif not role and not status then
                        words[#words + 1] = w:sub(1, 1):upper() .. w:sub(2)
                    end
                end
                local name = CC.Short(table.concat(words, " "))
                if not name then return end
                if SU.AnswerFor(e.id, name, status or "coming", nil, role, "added by " .. CC.Me()) then
                    CC.Print(("%s added as %s."):format(name, status or "coming"))
                end
            end)
        end),
        tool("Import", "Import softres.it: paste the raid's CSV export. Each reserve goes onto that raider's sign-up.", function(e)
            W.Paste("Import softres.it", "softres.it › your raid › CSV export, pasted here. Each reserve goes onto that raider's sign-up for " .. e.title ..
                "; guild members who haven't answered are signed up as coming.", "Import", function(text)
                local items, people, signed, missing = SU.ImportSoftres(e.id, text)
                if not items then return W.Hex("coral") .. (people or "Couldn't read that.") .. "|r" end
                CC.Print(("softres.it: %d reserve%s for %d raider%s%s."):format(items, items == 1 and "" or "s", people, people == 1 and "" or "s",
                    signed > 0 and (", " .. signed .. " signed up") or ""))
                if #missing > 0 then CC.Print(W.Hex("sunset") .. "Not in the guild or the sign-ups:|r " .. table.concat(missing, ", ") .. " · Add player, then import again.") end
                return nil
            end)
        end),
        tool("Edit", "Change the raid, day, time, size, roles or note. Answers stay.", function(e) CC.OpenPostRaid(e.id, nil, function() refresh() end) end),
        tool("Delete", "Remove this raid for everyone.", function(e)
            W.Confirm("Delete raid", ("Delete %s on %s for everyone?"):format(e.title, date("%A %b %d", e.t)), "Delete", function() SU.Delete(e.id); selId = nil; refresh() end)
        end),
    }
    P.del = P.tools[#P.tools]
    P.del.textRGB = { W.Color("coral") }; P.del:Paint()
    P.empty = W.Text(side, 12, "mute", "body", "CENTER"); P.empty:SetPoint("TOP", 0, -60); P.empty:SetPoint("LEFT", 20, 0); P.empty:SetPoint("RIGHT", -20, 0)
    P.empty:SetWordWrap(true)

    -- stack the panel's pieces top to bottom
    local y
    local function put(w, h, gap, width, x)
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", 14 + (x or 0), -y)
        if width then w:SetWidth(width) else w:SetPoint("RIGHT", -14, 0) end
        if h then w:SetHeight(h) end
        w:Show()
        y = y + (h or 14) + (gap or 6)
    end
    local all = { P.title, P.sub, P.note, P.banner, P.capAns, P.clash, P.specL, P.spec, P.srL, P.sr, P.noteL, P.noteIn, P.capIn, P.capCount, P.capSb, P.more, P.counts, P.whoB }
    local function hideAll()
        for _, w in ipairs(all) do w:Hide() end
        for _, b in ipairs(P.tabs) do b:Hide() end
        for _, b in ipairs(P.ans) do b:Hide() end
        for _, r in ipairs(P.roles) do r:Hide() end
        for _, r in ipairs(P.sb) do r:Hide() end
        for _, b in ipairs(P.tools) do b:Hide() end
        P.empty:Hide()
    end

    local function paintSide()
        hideAll()
        if not selDay then selDay = { todayParts() } end
        local raids = SU.OnDay(selDay[1], selDay[2], selDay[3])
        local e
        for _, r in ipairs(raids) do if r.id == selId then e = r end end
        if not e then e = raids[1]; selId = e and e.id end
        if not e then
            local ds = dayStart(selDay[1], selDay[2], selDay[3])
            P.empty:SetText(date("%A, %B %d", ds) .. "\n\n" .. (L.CanEdit() and ds >= dayStart(todayParts()) and "No raid this day. Right-click the day, or use Post raid, to put one on it." or "No raid this day."))
            P.empty:Show()
            return
        end
        y = 14
        -- tabs when the day has more than one raid
        if #raids > 1 then
            local x = 0
            for k = 1, math.min(#raids, 4) do
                local b, r = P.tabs[k], raids[k]
                b.id = r.id
                b:SetLabel(SU.Short(r) .. " " .. CC.Clock(r.t))
                local w = math.min(140, math.floor(((side:GetWidth() or 310) - 28 - 6 * (math.min(#raids, 4) - 1)) / math.min(#raids, 4)))
                b:SetWidth(w)
                b:ClearAllPoints(); b:SetPoint("TOPLEFT", 14 + x, -y)
                b:SetOn(r.id == e.id)
                b:Show()
                x = x + w + 6
            end
            y = y + 34
        end
        local lu = SU.Lineup(e)
        local mine = SU.Mine(e)
        local past = e.t < time() - 3 * 3600
        P.title:SetText(e.title); put(P.title, 20, 2)
        P.sub:SetText(("%s · %s · %d-man%s"):format(date("%a %b %d", e.t), CC.Clock(e.t), lu.size, (e.inv or 0) > 0 and (" · invites " .. CC.Clock(e.t - e.inv * 60)) or ""))
        put(P.sub, 14, 4)
        if e.note then P.note:SetText(e.note); put(P.note, 26, 4) end
        -- where I stand
        local where = lu.where[CC.Me()]
        if past then
            P.banner.t:SetText("This raid is over.")
            P.banner.box:SetFill("raise", 1); P.banner.box:SetBorder("border", 1); P.banner.t:SetTextColor(W.Color("dim"))
            put(P.banner, 26, 8)
        elseif where == "sb" then
            local pos = 0
            for k, c in ipairs(lu.sb) do if c.name == CC.Me() then pos = k end end
            P.banner.t:SetText(("You're on standby (#%d). You move up if someone drops out."):format(pos))
            P.banner.box:SetFill("lagoonDeep", 1); P.banner.box:SetBorder("lagoon", 1); P.banner.t:SetTextColor(W.Color("lagoonText"))
            put(P.banner, 26, 8)
        elseif lu.full then
            P.banner.t:SetText(where == "in" and "Full, and you're in." or "Full. New sign-ups wait on standby.")
            P.banner.box:SetFill("lagoonDeep", 1); P.banner.box:SetBorder("lagoon", 1); P.banner.t:SetTextColor(W.Color("lagoonText"))
            put(P.banner, 26, 8)
        else
            y = y + 6
        end
        -- my answer
        P.capAns:SetText("YOUR ANSWER" .. (mine and "" or (W.Hex("crown") .. "  · not answered|r")))
        put(P.capAns, 12, 6)
        local bw = math.floor(((side:GetWidth() or 310) - 28 - 4 * 4) / 5)
        for k, b in ipairs(P.ans) do
            b:SetWidth(bw)
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", 14 + (k - 1) * (bw + 4), -y)
            b:SetOn(mine and mine.s == b.key)
            b:SetUsable(not past)
            b:Show()
        end
        y = y + 32
        local clash = (mine and (mine.s == "coming" or mine.s == "late")) and SU.Clashes(e) or {}
        if #clash > 0 then
            P.clash:SetText(("Overlaps %s at %s, which you're also coming to."):format(clash[1].title, CC.Clock(clash[1].t)))
            put(P.clash, 12, 6)
        end
        -- spec, soft reserve, note
        local _, myClass = UnitClass("player")
        local spec = SU.MySpec()
        local role = SU.MyRole()
        local roleLabel = role == "tank" and "Tank" or (role == "healer" and "Healer" or "DPS")
        P.spec:SetLabel(spec and (spec .. " · " .. roleLabel) or ("Pick spec · " .. roleLabel))
        P.specL:ClearAllPoints(); P.specL:SetPoint("TOPLEFT", 14, -(y + 7)); P.specL:Show()
        put(P.spec, 26, 6, (side:GetWidth() or 310) - 28 - 90, 90)
        local sys = CC.DB().system
        if sys == "sr" or sys == "hybrid" then
            local srId = mine and mine.sr or SU.Pending(e.id).sr
            local srName = srId and (CC.ItemInfo(srId) or ("Item " .. srId))
            P.sr:SetLabel(srName or "Pick an item")
            P.srL:ClearAllPoints(); P.srL:SetPoint("TOPLEFT", 14, -(y + 7)); P.srL:Show()
            P.sr:SetUsable(not past)
            put(P.sr, 26, 6, (side:GetWidth() or 310) - 28 - 90, 90)
        end
        P.noteL:ClearAllPoints(); P.noteL:SetPoint("TOPLEFT", 14, -(y + 8)); P.noteL:Show()
        P.noteIn:SetValue(mine and mine.n or SU.Pending(e.id).n or "")
        put(P.noteIn, 28, 12, (side:GetWidth() or 310) - 28 - 90, 90)
        -- who's in
        P.capIn:SetText((where == "in" and (W.Hex("mint") .. "You're in|r") or "Signed up") .. W.Hex("dim") .. "   " .. #lu.inn .. " / " .. lu.size ..
            (#lu.sb > 0 and (" · " .. #lu.sb .. " standby") or "") .. "|r")
        P.whoB:ClearAllPoints(); P.whoB:SetPoint("TOPRIGHT", -14, -(y - 4)); P.whoB:Show()
        put(P.capIn, 14, 8, (side:GetWidth() or 330) - 28 - 76)
        local tg = SU.Targets(e)
        for k, r in ipairs(SU.ROLES) do
            local row = P.roles[k]
            local have, need = lu.count[r.key], tg[r.key] or 0
            row.t:SetText(r.plural)
            row.c:SetText(have .. " / " .. need)
            put(row, 22, 2)
            local w = (side:GetWidth() or 310) - 28
            row.track:ClearAllPoints(); row.track:SetPoint("BOTTOMLEFT", 0, 2); row.track:SetWidth(w)
            row.bar:SetWidth(math.max(1, w * math.min(1, need > 0 and have / need or 1)))
            row.bar:SetVertexColor(W.Color(have >= need and "mint" or "crown"))
        end
        y = y + 6
        local c = SU.Counts(e)
        local noAns = L.CanEdit() and #SU.NoAnswerOnline(e) or nil
        local bottom = (side:GetHeight() or 570) - (L.CanEdit() and (14 + 3 * 32 + 6) or 14)
        if L.CanEdit() then
            -- standby, with a way to move people in
            if #lu.sb > 0 then
                local fit = math.max(0, math.floor((bottom - y - 20 - 16 - 18) / 24))
                P.capSb:SetText("Standby · " .. #lu.sb); put(P.capSb, 14, 4)
                local shown = math.min(#lu.sb, fit)
                for k = 1, shown do
                    local row, sbc = P.sb[k], lu.sb[k]
                    local rl = sbc.role == "tank" and "Tank" or (sbc.role == "healer" and "Healer" or "DPS")
                    row.t:SetText(k .. ". " .. CC.Colored(CC.Short(sbc.name), sbc.a.c) .. W.Hex("mute") .. " · " .. rl .. "|r")
                    row.b.name = sbc.name
                    row.b:SetUsable(not past)
                    put(row, 22, 2)
                end
                if #lu.sb > shown then P.more:SetText("+" .. (#lu.sb - shown) .. " more on standby · See all"); put(P.more, 12, 4) end
            end
        end
        -- the rest, then the buttons at the bottom
        local tail = ("Tentative %d · Bench %d · Absent %d%s"):format(c.tentative, c.bench, c.absent, noAns and (" · No answer " .. noAns) or "")
        P.counts:SetText(tail)
        if y + 14 <= bottom then put(P.counts, 12, 8) end
        if L.CanEdit() then
            local tw = math.floor(((side:GetWidth() or 310) - 28 - 8) / 3)
            for k, b in ipairs(P.tools) do
                local r, col = math.floor((k - 1) / 3), (k - 1) % 3
                b:SetWidth(tw)
                b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", 14 + col * (tw + 4), 14 + (2 - r) * 32)
                b:SetUsable(not past or b == P.del)
                b:Show()
            end
            P.tools[3]:SetLabel(noAns and noAns > 0 and ("Remind " .. noAns) or "Remind")
        end
    end

    --------------------------------------------------------------------
    refresh = function()
        if not page:IsVisible() then return end
        post:SetShown(L.CanEdit())
        month:SetText(MONTHS[view.m] .. " " .. view.y)
        layoutCal()
        -- Monday first
        local first = date("*t", time({ year = view.y, month = view.m, day = 1, hour = 12 })).wday   -- 1 = Sunday
        local lead = (first + 5) % 7
        for i, c in ipairs(cells) do
            local t = date("*t", time({ year = view.y, month = view.m, day = i - lead, hour = 12 }))
            paintCell(c, t.year, t.month, t.day, t.month == view.m)
        end
        paintSide()
        if who and who:IsShown() then fillWho() end
    end
    return refresh
end

CC.RegisterPage("signups", "Sign-ups", "signups", build)
CC:On("SIGNUPS", function() CC.Refresh("signups"); if who and who:IsShown() then fillWho() end end)
CC:On("ITEMS", function() CC.Refresh("signups") end)
CC:On("SYSTEM", function() CC.Refresh("signups") end)

CC.OpenSignupWho, CC.OpenSignupSR = openWho, openPicker

-- open the page on a raid
function CC.OpenSignup(id)
    local e = id and SU.Get(id)
    if e then local t = date("*t", e.t); view.y, view.m = t.year, t.month; selDay, selId = { t.year, t.month, t.day }, e.id end
    CC.Open("signups")
end

------------------------------------------------------------------------
-- after login: raids in the next week I haven't answered
------------------------------------------------------------------------
local nag
function CC.ShowSignupReminder(list)
    if not nag then
        local f = W.Window("ZugnomicsSignupReminder", 400, 100)
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        nag = f
        f.title = W.Text(f, 16, "text", "head"); f.title:SetPoint("TOPLEFT", 18, -16); f.title:SetText("Sign up for raids")
        f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4); f.sub:SetText("You haven't answered these yet.")
        local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -8, -8)
        close:SetScript("OnClick", function() f:Hide() end)
        f.rows = {}
        for k = 1, 4 do
            local r = CreateFrame("Frame", nil, f); r:SetHeight(34)
            r:SetPoint("TOPLEFT", 18, -60 - (k - 1) * 38); r:SetPoint("RIGHT", -18, 0)
            r.t = W.Text(r, 12, "text", "bold"); r.t:SetPoint("TOPLEFT", 0, -2); r.t:SetPoint("RIGHT", -170, 0); r.t:SetWordWrap(false)
            r.s = W.Text(r, 10, "mute"); r.s:SetPoint("TOPLEFT", r.t, "BOTTOMLEFT", 0, -2)
            r.yes = W.Button(r, "Coming", 76, 28, "primary"); r.yes:SetPoint("RIGHT", -84, 0)
            r.no = W.Button(r, "Can't", 76, 28, "ghost"); r.no:SetPoint("RIGHT", 0, 0)
            r.yes:SetScript("OnClick", function(self) SU.Answer(self.id, "coming"); r.done(self.id) end)
            r.no:SetScript("OnClick", function(self) SU.Answer(self.id, "absent"); r.done(self.id) end)
            r.done = function() local left = SU.Unanswered(); if #left == 0 then f:Hide() else CC.ShowSignupReminder(left) end end
            f.rows[k] = r
        end
        f.open = W.Button(f, "Open sign-ups", 130, 30, "quiet"); f.open:SetPoint("BOTTOMLEFT", 18, 14)
        f.open:SetScript("OnClick", function() f:Hide(); CC.OpenSignup(f.first) end)
        f.mute = W.Button(f, "Don't ask at login", 150, 30, "quiet"); f.mute:SetPoint("BOTTOMRIGHT", -18, 14)
        f.mute:SetScript("OnClick", function() CC.DB().suRemind = false; f:Hide(); CC.Print("Turned off. /zug signups remind turns it back on.") end)
    end
    local f = nag
    local n = math.min(#list, 4)
    for k, r in ipairs(f.rows) do
        local e = list[k]
        if k <= n then
            r.t:SetText(e.title)
            local lu = SU.Lineup(e)
            r.s:SetText(("%s · %s · %d/%d%s"):format(date("%A %b %d", e.t), CC.Clock(e.t), #lu.inn, lu.size, lu.full and " · full, you'd be on standby" or ""))
            r.yes.id, r.no.id = e.id, e.id
            r:Show()
        else r:Hide() end
    end
    f.first = list[1] and list[1].id
    f:SetHeight(60 + n * 38 + 56)
    f:Show()
end
