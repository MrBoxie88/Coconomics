local _, CC = ...
local W = CC.W

-- The main window: sidebar on the left, one page at a time on the right.
local PAGES, ORDER = {}, {}
local frame, current

local SYSTEMS = {
    council = { "Loot council", "Raiders answer, officers vote, the master looter awards." },
    dkp     = { "DKP", "Raiders bid points; the highest valid bid wins." },
    epgp    = { "EP/GP", "Highest EP ÷ GP among Need wins; GP is charged." },
    hybrid  = { "Council + points", "The council votes with points on every row." },
    sr      = { "Soft reserve", "Reservers roll for their items; the rest roll main or off spec." },
}
CC.SYSTEMS = SYSTEMS

-- key, label, icon, build(page) -> refresh fn; soon = shown but not clickable yet
-- pages with a painted icon in Media/Icons (page-<key>.tga)
-- painted art for a new page: add the key here and drop Media/Icons/page-<key>.tga in (then remove it from PAGE_TEX)
local PAGE_TEX = {}
local PAGE_ART = { professions = true, session = true, plan = true, signups = true, roster = true, standings = true, ledger = true, history = true, stats = true, settings = true }
function CC.RegisterPage(key, label, icon, build, soon)
    PAGES[key] = { key = key, label = label, icon = icon, build = build, soon = soon }
    ORDER[#ORDER + 1] = key
end

-- pages a loot system doesn't need are hidden (the guild's officers pick the system)
local POINTS_ONLY = { standings = true, ledger = true }
function CC.PageShown(key)
    if POINTS_ONLY[key] then return CC.GuildSystem.UsesPoints() end
    return true
end
-- labels that follow the system
local function labelFor(key)
    return PAGES[key].label
end

local function layoutNav()
    if not frame then return end
    local y = -80
    for _, key in ipairs(ORDER) do
        local b = frame.nav[key]
        local shown = CC.PageShown(key)
        b:SetShown(shown)
        if shown then
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", 12, y); b:SetPoint("RIGHT", -12, 0)
            b.t:SetText(labelFor(key))
            y = y - 42
        end
    end
end

