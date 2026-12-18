local _, CC = ...
local W = CC.W
local RO = CC.Roster

-- Roster: the whole guild, the raid team first. Pick someone for their character sheet (gear),
-- talents, and an overview (raid record, professions, attunements, notes).
local selName
local filter, search, tab = "online", "", "gear"
local view, pfSearch, pfProf, myProf, mySearch = "players", "", nil, nil, ""
local PR = CC.Professions

local function ago(t)
    if not t then return "never" end
    local d = time() - t
    if d < 90 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    return math.floor(d / 86400 + 0.5) .. " days ago"
end
local function seen(m)
    if m.online then return "online" end
    if not m.last then return "" end
    if m.last < 1 then return "today" end
    if m.last < 2 then return "yesterday" end
    return ("%d days"):format(math.floor(m.last))
end
local function className(token)
    if not token then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or (token:sub(1, 1) .. token:sub(2):lower())
end

-- the raid team: raided or signed up in the last four weeks
local function raidTeam()
    local out = {}
    local since = time() - 28 * 86400
    local SU = CC.SignUps
    if SU and SU.List then
        for _, e in ipairs(SU.List()) do
            if (e.t or 0) >= since then for n, a in pairs(e.ans or {}) do if a.s ~= "absent" then out[n] = true end end end
        end
    end
    return out
end

-- the character sheet: slot, side, place, and the art for an empty slot
local SLOT_NAMES = { "HeadSlot", "NeckSlot", "ShoulderSlot", "ShirtSlot", "ChestSlot", "WaistSlot", "LegsSlot", "FeetSlot", "WristSlot",
    "HandsSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot", "BackSlot", "MainHandSlot", "SecondaryHandSlot", "RangedSlot", "TabardSlot" }
local SLOT_LABEL = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist", "Hands", "Ring", "Ring", "Trinket", "Trinket",
    "Back", "Main hand", "Off hand", "Ranged", "Tabard" }
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local BOTTOM_SLOTS = { 16, 17, 18 }
local ENCHANTABLE = { [3] = true, [5] = true, [7] = true, [8] = true, [9] = true, [10] = true, [15] = true, [16] = true }
local function emptyArt(slot)
    if GetInventorySlotInfo then
        local ok, _, tex = pcall(GetInventorySlotInfo, SLOT_NAMES[slot])
        if ok and tex then return tex end
    end
    return 136528
end

