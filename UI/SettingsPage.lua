local _, CC = ...
local W = CC.W

local QUALITY = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }

local SYSTEM_CARDS = {
    { "council", "Loot council", "Raiders answer, officers vote, the master looter awards. No points." },
    { "dkp", "DKP", "Points from kills and attendance. Raiders bid; the highest bid wins." },
    { "epgp", "EP/GP", "Effort points earn, gear points cost. Highest EP ÷ GP among Need wins." },
    { "hybrid", "Council + points", "Council votes with DKP or priority shown on every row." },
    { "sr", "Soft reserve", "Raiders reserve items before the raid; reservers roll for them." },
}

local function build(page)
    local x = {}   -- rows the loot system shows or hides (a table keeps the refresh under Lua's upvalue limit)
    local d = CC.DB()
    CC.PageHeader(page, "Settings", "Only the session owner's settings go out to the raid")

    -- scrolling body
    local scroll = CreateFrame("ScrollFrame", nil, page)
    scroll:SetPoint("TOPLEFT", 0, -68); scroll:SetPoint("BOTTOMRIGHT", 0, 0)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(900, 1000)
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, body:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 50)))
    end)

    -- loot system picker
    local cap = W.Text(body, 10, "dim", "bold"); cap:SetPoint("TOPLEFT", 24, -22); cap:SetText("LOOT SYSTEM")
    local sysNote = W.Text(body, 11, "dim"); sysNote:SetPoint("LEFT", cap, "RIGHT", 12, 0)
    local cards = {}
    for i, sc in ipairs(SYSTEM_CARDS) do
        local c = CreateFrame("Button", nil, body)
        c:SetHeight(132)
        c.box = W.Box(c, "shell", "line", 12)
        c.radio = c:CreateTexture(nil, "ARTWORK"); c.radio:SetTexture(W.MEDIA .. "ring"); c.radio:SetSize(16, 16)
        c.radio:SetPoint("TOPRIGHT", -14, -14)
        c.dot = c:CreateTexture(nil, "OVERLAY"); c.dot:SetTexture(W.MEDIA .. "circle"); c.dot:SetSize(8, 8)
        c.dot:SetPoint("CENTER", c.radio, "CENTER"); c.dot:SetVertexColor(W.Color("lagoon"))
        c.title = W.Text(c, 16, "text", "head"); c.title:SetPoint("TOPLEFT", 16, -16); c.title:SetText(sc[2])
        c.body = W.Text(c, 11, "dim"); c.body:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -8); c.body:SetPoint("RIGHT", -16, 0)
        c.body:SetWordWrap(true); c.body:SetJustifyV("TOP"); c.body:SetText(sc[3])
        c.tag = W.Pill(c, 10); c.tag:SetPoint("BOTTOMLEFT", 14, 14)
        c.tag:Set(({ council = "Votes · notes · BiS", dkp = "Bids · decay · zero-sum", epgp = "Priority · no bidding", hybrid = "Best of both", sr = "Reserves · /roll" })[sc[1]], W.Color("sunset"))
        c.key, c.soon = sc[1], sc[4]
        c:SetScript("OnClick", function(self)
            if CC.GuildSystem.Set(self.key) then page.refresh() end
        end)
        cards[i] = c
    end

    -- three cards of settings in two columns
    local council = W.Card(body, "Council", "Who sees the votes and notes. Raid leader and master looter are always on it.")
    local rank = W.Stepper(body, 0, 9, 1, function(v) d.council.maxRank = v end, function(v) return CC.RankName(v) end)
    rank:SetWidth(170)
    council:Row("Guild ranks", "This rank and above", rank)
    local names = W.Input(body, 220, "Name, Name", function(t) d.council.names = CC.Trim(t) end)
    council:Row("Also on the council", "Comma separated", names)
    local anon = W.Switch(body, function(v) d.anonymous = v end)
    x.rAnon = council:Row("Anonymous votes", "Council sees counts, not names", anon)

    local answers = W.Card(body, "Answers")
    local timeout = W.Stepper(body, 15, 300, 15, function(v) d.timeout = v end, function(v) return v .. " s" end)
    x.rTimeout = answers:Row("Time to answer", "Raiders see a countdown", timeout)
    local pass = W.Switch(body, function(v) d.passOnTimeout = v end)
    x.rPass = answers:Row("Pass when time runs out", "Unanswered items count as Pass", pass)
    local q = W.Stepper(body, 2, 5, 1, function(v) d.minQuality = v end, function(v) return QUALITY[v] or tostring(v) end)
    x.rQuality = answers:Row("Council items from", "Lower quality is left to normal loot", q)
    local autoPass = W.Switch(body, function(v) d.autoPass = v end)
    answers:Row("Pass on items I can't use", "Wrong armour, weapon or class: passed for you", autoPass)

    local ml = W.Card(body, "Master looter")
    local auto = W.Switch(body, function(v) d.autoOpen = v end)
    ml:Row("Open when I loot a boss", "Shows the Start council banner", auto)
    local ann = W.Switch(body, function(v) d.announce = v end)
    ml:Row("Announce awards", "In raid chat", ann)
    local autoTrade = W.Switch(body, function(v) d.autoTrade = v end)
    ml:Row("Put awards in the trade", "Opening a trade with a winner adds their items", autoTrade)
    local wCmd = W.Switch(body, function(v) d.whisperCommands = v end)
    x.rWCmd = ml:Row("Whisper commands", "Raiders without Zugnomics answer by whisper: '1 need', '1 bid 50'", wCmd)
    local wAnn = W.Switch(body, function(v) d.whisperAnnounce = v end)
    ml:Row("Post loot in raid chat", "Numbered items and how to whisper, when a session starts", wAnn)
    local wHide = W.Switch(body, function(v) d.hideWhispers = v end)
    ml:Row("Hide command whispers", "Keeps '1 need' and the replies out of your chat window", wHide)

    local L = CC.Ledger
    local P = L.Settings()
    -- who runs the loot: the guild master decides for everyone
    local GS = CC.GuildSystem
    x.off = W.Card(body, "Officers", "Officers change these settings, run sessions and edit points. The guild master decides who they are.")
    x.offRank = W.Stepper(body, 0, 9, 1, function(v)
        if GS.InGuild() then GS.SetOfficers(v, GS.Admins()) else P.officerRank = v end
        L.Changed(); page.refresh()
    end, function(v) return CC.RankName(v) end)
    x.offRank:SetWidth(200)
    x.rOffRank = x.off:Row("Officer rank", "This guild rank and every rank above it", x.offRank)
    x.offNames = W.Input(body, 220, "Name, Name", function(t)
        if not GS.AmGM() then return end
        local rank = GS.OfficerRank() or P.officerRank or 1
        GS.SetOfficers(rank, GS.ParseNames(t)); L.Changed(); page.refresh()
    end)
    x.rOffNames = x.off:Row("Also officers", "Players added by name, whatever their rank", x.offNames)
    -- what everyone else sees in place of the controls
    x.offRankT = W.Text(body, 13, "text", "bold"); x.offRankT:SetHeight(20)
    x.rOffRankT = x.off:Row("Officer rank", "Set by the guild master", x.offRankT)
    x.offNamesT = W.Text(body, 12, "sub"); x.offNamesT:SetHeight(20); x.offNamesT:SetWidth(240); x.offNamesT:SetJustifyH("RIGHT")
    x.offNamesT:SetWordWrap(false)
    x.rOffNamesT = x.off:Row("Also officers", "Added by name", x.offNamesT)
    x.offYou = W.Text(body, 12, "dim"); x.offYou:SetWidth(200); x.offYou:SetJustifyH("RIGHT")
    x.rOffYou = x.off:Row("You", "", x.offYou)

    local points = W.Card(body, "Points", "Used by the ledger now, and by DKP and EP/GP bidding next.")
    local dkpDecay = W.Stepper(body, 1, 50, 1, function(v) P.dkpDecay = v end, function(v) return v .. "%" end)
    x.rDkpDecay = points:Row("DKP decay", "Taken when an officer runs decay", dkpDecay)
    local epDecay = W.Stepper(body, 1, 50, 1, function(v) P.epgpDecay = v end, function(v) return v .. "%" end)
    x.rEpDecay = points:Row("EP/GP decay", "EP and GP both", epDecay)
    CC.Weekly.Settings()
    x.autoDecay = W.Switch(body, function(v) P.autoDecay = v; page.refresh() end)
    x.rAutoDecay = points:Row("Weekly decay by itself", "Taken once on reset day by the first officer online", x.autoDecay)
    x.resetDay = W.Stepper(body, 1, 7, 1, function(v) P.resetDay = v; page.refresh() end, function(v) return CC.Weekly.DAYS[v] end)
    x.resetDay:SetWidth(170)
    x.rResetDay = points:Row("Reset day", "Your clock", x.resetDay)
    x.resetHour = W.Stepper(body, 0, 23, 1, function(v) P.resetHour = v; page.refresh() end, function(v) return ("%02d:00"):format(v) end)
    x.resetRow = points:Row("Reset time", "", x.resetHour)
    local baseGP = W.Stepper(body, 0, 1000, 10, function(v) P.baseGP = v; L.Changed() end)
    x.rBaseGP = points:Row("Base GP", "Added to everyone's GP", baseGP)
    local minEP = W.Stepper(body, 0, 5000, 50, function(v) P.minEP = v; L.Changed() end)
    x.rMinEP = points:Row("Minimum EP", "Below this you lose priority", minEP)

    -- rules for each points system
    local R = CC.Points.Rules()
    local dkp = W.Card(body, "DKP bidding")
    local style = W.Segmented(body, { { "open", "Open" }, { "sealed", "Sealed" }, { "second", "2nd price" } }, function(k) R.style = k end, 32)
    dkp:Row("Auction style", "Who sees bids, and what the winner pays", style).full = "Open: everyone sees the bids. Sealed: only the loot master sees the bids, and the winner pays their bid. 2nd price: sealed too, but the winner pays the second-highest bid + 1."
    local minBid = W.Stepper(body, 0, 1000, 5, function(v) R.minBid = v end)
    dkp:Row("Minimum bid", "Lower bids are refused", minBid)
    local step = W.Stepper(body, 1, 100, 1, function(v) R.bidStep = v end)
    dkp:Row("Bid steps", "Open auctions go up by this", step)
    local maxPct = W.Stepper(body, 10, 100, 10, function(v) R.maxPct = v end, function(v) return v .. "%" end)
    dkp:Row("Max bid", "Share of your balance you can spend", maxPct)
    local zs = W.Switch(body, function(v) R.zeroSum = v end)
    dkp:Row("Zero-sum", "The price is shared out to the rest of the raid", zs)
    local snipe = W.Stepper(body, 0, 30, 5, function(v) R.antiSnipe = v end, function(v) return v == 0 and "Off" or (v .. " s") end)
    dkp:Row("Anti-snipe", "Open auctions: a late top bid resets the clock to this", snipe)

    local epgp = W.Card(body, "EP/GP costs")
    local scaleGP = W.Stepper(body, 1, 500, 1, function(v) R.gpScale = v; page.refresh() end)
    epgp:Row("GP scale", "Multiplies every item's cost", scaleGP)
    local osPct = W.Stepper(body, 0, 100, 5, function(v) R.offspecPct = v end, function(v) return v .. "%" end)
    epgp:Row("Offspec cost", "Share of GP for Offspec; Greed is free", osPct)
    local example = W.Text(body, 12, "sunset", "mono")
    example:SetSize(160, 20); example:SetJustifyH("RIGHT")
    epgp:Row("Example", "An item level 81 epic two-hander", example)

    local hyb = W.Card(body, "Council + points")
    local hp = W.Segmented(body, { { "dkp", "DKP" }, { "epgp", "EP/GP" } }, function(k) R.hybridPoints = k; page.refresh() end, 32)
    hyb:Row("Points shown", "On every row for the council", hp)
    local hc = W.Switch(body, function(v) R.hybridCharge = v end)
    hyb:Row("Charge the winner", "GP from the formula, or a DKP price you set", hc)

    -- soft reserve: SR or SR+, for the whole guild
    x.srC = W.Card(body, "Soft reserve", "SR+ adds a growing bonus to reserve rolls for raiders who keep reserving the same item.")
    x.srKind = W.Segmented(body, { { "sr", "SR" }, { "plus", "SR+" } }, function(k) CC.GuildSystem.SetPlus({ on = k == "plus" }); page.refresh() end, 32)
    x.srC:Row("Kind", "Plain reserves, or reserves that build a bonus", x.srKind)
    x.srMax = W.Stepper(body, 1, 5, 1, function(v) CC.GuildSystem.SetPlus({ max = v }) end)
    x.srC:Row("Reserves each", "Items each raider may reserve", x.srMax)
    x.srStep = W.Stepper(body, 1, 100, 1, function(v) CC.GuildSystem.SetPlus({ step = v }); page.refresh() end, function(v) return "+" .. v end)
    x.rSrStep = x.srC:Row("Bonus per raid", "Each raid they signed up for and came to with the same reserve", x.srStep)
    x.srCap = W.Stepper(body, 1, 500, 5, function(v) CC.GuildSystem.SetPlus({ cap = v }) end, function(v) return "+" .. v end)
    x.rSrCap = x.srC:Row("Bonus can reach", "Back to zero when they win it or reserve something else", x.srCap)

    local RS = CC.RaidNight.Settings()
    local night = W.Card(body, "Raid night", "Written by one officer in the raid, so nothing is paid twice.")
    local autoBoss = W.Switch(body, function(v) RS.autoBoss = v end)
    x.rAutoBoss = night:Row("Points for boss kills", "Attendance is always saved", autoBoss)
    local bossDKP = W.Stepper(body, 0, 500, 1, function(v) RS.bossDKP = v end, function(v) return v .. " DKP" end)
    x.rBossDKP = night:Row("Boss award · DKP", "For DKP and Council + DKP", bossDKP)
    local bossEP = W.Stepper(body, 0, 5000, 10, function(v) RS.bossEP = v end, function(v) return v .. " EP" end)
    x.rBossEP = night:Row("Boss award · EP", "For EP/GP and Council + EP/GP", bossEP)
    local benchPct = W.Stepper(body, 0, 100, 5, function(v) RS.benchPct = v end, function(v) return v .. "%" end)
    x.rBench = night:Row("Bench share", "Of boss and on-time points, online only", benchPct)
    local autoOn = W.Switch(body, function(v) RS.autoOnTime = v end)
    x.rAutoOn = night:Row("On-time bonus", "Paid once, in the first 15 minutes", autoOn)
    local startAt = W.Input(body, 90, "19:30", function(t)
        local h, m = CC.Trim(t):match("^(%d%d?):(%d%d)$")
        if h and tonumber(h) < 24 and tonumber(m) < 60 then RS.startTime = ("%02d:%02d"):format(tonumber(h), tonumber(m)) end
        page.refresh()
    end)
    night:Row("Raid start time", "Your clock, 24-hour", startAt)
    local onDKP = W.Stepper(body, 0, 500, 1, function(v) RS.onTimeDKP = v end, function(v) return v .. " DKP" end)
    x.rOnDKP = night:Row("On-time · DKP", nil, onDKP)
    local onEP = W.Stepper(body, 0, 5000, 10, function(v) RS.onTimeEP = v end, function(v) return v .. " EP" end)
    x.rOnEP = night:Row("On-time · EP", nil, onEP)
    local word = W.Input(body, 110, "bench", function(t) if CC.Trim(t) ~= "" then RS.benchWord = CC.Trim(t):lower() end; page.refresh() end)
    night:Row("Bench whisper", "Players whisper this word to an officer", word)
    x.targets = W.Input(body, 110, "2/8/30", function(t)
        local tg = CC.SignUps.ParseTargets(CC.Trim(t))
        if tg then RS.roleTargets = ("%d/%d/%d"):format(tg.tank, tg.healer, tg.dps) end
        page.refresh()
    end)
    night:Row("Role targets", "Tanks/healers/DPS a night needs, for sign-ups", x.targets)
    x.autoInv = W.Switch(body, function(v) d.autoInvite = v end)
    night:Row("Invite on whisper", "\"inv\" whispered to you invites them when you can", x.autoInv)
    x.invGuild = W.Switch(body, function(v) d.autoInviteGuildOnly = v end)
    night:Row("Guild members only", "For invite whispers", x.invGuild)
    local buffCheck = W.Switch(body, function(v) d.buffCheck = v end)
    night:Row("Buff check on ready check", "Tells you who has no flask or food", buffCheck)

    local io = W.Card(body, "Import & export", "Every import is previewed first and goes on the ledger, so it can be undone.")
    local bPoints = W.Button(body, "Import points…", 140, 34, "ghost")
    bPoints:SetScript("OnClick", function() CC.OpenImport("csv") end)
    x.rImport = io:Row("Points", "From a CSV, officer notes (EPGP, CEPGP) or MonolithDKP", bPoints)
    local bRC = W.Button(body, "Import history…", 140, 34, "ghost")
    bRC:SetScript("OnClick", function() CC.OpenImport("rc") end)
    x.rRC = io:Row("Loot history", "From RCLootCouncil", bRC)
    local bBackup = W.Button(body, "Backup…", 140, 34, "ghost")
    bBackup:SetScript("OnClick", function() CC.OpenImport("backup") end)
    x.rBackup = io:Row("Ledger backup", "Copy the whole ledger out, or restore it", bBackup)
    local bTMB = W.Button(body, "Loot plan…", 140, 34, "ghost")
    bTMB:SetScript("OnClick", function() CC.Open("plan") end)
    io:Row("Priorities and reserves", "That's My BiS and softres.it imports are on the Loot plan", bTMB)
    local bBot = W.Button(body, "Zugnomics bot…", 140, 34, "ghost")
    bBot:SetScript("OnClick", function() CC.ShowBotInfo() end)
    io:Row("Discord", "Raid-Helper sync and the night report, from an officer's PC", bBot)
    local bOver = W.Button(body, "Clear prices", 140, 34, "danger")
    bOver:SetScript("OnClick", function()
        W.Confirm("Clear item prices", "Every item goes back to its normal GP cost and minimum bid.", "Clear", function()
            local o = CC.Plans.Overrides()
            for k in pairs(o) do o[k] = nil end
            page.refresh()
        end)
    end)
    local overRow = io:Row("Item prices", "Right-click an item in a session or the Loot plan to set one", bOver)

    local look = W.Card(body, "Window")
    local scale = W.Stepper(body, 0.7, 1.3, 0.05, function(v) CC.SetScale(v) end, function(v) return math.floor(v * 100 + 0.5) .. "%" end)
    look:Row("Size", "Scales every Zugnomics window", scale)
    local mm = W.Switch(body, function(v) d.minimap.hide = not v; if CC.UpdateMinimap then CC.UpdateMinimap() end end)
    look:Row("Minimap button", "Left-click opens, right-click shows the loot popup", mm)
    local testBtn = W.Button(body, "Start a test session", 170, 36, "primary")
    testBtn:SetScript("OnClick", function() CC:StartTest() end)
    look:Row("Try it alone", "Your gear and nine made-up raiders", testBtn)

    -- about, with the full logo
    local about = CreateFrame("Frame", nil, body)
    about:SetHeight(150)
    W.Box(about, "shell", "line", 12)
    local big = about:CreateTexture(nil, "ARTWORK"); big:SetTexture(W.MEDIA .. "logo-full"); big:SetSize(120, 120)
    big:SetPoint("LEFT", 12, 0)
    local at = W.Text(about, 18, "text", "head"); at:SetPoint("TOPLEFT", big, "TOPRIGHT", 12, -30); at:SetText("Zugnomics " .. CC.VERSION)
    local ab = W.Text(about, 12, "dim"); ab:SetPoint("TOPLEFT", at, "BOTTOMLEFT", 0, -8); ab:SetPoint("RIGHT", -18, 0)
    ab:SetWordWrap(true); ab:SetJustifyV("TOP")
    ab:SetText("Crack open the loot. Loot council, DKP and EP/GP with a synced points ledger. /zug test tries the system you picked, alone.")
    local av = W.Text(about, 12, "sub"); av:SetPoint("TOPLEFT", ab, "BOTTOMLEFT", 0, -10); av:SetPoint("RIGHT", -170, 0)
    local upd = W.Button(about, "Updates", 130, 34, "ghost")
    upd:SetPoint("BOTTOMRIGHT", -16, 16)
    upd:SetScript("OnClick", function() CC.Version.ShowUpdate() end)
    about.av, about.upd = av, upd

    local function layout()
        local w = (scroll:GetWidth() or 900)
        body:SetWidth(w)
        local inner = w - 48
        local cw = (inner - 12 * (#cards - 1)) / #cards
        for i, c in ipairs(cards) do
            c:ClearAllPoints(); c:SetPoint("TOPLEFT", 24 + (i - 1) * (cw + 12), -42); c:SetWidth(cw)
        end
        local half = (inner - 16) / 2
        local y1, y2 = 192, 192
        local function place(card, col)
            card:ClearAllPoints()
            card:SetWidth(half)
            if col == 1 then card:SetPoint("TOPLEFT", 24, -y1); y1 = y1 + card:GetHeight() + 16
            else card:SetPoint("TOPLEFT", 24 + half + 16, -y2); y2 = y2 + card:GetHeight() + 16 end
        end
        local sys = d.system
        -- what this loot system uses: rows that don't apply are hidden and their card closes up
        local cur = (sys == "dkp" and "dkp") or (sys == "epgp" and "epgp") or (sys == "hybrid" and (R.hybridPoints == "dkp" and "dkp" or "epgp")) or nil
        local isDKP, isEP, votes = cur == "dkp", cur == "epgp", sys == "council" or sys == "hybrid"
        local function show(row, on) if on then row:Show() else row:Hide() end end
        show(x.rAnon, votes)
        council.desc:SetText(votes and "Who sees the votes and notes. Raid leader and master looter are always on it."
            or (sys == "sr" and "Who sees every reserve and roll. Raid leader and master looter are always on it."
            or "Who sees every bid and answer. Raid leader and master looter are always on it."))
        points.desc:SetText(isDKP and "DKP: earned for kills and attendance, spent on loot." or "EP/GP: effort points earn, gear points cost.")
        -- officers: the guild master edits, everyone else reads
        local gm, inGuild = GS.AmGM(), GS.InGuild()
        local edit = gm or not inGuild
        show(x.rOffRank, edit); show(x.rOffNames, gm); show(x.rOffRankT, not edit); show(x.rOffNamesT, not edit)
        show(x.rOffYou, inGuild)
        -- officers see everything; raiders only their own settings
        local locked = inGuild and not L.CanEdit()
        x.locked = locked
        show(x.rTimeout, not locked); show(x.rPass, not locked); show(x.rQuality, not locked)
        answers.title:SetText(locked and "Your loot" or "Answers")
        show(x.rDkpDecay, isDKP); show(x.rEpDecay, isEP); show(x.rBaseGP, isEP); show(x.rMinEP, isEP)
        show(x.rAutoDecay, cur ~= nil); show(x.rResetDay, cur ~= nil); show(x.resetRow, cur ~= nil)
        show(x.rAutoBoss, cur ~= nil); show(x.rBossDKP, isDKP); show(x.rBossEP, isEP); show(x.rBench, cur ~= nil)
        show(x.rAutoOn, cur ~= nil); show(x.rOnDKP, isDKP); show(x.rOnEP, isEP)
        show(x.rImport, cur ~= nil); show(x.rBackup, cur ~= nil); show(overRow, cur ~= nil)
        show(x.rRC, sys ~= "sr")
        if x.rWCmd.help then
            x.rWCmd.help:SetText("Raiders without Zugnomics answer by whisper: " .. (isDKP and sys == "dkp" and "'1 bid 50', '1 pass'"
                or (sys == "sr" and "'sr [item]', '1 roll'" or "'1 need', '1 greed'")))
        end
        night.desc:SetText(cur and "Written by one officer in the raid, so nothing is paid twice." or "Start time, sign-ups and invites. Attendance is still saved.")
        local plus = CC.GuildSystem.Plus()
        show(x.rSrStep, plus.on); show(x.rSrCap, plus.on)
        for _, card in ipairs({ council, points, night, io, ml, answers, x.off, x.srC }) do card:Relayout() end
        x.srC:SetShown(not locked and (sys == "sr" or sys == "hybrid"))
        dkp:SetShown(not locked and sys == "dkp"); epgp:SetShown(not locked and (sys == "epgp" or (sys == "hybrid" and R.hybridPoints == "epgp"))); hyb:SetShown(not locked and sys == "hybrid")
        for _, card in ipairs({ council, ml, night, io }) do card:SetShown(not locked) end
        points:SetShown(not locked and cur ~= nil)
        place(x.off, 1)
        if locked then
            place(answers, 2); place(look, y1 <= y2 and 1 or 2)
        else
            if sys == "dkp" then place(dkp, 1) end
            if sys == "hybrid" then place(hyb, 1) end
            if x.srC:IsShown() then place(x.srC, 1) end
            if epgp:IsShown() then place(epgp, 2) end
            place(council, 1); place(answers, 2); place(ml, 2); place(look, 1)
            if points:IsShown() then place(points, y1 <= y2 and 1 or 2) end
            place(night, y1 <= y2 and 1 or 2); place(io, y1 <= y2 and 1 or 2)
        end
        local y = math.max(y1, y2)
        about:ClearAllPoints(); about:SetPoint("TOPLEFT", 24, -y); about:SetPoint("RIGHT", body, "RIGHT", -24, 0)
        body:SetHeight(y + 150 + 24)
    end
    scroll:SetScript("OnSizeChanged", layout)

    function page.refresh()
        for _, c in ipairs(cards) do
            local on = d.system == c.key
            c.box:SetBorder(on and "lagoon" or "line", 1)
            c.box:SetFill(on and "lagoonDeep" or "shell", 1)
            c.radio:SetVertexColor(W.Color(on and "lagoon" or "border"))
            c.dot:SetShown(on)
            c:SetAlpha((c.soon or (CC.GuildSystem.Locked() and not on)) and 0.55 or 1)
        end
        local by, t = CC.GuildSystem.SetBy()
        if CC.GuildSystem.Testing() then
            sysNote:SetText(W.Hex("sunset") .. "Testing on your client only|r · /zug testsystem off goes back to the guild's")
        elseif CC.GuildSystem.Locked() then
            sysNote:SetText("Your officers pick this for the whole guild" .. (by and (" · set by " .. by .. " " .. CC.Ago(t)) or "") .. ". Pages it doesn't use are hidden.")
        elseif CC.GuildSystem.InGuild() then
            sysNote:SetText("Applies to everyone in the guild with Zugnomics" .. (by and (" · last set by " .. by .. " " .. CC.Ago(t)) or "") .. ". Pages it doesn't use are hidden.")
        else
            sysNote:SetText("Pages this system doesn't use are hidden.")
        end
        rank:SetValue(d.council.maxRank or 1)
        names:SetValue(d.council.names or "")
        anon:SetValue(d.anonymous)
        timeout:SetValue(d.timeout or 60)
        pass:SetValue(d.passOnTimeout)
        q:SetValue(d.minQuality or 4)
        auto:SetValue(d.autoOpen)
        ann:SetValue(d.announce)
        scale:SetValue(d.scale or 1)
        mm:SetValue(not d.minimap.hide)
        wCmd:SetValue(d.whisperCommands ~= false); wAnn:SetValue(d.whisperAnnounce ~= false); wHide:SetValue(d.hideWhispers ~= false)
        local latest = CC.Version.Latest()
        about.av:SetText(latest and (W.Hex("sunset") .. ("Update available: %s (you have %s)"):format(latest.v, CC.VERSION) .. "|r")
            or (W.Hex("mint") .. "Up to date|r" .. W.Hex("dim") .. " · the newest version anyone in your guild runs|r"))
        about.upd:SetLabel(latest and "Get the update" or "Download links")
        autoPass:SetValue(d.autoPass ~= false); autoTrade:SetValue(d.autoTrade ~= false); buffCheck:SetValue(d.buffCheck ~= false)
        local nOver = 0
        for _ in pairs(CC.Plans.Overrides()) do nOver = nOver + 1 end
        overRow.help:SetText(nOver > 0 and (nOver .. " item" .. (nOver == 1 and " has" or "s have") .. " a set price. Right-click items to change them.") or "Right-click an item in a session or the Loot plan to set one")
        bOver:SetUsable(nOver > 0 and CC.Ledger.CanEdit())
        snipe:SetValue(R.antiSnipe or 10)
        x.autoDecay:SetValue(P.autoDecay == true); x.resetDay:SetValue(P.resetDay or 3); x.resetHour:SetValue(P.resetHour or 9)
        if x.resetRow and x.resetRow.help then x.resetRow.help:SetText("Next: " .. date("%a %d %b %H:%M", CC.Weekly.NextReset()) .. (CC.Weekly.Currency() and "" or " · no points system")) end
        x.targets:SetValue(RS.roleTargets or "2/8/30")
        x.autoInv:SetValue(d.autoInvite ~= false); x.invGuild:SetValue(d.autoInviteGuildOnly ~= false)
        style:Select(R.style); minBid:SetValue(R.minBid); step:SetValue(R.bidStep); maxPct:SetValue(R.maxPct); zs:SetValue(R.zeroSum)
        scaleGP:SetValue(R.gpScale); osPct:SetValue(R.offspecPct)
        example:SetText(CC.FmtPoints(R.gpScale * 2 ^ (81 / 26) * 2) .. " GP")
        hp:Select(R.hybridPoints); hc:SetValue(R.hybridCharge)
        local plus = CC.GuildSystem.Plus()
        x.srKind:Select(plus.on and "plus" or "sr"); x.srMax:SetValue(plus.max); x.srStep:SetValue(plus.step); x.srCap:SetValue(plus.cap)
        autoBoss:SetValue(RS.autoBoss); bossDKP:SetValue(RS.bossDKP); bossEP:SetValue(RS.bossEP); benchPct:SetValue(RS.benchPct)
        autoOn:SetValue(RS.autoOnTime); startAt:SetValue(RS.startTime); onDKP:SetValue(RS.onTimeDKP); onEP:SetValue(RS.onTimeEP); word:SetValue(RS.benchWord)
        local GSr = CC.GuildSystem
        local orank = GSr.OfficerRank() or P.officerRank or 1
        x.offRank:SetValue(orank)
        x.offNames:SetValue(table.concat(GSr.Admins(), ", "))
        x.offRankT:SetText(CC.RankName(orank) .. " and up")
        local adm = GSr.Admins()
        x.offNamesT:SetText(#adm > 0 and table.concat(adm, ", ") or (W.Hex("mute") .. "Nobody|r"))
        local me = CC.Ledger.IsOfficer(CC.Me())
        x.offYou:SetText(GSr.AmGM() and (W.Hex("sunset") .. "Guild master|r") or (me and (W.Hex("mint") .. "Officer|r") or (W.Hex("dim") .. "Raider · loot settings are read-only|r")))
        dkpDecay:SetValue(P.dkpDecay); epDecay:SetValue(P.epgpDecay)
        baseGP:SetValue(P.baseGP); minEP:SetValue(P.minEP)
        layout()
    end
    return page.refresh
end

CC.RegisterPage("settings", "Settings", "settings", build)
