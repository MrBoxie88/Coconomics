local _, CC = ...
local W = CC.W

-- The raider's popup: every item from the boss, answered in one go.
local frame
local ROW_H, MAX_ROWS = 172, 3
local refresh

local function fmtTime(sec)
    sec = math.max(0, math.floor(sec))
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

local function answerButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(34)
    b.box = W.Box(b, "shell", "border", 8)
    b.t = W.Text(b, 11, "dim", "bold", "CENTER")
    b.t:SetPoint("CENTER")
    function b:Paint(on, r, g, bl)
        self.on = on
        if on then
            self.box:SetFill(r * 0.18, g * 0.18, bl * 0.18, 1)
            self.box:SetBorder(r, g, bl, 1)
            self.t:SetTextColor(r, g, bl)
        else
            self.box:SetFill(self:IsMouseOver() and "raise" or "shell", 1)
            self.box:SetBorder("border", 1)
            self.t:SetTextColor(W.Color(self:IsMouseOver() and "text" or "dim"))
        end
    end
    b:SetScript("OnEnter", function(self)
        if not self.on then self.box:SetFill("raise", 1); self.t:SetTextColor(W.Color("text")) end
        if self.tip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(self.tip); GameTooltip:Show() end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.on then self.box:SetFill("shell", 1); self.t:SetTextColor(W.Color("dim")) end
        GameTooltip:Hide()
    end)
    return b
end

