local _, CC = ...
local W = CC.W
local L = CC.Ledger
local I = CC.Import

-- The import window: pick where points come from, preview, then write them to the ledger.
local frame
local state = { source = "csv", currency = "dkp", mode = "set", gpHasBase = false, rows = nil, preview = nil, note = nil }

local SOURCES = {
    { "csv", "Paste CSV" }, { "notes", "Officer notes" }, { "monolith", "MonolithDKP" }, { "rc", "RCLootCouncil" }, { "backup", "Backup" },
}
local HELP = {
    csv = "One player per line: Name,DKP  or  Name,EP,GP. Commas, semicolons or tabs. A header line is skipped.",
    notes = "Reads every guild member's officer note in EP,GP form, as EPGP and CEPGP keep them.",
    monolith = "Reads MonolithDKP's saved balances. MonolithDKP has to be enabled for this.",
    rc = "Brings RCLootCouncil's award history into Loot history. RCLootCouncil has to be enabled for this.",
    backup = "Paste a Coconomics backup to restore the ledger, or copy one to keep somewhere safe.",
}

local refresh

local function read()
    local src = state.source
    local rows, note
    if src == "csv" then rows, note = I.FromCSV(frame.paste.edit:GetText(), state.currency)
    elseif src == "notes" then rows, note = I.FromOfficerNotes(); state.currency = "epgp"
    elseif src == "monolith" then rows, note = I.FromMonolith(); state.currency = "dkp"
    elseif src == "rc" then
        local list; list, note = I.RCHistory()
        state.rcList = list
        state.rows, state.preview, state.note = nil, nil, note
        refresh()
        return
    end
    state.rows, state.note = rows, note
    state.preview = rows and I.Preview(rows, state.currency, state.mode, state.gpHasBase) or nil
    refresh()
end

