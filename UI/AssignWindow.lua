local _, CC = ...
local W = CC.W
local AS = CC.Assign
local PL = CC.Plans

-- Boss assignments: pick a boss, write a line per job, post it to the raid.
local frame
local selInst, selBoss
local refresh

local TEMPLATE = "Main tank: \nOff tank: \nHealers on main tank: \nHealers on off tank: \nRaid healers: \nInterrupts: \nDispels: "

local function build()
    local f = W.Window("ZugnomicsAssign", 820, 560, "MEDIUM")
    frame = f
    f:DragBy(f)
    local title = W.Text(f, 19, "text", "head"); title:SetPoint("TOPLEFT", 22, -20); title:SetText("Boss assignments")
    local sub = W.Text(f, 11, "dim"); sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("One job per line, like \"Main tank: Thorgrim\". Raiders with Zugnomics get their own jobs on screen.")
    local close = W.CloseButton(f); close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)

    -- bosses
    local left = CreateFrame("Frame", nil, f)
    left:SetPoint("TOPLEFT", 18, -74); left:SetPoint("BOTTOMLEFT", 18, 26); left:SetWidth(240)
    W.Box(left, "deep", "line", 10)
    f.tree = W.List(left, 30, function(row)
        row.box = W.Box(row, "raise", "border", 7); row.box:Hide()
        row.t = W.Text(row, 12, "sub", "bold"); row.t:SetPoint("LEFT", 10, 0); row.t:SetPoint("RIGHT", -24, 0)
        row.t:SetWordWrap(false)
        row.dot = row:CreateTexture(nil, "ARTWORK"); row.dot:SetTexture(W.MEDIA .. "circle"); row.dot:SetSize(6, 6); row.dot:SetPoint("RIGHT", -10, 0)
        row:SetScript("OnClick", function(self)
            local d = self.data
            if d.inst then selInst = d.inst.name; selBoss = nil else selBoss = d.boss end
            refresh()
        end)
    end, function(row, d)
        if d.on then row.box:Show() else row.box:Hide() end
        if d.inst then
            row.t:ClearAllPoints(); row.t:SetPoint("LEFT", 10, 0); row.t:SetPoint("RIGHT", -24, 0)
            row.t:SetText(d.inst.name); row.t:SetTextColor(W.Color(d.open and "text" or "dim"))
            row.dot:Hide()
        else
            row.t:ClearAllPoints(); row.t:SetPoint("LEFT", 24, 0); row.t:SetPoint("RIGHT", -24, 0)
            row.t:SetText(d.boss); row.t:SetTextColor(W.Color(d.on and "text" or "sub"))
            row.dot:SetShown(d.has); row.dot:SetVertexColor(W.Color("lagoon"))
        end
    end, 2)
    f.tree:SetPoint("TOPLEFT", 8, -8); f.tree:SetPoint("BOTTOMRIGHT", -6, 8)

    -- the text
    f.boss = W.Text(f, 18, "text", "head"); f.boss:SetPoint("TOPLEFT", left, "TOPRIGHT", 18, -4)
    local field = CreateFrame("Frame", nil, f)
    field:SetPoint("TOPLEFT", left, "TOPRIGHT", 18, -34); field:SetPoint("BOTTOMRIGHT", -22, 100)
    W.Box(field, "deep", "border", 8)
    local sf = CreateFrame("ScrollFrame", nil, field, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 12, -10); sf:SetPoint("BOTTOMRIGHT", -30, 10)
    local e = CreateFrame("EditBox", nil, sf)
    e:SetMultiLine(true); e:SetAutoFocus(false); e:SetMaxLetters(2000)
    e:SetFont(W.Font("body"), 13, ""); e:SetTextColor(W.Color("text"))
    e:SetWidth(480)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTextChanged", function(self, user) if user and selBoss then AS.Set(selBoss, self:GetText()) end end)
    sf:SetScrollChild(e)
    field:EnableMouse(true)
    field:SetScript("OnMouseDown", function() e:SetFocus() end)
    f.edit = e
    f.preview = W.Text(f, 11, "dim"); f.preview:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 2, -8); f.preview:SetPoint("RIGHT", -22, 0)
    f.preview:SetWordWrap(false)

    f.post = W.Button(f, "Post to raid", 130, 38, "primary"); f.post:SetPoint("BOTTOMRIGHT", -30, 26)
    f.post:SetScript("OnClick", function() if selBoss then AS.Post(selBoss) end end)
    W.Tip(f.post, "Post to raid", "Raid warning with the boss's name, then each line in raid chat.")
    f.wh = W.Button(f, "Whisper jobs", 120, 38, "ghost"); f.wh:SetPoint("RIGHT", f.post, "LEFT", -8, 0)
    f.wh:SetScript("OnClick", function() if selBoss then AS.WhisperJobs(selBoss) end end)
    W.Tip(f.wh, "Whisper jobs", "Each assigned player gets a whisper with just their jobs.")
    f.tpl = W.Button(f, "Template", 100, 38, "quiet"); f.tpl:SetPoint("RIGHT", f.wh, "LEFT", -8, 0)
    f.tpl:SetScript("OnClick", function()
        if not selBoss then return end
        if CC.Trim(AS.Get(selBoss)) == "" then AS.Set(selBoss, TEMPLATE) else AS.Set(selBoss, AS.Get(selBoss) .. "\n" .. TEMPLATE) end
        refresh()
    end)
end

refresh = function()
    if not (frame and frame:IsShown()) then return end
    local f = frame
    local insts = {}
    for _, x in ipairs(PL.Instances()) do if x.raid then insts[#insts + 1] = x end end
    local zone = GetInstanceInfo and GetInstanceInfo() or nil
    if not selInst or not PL.Find(selInst) then selInst = (PL.Find(zone) and zone) or (insts[1] and insts[1].name) end
    local x = PL.Find(selInst)
    if x and (not selBoss or not x.byBoss[selBoss]) then
        local nb = PL.NextBoss(x)
        selBoss = nb and nb.name or (x.bosses[1] and x.bosses[1].name)
    end
    local rows = {}
    for _, inst in ipairs(insts) do
        local open = inst.name == selInst
        rows[#rows + 1] = { inst = inst, open = open }
        if open then
            for _, b in ipairs(inst.bosses) do rows[#rows + 1] = { boss = b.name, on = b.name == selBoss, has = CC.Trim(AS.Get(b.name)) ~= "" } end
        end
    end
    f.tree:SetData(rows)
    f.boss:SetText(selBoss or "No raid bosses known yet")
    if selBoss and not f.edit:HasFocus() then f.edit:SetText(AS.Get(selBoss)) end
    local lines = selBoss and AS.Parse(AS.Get(selBoss)) or {}
    local people = 0
    for _, l in ipairs(lines) do people = people + #l.names end
    f.preview:SetText(selBoss and (#lines > 0 and ("%d line%s · %d name%s found in the raid"):format(#lines, #lines == 1 and "" or "s", people, people == 1 and "" or "s") or "Nothing written yet. Template fills in the usual jobs.") or "")
    local ok = AS.Can()
    f.post:SetUsable(ok and selBoss ~= nil); f.wh:SetUsable(ok and selBoss ~= nil)
end

function CC.OpenAssign(boss)
    if not frame then build() end
    if boss then selBoss = boss end
    frame:Show()
    refresh()
end
CC:On("ASSIGN", function() if frame then refresh() end end)
