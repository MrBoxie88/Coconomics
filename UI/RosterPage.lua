local _, CC = ...
local W = CC.W
local RO = CC.Roster

-- Roster: everyone in the guild, with their gear, talents, professions and raid record.
local selName
local filter, sortBy, search = "online", "name", ""

local function ago(t)
    if not t then return "never" end
    local d = time() - t
    if d < 90 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    return math.floor(d / 86400 + 0.5) .. " days ago"
end
local function lastSeen(m)
    if m.online then return m.zone and m.zone ~= "" and ("Online · " .. m.zone) or "Online" end
    if not m.last then return "Offline" end
    if m.last < 1 then return "Seen today" end
    if m.last < 2 then return "Seen yesterday" end
    return ("Seen %d days ago"):format(math.floor(m.last))
end
local function qualityHex(link)
    local q = CC.LinkQuality(link) or 1
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return c and c.hex or "|cffffffff"
end

local function build(page)
    local head = CC.PageHeader(page, "Roster", "Gear, talents and professions of everyone in the guild")
    local ask = head:AddRight(W.Button(page, "Ask for updates", 140, 36, "ghost"))
    W.Tip(ask, "Ask for updates", "Everyone online with Coconomics sends their gear and talents again.")
    ask:SetScript("OnClick", function() RO.AskAll(true); CC.Print("Asked the guild for fresh profiles.") end)

    -- the list
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 16, -84); left:SetPoint("BOTTOMLEFT", 16, 16); left:SetWidth(470)
    local find = W.Input(left, 170, "Search names", nil, function(t) search = (t or ""):lower(); page.refresh() end)
    find:SetPoint("TOPLEFT", 0, 0)
    local seg = W.Segmented(left, { { "online", "Online" }, { "raid", "Group" }, { "all", "All" } }, function(k) filter = k; page.refresh() end, 32)
    seg:SetPoint("LEFT", find, "RIGHT", 8, 0)
    local sortSeg = W.Segmented(left, { { "name", "A–Z" }, { "ilvl", "iLvl" }, { "rank", "Rank" } }, function(k) sortBy = k; page.refresh() end, 32)
    sortSeg:SetPoint("TOPRIGHT", 0, 0)
    local cols = W.Columns(left, { { "Name", nil }, { "Lvl", 32, "CENTER" }, { "Spec", 104 }, { "iLvl", 40, "CENTER" }, { "Ench", 40, "CENTER" } })
    cols:SetPoint("TOPLEFT", 0, -44); cols:SetPoint("TOPRIGHT", 0, -44)
    local list = W.List(left, 34, function(row)
        row.sel = W.Box(row, "raise", "border", 7); row.sel:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(7, 7); row.dot:SetPoint("LEFT", 2, 0)
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub", "body", "CENTER"), W.Text(row, 11, "sub"), W.Text(row, 12, "text", "mono", "CENTER"), W.Text(row, 11, "sub", "body", "CENTER") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnClick", function(self) selName = self.data.name; page.refresh() end)
    end, function(row, m)
        cols:Layout(row, function(i) return row.cells[i] end)
        if m.name == selName then row.sel:Show() else row.sel:Hide() end
        row.dot:SetVertexColor(W.Color(m.online and "mint" or "mute"))
        row.cells[1]:SetText(CC.Colored(m.name, m.class) .. (m.rank and (W.Hex("mute") .. "  " .. m.rank .. "|r") or ""))
        row.cells[2]:SetText(m.lv and m.lv > 0 and m.lv or "")
        local spec, pts = RO.Spec(m.p)
        row.cells[3]:SetText(spec and (spec .. W.Hex("mute") .. " " .. pts .. "|r") or (W.Hex("mute") .. "—|r"))
        local il = RO.ItemLevel(m.p)
        row.cells[4]:SetText(il or (W.Hex("mute") .. "—|r"))
        if m.p and m.p.g then
            local miss = #RO.MissingEnchants(m.p)
            row.cells[5]:SetText(miss == 0 and (W.Hex("mint") .. "OK|r") or (W.Hex("coral") .. miss .. "|r"))
        else row.cells[5]:SetText(W.Hex("mute") .. "—|r") end
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4); list:SetPoint("BOTTOMRIGHT", 0, 22)
    local count = W.Text(left, 10, "mute"); count:SetPoint("BOTTOMLEFT", 2, 2)

    -- the player
    local right = CreateFrame("Frame", nil, page)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 16, 0); right:SetPoint("BOTTOMRIGHT", -16, 16)
    W.Box(right, "shell", "line", 12)
    local pname = W.Text(right, 20, "text", "head"); pname:SetPoint("TOPLEFT", 20, -18)
    local pline = W.Text(right, 12, "sub"); pline:SetPoint("TOPLEFT", pname, "BOTTOMLEFT", 0, -6); pline:SetPoint("RIGHT", -180, 0)
    pline:SetWordWrap(false)
    local psrc = W.Text(right, 10, "mute"); psrc:SetPoint("TOPLEFT", pline, "BOTTOMLEFT", 0, -4); psrc:SetPoint("RIGHT", -180, 0)
    psrc:SetWordWrap(false)
    local inspect = W.Button(right, "Inspect", 90, 30, "ghost"); inspect:SetPoint("TOPRIGHT", -16, -18)
    W.Tip(inspect, "Inspect", "Reads their gear and talents. They have to be in your group and close by.")
    inspect:SetScript("OnClick", function() if selName then RO.Inspect(selName) end end)
    local tabs = W.Segmented(right, { { "gear", "Gear" }, { "talents", "Talents" }, { "profile", "Profile" } }, function(k) right.tab = k; page.refresh() end, 32)
    tabs:SetPoint("TOPLEFT", 16, -86)
    right.tab = "gear"
    local summary = W.Text(right, 12, "text"); summary:SetPoint("LEFT", tabs, "RIGHT", 16, 0); summary:SetPoint("RIGHT", -16, 0)
    summary:SetWordWrap(false)
    local none = W.Text(right, 13, "dim", "body", "CENTER"); none:SetPoint("CENTER", 0, -20); none:SetWidth(420)

    -- gear: two columns of slots and the weapons under them
    local gear = CreateFrame("Frame", nil, right)
    gear:SetPoint("TOPLEFT", 16, -132); gear:SetPoint("BOTTOMRIGHT", -16, 16)
    gear.slots = {}
    for i, s in ipairs(RO.SLOTS) do
        local f = CreateFrame("Frame", nil, gear)
        f:SetHeight(38)
        f.icon = W.ItemIcon(f, 34); f.icon:SetPoint("LEFT", 0, 0)
        f.name = W.Text(f, 12, "text", "bold"); f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, -2); f.name:SetPoint("RIGHT", -4, 0)
        f.name:SetWordWrap(false)
        f.sub = W.Text(f, 10, "mute"); f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3); f.sub:SetPoint("RIGHT", -4, 0)
        f.sub:SetWordWrap(false)
        f.slot = s
        gear.slots[i] = f
    end
    gear:SetScript("OnSizeChanged", function(self)
        local w = (self:GetWidth() - 16) / 2
        for i, f in ipairs(self.slots) do
            f:ClearAllPoints(); f:SetWidth(i > 16 and (self:GetWidth() - 32) / 3 or w)
            if i <= 8 then f:SetPoint("TOPLEFT", 0, -(i - 1) * 42)
            elseif i <= 16 then f:SetPoint("TOPLEFT", w + 16, -(i - 9) * 42)
            else f:SetPoint("TOPLEFT", (i - 17) * ((self:GetWidth() - 32) / 3 + 16), -8 * 42 - 10) end
        end
    end)

    -- talents: the three trees side by side
    local tal = CreateFrame("Frame", nil, right)
    tal:SetPoint("TOPLEFT", 16, -132); tal:SetPoint("BOTTOMRIGHT", -16, 16)
    tal.trees = {}
    for i = 1, 3 do
        local t = CreateFrame("Frame", nil, tal)
        W.Box(t, "deep", "line", 10)
        t.name = W.Text(t, 14, "text", "head"); t.name:SetPoint("TOPLEFT", 14, -12); t.name:SetPoint("RIGHT", -50, 0)
        t.pts = W.Text(t, 22, "sunset", "head", "RIGHT"); t.pts:SetPoint("TOPRIGHT", -12, -8)
        t.list = W.Text(t, 11, "sub"); t.list:SetPoint("TOPLEFT", 14, -44); t.list:SetPoint("RIGHT", -10, 0)
        t.list:SetJustifyH("LEFT"); t.list:SetJustifyV("TOP"); t.list:SetSpacing(3); t.list:SetWordWrap(true)
        tal.trees[i] = t
    end
    tal:SetScript("OnSizeChanged", function(self)
        local w = (self:GetWidth() - 20) / 3
        for i, t in ipairs(self.trees) do
            t:ClearAllPoints(); t:SetPoint("TOPLEFT", (i - 1) * (w + 10), 0); t:SetWidth(w); t:SetPoint("BOTTOM", 0, 0)
        end
    end)

    -- profile: professions, resistances, attunements, raid record, notes
    local prof = CreateFrame("Frame", nil, right)
    prof:SetPoint("TOPLEFT", 16, -132); prof:SetPoint("BOTTOMRIGHT", -16, 16)
    prof.blocks = {}
    local function block(title, col, y)
        local cap = W.Text(prof, 10, "dim", "bold"); cap:SetText(title:upper())
        local t = W.Text(prof, 12, "text"); t:SetJustifyH("LEFT"); t:SetJustifyV("TOP"); t:SetSpacing(4); t:SetWordWrap(true)
        t:SetPoint("TOPLEFT", cap, "BOTTOMLEFT", 0, -6)
        prof.blocks[#prof.blocks + 1] = { cap = cap, t = t, col = col, y = y }
        return t
    end
    prof.raid = block("Raids (last 30 days)", 1, 0)
    prof.prof = block("Professions", 2, 0)
    prof.res = block("Resistances", 1, 150)
    prof.att = block("Attunements", 2, 150)
    prof.notes = block("Notes", 1, 250)
    prof:SetScript("OnSizeChanged", function(self)
        local w = (self:GetWidth() - 24) / 2
        for _, b in ipairs(self.blocks) do
            b.cap:ClearAllPoints(); b.cap:SetPoint("TOPLEFT", (b.col - 1) * (w + 24), -b.y)
            b.t:SetWidth(b.col == 1 and b == self.blocks[5] and self:GetWidth() or w)
        end
    end)

    local function showTab(tab, has)
        gear:SetShown(has and tab == "gear"); tal:SetShown(has and tab == "talents"); prof:SetShown(tab == "profile")
    end

    local function fillPlayer(m)
        local p = m.p
        pname:SetText(CC.Colored(m.name, m.class))
        local cls = m.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class] or (m.class:sub(1, 1) .. m.class:sub(2):lower())) or ""
        local bits = {}
        if m.lv and m.lv > 0 then bits[#bits + 1] = "Level " .. m.lv .. " " .. cls end
        if m.rank then bits[#bits + 1] = m.rank end
        bits[#bits + 1] = m.guild and lastSeen(m) or "In your group"
        pline:SetText(table.concat(bits, " · "))
        if p then
            psrc:SetText(p.src == "inspect" and ("Inspected " .. ago(p.t)) or (("Coconomics %s · updated %s"):format(p.v or "", ago(p.t))))
        else
            psrc:SetText("No gear or talents yet: they share them when they log in with Coconomics, or inspect them in your group.")
        end
        inspect:SetShown(m.inRaid and m.name ~= CC.Me())
        inspect:SetUsable(RO.CanInspect(m.name))

        local tab = right.tab
        tabs:Select(tab)
        local hasGear = p and p.g and next(p.g) ~= nil
        local hasTal = p and p.tl and p.tl[1] ~= nil
        local has = (tab == "gear" and hasGear) or (tab == "talents" and hasTal)
        showTab(tab, has)
        none:SetShown(tab ~= "profile" and not has)
        none:SetText(tab == "gear" and "No gear seen yet." or "No talents seen yet.")

        -- gear
        if tab == "gear" then
            local il, loading = RO.ItemLevel(p)
            local miss = RO.MissingEnchants(p)
            summary:SetText(hasGear and (("Item level %s%s · %s"):format(il or "?", loading and "+" or "",
                #miss == 0 and (W.Hex("mint") .. "everything enchanted|r") or (W.Hex("coral") .. #miss .. " missing enchant" .. (#miss == 1 and "" or "s") .. ": " .. table.concat(miss, ", ") .. "|r"))) or "")
            for _, f in ipairs(gear.slots) do
                local slot = f.slot[1]
                local str = hasGear and p.g[slot] or nil
                local link = str and RO.LinkFor(str)
                f.icon:SetItem(link)
                if link then
                    local name, _, ilvl = CC.ItemInfo(link)
                    f.name:SetText(qualityHex(link) .. (name or ("Item " .. (CC.ItemID(link) or "?"))) .. "|r")
                    local sub = f.slot[2] .. (ilvl and ilvl > 0 and (" · " .. ilvl) or "")
                    if RO.ENCHANTABLE[slot] then
                        local _, _, _, loc = CC.ItemInfo(link)
                        local needs = slot ~= 17 or loc == "INVTYPE_SHIELD" or loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND"
                        if needs then sub = sub .. (RO.Enchanted(str) and (W.Hex("mint") .. " · enchanted|r") or (W.Hex("coral") .. " · no enchant|r")) end
                    end
                    f.sub:SetText(sub)
                else
                    f.name:SetText(W.Hex("mute") .. "Empty|r")
                    f.sub:SetText(f.slot[2])
                end
            end
        elseif tab == "talents" then
            local spec, pts = RO.Spec(p)
            summary:SetText(spec and (spec .. W.Hex("mute") .. "  " .. pts .. "|r") or "")
            for i, t in ipairs(tal.trees) do
                local x = hasTal and p.tl[i]
                t:SetShown(x ~= nil and x ~= false)
                if x then
                    t.name:SetText(x.n)
                    t.pts:SetText(x.p or 0)
                    local lines = {}
                    for item in (x.t or ""):gmatch("[^;]+") do
                        local n, r, mx = item:match("^(.-) (%d+)/(%d+)$")
                        if n then lines[#lines + 1] = (r == mx and W.Hex("text") or W.Hex("sub")) .. n .. "|r " .. W.Hex("sunset") .. r .. "/" .. mx .. "|r" end
                    end
                    t.list:SetText(#lines > 0 and table.concat(lines, "\n") or (W.Hex("mute") .. "Nothing in this tree|r"))
                end
            end
        else
            local rec = RO.Record(m.name)
            summary:SetText("")
            local raid = {}
            if rec.att then raid[#raid + 1] = ("Attendance %d%%%s"):format(rec.att, rec.total and (W.Hex("mute") .. (" (%d of %d)"):format(rec.there or 0, rec.total) .. "|r") or "") end
            raid[#raid + 1] = ("Items won: %d"):format(rec.won30)
            if rec.last then raid[#raid + 1] = "Last item: " .. (rec.last.l or "?") .. W.Hex("mute") .. " · " .. CC.Ago(rec.last.t) .. "|r" end
            prof.raid:SetText(table.concat(raid, "\n"))
            prof.prof:SetText(p and p.pr and #p.pr > 0 and table.concat(p.pr, "\n") or (W.Hex("mute") .. "Not shared|r"))
            if p and p.rs then
                local parts = {}
                for _, r in ipairs(CC.GearCheck.RES) do parts[#parts + 1] = r[2] .. " " .. (p.rs[r[3]] or 0) end
                prof.res:SetText(table.concat(parts, "  ·  "))
            else prof.res:SetText(W.Hex("mute") .. "Not shared|r") end
            if p and p.at then
                local parts = {}
                for _, a in ipairs(CC.GearCheck.ATT) do parts[#parts + 1] = a[2] .. ": " .. (p.at[a[1]] and (W.Hex("mint") .. "attuned|r") or (W.Hex("coral") .. "not attuned|r")) end
                prof.att:SetText(table.concat(parts, "\n"))
            else prof.att:SetText(W.Hex("mute") .. "Not shared|r") end
            local notes = {}
            if m.note and m.note ~= "" then notes[#notes + 1] = "Guild note: " .. m.note end
            if m.onote and m.onote ~= "" and (not CanViewOfficerNote or CanViewOfficerNote()) then notes[#notes + 1] = "Officer note: " .. m.onote end
            prof.notes:SetText(#notes > 0 and table.concat(notes, "\n") or (W.Hex("mute") .. "None|r"))
        end
    end

    function page.refresh()
        -- ask the server for a fresh guild list now and then (it answers with GUILD_ROSTER_UPDATE)
        if not page.askedRoster or GetTime() - page.askedRoster > 30 then
            page.askedRoster = GetTime()
            if GuildRoster then GuildRoster() elseif C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        end
        local all = RO.Members()
        local rows = {}
        for _, m in ipairs(all) do
            local ok = (filter == "all") or (filter == "online" and m.online) or (filter == "raid" and m.inRaid)
            if ok and search ~= "" and not m.name:lower():find(search, 1, true) then ok = false end
            if ok then rows[#rows + 1] = m end
        end
        table.sort(rows, function(a, b)
            if sortBy == "ilvl" then
                local x, y = RO.ItemLevel(a.p) or 0, RO.ItemLevel(b.p) or 0
                if x ~= y then return x > y end
            elseif sortBy == "rank" then
                local x, y = a.ri or 99, b.ri or 99
                if x ~= y then return x < y end
            end
            if a.online ~= b.online then return a.online end
            return a.name < b.name
        end)
        seg:Select(filter); sortSeg:Select(sortBy)
        list:SetData(rows)
        local shared = 0
        for _, m in ipairs(all) do if m.p then shared = shared + 1 end end
        count:SetText(("%d shown · %d of %d with gear and talents"):format(#rows, shared, #all))
        local sel
        for _, m in ipairs(all) do if m.name == selName then sel = m end end
        if not sel then sel = rows[1]; selName = sel and sel.name end
        right:SetShown(sel ~= nil)
        if sel then fillPlayer(sel) end
    end
    RO.AskAll()
    return page.refresh
end

CC.RegisterPage("roster", "Roster", "groups", build)
CC:On("ROSTER", function() CC.Refresh("roster") end)
CC:On("ITEMS", function() CC.Refresh("roster") end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("GUILD_ROSTER_UPDATE")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")   -- item names and levels coming in
local queued
ev:SetScript("OnEvent", function()
    if queued then return end
    queued = true
    C_Timer.After(1, function() queued = false; CC.Refresh("roster") end)
end)