local function build()
    local f = W.Window("CoconomicsImport", 700, 600)
    frame = f
    f:SetFrameStrata("DIALOG")
    f:DragBy(f)
    local title = W.Text(f, 19, "text", "head"); title:SetPoint("TOPLEFT", 22, -20); title:SetText("Import & export")
    f.help = W.Text(f, 11, "dim"); f.help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6); f.help:SetPoint("RIGHT", -60, 0)
    f.help:SetWordWrap(true); f.help:SetJustifyV("TOP")
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)

    f.src = W.Segmented(f, SOURCES, function(k)
        state.source = k; state.rows, state.preview, state.note, state.rcList = nil, nil, nil, nil
        refresh()
    end, 34)
    f.src:SetPoint("TOPLEFT", 22, -82)

    -- options line
    f.cur = W.Segmented(f, { { "dkp", "DKP" }, { "epgp", "EP / GP" } }, function(k) state.currency = k; read() end, 30)
    f.cur:SetPoint("TOPLEFT", 22, -130)
    f.mode = W.Segmented(f, { { "set", "Set balances" }, { "add", "Add on top" } }, function(k) state.mode = k; read() end, 30)
    f.mode:SetPoint("LEFT", f.cur, "RIGHT", 10, 0)
    f.base = W.Switch(f, function(v) state.gpHasBase = v; read() end)
    f.base:SetPoint("LEFT", f.mode, "RIGHT", 14, 0)
    f.baseLabel = W.Text(f, 11, "dim"); f.baseLabel:SetPoint("LEFT", f.base, "RIGHT", 8, 0)
    f.baseLabel:SetText("GP already includes base GP")

    -- paste box (CSV and backups)
    local field = CreateFrame("Frame", nil, f)
    field:SetPoint("TOPLEFT", 22, -172); field:SetPoint("TOPRIGHT", -22, -172); field:SetHeight(130)
    W.Box(field, "deep", "border", 8)
    local sf = CreateFrame("ScrollFrame", nil, field, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 10, -10); sf:SetPoint("BOTTOMRIGHT", -28, 10)
    local e = CreateFrame("EditBox", nil, sf)
    e:SetMultiLine(true); e:SetAutoFocus(false); e:SetMaxLetters(0)
    e:SetFont(W.Font("mono"), 11, ""); e:SetTextColor(W.Color("sub")); e:SetWidth(600)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sf:SetScrollChild(e)
    f.field = field
    f.paste = { edit = e }
    f.read = W.Button(f, "Read", 90, 32, "ghost")
    f.read:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -8)
    f.read:SetScript("OnClick", function()
        if state.source == "backup" then
            local n, total, guild = I.Restore(e:GetText())
            if not n then state.note = total else
                state.note = ("Restored %d new entr%s of %d from %s."):format(n, n == 1 and "y" or "ies", total, guild or "a backup")
                if CC.Sync then CC.Sync.Announce(false) end
            end
            refresh()
        else
            read()
        end
    end)
    f.copy = W.Button(f, "Copy a backup", 130, 32, "ghost")
    f.copy:SetPoint("RIGHT", f.read, "LEFT", -8, 0)
    f.copy:SetScript("OnClick", function() W.CopyBox("Coconomics backup · " .. L.Count() .. " entries", I.Backup()) end)

    -- preview table
    f.cols = W.Columns(f, { { "Player", nil }, { "Now", 110, "RIGHT" }, { "Change", 110, "RIGHT" }, { "After import", 120, "RIGHT" } })
    f.list = W.List(f, 30, function(row)
        row.line = W.Line(row, "lineSoft"); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        row.cells = { W.Text(row, 12, "text", "bold"), W.Text(row, 12, "dim", "mono", "RIGHT"), W.Text(row, 12, "text", "mono", "RIGHT"), W.Text(row, 12, "text", "mono", "RIGHT") }
        row:SetScript("OnSizeChanged", function(self) f.cols:Layout(self, function(i) return self.cells[i] end) end)
    end, function(row, p)
        f.cols:Layout(row, function(i) return row.cells[i] end)
        local fmt = CC.FmtPoints
        row.cells[1]:SetText(CC.Colored(p.name, p.class) .. (p.main ~= p.name and (W.Hex("mute") .. " › " .. p.main .. "|r") or ""))
        local function delta(d) return d == 0 and (W.Hex("mute") .. "0|r") or (W.Hex(d > 0 and "mint" or "coral") .. (d > 0 and "+" or "") .. fmt(d) .. "|r") end
        if state.currency == "epgp" then
            row.cells[2]:SetText(fmt(p.nowEP) .. " / " .. fmt(p.nowGP))
            row.cells[3]:SetText(delta(p.dEP) .. W.Hex("mute") .. " / |r" .. delta(p.dGP))
            row.cells[4]:SetText(fmt(p.newEP) .. " / " .. fmt(p.newGP))
        else
            row.cells[2]:SetText(fmt(p.now))
            row.cells[3]:SetText(delta(p.d))
            row.cells[4]:SetText(W.Hex("sunset") .. fmt(p.new) .. "|r")
        end
    end)

    -- footer
    f.status = W.Text(f, 12, "dim"); f.status:SetPoint("BOTTOMLEFT", 22, 28); f.status:SetPoint("RIGHT", -200, 0)
    f.status:SetWordWrap(true)
    f.go = W.Button(f, "Import", 160, 40, "primary")
    f.go:SetPoint("BOTTOMRIGHT", -22, 18)
    f.go:SetScript("OnClick", function()
        if state.source == "rc" then
            local n = I.AddHistory(state.rcList or {})
            state.note = ("Added %d award%s to Loot history."):format(n, n == 1 and "" or "s")
            state.rcList = nil
            refresh()
            return
        end
        if not state.preview then return end
        local src = ({ csv = "CSV", notes = "officer notes", monolith = "MonolithDKP" })[state.source] or state.source
        local n = I.Apply(state.preview, state.currency, src)
        state.note = ("Wrote %d ledger entr%s. Undo them from the Ledger page if anything looks wrong."):format(n, n == 1 and "y" or "ies")
        state.preview, state.rows = nil, nil
        refresh()
    end)
