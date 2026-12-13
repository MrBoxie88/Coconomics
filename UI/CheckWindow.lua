local _, CC = ...
local W = CC.W
local L = CC.Ledger
local C = CC.Consumables
local V = CC.Version
local GC = CC.GearCheck

-- Raid check: consumables and world buffs, and who runs which Coconomics version.
local frame
local tab = "buffs"
local refresh

local STATE = {
    ok = { "Up to date", "mint" }, new = { "Newer", "lagoonText" }, old = { "Old version", "sunset" },
    none = { "No Coconomics", "coral" }, wait = { "Asking…", "dim" }, offline = { "Offline", "mute" },
}

local function build()
    local f = W.Window("CoconomicsCheck", 760, 560)
    frame = f
    f:DragBy(f)
    local title = W.Text(f, 19, "text", "head"); title:SetPoint("TOPLEFT", 22, -20); title:SetText("Raid check")
    f.sub = W.Text(f, 11, "dim"); f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6); f.sub:SetPoint("RIGHT", -60, 0)
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)
    f.tabs = W.Segmented(f, { { "buffs", "Consumables" }, { "gear", "Gear" }, { "versions", "Versions" } }, function(k) tab = k; refresh() end, 34)
    f.tabs:SetPoint("TOPLEFT", 22, -74)

    f.scan = W.Button(f, "Check now", 110, 34, "primary")
    f.scan:SetPoint("TOPRIGHT", -22, -74)
    f.scan:SetScript("OnClick", function() if tab == "buffs" then C.Scan() elseif tab == "gear" then GC.Check() else V.Check() end; refresh() end)
    f.say = W.Button(f, "Tell the raid", 120, 34, "ghost")
    f.say:SetPoint("RIGHT", f.scan, "LEFT", -8, 0)
    f.say:SetScript("OnClick", function()
        if tab == "buffs" then C.Announce() return end
        if tab == "gear" then GC.Announce() return end
        local ch = CC.GroupChannel()
        if not ch then return end
        local miss = {}
        for _, r in ipairs(V.Rows()) do if r.state == "none" or r.state == "old" then miss[#miss + 1] = r.name end end
        pcall(SendChatMessage, #miss > 0 and ("[Coconomics] Please install or update Coconomics (" .. CC.VERSION .. "): " .. table.concat(miss, ", ")) or "[Coconomics] Everyone has Coconomics " .. CC.VERSION .. ".", ch)
    end)
    f.reward = W.Button(f, "Reward prepared…", 150, 34, "sunset")
    f.reward:SetPoint("RIGHT", f.say, "LEFT", -8, 0)
    f.reward:SetScript("OnClick", function()
        local cur = CC.RaidNight.Currency()
        W.Prompt("Reward prepared raiders", "Everyone with a flask (or two elixirs) and food gets this many " .. (cur and L.CurrencyLabel(cur) or "points") .. ".",
            cur == "dkp" and "5" or "50", "Give", function(v) C.Reward(tonumber(v)) end)
    end)

    -- consumables table
    f.bcols = W.Columns(f, { { "Player", 150 }, { "Flask", 130 }, { "Elixirs", nil }, { "Food", 50, "CENTER" }, { "World buffs", 150 }, { "", 70, "RIGHT" } })
    f.bcols:SetPoint("TOPLEFT", 22, -124); f.bcols:SetPoint("TOPRIGHT", -26, -124)
    f.blist = W.List(f, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "text"), W.Text(row, 11, "sub"), W.Text(row, 12, "text", "bold", "CENTER"), W.Text(row, 11, "dim"), W.Text(row, 11, "text", "bold", "RIGHT") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnSizeChanged", function(self) f.bcols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, r)
        f.bcols:Layout(row, function(i) return row.cells[i] end)
        local dash = W.Hex("mute") .. "—|r"
        row.cells[1]:SetText(CC.Colored(r.name, r.class))
        row.cells[2]:SetText(r.flask and (W.Hex("mint") .. r.flask .. "|r") or (#r.elixirs >= 2 and (W.Hex("mute") .. "elixirs|r") or (W.Hex("coral") .. "none|r")))
        row.cells[3]:SetText(#r.elixirs > 0 and table.concat(r.elixirs, ", ") or dash)
        row.cells[4]:SetText(r.food and (W.Hex("mint") .. "yes|r") or (W.Hex("coral") .. "no|r"))
        row.cells[5]:SetText(#r.world > 0 and table.concat(r.world, ", ") or dash)
        row.cells[6]:SetText(not r.online and (W.Hex("mute") .. "offline|r") or (r.ok and (W.Hex("mint") .. "Ready|r") or (W.Hex("sunset") .. "Missing|r")))
    end)
    f.blist:SetPoint("TOPLEFT", f.bcols, "BOTTOMLEFT", 0, -4); f.blist:SetPoint("BOTTOMRIGHT", -22, 52)

    -- versions table
    f.vcols = W.Columns(f, { { "Player", nil }, { "Version", 140 }, { "State", 160, "RIGHT" } })
    f.vcols:SetPoint("TOPLEFT", 22, -124); f.vcols:SetPoint("TOPRIGHT", -26, -124)
    f.vlist = W.List(f, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 12, "text", "mono"), W.Text(row, 12, "text", "bold", "RIGHT") }
        row:SetScript("OnSizeChanged", function(self) f.vcols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, r)
        f.vcols:Layout(row, function(i) return row.cells[i] end)
        row.cells[1]:SetText(CC.Colored(r.name, r.class))
        row.cells[2]:SetText(r.v or (W.Hex("mute") .. "—|r"))
        local s = STATE[r.state] or STATE.wait
        row.cells[3]:SetText(W.Hex(s[2]) .. s[1] .. "|r")
    end)
    f.vlist:SetPoint("TOPLEFT", f.vcols, "BOTTOMLEFT", 0, -4); f.vlist:SetPoint("BOTTOMRIGHT", -22, 52)

    -- gear table
    f.gcols = W.Columns(f, { { "Player", 140 }, { "Missing enchants", nil }, { "Resistances", 170 }, { "Attuned", 120 } })
    f.gcols:SetPoint("TOPLEFT", 22, -124); f.gcols:SetPoint("TOPRIGHT", -26, -124)
    f.glist = W.List(f, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 11, "sub"), W.Text(row, 11, "dim", "mono"), W.Text(row, 11, "dim") }
        for _, c in ipairs(row.cells) do c:SetWordWrap(false) end
        row:SetScript("OnSizeChanged", function(self) f.gcols:Layout(self, function(i) return self.cells[i] end) end)
        row:SetScript("OnEnter", function(self)
            local r = self.data and self.data.r
            if not (r and r.att) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.data.name)
            for _, a in ipairs(GC.ATT) do GameTooltip:AddDoubleLine(a[2], r.att[a[1]] and "Attuned" or "No", 1, 1, 1, r.att[a[1]] and 0.4 or 1, r.att[a[1]] and 0.9 or 0.45, r.att[a[1]] and 0.6 or 0.4) end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end, function(row, d)
        f.gcols:Layout(row, function(i) return row.cells[i] end)
        local dash = W.Hex("mute") .. "—|r"
        row.cells[1]:SetText(CC.Colored(d.name, d.class))
        local r = d.r
        if not r then
            row.cells[2]:SetText(W.Hex("mute") .. (GC.asked and "no answer, out of inspect range" or "not checked") .. "|r")
            row.cells[3]:SetText(dash); row.cells[4]:SetText(dash); return
        end
        row.cells[2]:SetText(#r.missing == 0 and (W.Hex("mint") .. "All enchanted|r") or (W.Hex("coral") .. table.concat(r.missing, ", ") .. "|r"))
        if r.res then
            local parts = {}
            for _, x in ipairs(GC.RES) do parts[#parts + 1] = x[3] .. " " .. (r.res[x[3]] or 0) end
            row.cells[3]:SetText(table.concat(parts, "  "))
        else row.cells[3]:SetText(W.Hex("mute") .. "inspected|r") end
        if r.att then
            local have = {}
            for _, a in ipairs(GC.ATT) do if r.att[a[1]] then have[#have + 1] = a[1]:upper() end end
            row.cells[4]:SetText(#have > 0 and table.concat(have, " ") or (W.Hex("coral") .. "none|r"))
        else row.cells[4]:SetText(dash) end
    end)
    f.glist:SetPoint("TOPLEFT", f.gcols, "BOTTOMLEFT", 0, -4); f.glist:SetPoint("BOTTOMRIGHT", -22, 52)

    f.status = W.Text(f, 11, "dim"); f.status:SetPoint("BOTTOMLEFT", 22, 20); f.status:SetPoint("RIGHT", -22, 0)
    f.status:SetWordWrap(true)
    f.empty = W.Text(f, 12, "mute", "body", "CENTER"); f.empty:SetPoint("CENTER", 0, -20)
end

refresh = function()
    if not (frame and frame:IsShown()) then return end
    local f = frame
    f.tabs:Select(tab)
    local buffs = tab == "buffs"
    local gear, vers = tab == "gear", tab == "versions"
    f.bcols:SetShown(buffs); f.blist:SetShown(buffs); f.vcols:SetShown(vers); f.vlist:SetShown(vers)
    f.gcols:SetShown(gear); f.glist:SetShown(gear)
    f.reward:SetShown(buffs and L.CanEdit())
    f.say:SetUsable(CC.GroupChannel() ~= nil and (CC.CanLead() or L.CanEdit()))
    if buffs then
        local rows = C.last and C.last.rows or {}
        f.blist:SetData(rows)
        local ready = 0
        for _, r in ipairs(rows) do if r.ok then ready = ready + 1 end end
        f.sub:SetText(C.last and (("%d of %d ready · checked %s"):format(ready, #rows, CC.Ago(C.last.t))) or "Not checked yet")
        f.status:SetText(C.last and C.Summary(rows) or "Ready: a flask (or two elixirs) and a food buff. A ready check runs this by itself for leaders.")
        f.empty:SetText(#rows == 0 and "Click Check now while in a group." or "")
    elseif gear then
        local rows = GC.Rows()
        f.glist:SetData(rows)
        local bad, seen = 0, 0
        for _, r in ipairs(rows) do if r.r then seen = seen + 1; if #r.r.missing > 0 then bad = bad + 1 end end end
        f.sub:SetText(GC.asked and ("%d of %d checked · %d missing enchants"):format(seen, #rows, bad) or "Not checked yet")
        f.status:SetText("Coconomics users send their own enchants, resistances (F N Fr S A) and attunements. Everyone else is inspected for enchants when in range. Hover a row for attunements.")
        f.empty:SetText(#rows == 0 and "Join a group to check gear." or "")
    else
        local rows = V.Rows()
        f.vlist:SetData(rows)
        local have = 0
        for _, r in ipairs(rows) do if r.v then have = have + 1 end end
        f.sub:SetText(("%d of %d have Coconomics · you have %s"):format(have, #rows, CC.VERSION))
        local missing = V.Missing()
        f.status:SetText(missing > 0 and (W.Hex("coral") .. missing .. " without Coconomics.|r They can't answer loot, bid or reserve, and show as \"No addon\".") or "Everyone who answered is listed. Old versions still work, but update for the new features.")
        f.empty:SetText(#rows == 0 and "Join a group to check versions." or "")
    end
end

function CC.OpenCheck(which)
    if not frame then build() end
    tab = which or tab
    frame:Show()
    if tab == "buffs" and not C.last then C.Scan() end
    if tab == "versions" and not V.asked then V.Check() end
    if tab == "gear" and not GC.asked then GC.Check() end
    refresh()
end
CC:On("BUFFS", function() if frame then refresh() end end)
CC:On("VERSION", function() if frame then refresh() end end)
CC:On("GEAR", function() if frame then refresh() end end)