-- a page's header: title, subtitle, and room on the right for buttons
function CC.PageHeader(page, title, sub)
    local h = CreateFrame("Frame", nil, page)
    h:SetPoint("TOPLEFT"); h:SetPoint("TOPRIGHT")
    h:SetHeight(68)
    W.Fill(h, "header", 1)
    local line = W.Line(h, "line"); line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    -- the Zugnomics crest beside every page's title
    h.crest = h:CreateTexture(nil, "ARTWORK")
    h.crest:SetTexture(W.MEDIA .. "crest")
    h.crest:SetSize(48, 48)
    h.crest:SetPoint("LEFT", 16, 0)
    h.title = W.Text(h, 20, "text", "head")
    h.title:SetPoint("TOPLEFT", 74, sub and -15 or -24)
    h.title:SetText(title or "")
    h.sub = W.Text(h, 11, "dim")
    h.sub:SetPoint("TOPLEFT", h.title, "BOTTOMLEFT", 0, -5)
    h.sub:SetText(sub or "")
    h.right = {}
    -- buttons are added right to left
    function h:AddRight(widget, gap)
        widget:SetParent(self)
        widget:ClearAllPoints()
        local prev = self.right[#self.right]
        if prev then widget:SetPoint("RIGHT", prev, "LEFT", -(gap or 8), 0) else widget:SetPoint("RIGHT", -52, 0) end
        self.right[#self.right + 1] = widget
        -- the subtitle stops short of the buttons (cut off with "..." rather than running under them)
        self.sub:SetPoint("RIGHT", widget, "LEFT", -16, 0)
        self.sub:SetWordWrap(false)
        return widget
    end
    if frame then frame:DragBy(h) end
    W.Tip(h, function(self) return self.sub:IsTruncated() and self.title:GetText() or nil end, function(self) return self.sub:GetText() end)
    page.header = h
    return h
end

local function build()
    local d = CC.DB()
    local f = W.Window("ZugnomicsFrame", 1280, 740, "MEDIUM")
    frame = f

    -- sidebar
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", 1, -1); side:SetPoint("BOTTOMLEFT", 1, 1)
    side:SetWidth(214)
    side.box = W.Box(side, "deep", nil, 11)
    local edge = W.Line(side, "line", true); edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT")
    f:DragBy(side)

    local logo = W.Logo(side, 40)
    logo:SetPoint("TOPLEFT", 18, -18)
    local name = W.Text(side, 18, "text", "head")
    name:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -3)
    name:SetText("Zugnomics")
    local tag = W.Text(side, 9, "lagoon", "bold")
    tag:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 1, -4)
    tag:SetText("L O O T   E C O N O M Y")

    f.nav = {}
    for _, key in ipairs(ORDER) do
        local p = PAGES[key]
        local b = CreateFrame("Button", nil, side)
        b:SetHeight(40)
        b.box = W.Box(b, "raise", "border", 8)
        -- painted page icons (Media/Icons/page-<key>), in full colour
        local art = PAGE_ART[key] or PAGE_TEX[key]
        b.icon = W.Icon(b, art and ("page-" .. key) or p.icon, art and 30 or 18, "dim")
        if PAGE_TEX[key] then
            -- a game icon stands in until the page has painted art
            b.icon:SetTexture(PAGE_TEX[key]); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92); b.icon:SetSize(26, 26)
        end
        b.icon:SetPoint("LEFT", art and 7 or 12, 0)
        b.art = art
        b.t = W.Text(b, 13, "dim", "bold")
        b.t:SetPoint("LEFT", b.icon, "RIGHT", 12, 0)
        b.t:SetText(p.label)
        if p.soon then
            b.badge = W.Pill(b, 9)
            b.badge:SetPoint("RIGHT", -8, 0)
            b.badge:Set("SOON", W.Color("mute"))
            b:SetAlpha(0.7)
            W.Tip(b, p.label, "Attendance and automatic EP arrive with DKP and EP/GP.")
        end
        b.key = key
        function b:Paint()
            local on = current == self.key
            if on then self.box:Show() elseif self:IsMouseOver() and not p.soon then self.box:Show(); self.box:SetBorder(0, 0, 0, 0) else self.box:Hide() end
            if on then self.box:SetBorder("border", 1) end
            local c = on and "text" or (self:IsMouseOver() and not p.soon and "sub" or "dim")
            self.t:SetTextColor(W.Color(c))
            if self.art then
                self.icon:SetVertexColor(1, 1, 1)
                self.icon:SetAlpha(on and 1 or (self:IsMouseOver() and 0.95 or 0.72))
            else
                self.icon:SetVertexColor(W.Color(on and "lagoonText" or c))
            end
        end
        b:SetScript("OnEnter", function(self) self:Paint() end)
        b:SetScript("OnLeave", function(self) self:Paint() end)
        b:SetScript("OnClick", function(self) if not p.soon then CC.Open(self.key) end end)
        f.nav[key] = b
    end
    layoutNav()

    -- loot system card
    local sys = CreateFrame("Frame", nil, side)
    sys:SetPoint("BOTTOMLEFT", 12, 42); sys:SetPoint("BOTTOMRIGHT", -12, 42)
    sys:SetHeight(96)
    W.Box(sys, "shell", "line", 10)
    local cap = W.Text(sys, 10, "dim", "bold"); cap:SetPoint("TOPLEFT", 12, -12); cap:SetText("LOOT SYSTEM")
    local dot = sys:CreateTexture(nil, "ARTWORK"); dot:SetTexture(W.MEDIA .. "circle"); dot:SetSize(8, 8)
    dot:SetVertexColor(W.Color("sunset")); dot:SetPoint("TOPLEFT", 12, -34)
    f.sysName = W.Text(sys, 13, "text", "bold"); f.sysName:SetPoint("LEFT", dot, "RIGHT", 8, 0)
    f.sysNote = W.Text(sys, 11, "dim"); f.sysNote:SetPoint("TOPLEFT", 12, -52); f.sysNote:SetPoint("RIGHT", -12, 0)
    f.sysNote:SetWordWrap(true); f.sysNote:SetJustifyV("TOP")
    -- update available
    f.upd = CreateFrame("Button", nil, side)
    f.upd:SetPoint("BOTTOMLEFT", sys, "TOPLEFT", 0, 8); f.upd:SetPoint("BOTTOMRIGHT", sys, "TOPRIGHT", 0, 8)
    f.upd:SetHeight(46)
    f.upd.box = W.Box(f.upd, "shell", "sunset", 10)
    f.upd.k = W.Text(f.upd, 10, "sunset", "bold"); f.upd.k:SetPoint("TOPLEFT", 12, -9); f.upd.k:SetText("UPDATE AVAILABLE")
    f.upd.v = W.Text(f.upd, 11, "sub"); f.upd.v:SetPoint("TOPLEFT", f.upd.k, "BOTTOMLEFT", 0, -4); f.upd.v:SetPoint("RIGHT", -10, 0)
    f.upd:SetScript("OnClick", function() CC.Version.ShowUpdate() end)
    f.upd:SetScript("OnEnter", function(self) self.box:SetFill("raise", 1) end)
    f.upd:SetScript("OnLeave", function(self) self.box:SetFill("shell", 1) end)
    f.upd:Hide()
    f.syncDot = side:CreateTexture(nil, "ARTWORK"); f.syncDot:SetTexture(W.MEDIA .. "circle"); f.syncDot:SetSize(7, 7)
    f.syncDot:SetPoint("BOTTOMLEFT", 20, 20)
    f.ver = W.Text(side, 11, "dim"); f.ver:SetPoint("LEFT", f.syncDot, "RIGHT", 8, 0)

    -- pages
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
    f.body:SetPoint("BOTTOMRIGHT", -1, 1)
    f.close = W.CloseButton(f)
    f.close:SetPoint("TOPRIGHT", -14, -19)
    f.close:SetFrameLevel(f:GetFrameLevel() + 20)
    f.close:SetScript("OnClick", function() f:Hide() end)

    f.pages = {}
    f:SetScript("OnShow", function() if current and f.pages[current] and f.pages[current].refresh then f.pages[current].refresh() end end)
