local _, CC = ...
local L = CC.Ledger

-- The end-of-night report: bosses, loot, points and attendance, as Markdown for Discord or a wiki.
local R = {}
CC.Report = R

local function strip(link) return (CC.ItemName(link or "") or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end

-- everything from the last `hours` hours
function R.Gather(hours)
    local since = time() - (hours or 12) * 3600
    local out = { since = since, bosses = {}, loot = {}, points = {}, there = {}, bench = {} }
    local t = CC.RaidNight.Tonight()
    for _, b in ipairs(t.bosses or {}) do if b.t >= since then out.bosses[#out.bosses + 1] = b end end
    out.onTime = t.onTime
    for _, e in ipairs(CC.History()) do
        if e.t >= since and e.w then out.loot[#out.loot + 1] = e end
    end
    table.sort(out.loot, function(a, b) return a.t < b.t end)
    local st = L.State()
    for _, e in ipairs(L.Sorted()) do
        if e.t >= since and not st.undone[e.id] then
            if (e.k == "award" or e.k == "item") and type(e.w) == "table" and e.c and e.n then
                for _, n in ipairs(e.w) do
                    local m = L.MainOf(n)
                    local p = out.points[m] or { dkp = 0, ep = 0, gp = 0 }
                    local cur = e.c == "epgp" and { "ep", "gp" } or { e.c }
                    for _, c in ipairs(cur) do if p[c] then p[c] = p[c] + e.n end end
                    out.points[m] = p
                end
            end
            if e.k == "att" and type(e.w) == "table" then
                for _, n in ipairs(e.w) do out.there[L.MainOf(n)] = true end
            end
        end
    end
    out.bench = CC.RaidNight.Bench()
    out.zone = GetInstanceInfo and GetInstanceInfo() or nil
    return out
end

local function num(v)
    if v == 0 then return "0" end
    return (v > 0 and "+" or "") .. (math.floor(v) == v and tostring(v) or ("%.1f"):format(v))
end

function R.Markdown(hours)
    local g = R.Gather(hours)
    local lines = {}
    local function add(s) lines[#lines + 1] = s or "" end
    local ev, x = CC.RaidNight.TonightRaid()
    local zone = (ev and ev.title) or (x and x.name) or g.zone
    if not zone or zone == "" then zone = g.bosses[1] and "Raid" or "Raid night" end
    local there = 0
    for _ in pairs(g.there) do there = there + 1 end
    add(("# %s · %s"):format(zone, date("%A %d %B %Y", g.since + 6 * 3600)))
    add(("**%d boss%s · %d item%s · %d raider%s%s**"):format(#g.bosses, #g.bosses == 1 and "" or "es", #g.loot, #g.loot == 1 and "" or "s",
        there, there == 1 and "" or "s", #g.bench > 0 and (" · " .. #g.bench .. " on the bench") or ""))
    add()
    add("## Bosses")
    if #g.bosses == 0 then add("_No boss kills recorded._") end
    for _, b in ipairs(g.bosses) do
        local pts = (b.amt or 0) > 0 and (" · +%d %s to %d"):format(b.amt, L.CurrencyLabel(b.cur), b.raid or 0) or ""
        local bench = (b.benchAmt or 0) > 0 and (" (bench +%d × %d)"):format(b.benchAmt, b.bench or 0) or ""
        add(("- %s **%s**%s%s"):format(date("%H:%M", b.t), b.name, pts, bench))
    end
    if g.onTime then add(("- %s on-time bonus paid"):format(date("%H:%M", g.onTime))) end
    add()
    add("## Loot")
    if #g.loot == 0 then add("_No loot awarded._") else
        add("| Item | Winner | Answer | Price | Boss |")
        add("|---|---|---|---|---|")
        for _, e in ipairs(g.loot) do
            local price = e.p and e.p > 0 and (e.p .. " " .. (e.cu == "gp" and "GP" or "DKP")) or "—"
            local how = (e.rl or e.r or "") .. (e.ro and (" · " .. e.ro .. (e.bo and (" +" .. e.bo .. " SR+") or "")) or "")
            add(("| %s | %s | %s | %s | %s |"):format(strip(e.l), e.w == CC.DISENCHANT and "Disenchanted" or e.w, how, price, e.b or ""))
        end
    end
    add()
    local names = {}
    for n in pairs(g.points) do names[#names + 1] = n end
    if #names > 0 then
        table.sort(names, function(a, b)
            local x, y = g.points[a], g.points[b]
            local sx, sy = x.dkp + x.ep - x.gp, y.dkp + y.ep - y.gp
            if sx ~= sy then return sx > sy end
            return a < b
        end)
        local useD, useE, useG = false, false, false
        for _, n in ipairs(names) do local p = g.points[n]; useD = useD or p.dkp ~= 0; useE = useE or p.ep ~= 0; useG = useG or p.gp ~= 0 end
        add("## Points")
        local h, sep = { "Player" }, { "---" }
        if useD then h[#h + 1] = "DKP"; sep[#sep + 1] = "---:" end
        if useE then h[#h + 1] = "EP"; sep[#sep + 1] = "---:" end
        if useG then h[#h + 1] = "GP"; sep[#sep + 1] = "---:" end
        if useD then h[#h + 1] = "Balance"; sep[#sep + 1] = "---:" elseif useE or useG then h[#h + 1] = "PR"; sep[#sep + 1] = "---:" end
        add("| " .. table.concat(h, " | ") .. " |")
        add("|" .. table.concat(sep, "|") .. "|")
        for _, n in ipairs(names) do
            local p = g.points[n]
            local row = { n }
            if useD then row[#row + 1] = num(p.dkp) end
            if useE then row[#row + 1] = num(p.ep) end
            if useG then row[#row + 1] = num(p.gp) end
            if useD then row[#row + 1] = tostring(L.DKP(n)) elseif useE or useG then row[#row + 1] = ("%.2f"):format(L.PR(n) or 0) end
            add("| " .. table.concat(row, " | ") .. " |")
        end
        add()
    end
    add("## Attendance")
    local list = {}
    for n in pairs(g.there) do list[#list + 1] = n end
    table.sort(list)
    add(#list > 0 and table.concat(list, ", ") or "_Nobody recorded yet: attendance comes from boss kills and the on-time bonus._")
    if #g.bench > 0 then
        add()
        add("## Bench")
        add(table.concat(g.bench, ", "))
    end
    add()
    add("_Zugnomics " .. CC.VERSION .. "_")
    return table.concat(lines, "\n"), g
end

function R.Show(hours)
    local text = R.Markdown(hours)
    CC.W.CopyBox("End-of-night report", text, "Markdown: Ctrl+A, Ctrl+C, then paste into Discord or a wiki. The Zugnomics bot posts it for you after the raid.")
end

------------------------------------------------------------------------
-- the Zugnomics bot (on an officer's PC) posts reports to Discord. They wait here, in the
-- addon's saved data, until WoW saves it on /reload or logout.
------------------------------------------------------------------------
local MARK = "@@ZUG_REPORT %s@@"
function R.Queue(hours, quiet)
    if not CC.Ledger.CanEdit() then if not quiet then CC.Print("Only officers send the night report to Discord.") end return false end
    local text, g = R.Markdown(hours)
    if #g.bosses == 0 and #g.loot == 0 then if not quiet then CC.Print("Nothing to report yet: no boss kills or loot in the last 12 hours.") end return false end
    local d = CC.DB()
    d.reports = d.reports or {}
    -- one report per raid night: a newer one replaces tonight's
    local id = date("%Y%m%d", g.since + 6 * 3600) .. "-" .. CC.Me():gsub("[^%w]", "")
    d.reports[id] = { t = time(), text = text }
    for k, r in pairs(d.reports) do if (r.t or 0) < time() - 7 * 86400 then d.reports[k] = nil end end
    local parts = {}
    for k, r in pairs(d.reports) do parts[#parts + 1] = MARK:format(k .. " " .. (r.t or 0)) .. "\n" .. r.text end
    table.sort(parts)
    d.reportOutbox = table.concat(parts, "\n")
    if not quiet then CC.Print("Night report saved for Discord: the Zugnomics bot posts it after your next /reload or logout.") end
    return true
end

-- leaving the raid group after a raid: queue the report by itself
local wasRaid = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:SetScript("OnEvent", function(_, event)
    local inRaid = IsInRaid and IsInRaid() or false
    if (event == "PLAYER_LOGOUT" or (wasRaid and not inRaid)) and CC.DB().autoReport ~= false then
        pcall(R.Queue, 12, true)
    end
    -- the raid is over: mark the night done and show officers the report card
    if event ~= "PLAYER_LOGOUT" and wasRaid and not inRaid then
        local t = CC.RaidNight.Tonight()
        if #(t.bosses or {}) > 0 and not t.ended then
            CC.RaidNight.Note("ended", time())
            if CC.Ledger.CanEdit() and CC.ShowReportCard then C_Timer.After(2, function() CC.ShowReportCard(12) end) end
        end
    end
    wasRaid = inRaid
end)