end

refresh = function()
    if not frame then return end
    local f = frame
    local src = state.source
    f.src:Select(src)
    f.help:SetText(HELP[src])
    local pointsSrc = src == "csv" or src == "notes" or src == "monolith"
    f.cur:SetShown(src == "csv"); f.cur:Select(state.currency)
    f.mode:SetShown(pointsSrc); f.mode:Select(state.mode)
    if src ~= "csv" then f.mode:ClearAllPoints(); f.mode:SetPoint("TOPLEFT", 22, -130)
    else f.mode:ClearAllPoints(); f.mode:SetPoint("LEFT", f.cur, "RIGHT", 10, 0) end
    local showBase = pointsSrc and state.currency == "epgp"
    f.base:SetShown(showBase); f.baseLabel:SetShown(showBase); f.base:SetValue(state.gpHasBase)
    local paste = src == "csv" or src == "backup"
    f.field:SetShown(paste); f.read:SetShown(true); f.copy:SetShown(src == "backup")
    f.read:SetLabel(src == "backup" and "Restore" or "Read")
    if not paste then f.read:ClearAllPoints(); f.read:SetPoint("TOPLEFT", 22, -172)
    else f.read:ClearAllPoints(); f.read:SetPoint("TOPRIGHT", f.field, "BOTTOMRIGHT", 0, -8) end
    local top = paste and -352 or (src == "rc" and -220 or -220)
    f.cols:ClearAllPoints(); f.cols:SetPoint("TOPLEFT", 22, top); f.cols:SetPoint("TOPRIGHT", -26, top)
    f.list:ClearAllPoints(); f.list:SetPoint("TOPLEFT", 22, top - 32); f.list:SetPoint("BOTTOMRIGHT", -22, 76)
    local showTable = state.preview ~= nil and src ~= "backup"
    f.cols:SetShown(showTable); f.list:SetShown(showTable)
    f.list:SetData(state.preview or {})

    local can = L.CanEdit()
    local text = state.note
    if src == "rc" then
        local n = state.rcList and #state.rcList or 0
        text = text or (state.rcList and (n .. " award" .. (n == 1 and "" or "s") .. " found. Import adds the ones you don't have yet.") or "Click Read to look for RCLootCouncil's history.")
        f.go:SetLabel("Add to history")
        f.go:SetUsable(n > 0)
    elseif src == "backup" then
        text = text or (can and "Restoring only keeps entries written by this guild's officers." or "Only officers can restore a backup.")
        f.go:Hide()
    else
        f.go:Show()
        local changes = 0
        for _, p in ipairs(state.preview or {}) do
            if (p.d and p.d ~= 0) or (p.dEP and p.dEP ~= 0) or (p.dGP and p.dGP ~= 0) then changes = changes + 1 end
        end
        if state.preview and not text then
            text = ("%d player%s, %d to change."):format(#state.preview, #state.preview == 1 and "" or "s", changes)
        end
        text = text or "Click Read to preview."
        if not can then text = text .. "  " .. W.Hex("coral") .. "Only officers can import points.|r" end
        f.go:SetLabel(changes > 0 and ("Import " .. changes .. " change" .. (changes == 1 and "" or "s")) or "Import")
        f.go:SetUsable(can and changes > 0)
    end
    if src ~= "rc" then f.go:SetShown(src ~= "backup") end
    f.status:SetText(text or "")
end

function CC.OpenImport(source)
    if not frame then build() end
    if source then state.source = source; state.rows, state.preview, state.note, state.rcList = nil, nil, nil, nil end
    frame:Show()
    refresh()
end

CC:On("LEDGER", function() if frame and frame:IsShown() and state.rows then state.preview = I.Preview(state.rows, state.currency, state.mode, state.gpHasBase); refresh() end end)
