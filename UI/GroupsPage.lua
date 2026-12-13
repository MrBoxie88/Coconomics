local _, CC = ...
local W = CC.W
local G = CC.Groups

-- Groups: eight groups of five, saved setups, applied to the raid.
local ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function build(page)
    local P = { sel = nil, tab = "raid", cls = nil, drag = nil }
    local head = CC.PageHeader(page, "Groups", "")
    local apply = head:AddRight(W.Button(page, "Apply to raid", 140, 36, "primary"))
    local save = head:AddRight(W.Button(page, "Save", 80, 36, "ghost"))
    local export = head:AddRight(W.Button(page, "Export", 90, 36, "ghost"))
    local import = head:AddRight(W.Button(page, "Import", 90, 36, "ghost"))

    -- toolbar
    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", 0, -68); bar:SetPoint("TOPRIGHT", 0, -68); bar:SetHeight(58)
    local bl = W.Line(bar, "lineSoft"); bl:SetPoint("BOTTOMLEFT"); bl:SetPoint("BOTTOMRIGHT")
    local load = W.Button(bar, "Load setup…", 200, 36, "ghost")
    load:SetPoint("LEFT", 22, 0)
    local title = W.Input(bar, 190, "Setup title", function(text)
        local s = G.Current()
        if CC.Trim(text) ~= "" then s.name = CC.Trim(text); CC:Fire("GROUPS") end
    end)
    title:SetPoint("LEFT", load, "RIGHT", 8, 0)
    local fromRaid = W.Button(bar, "From raid", 96, 36, "quiet")
    fromRaid:SetPoint("LEFT", title, "RIGHT", 8, 0)
    local clear = W.Button(bar, "Clear", 70, 36, "quiet")
    clear:SetPoint("LEFT", fromRaid, "RIGHT", 6, 0)
    local del = W.Button(bar, "Delete", 76, 36, "danger")
    del:SetPoint("LEFT", clear, "RIGHT", 6, 0)
    local pills = {}
    for i, r in ipairs({ { "T", "lagoonText" }, { "H", "mint" }, { "D", "sunset" } }) do
        local p = W.Pill(bar, 11)
        p.role, p.color = r[1], r[2]
        pills[i] = p
    end
    pills[3]:SetPoint("RIGHT", -22, 0)
    pills[2]:SetPoint("RIGHT", pills[3], "LEFT", -6, 0)
    pills[1]:SetPoint("RIGHT", pills[2], "LEFT", -6, 0)

    -- the setup menu
    local menu = CreateFrame("Frame", nil, page)
    menu:SetFrameStrata("DIALOG"); menu:SetWidth(240); menu:Hide()
    W.Box(menu, "raise", "border", 10)
    menu.rows = {}
    local function openMenu()
        local list = G.List()
        for _, r in ipairs(menu.rows) do r:Hide() end
        local items = { { label = "New setup", fn = function() CC.DB().groups.cur = nil; CC.DB().groups.work = G.New("New setup"); CC:Fire("GROUPS") end } }
        for i, s in ipairs(list) do items[#items + 1] = { label = s.name .. "  (" .. G.Count(s) .. ")", fn = function() G.Select(i) end, on = G.CurrentIndex() == i } end
        for i, it in ipairs(items) do
            local r = menu.rows[i]
            if not r then
                r = CreateFrame("Button", nil, menu)
                r:SetHeight(30); r:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 30); r:SetPoint("RIGHT", -6, 0)
                r.hl = W.Box(r, "hover", nil, 6); r.hl:Hide()
                r.t = W.Text(r, 12, "text", "bold"); r.t:SetPoint("LEFT", 10, 0); r.t:SetPoint("RIGHT", -10, 0)
                r:SetScript("OnEnter", function(self) self.hl:Show() end)
                r:SetScript("OnLeave", function(self) self.hl:Hide() end)
                menu.rows[i] = r
            end
            r.t:SetText(it.label); r.t:SetTextColor(W.Color(it.on and "lagoonText" or (i == 1 and "sunset" or "text")))
            r:SetScript("OnClick", function() menu:Hide(); it.fn() end)
            r:Show()
        end
        menu:SetHeight(12 + #items * 30)
        menu:ClearAllPoints(); menu:SetPoint("TOPLEFT", load, "BOTTOMLEFT", 0, -4)
        menu:Show()
    end
    load:SetScript("OnClick", function() if menu:IsShown() then menu:Hide() else openMenu() end end)

    -- the floating name while dragging
    local ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetFrameStrata("TOOLTIP"); ghost:SetSize(140, 28); ghost:Hide()
    W.Box(ghost, "raise", "lagoon", 7)
    ghost.t = W.Text(ghost, 12, "text", "bold", "CENTER"); ghost.t:SetPoint("CENTER")
    ghost:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        self:ClearAllPoints(); self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s + 70, y / s - 14)
    end)

    -- right: players
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -126); aside:SetPoint("BOTTOMRIGHT", 0, 0); aside:SetWidth(276)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local tabs = W.Segmented(aside, { { "raid", "Raid" }, { "roster", "Saved" }, { "guild", "Guild" } }, function(k) P.tab = k; page.refresh() end, 34)
    tabs:SetPoint("TOPLEFT", 16, -16)
    local chips = {}
    local function chip(key, label, x, y)
        local c = W.Button(aside, label, 60, 26, "quiet")
        c.fontSize = 10
        c:SetWidth(math.ceil(c.label:GetStringWidth() or 36) + 18)
        c:SetPoint("TOPLEFT", x, y)
        if key then c.textRGB = { CC.ClassColor(key) } end
        c:SetScript("OnClick", function() P.cls = key; page.refresh() end)
        c.key = key
        chips[#chips + 1] = c
        return c
    end
    do
        local x, y = 16, -60
        local all = chip(nil, "All", x, y); x = x + all:GetWidth() + 4
        for _, k in ipairs(ORDER) do
            local word = CC.Groups.CLASSES[k]
            local c = chip(k, word, x, y)
            if x + c:GetWidth() > 260 then x, y = 16, y - 30; c:ClearAllPoints(); c:SetPoint("TOPLEFT", x, y) end
            x = x + c:GetWidth() + 4
        end
        P.chipsBottom = y - 30
    end
    local listCap = W.Text(aside, 10, "dim", "bold")
    listCap:SetPoint("TOPLEFT", 18, P.chipsBottom - 8)

    local function slotUnderCursor()
        for g = 1, 8 do for k = 1, 5 do local sl = P.slots[g][k]; if sl:IsVisible() and sl:IsMouseOver() then return g, k end end end
    end
    local function startDrag(name)
        P.drag = name
        ghost.t:SetText(name); ghost:Show()
    end
    local function stopDrag()
        local name = P.drag
        P.drag = nil; ghost:Hide()
        if not name then return end
        local s = G.Current()
        local g, k = slotUnderCursor()
        if g then G.Place(s, name, g, k)
        elseif aside:IsMouseOver() then
            local og, ok = G.Find(s, name)
            if og then G.Remove(s, og, ok) end
        end
    end

    local people = W.List(aside, 32, function(row)
        row.box = W.Box(row, "shell", "border", 7)
        row.name = W.Text(row, 13, "text", "bold"); row.name:SetPoint("LEFT", 10, 0)
        row.where = W.Text(row, 11, "mute", "body", "RIGHT"); row.where:SetPoint("RIGHT", -10, 0)
        row:RegisterForDrag("LeftButton")
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnDragStart", function(self) if self.data then startDrag(self.data.name) end end)
        row:SetScript("OnDragStop", stopDrag)
        row:SetScript("OnClick", function(self, button)
            local d = self.data
            if not d then return end
            if button == "RightButton" then
                if CC.RaidNight then
                    local onBench = false
                    for _, n in ipairs(CC.RaidNight.Bench()) do if n == d.name then onBench = true end end
                    if onBench then CC.RaidNight.BenchRemove(d.name) else CC.RaidNight.BenchAdd(d.name) end
                    page.refresh()
                end
                return
            end
            local s = G.Current()
            local g, k
            if P.sel then g, k = P.sel[1], P.sel[2]
            else
                for gg = 1, 8 do for kk = 1, 5 do if not g and not s.groups[gg][kk] then g, k = gg, kk end end end
            end
            if g then P.sel = nil; G.Place(s, d.name, g, k) end
        end)
        W.Tip(row, function(self) return self.data and self.data.name end, "Click to place, drag onto a slot, right-click to put on or take off the bench.")
    end, function(row, d)
        row.name:SetText(CC.Colored(d.name, d.class))
        row.name:SetAlpha(d.where and 0.55 or 1)
        if d.where then row.box:SetFill(0, 0, 0, 0); row.box:SetBorder(0, 0, 0, 0) else row.box:SetFill("shell", 1); row.box:SetBorder("border", 1) end
        row.where:SetText((d.bench and (W.Hex("sunset") .. "bench|r  ") or "") .. (d.where and ("Group " .. d.where) or "Not placed"))
    end, 3)
    people:SetPoint("TOPLEFT", 14, P.chipsBottom - 26); people:SetPoint("BOTTOMRIGHT", -10, 12)

    -- the eight groups
    local area = CreateFrame("Frame", nil, page)
    area:SetPoint("TOPLEFT", 0, -126); area:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", 0, 0)
    P.cards, P.slots = {}, {}
    for g = 1, 8 do
        local c = CreateFrame("Frame", nil, area)
        W.Box(c, "shell", "line", 10)
        c.t = W.Text(c, 13, "sunset", "head"); c.t:SetPoint("TOPLEFT", 12, -10); c.t:SetText("Group " .. g)
        c.n = W.Text(c, 11, "mute", "mono", "RIGHT"); c.n:SetPoint("TOPRIGHT", -12, -12)
        P.cards[g] = c
        P.slots[g] = {}
        for k = 1, 5 do
            local sl = CreateFrame("Button", nil, c)
            sl:SetHeight(34)
            sl:SetPoint("TOPLEFT", 8, -34 - (k - 1) * 38); sl:SetPoint("RIGHT", -8, 0)
            sl.box = W.Box(sl, "raise", "line", 7)
            sl.name = W.Text(sl, 13, "text", "bold"); sl.name:SetPoint("LEFT", 10, 0); sl.name:SetPoint("RIGHT", -40, 0)
            sl.role = W.Text(sl, 10, "mute", "bold", "RIGHT"); sl.role:SetPoint("RIGHT", -10, 0)
            sl:RegisterForDrag("LeftButton")
            sl:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            sl:SetScript("OnDragStart", function(self) if self.who then startDrag(self.who) end end)
            sl:SetScript("OnDragStop", stopDrag)
            sl:SetScript("OnClick", function(self, button)
                local s = G.Current()
                if button == "RightButton" then
                    if self.who then G.CycleRole(s, self.who) end
                    return
                end
                local on = P.sel and P.sel[1] == g and P.sel[2] == k
                if on and self.who then P.sel = nil; G.Remove(s, g, k)
                else P.sel = { g, k }; page.refresh() end
            end)
            W.Tip(sl, function(self) return self.who end, "Click to select, click again to empty. Right-click changes the role. Drag to move.")
            P.slots[g][k] = sl
        end
    end
    local hint = W.Text(area, 11, "mute")
    hint:SetText("Drag players between groups, or click a slot and then a name. Apply moves the raid: raid leader or assistant, out of combat.")

    local function layout()
        local w = (area:GetWidth() or 760) - 40
        local cw = (w - 36) / 4
        local ch = 34 + 5 * 38 + 6
        for g = 1, 8 do
            local c = P.cards[g]
            local col, rowi = (g - 1) % 4, math.floor((g - 1) / 4)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 20 + col * (cw + 12), -16 - rowi * (ch + 12))
            c:SetSize(cw, ch)
        end
        hint:ClearAllPoints(); hint:SetPoint("TOPLEFT", 22, -16 - 2 * (ch + 12)); hint:SetPoint("RIGHT", -20, 0)
        hint:SetWordWrap(true)
    end
    area:SetScript("OnSizeChanged", layout)

    -- buttons
    fromRaid:SetScript("OnClick", function() G.FromRaid(G.Current()) end)
    clear:SetScript("OnClick", function() G.Clear(G.Current()) end)
    del:SetScript("OnClick", function()
        local i = G.CurrentIndex()
        if not i then G.Clear(G.Current()); return end
        W.Confirm("Delete setup", "Delete \"" .. (G.Current().name or "this setup") .. "\"?", "Delete", function() G.Delete(i) end)
    end)
    save:SetScript("OnClick", function()
        local s = G.Current()
        W.Prompt("Save setup", "A name for this setup. Saving under an existing name replaces it.", s.name or "", "Save", function(name)
            if name ~= "" then G.Save(G.CurrentIndex() and s or G.Duplicate(s), name) end
        end)
    end)
    export:SetScript("OnClick", function() local s = G.Current(); W.CopyBox("Group setup · " .. (s.name or ""), G.Export(s, true)) end)
    import:SetScript("OnClick", function()
        W.Prompt("Import a setup", "Paste a setup: 1-Name,Name,2-Name,... A line starting with # names it. FojjiCore setups work too.", "", "Import", function(text)
            local n = G.Import(text, "Imported")
            CC.Print(n > 0 and (("Imported %d setup%s."):format(n, n == 1 and "" or "s")) or "Nothing to import - expected 1-Name,Name,2-Name,...")
        end)
    end)
    apply:SetScript("OnClick", function() G.Apply(G.Current()) end)

    function page.refresh()
        layout()
        local s = G.Current()
        title:SetValue(s.name or "")
        load:SetLabel(G.CurrentIndex() and (s.name or "Setup") or "Load setup…")
        local roster = G.RaidRoster()
        local inRaid, classOf = {}, {}
        for _, p in ipairs(roster) do inRaid[p.name] = true; classOf[p.name] = p.class end
        local zone = GetInstanceInfo and GetInstanceInfo() or nil
        local placed = G.Count(s)
        local missing = 0
        for g = 1, 8 do for k = 1, 5 do local n = s.groups[g][k]; if n and not inRaid[n] and not G.CLASSES[(n or ""):upper()] then missing = missing + 1 end end end
        head.sub:SetText(((IsInRaid and IsInRaid()) and ((zone or "Raid") .. " · " .. #roster .. " in raid · ") or "Not in a raid · ")
            .. placed .. " placed" .. (missing > 0 and (" · " .. missing .. " not in the raid") or ""))
        -- slots
        local counts = { T = 0, H = 0, D = 0 }
        for g = 1, 8 do
            local n = 0
            for k = 1, 5 do
                local sl = P.slots[g][k]
                local who = s.groups[g][k]
                sl.who = who
                local on = P.sel and P.sel[1] == g and P.sel[2] == k
                if who then
                    n = n + 1
                    local role = G.Role(s, who)
                    counts[role] = counts[role] + 1
                    sl.name:SetText(CC.Colored(who, classOf[who] or CC.ClassOf(who)))
                    sl.name:SetAlpha((inRaid[who] or not IsInRaid()) and 1 or 0.5)
                    sl.role:SetText(G.ROLE_LABEL[role]:upper())
                    sl.role:SetTextColor(W.Color(role == "T" and "lagoonText" or (role == "H" and "mint" or "mute")))
                    sl.box:SetFill(on and "lagoonDeep" or "raise", 1); sl.box:SetBorder(on and "lagoon" or "line", 1)
                else
                    sl.name:SetText(W.Hex("mute") .. "Empty|r"); sl.name:SetAlpha(1)
                    sl.role:SetText("")
                    sl.box:SetFill(on and "lagoonDeep" or "deep", on and 1 or 0.4); sl.box:SetBorder(on and "lagoon" or "border", 1)
                end
            end
            P.cards[g].n:SetText(n .. "/5")
        end
        pills[1]:Set("Tanks " .. counts.T, W.Color("lagoonText"))
        pills[2]:Set("Healers " .. counts.H, W.Color("mint"))
        pills[3]:Set("DPS " .. counts.D, W.Color("sunset"))

        -- the player list
        tabs:Select(P.tab)
        for _, c in ipairs(chips) do c:SetOn(c.key == P.cls) end
        local src = {}
        if P.tab == "raid" then src = roster
        elseif P.tab == "guild" then src = G.GuildOnline()
        else
            local seen = {}
            for _, st in ipairs(G.List()) do
                for g = 1, 8 do for k = 1, 5 do local n = st.groups[g][k]; if n and not seen[n] and not G.CLASSES[n:upper()] then seen[n] = true; src[#src + 1] = { name = n, class = CC.ClassOf(n) } end end end
            end
        end
        local bench = {}
        if CC.RaidNight then for _, n in ipairs(CC.RaidNight.Bench()) do bench[n] = true end end
        local rows = {}
        for _, p in ipairs(src) do
            if not P.cls or p.class == P.cls then
                rows[#rows + 1] = { name = p.name, class = p.class, where = (G.Find(s, p.name)), bench = bench[p.name] }
            end
        end
        table.sort(rows, function(a, b)
            if (a.where ~= nil) ~= (b.where ~= nil) then return a.where == nil end
            return a.name < b.name
        end)
        listCap:SetText(({ raid = "IN THE RAID", roster = "IN SAVED SETUPS", guild = "GUILD ONLINE" })[P.tab] .. " · " .. #rows)
        people:SetData(rows)
        apply:SetUsable(IsInRaid and IsInRaid() and G.CanMove() and not G.Busy() and placed > 0)
        apply:SetLabel(G.Busy() and "Applying…" or "Apply to raid")
        del:SetUsable(G.CurrentIndex() ~= nil or placed > 0)
    end
    return page.refresh
end

CC.RegisterPage("groups", "Groups", "groups", build)
CC:On("GROUPS", function() CC.Refresh("groups") end)
CC:On("BENCH", function() CC.Refresh("groups") end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:SetScript("OnEvent", function() CC.Refresh("groups") end)