end

local function paintSystem()
    local s = SYSTEMS[CC.DB().system] or SYSTEMS.council
    frame.sysName:SetText(s[1])
    frame.sysNote:SetText(s[2])
    local text, color = "v" .. CC.VERSION, "mute"
    if CC.Sync then text, color = CC.Sync.Status() end
    frame.ver:SetText(text)
    local l = CC.Version and CC.Version.Latest()
    frame.upd:SetShown(l ~= nil)
    if l then frame.upd.v:SetText(("%s is out · you have %s"):format(l.v, CC.VERSION)) end
    frame.syncDot:SetVertexColor(W.Color(color))
end

function CC.Open(key)
    if not frame then build() end
    key = key or current or "session"
    if not PAGES[key] or PAGES[key].soon or not CC.PageShown(key) then key = "session" end
    current = key
    for k, pg in pairs(frame.pages) do pg:SetShown(k == key) end
    if not frame.pages[key] then
        local pg = CreateFrame("Frame", nil, frame.body)
        pg:SetAllPoints()
        frame.pages[key] = pg
        local ok, refresh = pcall(PAGES[key].build, pg)
        if ok then pg.refresh = refresh else CC.Print("|cffff8f80" .. key .. " page failed:|r " .. tostring(refresh)) end
    end
    for _, b in pairs(frame.nav) do b:Paint() end
    paintSystem()
    frame:Show()
    local pg = frame.pages[key]
    if pg.refresh then pg.refresh() end
end

function CC.Toggle(key)
    if frame and frame:IsShown() and (not key or key == current) then frame:Hide() else CC.Open(key) end
end
function CC.IsOpen(key) return frame and frame:IsShown() and (not key or current == key) end
function CC.Refresh(key)
    if not (frame and frame:IsShown()) then return end
    if key and key ~= current then return end
    local pg = frame.pages[current]
    if pg and pg.refresh then pg.refresh() end
    paintSystem()
end
function CC.SetScale(s)
    CC.DB().scale = s
    if frame then frame:SetScale(s) end
    if CC.PopupFrame then CC.PopupFrame():SetScale(s) end
end

-- the guild changed its loot system: hide or show pages, leave a page that went away
CC:On("SYSTEM", function()
    if not frame then return end
    layoutNav()
    if current and not CC.PageShown(current) then CC.Open("session") return end
    for _, b in pairs(frame.nav) do b:Paint() end
    if frame:IsShown() then CC.Refresh() end
end)

CC:On("UPDATE_AVAILABLE", function() if frame then paintSystem() end end)
