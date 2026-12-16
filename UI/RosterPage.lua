local _, CC = ...
local W = CC.W
local RO = CC.Roster

-- Roster: everyone in the guild. Pick someone to see their raid record, professions,
-- resistances, attunements and guild notes.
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
local function className(token)
    if not token then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or (token:sub(1, 1) .. token:sub(2):lower())
end

local function build(page)
    local head = CC.PageHeader(page, "Roster", "Professions, attunements and raid records of everyone in the guild")
    local ask = head:AddRight(W.Button(page, "Ask for updates", 140, 36, "ghost"))
    W.Tip(ask, "Ask for updates", "Everyone online with Coconomics sends their profile again.")
    ask:SetScript("OnClick", function() RO.AskAll(true); CC.Print("Asked the guild for fresh profiles.") end)

    ------------------------------------------------------------------
    -- the list
    ------------------------------------------------------------------
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 16, -84); left:SetPoint("BOTTOMLEFT", 16, 16); left:SetWidth(420)
    local find = W.Input(left, 420, "Search names", nil, function(t) search = (t or ""):lower(); page.refresh() end)
    find:SetPoint("TOPLEFT", 0, 0)
    local seg = W.Segmented(left, { { "online", "Online" }, { "raid", "Group" }, { "all", "All" } }, function(k) filter = k; page.refresh() end, 30)
    seg:SetPoint("TOPLEFT", find, "BOTTOMLEFT", 0, -8)
    local sortSeg = W.Segmented(left, { { "name", "A–Z" }, { "rank", "Rank" }, { "att", "Attend." } }, function(k) sortBy = k; page.refresh() end, 30)
    sortSeg:SetPoint("TOPRIGHT", find, "BOTTOMRIGHT", 0, -8)
    local cols = W.Columns(left, { { "Name", nil }, { "Lvl", 34, "CENTER" }, { "Rank", 96 }, { "Attend.", 56, "CENTER" } })
    cols:SetPoint("TOPLEFT", 0, -84); cols:SetPoint("TOPRIGHT", 0, -84)
    local list = W.List(left, 30, function(row)
        row.sel = W.Box(row, "raise", "border", 7); row.sel:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(6, 6); row.dot:SetPoint("LEFT", 3, 0)
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub", "body", "CENTER"), W.Text(row, 11, "sub"), W.Text(row, 12, "text", "mono", "CENTER") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnClick", function(self) selName = self.data.name; page.refresh() end)
    end, function(row, m)
        cols:Layout(row, function(i) return row.cells[i] end)
        if m.name == selName then row.sel:Show() else row.sel:Hide() end
        row.dot:SetVertexColor(W.Color(m.online and "mint" or "mute"))
        row.cells[1]:SetText(CC.Colored(m.name, m.class))
        row.cells[2]:SetText(m.lv and m.lv > 0 and m.lv or "")
        row.cells[3]:SetText(m.rank or (W.Hex("mute") .. "Group|r"))
        row.cells[4]:SetText(m.att and (m.att .. "%") or (W.Hex("mute") .. "—|r"))
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4); list:SetPoint("BOTTOMRIGHT", 0, 22)
    local count = W.Text(left, 10, "mute"); count:SetPoint("BOTTOMLEFT", 2, 2)

    ------------------------------------------------------------------
    -- the player
    ------------------------------------------------------------------
    local right = CreateFrame("Frame", nil, page)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 14, 0); right:SetPoint("BOTTOMRIGHT", -16, 16)
    W.Box(right, "shell", "line", 12)

    local crest = CreateFrame("Frame", nil, right)
    crest:SetSize(52, 52); crest:SetPoint("TOPLEFT", 16, -14)
    crest.ring = crest:CreateTexture(nil, "BORDER"); crest.ring:SetTexture(W.MEDIA .. "circle"); crest.ring:SetAllPoints()
    crest.inner = crest:CreateTexture(nil, "ARTWORK"); crest.inner:SetTexture(W.MEDIA .. "circle"); crest.inner:SetPoint("TOPLEFT", 3, -3); crest.inner:SetPoint("BOTTOMRIGHT", -3, 3)
    crest.inner:SetVertexColor(W.Color("deep"))
    crest.icon = crest:CreateTexture(nil, "OVERLAY"); crest.icon:SetPoint("TOPLEFT", 4, -4); crest.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    local pname = W.Text(right, 22, "text", "head"); pname:SetPoint("TOPLEFT", crest, "TOPRIGHT", 12, -2)
    local pline = W.Text(right, 12, "sub"); pline:SetPoint("TOPLEFT", pname, "BOTTOMLEFT", 0, -5); pline:SetPoint("RIGHT", -210, 0)
    pline:SetWordWrap(false)
    local psrc = W.Text(right, 10, "mute"); psrc:SetPoint("TOPLEFT", pline, "BOTTOMLEFT", 0, -4); psrc:SetPoint("RIGHT", -210, 0)
    psrc:SetWordWrap(false)
    local bigA = W.Text(right, 26, "text", "head", "CENTER"); bigA:SetPoint("TOPRIGHT", -112, -12); bigA:SetWidth(96)
    local capA = W.Text(right, 10, "dim", "body", "CENTER"); capA:SetPoint("TOP", bigA, "BOTTOM", 0, -2); capA:SetWidth(110)
    local bigB = W.Text(right, 26, "text", "head", "CENTER"); bigB:SetPoint("TOPRIGHT", -14, -12); bigB:SetWidth(96)
    local capB = W.Text(right, 10, "dim", "body", "CENTER"); capB:SetPoint("TOP", bigB, "BOTTOM", 0, -2); capB:SetWidth(96)
    local rule = W.Line(right, "line"); rule:SetPoint("TOPLEFT", 16, -84); rule:SetPoint("TOPRIGHT", -16, -84)

    local prof = CreateFrame("Frame", nil, right)
    prof:SetPoint("TOPLEFT", 20, -102); prof:SetPoint("BOTTOMRIGHT", -20, 12)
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
    prof.notes = block("Notes", 1, 260)
    local function layout(self)
        local w = ((self:GetWidth() or 600) - 24) / 2
        for k, b in ipairs(self.blocks) do
            b.cap:ClearAllPoints(); b.cap:SetPoint("TOPLEFT", (b.col - 1) * (w + 24), -b.y)
            b.t:SetWidth(k == 5 and (self:GetWidth() or 600) or w)
        end
    end
    prof:SetScript("OnSizeChanged", layout)
    layout(prof)

    local function fillPlayer(m)
        local p = m.p
        local r, g, b = CC.ClassColor(m.class)
        crest.ring:SetVertexColor(r or 0.6, g or 0.6, b or 0.6)
        local coords = m.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
        if coords then crest.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles"); crest.icon:SetTexCoord(unpack(coords)); crest.icon:Show()
        else crest.icon:Hide() end
        pname:SetText(CC.Colored(m.name, m.class))
        local bits = {}
        if m.lv and m.lv > 0 then bits[#bits + 1] = "Level " .. m.lv end
        if p and p.r then bits[#bits + 1] = p.r end
        if m.class then bits[#bits + 1] = className(m.class) end
        if m.rank then bits[#bits + 1] = m.rank end
        bits[#bits + 1] = m.guild and lastSeen(m) or "In your group"
        pline:SetText(table.concat(bits, " · "))
        psrc:SetText(p and (("Profile from %s · Coconomics %s"):format(ago(p.t), p.v or "")) or "No profile yet: they share one when they log in with Coconomics.")

        local rec = m.rec or RO.Record(m.name)
        bigA:SetText(rec.won30); capA:SetText("Items won · 30 days")
        bigB:SetText(rec.att and (rec.att .. "%") or "—"); capB:SetText("Attendance")

        local raid = {}
        if rec.att then raid[#raid + 1] = ("Attendance %d%%%s"):format(rec.att, rec.total and (W.Hex("mute") .. (" (%d of %d)"):format(rec.there or 0, rec.total) .. "|r") or "") end
        raid[#raid + 1] = ("Items won: %d"):format(rec.won30)
        if rec.last then raid[#raid + 1] = "Last item: " .. (rec.last.l or "?") .. W.Hex("mute") .. " · " .. CC.Ago(rec.last.t) .. "|r" end
        prof.raid:SetText(table.concat(raid, "\n"))
        prof.prof:SetText(p and p.pr and #p.pr > 0 and table.concat(p.pr, "\n") or (W.Hex("mute") .. "Not shared|r"))
        if p and p.rs then
            local parts = {}
            for _, x in ipairs(CC.GearCheck.RES) do parts[#parts + 1] = x[2] .. " " .. (p.rs[x[3]] or 0) end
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
            if ok then
                m.rec = RO.Record(m.name)
                m.att = m.rec.att
                rows[#rows + 1] = m
            end
        end
        table.sort(rows, function(a, b)
            if sortBy == "att" then
                local x, y = a.att or -1, b.att or -1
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
        count:SetText(("%d shown · %d of %d with Coconomics"):format(#rows, shared, #all))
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
local ev = CreateFrame("Frame")
ev:RegisterEvent("GUILD_ROSTER_UPDATE")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
local queued
ev:SetScript("OnEvent", function()
    if queued then return end
    queued = true
    C_Timer.After(1, function() queued = false; CC.Refresh("roster") end)
end)
