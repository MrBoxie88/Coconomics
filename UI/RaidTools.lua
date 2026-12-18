local _, CC = ...
local W = CC.W
local L = CC.Ledger
local RN = CC.RaidNight

-- Raid tools on the Live session page: Raid check, Assignments, Bench and On-time bonus for
-- leaders, and what's reserved tonight, boss by boss. The bench has its own small window.

------------------------------------------------------------------------
-- the bench window
------------------------------------------------------------------------
local bw
local function fillBench()
    if not (bw and bw:IsShown()) then return end
    local here = {}
    for _, n in ipairs(L.RaidNames()) do here[n] = true end
    local rows = {}
    for _, n in ipairs(RN.Bench()) do rows[#rows + 1] = { name = n, online = CC.GuildOnline(n), inRaid = here[n] } end
    bw.list:SetData(rows)
    bw.cap:SetText("BENCH · " .. #rows)
    bw.empty:SetText(#rows == 0 and "Nobody on the bench." or "")
    local s, cur = RN.Settings(), RN.Currency()
    bw.help:SetText(cur and (("Online bench gets %d%% of boss and on-time points. Raiders whisper \"%s\" to an officer to join."):format(s.benchPct, s.benchWord))
        or (("Raiders whisper \"%s\" to an officer to join."):format(s.benchWord)))
    local can = L.CanEdit()
    bw.add:SetShown(can); bw.addBtn:SetShown(can); bw.clear:SetShown(can and #rows > 0)
end

function CC.OpenBench()
    if not bw then
        local f = W.Window("ZugnomicsBench", 360, 440)
        bw = f
        f:SetFrameStrata("DIALOG")
        f:DragBy(f)
        local t = W.Text(f, 19, "text", "head"); t:SetPoint("TOPLEFT", 22, -20); t:SetText("Bench")
        local x = W.CloseButton(f); x:SetPoint("TOPRIGHT", -12, -12); x:SetScript("OnClick", function() f:Hide() end)
        f.help = W.Text(f, 11, "dim"); f.help:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6); f.help:SetPoint("RIGHT", -22, 0)
        f.help:SetWordWrap(true); f.help:SetJustifyH("LEFT")
        f.add = W.Input(f, 180, "Name", nil); f.add:SetPoint("TOPLEFT", 22, -92)
        f.addBtn = W.Button(f, "Bench", 80, 34, "primary"); f.addBtn:SetPoint("LEFT", f.add, "RIGHT", 6, 0)
        local function doAdd()
            local n = CC.Trim(f.add:GetValue())
            if n ~= "" then RN.BenchAdd(n); f.add.edit:SetText("") end
        end
        f.addBtn:SetScript("OnClick", doAdd)
        f.add.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); doAdd() end)
        f.cap = W.Text(f, 10, "dim", "bold"); f.cap:SetPoint("TOPLEFT", 24, -142)
        f.list = W.List(f, 30, function(row)
            row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
            row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(7, 7); row.dot:SetPoint("LEFT", 8, 0)
            row.name = W.Text(row, 12, "text", "bold"); row.name:SetPoint("LEFT", row.dot, "RIGHT", 8, 0); row.name:SetPoint("RIGHT", -90, 0); row.name:SetWordWrap(false)
            row.state = W.Text(row, 10, "mute", "body", "RIGHT"); row.state:SetPoint("RIGHT", -32, 0)
            row.x = W.CloseButton(row); row.x:SetSize(22, 22); row.x:SetPoint("RIGHT", -4, 0)
        end, function(row, d)
            row.name:SetText(CC.Colored(d.name, CC.ClassOf(d.name)))
            row.dot:SetVertexColor(W.Color(d.inRaid and "lagoon" or (d.online and "mint" or "border")))
            row.state:SetText(d.inRaid and "in raid" or (d.online and "online" or "offline"))
            row.x:SetShown(L.CanEdit())
            row.x:SetScript("OnClick", function() RN.BenchRemove(d.name) end)
        end)
        f.list:SetPoint("TOPLEFT", 16, -160); f.list:SetPoint("BOTTOMRIGHT", -16, 60)
        f.empty = W.Text(f, 12, "mute", "body", "CENTER"); f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
        f.clear = W.Button(f, "Clear bench", 110, 32, "quiet"); f.clear:SetPoint("BOTTOMLEFT", 20, 18)
        f.clear:SetScript("OnClick", function() W.Confirm("Clear the bench", "Take everyone off the bench?", "Clear", function() RN.BenchClear() end) end)
    end
    bw:Show()
    fillBench()
end
CC:On("BENCH", fillBench)
CC:On("ROSTER", fillBench)

------------------------------------------------------------------------
-- the strip on the Live session page
------------------------------------------------------------------------
local selBoss

-- names reserving an item tonight: the open soft reserve list, and tonight's sign-ups
local function reservers(i, e)
    local seen, out = {}, {}
    local function add(n)
        if not seen[n] then
            seen[n] = true
            local bonus = CC.SRPlus and CC.SRPlus.Bonus(n, i) or 0
            out[#out + 1] = CC.Colored(n, CC.ClassOf(n)) .. (bonus > 0 and (W.Hex("mint") .. " +" .. bonus .. "|r") or "")
        end
    end
    for _, n in ipairs(CC.Reserve.For(i)) do add(n) end
    if e then for n, ids in pairs(CC.SignUps.Reserves(e)) do for _, ri in ipairs(ids) do if ri == i then add(n) end end end end
    return out
end

function CC.RaidTools(page, top)
    local T = CreateFrame("Frame", nil, page)
    T:SetPoint("TOPLEFT", 0, -top); T:SetPoint("RIGHT", 0, 0); T:SetHeight(1)

    -- row 1: the tools
    local tools = CreateFrame("Frame", nil, T)
    tools:SetHeight(48)
    W.Box(tools, "shell", "line", 10)
    local cap = W.Text(tools, 10, "dim", "bold"); cap:SetPoint("LEFT", 16, 0); cap:SetText("RAID TOOLS")
    local function btn(label, w, fn, tipT, tipB)
        local b = W.Button(tools, label, w, 32, "ghost")
        b:SetScript("OnClick", fn)
        if tipT then W.Tip(b, tipT, tipB) end
        return b
    end
    T.check = btn("Raid check", 110, function() CC.OpenCheck("buffs") end, "Raid check", "Flasks, elixirs and food, gear, and who has Zugnomics.")
    T.check:SetPoint("LEFT", cap, "RIGHT", 14, 0)
    T.assign = btn("Assignments", 116, function() CC.OpenAssign(selBoss) end, "Boss assignments", "Tank and healer jobs per boss, posted to the raid.")
    T.assign:SetPoint("LEFT", T.check, "RIGHT", 6, 0)
    T.bench = btn("Bench", 100, function() CC.OpenBench() end)
    T.bench:SetPoint("LEFT", T.assign, "RIGHT", 6, 0)
    T.onTime = btn("On-time bonus", 140, function()
        W.Confirm("On-time bonus", "Give the on-time bonus to everyone in the raid now (and the bench share)?", "Give bonus", function() RN.OnTime(true) end)
    end)
    T.onTime:SetPoint("LEFT", T.bench, "RIGHT", 6, 0)
    T.note = W.Text(tools, 11, "dim", "body", "RIGHT"); T.note:SetPoint("RIGHT", -16, 0); T.note:SetPoint("LEFT", T.onTime, "RIGHT", 12, 0)
    T.note:SetWordWrap(false)
    T.tools = tools

    -- row 2: reserved tonight
    local res = CreateFrame("Frame", nil, T)
    W.Box(res, "shell", "line", 10)
    res.cap = W.Text(res, 10, "dim", "bold"); res.cap:SetPoint("TOPLEFT", 16, -14); res.cap:SetText("RESERVED TONIGHT")
    res.chips = {}
    res.lines = {}
    for k = 1, 6 do
        local l = CreateFrame("Button", nil, res)
        l:SetHeight(18)
        l.t = W.Text(l, 12, "epic", "bold"); l.t:SetPoint("LEFT"); l.t:SetWordWrap(false)
        l.n = W.Text(l, 11, "sub"); l.n:SetPoint("LEFT", l.t, "RIGHT", 8, 0); l.n:SetPoint("RIGHT"); l.n:SetWordWrap(false)
        W.LinkHover(l, function(self) return self.link end)
        l.getLink = function(self) return self.link end
        res.lines[k] = l
    end
    res.more = W.Text(res, 11, "mute")
    T.res = res

    local function chip(k)
        local c = res.chips[k]
        if c then return c end
        c = W.Button(res, "", 100, 26, "quiet")
        c.label:SetFont(W.Font("bold"), 11, ""); c.fontSize = 11
        c:SetScript("OnClick", function(self) selBoss = self.boss; T:Refresh() end)
        res.chips[k] = c
        return c
    end

    -- lays itself out; returns the height it takes (0 when there's nothing to show)
    function T:Refresh()
        local lead = CC.CanLead() or L.CanEdit()
        local y = 0
        tools:SetShown(lead)
        if lead then
            tools:ClearAllPoints(); tools:SetPoint("TOPLEFT", 16, -y - 10); tools:SetPoint("RIGHT", -16, 0)
            local t = RN.Tonight()
            local n = #RN.Bench()
            T.bench:SetLabel(n > 0 and ("Bench (" .. n .. ")") or "Bench")
            -- the on-time bonus pays points: only for DKP, EP/GP and Council + points
            local pts = CC.GuildSystem.UsesPoints()
            T.onTime:SetShown(pts)
            T.note:ClearAllPoints(); T.note:SetPoint("RIGHT", -16, 0); T.note:SetPoint("LEFT", pts and T.onTime or T.bench, "RIGHT", 12, 0)
            T.onTime:SetLabel(t.onTime and "Bonus paid" or "On-time bonus")
            T.onTime.textRGB = t.onTime and { W.Color("mint") } or nil
            if T.onTime.Paint then T.onTime:Paint() end
            local bits = {}
            if t.rc then bits[#bits + 1] = ("Ready check %s: %s"):format(CC.Clock(t.rc.t),
                (t.rc.flask + t.rc.food) == 0 and "everyone ready" or (t.rc.flask .. " no flask, " .. t.rc.food .. " no food")) end
            if t.onTime and pts then bits[#bits + 1] = "bonus paid " .. CC.Clock(t.onTime) end
            T.note:SetText(table.concat(bits, " · "))
            y = y + 58
        end

        -- tonight's reserves, for the boss picked (the next one to start with)
        local e, x = RN.TonightRaid()
        local bosses = x and x.bosses or {}
        local dead = {}
        for _, b in ipairs(RN.Tonight().bosses or {}) do dead[(b.name or ""):lower()] = true end
        local any, nextBoss = false, nil
        for _, b in ipairs(bosses) do
            if not dead[b.name:lower()] and not nextBoss then nextBoss = b end
            for _, i in ipairs(b.items) do if #reservers(i, e) > 0 then any = true; break end end
        end
        res:SetShown(any)
        if any then
            if not selBoss or not x.byBoss[selBoss] then selBoss = (nextBoss or bosses[1]).name end
            local cx = res.cap:GetStringWidth() + 30
            for k, b in ipairs(bosses) do
                local c = chip(k)
                c.boss = b.name
                local isDead = dead[b.name:lower()]
                c:SetLabel((isDead and (W.Hex("mute") .. b.name .. "|r") or b.name) .. (b == nextBoss and (W.Hex("sunset") .. " · next|r") or ""))
                local w = math.min(220, c.label:GetStringWidth() + 26)
                c:SetWidth(w)
                c:ClearAllPoints(); c:SetPoint("TOPLEFT", cx, -9)
                c:SetOn(b.name == selBoss)
                c:Show()
                cx = cx + w + 4
            end
            for k = #bosses + 1, #res.chips do res.chips[k]:Hide() end
            local rows = {}
            for _, i in ipairs(x.byBoss[selBoss].items) do
                local names = reservers(i, e)
                if #names > 0 then rows[#rows + 1] = { i = i, names = names } end
            end
            -- two columns of up to three lines
            local half = math.floor(((res:GetWidth() > 0 and res:GetWidth() or 1000) - 40) / 2)
            for k, l in ipairs(res.lines) do
                local r = rows[k]
                if r then
                    local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
                    l:ClearAllPoints(); l:SetPoint("TOPLEFT", 16 + col * (half + 8), -44 - row * 20); l:SetWidth(half)
                    l.link = CC.Plans.Link(r.i)
                    l.t:SetText(CC.Plans.Label(r.i))
                    l.n:SetText("· " .. table.concat(r.names, ", "))
                    l:Show()
                else
                    l:Hide()
                end
            end
            local shown = math.min(#rows, #res.lines)
            local lineRows = math.max(1, math.ceil(shown / 2))
            res.more:ClearAllPoints(); res.more:SetPoint("TOPLEFT", 16, -44 - lineRows * 20)
            res.more:SetText(#rows == 0 and "Nothing reserved on this boss." or (#rows > shown and ("+" .. (#rows - shown) .. " more on the Loot plan") or ""))
            if #rows == 0 then res.more:ClearAllPoints(); res.more:SetPoint("TOPLEFT", 16, -44) end
            local extra = (res.more:GetText() ~= "" and #rows > 0) and 18 or 0
            local h = 44 + lineRows * 20 + extra + 10
            res:ClearAllPoints(); res:SetPoint("TOPLEFT", 16, -y - 10); res:SetPoint("RIGHT", -16, 0); res:SetHeight(h)
            y = y + h + 10
        end
        local total = y > 0 and (y + 10) or 0
        T:SetHeight(math.max(1, total))
        T:SetShown(total > 0)
        return total
    end
    return T
end

------------------------------------------------------------------------
-- the night bar along the bottom of the Live session page: when a session ends it drops down into
-- the bar, one piece per session, so the bar fills up over the raid night (12 hours, then it's empty)
------------------------------------------------------------------------
local NIGHT = 12 * 3600

local function ended()
    local d = CC.DB()
    d.nightBar = d.nightBar or {}
    local since = time() - NIGHT
    for k = #d.nightBar, 1, -1 do if (d.nightBar[k].t or 0) < since then table.remove(d.nightBar, k) end end
    return d.nightBar
end

-- remember a session as it ends
local function keep(s)
    if not s or not s.items or #s.items == 0 then return nil end
    local list = ended()
    for _, x in ipairs(list) do if x.id == s.id then return nil end end
    local boss
    for _, it in ipairs(s.items) do if it.boss then boss = it.boss end end
    local items = {}
    for i, it in ipairs(s.items) do items[#items + 1] = { l = it.link, w = it.awarded, r = it.awardResp, k = s.id .. ":" .. i } end
    local x = { id = s.id, t = time(), b = (s.test and "Test loot") or boss or "Loot", test = s.test or nil, items = items }
    list[#list + 1] = x
    return x
end

local function how(e)
    for _, h in ipairs(CC.History()) do
        if h.k == e.k then
            local out = h.rl or h.r or ""
            if h.ro then out = out .. " · " .. h.ro .. (h.bo and (" +" .. h.bo) or "") end
            if h.p and h.p > 0 then out = out .. " · " .. h.p .. " " .. (h.cu == "gp" and "GP" or "DKP") end
            return out
        end
    end
    return e.r == "DE" and "" or (e.r or "")
end

local bar
function CC.NightBar(page)
    local B = CreateFrame("Frame", nil, page)
    bar = B
    B:SetPoint("BOTTOMLEFT", 0, 0); B:SetPoint("BOTTOMRIGHT", 0, 0); B:SetHeight(92)
    W.Fill(B, "deep", 0.8)
    local top = W.Line(B, "line"); top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
    B.cap = W.Text(B, 10, "dim", "bold"); B.cap:SetPoint("TOPLEFT", 18, -10); B.cap:SetPoint("RIGHT", -140, 0); B.cap:SetWordWrap(false)
    B.report = W.Button(B, "Night report", 110, 26, "quiet"); B.report:SetPoint("TOPRIGHT", -14, -6)
    B.earlier = W.Text(B, 11, "mute", "body", "CENTER"); B.earlier:SetWidth(70)
    B.report:SetScript("OnClick", function() CC.ShowReportCard(12) end)
    B.chips = {}
    local function chip(k)
        local c = B.chips[k]
        if c then return c end
        c = CreateFrame("Button", nil, B)
        c:SetHeight(46)
        c.box = W.Box(c, "lagoonDeep", "lagoon", 8)
        c.n = W.Text(c, 12, "lagoonText", "bold"); c.n:SetPoint("TOPLEFT", 10, -7); c.n:SetPoint("RIGHT", -44, 0); c.n:SetWordWrap(false)
        c.tm = W.Text(c, 10, "dim", "mono", "RIGHT"); c.tm:SetPoint("TOPRIGHT", -8, -8)
        c.icons = {}
        for k2 = 1, 8 do
            local ic = c:CreateTexture(nil, "ARTWORK"); ic:SetSize(16, 16)
            ic:SetPoint("BOTTOMLEFT", 10 + (k2 - 1) * 19, 7)
            c.icons[k2] = ic
        end
        c.more = W.Text(c, 10, "dim"); c.more:SetPoint("BOTTOMLEFT", 10 + 8 * 19, 9)
        W.Tip(c, function(self) return self.x and self.x.b end, function(self)
            local x = self.x
            if not x then return nil end
            local out = { "Ended " .. CC.Clock(x.t) }
            for _, e in ipairs(x.items) do
                local who = e.w == CC.DISENCHANT and "disenchanted" or (e.w or "not awarded")
                local h = e.w and how(e) or ""
                out[#out + 1] = (CC.ItemName(e.l) or "?") .. " to " .. who .. (h ~= "" and ("  (" .. h .. ")") or "")
            end
            return table.concat(out, "\n")
        end)
        c:SetScript("OnClick", function() CC.ShowReportCard(12) end)
        B.chips[k] = c
        return c
    end
    B.chip = chip

    -- lays itself out; returns its height (0 when nothing has ended tonight)
    function B:Refresh()
        local list = ended()
        if #list == 0 then B:Hide(); return 0 end
        local items = 0
        for _, x in ipairs(list) do items = items + #x.items end
        local e, xr = RN.TonightRaid()
        local name = (e and e.title) or (xr and xr.name)
        B.cap:SetText(("TONIGHT%s · %d SESSION%s · %d ITEM%s"):format(name and (" · " .. name:upper()) or "", #list, #list == 1 and "" or "S", items, items == 1 and "" or "S"))
        -- the last five sessions; earlier ones are counted, and all of them are in the night report
        local SHOW = 5
        local first = math.max(1, #list - SHOW + 1)
        local n = #list - first + 1
        local left = 18
        if first > 1 then
            B.earlier:SetText("+" .. (first - 1) .. " earlier")
            B.earlier:ClearAllPoints(); B.earlier:SetPoint("BOTTOMLEFT", left, 24); B.earlier:Show()
            left = left + 76
        else
            B.earlier:Hide()
        end
        local w = (B:GetWidth() > 0 and B:GetWidth() or 1066) - left - 18
        local gap = 6
        local cw = math.min(210, (w - gap * (SHOW - 1)) / SHOW)
        for k = 1, n do
            local x = list[first + k - 1]
            local c = chip(k)
            c.x = x
            c:ClearAllPoints(); c:SetPoint("BOTTOMLEFT", left + (k - 1) * (cw + gap), 8); c:SetWidth(cw)
            c.n:SetText(x.b)
            c.tm:SetText(CC.Clock(x.t))
            local fit = math.max(1, math.floor((cw - 20) / 19) - 1)
            for k2, ic in ipairs(c.icons) do
                local it = x.items[k2]
                if it and k2 <= fit then
                    local tex = it.l and CC.ItemIcon(it.l)
                    ic:SetTexture(tex or 134400); ic:SetDesaturated(not it.w); ic:Show()
                else
                    ic:Hide()
                end
            end
            local shown = math.min(#x.items, fit, #c.icons)
            c.more:ClearAllPoints(); c.more:SetPoint("BOTTOMLEFT", 10 + shown * 19, 9)
            c.more:SetText(#x.items > shown and ("+" .. (#x.items - shown)) or "")
            c:Show()
        end
        for k = n + 1, #B.chips do B.chips[k]:Hide() end
        B:Show()
        return 92
    end
    return B
end

-- the session drops down into the bar
local function fly(from, fx, fy, to)
    if not (from and to and from.CreateAnimationGroup) then return end
    local tx, ty = to:GetCenter()
    if not (fx and tx) then return end
    local g = CreateFrame("Frame", nil, UIParent)
    g:SetFrameStrata("TOOLTIP")
    g:SetSize(to:GetWidth(), to:GetHeight())
    local sc = from:GetEffectiveScale() / UIParent:GetEffectiveScale()
    g:SetPoint("CENTER", UIParent, "BOTTOMLEFT", fx * sc, fy * sc)
    W.Box(g, "lagoonDeep", "lagoon", 8)
    local t = W.Text(g, 12, "lagoonText", "bold", "CENTER"); t:SetPoint("CENTER"); t:SetText(to.n and to.n:GetText() or "")
    local ag = g:CreateAnimationGroup()
    local mv = ag:CreateAnimation("Translation")
    mv:SetOffset((tx - fx) * sc, (ty - fy) * sc)
    mv:SetDuration(0.45); mv:SetSmoothing("IN")
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1); fade:SetToAlpha(0.3); fade:SetDuration(0.45)
    to:SetAlpha(0)
    ag:SetScript("OnFinished", function() g:Hide(); to:SetAlpha(1) end)
    ag:Play()
end

CC:On("ENDED", function()
    local x = keep(CC.session)
    if not (x and bar and bar:IsVisible()) then return end
    local page = bar:GetParent()
    if not page then return end
    local from = page.mid or page
    -- where the session was, before the page clears it away
    local fx, fy
    if from:IsVisible() then fx, fy = from:GetCenter() end
    if page.refresh then page.refresh() end
    local c = bar.chips[math.min(#ended(), 5)]
    if c and c:IsShown() and fx then pcall(fly, from, fx, fy, c) end
end)
