local _, CC = ...
local W = CC.W
local RO = CC.Roster

-- Roster: everyone in the guild. Pick someone to see a character sheet: gear around their model,
-- the talent trees as the talent frame draws them, and their professions and raid record.
local selName
local showModel
local filter, sortBy, search = "online", "name", ""

local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }        -- head, neck, shoulder, back, chest, shirt, tabard, wrist
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }     -- hands, waist, legs, feet, rings, trinkets
local WEAPON_SLOTS = { 16, 17, 18 }
local SLOT_NAME = {}
for _, s in ipairs(RO.SLOTS) do SLOT_NAME[s[1]] = s[2] end
local OFFHAND_OK = { INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }
local WHITE = "Interface\\Buttons\\WHITE8x8"
-- the empty-slot pictures from the character frame
local SLOT_ART = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
    [9] = "Wrists", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket", [15] = "Chest",
    [16] = "MainHand", [17] = "SecondaryHand", [18] = "Ranged", [19] = "Tabard" }
local function emptyArt(f, slot)
    f.icon.tex:SetTexture("Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. (SLOT_ART[slot] or "Chest"))
    f.icon.tex:SetAlpha(0.55)
    f.icon.box:SetBorder("border", 1)
end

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
local function quality(link)
    local q = CC.LinkQuality(link) or 1
    return ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
end
local function className(token)
    if not token then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or (token:sub(1, 1) .. token:sub(2):lower())
end

------------------------------------------------------------------------
-- an equipment slot: icon with its item level on it, the name beside it
------------------------------------------------------------------------
local function makeSlot(parent, side)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(240, 40)
    f.icon = W.ItemIcon(f, 40)
    f.lvl = f.icon:CreateFontString(nil, "OVERLAY")
    f.lvl:SetFont(W.Font("mono"), 10, "OUTLINE"); f.lvl:SetPoint("BOTTOMLEFT", 4, 3)
    f.name = W.Text(f, 11, "text", "bold"); f.name:SetWordWrap(false)
    f.ench = W.Text(f, 9, "mute"); f.ench:SetWordWrap(false)
    if side == "left" then
        f.icon:SetPoint("LEFT", 0, 0)
        f.name:SetPoint("LEFT", f.icon, "RIGHT", 8, 6); f.name:SetPoint("RIGHT", 0, 0); f.name:SetJustifyH("LEFT")
        f.ench:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -2); f.ench:SetPoint("RIGHT", 0, 0); f.ench:SetJustifyH("LEFT")
    else
        f.icon:SetPoint("RIGHT", 0, 0)
        f.name:SetPoint("RIGHT", f.icon, "LEFT", -8, 6); f.name:SetPoint("LEFT", 0, 0); f.name:SetJustifyH("RIGHT")
        f.ench:SetPoint("TOPRIGHT", f.name, "BOTTOMRIGHT", 0, -2); f.ench:SetPoint("LEFT", 0, 0); f.ench:SetJustifyH("RIGHT")
    end
    return f
end
local function fillSlot(f, slot, str)
    local link = str and RO.LinkFor(str)
    f.icon:SetItem(link)
    f.icon.tex:SetAlpha(1)
    if not link then
        emptyArt(f, slot)
        f.name:SetText(W.Hex("mute") .. SLOT_NAME[slot] .. "|r")
        f.ench:SetText(""); f.lvl:SetText("")
        return
    end
    local name, _, ilvl, loc = CC.ItemInfo(link)
    local c = quality(link)
    f.name:SetText((c and c.hex or "|cffffffff") .. (name or ("Item " .. (CC.ItemID(link) or "?"))) .. "|r")
    f.lvl:SetText(ilvl and ilvl > 0 and (slot ~= 4 and slot ~= 19) and ilvl or "")
    local e = ""
    if RO.ENCHANTABLE[slot] and (slot ~= 17 or OFFHAND_OK[loc or ""]) then
        e = RO.Enchanted(str) and (W.Hex("mint") .. "enchanted|r") or (W.Hex("coral") .. "no enchant|r")
    end
    f.ench:SetText(e)
