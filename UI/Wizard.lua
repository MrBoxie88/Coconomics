local _, CC = ...
local W = CC.W
local L = CC.Ledger

-- First-time setup for a guild: the loot system, who the officers are, that system's own settings,
-- and where the Discord bot comes from. Raid days and times are set when officers post raids on the
-- sign-up calendar, so they aren't asked here. Opens by itself once for an officer whose guild has
-- no loot system yet; /zug setup any time.
local frame
local step = 1
local pick = {}
local STEPS = { "Loot system", "Officers", "Settings", "Discord", "Done" }
local QUALITY = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }
local TITLE3 = { council = "Loot council", dkp = "DKP", epgp = "EP/GP", hybrid = "Council + points", sr = "Soft reserve" }
local BOT_LINK = "https://github.com/MrBoxie88/coconomics/tree/main/companion"

local function usesPoints() return pick.sys == "dkp" or pick.sys == "epgp" or pick.sys == "hybrid" end
local function cur()
    if pick.sys == "epgp" then return "epgp" end
    if pick.sys == "hybrid" then return pick.hybrid or "dkp" end
    return "dkp"
end

-- the Discord bot: what it is and where to get it (also used by Settings)
function CC.ShowBotInfo()
    CC.W.CopyBox("Zugnomics bot for Discord", BOT_LINK,
        "Copy the link, download the bot from it and run it on an officer's PC. Then type /zugnomics setup in your Discord and the bot asks the rest.")
end

