local _, CC = ...
local W = CC.W
local L = CC.Ledger
local PL = CC.Plans

-- My stats: a raider's own page. Points, standing, attendance, what they won, reserves and their wishlist.
local function build(page)
    local head = CC.PageHeader(page, "My stats", "")

    -- tiles
    local tiles = {}
    for i = 1, 5 do
        local b = CreateFrame("Frame", nil, page)
        b:SetHeight(84)
        W.Box(b, "shell", "line", 10)
        b.k = W.Text(b, 10, "dim", "bold"); b.k:SetPoint("TOPLEFT", 16, -14)
        b.v = W.Text(b, 22, "text", "head"); b.v:SetPoint("TOPLEFT", b.k, "BOTTOMLEFT", 0, -6); b.v:SetPoint("RIGHT", -12, 0)
        b.n = W.Text(b, 10, "mute"); b.n:SetPoint("TOPLEFT", b.v, "BOTTOMLEFT", 0, -4); b.n:SetPoint("RIGHT", -12, 0)
        tiles[i] = b
    end

    -- left: items won and point changes
    local capWon = W.Text(page, 10, "dim", "bold")
    local won = W.List(page, 40, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.icon = W.ItemIcon(row, 30); row.icon:SetPoint("LEFT", 4, 0)
        row.name = W.Text(row, 12, "epic", "bold"); row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -1); row.name:SetPoint("RIGHT", -110, 0)
        row.sub = W.Text(row, 10, "mute"); row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3); row.sub:SetPoint("RIGHT", -110, 0)
        row.price = W.Text(row, 12, "sunset", "mono", "RIGHT"); row.price:SetPoint("TOPRIGHT", -8, -6)
        row.when = W.Text(row, 10, "mute", "body", "RIGHT"); row.when:SetPoint("TOPRIGHT", row.price, "BOTTOMRIGHT", 0, -3)
        row.getLink = function(self) return self.data.l end
    end, function(row, e)
        row.icon:SetItem(e.l)
        row.name:SetText(CC.ItemName(e.l))
        row.sub:SetText((e.rl or e.r or "") .. (e.b and (" · " .. e.b) or "") .. (e.z and (" · " .. e.z) or ""))
        row.price:SetText(e.p and e.p > 0 and (CC.FmtPoints(e.p) .. " " .. (e.cu == "gp" and "GP" or "DKP")) or "")
        row.when:SetText(CC.Ago(e.t))
    end)
    local wonEmpty = W.Text(page, 12, "mute", "body", "CENTER")

    local capLog = W.Text(page, 10, "dim", "bold")
    local log = W.List(page, 28, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.what = W.Text(row, 12, "sub"); row.what:SetPoint("LEFT", 6, 0); row.what:SetPoint("RIGHT", -170, 0)
        row.amt = W.Text(row, 12, "text", "mono", "RIGHT"); row.amt:SetPoint("RIGHT", -90, 0)
        row.when = W.Text(row, 10, "mute", "body", "RIGHT"); row.when:SetPoint("RIGHT", -6, 0)
    end, function(row, e)
        row.what:SetText(L.Describe(e) .. (e.b and (W.Hex("mute") .. " · " .. e.b .. "|r") or ""))
        local n = e.n or 0
        local color = (e.c == "gp") and (n > 0 and "coral" or "mint") or (n >= 0 and "mint" or "coral")
        row.amt:SetText(e.k == "decay" and (W.Hex("dim") .. "−" .. (e.n or 0) .. "%|r") or (W.Hex(color) .. (n > 0 and "+" or "") .. CC.FmtPoints(n) .. " " .. L.CurrencyLabel(e.c) .. "|r"))
        row.when:SetText(CC.Ago(e.t))
    end)

    -- right: reserves and the wishlist
    local aside = CreateFrame("Frame", nil, page)
    aside:SetPoint("TOPRIGHT", 0, -68); aside:SetPoint("BOTTOMRIGHT", 0, 0)
    aside:SetWidth(330)
    W.Fill(aside, "deep", 0.6)
    local al = W.Line(aside, "line", true); al:SetPoint("TOPLEFT"); al:SetPoint("BOTTOMLEFT")
    local rt = W.Text(aside, 18, "text", "head"); rt:SetPoint("TOPLEFT", 20, -20); rt:SetText("My wishlist")
    local rs = W.Text(aside, 11, "dim"); rs:SetPoint("TOPLEFT", rt, "BOTTOMLEFT", 0, -6); rs:SetPoint("RIGHT", -18, 0)
    rs:SetWordWrap(true); rs:SetJustifyV("TOP")
    rs:SetText("In order: the top is what you want most. The council sees your rank when the item drops. Shift-click an item into the box, or star it on the Loot plan.")
    local add = W.Input(aside, 200, "Item link or ID", nil)
    add:SetPoint("TOPLEFT", 20, -96)
    local addBtn = W.Button(aside, "Add", 74, 34, "ghost")
    addBtn:SetPoint("LEFT", add, "RIGHT", 8, 0)
    local function doAdd()
        local text = add:GetValue()
        local any = false
        for i in text:gmatch("item:(%d+)") do if PL.WishAdd(tonumber(i)) then any = true end end
        if not any and tonumber(CC.Trim(text)) then any = PL.WishAdd(tonumber(CC.Trim(text))) end
        if any then add.edit:SetText("") end
    end
    addBtn:SetScript("OnClick", doAdd)
    add.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); doAdd() end)
    CC.WishInput = add
    local wish = W.List(aside, 40, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.rank = W.Text(row, 13, "crown", "mono", "CENTER"); row.rank:SetPoint("LEFT", 0, 0); row.rank:SetWidth(24)
        row.icon = W.ItemIcon(row, 28); row.icon:SetPoint("LEFT", row.rank, "RIGHT", 4, 0)
        row.name = W.Text(row, 12, "epic", "bold"); row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1); row.name:SetPoint("RIGHT", -86, 0)
        row.sub = W.Text(row, 10, "mute"); row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3); row.sub:SetPoint("RIGHT", -86, 0)
        row.up = W.IconButton(row, "up", 24)
        row.down = W.IconButton(row, "down", 24)
        row.x = W.CloseButton(row); row.x:SetSize(24, 24)
        row.x:SetPoint("RIGHT", -2, 0); row.down:SetPoint("RIGHT", row.x, "LEFT", -2, 0); row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
        row.getLink = function(self) return PL.Link(self.data) end
    end, function(row, d, index)
        local link = PL.Link(d)
        row.rank:SetText(index)
        row.icon:SetItem(link)
        row.name:SetText(PL.Label(d))
        local sr = CC.Reserve.For(d)
        local mine = false
        for _, n in ipairs(sr) do if n == CC.Me() then mine = true end end
        local others = #PL.Wishers(d) - 1
        row.sub:SetText((mine and (W.Hex("sunset") .. "Reserved|r · ") or "") .. (others > 0 and (others .. " other" .. (others == 1 and "" or "s") .. " want it") or "Nobody else yet"))
        row.up:SetScript("OnClick", function() PL.WishMove(d, -1) end)
        row.down:SetScript("OnClick", function() PL.WishMove(d, 1) end)
        row.x:SetScript("OnClick", function() PL.WishRemove(d) end)
        row.up:SetUsable(index > 1)
        row.down:SetUsable(index < #PL.MyWish())
    end)
    wish:SetPoint("TOPLEFT", 12, -142); wish:SetPoint("BOTTOMRIGHT", -12, 140)
    local wishEmpty = W.Text(aside, 11, "mute", "body", "CENTER")
    wishEmpty:SetPoint("TOPLEFT", wish, "TOPLEFT", 8, -20); wishEmpty:SetPoint("RIGHT", -20, 0); wishEmpty:SetWordWrap(true)
    local resCap = W.Text(aside, 10, "dim", "bold"); resCap:SetPoint("BOTTOMLEFT", 20, 110)
    local res = W.Text(aside, 12, "sub"); res:SetPoint("TOPLEFT", resCap, "BOTTOMLEFT", 0, -8); res:SetPoint("RIGHT", -20, 0)
    res:SetWordWrap(true); res:SetJustifyV("TOP")
    local nextSU = W.Text(aside, 11, "lagoonText"); nextSU:SetPoint("BOTTOMLEFT", 20, 18); nextSU:SetPoint("RIGHT", -20, 0)
    nextSU:SetWordWrap(true)

    local function layout()
        local w = (page:GetWidth() or 1000) - 330 - 44
        local pts = CC.GuildSystem.UsesPoints()
        local n = pts and 5 or 3
        local bw = (w - 12 * (n - 1)) / n
        for i, b in ipairs(tiles) do
            local k = pts and i or i - 2
            b:SetShown(k >= 1)
            if k >= 1 then b:ClearAllPoints(); b:SetPoint("TOPLEFT", 22 + (k - 1) * (bw + 12), -86); b:SetWidth(bw) end
        end
        capWon:ClearAllPoints(); capWon:SetPoint("TOPLEFT", 24, -194)
        won:ClearAllPoints(); won:SetPoint("TOPLEFT", 22, -212)
        wonEmpty:ClearAllPoints(); wonEmpty:SetPoint("CENTER", won, "CENTER")
        capLog:SetShown(pts); log:SetShown(pts)
        if pts then
            won:SetPoint("TOPRIGHT", aside, "TOPLEFT", -22, -144); won:SetHeight(200)
            capLog:ClearAllPoints(); capLog:SetPoint("TOPLEFT", 24, -428)
            log:ClearAllPoints(); log:SetPoint("TOPLEFT", 22, -446); log:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", -22, 14)
        else
            won:SetPoint("BOTTOMRIGHT", aside, "BOTTOMLEFT", -22, 14)
        end
    end
    page:HookScript("OnSizeChanged", layout)

    function page.refresh()
        layout()
        local me = CC.Me()
        local main = L.MainOf(me)
        local st = L.State()
        local _, rankName = CC.GuildRank(me)
        head.title:SetText(CC.Colored(me, select(2, UnitClass("player"))))
        head.sub:SetText((rankName or "Not in a guild") .. (main ~= me and (" · alt of " .. main) or "") .. " · " .. (GetGuildInfo and GetGuildInfo("player") or ""))
        -- where I stand
        local sys = CC.DB().system
        local function place(tbl, mine)
            local n = 1
            for name, v in pairs(tbl) do if name ~= main and v > mine then n = n + 1 end end
            return n
        end
        local dkp, ep, gp, pr = L.DKP(me), L.EP(me), L.GP(me), L.PR(me) or 0
        local prs = {}
        for name in pairs(st.ep) do prs[name] = L.PR(name) or 0 end
        local pct, there, total = L.Attendance(me, 30)
        local counts = CC.LootCounts(30)[me]
        local allTime = 0
        for _, e in ipairs(CC.History()) do if e.w == me then allTime = allTime + 1 end end
        local T = {
            { "DKP", CC.FmtPoints(dkp), "#" .. place(st.dkp, dkp) .. " in the guild", "sunset" },
            { "EP / GP", CC.FmtPoints(ep) .. " / " .. CC.FmtPoints(gp), "PR " .. ("%.2f"):format(pr) .. " · #" .. place(prs, pr), "lagoonText" },
            { "ATTENDANCE", pct and (pct .. "%") or "—", pct and (there .. " of " .. total .. " nights · 30 days") or "no nights yet", pct and (pct >= 90 and "mint" or (pct >= 70 and "text" or "coral")) or "dim" },
            { "ITEMS · 30 DAYS", tostring(counts and counts.items or 0), allTime .. " all time" .. (counts and counts.bis > 0 and (" · " .. counts.bis .. " BiS") or ""), "text" },
            { "LAST RAID", L.LastSeen(me) and CC.Ago(L.LastSeen(me)) or "—", "BiS " .. (CC.MyBiSProgress() or 0) .. "% done", "text" },
        }
        if sys == "epgp" then T[1], T[2] = T[2], T[1] end
        for i, t in ipairs(T) do tiles[i].k:SetText(t[1]); tiles[i].v:SetText(t[2]); tiles[i].v:SetTextColor(W.Color(t[4])); tiles[i].n:SetText(t[3]) end

        local wl = {}
        for _, e in ipairs(CC.History()) do if e.w == me then wl[#wl + 1] = e end end
        capWon:SetText("ITEMS I WON · " .. #wl)
        won:SetData(wl)
        wonEmpty:SetText(#wl == 0 and "Nothing yet. It's coming." or "")

        local entries = {}
        local list = L.Sorted()
        for k = #list, 1, -1 do
            local e = list[k]
            if (e.k == "award" or e.k == "item" or e.k == "decay") and not st.undone[e.id] then
                local mineE = e.k == "decay"
                if type(e.w) == "table" then for _, n in ipairs(e.w) do if L.MainOf(n) == main then mineE = true end end end
                if mineE then entries[#entries + 1] = e end
            end
            if #entries >= 100 then break end
        end
        capLog:SetText("MY POINTS · LATEST " .. #entries)
        log:SetData(entries)

        local w = PL.MyWish()
        wish:SetData(w)
        wishEmpty:SetText(#w == 0 and "Your wishlist is empty. Star items on the Loot plan, or add a link here." or "")
        local r = CC.Reserve.Data()
        local mine = CC.Reserve.Mine()
        resCap:SetText("SOFT RESERVES")
        if not r.id then res:SetText(W.Hex("mute") .. "No soft reserves are open.|r")
        else
            local labels = {}
            for _, i in ipairs(mine) do labels[#labels + 1] = PL.Label(i) end
            res:SetText(#labels > 0 and (W.Hex("epic") .. table.concat(labels, ", ") .. "|r" .. W.Hex("mute") .. ("  (%d of %d)"):format(#labels, r.max or 1) .. "|r")
                or (W.Hex("dim") .. ("None yet · you can reserve %d. Use SR on the Loot plan."):format(r.max or 1) .. "|r"))
        end
        local nextText = ""
        for _, e in ipairs(CC.SignUps.List()) do
            if not e.past then
                local a = CC.SignUps.Mine(e)
                nextText = ("Next raid: %s, %s · %s"):format(e.title, date("%a %H:%M", e.t), a and ("you said " .. CC.SignUps.VALID[a.s].label:lower()) or "not signed up yet")
                break
            end
        end
        nextSU:SetText(nextText)
    end
    return page.refresh
end

CC.RegisterPage("stats", "My stats", "stats", build)
local function upd() CC.Refresh("stats") end
CC:On("WISH", upd); CC:On("RESERVE", upd); CC:On("SYSTEM", upd); CC:On("ITEMS", upd); CC:On("LEDGER", upd); CC:On("HISTORY", upd); CC:On("SIGNUPS", upd)

-- shift-clicking an item while the wishlist box has focus puts the link there
if hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        local box = CC.WishInput
        if box and box.edit:HasFocus() and type(link) == "string" then box.edit:Insert(link) end
    end)
end