local function build()
    local f = W.Window("ZugnomicsPopup", 452, 400)
    frame = f
    f:DragBy(f)

    local head = CreateFrame("Frame", nil, f)
    head:SetPoint("TOPLEFT", 1, -1); head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(72)
    W.Box(head, "header", nil, 11)
    local hl = W.Line(head, "line"); hl:SetPoint("BOTTOMLEFT"); hl:SetPoint("BOTTOMRIGHT")
    f:DragBy(head)
    local logo = W.Logo(head, 40)
    logo:SetPoint("LEFT", 14, 0)
    f.title = W.Text(head, 17, "text", "head")
    f.title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -2)
    f.title:SetPoint("RIGHT", -120, 0)
    f.sub = W.Text(head, 11, "dim")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
    f.sub:SetPoint("RIGHT", -130, 0)
    f.sub:SetWordWrap(false)
    f.close = W.CloseButton(head)
    f.close:SetPoint("RIGHT", -10, 0)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.timer = W.Text(head, 15, "sunset", "mono", "RIGHT")
    f.timer:SetPoint("RIGHT", f.close, "LEFT", -10, 12)
    f.barBack = head:CreateTexture(nil, "ARTWORK")
    f.barBack:SetTexture("Interface\\Buttons\\WHITE8x8"); f.barBack:SetVertexColor(W.Color("line"))
    f.barBack:SetSize(64, 4); f.barBack:SetPoint("TOPRIGHT", f.timer, "BOTTOMRIGHT", 0, -6)
    f.bar = head:CreateTexture(nil, "OVERLAY")
    f.bar:SetTexture("Interface\\Buttons\\WHITE8x8"); f.bar:SetVertexColor(W.Color("sunset"))
    f.bar:SetHeight(4); f.bar:SetPoint("TOPLEFT", f.barBack, "TOPLEFT")
    -- what you have to spend, under the timer
    f.wallet = W.Text(head, 12, "sunset", "bold", "RIGHT")
    f.wallet:SetPoint("TOPRIGHT", f.barBack, "BOTTOMRIGHT", 0, -6)

    f.list = W.List(f, ROW_H, function(row)
        row:EnableMouse(false)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT", 16, 0); row.line:SetPoint("BOTTOMRIGHT", -16, 0)
        row.icon = W.ItemIcon(row, 42)
        row.icon:SetPoint("TOPLEFT", 16, -14)
        row.name = W.Text(row, 14, "epic", "bold")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, -3); row.name:SetPoint("RIGHT", -16, 0)
        row.nameHit = CreateFrame("Button", nil, row)
        row.nameHit:SetPoint("TOPLEFT", row.name, "TOPLEFT"); row.nameHit:SetPoint("BOTTOMRIGHT", row.name, "BOTTOMRIGHT")
        W.LinkHover(row.nameHit, function() return row.icon.link end)
        row.gear = CreateFrame("Button", nil, row)
        row.gear:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -5); row.gear:SetPoint("RIGHT", -16, 0)
        row.gear:SetHeight(14)
        row.gear.t = W.Text(row.gear, 11, "dim"); row.gear.t:SetAllPoints()
        W.LinkHover(row.gear, function(self) return self.link end)
        row.tagGain = W.Pill(row)
        row.tagGain:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -8)
        row.tagBis = W.Pill(row)
        row.tagBis:SetPoint("LEFT", row.tagGain, "RIGHT", 6, 0)
        row.tagCost = W.Pill(row)
        row.tagSR = W.Pill(row)
        row.tagAuto = W.Pill(row)
        row.tagSet = W.Pill(row)
        row.btns = {}
        -- DKP: a bid box with quick amounts
        row.bid = W.Input(row, 96, "Bid", function(text)
            if not row.index or CC.Trim(text) == "" then return end
            local a = CC:MyAnswer(row.index)
            if a and a.r == "BID" and tonumber(text) == a.bid then return end
            local ok, why = CC:Bid(row.index, tonumber(text))
            row.err = not ok and (why or "Not a valid bid") or nil
            refresh()
        end)
        row.bid.edit:SetFont(W.Font("mono"), 14, "")
        row.bid.edit:SetTextColor(W.Color("sunset"))
        row.bid.edit:SetNumeric(true)
        row.bidBtns = {}
        for k, label in ipairs({ "Min", "+step", "Max", "Pass", "Auto" }) do
            local b = W.Button(row, label, 60, 34, "quiet")
            b.fontSize = 11
            row.bidBtns[k] = b
        end
        W.Tip(row.bidBtns[5], "Auto-bid", "Set the most you'll pay. Zugnomics raises your bid by one step whenever someone outbids you, up to that.")
        row.bidMsg = W.Text(row, 11, "dim")
        row.note = W.Input(row, 100, "Note to the council (optional) - Enter to send", function(text)
            if row.index then
                local a = CC:MyAnswer(row.index)
                if CC.Trim(text) ~= ((a and a.n) or "") then CC:Answer(row.index, nil, CC.Trim(text)) end
            end
        end)
        row.note:SetHeight(28)
        row.note:SetPoint("BOTTOMLEFT", 16, 12); row.note:SetPoint("BOTTOMRIGHT", -16, 12)
        row.note.edit:SetMaxLetters(120)
        row.done = W.Text(row, 13, "mint", "bold")
        row.done:SetPoint("BOTTOMLEFT", 16, 20)
    end, function(row, it, index)
        local s = CC.session
        row.index = index
        row.icon:SetItem(it.link)
        row.name:SetText(CC.ItemName(it.link))
        local _, _, ilvl, loc = CC.ItemInfo(it.link)
        local g = CC.MyGearFor(it.link)
        local have
        if g.e[1] then
            local _, _, hl = CC.ItemInfo(g.e[1])
            have = "You have " .. CC.ItemName(g.e[1]) .. (hl and (" (" .. hl .. ")") or "")
        elseif CC.SLOTS[loc or ""] then
            have = "Nothing in that slot"
        else
            have = CC.SlotName(loc)
        end
        row.gear.link = g.e[1]
        row.gear.t:SetText(have .. (ilvl and ilvl > 0 and ("  ·  item level " .. ilvl) or ""))
        if g.d then
            if g.d > 0 then row.tagGain:Set("+" .. g.d .. " ilvl", W.Color("mint")) else row.tagGain:Set(g.d .. " ilvl", W.Color("mute")) end
            row.tagGain:Show()
        else
            row.tagGain:Hide()
        end
        if g.b then row.tagBis:Set("On your BiS list", W.Color("crown")); row.tagBis:Show() else row.tagBis:Hide() end
        local sys = s and s.sys or "council"
        local P = CC.Points
        row.tagCost:Hide()
        if sys == "epgp" or (sys == "hybrid" and s.rules and s.rules.hc and s.rules.hp == "epgp") then
            local cost = it.gp or P.GPCost(it.link, s.rules and s.rules.scale)
            if cost then
                local ep, gp, pr = P.EPGP(CC.Me(), s)
                row.tagCost:Set(("%s GP · PR %.2f › %.2f"):format(CC.FmtPoints(cost), pr, ep / math.max(1, gp + cost)), W.Color("sunset"))
                row.tagCost:Show()
            end
        end
        -- soft reserves and auto-pass
        local reservers = it.sr or {}
        local iReserved = false
        for _, n in ipairs(reservers) do if n == CC.Me() then iReserved = true end end
        if #reservers > 0 then
            row.tagSR:Set(iReserved and (#reservers > 1 and ("Reserved by you + " .. (#reservers - 1)) or "Reserved by you") or ("Reserved: " .. table.concat(reservers, ", ")), W.Color(iReserved and "mint" or "sunset"))
            row.tagSR:Show()
        else
            row.tagSR:Hide()
        end
        local mine0 = CC:MyAnswer(index)
        if mine0 and mine0.auto then row.tagAuto:Set("Auto-passed · " .. mine0.auto, W.Color("coral")); row.tagAuto:Show() else row.tagAuto:Hide() end
        -- tier: a token's classes, or how far along the set I am
        local tok = CC.TokenClasses(it.link)
        local setID = CC.SetID(it.link)
        if tok then
            local _, n = CC.BestSet()
            row.tagSet:Set("Token · " .. tok .. (n > 0 and (" · you wear " .. n .. " set piece" .. (n == 1 and "" or "s")) or ""), W.Color("epic")); row.tagSet:Show()
        elseif setID then
            local n = CC.SetCount(setID)
            row.tagSet:Set(("Set piece %d for you"):format(n + 1), W.Color("epic")); row.tagSet:Show()
        else
            row.tagSet:Hide()
        end
        local prevTag
        for _, tg in ipairs({ row.tagGain, row.tagBis, row.tagCost, row.tagSR, row.tagSet, row.tagAuto }) do
            if tg:IsShown() then
                tg:ClearAllPoints()
                if prevTag then tg:SetPoint("LEFT", prevTag, "RIGHT", 6, 0) else tg:SetPoint("TOPLEFT", row.icon, "BOTTOMLEFT", 0, -8) end
                prevTag = tg
            end
        end

        -- answers: the session's buttons, then Pass, on one line
        local list = CC.ResponseList(s)
        local mine = CC:MyAnswer(index)
        local isSR = sys == "sr"
        if isSR and #reservers > 0 then
            -- reserved: reservers roll main spec, everyone else can only pass
            list = iReserved and { list[1] } or {}
        end
        local myCand = it.cands[CC.Me()]
        local myRoll = myCand and myCand.roll
        local n = #list + 1
        local width = (frame:GetWidth() - 32 - (n - 1) * 5) / n
        local y = prevTag and -88 or -66
        local isDKP = sys == "dkp"
        for k = 1, n do
            local b = row.btns[k]
            if not b then b = answerButton(row); row.btns[k] = b end
            local key, label, short, color
            if k <= #list then
                local r = list[k]
                key, label, short, color = r.key, r.label, r.short or r.label, r.color
            else
                key, label, short, color = "PASS", "Pass", "Pass", { 0.6, 0.55, 0.47 }
            end
            b:ClearAllPoints()
            b:SetWidth(width)
            b:SetPoint("TOPLEFT", row, "TOPLEFT", 16 + (k - 1) * (width + 5), y)
            b.t:SetText(short .. ((isSR and myRoll and mine and mine.r == key) and (" · " .. myRoll) or ""))
            b.tip = label
            b:Paint(mine and mine.r == key, color[1], color[2], color[3])
            if isSR and key ~= "PASS" then
                b:SetScript("OnClick", function() CC.Reserve.Roll(index, key) end)
            else
                b:SetScript("OnClick", function() CC:Answer(index, key) end)
            end
            b:SetShown(not it.awarded and not isDKP)
            b:SetEnabled(not (s and s.closed) and not (isSR and (myRoll or (mine and mine.rolled))))
        end
        for k = n + 1, #row.btns do row.btns[k]:Hide() end

        -- DKP: the bid box
        local showBid = isDKP and not it.awarded
        row.bid:SetShown(showBid)
        for _, b in ipairs(row.bidBtns) do b:SetShown(showBid) end
        row.bidMsg:SetShown(showBid)
        if showBid then
            local ru = s.rules or {}
            local bal = P.DKP(CC.Me(), s)
            local cap = math.floor(bal * (ru.max or 100) / 100)
            row.bid:ClearAllPoints(); row.bid:SetPoint("TOPLEFT", row, "TOPLEFT", 16, y)
            row.bid:SetValue(mine and mine.r == "BID" and tostring(mine.bid) or "")
            local min = P.MinBid(s, it)
            local amounts = { min, ((mine and mine.bid) or min) + (ru.step or 5), cap }
            local open = ru.style == "open"
            local bw = open and 50 or 60
            row.bidBtns[2]:SetLabel("+" .. (ru.step or 5))
            local prevB = row.bid
            local proxy = CC.Reserve.Proxy(index)
            for k, b in ipairs(row.bidBtns) do
                b:ClearAllPoints(); b:SetPoint("LEFT", prevB, "RIGHT", 6, 0)
                b:SetWidth(bw)
                b:SetShown(k <= 4 or open)
                prevB = b
                if k == 5 then
                    b:SetOn(proxy ~= nil)
                    b:SetLabel(proxy and tostring(proxy) or "Auto")
                    b:SetScript("OnClick", function()
                        W.Prompt("Auto-bid", ("The most you'll pay for %s. You have %s DKP; bids go up by %d."):format(CC.ItemName(it.link), CC.FmtPoints(bal), ru.step or 5),
                            proxy and tostring(proxy) or "", "Auto-bid", function(v)
                                local n = tonumber(v)
                                CC.Reserve.SetProxy(index, (n and n > 0) and math.min(n, cap) or nil)
                            end)
                    end)
                elseif k <= 3 then
                    b:SetOn(false)
                    b:SetScript("OnClick", function()
                        local ok, why = CC:Bid(index, amounts[k])
                        row.err = not ok and why or nil
                        refresh()
                    end)
                else
                    b:SetOn(mine and mine.r == "PASS")
                    b:SetScript("OnClick", function() row.err = nil; CC:Answer(index, "PASS") end)
                end
            end
            row.bidMsg:ClearAllPoints(); row.bidMsg:SetPoint("TOPRIGHT", row, "TOPRIGHT", -16, -66)
            row.bidMsg:SetJustifyH("RIGHT")
            if row.err then
                row.bidMsg:SetText(W.Hex("coral") .. row.err .. "|r")
            elseif mine and mine.r == "BID" then
                row.bidMsg:SetText(W.Hex("mint") .. "Bid " .. mine.bid .. " sent|r" .. (proxy and (W.Hex("dim") .. " · auto up to " .. proxy .. "|r") or ""))
            elseif proxy then
                row.bidMsg:SetText(W.Hex("lagoonText") .. "Auto-bid up to " .. proxy .. "|r")
            elseif mine and mine.r == "PASS" then
                row.bidMsg:SetText("Passed")
            else
                row.bidMsg:SetText("Max " .. cap)
            end
        end
        row.note:SetShown(not it.awarded)
        row.note:SetValue((mine and mine.n) or "")
        row.done:SetShown(it.awarded ~= nil)
        if it.awarded then row.done:SetText("Awarded to " .. it.awarded) end
    end)
    f.list:SetPoint("TOPLEFT", 0, -74)
    f.list:SetPoint("BOTTOMRIGHT", 0, 62)

    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", 1, 1); foot:SetPoint("BOTTOMRIGHT", -1, 1)
    foot:SetHeight(60)
    W.Box(foot, "header", nil, 11)
    local fl = W.Line(foot, "line"); fl:SetPoint("TOPLEFT"); fl:SetPoint("TOPRIGHT")
    f.status = W.Text(foot, 11, "dim")
    f.status:SetPoint("LEFT", 16, 0); f.status:SetPoint("RIGHT", -210, 0)
    f.status:SetWordWrap(true)
    f.done = W.Button(foot, "Done", 74, 38, "primary")
    f.done:SetPoint("RIGHT", -12, 0)
    f.done:SetScript("OnClick", function() f:Hide() end)
    f.passAll = W.Button(foot, "Pass the rest", 112, 38, "ghost")
    f.passAll:SetPoint("RIGHT", f.done, "LEFT", -6, 0)
    f.passAll:SetScript("OnClick", function()
        local s = CC.session
        if not s then return end
        for i, it in ipairs(s.items) do
            local a = CC:MyAnswer(i)
            if not it.awarded and not (a and a.r) then CC:Answer(i, "PASS") end
        end
    end)

    -- countdown; unanswered items become Pass when time runs out
    local acc = 0
    f:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.5 then return end
        acc = 0
        local s = CC.session
        if not s or s.closed then f.timer:SetText(""); f.bar:Hide(); f.barBack:Hide(); return end
        local soonest
        for i, it in ipairs(s.items) do
            local a = CC:MyAnswer(i)
            if not it.awarded and not (a and a.r) then
                local left = (it.deadline or 0) - GetTime()
                if left <= 0 then
                    if CC.DB().passOnTimeout then CC:Answer(i, "TIMEOUT") end
                elseif not soonest or left < soonest then
                    soonest = left
                end
            end
        end
        if soonest then
            f.timer:SetText(fmtTime(soonest))
            f.bar:SetWidth(math.max(1, 64 * soonest / (s.timeout or 60)))
            f.bar:Show(); f.barBack:Show()
        else
            f.timer:SetText(""); f.bar:Hide(); f.barBack:Hide()
        end
    end)