local function build(page)
    local P = {}
    local head = CC.PageHeader(page, "Roster", "Gear, talents and raid records of everyone in the guild")
    local ask = head:AddRight(W.Button(page, "Ask for updates", 140, 36, "ghost"))
    W.Tip(ask, "Ask for updates", "Everyone online with Zugnomics sends their gear, talents and profile again.")
    ask:SetScript("OnClick", function()
        RO.AskAll(true)
        if view == "professions" then PR.FetchAll(true) end
        CC.Print("Asked the guild for fresh profiles" .. (view == "professions" and " and recipes." or "."))
    end)
    local viewSeg = head:AddRight(W.Segmented(page, { { "players", "Players" }, { "professions", "Professions" } }, function(k)
        view = k
        if k == "professions" then PR.FetchAll() end
        page.refresh()
    end, 34), 12)

    ------------------------------------------------------------------
    -- the list
    ------------------------------------------------------------------
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 16, -84); left:SetPoint("BOTTOMLEFT", 16, 16); left:SetWidth(360)
    local find = W.Input(left, 220, "Search names", nil, function(t) search = (t or ""):lower(); page.refresh() end)
    find:SetPoint("TOPLEFT", 0, 0)
    local seg = W.Segmented(left, { { "online", "Online" }, { "all", "All" } }, function(k) filter = k; page.refresh() end, 34)
    seg:SetPoint("TOPRIGHT", 0, 0); seg:SetWidth(132)
    local cols = W.Columns(left, { { "Name", nil }, { "iLvl", 40, "CENTER" }, { "Rank", 90 }, { "Seen", 64, "RIGHT" } })
    cols:SetPoint("TOPLEFT", 0, -46); cols:SetPoint("TOPRIGHT", 0, -46)
    local list = W.List(left, 28, function(row)
        row.sel = W.Box(row, "raise", "border", 7); row.sel:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(6, 6); row.dot:SetPoint("LEFT", 3, 0)
        row.cap = W.Text(row, 10, "dim", "bold"); row.cap:SetPoint("BOTTOMLEFT", 4, 5)
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub", "mono", "CENTER"), W.Text(row, 11, "sub"), W.Text(row, 10, "mute", "body", "RIGHT") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnClick", function(self) if self.data and self.data.name then selName = self.data.name; page.refresh() end end)
    end, function(row, m)
        if m.header then
            row.cap:SetText(m.header); row.cap:Show()
            for _, c in ipairs(row.cells) do c:SetText("") end
            row.dot:Hide(); row.sel:Hide(); row.line:Show()
            return
        end
        row.cap:Hide(); row.dot:Show()
        cols:Layout(row, function(i) return row.cells[i] end)
        if m.name == selName then row.sel:Show() else row.sel:Hide() end
        row.dot:SetVertexColor(W.Color(m.online and "mint" or "mute"))
        row.cells[1]:SetText(CC.Colored(m.name, m.class))
        row.cells[2]:SetText(m.p and m.p.il and string.format("%d", m.p.il) or (W.Hex("mute") .. "—|r"))
        row.cells[3]:SetText(m.rank or (W.Hex("mute") .. "Group|r"))
        row.cells[4]:SetText(seen(m))
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4); list:SetPoint("BOTTOMRIGHT", 0, 22)
    local count = W.Text(left, 10, "mute"); count:SetPoint("BOTTOMLEFT", 2, 2)

    ------------------------------------------------------------------
    -- the player
    ------------------------------------------------------------------
    local right = CreateFrame("Frame", nil, page)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 14, 0); right:SetPoint("BOTTOMRIGHT", -16, 16)
    W.Box(right, "shell", "line", 12)
    P.right = right

    local crest = CreateFrame("Frame", nil, right)
    crest:SetSize(52, 52); crest:SetPoint("TOPLEFT", 16, -14)
    -- smooth 256px disc and ring (the small circle used for rounded corners is too coarse here)
    crest.inner = crest:CreateTexture(nil, "BORDER"); crest.inner:SetTexture(W.MEDIA .. "disc"); crest.inner:SetPoint("TOPLEFT", 2, -2); crest.inner:SetPoint("BOTTOMRIGHT", -2, 2)
    crest.ring = crest:CreateTexture(nil, "OVERLAY", nil, 2); crest.ring:SetTexture(W.MEDIA .. "ringhd"); crest.ring:SetAllPoints()
    crest.inner:SetVertexColor(W.Color("deep"))
    crest.icon = crest:CreateTexture(nil, "OVERLAY"); crest.icon:SetPoint("TOPLEFT", 3, -3); crest.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    -- the class icon cut to a circle (the game's round class sheet is low-resolution)
    local okMask, mask = pcall(function() return crest:CreateMaskTexture() end)
    if okMask and mask then
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(crest.icon)
        crest.icon:AddMaskTexture(mask)
    end
    local pname = W.Text(right, 22, "text", "head"); pname:SetPoint("TOPLEFT", crest, "TOPRIGHT", 12, -2)
    local pline = W.Text(right, 12, "sub"); pline:SetPoint("TOPLEFT", pname, "BOTTOMLEFT", 0, -5); pline:SetPoint("RIGHT", -200, 0)
    pline:SetWordWrap(false)
    local psrc = W.Text(right, 10, "mute"); psrc:SetPoint("TOPLEFT", pline, "BOTTOMLEFT", 0, -4); psrc:SetPoint("RIGHT", -200, 0)
    psrc:SetWordWrap(false)
    local bigA = W.Text(right, 26, "text", "head", "CENTER"); bigA:SetPoint("TOPRIGHT", -106, -12); bigA:SetWidth(90)
    local capA = W.Text(right, 10, "dim", "body", "CENTER"); capA:SetPoint("TOP", bigA, "BOTTOM", 0, -2); capA:SetWidth(100)
    local bigB = W.Text(right, 26, "text", "head", "CENTER"); bigB:SetPoint("TOPRIGHT", -14, -12); bigB:SetWidth(90)
    local capB = W.Text(right, 10, "dim", "body", "CENTER"); capB:SetPoint("TOP", bigB, "BOTTOM", 0, -2); capB:SetWidth(90)
    local tabs = W.Segmented(right, { { "gear", "Gear" }, { "talents", "Talents" }, { "profs", "Professions" }, { "overview", "Overview" } }, function(k) tab = k; page.refresh() end, 32)
    tabs:SetPoint("TOPLEFT", 16, -84)
    local rule = W.Line(right, "line"); rule:SetPoint("TOPLEFT", 16, -126); rule:SetPoint("TOPRIGHT", -16, -126)

    local body = {}
    for _, k in ipairs({ "gear", "talents", "profs", "overview" }) do
        local f = CreateFrame("Frame", nil, right)
        f:SetPoint("TOPLEFT", 16, -136); f:SetPoint("BOTTOMRIGHT", -16, 12)
        body[k] = f
    end

    ------------------------------------------------------------------
    -- gear: the character sheet
    ------------------------------------------------------------------
    local G = body.gear
    G.slots = {}
    local function slotFrame(slot, side)
        local s = CreateFrame("Frame", nil, G)
        s:SetSize(210, 40)
        s.icon = W.ItemIcon(s, 40)
        s.empty = s.icon:CreateTexture(nil, "BACKGROUND"); s.empty:SetPoint("TOPLEFT", 3, -3); s.empty:SetPoint("BOTTOMRIGHT", -3, 3)
        s.lv = W.Text(s.icon, 10, "text", "mono", "RIGHT", "OVERLAY"); s.lv:SetPoint("BOTTOMRIGHT", -3, 3)
        s.lv:SetShadowColor(0, 0, 0, 1); s.lv:SetShadowOffset(1, -1)
        s.n = W.Text(s, 12, "epic", "bold", side == "right" and "RIGHT" or "LEFT"); s.n:SetWordWrap(false)
        s.d = W.Text(s, 10, "mute", "body", side == "right" and "RIGHT" or "LEFT"); s.d:SetWordWrap(false)
        if side == "right" then
            s.icon:SetPoint("RIGHT", 0, 0)
            s.n:SetPoint("TOPRIGHT", s.icon, "TOPLEFT", -10, -3); s.n:SetPoint("LEFT", 0, 0)
            s.d:SetPoint("TOPRIGHT", s.n, "BOTTOMRIGHT", 0, -3); s.d:SetPoint("LEFT", 0, 0)
        elseif side == "left" then
            s.icon:SetPoint("LEFT", 0, 0)
            s.n:SetPoint("TOPLEFT", s.icon, "TOPRIGHT", 10, -3); s.n:SetPoint("RIGHT", 0, 0)
            s.d:SetPoint("TOPLEFT", s.n, "BOTTOMLEFT", 0, -3); s.d:SetPoint("RIGHT", 0, 0)
        else
            s:SetSize(150, 40)
            s.icon:SetPoint("LEFT", 0, 0)
            s.n:SetPoint("TOPLEFT", s.icon, "TOPRIGHT", 8, -3); s.n:SetPoint("RIGHT", 0, 0)
            s.d:SetPoint("TOPLEFT", s.n, "BOTTOMLEFT", 0, -3); s.d:SetPoint("RIGHT", 0, 0)
        end
        s.slot = slot
        G.slots[slot] = s
        return s
    end
    for k, slot in ipairs(LEFT_SLOTS) do slotFrame(slot, "left"):SetPoint("TOPLEFT", 0, -(k - 1) * 46) end
    for k, slot in ipairs(RIGHT_SLOTS) do slotFrame(slot, "right"):SetPoint("TOPRIGHT", 0, -(k - 1) * 46) end
    for k, slot in ipairs(BOTTOM_SLOTS) do
        local s = slotFrame(slot, "bottom")
        s:SetPoint("BOTTOM", G, "BOTTOM", (k - 2) * 160 + 20, 2)
    end
    -- the middle: the 3D character when they're close by, and the summary
    local okM, model = pcall(CreateFrame, "DressUpModel", nil, G)
    if okM and model then
        model:SetPoint("TOP", 0, -6); model:SetSize(180, 270)
        G.model = model
    end
    G.sum = W.Text(G, 26, "text", "head", "CENTER"); G.sum:SetPoint("BOTTOM", G, "BOTTOM", 0, 92)
    G.sumCap = W.Text(G, 10, "dim", "body", "CENTER"); G.sumCap:SetPoint("TOP", G.sum, "BOTTOM", 0, -2); G.sumCap:SetWidth(180)
    G.sumCap:SetWordWrap(true)
    G.inspect = W.Button(G, "Inspect", 90, 28, "ghost"); G.inspect:SetPoint("BOTTOM", G, "BOTTOM", 0, 56)
    G.inspect:SetScript("OnClick", function() if selName then RO.Inspect(selName) end end)
    G.none = W.Text(G, 12, "mute", "body", "CENTER"); G.none:SetPoint("CENTER", 0, 40); G.none:SetWidth(200); G.none:SetWordWrap(true)

    local waiting
    local function fillGear(m)
        local p = m.p
        local g = p and p.g2
        local missingInfo = false
        for slot, s in pairs(G.slots) do
            local item = g and g[slot]
            if item then
                local name, q = CC.ItemInfo(item)
                if not name then
                    missingInfo = true
                    local id = CC.ItemID(item)
                    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
                end
                s.icon:SetItem(item); s.empty:Hide()
                s.icon.tex:Show()
                local lv = RO.ItemLevel(item)
                s.lv:SetText(lv and lv > 1 and lv or "")
                s.n:SetText(name or "…")
                local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
                if c then s.n:SetTextColor(c.r, c.g, c.b) else s.n:SetTextColor(W.Color("text")) end
                local ench = item:match("^item:%d+:(%d+)")
                if ENCHANTABLE[slot] then
                    s.d:SetText((ench and ench ~= "" and tonumber(ench) and tonumber(ench) > 0) and (W.Hex("mint") .. "Enchanted|r") or (W.Hex("coral") .. "No enchant|r"))
                else
                    s.d:SetText(SLOT_LABEL[slot])
                end
            else
                s.icon:SetItem(nil); s.icon.link = nil
                s.icon.tex:Hide(); s.empty:SetTexture(emptyArt(slot)); s.empty:Show()
                s.icon.box:SetBorder("border", 1)
                s.lv:SetText("")
                s.n:SetText(""); s.d:SetText(g and SLOT_LABEL[slot] or "")
            end
        end
        local u = CC.UnitFor(m.name)
        local close = u and UnitIsVisible and UnitIsVisible(u)
        if G.model then
            -- set the character once per player: setting it again on every refresh reloads it (it blinks)
            if close then
                local key = m.name .. "@" .. u
                if G.modelFor ~= key or not G.model:IsShown() then
                    G.model:Show()
                    pcall(G.model.SetUnit, G.model, u)
                    G.modelFor = key
                end
            else
                G.model:Hide(); G.modelFor = nil
            end
        end
        G.sum:SetText(p and p.il and string.format("%.1f", p.il) or "")
        G.sumCap:SetText(g and (("Item level · %s %s"):format(p.gsrc == "inspect" and "inspected" or "from Zugnomics", ago(p.gt or p.t))) or "")
        G.inspect:SetShown(RO.CanInspect(m.name) and not (p and p.src == "addon" and g))
        G.none:SetText(g and "" or (RO.CanInspect(m.name) and "No gear yet. Inspect them while they're close by." or
            "No gear yet. It comes from their own Zugnomics when they log in, or inspect them when they're close by."))
        if missingInfo and not waiting then
            waiting = true
            C_Timer.After(1, function() waiting = false; if tab == "gear" then page.refresh() end end)
        end
    end

    ------------------------------------------------------------------
    -- talents: three trees side by side
    ------------------------------------------------------------------
    local T = body.talents
    T.trees = {}
    local ICON, CSTEP, RSTEP = 30, 42, 40
    for t = 1, 3 do
        local f = CreateFrame("Frame", nil, T)
        W.Box(f, "deep", "line", 10)
        f.name = W.Text(f, 13, "text", "bold"); f.name:SetPoint("TOPLEFT", 12, -10)
        f.pts = W.Text(f, 13, "sunset", "head", "RIGHT"); f.pts:SetPoint("TOPRIGHT", -12, -10)
        f.nodes, f.lines = {}, {}
        T.trees[t] = f
    end
    T.none = W.Text(T, 12, "mute", "body", "CENTER"); T.none:SetPoint("CENTER", 0, 20); T.none:SetWidth(360); T.none:SetWordWrap(true)
    T.foot = W.Text(T, 10, "mute"); T.foot:SetPoint("BOTTOMLEFT", 2, 0)

    local function node(f, k)
        local b = f.nodes[k]
        if b then return b end
        b = CreateFrame("Button", nil, f)
        b:SetSize(ICON, ICON)
        b:SetFrameLevel(f:GetFrameLevel() + 3)
        b.box = W.Box(b, "raise", "border", 5)
        b.tex = b:CreateTexture(nil, "ARTWORK"); b.tex:SetPoint("TOPLEFT", 2, -2); b.tex:SetPoint("BOTTOMRIGHT", -2, 2)
        b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.rk = W.Text(b, 9, "text", "mono", "RIGHT", "OVERLAY"); b.rk:SetPoint("BOTTOMRIGHT", 4, -4)
        b.rk:SetShadowColor(0, 0, 0, 1); b.rk:SetShadowOffset(1, -1)
        b:SetScript("OnEnter", function(self)
            if not self.spell or self.spell == 0 then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if not pcall(GameTooltip.SetSpellByID, GameTooltip, self.spell) then GameTooltip:SetText("Talent") end
            GameTooltip:AddLine(("Rank %d/%d"):format(self.rank or 0, self.max or 1), 1, 0.82, 0)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.nodes[k] = b
        return b
    end
    local function line(f, k)
        local l = f.lines[k]
        if l then return l end
        if f.CreateLine then
            local ok, x = pcall(f.CreateLine, f, nil, "BORDER")
            if ok and x then l = x; l:SetThickness(2) end
        end
        if not l then l = f:CreateTexture(nil, "BORDER") end
        l:SetColorTexture(1, 1, 1, 1)
        f.lines[k] = l
        return l
    end
    local function spellIcon(id)
        if not id or id == 0 then return 134400 end
        if C_Spell and C_Spell.GetSpellTexture then local ok, t = pcall(C_Spell.GetSpellTexture, id); if ok and t then return t end end
        if GetSpellTexture then local ok, t = pcall(GetSpellTexture, id); if ok and t then return t end end
        return 134400
    end

    local function fillTalents(m)
        local tl = m.p and m.p.tl2
        local w = (T:GetWidth() > 0 and T:GetWidth() or 640)
        local tw = (w - 24) / 3
        local total = 0
        for t, f in ipairs(T.trees) do
            local tr = tl and tl[t]
            f:ClearAllPoints(); f:SetPoint("TOPLEFT", (t - 1) * (tw + 12), 0); f:SetSize(tw, 40 + 7 * RSTEP + 8)
            f:SetShown(tr ~= nil)
            if tr then
                total = total + (tr.p or 0)
                f.name:SetText(tr.n); f.pts:SetText(tr.p or 0)
                local nodes = RO.TreeNodes(tr)
                local left = (tw - (ICON + 3 * CSTEP)) / 2
                local pos = {}
                for k, n in ipairs(nodes) do
                    local b = node(f, k)
                    local x, y = left + (n.col - 1) * CSTEP, -(40 + (n.row - 1) * RSTEP)
                    b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, y)
                    pos[n.row .. "." .. n.col] = { x + ICON / 2, y - ICON / 2 }
                    b.spell, b.rank, b.max = n.spell, n.rank, n.max
                    b.tex:SetTexture(spellIcon(n.spell))
                    b.tex:SetDesaturated(n.rank == 0)
                    b.tex:SetAlpha(n.rank == 0 and 0.45 or 1)
                    if n.rank >= n.max and n.rank > 0 then b.box:SetBorder("crown", 1)
                    elseif n.rank > 0 then b.box:SetBorder("mint", 1)
                    else b.box:SetBorder("border", 1) end
                    b.rk:SetText(n.rank > 0 and (n.rank .. "/" .. n.max) or (W.Hex("mute") .. "0/" .. n.max .. "|r"))
                    b:Show()
                end
                for k = #nodes + 1, #f.nodes do f.nodes[k]:Hide() end
                -- the arrows between talents, as lines behind the icons
                local li = 0
                for _, n in ipairs(nodes) do
                    local a = pos[n.row .. "." .. n.col]
                    for _, to in ipairs(n.to) do
                        local b2 = pos[to[1] .. "." .. to[2]]
                        if a and b2 then
                            li = li + 1
                            local l = line(f, li)
                            local lit = n.rank > 0
                            l:SetVertexColor(W.Color(lit and "crown" or "border"))
                            l:SetAlpha(lit and 0.9 or 0.6)
                            if l.SetStartPoint then
                                l:SetStartPoint("TOPLEFT", f, a[1], a[2]); l:SetEndPoint("TOPLEFT", f, b2[1], b2[2])
                            else
                                l:ClearAllPoints()
                                l:SetPoint("TOPLEFT", f, "TOPLEFT", math.min(a[1], b2[1]) - 1, math.max(a[2], b2[2]) + 1)
                                l:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", math.max(a[1], b2[1]) + 1, math.min(a[2], b2[2]) - 1)
                            end
                            l:Show()
                        end
                    end
                end
                for k = li + 1, #f.lines do f.lines[k]:Hide() end
            end
        end
        T.none:SetText(tl and "" or "No talents yet. They come from the player's own Zugnomics (0.10.0 or newer) when they log in.")
        T.foot:SetText(tl and ("%d points spent · from Zugnomics %s"):format(total, ago(m.p.t)) or "")
    end

    ------------------------------------------------------------------
    -- overview
    ------------------------------------------------------------------
    local O = body.overview
    O.blocks = {}
    local function block(title, col, y)
        local cap = W.Text(O, 10, "dim", "bold"); cap:SetText(title:upper())
        local t = W.Text(O, 12, "text"); t:SetJustifyH("LEFT"); t:SetJustifyV("TOP"); t:SetSpacing(4); t:SetWordWrap(true)
        t:SetPoint("TOPLEFT", cap, "BOTTOMLEFT", 0, -6)
        O.blocks[#O.blocks + 1] = { cap = cap, t = t, col = col, y = y }
        return t
    end
    O.raid = block("Raids (last 30 days)", 1, 4)
    O.prof = block("Professions", 2, 4)
    O.res = block("Resistances", 1, 140)
    O.att = block("Attunements", 2, 140)
    O.notes = block("Notes", 1, 250)
    local function layout(self)
        local w = ((self:GetWidth() or 600) - 24) / 2
        for k, b in ipairs(self.blocks) do
            b.cap:ClearAllPoints(); b.cap:SetPoint("TOPLEFT", (b.col - 1) * (w + 24), -b.y)
            b.t:SetWidth(k == 5 and (self:GetWidth() or 600) - 4 or w)
        end
    end
    O:SetScript("OnSizeChanged", layout)
    layout(O)
    -- notes officers can change, right here
    local function rosterIndex(name)
        for i = 1, (GetNumGuildMembers and GetNumGuildMembers() or 0) do
            if CC.Short(GetGuildRosterInfo(i)) == name then return i end
        end
    end
    local function can(fn)
        local f = (C_GuildInfo and C_GuildInfo[fn]) or _G[fn]
        if not f then return false end
        local ok, r = pcall(f)
        return ok and r and true or false
    end
    O.editNote = W.Button(O, "Edit note", 90, 26, "quiet"); O.editNote:SetPoint("TOPLEFT", 0, -340)
    O.editOff = W.Button(O, "Edit officer note", 130, 26, "quiet"); O.editOff:SetPoint("LEFT", O.editNote, "RIGHT", 6, 0)
    O.editNote:SetScript("OnClick", function()
        local m = P.sel
        local i = m and rosterIndex(m.name)
        if not i then return end
        W.Prompt("Guild note · " .. m.name, "Their public guild note.", m.note or "", "Save", function(v)
            if GuildRosterSetPublicNote then GuildRosterSetPublicNote(i, v) end
        end)
    end)
    O.editOff:SetScript("OnClick", function()
        local m = P.sel
        local i = m and rosterIndex(m.name)
        if not i then return end
        W.Prompt("Officer note · " .. m.name, "Only officers see this note.", m.onote or "", "Save", function(v)
            if GuildRosterSetOfficerNote then GuildRosterSetOfficerNote(i, v) end
        end)
    end)

    local function fillOverview(m, rec)
        local p = m.p
        local raid = {}
        if rec.att then raid[#raid + 1] = ("Attendance %d%%%s"):format(rec.att, rec.total and (W.Hex("mute") .. (" (%d of %d)"):format(rec.there or 0, rec.total) .. "|r") or "") end
        raid[#raid + 1] = ("Items won: %d"):format(rec.won30)
        if rec.last then raid[#raid + 1] = "Last item: " .. (rec.last.l or "?") .. W.Hex("mute") .. " · " .. CC.Ago(rec.last.t) .. "|r" end
        O.raid:SetText(table.concat(raid, "\n"))
        O.prof:SetText(p and p.pr and #p.pr > 0 and table.concat(p.pr, "\n") or (W.Hex("mute") .. "Not shared|r"))
        if p and p.rs then
            local parts = {}
            for _, x in ipairs(CC.GearCheck.RES) do parts[#parts + 1] = x[2] .. " " .. (p.rs[x[3]] or 0) end
            O.res:SetText(table.concat(parts, "  ·  "))
        else O.res:SetText(W.Hex("mute") .. "Not shared|r") end
        if p and p.at then
            local parts = {}
            for _, a in ipairs(CC.GearCheck.ATT) do parts[#parts + 1] = a[2] .. ": " .. (p.at[a[1]] and (W.Hex("mint") .. "attuned|r") or (W.Hex("coral") .. "not attuned|r")) end
            O.att:SetText(table.concat(parts, "\n"))
        else O.att:SetText(W.Hex("mute") .. "Not shared|r") end
        local notes = {}
        notes[#notes + 1] = "Guild note: " .. ((m.note and m.note ~= "") and m.note or (W.Hex("mute") .. "none|r"))
        if m.onote and m.onote ~= "" and (not CanViewOfficerNote or CanViewOfficerNote()) then notes[#notes + 1] = "Officer note: " .. m.onote end
        O.notes:SetText(table.concat(notes, "\n"))
        O.editNote:SetShown(m.guild and can("CanEditPublicNote"))
        O.editOff:SetShown(m.guild and can("CanEditOfficerNote"))
    end

    local function fillPlayer(m)
        P.sel = m
        local p = m.p
        local r, g, b = CC.ClassColor(m.class)
        crest.ring:SetVertexColor(r or 0.6, g or 0.6, b or 0.6)
        if m.class then
            -- the sharp class icon: the game's atlas if it has one, else the 64x64 class icon
            local atlas = "classicon-" .. m.class:lower()
            local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
            crest.icon:SetTexCoord(0, 1, 0, 1)
            if hasAtlas and crest.icon.SetAtlas then
                crest.icon:SetAtlas(atlas)
            else
                crest.icon:SetTexture("Interface\\Icons\\ClassIcon_" .. m.class:sub(1, 1) .. m.class:sub(2):lower())
                crest.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            end
            crest.icon:Show()
        else crest.icon:Hide() end
        pname:SetText(CC.Colored(m.name, m.class))
        local bits = {}
        if m.lv and m.lv > 0 then bits[#bits + 1] = "Level " .. m.lv end
        if p and p.r then bits[#bits + 1] = p.r end
        if m.class then bits[#bits + 1] = className(m.class) end
        if m.rank then bits[#bits + 1] = m.rank end
        bits[#bits + 1] = m.guild and (m.online and ("Online" .. (m.zone and m.zone ~= "" and (" · " .. m.zone) or "")) or ("Seen " .. seen(m))) or "In your group"
        pline:SetText(table.concat(bits, " · "))
        psrc:SetText(p and p.src == "addon" and (("Profile from %s · Zugnomics %s"):format(ago(p.t), p.v or "")) or "No Zugnomics profile yet: they share one when they log in with Zugnomics.")
        local rec = m.rec or RO.Record(m.name)
        bigA:SetText(p and p.il and string.format("%d", p.il) or "—"); capA:SetText("Item level")
        bigB:SetText(rec.att and (rec.att .. "%") or "—"); capB:SetText("Attendance")
        tabs:Select(tab)
        for k, f in pairs(body) do f:SetShown(k == tab) end
        if tab == "gear" then fillGear(m) elseif tab == "talents" then fillTalents(m)
        elseif tab == "profs" then P.fillProfs(m) else fillOverview(m, rec) end
    end

    ------------------------------------------------------------------
    -- a player's professions: skill bars, then their recipes
    ------------------------------------------------------------------
    local PF = body.profs
    PF.bars = {}
    for k = 1, 4 do
        local b = CreateFrame("Button", nil, PF)
        b:SetSize(150, 44)
        b:SetPoint("TOPLEFT", (k - 1) * 158, 0)
        b.box = W.Box(b, "shell", "line", 8)
        b.n = W.Text(b, 12, "text", "bold"); b.n:SetPoint("TOPLEFT", 10, -7); b.n:SetPoint("RIGHT", -8, 0); b.n:SetWordWrap(false)
        b.d = W.Text(b, 10, "dim"); b.d:SetPoint("TOPLEFT", b.n, "BOTTOMLEFT", 0, -3); b.d:SetPoint("RIGHT", -8, 0); b.d:SetWordWrap(false)
        b.track = b:CreateTexture(nil, "ARTWORK"); b.track:SetTexture("Interface\\Buttons\\WHITE8x8"); b.track:SetHeight(3)
        b.track:SetPoint("BOTTOMLEFT", 10, 6); b.track:SetPoint("BOTTOMRIGHT", -10, 6); b.track:SetVertexColor(W.Color("raise"))
        b.fill = b:CreateTexture(nil, "OVERLAY"); b.fill:SetTexture("Interface\\Buttons\\WHITE8x8"); b.fill:SetHeight(3)
        b.fill:SetPoint("BOTTOMLEFT", 10, 6); b.fill:SetVertexColor(W.Color("sunset"))
        b:SetScript("OnClick", function(self) myProf = self.prof; page.refresh() end)
        PF.bars[k] = b
    end
    PF.find = W.Input(PF, 220, "Search their recipes", nil, function(t) mySearch = (t or ""):lower(); if tab == "profs" then page.refresh() end end)
    PF.find:SetPoint("TOPLEFT", 0, -56)
    PF.ask = W.Button(PF, "Ask for their recipes", 170, 34, "ghost"); PF.ask:SetPoint("TOPRIGHT", 0, -56)
    PF.ask:SetScript("OnClick", function() if P.sel then PR.Fetch(P.sel.name); CC.Print("Asked " .. P.sel.name .. " for their recipes.") end end)
    PF.list = W.List(PF, 28, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.icon = W.ItemIcon(row, 22); row.icon:SetPoint("LEFT", 2, 0); row.icon:EnableMouse(false)
        row.getLink = function(self) return self.data and self.data.i and self.data.i > 0 and select(2, C_Item.GetItemInfo(self.data.i)) end
        row.n = W.Text(row, 12, "text", "bold"); row.n:SetPoint("LEFT", row.icon, "RIGHT", 8, 0); row.n:SetPoint("RIGHT", -8, 0); row.n:SetWordWrap(false)
        row:SetScript("OnEnter", function(self) if self.data then P.recipeTip(self, self.data) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, x)
        local link = x.i and x.i > 0 and ("item:" .. x.i) or nil
        row.icon:SetItem(link)
        if not link then row.icon.tex:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(x.s) or 134400) end
        row.n:SetText(PR.Name(x))
        local q = link and select(2, CC.ItemInfo(link))
        local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if c then row.n:SetTextColor(c.r, c.g, c.b) else row.n:SetTextColor(W.Color("text")) end
    end)
    PF.list:SetPoint("TOPLEFT", 0, -100); PF.list:SetPoint("BOTTOMRIGHT", 0, 0)
    PF.none = W.Text(PF, 12, "mute", "body", "CENTER"); PF.none:SetPoint("TOP", 0, -150); PF.none:SetWidth(380); PF.none:SetWordWrap(true)

    -- an item's tooltip, its materials and who makes it
    function P.recipeTip(owner, x, crafters)
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        local okTip = x.i and x.i > 0 and pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. x.i)
        if not okTip then GameTooltip:SetText(PR.Name(x)) end
        local mats = PR.Materials(x.s)
        if mats then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Materials", 0.90, 0.72, 0.31)
            for _, m in ipairs(mats) do
                local name = CC.ItemInfo("item:" .. m[1]) or ("item " .. m[1])
                GameTooltip:AddDoubleLine(name, "x" .. m[2], 1, 1, 1, 1, 1, 1)
            end
        end
        if crafters then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Made by: " .. crafters, 0.71, 0.55, 0.94, true)
            GameTooltip:AddLine("Click to whisper the first one online", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end

    function P.fillProfs(m)
        local known = PR.Of(m.name)
        local skills = {}
        local seen = {}
        for _, x in ipairs(m.p and m.p.pf or {}) do skills[#skills + 1] = x; seen[x.n] = true end
        for prof, x in pairs(known) do if not seen[prof] then skills[#skills + 1] = { n = prof, r = x.r or 0, m = x.m or 0, c = #x.list } end end
        if not myProf or not seen[myProf] and not known[myProf] then myProf = skills[1] and skills[1].n end
        for k, b in ipairs(PF.bars) do
            local x = skills[k]
            b:SetShown(x ~= nil)
            if x then
                b.prof = x.n
                local list = known[x.n] and known[x.n].list
                b.n:SetText(x.n)
                b.d:SetText(("%s · %s"):format((x.m or 0) > 0 and (x.r .. " / " .. x.m) or (x.r or ""),
                    list and (#list .. " recipes") or ((x.c or 0) > 0 and (x.c .. " recipes") or "no recipes")))
                b.fill:SetWidth(math.max(1, 130 * math.min(1, (x.r or 0) / math.max(1, x.m or 1))))
                b.box:SetBorder(x.n == myProf and "lagoon" or "line", 1)
            end
        end
        local mine = CC.SameName(m.name, CC.Me())
        local list = myProf and known[myProf] and known[myProf].list or {}
        local rows = {}
        for _, x in ipairs(list) do
            if mySearch == "" or PR.Name(x):lower():find(mySearch, 1, true) then rows[#rows + 1] = x end
        end
        table.sort(rows, function(a, b) return PR.Name(a) < PR.Name(b) end)
        PF.list:SetData(rows)
        local online = m.online or CC.UnitFor(m.name)
        PF.ask:SetShown(not mine and online and m.p and m.p.src == "addon" and true or false)
        local msg = ""
        if #skills == 0 then msg = "No professions known yet."
        elseif #list == 0 then
            msg = mine and "Open this profession's window once, and Zugnomics remembers your recipes."
                or (m.p and m.p.src == "addon" and (online and "Click Ask for their recipes." or "Their recipes show once they're online and someone asks.")
                or "Their recipes come from their own Zugnomics.")
        elseif #rows == 0 then msg = "No recipe matches." end
        PF.none:SetText(msg)
        -- my own: never wait to be asked
        if mine then PR.MineAll() end
    end

    ------------------------------------------------------------------
    -- the whole guild: who can make what
    ------------------------------------------------------------------
    local G2 = CreateFrame("Frame", nil, page)
    G2:SetPoint("TOPLEFT", 16, -84); G2:SetPoint("BOTTOMRIGHT", -16, 16)
    G2:Hide()
    G2.find = W.Input(G2, 320, "Who can make… (item name)", nil, function(t) pfSearch = (t or ""):lower(); page.refresh() end)
    G2.find:SetPoint("TOPLEFT", 0, 0)
    G2.chips = {}
    local function chip(k)
        local c = G2.chips[k]
        if c then return c end
        c = W.Button(G2, "", 100, 30, "quiet")
        c:SetScript("OnClick", function(self) pfProf = self.prof; page.refresh() end)
        G2.chips[k] = c
        return c
    end
    G2.cols = W.Columns(G2, { { "Item", nil }, { "Profession", 150 }, { "Who can make it", 360 } })
    G2.cols:SetPoint("TOPLEFT", 0, -88); G2.cols:SetPoint("TOPRIGHT", 0, -88)
    G2.list = W.List(G2, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.icon = W.ItemIcon(row, 22); row.icon:EnableMouse(false)
        row.getLink = function(self) return self.data and self.data.i and self.data.i > 0 and select(2, C_Item.GetItemInfo(self.data.i)) end
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "dim"), W.Text(row, 12, "sub") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnEnter", function(self) if self.data then P.recipeTip(self, self.data, self.data.who) end end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self)
            local e = self.data
            if not e then return end
            local target = e.firstOnline or e.crafters[1]
            if target and ChatFrame_OpenChat then ChatFrame_OpenChat("/w " .. target .. " ") end
        end)
    end, function(row, e)
        G2.cols:Layout(row, function(i) return row.cells[i] end)
        row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", 2, 0)
        local w1 = row.cells[1]:GetWidth() or 300
        row.cells[1]:ClearAllPoints(); row.cells[1]:SetPoint("LEFT", row.icon, "RIGHT", 8, 0); row.cells[1]:SetWidth(math.max(60, w1 - 26))
        local link = e.i and e.i > 0 and ("item:" .. e.i) or nil
        row.icon:SetItem(link)
        if not link then row.icon.tex:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(e.s) or 134400) end
        row.cells[1]:SetText(e.name)
        local q = link and select(2, CC.ItemInfo(link))
        local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if c then row.cells[1]:SetTextColor(c.r, c.g, c.b) else row.cells[1]:SetTextColor(W.Color("text")) end
        row.cells[2]:SetText(e.prof)
        row.cells[3]:SetText(e.whoText)
    end)
    G2.list:SetPoint("TOPLEFT", G2.cols, "BOTTOMLEFT", 0, -4); G2.list:SetPoint("BOTTOMRIGHT", 0, 22)
    G2.none = W.Text(G2, 12, "mute", "body", "CENTER"); G2.none:SetPoint("TOP", G2.list, "TOP", 0, -40); G2.none:SetWidth(520); G2.none:SetWordWrap(true)
    G2.foot = W.Text(G2, 10, "mute"); G2.foot:SetPoint("BOTTOMLEFT", 2, 2)

    local onlineNow = {}
    local function fillGuild()
        wipe(onlineNow)
        for _, m in ipairs(RO.Members()) do if m.online then onlineNow[m.name] = m.class or true end end
        local all, counts = PR.All()
        -- the profession chips
        local x = 0
        local items = { { nil, "All" } }
        for _, c in ipairs(counts) do items[#items + 1] = { c[1], c[1] .. " " .. c[2] } end
        for k, it in ipairs(items) do
            local c = chip(k)
            c.prof = it[1]
            c:SetLabel(it[2])
            local w = math.max(60, c.label:GetStringWidth() + 24)
            c:SetWidth(w)
            c:ClearAllPoints(); c:SetPoint("TOPLEFT", x, -46)
            c:SetOn(pfProf == it[1])
            c:Show()
            x = x + w + 6
        end
        for k = #items + 1, #G2.chips do G2.chips[k]:Hide() end
        -- the results
        local rows, crafterSet = {}, {}
        for _, e in ipairs(all) do
            if not pfProf or e.prof == pfProf then
                e.name = PR.Name(e)
                if pfSearch == "" or e.name:lower():find(pfSearch, 1, true) then
                    table.sort(e.crafters, function(a, b)
                        local oa, ob = onlineNow[a] ~= nil, onlineNow[b] ~= nil
                        if oa ~= ob then return oa end
                        return a < b
                    end)
                    local shown, off = {}, 0
                    e.firstOnline = nil
                    for _, n in ipairs(e.crafters) do
                        crafterSet[n] = true
                        if onlineNow[n] then
                            e.firstOnline = e.firstOnline or n
                            if #shown < 4 then shown[#shown + 1] = CC.Colored(n, type(onlineNow[n]) == "string" and onlineNow[n] or nil) end
                        else off = off + 1 end
                    end
                    if #shown == 0 then
                        for k = 1, math.min(3, #e.crafters) do shown[#shown + 1] = W.Hex("mute") .. e.crafters[k] .. "|r" end
                        off = off - #shown
                    end
                    e.whoText = table.concat(shown, ", ") .. (off > 0 and (W.Hex("mute") .. "  +" .. off .. " offline|r") or "")
                    e.who = table.concat(e.crafters, ", ")
                    rows[#rows + 1] = e
                end
            end
        end
        table.sort(rows, function(a, b) return a.name < b.name end)
        G2.list:SetData(rows)
        local nCrafters = 0
        for _ in pairs(CC.DB().recipeLists or {}) do nCrafters = nCrafters + 1 end
        G2.none:SetText(#all == 0 and "No recipes yet. Everyone with Zugnomics shares theirs when asked: Ask for updates, top right. Your own show after you open each profession window once."
            or (#rows == 0 and "Nobody in the guild can make that yet, as far as Zugnomics knows." or ""))
        G2.foot:SetText(("%d recipes from %d players · offline players show what they shared last time"):format(#all, nCrafters))
    end

    function page.refresh()
        -- ask the server for a fresh guild list now and then (it answers with GUILD_ROSTER_UPDATE)
        if not page.askedRoster or GetTime() - page.askedRoster > 30 then
            page.askedRoster = GetTime()
            if GuildRoster then GuildRoster() elseif C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        end
        local all = RO.Members()
        local team = raidTeam()
        local mine, rest = {}, {}
        for _, m in ipairs(all) do
            local ok = (filter == "all") or m.online or m.name == selName
            if ok and search ~= "" and not m.name:lower():find(search, 1, true) then ok = false end
            if ok then
                m.rec = RO.Record(m.name)
                m.team = team[m.name] or (m.rec.att and m.rec.att > 0) or false
                if m.team then mine[#mine + 1] = m else rest[#rest + 1] = m end
            end
        end
        local function byName(a, b)
            if a.online ~= b.online then return a.online end
            return a.name < b.name
        end
        table.sort(mine, byName); table.sort(rest, byName)
        local rows = {}
        if #mine > 0 then rows[#rows + 1] = { header = "RAID TEAM · " .. #mine } end
        for _, m in ipairs(mine) do rows[#rows + 1] = m end
        if #rest > 0 then rows[#rows + 1] = { header = "GUILD · " .. #rest } end
        for _, m in ipairs(rest) do rows[#rows + 1] = m end
        seg:Select(filter)
        list:SetData(rows)
        local shared = 0
        for _, m in ipairs(all) do if m.p and m.p.src == "addon" then shared = shared + 1 end end
        count:SetText(("%d shown · %d of %d with Zugnomics"):format(#mine + #rest, shared, #all))
        local sel
        for _, m in ipairs(all) do if m.name == selName then sel = m end end
        if not sel then sel = mine[1] or rest[1]; selName = sel and sel.name end
        right:SetShown(sel ~= nil and view == "players")
        left:SetShown(view == "players")
        G2:SetShown(view == "professions")
        viewSeg:Select(view)
        if view == "professions" then fillGuild() end
        if sel then fillPlayer(sel) end
    end
    RO.AskAll()
    return page.refresh
end

CC.RegisterPage("roster", "Roster", "groups", build)
CC:On("ROSTER", function() CC.Refresh("roster") end)
CC:On("PROFESSIONS", function() CC.Refresh("roster") end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("GUILD_ROSTER_UPDATE")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
local queued
ev:SetScript("OnEvent", function()
    if queued then return end
    queued = true
    C_Timer.After(1, function() queued = false; CC.Refresh("roster") end)
end)