end

------------------------------------------------------------------------
-- the item level history: one bar per snapshot that changed it
------------------------------------------------------------------------
local function makeChart(parent)
    local c = CreateFrame("Frame", nil, parent)
    c.title = W.Text(c, 12, "sub", "head", "CENTER"); c.title:SetPoint("TOP", 0, 0); c.title:SetText("Item level history")
    c.area = CreateFrame("Frame", nil, c)
    c.area:SetPoint("TOPLEFT", 26, -22); c.area:SetPoint("BOTTOMRIGHT", -4, 30)
    W.Box(c.area, "deep", "line", 4)
    c.hi = W.Text(c, 9, "mute", "mono", "RIGHT"); c.hi:SetPoint("TOPRIGHT", c.area, "TOPLEFT", -3, 0)
    c.lo = W.Text(c, 9, "mute", "mono", "RIGHT"); c.lo:SetPoint("BOTTOMRIGHT", c.area, "BOTTOMLEFT", -3, 0)
    c.from = W.Text(c, 9, "mute"); c.from:SetPoint("TOPLEFT", c.area, "BOTTOMLEFT", 0, -3)
    c.to = W.Text(c, 9, "mute", "body", "RIGHT"); c.to:SetPoint("TOPRIGHT", c.area, "BOTTOMRIGHT", 0, -3)
    c.note = W.Text(c, 9, "mute", "body", "CENTER"); c.note:SetPoint("BOTTOM", 0, 0); c.note:SetPoint("LEFT"); c.note:SetPoint("RIGHT")
    c.bars = {}
    function c:Set(hist)
        for _, b in ipairs(self.bars) do b:Hide() end
        if #hist < 2 then
            self.hi:SetText(""); self.lo:SetText(""); self.from:SetText(""); self.to:SetText("")
            self.note:SetText(#hist == 1 and ("Item level " .. hist[1].il .. " so far. The chart grows with each upgrade.") or "Starts with their next snapshot.")
            return
        end
        local lo, hi = math.huge, -math.huge
        for _, p in ipairs(hist) do lo = math.min(lo, p.il); hi = math.max(hi, p.il) end
        lo = math.max(0, lo - 2)
        local w, h = self.area:GetWidth() or 200, (self.area:GetHeight() or 80) - 6
        local bw = math.max(2, (w - 6) / #hist - 2)
        for i, p in ipairs(hist) do
            local b = self.bars[i]
            if not b then b = self.area:CreateTexture(nil, "ARTWORK"); b:SetTexture(WHITE); self.bars[i] = b end
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", 3 + (i - 1) * (bw + 2), 3)
            b:SetSize(bw, math.max(2, h * (p.il - lo) / math.max(1, hi - lo)))
            b:SetVertexColor(W.Color(i == #hist and "coral" or "border"))
            b:Show()
        end
        self.hi:SetText(hi); self.lo:SetText(lo)
        self.from:SetText(ago(hist[1].t)); self.to:SetText(ago(hist[#hist].t))
        self.note:SetText("One bar per upgrade.")
    end
    return c
end

------------------------------------------------------------------------
-- a talent tree, drawn as the talent frame does: its art, the talents in their rows and
-- columns with arrows between them. Gold: all ranks; green: some; grey: none.
------------------------------------------------------------------------
local STATE = { max = { 0.95, 0.78, 0.20 }, part = { 0.33, 0.86, 0.40 }, open = { 0.42, 0.40, 0.36 }, locked = { 0.24, 0.22, 0.20 } }
local function makeTree(parent)
    local t = CreateFrame("Frame", nil, parent)
    if t.SetClipsChildren then pcall(t.SetClipsChildren, t, true) end
    t.box = W.Box(t, "deep", "line", 10)
    t.tint = t:CreateTexture(nil, "BACKGROUND", nil, 1)
    t.tint:SetPoint("TOPLEFT", 1, -1); t.tint:SetPoint("BOTTOMRIGHT", -1, 1); t.tint:SetTexture(WHITE)
    t.bg = t:CreateTexture(nil, "BACKGROUND", nil, 2)
    t.bg:SetPoint("TOPLEFT", 1, -1); t.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    t.bg:SetAlpha(0.35)
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetSize(26, 26); t.icon:SetPoint("TOPLEFT", 10, -8); t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.name = W.Text(t, 13, "text", "head"); t.name:SetPoint("LEFT", t.icon, "RIGHT", 8, 0); t.name:SetPoint("RIGHT", -40, 0)
    t.name:SetWordWrap(false)
    t.pts = W.Text(t, 20, "crown", "head", "RIGHT"); t.pts:SetPoint("TOPRIGHT", -10, -8)
    t.rule = t:CreateTexture(nil, "ARTWORK"); t.rule:SetTexture(WHITE); t.rule:SetHeight(1)
    t.rule:SetPoint("TOPLEFT", 10, -40); t.rule:SetPoint("TOPRIGHT", -10, -40); t.rule:SetVertexColor(0.79, 0.64, 0.29, 0.45)
    t.lineLayer = CreateFrame("Frame", nil, t); t.lineLayer:SetAllPoints()
    t.cells, t.lines = {}, {}
    t.list = W.Text(t, 11, "sub"); t.list:SetPoint("TOPLEFT", 12, -50); t.list:SetPoint("RIGHT", -10, 0)
    t.list:SetJustifyH("LEFT"); t.list:SetJustifyV("TOP"); t.list:SetSpacing(3); t.list:SetWordWrap(true)
    function t:Cell(i)
        local c = self.cells[i]
        if c then return c end
        c = CreateFrame("Button", nil, self)
        c:SetFrameLevel(self.lineLayer:GetFrameLevel() + 2)
        c.edge = c:CreateTexture(nil, "BACKGROUND"); c.edge:SetAllPoints(); c.edge:SetTexture(WHITE)
        c.inner = c:CreateTexture(nil, "BORDER"); c.inner:SetPoint("TOPLEFT", 2, -2); c.inner:SetPoint("BOTTOMRIGHT", -2, 2)
        c.inner:SetTexture(WHITE); c.inner:SetVertexColor(0, 0, 0, 1)
        c.tex = c:CreateTexture(nil, "ARTWORK")
        c.tex:SetPoint("TOPLEFT", 3, -3); c.tex:SetPoint("BOTTOMRIGHT", -3, 3)
        c.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.badge = CreateFrame("Frame", nil, c); c.badge:SetSize(16, 13); c.badge:SetPoint("BOTTOMRIGHT", 3, -3)
        c.badge:SetFrameLevel(c:GetFrameLevel() + 2)
        c.badgeBg = c.badge:CreateTexture(nil, "BACKGROUND"); c.badgeBg:SetAllPoints(); c.badgeBg:SetTexture(WHITE); c.badgeBg:SetVertexColor(0, 0, 0, 0.9)
        c.rank = c.badge:CreateFontString(nil, "OVERLAY"); c.rank:SetFont(W.Font("mono"), 9, "OUTLINE"); c.rank:SetPoint("CENTER", 0, 0)
        c:SetScript("OnEnter", function(self)
            local d = self.data
            if not d then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local ok = d.spell and d.spell > 0 and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, d.spell)
            if not ok then GameTooltip:AddLine(d.name or "Talent", 1, 1, 1) end
            GameTooltip:AddLine(("Rank %d/%d"):format(d.rank, d.max), 0.95, 0.78, 0.2)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.cells[i] = c
        return c
    end
    function t:Line(i)
        if self.lines[i] then return self.lines[i] end
        if not self.lineLayer.CreateLine then return nil end
        local ok, l = pcall(self.lineLayer.CreateLine, self.lineLayer, nil, "ARTWORK")
        if not ok or not l then return nil end
        pcall(l.SetThickness, l, 2)
        self.lines[i] = l
        return l
    end
    function t:Set(tree, class, index)
        for _, c in ipairs(self.cells) do c:Hide() end
        for _, l in ipairs(self.lines) do l:Hide() end
        if not tree then self:Hide(); return end
        self:Show()
        local cr, cg, cb = CC.ClassColor(class)
        self.tint:SetVertexColor((cr or 0.5) * 0.16, (cg or 0.5) * 0.16, (cb or 0.5) * 0.16, 1)
        local names = RO.TREE_NAMES[class or ""]
        local name = tree.n
        if (not name or name:match("^Tree %d")) and names then name = names[index] end
        self.name:SetText(name or ("Tree " .. index))
        self.pts:SetText(tree.p or 0)
        if tree.bg then self.bg:SetTexture("Interface\\TalentFrame\\" .. tree.bg .. "-TopLeft"); self.bg:Show() else self.bg:Hide() end
        local grid = RO.Grid(tree)
        local icon = tonumber(tree.ic) or tree.ic
        if not icon then for _, g in ipairs(grid) do if g.icon then icon = g.icon; break end end end
        if icon then self.icon:SetTexture(icon); self.icon:Show() else self.icon:Hide() end
        if #grid == 0 then
            -- only the talents taken are known
            local lines = {}
            for item in (tree.t or ""):gmatch("[^;]+") do
                local n, r, mx = item:match("^(.-) (%d+)/(%d+)$")
                if n then lines[#lines + 1] = (r == mx and W.Hex("text") or W.Hex("sub")) .. n .. "|r " .. W.Hex("sunset") .. r .. "/" .. mx .. "|r" end
            end
            self.list:SetText(#lines > 0 and table.concat(lines, "\n") or (W.Hex("mute") .. "Nothing in this tree|r"))
            self.list:Show()
            return
        end
        self.list:Hide()
        -- size the cells to fit: the trees share the page, so they get what room there is
        local rows, cols = 1, 4
        for _, g in ipairs(grid) do rows = math.max(rows, g.tier); cols = math.max(cols, g.col) end
        rows = math.max(rows, self.rows or 1)
        local w, h = self:GetWidth() or 0, self:GetHeight() or 0
        if w < 100 then w = 200 end
        if h < 150 then h = 480 end
        local stepX = math.min(56, (w - 16) / cols)
        local stepY = math.min(54, (h - 58) / rows)
        local size = math.floor(math.max(18, math.min(40, stepX - 8, stepY - 8)))
        local x0 = (w - cols * stepX) / 2 + (stepX - size) / 2
        local function at(r, c) return x0 + (c - 1) * stepX, -(50 + (r - 1) * stepY) end
        local byPos = {}
        for _, g in ipairs(grid) do byPos[g.tier .. "." .. g.col] = g end
        -- which talents can be taken: enough points spent above (5 a row) and everything leading in full
        local incoming = {}
        for _, g in ipairs(grid) do
            for _, e in ipairs(g.edges) do local k = e[1] .. "." .. e[2]; incoming[k] = incoming[k] or {}; table.insert(incoming[k], g) end
        end
        local li = 0
        for _, g in ipairs(grid) do
            for _, e in ipairs(g.edges) do
                local to = byPos[e[1] .. "." .. e[2]]
                local l = to and self:Line(li + 1)
                if l then
                    li = li + 1
                    local x1, y1 = at(g.tier, g.col)
                    local x2, y2 = at(to.tier, to.col)
                    local sx, sy, ex, ey = x1 + size / 2, y1 - size, x2 + size / 2, y2
                    if to.tier == g.tier then sx, sy, ex, ey = x1 + size, y1 - size / 2, x2, y2 - size / 2 end
                    pcall(l.SetStartPoint, l, "TOPLEFT", self, sx, sy)
                    pcall(l.SetEndPoint, l, "TOPLEFT", self, ex, ey)
                    local lit = g.rank >= g.max and g.rank > 0
                    pcall(l.SetColorTexture, l, lit and 0.95 or 0.35, lit and 0.78 or 0.33, lit and 0.2 or 0.3, lit and 0.95 or 0.8)
                    l:Show()
                end
            end
        end
        for i, g in ipairs(grid) do
            local c = self:Cell(i)
            c.data = g
            c:SetSize(size, size)
            c:ClearAllPoints()
            local x, y = at(g.tier, g.col)
            c:SetPoint("TOPLEFT", x, y)
            c.tex:SetTexture(g.icon or 134400)
            local state
            if g.rank > 0 then state = g.rank >= g.max and "max" or "part"
            else
                state = (tree.p or 0) >= 5 * (g.tier - 1) and "open" or "locked"
                for _, from in ipairs(incoming[g.tier .. "." .. g.col] or {}) do if from.rank < from.max then state = "locked" end end
            end
            local col = STATE[state]
            c.edge:SetVertexColor(col[1], col[2], col[3], 1)
            local lit = g.rank > 0
            c.tex:SetDesaturated(not lit)
            c.tex:SetAlpha(lit and 1 or (state == "open" and 0.7 or 0.4))
            if lit then c.rank:SetText(g.rank); c.rank:SetTextColor(col[1], col[2], col[3]); c.badge:Show() else c.badge:Hide() end
            c:Show()
        end
    end
    return t
end

local function build(page)
    local head = CC.PageHeader(page, "Roster", "Gear, talents and professions of everyone in the guild")
    local ask = head:AddRight(W.Button(page, "Ask for updates", 140, 36, "ghost"))
    W.Tip(ask, "Ask for updates", "Everyone online with Coconomics sends their gear and talents again.")
    ask:SetScript("OnClick", function() RO.AskAll(true); CC.Print("Asked the guild for fresh profiles.") end)

    ------------------------------------------------------------------
    -- the list
    ------------------------------------------------------------------
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 16, -84); left:SetPoint("BOTTOMLEFT", 16, 16); left:SetWidth(350)
    local find = W.Input(left, 350, "Search names", nil, function(t) search = (t or ""):lower(); page.refresh() end)
    find:SetPoint("TOPLEFT", 0, 0)
    local seg = W.Segmented(left, { { "online", "Online" }, { "raid", "Group" }, { "all", "All" } }, function(k) filter = k; page.refresh() end, 30)
    seg:SetPoint("TOPLEFT", find, "BOTTOMLEFT", 0, -8)
    local sortSeg = W.Segmented(left, { { "name", "A–Z" }, { "ilvl", "iLvl" }, { "rank", "Rank" } }, function(k) sortBy = k; page.refresh() end, 30)
    sortSeg:SetPoint("TOPRIGHT", find, "BOTTOMRIGHT", 0, -8)
    local cols = W.Columns(left, { { "Name", nil }, { "Lvl", 30, "CENTER" }, { "Spec", 70 }, { "iLvl", 36, "CENTER" }, { "Ench", 36, "CENTER" } })
    cols:SetPoint("TOPLEFT", 0, -84); cols:SetPoint("TOPRIGHT", 0, -84)
    local list = W.List(left, 30, function(row)
        row.sel = W.Box(row, "raise", "border", 7); row.sel:Hide()
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(6, 6); row.dot:SetPoint("LEFT", 3, 0)
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub", "body", "CENTER"), W.Text(row, 11, "sub"), W.Text(row, 12, "text", "mono", "CENTER"), W.Text(row, 11, "sub", "body", "CENTER") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnClick", function(self) selName = self.data.name; page.refresh() end)
    end, function(row, m)
        cols:Layout(row, function(i) return row.cells[i] end)
        if m.name == selName then row.sel:Show() else row.sel:Hide() end
        row.dot:SetVertexColor(W.Color(m.online and "mint" or "mute"))
        row.cells[1]:SetText(CC.Colored(m.name, m.class))
        row.cells[2]:SetText(m.lv and m.lv > 0 and m.lv or "")
        local spec = RO.Spec(m.p)
        row.cells[3]:SetText(spec or (W.Hex("mute") .. "—|r"))
        local il = RO.ItemLevel(m.p)
        row.cells[4]:SetText(il or (W.Hex("mute") .. "—|r"))
        if m.p and m.p.g then
            local miss = #RO.MissingEnchants(m.p)
            row.cells[5]:SetText(miss == 0 and (W.Hex("mint") .. "OK|r") or (W.Hex("coral") .. miss .. "|r"))
        else row.cells[5]:SetText(W.Hex("mute") .. "—|r") end
    end)
    list:SetPoint("TOPLEFT", cols, "BOTTOMLEFT", 0, -4); list:SetPoint("BOTTOMRIGHT", 0, 22)
    local count = W.Text(left, 10, "mute"); count:SetPoint("BOTTOMLEFT", 2, 2)

    ------------------------------------------------------------------
    -- the character sheet
    ------------------------------------------------------------------
    local right = CreateFrame("Frame", nil, page)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 14, 0); right:SetPoint("BOTTOMRIGHT", -16, 16)
    W.Box(right, "shell", "line", 12)
    right.tab = "gear"

    -- header: class crest, name, details; item level and attendance on the right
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

    local tabs = W.Segmented(right, { { "gear", "Gear" }, { "talents", "Talents" }, { "profile", "Profile" } }, function(k) right.tab = k; page.refresh() end, 28)
    tabs:SetPoint("TOPLEFT", 16, -78)
    local summary = W.Text(right, 11, "sub"); summary:SetPoint("LEFT", tabs, "RIGHT", 14, 0); summary:SetPoint("RIGHT", -110, 0)
    summary:SetWordWrap(false)
    local inspect = W.Button(right, "Inspect", 90, 28, "ghost"); inspect:SetPoint("TOPRIGHT", -14, -78)
    W.Tip(inspect, "Inspect", "Reads their gear and talents. They have to be in your group and close by.")
    inspect:SetScript("OnClick", function() if selName then RO.Inspect(selName) end end)
    local none = W.Text(right, 13, "dim", "body", "CENTER"); none:SetPoint("CENTER", 0, -30); none:SetWidth(420); none:SetWordWrap(true)

    -- gear: slots down both sides, the model and item level history between, weapons under
    local gear = CreateFrame("Frame", nil, right)
    gear:SetPoint("TOPLEFT", 16, -118); gear:SetPoint("BOTTOMRIGHT", -16, 12)
    gear.left, gear.right, gear.weapons = {}, {}, {}
    for i, slot in ipairs(LEFT_SLOTS) do
        local f = makeSlot(gear, "left"); f.slot = slot
        f:SetPoint("TOPLEFT", 0, -(i - 1) * 46)
        gear.left[i] = f
    end
    for i, slot in ipairs(RIGHT_SLOTS) do
        local f = makeSlot(gear, "right"); f.slot = slot
        f:SetPoint("TOPRIGHT", 0, -(i - 1) * 46)
        gear.right[i] = f
    end
    for i, slot in ipairs(WEAPON_SLOTS) do
        local f = CreateFrame("Frame", nil, gear)
        f:SetSize(130, 64)
        f.icon = W.ItemIcon(f, 40); f.icon:SetPoint("TOP", 0, 0)
        f.lvl = f.icon:CreateFontString(nil, "OVERLAY"); f.lvl:SetFont(W.Font("mono"), 10, "OUTLINE"); f.lvl:SetPoint("BOTTOMLEFT", 4, 3)
        f.name = W.Text(f, 10, "text", "bold", "CENTER"); f.name:SetPoint("TOP", f.icon, "BOTTOM", 0, -4); f.name:SetWidth(130); f.name:SetWordWrap(false)
        f.ench = W.Text(f, 9, "mute", "body", "CENTER"); f.ench:SetPoint("TOP", f.name, "BOTTOM", 0, -1); f.ench:SetWidth(130); f.ench:SetWordWrap(false)
        f.slot = slot
        f:SetPoint("BOTTOM", (i - 2) * 140, 0)
        gear.weapons[i] = f
    end
    local mid = CreateFrame("Frame", nil, gear)
    mid:SetPoint("TOPLEFT", 196, 0); mid:SetPoint("BOTTOMRIGHT", -196, 76)
    local okM, model = pcall(CreateFrame, "DressUpModel", nil, mid)
    if not okM or not model then model = CreateFrame("PlayerModel", nil, mid) end
    model:SetPoint("TOPLEFT", 0, 0); model:SetPoint("BOTTOMRIGHT", mid, "RIGHT", 0, -10)
    local modelNote = W.Text(mid, 10, "mute", "body", "CENTER"); modelNote:SetPoint("CENTER", model, "CENTER"); modelNote:SetWidth(170); modelNote:SetWordWrap(true)
    modelNote:SetText("No model yet: it shows once they share a profile with this version, or when they're in your group.")
    -- the model: the player themselves when the game can show them (me, or a group member
    -- nearby), otherwise put together from their race, sex and gear, as the dressing room does.
    -- Only reloaded when something changed: reloading on every refresh makes it blink.
    local modelKey
    local function fit()
        if model.SetCamDistanceScale and pcall(model.SetCamDistanceScale, model, 1.7) then return end
        if model.SetModelScale then pcall(model.SetModelScale, model, 0.75) end
    end
    function showModel(m)
        local p = m.p
        local unit = CC.UnitFor(m.name)
        if unit and unit ~= "player" and not (UnitIsVisible and UnitIsVisible(unit)) then unit = nil end
        local key
        if unit then key = "u:" .. unit .. ":" .. m.name
        elseif p and p.ri and p.sx and model.SetCustomRace then key = "d:" .. m.name .. ":" .. (p.t or 0)
        else return false end
        if key == modelKey and model:IsShown() then return true end
        if unit then
            if not pcall(model.SetUnit, model, unit) then return false end
        else
            if not pcall(model.SetCustomRace, model, p.ri, p.sx - 2) then return false end
            if model.Undress then pcall(model.Undress, model) end
            if model.TryOn then
                for slot, str in pairs(p.g or {}) do
                    do
                        local id = CC.ItemID(str)
                        if id then pcall(model.TryOn, model, "item:" .. id) end
                    end
                end
            end
        end
        pcall(model.SetFacing, model, 0.35)
        fit()
        modelKey = key
        return true
    end
    local chart = makeChart(mid)
    chart:SetPoint("TOPLEFT", mid, "LEFT", 0, -16); chart:SetPoint("BOTTOMRIGHT", 0, 0)
    -- the slot names need the room the side columns have
    gear:SetScript("OnSizeChanged", function(self)
        local w = (self:GetWidth() or 600)
        local side = math.max(170, math.min(250, (w - 200) / 2))
        for _, f in ipairs(self.left) do f:SetWidth(side) end
        for _, f in ipairs(self.right) do f:SetWidth(side) end
        mid:ClearAllPoints(); mid:SetPoint("TOPLEFT", side + 8, 0); mid:SetPoint("BOTTOMRIGHT", -(side + 8), 76)
    end)

    -- talents: the three trees side by side
    local tal = CreateFrame("Frame", nil, right)
    tal:SetPoint("TOPLEFT", 10, -118); tal:SetPoint("BOTTOMRIGHT", -10, 10)
    tal.trees = { makeTree(tal), makeTree(tal), makeTree(tal), makeTree(tal) }
    tal.count = 3
    function tal.Layout(self)
        local n = math.max(1, self.count or 3)
        local w = ((self:GetWidth() or 600) - 8 * (n - 1)) / n
        for i, t in ipairs(self.trees) do
            t:ClearAllPoints(); t:SetPoint("TOPLEFT", (i - 1) * (w + 8), 0); t:SetWidth(w); t:SetPoint("BOTTOM", 0, 0)
        end
    end
    tal:SetScript("OnSizeChanged", tal.Layout)

    -- profile: raid record, professions, resistances, attunements, notes
    local prof = CreateFrame("Frame", nil, right)
    prof:SetPoint("TOPLEFT", 20, -124); prof:SetPoint("BOTTOMRIGHT", -20, 12)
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
    prof.res = block("Resistances", 1, 140)
    prof.att = block("Attunements", 2, 140)
    prof.notes = block("Notes", 1, 230)
    prof:SetScript("OnSizeChanged", function(self)
        local w = ((self:GetWidth() or 600) - 24) / 2
        for k, b in ipairs(self.blocks) do
            b.cap:ClearAllPoints(); b.cap:SetPoint("TOPLEFT", (b.col - 1) * (w + 24), -b.y)
            b.t:SetWidth(k == 5 and (self:GetWidth() or 600) or w)
        end
    end)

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
        if p then
            psrc:SetText(p.src == "inspect" and ("Inspected " .. ago(p.t)) or (("Snapshot %s · Coconomics %s"):format(ago(p.t), p.v or "")))
        else
            psrc:SetText("No snapshot yet: they share one when they log in with Coconomics, or inspect them.")
        end
        -- the big numbers: item level and slots, and attendance
        local il, loading = RO.ItemLevel(p)
        local slots, filled = 0, 0
        for _, s in ipairs(RO.SLOTS) do if s[1] ~= 4 and s[1] ~= 19 then slots = slots + 1; if p and p.g and p.g[s[1]] then filled = filled + 1 end end end
        bigA:SetText(il and (il .. (loading and "+" or "")) or "—")
        capA:SetText(p and p.g and ("Item level · %d of %d slots"):format(filled, slots) or "Item level")
        local rec = RO.Record(m.name)
        bigB:SetText(rec.att and (rec.att .. "%") or "—")
        capB:SetText("Attendance")

        inspect:SetShown(m.inRaid and m.name ~= CC.Me())
        inspect:SetUsable(RO.CanInspect(m.name))

        local tab = right.tab
        tabs:Select(tab)
        local hasGear = p and p.g and next(p.g) ~= nil
        local hasTal = p and p.tl and p.tl[1] ~= nil
        local has = (tab == "gear" and hasGear) or (tab == "talents" and hasTal) or tab == "profile"
        gear:SetShown(tab == "gear" and hasGear); tal:SetShown(tab == "talents" and hasTal); prof:SetShown(tab == "profile")
        none:SetShown(not has)
        none:SetText(tab == "gear" and "No gear seen yet." or "No talents seen yet.")

        if tab == "gear" then
            local miss = RO.MissingEnchants(p)
            summary:SetText(hasGear and (#miss == 0 and (W.Hex("mint") .. "Everything enchanted|r") or (W.Hex("coral") .. "Missing enchants: " .. table.concat(miss, ", ") .. "|r")) or "")
            if hasGear then
                for _, f in ipairs(gear.left) do fillSlot(f, f.slot, p.g[f.slot]) end
                for _, f in ipairs(gear.right) do fillSlot(f, f.slot, p.g[f.slot]) end
                for _, f in ipairs(gear.weapons) do fillSlot(f, f.slot, p.g[f.slot]) end
                -- the model: only for someone the game can show (me, or a group member nearby)
                if showModel(m) then model:Show(); modelNote:Hide() else model:Hide(); modelNote:Show(); modelKey = nil end
                chart:Set(RO.History(m.name))
            end
        elseif tab == "talents" then
            local spec, pts = RO.Spec(p)
            summary:SetText(spec and (spec .. W.Hex("mute") .. "  " .. pts .. "|r") or "")
            local n = hasTal and math.min(#p.tl, 4) or 0
            tal.count = n
            tal:Layout()
            for i, t in ipairs(tal.trees) do t:Set(i <= n and p.tl[i] or nil, m.class, i) end
        else
            summary:SetText("")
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
        count:SetText(("%d shown · %d of %d with a snapshot"):format(#rows, shared, #all))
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