end

refresh = function()
    if not frame then return end
    local f = frame
    local s = CC.session
    if not s then f:Hide(); return end
    local n = #s.items
    f:SetHeight(74 + math.min(n, MAX_ROWS) * ROW_H + 62)
    local boss
    for _, it in ipairs(s.items) do if it.boss then boss = it.boss end end
    f.title:SetText(s.test and "Test loot" or (boss and ("Loot from " .. boss) or "Loot"))
    local sys = s.sys or "council"
    local how = ({ council = "the council decides", hybrid = "the council decides",
        dkp = (s.rules and s.rules.style == "open") and "open bids, highest wins" or ("sealed bids to " .. s.owner),
        epgp = "highest priority among Need wins", sr = "soft reserve · roll for it" })[sys] or "the council decides"
    local P = CC.Points
    local wallet = ""
    if sys == "dkp" or (sys == "hybrid" and s.rules and s.rules.hp == "dkp") then
        wallet = W.Hex("sunset") .. CC.FmtPoints(P.DKP(CC.Me(), s)) .. " DKP|r"
    elseif sys == "epgp" or sys == "hybrid" then
        local ep, gp, pr = P.EPGP(CC.Me(), s)
        wallet = ("%sPR %.2f|r"):format(W.Hex("lagoonText"), pr)
    end
    f.sub:SetText(("%d item%s · %s"):format(n, n == 1 and "" or "s", how))
    f.wallet:SetText(wallet)
    f.list:SetData(s.items)
    local answered, open = 0, 0
    for i, it in ipairs(s.items) do
        if not it.awarded then
            open = open + 1
            local a = CC:MyAnswer(i)
            if a and a.r then answered = answered + 1 end
        end
    end
    if s.closed then
        f.status:SetText("The session has ended.")
    elseif open == 0 then
        f.status:SetText(W.Hex("mint") .. "Every item has been awarded.|r")
    else
        f.status:SetText(("%s %d of %d. You can change it until the item is awarded."):format(sys == "dkp" and "Bid on" or "Answered", answered, open))
    end
    f.passAll:SetUsable(answered < open and not s.closed)
end

function CC.PopupFrame() if not frame then build() end return frame end
function CC.ShowPopup()
    if not CC.session then CC.Print("No loot is up right now."); return end
    if not frame then build() end
    frame:Show()
    refresh()
end

CC:On("SESSION", function()
    local s = CC.session
    if not s then return end
    for i, it in ipairs(s.items) do
        local a = CC:MyAnswer(i)
        if not it.awarded and not (a and a.r) then CC.ShowPopup(); return end
    end
    refresh()
end)
CC:On("MINE", function() refresh() end)
CC:On("UPDATE", function() if frame and frame:IsShown() then refresh() end end)
CC:On("ENDED", function()
    if frame and frame:IsShown() then
        refresh()
        C_Timer.After(4, function() if CC.session and CC.session.closed and frame then frame:Hide() end end)
    end
end)
