local _, CC = ...
local W = CC.W
local L = CC.Ledger
local SU = CC.SignUps

-- Sign-ups: raid nights posted by officers, and who is coming.
local selId
local refresh

local function build(page)
    local head = CC.PageHeader(page, "Sign-ups", "Raid nights and who is coming")
    local post = head:AddRight(W.Button(page, "Post a raid night", 150, 36, "primary", "plus"))
    post:SetScript("OnClick", function()
        W.Prompt("Post a raid night", "Name and time, like \"BWL @ Fri 19:30\" or \"MC @ 2026-12-12 20:00\". Add role targets as \"BWL (2/6/17) @ Fri 19:30\" (tanks/healers/DPS). Everyone in the guild with Coconomics sees it.",
            "Raid @ " .. date("%a", time() + 86400) .. " " .. (CC.RaidNight.Settings().startTime or "19:30"), "Post", function(v)
                local title, when = v:match("^(.-)%s*@%s*(.+)$")
                if not title then title, when = v, "" end
                local e = SU.Post(title, when)
                if e then selId = e.id; refresh() end
            end)
    end)

    -- left: nights
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 0, -68); left:SetPoint("BOTTOMLEFT", 0, 0)
    left:SetWidth(250)
    W.Fill(left, "deep", 0.6)
    local le = W.Line(left, "line", true); le:SetPoint("TOPRIGHT"); le:SetPoint("BOTTOMRIGHT")
    local nights = W.List(left, 64, function(row)
        row.box = W.Box(row, "raise", "border", 9); row.box:Hide()
        row.day = W.Text(row, 10, "lagoonText", "bold"); row.day:SetPoint("TOPLEFT", 12, -10)
        row.t = W.Text(row, 14, "text", "bold"); row.t:SetPoint("TOPLEFT", row.day, "BOTTOMLEFT", 0, -4); row.t:SetPoint("RIGHT", -10, 0)
        row.n = W.Text(row, 10, "dim"); row.n:SetPoint("TOPLEFT", row.t, "BOTTOMLEFT", 0, -4); row.n:SetPoint("RIGHT", -10, 0)
        row.me = W.Pill(row, 9); row.me:SetPoint("TOPRIGHT", -10, -8)
        row:SetScript("OnClick", function(self) selId = self.data.id; refresh() end)
        row:SetScript("OnEnter", function(self) if self.data.id ~= selId then self.box:Show(); self.box:SetBorder(0, 0, 0, 0) end end)
        row:SetScript("OnLeave", function(self) if self.data.id ~= selId then self.box:Hide() end end)
    end, function(row, e)
        if e.id == selId then row.box:Show(); row.box:SetBorder("border", 1) else row.box:Hide() end
        row.day:SetText((e.past and "PAST · " or "") .. date("%a %d %b · %H:%M", e.t):upper())
        row.day:SetTextColor(W.Color(e.past and "mute" or "lagoonText"))
        row.t:SetText(e.title)
        local c = SU.Counts(e)
        row.n:SetText(("%d coming · %d late · %d tentative"):format(c.coming, c.late, c.tentative))
        local mine = SU.Mine(e)
        if mine then local s = SU.VALID[mine.s]; row.me:Set(s.label:upper(), W.Color(s.color)) else row.me:Set("ANSWER", W.Color("sunset")) end
    end, 4)
    nights:SetPoint("TOPLEFT", 12, -14); nights:SetPoint("BOTTOMRIGHT", -8, 14)
    local nightsEmpty = W.Text(left, 11, "mute", "body", "CENTER")
    nightsEmpty:SetPoint("TOPLEFT", 16, -40); nightsEmpty:SetPoint("RIGHT", -16, 0); nightsEmpty:SetWordWrap(true)

    -- right: the selected night
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", left, "TOPRIGHT"); body:SetPoint("BOTTOMRIGHT")
    local bt = W.Text(body, 22, "text", "head"); bt:SetPoint("TOPLEFT", 24, -20); bt:SetPoint("RIGHT", -480, 0)
    local bs = W.Text(body, 12, "dim"); bs:SetPoint("TOPLEFT", bt, "BOTTOMLEFT", 0, -6); bs:SetPoint("RIGHT", -480, 0)
    local del = W.Button(body, "Delete", 80, 32, "danger"); del:SetPoint("TOPRIGHT", -22, -22)
    del:SetScript("OnClick", function() if selId then W.Confirm("Delete raid night", "Remove this raid night for everyone?", "Delete", function() SU.Delete(selId) end) end end)
    local toBench = W.Button(body, "Fill the bench", 120, 32, "ghost"); toBench:SetPoint("RIGHT", del, "LEFT", -8, 0)
    W.Tip(toBench, "Fill the bench", "Everyone who answered Bench goes on tonight's bench list.")
    toBench:SetScript("OnClick", function() if selId then local n = SU.ToBench(selId); CC.Print(("%d on the bench."):format(n)) end end)
    local toGroups = W.Button(body, "Make groups", 120, 32, "ghost"); toGroups:SetPoint("RIGHT", toBench, "LEFT", -8, 0)
    W.Tip(toGroups, "Make groups", "A new group setup from everyone coming or late, five to a group.")
    toGroups:SetScript("OnClick", function() if selId and SU.ToGroups(selId) then CC.Open("groups") end end)
    local inv = W.Button(body, "Invite sign-ups", 130, 32, "primary"); inv:SetPoint("RIGHT", toGroups, "LEFT", -8, 0)
    W.Tip(inv, "Invite sign-ups", "Invites everyone coming or late who's online and not in the group yet. Shift-click to add the bench.")
    inv:SetScript("OnClick", function() if selId then CC.Invite.SignUps(selId, IsShiftKeyDown and IsShiftKeyDown()) end end)

    -- the roles the night needs, and mine
    local comp = CreateFrame("Frame", nil, body)
    comp:SetPoint("TOPLEFT", 22, -158); comp:SetPoint("TOPRIGHT", -22, -158); comp:SetHeight(46)
    W.Box(comp, "deep", "line", 10)
    comp.parts = {}
    for k, r in ipairs(SU.ROLES) do
        local t = W.Text(comp, 13, "text", "bold")
        if k == 1 then t:SetPoint("LEFT", 16, 0) else t:SetPoint("LEFT", comp.parts[k - 1], "RIGHT", 24, 0) end
        comp.parts[k] = t
    end
    local disc = W.Button(comp, "Copy for Discord", 140, 32, "quiet")
    disc:SetPoint("RIGHT", -8, 0)
    disc:SetScript("OnClick", function() if selId then CC.Discord.ShowSignUps(selId) end end)
    local roleSeg = W.Segmented(comp, { { "tank", "Tank" }, { "healer", "Healer" }, { "dps", "DPS" } }, function(k) SU.SetMyRole(k) end, 32)
    roleSeg:SetPoint("RIGHT", disc, "LEFT", -12, 0)
    local roleCap = W.Text(comp, 11, "dim"); roleCap:SetPoint("RIGHT", roleSeg, "LEFT", -8, 0); roleCap:SetText("I come as")

    -- my answer
    local mineBox = CreateFrame("Frame", nil, body)
    mineBox:SetPoint("TOPLEFT", 22, -84); mineBox:SetPoint("TOPRIGHT", -22, -84); mineBox:SetHeight(64)
    W.Box(mineBox, "shell", "line", 10)
    local mcap = W.Text(mineBox, 10, "dim", "bold"); mcap:SetPoint("TOPLEFT", 16, -12); mcap:SetText("YOUR ANSWER")
    local mnote = W.Text(mineBox, 11, "mute"); mnote:SetPoint("TOPLEFT", mcap, "BOTTOMLEFT", 0, -6)
    local myBtns = {}
    local prev
    for k = #SU.STATUS, 1, -1 do
        local s = SU.STATUS[k]
        local b = W.Button(mineBox, s.label, 96, 36, "ghost")
        if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("RIGHT", -14, 0) end
        prev = b
        b.key = s.key
        b:SetScript("OnClick", function(self) if selId then SU.Answer(selId, self.key) end end)
        myBtns[k] = b
    end

    -- counts
    local counts = {}
    for k, s in ipairs(SU.STATUS) do
        local f = CreateFrame("Frame", nil, body)
        f:SetHeight(62)
        W.Box(f, "shell", "line", 10)
        f.k = W.Text(f, 10, "dim", "bold"); f.k:SetPoint("TOPLEFT", 14, -12); f.k:SetText(s.label:upper())
        f.v = W.Text(f, 20, s.color, "head"); f.v:SetPoint("TOPLEFT", f.k, "BOTTOMLEFT", 0, -5)
        counts[k] = f
    end
    -- roster columns
    local colsF = {}
    for k, s in ipairs(SU.STATUS) do
        local l = W.List(body, 26, function(row)
            row.t = W.Text(row, 12, "text", "bold"); row.t:SetPoint("LEFT", 4, 0); row.t:SetPoint("RIGHT", -4, 0)
            W.Tip(row, function(self) return self.data and self.data.note and self.data.name or nil end, function(self) return self.data and self.data.note end)
        end, function(row, d)
            row.t:SetText(CC.Colored(d.name, d.class) .. W.Hex("mute") .. "  " .. (d.role == "tank" and "tank" or (d.role == "healer" and "heal" or "")) .. "|r" .. (d.note and (W.Hex("mute") .. " *|r") or ""))
        end)
        colsF[k] = l
    end
    local empty = W.Text(body, 13, "mute", "body", "CENTER")
    empty:SetPoint("CENTER", 0, 40)

    local function layout()
        local w = (body:GetWidth() or 900) - 44
        local cw = (w - 4 * 10) / 5
        for k, f in ipairs(counts) do f:ClearAllPoints(); f:SetPoint("TOPLEFT", 22 + (k - 1) * (cw + 10), -216); f:SetWidth(cw) end
        for k, l in ipairs(colsF) do l:ClearAllPoints(); l:SetPoint("TOPLEFT", 26 + (k - 1) * (cw + 10), -292); l:SetWidth(cw - 8); l:SetPoint("BOTTOM", 0, 16) end
    end
    body:SetScript("OnSizeChanged", layout)

    refresh = function()
        if not page:IsVisible() then return end
        layout()
        local list = SU.List()
        if not (selId and SU.Get(selId) and not SU.Get(selId).del) then selId = list[1] and list[1].id or nil end
        nights:SetData(list)
        nightsEmpty:SetText(#list == 0 and (L.CanEdit() and "No raid nights yet. Post one and the guild can answer." or "No raid nights posted yet.") or "")
        local can = L.CanEdit()
        post:SetUsable(can)
        local e = selId and SU.Get(selId)
        local show = e ~= nil
        bt:SetShown(show); bs:SetShown(show); mineBox:SetShown(show)
        for _, f in ipairs(counts) do f:SetShown(show) end
        for _, l in ipairs(colsF) do l:SetShown(show) end
        del:SetShown(show and can); toBench:SetShown(show and can); toGroups:SetShown(show and can)
        inv:SetShown(show and (can or CC.CanLead())); comp:SetShown(show)
        empty:SetText(show and "" or "Nothing selected.")
        if not e then return end
        bt:SetText(e.title)
        local c = SU.Counts(e)
        local inH = (e.t - time()) / 3600
        local when = e.t > time() and (inH < 24 and ("in " .. math.max(1, math.floor(inH)) .. " h") or ("in " .. math.floor(inH / 24 + 0.5) .. " days")) or "started"
        bs:SetText(("%s · %s · posted by %s · %d answer%s"):format(date("%A %d %B, %H:%M", e.t), when, e.o or "?", c.total, c.total == 1 and "" or "s"))
        local mine = SU.Mine(e)
        mnote:SetText(mine and ("Answered " .. CC.Ago(mine.t)) or "Let the officers know")
        for _, b in ipairs(myBtns) do b:SetOn(mine and mine.s == b.key) end
        -- roles against the night's targets
        local rc, tg = SU.RoleCounts(e), SU.Targets(e)
        for k, r in ipairs(SU.ROLES) do
            local have, want = rc[r.key], tg[r.key] or 0
            local col = want == 0 and "sub" or (have >= want and "mint" or (have >= want * 0.75 and "sunset" or "coral"))
            comp.parts[k]:SetText(W.Hex("dim") .. r.plural .. "|r  " .. W.Hex(col) .. have .. (want > 0 and (" / " .. want) or "") .. "|r")
        end
        roleSeg:Select(SU.MyRole())
        for k, s in ipairs(SU.STATUS) do
            counts[k].v:SetText(c[s.key])
            colsF[k]:SetData(SU.Names(e, s.key))
        end
    end
    return refresh
end

CC.RegisterPage("signups", "Sign-ups", "signups", build)
CC:On("SIGNUPS", function() CC.Refresh("signups") end)