local function build()
    local f = W.Window("ZugnomicsWizard", 640, 600)
    frame = f
    f:DragBy(f)
    local title = W.Text(f, 20, "text", "head"); title:SetPoint("TOPLEFT", 26, -22); title:SetText("Set up Zugnomics")
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -60, 0)
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() CC.DB().setupDone = true; f:Hide() end)

    f.dots = {}
    for k, name in ipairs(STEPS) do
        local t = W.Text(f, 11, "mute", "bold")
        if k == 1 then t:SetPoint("TOPLEFT", 26, -72) else t:SetPoint("LEFT", f.dots[k - 1], "RIGHT", 18, 0) end
        f.dots[k] = t
    end
    local line = W.Line(f, "line"); line:SetPoint("TOPLEFT", 26, -94); line:SetPoint("TOPRIGHT", -26, -94)

    -- a page, and a page of rows (label and help on the left, the control on the right)
    f.pages = {}
    local function rows(p, top)
        p.y = top or 60
        function p:Row(label, help, control)
            local l = W.Text(self, 13, "text", "bold"); l:SetPoint("TOPLEFT", 0, -self.y); l:SetText(label)
            if help then local h = W.Text(self, 11, "mute"); h:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -3); h:SetText(help); l.help = h end
            control:SetParent(self); control:ClearAllPoints(); control:SetPoint("TOPRIGHT", 0, -self.y + 4)
            self.y = self.y + (help and 52 or 44)
            return l
        end
        return p
    end
    local function newPage(heading, text)
        local p = CreateFrame("Frame", nil, f)
        p:SetPoint("TOPLEFT", 26, -110); p:SetPoint("BOTTOMRIGHT", -26, 70)
        p.h = W.Text(p, 16, "text", "head"); p.h:SetPoint("TOPLEFT"); p.h:SetText(heading)
        p.d = W.Text(p, 12, "sub"); p.d:SetPoint("TOPLEFT", p.h, "BOTTOMLEFT", 0, -6); p.d:SetPoint("RIGHT")
        p.d:SetWordWrap(true); p.d:SetJustifyH("LEFT"); p.d:SetText(text or "")
        rows(p)
        p:Hide()
        f.pages[#f.pages + 1] = p
        return p
    end

    ------------------------------------------------------------------
    -- 1: the loot system
    ------------------------------------------------------------------
    local p1 = newPage("How does your guild hand out loot?", "Everyone in the guild with Zugnomics follows this, and pages it doesn't use are hidden.")
    p1.opts = {}
    for k, key in ipairs({ "council", "dkp", "epgp", "hybrid", "sr" }) do
        local s = CC.SYSTEMS[key]
        local b = CreateFrame("Button", nil, p1)
        b:SetHeight(50); b:SetPoint("TOPLEFT", 0, -56 - (k - 1) * 58); b:SetPoint("RIGHT")
        b.box = W.Box(b, "shell", "line", 8)
        b.t = W.Text(b, 13, "text", "bold"); b.t:SetPoint("TOPLEFT", 14, -9); b.t:SetText(s[1])
        b.d = W.Text(b, 11, "dim"); b.d:SetPoint("TOPLEFT", b.t, "BOTTOMLEFT", 0, -4); b.d:SetPoint("RIGHT", -14, 0)
        b.d:SetWordWrap(false); b.d:SetText(s[2])
        b.key = key
        b:SetScript("OnClick", function(self) pick.sys = self.key; frame.paint() end)
        p1.opts[k] = b
    end

    ------------------------------------------------------------------
    -- 2: officers (the guild master decides; everyone else sees it)
    ------------------------------------------------------------------
    local p2 = newPage("Who runs the loot?", "")
    p2.rank = W.Stepper(p2, 0, 9, 1, function(v) pick.rank = v end, function(v) return CC.RankName(v) end)
    p2.rank:SetWidth(200)
    p2.rankRow = p2:Row("Officer rank", "This guild rank and every rank above it", p2.rank)
    local function setAdmins(t) pick.admins = CC.GuildSystem.ParseNames(t or "") end
    p2.names = W.Input(p2, 240, "Name, Name", setAdmins, setAdmins)
    p2.namesRow = p2:Row("Also officers", "Players added by name, whatever their rank", p2.names)
    p2.mine = W.Text(p2, 11, "dim"); p2.mine:SetPoint("TOPLEFT", 0, -p2.y - 6); p2.mine:SetPoint("RIGHT")

    ------------------------------------------------------------------
    -- 3: the chosen system's own settings, one set of rows per system
    ------------------------------------------------------------------
    local p3 = newPage("", "")
    p3.sets = {}
    local function set(key, text)
        local s = rows(CreateFrame("Frame", nil, p3), 60)
        s:SetPoint("TOPLEFT"); s:SetPoint("BOTTOMRIGHT")
        s.text = text
        s:Hide()
        p3.sets[key] = s
        return s
    end
    local function councilRows(s)
        s.rank = W.Stepper(s, 0, 9, 1, function(v) pick.cRank = v end, function(v) return CC.RankName(v) end)
        s.rank:SetWidth(200)
        s:Row("Who votes", "This rank and above, plus the raid leader and loot master", s.rank)
        local function setNames(t) pick.cNames = CC.Trim(t or "") end
        s.names = W.Input(s, 220, "Name, Name", setNames, setNames)
        s:Row("Also on the council", "Names, comma separated", s.names)
        s.anon = W.Switch(s, function(v) pick.anon = v end)
        s:Row("Anonymous votes", "The council sees counts, not names", s.anon)
    end
    local function bossRow(s)
        s.boss = W.Stepper(s, 0, 5000, 1, function(v) pick.boss = v end)
        s.bossRow = s:Row("Points per boss kill", "Everyone in the raid; 0 turns it off", s.boss)
    end
    local function decayRows(s)
        s.decay = W.Stepper(s, 0, 50, 1, function(v) pick.decay = v end, function(v) return v == 0 and "Off" or (v .. "%") end)
        s:Row("Weekly decay", "Taken once on reset day; 0 turns it off", s.decay)
        s.day = W.Stepper(s, 1, 7, 1, function(v) pick.day = v end, function(v) return CC.Weekly.DAYS[v] end)
        s.day:SetWidth(170)
        s:Row("Reset day", "Your clock", s.day)
    end

    local sc = set("council", "Raiders answer, the council votes, and an officer awards.")
    councilRows(sc)
    sc.timeout = W.Stepper(sc, 15, 300, 15, function(v) pick.timeout = v end, function(v) return v .. " s" end)
    sc:Row("Time to answer", "Raiders see a countdown", sc.timeout)
    sc.q = W.Stepper(sc, 2, 5, 1, function(v) pick.quality = v end, function(v) return QUALITY[v] or tostring(v) end)
    sc:Row("Council items from", "Lower quality goes to normal loot", sc.q)
    sc.wc = W.Switch(sc, function(v) pick.wc = v end)
    sc:Row("Whisper commands", "Raiders without the addon answer by whisper", sc.wc)

    local sd = set("dkp", "Raiders earn points for showing up and bid them on loot.")
    sd.style = W.Segmented(sd, { { "open", "Open" }, { "sealed", "Sealed" }, { "second", "2nd price" } }, function(k) pick.style = k end, 32)
    sd:Row("Auction style", "Sealed hides bids; 2nd price pays the next bid + 1", sd.style)
    sd.minBid = W.Stepper(sd, 0, 1000, 5, function(v) pick.minBid = v end)
    sd:Row("Minimum bid", "Lower bids are refused", sd.minBid)
    sd.zs = W.Switch(sd, function(v) pick.zeroSum = v end)
    sd:Row("Zero-sum", "The price is shared out to the rest of the raid", sd.zs)
    bossRow(sd)
    decayRows(sd)

    local se = set("epgp", "Effort points for showing up, gear points for loot. Highest EP ÷ GP among Need wins.")
    bossRow(se)
    se.baseGP = W.Stepper(se, 0, 1000, 10, function(v) pick.baseGP = v end)
    se:Row("Base GP", "Added to everyone's GP", se.baseGP)
    se.minEP = W.Stepper(se, 0, 5000, 50, function(v) pick.minEP = v end)
    se:Row("Minimum EP", "Below this you lose priority", se.minEP)
    se.scale = W.Stepper(se, 1, 500, 1, function(v) pick.gpScale = v end)
    se:Row("GP scale", "Multiplies every item's cost", se.scale)
    decayRows(se)

    local sh = set("hybrid", "The council votes, with points shown on every row.")
    councilRows(sh)
    sh.hp = W.Segmented(sh, { { "dkp", "DKP" }, { "epgp", "EP/GP" } }, function(k) pick.hybrid = k end, 32)
    sh:Row("Points shown", "On every row for the council", sh.hp)
    sh.charge = W.Switch(sh, function(v) pick.charge = v end)
    sh:Row("Charge the winner", "GP from the formula, or a DKP price you set", sh.charge)
    bossRow(sh)

    local ss = set("sr", "Raiders reserve items before the raid, and reservers roll for them.")
    ss.kind = W.Segmented(ss, { { "sr", "SR" }, { "plus", "SR+" } }, function(k) pick.plus = k == "plus"; frame.paint() end, 32)
    ss:Row("Kind", "SR+ adds a bonus for each raid with the same reserve", ss.kind)
    ss.max = W.Stepper(ss, 1, 5, 1, function(v) pick.srMax = v end)
    ss:Row("Reserves each", "Items each raider may reserve", ss.max)
    ss.stepV = W.Stepper(ss, 1, 100, 1, function(v) pick.srStep = v end, function(v) return "+" .. v end)
    ss.stepRow = ss:Row("Bonus per raid", "Each raid they sign up for and come to", ss.stepV)
    ss.cap = W.Stepper(ss, 1, 500, 5, function(v) pick.srCap = v end, function(v) return "+" .. v end)
    ss.capRow = ss:Row("Bonus can reach", "Back to zero when they win it or reserve something else", ss.cap)
    ss.wc = W.Switch(ss, function(v) pick.wc = v end)
    ss:Row("Whisper commands", "Raiders without the addon reserve and roll by whisper", ss.wc)

    ------------------------------------------------------------------
    -- 4: Discord
    ------------------------------------------------------------------
    local p4 = newPage("Discord", "Optional. Skip it now if you like: the same link is in Settings, under Import & export.")
    local function infoCard(y, head, body)
        local c = CreateFrame("Frame", nil, p4)
        c:SetPoint("TOPLEFT", 0, -y); c:SetPoint("RIGHT")
        W.Box(c, "shell", "line", 10)
        c.h = W.Text(c, 13, "text", "bold"); c.h:SetPoint("TOPLEFT", 16, -14); c.h:SetText(head)
        c.b = W.Text(c, 12, "sub"); c.b:SetPoint("TOPLEFT", c.h, "BOTTOMLEFT", 0, -6); c.b:SetPoint("RIGHT", -16, 0)
        c.b:SetWordWrap(true); c.b:SetJustifyH("LEFT"); c.b:SetJustifyV("TOP"); c.b:SetSpacing(3); c.b:SetText(body)
        return c
    end
    local bot = infoCard(56, "The Zugnomics bot",
        "A Discord bot that runs on an officer's PC. It reads your Raid-Helper events into the sign-up calendar as they're posted, edited or deleted, sends sign-ups made in the game back, and posts the night report after the raid.")
    bot:SetHeight(150)
    p4.get = W.Button(bot, "Get the bot", 120, 32, "primary"); p4.get:SetPoint("BOTTOMLEFT", 16, 14)
    p4.get:SetScript("OnClick", CC.ShowBotInfo)
    local how = infoCard(222, "Setting it up",
        "1. Download the bot from the link and start it on the PC.\n2. In Discord, type /zugnomics setup. The bot asks for your raid channels, one per raid size.\n3. Keys and tokens go into the bot, never into the game.")
    how:SetHeight(130)

    ------------------------------------------------------------------
    -- 5: done
    ------------------------------------------------------------------
    local p5 = newPage("You're set", "Raid days, times and sizes are set when you post a raid on the sign-up calendar.")
    p5.sum = W.Text(p5, 12, "text"); p5.sum:SetPoint("TOPLEFT", 0, -64); p5.sum:SetPoint("RIGHT")
    p5.sum:SetWordWrap(true); p5.sum:SetJustifyH("LEFT"); p5.sum:SetSpacing(5)
    p5.post = W.Button(p5, "Post your first raid", 170, 36, "primary"); p5.post:SetPoint("BOTTOMLEFT", 0, 0)
    p5.post:SetScript("OnClick", function() frame:Hide(); CC.Open("signups") end)
    p5.test = W.Button(p5, "Try a test session", 160, 36, "ghost"); p5.test:SetPoint("LEFT", p5.post, "RIGHT", 8, 0)
    p5.test:SetScript("OnClick", function() frame:Hide(); CC:StartTest() end)

    f.back = W.Button(f, "Back", 90, 38, "ghost"); f.back:SetPoint("BOTTOMLEFT", 26, 18)
    f.back:SetScript("OnClick", function() step = math.max(1, step - 1); f.paint() end)
    f.next = W.Button(f, "Next", 130, 38, "primary"); f.next:SetPoint("BOTTOMRIGHT", -26, 18)
    f.next:SetScript("OnClick", function()
        if step == 1 and not pick.sys then return end
        if step == 4 then CC.Wizard.Apply() end
        if step == 5 then f:Hide(); CC.Open("session"); return end
        step = step + 1
        f.paint()
    end)

    function f.paint()
        for k, p in ipairs(f.pages) do p:SetShown(k == step) end
        local names = { "Loot system", "Officers", TITLE3[pick.sys] or "Settings", "Discord", "Done" }
        for k, t in ipairs(f.dots) do
            t:SetText(k .. "  " .. names[k]:upper())
            t:SetTextColor(W.Color(k == step and "lagoonText" or (k < step and "sub" or "mute")))
        end
        f.sub:SetText(("Step %d of %d · you can change all of it later in Settings"):format(step, #STEPS))
        f.back:SetShown(step > 1 and step < 5)
        f.next:SetLabel(step == 4 and "Finish" or (step == 5 and "Open Zugnomics" or "Next"))
        f.next:SetUsable(step ~= 1 or pick.sys ~= nil)

        for _, b in ipairs(p1.opts) do
            local on = b.key == pick.sys
            b.box:SetBorder(on and "lagoon" or "line")
            b.t:SetTextColor(W.Color(on and "lagoonText" or "text"))
        end

        -- officers: the guild master sets them; others see what was set
        local GS = CC.GuildSystem
        local gmEdit = GS.AmGM() or not GS.InGuild()
        p2.rank:SetValue(pick.rank)
        p2.names:SetValue(table.concat(pick.admins or {}, ", "))
        p2.rank:SetShown(gmEdit); p2.rankRow:SetShown(gmEdit); p2.rankRow.help:SetShown(gmEdit)
        p2.names:SetShown(gmEdit and GS.InGuild()); p2.namesRow:SetShown(gmEdit and GS.InGuild()); p2.namesRow.help:SetShown(gmEdit and GS.InGuild())
        p2.d:SetText(gmEdit and "Officers change settings, start sessions, award loot and edit points. The guild master always can."
            or ("Your guild master decides this: %s and up%s. They can change it in Settings › Officers."):format(CC.RankName(pick.rank),
                #(pick.admins or {}) > 0 and (", plus " .. table.concat(pick.admins, ", ")) or ""))
        local myRank = CC.GuildRank(CC.Me())
        p2.mine:ClearAllPoints(); p2.mine:SetPoint("TOPLEFT", 0, -(gmEdit and 172 or 60)); p2.mine:SetPoint("RIGHT")
        p2.mine:SetText(myRank and ("You are %s (rank %d)."):format(CC.RankName(myRank), myRank) or "")

        -- the chosen system's rows, filled with the current values
        p3.h:SetText(TITLE3[pick.sys] or "Settings")
        for key, s in pairs(p3.sets) do s:SetShown(key == pick.sys) end
        local s = p3.sets[pick.sys]
        if s then
            p3.d:SetText(s.text)
            if s.rank then s.rank:SetValue(pick.cRank); s.names:SetValue(pick.cNames or ""); s.anon:SetValue(pick.anon) end
            if s.timeout then s.timeout:SetValue(pick.timeout); s.q:SetValue(pick.quality) end
            if s.wc then s.wc:SetValue(pick.wc) end
            if s.style then s.style:Select(pick.style); s.minBid:SetValue(pick.minBid); s.zs:SetValue(pick.zeroSum) end
            if s.boss then
                local e = cur() == "epgp"
                pick.boss = pick.boss or 0
                s.boss:SetValue(pick.boss)
                s.bossRow:SetText(e and "EP per boss kill" or "DKP per boss kill")
            end
            if s.decay then s.decay:SetValue(pick.decay); s.day:SetValue(pick.day) end
            if s.baseGP then s.baseGP:SetValue(pick.baseGP); s.minEP:SetValue(pick.minEP); s.scale:SetValue(pick.gpScale) end
            if s.hp then s.hp:Select(pick.hybrid or "dkp"); s.charge:SetValue(pick.charge) end
            if s.kind then
                s.kind:Select(pick.plus and "plus" or "sr"); s.max:SetValue(pick.srMax)
                s.stepV:SetValue(pick.srStep); s.cap:SetValue(pick.srCap)
                for _, x in ipairs({ s.stepV, s.cap, s.stepRow, s.capRow, s.stepRow.help, s.capRow.help }) do x:SetShown(pick.plus) end
            end
        end

        if step == 5 then
            local sys = CC.SYSTEMS[pick.sys]
            local lines = { "Loot system: " .. W.Hex("lagoonText") .. (sys and sys[1] or "?") .. "|r",
                "Officers: " .. CC.RankName(pick.rank) .. " and up" .. (#(pick.admins or {}) > 0 and (", plus " .. table.concat(pick.admins, ", ")) or "") }
            if pick.sys == "council" or pick.sys == "hybrid" then
                lines[#lines + 1] = ("Council: %s and up%s · %s votes"):format(CC.RankName(pick.cRank), (pick.cNames or "") ~= "" and (", plus " .. pick.cNames) or "", pick.anon and "anonymous" or "open")
            end
            if pick.sys == "council" then lines[#lines + 1] = ("%d s to answer · %s items and up"):format(pick.timeout, QUALITY[pick.quality] or "?") end
            if pick.sys == "dkp" then
                lines[#lines + 1] = ("%s auctions · minimum bid %d%s"):format(({ open = "Open", sealed = "Sealed", second = "2nd price" })[pick.style] or "Open", pick.minBid, pick.zeroSum and " · zero-sum" or "")
            end
            if pick.sys == "epgp" then lines[#lines + 1] = ("Base GP %d · minimum EP %d · GP scale %d"):format(pick.baseGP, pick.minEP, pick.gpScale) end
            if usesPoints() then
                local u = cur() == "dkp" and "DKP" or "EP"
                lines[#lines + 1] = ("Boss kills: %d %s"):format(pick.boss or 0, u) .. ((pick.sys ~= "hybrid") and
                    (pick.decay > 0 and (" · %d%% decay every %s"):format(pick.decay, CC.Weekly.DAYS[pick.day]) or " · no decay") or "")
            end
            if pick.sys == "sr" then
                lines[#lines + 1] = pick.plus and ("SR+ · %d reserve%s each · +%d a raid, up to +%d"):format(pick.srMax, pick.srMax == 1 and "" or "s", pick.srStep, pick.srCap)
                    or ("Soft reserve · %d reserve%s each"):format(pick.srMax, pick.srMax == 1 and "" or "s")
            end
            p5.sum:SetText(table.concat(lines, "\n"))
        end
    end
end

CC.Wizard = {}
local function load()
    local P, RS, R = L.Settings(), CC.RaidNight.Settings(), CC.Points.Rules()
    CC.Weekly.Settings()
    local d = CC.DB()
    local GS = CC.GuildSystem
    local plus = GS.Plus()
    local admins = {}
    for _, n in ipairs(GS.Admins()) do admins[#admins + 1] = n end
    pick = {
        sys = GS.Data().sys or (d.system ~= "council" and d.system) or nil,
        rank = GS.OfficerRank() or P.officerRank or 1, admins = admins,
        cRank = d.council and d.council.maxRank or 1, cNames = d.council and d.council.names or "", anon = d.anonymous == true,
        timeout = d.timeout or 60, quality = d.minQuality or 4, wc = d.whisperCommands ~= false,
        style = R.style or "open", minBid = R.minBid or 0, zeroSum = R.zeroSum == true,
        baseGP = P.baseGP or 0, minEP = P.minEP or 0, gpScale = R.gpScale or 1,
        hybrid = R.hybridPoints or "dkp", charge = R.hybridCharge ~= false,
        decay = P.autoDecay and ((P.dkpDecay or P.epgpDecay) or 10) or 0, day = P.resetDay or 3,
        plus = plus.on == true, srMax = plus.max or 1, srStep = plus.step or 10, srCap = plus.cap or 50,
    }
    local epgp = cur() == "epgp"
    pick.boss = (epgp and RS.bossEP or RS.bossDKP) or 0
end

function CC.Wizard.Apply()
    local P, RS, R = L.Settings(), CC.RaidNight.Settings(), CC.Points.Rules()
    local d = CC.DB()
    local GS = CC.GuildSystem
    if GS.AmGM() then GS.SetOfficers(pick.rank, pick.admins or GS.Admins())
    elseif not GS.InGuild() then P.officerRank = pick.rank end
    L.Changed()
    if pick.sys == "council" or pick.sys == "hybrid" then
        d.council = d.council or {}
        d.council.maxRank, d.council.names, d.anonymous = pick.cRank, pick.cNames or "", pick.anon
    end
    if pick.sys == "council" then d.timeout, d.minQuality = pick.timeout, pick.quality end
    if pick.sys == "council" or pick.sys == "sr" then d.whisperCommands = pick.wc end
    if pick.sys == "dkp" then R.style, R.minBid, R.zeroSum = pick.style, pick.minBid, pick.zeroSum end
    if pick.sys == "epgp" then P.baseGP, P.minEP, R.gpScale = pick.baseGP, pick.minEP, pick.gpScale end
    if pick.sys == "hybrid" then R.hybridPoints, R.hybridCharge = pick.hybrid or "dkp", pick.charge end
    if usesPoints() then
        if cur() == "epgp" then RS.bossEP = pick.boss else RS.bossDKP = pick.boss end
        RS.autoBoss = (pick.boss or 0) > 0
        if pick.sys ~= "hybrid" then
            if pick.decay > 0 then if cur() == "epgp" then P.epgpDecay = pick.decay else P.dkpDecay = pick.decay end end
            P.autoDecay, P.resetDay = pick.decay > 0, pick.day
        end
    end
    if pick.sys == "sr" and GS.InGuild() then
        GS.SetPlus({ on = pick.plus, max = pick.srMax, step = pick.srStep, cap = pick.srCap })
    end
    if GS.InGuild() then GS.Set(pick.sys) else d.system = pick.sys; CC:Fire("SYSTEM", pick.sys) end
    d.setupDone = true
    CC.Refresh()
end

function CC.OpenWizard()
    if CC.GuildSystem.InGuild() and not L.CanEdit() then
        CC.Print("Only your guild's officers can set up Zugnomics. Ask one to run |cff5fd3c2/zug setup|r.")
        return
    end
    if not frame then build() end
    load()
    step = 1
    frame:Show()
    frame.paint()
end

-- first login as an officer of a guild without a loot system
CC:On("LOGIN", function()
    C_Timer.After(45, function()
        local d = CC.DB()
        if d.setupDone or not CC.GuildSystem.InGuild() then return end
        if CC.GuildSystem.Data().sys then d.setupDone = true; return end
        if L.CanEdit() and not (InCombatLockdown and InCombatLockdown()) then CC.OpenWizard() end
    end)
end)
