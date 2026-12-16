local _, CC = ...
local W = CC.W
local L = CC.Ledger

-- First-time setup for a new guild: loot system, who counts as an officer, points, raid nights.
-- Opens by itself once for an officer whose guild has no loot system yet; /coco setup any time.
local frame
local step = 1
local pick = {}
local STEPS = { "Loot system", "Officers", "Points", "Raid nights", "Done" }

local function usesPoints() return pick.sys == "dkp" or pick.sys == "epgp" or pick.sys == "hybrid" end
local function cur()
    if pick.sys == "epgp" then return "epgp" end
    if pick.sys == "hybrid" then return pick.hybrid or "dkp" end
    return "dkp"
end

local function build()
    local f = W.Window("CoconomicsWizard", 640, 520)
    frame = f
    f:DragBy(f)
    local title = W.Text(f, 20, "text", "head"); title:SetPoint("TOPLEFT", 26, -22); title:SetText("Set up Coconomics")
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -60, 0)
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() CC.DB().setupDone = true; f:Hide() end)

    -- step dots
    f.dots = {}
    for k, name in ipairs(STEPS) do
        local t = W.Text(f, 11, "mute", "bold")
        if k == 1 then t:SetPoint("TOPLEFT", 26, -72) else t:SetPoint("LEFT", f.dots[k - 1], "RIGHT", 18, 0) end
        t:SetText(k .. "  " .. name:upper())
        f.dots[k] = t
    end
    local line = W.Line(f, "line"); line:SetPoint("TOPLEFT", 26, -94); line:SetPoint("TOPRIGHT", -26, -94)

    f.pages = {}
    local function newPage(heading, text)
        local p = CreateFrame("Frame", nil, f)
        p:SetPoint("TOPLEFT", 26, -110); p:SetPoint("BOTTOMRIGHT", -26, 70)
        p.h = W.Text(p, 16, "text", "head"); p.h:SetPoint("TOPLEFT"); p.h:SetText(heading)
        p.d = W.Text(p, 12, "sub"); p.d:SetPoint("TOPLEFT", p.h, "BOTTOMLEFT", 0, -6); p.d:SetPoint("RIGHT")
        p.d:SetWordWrap(true); p.d:SetJustifyH("LEFT"); p.d:SetText(text)
        p.y = 60
        function p:Row(label, help, control)
            local l = W.Text(self, 13, "text", "bold"); l:SetPoint("TOPLEFT", 0, -self.y); l:SetText(label)
            if help then local h = W.Text(self, 11, "mute"); h:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -3); h:SetText(help); l.help = h end
            control:SetParent(self); control:ClearAllPoints(); control:SetPoint("TOPRIGHT", 0, -self.y + 4)
            self.y = self.y + (help and 52 or 44)
            return l
        end
        p:Hide()
        f.pages[#f.pages + 1] = p
        return p
    end

    -- 1: system
    local p1 = newPage("How does your guild hand out loot?", "Everyone in the guild with Coconomics follows this, and pages it doesn't use are hidden. Officers can change it later in Settings.")
    p1.opts = {}
    local order = { "council", "dkp", "epgp", "hybrid", "sr" }
    for k, key in ipairs(order) do
        local s = CC.SYSTEMS[key]
        local b = CreateFrame("Button", nil, p1)
        b:SetHeight(46); b:SetPoint("TOPLEFT", 0, -56 - (k - 1) * 52); b:SetPoint("RIGHT")
        b.box = W.Box(b, "shell", "line", 8)
        b.t = W.Text(b, 13, "text", "bold"); b.t:SetPoint("TOPLEFT", 14, -8); b.t:SetText(s[1])
        b.d = W.Text(b, 11, "dim"); b.d:SetPoint("TOPLEFT", b.t, "BOTTOMLEFT", 0, -3); b.d:SetText(s[2])
        b.key = key
        b:SetScript("OnClick", function(self) pick.sys = self.key; frame.paint() end)
        p1.opts[k] = b
    end

    -- 2: officers
    local p2 = newPage("Who runs the loot?", "This guild rank and every rank above it can change points, start sessions and award. The guild master always can.")
    p2.rank = W.Stepper(p2, 0, 9, 1, function(v) pick.rank = v end, function(v) return CC.RankName(v) end)
    p2.rank:SetWidth(200)
    p2:Row("Officer rank", "Lowest rank that counts as an officer", p2.rank)
    p2.mine = W.Text(p2, 11, "dim"); p2.mine:SetPoint("TOPLEFT", 0, -p2.y - 6); p2.mine:SetPoint("RIGHT")

    -- 3: points
    local p3 = newPage("Points", "")
    p3.hybrid = W.Segmented(p3, { { "dkp", "DKP" }, { "epgp", "EP/GP" } }, function(k) pick.hybrid = k; frame.paint() end, 32)
    p3.hyRow = p3:Row("Points on the council", "Council + points shows these on every row", p3.hybrid)
    p3.boss = W.Stepper(p3, 0, 5000, 1, function(v) pick.boss = v end)
    p3.bossRow = p3:Row("Points per boss kill", "Everyone in the raid, bench gets a share", p3.boss)
    p3.ontime = W.Stepper(p3, 0, 5000, 1, function(v) pick.ontime = v end)
    p3:Row("On-time bonus", "Paid once, in the first 15 minutes", p3.ontime)
    p3.decay = W.Stepper(p3, 0, 50, 1, function(v) pick.decay = v end, function(v) return v .. "%" end)
    p3:Row("Weekly decay", "0 turns it off", p3.decay)
    p3.day = W.Stepper(p3, 1, 7, 1, function(v) pick.day = v end, function(v) return CC.Weekly.DAYS[v] end)
    p3.day:SetWidth(170)
    p3:Row("Reset day", "Decay is taken by itself on this day", p3.day)
    p3.none = W.Text(p3, 12, "sub"); p3.none:SetPoint("TOPLEFT", 0, -60); p3.none:SetPoint("RIGHT"); p3.none:SetWordWrap(true)
    p3.none:SetText("Your loot system doesn't use points, so there's nothing to set here. Attendance is still saved.")

    -- 4: raid nights
    local p4 = newPage("Raid nights", "Used for the on-time bonus, sign-ups and auto-invite.")
    p4.start = W.Input(p4, 100, "19:30", function(t)
        local h, m = CC.Trim(t):match("^(%d%d?):(%d%d)$")
        if h and tonumber(h) < 24 and tonumber(m) < 60 then pick.start = ("%02d:%02d"):format(tonumber(h), tonumber(m)) end
    end)
    p4:Row("Raid start time", "Your clock, 24-hour", p4.start)
    p4.targets = W.Input(p4, 100, "2/8/30", function(t)
        local tg = CC.SignUps.ParseTargets(CC.Trim(t))
        if tg then pick.targets = ("%d/%d/%d"):format(tg.tank, tg.healer, tg.dps) end
    end)
    p4:Row("Role targets", "Tanks/healers/DPS a full raid needs", p4.targets)
    p4.inv = W.Switch(p4, function(v) pick.inv = v end)
    p4:Row("Invite on whisper", "Guild members whisper \"inv\" to get invited", p4.inv)
    p4.wc = W.Switch(p4, function(v) pick.wc = v end)
    p4:Row("Whisper commands", "Raiders without the addon can whisper you to bid, reserve and sign up", p4.wc)

    -- 5: done
    local p5 = newPage("You're set", "")
    p5.sum = W.Text(p5, 12, "text"); p5.sum:SetPoint("TOPLEFT", 0, -56); p5.sum:SetPoint("RIGHT")
    p5.sum:SetWordWrap(true); p5.sum:SetJustifyH("LEFT"); p5.sum:SetSpacing(4)
    p5.test = W.Button(p5, "Try a test session", 160, 36, "ghost")
    p5.test:SetPoint("BOTTOMLEFT", 0, 0)
    p5.test:SetScript("OnClick", function() frame:Hide(); CC:StartTest() end)

    f.back = W.Button(f, "Back", 90, 38, "ghost"); f.back:SetPoint("BOTTOMLEFT", 26, 18)
    f.back:SetScript("OnClick", function() step = math.max(1, step - 1); f.paint() end)
    f.next = W.Button(f, "Next", 120, 38, "primary"); f.next:SetPoint("BOTTOMRIGHT", -26, 18)
    f.next:SetScript("OnClick", function()
        if step == 4 then CC.Wizard.Apply() end
        if step == 5 then f:Hide(); CC.Open("session"); return end
        step = step + 1
        f.paint()
    end)

    function f.paint()
        for k, p in ipairs(f.pages) do p:SetShown(k == step) end
        for k, t in ipairs(f.dots) do t:SetTextColor(W.Color(k == step and "lagoonText" or (k < step and "sub" or "mute"))) end
        f.sub:SetText(("Step %d of %d · about a minute, and you can change all of it later"):format(step, #STEPS))
        f.back:SetShown(step > 1 and step < 5)
        f.next:SetLabel(step == 4 and "Finish" or (step == 5 and "Open Coconomics" or "Next"))
        f.next:SetUsable(step ~= 1 or pick.sys ~= nil)
        for _, b in ipairs(p1.opts) do
            local on = b.key == pick.sys
            b.box:SetBorder(on and "lagoon" or "line")
            b.t:SetTextColor(W.Color(on and "lagoonText" or "text"))
        end
        p2.rank:SetValue(pick.rank)
        local gmEdit = CC.GuildSystem.AmGM() or not CC.GuildSystem.InGuild()
        p2.rank:SetShown(gmEdit)
        p2.d:SetText(gmEdit and "This guild rank and every rank above it change settings, start sessions and award. Add anyone else by name later in Settings › Officers."
            or ("Your guild master decides this: %s and up%s. They can change it in Settings › Officers."):format(CC.RankName(pick.rank), #CC.GuildSystem.Admins() > 0 and (", plus " .. table.concat(CC.GuildSystem.Admins(), ", ")) or ""))
        local myRank = CC.GuildRank(CC.Me())
        p2.mine:SetText(myRank and ("You are %s (rank %d)."):format(CC.RankName(myRank), myRank) or "")
        local pts = usesPoints()
        for _, x in ipairs({ p3.boss, p3.ontime, p3.decay, p3.day }) do x:SetShown(pts) end
        for _, c in ipairs({ p3:GetRegions() }) do if c ~= p3.h and c ~= p3.d and c ~= p3.none then c:SetShown(pts) end end
        p3.hybrid:SetShown(pts and pick.sys == "hybrid")
        p3.hyRow:SetShown(pts and pick.sys == "hybrid"); p3.hyRow.help:SetShown(pts and pick.sys == "hybrid")
        p3.none:SetShown(not pts)
        p3.d:SetText(pts and (cur() == "dkp" and "DKP: raiders earn points for showing up and spend them on loot." or "EP/GP: effort points for showing up, gear points for loot; priority is EP ÷ GP.") or "")
        p3.hybrid:Select(pick.hybrid or "dkp")
        p3.boss:SetValue(pick.boss); p3.ontime:SetValue(pick.ontime); p3.decay:SetValue(pick.decay); p3.day:SetValue(pick.day)
        p4.start:SetValue(pick.start); p4.targets:SetValue(pick.targets); p4.inv:SetValue(pick.inv); p4.wc:SetValue(pick.wc)
        if step == 5 then
            local s = CC.SYSTEMS[pick.sys]
            local lines = { "Loot system: |cff5fd3c2" .. (s and s[1] or "?") .. "|r", "Officers: " .. CC.RankName(pick.rank) .. " and up" }
            if pts then
                local u = cur() == "dkp" and "DKP" or "EP"
                lines[#lines + 1] = ("Boss kills: %d %s · on time: %d %s"):format(pick.boss, u, pick.ontime, u)
                lines[#lines + 1] = pick.decay > 0 and ("Decay: %d%% every %s"):format(pick.decay, CC.Weekly.DAYS[pick.day]) or "Decay: off"
            end
            lines[#lines + 1] = "Raids start at " .. pick.start .. " · targets " .. pick.targets
            lines[#lines + 1] = ""
            lines[#lines + 1] = W.Hex("dim") .. "Next: try a test session to see the loot window, and check the Roster for everyone's professions and attunements.|r"
            p5.sum:SetText(table.concat(lines, "\n"))
        end
    end
end

CC.Wizard = {}
local function load()
    local P, RS, R = L.Settings(), CC.RaidNight.Settings(), CC.Points.Rules()
    CC.Weekly.Settings()
    local d = CC.DB()
    pick = {
        sys = CC.GuildSystem.Data().sys or (d.system ~= "council" and d.system) or nil,
        rank = CC.GuildSystem.OfficerRank() or P.officerRank or 1,
        hybrid = R.hybridPoints or "dkp",
        decay = P.autoDecay and (P.dkpDecay or 10) or 0, day = P.resetDay or 3,
        start = RS.startTime or "19:30", targets = RS.roleTargets or "2/8/30",
        inv = d.autoInvite ~= false, wc = d.whisperCommands ~= false,
    }
    local epgp = cur() == "epgp"
    pick.boss = epgp and RS.bossEP or RS.bossDKP
    pick.ontime = epgp and RS.onTimeEP or RS.onTimeDKP
end

function CC.Wizard.Apply()
    local P, RS, R = L.Settings(), CC.RaidNight.Settings(), CC.Points.Rules()
    local d = CC.DB()
    if CC.GuildSystem.AmGM() then CC.GuildSystem.SetOfficers(pick.rank, CC.GuildSystem.Admins())
    elseif not CC.GuildSystem.InGuild() then P.officerRank = pick.rank end
    L.Changed()
    if usesPoints() then
        if pick.sys == "hybrid" then R.hybridPoints = pick.hybrid or "dkp" end
        if cur() == "epgp" then RS.bossEP, RS.onTimeEP = pick.boss, pick.ontime; if pick.decay > 0 then P.epgpDecay = pick.decay end
        else RS.bossDKP, RS.onTimeDKP = pick.boss, pick.ontime; if pick.decay > 0 then P.dkpDecay = pick.decay end end
        RS.autoBoss, RS.autoOnTime = pick.boss > 0, pick.ontime > 0
        P.autoDecay, P.resetDay = pick.decay > 0, pick.day
    end
    RS.startTime, RS.roleTargets = pick.start, pick.targets
    d.autoInvite, d.whisperCommands = pick.inv, pick.wc
    if CC.GuildSystem.InGuild() then CC.GuildSystem.Set(pick.sys) else d.system = pick.sys; CC:Fire("SYSTEM", pick.sys) end
    d.setupDone = true
    CC.Refresh()
end

function CC.OpenWizard()
    if not frame then build() end
    load()
    step = 1
    -- whatever the guild uses already can still be changed, but only by officers
    if CC.GuildSystem.InGuild() and not L.CanEdit() then
        CC.Print("Only your guild's officers can set up Coconomics. Ask one to run |cff5fd3c2/coco setup|r.")
        return
    end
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
